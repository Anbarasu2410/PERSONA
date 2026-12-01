# PERSONA

**Precision Education for Resilient and Secure Open-source Networked Architectures**

PERSONA is an open-source Elixir/OTP and Phoenix LiveView platform for precision distributed-systems education. Inspired by precision medicine, PERSONA pairs multi-dimensional learner profiles and special interests with fixed systems-engineering learning invariants—delivering zero-install, WCAG-accessible serious games on top of fault-isolated BEAM actor processes.

## Architecture at a Glance

```mermaid
flowchart TD
  App["Persona.Application"] --> Tel["Persona.Telemetry"]
  App --> PubSub["Phoenix.PubSub"]
  App --> Reg["Persona.Registry"]
  App --> LSup["Persona.Core.LearnerSupervisor (DynamicSupervisor)"]
  App --> SSup["Persona.Core.SessionSupervisor (DynamicSupervisor)"]
  App --> Web["PersonaWeb.Endpoint / GameLive"]

  LSup --> LP["LearnerProfileServer (GenServer)"]
  SSup --> GSSup["GameSessionSupervisor (Supervisor)"]
  GSSup --> NSup["NodeSupervisor (DynamicSupervisor)"]
  GSSup --> Bus["ClusterBus (GenServer)"]
  GSSup --> GS["GameSession (GenServer)"]
  NSup --> N1["SimNode 1 (GenServer, :transient)"]
  NSup --> N2["SimNode 2 (GenServer, :transient)"]
  NSup --> N3["SimNode 3 (GenServer, :transient)"]
```

## Core Capabilities

1. **OTP Actor & Supervision Core (`lib/persona/core/`)**
   - `LearnerProfileServer`: Supervised `GenServer` storing sensory preferences (`high_contrast`, `reduced_motion`, `show_hints`) and mastered invariants.
   - `GameSessionSupervisor` & `GameSession`: Isolates each active game session's cluster, evaluates invariants, and broadcasts live state updates via `Phoenix.PubSub`.
   - `SimNode` & `ClusterBus`: Models distributed nodes with Lamport clocks and versioned key-value state alongside a simulated network bus supporting node partitions and packet loss. Simulated node crashes exit abnormally (`:simulated_crash`), triggering real OTP `DynamicSupervisor` restarts with new PIDs and telemetry events.

2. **MBSE/SPL Scenario Engine & Bounded SI Loop (`lib/persona/mbse/`)**
   - `Invariants`: Defines four fixed distributed-systems invariants (`:message_passing`, `:fault_tolerance`, `:network_partition`, `:state_reconciliation`).
   - `ScenarioSpec` & `ThemeCatalog`: Declarative Software Product Line (SPL) configurations for two contrasting themes backed by identical invariants:
     - **Visual Gallery Synchronization** (`:visual_gallery`)
     - **Rural Outage Routing** (`:rural_outage`)
   - `SILoop` & `ScenarioGenerator`: Bounded generate–verify–refine pipeline (`max_iterations`) gated by deterministic schema, graph-connectivity, accessibility, and invariant-coverage checks.

3. **Accessible Phoenix LiveView Player (`lib/persona_web/live/game_live.ex`)**
   - Zero-install browser workspace with semantic landmarks, skip link, `aria-live` status and telemetry regions, keyboard-focus outlines, High Contrast mode, Reduced Motion mode, and non-color-dependent status badges.

## Quickstart

Prerequisites: Erlang/OTP `>= 26` and Elixir `>= 1.16`.

```bash
mix setup
mix phx.server
```

Visit `http://localhost:4000` in your browser.

## Verification & Quality Gates

```bash
mix format --check-formatted
mix compile --warnings-as-errors
mix credo --strict
mix test
mix dialyzer
```

Automated verification runs on every push and pull request via [ci.yml](.github/workflows/ci.yml).

## Documentation & Contributing

- [Architecture Guide](docs/ARCHITECTURE.md)
- [Contributing Guide](CONTRIBUTING.md)
- [Apache 2.0 License](LICENSE)
