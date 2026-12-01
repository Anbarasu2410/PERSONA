defmodule Persona.MBSE.SchemaLoader do
  @moduledoc """
  Declarative JSON MBSE/SPL scenario parser and serializer.

  Allows educators and external SI pipelines to author, import, and export
  `Persona.MBSE.ScenarioSpec` definitions without modifying Elixir source code.
  """

  alias Persona.MBSE.{Invariants, ScenarioSpec}

  @known_invariants %{
    "message_passing" => :message_passing,
    "fault_tolerance" => :fault_tolerance,
    "network_partition" => :network_partition,
    "state_reconciliation" => :state_reconciliation
  }

  @known_actions %{
    "replicate_write" => :replicate_write,
    "crash_and_recover" => :crash_and_recover,
    "partition_and_diverge" => :partition_and_diverge,
    "heal_and_reconcile" => :heal_and_reconcile
  }

  @known_roles %{
    "primary" => :primary,
    "replica" => :replica
  }

  @known_themes %{
    "visual_gallery" => :visual_gallery,
    "rural_outage" => :rural_outage,
    "coral_reef" => :coral_reef,
    "custom" => :custom
  }

  @doc """
  Loads and validates a declarative JSON scenario file from disk.
  """
  @spec load_file(Path.t()) :: {:ok, ScenarioSpec.t()} | {:error, term()}
  def load_file(path) do
    with {:ok, raw} <- File.read(path),
         {:ok, spec} <- from_json(raw),
         :ok <- ScenarioSpec.validate(spec) do
      {:ok, spec}
    end
  end

  @doc """
  Parses a JSON string into a `ScenarioSpec` struct.
  """
  @spec from_json(String.t()) :: {:ok, ScenarioSpec.t()} | {:error, term()}
  def from_json(json) when is_binary(json) do
    case Jason.decode(json) do
      {:ok, map} when is_map(map) -> decode_map(map)
      {:ok, _other} -> {:error, :expected_json_object}
      {:error, reason} -> {:error, {:invalid_json, reason}}
    end
  end

  @doc """
  Serializes a `ScenarioSpec` struct to formatted JSON.
  """
  @spec to_json(ScenarioSpec.t()) :: String.t()
  def to_json(%ScenarioSpec{} = spec) do
    payload = %{
      id: spec.id,
      version: spec.version,
      theme_id: Atom.to_string(spec.theme_id),
      title: spec.title,
      summary: spec.summary,
      learning_invariants: Enum.map(spec.learning_invariants, &Atom.to_string/1),
      accessibility_profile: spec.accessibility_profile,
      topology: %{
        nodes:
          Enum.map(spec.topology.nodes, fn node ->
            %{id: node.id, label: node.label, role: Atom.to_string(node.role)}
          end),
        links: Enum.map(spec.topology.links, fn {a, b} -> [a, b] end)
      },
      initial_state: spec.initial_state,
      domain_mapping: spec.domain_mapping,
      quests:
        Enum.map(spec.quests, fn q ->
          %{
            id: q.id,
            invariant: Atom.to_string(q.invariant),
            action: Atom.to_string(q.action),
            prompt: q.prompt,
            hint: q.hint
          }
        end)
    }

    Jason.encode!(payload, pretty: true)
  end

  @doc """
  Lists scenario JSON files available in `priv/scenarios`.
  """
  @spec list_builtin_files() :: [Path.t()]
  def list_builtin_files do
    dir = Application.app_dir(:persona, "priv/scenarios")

    if File.dir?(dir) do
      Path.wildcard(Path.join(dir, "*.json")) |> Enum.sort()
    else
      Path.wildcard("priv/scenarios/*.json") |> Enum.sort()
    end
  end

  defp decode_map(map) do
    spec = %ScenarioSpec{
      id: Map.get(map, "id", ""),
      version: Map.get(map, "version", "1.0.0"),
      theme_id: Map.get(@known_themes, Map.get(map, "theme_id"), :custom),
      title: Map.get(map, "title", ""),
      summary: Map.get(map, "summary", ""),
      learning_invariants: decode_invariants(Map.get(map, "learning_invariants", [])),
      accessibility_profile: decode_accessibility(Map.get(map, "accessibility_profile", %{})),
      topology: decode_topology(Map.get(map, "topology", %{})),
      initial_state: Map.get(map, "initial_state", %{}),
      domain_mapping: decode_domain_mapping(Map.get(map, "domain_mapping", %{})),
      quests: decode_quests(Map.get(map, "quests", []))
    }

    {:ok, spec}
  end

  defp decode_invariants(list) when is_list(list) do
    list
    |> Enum.map(&Map.get(@known_invariants, &1))
    |> Enum.reject(&is_nil/1)
  end

  defp decode_invariants(_), do: []

  defp decode_accessibility(map) when is_map(map) do
    %{
      high_contrast_supported: Map.get(map, "high_contrast_supported", false) == true,
      reduced_motion_supported: Map.get(map, "reduced_motion_supported", false) == true,
      screen_reader_labels: Map.get(map, "screen_reader_labels", false) == true,
      plain_language_summaries: Map.get(map, "plain_language_summaries", true) == true
    }
  end

  defp decode_accessibility(_), do: %{}

  defp decode_topology(map) when is_map(map) do
    nodes =
      map
      |> Map.get("nodes", [])
      |> Enum.map(fn n ->
        %{
          id: Map.get(n, "id", ""),
          label: Map.get(n, "label", ""),
          role: Map.get(@known_roles, Map.get(n, "role"), :replica)
        }
      end)

    links =
      map
      |> Map.get("links", [])
      |> Enum.flat_map(fn
        [a, b] when is_binary(a) and is_binary(b) -> [{a, b}]
        _ -> []
      end)

    %{nodes: nodes, links: links}
  end

  defp decode_topology(_), do: %{nodes: [], links: []}

  defp decode_domain_mapping(map) when is_map(map) do
    %{
      node_label: Map.get(map, "node_label", ""),
      state_label: Map.get(map, "state_label", ""),
      key_label: Map.get(map, "key_label", ""),
      value_label: Map.get(map, "value_label", ""),
      partition_label: Map.get(map, "partition_label", ""),
      crash_label: Map.get(map, "crash_label", ""),
      reconcile_label: Map.get(map, "reconcile_label", "")
    }
  end

  defp decode_domain_mapping(_), do: %{}

  defp decode_quests(list) when is_list(list) do
    Enum.flat_map(list, fn q ->
      inv = Map.get(@known_invariants, Map.get(q, "invariant"))
      act = Map.get(@known_actions, Map.get(q, "action"))

      if Invariants.valid?(inv) and not is_nil(act) do
        [
          %{
            id: Map.get(q, "id", "q-#{inv}"),
            invariant: inv,
            action: act,
            prompt: Map.get(q, "prompt", ""),
            hint: Map.get(q, "hint", "")
          }
        ]
      else
        []
      end
    end)
  end

  defp decode_quests(_), do: []
end
