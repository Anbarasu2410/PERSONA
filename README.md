# PERSONA

**Precision Education for Resilient and Secure Open-source Networked Architectures**

PERSONA is an open-source Elixir/OTP and Phoenix LiveView platform for precision distributed-systems education. Inspired by precision medicine, PERSONA pairs multi-dimensional learner profiles and special interests with fixed systems-engineering learning invariants—delivering zero-install, WCAG-accessible serious games on top of fault-isolated BEAM actor processes.

## Architecture at a Glance

```mermaid
flowchart TD
  App["Persona.Application"] --> Tel["Persona.Telemetry + TelemetryExporter (JSONL)"]
  App --> Store["Persona.Storage.ProfileStore (DETS)"]
  App --> PG["Persona.PG (:pg multi-BEAM group)"]
  App --> PubSub["Phoenix.PubSub"]
  App --> Reg["Persona.Registry"]
  App --> LSup["Persona.Core.LearnerSupervisor (DynamicSupervisor)"]
  App --> SSup["Persona.Core.SessionSupervisor (DynamicSupervisor)"]
  App --> Web["PersonaWeb.Endpoint / GameLive / TelemetryController"]

  LSup --> LP["LearnerProfileServer (GenServer)"]
  SSup --> GSSup["GameSessionSupervisor (Supervisor)"]
  GSSup --> NSup["NodeSupervisor (DynamicSupervisor)"]
  GSSup --> Bus["ClusterBus (GenServer: links, partitions, stepped queue, seeded loss)"]
  GSSup --> GS["GameSession (GenServer)"]
  NSup --> N1["SimNode 1 (GenServer, :transient)"]
  NSup --> N2["SimNode 2 (GenServer, :transient)"]
  NSup --> N3["SimNode 3 (GenServer, :transient)"]
```

## Core Capabilities

1. **OTP Actor & Supervision Core (`lib/persona/core/`, `lib/persona/storage/`)**
   - `LearnerProfileServer` + `ProfileStore` (DETS): Persists sensory preferences, theme choices, and mastered invariants across BEAM restarts with zero external database setup.
   - `GameSessionSupervisor`, `GameSession`, & `DistributedAdapter`: Isolates each active game session, joins `:pg` multi-node BEAM process groups, and broadcasts live state updates via `Phoenix.PubSub`.
   - `SimNode` & `ClusterBus`: Models distributed nodes with Lamport clocks, vector-clock split-brain conflict detection, anti-entropy sync, link-level & node-level partitions, seeded packet loss, stepped in-flight message queues, and real OTP `DynamicSupervisor` restarts on `:simulated_crash`.
   - `TelemetryExporter`: Captures structured `[:persona, ...]` telemetry events to JSONL (`priv/telemetry/events.jsonl` and `/export/telemetry/:session_id`).

2. **MBSE/SPL Scenario Engine & Bounded SI Loop (`lib/persona/mbse/`, `priv/scenarios/`)**
   - `Invariants`: Four fixed distributed-systems invariants (`:message_passing`, `:fault_tolerance`, `:network_partition`, `:state_reconciliation`).
   - `ScenarioSpec`, `SchemaLoader`, & `ThemeCatalog`: Declarative JSON & Elixir SPL configurations backed by identical invariants:
     - **Visual Gallery Synchronization** (`priv/scenarios/visual_gallery.json`)
     - **Rural Outage Routing** (`priv/scenarios/rural_outage.json`)
     - **Coral Reef Acoustic Telemetry** (`priv/scenarios/coral_reef.json`)
     - Plus dynamic **Custom Special-Interest Synthesis** via `DeterministicGenerator`.
   - `SILoop` & `LLMAdapter`: Bounded generate–verify–refine pipeline supporting both offline synthesis and any OpenAI-compatible SI endpoint (`PERSONA_SI_ENDPOINT`, `PERSONA_SI_API_KEY`, `PERSONA_SI_MODEL`).

3. **Accessible Phoenix LiveView Player (`lib/persona_web/live/game_live.ex`)**
   - Zero-install browser workspace featuring an interactive SVG network topology diagram, link-level partition controls, stepped message queue controls, split-brain conflict resolution prompts, reproducible **Storm Cascade** quests, theme-specific visual summaries, High Contrast, Reduced Motion, Wide Spacing, and Guided Hints toggles.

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
mix sobelow --exit High
mix test --cover
mix docs
mix dialyzer
```

Automated verification (including a `pa11y` WCAG 2.1 AA audit) runs on every push and pull request via [ci.yml](.github/workflows/ci.yml).

## Documentation & Community

- [Architecture Guide](docs/ARCHITECTURE.md)
- [Educator & Classroom Pilot Guide](docs/EDUCATOR_GUIDE.md)
- [Contributing Guide](CONTRIBUTING.md)
- [Code of Conduct](CODE_OF_CONDUCT.md)
- [Apache 2.0 License](LICENSE)
