"""Require every observed core motion and category to survive round-trip."""
import json
import pathlib
import sys
out = pathlib.Path(sys.argv[1])
source = json.loads((out / "source-godot.json").read_text())
roundtrip = json.loads((out / "roundtrip-godot.json").read_text())
if source["failure"] or roundtrip["failure"]:
    raise RuntimeError("Godot qualification failed")
if not set(source["coverage"]).issubset(roundtrip["coverage"]):
    raise RuntimeError("Blender export lost categories: " + str(set(source["coverage"]) - set(roundtrip["coverage"])))
# A lost action must not be hidden by only checking the locomotion subset.
if len(roundtrip["clips"]) < len(source["clips"]):
    raise RuntimeError("Blender export lost animation clips")
for category, name in source["coverage"].items():
    length = source["clips"][name]
    new_length = roundtrip["clips"][roundtrip["coverage"][category]]
    if abs(new_length - length) > 0.11:
        raise RuntimeError("Duration changed for " + category)
print("UAL_ROUNDTRIP: PASS")
print("QUALIFIED COVERAGE:", json.dumps(roundtrip["coverage"], sort_keys=True))
print("CLIP COUNTS:", len(source["clips"]), len(roundtrip["clips"]))
