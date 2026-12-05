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
6. **Bildschirm-Form (Nachtrag 01:25):** Standard beim Sitzen ist eine **große schwebende Kino-Leinwand (~160 Zoll, ≈ 3,5 m breit)**; ein **großer Fernseher im Holzrahmen (~100 Zoll)** auf Konsole/Podest bleibt als **zweiter Modus per Taste (`Ctrl+Opt+T`) und Sprache** umschaltbar.
7. **Abstand, Größe & Krümmung:** Etwa **2,5 m Abstand** von der Couch, **leicht gebogen (Curved)** gegen Randunschärfe in der PSVR1. Standardgröße **~160 Zoll** (~70° Blickwinkel, ≈ 650–700 px Breite in der Brille), per `F`/`V` und Sprache **bis ca. 200 Zoll** vergrößerbar.
8. **Desktop-Inhalt & Einsatzzweck (Korrektur Claude):** **Kompletter MacBook-Hauptbildschirm im erweiterten Modus (nicht gespiegelt)** – bei Spiegelung würde der Fernseher die VR-App und damit sich selbst abfilmen. Hauptfokus sind **Filme/YouTube**; 100" in 2,5 m bekommt in der Brille nur ~450 px Breite, ~160" liefert ~650–700 px – Videos wirken gut, kleiner Text/Code bleibt nur stark vergrößert oder beim Vorbeugen lesbar.
9. **Bildschirm-Anpassung:** Größe, Abstand und Höhe sollen **per Taste und Sprache** veränderbar sein.
10. **Sitz-Funktion:** Zum Start **ein fester Befehl „Auf die Couch“** (plus Hotkey), später erweiterbar auf weitere Plätze.
11. **Bewegung & Komfort:** Bestehendes Laufen/Drehen per Tastatur (`W/A/S/D`, `Q/E`, Pfeiltasten) reicht völlig. **Keine Kollision** und **keine Teleportation** nötig.
12. **Framerate-Ziel (Korrektur Claude & Person):** **60 Bilder/s bleiben fest aktiv** (nicht 30 FPS). In VR wird das Bild beim Kopfdrehen nur so oft neu gezeichnet wie die Render-Rate – 30 FPS ruckeln sichtbar und verursachen schnell Übelkeit; der M1 schafft 60 FPS für die Halle.
13. **Sprache & Leben:** **Sprachsteuerung (Claude + ElevenLabs)** bleibt beim Sitzen voll aktiv. Leichte, ruhige Animationen wie **schwebende Feen mit Lichtschein** (und optional subtiles Atmen der Kreaturen) sind gewünscht.
14. **Startwelt:** Die neue Fantasy-Halle wird als Standardwelt in `~/psvr-kino/welt/welt.json` gespeichert. Die **alte Welt bleibt gesichert** (unter `welten/`).
15. **Kostenlose 3D-Modelle:** Kein kostenpflichtiges Tripo-Abo – stattdessen Kombination aus kostenlosen CC0-Bibliotheken, kostenlosen KI-Spaces und Blender.
16. **Tastatur-Kamera (später, Phase 4):** Eine Apple-Kamera (z. B. iPhone Continuity Camera / Schreibtischansicht bzw. Mac-Kamera auf die Tastatur) soll live in die Fantasy-Welt eingeblendet – und bei Bedarf aufgezeichnet – werden können, damit man die physische Tastatur mit aufgesetzter Brille sieht.
17. **Hand- & Gestentracking (später, Phase 4):** Auf demselben Kamera-Stream soll Apples eingebautes `Vision`-Framework (`VNDetectHumanHandPoseRequest`) Hand- und Fingerposen erkennen können. **Wichtig:** Welche Geste welche Aktion auslöst, entscheidet die Person erst später – Claude **muss** beim Erreichen von Phase 4 zuerst aktiv danach fragen.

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
4. **Performance-Budget (für sichere 60 FPS auf M1):**
   - Pro Welt maximal ~15 detaillierte KI-/Import-Modelle; möglichst wenige einzelne SceneKit-Knoten (Hallen-Grundstruktur zusammengefasst statt 100 Einzelsteine); geteilte Geometrien in `Objekte.swift` beibehalten.

