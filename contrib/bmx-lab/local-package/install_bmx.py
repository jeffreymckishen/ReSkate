"""Prepare a local BMX candidate without distributing the native donor or game data.

The donor is an existing local input, never an asset of the release. Preparation
does not qualify or activate the plugin. Installation requires admitted source and
a matching, qualified native-pack inventory; neither is inferred from generation.
"""
from pathlib import Path, PurePosixPath
import argparse
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import zipfile


# These identities are the one supported build in Engine/Game/Build/supported_build.h.
GAME_FILES = {
    'Skate.exe': (144567168, 'fbce74d5e28ef525dbba2cb4adbebc13405bdbd88f31bc940bca45e4ae88b8f9'),
    'steam_api64.dll': (300928, '88b55dc33bfe9d8f998b72bf7074ebe0d21318a0b6dfdcca3530cb1e0c102a39'),
}
DATA_CHANGELIST = 29544144
DONOR_SHA256 = 'd79b054e94265e892fa6318870e0e6d9bee1dd16cd112659b9797426d872dd49'
DONOR_FILES = frozenset({
    '.reskate-studio-patch', 'initfs_win32', 'layout.toc',
    'Win32/configurations/layout/initialinstallpackage/cas_01.cas',
    'Win32/levels/game/dingolevel_root/dingolevel_root.toc',
})
PACK_FILES = frozenset((DONOR_FILES - {'initfs_win32'}) | {'BMX-NATIVE.txt'})
MODEL_FILES = {
    'bike-geometry.npz': '7ea90c50a63a826b9c4f69f341f320e8a233c989356445050d89f170f560a693',
    'albedo.png': 'a602067ced1d63e432ca7d1403becd9d79cee58a5164801b8ec3722972924848',
}
BIKE_FILES = frozenset({'README.md', 'bike-data.json', 'pack-files.json', *MODEL_FILES})
TOP_FILES = frozenset({'README.md', 'CREDITS.md', 'reskate-plugin.json', '.gitattributes'})
RUNNING_APPS = frozenset({'skate.exe', 'reskatelauncher.exe'})
SDK_FILES = {'runtime': 'ReSkate.dll', 'launcher': 'ReSkateLauncher.exe'}
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]


class InstallError(RuntimeError):
    pass


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as source:
        for block in iter(lambda: source.read(1024 * 1024), b''):
            value.update(block)
    return value.hexdigest()


def no_links(path):
    """A junction must not turn a new-folder install into a write elsewhere."""
    path = Path(path).absolute()
    for item in (path, *path.parents):
        if not item.exists() and not item.is_symlink():
            continue
        attrs = item.lstat()
        if stat.S_ISLNK(attrs.st_mode) or getattr(attrs, 'st_file_attributes', 0) & 0x400:
            raise InstallError(f'Links and junctions are not installation inputs: {item}')
    return path


def relative_name(name):
    path = PurePosixPath(name)
    if not name or '\\' in name or ':' in name or path.is_absolute() or \
            path.as_posix() != name or any(part in ('', '.', '..') for part in name.split('/')):
        raise InstallError(f'Unsafe package path: {name!r}')
    return path


def inventory(folder):
    root = no_links(folder)
    if not root.is_dir():
        raise InstallError(f'Folder is missing: {root}')
    files = {}
    for directory, dirs, names in os.walk(root, followlinks=False):
        for name in dirs:
            no_links(Path(directory) / name)
        for name in names:
            item = no_links(Path(directory) / name)
            relative = item.relative_to(root).as_posix()
            relative_name(relative)
            if not item.is_file():
                raise InstallError(f'Not a regular file: {item}')
            files[relative] = {'bytes': item.stat().st_size, 'sha256': digest(item)}
    return files


def source_inventory(source):
    """Only mod source and its attributed model enter a locally assembled mod."""
    files = inventory(source)
    selected = {}
    for name, row in files.items():
        path = PurePosixPath(name)
        if name in TOP_FILES or (len(path.parts) == 2 and path.parts[0] == 'bike' and
                                 path.name in BIKE_FILES) or \
                (len(path.parts) == 2 and path.parts[0] == 'plugin' and
                 re.fullmatch(r'[a-z0-9_]+\.lua', path.name)):
            selected[name] = row
        elif path.parts[0] == 'Test':
            # Test inputs stay in the source archive rather than the installed mod.
            continue
        else:
            raise InstallError(f'Unexpected source file; native data must be generated locally: {name}')
    required = {'reskate-plugin.json', 'CREDITS.md', 'README.md', 'plugin/main.lua'} | \
        {f'bike/{name}' for name in BIKE_FILES}
    if not required <= selected.keys():
        raise InstallError(f'Missing mod source: {sorted(required - selected.keys())}')
    for name, expected in MODEL_FILES.items():
        if selected[f'bike/{name}']['sha256'] != expected:
            raise InstallError(f'Authored model identity changed: {name}')
    report = json.loads((Path(source) / 'bike/bike-data.json').read_text(encoding='utf-8'))
    if report.get('format') != 'reskate-bmx-lightened-v1' or report.get('files') != MODEL_FILES:
        raise InstallError('The model provenance does not describe the attributed shipping data')
    return selected


