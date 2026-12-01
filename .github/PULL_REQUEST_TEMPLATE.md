## Summary

<!-- Describe what this PR changes and why. -->

## Related Area
- [ ] OTP Actor & Supervision Core
- [ ] MBSE/SPL Schema & Bounded SI Loop
- [ ] Accessible Phoenix LiveView UI
- [ ] Fault-Injection Quests
- [ ] CI / Documentation

## AI Use Disclosure
- **AI Use Level:** `Moderate` *(select one: None / Minimal / Moderate / AI-Developed)*
- **Tools / Models Used:** Antigravity (Gemini 4 Hydrogen)
- **Human Review & Scope:** Architecture, invariants, and code changes reviewed and verified against project requirements.

## Verification Checklist
- [ ] `mix format --check-formatted`
- [ ] `mix compile --warnings-as-errors`
- [ ] `mix credo --strict`
- [ ] `mix sobelow --exit High`
- [ ] `mix test --cover`
- [ ] `mix dialyzer`
- [ ] Accessibility reviewed (keyboard focus, `aria-live`, high contrast, reduced motion)
