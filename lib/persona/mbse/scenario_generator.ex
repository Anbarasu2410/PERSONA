defmodule Persona.MBSE.ScenarioGenerator do
  @moduledoc """
  Behaviour for bounded Super Intelligence (SI) scenario generators.

  Implementations synthesize a `ScenarioSpec` tailored to a `LearnerProfile`,
  target learning invariants, and structured refinement feedback from prior
  deterministic verification failures.
  """

  alias Persona.MBSE.{Invariants, LearnerProfile, ScenarioSpec}

  @callback generate(
              profile :: LearnerProfile.t(),
              invariants :: [Invariants.t()],
              feedback :: [String.t()],
              attempt :: pos_integer()
            ) :: {:ok, ScenarioSpec.t()} | {:error, term()}
end

defmodule Persona.MBSE.DeterministicGenerator do
  @moduledoc """
  Offline deterministic SPL scenario synthesizer implementing `ScenarioGenerator`.

  Ensures PERSONA works out-of-the-box without external LLM API keys while
  serving as the baseline implementation for bounded SI loop verification.
  """

  @behaviour Persona.MBSE.ScenarioGenerator

  alias Persona.MBSE.{Invariants, LearnerProfile, ScenarioSpec, ThemeCatalog}

  @impl true
  @spec generate(LearnerProfile.t(), [Invariants.t()], [String.t()], pos_integer()) ::
          {:ok, ScenarioSpec.t()}
  def generate(%LearnerProfile{} = profile, requested_invariants, _feedback, _attempt) do
    base =
      if profile.preferred_theme == :custom do
        synthesize_custom_interest_spec(profile.special_interest)
      else
        ThemeCatalog.get_scenario(profile.preferred_theme)
      end

    invariants =
      case requested_invariants do
        [] -> Invariants.all()
        list -> Enum.filter(list, &Invariants.valid?/1)
      end

    quests =
      Enum.filter(base.quests, fn quest ->
        quest.invariant in invariants
      end)

    spec = %ScenarioSpec{
      base
      | id: "#{base.id}-#{profile.id}",
        learning_invariants: invariants,
        quests: quests,
        accessibility_profile:
          Map.merge(base.accessibility_profile, %{
            learner_high_contrast: profile.sensory.high_contrast,
            learner_reduced_motion: profile.sensory.reduced_motion
          })
    }

    {:ok, spec}
  end

  defp synthesize_custom_interest_spec(interest) do
    raw = to_string(interest)

    label =
      raw
      |> String.replace(~r/[_-]+/, " ")
      |> String.split()
      |> Enum.map_join(" ", &String.capitalize/1)

    slug = raw |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "-") |> String.trim("-")
    template = ThemeCatalog.get_scenario(:visual_gallery)

    %ScenarioSpec{
      template
      | id: "spl-custom-#{slug}-v1",
        theme_id: :custom,
        title: "#{label} Network Studio",
        summary:
          "Explore distributed consensus, fault tolerance, and state reconciliation through a custom #{label} simulation.",
        topology: %{
          nodes: [
            %{id: "#{slug}-primary", label: "#{label} Core Node", role: :primary},
            %{id: "#{slug}-mirror", label: "#{label} Mirror A", role: :replica},
            %{id: "#{slug}-studio", label: "#{label} Studio B", role: :replica}
          ],
          links: [
            {"#{slug}-primary", "#{slug}-mirror"},
            {"#{slug}-mirror", "#{slug}-studio"},
            {"#{slug}-primary", "#{slug}-studio"}
          ]
        },
        initial_state: %{
          "active_project" => "#{label} Baseline",
          "sync_mode" => "Replicated"
        },
        domain_mapping: %{
          node_label: "#{label} Node",
          state_label: "#{label} State",
          key_label: "Attribute",
          value_label: "Value",
          partition_label: "Link Isolated",
          crash_label: "Process Reset",
          reconcile_label: "Sync #{label} Nodes"
        }
    }
  end
end
