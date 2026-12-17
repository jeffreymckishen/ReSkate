"""Check wheel recovery in the production ride pipeline from a BMX package or ZIP."""
from pathlib import Path
from subprocess import run
import sys
from tempfile import TemporaryDirectory

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests))
from receipts_runner import runner_path, stage


runner = runner_path()
source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else tests.parent / "package"
with TemporaryDirectory(prefix="bmx-buried-wheel-") as directory:
    tmp = Path(directory)
    stage(tmp, source)
    harness, sep, _ = (tmp / "ride_fall_tests.lua").read_text(encoding="utf-8-sig").partition("function T.run()")
    assert sep
    suite = (tests / "buried_wheel.lua").read_text(encoding="utf-8")
    (tmp / "buried_wheel.lua").write_text(harness + suite, encoding="utf-8")
    sys.exit(run([runner, tmp, "buried_wheel"], timeout=90).returncode)
