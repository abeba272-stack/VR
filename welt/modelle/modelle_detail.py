# modelle_detail.py – Zuständig: Thread „Objekte“. Detailreichere Modelle nach Higgsfield-Vorlagen (modelle/bilder/, modelle/ansichten/).
# Aufruf: Blender -b --factory-startup --python modelle_detail.py -- <usdz-ziel> [name ...]
# Nutzt die Helfer aus modelle_bauen.py. Rendert zu jedem Modell eine Vorschau nach modelle/vorschau/<name>.png.
import bpy, bmesh, sys, os, math, random
from mathutils import Vector, Matrix, noise
HIER = os.path.expanduser("~/psvr-kino/welt/modelle")
_argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
_src = open(os.path.join(HIER, "modelle_bauen.py")).read().split("# ---------------- Modelle ----------------")[0]
sys.argv = [sys.argv[0], "--", _argv[0] if _argv else os.path.join(HIER, "usdz")]
exec(_src, globals())
NUR = set(_argv[1:])
FARBEN.update({
    "Reifen": ((0.04, 0.04, 0.045), 0.9, None), "Chrom": ((0.8, 0.8, 0.82), 0.15, None),
    "Scheinwerfer": ((1.0, 0.97, 0.85), 0.2, (1.0, 0.95, 0.8)), "Ruecklicht": ((0.8, 0.05, 0.05), 0.3, None),
    "Innen": ((0.25, 0.2, 0.18), 0.9, None), "Auge": ((0.03, 0.03, 0.03), 0.2, None), "Nase": ((0.08, 0.06, 0.06), 0.5, None),
    "Hell": ((0.95, 0.9, 0.8), 0.8, None), "Dunkel": ((0.12, 0.08, 0.06), 0.8, None), "Huf": ((0.1, 0.08, 0.07), 0.7, None),
    "Horn": ((0.75, 0.65, 0.5), 0.6, None), "Fluegel": ((0.3, 0.45, 0.25), 0.8, None), "Bauch": ((0.85, 0.85, 0.6), 0.8, None),
    "Marmor": ((0.85, 0.85, 0.83), 0.5, None), "Segel": ((0.85, 0.8, 0.7), 0.9, None), "Fachwerk": ((0.3, 0.2, 0.12), 0.9, None),
    "Putz": ((0.92, 0.88, 0.8), 0.9, None), "Rot": ((0.7, 0.12, 0.1), 0.6, None),
})

def stab(a, b, r, material="Haupt", n=8, r2=None):
    """Zylinder (oder Kegelstumpf) von Punkt a nach Punkt b."""
    a, b = Vector(a), Vector(b); d = b - a
    if r2 is None: bpy.ops.mesh.primitive_cylinder_add(vertices=n, radius=r, depth=d.length, location=(a + b) / 2)
    else: bpy.ops.mesh.primitive_cone_add(vertices=n, radius1=r, radius2=r2, depth=d.length, location=(a + b) / 2)
    o = bpy.context.object
    o.rotation_mode = 'QUATERNION'; o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    return setze(o, material, glatt=True)

def runde_kiste(sx, sy, sz, x=0, y=0, z=0, rund=0.1, seg=3, material="Haupt", glatt=True):
    o = kiste(sx, sy, sz, x, y, z, material)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    m = o.modifiers.new("b", 'BEVEL'); m.width = rund; m.segments = seg; m.limit_method = 'NONE'
    bpy.ops.object.modifier_apply(modifier="b")
    for p in o.data.polygons: p.use_smooth = glatt
    return o

def koerper(punkte, material="Haupt", stufen=2, glatt=True, ausgleich=1.45):
    """Organischer Körper: Kette/Baum aus (Punkt, Radius, Elternindex). Skin-Modifier + Subdivision."""
    me = bpy.data.meshes.new("koerper"); o = bpy.data.objects.new("koerper", me); bpy.context.collection.objects.link(o)
    bm = bmesh.new(); vs = [bm.verts.new(p) for p, r, e in punkte]
    for i, (p, r, e) in enumerate(punkte):
        if e is not None: bm.edges.new((vs[e], vs[i]))
    bm.to_mesh(me); bm.free()
    sk = o.modifiers.new("skin", 'SKIN'); sk.use_smooth_shade = glatt
    for i, (p, r, e) in enumerate(punkte):
        rr = tuple(v * ausgleich for v in (r if isinstance(r, tuple) else (r, r)))   # Subdivision schrumpft die Haut
        o.data.skin_vertices[0].data[i].radius = rr
    o.data.skin_vertices[0].data[0].use_root = True
    sub = o.modifiers.new("sub", 'SUBSURF'); sub.levels = stufen; sub.render_levels = stufen
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    bpy.ops.object.modifier_apply(modifier="skin"); bpy.ops.object.modifier_apply(modifier="sub")
    setze(o, material, glatt)
    return o

def vorschau(name):
    """Rendert das fertige Modell (3/4-Ansicht) nach modelle/vorschau/<name>.png."""
    os.makedirs(os.path.join(HIER, "vorschau"), exist_ok=True)
    o = bpy.context.object
    vs = [o.matrix_world @ v.co for v in o.data.vertices]
    mn = Vector([min(v[i] for v in vs) for i in range(3)]); mx = Vector([max(v[i] for v in vs) for i in range(3)])
    c = (mn + mx) / 2; gr = (mx - mn).length
    bpy.ops.object.camera_add(location=c + Vector((gr * 0.9, -gr * 1.1, gr * 0.55)))
    cam = bpy.context.object; cam.data.lens = 50
    cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.camera = cam
    bpy.ops.object.light_add(type='SUN', rotation=(0.7, 0.3, 0.9)); bpy.context.object.data.energy = 2.3
    w = bpy.data.worlds.new("W"); bpy.context.scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.82, 0.9, 1)
    s = bpy.context.scene; s.render.resolution_x = 700; s.render.resolution_y = 520
    s.view_settings.view_transform = 'Standard'
    s.render.filepath = os.path.join(HIER, "vorschau", name + ".png")
    bpy.ops.render.render(write_still=True)
    cam.location = c + Vector((gr * 1.5, 0, gr * 0.15)); cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
    s.render.filepath = os.path.join(HIER, "vorschau", name + "_seite.png")
    bpy.ops.render.render(write_still=True)

