// Kern.swift – Zuständig: Thread „Planung“ (siehe plan/README.md). Änderungen nur nach Absprache.
// Gemeinsame Pfade, Protokoll (log.txt) und Tastenkürzel (alle Ctrl+Option+Taste).
import Foundation
import Carbon.HIToolbox

let baseDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("psvr-kino/welt")
let worldFile = baseDir.appendingPathComponent("welt.json")
let keyFile = baseDir.appendingPathComponent("api_key.txt")

/// Schreibt eine Zeile nach ~/psvr-kino/welt/log.txt. Bitte mit Bereichs-Präfix, z. B. logLine("[Sprache] …").
func logLine(_ s: String) {
    let f = baseDir.appendingPathComponent("log.txt")
    let line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: f, atomically: true, encoding: .utf8) }
}

// MARK: - Tastenkürzel
private var hotkeyActions: [UInt32: () -> Void] = [:]
private var hotkeyRefs: [EventHotKeyRef] = []
private var hotkeyHandlerInstalled = false

/// Registriert Ctrl+Option+<key>. Jeder Bereich registriert seine eigenen Tasten (Belegung siehe plan/README.md).
func addHotkey(_ key: Int, _ name: String, _ action: @escaping () -> Void) {
    if !hotkeyHandlerInstalled {
        hotkeyHandlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var hk = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            logLine("Taste \(hk.id) gedrückt")
            DispatchQueue.main.async { hotkeyActions[hk.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
    let id = UInt32(hotkeyActions.count + 1)
    var ref: EventHotKeyRef?
    let st = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x57454C54), id: id), GetApplicationEventTarget(), 0, &ref)
    logLine("Tastenkürzel \(id) \(name) (Taste \(key)) registriert: \(st == noErr ? "ok" : "Fehler \(st)")")
    if let r = ref { hotkeyRefs.append(r) }
    hotkeyActions[id] = action
}
