defmodule Persona.Storage.ProfileStore do
  @moduledoc """
  DETS-backed persistence store for `Persona.MBSE.LearnerProfile` structs.

  Allows learner sensory preferences, theme choices, and invariant mastery to
  persist across BEAM restarts with zero external database dependencies.
  """

  use GenServer

  alias Persona.MBSE.LearnerProfile

  @table_name :persona_profiles

  @doc """
  Starts the `ProfileStore` GenServer and opens the configured DETS file.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Persists a `LearnerProfile` by its `id`.
  """
  @spec save_profile(LearnerProfile.t()) :: :ok | {:error, term()}
  def save_profile(%LearnerProfile{} = profile) do
    GenServer.call(__MODULE__, {:save, profile})
  end

  @doc """
  Loads a persisted `LearnerProfile` by `id`, or returns `:not_found`.
  """
  @spec get_profile(String.t()) :: {:ok, LearnerProfile.t()} | :not_found
  def get_profile(learner_id) when is_binary(learner_id) do
    GenServer.call(__MODULE__, {:get, learner_id})
  end

  @doc """
  Lists all persisted learner profiles.
  """
  @spec list_profiles() :: [LearnerProfile.t()]
  def list_profiles do
    GenServer.call(__MODULE__, :list)
  end

  @impl true
  def init(opts) do
    file_path =
      Keyword.get_lazy(opts, :file, fn ->
        Application.get_env(:persona, :profile_store_file, "priv/data/profiles.dets")
      end)

    file_path |> Path.dirname() |> File.mkdir_p!()
    {:ok, table} = :dets.open_file(@table_name, file: String.to_charlist(file_path), type: :set)
    {:ok, %{table: table, file_path: file_path}}
  end

  @impl true
  def handle_call({:save, %LearnerProfile{} = profile}, _from, state) do
    result = :dets.insert(state.table, {profile.id, profile})
    :dets.sync(state.table)
    {:reply, result, state}
  end

  @impl true
  def handle_call({:get, learner_id}, _from, state) do
    reply =
      case :dets.lookup(state.table, learner_id) do
        [{^learner_id, %LearnerProfile{} = profile}] -> {:ok, profile}
        [] -> :not_found
      end

    {:reply, reply, state}
  end

  @impl true
  def handle_call(:list, _from, state) do
    profiles =
      :dets.foldl(
        fn {_id, profile}, acc -> [profile | acc] end,
        [],
        state.table
      )

    {:reply, profiles, state}
  end

  @impl true
  def terminate(_reason, state) do
    :dets.close(state.table)
    :ok
  end
end
