defmodule PersonaWeb.GameLiveTest do
  use PersonaWeb.ConnCase, async: true

  test "renders WCAG-accessible workspace and supports theme switching and fault quests", %{
    conn: conn
  } do
    {:ok, view, html} = live(conn, "/")

    assert html =~ "PERSONA — Visual Gallery Synchronization"
    assert html =~ "Skip to main workspace"
    assert html =~ ~s(role="log")
    assert html =~ ~s(aria-live="polite")

    # Toggle high contrast
    html =
      view
      |> element("button", "High Contrast: Off")
      |> render_click()

    assert html =~ "High Contrast: On"
    assert html =~ ~s(data-contrast="high")

    # Switch to Rural Outage Routing theme
    html =
      view
      |> element("button", "Rural Outage Routing")
      |> render_click()

    assert html =~ "PERSONA — Rural Outage Routing"
    assert html =~ "Fairbanks Control Hub"

    # Publish a state update
    html =
      view
      |> form("form[phx-submit='write_state']", %{
        "node_id" => "fairbanks-hub",
        "key" => "primary_feeder",
        "value" => "Wind Microgrid C"
      })
      |> render_submit()

    assert html =~ "Wind Microgrid C"
    assert html =~ "[Completed] Causal Message Passing"

    # Trigger OTP crash & recovery on a replica node
    html =
      view
      |> element(~s(button[phx-click="crash_node"][phx-value-node="yukon-relay"]))
      |> render_click()

    assert html =~ "[Completed] Process Fault Tolerance &amp; Supervision"
    assert html =~ "Restarts: 1"

    # Partition, write divergent update, heal, and reconcile
    view
    |> element(~s(button[phx-click="partition_node"][phx-value-node="denali-outpost"]))
    |> render_click()

    html =
      view
      |> form("form[phx-submit='write_state']", %{
        "node_id" => "fairbanks-hub",
        "key" => "battery_reserve",
        "value" => "92% Charged"
      })
      |> render_submit()

    assert html =~ "[!] State Diverged"
    assert html =~ "[Completed] Network Partition Awareness"

    view |> element("button", "Heal Links") |> render_click()

    html = view |> element("button", "Resync Grid Tables") |> render_click()

    assert html =~ "[OK] State Converged"
    assert html =~ "[Completed] Convergent State Reconciliation"
    assert html =~ "Invariant Quests (4/4)"
  end
end
