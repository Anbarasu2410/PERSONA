defmodule Persona.Telemetry do
  @moduledoc """
  Telemetry supervisor and domain event emitters for PERSONA's OTP runtime.
  """

  use Supervisor
  import Telemetry.Metrics

  @doc """
  Starts the telemetry supervisor.
  """
  @spec start_link(term()) :: Supervisor.on_start()
  def start_link(arg) do
    Supervisor.start_link(__MODULE__, arg, name: __MODULE__)
  end

  @impl true
  def init(_arg) do
    children = [
      {:telemetry_poller, measurements: periodic_measurements(), period: 10_000}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  @doc """
  Emits a structured PERSONA telemetry event.
  """
  @spec emit([atom()], map(), map()) :: :ok
  def emit(event_suffix, measurements \\ %{count: 1}, metadata \\ %{})
      when is_list(event_suffix) do
    :telemetry.execute([:persona | event_suffix], measurements, metadata)
  end

  @doc """
  Returns Telemetry.Metrics definitions for cluster and learning observability.
  """
  @spec metrics() :: [Telemetry.Metrics.t()]
  def metrics do
    [
      counter("persona.node.replicated.count", tags: [:session_id, :node_id]),
      counter("persona.node.crashed.count", tags: [:session_id, :node_id]),
      counter("persona.node.recovered.count", tags: [:session_id, :node_id]),
      counter("persona.cluster.partitioned.count", tags: [:session_id]),
      counter("persona.cluster.reconciled.count", tags: [:session_id]),
      counter("persona.session.quest_completed.count", tags: [:session_id, :invariant])
    ]
  end

  defp periodic_measurements do
    []
  end
end
