# modelle_bauen.py – Zuständig: Thread „Objekte“. Baut alle Welt-Modelle in Blender und exportiert sie als USDZ.
# Aufruf (Mac):  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python modelle_bauen.py -- <zielordner> [name ...]
# Regeln: Ursprung = Mitte unten, Vorderseite in Blender nach +Y bauen; fertig() dreht so, dass sie in SceneKit nach +Z (zur Person) zeigt.
# Material "Haupt" färbt die App mit der gewünschten Farbe ein; die anderen Materialien behalten ihre Farbe.
# Niedrige Polygonzahl, weil die Brille in Stereo zweimal rendert.
import bpy, bmesh, sys, os, math, random
from mathutils import Vector, noise

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ZIEL = argv[0] if argv else os.path.join(os.path.dirname(__file__), "usdz")
NUR = set(argv[1:])
os.makedirs(ZIEL, exist_ok=True)

FARBEN = {  # (Grundfarbe, Rauheit, Leuchten)
    "Haupt": ((0.6, 0.6, 0.6), 0.8, None), "Holz": ((0.33, 0.2, 0.1), 0.9, None), "Dach": ((0.45, 0.12, 0.08), 0.85, None),
    "Glas": ((0.12, 0.18, 0.3), 0.2, None), "Leuchte": ((1.0, 0.85, 0.5), 0.3, (1.0, 0.85, 0.5)), "Schnee": ((0.95, 0.96, 1.0), 0.7, None),
    "Metall": ((0.12, 0.12, 0.13), 0.4, None), "Mitte": ((0.95, 0.75, 0.1), 0.7, None), "Stiel": ((0.2, 0.5, 0.15), 0.8, None),
    "Stein": ((0.5, 0.48, 0.45), 0.95, None), "Ziegel": ((0.55, 0.22, 0.15), 0.9, None), "Wasser": ((0.15, 0.4, 0.65), 0.1, None),
}

def leeren():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name):
    if name in bpy.data.materials: return bpy.data.materials[name]
    rgb, rough, emit = FARBEN[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*rgb, 1); b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1); b.inputs["Emission Strength"].default_value = 3
    return m

def setze(obj, material, glatt=False):
    obj.data.materials.clear(); obj.data.materials.append(mat(material))
    for p in obj.data.polygons: p.use_smooth = glatt
    return obj

def wackeln(obj, staerke, seed, nur_oben_von=None):
    rnd = random.Random(seed)
    for v in obj.data.vertices:
        if nur_oben_von is not None and v.co.z < nur_oben_von: continue
        v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * staerke

def zyl(r, h, x=0, y=0, z=0, n=12, r2=None, material="Haupt", glatt=False):
    if r2 is None: bpy.ops.mesh.primitive_cylinder_add(vertices=n, radius=r, depth=h, location=(x, y, z + h / 2))
    else: bpy.ops.mesh.primitive_cone_add(vertices=n, radius1=r, radius2=r2, depth=h, location=(x, y, z + h / 2))
    return setze(bpy.context.object, material, glatt)

def kegel(r, h, x=0, y=0, z=0, n=10, material="Haupt"):
    bpy.ops.mesh.primitive_cone_add(vertices=n, radius1=r, radius2=0, depth=h, location=(x, y, z + h / 2))
    return setze(bpy.context.object, material)

def kiste(sx, sy, sz, x=0, y=0, z=0, material="Haupt", rz=0, ry=0, rx=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, z + sz / 2), rotation=(rx, ry, rz))
    o = bpy.context.object; o.scale = (sx, sy, sz)
    return setze(o, material)

def kugel(r, x=0, y=0, z=0, stufen=2, material="Haupt", glatt=False, skala=(1, 1, 1)):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=stufen, radius=r, location=(x, y, z))
    o = bpy.context.object; o.scale = skala
    return setze(o, material, glatt)

def fertig(name):
    objs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.object; o.name = name
    vs = o.data.vertices
    mnx, mxx = min(v.co.x for v in vs), max(v.co.x for v in vs)
    mny, mxy = min(v.co.y for v in vs), max(v.co.y for v in vs)
    mnz = min(v.co.z for v in vs)
    d = Vector(((mnx + mxx) / 2, (mny + mxy) / 2, mnz))
    for v in vs: v.co -= d
    # 180° um die Hochachse: Blender-Vorderseite +Y landet nach dem Export sonst auf -Z (von der Person weg)
    for v in vs: v.co.x, v.co.y = -v.co.x, -v.co.y
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    pfad = os.path.join(ZIEL, name + ".usdz")
    bpy.ops.wm.usd_export(filepath=pfad, selected_objects_only=True, export_materials=True, generate_preview_surface=True,
                          convert_orientation=True, export_global_up_selection='Y', export_global_forward_selection='NEGATIVE_Z',
                          triangulate_meshes=True, export_uvmaps=False, export_animation=False)
    print(f"MODELL {name}: {tris} Dreiecke, Materialien {[m.name for m in o.data.materials]} -> {pfad}")

