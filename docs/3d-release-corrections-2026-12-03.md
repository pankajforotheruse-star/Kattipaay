# Release corrections — 2026-12-03

Baseline 23a13425e7fbe4c241c86d244adfa80a359e3f27: 5/6 workflows passed. Full-clock rendered Normal match passed 7177 frame validations; strict gate failed on 10 import diagnostics and ObjectDB shutdown leak. 400 seeded scripted matches: Easy 13 human wins, all other difficulties zero. Not real human win rates.

## Import
Godot issue #103398 / PR #103403 identifies progress-task errors; 4.4.1 maintenance release includes the fix. Issue #108994 identifies dummy-renderer glTF preview texture readback. Qualification workflow uses 4.4.1 with Xvfb and actual compatibility renderer for import; no error filtering. Existing 4.4.0 baseline workflows are retained until qualification passes. If editor startup still emits progress errors, inspect verbose output; evaluate a further engine maintenance update only after compatibility review. No production engine/export upgrade claimed.

## Leaks
Removed eager, indefinitely playing shared audio generator; preserve waveform methods using finite PCM streams on demand. This shared script change affects the branch's 2D audio playback implementation as well, requiring regression. This is a plausible contributor, not proven exclusive leak cause. Add rendered playback completion and teardown check, verbose engine diagnostics, and strict gate for leaked instances. If warnings remain, use verbose allocation identities to trace ownership before further code changes.

## Balance
CPU no longer accelerates drawing according to remaining time/shortfall and no longer writes without recovery time. Initial calibration minimum cycles Easy/Normal/Hard/Nightmare = 0.50/0.38/0.30/0.24 seconds. Shared owner-approved quota ranges and match clocks unchanged. Keep existing 60% maximum-target physical throughput regression; measure any conflict rather than quietly lowering that gate. Add aggregate attempts/acceptances/marks/strike attempts to benchmark output. This is a pacing correction, not proof of competitive balance. Require new 400-match results and real human calibration; if targets conflict with believable human throughput, propose explicit 3D-only quota revisions with evidence.

Main protected. Release blocked pending strict clean diagnostics and human/device acceptance.
