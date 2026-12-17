"""Exercise bank landings after releasing a partial spin using the production input map."""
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
with TemporaryDirectory(prefix='drop_turn-bmx-') as tmp:
    z=Path(tmp)
    stage(z, Path(sys.argv[1]).resolve())
    w=z/'ride_score_wiring_tests.lua'
    change(w,'Fixtures.fixture({actual_contact=true,models=', 'Fixtures.fixture({actual_contact=true,ride_options={manual_unassisted=options.free},models=')
    change(w,'or selection=="manual" and -.53 or 0', 'or type(selection)=="number" and selection or selection=="manual" and -.53 or 0')
    change(w,'            else error("unexpected query count "..tostring(#rays)) end','            elseif #rays~=1 then error("unexpected query count "..tostring(#rays)) end')
    change(z/'ride_runtime_tests.lua','f.mapping=Mapping.new()','f.mapping=Mapping.new(Ride.controller_input)')
    (z/'drop_turn.lua').write_bytes((here/'drop_turn.lua').read_bytes())
    if sys.argv[2:] not in ([], ['--slide'], ['--hill'], ['--grade'], ['--runout'], ['--lip'], ['--steer'], ['--reverse'], ['--exit'], ['--steep'], ['--sweep']):
        sys.exit("Usage: drop_turn.py PACKAGE [--slide|--hill|--grade|--runout|--lip|--steer|--reverse|--exit|--steep|--sweep]")
    name='drop_turn'
    if sys.argv[2:] in (['--steer'], ['--reverse'], ['--exit']):
        name={'--steer':'bank_steer','--reverse':'reverse_slide','--exit':'bank_exit'}[sys.argv[2]]
        for file in ('runout.lua',name+'.lua'):
            (z/file).write_bytes((here/file).read_bytes())
    elif sys.argv[2:] in (['--steep'], ['--sweep']):
        name = 'steep_bank' if sys.argv[2] == '--steep' else 'steep_sweep'
        experiment = root / 'experiments' / 'steep-bank'
        (z / 'runout.lua').write_bytes((here / 'runout.lua').read_bytes())
        (z / (name + '.lua')).write_bytes((experiment / (name + '.lua')).read_bytes())
    elif sys.argv[2:]==['--lip']:
        name='bank_lip'
        (z/'bank_lip.lua').write_bytes((here/'bank_lip.lua').read_bytes())
    elif sys.argv[2:]==['--runout']:
        name='runout'
        (z/'runout.lua').write_bytes((here/'runout.lua').read_bytes())
    elif sys.argv[2:]==['--hill']:
        name='bank_hill'
        (z/'bank_hill.lua').write_text('local Tests=require("./drop_turn")\nreturn {run=Tests.hills}\n',encoding='utf-8')
    elif sys.argv[2:]==['--grade']:
        name='bank_grade'
        (z/'bank_grade.lua').write_text('local Tests=require("./drop_turn")\nreturn {run=Tests.grades}\n',encoding='utf-8')
    elif sys.argv[2:]:
        name='bank_slide'
        (z/'bank_slide.lua').write_text('local Tests=require("./drop_turn")\nreturn {run=Tests.slides}\n',encoding='utf-8')
    sys.exit(subprocess.run([runner,z,name],timeout=300).returncode)
