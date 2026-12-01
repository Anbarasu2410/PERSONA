# Educator & Classroom Pilot Guide

This guide helps instructors and Computing Education Research (CER) teams pilot **PERSONA** in distributed systems, networking, and introductory computing classrooms.

## 1. Classroom Quickstart

Launch PERSONA locally (or on a shared classroom server):

```bash
mix setup
mix phx.server
```

Students connect via any modern browser at `http://localhost:4000` (each browser session receives an isolated supervised cluster) or via a shared session URL like `http://localhost:4000/play/lab-group-1`.

### Multi-Node BEAM Mode (Optional)

To run PERSONA across multiple connected BEAM nodes:

```bash
iex --sname node1 -S mix phx.server
# On another terminal:
iex --sname node2 -S mix
# Connect from node2:
Node.connect(:"node1@<hostname>")
```

The header displays `BEAM Mode: clustered` once peer BEAM nodes join.

## 2. Standardizing Lab Exercises

1. **Theme Personalization without Diluting Rigor:**
   - Have students choose **Visual Gallery Synchronization**, **Rural Outage Routing**, **Coral Reef Telemetry**, or synthesize a custom theme from their own interest.
   - All themes verify the exact same four distributed-systems invariants.
2. **Stepped Message Inspection:**
   - Switch **Delivery** from `Immediate` to `Stepped` so students can step through each in-flight replication message and observe causal ordering and link drops.
3. **Reproducible Storm Cascade Lab:**
   - Click **Run Storm Cascade** to execute a seeded partition + concurrent conflicting writes + node crash.
   - Guide students to heal links, inspect the **Split-Brain Conflict Detected** prompt, choose an authoritative resolution, and confirm **State Converged**.

## 3. Authoring Custom JSON Scenarios

Create a new `.json` file in `priv/scenarios/` following `priv/scenarios/coral_reef.json`, then validate it via `Persona.MBSE.SchemaLoader.load_file/1`.

## 4. Collecting Research Telemetry

- Click **Export Telemetry (JSONL)** in the UI or fetch `/export/telemetry/<session_id>`.
- Full event streams are also appended to `priv/telemetry/events.jsonl` for offline analysis.
