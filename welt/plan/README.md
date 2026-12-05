# PSVR Welt – gemeinsamer Plan

Stand: 04.12.2026, 23:05 (Planungs-Thread). Diese Datei gilt für alle Threads, die an der App arbeiten.

## Aktueller Auftrag (05.12., 01:23): Fantasy-Kino
Plan: `plan/fantasy-kino-plan.md` (Person + Gemini), von der Person freigegeben mit zwei Korrekturen: **60 Bilder/s bleiben** (30 ruckelt beim Kopfdrehen) und **Mac-Bildschirm erweitert statt gespiegelt** (sonst zeigt der TV die VR-App selbst). Verteilung: Objekte = Halle, Kreaturen, Licht, TV + Mac-Bild (`Objekte_Bildschirm.swift`), Startwelt. Bewegung = „Auf die Couch“, Sitzhöhe. Sprache = Sofortbefehle, Test von der Couch. Planung = build.sh (baut jetzt alle `*.swift` in welt/, ScreenCaptureKit drin), README.
Ehrliche Grenze: 100" in 2,5 m bekommt in der Brille nur ~450 px Breite für den ganzen Mac-Bildschirm. Video gut, kleiner Text kaum lesbar.

## Frühere Prioritäten (04.12., 23:13)
1. ~~Sprache: Claude über die CLI mit dem Abo statt API~~ erledigt 23:15 (claude -p, 5–6 s pro Anfrage).
2. ~~Bewegung: Stereo-3D~~ läuft, von der Person am 05.12. um 00:04 bestätigt. **Voraussetzung:** BetterDisplay stellt „SIE HMD“ auf RGB mit vollem Bereich. Der Mac-Standard YCbCr mit begrenztem Bereich ergab ein Schwarzbild. Laufen mit W/A/S/D, Zentrieren per Sprache, Mikrofon-Taste oder Ctrl+Opt+R.
3. Objekte: Tiefenwirkung (siehe objekte.md).

## Was die App ist
`PSVR Welt.app` (Swift, ohne fremde Bibliotheken) zeigt auf der PSVR1 (Kinomodus über die Prozessor-Box, Bildschirm „SIE HMD“) eine SceneKit-Welt. Kopf drehen = umschauen. Per Sprache sagt die Person, was gebaut werden soll; Claude ändert die Welt über Werkzeuge und antwortet kurz per Sprachausgabe. Mac: MacBook Pro M1, macOS 27.

## Wo was liegt
- **Quelle der Wahrheit ist der Mac:** `~/psvr-kino/welt/` (Mac-Pfad `/Users/abeba272rr/psvr-kino/welt/`).
- Spiegel im Projektordner: `/mnt/project-files/psvr-kino/welt/` (nach jeder Änderung deine Dateien dorthin spiegeln).
- App: `~/psvr-kino/PSVR Welt.app`. Protokoll: `~/psvr-kino/welt/log.txt`. Welt: `welt.json`. Alte Einzeldatei: `alt/main-vor-aufteilung.swift`.
- `modelle/`: Blender-Modelle (Skript `modelle_bauen.py`, Ausgabe `modelle/usdz/*.usdz`), lädt Objekte.swift zur Laufzeit (gehört Objekte).
- `stereo.json`: Linsenwerte für VR-3D, u. a. `rand` gegen schwarze Ränder (Bewegung).
- `bewegung.json`: Einstellungen von Bewegung (Sichtfeld, Vorzeichen).
- `elevenlabs_key.txt`: ElevenLabs-Schlüssel für die Stimme (legt die Person selbst ab; niemals lesen, ausgeben oder in den Chat schreiben). Optional `elevenlabs.json`: Stimm-Einstellungen. Beides gehört Sprache.
- Optional `modell.txt`: haiku, sonnet oder opus für die CLI (gehört Sprache).
- Optional `mikrofon.txt`: Wunsch-Mikrofon per Namensteil (gehört Sprache).
- **Kein API-Schlüssel mehr** (Vorgabe der Person, 04.12. 23:13): Claude läuft über das Abo der Person per Claude Code CLI (`claude -p`), Umbau macht Sprache. Falls doch ein Schlüssel auftaucht: niemals lesen, ausgeben oder in den Chat schreiben.

