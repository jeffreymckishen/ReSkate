"""Test broadside landings and linked names on the release ZIP or unpacked package."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests))
from receipts_runner import runner_path, stage

source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else tests.parent / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-roll-recovery-") as tmp:
    target = Path(tmp)
    stage(target, source)
    # The fixture injects a mapper. Give it the same settings as bike_runtime_core.
    fixture = target / "ride_runtime_tests.lua"
    text = fixture.read_text(encoding="utf-8")
    original = "f.mapping=Mapping.new()"
    assert text.count(original) == 1
    fixture.write_text(text.replace(original, "f.mapping=Mapping.new(Ride.controller_input)"), encoding="utf-8")
    suite = tests / "roll_recovery.lua"
    (target / suite.name).write_bytes(suite.read_bytes())
    subprocess.run([runner, target, suite.stem], check=True, timeout=90)