# ---------------- Textur aus den Rundum-Ansichten ----------------
# Je Modell: Kopf/Vorderseite in der Seitenansicht rechts (True) oder links (False).
PROJEKTION = {"pferd": True, "hund": False, "katze": True, "reh": False, "drache": False, "auto": False, "ruderboot": True}   # Statue ohne: Projektion malte Beine auf den Sockel
NICHT_PROJIZIEREN = {"Auge", "Nase", "Glas", "Chrom", "Scheinwerfer", "Ruecklicht", "Leuchte", "Reifen", "Metall", "Horn", "Huf"}

def ansichten_boxen(img):
    """Findet die 4 Ansichten (vorne, Seite, hinten, oben) im Blatt: Pixel-Rechtecke (x0, x1, y0, y1), Ursprung unten links."""
    import numpy as np
    W, H = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)
    m = px[:, :, :3].min(axis=2) < 0.86
    zm = m.mean(axis=1)                                       # dünne, durchgehende Bodenlinien entfernen
    for r in range(H):
        if zm[r] > 0.85 and min(zm[max(r - 6, 0)], zm[min(r + 6, H - 1)]) < 0.5: m[r, :] = False
    k = 4                                                     # grob rastern, dann zusammenhängende Flächen suchen
    g = m[:H // k * k, :W // k * k].reshape(H // k, k, W // k, k).any(axis=(1, 3))
    gh, gw = g.shape; lab = np.zeros(g.shape, dtype=np.int32); teile = []
    for sy in range(gh):
        for sx in range(gw):
            if not g[sy, sx] or lab[sy, sx]: continue
            nr = len(teile) + 1; lab[sy, sx] = nr; st = [(sy, sx)]; n = 0; x0 = x1 = sx; y0 = y1 = sy
            while st:
                cy, cx = st.pop(); n += 1
                x0 = min(x0, cx); x1 = max(x1, cx); y0 = min(y0, cy); y1 = max(y1, cy)
                for ny, nx in ((cy + 1, cx), (cy - 1, cx), (cy, cx + 1), (cy, cx - 1)):
                    if 0 <= ny < gh and 0 <= nx < gw and g[ny, nx] and not lab[ny, nx]: lab[ny, nx] = nr; st.append((ny, nx))
            teile.append((n, x0 * k, (x1 + 1) * k, y0 * k, (y1 + 1) * k))
    gross = sorted(teile, reverse=True)[:4]
    boxen = sorted([t[1:] for t in gross], key=lambda b: b[0] + b[1])
    return boxen, W, H

def hintergrund_fuellen(img, ziel, schritte=90):
    """Weißen Hintergrund mit den Nachbarfarben auffüllen, damit ungenaue Projektionen (Beine, Ränder) keine weißen Streifen geben."""
    import numpy as np
    W, H = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)
    rgb = px[:, :, :3].copy()
    hell = rgb.min(axis=2) > 0.8                               # Hintergrund = helle Fläche, die mit dem Bildrand verbunden ist
    bg = np.zeros((H, W), bool); bg[0, :] = bg[-1, :] = True; bg[:, 0] = bg[:, -1] = True; bg &= hell
    while True:
        n = bg | np.roll(bg, 1, 0) | np.roll(bg, -1, 0) | np.roll(bg, 1, 1) | np.roll(bg, -1, 1)
        n &= hell
        if n.sum() == bg.sum(): break
        bg = n
    for _ in range(2): bg = bg | np.roll(bg, 1, 0) | np.roll(bg, -1, 0) | np.roll(bg, 1, 1) | np.roll(bg, -1, 1)   # Kantensaum weg
    voll = ~bg
    for _ in range(schritte):
        summe = np.zeros_like(rgb); anz = np.zeros((H, W), dtype=np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            v = np.roll(np.roll(voll, dy, 0), dx, 1); c = np.roll(np.roll(rgb, dy, 0), dx, 1)
            summe += c * v[:, :, None]; anz += v
        neu = (~voll) & (anz > 0)
        rgb[neu] = summe[neu] / anz[neu][:, None]; voll = voll | neu
    out = bpy.data.images.new("textur", W, H)
    px[:, :, :3] = rgb; px[:, :, 3] = 1; out.pixels = px.ravel().tolist()
    out.filepath_raw = ziel; out.file_format = 'PNG'; out.save()
    return out

def projizieren(o, name):
    """Projiziert die Higgsfield-Rundum-Ansicht als Farbtextur auf das Modell (Vorderseite +Y, vor dem Umdrehen)."""
    if name not in PROJEKTION: return
    pfad = os.path.join(HIER, "ansichten", ("windmuehle" if name == "windmühle" else name) + ".png")
    img = bpy.data.images.load(pfad)
    boxen, W, H = ansichten_boxen(img)
    if len(boxen) != 4: print(f"MODELL {name}: Ansichten nicht erkannt ({len(boxen)})"); return
    vorne, seite, hinten, oben = boxen
    rechts = PROJEKTION[name]
    img = hintergrund_fuellen(img, os.path.join(HIER, "ansichten", "textur_" + ("windmuehle" if name == "windmühle" else name) + ".png"))
    tm = bpy.data.materials.new("Textur"); tm.use_nodes = True
    nt = tm.node_tree; bsdf = nt.nodes["Principled BSDF"]; tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img
    tex.interpolation = 'Linear'; nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"]); bsdf.inputs["Roughness"].default_value = 0.75
    o.data.materials.append(tm); ti = len(o.data.materials) - 1
    bm = bmesh.new(); bm.from_mesh(o.data)
    uv = bm.loops.layers.uv.verify()
    vs = [v.co for v in bm.verts]
    mn = Vector([min(v[i] for v in vs) for i in range(3)]); mx = Vector([max(v[i] for v in vs) for i in range(3)]); gr = mx - mn
    def abb(box, u, t, rand=0.035):
        u = rand + u * (1 - 2 * rand); t = rand + t * (1 - 2 * rand)
        return ((box[0] + u * (box[1] - box[0])) / W, (box[2] + t * (box[3] - box[2])) / H)
    for f in bm.faces:
        mname = o.data.materials[f.material_index].name if f.material_index < len(o.data.materials) else ""
        if mname.split(".")[0] in NICHT_PROJIZIEREN: continue
        n = f.normal
        wahl = max((("vorne", n.y), ("hinten", -n.y), ("seite", abs(n.x) * 1.15), ("oben", n.z * 0.95)), key=lambda e: e[1])[0]
        for l in f.loops:
            x, y, z = l.vert.co
            if wahl == "vorne": l[uv].uv = abb(vorne, (mx.x - x) / gr.x, (z - mn.z) / gr.z)
            elif wahl == "hinten": l[uv].uv = abb(hinten, (x - mn.x) / gr.x, (z - mn.z) / gr.z)
            elif wahl == "seite": l[uv].uv = abb(seite, ((y - mn.y) if rechts else (mx.y - y)) / gr.y, (z - mn.z) / gr.z)
            else: l[uv].uv = abb(oben, (x - mn.x) / gr.x, (y - mn.y) / gr.y)
        f.material_index = ti
    weg = [f for f in bm.faces if f.material_index < len(o.data.materials) and o.data.materials[f.material_index].name.split(".")[0] in ("Auge", "Nase")]
    bmesh.ops.delete(bm, geom=weg, context='FACES')                  # gemalte Augen/Nase der Vorlage statt Kugeln
    bm.to_mesh(o.data); bm.free()
    # Bild ins Modell packen, damit der USDZ-Export es mitnimmt
    print(f"MODELL {name}: Textur projiziert, Ansichten {boxen}")

def fertig_mit_vorschau(name, haupt_rgb=None):
    objs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.object; o.name = name
    projizieren(o, name)
    vs = o.data.vertices
    d = Vector(((min(v.co.x for v in vs) + max(v.co.x for v in vs)) / 2, (min(v.co.y for v in vs) + max(v.co.y for v in vs)) / 2, min(v.co.z for v in vs)))
    for v in vs: v.co -= d
    for v in vs: v.co.x, v.co.y = -v.co.x, -v.co.y          # 180° (siehe fertig() in modelle_bauen.py)
    o.data.update()
    if haupt_rgb and "Haupt" in bpy.data.materials:
        bpy.data.materials["Haupt"].node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*haupt_rgb, 1)
    bpy.ops.object.material_slot_remove_unused()             # sonst fehlt bei manchen Modellen die Textur im USDZ
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    pfad = os.path.join(ZIEL, name + ".usdz")
    bpy.ops.wm.usd_export(filepath=pfad, selected_objects_only=True, export_materials=True, generate_preview_surface=True,
                          convert_orientation=True, export_global_up_selection='Y', export_global_forward_selection='NEGATIVE_Z',
                          triangulate_meshes=True, export_uvmaps=True, export_textures_mode='NEW', overwrite_textures=True, export_animation=False)
    print(f"MODELL {name}: {tris} Dreiecke, Materialien {[m.name for m in o.data.materials]} -> {pfad}")
    vorschau(name)