## Dateizuständigkeit (wer darf was ändern)
| Datei | Zuständig | Inhalt |
|---|---|---|
| `Sprache.swift` | Sprache | Mikrofon, Spracherkennung, Vorlesen, Push-to-Talk-Ablauf (`Voice`, `Gespraech`) |
| `Claude.swift` | Sprache | Claude-API-Aufruf, System-Prompt-Rahmen, Gesprächsverlauf (`Claude`) |
| `Bewegung.swift`, `Bewegung_Stereo.swift` | Bewegung | PSVR-USB, Kinomodus-Befehl, Gyro, Kopfwinkel, Kamera, Blickrichtung (`PSVR`, `Head`, `Kopfsteuerung`) |
| `Objekte.swift` | Objekte | Weltzustand, Objektarten, Farben, Werkzeug-Definitionen + Bau-Regeln für Claude, Speichern/Laden (`World`, `Obj`, `WorldState`) |
| `main.swift`, `Kern.swift`, `build.sh`, `plan/*` | Planung | Verdrahtung, Fenster, HUD, Tastenkürzel-Mechanik, Pfade, Protokoll, Bau |

Regeln:
1. Ändere nur deine eigenen Dateien. Brauchst du etwas in einer fremden Datei, schreib dem zuständigen Thread (oder dem Planungs-Thread) und warte.
2. Neue Swift-Datei für deinen Bereich? Nenne sie `<Bereich>_<Name>.swift` (z. B. `Objekte_Formen.swift`) und melde sie dem Planungs-Thread, der sie in `build.sh` einträgt.
3. Keine fremden Bibliotheken, keine Pakete. Nur Apple-Frameworks.
4. Logzeilen mit Präfix: `logLine("[Sprache] …")`, `[Bewegung]`, `[Objekte]`.

## Schnittstellen (nicht ohne Absprache ändern)
- **Kern:** `baseDir`, `worldFile`, `keyFile`, `logLine(_:)`, `addHotkey(_ key: Int, _ name: String, _ action:)`.
- **Bewegung → App:** `Kopfsteuerung.verbinden()`, `.tastenRegistrieren()`, `.kameraAktualisieren(_ camera: SCNNode)` (90×/s, setzt Sichtfeld), `.renderDelegate(for: camera)` (Orientierung im Render-Callback, in main.swift als `view.delegate` gesetzt), `.blickrichtung() -> (x, y, z)`, `.verbunden`, `.stereoEinrichten(in:mono:)` (nach dem HUD-Aufbau), `.beenden()` (in `applicationWillTerminate`, Box zurück in Kinomodus; SIGTERM/SIGINT/SIGHUP fängt Bewegung selbst ab).
- **Objekte → App/Claude:** `World.scene`, `World.camera` (Kamera-Knoten; Objekte erzeugt ihn, Bewegung bewegt ihn), `World.apply(tool:input:) -> String`, `World.summary() -> String`, `World.werkzeuge` (Tool-Schemas), `World.bauRegeln` (Text für den System-Prompt), `World.tastenRegistrieren(melden:)` (Tasten Z/K/L/N, aus main.swift aufgerufen).
- **Sprache → App:** `Gespraech(world:kontext:show:)`, `.starten()`. `kontext()` liefert Blickrichtung + `world.summary()`.
- **Befehlsformat Claude → Objekte (seit 23:15, CLI):** `claude -p` liefert per `--json-schema` erzwungen `{"antwort": "…", "aktionen": [{"werkzeug": name, "eingabe": {…}}]}`; `Claude.swift` reicht jedes `werkzeug` + `eingabe` unverändert an `World.apply(tool:input:)` weiter. `World.werkzeuge` beschreibt die erlaubten Werkzeuge. Objekte darf Tools hinzufügen/ändern, ohne Sprache zu fragen, solange dieses Muster bleibt.
- Signaturänderung nötig? Dem Planungs-Thread melden; der passt `main.swift` an und schreibt es hier rein.

