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
    base = ThemeCatalog.get_scenario(profile.preferred_theme)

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
end
