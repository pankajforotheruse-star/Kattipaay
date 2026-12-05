import hashlib
import pathlib
import subprocess
import tempfile
import unittest
import os

SCRIPT = pathlib.Path(__file__).with_name('download_blender.sh')
ARCHIVE = 'blender-5.3.0-linux-x64.tar.xz'
PAYLOAD = b'fixture archive\n'
CHECKSUM = hashlib.sha256(PAYLOAD).hexdigest()

# Stub only the network boundary; the downloader, checksum parser, file
# cleanup, and sha256sum run normally on actual temporary files.
CURL = '''#!/usr/bin/env python3
import os, pathlib, sys
args=sys.argv[1:]
url=args[args.index('-o')-1]
out=pathlib.Path(args[args.index('-o')+1])
scenario=os.environ['SCENARIO']
mirror='mirror.blender.org' in url
with open(os.environ['CALLS'],'a') as f: f.write(url+'\\n')
if url.endswith('.sha256'):
    if scenario=='mirror_both' and not mirror: sys.exit(22)
    if scenario=='bad_manifest':
        out.write_text('broken manifest\\n'); sys.exit(0)
    out.write_text(os.environ['CHECKSUM']+'  blender-5.3.0-linux-x64.tar.xz\\n'); sys.exit(0)
if not mirror and scenario in ('mirror_archive','mirror_both','both_fail'):
    out.write_bytes(b'partial'); sys.exit(22)
if scenario=='both_fail': sys.exit(22)
if scenario=='corrupt': out.write_bytes(b'wrong'); sys.exit(0)
out.write_bytes(b'fixture archive\\n')
'''

class BlenderDownloadTests(unittest.TestCase):
    def run_case(self, scenario):
        self.assertTrue(SCRIPT.is_file(), 'Missing Blender fallback downloader')
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp)
            bin_dir=root/'bin';bin_dir.mkdir()
            curl=bin_dir/'curl';curl.write_text(CURL);curl.chmod(0o755)
            calls=root/'calls.txt'; calls.touch()
            dest=root/'download'; dest.mkdir()
            env=dict(os.environ,PATH=str(bin_dir)+os.pathsep+os.environ['PATH'],SCENARIO=scenario,CALLS=str(calls),CHECKSUM=CHECKSUM)
            result=subprocess.run(['bash',str(SCRIPT),str(dest)],env=env,capture_output=True,text=True,timeout=10)
            archive=dest/ARCHIVE
            return result.returncode, calls.read_text().splitlines(), archive.read_bytes() if archive.exists() else None, list(dest.glob('*.part')), result.stdout+result.stderr

    def test_primary_success_never_downloads_from_mirror(self):
        code,calls,data,parts,log=self.run_case('primary')
        self.assertEqual(code,0,log); self.assertEqual(data,PAYLOAD); self.assertEqual(len(calls),2)
        self.assertTrue(all('download.blender.org' in x for x in calls)); self.assertFalse(parts)

    def test_archive_403_falls_back_to_official_mirror(self):
        code,calls,data,parts,log=self.run_case('mirror_archive')
        self.assertEqual(code,0,log);self.assertEqual(data,PAYLOAD);self.assertFalse(parts)
        self.assertEqual(len(calls),3);self.assertIn('mirror.blender.org',calls[-1]);self.assertIn('download.blender.org',calls[0])

    def test_manifest_and_archive_can_fall_back(self):
        code,calls,data,parts,log=self.run_case('mirror_both')
        self.assertEqual(code,0,log);self.assertEqual(data,PAYLOAD);self.assertFalse(parts)
        self.assertEqual(len(calls),4);self.assertIn('mirror.blender.org',calls[1]);self.assertIn('mirror.blender.org',calls[-1])

    def test_corrupt_archives_never_become_ready(self):
        code,calls,data,parts,log=self.run_case('corrupt')
        self.assertNotEqual(code,0);self.assertIsNone(data);self.assertFalse(parts)

    def test_total_network_failure_is_closed(self):
        code,calls,data,parts,log=self.run_case('both_fail')
        self.assertNotEqual(code,0);self.assertIsNone(data);self.assertFalse(parts)

    def test_invalid_manifest_is_rejected_before_archive_download(self):
        code,calls,data,parts,log=self.run_case('bad_manifest')
        self.assertNotEqual(code,0);self.assertIsNone(data);self.assertFalse(parts)
        self.assertTrue(all(x.endswith('.sha256') for x in calls))

if __name__=='__main__': unittest.main()
