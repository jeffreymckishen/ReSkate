"""Run moving high jumps over a bank's leading edge against a package or ZIP."""
from pathlib import Path
from subprocess import run
import sys
from tempfile import TemporaryDirectory

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests))
from receipts_runner import runner_path, stage


runner = runner_path()
source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else tests.parent / "package"
with TemporaryDirectory(prefix="bmx-drop-edge-") as directory:
    tmp = Path(directory)
    stage(tmp, source)
    harness, sep, _ = (tmp / "ride_fall_tests.lua").read_text(encoding="utf-8-sig").partition("function T.run()")
    assert sep
    if sys.argv[2:] not in ([], ["--bank"]):
        sys.exit("Usage: drop_edge.py PACKAGE [--bank]")
    name = "bank_guard" if sys.argv[2:] else "drop_edge"
    suite = (tests / (name + ".lua")).read_text(encoding="utf-8")
    (tmp / (name + ".lua")).write_text(harness + suite, encoding="utf-8")
    sys.exit(run([runner, tmp, name], timeout=90).returncode)
