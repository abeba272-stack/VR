import bpy, sys
bpy.ops.wm.read_factory_settings(use_empty=True)
def mat(name, rgb):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF"); b.inputs["Base Color"].default_value = (*rgb, 1)
    return m
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 0.5))
c = bpy.context.object; c.name = "Koerper"; c.data.materials.append(mat("Haupt", (0.8, 0.2, 0.2)))
bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.3, depth=0.5, location=(0.5, 0, 1.25))
k = bpy.context.object; k.name = "Spitze"; k.data.materials.append(mat("Dach", (0.2, 0.2, 0.8)))
bpy.ops.object.select_all(action='SELECT')
out = sys.argv[-1]
import inspect
props = [p.identifier for p in bpy.ops.wm.usd_export.get_rna_type().properties]
print("USDPROPS", props)
bpy.ops.wm.usd_export(filepath=out, selected_objects_only=False, export_materials=True)
print("EXPORTED", out)
