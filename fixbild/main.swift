// PSVR Fixbild – zeigt den Mac-Bildschirm in der PSVR so, dass der Inhalt im Raum stehen bleibt,
// wenn du den Kopf drehst. Funktionsweise: Kinomodus der Box bleibt an; die App zeichnet den
// Mac-Bildschirm auf eine große virtuelle Fläche und verschiebt sie gegen deine Kopfbewegung
// (Gyro-Sensor der Brille, HID-Schnittstelle 4). Kein Netzwerk. Braucht Bildschirmaufnahme-Recht.
//
// Tasten (überall, Ctrl+Option + ...):  R = neu zentrieren   + / - = größer/kleiner
//   [ / ] = Bewegung schwächer/stärker   Y = Links/Rechts umkehren   P = Hoch/Runter umkehren   Q = beenden
import AppKit
import IOKit.hid
import ScreenCaptureKit
import Carbon.HIToolbox
import CoreMedia

// MARK: - PSVR-USB
final class PSVR {
    let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    var sensor: IOHIDDevice?
    var control: IOHIDDevice?
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    var onSample: ((Double, Double, Double, Double) -> Void)?   // gyro0, gyro1, gyro2 (rad/s), dt (s)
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
        command(0x17, [1, 0, 0, 0]); usleep(300_000); command(0x23, [0, 0, 0, 0])   // Brille an, Kinomodus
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
        for o in [16, 32] {                       // zwei Messungen pro Bericht
            let tick = u32(o)
            var dt = 1.0 / 1000.0
            if let l = lastTick { let d = tick &- l; if d > 0 && d < 100_000 { dt = Double(d) / 1_000_000 } }
            lastTick = tick
            let k = 0.00105                       // rad/s pro Einheit (BMI055)
            onSample?(s16(o + 4) * k, s16(o + 6) * k, s16(o + 8) * k, dt)
        }
    }
}

// MARK: - Kopfhaltung (nur Gyro, mit Bias-Kalibrierung)
final class Head {
    var yaw = 0.0, pitch = 0.0, roll = 0.0
    var bias = (0.0, 0.0, 0.0), calib = [(Double, Double, Double)]()
    var calibrated = false
    var yawSign = 1.0, pitchSign = 1.0
    func add(_ g0: Double, _ g1: Double, _ g2: Double, _ dt: Double) {
        if !calibrated {                          // erste ~2 s: Kopf still halten
            calib.append((g0, g1, g2))
            if calib.count >= 2000 {
                let n = Double(calib.count)
                bias = (calib.map{$0.0}.reduce(0,+)/n, calib.map{$0.1}.reduce(0,+)/n, calib.map{$0.2}.reduce(0,+)/n)
                calibrated = true; calib = []
            }
            return
        }
        // Rohreihenfolge laut Protokoll: (oben, rechts, vorne) -> Gier, Nick, Roll
        yaw   += (g0 - bias.0) * dt
        pitch += (g1 - bias.1) * dt
        roll  += -(g2 - bias.2) * dt
    }
    func recenter() { yaw = 0; pitch = 0; roll = 0 }
}

// MARK: - Bildschirmaufnahme
final class Capture: NSObject, SCStreamOutput {
    var stream: SCStream?
    var onFrame: ((IOSurface) -> Void)?
    func start(excluding: NSScreen?) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else { return }
        let ownApp = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])
        let cfg = SCStreamConfiguration()
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        cfg.width = Int(Double(display.width) * scale); cfg.height = Int(Double(display.height) * scale)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = true
        let s = SCStream(filter: filter, configuration: cfg, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
        try await s.startCapture()
        stream = s
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = CMSampleBufferGetImageBuffer(sb),
              let surf = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else { return }
        onFrame?(surf)
    }
}

// MARK: - Hotkeys (Carbon, keine Bedienungshilfen-Freigabe nötig)
var hotkeyActions: [UInt32: () -> Void] = [:]
func registerHotkeys(_ map: [(Int, () -> Void)]) {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
        var hk = EventHotKeyID()
        GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
        hotkeyActions[hk.id]?()
        return noErr
    }, 1, &spec, nil, nil)
    for (i, (key, action)) in map.enumerated() {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x50535652), id: UInt32(i + 1))
        RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
        hotkeyActions[UInt32(i + 1)] = action
    }
}

