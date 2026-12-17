"""Run the BMX port's assertions on the actual packaged modules using the vendored Luau test runner."""
from pathlib import Path
import re
import sys
import tempfile
import zipfile
import subprocess

tests = Path(__file__).resolve().parent
archive = Path(sys.argv[1]) if len(sys.argv)>1 else tests.parent/'BMX-0.2.41.zip'
sys.path.insert(0, str(Path(__file__).resolve().parent))
from receipts_runner import runner_path
runner = runner_path()
suites = ['stock_follow_tests', 'lease_stock_tests', 'mount_controls_tests', 'receipts_tests', 'stock_ride', 'stock_ride_endurance', 'flight_handoff']

with zipfile.ZipFile(archive) as z, tempfile.TemporaryDirectory(prefix="bmx-port-") as tmp:
    if b'"skater.control"' in z.read('reskate-plugin.json'):
        suites.append('drop_rider' if b'skater.set_velocity' in z.read('plugin/bike_runtime_core.lua') else 'rider_landing')
    dst=Path(tmp)
    for path in z.namelist():
        if re.fullmatch(r'plugin/[a-zA-Z0-9_]+\.lua',path):
            (dst/Path(path).name).write_bytes(z.read(path))
    (dst/'stock_app.lua').write_bytes(b'return function(reskate,require)\n'+(dst/'main.lua').read_bytes()+b'\nend\n')
    for name in suites+['stock_ride_fixture']:
        (dst/(name+'.lua')).write_bytes((tests/(name+'.lua')).read_bytes())
    for name in suites:
        if name=='receipts_tests':
            # Includes the legacy force fixture ported to public receipt fields.
            subprocess.run([sys.executable,str(tests/'receipts_runner.py'),str(archive),'--suite',name],check=True)
        elif name in ('rider_landing','drop_rider'):
            # Entry grants one lifecycle owner per VM. Run each exit path in a fresh VM.
            module=dst/(name+'.lua')
            module.rename(dst/'landing_fixture.lua')
            modes=['return','follow','level_unloading','unload','custom','owned','locked']
            if name=='drop_rider':
                modes=['success','waiting','busy','rejected','velocity','unload','ordinary']
            for mode in modes:
                print('Rider landing case',mode,flush=True)
                module.write_text('local fixture=require("./landing_fixture")\nreturn {run=function() return fixture.run("'+mode+'") end}\n',encoding='utf-8')
                subprocess.run([str(runner),str(dst),name],check=True)
        else:
            subprocess.run([str(runner),str(dst),name],check=True)
print('PASS all eight stock port suites on the archived source' if len(suites)==8 else 'PASS all seven stock port suites on the archived source')
