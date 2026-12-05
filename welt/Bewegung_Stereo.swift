// Bewegung_Stereo.swift – Zuständig: Thread „Bewegung“ (siehe plan/README.md)
// Echtes Stereo-3D für die PSVR im VR-Modus der Box: zwei Augen-Kameras am Kopf-Knoten, jede rendert in eine
// eigene Textur, danach Linsenentzerrung (Tonnenverzerrung + Farbsaum-Ausgleich) nebeneinander auf 1920×1080.
// Linsenwerte wie OpenHMD (psvr.c): Bildschirm 0,126 × 0,071 m, Linsenabstand 0,0631 m, Linsenhöhe 0,03949 m,
// Verzerrung (0,75239515, -0,84751135, 0,42455423, 0,66200039), Farbsaum (0,98 / 1,0 / 1,02), Sichtfeld 103,57° senkrecht.
// Alles in ~/psvr-kino/welt/stereo.json einstellbar. Shader wird zur Laufzeit übersetzt (kein Metal-Compiler nötig).
import AppKit
import SceneKit
import SpriteKit
import Metal
import MetalKit
import simd
import ImageIO

// MARK: - Einstellungen (~/psvr-kino/welt/stereo.json)
struct StereoEinstellungen: Codable {
    var augenabstand = 0.063                 // m
    var sichtfeld = 103.57                   // Grad, senkrecht, pro Auge
    var verzerrung = [0.75239515, -0.84751135, 0.42455423, 0.66200039]
    var farbsaum = [0.98, 1.0, 1.02]
    var linseHoehe = 0.03949                 // m von unten
    var linsenAbstand = 0.0630999878         // m
    var ueberabtastung = 1.3                 // Augen-Textur größer rendern = schärfer in der Mitte
    var bildrate = 60
    var rand = 1.6                           // Augenbild so viel größer rechnen, dass die Linse am Rand nicht ins Schwarze greift

    static let datei = baseDir.appendingPathComponent("stereo.json")
    init() {}
    init(from d: Decoder) throws {           // fehlende Schlüssel -> Standardwert
        let c = try d.container(keyedBy: CodingKeys.self); let s = StereoEinstellungen()
        augenabstand = (try? c.decode(Double.self, forKey: .augenabstand)) ?? s.augenabstand
        sichtfeld = (try? c.decode(Double.self, forKey: .sichtfeld)) ?? s.sichtfeld
        verzerrung = (try? c.decode([Double].self, forKey: .verzerrung)).flatMap { $0.count == 4 ? $0 : nil } ?? s.verzerrung
        farbsaum = (try? c.decode([Double].self, forKey: .farbsaum)).flatMap { $0.count == 3 ? $0 : nil } ?? s.farbsaum
        linseHoehe = (try? c.decode(Double.self, forKey: .linseHoehe)) ?? s.linseHoehe
        linsenAbstand = (try? c.decode(Double.self, forKey: .linsenAbstand)) ?? s.linsenAbstand
        ueberabtastung = (try? c.decode(Double.self, forKey: .ueberabtastung)) ?? s.ueberabtastung
        bildrate = (try? c.decode(Int.self, forKey: .bildrate)) ?? s.bildrate
        rand = (try? c.decode(Double.self, forKey: .rand)) ?? s.rand
    }
    static func laden() -> StereoEinstellungen {
        guard let d = try? Data(contentsOf: datei), let e = try? JSONDecoder().decode(StereoEinstellungen.self, from: d) else {
            let e = StereoEinstellungen(); e.speichern(); return e
        }
        return e
    }
    func speichern() {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(self).write(to: StereoEinstellungen.datei)
    }
}

private let shaderQuelle = """
#include <metal_stdlib>
using namespace metal;
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vs(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o; o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0); o.uv = p; return o;   // uv: 0..1, y nach oben (wie OpenHMD/GL)
}
struct Linse { float4 k; float4 aberr; float2 viewportScale; float2 lensCenter; float warpScale; float pad[3]; };
fragment float4 fs(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], constant Linse& L [[buffer(0)]]) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);   // ganz außen Randfarbe statt Schwarz
    float2 r = (in.uv * L.viewportScale - L.lensCenter) / L.warpScale;
    float m = length(r);
    float2 d = r * (L.k.w + L.k.z * m + L.k.y * m * m + L.k.x * m * m * m) * L.warpScale;
    float2 tr = (L.lensCenter + L.aberr.x * d) / L.viewportScale;
    float2 tg = (L.lensCenter + L.aberr.y * d) / L.viewportScale;
    float2 tb = (L.lensCenter + L.aberr.z * d) / L.viewportScale;
    float k = L.pad[0];   // Rand-Faktor: Textur deckt k-mal so viel ab wie das Halbbild
    tr = 0.5 + (tr - 0.5) / k; tg = 0.5 + (tg - 0.5) / k; tb = 0.5 + (tb - 0.5) / k;
    float R = tex.sample(s, float2(tr.x, 1.0 - tr.y)).r;
    float G = tex.sample(s, float2(tg.x, 1.0 - tg.y)).g;
    float B = tex.sample(s, float2(tb.x, 1.0 - tb.y)).b;
    return float4(R, G, B, 1.0);
}
"""

