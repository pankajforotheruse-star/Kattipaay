import unittest
import hashlib
from acquire_materials import get_record, verify
class MaterialTests(unittest.TestCase):
    def setUp(self):
        self.payload=b"\xff\xd8fixture\xff\xd9"
        self.record={"url":"https://dl.polyhaven.org/test.jpg","size":len(self.payload),"md5":hashlib.md5(self.payload).hexdigest()}
    def test_selects_exact_map(self):
        self.assertEqual(get_record({"Diffuse":{"1k":{"jpg":self.record}}},("diffuse",)),self.record)
        with self.assertRaises(ValueError):
            get_record({"Diffuse":{"1k":{"jpg":self.record}}},("rough",))
    def test_rejects_bad_download(self):
        verify(self.payload,self.record)
        with self.assertRaises(ValueError): verify(self.payload+b"x",self.record)
        with self.assertRaises(ValueError): verify(b"\xff\xd8wrong\xff\xd9",self.record)
    def test_rejects_other_host(self):
        r=dict(self.record,url="https://example.com/file.jpg")
        with self.assertRaises(ValueError): get_record({"Diffuse":{"1k":{"jpg":r}}},("diffuse",))
if __name__=="__main__": unittest.main()
