defmodule Persona.Application do
  @moduledoc """
  Root OTP application supervision tree for PERSONA.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Persona.Telemetry,
      {Phoenix.PubSub, name: Persona.PubSub},
      {Registry, keys: :unique, name: Persona.Registry},
      %{id: Persona.PG, start: {:pg, :start_link, [Persona.PG]}},
      Persona.Storage.ProfileStore,
      Persona.Storage.TelemetryExporter,
      {DynamicSupervisor, strategy: :one_for_one, name: Persona.Core.LearnerSupervisor},
      {DynamicSupervisor, strategy: :one_for_one, name: Persona.Core.SessionSupervisor},
      PersonaWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Persona.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    PersonaWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
