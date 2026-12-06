#!/usr/bin/env bash
# Android-first QA harness for the protected 3D feature branch.
# Usage: bash scripts/android_3d_qa.sh build [low|balanced|high]
#        bash scripts/android_3d_qa.sh collect [output-directory]
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-build}"
package="com.chalkgaon.ghostlines"
if [[ "$mode" == "build" ]]; then
  quality="${2:-balanced}"
  profile="${3:-baseline}"
  case "$profile" in baseline|candidate) ;; *) echo "Profile must be baseline or candidate"; exit 2;; esac
  raw_asset="assets/3d/production/human-directional-candidate.bin"
  if [[ "$profile" == "candidate" ]]; then
    test -n "${CANDIDATE_GLB:-}" && test -s "$CANDIDATE_GLB"
    test ! -e "$raw_asset"
    echo "912b6e054433fc961f0ca2ff24589914234de55e59db8fccf986834ddcf8ead1  $CANDIDATE_GLB" | sha256sum --check --status
  fi
  case "$quality" in low|balanced|high) ;; *) echo "Quality must be low, balanced or high"; exit 2;; esac
  godot_bin="${GODOT_BIN:-godot}"
  command -v "$godot_bin" >/dev/null || { echo "Godot 4.4 executable not found: $godot_bin"; exit 2; }
  [[ -f export_presets.cfg ]] || { echo "Android export preset missing"; exit 2; }
  mkdir -p build
  original_project="$(mktemp)"
  original_export="$(mktemp)"
  cp project.godot "$original_project"
  cp export_presets.cfg "$original_export"
  cleanup() {
    cp "$original_project" project.godot
    cp "$original_export" export_presets.cfg
    rm -f "$original_project" "$original_export"
    if [[ "$profile" == "candidate" ]]; then rm -f "$raw_asset"; fi
  }
  trap cleanup EXIT
  if [[ "$profile" == "candidate" ]]; then cp "$CANDIDATE_GLB" "$raw_asset"; fi
  revision="$(git rev-parse HEAD)"
  python3 - "$quality" "$profile" "$revision" <<'PY'
import pathlib, sys
quality,profile,revision=sys.argv[1:]
p=pathlib.Path("project.godot")
s=p.read_text()
assert 'run/main_scene="res://scenes/main.tscn"' in s
# Exercise the same home/3D launch flow as the desktop build.
s=s.replace('[chalk_gaon]', '[chalk_gaon]\n3d_profile_enabled=true\n3d_quality_tier="'+quality+'"\n3d_sound_enabled=true\n3d_art_quality='+('0' if quality=='low' else '2' if quality=='high' else '1'))
s=s.replace('[chalk_gaon]', '[chalk_gaon]\n3d_qa_build_revision="'+revision+'"',1)
if profile=='candidate':
    flags=['3d_contact_follow_candidate','3d_terrain_visual_handoff','3d_directional_human_candidate','3d_directional_weighted_contact','3d_directional_grounding_v2','3d_directional_grounding_start','3d_directional_grounding_reset','3d_directional_writing_stance','3d_directional_packaged_asset']
    s=s.replace('[chalk_gaon]','[chalk_gaon]\n'+'\n'.join(k+'=true' for k in flags),1)
p.write_text(s)
e=pathlib.Path("export_presets.cfg")
s=e.read_text().replace('gradle_build/use_gradle_build=true','gradle_build/use_gradle_build=false')
# Standard export templates already define their SDK levels; Godot 4.4
# rejects explicit SDK overrides unless Gradle is enabled.
s=s.replace('gradle_build/min_sdk="26"','gradle_build/min_sdk=""')
s=s.replace('gradle_build/target_sdk="34"','gradle_build/target_sdk=""')
s=s.replace('package/show_as_launcher_app=false','package/show_as_launcher_app=true')
if profile=='candidate':
    original='include_filter="assets/3d/production/THIRD_PARTY_NOTICES.md,assets/3d/production/*-provenance.json"'
    assert original in s
    s=s.replace(original,original[:-1]+',assets/3d/production/human-directional-candidate.bin"')
    s=s.replace('package/unique_name="com.chalkgaon.ghostlines"','package/unique_name="com.chalkgaon.ghostlines.candidateqa"')
    s=s.replace('package/name="Chalk Gaon: Ghost Lines"','package/name="Chalk Gaon: Candidate QA"')
