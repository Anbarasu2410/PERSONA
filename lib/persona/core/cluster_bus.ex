defmodule Persona.Core.ClusterBus do
  @moduledoc """
  Simulated network fabric GenServer for a PERSONA game session.

  Enforces network partitions, link-level disconnects, and deterministic or
  probabilistic packet drops between `Persona.Core.SimNode` actors.
  """

  use GenServer

  alias Persona.Telemetry

  defstruct session_id: nil,
            links: MapSet.new(),
            partitioned_nodes: MapSet.new(),
            blocked_links: MapSet.new(),
            drop_rate: 0.0

  @type session_id :: String.t()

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
  Heals all active node and link partitions in the session.
  """
  @spec heal_all(session_id()) :: :ok
  def heal_all(session_id) do
    GenServer.call(via(session_id), :heal_all)
  end

  @doc """
  Replaces the active topology links and resets all partitions (used when switching themes).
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
  Returns the current partition and drop-rate state.
  """
  @spec status(session_id()) :: map()
  def status(session_id) do
    GenServer.call(via(session_id), :status)
  end

  @impl true
  def init(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    raw_links = Keyword.get(opts, :links, [])

    links =
      raw_links
      |> Enum.map(&normalize_link/1)
      |> MapSet.new()

    {:ok, %__MODULE__{session_id: session_id, links: links}}
  end

  @impl true
  def handle_call({:can_deliver?, from_node, to_node}, _from, state) do
    edge = normalize_link({from_node, to_node})

    reply =
      cond do
        from_node == to_node ->
          :ok

        MapSet.member?(state.partitioned_nodes, from_node) or
            MapSet.member?(state.partitioned_nodes, to_node) ->
          {:dropped, :partitioned}

        MapSet.member?(state.blocked_links, edge) ->
          {:dropped, :partitioned}

        not MapSet.member?(state.links, edge) ->
          {:dropped, :no_link}

        state.drop_rate > 0.0 and :rand.uniform() <= state.drop_rate ->
          {:dropped, :packet_loss}

        true ->
          :ok
      end

    {:reply, reply, state}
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
        drop_rate: 0.0
    }

    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call({:set_drop_rate, rate}, _from, state) do
    {:reply, :ok, %{state | drop_rate: rate}}
  end

  @impl true
  def handle_call(:status, _from, state) do
    summary = %{
      partitioned_nodes: state.partitioned_nodes |> MapSet.to_list() |> Enum.sort(),
      blocked_links: state.blocked_links |> MapSet.to_list() |> Enum.sort(),
      drop_rate: state.drop_rate
    }

    {:reply, summary, state}
  end

  defp normalize_link({a, b}) when a <= b, do: {a, b}
  defp normalize_link({a, b}), do: {b, a}
end
