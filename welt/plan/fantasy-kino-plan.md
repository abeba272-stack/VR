# Umsetzungsplan: PSVR Fantasy-Kino („PSVR Welt“)

Erstellt am: 05.12.2026 (Planung & Brainstorming)  
Ziel: Detaillierte, schrittweise Arbeitsvorlage für Claude Code zur Umsetzung in `~/psvr-kino/welt/`.  
Grundlage: Bestehende Architektur aus [plan/README.md](README.md), [main.swift](../main.swift), [Objekte.swift](../Objekte.swift), [Bewegung.swift](../Bewegung.swift), [Bewegung_Stereo.swift](../Bewegung_Stereo.swift), [Sprache.swift](../Sprache.swift), [Claude.swift](../Claude.swift) und ScreenCaptureKit-Referenz in [fixbild/main.swift](../../fixbild/main.swift).

---

## 1. Festgelegte Zielvorgaben (alle 15 Entscheidungen)

1. **Setting & Größe:** Eine **geräumige, stilisierte Fantasy-Halle** – groß genug für einen großen Fernseher und Fantasy-Kreaturen, aber kompakt gehalten (z. B. ~10 × 12 m Grundfläche, ~5,5 m Deckenhöhe), da man sich hauptsächlich sitzend vor dem Mac aufhält.
2. **Außenwirkung & Geborgenheit:** **Überdachter Innenraum (Halle) mit großen Fenstern** in den Sonnenuntergang (leichter zu rendern als eine offene Landschaft und wirkt geborgener).
3. **Stil:** **Stilisiert und märchenhaft** (klare Formen, matte/warme Materialien, stimmige Silhouetten – bewusst nicht fotorealistisch, da dies auf PSVR1 / 60 Hz am Mac nicht überzeugt).
4. **Lichtstimmung:** **Sonnenuntergang** (warmes goldenes, oranges und leicht violettes Abendlicht durch die großen Hallenfenster + warme Innenlichter).
5. **Sitzplatz & Kreaturen:** Eine **Couch**, auf die man sich direkt setzen kann, plus **Fantasy-Kreaturen** wie **Drachen** (`drache.usdz` existiert bereits), **Feen** (mit Lichtschein und leichtem Schweben), **Zwerge** und **Elfen**.
6. **Bildschirm-Form:** Ein großer **Fernseher im Holzrahmen** (auf Konsole/Podest), zusätzlich **per Taste und Sprache umschaltbar auf eine schwebende Kino-Leinwand**.
7. **Abstand, Größe & Krümmung:** Etwa **2,5 m Abstand** von der Couch, ca. **100 Zoll** Diagonale (~2,21 m × 1,25 m bei 16:9), **leicht gebogen (Curved)** gegen Randunschärfe in der PSVR1.
8. **Desktop-Inhalt & Einsatzzweck:** **Kompletter MacBook-Hauptbildschirm**. Hauptfokus sind **Filme/YouTube**, aber so gut wie möglich auf **Lesbarkeit und Filmwiedergabe** optimiert (mit dem realistischen Wissen, dass kleiner Text/Code in der PSVR1-Auflösung grenzwertig bleibt).
9. **Bildschirm-Anpassung:** Größe, Abstand und Höhe sollen **per Taste und Sprache** veränderbar sein.
10. **Sitz-Funktion:** Zum Start **ein fester Befehl „Auf die Couch“** (plus Hotkey), später erweiterbar auf weitere Plätze.
11. **Bewegung & Komfort:** Bestehendes Laufen/Drehen per Tastatur (`W/A/S/D`, `Q/E`, Pfeiltasten) reicht völlig. **Keine Kollision** und **keine Teleportation** nötig.
12. **Framerate-Ziel:** **30 FPS** reichen locker aus – schafft viel GPU-/CPU-Puffer auf dem M1 MacBook Pro für Halle, Kreaturen und Live-Desktop-Capture.
13. **Sprache & Leben:** **Sprachsteuerung (Claude + ElevenLabs)** bleibt beim Sitzen voll aktiv. Leichte, ruhige Animationen wie **schwebende Feen mit Lichtschein** (und optional subtiles Atmen der Kreaturen) sind gewünscht.
14. **Startwelt:** Die neue Fantasy-Halle wird als Standardwelt in `~/psvr-kino/welt/welt.json` gespeichert. Die **alte Welt bleibt gesichert** (unter `welten/`).
15. **Kostenlose 3D-Modelle:** Kein kostenpflichtiges Tripo-Abo – stattdessen Kombination aus kostenlosen CC0-Bibliotheken, kostenlosen KI-Spaces und Blender.

