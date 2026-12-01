defmodule Persona.MBSE.SILoopTest do
  use ExUnit.Case, async: true

  alias Persona.MBSE.{Invariants, LearnerProfile, ScenarioGenerator, ScenarioSpec, SILoop, ThemeCatalog}

  defmodule RefiningMockGenerator do
    @behaviour ScenarioGenerator

    @impl true
    def generate(profile, invariants, _feedback, 1) do
      base = ThemeCatalog.get_scenario(profile.preferred_theme)
      # Deliberately return an invalid disconnected graph on attempt 1
      broken = %ScenarioSpec{
        base
        | learning_invariants: invariants,
          topology: %{nodes: base.topology.nodes, links: []}
      }

      {:ok, broken}
    end

    def generate(profile, invariants, feedback, _attempt) when feedback != [] do
      # Incorporate feedback on attempt 2 to produce a valid connected spec
      base = ThemeCatalog.get_scenario(profile.preferred_theme)
      {:ok, %ScenarioSpec{base | learning_invariants: invariants}}
    end
  end

  defmodule AlwaysBrokenGenerator do
    @behaviour ScenarioGenerator

    @impl true
    def generate(profile, _invariants, _feedback, _attempt) do
      base = ThemeCatalog.get_scenario(profile.preferred_theme)
      {:ok, %ScenarioSpec{base | quests: [], accessibility_profile: %{}}}
    end
  end

  test "succeeds in 1 iteration using DeterministicGenerator" do
    profile = LearnerProfile.new(special_interest: :community_resilience)
    assert {:ok, spec, report} = SILoop.run(profile)
    assert spec.theme_id == :rural_outage
    assert report.attempts == 1
    assert :ok == ScenarioSpec.validate(spec)
  end

  test "refines an initially invalid scenario using deterministic diagnostics" do
    profile = LearnerProfile.new(special_interest: :visual_art)

    assert {:ok, spec, report} =
             SILoop.run(profile, generator: RefiningMockGenerator, max_iterations: 3)

    assert report.attempts == 2
    assert [%{attempt: 1, status: :error}, %{attempt: 2, status: :ok}] = report.history
    assert :ok == SILoop.verify_candidate(spec, Invariants.all())
  end

  test "halts cleanly when max_iterations bound is exceeded" do
    profile = LearnerProfile.new()

    assert {:error, :max_iterations_exceeded, report} =
             SILoop.run(profile, generator: AlwaysBrokenGenerator, max_iterations: 2)

    assert report.attempts == 2
    assert length(report.history) == 2
    assert report.last_errors != []
  end
end
