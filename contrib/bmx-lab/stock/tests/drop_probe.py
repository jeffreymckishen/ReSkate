"""Check the short wheel probe boundary against the packaged landing code."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from receipts_runner import runner_path, stage

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "package"
runner = runner_path()


with TemporaryDirectory(prefix="bmx-drop-probe-") as tmp:
    target = Path(tmp)
    stage(target, source)
    # Reuse the constructed frame, wheel ray and application receipt builder.
    measured = (target / "measured_landing_tests.lua").read_text(encoding="utf-8")
    fixture = measured.split("function Tests.run()", 1)[0]
    cases = (root / "tests/drop_probe.lua").read_text(encoding="utf-8")
    (target / "drop_probe.lua").write_text(fixture + cases, encoding="utf-8")
    subprocess.run([str(runner), tmp, "drop_probe"], check=True)
