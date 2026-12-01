defmodule Persona.Core.LearnerProfileServerTest do
  use ExUnit.Case, async: true

  alias Persona.Core.LearnerProfileServer
  alias Persona.MBSE.LearnerProfile

  test "updates sensory preferences, theme, and invariant mastery under LearnerSupervisor" do
    learner_id = "learner-#{System.unique_integer([:positive])}"
    profile = LearnerProfile.new(id: learner_id, special_interest: :visual_art)

    {:ok, pid} =
      DynamicSupervisor.start_child(
        Persona.Core.LearnerSupervisor,
        {LearnerProfileServer, profile}
      )

    on_exit(fn ->
      if Process.alive?(pid) do
        DynamicSupervisor.terminate_child(Persona.Core.LearnerSupervisor, pid)
      end
    end)

    assert LearnerProfileServer.get_profile(learner_id).preferred_theme == :visual_gallery

    {:ok, updated} = LearnerProfileServer.update_sensory(learner_id, %{high_contrast: true})
    assert updated.sensory.high_contrast

    {:ok, switched} = LearnerProfileServer.switch_theme(learner_id, :rural_outage)
    assert switched.preferred_theme == :rural_outage

    {:ok, mastered} = LearnerProfileServer.record_mastery(learner_id, :fault_tolerance)
    assert MapSet.member?(mastered.mastered_invariants, :fault_tolerance)
  end
end