---

## 2. Kostenlose 3D-Asset-Strategie (Ersatz für Tripo)

Da kostenpflichtiges Tripo entfällt und das M1 MacBook Pro begrenzten Arbeitsspeicher hat, gilt folgende 3-stufige Pipeline passend zu `~/psvr-kino/welt/modelle/importieren.py`:

1. **Möbel & Hallen-Architektur (sauberste Geometrie):**
   - **Poly Haven** (100 % CC0, ohne Login), **Sketchfab** (Filter: *Downloadable* + *CC0*, oft direkt `.glb`/`.usdz`) und **BlenderKit** (Free-Tier direkt in Blender) für Couch, Holztisch/Lowboard, Teppich, Bücherregal, Stehlampen.
   - Architekturteile (Steinboden, Wände, Deckenbalken, gotische/märchenhafte Fensterbögen, Holzrahmen für den Fernseher) direkt per **Blender-Python-Skript** (analog zu `modelle_bauen.py`) mit stilisierten Materialien erzeugen.
2. **Fantasy-Kreaturen (kostenlose KI-Generierung):**
   - Bestehend: `drache.usdz` liegt bereits fertig in `~/psvr-kino/welt/modelle/usdz/drache.usdz`.
   - Neu: **Fee**, **Zwerg**, **Elf** (und weitere Wunschwesen) kostenlos im Browser über **Hunyuan3D 2 / 2.1** oder **TRELLIS.2** auf **Hugging Face Spaces** aus stilisierten Einzelobjekt-Bildern (Muster wie in `ANLEITUNG-gemini-tripo.md`: weißer Hintergrund, 3/4-Ansicht, kein Boden/Schlagschatten) als `.glb` generieren.
   - Die `.glb`-Dateien in `~/psvr-kino/welt/modelle/eingang/` ablegen und mit `/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python modelle/importieren.py -- 3500` in schlanke `.usdz`-Dateien (max. 3.000–4.000 Dreiecke) umwandeln.
3. **Optional Blender MCP mit Claude:**
   - Über einen Blender-MCP-Server kann Claude Maße (echte Meter), Nullpunkt (`y = 0` auf dem Boden) und Ausrichtung (`+z`/`-z`) direkt in Blender kontrollieren, bevor exportiert wird.
4. **Performance-Budget (für sichere 30+ FPS auf M1):**
   - Pro Welt maximal ~15 detaillierte KI-/Import-Modelle; möglichst wenige einzelne SceneKit-Knoten (Hallen-Grundstruktur zusammengefasst statt 100 Einzelsteine); geteilte Geometrien in `Objekte.swift` beibehalten.

---

## 3. Technische Leitplanken im bestehenden Code

- **Reine Apple-Frameworks, kein Fremdcode:** `AppKit`, `SceneKit`, `SpriteKit`, `Metal`, `MetalKit`, `ScreenCaptureKit`, `CoreMedia`, `CoreVideo`, `Speech`, `AVFoundation`, `Carbon`, `CoreAudio`, `AudioToolbox`.
- **Licht-Limit in SceneKit beachten:** `Objekte.swift` definiert `maxLampenMitLicht = 6` (SceneKit unterstützt maximal 8 Lichter pro Objekt: Sonne + Umgebungslicht + 6 Punkt-/Spotlichter). Daher Feen/Kristalle primär über selbstleuchtende Materialien (`emission`) erstrahlen lassen und echte Punktlichter sparsam (z. B. 1–2 warme Kamin-/Lampenlichter + 1–2 Feenlichter + Sonnenuntergangs-Richtungslicht) verteilen.
- **Hotkeys abstimmen:** Alle neuen `Ctrl+Option`-Tasten müssen in `plan/README.md` eingetragen werden. Bereits belegt: `Q` (Notausgang), `Space`, `R`, `Y`, `P`, `X`, `+`/`=`/`]`/`-`/`ß`/`[`/`ü`, `M`, `G`, `Z`, `K`, `L`, `N`. Frei für neue Funktionen z. B.: `C` (Couch), `T` (TV/Leinwand), `F`/`V` oder `H`/`J` bzw. `↑`/`↓` mit `Ctrl+Option` (TV-Größe/Abstand/Höhe).
- **Bau-Regel:** Immer nur über `/bin/bash ~/psvr-kino/welt/plan/bauen.sh <bereich>` bauen (nie `build.sh` direkt). Vorhandene `Ctrl+Opt+Q`-Logik und `kopf.beenden()` in `main.swift` / `Bewegung.swift` unangetastet lassen.

