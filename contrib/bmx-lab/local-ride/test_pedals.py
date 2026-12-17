"""Check the two pedal meshes in a freshly patched round 19 source tree."""
from pathlib import Path
import sys

import numpy as np


def check_mesh(split, mesh):
    pos, normal, uv, faces = [mesh[k] for k in ('position', 'normal', 'uv', 'triangles')]
    original = [v.copy() for v in (pos, normal, uv, faces)]
    out_pos, out_normal, out_uv, out_faces = split(pos, normal, uv, faces)
    for old, new in zip(original, (pos, normal, uv, faces)):
        np.testing.assert_array_equal(new, old)

    # Reconstruct each face in winding order. Seams with equal positions
    # but different vertex indices must keep their separate attributes.
    edges = {}
    for old, children in zip(faces, out_faces.reshape(len(faces), 4, 3)):
        a, b, c = old
        ab, bc, ca = children[3]
        np.testing.assert_array_equal(children[:3], [[a, ab, ca], [ab, b, bc], [ca, bc, c]])
        for x, y, mid in ((a, b, ab), (b, c, bc), (c, a, ca)):
            key = tuple(sorted((x, y)))
            if edges.setdefault(key, mid) != mid:
                raise AssertionError('Two midpoints on the same edge')
    end = len(pos) + len(edges)
    np.testing.assert_array_equal(sorted(edges.values()), np.arange(len(pos), end))
    for before, after in ((pos, out_pos), (normal, out_normal), (uv, out_uv)):
        expected = np.empty((end, before.shape[1]), dtype=before.dtype)
        expected[:len(pos)] = before
        for (a, b), mid in edges.items():
            expected[mid] = (before[a] + before[b]) * 0.5
        if before is normal:
            expected /= np.linalg.norm(expected, axis=1, keepdims=True)
        np.testing.assert_allclose(after, expected, rtol=0, atol=1e-7)
    return len(faces), len(out_faces)


def main(source):
    sys.path.insert(0, str(source/'assets/models/bmx'))
    import build_bike_pack as pack

    meshes = pack.lf.read_geometry(pack.DATA/'bike-geometry.npz')
    counts = sorted((o['part'], *check_mesh(pack.subdivide_pedal, o)) for o in meshes
                    if o['part'] in ('left_pedal', 'right_pedal'))
    if counts != [('left_pedal', 482, 1928), ('right_pedal', 544, 2176)]:
        raise AssertionError(counts)
    print('Pedal geometry passed', counts)


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve())