---

## 3. Technische Leitplanken im bestehenden Code

- **Reine Apple-Frameworks, kein Fremdcode:** `AppKit`, `SceneKit`, `SpriteKit`, `Metal`, `MetalKit`, `ScreenCaptureKit`, `CoreMedia`, `CoreVideo`, `Speech`, `AVFoundation`, `Carbon`, `CoreAudio`, `AudioToolbox`.
- **Licht-Limit in SceneKit beachten:** `Objekte.swift` definiert `maxLampenMitLicht = 6` (SceneKit unterstützt maximal 8 Lichter pro Objekt: Sonne + Umgebungslicht + 6 Punkt-/Spotlichter). Daher Feen/Kristalle primär über selbstleuchtende Materialien (`emission`) erstrahlen lassen und echte Punktlichter sparsam (z. B. 1–2 warme Kamin-/Lampenlichter + 1–2 Feenlichter + Sonnenuntergangs-Richtungslicht) verteilen.
- **Hotkeys abstimmen:** Alle neuen `Ctrl+Option`-Tasten müssen in `plan/README.md` eingetragen werden. Bereits belegt: `Q` (Notausgang), `Space`, `R`, `Y`, `P`, `X`, `+`/`=`/`]`/`-`/`ß`/`[`/`ü`, `M`, `G`, `Z`, `K`, `L`, `N`. Frei für neue Funktionen z. B.: `C` (Couch), `T` (TV/Leinwand), `F`/`V` oder `H`/`J` bzw. `↑`/`↓` mit `Ctrl+Option` (TV-Größe/Abstand/Höhe).
- **Bau-Regel:** Immer nur über `/bin/bash ~/psvr-kino/welt/plan/bauen.sh <bereich>` bauen (nie `build.sh` direkt). Vorhandene `Ctrl+Opt+Q`-Logik und `kopf.beenden()` in `main.swift` / `Bewegung.swift` unangetastet lassen.

---

## 4. Modulare Phasen & Meilensteine

### Phase 0: Sicherung & 60-FPS-Prüfung
**Ziel:** Bestehende Welt schützen und volle 60 FPS beibehalten.

- **M0.1 – Alte Welt sichern:** *(erledigt)*
  - Aktuelle `~/psvr-kino/welt/welt.json` als `~/psvr-kino/welt/welten/alt-aussenwelt.json` gesichert (zusätzlich zu `modelltest.json` und `vorher-modelltest.json`).
  - Prüfen, dass `weltLaden("alt-aussenwelt")` sie jederzeit zurückholt.
- **M0.2 – 60-FPS-Basis beibehalten:** *(entfällt als Drosselung – Korrektur 01:23)*
  - `StereoEinstellungen.bildrate` bleibt auf **60 Bilder/s**, um Ruckeln beim Kopfdrehen und Übelkeit zu vermeiden.
- **Abnahmekriterium Phase 0:**
  - `alt-aussenwelt.json` existiert unter `welten/`.
  - `welt/log.txt` zeigt weiterhin stabil `Stereo: 60 Bilder/s`.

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
  - Halle mit großen Fenstern in den Sonnenuntergang rendert flüssig bei 60 FPS (im Stand dokumentieren, falls die Aufnahme darunter drückt).
  - Couch, Teppich, Lowboard und mindestens Drache, Fee, Zwerg und Elf sind im Raum sichtbar und stilistisch stimmig.
  - `Ctrl+Opt+C` sowie der Sprachbefehl *„Auf die Couch“* setzen die Blickposition exakt auf Augenhöhe vor den TV-Standort.

---

### Phase 2: MacBook-Desktop live auf schwebender 160"-Leinwand & 100"-Holz-TV
**Ziel:** Der echte MacBook-Hauptbildschirm erscheint live, scharf und gebogen im Fantasy-Raum – umschaltbar und per Taste/Sprache anpassbar.

