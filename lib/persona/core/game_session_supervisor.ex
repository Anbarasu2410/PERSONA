defmodule Persona.Core.GameSessionSupervisor do
  @moduledoc """
  Per-session OTP supervisor isolating a single game's `DynamicSupervisor` of
  simulated nodes, its `ClusterBus`, and its `GameSession` coordinator.
  """

  use Supervisor, restart: :temporary

  alias Persona.Core.{ClusterBus, GameSession}

  @doc """
  Starts the supervision tree for an individual game session.
  """
  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    Supervisor.start_link(__MODULE__, opts, name: via(session_id))
  end

  @doc """
  Registry via-tuple for a `GameSessionSupervisor`.
  """
  @spec via(String.t()) :: {:via, Registry, {Persona.Registry, {:session_sup, String.t()}}}
  def via(session_id), do: {:via, Registry, {Persona.Registry, {:session_sup, session_id}}}

  @doc """
  Registry via-tuple for the session's `DynamicSupervisor` of `SimNode` actors.
  """
  @spec node_sup_via(String.t()) :: {:via, Registry, {Persona.Registry, {:node_sup, String.t()}}}
  def node_sup_via(session_id), do: {:via, Registry, {Persona.Registry, {:node_sup, session_id}}}

  @impl true
  def init(opts) do
    session_id = Keyword.fetch!(opts, :session_id)
    profile = Keyword.fetch!(opts, :profile)
    spec = Keyword.fetch!(opts, :spec)
    node_sup = node_sup_via(session_id)

    children = [
      {DynamicSupervisor, strategy: :one_for_one, name: node_sup},
      {ClusterBus, session_id: session_id, links: spec.topology.links},
      {GameSession, session_id: session_id, profile: profile, spec: spec, node_sup: node_sup}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
