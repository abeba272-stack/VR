// Testprogramm (Objekte): rendert die Welt aus welt.json ohne Brille in ein PNG.
import AppKit
import SceneKit
let w = World()
let dev = MTLCreateSystemDefaultDevice()!
let r = SCNRenderer(device: dev, options: nil)
r.scene = w.scene
r.pointOfView = w.camera
w.camera.position = SCNVector3(0, 3, 6)
w.camera.eulerAngles = SCNVector3(-0.12, 0, 0)
// Zusatzform zeigen, ohne die Welt zu speichern
if let extra = zusatzFormen.first { print("Zusatzformen:", zusatzFormen); w.objectsRoot.addChildNode(w.node(for: Obj(id: 999, shape: extra, color: "grau", x: 1.5, y: 0, z: -2, size: 1.6, name: nil))) }
for n in w.objectsRoot.childNodes.prefix(6) { let (a, b) = n.boundingBox; print(n.name ?? "?", "bbox", a, b) }
let img = r.snapshot(atTime: 0, with: CGSize(width: 1600, height: 900), antialiasingMode: .multisampling4X)
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("ok")