---

## 4. Modulare Phasen & Meilensteine

### Phase 0: Sicherung & 30-FPS-Basis
**Ziel:** Bestehende Welt schützen und Render-Takt sauber auf 30 FPS vorbereiten.

- **M0.1 – Alte Welt sichern:**
  - Aktuelle `~/psvr-kino/welt/welt.json` vor jeder Änderung als `~/psvr-kino/welt/welten/alt-aussenwelt.json` kopieren (zusätzlich zu `modelltest.json` und `vorher-modelltest.json`).
  - Prüfen, dass `weltLaden("alt-aussenwelt")` sie jederzeit zurückholt.
- **M0.2 – 30-FPS-Modus sauber schalten:**
  - In `Bewegung_Stereo.swift` prüfen, wie `StereoEinstellungen.bildrate` (aktuell Standard `60`) verwendet wird: falls `MTKView.preferredFramesPerSecond` oder das Render-Intervall noch fest auf `60` steht, sauber an `einst.bildrate` koppeln und `stereo.json` auf `bildrate: 30` konfigurierbar machen (Kopf-Sensorik läuft unabhängig weiter mit hoher Rate, sodass keine Verzögerung im Tracking entsteht).
- **Abnahmekriterium Phase 0:**
  - `alt-aussenwelt.json` existiert unter `welten/`.
  - `welt/log.txt` zeigt stabil `Stereo: 30 Bilder/s` ohne Stottern beim Umschauen.

---

### Phase 1: Märchenhafte Fantasy-Halle im Sonnenuntergang & „Auf die Couch“
**Ziel:** Der komplette 3D-Raum steht mit stimmiger Atmosphäre, Couch, Fantasy-Kreaturen und Sitz-Befehl.

- **M1.1 – Hallen-Architektur & Möbel-Assets erstellen (`welt/modelle/`):**
  - Hallen-Grundstruktur (kompakt ca. 10 × 12 m, Höhe ~5,5 m): warmer Stein-/Holzboden, Balken- oder Gewölbedecke, Pfeiler und **große gotische/märchenhafte Fensteröffnungen** auf einer oder zwei Seiten (wichtig: **nicht direkt hinter dem Fernseher**, damit das Sonnenlicht nicht blendet – am besten seitlich links/rechts oder schräg hinter dem Blickfeld Richtung Westen!).
  - Möbel im stilisierten Fantasy-Look: gemütliche **Couch** (mit Platz für die Kamera davor/darauf auf Sitzhöhe ~1,15 m), Teppich, niedriges **Holz-Lowboard / Sideboard** in 2,5 m Abstand vor der Couch, optional Bücherregal, Steh-/Kristalllampen, Pflanzen.
  - Alles nach `modelle/usdz/` exportieren (max. 3.500 Dreiecke je Einzelmodell, Ursprung `y = 0`).
- **M1.2 – Fantasy-Kreaturen beschaffen & einbinden (`welt/modelle/` + `Objekte.swift`):**
  - Vorhanden: `drache.usdz`.
  - Neu über Hugging Face Spaces (Hunyuan3D-2 / TRELLIS.2) + `importieren.py`: mindestens **`fee`**, **`zwerg`**, **`elf`** (plus optional `kristall`, `buecherregal`, `teppich`, `couch`, `lowboard`).
  - In `Objekte.swift` alle neuen Formen als feste Formen (inkl. sinnvoller deutscher Synonyme und realistischer Standardgrößen in Metern) registrieren, damit Claude sie direkt platzieren kann.