# ---------------- Detail-Modelle ----------------
def profil(punkte, breite, material="Haupt", rund=0.1, seg=3, winkel=35):
    """Seitenprofil [(y, z), ...] (Länge entlang Y, vorne = +Y), in X auf 'breite' extrudiert, Kanten abgerundet."""
    bm = bmesh.new()
    vs = [bm.verts.new((-breite / 2, y, z)) for y, z in punkte]
    f = bm.faces.new(vs)
    r = bmesh.ops.extrude_face_region(bm, geom=[f])
    for v in [e for e in r["geom"] if isinstance(e, bmesh.types.BMVert)]: v.co.x += breite
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("profil"); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new("profil", me); bpy.context.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    return o

def runden(o, rund, seg=3, winkel=35):
    bpy.context.view_layer.objects.active = o
    m = o.modifiers.new("b", 'BEVEL'); m.width = rund; m.segments = seg; m.limit_method = 'ANGLE'; m.angle_limit = math.radians(winkel)
    bpy.ops.object.modifier_apply(modifier="b")

def platte(ecken, material, normal_versatz=0.008):
    """Flaches Polygon (z. B. Fenster) aus Eckpunkten, leicht nach außen versetzt."""
    bm = bmesh.new(); vs = [bm.verts.new(Vector(p)) for p in ecken]; f = bm.faces.new(vs)
    n = Vector(normal_versatz) if isinstance(normal_versatz, tuple) else Vector((0, 0, 0))
    for v in vs: v.co += n
    bmesh.ops.solidify(bm, geom=[f], thickness=0.004)   # beidseitig sichtbar (SceneKit blendet Rückseiten aus)
    me = bpy.data.meshes.new("platte"); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new("platte", me); bpy.context.collection.objects.link(o)
    return setze(o, material)

def rad(x, y, r, b, z=None):
    z = r if z is None else z
    t = zyl(r, b, n=22, material="Reifen", glatt=True); t.rotation_euler.y = math.pi / 2; t.location = (x, y, z)
    f = zyl(r * 0.62, b + 0.02, n=18, material="Haupt", glatt=True); f.rotation_euler.y = math.pi / 2; f.location = (x, y, z)
    k = zyl(r * 0.3, b + 0.05, n=14, material="Chrom", glatt=True); k.rotation_euler.y = math.pi / 2; k.location = (x, y, z)

