"""Run the step, post and ramp cases on the installed Luau modules or a ZIP."""
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
from receipts_runner import runner_path, stage
source = Path(sys.argv[1]) if len(sys.argv) > 1 else here.parent / "package"
runner = runner_path()
with tempfile.TemporaryDirectory(prefix="bmx_obstacles_") as tmp:
    scratch = Path(tmp)
    stage(scratch, source)
    # Use the actual ride fixture, public receipt shape and real contact decoder.
    header = (scratch / "ride_fall_tests.lua").read_bytes().split(b"function T.run()", 1)[0]
    assert sys.argv[2:] in ([], ["--posts"], ["--approach"])
    suite = {"--posts": "post_tests", "--approach": "wall_approach"}.get(
        sys.argv[2] if sys.argv[2:] else None, "obstacle_tests"
    )
    (scratch / (suite + ".lua")).write_bytes(header + (here / (suite + ".lua")).read_bytes())
    subprocess.run([str(runner), tmp, suite], check=True, timeout=90)
