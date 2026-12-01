defmodule Persona.Core.SessionManager do
  @moduledoc """
  Public entry point for starting and stopping supervised learner profiles and
  game sessions through the bounded MBSE/SPL `SILoop`.
  """

  alias Persona.Core.{GameSessionSupervisor, LearnerProfileServer}
  alias Persona.MBSE.{LearnerProfile, SILoop}

  @doc """
  Synthesizes a verified `ScenarioSpec` via `SILoop` for `profile` and starts a
  supervised `GameSessionSupervisor` under `Persona.Core.SessionSupervisor`.
  """
  @spec start_session(LearnerProfile.t(), keyword()) ::
          {:ok, String.t(), pid()} | {:error, term()}
  def start_session(%LearnerProfile{} = profile, opts \\ []) do
    session_id = Keyword.get(opts, :session_id, "session-#{System.unique_integer([:positive])}")
    ensure_learner_started(profile)

    case SILoop.run(profile, opts) do
      {:ok, spec, _report} ->
        child_opts = [session_id: session_id, profile: profile, spec: spec]

        case DynamicSupervisor.start_child(
               Persona.Core.SessionSupervisor,
               {GameSessionSupervisor, child_opts}
             ) do
          {:ok, pid} -> {:ok, session_id, pid}
          {:error, {:already_started, pid}} -> {:ok, session_id, pid}
          {:error, reason} -> {:error, reason}
        end

      {:error, reason, _report} ->
        {:error, reason}
    end
  end

  @doc """
  Cleanly terminates an active game session and its supervised node cluster.
  """
  @spec stop_session(String.t()) :: :ok | {:error, :not_found}
  def stop_session(session_id) do
    case Registry.lookup(Persona.Registry, {:session_sup, session_id}) do
      [{pid, _}] ->
        DynamicSupervisor.terminate_child(Persona.Core.SessionSupervisor, pid)

      [] ->
        {:error, :not_found}
    end
  end

  defp ensure_learner_started(%LearnerProfile{} = profile) do
    case Registry.lookup(Persona.Registry, {:learner, profile.id}) do
      [{_pid, _}] ->
        :ok

      [] ->
        DynamicSupervisor.start_child(
          Persona.Core.LearnerSupervisor,
          {LearnerProfileServer, profile}
        )

        :ok
    end
  end
end
