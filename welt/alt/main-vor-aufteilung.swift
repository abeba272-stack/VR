// PSVR Welt – mit Claude zusammen eine 3D-Welt in der PSVR bauen.
// Kopf drehen = umschauen (Gyro der Brille). Ctrl+Option+Leertaste = sprechen (nochmal drücken = senden).
// Claude antwortet mit Bau-Befehlen (Tools) und spricht kurz zurück. Welt wird in ~/psvr-kino/welt/welt.json gespeichert.
// Tasten (Ctrl+Option + …): Leertaste = Sprechen an/aus, R = zentrieren, Y/P = Richtung umkehren, Q = beenden.
import AppKit
import SceneKit
import SpriteKit
import IOKit.hid
import Carbon.HIToolbox
import Speech
import AVFoundation

let baseDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("psvr-kino/welt")
let worldFile = baseDir.appendingPathComponent("welt.json")
let keyFile = baseDir.appendingPathComponent("api_key.txt")

// MARK: - PSVR-USB
final class PSVR {
    let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    var sensor: IOHIDDevice?, control: IOHIDDevice?
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    var onSample: ((Double, Double, Double, Double) -> Void)?
    var lastTick: UInt32?
    static func prop(_ d: IOHIDDevice, _ k: String) -> Int { (IOHIDDeviceGetProperty(d, k as CFString) as? NSNumber)?.intValue ?? -1 }
    init?() {
        IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x054C, kIOHIDProductIDKey: 0x09AF] as CFDictionary)
        IOHIDManagerOpen(mgr, 0)
        let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
        sensor = devs.first { PSVR.prop($0, kIOHIDMaxInputReportSizeKey) == 64 }
        control = devs.first { PSVR.prop($0, kIOHIDPrimaryUsagePageKey) == 65280 }
        if sensor == nil { return nil }
    }
    func command(_ id: UInt8, _ payload: [UInt8]) {
        guard let c = control else { return }
        var b: [UInt8] = [id, 0x00, 0xAA, UInt8(payload.count)] + payload
        if IOHIDDeviceSetReport(c, kIOHIDReportTypeOutput, CFIndex(id), &b, b.count) != kIOReturnSuccess {
            b += [UInt8](repeating: 0, count: 64 - b.count)
            _ = IOHIDDeviceSetReport(c, kIOHIDReportTypeOutput, CFIndex(id), &b, b.count)
        }
    }
    func start() {
        command(0x17, [1, 0, 0, 0]); usleep(300_000); command(0x23, [0, 0, 0, 0])
        guard let s = sensor else { return }
        IOHIDDeviceOpen(s, 0)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(s, buf, 64, { ctx, _, _, _, _, r, len in
            guard let ctx = ctx, len >= 48 else { return }
            Unmanaged<PSVR>.fromOpaque(ctx).takeUnretainedValue().handle(r)
        }, ctx)
        IOHIDDeviceScheduleWithRunLoop(s, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }
    private func handle(_ r: UnsafeMutablePointer<UInt8>) {
        func s16(_ o: Int) -> Double { Double(Int16(bitPattern: UInt16(r[o]) | UInt16(r[o + 1]) << 8)) }
        func u32(_ o: Int) -> UInt32 { UInt32(r[o]) | UInt32(r[o+1]) << 8 | UInt32(r[o+2]) << 16 | UInt32(r[o+3]) << 24 }
        for o in [16, 32] {
            let tick = u32(o)
            var dt = 1.0 / 1000.0
            if let l = lastTick { let d = tick &- l; if d > 0 && d < 100_000 { dt = Double(d) / 1_000_000 } }
            lastTick = tick
            let k = 0.00105
            onSample?(s16(o + 4) * k, s16(o + 6) * k, s16(o + 8) * k, dt)
        }
    }
}