def auto():
    """Runder Kleinwagen nach ansichten/auto.png. Länge 3 m, vorne = +Y."""
    B = 1.32
    pr = [(-1.50, 0.24), (1.50, 0.24), (1.56, 0.42), (1.52, 0.62), (1.38, 0.76), (1.05, 0.84), (0.62, 0.88),
          (0.30, 1.28), (0.05, 1.34), (-0.65, 1.34), (-0.92, 1.28), (-1.22, 0.98), (-1.45, 0.82), (-1.56, 0.62), (-1.56, 0.40)]
    o = profil(pr, B); setze(o, "Haupt", glatt=True)
    for v in o.data.vertices:                                   # Kabine schmaler, Seiten oben leicht eingezogen
        if v.co.z > 0.86: v.co.x *= 0.86 - (v.co.z - 0.86) * 0.12
    runden(o, 0.16, seg=4, winkel=30)
    for p in o.data.polygons: p.use_smooth = True
    xs = lambda z: B / 2 * (0.86 - (z - 0.86) * 0.12)
    # Seitenfenster (zwei je Seite, dazwischen B-Säule)
    for s in (-1, 1):
        for poly in ([(0.40, 0.95), (0.20, 1.22), (-0.22, 1.24), (-0.22, 0.95)], [(-0.34, 0.95), (-0.34, 1.24), (-0.80, 1.22), (-1.02, 0.95)]):
            platte([(s * (xs(z) + 0.003), y, z) for y, z in poly], "Glas", 0.0)
    # Front- und Heckscheibe
    platte([(-0.47, 0.60, 0.93), (0.47, 0.60, 0.93), (0.40, 0.33, 1.25), (-0.40, 0.33, 1.25)], "Glas", (0, 0.016, 0.012))
    platte([(-0.40, -0.93, 1.25), (0.40, -0.93, 1.25), (0.45, -1.18, 1.0), (-0.45, -1.18, 1.0)], "Glas", (0, -0.016, 0.014))
    # Räder
    for y in (-1.0, 1.0):
        for s in (-1, 1): rad(s * 0.58, y, 0.29, 0.2)
    # Scheinwerfer mit Chromring, Blinker, Rücklichter
    for s in (-1, 1):
        r = zyl(0.11, 0.05, n=16, material="Chrom", glatt=True); r.rotation_euler.x = math.pi / 2; r.location = (s * 0.42, 1.50, 0.62)
        kugel(0.095, x=s * 0.42, y=1.53, z=0.62, stufen=2, material="Scheinwerfer", glatt=True, skala=(1, 0.45, 1))
        kugel(0.04, x=s * 0.33, y=1.55, z=0.47, stufen=1, material="Leuchte", glatt=True)
        kiste(0.08, 0.04, 0.16, x=s * 0.48, y=-1.56, z=0.52, material="Ruecklicht")
        kiste(0.06, 0.12, 0.03, x=s * 0.6, y=0.55, z=0.82, material="Chrom")          # Spiegelarm
        kiste(0.04, 0.12, 0.07, x=s * 0.66, y=0.55, z=0.86, material="Chrom")         # Spiegel
        kiste(0.02, 0.14, 0.03, x=s * (B / 2 + 0.01), y=-0.05, z=0.8, material="Chrom")  # Türgriff
        # Türfuge
        platte([(s * (B / 2 + 0.004), 0.42, 0.3), (s * (B / 2 + 0.004), 0.45, 0.88), (s * (B / 2 + 0.004), 0.43, 0.88), (s * (B / 2 + 0.004), 0.40, 0.3)], "Metall", 0.0)
        platte([(s * (B / 2 + 0.004), -0.62, 0.3), (s * (B / 2 + 0.004), -0.62, 0.88), (s * (B / 2 + 0.004), -0.64, 0.88), (s * (B / 2 + 0.004), -0.64, 0.3)], "Metall", 0.0)
    # Stoßstangen (Chrom) und Kennzeichenfeld
    for y, z in ((1.60, 0.34), (-1.60, 0.34)):
        st = stab((-0.68, y, z), (0.68, y, z), 0.035, "Chrom", n=10)
    kiste(0.36, 0.02, 0.1, y=-1.585, z=0.4, material="Hell")
    kiste(0.12, 0.03, 0.08, y=1.565, z=0.7, material="Chrom")                         # Emblem
    for x in (-0.16, 0, 0.16): kiste(0.08, 0.02, 0.02, x=x, y=-1.56, z=0.7, material="Metall")  # Lüftung hinten
    return (0.55, 0.75, 0.9)


def ruderboot():
    """Holz-Ruderboot nach ansichten/ruderboot.png. Länge 3,2 m, Bug = +Y."""
    L2, W = 1.6, 0.62
    def w(t): return max(0.012, W * (1 - abs(t) ** 2.3) if t > 0 else W * (1 - 0.42 * t * t))
    def zg(t): return 0.55 + 0.14 * max(t, 0) ** 2 + 0.06 * max(-t, 0) ** 2
    def zk(t): return 0.25 * max(t - 0.35, 0) ** 2 / 0.42 + 0.06 * max(-t, 0) ** 2
    N, M = 26, 9
    bm = bmesh.new(); reihen = []
    for i in range(N + 1):
        t = -1 + 2 * i / N; y = t * L2; d = zg(t) - zk(t); r = []
        for j in range(2 * M + 1):
            a = math.pi * j / (2 * M); c = math.cos(a)
            x = w(t) * math.copysign(abs(c) ** 0.75, c); z = zg(t) - d * math.sin(a) ** 0.55
            r.append(bm.verts.new((x, y, z)))
        reihen.append(r)
    for i in range(N):
        for j in range(2 * M):
            bm.faces.new((reihen[i][j], reihen[i][j + 1], reihen[i + 1][j + 1], reihen[i + 1][j]))
    bm.faces.new(list(reversed(reihen[0])))                                       # Spiegel (Heck)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.004)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("rumpf"); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new("rumpf", me); bpy.context.collection.objects.link(o); bpy.context.view_layer.objects.active = o
    m = o.modifiers.new("d", 'SOLIDIFY'); m.thickness = 0.035; bpy.ops.object.modifier_apply(modifier="d")
    setze(o, "Haupt", glatt=True)
    # Dollbord (dunkle Kante) entlang der Oberkante
    for s in (-1, 1):
        pk = [(s * w(-1 + 2 * i / N), (-1 + 2 * i / N) * L2, zg(-1 + 2 * i / N) + 0.01) for i in range(N + 1)]
        for a, b in zip(pk, pk[1:]): stab(a, b, 0.028, "Dunkel", n=6)
    stab((-w(-1), -L2, zg(-1) + 0.01), (w(-1), -L2, zg(-1) + 0.01), 0.028, "Dunkel", n=6)
    stab((0, L2 - 0.02, zg(1) - 0.05), (0, L2 + 0.04, zg(1) + 0.1), 0.035, "Holz", n=6)     # Steven
    # Ducht (Sitzbretter), Bodenbretter, Dollen, Riemen
    for t, z in ((0.15, 0.36), (-0.62, 0.38)):
        kiste(2 * w(t) * 0.93, 0.26, 0.05, y=t * L2, z=z, material="Holz")
    kiste(2 * w(-0.62) * 0.9, 0.3, 0.05, y=-0.92 * L2, z=0.42, material="Holz")
    for x in (-0.18, 0, 0.18): kiste(0.16, 2.2, 0.02, x=x, y=-0.1, z=0.07, material="Holz")
    for s in (-1, 1):
        stab((s * w(0.15), 0.15 * L2, zg(0.15)), (s * w(0.15), 0.15 * L2, zg(0.15) + 0.12), 0.015, "Metall", n=6)
        x = s * 0.2
        stab((x, -1.15, 0.44), (x, 1.0, 0.43), 0.024, "Holz", n=8)                 # Riemenschaft
        kiste(0.15, 0.55, 0.018, x=x, y=-1.25, z=0.43, material="Holz")             # Blatt
    return (0.42, 0.26, 0.13)

