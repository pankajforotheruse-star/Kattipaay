import io
import json
import struct
import unittest
import zipfile
from acquire_library import select_member, inspect_glb, active_mesh_names


def zip_fixture(names):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as archive:
        for name in names:
            archive.writestr(name, b"fixture")
    return zipfile.ZipFile(io.BytesIO(buf.getvalue()))


def glb_fixture(doc):
    payload = json.dumps(doc).encode()
    payload += b" " * ((-len(payload)) % 4)
    return struct.pack("<4sIIII", b"glTF", 2, 20 + len(payload), len(payload), 0x4E4F534A) + payload


class AssetSelectionTests(unittest.TestCase):
    def test_selects_in_place_not_root_motion(self):
        with zip_fixture(["Unreal-Godot/UAL1_Standard_RM.glb", "Unreal-Godot/UAL1_Standard.glb"]) as z:
            self.assertEqual(select_member(z).filename, "Unreal-Godot/UAL1_Standard.glb")

    def test_rejects_root_motion_only_and_ambiguous_pack(self):
        for names in (["UAL1_Standard_RM.glb"], ["a/UAL1_Standard.glb", "b/UAL1_Standard.glb"]):
            with zip_fixture(names) as z, self.assertRaises(ValueError):
                select_member(z)

    def test_requires_skeletal_animation(self):
        with self.assertRaisesRegex(ValueError, "no skinned rig"):
            inspect_glb(glb_fixture({"nodes": []}))
        doc = {"nodes": [{"name": "Hips"}], "skins": [{"joints": [0]}],
               "animations": [{"name": name, "channels": [{"target": {"node": 0, "path": "rotation"}}]}
                              for name in ("Idle", "Walk", "Jog")]}
        self.assertEqual(inspect_glb(glb_fixture(doc))["animations"], ["Idle", "Walk", "Jog"])
        doc["animations"][1]["channels"][0]["target"]["path"] = "translation"
        with self.assertRaisesRegex(ValueError, "no skeletal rotation"):
            inspect_glb(glb_fixture(doc))

    def test_active_scene_excludes_disconnected_and_alternate_outfits(self):
        doc = {"scene": 0, "scenes": [{"nodes": [0]}, {"nodes": [4]}],
               "nodes": [{"children": [1, 2]}, {"name": "Body", "mesh": 0},
                         {"name": "Outfit_original", "mesh": 1},
                         {"name": "Unreachable", "mesh": 2},
                         {"name": "Alternate", "mesh": 3}]}
        self.assertEqual(active_mesh_names(doc), {"Body", "Outfit_original"})
        doc["nodes"][2]["name"] = "Body"
        with self.assertRaisesRegex(ValueError, "ambiguous"):
            active_mesh_names(doc)
        doc["nodes"][2]["name"] = "Outfit_original"
        doc["scenes"][0]["nodes"].append(100)
        with self.assertRaisesRegex(ValueError, "invalid node index"):
            active_mesh_names(doc)

    def test_rejects_bad_glb(self):
        with self.assertRaises(ValueError):
            inspect_glb(b"not glb")


if __name__ == "__main__":
    unittest.main()
