"""Assemble the native tool's explicit corresponding-source scope, without SDK history or game content."""
from pathlib import Path
import argparse
import importlib.util
import shutil
import tempfile


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
FIXED = (
    'LICENSE', 'contrib/bmx-lab/build_native_bike_pack.cpp',
    'Engine/Core/Platform/memory.h', 'Engine/Core/Platform/path_text.h', 'Engine/Core/Text/ascii.h',
    'Engine/Game/Build/image_identity.cpp', 'Engine/Game/Build/image_identity.h', 'Engine/Game/Build/supported_build.h',
    'External/manifest.json', 'External/README.md',
    'External/miniz/miniz.c', 'External/miniz/miniz.h', 'External/miniz/LICENSE.txt',
    'External/lz4/lz4.c', 'External/lz4/lz4.h', 'External/lz4/LICENSE',
    'External/bcdec/bcdec.h', 'External/bcdec/LICENSE.txt', 'External/zstd/LICENSE', 'External/zstd/COPYING',
)
MODEL_TOOLS = ('build_bike_pack.py', 'lighten_free_model.py', 'fbx_binary.py', 'mesh_decimate.py',
               'prepare_free_native_parts.py', 'prepare_native_parts.py', 'prepare_free_native_textures.py',
               'validate_lightened_bike.py', 'prepare_release_inputs.py', 'free_model_parts.json')


def source_paths():
    paths = set(FIXED)
    for name in ('native_db', 'game_archives', 'game_bundles', 'game_textures', 'item_thumbnails'):
        paths.update(f'Engine/Vfs/{name}{suffix}' for suffix in ('.cpp', '.h'))
    for suffix in ('*.cpp', '*.h'):
        paths.update(path.relative_to(REPO).as_posix() for path in (REPO / 'Engine/Resource').glob(suffix))
    paths.update(path.relative_to(REPO).as_posix() for path in (REPO / 'External/zstd/lib').rglob('*') if path.is_file())
    paths.update(f'assets/models/bmx/{name}' for name in MODEL_TOOLS)
    # These are this setup tool's sources and its own tests/docs, not generated release data.
    paths.update(path.relative_to(REPO).as_posix() for path in HERE.rglob('*') if path.is_file()
                 and path.suffix in ('.py', '.ps1', '.md', '.txt') and '__pycache__' not in path.parts)
    return paths


def prepare(output):
    import json
    spec = importlib.util.spec_from_file_location('bmx_contract', HERE / 'install_bmx.py')
    contract = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(contract)
    contract.closed_game()
    source = REPO / 'contrib/bmx-lab/bmx-playable-experimental'
    output = contract.new_output(output, REPO, REPO / '__not_a_game__')
    paths = source_paths()
    paths.update(f'contrib/bmx-lab/bmx-playable-experimental/{name}' for name in contract.source_inventory(source))
    with tempfile.TemporaryDirectory(prefix='.bmx-builder-source-', dir=output.parent) as temporary:
        stage = Path(temporary) / 'source'
        for name in sorted(paths):
            contract.relative_name(name)
            original = contract.no_links(REPO / name)
            destination = stage / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(original, destination)
        files = contract.inventory(stage)
        if any('standalone' in Path(name).parts or name.endswith(('.zip', '.toc', '.cas', '.dll', '.exe')) for name in files):
            raise ValueError('Unexpected game, binary or standalone data in the source offer')
        (stage / 'source-files.json').write_text(json.dumps(files, indent=2, sort_keys=True) + '\n',
                                               encoding='utf-8', newline='\n')
        contract.closed_game()
        contract.new_output(output, REPO, REPO / '__not_a_game__')
        stage.rename(output)
    return len(files)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    print(f'Prepared {prepare(args.output)} corresponding source files; no publication performed.')
