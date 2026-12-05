// Claude.swift – Zuständig: Thread „Sprache“ (siehe plan/README.md)
// Verbindung zu Claude. Standard: über das Claude-Abo der Person, per lokal installierter Claude Code CLI
// (`claude -p`, angemeldet mit claude.ai). Kein API-Schlüssel nötig, keine API-Kosten.
// Die Werkzeug-Definitionen und Bau-Regeln kommen aus Objekte.swift (World.werkzeuge, World.bauRegeln).
import Foundation

final class Claude {
    /// Modell fürs Abo: "sonnet" (Standard), "haiku" (schneller, einfacher) oder "opus" (klüger, langsamer, verbraucht mehr Kontingent).
    /// Überschreibbar per Datei welt/modell.txt.
    var modell: String {
        let m = ((try? String(contentsOf: baseDir.appendingPathComponent("modell.txt"), encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return m.isEmpty ? "sonnet" : m
    }
    private var sitzung: String?          // Claude-Code-Sitzung, damit Claude sich an das Gespräch erinnert
    private var runden = 0
    private var letzteFehler: [String] = []   // Fehlertexte aus World.apply, gehen mit der nächsten Anfrage an Claude
    let maxRunden = 8                     // danach frische Sitzung (die Welt steht ohnehin in jeder Nachricht)

    lazy var system: String = {
        let werkzeugJSON = (try? JSONSerialization.data(withJSONObject: World.werkzeuge, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return """
        Du baust zusammen mit der Person eine dreidimensionale Welt, die sie in einer VR-Brille sieht. Antworte immer auf Deutsch.
        Jede Nachricht nennt die aktuelle Blickrichtung als Vektor; nutze ihn für "vor mir", "links", "rechts".
        Du kannst auch einfach mit der Person reden, wenn sie nichts bauen will; dann ist "aktionen" leer.

        So antwortest du: ein JSON-Objekt mit
        - "antwort": wird laut vorgelesen. Höchstens zwei kurze Sätze, ohne Aufzählungen, ohne Markdown, ohne Koordinaten.
        - "aktionen": Liste von Werkzeugaufrufen, jeweils {"werkzeug": <name>, "eingabe": <Objekt passend zum input_schema>}.
          Sie werden in dieser Reihenfolge ausgeführt. Für größere Wünsche ruhig viele Objekte in einem Aufruf.

        Verfügbare Werkzeuge (name, description, input_schema):
        \(werkzeugJSON)

        """ + World.bauRegeln
    }()

    let schema = #"{"type":"object","properties":{"antwort":{"type":"string"},"aktionen":{"type":"array","items":{"type":"object","properties":{"werkzeug":{"type":"string"},"eingabe":{"type":"object"}},"required":["werkzeug","eingabe"]}}},"required":["antwort","aktionen"]}"#

    static func cliPfad() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func fehler(_ s: String) -> NSError { NSError(domain: "Welt", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }

    /// Schickt eine Bitte, führt die Aktionen in der Welt aus, gibt den vorzulesenden Text zurück.
    func ask(_ text: String, context: String, world: World) async throws -> String {
        guard let cli = Claude.cliPfad() else { throw fehler("Claude Code ist nicht installiert (claude fehlt).") }
        if runden >= maxRunden { sitzung = nil; runden = 0; logLine("[Sprache] Neue Claude-Sitzung") }

        var args = ["-p", "--output-format", "json", "--model", modell, "--tools", "", "--strict-mcp-config",
                    "--system-prompt", system, "--json-schema", schema]
        if let s = sitzung { args += ["--resume", s] }
        var eingabe = "\(context)\n\nBitte: \(text)"
        if !letzteFehler.isEmpty {
            eingabe = "Letzte Bauaktion meldete: " + letzteFehler.joined(separator: " | ") + "\n" + eingabe
            letzteFehler = []
        }
        let start = Date()
        let (code, out, err) = try await Claude.starte(cli, args, stdin: eingabe, timeout: 120)
        let d = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any] ?? [:]
        logLine(String(format: "[Sprache] Claude (%@) antwortete nach %.1f s, Code %d", modell, Date().timeIntervalSince(start), code))

        if d.isEmpty || (d["is_error"] as? Bool) == true {
            let msg = (d["result"] as? String) ?? String(data: err, encoding: .utf8) ?? "unbekannt"
            logLine("[Sprache] Claude-Fehler: \(msg.prefix(400))")
            if sitzung != nil { sitzung = nil; runden = 0 }   // kaputte Sitzung nicht weiterverwenden
            let l = msg.lowercased()
            if l.contains("limit") { throw fehler("Dein Claude-Kontingent ist gerade aufgebraucht. Später nochmal.") }
            if l.contains("login") || l.contains("auth") { throw fehler("Claude Code ist nicht angemeldet. Im Terminal einmal claude starten und /login.") }
            throw fehler("Claude-Fehler: \(msg.prefix(120))")
        }
        sitzung = d["session_id"] as? String
        runden += 1

        var ergebnis = d["structured_output"] as? [String: Any]
        if ergebnis == nil, let r = d["result"] as? String, let data = r.data(using: .utf8) {
            ergebnis = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if ergebnis == nil { return r }   // nur Text, keine Aktionen
        }
        let aktionen = (ergebnis?["aktionen"] as? [[String: Any]]) ?? []
        for a in aktionen {
            guard let name = a["werkzeug"] as? String else { continue }
            let input = (a["eingabe"] as? [String: Any]) ?? [:]
            let res = await MainActor.run { world.apply(tool: name, input: input) }
            logLine("[Sprache] Aktion \(name): \(res.prefix(160))")
            if res.hasPrefix("Fehler") { letzteFehler.append("\(name): \(res.prefix(300))") }
        }
        return (ergebnis?["antwort"] as? String) ?? ""
    }

    /// Startet die CLI, schreibt stdin, sammelt stdout/stderr. Bricht nach timeout Sekunden ab.
    static func starte(_ pfad: String, _ args: [String], stdin: String, timeout: TimeInterval) async throws -> (Int32, Data, Data) {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: pfad)
            p.arguments = args
            p.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())   // kein Projektordner mit eigener CLAUDE.md
            var env = ProcessInfo.processInfo.environment
            env.removeValue(forKey: "ANTHROPIC_API_KEY")       // sicherstellen, dass das Abo benutzt wird
            env["PATH"] = "\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            p.environment = env
            let inP = Pipe(), outP = Pipe(), errP = Pipe()
            p.standardInput = inP; p.standardOutput = outP; p.standardError = errP
            var outData = Data(), errData = Data()
            let lock = NSLock()
            outP.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; lock.lock(); outData.append(d); lock.unlock() }
            errP.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; lock.lock(); errData.append(d); lock.unlock() }
            p.terminationHandler = { pr in
                outP.fileHandleForReading.readabilityHandler = nil; errP.fileHandleForReading.readabilityHandler = nil
                let restOut = outP.fileHandleForReading.readDataToEndOfFile(), restErr = errP.fileHandleForReading.readDataToEndOfFile()
                lock.lock(); outData.append(restOut); errData.append(restErr); let o = outData, e = errData; lock.unlock()
                cont.resume(returning: (pr.terminationStatus, o, e))
            }
            do { try p.run() } catch { cont.resume(throwing: error); return }
            inP.fileHandleForWriting.write(stdin.data(using: .utf8)!)
            try? inP.fileHandleForWriting.close()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { logLine("[Sprache] Claude-Zeitüberschreitung"); p.terminate() } }
        }
    }
}
