defmodule Persona.Core.GameSessionTest do
  use ExUnit.Case, async: true

  alias Persona.Core.{GameSession, SessionManager}
  alias Persona.MBSE.{Invariants, LearnerProfile}

  test "completes all four distributed-systems quests in visual_gallery theme" do
    profile = LearnerProfile.new(id: "gal-#{System.unique_integer([:positive])}", special_interest: :visual_art)
    {:ok, session_id, _pid} = SessionManager.start_session(profile)

    on_exit(fn -> SessionManager.stop_session(session_id) end)

    {:ok, snap1} = GameSession.write_state(session_id, "north-wing", "featured_canvas", "Glacier Ink")
    assert :message_passing in snap1.completed_quests
    assert snap1.converged?

    {:ok, snap2} = GameSession.crash_node(session_id, "east-studio")
    assert :fault_tolerance in snap2.completed_quests
    assert snap2.cluster_available?

    {:ok, snap3} = GameSession.partition_node(session_id, "east-studio")
    assert "east-studio" in snap3.bus.partitioned_nodes

    {:ok, snap4} = GameSession.write_state(session_id, "north-wing", "exhibit_palette", "Cedar & Slate")
    assert :network_partition in snap4.completed_quests
    refute snap4.converged?

    {:ok, _snap5} = GameSession.heal_partitions(session_id)
    {:ok, snap6} = GameSession.reconcile_cluster(session_id)
    assert :state_reconciliation in snap6.completed_quests
    assert snap6.converged?
    assert MapSet.size(snap6.completed_quests) == length(Invariants.all())
  end

  test "switches cleanly from visual_gallery to rural_outage preserving identical invariants" do
    profile = LearnerProfile.new(id: "sw-#{System.unique_integer([:positive])}", preferred_theme: :visual_gallery)
    {:ok, session_id, _pid} = SessionManager.start_session(profile)

    on_exit(fn -> SessionManager.stop_session(session_id) end)

    {:ok, switched} = GameSession.switch_theme(session_id, :rural_outage)
    assert switched.spec.theme_id == :rural_outage
    assert Enum.map(switched.nodes, & &1.node_id) == ["fairbanks-hub", "yukon-relay", "denali-outpost"]
    assert switched.spec.learning_invariants == Invariants.all()

    {:ok, after_write} =
      GameSession.write_state(session_id, "fairbanks-hub", "primary_feeder", "Solar Microgrid B")

    assert :message_passing in after_write.completed_quests
    assert after_write.converged?
  end
end