final class Head {
    var yaw = 0.0, pitch = 0.0, roll = 0.0
    var bias = (0.0, 0.0, 0.0), calib = [(Double, Double, Double)]()
    var calibrated = false
    var yawSign = 1.0, pitchSign = 1.0
    func add(_ g0: Double, _ g1: Double, _ g2: Double, _ dt: Double) {
        if !calibrated {
            calib.append((g0, g1, g2))
            if calib.count >= 2000 {
                let n = Double(calib.count)
                bias = (calib.map{$0.0}.reduce(0,+)/n, calib.map{$0.1}.reduce(0,+)/n, calib.map{$0.2}.reduce(0,+)/n)
                calibrated = true; calib = []
            }
            return
        }
        yaw += (g0 - bias.0) * dt
        pitch += (g1 - bias.1) * dt
        roll += -(g2 - bias.2) * dt
    }
    func recenter() { yaw = 0; pitch = 0; roll = 0 }
}

// MARK: - Welt
struct Obj: Codable {
    var id: Int
    var shape: String
    var color: String
    var x: Double, y: Double, z: Double
    var size: Double
    var name: String?
}
struct WorldState: Codable {
    var objects: [Obj] = []
    var sky = "hellblau"
    var ground = "grün"
    var nextId = 1
}

let colorNames: [String: NSColor] = [
    "rot": .systemRed, "grün": .systemGreen, "blau": .systemBlue, "gelb": .systemYellow, "orange": .systemOrange,
    "lila": .systemPurple, "pink": .systemPink, "weiß": .white, "schwarz": .black, "grau": .gray, "braun": .brown,
    "hellblau": NSColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1), "dunkelblau": NSColor(red: 0.05, green: 0.08, blue: 0.25, alpha: 1),
    "türkis": .systemTeal, "gold": NSColor(red: 0.85, green: 0.7, blue: 0.2, alpha: 1), "silber": .lightGray,
    "dunkelgrün": NSColor(red: 0.1, green: 0.35, blue: 0.1, alpha: 1), "sand": NSColor(red: 0.85, green: 0.78, blue: 0.55, alpha: 1),
]
func parseColor(_ s: String) -> NSColor {
    let k = s.lowercased().trimmingCharacters(in: .whitespaces)
    if let c = colorNames[k] { return c }
    var hex = k; if hex.hasPrefix("#") { hex.removeFirst() }
    if hex.count == 6, let v = UInt32(hex, radix: 16) {
        return NSColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    return .systemGray
}

final class World {
    let scene = SCNScene()
    let camera = SCNNode()
    let objectsRoot = SCNNode()
    let groundNode: SCNNode
    var state = WorldState()

    init() {
        camera.camera = SCNCamera()
        camera.camera!.fieldOfView = 60
        camera.camera!.zNear = 0.05
        camera.position = SCNVector3(0, 1.6, 0)
        scene.rootNode.addChildNode(camera)
        let plane = SCNPlane(width: 400, height: 400)
        groundNode = SCNNode(geometry: plane)
        groundNode.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(groundNode)
        // Gitterlinien alle 5 m, damit man Entfernungen und Bewegung sieht
        let grid = SCNNode()
        for i in stride(from: -100, through: 100, by: 5) {
            for horizontal in [true, false] {
                let line = SCNBox(width: horizontal ? 200 : 0.03, height: 0.005, length: horizontal ? 0.03 : 200, chamferRadius: 0)
                let lm = SCNMaterial(); lm.diffuse.contents = NSColor(white: 1, alpha: 0.25); lm.lightingModel = .constant; line.materials = [lm]
                let ln = SCNNode(geometry: line)
                ln.position = horizontal ? SCNVector3(0, 0.01, CGFloat(i)) : SCNVector3(CGFloat(i), 0.01, 0)
                grid.addChildNode(ln)
            }
        }
        scene.rootNode.addChildNode(grid)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light!.type = .directional; sun.light!.castsShadow = true
        sun.eulerAngles = SCNVector3(-1.0, 0.6, 0); scene.rootNode.addChildNode(sun)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 400
        scene.rootNode.addChildNode(amb)
        scene.rootNode.addChildNode(objectsRoot)
        if let d = try? Data(contentsOf: worldFile), let s = try? JSONDecoder().decode(WorldState.self, from: d) { state = s }
        rebuild()
    }

    func save() {
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(state) { try? d.write(to: worldFile) }
    }

    func rebuild() {
        scene.background.contents = parseColor(state.sky)
        let m = SCNMaterial(); m.diffuse.contents = parseColor(state.ground); groundNode.geometry?.materials = [m]
        objectsRoot.childNodes.forEach { $0.removeFromParentNode() }
        for o in state.objects { objectsRoot.addChildNode(node(for: o)) }
    }

    func node(for o: Obj) -> SCNNode {
        let s = CGFloat(max(0.05, min(o.size, 50)))
        let mat = SCNMaterial(); mat.diffuse.contents = parseColor(o.color)
        func geo(_ g: SCNGeometry) -> SCNNode { g.materials = [mat]; return SCNNode(geometry: g) }
        let n: SCNNode
        switch o.shape {
        case "kugel": n = geo(SCNSphere(radius: s / 2)); n.position.y = s / 2
        case "zylinder": n = geo(SCNCylinder(radius: s / 2, height: s)); n.position.y = s / 2
        case "kegel": n = geo(SCNCone(topRadius: 0, bottomRadius: s / 2, height: s)); n.position.y = s / 2
        case "pyramide": n = geo(SCNPyramid(width: s, height: s, length: s))
        case "ring": n = geo(SCNTorus(ringRadius: s / 2, pipeRadius: s / 10)); n.position.y = s / 10
        case "turm":
            n = SCNNode()
            let t = geo(SCNCylinder(radius: s * 0.15, height: s)); t.position.y = s / 2; n.addChildNode(t)
            let roof = SCNCone(topRadius: 0, bottomRadius: s * 0.22, height: s * 0.3)
            let rm = SCNMaterial(); rm.diffuse.contents = NSColor.systemRed; roof.materials = [rm]
            let r = SCNNode(geometry: roof); r.position.y = s * 1.15; n.addChildNode(r)
        case "baum":
            n = SCNNode()
            let trunk = SCNCylinder(radius: s * 0.06, height: s * 0.4)
            let tm = SCNMaterial(); tm.diffuse.contents = NSColor.brown; trunk.materials = [tm]
            let t = SCNNode(geometry: trunk); t.position.y = s * 0.2; n.addChildNode(t)
            let c = geo(SCNCone(topRadius: 0, bottomRadius: s * 0.3, height: s * 0.7)); c.position.y = s * 0.75; n.addChildNode(c)
        case "haus":
            n = SCNNode()
            let b = geo(SCNBox(width: s, height: s * 0.7, length: s, chamferRadius: 0)); b.position.y = s * 0.35; n.addChildNode(b)
            let roof = SCNPyramid(width: s * 1.1, height: s * 0.45, length: s * 1.1)
            let rm = SCNMaterial(); rm.diffuse.contents = NSColor(red: 0.6, green: 0.15, blue: 0.1, alpha: 1); roof.materials = [rm]
            let r = SCNNode(geometry: roof); r.position.y = s * 0.7; n.addChildNode(r)
        case "text":
            let t = SCNText(string: o.name ?? "", extrusionDepth: 0.02); t.font = NSFont.boldSystemFont(ofSize: 1); t.flatness = 0.05
            t.materials = [mat]
            n = SCNNode(geometry: t); n.scale = SCNVector3(s, s, s)
            n.constraints = [SCNBillboardConstraint()]
        default: n = geo(SCNBox(width: s, height: s, length: s, chamferRadius: s * 0.03)); n.position.y = s / 2
        }
        let wrapper = SCNNode(); wrapper.addChildNode(n)
        wrapper.position = SCNVector3(o.x, o.y, o.z)
        wrapper.name = "obj\(o.id)"
        return wrapper
    }

    // Tools ausführen, Ergebnis-Text zurück
    func apply(tool: String, input: [String: Any]) -> String {
        func d(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? Double((v as? String) ?? "") ?? 0 }
        switch tool {
        case "objekte_hinzufuegen":
            var ids: [Int] = []
            for raw in (input["objekte"] as? [[String: Any]]) ?? [] {
                let o = Obj(id: state.nextId, shape: (raw["form"] as? String) ?? "würfel", color: (raw["farbe"] as? String) ?? "grau",
                            x: d(raw["x"]), y: d(raw["y"]), z: d(raw["z"]), size: raw["groesse"] == nil ? 1 : d(raw["groesse"]),
                            name: raw["name"] as? String)
                state.nextId += 1; state.objects.append(o); ids.append(o.id)
                let n = node(for: o); n.opacity = 0; objectsRoot.addChildNode(n)
                n.runAction(.fadeIn(duration: 0.4))
            }
            save(); return "Hinzugefügt, IDs: \(ids)"
        case "objekte_entfernen":
            if (input["alle"] as? Bool) == true { state.objects = [] }
            else { let ids = Set(((input["ids"] as? [Any]) ?? []).map { Int(d($0)) }); state.objects.removeAll { ids.contains($0.id) } }
            rebuild(); save(); return "Entfernt."
        case "objekt_aendern":
            let id = Int(d(input["id"]))
            guard let i = state.objects.firstIndex(where: { $0.id == id }) else { return "Fehler: ID \(id) gibt es nicht." }
            if input["x"] != nil { state.objects[i].x = d(input["x"]) }
            if input["y"] != nil { state.objects[i].y = d(input["y"]) }
            if input["z"] != nil { state.objects[i].z = d(input["z"]) }
            if input["groesse"] != nil { state.objects[i].size = d(input["groesse"]) }
            if let f = input["farbe"] as? String { state.objects[i].color = f }
            rebuild(); save(); return "Geändert."
        case "umgebung":
            if let s = input["himmel"] as? String { state.sky = s }
            if let g = input["boden"] as? String { state.ground = g }
            rebuild(); save(); return "Umgebung gesetzt."
        default: return "Unbekanntes Werkzeug."
        }
    }

    func summary() -> String {
        let objs = state.objects.map { o in
            "#\(o.id) \(o.shape) \(o.color) bei (\(String(format: "%.1f", o.x)), \(String(format: "%.1f", o.y)), \(String(format: "%.1f", o.z))) Größe \(String(format: "%.1f", o.size))\(o.name.map { " \"\($0)\"" } ?? "")"
        }
        return "Himmel: \(state.sky), Boden: \(state.ground). Objekte (\(objs.count)): " + (objs.isEmpty ? "keine" : objs.joined(separator: "; "))
    }
}

