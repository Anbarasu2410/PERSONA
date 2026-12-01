defmodule Persona.MBSE.ScenarioPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Persona.Core.{GameSession, SessionManager}
  alias Persona.MBSE.{Invariants, LearnerProfile, ScenarioSpec, SILoop}

  property "SILoop always produces a valid ScenarioSpec across arbitrary learner profiles" do
    check all interest <- member_of([:visual_art, :community_resilience, :music, :robotics]),
              theme <- member_of([:visual_gallery, :rural_outage]),
              high_contrast <- boolean(),
              reduced_motion <- boolean(),
              show_hints <- boolean(),
              max_runs: 25 do
      profile =
        LearnerProfile.new(
          special_interest: interest,
          preferred_theme: theme,
          sensory: %{
            high_contrast: high_contrast,
            reduced_motion: reduced_motion,
            show_hints: show_hints
          }
        )

      assert {:ok, spec, _report} = SILoop.run(profile)
      assert :ok == ScenarioSpec.validate(spec)
      assert spec.theme_id == theme
      assert Enum.all?(Invariants.all(), &(&1 in spec.learning_invariants))
    end
  end

  property "clusters always converge after healing partitions and reconciling across write sequences" do
    check all theme <- member_of([:visual_gallery, :rural_outage]),
              updates <-
                list_of(
                  tuple({
                    member_of(["k1", "k2", "k3"]),
                    string(:alphanumeric, min_length: 1, max_length: 12)
                  }),
                  min_length: 1,
                  max_length: 5
                ),
              max_runs: 15 do
      profile = LearnerProfile.new(preferred_theme: theme)
      {:ok, session_id, _pid} = SessionManager.start_session(profile)

      try do
        snap = GameSession.state_snapshot(session_id)
        [first_node, second_node | _] = Enum.map(snap.nodes, & &1.node_id)

        {:ok, _} = GameSession.partition_node(session_id, second_node)

        Enum.each(updates, fn {k, v} ->
          {:ok, _} = GameSession.write_state(session_id, first_node, k, v)
        end)

        {:ok, _} = GameSession.heal_partitions(session_id)
        {:ok, final_snap} = GameSession.reconcile_cluster(session_id)

        assert final_snap.converged?
        assert final_snap.cluster_available?
      after
        SessionManager.stop_session(session_id)
      end
    end
  end
end
