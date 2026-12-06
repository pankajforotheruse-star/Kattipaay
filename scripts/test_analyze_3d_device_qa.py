"""Synthetic evidence parser tests, not handset performance evidence."""
import copy
import unittest
from analyze_3d_device_qa import summarize, FLAGS, DIGEST, FULL_SPEED_FLAGS, FULL_SPEED_DIGEST, JUMP_FLAG, physical_identity, validate_installed_apk

def row(segment="a",sequence=1,begin=100.,candidate=True):
    hist=[0]*401
    hist[40]=500
    return {"qa_session_id":"session","qa_segment_id":segment,"snapshot_sequence":sequence,
            "schema":"chalk_gaon_3d_perf_v1","platform":"Android","qa_build_revision":"a"*40,"qa_quality":"balanced",
            "qa_candidate":{"requested":candidate,"qualified":candidate,"installed":candidate,"packaged_asset_verified":candidate,"asset_sha256":DIGEST if candidate else "","flags":dict.fromkeys(FLAGS,candidate)},
            "candidate_observed_samples":20 if candidate else 0,"candidate_fallback_samples":0,
            "active_frame_histogram_0_5ms":hist,"active_frame_count":500,"active_seconds":10.,"active_phase_seconds":{"DRAWING":5.,"SEARCHING":5.},
            "segment_started_unix":begin,"snapshot_unix":begin+11.,"active_frame_over_200ms":0,"interrupted_intervals":0,"interrupted_seconds":0.0}

