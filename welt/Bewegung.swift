// Bewegung.swift – Zuständig: Thread „Bewegung“ (siehe plan/README.md)
// PSVR-USB (Kinomodus-Befehl, Gyro + Beschleunigungssensor), Sensor-Fusion, Kamera, Blickrichtung, Tasten R/Y/P.
//
// Was gegenüber v0.1 anders ist:
//  • Orientierung als Quaternion statt drei getrennt aufsummierter Winkel (die waren beim Kopfneigen + Drehen falsch).
//  • Neigung (Nicken/Rollen) wird ständig sanft über die Schwerkraft korrigiert -> kein Wegdriften des Horizonts.
//  • Gyro-Nullpunkt wird nachgeführt, wenn der Kopf still ist -> deutlich weniger seitliches Wegdriften (Gieren).
//    Ganz weg geht das Gieren-Driften nicht: die PSVR hat keinen Kompass und ohne Kamera keine absolute Richtung.
//  • Kalibrierung startet neu, wenn man sich währenddessen bewegt.
//  • Zentrieren (Ctrl+Option+R) setzt nur die Blickrichtung zurück, nicht die Neigung.
//  • Beim Bildschirmwechsel wird keine zweite Sensor-Verbindung mehr geöffnet (die hat die Drehung verdoppelt).
import AppKit
import IOKit.hid
import Carbon.HIToolbox
import SceneKit
import SpriteKit
import simd

