// Sprache.swift – Spracheingabe (Mikrofon + Erkennung) und Sprachausgabe für PSVR Welt
// Zuständig: Sprach-Thread. Keine anderen Dateien hier hineinziehen.
import Foundation
import AppKit
import AVFoundation
import Speech
import CoreAudio
import AudioToolbox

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
        logLine("Mikrofone: " + mics.map { $0.name }.joined(separator: " | "))
        logLine("Stimme: \(stimme?.name ?? "Standard") (\(stimme?.quality.rawValue ?? 0))")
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
        logLine("Mikrofon gewechselt: \(micName)")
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
            if st != noErr { logLine("Mikrofon \(micName) ließ sich nicht wählen (\(st)), nehme Standard") }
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
        if recognizer == nil || recognizer?.isAvailable == false { logLine("Spracherkennung nicht verfügbar") }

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
                    if err.code != 1110 && err.code != 301 { logLine("Erkennungsfehler \(err.code): \(err.localizedDescription)") }
                    self.flushWaiters()
                }
            }
        }

        pegelTimer?.invalidate()
        pegelTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.pegelTick() }
        listening = true
        logLine("Zuhören gestartet: \(micName), \(Int(format.sampleRate)) Hz")
    }

    private var tickZaehler = 0
    private func pegelTick() {
        pegelLock.lock(); let p = maxPegel; maxPegel = -160; pegelLock.unlock()
        onLevel?(p)
        tickZaehler += 1
        if tickZaehler % 4 == 0 {   // einmal pro Sekunde
            if p < -70 { stilleSekunden += 1 } else { stilleSekunden = 0 }
            if stilleSekunden == 3 {
                logLine("Mikrofon \(micName) liefert Stille (\(Int(p)) dB)")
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
        let u = AVSpeechUtterance(string: s)
        u.voice = stimme
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        speaking = true
        synth.speak(u)
    }
    func stopSpeaking() { if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }; speaking = false }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async { self.speaking = false; self.onSpeechDone?() }
    }
}

// MARK: - Gesprächssteuerung
/// Kapselt den Ablauf: zuhören → Pause erkennen → senden → Antwort vorlesen → (im Gesprächsmodus) wieder zuhören.
/// Die App ruft nur toggle(), gespraechUmschalten() und mikrofonWechseln() auf.
final class Gespraech {
    let voice = Voice()
    /// Wird mit dem erkannten Satz aufgerufen; muss die gesprochene Antwort liefern.
    var senden: ((String) async throws -> String)?
    var zeige: ((String) -> Void)?
    private(set) var busy = false
    private(set) var dauerModus = false

    let pause: TimeInterval = 1.6          // Sprechpause bis automatisch gesendet wird
    let nichtsGesagtTimeout: TimeInterval = 8
    private var pausenTimer: Timer?
    private var startTimer: Timer?

    init() {
        voice.onPartial = { [weak self] t in
            guard let self = self else { return }
            self.startTimer?.invalidate()
            self.zeige?("🎙 \(t)")
            if Gespraech.istStoppwort(t) { self.dauerModus = false }
            self.pausenTimer?.invalidate()
            self.pausenTimer = Timer.scheduledTimer(withTimeInterval: self.pause, repeats: false) { [weak self] _ in self?.absenden() }
        }
        voice.onMicProblem = { [weak self] msg in
            guard let self = self, self.voice.listening else { return }
            // Automatisch auf das nächste Mikrofon ausweichen und neu starten
            let neu = self.voice.naechstesMikrofon()
            self.zeige?("\(msg) Wechsle zu „\(neu)“ …")
            self.zuhoeren()
        }
        voice.onSpeechDone = { [weak self] in
            guard let self = self, self.dauerModus, !self.busy, !self.voice.listening else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.zuhoeren() }
        }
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
        logLine("Gesprächsmodus: \(dauerModus)")
        if dauerModus { zeige?("Gesprächsmodus an – sag „Stopp“ zum Beenden"); if !voice.listening && !busy { zuhoeren() } }
        else { zeige?("Gesprächsmodus aus"); if voice.listening { _ = voice.abort() } }
    }

    /// Ctrl+Option+M: nächstes Mikrofon.
    func mikrofonWechseln() {
        let n = voice.naechstesMikrofon()
        zeige?("Mikrofon: \(n)")
        if voice.listening { zuhoeren() }
    }

    private func zuhoeren() {
        pausenTimer?.invalidate()
        do {
            try voice.start()
            NSSound(named: "Tink")?.play()
            zeige?("🎙 Ich höre zu … (\(voice.micName))")
            startTimer?.invalidate()
            startTimer = Timer.scheduledTimer(withTimeInterval: nichtsGesagtTimeout, repeats: false) { [weak self] _ in
                guard let self = self, self.voice.listening, self.voice.text.isEmpty else { return }
                _ = self.voice.abort()
                self.dauerModus = false
                self.zeige?("Nichts gehört – Ctrl+Option+Leertaste zum Sprechen")
            }
        } catch {
            logLine("Mikrofon-Fehler: \(error.localizedDescription)")
            zeige?("Mikrofon-Fehler: \(error.localizedDescription) – Ctrl+Option+M wechselt das Mikrofon")
        }
    }

    private func absenden() {
        pausenTimer?.invalidate(); startTimer?.invalidate()
        guard voice.listening else { return }
        busy = true   // verhindert Doppelsenden während wir auf das Endergebnis warten
        voice.stop { [weak self] roh in
            guard let self = self else { return }
            let said = roh.trimmingCharacters(in: .whitespacesAndNewlines)
            logLine("Verstanden: \"\(said)\"")
            if said.isEmpty { self.busy = false; NSSound(named: "Basso")?.play(); self.zeige?("Nichts verstanden."); return }
            if Gespraech.istStoppwort(said) { self.busy = false; self.dauerModus = false; self.zeige?("Okay, Pause."); return }
            NSSound(named: "Pop")?.play()
            self.zeige?("„\(said)“ – Moment …")
            Task {
                do {
                    let antwort = try await self.senden?(said) ?? ""
                    logLine("Antwort: \(antwort)")
                    await MainActor.run {
                        self.busy = false
                        self.zeige?(antwort.isEmpty ? "Fertig." : antwort)
                        if antwort.isEmpty { self.voice.onSpeechDone?() } else { self.voice.say(antwort) }
                    }
                } catch {
                    logLine("Fehler: \(error.localizedDescription)")
                    await MainActor.run {
                        self.busy = false; self.dauerModus = false
                        self.zeige?(error.localizedDescription)
                        self.voice.say(error.localizedDescription.contains("API-Schlüssel") ? "Mir fehlt noch der API-Schlüssel." : "Da ist etwas schiefgegangen.")
                    }
                }
            }
        }
    }
}
