// Prüft, wie SceneKit eine USD-Datei lädt: Achsen, Größe, Materialnamen, Dreiecke.
import SceneKit
for path in CommandLine.arguments.dropFirst() {
    guard let s = try? SCNScene(url: URL(fileURLWithPath: path)) else { print("FEHLER laden", path); continue }
    let (mn, mx) = s.rootNode.boundingBox
    var tris = 0, geos = 0; var mats = Set<String>()
    s.rootNode.enumerateHierarchy { n, _ in
        if let g = n.geometry { geos += 1
            for e in g.elements { tris += e.primitiveCount }
            for m in g.materials { mats.insert(m.name ?? "?") } }
    }
    print(URL(fileURLWithPath: path).lastPathComponent, "bbox", mn, mx, "geos", geos, "tris", tris, "mats", mats.sorted())
}
