"""Prepare only owned inputs for the no-Python local BMX setup tool.

The build machine uses Python, the attributed bike data and its existing native
donor. Players receive only authored geometry/texture bytes and mesh measurements;
their setup reconstructs native headers, manifests and shaders locally.
"""
from pathlib import Path
import argparse
import importlib.util
import json
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SETUP = REPO / 'contrib/bmx-lab/local-package'
TOOL_LICENSES = ('External/bcdec/LICENSE.txt', 'External/miniz/LICENSE.txt',
                 'External/lz4/LICENSE', 'External/zstd/LICENSE', 'External/zstd/COPYING')
TEXTURES = ('albedo.info', 'albedo.pixels', 'normal.info', 'normal.pixels')
RECIPE = struct.Struct('<4sIIII6f')


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def git_identity(folder):
    """A supplied mod can belong to a different worktree than these packaging tools."""
    try:
        head = subprocess.run(['git', '-C', str(folder), 'rev-parse', 'HEAD'], capture_output=True, text=True)
        if head.returncode or re.fullmatch(r'[0-9a-f]{40}', head.stdout.strip()) is None:
            return {'commit': None, 'dirty': None}
        status = subprocess.run(['git', '-C', str(folder), 'status', '--porcelain', '--untracked-files=all', '--', '.'],
                                capture_output=True, text=True)
        return {'commit': head.stdout.strip(), 'dirty': bool(status.stdout.strip()) if not status.returncode else None}
    except OSError:
        return {'commit': None, 'dirty': None}


def mesh_recipe(row, geometry_bytes):
    """Only quantities measured from our model enter the shipping recipe."""
    vertices, faces = row['vertices'], row['triangles']
    if type(vertices) is not int or type(faces) is not int or \
            not 0 < vertices <= 65535 or not 0 < faces <= 50000 or \
            geometry_bytes != vertices * 32 + faces * 12:
        raise ValueError('Prepared model exceeds the fixed native geometry contract')
    bounds = row['bounds']
    if len(bounds) != 2 or any(len(value) != 3 for value in bounds):
        raise ValueError('Prepared model has no complete bounds')
    import math
    if any(not math.isfinite(value) or not -10 <= value <= 10 for corner in bounds for value in corner) or \
            any(bounds[0][axis] > bounds[1][axis] for axis in range(3)):
        raise ValueError('Prepared model bounds are invalid')
    return RECIPE.pack(b'BMXR', 1, vertices, faces, geometry_bytes, *bounds[0], *bounds[1])


def copy_prepared_parts(original, target, rows, part_names):
    if target.exists() or [row['part'] for row in rows] != list(part_names):
        raise ValueError('Prepared parts need a new folder and the exact eight authored parts')
    target.mkdir(parents=True)
    for row in rows:
        name = row['part']
        geometry = (original / f'{name}.geom').read_bytes()
        (target / f'{name}.meshrecipe').write_bytes(mesh_recipe(row, len(geometry)))
        (target / f'{name}.geom').write_bytes(geometry)
        (target / f'{name}.tri').write_bytes((original / f'{name}.tri').read_bytes())
    (target / 'part-list.txt').write_text('\n'.join(part_names) + '\n', encoding='ascii', newline='\n')


def prepared_inventory(folder, part_names, contract):
    files = contract.inventory(folder)
    expected = {'parts/part-list.txt'} | {f'parts/{name}{suffix}' for name in part_names
                                               for suffix in ('.geom', '.tri', '.meshrecipe')} | \
        {f'textures/{name}' for name in TEXTURES}
    if set(files) != expected:
        raise ValueError('Prepared release inputs contain unexpected files; native headers must stay local')
    return files


def native_inventory(path, contract):
    result = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(result, dict) or set(result) != contract.PACK_FILES:
        raise ValueError('Expected native inventory must name exactly the five installed native files')
    for row in result.values():
        if not isinstance(row, dict) or set(row) != {'bytes', 'sha256'} or \
                not isinstance(row['bytes'], int) or row['bytes'] <= 0 or \
                not isinstance(row['sha256'], str) or len(row['sha256']) != 64 or \
                any(char not in '0123456789abcdefABCDEF' for char in row['sha256']):
            raise ValueError('Invalid expected native inventory entry')
        row['sha256'] = row['sha256'].lower()
    return result


