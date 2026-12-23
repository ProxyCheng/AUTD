"""Run with Blender --background --factory-startup --disable-autoexec only."""
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2] / "runtime/frontend/models"
if not bpy.app.background:
    raise RuntimeError("Use a separate background Blender process")

selected = set(sys.argv[sys.argv.index("--") + 1:]) if "--" in sys.argv else set()
sources = [p for p in sorted(ROOT.glob("*/*/*.blend")) if not selected or p.parent.name in selected]
missing = selected.difference(p.parent.name for p in sources)
if not sources or missing:
    raise ValueError(f"No Blender source for selection: {sorted(missing)}")

errors = []
for path in sources:
    bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    graph = bpy.context.evaluated_depsgraph_get()
    meshes = [o.evaluated_get(graph) for o in bpy.context.scene.objects
              if o.type == "MESH" and not o.hide_render]
    faces = sum(len(o.data.polygons) for o in meshes)
    if not faces:
        errors.append(f"{path.name}: no renderable faces")
    for obj in meshes:
        if not obj.data.materials or any(slot is None for slot in obj.data.materials):
            errors.append(f"{path.name}: check materials on {obj.name}")
    if path.stem == "labor_faceted":
        joints = {"head", "torso", "arm_l", "arm_r", "boot_l", "boot_r"}
        for joint in sorted(joints.difference(o.name for o in meshes)):
            errors.append(f"{path.name}: missing pivot {joint}")
    print(f"{path.name}: {len(meshes)} meshes, {faces} faces")

print(f"Checked {len(sources)} files, {len(errors)} findings")
if errors:
    raise ValueError("\n".join(errors))
