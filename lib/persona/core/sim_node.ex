defmodule Persona.Core.SimNode do
  @moduledoc """
  Fault-isolated distributed node actor modeled as a supervised `GenServer`.

  Maintains a Lamport clock and versioned key-value state (`%{key => %{value, version, author}}`).
  When `crash/2` is invoked, the process terminates abnormally (`:simulated_crash`)
  so its `DynamicSupervisor` restarts it with a fresh PID, demonstrating true
  BEAM/OTP supervision recovery.
  """

  use GenServer, restart: :transient

  alias Persona.Core.ClusterBus
  alias Persona.Telemetry

  @type versioned_entry :: %{
          value: String.t(),
          version: non_neg_integer(),
          author: String.t()
        }

  @type snapshot :: %{
          node_id: String.t(),
          label: String.t(),
          role: :primary | :replica,
          pid: String.t(),
          clock: non_neg_integer(),
          store: %{optional(String.t()) => versioned_entry()},
          plain_store: %{optional(String.t()) => String.t()}
        }

  defstruct session_id: nil,
            node_id: nil,
            label: nil,
            role: :replica,
            clock: 0,
            store: %{}

  @doc """
  Returns the Registry via-tuple for a `SimNode`.
  """
  @spec via(String.t(), String.t()) ::
          {:via, Registry, {Persona.Registry, {:node, String.t(), String.t()}}}
  def via(session_id, node_id) do
    {:via, Registry, {Persona.Registry, {:node, session_id, node_id}}}
  end

  @doc """
  Looks up the live PID of a `SimNode` if registered.
  """
  @spec whereis(String.t(), String.t()) :: pid() | nil
  def whereis(session_id, node_id) do
    case Registry.lookup(Persona.Registry, {:node, session_id, node_id}) do
      [{pid, _}] -> pid
      [] -> nil
    end
  end

  @doc """
  Starts a `SimNode` GenServer.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    node_id = Keyword.fetch!(opts, :node_id)
    GenServer.start_link(__MODULE__, opts, name: via(session_id, node_id))
  end

  @doc """
  Returns the current state snapshot of a node.
  """
  @spec snapshot(String.t(), String.t()) :: snapshot()
  def snapshot(session_id, node_id) do
    GenServer.call(via(session_id, node_id), :snapshot)
  end

  @doc """
  Writes a key-value entry locally (incrementing the Lamport clock) and attempts
  replication to `peer_ids` across `ClusterBus`.
  """
  @spec put_and_replicate(String.t(), String.t(), String.t(), String.t(), [String.t()]) ::
          {:ok, %{delivered: [String.t()], dropped: [{String.t(), atom()}], clock: pos_integer()}}
  def put_and_replicate(session_id, node_id, key, value, peer_ids) do
    GenServer.call(via(session_id, node_id), {:put_and_replicate, key, value, peer_ids})
  end

  @doc """
  Delivers a replicated entry from a peer node, merging by highest version and
  updating the Lamport clock.
  """
  @spec receive_replica(String.t(), String.t(), String.t(), versioned_entry(), non_neg_integer()) ::
          :ok
  def receive_replica(session_id, target_id, key, entry, remote_clock) do
    GenServer.call(via(session_id, target_id), {:receive_replica, key, entry, remote_clock})
  end

  @doc """
  Performs anti-entropy state synchronization from `peer_ids` into `node_id`
  for all reachable peers across `ClusterBus`.
  """
  @spec sync_from_peers(String.t(), String.t(), [String.t()]) ::
          {:ok, %{synced_from: [String.t()], skipped: [{String.t(), atom()}]}}
  def sync_from_peers(session_id, node_id, peer_ids) do
    GenServer.call(via(session_id, node_id), {:sync_from_peers, peer_ids})
  end

  @doc """
  Triggers a simulated crash (`{:stop, :simulated_crash, state}`) so the OTP
  `DynamicSupervisor` restarts the node process with a fresh PID.
  """
  @spec crash(String.t(), String.t()) :: :ok
  def crash(session_id, node_id) do
    GenServer.call(via(session_id, node_id), :simulate_crash)
  end

  @impl true
  def init(opts) do
    initial_kv = Keyword.get(opts, :initial_state, %{})
    node_id = Keyword.fetch!(opts, :node_id)

    store =
      Map.new(initial_kv, fn {k, v} ->
        {k, %{value: v, version: 1, author: "seed"}}
      end)

    clock = if map_size(store) > 0, do: 1, else: 0

    state = %__MODULE__{
      session_id: Keyword.fetch!(opts, :session_id),
      node_id: node_id,
      label: Keyword.get(opts, :label, node_id),
      role: Keyword.get(opts, :role, :replica),
      clock: clock,
      store: store
    }

    {:ok, state, {:continue, :announce_boot}}
  end

  @impl true
  def handle_continue(:announce_boot, state) do
    Telemetry.emit([:node, :recovered], %{count: 1}, %{
      session_id: state.session_id,
      node_id: state.node_id,
      pid: inspect(self())
    })

    Phoenix.PubSub.broadcast(
      Persona.PubSub,
      "session:#{state.session_id}",
      {:node_booted, state.node_id, self()}
    )

    {:noreply, state}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    {:reply, build_snapshot(state), state}
  end

  @impl true
  def handle_call({:put_and_replicate, key, value, peer_ids}, _from, state) do
    new_clock = state.clock + 1
    prev_version = get_in(state.store, [key, :version]) || 0

    entry = %{
      value: value,
      version: max(prev_version + 1, new_clock),
      author: state.node_id
    }

    new_state = %{state | clock: new_clock, store: Map.put(state.store, key, entry)}

    {delivered, dropped} =
      Enum.reduce(peer_ids, {[], []}, fn peer_id, {del_acc, drop_acc} ->
        case attempt_replicate(state.session_id, state.node_id, peer_id, key, entry, new_clock) do
          :ok -> {[peer_id | del_acc], drop_acc}
          {:dropped, reason} -> {del_acc, [{peer_id, reason} | drop_acc]}
        end
      end)

    Telemetry.emit([:node, :replicated], %{count: length(delivered)}, %{
      session_id: state.session_id,
      node_id: state.node_id
    })

    {:reply,
     {:ok,
      %{
        delivered: Enum.reverse(delivered),
        dropped: Enum.reverse(dropped),
        clock: new_clock
      }}, new_state}
  end

  @impl true
  def handle_call({:receive_replica, key, entry, remote_clock}, _from, state) do
    new_clock = max(state.clock, remote_clock) + 1
    merged_store = merge_entry(state.store, key, entry)
    {:reply, :ok, %{state | clock: new_clock, store: merged_store}}
  end

  @impl true
  def handle_call({:sync_from_peers, peer_ids}, _from, state) do
    {new_state, synced, skipped} =
      Enum.reduce(peer_ids, {state, [], []}, fn peer_id, {acc_state, sync_acc, skip_acc} ->
        case ClusterBus.can_deliver?(state.session_id, peer_id, state.node_id) do
          :ok ->
            case safe_snapshot(state.session_id, peer_id) do
              {:ok, peer_snap} ->
                merged =
                  Enum.reduce(peer_snap.store, acc_state.store, fn {k, entry}, st ->
                    merge_entry(st, k, entry)
                  end)

                updated = %{
                  acc_state
                  | clock: max(acc_state.clock, peer_snap.clock),
                    store: merged
                }

                {updated, [peer_id | sync_acc], skip_acc}

              :unavailable ->
                {acc_state, sync_acc, [{peer_id, :unavailable} | skip_acc]}
            end

          {:dropped, reason} ->
            {acc_state, sync_acc, [{peer_id, reason} | skip_acc]}
        end
      end)

    {:reply, {:ok, %{synced_from: Enum.reverse(synced), skipped: Enum.reverse(skipped)}},
     new_state}
  end

  @impl true
  def handle_call(:simulate_crash, _from, state) do
    Telemetry.emit([:node, :crashed], %{count: 1}, %{
      session_id: state.session_id,
      node_id: state.node_id,
      pid: inspect(self())
    })

    {:stop, :simulated_crash, :ok, state}
  end

  defp attempt_replicate(session_id, from_id, peer_id, key, entry, clock) do
    case ClusterBus.can_deliver?(session_id, from_id, peer_id) do
      :ok ->
        case whereis(session_id, peer_id) do
          nil ->
            {:dropped, :node_down}

          _pid ->
            try do
              receive_replica(session_id, peer_id, key, entry, clock)
            catch
              :exit, _ -> {:dropped, :node_down}
            end
        end

      {:dropped, reason} ->
        {:dropped, reason}
    end
  end

  defp safe_snapshot(session_id, peer_id) do
    case whereis(session_id, peer_id) do
      nil ->
        :unavailable

      _pid ->
        try do
          {:ok, snapshot(session_id, peer_id)}
        catch
          :exit, _ -> :unavailable
        end
    end
  end

  defp merge_entry(store, key, incoming) do
    case Map.get(store, key) do
      nil ->
        Map.put(store, key, incoming)

      existing ->
        if incoming_wins?(incoming, existing) do
          Map.put(store, key, incoming)
        else
          store
        end
    end
  end

  defp incoming_wins?(incoming, existing) do
    cond do
      incoming.version > existing.version -> true
      incoming.version < existing.version -> false
      true -> incoming.author >= existing.author
    end
  end

  defp build_snapshot(state) do
    plain_store = Map.new(state.store, fn {k, entry} -> {k, entry.value} end)

    %{
      node_id: state.node_id,
      label: state.label,
      role: state.role,
      pid: inspect(self()),
      clock: state.clock,
      store: state.store,
      plain_store: plain_store
    }
  end
end
