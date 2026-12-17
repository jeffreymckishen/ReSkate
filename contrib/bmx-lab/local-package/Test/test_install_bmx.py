"""Local installation boundaries; no native builder, game or controller is run."""
from pathlib import Path
import importlib.util
import json
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile


SPEC = importlib.util.spec_from_file_location('install_bmx', Path(__file__).parents[1] / 'install_bmx.py')
setup = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(setup)


def variable(value):
    out = bytearray()
    while value >= 128:
        out.append((value & 127) | 128)
        value >>= 7
    return bytes(out) + bytes([value])


def node(kind, value, name=None):
    prefix = bytes([kind | (128 if name is None else 0)])
    if name is not None:
        prefix += name.encode('ascii') + b'\0'
    if kind in (1, 2):
        value = b''.join(value) + b'\0'
    if kind in (1, 2, 7, 19):
        prefix += variable(len(value))
    return prefix + value


def layout(changelist=b'29544144\0', *, duplicate=False):
    field = node(1, [node(7, changelist)], 'pipelineCodeChangelists')
    root = node(2, [node(2, [field, field] if duplicate else [field], 'installManifest')])
    return b'\x00\xd1\xce\x01' + bytes(552) + root


class LocalInstallTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='bmx-install-contract-', dir=setup.REPO)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def write(self, name, data=b'fixture'):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def test_path_traversal_and_windows_aliases_are_refused(self):
        for name in ('../file', '/file', 'C:/file', 'a\\file', 'a/../file', './file', 'a//file'):
            with self.subTest(name=name), self.assertRaises(setup.InstallError):
                setup.relative_name(name)

    def test_nested_supported_layout_is_parsed(self):
        path = self.write('layout.toc', layout())
        self.assertEqual(setup.data_changelist(path), 29544144)

    def test_mixed_or_wrong_data_is_refused(self):
        for data in (layout(b'new-build\0'), layout(duplicate=True), layout() + b'junk',
                     layout()[:-1], b'29544144' * 100, layout().replace(b'\x87\x09', b'\x88\x09', 1)):
            with self.subTest(data=data[-35:]), self.assertRaises(setup.InstallError):
                setup.data_changelist(self.write('layout.toc', data))

    def test_existing_output_is_preserved(self):
        target = self.root / 'BMX'
        target.mkdir()
        protected = self.write('BMX/my-edit.lua', b'user edit')
        with self.assertRaises(setup.InstallError):
            setup.new_output(target, self.root / 'source', self.root / 'game')
        self.assertEqual(protected.read_bytes(), b'user edit')

    def test_source_and_game_data_are_not_output_targets(self):
        source = self.root / 'source'
        source.mkdir()
        data = self.root / 'game/Data'
        data.mkdir(parents=True)
        for path in (source / 'nested', data / 'nested'):
            with self.subTest(path=path), self.assertRaises(setup.InstallError):
                setup.new_output(path, source, self.root / 'game')

    def test_output_parent_must_exist(self):
        with self.assertRaises(setup.InstallError):
            setup.new_output(self.root / 'missing/BMX', self.root / 'source', self.root / 'game')

    def test_game_or_launcher_running_prevents_generation(self):
        for name in ('Skate.exe', 'ReSkateLauncher.exe'):
            result = subprocess.CompletedProcess([], 0, json.dumps([name[:-4]]), '')
            with self.subTest(name=name), patch.object(setup.os, 'name', 'nt'), \
                    patch.object(setup.subprocess, 'run', return_value=result), \
                    self.assertRaises(setup.InstallError):
                setup.closed_game()

    def test_process_query_failure_is_not_treated_as_closed(self):
        with patch.object(setup.os, 'name', 'nt'), \
                patch.object(setup.subprocess, 'run', side_effect=subprocess.CalledProcessError(1, 'tasklist')), \
                self.assertRaises(subprocess.CalledProcessError):
            setup.closed_game()

    def test_hidden_process_namespace_is_not_treated_as_closed(self):
        result = subprocess.CompletedProcess([], 0, json.dumps(['Idle', 'conhost', 'pwsh']), '')
        with patch.object(setup.os, 'name', 'nt'), \
                patch.object(setup.subprocess, 'run', return_value=result), self.assertRaises(setup.InstallError):
            setup.closed_game()

    def test_local_donor_hash_prevents_arbitrary_archive_use(self):
        donor = self.write('other.zip', b'not the pinned donor')
        with self.assertRaises(setup.InstallError):
            setup.donor_identity(donor)

    def test_duplicate_zip_entries_do_not_pass_a_set_check(self):
        donor = self.root / 'donor.zip'
        with zipfile.ZipFile(donor, 'w') as archive:
            for name in sorted(setup.DONOR_FILES):
                archive.writestr(name, b'fixture')
            # Avoid a duplicate-name warning while constructing the malicious archive.
            entry = zipfile.ZipInfo('layout.toc')
            with patch('warnings.warn'):
                archive.writestr(entry, b'different')
        with patch.object(setup, 'DONOR_SHA256', setup.digest(donor)), self.assertRaises(setup.InstallError):
            setup.donor_identity(donor)

    def test_extra_or_traversing_donor_entry_is_refused(self):
        for extra in ('unexpected.bin', '../escape'):
            donor = self.root / 'donor.zip'
            with zipfile.ZipFile(donor, 'w') as archive:
                for name in sorted(setup.DONOR_FILES):
                    archive.writestr(name, b'fixture')
                archive.writestr(extra, b'fixture')
            with self.subTest(extra=extra), patch.object(setup, 'DONOR_SHA256', setup.digest(donor)), \
                    self.assertRaises(setup.InstallError):
                setup.donor_identity(donor)

    def source_fixture(self, admitted=False):
        source = self.root / 'source'
        flag = 'true' if admitted else 'false'
        self.write('source/plugin/main.lua',
                   f'local EXPERIMENTAL_ADMITTED={flag}\nlocal SESSION_RENEWABLE={flag}\n'.encode())
        self.write('source/plugin/module.lua', b'-- Authored fixture.\n')
        self.write('source/README.md')
        self.write('source/CREDITS.md')
        self.write('source/reskate-plugin.json', b'{"api":1,"entry":"plugin/main.lua","permissions":["input"]}')
        self.write('source/bike/README.md')
        self.write('source/bike/pack-files.json', b'{}')
        pins = {}
        for name in setup.MODEL_FILES:
            path = self.write('source/bike/' + name, name.encode())
            pins[name] = setup.digest(path)
        self.write('source/bike/bike-data.json', json.dumps({
            'format': 'reskate-bmx-lightened-v1', 'files': pins,
        }).encode())
        return source, pins

    def test_source_inventory_excludes_tests_and_refuses_generated_game_files(self):
        source, pins = self.source_fixture()
        self.write('source/Test/fixture.lua', b'not an installed file')
        with patch.object(setup, 'MODEL_FILES', pins):
            self.assertNotIn('Test/fixture.lua', setup.source_inventory(source))
            self.write('source/layout.toc', b'EA derived fixture')
            with self.assertRaises(setup.InstallError):
                setup.source_inventory(source)

    def test_model_tampering_is_refused_even_if_its_manifest_is_changed(self):
        source, pins = self.source_fixture()
        self.write('source/bike/albedo.png', b'tampered')
        with patch.object(setup, 'MODEL_FILES', pins), self.assertRaises(setup.InstallError):
            setup.source_inventory(source)

    def test_inactive_source_cannot_be_installed(self):
        source, _ = self.source_fixture()
        self.assertFalse(setup.admitted(source))
        self.assertEqual((source / 'plugin/main.lua').read_bytes(),
                         b'local EXPERIMENTAL_ADMITTED=false\nlocal SESSION_RENEWABLE=false\n')

    def assemble_fixture(self, generation, *, install=False, admitted=False, closed_guard=None):
        source, pins = self.source_fixture(admitted=admitted)
        game = self.root / 'game'
        game.mkdir()
        runtime = self.write('game/ReSkate.dll', b'qualified runtime fixture')
        requirements = self.runtime_fixture(runtime)
        donor = self.write('donor.zip')
        builder = self.write('builder.exe')
        generator = self.write('generator.py')
        output = self.root / 'BMX'
        with patch.object(setup, 'MODEL_FILES', pins), \
                patch.object(setup, 'closed_game', side_effect=closed_guard), \
                patch.object(setup, 'game_inventory', return_value={'Skate.exe': 'fixture'}), \
                patch.object(setup, 'donor_identity', return_value='local fixture'), \
                patch.object(setup, 'run_generation', side_effect=generation):
            return setup.assemble(source, game, donor, builder, generator, output, install=install,
                                  expected_pack=self.root / 'expected.json' if install else None,
                                  runtime_requirements=requirements if install else None)

    def runtime_fixture(self, runtime, **changes):
        launcher = runtime.parent / 'ReSkateLauncher.exe'
        launcher.write_bytes(b'qualified launcher fixture')
        head = 'a' * 40
        record = {'schema': 2, 'sdk_source_commit': head,
                  'runtime': {'file': 'ReSkate.dll', 'sdk_source_commit': head,
                              'bytes': runtime.stat().st_size, 'sha256': setup.digest(runtime)},
                  'launcher': {'file': 'ReSkateLauncher.exe', 'sdk_source_commit': head,
                               'bytes': launcher.stat().st_size, 'sha256': setup.digest(launcher)},
                  'permissions': ['input'], 'qualification': {'host': True, 'native': True}}
        record.update(changes)
        return self.write('runtime-requirements.json', json.dumps(record).encode())

    def test_stock_or_changed_runtime_is_refused(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll', b'qualified runtime fixture')
        requirements = self.runtime_fixture(runtime)
        runtime.write_bytes(b'other runtime')
        with self.assertRaises(setup.InstallError):
            setup.qualified_runtime(requirements, source, runtime.parent)

    def test_missing_or_wrong_launcher_is_refused(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        requirements = self.runtime_fixture(runtime)
        launcher = runtime.parent / 'ReSkateLauncher.exe'
        launcher.unlink()
        with self.assertRaises(setup.InstallError):
            setup.qualified_runtime(requirements, source, runtime.parent)
        launcher.write_bytes(b'old launcher without isolated profiles')
        with self.assertRaises(setup.InstallError):
            setup.qualified_runtime(requirements, source, runtime.parent)

    def test_launcher_descriptor_cannot_select_a_different_filename_or_source(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        path = self.runtime_fixture(runtime)
        original = json.loads(path.read_text())
        for field, value in (('file', 'other.exe'), ('file', 'ReSkate.dll'), ('sdk_source_commit', 'b' * 40)):
            record = json.loads(json.dumps(original))
            record['launcher'][field] = value
            path.write_text(json.dumps(record))
            with self.subTest(field=field, value=value), self.assertRaises(setup.InstallError):
                setup.runtime_contract(path, source)

    def test_runtime_and_launcher_descriptor_sources_must_match_the_sdk_head(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        path = self.runtime_fixture(runtime)
        record = json.loads(path.read_text())
        record['runtime']['sdk_source_commit'] = 'b' * 40
        path.write_text(json.dumps(record))
        with self.assertRaises(setup.InstallError):
            setup.runtime_contract(path, source)

    def test_dll_only_schema_one_cannot_install_or_select_a_launcher(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        path = self.runtime_fixture(runtime)
        record = json.loads(path.read_text())
        record['schema'] = 1
        del record['launcher']
        path.write_text(json.dumps(record))
        with self.assertRaises(setup.InstallError):
            setup.qualified_runtime(path, source, runtime.parent)

    def test_swapping_the_launcher_and_runtime_files_is_refused(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        path = self.runtime_fixture(runtime)
        launcher = runtime.parent / 'ReSkateLauncher.exe'
        dll, exe = runtime.read_bytes(), launcher.read_bytes()
        runtime.write_bytes(exe)
        launcher.write_bytes(dll)
        with self.assertRaises(setup.InstallError):
            setup.qualified_runtime(path, source, runtime.parent)

    def test_unqualified_runtime_receipt_is_refused(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        requirements = self.runtime_fixture(runtime, qualification={'host': True, 'native': False})
        with self.assertRaises(setup.InstallError):
            setup.runtime_contract(requirements, source)

    def test_runtime_receipt_must_cover_exact_plugin_permissions(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        for permissions in (['input.capture'], ['input.capture', 'input.capture']):
            requirements = self.runtime_fixture(runtime, permissions=permissions)
            with self.subTest(permissions=permissions), self.assertRaises(setup.InstallError):
                setup.runtime_contract(requirements, source)

    def test_qualified_runtime_receipt_preserves_source_identity(self):
        source, _ = self.source_fixture(admitted=True)
        runtime = self.write('game/ReSkate.dll')
        requirements = self.runtime_fixture(runtime)
        self.assertEqual(setup.qualified_runtime(requirements, source, runtime.parent)['sdk_source_commit'], 'a' * 40)

    @staticmethod
    def generated_files(generator, source, builder, donor, game, target, expected):
        for name in setup.PACK_FILES:
            destination = target / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(name.encode())

    def test_generator_failure_leaves_no_target_or_staging_folder(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.assemble_fixture(lambda *args: (_ for _ in ()).throw(subprocess.CalledProcessError(1, 'builder')))
        self.assertFalse((self.root / 'BMX').exists())
        self.assertEqual(list(self.root.glob('.reskate-bmx-install-*')), [])

    def test_generator_extra_file_cannot_enter_installed_mod(self):
        def malicious(*args):
            self.generated_files(*args)
            (args[5] / 'ReSkate.dll').write_bytes(b'unexpected runtime')
        with self.assertRaises(setup.InstallError):
            self.assemble_fixture(malicious)
        self.assertFalse((self.root / 'BMX').exists())

    def test_changed_source_cannot_be_admitted_after_build(self):
        def changed(*args):
            self.generated_files(*args)
            (args[1] / 'plugin/main.lua').write_text('local EXPERIMENTAL_ADMITTED=true\n')
        with self.assertRaises(setup.InstallError):
            self.assemble_fixture(changed)
        self.assertFalse((self.root / 'BMX').exists())

    def test_preparation_retains_closed_source_and_records_local_provenance(self):
        receipt = self.assemble_fixture(self.generated_files)
        self.assertFalse(receipt['source_admitted'])
        self.assertFalse(receipt['playable_install'])
        self.assertEqual(receipt['local_donor_sha256'], 'local fixture')
        self.assertEqual(set(receipt['generated_files']), setup.PACK_FILES)
        self.assertNotIn('initfs_win32', receipt['generated_files'])
        self.assertFalse(setup.admitted(self.root / 'BMX'))
        self.assertEqual(list(self.root.glob('.reskate-bmx-install-*')), [])

    def test_install_refuses_closed_source_before_generator_runs(self):
        invoked = []
        with self.assertRaises(setup.InstallError):
            self.assemble_fixture(lambda *args: invoked.append(args), install=True)
        self.assertEqual(invoked, [])

    def test_admitted_install_requires_exact_native_inventory(self):
        receipt = self.assemble_fixture(self.generated_files, install=True, admitted=True)
        self.assertTrue(receipt['playable_install'])
        self.assertTrue(receipt['source_admitted'])

    def test_launcher_change_during_generation_leaves_no_installed_mod(self):
        def changed(*args):
            self.generated_files(*args)
            (args[4] / 'ReSkateLauncher.exe').write_bytes(b'replaced during generation')
        with self.assertRaises(setup.InstallError):
            self.assemble_fixture(changed, install=True, admitted=True)
        self.assertFalse((self.root / 'BMX').exists())

    def test_launcher_change_after_the_last_process_guard_is_still_refused(self):
        observations = []
        def guard():
            observations.append(True)
            if len(observations) == 2:
                (self.root / 'game/ReSkateLauncher.exe').write_bytes(b'replaced before rename')
        with self.assertRaises(setup.InstallError):
            self.assemble_fixture(self.generated_files, install=True, admitted=True, closed_guard=guard)
        self.assertEqual(len(observations), 2)
        self.assertFalse((self.root / 'BMX').exists())


if __name__ == '__main__':
    setup.closed_game()
    unittest.main()