def prepare(source, game, donor, builder, output, *, expected_native=None, runtime_requirements=None):
    contract = load('bmx_install_contract', SETUP / 'install_bmx.py')
    contract.closed_game()
    source, game, donor = contract.no_links(source), contract.no_links(game), contract.no_links(donor)
    builder = contract.no_links(builder)
    output = contract.new_output(output, source, game)
    sources = contract.source_inventory(source)
    game_before = contract.game_inventory(game)
    donor_before = contract.donor_identity(donor)
    builder_before = contract.digest(builder)
    expected = native_inventory(expected_native, contract) if expected_native else None
    runtime = contract.runtime_contract(runtime_requirements, source, require_qualified=False) if runtime_requirements else None
    source_identity = git_identity(source)
    packaging_identity = git_identity(REPO)
    # Import the existing writers only on the build machine, not in the player setup.
    sys.path.insert(0, str(HERE))
    pack = load('bmx_native_input_writer', HERE / 'build_bike_pack.py')
    report = json.loads((source / 'bike/bike-data.json').read_text(encoding='utf-8'))
    objects = pack.lf.read_geometry(source / 'bike/bike-geometry.npz')
    with tempfile.TemporaryDirectory(prefix='.bmx-release-inputs-', dir=output.parent) as scratch:
        work = Path(scratch)
        stage = work / 'package'
        stage.mkdir()
        pack.unpack_template(pack.template_zip(donor), work / 'template')

        def run(command):
            contract.closed_game()
            pack.run(command)
            contract.closed_game()

        run([builder, '--extract-template', work / 'template', work / 'inspection', game])
        rows = pack.write_parts(objects, work / 'inspection', work / 'original-parts')
        copy_prepared_parts(work / 'original-parts', stage / 'prepared/parts', rows, pack.lf.PARTS)
        run([builder, '--check-prepared-parts', stage / 'prepared/parts', work / 'original-parts',
             work / 'template', game])
        pack.module('prepare_free_native_textures').prepare(source / 'bike', work / 'textures')
        textures = stage / 'prepared/textures'
        textures.mkdir()
        for name in TEXTURES:
            shutil.copyfile(work / 'textures' / name, textures / name)
        prepared = prepared_inventory(stage / 'prepared', pack.lf.PARTS, contract)
        for name in sorted(sources):
            target = stage / 'mod' / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source / name, target)
        tools = stage / 'tools'
        tools.mkdir()
        shutil.copyfile(builder, tools / 'dingosdk_bmx_native_pack_builder.exe')
        shutil.copyfile(SETUP / 'Setup-BMX.ps1', stage / 'Setup-BMX.ps1')
        shutil.copyfile(SETUP / 'Launch-BMX.ps1', stage / 'Launch-BMX.ps1')
        shutil.copyfile(SETUP / 'PLAYER-README.md', stage / 'README.md')
        shutil.copyfile(REPO / 'LICENSE', stage / 'LICENSE')
        for name in TOOL_LICENSES:
            destination = stage / 'LICENSES' / Path(name).relative_to('External')
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPO / name, destination)
        if expected is not None:
            (stage / 'expected-native-files.json').write_text(json.dumps(expected, indent=2, sort_keys=True) + '\n',
                                                              encoding='utf-8', newline='\n')
        if runtime is not None:
            (stage / 'runtime-requirements.json').write_text(json.dumps(runtime, indent=2, sort_keys=True) + '\n',
                                                            encoding='utf-8', newline='\n')
        provenance = {
            'schema': 1, 'kind': 'reskate-bmx-authored-inputs', 'playable_release_qualified': False,
            'source_git_commit': source_identity['commit'], 'source_git_dirty': source_identity['dirty'],
            'packaging_source_git_commit': packaging_identity['commit'],
            'packaging_source_git_dirty': packaging_identity['dirty'],
            'local_donor_sha256': donor_before, 'builder_sha256': builder_before,
            'model_source': report['source'], 'source_admitted': contract.admitted(source),
            'source_files': sources, 'prepared_files': prepared,
            'recipe_format': 'BMXR v1: bounds, vertex/face count and owned geometry byte count only',
            'native_recipe_parity': 'All eight locally reconstructed headers match the existing writer byte for byte.',
        }
        (stage / 'BUILD-PROVENANCE.json').write_text(json.dumps(provenance, indent=2, sort_keys=True) + '\n',
                                                   encoding='utf-8', newline='\n')
        if contract.source_inventory(source) != sources or contract.game_inventory(game) != game_before or \
                contract.donor_identity(donor) != donor_before or contract.digest(builder) != builder_before:
            raise ValueError('An input changed during preparation; no package was written')
        if contract.source_inventory(stage / 'mod') != sources:
            raise ValueError('The prepared mod differs from the validated source')
        files = contract.inventory(stage)
        if any(name.endswith(('.mesh', '.toc', '.cas', '.zip', '.dll')) or 'initfs_win32' in name for name in files):
            raise ValueError('The distributable contains a native donor or game file')
        (stage / 'package-files.json').write_text(json.dumps(files, indent=2, sort_keys=True) + '\n',
                                                 encoding='utf-8', newline='\n')
        contract.closed_game()
        contract.new_output(output, source, game)
        stage.rename(output)
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--source', type=Path, default=REPO / 'contrib/bmx-lab/bmx-playable-experimental')
    parser.add_argument('--game-root', type=Path, required=True)
    parser.add_argument('--template', type=Path, required=True, help='Existing local pinned FPV donor; never shipped')
    parser.add_argument('--builder', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--expected-native-files', type=Path,
                        help='Optional qualified native inventory, metadata only; required for player Install')
    parser.add_argument('--runtime-requirements', type=Path,
                        help='Optional qualified runtime identity/permissions receipt; required for player Install')
    args = parser.parse_args()
    try:
        files = prepare(args.source, args.game_root, args.template, args.builder, args.output,
                        expected_native=args.expected_native_files, runtime_requirements=args.runtime_requirements)
        print(f'Prepared {len(files)} owned package files. No playable qualification or activation is implied.')
        return 0
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        print(f'Package preparation stopped: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
