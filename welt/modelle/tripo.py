#!/usr/bin/env python3
# tripo.py – Zuständig: Thread „Objekte“. Bild -> 3D-Modell über die Tripo-API, Ergebnis landet in modelle/eingang/<name>.glb.
# Schlüssel: ~/psvr-kino/welt/tripo_key.txt (legt die Person selbst ab; wird nie ausgegeben).
# Aufruf:  python3 tripo.py pferd hund ...   (Bilder aus modelle/bilder/<name>.png)
#          python3 tripo.py --pruefen         (nur Schlüssel/Guthaben prüfen, kostet nichts)
# Einstellungen: Modell v3.1, Smart Low Poly mit höchstens 5000 Dreiecken, Standard-Textur ohne PBR (brillentauglich).
import json, os, sys, time, urllib.request, urllib.error, uuid

HIER = os.path.expanduser("~/psvr-kino/welt/modelle")
KEYFILE = os.path.expanduser("~/psvr-kino/welt/tripo_key.txt")
V3 = "https://openapi.tripo3d.com/v3"
V2 = "https://api.tripo3d.ai/v2/openapi"

def key():
    try:
        k = open(KEYFILE).read().strip()
    except FileNotFoundError:
        sys.exit("FEHLER: ~/psvr-kino/welt/tripo_key.txt fehlt.")
    if not k: sys.exit("FEHLER: tripo_key.txt ist leer.")
    return k

def anfrage(url, k, daten=None, methode=None, multipart=None):
    h = {"Authorization": "Bearer " + k}
    body = None
    if multipart:
        feld, pfad = multipart
        grenze = uuid.uuid4().hex
        inhalt = open(pfad, "rb").read()
        typ = "image/png" if pfad.endswith(".png") else "image/jpeg"
        body = (f"--{grenze}\r\nContent-Disposition: form-data; name=\"{feld}\"; filename=\"{os.path.basename(pfad)}\"\r\n"
                f"Content-Type: {typ}\r\n\r\n").encode() + inhalt + f"\r\n--{grenze}--\r\n".encode()
        h["Content-Type"] = "multipart/form-data; boundary=" + grenze
    elif daten is not None:
        body = json.dumps(daten).encode(); h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, headers=h, method=methode or ("POST" if body else "GET"))
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"{}")
        except Exception: return e.code, {}

def pruefen(k):
    for name, url in (("v3", V3 + "/account/balance"), ("v3", V3 + "/user/balance"), ("v2", V2 + "/user/balance")):
        st, j = anfrage(url, k)
        print(f"PRUEFEN {name} {url.split('/',3)[-1]}: HTTP {st} {json.dumps(j.get('data', j))[:200]}")

def v3_bauen(k, bild):
    st, j = anfrage(V3 + "/files", k, multipart=("file", bild))
    tok = (j.get("data") or {}).get("file_token")
    if st != 200 or not tok: return None, f"Upload v3 HTTP {st}: {json.dumps(j)[:200]}"
    st, j = anfrage(V3 + "/generation/image-to-model", k, {
        "input": tok, "model": "v3.1-20260211", "texture": True, "pbr": False, "texture_quality": "standard",
        "smart_low_poly": True, "face_limit": 5000})
    tid = (j.get("data") or {}).get("task_id")
    if st != 200 or not tid: return None, f"Auftrag v3 HTTP {st}: {json.dumps(j)[:300]}"
    print(f"  Auftrag {tid} läuft …", flush=True)
    pfade = [V3 + "/tasks/" + tid, V3 + "/task/" + tid]
    for _ in range(150):
        time.sleep(5)
        for p in pfade:
            st, j = anfrage(p, k)
            if st == 404: continue
            d = j.get("data") or {}
            s = d.get("status")
            if s in ("success", "completed"):
                o = d.get("output") or {}
                url = o.get("model_url") or o.get("pbr_model_url") or o.get("model") or o.get("pbr_model")
                print(f"  Credits verbraucht: {d.get('credits_consumed', '?')}")
                return url, None
            if s in ("failed", "cancelled", "banned", "expired", "error"): return None, f"Auftrag {s}: {json.dumps(d)[:300]}"
            pfade = [p]; break
    return None, "Zeitüberschreitung (12 min)"

def v2_bauen(k, bild):
    st, j = anfrage(V2 + "/upload", k, multipart=("file", bild))
    tok = (j.get("data") or {}).get("image_token")
    if st != 200 or not tok: return None, f"Upload v2 HTTP {st}: {json.dumps(j)[:200]}"
    st, j = anfrage(V2 + "/task", k, {"type": "image_to_model", "file": {"type": "png", "file_token": tok},
                                     "texture": True, "pbr": False, "face_limit": 5000})
    tid = (j.get("data") or {}).get("task_id")
    if st != 200 or not tid: return None, f"Auftrag v2 HTTP {st}: {json.dumps(j)[:300]}"
    print(f"  Auftrag {tid} läuft (v2) …", flush=True)
    for _ in range(150):
        time.sleep(5)
        st, j = anfrage(V2 + "/task/" + tid, k); d = j.get("data") or {}
        if d.get("status") == "success":
            o = d.get("output") or {}
            return o.get("model") or o.get("pbr_model") or o.get("base_model"), None
        if d.get("status") in ("failed", "cancelled", "banned", "expired"): return None, f"Auftrag {d.get('status')}"
    return None, "Zeitüberschreitung (12 min)"

def main():
    k = key()
    args = sys.argv[1:]
    if not args or args[0] == "--pruefen": pruefen(k); return
    os.makedirs(os.path.join(HIER, "eingang"), exist_ok=True)
    for name in args:
        bild = os.path.join(HIER, "bilder", name + ".png")
        if not os.path.exists(bild): print(f"TRIPO {name}: FEHLER Bild fehlt"); continue
        print(f"TRIPO {name}: starte", flush=True)
        url, fehler = v3_bauen(k, bild)
        if url is None and fehler and ("HTTP 401" in fehler or "HTTP 403" in fehler or "HTTP 404" in fehler):
            print(f"  v3 ging nicht ({fehler[:80]}), versuche v2"); url, fehler = v2_bauen(k, bild)
        if not url: print(f"TRIPO {name}: FEHLER {fehler}"); continue
        ziel = os.path.join(HIER, "eingang", name + ".glb")
        urllib.request.urlretrieve(url, ziel)
        print(f"TRIPO {name}: ok -> {ziel} ({os.path.getsize(ziel)//1024} KB)")

main()