def admitted(source):
    text = (Path(source) / 'plugin/main.lua').read_text(encoding='utf-8')
    return all(re.search(r'^local ' + flag + r'=true\s*$', text, re.MULTILINE)
               for flag in ('EXPERIMENTAL_ADMITTED', 'SESSION_RENEWABLE'))


def closed_game():
    if os.name != 'nt':
        raise InstallError('The local native pack generator is Windows-only')
    # Process enumeration does not rely on tasklist's optional WMI service.
    query = '$names=@([System.Diagnostics.Process]::GetProcesses() | ForEach-Object {$_.ProcessName}); ConvertTo-Json -InputObject $names -Compress'
    result = subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', query], capture_output=True,
                            text=True, check=True, encoding='utf-8', errors='replace')
    names = json.loads(result.stdout)
    if not isinstance(names, list) or not names or any(not isinstance(name, str) for name in names):
        raise InstallError('Cannot establish that the game and launcher are closed')
    if 'system' not in {name.casefold() for name in names}:
        raise InstallError('The process view is isolated; run setup from the normal Windows host session')
    running = {name.casefold() + '.exe' for name in names}
    active = sorted(RUNNING_APPS & running)
    if active:
        raise InstallError('Close these apps before generating or installing: ' + ', '.join(active))


def data_changelist(path):
    """Read the bounded native DB, rather than accepting a number found anywhere."""
    data = Path(path).read_bytes()
    if not 557 < len(data) <= 32 * 1024 * 1024 or data[:4] != b'\x00\xd1\xce\x01':
        raise InstallError('The game layout has no supported native envelope')
    at, nodes = 556, 0

    def take(count):
        nonlocal at
        if count < 0 or at + count > len(data):
            raise InstallError('Truncated game layout')
        value = data[at:at + count]
        at += count
        return value

    def variable():
        value = 0
        for shift in range(0, 63, 7):
            byte = take(1)[0]
            value |= (byte & 127) << shift
            if not byte & 128:
                return value
        raise InstallError('Invalid game layout length')

    def read(depth=0):
        nonlocal nodes, at
        nodes += 1
        if depth > 32 or nodes > 500000:
            raise InstallError('Game layout nesting or entry limit exceeded')
        tag = take(1)[0]
        kind, name = tag & 31, ''
        if not kind:
            return kind, name, None
        if not tag & 128:
            chars = bytearray()
            while True:
                char = take(1)[0]
                if not char:
                    break
                chars.append(char)
                if len(chars) > 1024:
                    raise InstallError('Game layout field is too long')
            name = chars.decode('utf-8', errors='strict')
        if kind in (1, 2):
            size = variable()
            end = at + size
            if end > len(data):
                raise InstallError('Truncated game layout container')
            value = []
            while at < end:
                child = read(depth + 1)
                if child[0] == 0:
                    break
                value.append(child)
            if at != end:
                raise InstallError('Game layout container length differs')
        elif kind in (7, 19):
            value = take(variable())
        else:
            sizes = {6: 1, 8: 4, 9: 8, 11: 4, 12: 8, 15: 16, 16: 20}
            if kind not in sizes:
                raise InstallError('Unsupported game layout value')
            value = take(sizes[kind])
        return kind, name, value

    root = read()
    if root[0] != 2 or at != len(data):
        raise InstallError('Unexpected game layout root or trailing bytes')
    def find(node):
        found = [node] if node[1] == 'pipelineCodeChangelists' else []
        if node[0] in (1, 2):
            for child in node[2]:
                found.extend(find(child))
        return found

    fields = find(root)
    if len(fields) != 1 or fields[0][0] not in (1, 7):
        raise InstallError('The game layout has no single changelist field')
    rows = fields[0][2] if fields[0][0] == 1 else [fields[0]]
    if not rows or any(row[0] != 7 or row[2].rstrip(b'\0') != str(DATA_CHANGELIST).encode('ascii') for row in rows):
        raise InstallError('The game data is not the supported 20260929 data')
    return DATA_CHANGELIST


