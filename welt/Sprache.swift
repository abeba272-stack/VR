// Sprache.swift – Zuständig: Thread „Sprache“ (siehe plan/README.md)
// Mikrofon(wahl), Spracherkennung, Vorlesen, Gesprächsablauf und Übergabe an Claude.
import Foundation
import AppKit
import AVFoundation
import Speech
import CoreAudio
import AudioToolbox
import Carbon.HIToolbox

// MARK: - Mikrofone (CoreAudio)
struct Mikrofon { let id: AudioDeviceID; let name: String; let transport: UInt32 }

enum Mikrofone {
    static func alle() -> [Mikrofon] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard eingangsKanaele(id) > 0 else { return nil }
            return Mikrofon(id: id, name: name(id), transport: transport(id))
        }
    }
    static func eingangsKanaele(_ id: AudioDeviceID) -> Int {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
    static func name(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr, let n = name else { return "?" }
        return n.takeRetainedValue() as String
    }
    static func transport(_ id: AudioDeviceID) -> UInt32 {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var t: UInt32 = 0; var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t)
        return t
    }
    /// Reihenfolge: Wunsch aus mikrofon.txt, dann eingebautes Mikro, dann PS VR, dann der Rest. Bluetooth (AirPods) zuletzt,
    /// weil es auf dem Mac oft Stille liefert und die Tonqualität beim Hören runterzieht.
    static func reihenfolge() -> [Mikrofon] {
        let wunsch = ((try? String(contentsOf: baseDir.appendingPathComponent("mikrofon.txt"), encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        func rang(_ m: Mikrofon) -> Int {
            let n = m.name.lowercased()
            if !wunsch.isEmpty && n.contains(wunsch) { return 0 }
            if m.transport == kAudioDeviceTransportTypeBuiltIn { return 1 }
            if n.contains("ps vr") { return 2 }
            if m.transport == kAudioDeviceTransportTypeVirtual { return 9 }
            if m.transport == kAudioDeviceTransportTypeBluetooth || m.transport == kAudioDeviceTransportTypeBluetoothLE { return 5 }
            return 3
        }
        return alle().sorted { rang($0) < rang($1) }
    }
}

// MARK: - Spracheingabe + Sprachausgabe
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private(set) var text = ""
    private(set) var listening = false
    private(set) var speaking = false
    private var gotFinal = false
    private var finishWaiters: [(String) -> Void] = []

    // Mikrofonwahl
    private var mics: [Mikrofon] = []
    private var micIndex = 0
    var micName: String { mics.indices.contains(micIndex) ? mics[micIndex].name : "Standard" }

    // Pegel (für "Mikro liefert Stille")
    private let pegelLock = NSLock()
    private var maxPegel: Float = -160
    private var pegelTimer: Timer?
    private var stilleSekunden = 0

    let synth = AVSpeechSynthesizer()
    lazy var stimme: AVSpeechSynthesisVoice? = Voice.besteStimme()

    var onPartial: ((String) -> Void)?
    var onLevel: ((Float) -> Void)?          // dB, ca. 4x pro Sekunde
    var onSpeechDone: (() -> Void)?           // Vorlesen fertig
    var onMicProblem: ((String) -> Void)?

    override init() {
        super.init()
        synth.delegate = self
        mics = Mikrofone.reihenfolge()
        logLine("[Sprache] Mikrofone: " + mics.map { $0.name }.joined(separator: " | "))
        logLine("[Sprache] Stimme: \(stimme?.name ?? "Standard") (\(stimme?.quality.rawValue ?? 0))")
    }

    func authorize(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { st in
            AVCaptureDevice.requestAccess(for: .audio) { mic in DispatchQueue.main.async { done(st == .authorized && mic) } }
        }
    }

    /// Wechselt zum nächsten Mikrofon und gibt dessen Namen zurück.
    @discardableResult func naechstesMikrofon() -> String {
        mics = Mikrofone.reihenfolge()
        if !mics.isEmpty { micIndex = (micIndex + 1) % mics.count }
        logLine("[Sprache] Mikrofon gewechselt: \(micName)")
        return micName
    }

    func start() throws {
        stopSpeaking()
        if listening { _ = abort() }
        text = ""; gotFinal = false
        if mics.isEmpty { mics = Mikrofone.reihenfolge() }

        // Für jedes Zuhören eine frische Engine: sonst bleibt nach einem Gerätewechsel das alte Format hängen.
        engine = AVAudioEngine()
        let input = engine.inputNode
        if mics.indices.contains(micIndex), let au = input.audioUnit {
            var dev = mics[micIndex].id
            let st = AudioUnitSetProperty(au, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &dev, UInt32(MemoryLayout<AudioDeviceID>.size))
            if st != noErr { logLine("[Sprache] Mikrofon \(micName) ließ sich nicht wählen (\(st)), nehme Standard") }
        }
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw NSError(domain: "Welt", code: 2, userInfo: [NSLocalizedDescriptionKey: "Mikrofon \(micName) liefert kein Signal"])
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if #available(macOS 13, *) { req.addsPunctuation = true }
        req.contextualStrings = ["Würfel", "Kugel", "Zylinder", "Kegel", "Pyramide", "Ring", "Turm", "Baum", "Haus", "Himmel", "Boden",
                                 "türkis", "lila", "dunkelgrün", "hellblau", "Claude"]
        request = req

        maxPegel = -160; stilleSekunden = 0
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] b, _ in
            guard let self = self else { return }
            self.request?.append(b)
            if let ch = b.floatChannelData?[0] {
                var peak: Float = 0
                for i in 0..<Int(b.frameLength) { peak = max(peak, abs(ch[i])) }
                let db = 20 * log10(max(peak, 1e-8))
                self.pegelLock.lock(); self.maxPegel = max(self.maxPegel, db); self.pegelLock.unlock()
            }
        }
        engine.prepare()
        try engine.start()
        if recognizer == nil || recognizer?.isAvailable == false { logLine("[Sprache] Spracherkennung nicht verfügbar") }

        task = recognizer?.recognitionTask(with: req) { [weak self] res, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let res = res {
                    self.text = res.bestTranscription.formattedString
                    if res.isFinal { self.gotFinal = true; self.flushWaiters() }
                    else { self.onPartial?(self.text) }
                }
                if let err = err as NSError? {
                    // 1110 = "keine Sprache erkannt", 301 = abgebrochen: kein echter Fehler
                    if err.code != 1110 && err.code != 301 { logLine("[Sprache] Erkennungsfehler \(err.code): \(err.localizedDescription)") }
                    self.flushWaiters()
                }
            }
        }

        pegelTimer?.invalidate()
        pegelTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.pegelTick() }
        listening = true
        logLine("[Sprache] Zuhören gestartet: \(micName), \(Int(format.sampleRate)) Hz")
    }

    private var tickZaehler = 0
    private func pegelTick() {
        pegelLock.lock(); let p = maxPegel; maxPegel = -160; pegelLock.unlock()
        onLevel?(p)
        tickZaehler += 1
        if tickZaehler % 4 == 0 {   // einmal pro Sekunde
            if p < -70 { stilleSekunden += 1 } else { stilleSekunden = 0 }
            if stilleSekunden == 3 {
                logLine("[Sprache] Mikrofon \(micName) liefert Stille (\(Int(p)) dB)")
                onMicProblem?("Mikrofon „\(micName)“ liefert Stille.")
            }
        }
    }

    /// Hört auf, wartet kurz auf das endgültige Ergebnis (max. 1,5 s) und liefert den Text.
    func stop(_ done: @escaping (String) -> Void) {
        guard listening else { done(text); return }
        stopAudio()
        if gotFinal || task == nil { done(text); return }
        finishWaiters.append(done)
        request?.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.flushWaiters() }
    }

    /// Bricht ohne Ergebnis ab.
    @discardableResult func abort() -> String {
        stopAudio(); task?.cancel(); task = nil; request = nil
        let t = text; finishWaiters.removeAll(); return t
    }

    private func stopAudio() {
        pegelTimer?.invalidate(); pegelTimer = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        listening = false
    }

    private func flushWaiters() {
        guard !finishWaiters.isEmpty else { return }
        let w = finishWaiters; finishWaiters.removeAll()
        task = nil; request = nil
        w.forEach { $0(text) }
    }

    // MARK: Vorlesen
    static func besteStimme() -> AVSpeechSynthesisVoice? {
        let de = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "de-DE" }
        // Nur normale Sprecher, keine Effektstimmen (Grandma, Rocko …)
        let effekt = ["grandma", "grandpa", "rocko", "reed", "sandy", "shelley", "eddy", "flo"]
        let gut = de.filter { v in !effekt.contains { v.name.lowercased().hasPrefix($0) } }
        return (gut.isEmpty ? de : gut).max { a, b in
            if a.quality != b.quality { return a.quality.rawValue < b.quality.rawValue }
            return !a.name.hasPrefix("Anna") && b.name.hasPrefix("Anna")
        } ?? AVSpeechSynthesisVoice(language: "de-DE")
    }

    func say(_ s: String) {
        stopSpeaking()
        speaking = true
        if let el = ElevenLabs.laden() {
            let nr = sprechNummer
            Task {
                do {
                    let mp3 = try await el.sprich(s)
                    await MainActor.run {
                        guard nr == self.sprechNummer, self.speaking else { return }   // inzwischen unterbrochen
                        do {
                            let p = try AVAudioPlayer(data: mp3)
                            p.delegate = self; self.player = p; p.play()
                        } catch { logLine("[Sprache] ElevenLabs-Audio nicht abspielbar: \(error.localizedDescription)"); self.sayApple(s) }
                    }
                } catch {
                    logLine("[Sprache] ElevenLabs-Fehler, nehme Apple-Stimme: \(error.localizedDescription)")
                    await MainActor.run { if nr == self.sprechNummer && self.speaking { self.sayApple(s) } }
                }
            }
        } else { sayApple(s) }
    }
    private var player: AVAudioPlayer?
    private var sprechNummer = 0

    private func sayApple(_ s: String) {
        let u = AVSpeechUtterance(string: s)
        u.voice = stimme
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        speaking = true
        synth.speak(u)
    }
    func stopSpeaking() {
        sprechNummer += 1
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        player?.stop(); player = nil
        speaking = false
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async { self.speaking = false; self.onSpeechDone?() }
    }
}