// MARK: - PSVR-USB
final class PSVR {
    let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    var sensor: IOHIDDevice?, control: IOHIDDevice?
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    /// gyro (rad/s) und accel (Rohwerte) in Körperachsen nach SceneKit-Art: x rechts, y oben, z nach hinten
    var onSample: ((SIMD3<Double>, SIMD3<Double>, Double) -> Void)?
    /// Tasten der Brille (Byte 0 des Sensorberichts). Laut OpenHMD: 0x02 Lauter, 0x04 Leiser, 0x08 Mikrofon stumm.
    var onButtons: ((UInt8, UInt8) -> Void)?      // (neu, vorher)
    private var lastButtons: UInt8 = 0
    var lastTick: UInt32?
    private var running = false
    static func prop(_ d: IOHIDDevice, _ k: String) -> Int { (IOHIDDeviceGetProperty(d, k as CFString) as? NSNumber)?.intValue ?? -1 }
    init?() {
        IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x054C, kIOHIDProductIDKey: 0x09AF] as CFDictionary)
        IOHIDManagerOpen(mgr, 0)
        let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
        sensor = devs.first { PSVR.prop($0, kIOHIDMaxInputReportSizeKey) == 64 }
        control = devs.first { PSVR.prop($0, kIOHIDPrimaryUsagePageKey) == 65280 }
        if sensor == nil { IOHIDManagerClose(mgr, 0); return nil }
    }
    deinit { stop() }
    func command(_ id: UInt8, _ payload: [UInt8]) {
        guard let c = control else { return }
        var b: [UInt8] = [id, 0x00, 0xAA, UInt8(payload.count)] + payload
        if IOHIDDeviceSetReport(c, kIOHIDReportTypeOutput, CFIndex(id), &b, b.count) != kIOReturnSuccess {
            b += [UInt8](repeating: 0, count: 64 - b.count)
            _ = IOHIDDeviceSetReport(c, kIOHIDReportTypeOutput, CFIndex(id), &b, b.count)
        }
    }
    /// Headset an + Kinomodus (vr = false) bzw. VR-Modus (vr = true, Box gibt das Bild unverändert an beide Augen).
    /// Darf beliebig oft aufgerufen werden (z. B. nach Bildschirmwechsel).
    func sendMode(vr: Bool) {
        command(0x17, [1, 0, 0, 0]); usleep(300_000); command(0x23, [vr ? 1 : 0, 0, 0, 0])
        // VR-Modus: zusätzlich "VR-Tracking an" (0x11, Nutzlast 0xFFFFFF00 + 0, little endian), wie im Rust-Paket psvr.
        // Ohne diesen Befehl blieb die Brille im VR-Modus schwarz (Test 04.12.)
        if vr { usleep(100_000); command(0x11, [0x00, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0]) }
        logLine("[Bewegung] Box-Befehl: \(vr ? "VR-Modus + Tracking" : "Kinomodus")")
    }
    func start(vr: Bool) {
        sendMode(vr: vr)
        guard let s = sensor, !running else { return }
        running = true
        IOHIDDeviceOpen(s, 0)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(s, buf, 64, { ctx, _, _, _, _, r, len in
            guard let ctx = ctx, len >= 48 else { return }
            Unmanaged<PSVR>.fromOpaque(ctx).takeUnretainedValue().handle(r)
        }, ctx)
        IOHIDDeviceScheduleWithRunLoop(s, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }
    func stop() {
        guard running, let s = sensor else { return }
        running = false
        IOHIDDeviceRegisterInputReportCallback(s, buf, 64, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(s, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(s, 0)
        IOHIDManagerClose(mgr, 0)
    }
    private func handle(_ r: UnsafeMutablePointer<UInt8>) {
        func s16(_ o: Int) -> Double { Double(Int16(bitPattern: UInt16(r[o]) | UInt16(r[o + 1]) << 8)) }
        func u32(_ o: Int) -> UInt32 { UInt32(r[o]) | UInt32(r[o+1]) << 8 | UInt32(r[o+2]) << 16 | UInt32(r[o+3]) << 24 }
        if r[0] != lastButtons { let alt = lastButtons; lastButtons = r[0]; onButtons?(r[0], alt) }
        // Bericht: 2 Messungen à 16 Byte ab Offset 16 und 32: Zeit (µs, u32), Gyro 3×s16, Beschleunigung 3×s16.
        // Achsen wie bei OpenHMD: x = Wert[1], y = Wert[0], z = -Wert[2].
        for o in [16, 32] {
            let tick = u32(o)
            var dt = 1.0 / 1000.0
            if let l = lastTick { let d = tick &- l; if d > 0 && d < 100_000 { dt = Double(d) / 1_000_000 } }
            lastTick = tick
            let k = 0.00105
            let gyro = SIMD3(s16(o + 6) * k, s16(o + 4) * k, -s16(o + 8) * k)
            let acc = SIMD3(s16(o + 12), s16(o + 10), -s16(o + 14))
            onSample?(gyro, acc, dt)
        }
    }
}

// MARK: - Sensor-Fusion
final class Head {
    /// Orientierung Körper -> Welt (ohne Zentrier-Versatz)
    private(set) var q = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    private var yawOffset = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    private(set) var calibrated = false
    var bias = SIMD3<Double>(repeating: 0)
    var yawSign = 1.0, pitchSign = 1.0        // nur zur Fehlersuche; ≠ 1 schaltet die Schwerkraft-Korrektur ab
    var tiltCorrection = true
    var onStatus: ((String) -> Void)?
    private let lock = NSLock()                   // Render-Thread liest, Haupt-Thread schreibt
    private var published = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)

    // Kalibrierung
    private var cN = 0, cG = SIMD3<Double>(repeating: 0), cA = SIMD3<Double>(repeating: 0)
    private var cMin = SIMD3<Double>(repeating: .infinity), cMax = SIMD3<Double>(repeating: -.infinity)
    private var gNorm = 1.0                       // Betrag der Schwerkraft in Rohwerten
    private var upWorld = SIMD3<Double>(0, 1, 0)  // Schwerkraft-"oben" in Weltachsen
    private var stillTime = 0.0

    // Stärke der Korrekturen
    let kTilt = 0.5          // 1/s – wie schnell die Neigung zur Schwerkraft gezogen wird
    let biasRate = 0.5       // 1/s – Nachführung des Gyro-Nullpunkts bei Stillstand
    let stillGyro = 0.06     // rad/s – darunter gilt der Kopf als (fast) still – mit Brille auf dem Kopf nie ganz 0
    /// Zuletzt gut gemessener Nullpunkt (aus bewegung.json), Ersatz wenn der Kopf beim Start nicht still ist
    var gespeicherterNullpunkt: SIMD3<Double>?
    let calibSamples = 1500  // ≈ 1,5 s
    let maxBias = 0.03       // rad/s – mehr Gyro-Nullpunkt ist bei der PSVR unrealistisch
    /// true = Nullpunkt wurde gemessen, als die Brille wirklich ruhig lag (nur solche Werte werden gespeichert)
    private(set) var biasSicher = false
    let ruheSpanne = 0.025   // rad/s – so wenig darf das Gyro schwanken, damit "liegt ruhig" gilt (Kopf schafft das nie)
    let ruheFenster = 2000   // ≈ 2 s
    private var rN = 0, rSum = SIMD3<Double>(repeating: 0)
    private var rMin = SIMD3<Double>(repeating: .infinity), rMax = SIMD3<Double>(repeating: -.infinity)
    var onNullpunkt: (() -> Void)?

    /// Liegt die Brille ~2 s wirklich ruhig (z. B. auf dem Tisch), wird daraus der echte Nullpunkt gemessen.
    private func ruheMessen(_ g: SIMD3<Double>) {
        rN += 1; rSum += g; rMin = simd_min(rMin, g); rMax = simd_max(rMax, g)
        if simd_reduce_max(rMax - rMin) > ruheSpanne {   // bewegt -> Fenster neu beginnen
            rN = 0; rSum = .zero; rMin = SIMD3(repeating: .infinity); rMax = SIMD3(repeating: -.infinity); return
        }
        guard rN >= ruheFenster else { return }
        let neu = rSum / Double(rN)
        rN = 0; rSum = .zero; rMin = SIMD3(repeating: .infinity); rMax = SIMD3(repeating: -.infinity)
        guard simd_length(neu) < maxBias else { return }
        let alt = bias
        bias = neu; biasSicher = true
        if simd_length(neu - alt) > 0.001 {
            logLine(String(format: "[Bewegung] Brille liegt ruhig: Nullpunkt neu gemessen (%.4f, %.4f, %.4f), vorher (%.4f, %.4f, %.4f)",
                           neu.x, neu.y, neu.z, alt.x, alt.y, alt.z))
            onNullpunkt?()
        }
    }

    func recalibrate() {
        calibrated = false; calibTotal = 0; cN = 0; cG = .zero; cA = .zero
        cMin = SIMD3(repeating: .infinity); cMax = SIMD3(repeating: -.infinity)
        onStatus?("Kopf kurz still halten …")
    }

    func add(_ gyroIn: SIMD3<Double>, _ acc: SIMD3<Double>, _ dt: Double) {
        let gyro = SIMD3(gyroIn.x * pitchSign, gyroIn.y * yawSign, gyroIn.z)
        if !calibrated { calibrate(gyro, acc); return }
        diagnose(gyro - bias, dt)

        var w = gyro - bias
        let aLen = simd_length(acc)
        let accOK = aLen > 0 && abs(aLen - gNorm) < 0.1 * gNorm   // keine starke Eigenbeschleunigung

        // Gyro-Nullpunkt nachführen, wenn der Kopf ruhig ist (wirkt v. a. gegen seitliches Driften)
        // Früher: Nullpunkt bei "fast still" (< 0,06 rad/s) nachgeführt. Das hat langsame Kopfdrehungen als
        // Nullpunkt gelernt und so das Driften verursacht. Jetzt nur noch, wenn die Brille wirklich ruhig liegt.
        ruheMessen(gyro)

        // Neigung sanft zur Schwerkraft ziehen (Mahony, nur P-Anteil)
        if tiltCorrection && accOK && yawSign == 1 && pitchSign == 1 {
            let measured = acc / aLen
            let expected = q.inverse.act(upWorld)
            w += kTilt * simd_cross(measured, expected)
        }

        // Quaternion integrieren (Drehrate in Körperachsen)
        let angle = simd_length(w) * dt
        if angle > 0 { q = simd_normalize(q * simd_quatd(angle: angle, axis: w / simd_length(w))) }
        publish()
    }
    /// Zusätzliche Drehung des Körpers in der Welt (Tasten Q/E bzw. Pfeile), wirkt wie sich auf der Stelle umdrehen.
    private(set) var koerperGier = 0.0
    func drehen(_ winkel: Double) { koerperGier += winkel; publish() }
    private func publish() {
        let o = simd_normalize(simd_quatd(angle: koerperGier, axis: SIMD3(0, 1, 0)) * yawOffset * q)
        lock.lock(); published = o; lock.unlock()
    }

    // Achsen-Test: meldet ins Protokoll, um welche Körperachse sich der Kopf gerade deutlich gedreht hat.
    // Erwartung: links drehen = +y, nach oben schauen = +x, Kopf nach links neigen = +z.
    private var diagSum = SIMD3<Double>(repeating: 0), diagT = 0.0
    private func diagnose(_ w: SIMD3<Double>, _ dt: Double) {
        diagSum += w * dt; diagT += dt
        guard diagT >= 0.5 else { return }
        let a = simd_abs(diagSum), m = simd_reduce_max(a)
        if m > 0.35 {   // mehr als ~20° in einer halben Sekunde
            let i = a.x == m ? 0 : (a.y == m ? 1 : 2)
            let name = ["x (Nicken, + = hoch)", "y (Gieren, + = links)", "z (Rollen, + = nach links neigen)"][i]
            logLine(String(format: "[Bewegung] Achsentest: %.0f° um %@", diagSum[i] * 180 / .pi, name))
        }
        diagSum = .zero; diagT = 0
    }

    private var calibTotal = 0
    private func calibrate(_ g: SIMD3<Double>, _ a: SIMD3<Double>) {
        cN += 1; cG += g; cA += a; calibTotal += 1
        cMin = simd_min(cMin, g); cMax = simd_max(cMax, g)
        // Spätestens nach ~2,5 s starten, auch wenn der Kopf nie ganz still war (Brille auf dem Kopf).
        // Dann Nullpunkt 0 annehmen; die Stillstands-Nachführung korrigiert ihn später.
        let notfall = calibTotal >= 2500
        if !notfall && simd_reduce_max(cMax - cMin) > 0.15 {   // deutlich bewegt -> von vorn
            cN = 0; cG = .zero; cA = .zero
            cMin = SIMD3(repeating: .infinity); cMax = SIMD3(repeating: -.infinity)
            return
        }
        guard cN >= calibSamples || notfall else { return }
        let n = Double(max(cN, 1))
        let ruhig = simd_reduce_max(cMax - cMin) < ruheSpanne
        if ruhig {
            bias = cG / n; biasSicher = true            // Brille lag still: echte Messung
        } else if let g = gespeicherterNullpunkt {
            bias = g; biasSicher = false                // auf dem Kopf gemessen wäre ungenau -> gespeicherten nehmen
            logLine("[Bewegung] Kopf nicht ganz ruhig – nehme gespeicherten Nullpunkt")
        } else {
            bias = notfall ? .zero : cG / n; biasSicher = false
        }
        // Ein echter Gyro-Nullpunkt liegt bei ~0,005 rad/s. Größer = Kopf hat sich gleichmäßig bewegt -> verwerfen.
        if simd_length(bias) > maxBias { logLine(String(format: "[Bewegung] Nullpunkt %.3f rad/s unplausibel, nehme gespeicherten", simd_length(bias))); bias = gespeicherterNullpunkt ?? .zero }
        if notfall { logLine("[Bewegung] Kopf nicht still – starte ohne Feinkalibrierung") }
        calibTotal = 0
        let a = simd_length(cA) > 0 ? cA / n : SIMD3(0, gNorm, 0)
        gNorm = max(simd_length(a), 1)
        let up = a / gNorm
        // Erwartung: ruhig & gerade gehalten zeigt die Beschleunigung nach +y. Dann Horizont daraus ableiten,
        // sonst (unerwartete Achsen) die Haltung beim Kalibrieren als "gerade" nehmen.
        if up.y > 0.7 {
            q = simd_quatd(from: up, to: SIMD3(0, 1, 0)); upWorld = SIMD3(0, 1, 0)
        } else {
            q = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1); upWorld = up
        }
        yawOffset = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        calibrated = true
        logLine(String(format: "[Bewegung] Kopf kalibriert: Gyro-Nullpunkt (%.4f, %.4f, %.4f) rad/s, Schwerkraft roh (%.0f, %.0f, %.0f)",
                       bias.x, bias.y, bias.z, a.x, a.y, a.z))
        onStatus?("Kopf bereit.")
        recenter()
    }

    /// Ctrl+Option+R: aktuelle Blickrichtung wird "vorn". Neigung bleibt (kommt von der Schwerkraft).
    func recenter() {
        let f = q.act(SIMD3(0, 0, -1))
        let yaw = atan2(-f.x, -f.z)
        yawOffset = simd_quatd(angle: -yaw, axis: SIMD3(0, 1, 0))
        publish()
    }

    var orientation: simd_quatd { lock.lock(); defer { lock.unlock() }; return published }

    /// Blickrichtung in Weltachsen (für Claude-Kontext)
    var lookDirection: SIMD3<Double> { orientation.act(SIMD3(0, 0, -1)) }
}

