"""Step 1, in Blender: cuts a downloaded gun into the parts the game moves, and puts them where the old gun was.
  blender -b -Y --factory-startup -P tools/port_gun/cut_parts.py -- <gun.json> <source .blend> <out folder>
Without "parts" in the json it only lists the pieces it finds, largest first, with their boxes. -Y keeps scripts in the file from running.
Writes parts.glb: one mesh for each part, in the gun's own space (meters, barrel along -Z).
"""
import json
import sys

import bmesh
import bpy
from mathutils import Matrix

gun_file, source, out = sys.argv[sys.argv.index("--") + 1:][:3]
gun = json.load(open(gun_file, encoding="utf-8"))
bpy.ops.wm.read_factory_settings(use_empty=True)
with bpy.data.libraries.load(source) as (there, here):
    here.objects = [gun["object"]]
whole = here.objects[0]
bpy.context.scene.collection.objects.link(whole)
bpy.context.view_layer.update()
place = Matrix.Translation(gun["move"]) @ Matrix.Scale(gun["scale"], 4) @ whole.matrix_world


def pieces(bm):
    """Faces that hang together. Hard edges and seams split vertices, so those at the same place count as one."""
    key = lambda v: tuple(round(c, 5) for c in v.co)
    at, seen, found = {}, set(), []
    for v in bm.verts:
        at.setdefault(key(v), []).append(v)
    for v in bm.verts:
        if v in seen:
            continue
        seen.add(v)
        todo, faces = [v], set()
        while todo:
            a = todo.pop()
            faces.update(a.link_faces)
            for b in [e.other_vert(a) for e in a.link_edges] + at[key(a)]:
                if b not in seen:
                    seen.add(b)
                    todo.append(b)
        if faces:
            found.append(sorted(f.index for f in faces))
    return sorted(found, key=lambda p: (-len(p), p[0]))


bm = bmesh.new()
bm.from_mesh(whole.data)
bm.faces.ensure_lookup_table()
found = pieces(bm)
for i, piece in enumerate(found):
    at = [place @ v.co for f in piece for v in bm.faces[f].verts]
    print("PIECE", i, "faces", len(piece), [round(min(v[k] for v in at), 3) for k in range(3)], [round(max(v[k] for v in at), 3) for k in range(3)])
bm.free()

if "parts" in gun:
    owner = {i: name for name, which in gun["parts"].items() for i in which}
    made = []
    for name in ["Rifle"] + list(gun["parts"]):
        keep = {f for i, piece in enumerate(found) if owner.get(i, "Rifle") == name for f in piece}
        part = whole.copy()
        part.data = whole.data.copy()
        part.name = part.data.name = name
        bpy.context.scene.collection.objects.link(part)
        b = bmesh.new()
        b.from_mesh(part.data)
        b.faces.ensure_lookup_table()
        bmesh.ops.delete(b, geom=[f for f in b.faces if f.index not in keep], context="FACES")
        b.to_mesh(part.data)
        b.free()
        part.data.transform(place)
        part.matrix_world = Matrix()
        made.append(part)
    bpy.data.objects.remove(whole)
    bpy.ops.export_scene.gltf(filepath=out + "/parts.glb", export_format="GLB", export_materials="NONE", export_animations=False)

for image in bpy.data.images:
    if image.packed_file:
        open("%s/%s" % (out, image.name.replace("/", "_")), "wb").write(image.packed_file.data)