## Tastenkürzel (alle Ctrl+Option + Taste, Carbon-Hotkeys, auch mit aufgesetzter Brille)
| Taste | Funktion | Bereich |
|---|---|---|
| **Q** | **Notausgang: App beenden** | Planung, immer zuerst registriert, nie umbelegen |
| Leertaste | Sprechen an/aus | Sprache |
| R / Y / P | Zentrieren / Gier umkehren / Nick umkehren | Bewegung |
| ] und = / - und [ (dt. Tastatur: + und ´ / ß und ü) | Sichtfeld größer / kleiner | Bewegung |
| M / G | Mikrofon wechseln / Gesprächsmodus umschalten | Sprache |
| frei für Sprache | S | |
| X | VR-3D / Kino umschalten | Bewegung |
| W / A / S / D **ohne** Ctrl+Option | Laufen (nur im VR-3D-Modus aktiv, eigene Signatur „LAUF“; blockiert solange diese Tasten systemweit!) | Bewegung |
| frei für Bewegung (mit Ctrl+Option) | W, A, D | |
| T / F / V / Pfeil ↑ ↓ | TV↔Leinwand / größer / kleiner / höher / tiefer (geplant) | Objekte |
| C | Auf die Couch (geplant) | Bewegung |
| Z / K / L / N | Rückgängig / schnell speichern / laden / neue Welt | Objekte |
Andere Tasten vorher hier eintragen lassen.

## Bauen und neu starten: immer nur einer gleichzeitig
Nur über das gemeinsame Skript, nie `build.sh` direkt:
```
osascript: do shell script "/bin/bash ~/psvr-kino/welt/plan/bauen.sh <sprache|bewegung|objekte|planung> 2>&1 | tail -40"
```
- Das Skript setzt `plan/BUILD.lock`, beendet die laufende App, baut **alle** Dateien, startet die App neu und löst die Sperre.
- Exit 3 / „GESPERRT“ = ein anderer Thread baut gerade. 1–2 Minuten warten, dann erneut. Sperren älter als 10 Minuten gelten als verwaist.
- Option `--nicht-starten`: nur bauen; eine laufende App wird nicht beendet (läuft mit alter Fassung weiter), es wird nichts gestartet.
- Schlägt der Bau wegen einer **fremden** Datei fehl: nichts daran ändern, dem zuständigen Thread melden.
- Schlägt er wegen **deiner** Datei fehl: sofort reparieren oder deine Änderung zurücknehmen; der Bau ist gemeinsam.
- Vor dem Bauen per `md5` prüfen, dass deine Datei auf dem Mac der gewollten Fassung entspricht (`device_commit_files` lieferte schon mal eine alte Fassung aus).
- `device_commit_files` setzt Dateirechte zurück (kein +x). Skripte deshalb immer mit `/bin/bash …` aufrufen. Nach einem Commit ~15 s warten und `md5` prüfen; sonst kommt teils die alte Fassung an.
- Steuerung des Macs: `osascript` mit `do shell script`. `device_bash` läuft in einer Linux-VM und kann nicht bauen.
- `PSVR Fixbild.app` und `PSVR Welt.app` nie gleichzeitig laufen lassen (beide greifen auf die Brille zu).

## Fortschritt melden
Jeder Thread pflegt in seiner Aufgabendatei den Abschnitt „Stand“ (Datum, Uhrzeit, was erledigt/kaputt ist) und meldet größere Schritte dem Planungs-Thread. Der Planungs-Thread hält diese README aktuell.

## Benachrichtigungen zwischen Bereichen
- `welt.aufCouch`: Sprache sendet, Bewegung setzt auf den Sitzplatz (geplant).
- `welt.tvModus` (userInfo `modus` = `tv`|`leinwand`): Sprache sendet, Objekte schaltet um (geplant).
- `welt.zentrieren` (NotificationCenter): Sprache sendet sie bei „zentrieren/neu ausrichten/Mitte“, Bewegung ruft dann `head.recenter()` auf. Mikrofon-Stumm-Taste der Brille (Byte 0, Bit 0x08) zentriert ebenfalls (Bewegung, seit 23:36, Belegung noch mit echten Drücken zu prüfen).

## Bekannte Fakten
- Seit 23:24 signiert `build.sh` mit dem Apple-Development-Zertifikat des Macs (statt ad hoc). Dadurch bleiben Mikrofon- und Spracherkennungsrechte über Neubauten erhalten. Nach der Umstellung muss die Person sie einmal neu bestätigen.
- `SCNFloor` rendert auf diesem Mac nicht → Boden ist `SCNPlane` + Gitter.
- Kinomodus-Befehle 0x17 (Headset an) und 0x23 (VR-Modus aus) an HID UsagePage 65280; ohne sie zeigt die Box die USB-Meldung.
- Gyro: HID UsagePage 65281, 64-Byte-Berichte, 2 Proben bei Offset 16 und 32, 0,00105 rad/s pro LSB.
- Carbon-Hotkeys funktionieren (log.txt bestätigt). Mikrofon- und Spracherkennungsrechte sind erteilt.
- Letzter Sprechtest: leerer Text erkannt. Standard-Mikrofon ist vermutlich AirPods Pro (Bluetooth).
- Aufteilung in Bereichsdateien am 04.12. um 23:04 gebaut und gestartet, Tastenkürzel alle „ok“.