// MARK: - Einstellungen (~/psvr-kino/welt/bewegung.json)
struct BewegungsEinstellungen: Codable {
    var fov = 40.0        // senkrechtes Sichtfeld in Grad; muss zur Bildgröße im Kinomodus passen
    var yawSign = 1.0
    var pitchSign = 1.0
    var stereo = true     // VR-Modus mit echtem 3D (Ctrl+Opt+X schaltet um)
    var nullpunkt: [Double]? = nil   // zuletzt gemessener Gyro-Nullpunkt (rad/s)
    static let datei = baseDir.appendingPathComponent("bewegung.json")
    init() {}
    init(from d: Decoder) throws {           // fehlende Schlüssel -> Standardwert
        let c = try d.container(keyedBy: CodingKeys.self)
        fov = (try? c.decode(Double.self, forKey: .fov)) ?? 40
        yawSign = (try? c.decode(Double.self, forKey: .yawSign)) ?? 1
        pitchSign = (try? c.decode(Double.self, forKey: .pitchSign)) ?? 1
        stereo = (try? c.decode(Bool.self, forKey: .stereo)) ?? true
        nullpunkt = try? c.decode([Double].self, forKey: .nullpunkt)
    }
    static func laden() -> BewegungsEinstellungen {
        guard let d = try? Data(contentsOf: datei), let e = try? JSONDecoder().decode(BewegungsEinstellungen.self, from: d) else { return BewegungsEinstellungen() }
        return e
    }
    func speichern() {
        let enc = JSONEncoder(); enc.outputFormatting = .prettyPrinted
        try? enc.encode(self).write(to: BewegungsEinstellungen.datei)
    }
}