def windmuehle():
    """Turmwindmühle (Stein unten, Galerie, Fachwerk oben, Ziegeldach, 4 Flügel) nach ansichten/windmuehle.png. Flügel vorne = +Y."""
    zyl(2.3, 3.4, n=8, r2=1.95, material="Stein").rotation_euler.z = math.pi / 8   # Steinsockel
    zyl(2.38, 0.15, n=8, material="Stein").rotation_euler.z = math.pi / 8
    kiste(0.8, 0.1, 1.5, y=2.2, z=0.05, material="Holz", rx=-0.15)                   # Tür
    for (x, y, z) in ((-1.25, 1.85, 1.3), (1.25, 1.85, 1.3), (0, 1.97, 2.6)): kiste(0.35, 0.1, 0.5, x=x, y=y, z=z, material="Glas")
    # Galerie mit Geländer
    zyl(2.95, 0.16, n=8, z=3.4, material="Holz").rotation_euler.z = math.pi / 8
    pk = [(2.85 * math.cos(math.pi / 8 + k * math.pi / 4), 2.85 * math.sin(math.pi / 8 + k * math.pi / 4)) for k in range(9)]
    for (x0, y0), (x1, y1) in zip(pk, pk[1:]):
        stab((x0, y0, 4.3), (x1, y1, 4.3), 0.05, "Holz", n=4)
        for k in range(4):
            f = k / 4; stab((x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, 3.56), (x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, 4.3), 0.03, "Holz", n=4)
        stab((x0 * 0.75, y0 * 0.75, 2.75), (x0, y0, 3.42), 0.06, "Holz", n=4)        # Streben
    # Fachwerk-Obergeschoss
    BX, BY, Z0, H = 3.4, 3.0, 3.56, 3.1
    kiste(BX, BY, H, z=Z0, material="Putz")
    rr = 0.075
    for sx in (-1, 1):                                                                 # Seiten (±X)
        x = sx * (BX / 2 + 0.02)
        for y in (-BY / 2, -BY / 6, BY / 6, BY / 2): stab((x, y, Z0), (x, y, Z0 + H), rr, "Fachwerk", n=4)
        for z in (Z0, Z0 + 1.2, Z0 + H): stab((x, -BY / 2, z), (x, BY / 2, z), rr, "Fachwerk", n=4)
        stab((x, -BY / 2, Z0), (x, -BY / 6, Z0 + 1.2), rr, "Fachwerk", n=4); stab((x, BY / 2, Z0), (x, BY / 6, Z0 + 1.2), rr, "Fachwerk", n=4)
        stab((x, -BY / 2, Z0 + H), (x, -BY / 6, Z0 + 1.2), rr, "Fachwerk", n=4); stab((x, BY / 2, Z0 + H), (x, BY / 6, Z0 + 1.2), rr, "Fachwerk", n=4)
        kiste(0.04, 0.4, 0.5, x=x, z=Z0 + 1.8, material="Glas")
    for sy in (-1, 1):                                                                 # Vorder-/Rückseite (±Y)
        y = sy * (BY / 2 + 0.02)
        for x in (-BX / 2, -BX / 6, BX / 6, BX / 2): stab((x, y, Z0), (x, y, Z0 + H), rr, "Fachwerk", n=4)
        for z in (Z0, Z0 + 1.2, Z0 + H): stab((-BX / 2, y, z), (BX / 2, y, z), rr, "Fachwerk", n=4)
        stab((-BX / 2, y, Z0 + 1.2), (-BX / 6, y, Z0 + H), rr, "Fachwerk", n=4); stab((BX / 2, y, Z0 + 1.2), (BX / 6, y, Z0 + H), rr, "Fachwerk", n=4)
        kiste(0.4, 0.04, 0.5, y=y, z=Z0 + 1.9, material="Glas")
    # Giebel (Holz, grau) und Ziegeldach – First entlang X
    ZD = Z0 + H; HD = 1.7
    for sy in (-1, 1):
        bm = bmesh.new(); vs = [bm.verts.new(p) for p in ((-BX / 2, sy * BY / 2, ZD), (BX / 2, sy * BY / 2, ZD), (0, sy * BY / 2, ZD + HD))]
        bm.faces.new(vs); bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.06)
        me = bpy.data.meshes.new("g"); bm.to_mesh(me); g = bpy.data.objects.new("g", me); bpy.context.collection.objects.link(g); setze(g, "Metall")
    for sx in (-1, 1):
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in ((sx * (BX / 2 + 0.3), -BY / 2 - 0.25, ZD - 0.2), (sx * (BX / 2 + 0.3), BY / 2 + 0.25, ZD - 0.2), (0, BY / 2 + 0.25, ZD + HD + 0.05), (0, -BY / 2 - 0.25, ZD + HD + 0.05))]
        bm.faces.new(vs); bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.12)
        me = bpy.data.meshes.new("d"); bm.to_mesh(me); d = bpy.data.objects.new("d", me); bpy.context.collection.objects.link(d); setze(d, "Dach")
    # Welle, Nabe, Flügel (X-Stellung)
    hz = ZD + 0.9; hy = BY / 2 + 0.55
    stab((0, BY / 2 - 0.3, hz), (0, hy, hz), 0.14, "Holz", n=10)
    kugel(0.22, y=hy, z=hz, stufen=2, material="Holz", glatt=True)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2; d = Vector((math.cos(a), 0, math.sin(a))); q = Vector((-math.sin(a), 0, math.cos(a)))
        c = Vector((0, hy + 0.08, hz))
        stab(c, c + d * 5.6, 0.08, "Holz", n=4)                                         # Rute
        for seite in (0.25, 0.95):                                                     # Gitterrahmen auf einer Seite
            stab(c + d * 1.0 + q * seite, c + d * 5.5 + q * seite, 0.035, "Holz", n=4)
        for i in range(12):
            f = 1.0 + i * 4.5 / 11; stab(c + d * f, c + d * f + q * 0.95, 0.025, "Holz", n=4)
        if k % 2 == 0:                                                                 # zwei Flügel mit Segeltuch
            bm = bmesh.new(); vs = [bm.verts.new(c + d * a1 + q * b1 + Vector((0, 0.04, 0))) for a1, b1 in ((1.1, 0.05), (5.4, 0.05), (5.4, 0.9), (1.4, 0.9))]
            bm.faces.new(vs); bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.02)
            me = bpy.data.meshes.new("s"); bm.to_mesh(me); sg = bpy.data.objects.new("s", me); bpy.context.collection.objects.link(sg); setze(sg, "Segel")
    return (0.8, 0.75, 0.68)