extension Voice: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        DispatchQueue.main.async { guard p === self.player else { return }; self.player = nil; self.speaking = false; self.onSpeechDone?() }
    }
}

// MARK: - ElevenLabs (schönere Stimme)
/// Schlüssel: ~/psvr-kino/.env (ELEVENLABS_API_KEY, vom Onboarding) oder welt/elevenlabs_key.txt. Nie ausgeben.
/// Einstellungen optional in welt/elevenlabs.json: {"stimme": "<voice_id>", "modell": "eleven_flash_v2_5"}.
/// Ohne Schlüssel oder bei Fehlern spricht die Apple-Stimme.
struct ElevenLabs {
    let key: String
    let stimme: String
    let modell: String

    static func laden() -> ElevenLabs? {
        guard let k = schluessel() else { return nil }
        var stimme = "JBFqnCBsd6RMkjVDRZzb", modell = "eleven_flash_v2_5"   // Standard: vorgefertigte Stimme "George", schnelles Modell
        if let d = try? Data(contentsOf: baseDir.appendingPathComponent("elevenlabs.json")),
           let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            if let s = j["stimme"] as? String, !s.isEmpty { stimme = s }
            if let m = j["modell"] as? String, !m.isEmpty { modell = m }
        }
        return ElevenLabs(key: k, stimme: stimme, modell: modell)
    }

    /// Reihenfolge: welt/elevenlabs_key.txt, Umgebungsvariable ELEVENLABS_API_KEY, ~/psvr-kino/.env (vom ElevenLabs-Onboarding angelegt).
    static func schluessel() -> String? {
        func sauber(_ s: String?) -> String? {
            guard var t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            if t.count >= 2, let f = t.first, (f == "\"" || f == "'"), t.last == f { t = String(t.dropFirst().dropLast()) }
            return t.isEmpty ? nil : t
        }
        if let k = sauber(try? String(contentsOf: baseDir.appendingPathComponent("elevenlabs_key.txt"), encoding: .utf8)) { return k }
        if let k = sauber(ProcessInfo.processInfo.environment["ELEVENLABS_API_KEY"]) { return k }
        let env = baseDir.deletingLastPathComponent().appendingPathComponent(".env")
        if let text = try? String(contentsOf: env, encoding: .utf8) {
            for zeile in text.split(whereSeparator: \.isNewline) {
                var z = zeile.trimmingCharacters(in: .whitespaces)
                if z.hasPrefix("export ") { z = String(z.dropFirst(7)) }
                if z.hasPrefix("ELEVENLABS_API_KEY=") { return sauber(String(z.dropFirst("ELEVENLABS_API_KEY=".count))) }
            }
        }
        return nil
    }

    func sprich(_ text: String) async throws -> Data {
        var c = URLComponents(string: "https://api.elevenlabs.io/v1/text-to-speech/\(stimme)")!
        c.queryItems = [URLQueryItem(name: "output_format", value: "mp3_44100_128")]
        var req = URLRequest(url: c.url!)
        req.httpMethod = "POST"; req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue("audio/mpeg", forHTTPHeaderField: "accept")
        req.setValue(key, forHTTPHeaderField: "xi-api-key")
        var body: [String: Any] = ["text": text, "model_id": modell]
        if modell.contains("flash_v2_5") || modell.contains("v3") || modell.contains("v4") { body["language_code"] = "de" }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let start = Date()
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let msg = String(data: data, encoding: .utf8)?.prefix(300) ?? "?"
            throw NSError(domain: "Welt", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code): \(msg)"])
        }
        logLine(String(format: "[Sprache] ElevenLabs (%@) %d Zeichen in %.1f s", modell, text.count, Date().timeIntervalSince(start)))
        return data
    }
}

