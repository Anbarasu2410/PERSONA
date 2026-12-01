# Contributing to PERSONA

Thank you for contributing to **PERSONA** (Precision Education for Resilient and Secure Open-source Networked Architectures).

## Development Setup

1. Install **Erlang/OTP 26+** and **Elixir 1.16+**:
   - **Linux/macOS**: Recommended via `mise` or `asdf` (`asdf plugin add erlang`, `asdf plugin add elixir`).
   - **Windows**: Install via the official Elixir Windows installer (includes Erlang/OTP) or WSL2 Ubuntu.
2. Fetch dependencies and build browser assets:
   ```bash
   mix setup
   ```
3. Run the full verification suite locally before opening a pull request:
   ```bash
   mix ci
   mix dialyzer
   ```

## Adding a New SPL Theme

1. Add theme metadata and a `ScenarioSpec` builder clause in `lib/persona/mbse/theme_catalog.ex`.
2. Preserve all four core invariants from `Persona.MBSE.Invariants.all/0`, a connected topology of at least 2 nodes with one `:primary` node, and full `accessibility_profile` flags.
3. Verify your theme passes both `Persona.MBSE.ScenarioSpec.validate/1` and `Persona.MBSE.SILoop.run/2` via ExUnit and `StreamData` property tests.

## Implementing a Custom SI Generator

Implement the `Persona.MBSE.ScenarioGenerator` behaviour (`generate/4`) and pass `generator: YourGenerator` to `Persona.MBSE.SILoop.run/2`. All generated scenarios must pass the deterministic verification gate before execution.

## AI Use Transparency

Contributors and GSoC applicants should disclose AI assistance in pull requests using the project's **AI Use Disclosure** section (`None`, `Minimal`, `Moderate`, or `AI-Developed`) along with the tools/models used and human verification notes.

## Code Standards

- Format all Elixir code with `mix format`.
- Keep modules documented with `@moduledoc`, public functions documented with `@doc` and `@spec`, and Credo strict checks passing (`mix credo --strict`).
- Ensure every UI change maintains keyboard navigation, visible focus rings, `aria-live` status updates, and high-contrast/reduced-motion support.
