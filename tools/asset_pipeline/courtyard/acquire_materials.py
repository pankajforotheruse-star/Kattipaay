"""Acquire a small, explicitly attributed CC0 photographic material set.
No user accounts, no scraping, no paid requests. Publisher API terms apply.
"""
import hashlib
import json
import pathlib
import sys
import urllib.request
import urllib.parse
import re
ASSETS=("dirt","plastered_wall","fine_grained_wood")
MAPS={"diffuse": ("diff","diffuse"), "normal": ("nor_gl","normal_gl"), "roughness": ("rough","roughness")}
UA="ChalkGaon-AssetStudio/1.0 (github.com/pankajforotheruse-star/Kattipaay)"
def fetch(url, limit):
    request=urllib.request.Request(url,headers={"User-Agent":UA})
    with urllib.request.urlopen(request,timeout=60) as response:
        payload=response.read(limit+1)
    if len(payload)>limit:
        raise ValueError("Response exceeds approved size: "+url)
    return payload

def get_record(data, aliases, resolution="1k"):
    candidates=[v for k,v in data.items() if k.lower() in aliases]
    if len(candidates)!=1:
        raise ValueError("Map unavailable or ambiguous: "+str(aliases)+" from "+str(list(data)))
    record=candidates[0][resolution]["jpg"]
    u=urllib.parse.urlparse(record["url"])
    if u.scheme!="https" or u.hostname not in ("dl.polyhaven.org","cdn.polyhaven.com","dl.polyhaven.com"):
        raise ValueError("Unexpected publisher download URL")
    if not isinstance(record["size"],int) or not 0<record["size"]<=8*1024*1024 or not re.fullmatch(r"[a-fA-F0-9]{32}",record["md5"]):
        raise ValueError("Invalid publisher file metadata")
    return record

def verify(data,record):
    if len(data)!=record["size"] or hashlib.md5(data).hexdigest()!=record["md5"].lower():
        raise ValueError("Publisher size/checksum mismatch")
    if not data.startswith(b"\xff\xd8") or not data.endswith(b"\xff\xd9"):
        raise ValueError("Not a complete JPEG")

def main(out):
    out.mkdir(parents=True,exist_ok=True)
    records=[]
    for asset in ASSETS:
        meta=json.loads(fetch("https://api.polyhaven.com/files/"+asset,2*1024*1024))
        for kind,aliases in MAPS.items():
            r=get_record(meta,aliases)
            payload=fetch(r["url"],8*1024*1024)
            verify(payload,r)
            filename=asset+"-"+kind+".jpg"
            (out/filename).write_bytes(payload)
            records.append({"asset":asset,"map":kind,"file":filename,"source":"https://polyhaven.com/a/"+asset,"license":"CC0-1.0","url":r["url"],"md5":r["md5"],"sha256":hashlib.sha256(payload).hexdigest(),"size":len(payload)})
    (out/"material-provenance.json").write_text(json.dumps({"credit":"Powered by Poly Haven — https://polyhaven.com/","maps":records},indent=2)+"\n")
    print("COURTYARD_PHOTOGRAPHIC_MAPS: PASS",len(records),"verified maps")

if __name__=="__main__":
    main(pathlib.Path(sys.argv[1]))
