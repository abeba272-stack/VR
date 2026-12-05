// Objekte.swift – Zuständig: Thread „Objekte“ (siehe plan/README.md)
// Weltzustand, Objektarten, Farben, Himmel/Licht, Werkzeuge (Befehlsformat von Claude), Rückgängig, Speichern/Laden.
// Aktuelle Welt: ~/psvr-kino/welt/welt.json. Benannte Welten: ~/psvr-kino/welt/welten/<name>.json
import AppKit
import SceneKit
import Carbon.HIToolbox

// MARK: - Daten
// Neue Felder sind optional, damit alte welt.json-Dateien weiter geladen werden.
struct Obj: Codable {
    var id: Int
    var shape: String
    var color: String
    var x: Double, y: Double, z: Double
    var size: Double
    var name: String?
    var rot: Double?        // Drehung um die Hochachse in Grad
    var breite: Double?     // entlang x (vor der Drehung)
    var hoehe: Double?
    var tiefe: Double?      // entlang z (vor der Drehung)
}
struct WorldState: Codable {
    var objects: [Obj] = []
    var sky = "auto"        // "auto" = Himmel passend zur Tageszeit, sonst eine Farbe
    var ground = "grün"
    var nextId = 1
    var tageszeit: String?  // tag, morgen, abend, nacht (nil = tag)
    var gitter: Bool?       // nil = an
}

let maxObjekte = 400
let maxLampenMitLicht = 6   // SceneKit nutzt höchstens 8 Lichter pro Objekt (Sonne + Umgebung + 6 Lampen)