- **M1.3 – Sonnenuntergangs-Licht & Himmel (`Objekte.swift`):**
  - Neue Tageszeit **`sonnenuntergang`** (oder erweiterte `"abend"`-Palette) in `umgebung`:
    - Himmel-Würfelkarte mit warmem Verlauf (tiefes Gold/Orange am Horizont über den Fenstern, Übergang zu warmem Violett/Indigo oben, zarte erste Sterne im Zenith).
    - Warm-goldenes Haupt-Richtungslicht (`SCNLight.Type.directional`) schräg durch die großen Hallenfenster, sanftes warmes Umgebungslicht (`ambient`), dazu maximal 4–5 gezielte Punktlichter (Feen, Wandfackeln/Kristalle) innerhalb des `maxLampenMitLicht = 6`-Limits.
- **M1.4 – Sitz-Funktion „Auf die Couch“ (`Bewegung.swift` + `Sprache.swift` + `Objekte.swift`):**
  - In `World` (oder `welt.json`) einen definierbaren Sitz-Punkt (`sitzPosition` + `sitzBlickwinkel`, Standard = auf der Couch mit Blickrichtung zum TV in 2,5 m Abstand) hinterlegen.
  - `Bewegung.swift`: Observer für `Notification.Name("welt.aufCouch")` (analog zu `welt.zentrieren`), der `koerperPos` auf die Couch-Sitzhöhe (`y` anpassen, falls `koerperPos` bisher nur `x/z` ändert -> `y` für Sitzhöhe vs. Stehhöhe sauber unterstützen!) und `koerperGier` exakt Richtung Fernseher setzt sowie `head.recenter()` aufruft.
  - Hotkey `Ctrl+Opt+C` in `Bewegung.swift` + lokaler Sofort-Sprachbefehl in `Sprache.swift` („auf die couch“, „hinsetzen“, „auf das sofa“) ohne Claude-Wartezeit.
- **Abnahmekriterium Phase 1:**
  - Halle mit großen Fenstern in den Sonnenuntergang rendert flüssig bei ≥ 30 FPS.
  - Couch, Teppich, Lowboard und mindestens Drache, Fee, Zwerg und Elf sind im Raum sichtbar und stilistisch stimmig.
  - `Ctrl+Opt+C` sowie der Sprachbefehl *„Auf die Couch“* setzen die Blickposition exakt auf Augenhöhe vor den TV-Standort.

---

### Phase 2: MacBook-Desktop live auf gebogenem 100"-Holz-TV & schwebender Leinwand
**Ziel:** Der echte MacBook-Hauptbildschirm erscheint live, scharf und gebogen im Fantasy-Raum – umschaltbar und per Taste/Sprache anpassbar.

- **M2.1 – Live-ScreenCaptureKit-Modul (`welt/Bildschirm.swift` + `build.sh`):**
  - `build.sh` erweitern: `-framework ScreenCaptureKit -framework CoreMedia -framework CoreVideo` beim `swiftc`-Aufruf ergänzen und `NSScreenCaptureUsageDescription` in `Info.plist` eintragen.
  - Neue Klasse `MacBildschirmCapture` in `Bildschirm.swift` (angelehnt an `fixbild/main.swift`, aber auf `CVMetalTextureCache` / `MTLTexture` optimiert):
    - Über `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)` gezielt das **Hauptdisplay (MacBook-Display)** auswählen (nicht `SIE HMD`!).
    - Eigenes `PSVR Welt`-Fenster per `exceptingWindows` ausschließen, falls im Testbetrieb oder gespiegelt auf demselben Display gerendert wird.
    - `SCStreamConfiguration`: 30 fps (`minimumFrameInterval = CMTime(value: 1, timescale: 30)`), native/scharfe Auflösung (z. B. volle Retina-Skalierung des Hauptdisplays bis max. 2560×1440 / 2880×1800 je nach M1-Last, `pixelFormat = kCVPixelFormatType_32BGRA`, `showsCursor = true`, `queueDepth = 3`).
    - Zero-Copy-Übergabe per `CVMetalTextureCacheCreateTextureFromImage` an eine geteilte `MTLTexture`, die das `SCNMaterial` der Leinwand nutzt (sauber thread-sicher mit dem Render-Loop synchronisiert!).
    - Hinweis zur Erlaubnis: Beim ersten Start nach Einbau einmalig Bildschirmaufnahme-Berechtigung unter macOS für `PSVR Welt.app` bestätigen (bleibt dank Apple-Development-Signatur in `build.sh` über Neubauten erhalten).
