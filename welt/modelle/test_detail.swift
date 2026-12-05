// Testprogramm (Objekte): stellt die Detailmodelle in eine Reihe und rendert ohne Brille ein PNG.
import AppKit
import SceneKit
let w = World()
for n in w.objectsRoot.childNodes { n.isHidden = true }
let reihe: [(String, String, Double, Double, Double)] = [
    ("auto", "natur", 3.0, -7.5, -9), ("ruderboot", "natur", 3.0, -3.5, -9), ("statue", "weiß", 2.0, 0, -9),
    ("pferd", "natur", 1.7, 4.6, -10), ("reh", "natur", 1.7, 7.5, -10), ("windmühle", "grau", 9, 0, -22),
    ("hund", "natur", 0.9, -2, -5), ("katze", "natur", 0.4, -0.6, -4.5), ("drache", "natur", 2.4, 2.2, -5.5)]
for (i, (f, c, s, x, z)) in reihe.enumerated() {
    w.objectsRoot.addChildNode(w.node(for: Obj(id: 900 + i, shape: f, color: c, x: x, y: 0, z: z, size: s, name: nil)))
}
let r = SCNRenderer(device: MTLCreateSystemDefaultDevice()!, options: nil)
r.scene = w.scene; r.pointOfView = w.camera
w.state.tageszeit = "tag"; w.state.sky = "auto"; w.umgebungAnwenden(); w.camera.position = SCNVector3(0, 2.2, 2); w.camera.eulerAngles = SCNVector3(-0.1, 0, 0)
let img = r.snapshot(atTime: 0, with: CGSize(width: 1600, height: 900), antialiasingMode: .multisampling4X)
try! NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("ok")
