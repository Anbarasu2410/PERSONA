defmodule Persona.MBSE.ScenarioSpec do
  @moduledoc """
  Declarative Model-Based Systems Engineering (MBSE) and Software Product Line
  (SPL) scenario specification.

  Separates invariant distributed-systems structure (topology, initial state,
  fault quests, and invariant gates) from learner-specific domain terminology
  and accessibility metadata.
  """

  alias Persona.MBSE.Invariants

  @type node_spec :: %{
          id: String.t(),
          label: String.t(),
          role: :primary | :replica
        }

  @type quest_spec :: %{
          id: String.t(),
          invariant: Invariants.t(),
          action: :replicate_write | :crash_and_recover | :partition_and_diverge | :heal_and_reconcile,
          prompt: String.t(),
          hint: String.t()
        }

  @type domain_mapping :: %{
          node_label: String.t(),
          state_label: String.t(),
          key_label: String.t(),
          value_label: String.t(),
          partition_label: String.t(),
          crash_label: String.t(),
          reconcile_label: String.t()
        }

  @type t :: %__MODULE__{
          id: String.t(),
          version: String.t(),
          theme_id: atom(),
          title: String.t(),
          summary: String.t(),
          learning_invariants: [Invariants.t()],
          accessibility_profile: map(),
          topology: %{nodes: [node_spec()], links: [{String.t(), String.t()}]},
          initial_state: %{optional(String.t()) => String.t()},
          domain_mapping: domain_mapping(),
          quests: [quest_spec()]
        }

  @required_mapping_keys [
    :node_label,
    :state_label,
    :key_label,
    :value_label,
    :partition_label,
    :crash_label,
    :reconcile_label
  ]

  @enforce_keys [
    :id,
    :version,
    :theme_id,
    :title,
    :summary,
    :learning_invariants,
    :accessibility_profile,
    :topology,
    :initial_state,
    :domain_mapping,
    :quests
  ]
  defstruct @enforce_keys

  @doc """
  Validates structural, topological, invariant, and accessibility guarantees
  for a `ScenarioSpec`.
  """
  @spec validate(t()) :: :ok | {:error, [String.t()]}
  def validate(%__MODULE__{} = spec) do
    errors =
      []
      |> validate_metadata(spec)
      |> validate_invariants(spec)
      |> validate_accessibility(spec)
      |> validate_domain_mapping(spec)
      |> validate_topology(spec)
      |> validate_quests(spec)
      |> Enum.reverse()

    case errors do
      [] -> :ok
      list -> {:error, list}
    end
  end

  defp validate_metadata(errors, spec) do
    errors
    |> check(is_binary(spec.id) and byte_size(String.trim(spec.id)) > 0, "id must be non-empty")
    |> check(
      is_binary(spec.title) and byte_size(String.trim(spec.title)) > 0,
      "title must be non-empty"
    )
    |> check(is_atom(spec.theme_id) and not is_nil(spec.theme_id), "theme_id must be an atom")
  end

  defp validate_invariants(errors, spec) do
    invs = spec.learning_invariants || []

    errors
    |> check(invs != [], "learning_invariants must include at least one invariant")
    |> check(
      Enum.all?(invs, &Invariants.valid?/1),
      "learning_invariants contains unknown invariant"
    )
  end

  defp validate_accessibility(errors, spec) do
    acc = spec.accessibility_profile || %{}

    errors
    |> check(
      Map.get(acc, :high_contrast_supported) == true,
      "accessibility_profile must enable high_contrast_supported"
    )
    |> check(
      Map.get(acc, :reduced_motion_supported) == true,
      "accessibility_profile must enable reduced_motion_supported"
    )
    |> check(
      Map.get(acc, :screen_reader_labels) == true,
      "accessibility_profile must enable screen_reader_labels"
    )
  end

  defp validate_domain_mapping(errors, spec) do
    mapping = spec.domain_mapping || %{}

    missing =
      Enum.filter(@required_mapping_keys, fn key ->
        val = Map.get(mapping, key)
        not (is_binary(val) and byte_size(String.trim(val)) > 0)
      end)

    check(
      errors,
      missing == [],
      "domain_mapping missing non-empty keys: #{inspect(missing)}"
    )
  end

  defp validate_topology(errors, spec) do
    nodes = get_in(spec.topology, [:nodes]) || []
    links = get_in(spec.topology, [:links]) || []
    node_ids = Enum.map(nodes, & &1.id)
    unique_ids = Enum.uniq(node_ids)

    errors =
      errors
      |> check(length(nodes) >= 2, "topology must contain at least 2 nodes")
      |> check(length(node_ids) == length(unique_ids), "topology node ids must be unique")
      |> check(
        Enum.all?(nodes, &(&1.role in [:primary, :replica])),
        "topology node roles must be :primary or :replica"
      )

    id_set = MapSet.new(unique_ids)

    links_valid =
      Enum.all?(links, fn
        {a, b} -> a != b and MapSet.member?(id_set, a) and MapSet.member?(id_set, b)
        _ -> false
      end)

    errors = check(errors, links_valid, "topology links must connect distinct valid nodes")

    if length(unique_ids) >= 2 and links_valid do
      check(errors, connected_graph?(unique_ids, links), "topology graph must be connected")
    else
      errors
    end
  end

  defp validate_quests(errors, spec) do
    quests = spec.quests || []
    declared_invs = MapSet.new(spec.learning_invariants || [])

    errors
    |> check(quests != [], "quests must not be empty")
    |> check(
      Enum.all?(quests, fn q ->
        Invariants.valid?(q.invariant) and MapSet.member?(declared_invs, q.invariant)
      end),
      "all quests must reference declared learning_invariants"
    )
  end

  defp connected_graph?([start | _] = node_ids, links) do
    adjacency =
      Enum.reduce(links, %{}, fn {a, b}, acc ->
        acc
        |> Map.update(a, [b], &[b | &1])
        |> Map.update(b, [a], &[a | &1])
      end)

    visited = bfs([start], MapSet.new([start]), adjacency)
    MapSet.size(visited) == length(node_ids)
  end

  defp bfs([], visited, _adjacency), do: visited

  defp bfs([current | rest], visited, adjacency) do
    neighbors =
      adjacency
      |> Map.get(current, [])
      |> Enum.reject(&MapSet.member?(visited, &1))

    new_visited = Enum.reduce(neighbors, visited, &MapSet.put(&2, &1))
    bfs(rest ++ neighbors, new_visited, adjacency)
  end

  defp check(errors, true, _message), do: errors
  defp check(errors, false, message), do: [message | errors]
end