- **M2.2 – Gebogene 100"-Geometrie & Holzrahmen-TV vs. schwebende Leinwand (`Objekte.swift` / `Bildschirm.swift`):**
  - **Gebogene Screen-Geometrie (`SCNGeometry` aus Code):**
    - Ein 16:9-Zylindersegment aus ca. 24–32 horizontalen Segmenten erzeugen (Standard: ~100 Zoll Diagonale = ~2,21 m Breite × ~1,25 m Höhe, leichte Krümmung z. B. Radius 3,8–4,5 m konkav zur Couch, saubere UV-Koordinaten von `0..1` ohne Verzerrung).
    - Material des Bildschirms: `emission.contents = liveScreenTexture`, `diffuse.contents = NSColor.black`, `lightingModel = .constant` – so leuchtet das Mac-Bild selbstständig farbtreu, ohne vom orangen Sonnenuntergangslicht verfärbt zu werden.
    - Schärfe-Tuning für Film + Text: `minificationFilter = .linear`, `magnificationFilter = .linear`, `mipFilter = .linear` (alternativ `.none` gegen Flimmern bei kleinem Text testen und dokumentieren), `maxAnisotropy = 8`.
  - **Modus 1 – Großer Fernseher mit Holzrahmen (`modus = "tv"`):**
    - Stilisierter Fantasy-Holzrahmen rund um die gebogene Screen-Geometrie (mitpassend gebogen oder als sauber umschließende Blende) auf dem Lowboard in ~2,5 m Abstand vor der Couch.
  - **Modus 2 – Schwebende Kino-Leinwand (`modus = "leinwand"`):**
    - Holzrahmen/Standfuß ausblenden, Screen-Größe größer skalierbar (z. B. 130–160 Zoll, frei schwebend über dem Couchbereich leicht geneigt/auf angenehmer Blickhöhe), optional mit dezenter magischer Lichtkante.
  - **Umschaltung:** Sofort per Hotkey `Ctrl+Opt+T` sowie per Sprache („schwebende Leinwand“, „zurück zum Fernseher“).
- **M2.3 – Dynamische TV-/Leinwand-Steuerung per Taste & Sprache (`Objekte.swift` + `Bewegung.swift` + `Sprache.swift`):**
  - Zustand persistent in `WorldState` (oder `welt/kino.json` als Teil von `welt.json`) speichern: `modus` (`tv`/`leinwand`), `groesse` (Faktor, Standard `1.0` = ~100 Zoll), `abstand` (Standard `2.5` m), `hoehe` (Mittelpunktshöhe über Boden), `kruemmung`.
  - Hotkeys (in `plan/README.md` dokumentieren!):
    - `Ctrl+Opt+T`: zwischen Holz-Fernseher und schwebender Leinwand umschalten.
    - `Ctrl+Opt+↑ / ↓`: Bildschirm höher / tiefer (oder alternativ Abstand näher / weiter).
    - `Ctrl+Opt+F / V` (oder frei wählbare freie Tasten): Bildschirm größer / kleiner bzw. näher / weiter.
  - Claude-Werkzeug in `World.werkzeuge`: z. B. `fernseher_einstellen` (`modus`, `groesse`, `abstand`, `hoehe`, `kruemmung`, `sichtbar`), sodass natürliche Sätze wie *„Mach den Fernseher 20 Prozent größer“*, *„Zieh die Leinwand einen halben Meter näher“* oder *„Schalt auf die schwebende Leinwand um“* exakt funktionieren.
- **Abnahmekriterium Phase 2:**
  - Kompletter MacBook-Hauptbildschirm (inkl. Mauszeiger und laufendem YouTube/Video) läuft flüssig mit ≥ 30 FPS auf dem gebogenen 100"-Holz-TV in 2,5 m Abstand.
  - `Ctrl+Opt+T` und Sprachbefehl wechseln nahtlos zwischen Holz-TV und schwebender Leinwand.
  - Größe, Abstand und Höhe lassen sich per Taste und Sprache anpassen und bleiben nach Neustart erhalten.

---

### Phase 3: Lebendige Fantasy-Atmosphäre, Sprach-Feinschliff & neue Startwelt
**Ziel:** Feen schweben mit Lichtschein, Sprachbefehle + ElevenLabs laufen rund beim Sitzen, und die Halle startet standardmäßig beim Öffnen der App.

