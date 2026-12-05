# importieren.py – Zuständig: Thread „Objekte“. Macht fremde 3D-Modelle (z. B. von Tripo) brillentauglich.
# Aufruf (Mac): /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python importieren.py -- [max_dreiecke]
# Nimmt jede .glb/.gltf/.obj/.fbx aus modelle/eingang/, verkleinert auf höchstens max_dreiecke (Standard 4000),
# setzt Ursprung auf Mitte unten, Höhe 1 m, Texturen max. 1024 px, und schreibt modelle/usdz/<name>.usdz.
# Der Dateiname (klein, ohne Endung) wird zum Formnamen für Claude. Fertige Eingänge wandern nach eingang/erledigt/.
import bpy, sys, os, shutil, re
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MAX = int(argv[0]) if argv else 4000
HIER = os.path.expanduser("~/psvr-kino/welt/modelle")
EIN, AUS, ERL = os.path.join(HIER, "eingang"), os.path.join(HIER, "usdz"), os.path.join(HIER, "eingang", "erledigt")
for d in (EIN, AUS, ERL): os.makedirs(d, exist_ok=True)
EINGEBAUT = {"würfel", "kugel", "zylinder", "kegel", "pyramide", "ring", "turm", "baum", "laubbaum", "haus", "text", "mauer", "weg",
             "wasser", "lampe", "wolke", "berg", "stein", "blume", "zaun", "säule", "bank", "brunnen"}

def formname(datei):
    n = os.path.splitext(os.path.basename(datei))[0].lower().replace(" ", "_")
    n = re.sub(r"[^a-z0-9äöüß_-]", "", n)[:30]
    return n

for datei in sorted(os.listdir(EIN)):
    pfad = os.path.join(EIN, datei); ext = os.path.splitext(datei)[1].lower()
    if not os.path.isfile(pfad) or ext not in (".glb", ".gltf", ".obj", ".fbx"): continue
    name = formname(datei)
    if not name or name in EINGEBAUT:
        print(f"IMPORT {datei}: FEHLER Name '{name}' leer oder schon eingebaut, bitte Datei umbenennen"); continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    try:
        if ext in (".glb", ".gltf"): bpy.ops.import_scene.gltf(filepath=pfad)
        elif ext == ".obj": bpy.ops.wm.obj_import(filepath=pfad)
        else: bpy.ops.import_scene.fbx(filepath=pfad)
        meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
        if not meshes: print(f"IMPORT {datei}: FEHLER keine Mesh-Daten"); continue
        for o in bpy.context.scene.objects: o.select_set(o.type == 'MESH')
        bpy.context.view_layer.objects.active = meshes[0]
        # Eltern lösen, Transformationen übernehmen, zu einem Objekt verbinden
        bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        if len(meshes) > 1: bpy.ops.object.join()
        o = bpy.context.object
        vorher = sum(len(p.vertices) - 2 for p in o.data.polygons)
        if vorher > MAX:
            m = o.modifiers.new("Verkleinern", 'DECIMATE'); m.ratio = MAX / vorher
            bpy.ops.object.modifier_apply(modifier=m.name)
        nachher = sum(len(p.vertices) - 2 for p in o.data.polygons)
        vs = o.data.vertices
        mn = [min(v.co[i] for v in vs) for i in range(3)]; mx = [max(v.co[i] for v in vs) for i in range(3)]
        h = max(1e-6, mx[2] - mn[2]); k = 1.0 / h
        for v in vs:
            v.co.x = (v.co.x - (mn[0] + mx[0]) / 2) * k; v.co.y = (v.co.y - (mn[1] + mx[1]) / 2) * k; v.co.z = (v.co.z - mn[2]) * k
        for o2 in [x for x in bpy.context.scene.objects if x.type != 'MESH']: bpy.data.objects.remove(o2)
        ziel = os.path.join(AUS, name + ".usdz")
        bpy.ops.wm.usd_export(filepath=ziel, selected_objects_only=False, export_materials=True, generate_preview_surface=True,
                              convert_orientation=True, export_global_up_selection='Y', export_global_forward_selection='NEGATIVE_Z',
                              triangulate_meshes=True, export_uvmaps=True, export_animation=False,
                              usdz_downscale_size='1024')
        shutil.move(pfad, os.path.join(ERL, datei))
        print(f"IMPORT {datei}: ok -> Form '{name}', {vorher} -> {nachher} Dreiecke, {ziel}")
    except Exception as e:
        import traceback; traceback.print_exc(); print(f"IMPORT {datei}: FEHLER {e}")
