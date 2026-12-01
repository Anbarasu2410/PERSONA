defmodule Persona.Core.ClusterBus do
  @moduledoc """
  Simulated network fabric GenServer for a PERSONA game session.

  Enforces network partitions, link-level disconnects, seeded deterministic
  packet drops, and optional stepped in-flight message queuing between
  `Persona.Core.SimNode` actors.
  """

  use GenServer

  alias Persona.Telemetry

  defstruct session_id: nil,
            links: MapSet.new(),
            partitioned_nodes: MapSet.new(),
            blocked_links: MapSet.new(),
            drop_rate: 0.0,
            delivery_mode: :immediate,
            in_flight: [],
            next_msg_id: 1,
            rand_state: nil

  @type session_id :: String.t()
  @type delivery_mode :: :immediate | :stepped

  @doc """
  Returns the Registry via-tuple for a session's `ClusterBus`.
  """
  @spec via(session_id()) :: {:via, Registry, {Persona.Registry, {:bus, session_id()}}}
  def via(session_id), do: {:via, Registry, {Persona.Registry, {:bus, session_id}}}

  @doc """
  Starts a `ClusterBus` process for `session_id`.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    GenServer.start_link(__MODULE__, opts, name: via(session_id))
  end

  @doc """
  Checks whether a message from `from_node` to `to_node` can cross the simulated bus.
  """
  @spec can_deliver?(session_id(), String.t(), String.t()) ::
          :ok | {:dropped, :partitioned | :no_link | :packet_loss}
  def can_deliver?(session_id, from_node, to_node) do
    GenServer.call(via(session_id), {:can_deliver?, from_node, to_node})
  end

  @doc """
  Isolates `node_id` from all peers (simulates a network partition).
  """
  @spec partition_node(session_id(), String.t()) :: :ok
  def partition_node(session_id, node_id) do
    GenServer.call(via(session_id), {:partition_node, node_id})
  end

  @doc """
  Blocks a specific bidirectional link `{node_a, node_b}`.
  """
  @spec partition_link(session_id(), String.t(), String.t()) :: :ok
  def partition_link(session_id, node_a, node_b) do
    GenServer.call(via(session_id), {:partition_link, node_a, node_b})
  end

  @doc """
  Re-opens a specific blocked link `{node_a, node_b}`.
  """
  @spec heal_link(session_id(), String.t(), String.t()) :: :ok
  def heal_link(session_id, node_a, node_b) do
    GenServer.call(via(session_id), {:heal_link, node_a, node_b})
  end

  @doc """
  Heals all active node and link partitions and clears packet loss.
  """
  @spec heal_all(session_id()) :: :ok
  def heal_all(session_id) do
    GenServer.call(via(session_id), :heal_all)
  end

  @doc """
  Replaces the active topology links and resets all partitions.
  """
  @spec reset_links(session_id(), [{String.t(), String.t()}]) :: :ok
  def reset_links(session_id, links) when is_list(links) do
    GenServer.call(via(session_id), {:reset_links, links})
  end

  @doc """
  Sets packet drop probability in `[0.0, 1.0]`.
  """
  @spec set_drop_rate(session_id(), float()) :: :ok
  def set_drop_rate(session_id, rate) when is_number(rate) and rate >= 0.0 and rate <= 1.0 do
    GenServer.call(via(session_id), {:set_drop_rate, rate / 1})
  end

  @doc """
  Sets a deterministic PRNG seed for reproducible packet-loss simulations.
  """
  @spec set_seed(session_id(), pos_integer()) :: :ok
  def set_seed(session_id, seed) when is_integer(seed) and seed > 0 do
    GenServer.call(via(session_id), {:set_seed, seed})
  end

  @doc """
  Switches delivery mode between `:immediate` and `:stepped` (queued in-flight).
  """
  @spec set_delivery_mode(session_id(), delivery_mode()) :: :ok
  def set_delivery_mode(session_id, mode) when mode in [:immediate, :stepped] do
    GenServer.call(via(session_id), {:set_delivery_mode, mode})
  end

  @doc """
  Enqueues an in-flight replication message when running in `:stepped` mode.
  """
  @spec enqueue_message(session_id(), map()) :: {:ok, pos_integer()}
  def enqueue_message(session_id, message) when is_map(message) do
    GenServer.call(via(session_id), {:enqueue_message, message})
  end

  @doc """
  Dequeues the oldest in-flight message for delivery or drop evaluation.
  """
  @spec pop_message(session_id()) :: {:ok, map()} | :empty
  def pop_message(session_id) do
    GenServer.call(via(session_id), :pop_message)
  end

  @doc """
  Returns the current partition, link, queue, and drop-rate state.
  """
  @spec status(session_id()) :: map()
  def status(session_id) do
    GenServer.call(via(session_id), :status)
  end

  @impl true
  def init(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    raw_links = Keyword.get(opts, :links, [])
    seed = Keyword.get(opts, :seed, 42)

    links =
      raw_links
      |> Enum.map(&normalize_link/1)
      |> MapSet.new()

    rand_state = :rand.seed_s(:exsss, {seed, seed + 1, seed + 2})

    {:ok, %__MODULE__{session_id: session_id, links: links, rand_state: rand_state}}
  end

  @impl true
  def handle_call({:can_deliver?, from_node, to_node}, _from, state) do
    edge = normalize_link({from_node, to_node})

    {reply, new_state} =
      cond do
        from_node == to_node ->
          {:ok, state}

        MapSet.member?(state.partitioned_nodes, from_node) or
            MapSet.member?(state.partitioned_nodes, to_node) ->
          {{:dropped, :partitioned}, state}

        MapSet.member?(state.blocked_links, edge) ->
          {{:dropped, :partitioned}, state}

        not MapSet.member?(state.links, edge) ->
          {{:dropped, :no_link}, state}

        state.drop_rate > 0.0 ->
          {roll, next_rand} = :rand.uniform_s(state.rand_state)
          updated = %{state | rand_state: next_rand}

          if roll <= state.drop_rate do
            {{:dropped, :packet_loss}, updated}
          else
            {:ok, updated}
          end

        true ->
          {:ok, state}
      end

    {:reply, reply, new_state}
  end

  @impl true
  def handle_call({:partition_node, node_id}, _from, state) do
    new_state = %{state | partitioned_nodes: MapSet.put(state.partitioned_nodes, node_id)}

    Telemetry.emit([:cluster, :partitioned], %{count: 1}, %{
      session_id: state.session_id,
      node_id: node_id
    })

    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call({:partition_link, node_a, node_b}, _from, state) do
    edge = normalize_link({node_a, node_b})
    new_state = %{state | blocked_links: MapSet.put(state.blocked_links, edge)}

    Telemetry.emit([:cluster, :partitioned], %{count: 1}, %{
      session_id: state.session_id,
      link: edge
    })

    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call({:heal_link, node_a, node_b}, _from, state) do
    edge = normalize_link({node_a, node_b})
    new_state = %{state | blocked_links: MapSet.delete(state.blocked_links, edge)}
    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call(:heal_all, _from, state) do
    new_state = %{
      state
      | partitioned_nodes: MapSet.new(),
        blocked_links: MapSet.new(),
        drop_rate: 0.0
    }

    Telemetry.emit([:cluster, :healed], %{count: 1}, %{session_id: state.session_id})
    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call({:reset_links, raw_links}, _from, state) do
    links =
      raw_links
      |> Enum.map(&normalize_link/1)
      |> MapSet.new()

    new_state = %{
      state
      | links: links,
        partitioned_nodes: MapSet.new(),
        blocked_links: MapSet.new(),
        drop_rate: 0.0,
        in_flight: []
    }

    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call({:set_drop_rate, rate}, _from, state) do
    {:reply, :ok, %{state | drop_rate: rate}}
  end

  @impl true
  def handle_call({:set_seed, seed}, _from, state) do
    rand_state = :rand.seed_s(:exsss, {seed, seed + 1, seed + 2})
    {:reply, :ok, %{state | rand_state: rand_state}}
  end

  @impl true
  def handle_call({:set_delivery_mode, mode}, _from, state) do
    {:reply, :ok, %{state | delivery_mode: mode}}
  end

  @impl true
  def handle_call({:enqueue_message, message}, _from, state) do
    id = state.next_msg_id
    item = Map.put(message, :id, id)
    new_state = %{state | next_msg_id: id + 1, in_flight: state.in_flight ++ [item]}
    {:reply, {:ok, id}, new_state}
  end

  @impl true
  def handle_call(:pop_message, _from, state) do
    case state.in_flight do
      [] -> {:reply, :empty, state}
      [head | tail] -> {:reply, {:ok, head}, %{state | in_flight: tail}}
    end
  end

  @impl true
  def handle_call(:status, _from, state) do
    summary = %{
      links: state.links |> MapSet.to_list() |> Enum.sort(),
      partitioned_nodes: state.partitioned_nodes |> MapSet.to_list() |> Enum.sort(),
      blocked_links: state.blocked_links |> MapSet.to_list() |> Enum.sort(),
      drop_rate: state.drop_rate,
      delivery_mode: state.delivery_mode,
      in_flight: state.in_flight,
      in_flight_count: length(state.in_flight)
    }

    {:reply, summary, state}
  end

  defp normalize_link({a, b}) when a <= b, do: {a, b}
  defp normalize_link({a, b}), do: {b, a}
end
