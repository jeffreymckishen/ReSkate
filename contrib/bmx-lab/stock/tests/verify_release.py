"""Verify a stock BMX release and print a reproducible, package-only receipt."""
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import json
import re
import subprocess
import sys


root = Path(__file__).resolve().parents[1]
tests = root / 'tests'
archive = Path(sys.argv[1]).resolve()
builder = Path(__file__).resolve().parents[4] / 'build/win/Release/dingosdk_bmx_native_pack_builder.exe'
fpv = tests / 'zeex64-ReSkate_FPV_Drone-1.0.0.zip'
installed = root / 'play/Mods/BMX'
package = root / 'package'
expected_fpv = '7e713d81e96f052eb51ed18a2943ac0ecbb9ef133b66de9b5a0227869c93d524'


def digest(data):
    return sha256(data).hexdigest()


assert digest(fpv.read_bytes()) == expected_fpv
with ZipFile(archive) as z, ZipFile(fpv) as template, TemporaryDirectory(dir=tests) as tmp:
    assert z.testzip() is None
    names = sorted(z.namelist())
    assert len(names) == len({name.lower() for name in names}) == 58
    info = json.loads(z.read("manifest.json"))
    version = info['version_number']
    assert version in ('0.2.1','0.2.2','0.2.3','0.2.4','0.2.5','0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41')
    prefix = 'v'+version.replace('.','')+'-'
    results = root/('flight-check' if version=='0.2.2' else 'results'+version.replace('.',''))
    assert archive.name == f"{info['name']}-{info['version_number']}.zip"
    assert all(n in names for n in ["manifest.json","README.md","icon.png","reskate-plugin.json",".reskate-studio-patch"])
    assert not set(names).intersection({"BMXCourse","initfs_win32","ReSkate.dll","Skate.exe"})
    for folder in (installed, package):
        assert names == sorted(p.relative_to(folder).as_posix() for p in folder.rglob('*') if p.is_file())
        assert all(z.read(n) == (folder/n).read_bytes() for n in names)
    assert all(b'reskate/drone/' not in z.read(n) for n in names if n.endswith(".lua"))
    tst = Path(tmp)
    z.extractall(tst/'BMX')
    template.extractall(tst/'FPV')
    check = subprocess.run([builder, "--check-own-names", tst/'BMX', tst/'FPV', root/'play'],
                           capture_output=True, text=True, check=True)
    assert 'own names: PASS' in check.stdout
    assert all(f"C{i} PASS" in check.stdout for i in range(1,11))
    (root/(prefix+'names.log')).write_text(check.stdout, encoding='utf-8')
    data = dict(archive=archive.name,sha256=digest(archive.read_bytes()),size=archive.stat().st_size,
                fpv=fpv.name,fpv_sha256=expected_fpv,files={n:digest(z.read(n)) for n in names})
