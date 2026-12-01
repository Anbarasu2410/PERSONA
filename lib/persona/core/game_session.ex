defmodule Persona.Core.GameSession do
  @moduledoc """
  Supervised GenServer orchestrating an active PERSONA serious-game session.

  Coordinates the session's `ClusterBus` and `SimNode` actors, evaluates
  distributed-systems learning invariants, supports stepped message delivery,
  split-brain conflict resolution, reproducible fault-storm scripts, and
  broadcasts live state snapshots over `Phoenix.PubSub`.
  """

  use GenServer

  alias Persona.Core.{ClusterBus, DistributedAdapter, LearnerProfileServer, SimNode}
  alias Persona.MBSE.{Invariants, LearnerProfile, ScenarioSpec, SILoop}
  alias Persona.Storage.ProfileStore
  alias Persona.Telemetry

  defstruct session_id: nil,
            profile: nil,
            spec: nil,
            node_sup: nil,
            completed_quests: MapSet.new(),
            restart_counts: %{},
            event_log: [],
            saw_divergence: false

  @type session_id :: String.t()

  @doc """
  Returns the Registry via-tuple for a `GameSession`.
  """
  @spec via(session_id()) :: {:via, Registry, {Persona.Registry, {:session, session_id()}}}
  def via(session_id), do: {:via, Registry, {Persona.Registry, {:session, session_id}}}

  @doc """
  Returns the PubSub topic for a session's LiveView subscribers.
  """
  @spec topic(session_id()) :: String.t()
  def topic(session_id), do: "session:#{session_id}"

  @doc """
  Starts a `GameSession` actor.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    GenServer.start_link(__MODULE__, opts, name: via(session_id))
  end

  @doc """
  Returns a full UI-ready snapshot of the cluster, quests, invariants, conflicts, and event log.
  """
  @spec state_snapshot(session_id()) :: map()
  def state_snapshot(session_id) do
    GenServer.call(via(session_id), :state_snapshot)
  end

  @doc """
  Publishes a key-value update on `node_id` and replicates across reachable peers.
  """
  @spec write_state(session_id(), String.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, term()}
  def write_state(session_id, node_id, key, value) do
    GenServer.call(via(session_id), {:write_state, node_id, key, value})
  end

  @doc """
  Simulates an abrupt crash on `node_id` and waits for OTP supervision recovery.
  """
  @spec crash_node(session_id(), String.t()) :: {:ok, map()} | {:error, term()}
  def crash_node(session_id, node_id) do
    GenServer.call(via(session_id), {:crash_node, node_id})
  end

  @doc """
  Isolates `node_id` behind a network partition.
  """
  @spec partition_node(session_id(), String.t()) :: {:ok, map()}
  def partition_node(session_id, node_id) do
    GenServer.call(via(session_id), {:partition_node, node_id})
  end

  @doc """
  Blocks a specific link `{node_a, node_b}`.
  """
  @spec partition_link(session_id(), String.t(), String.t()) :: {:ok, map()}
  def partition_link(session_id, node_a, node_b) do
    GenServer.call(via(session_id), {:partition_link, node_a, node_b})
  end

  @doc """
  Heals a specific link `{node_a, node_b}`.
  """
  @spec heal_link(session_id(), String.t(), String.t()) :: {:ok, map()}
  def heal_link(session_id, node_a, node_b) do
    GenServer.call(via(session_id), {:heal_link, node_a, node_b})
  end

  @doc """
  Sets simulated packet drop probability `[0.0, 1.0]` on the cluster bus.
  """
  @spec set_drop_rate(session_id(), float()) :: {:ok, map()}
  def set_drop_rate(session_id, rate) do
    GenServer.call(via(session_id), {:set_drop_rate, rate})
  end

  @doc """
  Switches replication delivery between `:immediate` and `:stepped`.
  """
  @spec set_delivery_mode(session_id(), :immediate | :stepped) :: {:ok, map()}
  def set_delivery_mode(session_id, mode) when mode in [:immediate, :stepped] do
    GenServer.call(via(session_id), {:set_delivery_mode, mode})
  end

  @doc """
  Steps one queued in-flight message through `ClusterBus` in `:stepped` mode.
  """
  @spec step_message(session_id()) :: {:ok, map()}
  def step_message(session_id) do
    GenServer.call(via(session_id), :step_message)
  end

  @doc """
  Delivers or drops all queued in-flight messages.
  """
  @spec deliver_all_messages(session_id()) :: {:ok, map()}
  def deliver_all_messages(session_id) do
    GenServer.call(via(session_id), :deliver_all_messages)
  end

  @doc """
  Heals all network partitions and clears packet loss.
  """
  @spec heal_partitions(session_id()) :: {:ok, map()}
  def heal_partitions(session_id) do
    GenServer.call(via(session_id), :heal_partitions)
  end

  @doc """
  Runs anti-entropy state reconciliation across all nodes in the session.
  """
  @spec reconcile_cluster(session_id()) :: {:ok, map()}
  def reconcile_cluster(session_id) do
    GenServer.call(via(session_id), :reconcile_cluster)
  end

  @doc """
  Resolves a split-brain conflict for `key` by propagating `chosen_value` with a
  merged dominating vector clock across all healthy nodes.
  """
  @spec resolve_conflict(session_id(), String.t(), String.t()) :: {:ok, map()}
  def resolve_conflict(session_id, key, chosen_value) do
    GenServer.call(via(session_id), {:resolve_conflict, key, chosen_value})
  end

  @doc """
  Runs a reproducible seeded fault script (e.g., `:storm_cascade`) for classroom labs.
  """
  @spec run_fault_script(session_id(), :storm_cascade) :: {:ok, map()}
  def run_fault_script(session_id, script \\ :storm_cascade) do
    GenServer.call(via(session_id), {:run_fault_script, script})
  end

  @doc """
  Switches the session's SPL theme (or `:custom` interest theme) via `SILoop`
  and restarts the simulated cluster nodes under the new topology.
  """
  @spec switch_theme(session_id(), atom()) :: {:ok, map()} | {:error, term()}
  def switch_theme(session_id, theme_id) do
    GenServer.call(via(session_id), {:switch_theme, theme_id})
  end

  @doc """
  Updates learner profile fields (`display_name`, `special_interest`, `pace`, sensory)
  and persists via `ProfileStore` if running.
  """
  @spec update_profile(session_id(), map()) :: {:ok, map()}
  def update_profile(session_id, attrs) when is_map(attrs) do
    GenServer.call(via(session_id), {:update_profile, attrs})
  end

  @doc """
  Updates sensory/accessibility settings on the session's learner profile.
  """
  @spec update_sensory(session_id(), map()) :: {:ok, map()}
  def update_sensory(session_id, updates) when is_map(updates) do
    GenServer.call(via(session_id), {:update_sensory, updates})
  end

  @impl true
  def init(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    profile = Keyword.fetch!(opts, :profile)
    spec = Keyword.fetch!(opts, :spec)
    node_sup = Keyword.fetch!(opts, :node_sup)

    DistributedAdapter.join_session_group(self())

    state = %__MODULE__{
      session_id: session_id,
      profile: profile,
      spec: spec,
      node_sup: node_sup,
      event_log: [format_log("Session initialized for theme '#{spec.title}'.")]
    }

    {:ok, state, {:continue, :bootstrap_nodes}}
  end

  @impl true
  def handle_continue(:bootstrap_nodes, state) do
    start_topology_nodes(state)
    broadcast_snapshot(state)
    {:noreply, state}
  end

  @impl true
  def handle_call(:state_snapshot, _from, state) do
    {:reply, build_snapshot(state), state}
  end

  @impl true
  def handle_call({:write_state, node_id, key, value}, _from, state) do
    trimmed_key = String.trim(key)
    trimmed_val = String.trim(value)

    cond do
      trimmed_key == "" or trimmed_val == "" ->
        {:reply, {:error, :empty_key_or_value}, state}

      is_nil(SimNode.whereis(state.session_id, node_id)) ->
        {:reply, {:error, :node_unavailable}, state}

      true ->
        peer_ids = other_node_ids(state.spec, node_id)

        {:ok, result} =
          SimNode.put_and_replicate(state.session_id, node_id, trimmed_key, trimmed_val, peer_ids)

        summary =
          cond do
            result.queued != [] ->
              "queued #{length(result.queued)} stepped messages"

            result.dropped == [] ->
              "replicated to all #{length(result.delivered)} peers"

            true ->
              "replicated to #{inspect(result.delivered)}; dropped for #{inspect(result.dropped)}"
          end

        state =
          state
          |> append_log(
            "Write on #{node_id}: #{trimmed_key}=#{trimmed_val} (clock=#{result.clock}; #{summary})"
          )
          |> maybe_complete_write_quests(result)

        broadcast_snapshot(state)
        {:reply, {:ok, build_snapshot(state)}, state}
    end
  end

  @impl true
  def handle_call({:crash_node, node_id}, _from, state) do
    case do_crash_node(state, node_id) do
      {:ok, new_state} ->
        broadcast_snapshot(new_state)
        {:reply, {:ok, build_snapshot(new_state)}, new_state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_call({:partition_node, node_id}, _from, state) do
    :ok = ClusterBus.partition_node(state.session_id, node_id)

    state =
      %{state | saw_divergence: true}
      |> append_log("Network partition activated: #{node_id} isolated from peers.")

    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:partition_link, node_a, node_b}, _from, state) do
    :ok = ClusterBus.partition_link(state.session_id, node_a, node_b)

    state =
      %{state | saw_divergence: true}
      |> append_log("Link partitioned: #{node_a} <-> #{node_b}.")

    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:heal_link, node_a, node_b}, _from, state) do
    :ok = ClusterBus.heal_link(state.session_id, node_a, node_b)
    state = append_log(state, "Link healed: #{node_a} <-> #{node_b}.")
    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:set_drop_rate, rate}, _from, state) do
    :ok = ClusterBus.set_drop_rate(state.session_id, rate)
    state = append_log(state, "Simulated packet loss set to #{round(rate * 100)}%.")
    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:set_delivery_mode, mode}, _from, state) do
    :ok = ClusterBus.set_delivery_mode(state.session_id, mode)
    state = append_log(state, "Message delivery mode set to #{mode}.")
    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call(:step_message, _from, state) do
    state = process_one_queued_message(state)
    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call(:deliver_all_messages, _from, state) do
    state = drain_queued_messages(state)
    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call(:heal_partitions, _from, state) do
    :ok = ClusterBus.heal_all(state.session_id)
    state = append_log(state, "All network links healed and packet loss cleared.")
    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call(:reconcile_cluster, _from, state) do
    node_ids = Enum.map(state.spec.topology.nodes, & &1.id)

    Enum.each(node_ids, fn node_id ->
      peers = Enum.reject(node_ids, &(&1 == node_id))
      SimNode.sync_from_peers(state.session_id, node_id, peers)
    end)

    snapshot_after = build_snapshot(state)

    state =
      if snapshot_after.converged? and snapshot_after.bus.partitioned_nodes == [] and
           snapshot_after.bus.blocked_links == [] do
        Telemetry.emit([:cluster, :reconciled], %{count: 1}, %{session_id: state.session_id})

        state
        |> append_log("Anti-entropy reconciliation complete: all nodes converged.")
        |> complete_quest(:state_reconciliation)
      else
        append_log(
          state,
          "Reconciliation pass completed; some nodes remain partitioned or diverged."
        )
      end

    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:resolve_conflict, key, chosen_value}, _from, state) do
    node_ids = Enum.map(state.spec.topology.nodes, & &1.id)

    merged_vclock =
      Enum.reduce(node_ids, %{}, fn nid, acc ->
        case SimNode.whereis(state.session_id, nid) do
          nil ->
            acc

          _pid ->
            snap = SimNode.snapshot(state.session_id, nid)
            entry_vc = get_in(snap.store, [key, :vclock]) || %{}
            Map.merge(acc, entry_vc, fn _k, a, b -> max(a, b) end)
        end
      end)

    primary_id = List.first(node_ids)
    resolved_vc = Map.update(merged_vclock, primary_id, 1, &(&1 + 1))

    resolved_entry = %{
      value: chosen_value,
      version: Enum.sum(Map.values(resolved_vc)) + 1,
      author: "resolved:#{primary_id}",
      vclock: resolved_vc
    }

    Enum.each(node_ids, fn nid ->
      if SimNode.whereis(state.session_id, nid) do
        SimNode.apply_resolution(state.session_id, nid, key, resolved_entry)
      end
    end)

    state =
      state
      |> append_log("Resolved split-brain conflict on '#{key}' -> '#{chosen_value}'.")
      |> complete_quest(:state_reconciliation)

    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:run_fault_script, :storm_cascade}, _from, state) do
    [primary_id, second_id | rest] = Enum.map(state.spec.topology.nodes, & &1.id)
    third_id = List.first(rest) || second_id
    sample_key = state.spec.initial_state |> Map.keys() |> List.first() || "storm_key"

    :ok = ClusterBus.set_seed(state.session_id, 2026)
    :ok = ClusterBus.partition_node(state.session_id, second_id)

    {:ok, _} =
      SimNode.put_and_replicate(
        state.session_id,
        primary_id,
        sample_key,
        "Storm Primary Route",
        [second_id, third_id]
      )

    {:ok, _} =
      SimNode.put_and_replicate(
        state.session_id,
        second_id,
        sample_key,
        "Storm Isolated Fallback",
        [primary_id, third_id]
      )

    state =
      %{state | saw_divergence: true}
      |> complete_quest(:network_partition)
      |> append_log("Fault storm cascade: isolated #{second_id} with concurrent conflicting writes.")

    state =
      case do_crash_node(state, third_id) do
        {:ok, crashed_state} -> crashed_state
        {:error, _} -> state
      end

    broadcast_snapshot(state)
    {:reply, {:ok, build_snapshot(state)}, state}
  end

  @impl true
  def handle_call({:switch_theme, theme_id}, _from, state) do
    updated_profile = %{state.profile | preferred_theme: theme_id}
    persist_profile(updated_profile)

    case SILoop.run(updated_profile) do
      {:ok, %ScenarioSpec{} = new_spec, report} ->
        terminate_all_nodes(state)
        :ok = ClusterBus.reset_links(state.session_id, new_spec.topology.links)

        new_state = %{
          state
          | profile: updated_profile,
            spec: new_spec,
            completed_quests: MapSet.new(),
            restart_counts: %{},
            saw_divergence: false
        }

        start_topology_nodes(new_state)

        new_state =
          append_log(
            new_state,
            "Switched SPL theme to '#{new_spec.title}' (SI loop verified in #{report.attempts} pass)."
          )

        broadcast_snapshot(new_state)
        {:reply, {:ok, build_snapshot(new_state)}, new_state}

      {:error, reason, _report} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_call({:update_profile, attrs}, _from, state) do
    updated_sensory = Map.merge(state.profile.sensory, Map.get(attrs, :sensory, %{}))

    updated_profile = %{
      state.profile
      | display_name: Map.get(attrs, :display_name, state.profile.display_name),
        special_interest: Map.get(attrs, :special_interest, state.profile.special_interest),
        sensory: updated_sensory
    }

    persist_profile(updated_profile)
    new_state = %{state | profile: updated_profile} |> append_log("Updated learner profile.")
    broadcast_snapshot(new_state)
    {:reply, {:ok, build_snapshot(new_state)}, new_state}
  end

  @impl true
  def handle_call({:update_sensory, updates}, _from, state) do
    updated_sensory = Map.merge(state.profile.sensory, updates)
    updated_profile = %{state.profile | sensory: updated_sensory}
    persist_profile(updated_profile)
    new_state = %{state | profile: updated_profile}
    broadcast_snapshot(new_state)
    {:reply, {:ok, build_snapshot(new_state)}, new_state}
  end

  defp do_crash_node(state, node_id) do
    case SimNode.whereis(state.session_id, node_id) do
      nil ->
        {:error, :node_not_found}

      old_pid ->
        :ok = SimNode.crash(state.session_id, node_id)
        new_pid = await_restarted_pid(state.session_id, node_id, old_pid, 100)
        restarts = Map.update(state.restart_counts, node_id, 1, &(&1 + 1))

        msg =
          if new_pid && new_pid != old_pid do
            "OTP Supervisor restarted #{node_id}: #{inspect(old_pid)} -> #{inspect(new_pid)}"
          else
            "Triggered crash on #{node_id} (#{inspect(old_pid)})"
          end

        new_state =
          %{state | restart_counts: restarts, saw_divergence: true}
          |> append_log(msg)
          |> complete_quest(:fault_tolerance)

        {:ok, new_state}
    end
  end

  defp process_one_queued_message(state) do
    case ClusterBus.pop_message(state.session_id) do
      :empty ->
        append_log(state, "No in-flight messages waiting in queue.")

      {:ok, msg} ->
        case ClusterBus.can_deliver?(state.session_id, msg.from, msg.to) do
          :ok ->
            if SimNode.whereis(state.session_id, msg.to) do
              SimNode.receive_replica(state.session_id, msg.to, msg.key, msg.entry, msg.clock)

              state
              |> append_log("Delivered ##{msg.id}: #{msg.from} -> #{msg.to} (#{msg.key})")
              |> complete_quest(:message_passing)
            else
              append_log(state, "Dropped ##{msg.id}: #{msg.to} unavailable.")
            end

          {:dropped, reason} ->
            state
            |> append_log("Dropped ##{msg.id} (#{msg.from} -> #{msg.to}): #{reason}.")
            |> maybe_mark_partition_quest(reason)
        end
    end
  end

  defp drain_queued_messages(state) do
    case ClusterBus.status(state.session_id).in_flight_count do
      0 -> state
      _ -> state |> process_one_queued_message() |> drain_queued_messages()
    end
  end

  defp maybe_mark_partition_quest(state, :partitioned),
    do: complete_quest(state, :network_partition)

  defp maybe_mark_partition_quest(state, _), do: state

  defp start_topology_nodes(state) do
    Enum.each(state.spec.topology.nodes, fn node_spec ->
      child_spec = {
        SimNode,
        [
          session_id: state.session_id,
          node_id: node_spec.id,
          label: node_spec.label,
          role: node_spec.role,
          initial_state: state.spec.initial_state
        ]
      }

      {:ok, _pid} = DynamicSupervisor.start_child(state.node_sup, child_spec)
    end)
  end

  defp terminate_all_nodes(state) do
    state.node_sup
    |> DynamicSupervisor.which_children()
    |> Enum.each(fn {_, pid, _, _} ->
      if is_pid(pid) do
        DynamicSupervisor.terminate_child(state.node_sup, pid)
      end
    end)
  end

  defp maybe_complete_write_quests(state, %{queued: queued}) when queued != [], do: state

  defp maybe_complete_write_quests(state, %{dropped: []}) do
    complete_quest(state, :message_passing)
  end

  defp maybe_complete_write_quests(state, %{dropped: drops}) when drops != [] do
    %{state | saw_divergence: true}
    |> complete_quest(:network_partition)
  end

  defp complete_quest(state, invariant) do
    if MapSet.member?(state.completed_quests, invariant) do
      state
    else
      Telemetry.emit([:session, :quest_completed], %{count: 1}, %{
        session_id: state.session_id,
        invariant: invariant
      })

      updated_mastery = MapSet.put(state.profile.mastered_invariants, invariant)
      updated_profile = %{state.profile | mastered_invariants: updated_mastery}
      persist_profile(updated_profile)

      %{
        state
        | completed_quests: MapSet.put(state.completed_quests, invariant),
          profile: updated_profile
      }
    end
  end

  defp persist_profile(%LearnerProfile{} = profile) do
    if Process.whereis(ProfileStore) do
      ProfileStore.save_profile(profile)
    end

    if Registry.lookup(Persona.Registry, {:learner, profile.id}) != [] do
      LearnerProfileServer.update_sensory(profile.id, profile.sensory)
    end

    :ok
  end

  defp build_snapshot(state) do
    bus_status = ClusterBus.status(state.session_id)
    partitioned_set = MapSet.new(bus_status.partitioned_nodes)

    nodes =
      Enum.map(state.spec.topology.nodes, fn node_spec ->
        case SimNode.whereis(state.session_id, node_spec.id) do
          nil ->
            %{
              node_id: node_spec.id,
              label: node_spec.label,
              role: node_spec.role,
              pid: "restarting",
              clock: 0,
              store: %{},
              plain_store: %{},
              conflicts: %{},
              status: :crashed,
              restarts: Map.get(state.restart_counts, node_spec.id, 0)
            }

          _pid ->
            snap = SimNode.snapshot(state.session_id, node_spec.id)
            status = if MapSet.member?(partitioned_set, node_spec.id), do: :partitioned, else: :healthy

            snap
            |> Map.put(:status, status)
            |> Map.put(:restarts, Map.get(state.restart_counts, node_spec.id, 0))
        end
      end)

    plain_stores =
      nodes
      |> Enum.reject(&(&1.status == :crashed))
      |> Map.new(fn n -> {n.node_id, n.plain_store} end)

    aggregated_conflicts =
      Enum.reduce(nodes, %{}, fn n, acc ->
        Map.merge(acc, n.conflicts, fn _k, a, b ->
          Enum.uniq_by(a ++ b, &{&1.value, &1.author})
        end)
      end)

    converged? = Invariants.state_converged?(plain_stores)
    healthy_count = Enum.count(nodes, &(&1.status != :crashed))

    %{
      session_id: state.session_id,
      profile: state.profile,
      spec: state.spec,
      nodes: nodes,
      bus: bus_status,
      beam_cluster: DistributedAdapter.cluster_info(),
      conflicts: aggregated_conflicts,
      converged?: converged?,
      cluster_available?: Invariants.cluster_available?(healthy_count),
      completed_quests: state.completed_quests,
      event_log: state.event_log
    }
  end

  defp broadcast_snapshot(state) do
    Phoenix.PubSub.broadcast(
      Persona.PubSub,
      topic(state.session_id),
      {:session_updated, build_snapshot(state)}
    )
  end

  defp other_node_ids(spec, node_id) do
    spec.topology.nodes
    |> Enum.map(& &1.id)
    |> Enum.reject(&(&1 == node_id))
  end

  defp await_restarted_pid(_session_id, _node_id, _old_pid, 0), do: nil

  defp await_restarted_pid(session_id, node_id, old_pid, attempts_left) do
    case SimNode.whereis(session_id, node_id) do
      nil ->
        Process.sleep(5)
        await_restarted_pid(session_id, node_id, old_pid, attempts_left - 1)

      pid when pid == old_pid ->
        Process.sleep(5)
        await_restarted_pid(session_id, node_id, old_pid, attempts_left - 1)

      new_pid ->
        new_pid
    end
  end

  defp append_log(state, message) do
    entry = format_log(message)
    %{state | event_log: Enum.take([entry | state.event_log], 30)}
  end

  defp format_log(message) do
    timestamp = Calendar.strftime(DateTime.utc_now(), "%H:%M:%S")
    "[#{timestamp} UTC] #{message}"
  end
end
