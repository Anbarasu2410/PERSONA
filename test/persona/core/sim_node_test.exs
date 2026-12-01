defmodule Persona.Core.SimNodeTest do
  use ExUnit.Case, async: true

  alias Persona.Core.{ClusterBus, GameSessionSupervisor, SimNode}
  alias Persona.MBSE.{LearnerProfile, ThemeCatalog}

  setup do
    session_id = "sim-node-test-#{System.unique_integer([:positive])}"
    profile = LearnerProfile.new(id: "learner-#{session_id}", preferred_theme: :visual_gallery)
    spec = ThemeCatalog.get_scenario(:visual_gallery)

    {:ok, sup_pid} =
      DynamicSupervisor.start_child(
        Persona.Core.SessionSupervisor,
        {GameSessionSupervisor, session_id: session_id, profile: profile, spec: spec}
      )

    on_exit(fn ->
      if Process.alive?(sup_pid) do
        DynamicSupervisor.terminate_child(Persona.Core.SessionSupervisor, sup_pid)
      end
    end)

    %{session_id: session_id}
  end

  test "replicates writes with monotonic Lamport clocks across connected nodes", %{
    session_id: session_id
  } do
    {:ok, result} =
      SimNode.put_and_replicate(
        session_id,
        "north-wing",
        "featured_canvas",
        "Aurora Study",
        ["atrium", "east-studio"]
      )

    assert result.delivered == ["atrium", "east-studio"]
    assert result.dropped == []
    assert result.clock >= 2

    atrium = SimNode.snapshot(session_id, "atrium")
    assert atrium.plain_store["featured_canvas"] == "Aurora Study"
    assert atrium.clock > result.clock - 1
  end

  test "OTP supervisor restarts crashed SimNode with a new PID and emits telemetry", %{
    session_id: session_id
  } do
    handler_id = "sim-node-crash-#{session_id}"
    test_pid = self()

    :telemetry.attach_many(
      handler_id,
      [[:persona, :node, :crashed], [:persona, :node, :recovered]],
      fn event, _measurements, metadata, _config ->
        if metadata[:session_id] == session_id do
          send(test_pid, {:telemetry_event, event, metadata})
        end
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler_id) end)

    old_pid = SimNode.whereis(session_id, "east-studio")
    assert is_pid(old_pid)

    assert :ok = SimNode.crash(session_id, "east-studio")

    new_pid = wait_for_new_pid(session_id, "east-studio", old_pid, 100)
    assert is_pid(new_pid)
    assert new_pid != old_pid
    assert Process.alive?(new_pid)

    assert_receive {:telemetry_event, [:persona, :node, :crashed], %{node_id: "east-studio"}}
    assert_receive {:telemetry_event, [:persona, :node, :recovered], %{node_id: "east-studio"}}
  end

  test "partition blocks replication and sync_from_peers reconciles after healing", %{
    session_id: session_id
  } do
    :ok = ClusterBus.partition_node(session_id, "east-studio")

    {:ok, result} =
      SimNode.put_and_replicate(
        session_id,
        "north-wing",
        "exhibit_palette",
        "Indigo & Gold",
        ["atrium", "east-studio"]
      )

    assert "atrium" in result.delivered
    assert {"east-studio", :partitioned} in result.dropped

    assert SimNode.snapshot(session_id, "east-studio").plain_store["exhibit_palette"] !=
             "Indigo & Gold"

    :ok = ClusterBus.heal_all(session_id)

    {:ok, sync_res} =
      SimNode.sync_from_peers(session_id, "east-studio", ["north-wing", "atrium"])

    assert "north-wing" in sync_res.synced_from

    assert SimNode.snapshot(session_id, "east-studio").plain_store["exhibit_palette"] ==
             "Indigo & Gold"
  end

  defp wait_for_new_pid(_session_id, _node_id, _old_pid, 0), do: nil

  defp wait_for_new_pid(session_id, node_id, old_pid, attempts) do
    case SimNode.whereis(session_id, node_id) do
      pid when is_pid(pid) and pid != old_pid ->
        pid

      _ ->
        Process.sleep(5)
        wait_for_new_pid(session_id, node_id, old_pid, attempts - 1)
    end
  end
end