for log, value in [(prefix+'port.log','PASS all eight' if version in ('0.2.5','0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'PASS all seven' if version!='0.2.1' else 'PASS all six'), (prefix+'ctest.log','100% tests passed out of 75'),
                   (prefix+'host.log',data['sha256']), (prefix+'host.log','PASS F8 stock latch'),
                   (prefix+'scoring.log','cases=34 assertions=908'), (prefix+'grind.log','PASS grind_ride_tests'),
                   (prefix+'pair.log','PASS both priority orders'), ('tests/terrain/terrain-results.log',data['sha256']),
                   (prefix+'bmx.log','31/31, 973 cases, 1638009 assertions' if version in ('0.2.3','0.2.4','0.2.5','0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else '31/31, 973 cases, 1638005 assertions')]:
    assert value in (root/log).read_text(encoding='utf-8-sig'), (log,value)
if version in ('0.2.3','0.2.4','0.2.5','0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    for key, proof in [('drop', 'module=drop_landings cases=26 assertions=72'),
                       ('drop','module=wall_takeoffs cases=5 assertions=8'),
                       ('bankdrop','module=bank_drop cases=16 assertions=64' if version in ('0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'module=bank_drop cases=16 assertions=48'),
                       ('ramp', 'Terrain cases 52, assertions 168, failed 0'),
                       ('obstacles','module=obstacle_tests cases=48 assertions=2077' if version in ('0.2.40','0.2.41') else 'module=obstacle_tests cases=35 assertions=1550' if version in ('0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'module=obstacle_tests cases=23 assertions=308')]:
        assert proof in (root/(prefix+key+'.log')).read_text(encoding='utf-8-sig'), key
if version in ('0.2.4','0.2.5','0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert ('module=high_jump cases=28 assertions=159' if version in ('0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'module=high_jump cases=19 assertions=87' if version in ('0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'module=high_jump cases=19 assertions=68') in (root/(prefix+'high.log')).read_text(encoding='utf-8-sig')
    pitch_proof = 'module=edge_pitch cases=36 assertions=87' if version in ('0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'module=edge_pitch cases=19 assertions=52'
    assert pitch_proof in (root/(prefix+'edge.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    port_log=(root/(prefix+'port.log')).read_text(encoding='utf-8-sig')
    assert port_log.count('module=drop_rider cases=1 ')==7
    assert ('module=stock_follow_tests cases=31 assertions=291' if version in ('0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41') else 'module=stock_follow_tests cases=30 assertions=269') in port_log
if version in ('0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    for key, proof in [('city','module=city_scoring cases=21 assertions=4352'),
                       ('ledger','module=flip_ledger cases=16 assertions=82'),
                       ('recovery','module=landing_recovery cases=16 assertions=47')]:
        assert proof in (root/(prefix+key+'.log')).read_text(encoding='utf-8-sig'), key
if version in ('0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    for key,proof in [('links','module=settled_links cases=44 assertions=3346'),
                      ('roll','module=roll_recovery cases=38 assertions=6856')]:
        assert proof in (root/(prefix+key+'.log')).read_text(encoding='utf-8-sig'), key
if version in ('0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=drop_edge cases=45 assertions=696' in (root/(prefix+'dropedge.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=drop_probe cases=24 assertions=72' in (root/(prefix+'probe.log')).read_text(encoding='utf-8-sig')
    assert 'module=drop_scoring cases=30 assertions=11928' in (root/(prefix+'airscore.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=buried_wheel cases=29 assertions=176' in (root/(prefix+'buried.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    flow=(root/(prefix+'flow.log')).read_text(encoding='utf-8-sig')
    assert 'module=diagonal cases=68 assertions=6528' in flow
    assert 'module=skid_links cases=23 assertions=2790' in flow
if version in ('0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=bank_manual cases=96 assertions=517' in (root/(prefix+'manual.log')).read_text(encoding='utf-8-sig')
    drop_proof = 'module=drop_manual cases=72 assertions=360' if version=='0.2.15' else 'module=drop_manual cases=36 assertions=180'
    if version in ('0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
        drop_proof = 'module=drop_manual cases=144 assertions=720'
    assert drop_proof in (root/(prefix+'dropmanual.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=rear_manual cases=126 assertions=810' in (root/(prefix+'rear.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    reversal_proof = 'module=free_reversals cases=98 assertions=294'
    bank_proof = 'module=free_bank cases=90 assertions=456'
    if version in ('0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
        reversal_proof = 'module=free_reversals cases=116 assertions=578'
        bank_proof = 'module=free_bank cases=106 assertions=552'
        if version in ('0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
            bank_proof = 'module=free_bank cases=106 assertions=584'
    assert reversal_proof in (root/(prefix+'reversals.log')).read_text(encoding='utf-8-sig')
    assert bank_proof in (root/(prefix+'free.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=post_tests cases=309 assertions=1201' in (root/(prefix+'posts.log')).read_text(encoding='utf-8-sig')
    assert 'module=wall_approach cases=64 assertions=232' in (root/(prefix+'approach.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=deck_score cases=70 assertions=434' in (root/(prefix+'deckscore.log')).read_text(encoding='utf-8-sig')
    assert 'module=deck_guard cases=29 assertions=211' in (root/(prefix+'guard.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=deck_pitch cases=98 assertions=588' in (root/(prefix+'pitch.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=drop_window cases=141 assertions=802' in (root/(prefix+'window.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=flip_finish cases=36 assertions=180' in (root/(prefix+'finish.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    expected_turn='module=drop_turn cases=88 assertions=472' if version=='0.2.26' else 'module=drop_turn cases=56 assertions=280'
    if version in ('0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'): expected_turn='module=drop_turn cases=184 assertions=952'
    assert expected_turn in (root/(prefix+'dropturn.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=bank_slide cases=152 assertions=912' in (root/(prefix+'slide.log')).read_text(encoding='utf-8-sig')
if version=='0.2.41':
    assert 'module=bank_exit cases=266 assertions=1788' in (root/(prefix+'exit.log')).read_text(encoding='utf-8-sig')
elif version in ('0.2.39','0.2.40'):
    assert 'module=bank_exit cases=212 assertions=1464' in (root/(prefix+'exit.log')).read_text(encoding='utf-8-sig')
if version=='0.2.38':
    assert 'module=bank_exit cases=196 assertions=1352' in (root/(prefix+'exit.log')).read_text(encoding='utf-8-sig')
if version=='0.2.37':
    assert 'module=bank_exit cases=156 assertions=1044' in (root/(prefix+'exit.log')).read_text(encoding='utf-8-sig')
if version=='0.2.36':
    assert 'module=bank_exit cases=132 assertions=900' in (root/(prefix+'exit.log')).read_text(encoding='utf-8-sig')
if version=='0.2.35':
    assert 'module=bank_exit cases=72 assertions=480' in (root/(prefix+'exit.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=reverse_slide cases=72 assertions=522' in (root/(prefix+'reverse.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=bank_steer cases=104 assertions=634' in (root/(prefix+'steer.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    assert 'module=bank_guard cases=14 assertions=38' in (root/(prefix+'bankguard.log')).read_text(encoding='utf-8-sig')
    assert 'module=runout cases=120 assertions=1084' in (root/(prefix+'runout.log')).read_text(encoding='utf-8-sig')
    assert 'module=bank_lip cases=48 assertions=192' in (root/(prefix+'lip.log')).read_text(encoding='utf-8-sig')
if version=='0.2.31':
    assert 'module=runout cases=108 assertions=972' in (root/(prefix+'runout.log')).read_text(encoding='utf-8-sig')
if version in ('0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41'):
    for mode, name in [('hill', 'bank_hill'), ('grade', 'bank_grade')]:
        assert f'module={name} cases=72 assertions=552' in (root/(prefix+mode+'.log')).read_text(encoding='utf-8-sig')
if version=='0.2.29':
    assert 'module=bank_hill cases=72 assertions=504' in (root/(prefix+'hill.log')).read_text(encoding='utf-8-sig')
if version=='0.2.19':
    assert 'module=drop_turn cases=40 assertions=184' in (root/(prefix+'dropturn.log')).read_text(encoding='utf-8-sig')
if version=='0.2.5':
    assert (root/(prefix+'port.log')).read_text(encoding='utf-8-sig').count('module=rider_landing cases=1 ')==7
if version!='0.2.1':
    assert 'module=flight_handoff cases=2 assertions=27' in (root/(prefix+'port.log')).read_text(encoding='utf-8-sig')
    flight = tests/'neekgate-FPV_Drone-2.1.0.zip'
    flight_sha = digest(flight.read_bytes())
    assert flight_sha=='25b22391f9063786b99a381f0e21f138bd67a9983c8312a76571e3db595aae83'
    data.update(flight=flight.name,flight_sha256=flight_sha)
(results/'package-check.json').write_text(json.dumps(data,indent=2),encoding='utf-8')
print("PASS stock, ports, F8, scoring, terrain, grind, package and FPV mesh checks")
print(data["archive"], data["sha256"], len(names), "verified files")
