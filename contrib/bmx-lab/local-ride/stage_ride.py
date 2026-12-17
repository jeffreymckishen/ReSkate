"""Assemble the offline trial from verified local inputs. Never edit the game or a live mod in place."""
import argparse
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory


MATRIX = "7d82f9e7eff6e5909501b451dfcc0225ca413f1eaf049317ac1f169562a29ae0"
PACK = "4ce6ddd70ad78f082c4395ca4beb538c6b4efd884455eef0c929535a9259814d"
RUNTIME = "099b534f7b07cd5652f1d977c5f12e0259f04439"
RIDE = "4ae31639e7e42a89c9d3159eef8d654bf3e61f66"


def checked(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest.lower():
        raise ValueError(f"Unexpected input bytes in {path}")
    return data


def assemble(source, pack):
    matrix = json.loads(checked(source / "Test/two_cycle_tests.json", MATRIX))
    expected = json.loads(checked(source / "bike/pack-files.json", PACK))
    files = {name: checked(pack / name, row["sha256"]) for name, row in expected.items()}
    for row in matrix["runtime_files"]:
        name = row["source"]
        files[name] = checked(source / name, row["sha256"])
    files["CREDITS.md"] = (source / "CREDITS.md").read_bytes()

    # This is the local trial configuration. Public source and the test suite keep the inactive entry.
    main = files["plugin/main.lua"]
    for flag in (b"EXPERIMENTAL_ADMITTED", b"SESSION_RENEWABLE", b"BIKE_MODE_DEFAULT"):
        old = b"local " + flag + b"=false"
        if main.count(old) != 1:
            raise ValueError("Expected the inactive round 19 entry")
        main = main.replace(old, b"local " + flag + b"=true")
    files["plugin/main.lua"] = main
    manifest = json.loads(files["reskate-plugin.json"])
    manifest["permissions"].append("world.physics.follow.session")
    manifest["permissions"].append("camera")
    files["reskate-plugin.json"] = (json.dumps(manifest, indent=2) + "\n").encode()
    return files


def stage(source, pack, destination, verify=False):
    files = assemble(source, pack)
    if verify:
        installed = {p.relative_to(destination).as_posix(): p.read_bytes()
                     for p in destination.rglob("*") if p.is_file()}
        if installed != files:
            raise ValueError("Installed mod differs from the verified build")
    else:
        if destination.exists() or destination.is_symlink():
            raise FileExistsError(destination)
        destination.parent.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=destination.parent) as temp:
            root = Path(temp) / "BMX"
            for name, data in files.items():
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
            root.rename(destination)
    print(f"{len(files)} files, SDK {RUNTIME[:8]}, ride {RIDE[:8]} with grinds, side hops, balance, free spins and optional follow camera, {destination}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("pack", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    stage(args.source, args.pack, args.destination, args.verify)