e.write_text(s)
PY
  "$godot_bin" --headless --path . --import --log-file "build/qa-import-$profile.log"
  if grep -E 'SCRIPT ERROR|Parse Error|FATAL|Segmentation fault' "build/qa-import-$profile.log"; then exit 1; fi
  if [[ "$profile" == "candidate" ]]; then
    # The same raw buffer path intended for the exported build must pass
    # actual live eight-way/controller checks before any APK is published.
    "$godot_bin" --headless --fixed-fps 60 --path . --script res://scripts/tests/ChalkGaon3DSharedTerrainQA.gd --log-file build/qa-candidate-buffer.log -- --terrain-visual-handoff --directional-human-candidate
    grep -Fq 'LIVE_DIRECTIONAL_PACKAGED_ASSET: PASS' build/qa-candidate-buffer.log
    grep -Fq 'LIVE_DIRECTIONAL_HUMAN: installed' build/qa-candidate-buffer.log
    grep -Fq 'CHALK_GAON_3D_SHARED_TERRAIN: PASS' build/qa-candidate-buffer.log
    if grep -E 'ERROR:|SCRIPT ERROR|Parse Error|FATAL|Segmentation fault|ObjectDB instances leaked|resources still in use' build/qa-candidate-buffer.log; then exit 1; fi
    "$godot_bin" --headless --fixed-fps 60 --path . --script res://scripts/tests/ChalkGaon3DWritingQA.gd --log-file build/qa-candidate-writing.log -- --directional-human-candidate --natural-writing-stance
    grep -Fq 'LIVE_DIRECTIONAL_PACKAGED_ASSET: PASS' build/qa-candidate-writing.log
    grep -Fq 'CHALK_GAON_3D_WRITING_QA: PASS' build/qa-candidate-writing.log
    if grep -E 'ERROR:|SCRIPT ERROR|Parse Error|FATAL|Segmentation fault|ObjectDB instances leaked|resources still in use' build/qa-candidate-writing.log; then exit 1; fi
  fi
  apk="build/chalk-gaon-3d-qa-${quality}.apk"
  if [[ "$profile" == "candidate" ]]; then apk="build/chalk-gaon-3d-candidate-qa-${quality}.apk"; fi
  "$godot_bin" --headless --path . --export-debug Android "$apk" --log-file "build/qa-export-$profile.log"
  test -s "$apk"
  if [[ "$profile" == "candidate" ]]; then
    python3 - "$apk" "$revision" "$quality" <<'PY'
import hashlib,json,pathlib,sys,zipfile
apk=pathlib.Path(sys.argv[1])
expected="912b6e054433fc961f0ca2ff24589914234de55e59db8fccf986834ddcf8ead1"
with zipfile.ZipFile(apk) as z:
    names=[n for n in z.namelist() if n.endswith("/assets/3d/production/human-directional-candidate.bin")]
    assert len(names)==1,names
    assert hashlib.sha256(z.read(names[0])).hexdigest()==expected
    assert any(n.startswith("lib/arm64-v8a/") and n.endswith(".so") for n in z.namelist())
manifest={"revision":sys.argv[2],"quality":sys.argv[3],"package":"com.chalkgaon.ghostlines.candidateqa","asset_sha256":expected,"apk_sha256":hashlib.sha256(apk.read_bytes()).hexdigest(),"status":"packaging_verified_not_device_qualified"}
apk.with_suffix(".json").write_text(json.dumps(manifest,indent=2))
print("CANDIDATE_APK_CONTENT: PASS",json.dumps(manifest))
PY
  else
    python3 - "$apk" "$revision" "$quality" <<'PY'
import hashlib,json,pathlib,sys
apk=pathlib.Path(sys.argv[1])
manifest={"revision":sys.argv[2],"quality":sys.argv[3],"package":"com.chalkgaon.ghostlines","apk_sha256":hashlib.sha256(apk.read_bytes()).hexdigest(),"status":"packaging_verified_not_device_qualified"}
apk.with_suffix(".json").write_text(json.dumps(manifest,indent=2))
PY
  fi
  echo "3D Android QA APK: $apk"
  echo "Temporary main-scene/export changes were not committed; cleanup restores originals."
elif [[ "$mode" == "collect" ]]; then
  command -v adb >/dev/null || { echo "adb is required"; exit 2; }
  output="${2:-build/android-qa-$(date +%Y%m%d-%H%M%S)}"
  profile="${3:-baseline}"
  case "$profile" in baseline) ;; candidate) package="com.chalkgaon.ghostlines.candidateqa";; *) exit 2;; esac
  mkdir -p "$output"
  adb devices -l > "$output/adb-devices.txt"
  adb shell getprop > "$output/device-properties.txt"
  adb shell pm path "$package" | tr -d '\r' > "$output/installed-apk-path.txt"
  test "$(wc -l < "$output/installed-apk-path.txt")" -eq 1
  apk_path="$(sed -n 's/^package://p' "$output/installed-apk-path.txt")"
  test -n "$apk_path"
  adb shell sha256sum "$apk_path" | tr -d '\r' > "$output/installed-apk-sha256.txt"
  test -s "$output/installed-apk-sha256.txt"
  # A failed command is not diagnostic evidence. Fail closed; the
  # operator can record unsupported OEM services separately for review.
  adb shell dumpsys gfxinfo "$package" > "$output/gfxinfo.txt"
  adb shell dumpsys meminfo "$package" > "$output/meminfo.txt"
  adb shell dumpsys thermalservice > "$output/thermalservice.txt"
  adb shell dumpsys battery > "$output/battery.txt"
  for diagnostic in gfxinfo meminfo thermalservice battery; do
    test -s "$output/$diagnostic.txt"
  done
  for file in chalk_gaon_3d_perf.csv chalk_gaon_3d_perf_summary.json chalk_gaon_3d_perf_sessions.jsonl chalk_gaon_3d_match_telemetry.jsonl chalk_gaon_3d_qa_screenshot.png; do
    adb exec-out run-as "$package" cat "files/$file" > "$output/$file" 2>/dev/null || rm -f "$output/$file"
  done
  test -s "$output/chalk_gaon_3d_perf_summary.json"
  test -s "$output/chalk_gaon_3d_perf_sessions.jsonl"
  echo "Collected Android QA session evidence to $output"
  echo "F9 exports CSV/JSON; F10 captures a screenshot in the QA build."
  echo "Thermal service fields vary by OEM. Measure a sustained 30-minute session."
else
  echo "Usage: $0 build [low|balanced|high] [baseline|candidate] | collect [output-directory] [baseline|candidate]"
  exit 2
fi