// MARK: - Claude (Messages API, raw HTTP)
final class Claude {
    var messages: [[String: Any]] = []
    let system = """
    Du baust zusammen mit der Person eine 3D-Welt, die sie in einer VR-Brille sieht. Antworte immer auf Deutsch.
    Koordinaten in Metern: Die Person steht bei x=0, z=0, Augenhöhe 1,6 m. y ist die Höhe über dem Boden (Objekte stehen bei y=0 auf dem Boden).
    Ohne Kopfdrehung schaut die Person nach -z. Rechts ist +x. Jede Nachricht nennt die aktuelle Blickrichtung als Vektor; nutze ihn für "vor mir", "links", "rechts".
    Platziere Dinge so, dass man sie gut sieht: meist 3 bis 15 m entfernt.
    Formen: würfel, kugel, zylinder, kegel, pyramide, ring, turm, baum, haus, text (für text den Inhalt in "name").
    Farben: deutsche Namen (rot, grün, blau, gelb, orange, lila, pink, weiß, schwarz, grau, braun, hellblau, dunkelblau, türkis, gold, silber, dunkelgrün, sand) oder Hex wie #ff8800.
    Nutze die Werkzeuge, um die Welt zu ändern. Für größere Wünsche (z.B. ein Dorf, ein Wald) setze ruhig viele Objekte in einem Aufruf.
    Deine Textantwort wird laut vorgelesen: höchstens zwei kurze Sätze, ohne Aufzählungen, ohne Markdown.
    """
    let tools: [[String: Any]] = [
        ["name": "objekte_hinzufuegen", "description": "Fügt ein oder mehrere Objekte in die Welt ein.",
         "input_schema": ["type": "object", "properties": ["objekte": ["type": "array", "items": ["type": "object", "properties": [
            "form": ["type": "string", "enum": ["würfel", "kugel", "zylinder", "kegel", "pyramide", "ring", "turm", "baum", "haus", "text"]],
            "farbe": ["type": "string"], "x": ["type": "number"], "y": ["type": "number"], "z": ["type": "number"],
            "groesse": ["type": "number", "description": "Größe in Metern"], "name": ["type": "string", "description": "Textinhalt oder Bezeichnung"]],
            "required": ["form", "farbe", "x", "y", "z", "groesse"]]]], "required": ["objekte"]]],
        ["name": "objekte_entfernen", "description": "Entfernt Objekte per ID oder alle.",
         "input_schema": ["type": "object", "properties": ["ids": ["type": "array", "items": ["type": "integer"]], "alle": ["type": "boolean"]]]],
        ["name": "objekt_aendern", "description": "Verschiebt oder ändert ein bestehendes Objekt.",
         "input_schema": ["type": "object", "properties": ["id": ["type": "integer"], "x": ["type": "number"], "y": ["type": "number"], "z": ["type": "number"],
            "groesse": ["type": "number"], "farbe": ["type": "string"]], "required": ["id"]]],
        ["name": "umgebung", "description": "Setzt Himmels- und/oder Bodenfarbe.",
         "input_schema": ["type": "object", "properties": ["himmel": ["type": "string"], "boden": ["type": "string"]]]],
    ]