/// Setzt die Kamera direkt vor jedem Bild (weniger Verzögerung als ein eigener Timer).
final class KopfRenderDelegate: NSObject, SCNSceneRendererDelegate {
    weak var kopf: Kopfsteuerung?
    let camera: SCNNode
    init(kopf: Kopfsteuerung, camera: SCNNode) { self.kopf = kopf; self.camera = camera }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) { kopf?.orientierungSetzen(camera) }
}

/// Kennung der Lauf-Tasten (W/A/S/D ohne Ctrl+Option), damit sie nicht mit Kern.swift-Tasten verwechselt werden.
fileprivate let laufSignatur = OSType(0x4C415546)   // "LAUF"

// MARK: - Schnittstelle für die App (main.swift)
final class Kopfsteuerung {
    let head = Head()
    var psvr: PSVR?
    var verbunden: Bool { psvr != nil }
    var einst = BewegungsEinstellungen.laden()
    private var fovGesetzt = -1.0
    private var rDelegate: KopfRenderDelegate?
    private(set) var stereoAnsicht: StereoAnsicht?
    private weak var monoAnsicht: SCNView?
    private var hudEbene: SKScene?
    private var hudKamera: SKCameraNode?
    private var signalQuellen: [DispatchSourceSignal] = []
    // Laufen mit W/A/S/D (nur im VR-Modus, dann sind diese Tasten systemweit belegt)
    fileprivate var laufTasten = Set<UInt32>()
    private var laufRefs: [EventHotKeyRef] = []
    private var laufHandler: EventHandlerRef?
    private var letzteLaufZeit = CACurrentMediaTime()
    let laufTempo = 1.4       // m/s, normales Gehtempo
    let drehTempo = 30.0      // Grad pro Sekunde beim Gedrückthalten von Q/E
    /// true, wenn gerade der VR-Modus (Stereo) läuft
    var vrAktiv: Bool { stereoAnsicht?.aktiv ?? false }