class DeviceEvidence(unittest.TestCase):
    def test_dedup_and_merge(self):
        a,b=row(),row("b",begin=112.)
        old=copy.deepcopy(a)
        old["snapshot_sequence"]=0
        result=summarize([old,a,b],b,True,minimum=20)
        self.assertEqual(result["frames"],1000)
        self.assertEqual(result["active_seconds"],20)
        self.assertEqual(result["p95_ms"],20)
    def test_short_session(self):
        a=row()
        with self.assertRaises(ValueError):
            summarize([a],a,True)
    def test_fallback(self):
        a=row()
        a["candidate_fallback_samples"]=1
        with self.assertRaises(ValueError):
            summarize([a],a,True,minimum=10)
    def test_desktop(self):
        a=row()
        a["platform"]="Linux"
        with self.assertRaises(ValueError):
            summarize([a],a,True,minimum=10)
    def test_overlap(self):
        a,b=row(),row("b",begin=105.)
        with self.assertRaises(ValueError):
            summarize([a,b],b,True,minimum=20)
    def test_mixed_build(self):
        a,b=row(),row("b",begin=112.)
        a["qa_build_revision"]="b"*40
        with self.assertRaises(ValueError):
            summarize([a,b],b,True,minimum=20)
    def test_baseline(self):
        a=row(candidate=False)
        self.assertEqual(summarize([a],a,False,minimum=10)["mean_fps"],50)
    def test_missing_latest_snapshot(self):
        a,b=row(),row(sequence=2)
        with self.assertRaises(ValueError):
            summarize([a],b,True,minimum=10)

    def test_long_gap_cannot_pass(self):
        a=row()
        a["interrupted_intervals"]=1
        a["interrupted_seconds"]=4.
        with self.assertRaises(ValueError):
            summarize([a],a,True,minimum=10)
    def test_histogram_duration_mismatch(self):
        a=row()
        a["active_frame_histogram_0_5ms"][40]=0
        a["active_frame_histogram_0_5ms"][2]=500
        with self.assertRaises(ValueError):
            summarize([a],a,True,minimum=10)
    def test_missing_baseline_flag(self):
        a=row(candidate=False)
        del a["qa_candidate"]["flags"][FLAGS[0]]
        with self.assertRaises(ValueError):
            summarize([a],a,False,minimum=10)
    def test_practice_rejected(self):
        a=row()
        a["active_phase_seconds"]={"DRAWING":2.5,"SEARCHING":2.5,"PRACTICE":5.}
        with self.assertRaises(ValueError):
            summarize([a],a,True,minimum=10)
    def test_handset_identity(self):
        props="[ro.product.cpu.abilist]: [arm64-v8a,armeabi-v7a]\n[ro.build.fingerprint]: [vendor/device/build]\n[ro.product.model]: [Phone]"
        self.assertEqual(physical_identity("serial",props),("serial","vendor/device/build","Phone"))
        for serial,extra in [("emulator-5554",""),("serial","\n[ro.kernel.qemu]: [1]"),("serial","\n[ro.hardware]: [ranchu]")]:
            with self.assertRaises(ValueError):
                physical_identity(serial,props+extra)
    def test_full_speed_profile(self):
        a=row()
        status=a["qa_candidate"]
        status.update(profile="full-speed",clip_count=31,asset_sha256=FULL_SPEED_DIGEST)
        status["flags"].update(dict.fromkeys(FULL_SPEED_FLAGS,True))
        status["flags"][JUMP_FLAG]=False
        report=summarize([a],a,"full-speed",minimum=10)
        self.assertEqual(report["profile"],"full-speed")
        m={"status":"signed_manifest_verified_not_device_qualified","package":"com.chalkgaon.ghostlines.fullspeedqa","revision":"a"*40,"quality":"balanced","asset_sha256":FULL_SPEED_DIGEST,"apk_sha256":"b"*64,"profile":"full-speed","clip_count":31}
        validate_installed_apk(m,"b"*64+"  /data/app/base.apk",report,"full-speed")
        with self.assertRaises(ValueError):
            summarize([a],a,True,minimum=10)
        for key,value in (("clip_count",15),("asset_sha256",DIGEST),("profile","candidate")):
            bad=copy.deepcopy(a)
            bad["qa_candidate"][key]=value
            with self.assertRaises(ValueError):
                summarize([bad],bad,"full-speed",minimum=10)
        for flag in (*FULL_SPEED_FLAGS,JUMP_FLAG):
            bad=copy.deepcopy(a)
            bad["qa_candidate"]["flags"][flag]=not bad["qa_candidate"]["flags"][flag]
            with self.assertRaises(ValueError):
                summarize([bad],bad,"full-speed",minimum=10)
        m["clip_count"]=15
        with self.assertRaises(ValueError):
            validate_installed_apk(m,"b"*64,report,"full-speed")

    def test_integrated_profile(self):
        a=row()
        status=a["qa_candidate"]
        status.update(profile="integrated",clip_count=31,asset_sha256=FULL_SPEED_DIGEST,all_live_modes=True)
        status["flags"].update(dict.fromkeys(FULL_SPEED_FLAGS,True))
        status["flags"][JUMP_FLAG]=True
        report=summarize([a],a,"integrated",minimum=10)
        self.assertEqual(report["profile"],"integrated")
        m={"status":"signed_manifest_verified_not_device_qualified","package":"com.chalkgaon.ghostlines.integratedqa","revision":"a"*40,"quality":"balanced","asset_sha256":FULL_SPEED_DIGEST,"apk_sha256":"b"*64,"profile":"integrated","clip_count":31,"jump_arm_study":True}
        hash_line="b"*64+"  /data/app/base.apk"
        validate_installed_apk(m,hash_line,report,"integrated")
        for profile in (True,False,"full-speed"):
            with self.assertRaises(ValueError):
                summarize([a],a,profile,minimum=10)
        for key,value in (("clip_count",15),("asset_sha256",DIGEST),("profile","full-speed"),("all_live_modes",False)):
            bad=copy.deepcopy(a)
            bad["qa_candidate"][key]=value
            with self.assertRaises(ValueError):
                summarize([bad],bad,"integrated",minimum=10)
        for flag in (*FULL_SPEED_FLAGS,JUMP_FLAG):
            bad=copy.deepcopy(a)
            del bad["qa_candidate"]["flags"][flag]
            with self.assertRaises(ValueError):
                summarize([bad],bad,"integrated",minimum=10)
        for key,value in (("jump_arm_study",False),("profile","full-speed"),("package","com.chalkgaon.ghostlines.fullspeedqa"),("clip_count",15)):
            bad=copy.deepcopy(m)
            bad[key]=value
            with self.assertRaises(ValueError):
                validate_installed_apk(bad,hash_line,report,"integrated")
        with self.assertRaises(ValueError):
            validate_installed_apk(m,"c"*64,report,"integrated")

    def test_installed_hash(self):
        a=row()
        report=summarize([a],a,True,minimum=10)
        m={"status":"signed_manifest_verified_not_device_qualified","package":"com.chalkgaon.ghostlines.candidateqa","revision":"a"*40,"quality":"balanced","asset_sha256":DIGEST,"apk_sha256":"b"*64}
        validate_installed_apk(m,"b"*64+"  /data/app/base.apk",report,True)
        with self.assertRaises(ValueError):
            validate_installed_apk(m,"c"*64+"  /data/app/base.apk",report,True)

if __name__=="__main__":
    unittest.main()
