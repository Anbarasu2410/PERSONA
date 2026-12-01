# PERSONA Architecture

This document details the Elixir/OTP supervision hierarchy, Model-Based Systems Engineering (MBSE) / Software Product Line (SPL) schema, and accessible Phoenix LiveView architecture.

## 1. OTP Supervision Hierarchy

PERSONA separates global infrastructure from per-learner and per-session runtime state:

- `Persona.Application`: Starts `Persona.Telemetry`, `Phoenix.PubSub`, `Persona.Registry`, `Persona.Core.LearnerSupervisor`, `Persona.Core.SessionSupervisor`, and `PersonaWeb.Endpoint`.
- `Persona.Core.GameSessionSupervisor`: A per-session `:one_for_one` supervisor managing:
  1. `NodeSupervisor` (`DynamicSupervisor`) for that session's `Persona.Core.SimNode` processes.
  2. `Persona.Core.ClusterBus` (`GenServer`) controlling network link topology, node/link partitions, and packet drop probability.
  3. `Persona.Core.GameSession` (`GenServer`) coordinating learner actions, invariant quest progress, and PubSub snapshots.

### Fault-Recovery Semantics

Each `Persona.Core.SimNode` runs with `restart: :transient`.
When a learner triggers a simulated crash (`SimNode.crash/2`), the actor emits a `[:persona, :node, :crashed]` telemetry event and terminates with `{:stop, :simulated_crash, :ok, state}`. Because `:simulated_crash` is non-normal, `NodeSupervisor` immediately restarts the actor with a fresh BEAM PID and emits `[:persona, :node, :recovered]`. The restarted node boots back to baseline state so learners can observe state divergence and run anti-entropy reconciliation (`SimNode.sync_from_peers/3`) to restore cluster convergence.

## 2. MBSE / SPL Scenario Engine

PERSONA decouples **fixed systems-engineering invariants** from **theme-specific domain vocabularies**:

- **Core Assets (`Persona.MBSE.Invariants`)**:
  - `:message_passing`: Causal Lamport clock updates across reachable nodes.
  - `:fault_tolerance`: Supervised actor restart without losing cluster availability.
  - `:network_partition`: Isolated local writes and observable divergence under partition.
  - `:state_reconciliation`: Versioned anti-entropy convergence after healing partitions.
- **Product Configurations (`Persona.MBSE.ThemeCatalog`)**:
  - `:visual_gallery`: Museum wings (`north-wing`, `atrium`, `east-studio`) synchronizing exhibit palettes and featured canvases.
  - `:rural_outage`: Community microgrid relays (`fairbanks-hub`, `yukon-relay`, `denali-outpost`) coordinating feeder routes and battery reserves.
- **Bounded SI Loop (`Persona.MBSE.SILoop`)**:
  - Runs up to `max_iterations` (default `3`) of `generate -> verify -> refine`.
  - `ScenarioSpec.validate/1` checks non-empty metadata, invariant validity, accessibility flags, domain mapping completeness, and graph connectivity via BFS.

## 3. Accessibility & Universal Design for Learning (UDL)

`PersonaWeb.GameLive` and `assets/css/app.css` implement:
- High-contrast and reduced-motion theme toggles (`data-contrast="high"`, `data-motion="reduced"`), plus `@media (prefers-reduced-motion: reduce)`.
- Dual-encoded status indicators (`[OK]`, `[!]`, `[X]` text labels alongside borders/colors).
- Semantic HTML landmarks (`<header>`, `<main>`, `<aside>`, `<section>`), skip-to-content link, explicit `<label>` bindings, and `aria-live="polite"` event/status regions.