- **M2.1 – Live-ScreenCaptureKit-Modul (`welt/Objekte_Bildschirm.swift`, `build.sh` schon erweitert):**
  - `build.sh` kompiliert bereits `*.swift` inkl. `ScreenCaptureKit`, `CoreMedia`, `CoreVideo` und `NSScreenCaptureUsageDescription`.
  - Neue Datei `Objekte_Bildschirm.swift` (angelehnt an `fixbild/main.swift`, optimiert über `CVMetalTextureCache` / `MTLTexture`):
    - **Erweiterter Desktop Pflicht:** Gezielt das **Hauptdisplay (MacBook-Display)** erfassen, nicht `SIE HMD`. Erkennen und ins HUD/Log melden, falls der Mac noch auf *Spiegeln* steht (sonst filmt der Fernseher die VR-App selbst).
    - Eigenes `PSVR Welt`-Fenster im Testbetrieb ohne Brille per `exceptingWindows` ausschließen.
    - `SCStreamConfiguration`: 60 fps (`minimumFrameInterval = CMTime(value: 1, timescale: 60)` bzw. passend zur Display-Rate), scharfe Auflösung (z. B. bis 2560×1440 / 2880×1800 je nach M1-Last, `pixelFormat = kCVPixelFormatType_32BGRA`, `showsCursor = true`, `queueDepth = 3`).
    - Zero-Copy-Übergabe per `CVMetalTextureCacheCreateTextureFromImage` an eine geteilte `MTLTexture`, die das `SCNMaterial` der Leinwand nutzt (sauber thread-sicher mit dem Render-Loop synchronisiert!).
    - Hinweis zur Erlaubnis: Beim ersten Start nach Einbau einmalig Bildschirmaufnahme-Berechtigung unter macOS für `PSVR Welt.app` bestätigen (bleibt dank Apple-Development-Signatur in `build.sh` über Neubauten erhalten).
- **M2.2 – Gebogene Screen-Geometrie: Schwebende 160"-Leinwand (Standard) & 100"-Holz-TV (`Objekte.swift` / `Objekte_Bildschirm.swift`):**
  - **Gebogene Screen-Geometrie (`SCNGeometry` aus Code):**
    - Ein 16:9-Zylindersegment aus ca. 24–32 horizontalen Segmenten (leichte Krümmung konkav zur Couch, saubere UV-Koordinaten `0..1`).
    - Material des Bildschirms: `emission.contents = liveScreenTexture`, `diffuse.contents = NSColor.black`, `lightingModel = .constant` – so leuchtet das Mac-Bild selbstständig farbtreu, ohne vom orangen Sonnenuntergangslicht verfärbt zu werden.
    - Schärfe-Tuning für Film + Text: `minificationFilter = .linear`, `magnificationFilter = .linear`, `mipFilter = .linear` (alternativ `.none` testen), `maxAnisotropy = 8`.
  - **Standard-Modus – Schwebende Kino-Leinwand (`modus = "leinwand"`):**
    - Ca. **160 Zoll** (≈ 3,5 m breit in ~2,5 m Abstand, ~70° Blickwinkel ≈ 650–700 px Breite in der PSVR1), frei schwebend ohne Rahmen oder mit dezenter magischer Lichtkante; per `F`/`V` und Sprache **bis ~200 Zoll** skalierbar.
  - **Zweiter Modus – Großer Fernseher mit Holzrahmen (`modus = "tv"`):**
    - Ca. **100 Zoll** (~2,21 m × 1,25 m) im stilisierten Fantasy-Holzrahmen auf dem Lowboard in ~2,5 m Abstand vor der Couch.
  - **Umschaltung:** Sofort per Hotkey `Ctrl+Opt+T` sowie per Sprache („schwebende Leinwand“, „zurück zum Fernseher“).
