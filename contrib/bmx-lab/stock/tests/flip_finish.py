"""Test airborne flip rotation and landing credit with both existing ride fixtures."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests))
from receipts_runner import runner_path, stage

source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else tests.parent / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-flip-") as tmp:
    target = Path(tmp)
    stage(target, source)
    # Reuse the integrated ramp profile, force and contact harness from the fall suite.
    fall = (target / "ride_fall_tests.lua").read_text(encoding="utf-8")
    header = fall[:fall.index("function T.run()")]
    ride = fall[fall.index("    local function along(b)"):fall.index("    -- A full hop from a ride at speed")]
    ramp = fall[fall.index("    local function kicker(deg,height)"):fall.index("    case(function() -- A hard front tyre impact")]
    suite = tests / "flip_finish.lua"
    body = suite.read_text(encoding="utf-8")
    script = header + body.replace("    -- Ramp fixture", ride + ramp)
    (target / suite.name).write_text(script, encoding="utf-8")
    # Use the play profile and allow the single-ray lookup during a long drop.
    for name, old, new in [
        ("ride_runtime_tests", "f.mapping=Mapping.new()", "f.mapping=Mapping.new(Ride.controller_input)"),
        ("ride_score_wiring_tests", '            else error("unexpected query count "..tostring(#rays)) end',
         '            elseif #rays~=1 then error("unexpected query count "..tostring(#rays)) end'),
    ]:
        path = target / (name + ".lua")
        code = path.read_text(encoding="utf-8")
        assert code.count(old) == 1
        path.write_text(code.replace(old, new), encoding="utf-8")
    subprocess.run([runner, target, suite.stem], check=True, timeout=120)
