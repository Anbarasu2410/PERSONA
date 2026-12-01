defmodule Persona.Core.AdvancedFaultsTest do
  use ExUnit.Case, async: true

  alias Persona.Core.{ClusterBus, DistributedAdapter, GameSession, SessionManager}
  alias Persona.MBSE.LearnerProfile

  test "supports link-level partitioning, stepped message delivery, and deterministic seeding" do
    profile = LearnerProfile.new(preferred_theme: :visual_gallery)
    {:ok, session_id, _pid} = SessionManager.start_session(profile)
    on_exit(fn -> SessionManager.stop_session(session_id) end)

    # Seeded packet loss determinism
    :ok = ClusterBus.set_seed(session_id, 999)
    :ok = ClusterBus.set_drop_rate(session_id, 0.5)
    seq1 = Enum.map(1..8, fn _ -> ClusterBus.can_deliver?(session_id, "north-wing", "atrium") end)

    :ok = ClusterBus.set_seed(session_id, 999)
    seq2 = Enum.map(1..8, fn _ -> ClusterBus.can_deliver?(session_id, "north-wing", "atrium") end)
    assert seq1 == seq2
    :ok = ClusterBus.set_drop_rate(session_id, 0.0)

    # Link-level partition and stepped message delivery
    {:ok, _} = GameSession.partition_link(session_id, "north-wing", "east-studio")
    {:ok, _} = GameSession.set_delivery_mode(session_id, :stepped)

    {:ok, after_write} =
      GameSession.write_state(session_id, "north-wing", "featured_canvas", "Stepped Canvas")

    assert after_write.bus.in_flight_count == 2

    {:ok, after_step1} = GameSession.step_message(session_id)
    assert after_step1.bus.in_flight_count == 1

    {:ok, after_drain} = GameSession.deliver_all_messages(session_id)
    assert after_drain.bus.in_flight_count == 0

    east_node = Enum.find(after_drain.nodes, &(&1.node_id == "east-studio"))
    assert east_node.plain_store["featured_canvas"] != "Stepped Canvas"

    {:ok, _} = GameSession.heal_link(session_id, "north-wing", "east-studio")
    {:ok, reconciled} = GameSession.reconcile_cluster(session_id)
    assert reconciled.converged?
  end

  test "detects concurrent split-brain conflicts and allows explicit resolution" do
    profile = LearnerProfile.new(preferred_theme: :rural_outage)
    {:ok, session_id, _pid} = SessionManager.start_session(profile)
    on_exit(fn -> SessionManager.stop_session(session_id) end)

    {:ok, _} = GameSession.partition_node(session_id, "denali-outpost")

    {:ok, _} =
      GameSession.write_state(session_id, "fairbanks-hub", "primary_feeder", "Hydro Line B")

    {:ok, _} =
      GameSession.write_state(session_id, "denali-outpost", "primary_feeder", "Diesel Backup")

    {:ok, _} = GameSession.heal_partitions(session_id)
    {:ok, synced} = GameSession.reconcile_cluster(session_id)

    assert Map.has_key?(synced.conflicts, "primary_feeder")
    candidates = synced.conflicts["primary_feeder"]
    assert Enum.any?(candidates, &(&1.value == "Hydro Line B"))
    assert Enum.any?(candidates, &(&1.value == "Diesel Backup"))

    {:ok, resolved} = GameSession.resolve_conflict(session_id, "primary_feeder", "Hydro Line B")
    assert resolved.conflicts == %{}
    assert resolved.converged?
    assert Enum.all?(resolved.nodes, &(&1.plain_store["primary_feeder"] == "Hydro Line B"))
  end

  test "runs reproducible storm_cascade fault script and reports BEAM cluster mode" do
    profile = LearnerProfile.new(preferred_theme: :coral_reef)
    {:ok, session_id, _pid} = SessionManager.start_session(profile)
    on_exit(fn -> SessionManager.stop_session(session_id) end)

    {:ok, storm_snap} = GameSession.run_fault_script(session_id, :storm_cascade)
    assert :network_partition in storm_snap.completed_quests
    assert :fault_tolerance in storm_snap.completed_quests
    assert storm_snap.bus.partitioned_nodes != []

    info = DistributedAdapter.cluster_info()
    assert info.mode in [:standalone, :clustered]
    assert is_atom(info.self)
  end
end