- **M2.3 – Dynamische TV-/Leinwand-Steuerung per Taste & Sprache (`Objekte.swift` + `Bewegung.swift` + `Sprache.swift`):**
  - Zustand persistent in `WorldState` (oder `welt/kino.json` als Teil von `welt.json`) speichern: `modus` (`tv`/`leinwand`), `groesse` (Faktor, Standard `1.0` = ~100 Zoll), `abstand` (Standard `2.5` m), `hoehe` (Mittelpunktshöhe über Boden), `kruemmung`.
  - Hotkeys (in `plan/README.md` dokumentieren!):
    - `Ctrl+Opt+T`: zwischen Holz-Fernseher und schwebender Leinwand umschalten.
    - `Ctrl+Opt+↑ / ↓`: Bildschirm höher / tiefer (oder alternativ Abstand näher / weiter).
    - `Ctrl+Opt+F / V` (oder frei wählbare freie Tasten): Bildschirm größer / kleiner bzw. näher / weiter.
  - Claude-Werkzeug in `World.werkzeuge`: z. B. `fernseher_einstellen` (`modus`, `groesse`, `abstand`, `hoehe`, `kruemmung`, `sichtbar`), sodass natürliche Sätze wie *„Mach den Fernseher 20 Prozent größer“*, *„Zieh die Leinwand einen halben Meter näher“* oder *„Schalt auf die schwebende Leinwand um“* exakt funktionieren.
- **Abnahmekriterium Phase 2:**
  - Kompletter MacBook-Hauptbildschirm (erweitert, inkl. Mauszeiger und YouTube/Video) läuft flüssig mit möglichst 60 FPS auf der schwebenden 160"-Leinwand und im 100"-Holz-TV-Modus.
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
  - Man sitzt per `Ctrl+Opt+C` oder „Auf die Couch“ bequem vor der schwebenden 160"-Leinwand (oder schaltet per `Ctrl+Opt+T` auf den 100"-Holz-TV um), schaut Videos flüssig bei 60 FPS und kann jederzeit per Sprache mit Claude & ElevenLabs Kreaturen, Größe oder Licht anpassen.

---

### Phase 4 (später): Tastatur-Kamera & Hand-Gestentracking in der Fantasy-Welt
**Ziel:** Die echte MacBook-/Schreibtisch-Tastatur per Apple-Kamera live in die Fantasy-Halle einblenden (und optional aufzeichnen) sowie über denselben Kamera-Stream Handgesten per `Vision` erkennen – damit man ohne Abnehmen der Brille tippen und Befehle steuern kann.

> **[!IMPORTANT] Pflicht-Rückfrage an die Person vor Umsetzung von Phase 4:**
> **Sobald wir bei Phase 4 angekommen sind, darf Claude NICHT eigenmächtig loscoden und Gesten fest verdrahten.** Claude **MUSS** die Person zuerst aktiv fragen:
> 1. Welche konkrete Apple-Kamera zum Einsatz kommt (iPhone Schreibtischansicht / MacBook-Kamera / externe Webcam) und ob Video-Aufzeichnung zusätzlich zur Live-Durchsicht gewünscht ist.
> 2. **Welche Gesten aus dem Baukasten (M4.3) die Person nutzen möchte und welche Aktion genau auf welche Geste gelegt werden soll** (plus bevorzugter Hotkey und Schutz vor Fehlauslösungen beim Tippen).

- **M4.1 – Kamera-Modul (`welt/Objekte_Kamera.swift` + `build.sh`):**
  - `build.sh`: `NSCameraUsageDescription` in `Info.plist` ergänzen (`AVFoundation` ist bereits gelinkt).
  - Neue Klasse `TastaturKamera` mit reinem `AVFoundation` (`AVCaptureSession` + `AVCaptureVideoDataOutput`, `kCVPixelFormatType_32BGRA`):
    - Kamerawahl über `AVCaptureDevice.DiscoverySession` mit Priorität:
      1. Apple **Schreibtischansicht / Integrationskamera** (`.deskViewCamera` auf macOS 13+/14+ via iPhone Continuity Camera – zeigt direkt von oben auf die Tastatur!),
      2. `.continuityCamera` / `.external` (externe USB- oder Schreibtisch-Kamera),
      3. `.builtInWideAngleCamera` als Fallback *(Hinweis: die eingebaute MacBook-Webcam filmt nach vorne auf Körper/Brille und sieht ohne Spiegel/Winkel die Tasten nicht)*.
    - Per Konfigurationsdatei oder Taste/Sprache umschaltbar zwischen erkannten Kameras (`Kamera wechseln`).
    - Zero-Copy-Übergabe über `CVMetalTextureCache` → `MTLTexture` (15–30 fps, nur aktiv wenn eingeschaltet, damit im normalen Filmbetrieb null Zusatzlast auf dem M1 entsteht).
