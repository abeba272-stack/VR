# vorschau.py – rendert alle Modelle aus modelle_bauen.py nebeneinander als PNG (zur Kontrolle).
import bpy, sys, os, math
argv = sys.argv[sys.argv.index("--") + 1:]
OUT = argv[0]
sys.argv = [sys.argv[0], "--", "/tmp/psvr_vorschau_dummy"]
hier = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else os.getcwd()
ns = {"__name__": "modelle"}
src = open(os.path.join(os.path.expanduser("~/psvr-kino/welt/modelle"), "modelle_bauen.py")).read()
src = src.split("for name, f in MODELLE.items():")[0]
exec(src, ns)
ns["leeren"]()
farben = {"baum": (0.15, 0.45, 0.2), "laubbaum": (0.3, 0.6, 0.2), "haus": (0.95, 0.9, 0.75), "turm": (0.6, 0.58, 0.55),
          "stein": (0.5, 0.5, 0.5), "berg": (0.45, 0.4, 0.35), "wolke": (1, 1, 1), "blume": (0.9, 0.2, 0.4), "säule": (0.95, 0.95, 0.92),
          "brunnen": (0.6, 0.6, 0.6)}
x = 0
for name, f in ns["MODELLE"].items():
    vorher = set(bpy.context.scene.objects)
    f()
    neu = [o for o in bpy.context.scene.objects if o not in vorher]
    for o in neu:
        o.location.x += x
    x += 1.3
# Hauptfarbe für die Vorschau
if "Haupt" in bpy.data.materials:
    bpy.data.materials["Haupt"].node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.85, 0.75, 0.55, 1)
bpy.ops.mesh.primitive_plane_add(size=40, location=(x / 2, 0, 0))
g = bpy.context.object; m = bpy.data.materials.new("Boden"); m.use_nodes = True
m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.25, 0.45, 0.2, 1); g.data.materials.append(m)
bpy.ops.object.light_add(type='SUN', rotation=(0.8, 0.2, 0.6)); bpy.context.object.data.energy = 4
w = bpy.data.worlds.new("W"); bpy.context.scene.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.6, 0.75, 0.95, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.8
bpy.ops.object.camera_add(location=(x / 2 - 0.65, -13.5, 2.2), rotation=(math.radians(84), 0, 0))
cam = bpy.context.object; cam.data.lens = 26; bpy.context.scene.camera = cam
s = bpy.context.scene
s.render.engine = 'BLENDER_EEVEE' if 'BLENDER_EEVEE' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else s.render.engine
s.render.resolution_x = 2400; s.render.resolution_y = 560; s.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print("VORSCHAU", OUT)