def statue():
    """Sitzende Denker-Figur auf Fels und Marmorsockel nach ansichten/statue.png. Blick = +Y. Alles 'Haupt' (umfärbbar: Marmor, Bronze ...)."""
    runde_kiste(1.05, 1.2, 0.1, y=0.12, rund=0.02, seg=1, glatt=False)
    runde_kiste(0.9, 1.05, 0.5, y=0.12, z=0.1, rund=0.02, seg=1, glatt=False)
    runde_kiste(0.98, 1.13, 0.07, y=0.12, z=0.6, rund=0.02, seg=1, glatt=False)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, -0.12, 0.66 + 0.24)); fels = bpy.context.object
    fels.scale = (0.56, 0.5, 0.48); bpy.ops.object.transform_apply(scale=True)
    bm = bmesh.new(); bm.from_mesh(fels.data); bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=3, use_grid_fill=True); bm.to_mesh(fels.data); bm.free()
    setze(fels, "Haupt"); wackeln(fels, 0.03, 7)
    P = [((0, -0.08, 1.13), 0.15, None),                 # 0 Becken
         ((0, 0.0, 1.33), 0.14, 0), ((0, 0.12, 1.5), (0.18, 0.13), 1), ((0, 0.2, 1.62), 0.06, 2),   # 1 Bauch 2 Brust 3 Hals
         ((-0.21, 0.12, 1.53), 0.08, 2), ((-0.02, 0.4, 1.3), 0.06, 4), ((0.0, 0.33, 1.6), 0.05, 5),   # 4-6 rechter Arm, Hand am Kinn
         ((0.21, 0.12, 1.53), 0.08, 2), ((0.25, 0.32, 1.3), 0.06, 7), ((0.17, 0.5, 1.2), 0.05, 8),    # 7-9 linker Arm, Hand am Knie
         ((-0.11, -0.04, 1.12), 0.1, 0), ((-0.13, 0.42, 1.18), 0.075, 10), ((-0.13, 0.47, 0.74), 0.055, 11), ((-0.13, 0.58, 0.69), 0.04, 12),
         ((0.12, -0.04, 1.12), 0.1, 0), ((0.13, 0.42, 1.2), 0.075, 14), ((0.14, 0.4, 0.74), 0.055, 15), ((0.14, 0.51, 0.69), 0.04, 16)]
    koerper(P, "Haupt", stufen=2)
    kugel(0.1, y=0.27, z=1.72, stufen=3, glatt=True, skala=(0.82, 0.95, 1.1))           # Kopf
    kugel(0.045, y=0.36, z=1.645, stufen=2, glatt=True)                                   # Faust unter dem Kinn
    return (0.55, 0.55, 0.53)


class Skelett:
    """Hilfe zum Aufbau eines Skin-Graphen: k = sk.p((x,y,z), radius, eltern)."""
    def __init__(self): self.P = []
    def p(self, pos, r, e=None): self.P.append((pos, r, e)); return len(self.P) - 1
    def kette(self, e, punkte):
        for pos, r in punkte: e = self.p(pos, r, e)
        return e
    def bauen(self, material="Haupt", stufen=2): return koerper(self.P, material, stufen)

def augen(x, y, z, r, material="Auge"):
    for s in (-1, 1): kugel(r, x=s * x, y=y, z=z, stufen=1, material=material, glatt=True)

def pferd():
    """Pferd (Brauner) nach ansichten/pferd.png. Widerrist ~1,6 m, Kopf = +Y."""
    k = Skelett()
    h = k.p((0, -0.6, 1.42), 0.33); b = k.p((0, 0.0, 1.33), 0.37, h); c = k.p((0, 0.55, 1.36), 0.32, b)
    kopf = k.kette(c, [((0, 0.78, 1.66), 0.2), ((0, 0.95, 1.94), 0.14), ((0, 1.03, 2.04), 0.11)])
    for s in (-1, 1):
        k.kette(c, [((s * 0.17, 0.62, 1.15), 0.13), ((s * 0.17, 0.64, 0.55), 0.065), ((s * 0.17, 0.64, 0.16), 0.05), ((s * 0.17, 0.67, 0.08), 0.055)])
        k.kette(h, [((s * 0.19, -0.6, 1.2), 0.17), ((s * 0.19, -0.82, 0.62), 0.065), ((s * 0.19, -0.72, 0.16), 0.05), ((s * 0.19, -0.69, 0.08), 0.055)])
    k.bauen()
    for s in (-1, 1):
        for y in (0.68, -0.67): zyl(0.075, 0.1, x=s * (0.17 if y > 0 else 0.19), y=y, n=10, material="Huf", glatt=True)
        stab((s * 0.06, 1.02, 2.12), (s * 0.08, 0.98, 2.32), 0.04, n=6, r2=0.008)          # Ohren
    stab((0, 1.03, 2.05), (0, 1.33, 1.82), 0.15, n=12, r2=0.105); kugel(0.11, y=1.35, z=1.8, stufen=2, glatt=True, skala=(0.95, 1.1, 1))
    kugel(0.14, y=1.06, z=2.04, stufen=2, glatt=True, skala=(0.9, 1.05, 1))
    kugel(0.035, y=1.44, z=1.78, stufen=1, material="Dunkel", glatt=True, skala=(1.8, 0.6, 1))
    augen(0.115, 1.14, 2.02, 0.028)
    kugel(0.05, y=1.22, z=2.0, stufen=1, material="Hell", glatt=True, skala=(0.5, 0.3, 1.6))  # Blesse
    # Mähne und Schweif (dunkel)
    m = Skelett(); m.kette(None, [((0, 0.7, 1.82), 0.09), ((0, 0.86, 2.05), 0.08), ((0, 0.98, 2.18), 0.06), ((0, 1.08, 2.15), 0.04)]); m.bauen("Dunkel", 1)
    t = Skelett(); t.kette(None, [((0, -0.9, 1.5), 0.07), ((0, -1.05, 1.22), 0.1), ((0, -1.08, 0.85), 0.09), ((0, -1.02, 0.55), 0.04)]); t.bauen("Dunkel", 1)
    return (0.33, 0.13, 0.05)

