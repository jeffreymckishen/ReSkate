"""Prepared shipping recipes contain measurements rather than copied headers."""
from pathlib import Path
import importlib.util
import json
import math
import struct
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SPEC = importlib.util.spec_from_file_location('prepare_release_inputs',
                                             Path(__file__).parents[1] / 'prepare_release_inputs.py')
prepare = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(prepare)


class RecipeTests(unittest.TestCase):
    def row(self):
        return {'part': 'frame', 'vertices': 3, 'triangles': 1,
                'bounds': [[-.2, 0., -.5], [.2, 1., .5]]}

    def test_recipe_is_exactly_measurements_in_a_versioned_44_byte_record(self):
        recipe = prepare.mesh_recipe(self.row(), 108)
        magic, version, vertices, faces, size, *bounds = struct.unpack('<4sIIII6f', recipe)
        self.assertEqual((magic, version, vertices, faces, size), (b'BMXR', 1, 3, 1, 108))
        self.assertEqual(len(recipe), 44)
        self.assertEqual(bounds[1:3], [0., -.5])

    def test_geometry_count_mismatch_is_refused(self):
        for size in (0, 107, 109):
            with self.subTest(size=size), self.assertRaises(ValueError):
                prepare.mesh_recipe(self.row(), size)

    def test_invalid_counts_are_refused(self):
        for field, value in (('vertices', 0), ('vertices', 65536), ('triangles', 0),
                             ('triangles', 50001), ('vertices', 3.0), ('vertices', True)):
            row = self.row()
            row[field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                prepare.mesh_recipe(row, 108)

    def test_nonfinite_inverted_and_oversized_bounds_are_refused(self):
        for bounds in ([[0, 0, 0], [math.nan, 1, 1]], [[0, 0, 0], [math.inf, 1, 1]],
                       [[1, 0, 0], [0, 1, 1]], [[-11, 0, 0], [0, 1, 1]], [[0], [1]]):
            row = self.row()
            row['bounds'] = bounds
            with self.subTest(bounds=bounds), self.assertRaises(ValueError):
                prepare.mesh_recipe(row, 108)

    def test_shipping_parts_exclude_copied_mesh_headers_and_debug_source_arrays(self):
        with tempfile.TemporaryDirectory(prefix='bmx-recipe-', dir=prepare.REPO) as temporary:
            root = Path(temporary)
            original = root / 'original'
            original.mkdir()
            for name, data in (('frame.geom', bytes(108)), ('frame.tri', b'owned triangles'),
                               ('frame.mesh', b'copied native header'), ('frame.source-target.npz', b'debug')):
                (original / name).write_bytes(data)
            prepare.copy_prepared_parts(original, root / 'shipping', [self.row()], ('frame',))
            names = {path.name for path in (root / 'shipping').iterdir()}
            self.assertEqual(names, {'frame.geom', 'frame.tri', 'frame.meshrecipe', 'part-list.txt'})
            self.assertEqual((root / 'shipping/frame.geom').read_bytes(), bytes(108))
            self.assertEqual((root / 'shipping/frame.tri').read_bytes(), b'owned triangles')

    def test_uppercase_qualification_hashes_are_normalized_for_player_setup(self):
        contract = prepare.load('bmx_install_contract', prepare.SETUP / 'install_bmx.py')
        with tempfile.TemporaryDirectory(prefix='bmx-inventory-', dir=prepare.REPO) as temporary:
            path = Path(temporary) / 'inventory.json'
            path.write_text(json.dumps({name: {'bytes': 1, 'sha256': 'A' * 64}
                                        for name in contract.PACK_FILES}), encoding='utf-8')
            normalized = prepare.native_inventory(path, contract)
            self.assertEqual(set(normalized), contract.PACK_FILES)
            self.assertTrue(all(row['sha256'] == 'a' * 64 for row in normalized.values()))

    def test_source_provenance_uses_the_supplied_mod_worktree(self):
        selected_source = Path('E:/fixture/another-worktree/mod')
        results = [subprocess.CompletedProcess([], 0, 'b' * 40 + '\n', ''),
                   subprocess.CompletedProcess([], 0, ' M plugin/main.lua\n', '')]
        with patch.object(prepare.subprocess, 'run', side_effect=results) as run:
            identity = prepare.git_identity(selected_source)
        self.assertEqual(identity, {'commit': 'b' * 40, 'dirty': True})
        self.assertTrue(all(call.args[0][2] == str(selected_source) for call in run.call_args_list))

    def test_unversioned_source_does_not_inherit_the_packager_commit(self):
        result = subprocess.CompletedProcess([], 128, '', 'not a git repository')
        with patch.object(prepare.subprocess, 'run', return_value=result):
            self.assertEqual(prepare.git_identity(Path('E:/fixture/unversioned-mod')),
                             {'commit': None, 'dirty': None})


if __name__ == '__main__':
    prepare.load('bmx_install_contract', prepare.SETUP / 'install_bmx.py').closed_game()
    unittest.main()
