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
import simd

// MARK: - PSVR-USB
final class PSVR {
    let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    var sensor: IOHIDDevice?, control: IOHIDDevice?
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    /// gyro (rad/s) und accel (Rohwerte) in Körperachsen nach SceneKit-Art: x rechts, y oben, z nach hinten
    var onSample: ((SIMD3<Double>, SIMD3<Double>, Double) -> Void)?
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
    /// Headset an + Kinomodus. Darf beliebig oft aufgerufen werden (z. B. nach Bildschirmwechsel).
    func sendCinemaMode() { command(0x17, [1, 0, 0, 0]); usleep(300_000); command(0x23, [0, 0, 0, 0]) }
    func start() {
        sendCinemaMode()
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
    let stillGyro = 0.03     // rad/s – darunter gilt der Kopf als still
    let calibSamples = 1500  // ≈ 1,5 s

    func recalibrate() {
        calibrated = false; cN = 0; cG = .zero; cA = .zero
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
        if simd_length(w) < stillGyro && accOK { stillTime += dt } else { stillTime = 0 }
        if stillTime > 1.0 { bias += (gyro - bias) * min(1, biasRate * dt) }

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
    private func publish() { let o = simd_normalize(yawOffset * q); lock.lock(); published = o; lock.unlock() }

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

    private func calibrate(_ g: SIMD3<Double>, _ a: SIMD3<Double>) {
        cN += 1; cG += g; cA += a
        cMin = simd_min(cMin, g); cMax = simd_max(cMax, g)
        if simd_reduce_max(cMax - cMin) > 0.08 {          // bewegt -> von vorn
            cN = 0; cG = .zero; cA = .zero
            cMin = SIMD3(repeating: .infinity); cMax = SIMD3(repeating: -.infinity)
            return
        }
        guard cN >= calibSamples else { return }
        let n = Double(cN)
        bias = cG / n
        let a = cA / n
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
    static let datei = baseDir.appendingPathComponent("bewegung.json")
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

// MARK: - Schnittstelle für die App (main.swift)
final class Kopfsteuerung {
    let head = Head()
    var psvr: PSVR?
    var verbunden: Bool { psvr != nil }
    var einst = BewegungsEinstellungen.laden()
    private var fovGesetzt = -1.0
    private var rDelegate: KopfRenderDelegate?

    init() {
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
            p.sendCinemaMode(); return
        }
        psvr?.stop(); psvr = nil
        if let p = PSVR() {
            psvr = p
            p.onSample = { [weak self] g, a, dt in self?.head.add(g, a, dt) }
            p.start()
            head.recalibrate()
            logLine("[Bewegung] Brille verbunden, Sensor läuft.")
        } else {
            logLine("[Bewegung] Brille nicht per USB gefunden.")
        }
    }

    func tastenRegistrieren() {
        addHotkey(kVK_ANSI_R, "zentrieren") { [weak self] in self?.head.recenter(); logLine("[Bewegung] zentriert") }
        addHotkey(kVK_ANSI_Y, "Gier umkehren") { [weak self] in self?.vorzeichen(gier: true) }
        addHotkey(kVK_ANSI_P, "Nick umkehren") { [weak self] in self?.vorzeichen(gier: false) }
        // Physische Tasten: deutsche Tastatur "+" = ANSI ], "ß" = ANSI -, "ü" = ANSI [; US-Tastatur = / - / ] / [
        addHotkey(kVK_ANSI_RightBracket, "Sichtfeld größer (+)") { [weak self] in self?.sichtfeld(+2) }
        addHotkey(kVK_ANSI_Equal, "Sichtfeld größer") { [weak self] in self?.sichtfeld(+2) }
        addHotkey(kVK_ANSI_Minus, "Sichtfeld kleiner (ß)") { [weak self] in self?.sichtfeld(-2) }
        addHotkey(kVK_ANSI_LeftBracket, "Sichtfeld kleiner (ü)") { [weak self] in self?.sichtfeld(-2) }
    }

    private func vorzeichen(gier: Bool) {
        if gier { head.yawSign *= -1; einst.yawSign = head.yawSign } else { head.pitchSign *= -1; einst.pitchSign = head.pitchSign }
        einst.speichern()
        logLine(String(format: "[Bewegung] Vorzeichen jetzt: Gier %+.0f, Nick %+.0f (≠ +1 schaltet die Neigungskorrektur ab)", einst.yawSign, einst.pitchSign))
    }

    /// Ctrl+Option + / -: Sichtfeld so einstellen, dass Gegenstände beim Kopfdrehen an ihrem Platz stehen bleiben.
    private func sichtfeld(_ d: Double) {
        einst.fov = min(110, max(20, einst.fov + d)); einst.speichern()
        logLine(String(format: "[Bewegung] Sichtfeld %.0f°", einst.fov))
    }

    /// Wird regelmäßig (aktuell 90-mal pro Sekunde) aufgerufen.
    func kameraAktualisieren(_ camera: SCNNode) {
        if rDelegate == nil { orientierungSetzen(camera) }
        if einst.fov != fovGesetzt, let c = camera.camera { c.fieldOfView = CGFloat(einst.fov); fovGesetzt = einst.fov }
    }

    fileprivate func orientierungSetzen(_ camera: SCNNode) {
        let o = head.orientation
        camera.simdOrientation = simd_quatf(ix: Float(o.imag.x), iy: Float(o.imag.y), iz: Float(o.imag.z), r: Float(o.real))
    }

    /// Einheitsvektor der Blickrichtung in Weltkoordinaten (ohne Drehung: (0, 0, -1)).
    func blickrichtung() -> (x: Double, y: Double, z: Double) {
        let d = head.lookDirection
        return (x: d.x, y: d.y, z: d.z)
    }
}
