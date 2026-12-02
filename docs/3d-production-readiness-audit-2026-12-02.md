# 3D production-readiness audit — 2026-12-02

Baseline: 6b1920330629e44d522dce15a8a6a971d9e7d2d6. Existing feature/chalk-gaon-3d-migration only. Main is not a release target.

## Evidence at baseline
- Unit 546, component 197, scenes scanned 30, four rooftop traversals, Android export, rendered character qualification, writing, interaction and three lifecycle cycles pass.
- Rendered run 46987913081: no original quaternion/non-finite diagnostics in gameplay; 10 import errors and three ObjectDB leak warnings remain. Asset import is not clean. Software renderer and dummy audio are not device certification.
- Earlier scripted study 46986628580 (commit 79b4ab7): Easy 13/100 human wins, Normal/Hard/Nightmare 0/100. Completion is not balance certification. Quotas remain owner-approved; do not silently change them.
- Full-clock CPU maximum-target tests reached 100/120/150/180 marks; these are throughput tests, not fairness evidence.
- Original user log: 2061 NaN basis, 226 finite invalid basis and 969 renderer non-finite errors. Regression gate must reject all three.

## Changes in this audit
- Full-clock rendered match with per-frame actor, camera and imported bone checks, phase screenshots, normal difficulty, complete clocks, strict diagnostics.
- Initialize benchmark seeds before _ready(), use shared difficulty ranges, record scripted mark/strike attempts. Prior results remain historical, not directly comparable to corrected seeds.
- Fail scripted gameplay logs on ordinary engine errors; release gate additionally fails import errors and leak warnings. No message suppression.
- Report long frame stalls beyond the existing percentile histogram cap.

## Release blockers and fix plan
P0: diagnose editor progress-dialog/task errors and dummy texture retrieval separately, reproduce with verbose import and isolate affected resources. Fix import lifecycle/resource loading or qualify a compatible engine update in branch; no blanket ignore.
P0: reproduce ObjectDB/RID shutdown leaks with verbose allocation diagnostics, isolate ownership (test fixtures, animation/audio playback, tweens, scene transitions), release nodes/resources and prove clean repeated exits. No assumed root cause.
P0: fix any full-clock rendered failures, verify original error signatures on all tested paths.
P1: calibrate benchmark against real human inputs; measure drawing attempts, acceptances, strikes and per-difficulty results; obtain owner agreement before changing quotas or time limits.
P1: review rendered phase and motion frames and continuous gameplay recordings, portrait/landscape, desktop/mobile input, visual readability and clipping.
P1: run real-device release builds (desktop and Android), full 60-minute soak, target 60 FPS on agreed reference hardware, measure frame p95/p99, stalls, memory trend, thermal and audio output; software fixed-fps is not performance evidence.
P1: licensed high-quality art/audio and native motion assets still need visual/audible acceptance. No claim of production quality.
P2: broaden accessibility, save/settings persistence, platform compatibility and recovery tests.

Release remains blocked until strict gate and actual device/human acceptance are complete. No merge to main.