def hund():
    """Sitzender Hund (Golden Retriever) nach ansichten/hund.png. Höhe ~0,9 m, Blick = +Y."""
    k = Skelett()
    b = k.p((0, -0.15, 0.24), 0.17); m = k.p((0, -0.02, 0.44), 0.165, b); c = k.p((0, 0.07, 0.6), 0.155, m)
    k.kette(c, [((0, 0.1, 0.75), 0.09)])
    for s in (-1, 1):
        k.kette(c, [((s * 0.09, 0.13, 0.5), 0.065), ((s * 0.09, 0.19, 0.06), 0.04), ((s * 0.09, 0.25, 0.03), 0.042)])
        k.kette(b, [((s * 0.13, -0.08, 0.2), 0.11), ((s * 0.15, 0.07, 0.14), 0.08), ((s * 0.14, -0.08, 0.05), 0.04), ((s * 0.13, 0.06, 0.03), 0.042)])
    k.kette(b, [((0, -0.3, 0.12), 0.055), ((-0.1, -0.36, 0.05), 0.05), ((-0.25, -0.27, 0.035), 0.04), ((-0.33, -0.15, 0.04), 0.02)])   # Schwanz nach links wie in der Vorlage
    k.bauen()
    kugel(0.12, y=0.13, z=0.85, stufen=3, glatt=True, skala=(1, 1.05, 0.95))                     # Kopf
    kugel(0.065, y=0.25, z=0.8, stufen=2, glatt=True, skala=(0.85, 1.45, 0.8))                 # Schnauze
    kugel(0.1, y=0.21, z=0.6, stufen=2, material="Hell", glatt=True, skala=(1.15, 0.6, 1.4))   # helle Brust
    for s in (-1, 1): kugel(0.065, x=s * 0.12, y=0.1, z=0.81, stufen=2, glatt=True, skala=(0.45, 0.75, 1.2))  # Schlappohren
    kugel(0.028, y=0.345, z=0.815, stufen=1, material="Nase", glatt=True)
    augen(0.052, 0.225, 0.88, 0.017)
    return (0.85, 0.6, 0.28)

def katze():
    """Stehende Katze (rot getigert) nach ansichten/katze.png. Schulterhöhe ~0,3 m, Kopf = +Y."""
    k = Skelett()
    h = k.p((0, -0.17, 0.27), 0.075); b = k.p((0, 0.0, 0.26), 0.082, h); c = k.p((0, 0.15, 0.28), 0.075, b)
    k.kette(c, [((0, 0.21, 0.34), 0.05), ((0, 0.245, 0.39), 0.045)])
    for s in (-1, 1):
        k.kette(c, [((s * 0.05, 0.17, 0.22), 0.038), ((s * 0.05, 0.18, 0.025), 0.022), ((s * 0.05, 0.21, 0.018), 0.024)])
        k.kette(h, [((s * 0.055, -0.18, 0.22), 0.052), ((s * 0.055, -0.24, 0.1), 0.028), ((s * 0.05, -0.2, 0.025), 0.022), ((s * 0.05, -0.17, 0.018), 0.024)])
    k.kette(h, [((0, -0.25, 0.27), 0.025), ((0, -0.33, 0.18), 0.022), ((0, -0.37, 0.08), 0.02), ((0.03, -0.44, 0.03), 0.018)])
    k.bauen()
    kugel(0.075, y=0.26, z=0.41, stufen=3, glatt=True, skala=(1.1, 1, 0.95))                    # Kopf
    kugel(0.032, y=0.325, z=0.388, stufen=2, glatt=True, skala=(1.25, 0.9, 0.8))                # Schnauze
    for s in (-1, 1): stab((s * 0.045, 0.255, 0.46), (s * 0.055, 0.245, 0.53), 0.03, n=6, r2=0.004)   # Ohren
    kugel(0.05, y=0.2, z=0.28, stufen=2, material="Hell", glatt=True, skala=(0.9, 0.7, 1.2))          # helle Brust
    kugel(0.011, y=0.352, z=0.398, stufen=1, material="Nase", glatt=True)
    augen(0.034, 0.322, 0.428, 0.012)
    return (0.9, 0.42, 0.1)

