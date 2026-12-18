"""Offline harness checks. Only locally synthesized test tones and scripted readings."""
from pathlib import Path
from tempfile import TemporaryDirectory
import base64, json, math, struct, subprocess as sp, wave, os
root=Path(__file__).resolve().parents[2]
cli=root/"scripts/kyuob-audio"
def run(*args,ok=True,text=''):
    r=sp.run([cli,*args],input=text,text=True,capture_output=True,timeout=180)
    assert ok==(r.returncode==0),(args,r.returncode,r.stderr[-280:])
    return r.stdout.strip()
with TemporaryDirectory() as tmp:
    d=Path(tmp)
    def make(f,scale=1,rate=48000):
        with wave.open(str(f),'wb') as w:
            w.setparams((1,2,rate,0,'NONE',''))
            w.writeframes(b''.join(struct.pack('<h',int(2000*scale*math.sin(i*.05))) for i in range(2*rate)))
    voice=d/'v.wav'
    music=d/'m.wav'
    make(voice)
    make(music,2)
    run('prepare',voice,'0','1',d/'none','solo',ok=False)
    run('prepare',voice,'0','1',d/'bad','solo','unknown',ok=False)
    run('prepare',voice,'0','16',d/'bad','solo','generated',ok=False)
    run('prepare',voice,'0','nan',d/'bad','solo','generated',ok=False)
    assert not (d/'bad').exists()
    pair=d/'pair'
    run('prepare',voice,'0','1',pair,'pair','generated',music)
    run('seal',pair,'mix','clear','blind',ok=False,text='비가 와')
    clips={k:run('audio',pair,k) for k in ('mix','voice','control','quieter')}
    assert clips['mix']==clips['control'] and clips['mix']!=clips['quieter']
    run('audio',pair,'mix',ok=False)
    run('audio',pair,'../mix',ok=False)
    run('prepare',voice,'0','1',pair,'solo','generated',ok=False)
    run('report',pair,d/'none',ok=False)
    ref=d/'phrase.txt'
    ref.write_text("비가 안 와")
    for role in ('mix','voice','control','quieter'):
        run('seal',pair,role,'clear','blind',ok=False)
        run('seal',pair,role,'ambiguous','blind')
        run('seal',pair,role,'clear','blind',ok=False,text='비가 와')
    assert json.loads(run('report',pair,ref))['status']=='판단 보류'
    (pair/'voice.wav').write_bytes((pair/'mix.wav').read_bytes())
    run('audio',pair,'voice',ok=False)
    run('report',pair,ref,ok=False)
    for rate in [24000,44100,48000]:
        make(voice,rate=rate)
        f=d/str(rate)
        run('prepare',voice,'0.2','1.2',f,'master','generated')
        with wave.open(str(f/'mix.wav'),'rb') as w:
            assert w.getparams()[:4]==(1,2,24000,24000)
        assert base64.b64decode(run('audio',f,'mix'),validate=True)==(f/'mix.wav').read_bytes()
        run('seal',f,'mix','clear','known',text='비가 와')
    run('compare',d/'24000',d/'48000',ref,ok=False)
    assert json.loads(run('report',d/'48000',ref))['distance']==1
    run('prepare',voice,'0','1',d/'denied','solo','authorized',ok=False)
    test=d/'synthetic'
    run('prepare',voice,'0','1',test,'solo','authorized-offline_test')
    forbidden=Path.home()/'Library/Application Support/kyuob ACE/private-reference.sha256'
    blocked=forbidden.read_text().splitlines()
    if blocked:
        scope=test/'scope.json'
        info=json.loads(scope.read_text())
        info['source']=[blocked[0]]
        scope.write_text(json.dumps(info))
        run('audio',test,'mix',ok=False)
        assert not (test/'mix.issued').exists()
    make(music,rate=24000)
    run('prepare',voice,'0','1',d/'unaligned','pair','generated',music,ok=False)
    assert json.loads(run('doctor'))['installed']
    if project:=os.environ.get('ACE_VERIFIED_TAKE'):
        p=Path(project)
        meta=json.loads((p/'take.json').read_text())
        run('prepare',p/'song.wav','0','4',d/'nopin','master','generated',ok=False)
        for role,key in [('song','hash'),('before','parent')]:
            run('prepare-take',p,'0','4',d/role,role,'0'*64,ok=False)
            run('prepare-take',p,'0','4',d/role,role,meta[key])
            scope=json.loads((d/role/'scope.json').read_text())
            assert scope['source']==[meta[key]] and scope['end']==4*48000
        print('OK: app request binds both project files, forbids mismatched and missing hashes')
print('OK: scoped export, invalid intervals, three input rates, paired control, one-shot records, tamper rejection, same-range check, local runtime')
