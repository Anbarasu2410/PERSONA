defmodule Persona.Core.LearnerProfileServer do
  @moduledoc """
  Supervised GenServer managing an individual learner's multi-dimensional
  profile, accessibility preferences, theme selection, and mastered invariants.
  """

  use GenServer, restart: :transient

  alias Persona.MBSE.{Invariants, LearnerProfile}
  alias Persona.Storage.ProfileStore

  @type id :: String.t()

  @doc """
  Returns the Registry via-tuple for a learner profile actor.
  """
  @spec via(id()) :: {:via, Registry, {Persona.Registry, {:learner, id()}}}
  def via(learner_id), do: {:via, Registry, {Persona.Registry, {:learner, learner_id}}}

  @doc """
  Starts a `LearnerProfileServer` under `Persona.Core.LearnerSupervisor` or directly.
  """
  @spec start_link(LearnerProfile.t() | keyword()) :: GenServer.on_start()
  def start_link(%LearnerProfile{} = profile) do
    GenServer.start_link(__MODULE__, profile, name: via(profile.id))
  end

  def start_link(opts) when is_list(opts) do
    profile = Keyword.get_lazy(opts, :profile, fn -> LearnerProfile.new(opts) end)
    start_link(profile)
  end

  @doc """
  Fetches the current `LearnerProfile` struct.
  """
  @spec get_profile(id()) :: LearnerProfile.t()
  def get_profile(learner_id) do
    GenServer.call(via(learner_id), :get_profile)
  end

  @doc """
  Updates sensory/accessibility settings (e.g. `high_contrast`, `reduced_motion`, `show_hints`).
  """
  @spec update_sensory(id(), map()) :: {:ok, LearnerProfile.t()}
  def update_sensory(learner_id, sensory_updates) when is_map(sensory_updates) do
    GenServer.call(via(learner_id), {:update_sensory, sensory_updates})
  end

  @doc """
  Switches the learner's active SPL theme.
  """
  @spec switch_theme(id(), atom()) :: {:ok, LearnerProfile.t()}
  def switch_theme(learner_id, theme_id) when is_atom(theme_id) do
    GenServer.call(via(learner_id), {:switch_theme, theme_id})
  end

  @doc """
  Records mastery of a distributed-systems invariant.
  """
  @spec record_mastery(id(), Invariants.t()) :: {:ok, LearnerProfile.t()}
  def record_mastery(learner_id, invariant) do
    GenServer.call(via(learner_id), {:record_mastery, invariant})
  end

  @impl true
  def init(%LearnerProfile{} = profile) do
    {:ok, profile}
  end

  @impl true
  def handle_call(:get_profile, _from, profile) do
    {:reply, profile, profile}
  end

  @impl true
  def handle_call({:update_sensory, updates}, _from, profile) do
    updated = %{profile | sensory: Map.merge(profile.sensory, updates)}
    maybe_persist(updated)
    {:reply, {:ok, updated}, updated}
  end

  @impl true
  def handle_call({:switch_theme, theme_id}, _from, profile) do
    updated = %{profile | preferred_theme: theme_id}
    maybe_persist(updated)
    {:reply, {:ok, updated}, updated}
  end

  @impl true
  def handle_call({:record_mastery, invariant}, _from, profile) do
    updated =
      if Invariants.valid?(invariant) do
        %{profile | mastered_invariants: MapSet.put(profile.mastered_invariants, invariant)}
      else
        profile
      end

    maybe_persist(updated)
    {:reply, {:ok, updated}, updated}
  end

  defp maybe_persist(profile) do
    if Process.whereis(ProfileStore) do
      ProfileStore.save_profile(profile)
    end
  end
end
