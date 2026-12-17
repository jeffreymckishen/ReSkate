"""Exercise barspin landings into both manual types using the production input map."""
from pathlib import Path
import subprocess,sys
from tempfile import TemporaryDirectory
here=Path(__file__).resolve().parent
root=here.parent
sys.path.insert(0,str(root/'tests'))
from receipts_runner import runner_path, stage
runner = runner_path()
def change(p,x,y):
    s=p.read_text(encoding='utf-8')
    assert s.count(x)==1,x
    p.write_text(s.replace(x,y),encoding='utf-8')
with TemporaryDirectory(prefix='drop_manual-bmx-') as tmp:
    z=Path(tmp)
    stage(z, Path(sys.argv[1]).resolve())
    w=z/'ride_score_wiring_tests.lua'
    change(w,'Fixtures.fixture({actual_contact=true,models=', 'Fixtures.fixture({actual_contact=true,ride_options={manual_unassisted=options.free},models=')
    change(w,'or selection=="manual" and -.53 or 0', 'or type(selection)=="number" and selection or selection=="manual" and -.53 or 0')
    change(w,'            else error("unexpected query count "..tostring(#rays)) end','            elseif #rays~=1 then error("unexpected query count "..tostring(#rays)) end')
    change(z/'ride_runtime_tests.lua','f.mapping=Mapping.new()','f.mapping=Mapping.new(Ride.controller_input)')
    (z/'drop_manual.lua').write_bytes((here/'drop_manual.lua').read_bytes())
    sys.exit(subprocess.run([runner,z,'drop_manual'],timeout=180).returncode)