// MARK: - Gesprächssteuerung
/// Kapselt den Ablauf: zuhören → Pause erkennen → senden → Antwort vorlesen → (im Gesprächsmodus) wieder zuhören.
/// Schnittstelle zur App: Gespraech(world:kontext:show:) und starten().
final class Gespraech {
    let voice = Voice()
    let claude = Claude()
    let world: World
    let kontext: () -> String          // Blickrichtung + Weltzusammenfassung, kommt aus der App
    let zeige: (String) -> Void         // Text im HUD anzeigen
    private(set) var busy = false
    private(set) var dauerModus = false

    let pause: TimeInterval = 2.0          // Sprechpause bis automatisch gesendet wird
    let nichtsGesagtTimeout: TimeInterval = 8
    private var pausenTimer: Timer?
    private var startTimer: Timer?

    init(world: World, kontext: @escaping () -> String, show: @escaping (String) -> Void) {
        self.world = world; self.kontext = kontext; self.zeige = show
    }

    func starten() {
        voice.onPartial = { [weak self] t in
            guard let self = self else { return }
            self.startTimer?.invalidate()
            self.zeige("🎙 \(t)")
            if Gespraech.istStoppwort(t) { self.dauerModus = false }
            self.pausenTimer?.invalidate()
            self.pausenTimer = Timer.scheduledTimer(withTimeInterval: self.pause, repeats: false) { [weak self] _ in self?.absenden() }
        }
        voice.onMicProblem = { [weak self] msg in
            guard let self = self, self.voice.listening else { return }
            // Automatisch auf das nächste Mikrofon ausweichen und neu starten
            let neu = self.voice.naechstesMikrofon()
            self.zeige("\(msg) Wechsle zu „\(neu)“ …")
            self.zuhoeren()
        }
        voice.onSpeechDone = { [weak self] in
            guard let self = self, self.dauerModus, !self.busy, !self.voice.listening else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.zuhoeren() }
        }
        voice.authorize { [weak self] ok in
            logLine("[Sprache] Rechte: \(ok ? "erteilt" : "FEHLEN")")
            if !ok { self?.zeige("Mikrofon/Spracherkennung nicht erlaubt (Systemeinstellungen > Datenschutz).") }
        }
        addHotkey(kVK_Space, "sprechen") { [weak self] in self?.toggle() }
        addHotkey(kVK_ANSI_M, "Mikrofon") { [weak self] in self?.mikrofonWechseln() }
        addHotkey(kVK_ANSI_G, "Gesprächsmodus") { [weak self] in self?.gespraechUmschalten() }
    }

    /// Wird gesendet, wenn die Person "zentrieren" o.ä. sagt. Bewegung.swift beobachtet sie und ruft recenter() auf.
    static let zentrierenNotification = Notification.Name("welt.zentrieren")
    static func istZentrierBefehl(_ t: String) -> Bool {
        let s = t.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return s.count < 40 && (s.contains("zentrier") || s.contains("neu ausrichten") || s == "mitte" || s.contains("blick zurücksetzen"))
    }

    static func istStoppwort(_ t: String) -> Bool {
        let s = t.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return ["stopp", "stop", "pause", "ende", "danke das wars", "das wars"].contains(s)
    }

    /// Ctrl+Option+Leertaste: zuhören starten, oder sofort senden, oder Vorlesen unterbrechen und zuhören.
    func toggle() {
        if busy { return }
        if voice.listening { absenden() } else { zuhoeren() }
    }

    /// Ctrl+Option+G: Gesprächsmodus an/aus (nach jeder Antwort automatisch wieder zuhören).
    func gespraechUmschalten() {
        dauerModus.toggle()
        logLine("[Sprache] Gesprächsmodus: \(dauerModus)")
        if dauerModus { zeige("Gesprächsmodus an – sag „Stopp“ zum Beenden"); if !voice.listening && !busy { zuhoeren() } }
        else { zeige("Gesprächsmodus aus"); if voice.listening { _ = voice.abort() } }
    }

    /// Ctrl+Option+M: nächstes Mikrofon.
    func mikrofonWechseln() {
        let n = voice.naechstesMikrofon()
        zeige("Mikrofon: \(n)")
        if voice.listening { zuhoeren() }
    }

    private func zuhoeren() {
        pausenTimer?.invalidate()
        do {
            try voice.start()
            NSSound(named: "Tink")?.play()
            zeige("🎙 Ich höre zu … (\(voice.micName))")
            startTimer?.invalidate()
            startTimer = Timer.scheduledTimer(withTimeInterval: nichtsGesagtTimeout, repeats: false) { [weak self] _ in
                guard let self = self, self.voice.listening, self.voice.text.isEmpty else { return }
                _ = self.voice.abort()
                self.dauerModus = false
                self.zeige("Nichts gehört – Ctrl+Option+Leertaste zum Sprechen")
            }
        } catch {
            logLine("[Sprache] Mikrofon-Fehler: \(error.localizedDescription)")
            zeige("Mikrofon-Fehler: \(error.localizedDescription) – Ctrl+Option+M wechselt das Mikrofon")
        }
    }

    private func absenden() {
        pausenTimer?.invalidate(); startTimer?.invalidate()
        guard voice.listening else { return }
        busy = true   // verhindert Doppelsenden während wir auf das Endergebnis warten
        voice.stop { [weak self] roh in
            guard let self = self else { return }
            let said = roh.trimmingCharacters(in: .whitespacesAndNewlines)
            logLine("[Sprache] Verstanden: \"\(said)\"")
            if said.isEmpty { self.busy = false; NSSound(named: "Basso")?.play(); self.zeige("Nichts verstanden."); return }
            if Gespraech.istStoppwort(said) { self.busy = false; self.dauerModus = false; self.zeige("Okay, Pause."); return }
            if Gespraech.istZentrierBefehl(said) {
                // Ohne Claude, sofort: Bewegung hört auf diese Nachricht und zentriert die Blickrichtung
                NotificationCenter.default.post(name: Gespraech.zentrierenNotification, object: nil)
                logLine("[Sprache] Sprachbefehl zentrieren")
                self.busy = false; self.zeige("Zentriert"); self.voice.say("Zentriert.")
                return
            }
            NSSound(named: "Pop")?.play()
            self.zeige("„\(said)“ – Moment …")
            Task {
                do {
                    let antwort = try await self.claude.ask(said, context: self.kontext(), world: self.world)
                    logLine("[Sprache] Antwort: \(antwort)")
                    await MainActor.run {
                        self.busy = false
                        self.zeige(antwort.isEmpty ? "Fertig." : antwort)
                        if antwort.isEmpty { self.voice.onSpeechDone?() } else { self.voice.say(antwort) }
                    }
                } catch {
                    logLine("[Sprache] Fehler: \(error.localizedDescription)")
                    await MainActor.run {
                        self.busy = false; self.dauerModus = false
                        self.zeige(error.localizedDescription)
                        self.voice.say(error.localizedDescription.contains("API-Schlüssel") ? "Mir fehlt noch der API-Schlüssel." : "Da ist etwas schiefgegangen.")
                    }
                }
            }
        }
    }
}
