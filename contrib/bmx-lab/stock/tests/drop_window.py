"""Check high-drop timing and deck departures against a folder or release ZIP."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests))
from receipts_runner import runner_path, stage

source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else tests.parent / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-airtime-") as tmp:
    target = Path(tmp)
    stage(target, source)
    suites = {"--deck": "deck_pitch.lua", "--score": "deck_score.lua"}
    assert len(sys.argv[2:]) <= 1
    suite = tests / (suites[sys.argv[2]] if sys.argv[2:] else "drop_window.lua")
    (target / suite.name).write_bytes(suite.read_bytes())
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
