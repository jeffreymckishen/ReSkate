"""Validate the local offline evidence and identify the fixtures before cleanup."""
from pathlib import Path
import json, re, sys, zipfile, hashlib

base = Path(__file__).resolve().parents[1]
saved = base/'results021'
mods = base/'play/Mods'

def read(p):
    return p.read_text(encoding='utf-8-sig')

def check_folder(folder, files):
    assert not folder.is_symlink() and folder.resolve() == folder
    paths = list(folder.rglob('*'))
    assert all(p.resolve() == p and not p.is_symlink() for p in paths)
    assert {p.relative_to(folder).as_posix():p.read_bytes() for p in paths if p.is_file()} == files
    print('Verified',folder.name,len(files),'files')

def check_zip(folder, source):
    with zipfile.ZipFile(source) as z:
        check_folder(folder,{n:z.read(n) for n in z.namelist() if not n.endswith('/')})

course=base/'tests/BMXCourse'
check_folder(mods/'BMXCourse',{n:(course/n).read_bytes() for n in ['reskate-plugin.json','main.lua']})
check_zip(mods/'zeex64-ReSkate_FPV_Drone',base/'tests/zeex64-ReSkate_FPV_Drone-1.0.0.zip')
archive=base/'BMX-0.2.1.zip'
check_zip(mods/'BMX',archive)
digest=hashlib.sha256(archive.read_bytes()).hexdigest()
assert digest=='c57bde4625a5110a8117375837e56be721b7aee6552ce7e8d76bb1ac6cf4628c'
print('Archive',digest)

if '--after' in sys.argv:
    log=read(base/'local-profile/logs/ReSkate.log')
    assert 'Conflict check: 0 conflicting pair(s)' in log and 'Plugin BMX loaded' in log
    assert 'Offline mode: requested' in log and 'zeex64-ReSkate_FPV_Drone' in log
    assert '[Plugins] [ERROR]' not in log
    lines=[row for row in log.splitlines() if '[BMX] entry=dismounted' in row]
    assert lines and 'bike_clean=true pending=false unknown=false' in lines[-1]
    b=json.loads(read(base/'local-profile/Plugins/BMX/storage.json'))['bmx_bike_lifecycle_v1']
    r=b['ride']
    assert b['phase']=='done' and b['board']['state']=='restored' and not b['cleanup_pending']
    assert r['submitted']>0 and r['acknowledged']==r['submitted']
    run='five' if '--five' in sys.argv else 'four'
    pad=[json.loads(s) for s in read(base/('v021-drive-'+run+'.log')).splitlines() if s.strip()]
    assert pad[-1]['event']=='ended'
    assert [p for p in pad if p['event']=='xinput'][-1]['raw_report_hex']=='0'*24
    print('Offline, zero mesh conflicts, latest ride released',r['submitted'],'acknowledged, controller ended neutral')
    (saved/('drive-'+run+'.log')).write_text(log,encoding='utf-8')
