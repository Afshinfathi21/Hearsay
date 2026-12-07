"""Hand-pose meshes for The Glass Room (and any level that uses Gameplay/Gestures).

Why this exists: character_base.glb has no finger bones and no blend shapes (its hands are one fused mitten), and Blender
is not needed to fix that: this script builds one small mesh per hand pose with trimesh, the same tool as
assets/balance_scale/build_assets.py. The shared character file is NOT changed; at runtime the baked-in hands are hidden
and these meshes are attached to the Hand bones (see Gameplay/Gestures/Controllers/hand_pose_controller.gd).

Run:  python3 assets/glass_room/build_hands.py     (needs: pip install trimesh numpy)
Output:
  models/hand_shapes.bin   what the game loads: the LEFT hand shapes with identical vertex order, so the runtime can
                           morph smoothly between them (Godot blend shapes). The right hand is mirrored at load time.
  models/hand_poses.glb    a preview of every shape for both hands (open it in any viewer). NOT used by the game:
                           Godot's importer reorders each mesh's vertices separately, which breaks morphing.

IMPORTANT: every pose is built from the SAME parts in the SAME order, so all poses have identical vertex counts and the
runtime can morph smoothly between any two of them (it turns them into blend shapes). Keep it that way.

Frame (matches the Hand bone's local frame in character_base.glb, left hand):
    origin = wrist (the Hand bone head), +Y = towards the fingertips, +X = towards the thumb, palm faces -Z.
The right hand is the exact mirror (x -> -x, faces re-wound), which is what the right Hand bone frame expects.
"""
import os
import numpy as np
import trimesh
from trimesh.creation import capsule, icosphere

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models", "hand_poses.glb")
OUT_BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models", "hand_shapes.bin")

# Proportions. The original hand is 16 cm long; these are close to a real adult hand (about 18 cm), with slightly
# longer, chunkier fingers so finger counts stay readable at a distance without scaling the whole hand up.
FINGER_LEN = 1.08
FINGER_THICK = 1.12
TIP_TAPER = (1.0, 0.93, 0.84)          # radius factor per finger segment


def rot_x(deg):
    return trimesh.transformations.rotation_matrix(np.radians(deg), [1, 0, 0])


def rot_z(deg):
    return trimesh.transformations.rotation_matrix(np.radians(deg), [0, 0, 1])


def move(x, y, z):
    return trimesh.transformations.translation_matrix([x, y, z])


def rounded_box(center, half, roundness=0.6, subdivisions=3):
    """A softened box: a sphere pushed towards the corners (roundness 1 = sphere, smaller = boxier)."""
    m = icosphere(subdivisions=subdivisions, radius=1.0)
    v = m.vertices
    v = np.sign(v) * np.abs(v) ** roundness
    m = trimesh.Trimesh(vertices=v * np.array(half) + np.array(center), faces=m.faces, process=False)
    return m


def segment(length, radius):
    """A capsule lying along +Y from y=0 to y=length (the caps overlap the joints)."""
    m = capsule(height=length, radius=radius, count=[8, 12])
    m.apply_transform(trimesh.transformations.rotation_matrix(-np.pi / 2, [1, 0, 0]))   # +Z -> +Y
    m.apply_translation([0, length / 2.0, 0])
    return m


def chain(base, lengths, radii, curls, spread=0.0):
    """Finger: segments along +Y, each joint curling towards the palm (-Z). curls in degrees, spread fans it in the palm plane."""
    parts = []
    T = move(*base) @ rot_z(-spread)
    for length, radius, curl in zip(lengths, radii, curls):
        T = T @ rot_x(-curl)
        seg = segment(length, radius)
        seg.apply_transform(T)
        parts.append(seg)
        T = T @ move(0, length, 0)
    return parts


# curls (MCP, PIP, DIP) in degrees
EXT = (0, 0, 0)
FIST = (84, 100, 62)
RELAX = (20, 26, 14)

FINGERS = {                          # name: (x, base_y, segment lengths, thickness factor)
    "index": (0.0295, 0.104, (0.031, 0.024, 0.020), 1.00),
    "middle": (0.0100, 0.108, (0.034, 0.026, 0.021), 1.00),
    "ring": (-0.0095, 0.104, (0.031, 0.025, 0.019), 0.96),
    "pinky": (-0.0275, 0.097, (0.024, 0.019, 0.016), 0.88),
}
THUMB_BASE = (0.034, 0.034, -0.004)
THUMB_LEN = (0.029, 0.025, 0.021)
THUMB_RADII = (0.0135, 0.0122, 0.0110)
TUCK = (-26, (38, 28, 22))           # thumb folded across the palm: (angle from +Y towards +X, curls)