- **M3.1 – Sanfte Kreaturen-Animation & Feen-Lichtschein (`Objekte.swift`):**
  - Beim Laden/Erzeugen bestimmter Formen in `Objekte.swift` leichte, GPU-schonende `SCNAction.repeatForever`-Animationen anhängen:
    - **Feen:** Sanftes vertikales Auf- und Abschweben (±0,12 m über 3–4 s mit `easeInEaseOut`), zarte Dreh-/Pendelbewegung und ein warmer leuchtender Lichtschein (`emission` + bei bis zu 2 Hauptfeen echtes warmes Punktlicht innerhalb `maxLampenMitLicht = 6`).
    - **Drache, Elf, Zwerg:** Ganz subtiles langsames Atmen/Wiegen (z. B. ±1,5 % vertikales Skalieren oder leichtes Kopfwippen alle 4–5 s), damit der Raum lebendig wirkt, aber beim Filmschauen nicht unruhig wird.
  - Optional per Werkzeug/Sprache abschaltbar (`bewegung: an/aus`), falls man maximale Ruhe beim Schauen will.
- **M3.2 – Sprache, ElevenLabs & Fehler-Rücklauf härten (`Sprache.swift` + `Claude.swift`):**
  - Echter End-to-End-Sprachtest aus der Couch-Position mit `PSVR Welt.app` (Ctrl+Opt+Leertaste und Gesprächsmodus `Ctrl+Opt+G`), inklusive Verifikation von Mikrofonwahl, ElevenLabs-Stimme aus `.env` und HUD-Lesbarkeit in Stereo-3D.
  - Rückgabewerte aus `World.apply(tool:input:)` prüfen: beginnt eine Rückmeldung mit `"Fehler"`, diese verständlich ans HUD melden und im kurzen Gesprächskontext für die nächste `claude -p`-Runde vermerken, damit Claude sich bei ungültigen Objekt-/Koordinatenwerten korrigieren kann.
  - System-Prompt / `World.bauRegeln` in `Objekte.swift` um den Hinweis auf die Fantasy-Halle, die neuen Kreaturen (`fee`, `zwerg`, `elf`, `drache`), die Couch und das Werkzeug `fernseher_einstellen` ergänzen.
- **M3.3 – Finale Fantasy-Halle komponieren & als Standardwelt setzen:**
  - Eine liebevoll eingerichtete, stimmige Startszene aufbauen (Couch auf Teppich, großer gebogener Holz-TV auf Lowboard in 2,5 m Abstand, große Fenster in den Sonnenuntergang, warme Lichter, Drache auf Galerie/Ecke, schwebende Feen mit Lichtschein, Zwerg & Elf als stimmige Begleiter).
  - Als `~/psvr-kino/welt/welt.json` (und Sicherungskopie `~/psvr-kino/welt/welten/fantasy-kino.json`) speichern.
- **Abnahmekriterium Phase 3:**
  - Doppelklick auf `PSVR Welt.app` (mit BetterDisplay RGB voller Bereich) startet direkt in der Fantasy-Sonnenuntergangs-Halle.
  - Man sitzt per `Ctrl+Opt+C` oder „Auf die Couch“ bequem vor dem gebogenen 100"-Holz-TV mit laufendem Mac-Desktop, schaltet per `Ctrl+Opt+T` auf die schwebende Leinwand um, schaut Videos flüssig bei 30+ FPS und kann jederzeit per Sprache mit Claude & ElevenLabs Kreaturen oder Licht anpassen.

---

## 5. Kurz-Checkliste für Claude vor der Umsetzung

1. **Immer zuerst lesen:** `welt/plan/README.md` + die jeweilige Bereichsdatei (`objekte.md`, `bewegung.md`, `sprache.md`).
2. **Alte Welt sichern** (`M0.1`), bevor `welt.json` geändert wird.
3. **Neue Hotkeys vorab in `plan/README.md` eintragen**, damit keine Doppelbelegung entsteht.
4. **Nach jeder Phase bauen und testen** mit:
   `/bin/bash ~/psvr-kino/welt/plan/bauen.sh <bereich>`
5. **Protokoll & FPS prüfen:** `~/psvr-kino/welt/log.txt` auf `Stereo: 30 Bilder/s` (oder höher), Audio-/ElevenLabs-Zeiten und Fehlerfreiheit kontrollieren.
