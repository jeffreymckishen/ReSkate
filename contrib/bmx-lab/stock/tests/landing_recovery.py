"""Exercise the packaged landing producer with the stock measured-contact fixture."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
from receipts_runner import runner_path, stage


source = Path(sys.argv[1]) if len(sys.argv) > 1 else here.parent / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-landing-recovery-") as tmp:
    target = Path(tmp)
    stage(target, source)
    fixture = (target / "measured_landing_tests.lua").read_text(encoding="utf-8")
    assert sys.argv[2:] in ([], ["--deck"])
    suite = "deck_guard" if sys.argv[2:] else "landing_recovery"
    cases = (here / (suite + ".lua")).read_text(encoding="utf-8")
    (target / (suite + ".lua")).write_text(
        fixture.split("function Tests.run()", 1)[0] + cases, encoding="utf-8"
    )
    subprocess.run([str(runner), tmp, suite], check=True)