    func apiKey() -> String? {
        if let k = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !k.isEmpty { return k }
        return (try? String(contentsOf: keyFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func post(_ body: [String: Any]) async throws -> [String: Any] {
        guard let key = apiKey(), !key.isEmpty else { throw NSError(domain: "Welt", code: 1, userInfo: [NSLocalizedDescriptionKey: "Kein API-Schlüssel. Lege ihn in ~/psvr-kino/welt/api_key.txt ab."]) }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"; req.timeoutInterval = 120
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            let msg = ((json["error"] as? [String: Any])?["message"] as? String) ?? String(data: data, encoding: .utf8) ?? "?"
            throw NSError(domain: "Welt", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "API-Fehler \(http.statusCode): \(msg)"])
        }
        return json
    }

    /// Schickt eine Bitte, führt Werkzeuge aus, gibt den gesprochenen Text zurück.
    func ask(_ text: String, context: String, world: World) async throws -> String {
        messages.append(["role": "user", "content": [["type": "text", "text": "\(context)\n\nBitte: \(text)"]]])
        var spoken = ""
        for _ in 0..<8 {
            let body: [String: Any] = [
                "model": "claude-opus-5-5", "max_tokens": 16000,
                "output_config": ["effort": "low"],
                "fallbacks": "default",
                "system": system, "tools": tools, "messages": messages,
            ]
            let r = try await post(body)
            let content = (r["content"] as? [[String: Any]]) ?? []
            messages.append(["role": "assistant", "content": content])   // unverändert zurückgeben (inkl. Thinking-Blöcke)
            let stop = r["stop_reason"] as? String
            if stop == "refusal" { return "Das kann ich leider nicht bauen." }
            var results: [[String: Any]] = []
            for b in content {
                if b["type"] as? String == "text", let t = b["text"] as? String { spoken += (spoken.isEmpty ? "" : " ") + t }
                if b["type"] as? String == "tool_use", let id = b["id"] as? String, let name = b["name"] as? String {
                    let input = (b["input"] as? [String: Any]) ?? [:]
                    let out = await MainActor.run { world.apply(tool: name, input: input) }
                    results.append(["type": "tool_result", "tool_use_id": id, "content": out])
                }
            }
            if stop == "tool_use" && !results.isEmpty {
                messages.append(["role": "user", "content": results])
                continue
            }
            return spoken
        }
        return spoken
    }
}

// MARK: - Sprache
final class Voice: NSObject {
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    let engine = AVAudioEngine()
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var text = ""
    var listening = false
    let synth = AVSpeechSynthesizer()
    var onPartial: ((String) -> Void)?

