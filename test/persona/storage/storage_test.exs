defmodule Persona.Storage.StorageTest do
  use ExUnit.Case, async: false

  alias Persona.MBSE.LearnerProfile
  alias Persona.Storage.{ProfileStore, TelemetryExporter}
  alias Persona.Telemetry

  test "ProfileStore persists and retrieves LearnerProfile records in DETS" do
    id = "persisted-#{System.unique_integer([:positive])}"

    profile =
      LearnerProfile.new(
        id: id,
        display_name: "Ada",
        special_interest: :coral_reef,
        preferred_theme: :coral_reef,
        sensory: %{high_contrast: true, wide_spacing: true}
      )

    assert :ok = ProfileStore.save_profile(profile)
    assert {:ok, loaded} = ProfileStore.get_profile(id)
    assert loaded.display_name == "Ada"
    assert loaded.sensory.high_contrast
    assert loaded.sensory.wide_spacing
    assert Enum.any?(ProfileStore.list_profiles(), &(&1.id == id))
  end

  test "TelemetryExporter captures events and exports JSONL per session" do
    session_id = "tel-export-#{System.unique_integer([:positive])}"

    Telemetry.emit([:session, :quest_completed], %{count: 1}, %{
      session_id: session_id,
      invariant: :fault_tolerance
    })

    # Cast delivery wait
    Process.sleep(20)

    events = TelemetryExporter.recent_events(session_id)
    assert Enum.any?(events, &(&1.event == "persona.session.quest_completed"))

    jsonl = TelemetryExporter.export_session_jsonl(session_id)
    assert jsonl =~ "persona.session.quest_completed"
    assert jsonl =~ session_id
  end
end
