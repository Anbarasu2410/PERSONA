defmodule PersonaWeb.GameLive do
  @moduledoc """
  Zero-install, WCAG-accessible Phoenix LiveView serious-game player for PERSONA.

  Renders a live supervised cluster of simulated distributed nodes, an interactive
  SVG topology view, theme-specific visual metaphors, learner profile customization,
  stepped message-queue inspection, split-brain conflict resolution, and
  deterministic invariant quest verification.
  """

  use PersonaWeb, :live_view

  alias Persona.Core.{GameSession, SessionManager}
  alias Persona.MBSE.{Invariants, LearnerProfile, ThemeCatalog}

  @svg_coords [
    {110, 50},
    {310, 50},
    {210, 165},
    {410, 165}
  ]

  @impl true
  def mount(params, session, socket) do
    session_id =
      Map.get(params, "session_id") || Map.get(session, "persona_session_id") || "default"

    ensure_session_started(session_id)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(Persona.PubSub, GameSession.topic(session_id))
    end

    snapshot = GameSession.state_snapshot(session_id)
    default_node = snapshot.nodes |> List.first() |> then(&(&1 && &1.node_id))
    default_key = snapshot.spec.initial_state |> Map.keys() |> List.first() || "entry"

    socket =
      socket
      |> assign(:page_title, snapshot.spec.title)
      |> assign(:session_id, session_id)
      |> assign(:snapshot, snapshot)
      |> assign(:themes, ThemeCatalog.list_themes())
      |> assign(:selected_node, default_node)
      |> assign(:write_key, default_key)
      |> assign(:write_value, "")
      |> assign(:interest_input, to_string(snapshot.profile.special_interest))

    {:ok, socket}
  end

  @impl true
  def handle_info({:session_updated, snapshot}, socket) do
    {:noreply,
     socket
     |> assign(:snapshot, snapshot)
     |> assign(:page_title, snapshot.spec.title)}
  end

  @impl true
  def handle_event("switch_theme", %{"theme" => theme_str}, socket) do
    theme_id = parse_theme(theme_str)

    case GameSession.switch_theme(socket.assigns.session_id, theme_id) do
      {:ok, snapshot} ->
        default_node = snapshot.nodes |> List.first() |> then(&(&1 && &1.node_id))
        default_key = snapshot.spec.initial_state |> Map.keys() |> List.first() || "entry"

        {:noreply,
         socket
         |> assign(:snapshot, snapshot)
         |> assign(:page_title, snapshot.spec.title)
         |> assign(:selected_node, default_node)
         |> assign(:write_key, default_key)
         |> assign(:write_value, "")
         |> put_flash(:info, "Switched scenario to #{snapshot.spec.title}.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Could not switch theme: #{inspect(reason)}")}
    end
  end

  @impl true
  def handle_event("save_profile", %{"display_name" => name, "special_interest" => interest}, socket) do
    clean_name = if String.trim(name) == "", do: "Explorer", else: String.trim(name)
    interest_atom = normalize_interest_atom(interest)

    {:ok, _snap} =
      GameSession.update_profile(socket.assigns.session_id, %{
        display_name: clean_name,
        special_interest: interest_atom
      })

    {:ok, snapshot} = GameSession.switch_theme(socket.assigns.session_id, :custom)
    default_node = snapshot.nodes |> List.first() |> then(&(&1 && &1.node_id))
    default_key = snapshot.spec.initial_state |> Map.keys() |> List.first() || "entry"

    {:noreply,
     socket
     |> assign(:snapshot, snapshot)
     |> assign(:page_title, snapshot.spec.title)
     |> assign(:selected_node, default_node)
     |> assign(:write_key, default_key)
     |> assign(:interest_input, to_string(interest_atom))
     |> put_flash(:info, "Synthesized custom '#{snapshot.spec.title}' scenario for #{clean_name}.")}
  end

  @impl true
  def handle_event("toggle_sensory", %{"setting" => setting}, socket) do
    sensory = socket.assigns.snapshot.profile.sensory

    updates =
      case setting do
        "high_contrast" -> %{high_contrast: not sensory.high_contrast}
        "reduced_motion" -> %{reduced_motion: not sensory.reduced_motion}
        "wide_spacing" -> %{wide_spacing: not Map.get(sensory, :wide_spacing, false)}
        "show_hints" -> %{show_hints: not sensory.show_hints}
        _ -> %{}
      end

    {:ok, snapshot} = GameSession.update_sensory(socket.assigns.session_id, updates)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("write_state", %{"node_id" => node_id, "key" => key, "value" => value}, socket) do
    case GameSession.write_state(socket.assigns.session_id, node_id, key, value) do
      {:ok, snapshot} ->
        {:noreply,
         socket
         |> assign(:snapshot, snapshot)
         |> assign(:selected_node, node_id)
         |> assign(:write_key, key)
         |> assign(:write_value, "")}

      {:error, :empty_key_or_value} ->
        {:noreply,
         put_flash(socket, :error, "Please enter both a key and a value before publishing.")}

      {:error, :node_unavailable} ->
        {:noreply, put_flash(socket, :error, "Selected node is currently unavailable.")}
    end
  end

  @impl true
  def handle_event("crash_node", %{"node" => node_id}, socket) do
    case GameSession.crash_node(socket.assigns.session_id, node_id) do
      {:ok, snapshot} ->
        {:noreply,
         socket
         |> assign(:snapshot, snapshot)
         |> put_flash(:info, "Triggered fault on #{node_id}; OTP supervisor restarted it.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Crash failed: #{inspect(reason)}")}
    end
  end

  @impl true
  def handle_event("partition_node", %{"node" => node_id}, socket) do
    {:ok, snapshot} = GameSession.partition_node(socket.assigns.session_id, node_id)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("toggle_link", %{"a" => a, "b" => b}, socket) do
    edge = if a <= b, do: {a, b}, else: {b, a}
    blocked? = edge in socket.assigns.snapshot.bus.blocked_links

    {:ok, snapshot} =
      if blocked? do
        GameSession.heal_link(socket.assigns.session_id, a, b)
      else
        GameSession.partition_link(socket.assigns.session_id, a, b)
      end

    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("heal_partitions", _params, socket) do
    {:ok, snapshot} = GameSession.heal_partitions(socket.assigns.session_id)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("reconcile_cluster", _params, socket) do
    {:ok, snapshot} = GameSession.reconcile_cluster(socket.assigns.session_id)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("resolve_conflict", %{"key" => key, "value" => value}, socket) do
    {:ok, snapshot} = GameSession.resolve_conflict(socket.assigns.session_id, key, value)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("toggle_drop_rate", _params, socket) do
    current_rate = socket.assigns.snapshot.bus.drop_rate
    next_rate = if current_rate > 0.0, do: 0.0, else: 0.5
    {:ok, snapshot} = GameSession.set_drop_rate(socket.assigns.session_id, next_rate)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("toggle_delivery_mode", _params, socket) do
    current = socket.assigns.snapshot.bus.delivery_mode
    next_mode = if current == :immediate, do: :stepped, else: :immediate
    {:ok, snapshot} = GameSession.set_delivery_mode(socket.assigns.session_id, next_mode)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("step_message", _params, socket) do
    {:ok, snapshot} = GameSession.step_message(socket.assigns.session_id)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("deliver_all_messages", _params, socket) do
    {:ok, snapshot} = GameSession.deliver_all_messages(socket.assigns.session_id)
    {:noreply, assign(socket, :snapshot, snapshot)}
  end

  @impl true
  def handle_event("run_storm_cascade", _params, socket) do
    {:ok, snapshot} = GameSession.run_fault_script(socket.assigns.session_id, :storm_cascade)

    {:noreply,
     socket
     |> assign(:snapshot, snapshot)
     |> put_flash(:info, "Triggered reproducible Storm Cascade fault quest.")}
  end

  @impl true
  def render(assigns) do
    sensory = assigns.snapshot.profile.sensory
    mapping = assigns.snapshot.spec.domain_mapping
    contrast_attr = if sensory.high_contrast, do: "high", else: "standard"
    motion_attr = if sensory.reduced_motion, do: "reduced", else: "standard"
    spacing_attr = if Map.get(sensory, :wide_spacing, false), do: "wide", else: "standard"

    node_positions =
      assigns.snapshot.nodes
      |> Enum.with_index()
      |> Map.new(fn {node, idx} ->
        coords = Enum.at(@svg_coords, idx, {100 + idx * 120, 100})
        {node.node_id, coords}
      end)

    assigns =
      assigns
      |> assign(:sensory, sensory)
      |> assign(:mapping, mapping)
      |> assign(:contrast_attr, contrast_attr)
      |> assign(:motion_attr, motion_attr)
      |> assign(:spacing_attr, spacing_attr)
      |> assign(:node_positions, node_positions)

    ~H"""
    <div
      id="persona-player"
      data-contrast={@contrast_attr}
      data-motion={@motion_attr}
      data-spacing={@spacing_attr}
    >
      <header class="header-bar">
        <div class="header-inner">
          <div>
            <h1 class="brand-title">PERSONA — {@snapshot.spec.title}</h1>
            <p class="brand-subtitle">
              Learner: <strong>{@snapshot.profile.display_name}</strong> |
              BEAM Mode: <strong>{@snapshot.beam_cluster.mode}</strong> |
              {@snapshot.spec.summary}
            </p>
          </div>
          <div class="controls-row" role="group" aria-label="Accessibility settings">
            <button
              type="button"
              class="btn"
              phx-click="toggle_sensory"
              phx-value-setting="high_contrast"
              aria-pressed={to_string(@sensory.high_contrast)}
            >
              High Contrast: {if @sensory.high_contrast, do: "On", else: "Off"}
            </button>
            <button
              type="button"
              class="btn"
              phx-click="toggle_sensory"
              phx-value-setting="reduced_motion"
              aria-pressed={to_string(@sensory.reduced_motion)}
            >
              Reduced Motion: {if @sensory.reduced_motion, do: "On", else: "Off"}
            </button>
            <button
              type="button"
              class="btn"
              phx-click="toggle_sensory"
              phx-value-setting="wide_spacing"
              aria-pressed={to_string(Map.get(@sensory, :wide_spacing, false))}
            >
              Wide Spacing: {if Map.get(@sensory, :wide_spacing, false), do: "On", else: "Off"}
            </button>
            <button
              type="button"
              class="btn"
              phx-click="toggle_sensory"
              phx-value-setting="show_hints"
              aria-pressed={to_string(@sensory.show_hints)}
            >
              Guided Hints: {if @sensory.show_hints, do: "On", else: "Off"}
            </button>
          </div>
        </div>
      </header>

      <main id="main-workspace" class="container">
        <div class="grid-layout">
          <aside aria-label="Learner profile, theme switcher, and invariant quests">
            <section class="panel" aria-labelledby="theme-heading">
              <h2 id="theme-heading">Learning Themes (SPL)</h2>
              <p>Select a built-in theme or synthesize one from your special interest:</p>
              <div class="controls-row">
                <%= for theme <- @themes do %>
                  <button
                    type="button"
                    class={"btn #{if @snapshot.spec.theme_id == theme.id, do: "btn-primary", else: ""}"}
                    phx-click="switch_theme"
                    phx-value-theme={theme.id}
                    aria-pressed={to_string(@snapshot.spec.theme_id == theme.id)}
                  >
                    {theme.name}
                  </button>
                <% end %>
              </div>

              <form phx-submit="save_profile" style="margin-top: 0.9rem;">
                <div class="field">
                  <label for="profile-name-input">Learner Name</label>
                  <input
                    id="profile-name-input"
                    type="text"
                    name="display_name"
                    value={@snapshot.profile.display_name}
                  />
                </div>
                <div class="field">
                  <label for="profile-interest-input">Custom Special Interest (SI Synthesis)</label>
                  <input
                    id="profile-interest-input"
                    type="text"
                    name="special_interest"
                    value={@interest_input}
                    placeholder="e.g. astronomy, music, robotics"
                  />
                </div>
                <button type="submit" class="btn btn-primary">
                  Synthesize Custom Theme
                </button>
              </form>
            </section>

            <section class="panel" style="margin-top: 1rem;" aria-labelledby="quests-heading">
              <h2 id="quests-heading">
                Invariant Quests ({MapSet.size(@snapshot.completed_quests)}/{length(@snapshot.spec.quests)})
              </h2>
              <ul class="quest-list">
                <%= for quest <- @snapshot.spec.quests do %>
                  <% done? = MapSet.member?(@snapshot.completed_quests, quest.invariant) %>
                  <% inv_meta = Invariants.describe(quest.invariant) %>
                  <li class={"quest-item #{if done?, do: "quest-item--done", else: ""}"}>
                    <div>
                      <strong>
                        {if done?, do: "[Completed] ", else: "[Pending] "}{inv_meta.title}
                      </strong>
                    </div>
                    <p style="margin: 0.3rem 0;">{quest.prompt}</p>
                    <%= if @sensory.show_hints do %>
                      <p style="margin: 0; font-size: 0.88rem;">
                        <strong>Hint:</strong> {quest.hint}
                      </p>
                    <% end %>
                  </li>
                <% end %>
              </ul>
            </section>
          </aside>

          <div>
            <section class="panel" aria-labelledby="cluster-heading">
              <div class="header-inner" style="padding: 0;">
                <h2 id="cluster-heading" style="margin: 0;">
                  Live Supervised {@mapping.node_label} Cluster
                </h2>
                <div class="controls-row" role="status" aria-live="polite">
                  <span class={"status-badge #{if @snapshot.converged?, do: "status-badge--healthy", else: "status-badge--partitioned"}"}>
                    {if @snapshot.converged?, do: "[OK] State Converged", else: "[!] State Diverged"}
                  </span>
                  <span class={"status-badge #{if @snapshot.cluster_available?, do: "status-badge--healthy", else: "status-badge--crashed"}"}>
                    {if @snapshot.cluster_available?, do: "[OK] Cluster Available", else: "[X] Unavailable"}
                  </span>
                </div>
              </div>

              <div class="controls-row" style="margin-top: 0.9rem;" role="group" aria-label="Cluster recovery and fault controls">
                <button type="button" class="btn btn-ok" phx-click="heal_partitions">
                  Heal Links
                </button>
                <button type="button" class="btn btn-primary" phx-click="reconcile_cluster">
                  {@mapping.reconcile_label}
                </button>
                <button type="button" class="btn btn-warn" phx-click="toggle_drop_rate">
                  Packet Loss: {round(@snapshot.bus.drop_rate * 100)}%
                </button>
                <button type="button" class="btn" phx-click="toggle_delivery_mode">
                  Delivery: {if @snapshot.bus.delivery_mode == :stepped, do: "Stepped", else: "Immediate"}
                </button>
                <button type="button" class="btn btn-danger" phx-click="run_storm_cascade">
                  Run Storm Cascade
                </button>
              </div>

              <%= if @snapshot.bus.delivery_mode == :stepped or @snapshot.bus.in_flight_count > 0 do %>
                <div class="theme-visual" style="margin-top: 0.75rem;">
                  <strong>In-Flight Message Queue ({@snapshot.bus.in_flight_count} pending):</strong>
                  <div class="controls-row" style="margin-top: 0.4rem;">
                    <button type="button" class="btn btn-primary" phx-click="step_message">
                      Step 1 Message
                    </button>
                    <button type="button" class="btn" phx-click="deliver_all_messages">
                      Deliver All
                    </button>
                  </div>
                </div>
              <% end %>

              <svg
                class="topology-svg"
                viewBox="0 0 440 210"
                role="img"
                aria-label="Live cluster network topology diagram"
              >
                <%= for {a, b} <- @snapshot.bus.links do %>
                  <% {x1, y1} = Map.get(@node_positions, a, {80, 80}) %>
                  <% {x2, y2} = Map.get(@node_positions, b, {200, 80}) %>
                  <% blocked? = {a, b} in @snapshot.bus.blocked_links or a in @snapshot.bus.partitioned_nodes or b in @snapshot.bus.partitioned_nodes %>
                  <line
                    x1={x1}
                    y1={y1}
                    x2={x2}
                    y2={y2}
                    stroke={if blocked?, do: "#b91c1c", else: "#15803d"}
                    stroke-width="3"
                    stroke-dasharray={if blocked?, do: "6,6", else: "none"}
                  />
                <% end %>
                <%= for node <- @snapshot.nodes do %>
                  <% {cx, cy} = Map.get(@node_positions, node.node_id, {100, 100}) %>
                  <g>
                    <circle
                      cx={cx}
                      cy={cy}
                      r="22"
                      fill={node_fill(node.status)}
                      stroke="#0f172a"
                      stroke-width="2.5"
                    />
                    <text
                      x={cx}
                      y={cy + 36}
                      text-anchor="middle"
                      font-size="11"
                      font-weight="700"
                      fill="currentColor"
                    >
                      {node.label}
                    </text>
                  </g>
                <% end %>
              </svg>

              <div class="controls-row" role="group" aria-label="Link partition controls">
                <%= for {a, b} <- @snapshot.bus.links do %>
                  <% link_blocked? = {a, b} in @snapshot.bus.blocked_links %>
                  <button
                    type="button"
                    class={"btn #{if link_blocked?, do: "btn-danger", else: ""}"}
                    phx-click="toggle_link"
                    phx-value-a={a}
                    phx-value-b={b}
                  >
                    {if link_blocked?, do: "[Blocked] Heal #{a} ↔ #{b}", else: "Cut Link #{a} ↔ #{b}"}
                  </button>
                <% end %>
              </div>

              <%= if map_size(@snapshot.conflicts) > 0 do %>
                <div class="conflict-banner" role="alert" aria-live="assertive">
                  <strong>Split-Brain Conflict Detected! Choose the authoritative value:</strong>
                  <%= for {key, candidates} <- @snapshot.conflicts do %>
                    <div style="margin-top: 0.5rem;">
                      <span>Key <code>{key}</code>:</span>
                      <div class="controls-row" style="margin-top: 0.3rem;">
                        <%= for cand <- candidates do %>
                          <button
                            type="button"
                            class="btn btn-primary"
                            phx-click="resolve_conflict"
                            phx-value-key={key}
                            phx-value-value={cand.value}
                          >
                            Choose "{cand.value}" (from {cand.author})
                          </button>
                        <% end %>
                      </div>
                    </div>
                  <% end %>
                </div>
              <% end %>

              <div class="nodes-grid">
                <%= for node <- @snapshot.nodes do %>
                  <article
                    class={"node-card node-card--#{node.status}"}
                    aria-label={"#{@mapping.node_label} #{node.label}"}
                  >
                    <div style="display: flex; justify-content: space-between; align-items: center; gap: 0.5rem;">
                      <h3 style="margin: 0; font-size: 1.05rem;">{node.label}</h3>
                      <span class={"status-badge status-badge--#{node.status}"}>
                        {status_label(node.status)}
                      </span>
                    </div>

                    <p class="mono" style="margin: 0.4rem 0;">
                      Role: {node.role} | Clock: {node.clock} | Restarts: {node.restarts}
                      <br />
                      BEAM PID: {node.pid}
                    </p>

                    <div class="theme-visual">
                      {theme_visual_summary(@snapshot.spec.theme_id, node.plain_store)}
                    </div>

                    <div>
                      <strong>{@mapping.state_label}:</strong>
                      <ul style="margin: 0.35rem 0 0.75rem; padding-left: 1.1rem;">
                        <%= for {k, entry} <- Enum.sort_by(node.store, &elem(&1, 0)) do %>
                          <li class="mono">
                            <strong>{k}</strong>: {entry.value} (v{entry.version})
                          </li>
                        <% end %>
                      </ul>
                    </div>

                    <div class="controls-row">
                      <button
                        type="button"
                        class="btn btn-danger"
                        phx-click="crash_node"
                        phx-value-node={node.node_id}
                      >
                        {@mapping.crash_label}
                      </button>
                      <button
                        type="button"
                        class="btn btn-warn"
                        phx-click="partition_node"
                        phx-value-node={node.node_id}
                      >
                        {@mapping.partition_label}
                      </button>
                    </div>
                  </article>
                <% end %>
              </div>
            </section>

            <section class="panel" style="margin-top: 1rem;" aria-labelledby="publish-heading">
              <h2 id="publish-heading">Publish {@mapping.state_label} Update</h2>
              <form phx-submit="write_state">
                <div class="controls-row" style="align-items: flex-end;">
                  <div class="field" style="flex: 1 1 180px;">
                    <label for="write-node-select">Target {@mapping.node_label}</label>
                    <select id="write-node-select" name="node_id">
                      <%= for node <- @snapshot.nodes do %>
                        <option value={node.node_id} selected={@selected_node == node.node_id}>
                          {node.label}
                        </option>
                      <% end %>
                    </select>
                  </div>

                  <div class="field" style="flex: 1 1 180px;">
                    <label for="write-key-input">{@mapping.key_label}</label>
                    <input
                      id="write-key-input"
                      type="text"
                      name="key"
                      value={@write_key}
                      required
                    />
                  </div>

                  <div class="field" style="flex: 2 1 240px;">
                    <label for="write-value-input">{@mapping.value_label}</label>
                    <input
                      id="write-value-input"
                      type="text"
                      name="value"
                      value={@write_value}
                      placeholder="Enter new state value"
                      required
                    />
                  </div>

                  <div class="field">
                    <button type="submit" class="btn btn-primary">
                      Publish &amp; Replicate
                    </button>
                  </div>
                </div>
              </form>
            </section>

            <section class="panel" style="margin-top: 1rem;" aria-labelledby="telemetry-heading">
              <div class="header-inner" style="padding: 0; margin-bottom: 0.6rem;">
                <h2 id="telemetry-heading" style="margin: 0;">Live Telemetry &amp; OTP Event Log</h2>
                <a
                  href={~p"/export/telemetry/#{@session_id}"}
                  class="btn"
                  download
                >
                  Export Telemetry (JSONL)
                </a>
              </div>
              <div class="event-log" role="log" aria-live="polite">
                <ul>
                  <%= for line <- @snapshot.event_log do %>
                    <li>{line}</li>
                  <% end %>
                </ul>
              </div>
            </section>
          </div>
        </div>
      </main>
    </div>
    """
  end

  defp ensure_session_started(session_id) do
    case Registry.lookup(Persona.Registry, {:session, session_id}) do
      [{_pid, _}] ->
        :ok

      [] ->
        profile = LearnerProfile.new(id: "learner-#{session_id}", preferred_theme: :visual_gallery)
        {:ok, _sid, _pid} = SessionManager.start_session(profile, session_id: session_id)
        :ok
    end
  end

  defp parse_theme("rural_outage"), do: :rural_outage
  defp parse_theme("coral_reef"), do: :coral_reef
  defp parse_theme("custom"), do: :custom
  defp parse_theme(_), do: :visual_gallery

  defp normalize_interest_atom(input) do
    cleaned =
      input
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "_")
      |> String.trim("_")

    case cleaned do
      "" -> :visual_art
      "visual_art" -> :visual_art
      "community_resilience" -> :community_resilience
      "music" -> :music
      "astronomy" -> :astronomy
      "robotics" -> :robotics
      "marine_biology" -> :marine_biology
      other -> String.slice(other, 0, 32)
    end
  end

  defp status_label(:healthy), do: "[OK] Healthy"
  defp status_label(:partitioned), do: "[!] Partitioned"
  defp status_label(:crashed), do: "[X] Crashed"

  defp node_fill(:healthy), do: "#dcfce7"
  defp node_fill(:partitioned), do: "#fef3c7"
  defp node_fill(:crashed), do: "#fee2e2"

  defp theme_visual_summary(:visual_gallery, store) do
    canvas = Map.get(store, "featured_canvas", "Unassigned")
    palette = Map.get(store, "exhibit_palette", "Default")
    "Gallery Frame: #{canvas} · Palette: #{palette}"
  end

  defp theme_visual_summary(:rural_outage, store) do
    feeder = Map.get(store, "primary_feeder", "Standby")
    battery = Map.get(store, "battery_reserve", "Unknown")
    "Grid Feeder: #{feeder} · Reserve: #{battery}"
  end

  defp theme_visual_summary(:coral_reef, store) do
    band = Map.get(store, "reef_chirp_band", "Silent")
    clarity = Map.get(store, "water_clarity", "Unknown")
    "Hydrophone: #{band} · Tide: #{clarity}"
  end

  defp theme_visual_summary(_custom, store) do
    count = map_size(store)
    "Synchronized Attributes: #{count}"
  end
end