    func authorize(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { st in
            AVCaptureDevice.requestAccess(for: .audio) { mic in DispatchQueue.main.async { done(st == .authorized && mic) } }
        }
    }
    func start() throws {
        synth.stopSpeaking(at: .immediate)
        text = ""
        let req = SFSpeechAudioBufferRecognitionRequest(); req.shouldReportPartialResults = true
        request = req
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { [weak self] b, _ in self?.request?.append(b) }
        engine.prepare(); try engine.start()
        if recognizer == nil || recognizer?.isAvailable == false { logLine("Spracherkennung nicht verfügbar") }
        task = recognizer?.recognitionTask(with: req) { [weak self] res, err in
            if let err = err { logLine("Erkennungsfehler: \(err.localizedDescription)") }
            guard let self = self, let res = res else { return }
            let t = res.bestTranscription.formattedString
            DispatchQueue.main.async { self.text = t; self.onPartial?(t) }
        }
        logLine("Zuhören gestartet, Mikrofon-Format: \(input.outputFormat(forBus: 0))")
        listening = true
    }
    func stop() -> String {
        engine.stop(); engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); task?.finish()
        listening = false
        return text
    }
    func say(_ s: String) {
        let u = AVSpeechUtterance(string: s)
        u.voice = AVSpeechSynthesisVoice(language: "de-DE")
        synth.speak(u)
    }
}

