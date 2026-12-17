"""Replay city scoring inputs against the unpacked mod or a Thunderstore ZIP."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests))
from receipts_runner import runner_path, stage

source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else tests.parent / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-city-scoring-") as tmp:
    target = Path(tmp)
    stage(target, source)
    suite = tests / "city_scoring.lua"
    (target / suite.name).write_bytes(suite.read_bytes())
    subprocess.run([runner, target, suite.stem], check=True, timeout=90)