// MARK: - App
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let content = CALayer()
    var psvr: PSVR?
    let head = Head()
    let capture = Capture()
    var zoom = 1.0                // 1.0 = Mac-Pixel 1:1 auf dem PSVR-Bild
    var pxPerRad = 1920.0 / (50.0 * .pi / 180)   // Annahme: Kinobild ~50° breit; mit [ ] anpassbar
    var timer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        let target = AppDelegate.psvrScreen()   // nie auf einen anderen Bildschirm ausweichen
        guard let screen = target else { fail("PSVR-Bildschirm nicht gefunden. Ist die Brille per HDMI verbunden?"); return }
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
        window.setFrame(screen.frame, display: true)
        window.backgroundColor = .black
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        let root = CALayer(); root.backgroundColor = NSColor.black.cgColor
        window.contentView!.wantsLayer = true
        window.contentView!.layer = root
        content.contentsGravity = .resize
        root.addSublayer(content)
        window.orderFrontRegardless()
        // Sicherheitsnetz: Wenn die Brille kurz weg ist (z.B. beim Aufsetzen) oder abgesteckt wird,
        // darf das schwarze Fenster nie auf den Mac-Bildschirm rutschen.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.placeWindow()
        }

        guard let p = PSVR() else { fail("PSVR nicht per USB gefunden."); return }
        psvr = p
        p.onSample = { [weak self] a, b, c, dt in self?.head.add(a, b, c, dt) }
        p.start()

        capture.onFrame = { [weak self] s in self?.content.contents = s }
        Task { do { try await capture.start(excluding: screen) } catch {
            await MainActor.run { self.fail("Bildschirmaufnahme nicht erlaubt. Systemeinstellungen > Datenschutz & Sicherheit > Bildschirmaufnahme: PSVR Fixbild erlauben, dann neu starten.") } } }

        registerHotkeys([
            (kVK_ANSI_R, { [weak self] in self?.head.recenter() }),
            (kVK_ANSI_Equal, { [weak self] in self?.zoom *= 1.1 }),
            (kVK_ANSI_Minus, { [weak self] in self?.zoom /= 1.1 }),
            (kVK_ANSI_LeftBracket, { [weak self] in self?.pxPerRad /= 1.1 }),
            (kVK_ANSI_RightBracket, { [weak self] in self?.pxPerRad *= 1.1 }),
            (kVK_ANSI_Y, { [weak self] in self?.head.yawSign *= -1 }),
            (kVK_ANSI_P, { [weak self] in self?.head.pitchSign *= -1 }),
            (kVK_ANSI_Q, { NSApp.terminate(nil) }),
        ])
        timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.layout() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    static func psvrScreen() -> NSScreen? {
        NSScreen.screens.first { $0.localizedName.contains("HMD") || $0.localizedName.contains("SIE") }
    }

    func placeWindow() {
        if let s = AppDelegate.psvrScreen(), s != NSScreen.main {
            window.setFrame(s.frame, display: true)
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)          // Brille nicht da -> Fenster verstecken, Mac bleibt bedienbar
        }
    }

    func layout() {
        if window.isVisible, let s = window.screen, s == NSScreen.main || !(s.localizedName.contains("HMD") || s.localizedName.contains("SIE")) {
            window.orderOut(nil)
        }
        guard let root = window.contentView?.layer else { return }
        let scale = window.backingScaleFactor
        let mac = NSScreen.main!.frame.size
        let w = mac.width * NSScreen.main!.backingScaleFactor * zoom / scale
        let h = mac.height * NSScreen.main!.backingScaleFactor * zoom / scale
        let dx = -head.yawSign * head.yaw * pxPerRad / scale
        let dy = head.pitchSign * head.pitch * pxPerRad / scale
        CATransaction.begin(); CATransaction.setDisableActions(true)
        content.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        content.position = CGPoint(x: root.bounds.midX + dx, y: root.bounds.midY + dy)
        content.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(head.roll)))
        CATransaction.commit()
    }

    func fail(_ msg: String) {
        let a = NSAlert(); a.messageText = "PSVR Fixbild"; a.informativeText = msg; a.runModal()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