- **M4.2 – Tastatur-Fenster in der Welt & optionale Aufzeichnung (`Objekte.swift` + `Sprache.swift`):**
  - Kleines, leicht geneigtes `SCNPlane`-Fenster (z. B. ~0,55 m × 0,35 m, selbstleuchtend über `emission.contents = kameraTexture`, dezent gerahmt als magische Tischplatte/Pergament) unterhalb des Blickfelds / vor der Couch-Sitzposition platzieren.
  - Position, Größe und Neigung speicherbar (z. B. in `welt.json`), sodass das Kamerabild in VR ungefähr dort schwebt, wo die echte Tastatur unter den Händen liegt.
  - Optionales Aufzeichnen als Video: Wenn „aufzeichnen“ gewünscht ist, neben der Live-Durchsicht einen schaltbaren `AVAssetWriter` (`.mp4`/`.mov` nach `~/psvr-kino/welt/aufnahmen/`, diesen Ordner unbedingt in `.gitignore` eintragen!).
  - Steuerung (bevorzugt per Hotkey – vorab in `plan/README.md` auf freie `Ctrl+Opt`-Taste wie `B` oder `I` eintragen – und per Sprache):
    - *„Tastatur zeigen“* / *„Tastaturkamera aus“*
    - *„Kamera wechseln“*
    - Optional *„Tastatur aufnehmen“* / *„Aufnahme stoppen“*
- **M4.3 – Hand- & Gestenerkennung über Apples `Vision`-Framework (`Objekte_Gesten.swift` + `build.sh`):**
  - **Technischer Aufbau (reines Apple-Framework, kein Fremdcode):**
    - `build.sh`: `-framework Vision` beim `swiftc`-Aufruf ergänzen.
    - Analyse läuft auf dem **bereits offenen `AVCaptureSession`-Stream** aus M4.1 (keine zweite Kamera-Sitzung nötig!).
    - Auswertung über `VNDetectHumanHandPoseRequest` (`maximumHandCount = 2`) auf einer eigenen Hintergrund-Queue, gedrosselt auf **15–20 Analysen pro Sekunde**, damit der 60-FPS-Stereo-Render-Loop völlig ungestört bleibt.
    - Auslesen der bis zu 21 Gelenkpunkte je Hand (`VNHumanHandPoseObservation`: Handgelenk, Daumenspitze, Zeige-/Mittel-/Ring-/Kleinfinger-Spitzen und Grundgelenke).
  - **Zuverlässigkeit & Schutz vor Fehlauslösungen:**
    - Nur Punkte mit hoher Erkennungssicherheit verwenden (`confidence >= 0.6`).
    - Statische Gesten erst nach kurzer **Haltezeit** (z. B. `0,35–0,6 s`) auslösen, gefolgt von einer **Abklingzeit (`Cooldown ~1,0 s`)** gegen Doppel-Trigger.
    - Kurze, klare **Rückmeldung** im VR-HUD (optional leiser Ton), sobald eine Geste erkannt wurde – sowie schneller Pausen-/Aus-Schalter für die Gestenerkennung, damit beim normalen Tippen oder Film-Essen nichts versehentlich schaltet.
  - **Ehrliche Grenzen (dem M1 + Einzelkamera geschuldet):**
    - Funktioniert ausschließlich im **Sichtfeld der aktiven Apple-Kamera** (ideal: iPhone mit Schreibtischansicht über Tastatur/Händen oder auf die Hände gerichtete Webcam; bei reiner MacBook-Frontkamera müssen die Hände vor den Bildschirm gehalten werden).
    - Eine einzelne 2D-Kamera liefert 2D-Koordinaten + geschätzte Handgröße (Abstand), kein millimetergenaues 3D-Greifen im Raum – **deshalb Fokus auf klare Schalt-, Halte- und Zieh-Gesten**.
  - **Ausformulierter Gesten-Baukasten (Ideensammlung zur späteren Auswahl):**
    - *Statische Einhand-Gesten:*
      1. **Pinch (Daumen + Zeigefinger berühren sich):** Schneller Klick / Auswählen; beim Halten + Handbewegung als „Ziehen“ (z. B. Leinwandgröße, -abstand oder -höhe stufenlos regeln).
      2. **Offene Hand / flache Handfläche (alle 5 Finger gestreckt):** Sofort-Stopp / Pause (z. B. Video/Musik pausieren, Gesprächsmodus beenden oder Tastatur-Overlay schließen).
      3. **Geschlossene Faust:** „Zurücksetzen / Einklinken“ (z. B. „Auf die Couch setzen“ oder Blick zentrieren).
      4. **Zeigefinger hoch (nur 1 Finger):** Einzelbefehl / Fokus-Aktion oder Tastatur-Fenster einblenden.
      5. **Peace / Zwei Finger (Zeige- + Mittelfinger):** Schnelles Umschalten zwischen zwei Zuständen (z. B. schwebende 160"-Leinwand ↔ 100"-Holz-TV oder Licht „Sonnenuntergang hell ↔ Kino gedimmt“).
      6. **Daumen hoch / Daumen runter:** Letzte Claude-Aktion bestätigen / rückgängig machen (`rueckgaengig`) oder Sprach-Vorschlag annehmen/ablehnen.
    - *Dynamische Bewegungs-Gesten:*
      7. **Wischen links / rechts (schnelle Handgelenk-Bewegung in X):** Welt wechseln, Kamera umschalten oder Medien vor/zurück.
      8. **Hand heben / senken (Y-Bewegung bei Pinch oder offener Hand):** Leinwand höher/tiefer schieben, Raumlicht dimmen/heller machen oder Lautstärke regeln.
    - *Zweihand-Geste:*
      9. **Beide Hände auseinander / zusammen (Pinch oder offen):** Leinwand bzw. Tastatur-Fenster stufenlos größer / kleiner ziehen!
    - *Optionale Ausbaustufe für den Mac-Desktop:*
      10. **Luft-Trackpad / Scroll-Modus:** Zeigefinger-Bewegung bewegt bei Bedarf den Mac-Mauszeiger oder scrollt auf Webseiten (nur optional zuschaltbar, da Maus/Trackpad auf dem Tisch präziser bleiben).