# ---------------- Modelle ----------------
def baum():
    zyl(0.045, 0.24, n=8, r2=0.035, material="Holz")
    for i, (r, h, z) in enumerate([(0.36, 0.40, 0.16), (0.29, 0.36, 0.38), (0.21, 0.32, 0.58), (0.12, 0.26, 0.76)]):
        k = kegel(r, h, z=z, n=9); k.rotation_euler.z = i * 0.7; wackeln(k, 0.012, i)

def laubbaum():
    zyl(0.075, 0.55, n=8, r2=0.04, material="Holz")
    a = zyl(0.025, 0.25, x=0.05, z=0.35, n=6, r2=0.012, material="Holz"); a.rotation_euler.y = 0.7
    for i, (x, y, z, r) in enumerate([(0, 0, 0.72, 0.3), (0.19, 0.05, 0.63, 0.2), (-0.17, -0.07, 0.65, 0.21), (0.03, 0.17, 0.82, 0.18), (-0.05, -0.16, 0.85, 0.16)]):
        k = kugel(r, x, y, z, stufen=2); wackeln(k, 0.035, 10 + i)

def haus():
    kiste(1.06, 1.06, 0.06, material="Stein")
    kiste(1.0, 1.0, 0.6, z=0.04)
    # Giebel (Hausfarbe) und Dachflächen
    bm = bmesh.new()
    for sx in (-0.5, 0.5):
        a, b, c = bm.verts.new((sx, -0.5, 0.64)), bm.verts.new((sx, 0.5, 0.64)), bm.verts.new((sx, 0, 0.98))
        bm.faces.new((a, b, c) if sx > 0 else (c, b, a))
    me = bpy.data.meshes.new("giebel"); bm.to_mesh(me); g = bpy.data.objects.new("giebel", me)
    bpy.context.collection.objects.link(g); setze(g, "Haupt")
    for sy in (-1, 1):
        bm = bmesh.new()
        v = [bm.verts.new(p) for p in [(-0.58, sy * 0.6, 0.58), (0.58, sy * 0.6, 0.58), (0.58, 0, 1.0), (-0.58, 0, 1.0)]]
        bm.faces.new(v if sy < 0 else list(reversed(v)))
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.05)
        me = bpy.data.meshes.new("dach"); bm.to_mesh(me); d = bpy.data.objects.new("dach", me)
        bpy.context.collection.objects.link(d); setze(d, "Dach")
    kiste(0.1, 0.1, 0.3, x=0.25, y=-0.15, z=0.78, material="Ziegel")
    kiste(0.19, 0.03, 0.34, y=0.505, z=0.06, material="Holz")                    # Tür vorne (+Y)
    for x in (-0.3, 0.3): kiste(0.17, 0.03, 0.15, x=x, y=0.505, z=0.32, material="Glas")
    for y in (-0.22, 0.22):
        for x in (-0.505, 0.505): kiste(0.03, 0.17, 0.15, x=x, y=y, z=0.32, material="Glas")

def turm():
    zyl(0.2, 0.08, n=16, material="Stein")
    zyl(0.16, 0.8, n=16, z=0.05)
    zyl(0.19, 0.06, n=16, z=0.85)
    for i in range(8):
        w = i * math.pi / 4
        kiste(0.07, 0.06, 0.08, x=0.17 * math.cos(w), y=0.17 * math.sin(w), z=0.91, rz=w)
    kegel(0.2, 0.32, z=0.91, n=16, material="Dach")
    for z in (0.35, 0.6): kiste(0.04, 0.03, 0.1, y=0.16, z=z, material="Glas")

def lampe():
    zyl(0.08, 0.05, n=12, material="Metall")
    zyl(0.025, 0.82, n=8, z=0.05, material="Metall")
    kiste(0.15, 0.15, 0.03, z=0.86, material="Metall")
    kiste(0.12, 0.12, 0.17, z=0.89, material="Leuchte")
    k = kegel(0.13, 0.08, z=1.06, n=4, material="Metall"); k.rotation_euler.z = math.pi / 4
    kugel(0.018, z=1.15, stufen=1, material="Metall")

def stein():
    k = kugel(0.5, stufen=2, skala=(1, 0.8, 0.55)); wackeln(k, 0.07, 3)