def reh():
    """Hirsch mit Geweih nach ansichten/reh.png. Schulterhöhe ~1,1 m, Kopf = +Y."""
    k = Skelett()
    h = k.p((0, -0.45, 1.04), 0.19); b = k.p((0, 0.0, 1.0), 0.22, h); c = k.p((0, 0.38, 1.02), 0.19, b)
    k.kette(c, [((0, 0.5, 1.2), 0.12), ((0, 0.6, 1.48), 0.075)])
    for s in (-1, 1):
        k.kette(c, [((s * 0.1, 0.4, 0.88), 0.07), ((s * 0.1, 0.42, 0.45), 0.032), ((s * 0.1, 0.42, 0.06), 0.022)])
        k.kette(h, [((s * 0.11, -0.45, 0.9), 0.11), ((s * 0.11, -0.6, 0.47), 0.038), ((s * 0.11, -0.52, 0.06), 0.022)])
    k.bauen()
    for s in (-1, 1):
        for y in (0.42, -0.52): zyl(0.03, 0.06, x=s * (0.1 if y > 0 else 0.11), y=y, n=8, material="Huf", glatt=True)
        kugel(0.06, x=s * 0.14, y=0.6, z=1.66, stufen=2, glatt=True, skala=(1.2, 0.35, 0.6))        # Ohren
        # Geweih: Stange mit Enden
        a = Vector((s * 0.05, 0.64, 1.66)); m1 = Vector((s * 0.18, 0.6, 1.86)); m2 = Vector((s * 0.26, 0.55, 2.05)); e = Vector((s * 0.3, 0.6, 2.22))
        for p0, p1 in ((a, m1), (m1, m2), (m2, e)): stab(p0, p1, 0.022, "Horn", n=6, r2=0.017)
        for p0, d in ((a + (m1 - a) * 0.3, (0, 0.14, 0.05)), (m1, (s * -0.03, 0.12, 0.12)), (m2, (s * -0.08, 0.02, 0.14)), (m2, (s * 0.06, -0.06, 0.12))):
            stab(p0, p0 + Vector(d), 0.016, "Horn", n=5, r2=0.004)
    kugel(0.07, y=0.55, z=1.28, stufen=2, material="Hell", glatt=True, skala=(0.9, 0.6, 1.4))          # heller Hals
    kugel(0.1, y=-0.6, z=1.0, stufen=2, material="Hell", glatt=True, skala=(1.1, 0.4, 1.0))            # heller Spiegel
    stab((0, -0.62, 1.12), (0, -0.7, 1.2), 0.04, "Dunkel", n=6, r2=0.015)                              # Wedel
    kugel(0.1, y=0.66, z=1.6, stufen=2, glatt=True, skala=(0.85, 1.1, 0.9))
    stab((0, 0.66, 1.6), (0, 0.86, 1.53), 0.085, n=12, r2=0.05); kugel(0.052, y=0.87, z=1.53, stufen=2, glatt=True)
    kugel(0.024, y=0.915, z=1.535, stufen=1, material="Nase", glatt=True)
    augen(0.075, 0.71, 1.63, 0.019)
    return (0.55, 0.27, 0.11)

def drache():
    """Freundlicher grüner Drache (aufrecht, Flügel) nach ansichten/drache.png. Höhe ~2,2 m, Blick = +Y."""
    k = Skelett()
    b = k.p((0, 0, 0.75), 0.27); m = k.p((0, 0.04, 1.05), 0.29, b); c = k.p((0, 0.05, 1.38), 0.24, m)
    k.kette(c, [((0, 0.08, 1.65), 0.15)])
    for s in (-1, 1):
        k.kette(b, [((s * 0.22, 0.0, 0.62), 0.18), ((s * 0.25, 0.08, 0.34), 0.13), ((s * 0.25, 0.04, 0.08), 0.1), ((s * 0.25, 0.2, 0.06), 0.08)])
        k.kette(c, [((s * 0.3, 0.08, 1.42), 0.08), ((s * 0.38, 0.18, 1.17), 0.065), ((s * 0.27, 0.4, 1.13), 0.055)])
    k.kette(b, [((0, -0.28, 0.6), 0.2), ((0, -0.62, 0.35), 0.14), ((0.1, -0.96, 0.2), 0.09), ((0.3, -1.22, 0.25), 0.05), ((0.45, -1.36, 0.4), 0.025)])
    k.bauen()
    kugel(0.3, y=0.33, z=1.05, stufen=2, material="Bauch", glatt=True, skala=(0.85, 0.45, 1.45))        # Bauchplatte
    kugel(0.25, y=0.12, z=1.88, stufen=3, glatt=True, skala=(1, 0.95, 0.9))                       # Kopf
    kugel(0.15, y=0.37, z=1.8, stufen=2, glatt=True, skala=(0.95, 1.3, 0.72))                    # Schnauze
    augen(0.11, 0.3, 1.96, 0.04)
    for s in (-1, 1):
        stab((s * 0.11, 0.04, 2.05), (s * 0.2, -0.12, 2.3), 0.055, "Horn", n=8, r2=0.006)                  # Hörner
        stab((s * 0.22, 0.06, 1.92), (s * 0.36, 0.0, 2.0), 0.04, n=6, r2=0.006)                       # Ohrzacken
        # Flügel: Knochen + Haut
        w = [(s * 0.15, -0.22, 1.5), (s * 0.75, -0.4, 2.1), (s * 1.05, -0.45, 1.6), (s * 0.88, -0.4, 1.12), (s * 0.58, -0.33, 1.0), (s * 0.3, -0.26, 1.15)]
        stab(w[0], w[1], 0.04, n=6, r2=0.02)
        for q in w[2:5]: stab(w[1], q, 0.018, n=5, r2=0.01)
        platte(w, "Fluegel", 0.0)
    zacken = [((0, -0.12, 2.02), 0.0), ((0, -0.2, 1.72), 0.0), ((0, -0.36, 1.45), 0.0), ((0, -0.42, 1.18), 0.0), ((0, -0.42, 0.92), 0.0),
              ((0, -0.62, 0.35 + 0.2), 0), ((0.05, -0.8, 0.4), 0), ((0.1, -0.96, 0.33), 0), ((0.2, -1.1, 0.33), 0), ((0.3, -1.22, 0.33), 0)]
    for i, (p0, _) in enumerate(zacken):                                                                # Rücken- und Schwanzzacken
        g = 0.07 - 0.004 * i; p0 = Vector(p0)
        stab(p0, p0 + Vector((0, -0.1, 0.12)) * (1.4 - 0.08 * i), g, "Fluegel", n=5, r2=0.004)
    return (0.33, 0.55, 0.25)

MODELLE_DETAIL = {"pferd": pferd, "hund": hund, "katze": katze, "reh": reh, "drache": drache, "auto": auto, "ruderboot": ruderboot, "windmühle": windmuehle, "statue": statue}
for name, f in MODELLE_DETAIL.items():
    if NUR and name not in NUR: continue
    leeren()
    try:
        rgb = f(); fertig_mit_vorschau(name, rgb)
    except Exception as e:
        import traceback; traceback.print_exc(); print(f"MODELL {name}: FEHLER {e}")