- **Abnahmekriterium Phase 4:**
  - Kamera-Zugriff wird einmalig per macOS-Dialog erlaubt (bleibt dank fester Signatur in `build.sh` erhalten).
  - Die Tastatur erscheint live und verzögerungsarm im Blickfeld vor der Couch, lässt sich per Taste/Sprache sofort ein- und ausblenden und beeinflusst ausgeschaltet die 60 FPS im Kino nicht.
  - Die von der Person ausgewählten `Vision`-Gesten lösen zuverlässig und ohne Fehlauslösungen beim normalen Tippen aus, und die 60 FPS bleiben stabil.

---

## 5. Kurz-Checkliste für Claude vor der Umsetzung

1. **Immer zuerst lesen:** `welt/plan/README.md` + die jeweilige Bereichsdatei (`objekte.md`, `bewegung.md`, `sprache.md`).
2. **Alte Welt sichern** (`M0.1`), bevor `welt.json` geändert wird.
3. **Neue Hotkeys vorab in `plan/README.md` eintragen**, damit keine Doppelbelegung entsteht.
4. **Nach jeder Phase bauen und testen** mit:
   `/bin/bash ~/psvr-kino/welt/plan/bauen.sh <bereich>`
5. **Protokoll & FPS prüfen:** `~/psvr-kino/welt/log.txt` auf `Stereo: 60 Bilder/s`, Spiegelungs-Warnung, Audio-/ElevenLabs-Zeiten und Fehlerfreiheit kontrollieren.
6. **Bei Phase 4 zuerst nachfragen:** Vor Umsetzung von `Objekte_Kamera.swift` / `Objekte_Gesten.swift` die Person fragen, welche Apple-Kamera genutzt wird und **wie sie die Gesten belegen möchte**.