def berg():
    bpy.ops.mesh.primitive_cone_add(vertices=28, radius1=0.5, radius2=0, depth=0.7, location=(0, 0, 0.35), end_fill_type='NOTHING')
    o = bpy.context.object
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=4, use_grid_fill=True)
    for v in bm.verts:
        hoehe = v.co.z + 0.35
        if hoehe < 0.01: continue
        n = noise.noise(v.co * 6.0) * 0.06 + noise.noise(v.co * 14.0) * 0.02
        rad = Vector((v.co.x, v.co.y, 0))
        if rad.length > 0.001: v.co += rad.normalized() * n
        v.co.z += n * 0.6
    bm.to_mesh(o.data); bm.free()
    o.data.materials.append(mat("Stein")); o.data.materials.append(mat("Schnee"))
    for p in o.data.polygons:
        p.use_smooth = False
        z = sum(o.data.vertices[i].co.z for i in p.vertices) / len(p.vertices) + 0.35
        p.material_index = 1 if z > 0.48 + noise.noise(p.center * 9) * 0.05 else 0
    # Bergfarbe: Fels heißt hier "Haupt", damit Claude ihn einfärben kann
    o.data.materials[0] = mat("Haupt")

def wolke():
    for i, (x, y, z, r) in enumerate([(0, 0, 0.22, 0.24), (0.25, 0.02, 0.15, 0.17), (-0.26, -0.03, 0.15, 0.18), (0.1, 0.1, 0.3, 0.16), (-0.12, -0.08, 0.3, 0.15), (0.38, -0.02, 0.1, 0.1)]):
        k = kugel(r, x, y, z, stufen=2, glatt=True, skala=(1, 0.8, 0.8)); wackeln(k, 0.01, 20 + i)

def blume():
    s = zyl(0.012, 0.7, n=6, material="Stiel"); s.rotation_euler.x = 0.05
    b = kugel(0.1, x=0.06, z=0.22, stufen=1, material="Stiel", skala=(1, 0.35, 0.1)); b.rotation_euler.y = -0.5
    kugel(0.05, y=0.035, z=0.72, stufen=2, material="Mitte")
    for i in range(7):
        w = i * 2 * math.pi / 7
        p = kugel(0.085, x=0.08 * math.cos(w), y=0.035 + 0.08 * math.sin(w), z=0.72, stufen=1, skala=(1, 0.45, 0.15))
        p.rotation_euler = (0.25, 0, w)

def saeule():
    kiste(0.36, 0.36, 0.06)
    zyl(0.15, 0.04, n=24, z=0.06)
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.12, depth=0.78, location=(0, 0, 0.1 + 0.39))
    o = setze(bpy.context.object, "Haupt")
    for i, v in enumerate(o.data.vertices):
        w = math.atan2(v.co.y, v.co.x); k = round(w / (2 * math.pi / 24)) % 2
        if k: v.co.x *= 0.88; v.co.y *= 0.88
    zyl(0.15, 0.04, n=24, z=0.88)
    kiste(0.36, 0.36, 0.06, z=0.92)

def bank():
    for x in (-0.5, 0.5):
        kiste(0.05, 0.42, 0.04, x=x, y=0, z=0.38, material="Metall")
        kiste(0.05, 0.05, 0.4, x=x, y=0.15, material="Metall")
        kiste(0.05, 0.05, 0.4, x=x, y=-0.15, material="Metall")
        kiste(0.05, 0.04, 0.45, x=x, y=-0.2, z=0.42, material="Metall", rx=-0.25)
    for y in (-0.13, 0.0, 0.13): kiste(1.2, 0.11, 0.03, y=y, z=0.42, material="Holz")
    for z in (0.58, 0.72): kiste(1.2, 0.03, 0.1, y=-0.22 - (z - 0.5) * 0.25, z=z, material="Holz", rx=-0.25)

def brunnen():
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.5, depth=0.3, location=(0, 0, 0.15))
    o = setze(bpy.context.object, "Haupt")
    bm = bmesh.new(); bm.from_mesh(o.data)
    top = [f for f in bm.faces if f.normal.z > 0.9]
    bmesh.ops.inset_region(bm, faces=top, thickness=0.07)
    bmesh.ops.translate(bm, verts=list({v for f in top for v in f.verts}), vec=(0, 0, -0.2))
    bm.to_mesh(o.data); bm.free()
    zyl(0.44, 0.02, n=24, z=0.22, material="Wasser")
    zyl(0.07, 0.55, n=10, material="Haupt")
    zyl(0.22, 0.12, n=16, r2=0.06, z=0.5, material="Haupt").rotation_euler.x = math.pi
    zyl(0.19, 0.02, n=16, z=0.6, material="Wasser")
    kugel(0.04, z=0.68, stufen=1, material="Haupt")

MODELLE = {"baum": baum, "laubbaum": laubbaum, "haus": haus, "turm": turm, "lampe": lampe, "stein": stein, "berg": berg,
           "wolke": wolke, "blume": blume, "säule": saeule, "bank": bank, "brunnen": brunnen}

for name, f in MODELLE.items():
    if NUR and name not in NUR: continue
    leeren()
    try:
        f(); fertig(name)
    except Exception as e:
        import traceback; traceback.print_exc(); print(f"MODELL {name}: FEHLER {e}")