    init() {
        NotificationCenter.default.addObserver(forName: Notification.Name("welt.zentrieren"), object: nil, queue: .main) { [weak self] _ in
            self?.zentrieren("Sprache")
        }
        if let n = einst.nullpunkt, n.count == 3 { head.gespeicherterNullpunkt = SIMD3(n[0], n[1], n[2]) }
        head.onNullpunkt = { [weak self] in DispatchQueue.main.async { self?.nullpunktMerken() } }
        head.yawSign = einst.yawSign; head.pitchSign = einst.pitchSign
        logLine(String(format: "[Bewegung] Einstellungen: Sichtfeld %.0f°, Gier %+.0f, Nick %+.0f", einst.fov, einst.yawSign, einst.pitchSign))
    }

    /// Für main.swift: `view.delegate = kopf.renderDelegate(for: world.camera)`. Die Kopfsteuerung hält den Delegate selbst fest.
    func renderDelegate(for camera: SCNNode) -> SCNSceneRendererDelegate {
        let d = KopfRenderDelegate(kopf: self, camera: camera); rDelegate = d; return d
    }

    /// Brille suchen, Kinomodus-Befehl schicken, Sensor starten. Wird beim Start und bei jedem Bildschirmwechsel aufgerufen.
    /// Besteht schon eine Verbindung, wird nur der Kinomodus-Befehl erneut geschickt (keine zweite Sensor-Verbindung).
    func verbinden() {
        if let p = psvr, let s = p.sensor, PSVR.prop(s, kIOHIDMaxInputReportSizeKey) == 64 {
            p.sendMode(vr: vrAktiv); return
        }
        psvr?.stop(); psvr = nil
        if let p = PSVR() {
            psvr = p
            p.onSample = { [weak self] g, a, dt in self?.head.add(g, a, dt) }
            p.onButtons = { [weak self] neu, alt in
                logLine(String(format: "[Bewegung] Brillen-Tasten: 0x%02X (vorher 0x%02X)", neu, alt))
                if neu & 0x08 != 0 && alt & 0x08 == 0 { self?.zentrieren("Mikrofon-Taste") }
            }
            p.start(vr: einst.stereo && stereoAnsicht != nil)
            head.recalibrate()
            logLine("[Bewegung] Brille verbunden, Sensor läuft.")
        } else {
            logLine("[Bewegung] Brille nicht per USB gefunden.")
        }
    }

