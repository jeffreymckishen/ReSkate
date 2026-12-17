"""Run the stock conflict checker and compare native assets and material rows after merging in each priority order."""
from pathlib import Path
import zipfile
import shutil
import subprocess
import sys
import tempfile
from hashlib import sha256

here = Path(__file__).resolve().parent
stock = here.parents[1]
bike = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else stock / "package"
drone = here.parent / "zeex64-ReSkate_FPV_Drone-1.0.0.zip"
exe = here / "out/Release/bmx_fpv_check.exe"
native = (
    ".reskate-studio-patch", "layout.toc", "manifest.json",
    "Win32/configurations/layout/initialinstallpackage/cas_01.cas",
    "Win32/levels/game/dingolevel_root/dingolevel_root.toc",
)

def extract(src, dst):
    with zipfile.ZipFile(src) as archive:
        for name in native:
            archive.extract(name, dst)
        if "initfs_win32" in archive.namelist():
            archive.extract("initfs_win32", dst)

def check(first):
    with tempfile.TemporaryDirectory(dir=here, prefix="pair-") as path:
        mods = Path(path) / "Mods"
        if bike.is_file():
            extract(bike, mods / "BMX")
        else:
            for name in native:
                dst = mods / "BMX" / name
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(bike / name, dst)
        extract(drone, mods / "FPV")
        print(f"Order {first} first", flush=True)
        for name in ["BMX", "FPV"]:
            for rel in native[-2:]:
                print(name, Path(rel).name, sha256((mods / name / rel).read_bytes()).hexdigest(), flush=True)
        subprocess.run([str(exe), str(stock / "play"), str(mods), first],
                       cwd=here, check=True, creationflags=subprocess.BELOW_NORMAL_PRIORITY_CLASS)
for order in ("BMX", "FPV"):
    check(order)
print("PASS both priority orders")
