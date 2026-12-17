"""Run the banked rear manual and steering cases on the installed Luau modules or a ZIP."""
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
from receipts_runner import runner_path, stage
source = Path(sys.argv[1]) if len(sys.argv) > 1 else here.parent / "package"
runner = runner_path()
with tempfile.TemporaryDirectory(prefix="bmx_rear_manual_") as tmp:
    scratch = Path(tmp)
    stage(scratch, source)
    # Use the actual ride fixture, public receipt shape and real contact decoder.
    header = (scratch / "ride_fall_tests.lua").read_bytes().split(b"function T.run()", 1)[0]
    (scratch / "rear_manual.lua").write_bytes(header + (here / "rear_manual.lua").read_bytes())
    subprocess.run([str(runner), tmp, "rear_manual"], check=True, timeout=240)