def game_inventory(game):
    root = no_links(game)
    result = {}
    for name, (size, expected) in GAME_FILES.items():
        path = no_links(root / name)
        if not path.is_file() or path.stat().st_size != size or digest(path) != expected:
            raise InstallError(f'The supported 20260929 game file is required: {name}')
        result[name] = expected
    layout = no_links(root / 'Data/layout.toc')
    data_changelist(layout)
    result['Data/layout.toc'] = digest(layout)
    for relative in ('Data/Win32/levels/game/dingolevel_root/dingolevel_root.toc',
                     'Data/Win32/levels/game/bam_levelroot/bam_levelroot.toc'):
        if not no_links(root / relative).is_file():
            raise InstallError(f'Supported game data is missing: {relative}')
    codecs = [item for item in root.glob('oo2core_*_win64.dll') if no_links(item).is_file()]
    if not codecs:
        raise InstallError("The player's own Oodle codec is missing")
    return result


def donor_identity(donor):
    path = no_links(donor)
    if not path.is_file() or digest(path) != DONOR_SHA256:
        raise InstallError('A local copy of the pinned native FPV donor is required; nothing is downloaded')
    with zipfile.ZipFile(path) as archive:
        entries = [item for item in archive.infolist() if not item.is_dir()]
        names = [relative_name(item.filename).as_posix() for item in entries]
        if len(set(names)) != len(names) or set(names) != DONOR_FILES:
            raise InstallError('The local native FPV donor has unexpected or duplicate entries')
        if any(item.file_size > 64 * 1024 * 1024 for item in entries) or \
                sum(item.file_size for item in entries) > 128 * 1024 * 1024:
            raise InstallError('The native donor exceeds its extraction bound')
    return DONOR_SHA256


def runtime_contract(requirements, source, *, require_qualified=True):
    path = no_links(requirements)
    if not path.is_file() or path.stat().st_size > 1024 * 1024:
        raise InstallError('A bounded qualified runtime receipt is required')
    record = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(record, dict) or set(record) != {'schema', 'sdk_source_commit', 'runtime', 'launcher', 'permissions', 'qualification'} or \
            type(record['schema']) is not int or record['schema'] != 2 or not isinstance(record['sdk_source_commit'], str) or \
            re.fullmatch(r'[0-9a-f]{40}', record['sdk_source_commit']) is None:
        raise InstallError('A schema-2 qualified launcher/runtime pair source identity is required')
    for role, filename in SDK_FILES.items():
        binary = record[role]
        if not isinstance(binary, dict) or set(binary) != {'file', 'sdk_source_commit', 'bytes', 'sha256'} or \
                binary['file'] != filename or binary['sdk_source_commit'] != record['sdk_source_commit'] or \
                type(binary['bytes']) is not int or not 0 < binary['bytes'] <= 256 * 1024 * 1024 or \
                not isinstance(binary['sha256'], str) or re.fullmatch(r'[0-9a-f]{64}', binary['sha256']) is None:
            raise InstallError(f'Invalid matched SDK file identity: {filename}')
    qualification = record['qualification']
    if not isinstance(qualification, dict) or set(qualification) != {'host', 'native'} or \
            type(qualification['host']) is not bool or type(qualification['native']) is not bool or \
            (require_qualified and (not qualification['host'] or not qualification['native'])):
        raise InstallError('The matched launcher/runtime pair still needs Host and native qualification')
    permissions = record['permissions']
    manifest = json.loads((Path(source) / 'reskate-plugin.json').read_text(encoding='utf-8'))
    required = manifest.get('permissions', [])
    if not isinstance(permissions, list) or not permissions or not isinstance(required, list) or not required or \
            any(not isinstance(value, str) or re.fullmatch(r'[a-z][a-z0-9_]*(?:\.[a-z0-9_]+)*', value) is None
                for value in permissions + required) or \
            len(set(permissions)) != len(permissions) or len(set(required)) != len(required) or \
            set(permissions) != set(required):
        raise InstallError('The qualified runtime receipt does not cover these exact plugin permissions')
    return record


def qualified_runtime(requirements, source, game):
    record = runtime_contract(requirements, source)
    for role, filename in SDK_FILES.items():
        binary = no_links(Path(game) / filename)
        if not binary.is_file() or binary.stat().st_size != record[role]['bytes'] or \
                digest(binary) != record[role]['sha256']:
            raise InstallError(f'The installed {filename} is not in the qualified SDK pair')
    return record


def new_output(output, source, game):
    target = no_links(output)
    if target.exists() or not target.parent.is_dir():
        raise InstallError('Output must be a new folder in an existing directory')
    target = target.resolve()
    source, game = Path(source).resolve(), Path(game).resolve()
    if target == source or source in target.parents or target == game or \
            game / 'Data' == target or game / 'Data' in target.parents:
        raise InstallError('Output must not replace source or game data')
    return target


