"""Check the shipped scorer with constructed force receipts and simultaneous flip events."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
from receipts_runner import runner_path, stage


source = Path(sys.argv[1]) if len(sys.argv) > 1 else here.parent / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-flip-ledger-") as tmp:
    target = Path(tmp)
    stage(target, source)
    fixture = (target / "score_runtime_tests.lua").read_text(encoding="utf-8")
    cases = (here / "flip_ledger.lua").read_text(encoding="utf-8")
    (target / "flip_ledger.lua").write_text(
        fixture.split("function Tests.run()", 1)[0] + cases, encoding="utf-8"
    )
    subprocess.run([str(runner), tmp, "flip_ledger"], check=True)