# pose -> (finger curls, finger spread in degrees, thumb (angle, curls))
POSES = {
    "Relaxed": ({f: RELAX for f in FINGERS}, {"index": 3, "middle": 0, "ring": -2, "pinky": -5}, (30, (10, 8, 6))),
    "Open": ({f: EXT for f in FINGERS}, {"index": 4, "middle": 1, "ring": -3, "pinky": -7}, (24, (4, 2, 0))),
    "Fist": ({f: FIST for f in FINGERS}, {f: 0 for f in FINGERS}, TUCK),
    "Point": ({"index": EXT, "middle": FIST, "ring": FIST, "pinky": FIST}, {f: 0 for f in FINGERS}, TUCK),
    "Two": ({"index": EXT, "middle": EXT, "ring": FIST, "pinky": FIST}, {"index": 11, "middle": -8, "ring": 0, "pinky": 0}, TUCK),
    "Three": ({"index": EXT, "middle": EXT, "ring": EXT, "pinky": FIST}, {"index": 13, "middle": 1, "ring": -11, "pinky": 0}, TUCK),
    "Four": ({f: EXT for f in FINGERS}, {"index": 10, "middle": 3, "ring": -6, "pinky": -17}, (-12, (34, 26, 20))),
    "Five": ({f: EXT for f in FINGERS}, {"index": 16, "middle": 4, "ring": -9, "pinky": -25}, (62, (0, 0, 0))),
    "ThumbsUp": ({f: FIST for f in FINGERS}, {f: 0 for f in FINGERS}, (76, (0, 4, 8))),
}
POSE_ORDER = ["Relaxed", "Open", "Fist", "Point", "Two", "Three", "Four", "Five", "ThumbsUp"]


def build_left(pose):
    curls, spreads, (thumb_angle, thumb_curls) = POSES[pose]
    base_r = 0.0105 * FINGER_THICK
    parts = [
        rounded_box((0.004, 0.060, 0.0), (0.0405, 0.049, 0.0165), roundness=0.62),     # palm
        rounded_box((0.0, 0.020, 0.0), (0.029, 0.024, 0.0160), roundness=0.75),         # wrist
    ]
    for name, (x, base_y, lengths, thick) in FINGERS.items():
        lengths = tuple(l * FINGER_LEN for l in lengths)
        radii = tuple(base_r * thick * t for t in TIP_TAPER)
        parts += chain((x, base_y, 0.0), lengths, radii, curls[name], spread=spreads[name])
    # thumb: starts on the thumb side of the palm and points out along +X/+Y by `thumb_angle`
    T = move(*THUMB_BASE) @ rot_z(-thumb_angle)
    for length, radius, curl in zip(THUMB_LEN, THUMB_RADII, thumb_curls):
        T = T @ rot_x(-curl)
        seg = segment(length, radius)
        seg.apply_transform(T)
        parts.append(seg)
        T = T @ move(0, length, 0)
    return trimesh.util.concatenate(parts)


def mirror(mesh):
    """Mirror across x = 0. Built from raw vertices and re-wound faces so the normals are recomputed correctly
    (mirroring then calling invert() leaves the normals pointing inwards, which renders the hand dark)."""
    vertices = mesh.vertices * np.array([-1.0, 1.0, 1.0])
    faces = mesh.faces[:, ::-1]                      # mirroring flips the winding order
    return trimesh.Trimesh(vertices=vertices, faces=faces, process=False)


def write_bin(lefts):
    """hand_shapes.bin layout (little endian):
         4 bytes  'HSH1'   u32 header_length   header (JSON: vertices, indices, shapes[names])
         int32   indices[I]
         float32 base_vertices[V*3]  base_normals[V*3]             (the first shape, 'Relaxed')
         for every shape in the header order: float32 vertices[V*3]  normals[V*3]      (absolute values)
    """
    import json
    import struct
    base = lefts[0]
    header = json.dumps({"vertices": int(len(base.vertices)), "indices": int(base.faces.size), "shapes": POSE_ORDER}).encode("utf-8")
    with open(OUT_BIN, "wb") as f:
        f.write(b"HSH1")
        f.write(struct.pack("<I", len(header)))
        f.write(header)
        f.write(np.ascontiguousarray(base.faces, dtype="<i4").tobytes())
        f.write(np.ascontiguousarray(base.vertices, dtype="<f4").tobytes())
        f.write(np.ascontiguousarray(base.vertex_normals, dtype="<f4").tobytes())
        for m in lefts:
            f.write(np.ascontiguousarray(m.vertices, dtype="<f4").tobytes())
            f.write(np.ascontiguousarray(m.vertex_normals, dtype="<f4").tobytes())
    print("wrote", OUT_BIN, "(%.1f KB)" % (os.path.getsize(OUT_BIN) / 1024.0))


def main():
    scene = trimesh.Scene()
    stats = []
    counts = set()
    lefts = []
    for pose in POSE_ORDER:
        left = build_left(pose)
        left = trimesh.Trimesh(vertices=left.vertices, faces=left.faces, process=False)      # keep vertex order identical
        right = mirror(left)
        left.vertex_normals, right.vertex_normals       # compute and cache: smooth normals are exported with the mesh
        counts.add(len(left.vertices))
        lefts.append(left)
        scene.add_geometry(left, node_name="Left_" + pose, geom_name="Left_" + pose)
        scene.add_geometry(right, node_name="Right_" + pose, geom_name="Right_" + pose)
        stats.append((pose, len(left.vertices), left.bounds.round(3).tolist()))
    assert len(counts) == 1, "every pose must have the same vertex count (needed for smooth morphing): %s" % counts
    write_bin(lefts)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    scene.export(OUT, include_normals=True)
    for pose, n, b in stats:
        print("%-9s verts=%5d  bounds=%s" % (pose, n, b))
    print("wrote", OUT, "(%.1f KB)" % (os.path.getsize(OUT) / 1024.0))


if __name__ == "__main__":
    main()
