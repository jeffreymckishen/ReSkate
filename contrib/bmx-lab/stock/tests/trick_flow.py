"""Replay curved flicks and two-hop combos on an unpacked mod or release ZIP."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

here = Path(__file__).resolve().parent
stock = here.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(stock / "tests"))
from receipts_runner import runner_path, stage

source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else stock / "package"
runner = runner_path()

with TemporaryDirectory(prefix="bmx-flow-") as tmp:
    target = Path(tmp)
    stage(target, source)
    # The fixture injects its own mapper. Give it the live controller settings.
    fixture = target / "ride_runtime_tests.lua"
    text = fixture.read_text(encoding="utf-8")
    original = "f.mapping=Mapping.new()"
    assert text.count(original) == 1
    fixture.write_text(text.replace(original, "f.mapping=Mapping.new(Ride.controller_input)"), encoding="utf-8")
    constructors = (target / "measured_landing_tests.lua").read_text(encoding="utf-8")
    prefix, marker, _ = constructors.partition("function Tests.run()")
    assert marker
    failed = []
    for name, prelude in (("diagonal", ""), ("skid_links", prefix)):
        case = (here / (name + ".lua")).read_text(encoding="utf-8")
        (target / (name + ".lua")).write_text(prelude + case, encoding="utf-8")
        if subprocess.run([runner, target, name], timeout=90).returncode:
            failed.append(name)
    if failed:
        sys.exit("Failed " + ", ".join(failed))