// MARK: - Hotkeys
func logLine(_ s: String) {
    let f = baseDir.appendingPathComponent("log.txt")
    let line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: f, atomically: true, encoding: .utf8) }
}
var hotkeyActions: [UInt32: () -> Void] = [:]
func registerHotkeys(_ map: [(Int, () -> Void)]) {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
        var hk = EventHotKeyID()
        GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
        logLine("Taste \(hk.id) gedrückt")
        DispatchQueue.main.async { hotkeyActions[hk.id]?() }
        return noErr
    }, 1, &spec, nil, nil)
    for (i, (key, action)) in map.enumerated() {
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x57454C54), id: UInt32(i + 1)), GetApplicationEventTarget(), 0, &ref)
        logLine("Tastenkürzel \(i + 1) (Taste \(key)) registriert: \(st == noErr ? "ok" : "Fehler \(st)")")
        hotkeyActions[UInt32(i + 1)] = action
    }
}

// MARK: - App
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var view: SCNView!
    let world = World()
    let head = Head()
    let claude = Claude()
    let voice = Voice()
    var psvr: PSVR?
    let hud = SKLabelNode(fontNamed: "Helvetica-Bold")
    var busy = false
    var silenceTimer: Timer?

    static func psvrScreen() -> NSScreen? { NSScreen.screens.first { $0.localizedName.contains("HMD") || $0.localizedName.contains("SIE") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = AppDelegate.psvrScreen()
        let frame = screen?.frame ?? NSRect(x: 100, y: 100, width: 1280, height: 720)
        // Ohne Brille: normales Fenster auf dem Mac (zum Ausprobieren); mit Brille: Vollbild nur auf der Brille
        window = NSWindow(contentRect: frame, styleMask: screen == nil ? [.titled, .closable, .resizable] : .borderless,
                          backing: .buffered, defer: false, screen: screen)
        window.title = "PSVR Welt"
        if screen != nil { window.setFrame(frame, display: true); window.level = .statusBar; window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle] }
        view = SCNView(frame: window.contentView!.bounds)
        view.autoresizingMask = [.width, .height]
        view.scene = world.scene
        view.pointOfView = world.camera
        view.antialiasingMode = .multisampling4X
        view.isPlaying = true
        window.contentView!.addSubview(view)
        let overlay = SKScene(size: view.bounds.size); overlay.scaleMode = .resizeFill
        hud.fontSize = 44; hud.fontColor = .white; hud.position = CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.3)
        hud.preferredMaxLayoutWidth = view.bounds.width * 0.7; hud.numberOfLines = 3
        overlay.addChild(hud); view.overlaySKScene = overlay
        window.orderFrontRegardless()
        if screen == nil { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            // Box neu verbunden/umgeschaltet -> Kinomodus-Befehl erneut schicken (gegen die USB-Meldung)
            if let p = PSVR() { self.psvr = p; p.onSample = { [weak self] a, b, c, dt in self?.head.add(a, b, c, dt) }; p.start() }
            if let s = AppDelegate.psvrScreen(), s != NSScreen.main { self.window.setFrame(s.frame, display: true); self.window.orderFrontRegardless() }
            else if self.window.styleMask.contains(.borderless) { self.window.orderOut(nil) }   // Brille weg -> Mac bleibt frei
        }

        if let p = PSVR() { psvr = p; p.onSample = { [weak self] a, b, c, dt in self?.head.add(a, b, c, dt) }; p.start() }
        show(psvr == nil ? "Brille nicht per USB gefunden – Kopfsteuerung aus." : "Kopf 2 Sekunden still halten …")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.show("Ctrl+Option+Leertaste: sprechen") }

        voice.onPartial = { [weak self] t in
            guard let self = self else { return }
            self.show("🎙 \(t)")
            // Nach 1,8 s Sprechpause automatisch senden
            self.silenceTimer?.invalidate()
            self.silenceTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
                if self?.voice.listening == true { self?.toggleTalk() }
            }
        }
        voice.authorize { [weak self] ok in logLine("Sprachrechte: \(ok ? "erteilt" : "FEHLEN")"); if !ok { self?.show("Mikrofon/Spracherkennung nicht erlaubt (Systemeinstellungen > Datenschutz).") } }

        registerHotkeys([
            (kVK_Space, { [weak self] in self?.toggleTalk() }),
            (kVK_ANSI_R, { [weak self] in self?.head.recenter() }),
            (kVK_ANSI_Y, { [weak self] in self?.head.yawSign *= -1 }),
            (kVK_ANSI_P, { [weak self] in self?.head.pitchSign *= -1 }),
            (kVK_ANSI_Q, { NSApp.terminate(nil) }),
        ])
        let t = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] _ in self?.updateCamera() }
        RunLoop.main.add(t, forMode: .common)
    }

    func updateCamera() {
        world.camera.eulerAngles = SCNVector3(CGFloat(head.pitchSign * head.pitch), CGFloat(head.yawSign * head.yaw), CGFloat(head.roll))
    }

    func show(_ s: String) { hud.text = s }

    func lookContext() -> String {
        let y = head.yawSign * head.yaw, p = head.pitchSign * head.pitch
        let dir = (x: -sin(y) * cos(p), y: sin(p), z: -cos(y) * cos(p))
        return String(format: "Blickrichtung (x, y, z): (%.2f, %.2f, %.2f). ", dir.x, dir.y, dir.z) + world.summary()
    }

    func toggleTalk() {
        if busy { return }
        if voice.listening {
            silenceTimer?.invalidate()
            let said = voice.stop().trimmingCharacters(in: .whitespaces)
            logLine("Verstanden: \"\(said)\"")
            if said.isEmpty { NSSound(named: "Basso")?.play(); show("Nichts verstanden. Ctrl+Option+Leertaste zum Sprechen."); return }
            busy = true
            NSSound(named: "Pop")?.play()
            show("„\(said)“ – ich baue …")
            let ctx = lookContext()
            Task {
                do {
                    let answer = try await claude.ask(said, context: ctx, world: world)
                    logLine("Antwort: \(answer)")
                    await MainActor.run { self.show(answer); if !answer.isEmpty { self.voice.say(answer) }; self.busy = false }
                } catch {
                    logLine("Fehler: \(error.localizedDescription)")
                    await MainActor.run { self.show(error.localizedDescription); self.voice.say(error.localizedDescription.contains("API-Schlüssel") ? "Mir fehlt noch der API-Schlüssel." : "Da ist etwas schiefgegangen."); self.busy = false }
                }
            }
        } else {
            do { try voice.start(); NSSound(named: "Tink")?.play(); show("🎙 Ich höre zu … (Sprechpause = senden)") }
            catch { logLine("Mikrofon-Fehler: \(error)"); show("Mikrofon-Fehler: \(error.localizedDescription)") }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