def run_generation(generator, source, builder, donor, game, target, expected_pack=None):
    command = [sys.executable, '-I', '-B', str(generator), '--data', str(source / 'bike'),
               '--game-root', str(game), '--builder', str(builder), '--template', str(donor),
               '--output', str(target)]
    if expected_pack is not None:
        command += ['--expect', str(expected_pack)]
    closed_game()
    subprocess.run(command, check=True)
    closed_game()


def assemble(source, game, donor, builder, generator, output, *, install=False, expected_pack=None,
             runtime_requirements=None):
    source, game, donor = no_links(source), no_links(game), no_links(donor)
    builder, generator = no_links(builder), no_links(generator)
    target = new_output(output, source, game)
    closed_game()
    original = source_inventory(source)
    game_files = game_inventory(game)
    donor_hash = donor_identity(donor)
    if not builder.is_file() or not generator.is_file():
        raise InstallError('The native builder and generator are required')
    if install and (not admitted(source) or expected_pack is None or runtime_requirements is None):
        raise InstallError('Playable installation needs admitted source, native inventory and a qualified runtime receipt')
    runtime = qualified_runtime(runtime_requirements, source, game) if install else None
    tools = {'builder_sha256': digest(builder), 'generator_sha256': digest(generator)}
    # Staging lives beside the target. A failed generator never leaves a partial installed mod.
    with tempfile.TemporaryDirectory(prefix='.reskate-bmx-install-', dir=target.parent) as scratch:
        stage = Path(scratch) / 'BMX'
        generated = Path(scratch) / 'native'
        run_generation(generator, source, builder, donor, game, generated, expected_pack)
        native = inventory(generated)
        if set(native) != PACK_FILES:
            raise InstallError('The generator returned unexpected files')
        if source_inventory(source) != original or game_inventory(game) != game_files or \
                donor_identity(donor) != donor_hash or digest(builder) != tools['builder_sha256'] or \
                digest(generator) != tools['generator_sha256']:
            raise InstallError('An input changed during preparation; nothing was installed')
        for folder, listing in ((source, original), (generated, native)):
            for name in sorted(listing):
                destination = stage / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                # Read again only after validation. The final staged hashes detect a raced change.
                destination.write_bytes((folder / name).read_bytes())
        if inventory(stage) != original | native:
            raise InstallError('The staged mod differs from the validated inputs')
        receipt = {'schema': 1, 'kind': 'reskate-bmx-local-install', 'game_files': game_files,
                   'data_changelist': DATA_CHANGELIST, 'local_donor_sha256': donor_hash,
                   'source_admitted': admitted(stage), 'playable_install': install,
                   'source_files': original, 'generated_files': native, **tools}
        if install:
            receipt['qualified_runtime'] = runtime
        (stage / 'LOCAL-INSTALL.json').write_text(json.dumps(receipt, indent=2) + '\n', encoding='utf-8')
        closed_game()
        new_output(target, source, game)
        if install and qualified_runtime(runtime_requirements, source, game) != runtime:
            raise InstallError('The qualified launcher/runtime pair changed during installation')
        # Windows refuses an existing target. It cannot merge with an older user installation.
        stage.rename(target)
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('action', choices=('check', 'prepare', 'install'))
    parser.add_argument('--source', type=Path, default=REPO / 'contrib/bmx-lab/bmx-playable-experimental')
    parser.add_argument('--game-root', type=Path, required=True)
    parser.add_argument('--template', type=Path, required=True, help='Existing local pinned FPV native ZIP; never downloaded')
    parser.add_argument('--builder', type=Path)
    parser.add_argument('--generator', type=Path, default=REPO / 'assets/models/bmx/build_bike_pack.py')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--expected-pack', type=Path, help='Qualified native inventory; required for install')
    parser.add_argument('--runtime-requirements', type=Path, help='Qualified runtime identity/permissions receipt; required for install')
    args = parser.parse_args()
    try:
        if args.action == 'check':
            closed_game()
            source_inventory(args.source)
            game_inventory(args.game_root)
            donor_identity(args.template)
            print(json.dumps({'inputs_valid': True, 'source_admitted': admitted(args.source),
                              'playable_ready': False,
                              'remaining': 'Exact runtime/API and native asset qualification are required.'}, indent=2))
            return 0
        if args.builder is None or args.output is None:
            parser.error('prepare and install require --builder and --output')
        receipt = assemble(args.source, args.game_root, args.template, args.builder, args.generator,
                           args.output, install=args.action == 'install', expected_pack=args.expected_pack,
                           runtime_requirements=args.runtime_requirements)
        print('Installed qualified local files.' if receipt['playable_install'] else
              'Prepared a local candidate. This does not qualify or activate the plugin.')
        return 0
    except (InstallError, OSError, ValueError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        print(f'BMX setup stopped: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