// MARK: - Farben
let colorNames: [String: NSColor] = [
    "rot": .systemRed, "grün": .systemGreen, "blau": .systemBlue, "gelb": .systemYellow, "orange": .systemOrange,
    "lila": .systemPurple, "violett": .systemPurple, "pink": .systemPink, "rosa": NSColor(red: 1, green: 0.75, blue: 0.8, alpha: 1),
    "weiß": .white, "schwarz": NSColor(white: 0.05, alpha: 1), "grau": .gray, "braun": .brown,
    "hellgrau": NSColor(white: 0.8, alpha: 1), "dunkelgrau": NSColor(white: 0.25, alpha: 1),
    "hellblau": NSColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1), "dunkelblau": NSColor(red: 0.05, green: 0.08, blue: 0.25, alpha: 1),
    "himmelblau": NSColor(red: 0.45, green: 0.7, blue: 1, alpha: 1), "türkis": .systemTeal,
    "gold": NSColor(red: 0.85, green: 0.7, blue: 0.2, alpha: 1), "silber": .lightGray,
    "kupfer": NSColor(red: 0.72, green: 0.45, blue: 0.2, alpha: 1),
    "hellgrün": NSColor(red: 0.55, green: 0.85, blue: 0.4, alpha: 1), "dunkelgrün": NSColor(red: 0.1, green: 0.35, blue: 0.1, alpha: 1),
    "oliv": NSColor(red: 0.45, green: 0.45, blue: 0.15, alpha: 1), "dunkelrot": NSColor(red: 0.5, green: 0.05, blue: 0.05, alpha: 1),
    "sand": NSColor(red: 0.85, green: 0.78, blue: 0.55, alpha: 1), "beige": NSColor(red: 0.9, green: 0.85, blue: 0.7, alpha: 1),
    "creme": NSColor(red: 1, green: 0.97, blue: 0.85, alpha: 1), "holz": NSColor(red: 0.55, green: 0.38, blue: 0.2, alpha: 1),
    "stein": NSColor(red: 0.55, green: 0.53, blue: 0.5, alpha: 1), "wasser": NSColor(red: 0.15, green: 0.45, blue: 0.75, alpha: 1),
    "schnee": NSColor(white: 0.97, alpha: 1), "erde": NSColor(red: 0.4, green: 0.28, blue: 0.15, alpha: 1),
]
/// Farbe aus deutschem Namen oder Hex (#rrggbb). nil = unbekannt.
func colorOrNil(_ s: String) -> NSColor? {
    let k = s.lowercased().trimmingCharacters(in: .whitespaces)
    if let c = colorNames[k] { return c }
    let k2 = k.replacingOccurrences(of: "ue", with: "ü").replacingOccurrences(of: "ss", with: "ß")
    if let c = colorNames[k2] { return c }
    var hex = k; if hex.hasPrefix("#") { hex.removeFirst() }
    if hex.count == 6, let v = UInt32(hex, radix: 16) {
        return NSColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    return nil
}
func parseColor(_ s: String) -> NSColor { colorOrNil(s) ?? .systemGray }

func rgb(_ c: NSColor) -> (Double, Double, Double) {
    let d = c.usingColorSpace(.deviceRGB) ?? c
    return (Double(d.redComponent), Double(d.greenComponent), Double(d.blueComponent))
}
func mix(_ a: NSColor, _ b: NSColor, _ t: Double) -> NSColor {
    let (r1, g1, b1) = rgb(a), (r2, g2, b2) = rgb(b), u = max(0, min(1, t))
    return NSColor(red: r1 + (r2 - r1) * u, green: g1 + (g2 - g1) * u, blue: b1 + (b2 - b1) * u, alpha: 1)
}

// MARK: - Formen
let eingebauteFormen = ["würfel", "kugel", "zylinder", "kegel", "pyramide", "ring", "turm", "baum", "laubbaum", "haus", "text",
              "mauer", "weg", "wasser", "lampe", "wolke", "berg", "stein", "blume", "zaun", "säule", "bank", "brunnen",
              "auto", "ruderboot", "windmühle", "statue", "pferd", "hund", "katze", "reh", "drache"]
/// Zusätzliche Formen aus importierten Modellen (modelle/usdz/<name>.usdz, z. B. von Tripo über modelle/importieren.py). Beim App-Start gelesen.
let zusatzFormen: [String] = {
    let dir = baseDir.appendingPathComponent("modelle/usdz")
    let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    return files.filter { $0.hasSuffix(".usdz") }.map { String($0.dropLast(5)).precomposedStringWithCanonicalMapping }
        .filter { !eingebauteFormen.contains($0) }.sorted()
}()
let formen = eingebauteFormen + zusatzFormen
let formSynonyme: [String: String] = [
    "wuerfel": "würfel", "box": "würfel", "quader": "würfel", "block": "würfel", "kiste": "würfel",
    "ball": "kugel", "tanne": "baum", "nadelbaum": "baum", "eiche": "laubbaum", "busch": "laubbaum",
    "gebäude": "haus", "gebaeude": "haus", "hütte": "haus", "huette": "haus", "schild": "text", "schrift": "text",
    "wand": "mauer", "pfad": "weg", "straße": "weg", "strasse": "weg", "see": "wasser", "teich": "wasser",
    "laterne": "lampe", "licht": "lampe", "fels": "stein", "felsen": "stein", "hügel": "berg", "huegel": "berg",
    "saeule": "säule", "pfeiler": "säule", "torus": "ring", "parkbank": "bank", "sitzbank": "bank", "springbrunnen": "brunnen",
    "wagen": "auto", "pkw": "auto", "fahrzeug": "auto", "kleinwagen": "auto", "boot": "ruderboot", "kahn": "ruderboot",
    "windmuehle": "windmühle", "mühle": "windmühle", "muehle": "windmühle", "skulptur": "statue", "denker": "statue", "figur": "statue",
    "hirsch": "reh", "pony": "pferd", "welpe": "hund", "kater": "katze", "drachen": "drache",
]
func normForm(_ s: String) -> String? {
    let k = s.lowercased().trimmingCharacters(in: .whitespaces)
    if formen.contains(k) { return k }
    return formSynonyme[k]
}

// MARK: - Welt
final class World {
    let scene = SCNScene()
    let camera = SCNNode()
    let objectsRoot = SCNNode()
    let groundNode: SCNNode
    let grid = SCNNode()
    let sun = SCNNode()
    let ambient = SCNNode()
    var state = WorldState()
    private var nodes: [Int: SCNNode] = [:]
    private var verlauf: [WorldState] = []          // für Rückgängig
    let weltenDir = baseDir.appendingPathComponent("welten")

    init() {
        camera.camera = SCNCamera()
        camera.camera!.fieldOfView = 60
        camera.camera!.zNear = 0.05
        camera.camera!.zFar = 600                   // Standard wäre 100 m, dann verschwinden Berge und Wolken
        camera.position = SCNVector3(0, 1.6, 0)
        scene.rootNode.addChildNode(camera)
        let plane = SCNPlane(width: 400, height: 400)
        groundNode = SCNNode(geometry: plane)
        groundNode.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(groundNode)
        // Gitterlinien alle 5 m, damit man Entfernungen und Bewegung sieht
        for i in stride(from: -100, through: 100, by: 5) {
            for horizontal in [true, false] {
                let line = SCNBox(width: horizontal ? 200 : 0.03, height: 0.005, length: horizontal ? 0.03 : 200, chamferRadius: 0)
                let lm = SCNMaterial(); lm.diffuse.contents = NSColor(white: 1, alpha: 0.18); lm.lightingModel = .constant; line.materials = [lm]
                let ln = SCNNode(geometry: line)
                ln.position = horizontal ? SCNVector3(0, 0.01, CGFloat(i)) : SCNVector3(CGFloat(i), 0.01, 0)
                grid.addChildNode(ln)
            }
        }
        scene.rootNode.addChildNode(grid)
        let l = SCNLight(); l.type = .directional; l.castsShadow = true
        l.shadowMapSize = CGSize(width: 2048, height: 2048); l.shadowSampleCount = 8; l.shadowRadius = 2
        l.shadowColor = NSColor(white: 0, alpha: 0.45); l.orthographicScale = 60; l.automaticallyAdjustsShadowProjection = true
        l.zFar = 400
        sun.light = l
        scene.rootNode.addChildNode(sun)
        ambient.light = SCNLight(); ambient.light!.type = .ambient
        scene.rootNode.addChildNode(ambient)
        scene.rootNode.addChildNode(objectsRoot)
        if let d = try? Data(contentsOf: worldFile) {
            do { state = try JSONDecoder().decode(WorldState.self, from: d) }
            catch { logLine("[Objekte] welt.json nicht lesbar, starte leer: \(error)") }
        }
        if state.sky == "hellblau" { state.sky = "auto" }   // alter Standardwert
        rebuild()
        logLine("[Objekte] Welt geladen: \(state.objects.count) Objekte")
    }

    // MARK: Speichern / Laden
    func save() {
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(state) { try? d.write(to: worldFile, options: .atomic) }
    }

    func dateiName(_ raw: String) -> String? {
        let erlaubt = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sauber = raw.lowercased().trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
        let n = String(String(sauber.unicodeScalars.filter { erlaubt.contains($0) }.map(Character.init)).prefix(40))
        return n.isEmpty ? nil : n
    }

    func weltSpeichern(_ name: String) -> String {
        guard let n = dateiName(name) else { return "Fehler: ungültiger Name. Erlaubt sind Buchstaben, Ziffern, - und _." }
        try? FileManager.default.createDirectory(at: weltenDir, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try enc.encode(state).write(to: weltenDir.appendingPathComponent("\(n).json"), options: .atomic) }
        catch { return "Fehler beim Speichern: \(error.localizedDescription)" }
        logLine("[Objekte] Welt gespeichert als \(n)")
        return "Welt als \"\(n)\" gespeichert (\(state.objects.count) Objekte)."
    }

    func weltLaden(_ name: String) -> String {
        guard let n = dateiName(name) else { return "Fehler: ungültiger Name." }
        let url = weltenDir.appendingPathComponent("\(n).json")
        guard let d = try? Data(contentsOf: url) else { return "Fehler: Welt \"\(n)\" gibt es nicht. Vorhanden: \(weltenListe())" }
        guard let s = try? JSONDecoder().decode(WorldState.self, from: d) else { return "Fehler: Datei \(n).json ist beschädigt." }
        merken(); state = s; rebuild(); save()
        logLine("[Objekte] Welt geladen: \(n)")
        return "Welt \"\(n)\" geladen (\(s.objects.count) Objekte)."
    }

    func weltenListe() -> String {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: weltenDir.path)) ?? []
        let names = files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
        return names.isEmpty ? "keine" : names.joined(separator: ", ")
    }

    func neueWelt() -> String {
        if !state.objects.isEmpty { _ = weltSpeichern("automatisch-vor-neu") }
        merken()
        state = WorldState(); rebuild(); save()
        return "Neue leere Welt. Die alte liegt unter \"automatisch-vor-neu\"."
    }

    // MARK: Rückgängig
    func merken() {
        verlauf.append(state)
        if verlauf.count > 50 { verlauf.removeFirst() }
    }
    func rueckgaengig(_ schritte: Int = 1) -> String {
        guard !verlauf.isEmpty else { return "Nichts zum Rückgängigmachen." }
        var n = 0
        while n < max(1, schritte), let s = verlauf.popLast() { state = s; n += 1 }
        rebuild(); save()
        logLine("[Objekte] \(n) Schritt(e) rückgängig")
        return "\(n) Schritt\(n == 1 ? "" : "e") rückgängig gemacht."
    }

    /// Ctrl+Option + Z (rückgängig), K (schnell speichern), L (schnell laden), N (neue Welt). Wird von main.swift aufgerufen.
    func tastenRegistrieren(melden: @escaping (String) -> Void) {
        addHotkey(kVK_ANSI_Z, "rückgängig") { [weak self] in if let s = self?.rueckgaengig() { melden(s) } }
        addHotkey(kVK_ANSI_K, "Welt speichern") { [weak self] in if let s = self?.weltSpeichern("schnell") { melden(s) } }
        addHotkey(kVK_ANSI_L, "Welt laden") { [weak self] in if let s = self?.weltLaden("schnell") { melden(s) } }
        addHotkey(kVK_ANSI_N, "neue Welt") { [weak self] in if let s = self?.neueWelt() { melden(s) } }
    }

    // MARK: Himmel, Licht, Boden
    func umgebungAnwenden() {
        let zeit = state.tageszeit ?? "tag"
        var oben: NSColor, horizont: NSColor
        let sonnenFarbe: NSColor, sonne: CGFloat, hoehe: CGFloat, umgebung: CGFloat
        var umgebungFarbe = NSColor.white
        switch zeit {
        case "morgen":
            oben = NSColor(red: 0.35, green: 0.5, blue: 0.8, alpha: 1); horizont = NSColor(red: 1, green: 0.78, blue: 0.6, alpha: 1)
            sonnenFarbe = NSColor(red: 1, green: 0.85, blue: 0.7, alpha: 1); sonne = 850; hoehe = -0.35; umgebung = 330
        case "abend":
            oben = NSColor(red: 0.18, green: 0.2, blue: 0.48, alpha: 1); horizont = NSColor(red: 1, green: 0.5, blue: 0.28, alpha: 1)
            sonnenFarbe = NSColor(red: 1, green: 0.6, blue: 0.4, alpha: 1); sonne = 700; hoehe = -0.2; umgebung = 260
            umgebungFarbe = NSColor(red: 1, green: 0.85, blue: 0.8, alpha: 1)
        case "nacht":
            oben = NSColor(red: 0.01, green: 0.02, blue: 0.07, alpha: 1); horizont = NSColor(red: 0.07, green: 0.09, blue: 0.18, alpha: 1)
            sonnenFarbe = NSColor(red: 0.6, green: 0.7, blue: 1, alpha: 1); sonne = 160; hoehe = -0.9; umgebung = 140
            umgebungFarbe = NSColor(red: 0.6, green: 0.7, blue: 1, alpha: 1)
        default:
            oben = NSColor(red: 0.22, green: 0.47, blue: 0.88, alpha: 1); horizont = NSColor(red: 0.78, green: 0.87, blue: 0.97, alpha: 1)
            sonnenFarbe = .white; sonne = 1000; hoehe = -1.0; umgebung = 420
        }
        if state.sky != "auto", let c = colorOrNil(state.sky) { oben = c; horizont = mix(c, .white, 0.45) }
        let boden = parseColor(state.ground)
        scene.background.contents = himmelBilder(oben: oben, horizont: horizont, unten: mix(boden, horizont, 0.3), sterne: zeit == "nacht")
        sun.light!.color = sonnenFarbe; sun.light!.intensity = sonne
        sun.eulerAngles = SCNVector3(hoehe, 0.6, 0)
        ambient.light!.color = umgebungFarbe; ambient.light!.intensity = umgebung
        let m = SCNMaterial(); m.diffuse.contents = bodenTextur(boden); m.lightingModel = .lambert
        m.diffuse.contentsTransform = SCNMatrix4MakeScale(100, 100, 1)
        m.diffuse.wrapS = .repeat; m.diffuse.wrapT = .repeat
        groundNode.geometry?.materials = [m]
        grid.isHidden = state.gitter == false
    }

    /// Sechs Bilder für eine Himmels-Würfelkarte (+X, -X, +Y, -Y, +Z, -Z). Dreht sich korrekt mit dem Kopf.
    func himmelBilder(oben: NSColor, horizont: NSColor, unten: NSColor, sterne: Bool) -> [NSImage] {
        let n = 256
        let (or, og, ob) = rgb(oben), (hr, hg, hb) = rgb(horizont), (ur, ug, ub) = rgb(unten)
        var zufall = SystemRandomNumberGenerator()
        func richtung(_ f: Int, _ sc: Double, _ tc: Double) -> (Double, Double, Double) {
            switch f {
            case 0: return (1, -tc, -sc)
            case 1: return (-1, -tc, sc)
            case 2: return (sc, 1, tc)
            case 3: return (sc, -1, -tc)
            case 4: return (sc, -tc, 1)
            default: return (-sc, -tc, -1)
            }
        }
        return (0..<6).map { f in
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32)!
            let p = rep.bitmapData!
            for row in 0..<n {
                for col in 0..<n {
                    let sc = (Double(col) + 0.5) / Double(n) * 2 - 1, tc = (Double(row) + 0.5) / Double(n) * 2 - 1
                    let (x, y, z) = richtung(f, sc, tc)
                    let e = y / (x * x + y * y + z * z).squareRoot()      // sin(Höhe über dem Horizont)
                    var r: Double, g: Double, b: Double
                    if e >= 0 { let t = pow(e, 0.55); r = hr + (or - hr) * t; g = hg + (og - hg) * t; b = hb + (ob - hb) * t }
                    else { let t = min(1, -e * 6); r = hr + (ur - hr) * t; g = hg + (ug - hg) * t; b = hb + (ub - hb) * t }
                    if sterne && e > 0.05 && Int.random(in: 0..<900, using: &zufall) == 0 {
                        let s = Double.random(in: 0.6...1, using: &zufall); r = s; g = s; b = s
                    }
                    let i = (row * n + col) * 4
                    p[i] = UInt8(max(0, min(255, r * 255))); p[i + 1] = UInt8(max(0, min(255, g * 255)))
                    p[i + 2] = UInt8(max(0, min(255, b * 255))); p[i + 3] = 255
                }
            }
            let img = NSImage(size: NSSize(width: n, height: n)); img.addRepresentation(rep)
            return img
        }
    }

    /// Leicht gesprenkelter Boden, damit man Entfernung und Bewegung besser spürt.
    func bodenTextur(_ c: NSColor) -> NSImage {
        let n = 64
        let (r0, g0, b0) = rgb(c)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32)!
        let p = rep.bitmapData!
        var zufall = SystemRandomNumberGenerator()
        for i in 0..<(n * n) {
            let f = Double.random(in: 0.82...1.08, using: &zufall)
            p[i * 4] = UInt8(max(0, min(255, r0 * f * 255))); p[i * 4 + 1] = UInt8(max(0, min(255, g0 * f * 255)))
            p[i * 4 + 2] = UInt8(max(0, min(255, b0 * f * 255))); p[i * 4 + 3] = 255
        }
        let img = NSImage(size: NSSize(width: n, height: n)); img.addRepresentation(rep)
        return img
    }

    // MARK: Knoten
    /// Alles neu aufbauen (nur nach Laden / Rückgängig / neue Welt / Lampen-Änderungen).
    func rebuild() {
        umgebungAnwenden()
        objectsRoot.childNodes.forEach { $0.removeFromParentNode() }
        nodes = [:]
        for o in state.objects { knotenSetzen(o, einblenden: false) }
    }

    func lampeHatLicht(_ id: Int) -> Bool {
        state.objects.filter { $0.shape == "lampe" }.prefix(maxLampenMitLicht).contains { $0.id == id }
    }

    func knotenSetzen(_ o: Obj, einblenden: Bool) {
        nodes[o.id]?.removeFromParentNode()
        let n = node(for: o)
        if einblenden { n.opacity = 0; n.runAction(.fadeIn(duration: 0.4)) }
        objectsRoot.addChildNode(n); nodes[o.id] = n
    }

    // MARK: Blender-Modelle (modelle/usdz/<form>.usdz, gebaut von modelle/modelle_bauen.py)
    let modelleDir = baseDir.appendingPathComponent("modelle/usdz")
    /// Formen, deren groesse die Breite meint (sonst die Höhe).
    static let groesseIstBreite: Set<String> = ["berg", "stein", "wolke", "bank", "brunnen", "haus"]
    /// Formen, deren groesse die Länge (Tiefe, z) meint.
    static let groesseIstLaenge: Set<String> = ["auto", "ruderboot"]
    private var vorlagen: [String: SCNNode?] = [:]
    private var eingefaerbt: [String: SCNNode] = [:]

    /// Lädt ein Modell einmal: Mesh-Knoten mit seiner Lage aus der Datei, Materialien auf Blinn (günstiger in Stereo, passt zum restlichen Licht).
    /// Hinweis: flattenedClone() liefert bei USDZ hier eine leere Geometrie, darum wird der Mesh-Knoten direkt genommen.
    func vorlage(_ form: String) -> SCNNode? {
        if let v = vorlagen[form] { return v }
        let url = modelleDir.appendingPathComponent("\(form).usdz")
        var tmpl: SCNNode? = nil
        if FileManager.default.fileExists(atPath: url.path), let sc = try? SCNScene(url: url) {
            let t = SCNNode()
            sc.rootNode.enumerateHierarchy { n, _ in
                guard let g = n.geometry, !g.elements.isEmpty else { return }
                let c = SCNNode(geometry: g); c.transform = n.worldTransform
                for m in g.materials {
                    m.lightingModel = .blinn
                    switch m.name ?? "" {
                    case "Glas": m.specular.contents = NSColor(white: 0.8, alpha: 1); m.emission.contents = NSColor(red: 0.05, green: 0.08, blue: 0.15, alpha: 1)
                    case "Wasser": m.transparency = 0.8; m.specular.contents = NSColor.white; m.shininess = 0.9
                    case "Metall": m.specular.contents = NSColor(white: 0.6, alpha: 1)
                    case "Chrom": m.specular.contents = NSColor(white: 1, alpha: 1); m.shininess = 0.8
                    case "Scheinwerfer": m.emission.contents = NSColor(red: 1, green: 0.95, blue: 0.8, alpha: 1)
                    case "Ruecklicht": m.emission.contents = NSColor(red: 0.35, green: 0.02, blue: 0.02, alpha: 1)
                    case "Auge", "Nase": m.specular.contents = NSColor(white: 0.7, alpha: 1); m.shininess = 0.7
                    default: m.specular.contents = NSColor(white: 0.08, alpha: 1)
                    }
                }
                t.addChildNode(c)
            }
            if !t.childNodes.isEmpty { tmpl = t }
            logLine("[Objekte] Modell \(form): \(tmpl == nil ? "ohne Geometrie, nehme einfache Form" : "geladen (\(t.childNodes.count) Teil(e))")")
        }
        vorlagen[form] = tmpl
        return tmpl
    }

    /// Vorlage in Wunschfarbe (Material "Haupt"; bei der Lampe auch "Leuchte"). Je Form+Farbe einmal, Geometriedaten geteilt.
    func modellVorlage(_ form: String, _ farbe: String) -> SCNNode? {
        let key = form + "|" + farbe
        if let g = eingefaerbt[key] { return g }
        guard let v = vorlage(form) else { return nil }
        let col = parseColor(farbe)
        let t = v.clone()
        for c in t.childNodes {
            guard let g0 = c.geometry else { continue }
            let g = g0.copy() as! SCNGeometry
            g.materials = g0.materials.map { m in
                let k = m.copy() as! SCNMaterial
                if m.name == "Haupt" { k.diffuse.contents = col }
                // Textur aus der Vorlage (Fell, Lack, Holz): bleibt bei "natur", sonst einfarbig in Wunschfarbe
                if m.name == "Textur" && !["natur", "natürlich", "original", ""].contains(farbe.lowercased()) { k.diffuse.contents = col }
                if m.name == "Leuchte" { k.diffuse.contents = col; k.emission.contents = col }
                return k
            }
            c.geometry = g
        }
        eingefaerbt[key] = t
        return t
    }

    func modellKnoten(_ o: Obj) -> SCNNode? {
        guard let t = modellVorlage(o.shape, o.color) else { return nil }
        let (mn, mx) = t.boundingBox
        let w = max(0.001, Double(mx.x - mn.x)), h = max(0.001, Double(mx.y - mn.y)), d = max(0.001, Double(mx.z - mn.z))
        let maxS = o.shape == "berg" ? 200.0 : 50.0
        let s = max(0.05, min(o.size, maxS))
        let k = World.groesseIstBreite.contains(o.shape) ? s / w : World.groesseIstLaenge.contains(o.shape) ? s / d : s / h
        func lim(_ v: Double) -> Double { max(0.02, min(v, 200)) }
        let sx = o.breite.map { lim($0) / w } ?? k, sy = o.hoehe.map { lim($0) / h } ?? k, sz = o.tiefe.map { lim($0) / d } ?? k
        let m = t.clone(); m.scale = SCNVector3(CGFloat(sx), CGFloat(sy), CGFloat(sz))
        let n = SCNNode(); n.addChildNode(m)
        if o.shape == "lampe" && lampeHatLicht(o.id) {
            let ln = SCNNode(); let li = SCNLight(); li.type = .omni; li.color = parseColor(o.color)
            li.intensity = 1200; li.attenuationStartDistance = 0; li.attenuationEndDistance = max(8, h * sy * 4)
            ln.light = li; ln.position = SCNVector3(0, CGFloat(h * sy * 0.82), 0); n.addChildNode(ln)
        }
        n.position = SCNVector3(CGFloat(o.x), CGFloat(o.y), CGFloat(o.z))
        n.eulerAngles.y = CGFloat((o.rot ?? 0) * .pi / 180)
        n.name = "obj\(o.id)"
        return n
    }

    func node(for o: Obj) -> SCNNode {
        if let n = modellKnoten(o) { return n }   // Blender-Modell vorhanden -> nehmen, sonst einfache Form unten
        let maxS = o.shape == "berg" ? 200.0 : 50.0
        let s = CGFloat(max(0.05, min(o.size, maxS)))
        func dim(_ v: Double?, _ def: CGFloat) -> CGFloat { v.map { CGFloat(max(0.02, min($0, 200))) } ?? def }
        let col = parseColor(o.color)
        let mat = SCNMaterial(); mat.diffuse.contents = col
        func m(_ c: NSColor) -> SCNMaterial { let x = SCNMaterial(); x.diffuse.contents = c; return x }
        func geo(_ g: SCNGeometry, _ mt: SCNMaterial? = nil) -> SCNNode { g.materials = [mt ?? mat]; return SCNNode(geometry: g) }
        let n = SCNNode()
        func add(_ c: SCNNode, _ y: CGFloat, x: CGFloat = 0, z: CGFloat = 0) { c.position = SCNVector3(x, y, z); n.addChildNode(c) }
        let holz = colorNames["holz"]!
        switch o.shape {
        case "kugel": add(geo(SCNSphere(radius: s / 2)), s / 2)
        case "zylinder": let h = dim(o.hoehe, s); add(geo(SCNCylinder(radius: dim(o.breite, s) / 2, height: h)), h / 2)
        case "kegel": let h = dim(o.hoehe, s); add(geo(SCNCone(topRadius: 0, bottomRadius: dim(o.breite, s) / 2, height: h)), h / 2)
        case "pyramide": add(geo(SCNPyramid(width: dim(o.breite, s), height: dim(o.hoehe, s), length: dim(o.tiefe, s))), 0)
        case "ring": add(geo(SCNTorus(ringRadius: s / 2, pipeRadius: s / 10)), s / 10)
        case "turm":
            add(geo(SCNCylinder(radius: s * 0.15, height: s)), s / 2)
            add(geo(SCNCone(topRadius: 0, bottomRadius: s * 0.22, height: s * 0.3), m(.systemRed)), s * 1.15)
        case "baum":
            add(geo(SCNCylinder(radius: s * 0.06, height: s * 0.4), m(holz)), s * 0.2)
            add(geo(SCNCone(topRadius: 0, bottomRadius: s * 0.3, height: s * 0.55)), s * 0.6)
            add(geo(SCNCone(topRadius: 0, bottomRadius: s * 0.22, height: s * 0.45)), s * 0.85)
        case "laubbaum":
            add(geo(SCNCylinder(radius: s * 0.07, height: s * 0.5), m(holz)), s * 0.25)
            add(geo(SCNSphere(radius: s * 0.3)), s * 0.7)
            add(geo(SCNSphere(radius: s * 0.2)), s * 0.62, x: s * 0.2)
            add(geo(SCNSphere(radius: s * 0.2)), s * 0.65, x: -s * 0.15, z: s * 0.12)
        case "haus":
            let b = dim(o.breite, s), h = dim(o.hoehe, s * 0.7), t = dim(o.tiefe, s)
            add(geo(SCNBox(width: b, height: h, length: t, chamferRadius: 0)), h / 2)
            add(geo(SCNPyramid(width: b * 1.1, height: min(b, t) * 0.45, length: t * 1.1), m(NSColor(red: 0.6, green: 0.15, blue: 0.1, alpha: 1))), h)
            add(geo(SCNBox(width: b * 0.18, height: h * 0.45, length: 0.04, chamferRadius: 0), m(holz)), h * 0.225, z: t / 2 + 0.01)
        case "text":
            let t = SCNText(string: o.name ?? "", extrusionDepth: 0.05); t.font = NSFont.boldSystemFont(ofSize: 1); t.flatness = 0.05
            t.materials = [mat]
            let tn = SCNNode(geometry: t)
            let (mn, mx) = t.boundingBox
            tn.pivot = SCNMatrix4MakeTranslation((mn.x + mx.x) / 2, mn.y, 0)
            tn.scale = SCNVector3(s, s, s)
            let holder = SCNNode(); holder.addChildNode(tn); holder.constraints = [SCNBillboardConstraint()]
            n.addChildNode(holder)
        case "mauer":
            let b = dim(o.breite, s), h = dim(o.hoehe, 1.5), t = dim(o.tiefe, 0.3)
            add(geo(SCNBox(width: b, height: h, length: t, chamferRadius: 0.02)), h / 2)
        case "weg":
            let b = dim(o.breite, s), t = dim(o.tiefe, 2)
            add(geo(SCNBox(width: b, height: 0.02, length: t, chamferRadius: 0)), 0.015)
        case "wasser":
            let b = dim(o.breite, s), t = dim(o.tiefe, b)
            let wm = SCNMaterial(); wm.diffuse.contents = col; wm.transparency = 0.8
            wm.specular.contents = NSColor.white; wm.shininess = 0.9
            let w = geo(SCNCylinder(radius: b / 2, height: 0.03), wm); w.scale = SCNVector3(1, 1, t / b); add(w, 0.02)
        case "lampe":
            let h = dim(o.hoehe, max(s, 1))
            add(geo(SCNCylinder(radius: 0.05, height: h), m(colorNames["dunkelgrau"]!)), h / 2)
            let bm = SCNMaterial(); bm.diffuse.contents = col; bm.emission.contents = col
            add(geo(SCNSphere(radius: 0.2), bm), h + 0.15)
            if lampeHatLicht(o.id) {
                let ln = SCNNode(); let li = SCNLight(); li.type = .omni; li.color = col
                li.intensity = 1200; li.attenuationStartDistance = 0; li.attenuationEndDistance = max(8, h * 4)
                ln.light = li
                add(ln, h + 0.15)
            }
        case "wolke":
            let wm = SCNMaterial(); wm.diffuse.contents = col; wm.emission.contents = mix(col, .black, 0.7); wm.lightingModel = .lambert
            let teile: [(Double, Double, Double)] = [(0, 0, 0.3), (0.28, -0.05, 0.22), (-0.28, -0.05, 0.22), (0.12, 0.12, 0.2), (-0.12, 0.08, 0.2)]
            for (dx, dy, r) in teile {
                add(geo(SCNSphere(radius: s * CGFloat(r)), wm), s * CGFloat(dy), x: s * CGFloat(dx))
            }
        case "berg":
            let h = dim(o.hoehe, s * 0.7)
            add(geo(SCNCone(topRadius: 0, bottomRadius: s / 2, height: h)), h / 2)
            add(geo(SCNCone(topRadius: 0, bottomRadius: s / 2 * 0.3 * 1.02, height: h * 0.3 * 1.02), m(colorNames["schnee"]!)), h * 0.85)
        case "stein":
            let st = geo(SCNSphere(radius: s / 2)); st.scale = SCNVector3(1, 0.6, 0.8); add(st, s * 0.25)
        case "blume":
            let h = dim(o.hoehe, s)
            add(geo(SCNCylinder(radius: 0.012 * max(1, h / 0.4), height: h), m(.systemGreen)), h / 2)
            add(geo(SCNSphere(radius: max(0.05, h * 0.15))), h)
            add(geo(SCNSphere(radius: max(0.02, h * 0.06)), m(.systemYellow)), h + max(0.04, h * 0.12))
        case "zaun":
            let b = dim(o.breite, s), h = dim(o.hoehe, 1)
            let pfosten = max(2, Int(b) + 1)
            for i in 0..<pfosten {
                let px = -b / 2 + b * CGFloat(i) / CGFloat(pfosten - 1)
                add(geo(SCNBox(width: 0.08, height: h, length: 0.08, chamferRadius: 0)), h / 2, x: px)
            }
            for ry in [h * 0.35, h * 0.8] { add(geo(SCNBox(width: b, height: 0.06, length: 0.04, chamferRadius: 0)), ry) }
        case "säule":
            let h = dim(o.hoehe, s)
            add(geo(SCNBox(width: s * 0.35, height: s * 0.06, length: s * 0.35, chamferRadius: 0)), s * 0.03)
            add(geo(SCNCylinder(radius: s * 0.12, height: h)), h / 2)
            add(geo(SCNBox(width: s * 0.35, height: s * 0.06, length: s * 0.35, chamferRadius: 0)), h + s * 0.03)
        default: // würfel / quader
            let b = dim(o.breite, s), h = dim(o.hoehe, s), t = dim(o.tiefe, s)
            add(geo(SCNBox(width: b, height: h, length: t, chamferRadius: min(b, h, t) * 0.03)), h / 2)
        }
        n.position = SCNVector3(CGFloat(o.x), CGFloat(o.y), CGFloat(o.z))
        n.eulerAngles.y = CGFloat((o.rot ?? 0) * .pi / 180)
        n.name = "obj\(o.id)"
        return n
    }

    // MARK: - Befehlsformat für Claude
    /// Bau-Regeln für Claude (wird an den System-Prompt in Claude.swift angehängt).
    static let bauRegeln = """
    Koordinaten in Metern, echte Größen: Person steht bei x=0, z=0, Augen 1,6 m hoch, schaut ohne Kopfdrehung nach -z, rechts ist +x, y = Höhe (0 = Boden). Grenzen: x/z ±150, y -5..100.
    Die Brille zeigt echtes 3D. Damit Tiefe wirkt: Dinge in mehreren Entfernungen staffeln (Nahes 2-6 m, Mitte 8-25 m, Hintergrund 40-150 m), nicht alles auf eine Linie oder Ebene; Höhen variieren (Wolken y 20-40, Lampen, Türme); echte Maße nutzen (Tür 2 m, Haus 6-10 m breit, Baum 4-12 m, Blume 0,4 m); nichts näher als 1,5 m an die Person.
    Formen: würfel, kugel, zylinder, kegel, pyramide, ring, turm, baum (Tanne), laubbaum, haus, text (Inhalt in name), mauer, weg (flach), wasser (flacher See), lampe (leuchtet; max. 6 echte Lichter), wolke, berg, stein, blume, zaun, säule, bank, brunnen.
    Detailmodelle: auto (Kleinwagen, groesse = Länge ~3 m, Farbe = Lack), ruderboot (groesse = Länge ~3 m, auf wasser bei y=0), windmühle (~12 m hoch, feste Farben), statue (sitzende Figur auf Sockel ~2 m; weiß = Marmor, gold/kupfer = Bronze), pferd (~1,7 m), hund (sitzend ~0,9 m), katze (~0,35 m), reh (Hirsch mit Geweih ~1,7 m), drache (aufrecht mit Flügeln, 2-8 m). Pferd, hund, katze, reh, drache, auto und ruderboot haben echte Muster aus Vorlagen (Fell, Streifen, Lack, Holz): dafür farbe "natur" nehmen (Standard). Eine andere Farbe macht sie einfarbig in dieser Farbe. Sie schauen ohne drehung zur Person (+z).
    groesse = Höhe in m; bei haus, berg, stein, wolke, bank, brunnen = Breite. Optional breite (x), hoehe, tiefe (z), drehung (Grad, gegen den Uhrzeigersinn von oben). Bei mauer/weg/zaun ist breite die Länge. Vorderseiten (Haustür, Bank) zeigen ohne drehung zur Person (+z).
    Farben: rot, grün, hellgrün, dunkelgrün, oliv, blau, hellblau, himmelblau, dunkelblau, türkis, gelb, orange, lila, pink, rosa, weiß, creme, beige, schwarz, grau, hellgrau, dunkelgrau, braun, holz, erde, sand, stein, schnee, wasser, gold, silber, kupfer, dunkelrot, oder #rrggbb. Die Farbe färbt den Hauptteil (Hauswände, Baumkrone, Fels).
    \(zusatzFormen.isEmpty ? "" : "Zusätzliche detailreiche Modelle (groesse = Höhe, behalten ihre eigenen Farben, farbe trotzdem angeben): " + zusatzFormen.joined(separator: ", ") + ". Höchstens 15 davon in einer Welt.")
    Höchstens \(maxObjekte) Objekte; lieber 20 gut verteilte als 200. Objekte über ihre #ID aus der Weltbeschreibung ändern; dx/dy/dz verschieben relativ.
    """

    /// Werkzeug-Definitionen für die Claude-API (Befehlsformat Claude -> Objekte). Ausgeführt in apply(tool:input:).
    static let werkzeuge: [[String: Any]] = {
        let num: [String: Any] = ["type": "number"]
        let formProps: [String: Any] = [
            "form": ["type": "string", "enum": formen] as [String: Any], "farbe": ["type": "string"],
            "x": num, "y": num, "z": num,
            "groesse": ["type": "number", "description": "Hauptgröße in Metern"],
            "breite": ["type": "number", "description": "optional, Meter entlang x"], "hoehe": ["type": "number", "description": "optional, Meter"],
            "tiefe": ["type": "number", "description": "optional, Meter entlang z"],
            "drehung": ["type": "number", "description": "optional, Grad um die Hochachse"],
            "name": ["type": "string", "description": "Textinhalt (bei text) oder Bezeichnung"],
        ]
        var aendernProps = formProps
        aendernProps["ids"] = ["type": "array", "items": ["type": "integer"], "description": "IDs der zu ändernden Objekte"] as [String: Any]
        aendernProps["dx"] = ["type": "number", "description": "relativ verschieben"]
        aendernProps["dy"] = num; aendernProps["dz"] = num
        let leer: [String: Any] = ["type": "object", "properties": [String: Any]()]
        let t1: [String: Any] = ["name": "objekte_hinzufuegen", "description": "Fügt ein oder mehrere Objekte in die Welt ein.",
             "input_schema": ["type": "object", "properties": ["objekte": ["type": "array", "items": ["type": "object", "properties": formProps,
                "required": ["form", "farbe", "x", "y", "z", "groesse"]] as [String: Any]] as [String: Any]], "required": ["objekte"]] as [String: Any]]
        let t2: [String: Any] = ["name": "objekte_entfernen", "description": "Entfernt Objekte per ID oder alle.",
             "input_schema": ["type": "object", "properties": ["ids": ["type": "array", "items": ["type": "integer"]] as [String: Any], "alle": ["type": "boolean"]]] as [String: Any]]
        let t3: [String: Any] = ["name": "objekte_aendern",
             "description": "Ändert ein oder mehrere bestehende Objekte. Nur angegebene Felder werden geändert. x/y/z setzen absolut, dx/dy/dz verschieben relativ.",
             "input_schema": ["type": "object", "properties": aendernProps, "required": ["ids"]] as [String: Any]]
        let t4: [String: Any] = ["name": "umgebung", "description": "Setzt Himmel, Boden, Tageszeit und/oder Gitter.",
             "input_schema": ["type": "object", "properties": [
                "himmel": ["type": "string", "description": "Farbe, oder \"auto\" für den Himmel passend zur Tageszeit"],
                "boden": ["type": "string", "description": "Farbe"],
                "tageszeit": ["type": "string", "enum": ["tag", "morgen", "abend", "nacht"]] as [String: Any],
                "gitter": ["type": "boolean", "description": "Hilfsgitter auf dem Boden an/aus"]] as [String: Any]] as [String: Any]]
        let t5: [String: Any] = ["name": "rueckgaengig", "description": "Nimmt die letzten Änderungen an der Welt zurück.",
             "input_schema": ["type": "object", "properties": ["schritte": ["type": "integer", "description": "Anzahl, Standard 1"]]] as [String: Any]]
        let t6: [String: Any] = ["name": "welt_speichern", "description": "Speichert die aktuelle Welt unter einem Namen.",
             "input_schema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]] as [String: Any]]
        let t7: [String: Any] = ["name": "welt_laden", "description": "Lädt eine gespeicherte Welt (ersetzt die aktuelle; rückgängig möglich).",
             "input_schema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]] as [String: Any]]
        let t8: [String: Any] = ["name": "welten_auflisten", "description": "Nennt die Namen aller gespeicherten Welten.", "input_schema": leer]
        let t9: [String: Any] = ["name": "neue_welt", "description": "Leert die Welt. Die alte wird vorher als \"automatisch-vor-neu\" gesichert.", "input_schema": leer]
        return [t1, t2, t3, t4, t5, t6, t7, t8, t9]
    }()

    // Zahl lesen (Zahl oder Text), nil bei fehlend/ungültig
    private func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { let d = n.doubleValue; return d.isFinite ? d : nil }
        if let s = v as? String, let d = Double(s.replacingOccurrences(of: ",", with: ".")), d.isFinite { return d }
        return nil
    }
    private func clampXZ(_ v: Double) -> Double { max(-150, min(150, v)) }
    private func clampY(_ v: Double) -> Double { max(-5, min(100, v)) }
    private func idsAus(_ v: Any?) -> [Int] { ((v as? [Any]) ?? []).compactMap { num($0).map { Int($0) } } }

    /// Führt ein Werkzeug aus und gibt den Ergebnistext für Claude zurück. Fehler beginnen mit "Fehler".
    func apply(tool: String, input: [String: Any]) -> String {
        let ergebnis = ausfuehren(tool: tool, input: input)
        logLine("[Objekte] \(tool): \(ergebnis.prefix(200))")
        return ergebnis
    }

    private func ausfuehren(tool: String, input: [String: Any]) -> String {
        switch tool {
        case "objekte_hinzufuegen":
            guard let liste = input["objekte"] as? [[String: Any]], !liste.isEmpty else { return "Fehler: \"objekte\" fehlt oder ist leer." }
            var ids: [Int] = [], fehler: [String] = []
            var gemerkt = false
            for (i, raw) in liste.enumerated() {
                if state.objects.count >= maxObjekte { fehler.append("Höchstzahl \(maxObjekte) Objekte erreicht, Rest nicht gesetzt"); break }
                let formRaw = (raw["form"] as? String) ?? ""
                guard let form = normForm(formRaw) else { fehler.append("Objekt \(i + 1): unbekannte Form \"\(formRaw)\" (erlaubt: \(formen.joined(separator: ", ")))"); continue }
                let farbe = (raw["farbe"] as? String) ?? "grau"
                let farbeOk = colorOrNil(farbe) != nil
                if !farbeOk { fehler.append("Objekt \(i + 1): unbekannte Farbe \"\(farbe)\", grau benutzt") }
                if form == "text" && ((raw["name"] as? String) ?? "").isEmpty { fehler.append("Objekt \(i + 1): text ohne \"name\""); continue }
                let g = num(raw["groesse"]) ?? 1
                let o = Obj(id: state.nextId, shape: form, color: farbeOk ? farbe : "grau",
                            x: clampXZ(num(raw["x"]) ?? 0), y: clampY(num(raw["y"]) ?? 0), z: clampXZ(num(raw["z"]) ?? -5),
                            size: max(0.05, min(g, form == "berg" ? 200 : 50)), name: raw["name"] as? String,
                            rot: num(raw["drehung"]), breite: num(raw["breite"]), hoehe: num(raw["hoehe"]), tiefe: num(raw["tiefe"]))
                if !gemerkt { merken(); gemerkt = true }
                state.nextId += 1; state.objects.append(o); ids.append(o.id)
                knotenSetzen(o, einblenden: true)
            }
            if gemerkt { save() }
            var t = ids.isEmpty ? "Nichts hinzugefügt." : "Hinzugefügt, IDs: \(ids)."
            if !fehler.isEmpty { t = (ids.isEmpty ? "Fehler: " : "Teilweise Fehler: ") + fehler.joined(separator: "; ") + ". " + t }
            return t

        case "objekte_entfernen":
            if (input["alle"] as? Bool) == true {
                guard !state.objects.isEmpty else { return "Die Welt ist schon leer." }
                merken(); let n = state.objects.count; state.objects = []; rebuild(); save()
                return "Alle \(n) Objekte entfernt."
            }
            let ids = Set(idsAus(input["ids"]))
            guard !ids.isEmpty else { return "Fehler: \"ids\" oder \"alle\": true angeben." }
            let vorhanden = ids.filter { id in state.objects.contains { $0.id == id } }
            guard !vorhanden.isEmpty else { return "Fehler: keine dieser IDs gibt es: \(ids.sorted())." }
            merken()
            let hatteLampe = state.objects.contains { vorhanden.contains($0.id) && $0.shape == "lampe" }
            state.objects.removeAll { vorhanden.contains($0.id) }
            if hatteLampe { rebuild() } else { for id in vorhanden { nodes[id]?.removeFromParentNode(); nodes[id] = nil } }
            save()
            let fehlend = ids.subtracting(vorhanden)
            return "Entfernt: \(vorhanden.sorted())." + (fehlend.isEmpty ? "" : " Nicht gefunden: \(fehlend.sorted()).")

        case "objekte_aendern", "objekt_aendern":
            var ids = idsAus(input["ids"])
            if let id = num(input["id"]) { ids.append(Int(id)) }
            guard !ids.isEmpty else { return "Fehler: \"ids\" fehlt." }
            var neueForm: String? = nil
            if let f = input["form"] as? String {
                guard let nf = normForm(f) else { return "Fehler: unbekannte Form \"\(f)\"." }
                neueForm = nf
            }
            if let f = input["farbe"] as? String, colorOrNil(f) == nil { return "Fehler: unbekannte Farbe \"\(f)\"." }
            merken()
            var geaendert: [Int] = [], fehlend: [Int] = []
            for id in ids {
                guard let i = state.objects.firstIndex(where: { $0.id == id }) else { fehlend.append(id); continue }
                var o = state.objects[i]
                if let v = num(input["x"]) { o.x = clampXZ(v) }
                if let v = num(input["y"]) { o.y = clampY(v) }
                if let v = num(input["z"]) { o.z = clampXZ(v) }
                if let v = num(input["dx"]) { o.x = clampXZ(o.x + v) }
                if let v = num(input["dy"]) { o.y = clampY(o.y + v) }
                if let v = num(input["dz"]) { o.z = clampXZ(o.z + v) }
                if let v = num(input["groesse"]) { o.size = max(0.05, min(v, 200)) }
                if let v = num(input["drehung"]) { o.rot = v }
                if let v = num(input["breite"]) { o.breite = v }
                if let v = num(input["hoehe"]) { o.hoehe = v }
                if let v = num(input["tiefe"]) { o.tiefe = v }
                if let f = input["farbe"] as? String { o.color = f }
                if let f = neueForm { o.shape = f }
                if let n = input["name"] as? String { o.name = n }
                state.objects[i] = o; geaendert.append(id)
            }
            if geaendert.isEmpty { _ = verlauf.popLast(); return "Fehler: keine dieser IDs gibt es: \(fehlend)." }
            if state.objects.contains(where: { geaendert.contains($0.id) && $0.shape == "lampe" }) { rebuild() }
            else { for o in state.objects where geaendert.contains(o.id) { knotenSetzen(o, einblenden: false) } }
            save()
            return "Geändert: \(geaendert)." + (fehlend.isEmpty ? "" : " Nicht gefunden: \(fehlend).")

        case "umgebung":
            if let s = input["himmel"] as? String, s != "auto", colorOrNil(s) == nil { return "Fehler: unbekannte Himmelsfarbe \"\(s)\"." }
            if let g = input["boden"] as? String, colorOrNil(g) == nil { return "Fehler: unbekannte Bodenfarbe \"\(g)\"." }
            var zeit: String? = nil
            if let z = input["tageszeit"] as? String {
                let zl = z.lowercased()
                guard ["tag", "morgen", "abend", "nacht"].contains(zl) else { return "Fehler: Tageszeit tag, morgen, abend oder nacht." }
                zeit = zl
            }
            merken()
            if let s = input["himmel"] as? String { state.sky = s }
            if let g = input["boden"] as? String { state.ground = g }
            if let zl = zeit { state.tageszeit = zl; if input["himmel"] == nil { state.sky = "auto" } }
            if let g = input["gitter"] as? Bool { state.gitter = g }
            umgebungAnwenden(); save()
            return "Umgebung gesetzt."

        case "rueckgaengig":
            return rueckgaengig(Int(num(input["schritte"]) ?? 1))
        case "welt_speichern":
            return weltSpeichern((input["name"] as? String) ?? "")
        case "welt_laden":
            return weltLaden((input["name"] as? String) ?? "")
        case "welten_auflisten":
            return "Gespeicherte Welten: \(weltenListe())."
        case "neue_welt":
            return neueWelt()
        default:
            return "Fehler: unbekanntes Werkzeug \"\(tool)\"."
        }
    }

    func summary() -> String {
        func f(_ v: Double) -> String { String(format: "%.1f", v) }
        let objs = state.objects.map { o -> String in
            var t = "#\(o.id) \(o.shape) \(o.color) (\(f(o.x)), \(f(o.y)), \(f(o.z))) g\(f(o.size))"
            if let b = o.breite { t += " b\(f(b))" }
            if let h = o.hoehe { t += " h\(f(h))" }
            if let d = o.tiefe { t += " t\(f(d))" }
            if let r = o.rot, r != 0 { t += " dreh\(Int(r))°" }
            if let n = o.name { t += " \"\(n)\"" }
            return t
        }
        return "Tageszeit: \(state.tageszeit ?? "tag"), Himmel: \(state.sky), Boden: \(state.ground), Gitter: \(state.gitter == false ? "aus" : "an"). "
            + "Objekte (\(objs.count)/\(maxObjekte)): " + (objs.isEmpty ? "keine" : objs.joined(separator: "; "))
    }
}
