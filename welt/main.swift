// main.swift – PSVR Welt. Zuständig: Thread „Planung“ (siehe plan/README.md). Nur Verdrahtung, keine Bereichslogik.
// Mit Claude zusammen eine 3D-Welt in der PSVR bauen.
// Kopf drehen = umschauen (Bewegung.swift). Ctrl+Option+Leertaste = sprechen (Sprache.swift).
// Claude ändert die Welt über Werkzeuge (Objekte.swift, Claude.swift). Welt in ~/psvr-kino/welt/welt.json.
// Tasten (Ctrl+Option + …): Q = beenden (Notausgang), Leertaste = Sprechen, R = zentrieren, Y/P = Richtung umkehren.
import AppKit
import SceneKit
import SpriteKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var view: SCNView!
    let world = World()
    let kopf = Kopfsteuerung()
    var gespraech: Gespraech!
    let hud = SKLabelNode(fontNamed: "Helvetica-Bold")

    static func psvrScreen() -> NSScreen? { NSScreen.screens.first { $0.localizedName.contains("HMD") || $0.localizedName.contains("SIE") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Notausgang zuerst, damit er auch dann geht, wenn später etwas schiefläuft
        addHotkey(kVK_ANSI_Q, "beenden") { NSApp.terminate(nil) }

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
        view.delegate = kopf.renderDelegate(for: world.camera)   // Orientierung im Render-Callback (Bewegung)
        view.antialiasingMode = .multisampling4X
        view.isPlaying = true
        window.contentView!.addSubview(view)
        let overlay = SKScene(size: view.bounds.size); overlay.scaleMode = .resizeFill
        hud.fontSize = 44; hud.fontColor = .white; hud.position = CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.3)
        hud.preferredMaxLayoutWidth = view.bounds.width * 0.7; hud.numberOfLines = 3
        overlay.addChild(hud); view.overlaySKScene = overlay
        kopf.stereoEinrichten(in: window.contentView!, mono: view)   // VR-3D (Bewegung), Ctrl+Opt+X wechselt zu Kino
        window.orderFrontRegardless()
        if screen == nil { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            // Box neu verbunden/umgeschaltet -> Kinomodus-Befehl erneut schicken (gegen die USB-Meldung)
            self.kopf.verbinden()
            // Brille da (auch gespiegelt als Hauptbildschirm) -> Fenster zeigen; nur ohne Brille ausblenden. Ausweg bleibt Ctrl+Opt+Q.
            if let s = AppDelegate.psvrScreen() { self.window.setFrame(s.frame, display: true); self.window.orderFrontRegardless() }
            else if self.window.styleMask.contains(.borderless) { self.window.orderOut(nil) }   // Brille weg -> Mac bleibt frei
        }

        kopf.verbinden()
        kopf.tastenRegistrieren()
        world.tastenRegistrieren(melden: { [weak self] s in self?.show(s) })   // Z, K, L, N (Objekte)
        show(kopf.verbunden ? "Kopf 2 Sekunden still halten …" : "Brille nicht per USB gefunden – Kopfsteuerung aus.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.show("Ctrl+Option+Leertaste: sprechen") }

        gespraech = Gespraech(world: world, kontext: { [unowned self] in self.lookContext() }, show: { [weak self] s in self?.show(s) })
        gespraech.starten()

        let t = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.kopf.kameraAktualisieren(self.world.camera)
        }
        RunLoop.main.add(t, forMode: .common)
    }

    func applicationWillTerminate(_ n: Notification) { kopf.beenden() }   // Box zurück in den Kinomodus

    func show(_ s: String) { hud.text = s }

    func lookContext() -> String {
        let d = kopf.blickrichtung()
        return String(format: "Blickrichtung (x, y, z): (%.2f, %.2f, %.2f). ", d.x, d.y, d.z) + world.summary()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
