import hashlib,json,pathlib,sys
from PIL import Image,ImageChops,ImageDraw,ImageFont
p=pathlib.Path(sys.argv[1])
a=json.loads((p/'study.json').read_text())
b=json.loads((p/'rendered/study.json').read_text())
assert a['status']==b['status']=='pass' and b['rendered']
assert a['short_drop_candidate']==b['short_drop_candidate']
assert a['follow_contact_candidate']==b['follow_contact_candidate']
assert set(a['phases'])==set(b['phases'])
font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',20)
manifest={}
for name,phase in a['phases'].items():
    actual=b['phases'][name]
    for key in ['ticks','grounded_ticks','step_count','short_drop_ticks','near_contacts','accepted','rejected']:
        assert phase[key]==actual[key],(name,key,phase[key],actual[key])
    assert max(abs(x-y) for x,y in zip(phase['displacement'],actual['displacement']))<.0001,name
    for key in ['raw_mean_error_m','corrected_mean_error_m','raw_peak_step_rad','corrected_peak_step_rad']:
        assert abs(phase[key]-actual[key])<.0001,(name,key)
    for left,right in zip(phase['tick_trace'],actual['tick_trace']):
        for key in ['tick','grounded','animation_grounded','accepted','state']:
            assert left[key]==right[key],(name,left['tick'],key,left[key],right[key])
        assert max(abs(x-y) for x,y in zip(left['position'],right['position']))<.0001,(name,left['tick'],left['position'],right['position'])
    assert len(phase['tick_trace'])==len(actual['tick_trace'])==phase['ticks']
    if a['follow_contact_candidate'] and name=='step_up_18cm':
        assert phase['ascent_support_witnesses']==actual['ascent_support_witnesses']==phase['step_count']
        for key in ['ascent_max_drop_m','ascent_max_budget_excess_m']:
            assert abs(phase[key]-actual[key])<.0001,(name,key)
    expected=phase['ticks']//2
    for mode in ['authored','corrected']:
        files=sorted((p/'rendered'/name/mode).glob('*.png'))
        assert [f.name for f in files]==[f'{i:04d}.png' for i in range(expected)],(name,mode)
        assert all(f.stat().st_size>1000 for f in files)
    # Keep the existing crop-based scene difference gate, then
    # assemble labelled frames without changing any source pixels.
    changed=0
    progression=set()
    folder=p/'rendered'/name/'comparison-frames'
    folder.mkdir()
    manifest[name]=[]
    for i in range(expected):
        tick=i*2
        assert actual['tick_trace'][tick]['tick']==tick
        with Image.open(p/'rendered'/name/'authored'/f'{i:04d}.png') as raw, Image.open(p/'rendered'/name/'corrected'/f'{i:04d}.png') as corrected:
            assert raw.size==corrected.size==(640,480)
            raw=raw.convert('RGB')
            corrected=corrected.convert('RGB')
            a_img=raw.crop((0,72,640,480))
            b_img=corrected.crop((0,72,640,480))
            changed+=int(ImageChops.difference(a_img,b_img).getbbox() is not None)
            progression.add(hashlib.sha256(a_img.tobytes()).hexdigest())
            frame=Image.new('RGB',(1280,544),(22,28,36))
            frame.paste(raw,(0,64))
            frame.paste(corrected,(640,64))
            draw=ImageDraw.Draw(frame)
            title=name.replace('_',' ')
            labels=[f'{title} | AUTHORED',f'{title} | CORRECTED']
            for side,label in enumerate(labels):
                draw.text((side*640+12,7),label,font=font,fill='white')
                draw.text((side*640+12,35),f'Tick {tick:03d} | {tick/60:.3f} s',font=font,fill='white')
            assert ImageChops.difference(frame.crop((0,64,640,544)),raw).getbbox() is None
            assert ImageChops.difference(frame.crop((640,64,1280,544)),corrected).getbbox() is None
            frame.save(folder/f'{i:04d}.png')
            manifest[name].append({'frame':i,'tick':tick,'labels':labels,'authored_sha256':hashlib.sha256(raw.tobytes()).hexdigest(),'corrected_sha256':hashlib.sha256(corrected.tobytes()).hexdigest()})
    assert changed>=5 and len(progression)>=expected//2,(name,changed,len(progression))
(p/'rendered'/'comparison-manifest.json').write_text(json.dumps(manifest,indent=2))
print('TERRAIN_RENDER_PARITY: PASS')