    func tastenRegistrieren() {
        addHotkey(kVK_ANSI_R, "zentrieren") { [weak self] in self?.zentrieren("Ctrl+Opt+R") }
        addHotkey(kVK_ANSI_X, "VR-3D / Kino umschalten") { [weak self] in
            guard let self = self else { return }
            self.einst.stereo = !self.vrAktiv; self.einst.speichern(); self.modusSetzen(vr: self.einst.stereo)
        }
        addHotkey(kVK_ANSI_Y, "Gier umkehren") { [weak self] in self?.vorzeichen(gier: true) }
        addHotkey(kVK_ANSI_P, "Nick umkehren") { [weak self] in self?.vorzeichen(gier: false) }
        // Physische Tasten: deutsche Tastatur "+" = ANSI ], "ß" = ANSI -, "ü" = ANSI [; US-Tastatur = / - / ] / [
        addHotkey(kVK_ANSI_RightBracket, "Sichtfeld größer (+)") { [weak self] in self?.sichtfeld(+2) }
        addHotkey(kVK_ANSI_Equal, "Sichtfeld größer") { [weak self] in self?.sichtfeld(+2) }
        addHotkey(kVK_ANSI_Minus, "Sichtfeld kleiner (ß)") { [weak self] in self?.sichtfeld(-2) }
        addHotkey(kVK_ANSI_LeftBracket, "Sichtfeld kleiner (ü)") { [weak self] in self?.sichtfeld(-2) }
    }

    /// Aktuellen Gyro-Nullpunkt in bewegung.json merken (nur plausible Werte).
    func nullpunktMerken() {
        guard head.calibrated, head.biasSicher, simd_length(head.bias) > 0, simd_length(head.bias) < head.maxBias else { return }
        einst.nullpunkt = [head.bias.x, head.bias.y, head.bias.z]; einst.speichern()
        head.gespeicherterNullpunkt = head.bias
    }

    func zentrieren(_ quelle: String) { head.recenter(); logLine("[Bewegung] zentriert (\(quelle))") }

    private func vorzeichen(gier: Bool) {
        if gier { head.yawSign *= -1; einst.yawSign = head.yawSign } else { head.pitchSign *= -1; einst.pitchSign = head.pitchSign }
        einst.speichern()
        logLine(String(format: "[Bewegung] Vorzeichen jetzt: Gier %+.0f, Nick %+.0f (≠ +1 schaltet die Neigungskorrektur ab)", einst.yawSign, einst.pitchSign))
    }

    /// Ctrl+Option + / -: Sichtfeld so einstellen, dass Gegenstände beim Kopfdrehen an ihrem Platz stehen bleiben.
    private func sichtfeld(_ d: Double) {
        if let st = stereoAnsicht, st.aktiv {
            st.einst.sichtfeld = min(130, max(60, st.einst.sichtfeld + d)); st.einst.speichern(); st.kameras()
            logLine(String(format: "[Bewegung] Stereo-Sichtfeld %.1f°", st.einst.sichtfeld)); return
        }
        einst.fov = min(110, max(20, einst.fov + d)); einst.speichern()
        logLine(String(format: "[Bewegung] Sichtfeld %.0f°", einst.fov))
    }

