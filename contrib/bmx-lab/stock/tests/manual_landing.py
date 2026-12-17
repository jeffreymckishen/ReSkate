"""Test the shipped landing code with constructed wheel contacts and an integrated Luau ride."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from receipts_runner import runner_path, stage

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "package"
runner = runner_path()


def substitute(path, before, after):
    text = path.read_text(encoding="utf-8")
    assert text.count(before) == 1, before
    path.write_text(text.replace(before, after), encoding="utf-8")


with TemporaryDirectory(prefix="bmx-manual-landing-") as tmp:
    target = Path(tmp)
    stage(target, source)
    # Give the existing integrated fixture the same two analog directions
    # and balance setting the plugin supplies. Leave production code alone.
    wiring = target / "ride_score_wiring_tests.lua"
    substitute(wiring, "Fixtures.fixture({actual_contact=true,models=",
               "Fixtures.fixture({actual_contact=true,ride_options={manual_unassisted=options.free},models=")
    substitute(wiring, 'or selection=="manual" and -.53 or 0',
               'or type(selection)=="number" and selection or selection=="manual" and -.53 or 0')
    # Reuse the constructed frame, wheel ray and application receipt builder.
    measured = (target / "measured_landing_tests.lua").read_text(encoding="utf-8")
    fixture = measured.split("function Tests.run()", 1)[0]
    cases = (root / "tests/manual_landing.lua").read_text(encoding="utf-8")
    (target / "manual_landing.lua").write_text(fixture + cases, encoding="utf-8")
    subprocess.run([str(runner), tmp, "manual_landing"], check=True)