private struct LinsenParameter {
    var k: SIMD4<Float>; var aberr: SIMD4<Float>; var viewportScale: SIMD2<Float>; var lensCenter: SIMD2<Float>
    var warpScale: Float; var pad: (Float, Float, Float) = (0, 0, 0)
}

/// Vollbild-Ansicht für den VR-Modus. Wird über die Mono-SCNView gelegt und nur im VR-Modus gezeigt.
final class StereoAnsicht: MTKView, MTKViewDelegate {
    let kopf: Kopfsteuerung
    let kopfKnoten: SCNNode
    var einst = StereoEinstellungen.laden()
    private let renderer: SCNRenderer
    private let queue: MTLCommandQueue
    private var pipeline: MTLRenderPipelineState?
    private var augenTex: [MTLTexture] = [], tiefeTex: MTLTexture?
    private let links = SCNNode(), rechts = SCNNode()
    private var bilder = 0, letzteMeldung = CACurrentMediaTime()

    init?(frame: NSRect, kopf: Kopfsteuerung, kopfKnoten: SCNNode, scene: SCNScene) {
        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return nil }
        self.kopf = kopf; self.kopfKnoten = kopfKnoten; queue = q
        renderer = SCNRenderer(device: dev, options: nil)
        renderer.scene = scene
        super.init(frame: frame, device: dev)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        autoresizingMask = [.width, .height]
        isPaused = true; isHidden = true; enableSetNeedsDisplay = false
        delegate = self
        do {
            let lib = try dev.makeLibrary(source: shaderQuelle, options: nil)
            let pd = MTLRenderPipelineDescriptor()
            pd.vertexFunction = lib.makeFunction(name: "vs"); pd.fragmentFunction = lib.makeFunction(name: "fs")
            pd.colorAttachments[0].pixelFormat = colorPixelFormat
            pipeline = try dev.makeRenderPipelineState(descriptor: pd)
        } catch { logLine("[Bewegung] Stereo-Shader-Fehler: \(error)") }
        kameras()
    }
    required init(coder: NSCoder) { fatalError() }

    /// Augen-Kameras (neu) anlegen – nach Änderung von Augenabstand/Sichtfeld aufrufen.
    func kameras() {
        let vorlage = kopfKnoten.camera
        for (n, x) in [(links, -einst.augenabstand / 2), (rechts, einst.augenabstand / 2)] {
            let c = SCNCamera()
            c.zNear = vorlage?.zNear ?? 0.05; c.zFar = vorlage?.zFar ?? 200
            let k = max(1.0, einst.rand)
            c.fieldOfView = CGFloat(2 * atan(k * tan(einst.sichtfeld * .pi / 360)) * 180 / .pi); c.projectionDirection = .vertical
            n.camera = c; n.position = SCNVector3(x, 0, 0)
            if n.parent !== kopfKnoten { n.removeFromParentNode(); kopfKnoten.addChildNode(n) }
        }
        augenTex = []   // werden in passender Größe neu erzeugt
    }

    var aktiv: Bool = false {
        didSet {
            isHidden = !aktiv; isPaused = !aktiv
            preferredFramesPerSecond = einst.bildrate
            if aktiv { bilder = 0; letzteMeldung = CACurrentMediaTime() }
        }
    }

    /// HUD-Ebene der Mono-Ansicht für die Augen mitbenutzen (wird pro Auge eingeblendet).
    var overlay: SKScene? {
        get { renderer.overlaySKScene }
        set { renderer.overlaySKScene = newValue }
    }

    private func texturenPruefen(_ dev: MTLDevice, breite: Int, hoehe: Int) {
        let f = einst.ueberabtastung * max(1.0, einst.rand)
        let w = Int(Double(breite) / 2 * f), h = Int(Double(hoehe) * f)
        if let t = augenTex.first, t.width == w, t.height == h { return }
        let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        cd.usage = [.renderTarget, .shaderRead]; cd.storageMode = .private
        augenTex = (0..<2).compactMap { _ in dev.makeTexture(descriptor: cd) }
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dd.usage = .renderTarget; dd.storageMode = .private
        tiefeTex = dev.makeTexture(descriptor: dd)
        logLine("[Bewegung] Stereo: Augen-Textur \(w)×\(h), Ausgabe \(breite)×\(hoehe)")
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard aktiv, let dev = device, let pipeline = pipeline, let rpd = currentRenderPassDescriptor,
              let drawable = currentDrawable, let cb = queue.makeCommandBuffer() else { return }
        let W = Int(drawableSize.width), H = Int(drawableSize.height)
        texturenPruefen(dev, breite: W, hoehe: H)
        guard augenTex.count == 2, let tiefe = tiefeTex else { return }

        kopf.orientierungSetzen(kopfKnoten)           // Kopfhaltung so spät wie möglich übernehmen
        let t = CACurrentMediaTime()
        for (i, auge) in [links, rechts].enumerated() {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = augenTex[i]; p.colorAttachments[0].loadAction = .clear
            p.colorAttachments[0].storeAction = .store; p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            p.depthAttachment.texture = tiefe; p.depthAttachment.loadAction = .clear
            p.depthAttachment.storeAction = .dontCare; p.depthAttachment.clearDepth = 1
            renderer.pointOfView = auge
            renderer.render(atTime: t, viewport: CGRect(x: 0, y: 0, width: augenTex[i].width, height: augenTex[i].height),
                            commandBuffer: cb, passDescriptor: p)
        }

        // Entzerrung: linke Hälfte = linkes Auge, rechte Hälfte = rechtes Auge
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        linsenPass(enc, pipeline, W, H)

        // Fehlersuche: liegt ~/psvr-kino/welt/stereo_foto, werden Augenbild und Ausgabe als PNG gespeichert
        bilder += 1
        if bilder % 30 == 0, FileManager.default.fileExists(atPath: fotoAuftrag.path) {
            try? FileManager.default.removeItem(at: fotoAuftrag)
            fotoMachen(cb, dev, pipeline, W, H)
        }
        cb.present(drawable)
        cb.commit()

        if t - letzteMeldung > 10 {
            logLine(String(format: "[Bewegung] Stereo: %.0f Bilder/s", Double(bilder) / (t - letzteMeldung)))
            bilder = 0; letzteMeldung = t
        }
    }
    private func linsenPass(_ enc: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState, _ W: Int, _ H: Int) {
        enc.setRenderPipelineState(pipeline)
        let hsize = 0.126, vsize = 0.071
        let vs = SIMD2<Float>(Float(hsize / 2), Float(vsize))
        for i in 0..<2 {
            // Linsenmitte in Metern innerhalb der Augenhälfte
            let lx = i == 0 ? hsize / 2 - einst.linsenAbstand / 2 : einst.linsenAbstand / 2
            var lp = LinsenParameter(
                k: SIMD4(einst.verzerrung.map { Float($0) }),
                aberr: SIMD4(Float(einst.farbsaum[0]), Float(einst.farbsaum[1]), Float(einst.farbsaum[2]), 0),
                viewportScale: vs, lensCenter: SIMD2(Float(lx), Float(einst.linseHoehe)),
                warpScale: Float(max(lx, hsize / 2 - lx)), pad: (Float(max(1.0, einst.rand)), 0, 0))
            enc.setViewport(MTLViewport(originX: Double(i * W / 2), originY: 0, width: Double(W / 2), height: Double(H), znear: 0, zfar: 1))
            enc.setFragmentTexture(augenTex[i], index: 0)
            enc.setFragmentBytes(&lp, length: MemoryLayout<LinsenParameter>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        enc.endEncoding()
    }

    private let fotoAuftrag = baseDir.appendingPathComponent("stereo_foto")
    private func fotoMachen(_ cb: MTLCommandBuffer, _ dev: MTLDevice, _ pipeline: MTLRenderPipelineState, _ W: Int, _ H: Int) {
        func tex(_ w: Int, _ h: Int, _ u: MTLTextureUsage) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            d.usage = u; d.storageMode = .shared; return dev.makeTexture(descriptor: d)
        }
        guard let aus = tex(W, H, [.renderTarget]), let auge = tex(augenTex[0].width, augenTex[0].height, []) else { return }
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = aus; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
        p.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1)   // pink = nicht bemalt
        if let e = cb.makeRenderCommandEncoder(descriptor: p) { linsenPass(e, pipeline, W, H) }
        if let b = cb.makeBlitCommandEncoder() { b.copy(from: augenTex[0], to: auge); b.endEncoding() }
        cb.addCompletedHandler { _ in
            StereoAnsicht.png(aus, baseDir.appendingPathComponent("stereo_ausgabe.png"))
            StereoAnsicht.png(auge, baseDir.appendingPathComponent("stereo_auge_links.png"))
            logLine("[Bewegung] Stereo-Foto gespeichert (stereo_ausgabe.png, stereo_auge_links.png)")
        }
    }
    static func png(_ t: MTLTexture, _ url: URL) {
        let w = t.width, h = t.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        t.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
    }
}
