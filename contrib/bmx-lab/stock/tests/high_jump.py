"""Exercise the shipping Ride implementation with a one-step delayed force pipeline."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
from receipts_runner import runner_path, stage

tests = Path(__file__).resolve().parent
runner = runner_path()
source = Path(sys.argv[1]).resolve() if len(sys.argv)>1 else tests.parent/'package'
with TemporaryDirectory(prefix="bmx-drop-") as d:
    tmp = Path(d)
    stage(tmp, source)
    harness, sep, _ = (tmp / 'ride_fall_tests.lua').read_text(encoding='utf-8-sig').partition('function T.run()')
    assert sep
    (tmp / 'high_jump.lua').write_text(harness+(tests / 'high_jump.lua').read_text(encoding='utf-8'),encoding='utf-8')
    rc = run([runner, tmp, 'high_jump'], timeout=90)
    sys.exit(rc.returncode)