    /// Für main.swift: einmal nach dem Einrichten von SCNView und HUD aufrufen, vor `verbinden()`.
    /// Legt die Stereo-Ansicht über die Mono-Ansicht und schaltet gleich in den gespeicherten Modus (Standard: VR-3D).
    func stereoEinrichten(in container: NSView, mono: SCNView) {
        guard let scene = mono.scene, let kopfKnoten = mono.pointOfView,
              let st = StereoAnsicht(frame: container.bounds, kopf: self, kopfKnoten: kopfKnoten, scene: scene) else {
            logLine("[Bewegung] Stereo nicht verfügbar (kein Metal?) – bleibe im Kinomodus."); return
        }
        container.addSubview(st, positioned: .above, relativeTo: mono)
        stereoAnsicht = st; monoAnsicht = mono; hudEbene = mono.overlaySKScene
        signaleAbfangen()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.nullpunktMerken() }
        modusSetzen(vr: einst.stereo, befehl: psvr != nil)   // ohne Verbindung schickt verbinden() den Befehl
    }

    /// VR-Modus (echtes 3D) oder Kinomodus (flache Leinwand) einschalten.
    func modusSetzen(vr: Bool, befehl: Bool = true) {
        guard let st = stereoAnsicht else { return }
        if befehl { psvr?.sendMode(vr: vr) }
        let ov = hudEbene
        if vr {
            monoAnsicht?.overlaySKScene = nil
            // NICHT .aspectFit: SceneKit beschneidet dann das ganze 3D-Augenbild auf einen 16:9-Streifen
            // (schwarze gerade Ränder oben/unten). .aspectFill füllt das hohe Augenbild ganz aus.
            ov?.scaleMode = .aspectFill; st.overlay = ov
            // Text im VR-Modus verkleinern und in die Bildmitte holen: Das Augenbild ist größer als der sichtbare
            // Bereich (rand), sonst wird der Text an den Seiten abgeschnitten und ist zu groß zum Lesen.
            if let ov = ov {
                let cam = hudKamera ?? SKCameraNode(); hudKamera = cam
                if cam.parent == nil { ov.addChild(cam) }
                cam.position = CGPoint(x: ov.size.width / 2, y: ov.size.height / 2)
                cam.setScale(CGFloat(max(1.0, st.einst.rand) * 1.4 * 2.0))   // ×2: gleich große Schrift wie vorher bei aspectFit
                ov.camera = cam
            }
        } else {
            ov?.camera = nil; hudKamera?.removeFromParent()
            st.overlay = nil; ov?.scaleMode = .resizeFill
            monoAnsicht?.overlaySKScene = ov
        }
        st.aktiv = vr
        monoAnsicht?.isHidden = vr; monoAnsicht?.isPlaying = !vr
        mauszeigerParken(vr)
        laufenAktivieren(vr)
        logLine("[Bewegung] Modus: \(vr ? "VR (Stereo-3D)" : "Kino (flach)")")
    }

    /// Im VR-Modus den Mauszeiger in die rechte untere Ecke schieben: Dort liegt er im schwarzen Bereich außerhalb
    /// der Linse und ist nicht mehr nur in einem Auge zu sehen. Bewegt man die Maus, taucht er wieder auf.
    private var mausTimer: Timer?
    private func mauszeigerParken(_ an: Bool) {
        mausTimer?.invalidate(); mausTimer = nil
        guard an else { return }
        let park = {
            guard let s = NSScreen.screens.first(where: { $0.localizedName.contains("HMD") || $0.localizedName.contains("SIE") }) else { return }
            // CG-Koordinaten: Ursprung oben links des Hauptbildschirms
            let f = s.frame, h = NSScreen.screens.first?.frame.height ?? f.height
            CGWarpMouseCursorPosition(CGPoint(x: f.maxX - 2, y: h - f.minY - 2))
        }
        park()
        // Nach 5 s ohne Mausbewegung wieder parken
        var letzte = NSEvent.mouseLocation, ruhe = 0
        mausTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            let p = NSEvent.mouseLocation
            if p == letzte { ruhe += 1 } else { ruhe = 0; letzte = p }
            if ruhe == 5 { park(); letzte = NSEvent.mouseLocation }
        }
    }

    /// W/A/S/D (ohne Zusatztaste) als globale Tasten mit Drücken/Loslassen. Nur im VR-Modus, weil man solange
    /// in anderen Programmen kein w/a/s/d tippen kann.
    private func laufenAktivieren(_ an: Bool) {
        if !an {
            laufRefs.forEach { UnregisterEventHotKey($0) }; laufRefs = []; laufTasten = []
            return
        }
        guard laufRefs.isEmpty else { return }
        if laufHandler == nil {
            var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                         EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            InstallEventHandler(GetApplicationEventTarget(), { _, ev, ud in
                var hk = EventHotKeyID()
                GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hk)
                guard hk.signature == laufSignatur, let ud = ud else { return OSStatus(eventNotHandledErr) }
                let k = Unmanaged<Kopfsteuerung>.fromOpaque(ud).takeUnretainedValue()
                if GetEventKind(ev) == UInt32(kEventHotKeyPressed) {
                    k.laufTasten.insert(hk.id)
                    // Kurz tippen = 1°, gedrückt halten = weiterdrehen (siehe laufen())
                    if hk.id == UInt32(kVK_ANSI_Q) || hk.id == UInt32(kVK_LeftArrow) { k.head.drehen(.pi / 180) }
                    if hk.id == UInt32(kVK_ANSI_E) || hk.id == UInt32(kVK_RightArrow) { k.head.drehen(-.pi / 180) }
                } else { k.laufTasten.remove(hk.id) }
                return noErr
            }, 2, &specs, Unmanaged.passUnretained(self).toOpaque(), &laufHandler)
        }
        for key in [kVK_ANSI_W, kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_Q, kVK_ANSI_E, kVK_LeftArrow, kVK_RightArrow] {
            var ref: EventHotKeyRef?
            let st = RegisterEventHotKey(UInt32(key), 0, EventHotKeyID(signature: laufSignatur, id: UInt32(key)), GetApplicationEventTarget(), 0, &ref)
            if let r = ref { laufRefs.append(r) }
            if st != noErr { logLine("[Bewegung] Lauf-Taste \(key) nicht registriert: \(st)") }
        }
        logLine("[Bewegung] Laufen mit W/A/S/D, Drehen mit Q/E bzw. Pfeiltasten (1°, halten = 30°/s) an")
    }

    /// Kamera je nach gedrückten Lauf-Tasten verschieben, in Blickrichtung, aber immer waagerecht.
    private func laufen(_ camera: SCNNode) {
        let jetzt = CACurrentMediaTime(); let dt = min(0.1, jetzt - letzteLaufZeit); letzteLaufZeit = jetzt
        guard !laufTasten.isEmpty else { return }
        let links = laufTasten.contains(UInt32(kVK_ANSI_Q)) || laufTasten.contains(UInt32(kVK_LeftArrow))
        let rechts = laufTasten.contains(UInt32(kVK_ANSI_E)) || laufTasten.contains(UInt32(kVK_RightArrow))
        if links != rechts { head.drehen((links ? 1 : -1) * drehTempo * .pi / 180 * dt) }
        var f = head.lookDirection; f.y = 0
        guard simd_length(f) > 0.01 else { return }
        f = simd_normalize(f)
        let r = SIMD3(-f.z, 0, f.x)
        var v = SIMD3<Double>(repeating: 0)
        if laufTasten.contains(UInt32(kVK_ANSI_W)) { v += f }
        if laufTasten.contains(UInt32(kVK_ANSI_S)) { v -= f }
        if laufTasten.contains(UInt32(kVK_ANSI_D)) { v += r }
        if laufTasten.contains(UInt32(kVK_ANSI_A)) { v -= r }
        guard simd_length(v) > 0 else { return }
        let d = simd_normalize(v) * laufTempo * dt
        camera.simdPosition += SIMD3<Float>(Float(d.x), 0, Float(d.z))
    }

    /// Beim Beenden: Box zurück in den Kinomodus, sonst sieht man in der Brille nur Bildsalat.
    func beenden() {
        nullpunktMerken()
        guard let p = psvr else { return }
        p.sendMode(vr: false)
        logLine("[Bewegung] beendet, Box im Kinomodus")
    }

    /// Auch bei `pkill` (SIGTERM, z. B. durch bauen.sh) und Ctrl+C die Box zurückschalten.
    private func signaleAbfangen() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in self?.beenden(); exit(0) }
            src.resume(); signalQuellen.append(src)
        }
    }

    /// Wird regelmäßig (aktuell 90-mal pro Sekunde) aufgerufen.
    func kameraAktualisieren(_ camera: SCNNode) {
        if rDelegate == nil && !vrAktiv { orientierungSetzen(camera) }
        if einst.fov != fovGesetzt, let c = camera.camera { c.fieldOfView = CGFloat(einst.fov); fovGesetzt = einst.fov }
    }

    func orientierungSetzen(_ camera: SCNNode) {
        if vrAktiv && Thread.isMainThread { laufen(camera) }
        let o = head.orientation
        camera.simdOrientation = simd_quatf(ix: Float(o.imag.x), iy: Float(o.imag.y), iz: Float(o.imag.z), r: Float(o.real))
    }

    /// Einheitsvektor der Blickrichtung in Weltkoordinaten (ohne Drehung: (0, 0, -1)).
    func blickrichtung() -> (x: Double, y: Double, z: Double) {
        let d = head.lookDirection
        return (x: d.x, y: d.y, z: d.z)
    }
}
