# Erzeugt ein detailreiches Testmodell (wie von einer KI) als .glb in modelle/eingang/, um importieren.py zu prüfen.
import bpy, os
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_monkey_add(location=(0, 0, 1))
o = bpy.context.object; o.rotation_euler.x = 0
m = o.modifiers.new("s", 'SUBSURF'); m.levels = 3; bpy.ops.object.modifier_apply(modifier="s")
mat = bpy.data.materials.new("Fell"); mat.use_nodes = True
mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.6, 0.35, 0.15, 1)
o.data.materials.append(mat)
ziel = os.path.expanduser("~/psvr-kino/welt/modelle/eingang/testaffe.glb"); os.makedirs(os.path.dirname(ziel), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=ziel, export_format='GLB')
print("TESTMODELL", sum(len(p.vertices) - 2 for p in o.data.polygons), "Dreiecke ->", ziel)
