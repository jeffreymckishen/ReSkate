"""Exercise delayed wheel contact with mirrored landing slopes and kickers."""
import sys
sys.dont_write_bytecode = True
import subprocess
from tempfile import TemporaryDirectory
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from run_terrain import FIXTURE, HERE, RUNNER, modules

def main():
    source = Path(sys.argv[1]).resolve() if len(sys.argv)>1 else HERE.parents[1] / "package"
    scripts = modules(source)
    common, marker, _ = (FIXTURE / "bike_physics_tests.lua").read_text(encoding="utf-8-sig").partition("function T.run()")
    assert marker
    cases=(HERE / "ramp_landing.lua").read_text(encoding="utf-8-sig")
    with TemporaryDirectory(dir=HERE,prefix="ramp-") as stage:
        path=Path(stage)
        for name,data in scripts.items():
            (path/name).write_bytes(data)
        (path/"sim_world.lua").write_bytes((FIXTURE/"sim_world.lua").read_bytes())
        (path/"ramp_landing.lua").write_text(common+cases,encoding="utf-8")
        print("Module source", source.name, flush=True)
        p=subprocess.run([str(RUNNER),stage,"ramp_landing"],timeout=120)
        return p.returncode

if __name__=="__main__":
    raise SystemExit(main())
