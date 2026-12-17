"""Exercise the production BMX ForceStage and Ride modules against constructed terrain.

Run with no arguments to use stock/package or pass the matching Thunderstore ZIP.
The rig uses only the harness definitions of the older Luau suites, never their
copies of the BMX modules. Generated files stay in this directory.
"""
from hashlib import sha256
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile


HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from receipts_runner import FIXTURES as FIXTURE, runner_path
RUNNER = runner_path()


def modules(source):
    if source.is_dir():
        return {p.name: p.read_bytes() for p in (source / "plugin").glob("*.lua")}
    with ZipFile(source) as archive:
        return {name[7:]: archive.read(name) for name in archive.namelist()
                if re.fullmatch(r"plugin/[A-Za-z0-9_]+\.lua", name)}


def setup(suite):
    name = {"banks": "bike_physics_tests", "pegs": "grind_ride_tests"}[suite]
    before, mark, _ = (FIXTURE / (name + ".lua")).read_text(encoding="utf-8-sig").partition("function T.run()")
    assert mark and "function T.run()" not in before
    if suite == "pegs":
        # Target stock receipts and route synthetic brake pressure into the actual input mapper.
        assert before.count('cleanup_disposition="none"') == 2
        assert before.count("b=false,right_stick=") == 1
        before = before.replace(',cleanup_disposition="none"', '')
        before = before.replace('require("./ride_runtime_qualified_fixture")', 'require("./ride_runtime")')
        before = before.replace("b=false,right_stick=", "b=w.brake==true,right_stick=")
    return before + (HERE / (suite + ".lua")).read_text(encoding="utf-8-sig")


def main():
    source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else HERE.parents[1] / "package"
    scripts = modules(source)
    assert {"forces.lua", "ride_runtime.lua", "grind_runtime.lua"} <= scripts.keys()
    assert not {"banks.lua", "pegs.lua", "sim_world.lua"} & scripts.keys()
    digest = sha256()
    for name, data in sorted(scripts.items()):
        digest.update(name.encode() + b"\0" + sha256(data).digest())
    log = [f"Source {source.name}, {len(scripts)} production Lua modules, combined SHA-256 {digest.hexdigest()}"]
    if source.is_file():
        log.append(f"Archive SHA-256 {sha256(source.read_bytes()).hexdigest()}")
    with TemporaryDirectory(prefix="stage-", dir=HERE) as stage:
        tmp = Path(stage)
        for name, data in scripts.items():
            (tmp / name).write_bytes(data)
        (tmp / "sim_world.lua").write_bytes((FIXTURE / "sim_world.lua").read_bytes())
        for suite in ["banks", "pegs"]:
            (tmp / (suite + ".lua")).write_text(setup(suite), encoding="utf-8")
            p = subprocess.run([str(RUNNER), str(tmp), suite], capture_output=True, text=True, timeout=120)
            print(p.stdout, p.stderr, flush=True)
            if p.returncode or "cases=" not in p.stdout:
                return 1
            log.append(p.stdout.strip())
    (HERE / "terrain-results.log").write_text("\n".join(log) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
