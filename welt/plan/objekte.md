# Aufgaben: Objekte
Zuständig für `Objekte.swift`. Erst `README.md` lesen.

## AUFTRAG Fantasy-Kino (05.12., 01:23, von der Person freigegeben) – hat Vorrang
Grundlage: `plan/fantasy-kino-plan.md` (von der Person mit Gemini geschrieben). **Abweichungen, die die Person bestätigt hat:** Bildrate bleibt 60 (nicht 30). Der Mac-Bildschirm muss *erweitert* sein, nicht gespiegelt (sonst filmt der Fernseher sich selbst).
Deine Teile, in dieser Reihenfolge:
1. M0.1 alte Welt sichern (`welten/alt-aussenwelt.json`).
2. M1.1–M1.3: Halle (~10×12 m, 5,5 m hoch, Fenster seitlich, nicht hinter dem TV), Möbel (Couch, Teppich, Lowboard), Kreaturen registrieren (drache vorhanden; fee/zwerg/elf sobald Modelle da sind, vorher einfache Platzhalter), Tageszeit `sonnenuntergang`, Lichtlimit beachten. Sitzpunkt (`sitzPosition`, `sitzBlickwinkel`) im Weltzustand ablegen und für Bewegung lesbar machen (z. B. `World.sitzplatz`).
3. M2.1–M2.3: neue Datei `Objekte_Bildschirm.swift` (build.sh nimmt alle *.swift automatisch, ScreenCaptureKit/CoreMedia/CoreVideo und die Info.plist-Erlaubnis sind schon drin). Hauptdisplay erfassen, nicht „SIE HMD“; erkennen und ins HUD/Log melden, wenn gespiegelt wird. Gebogene 100"-Fläche, TV/Leinwand-Modus, Werkzeug `fernseher_einstellen`, Tasten T, F, V, Pfeil hoch/runter (alle mit Ctrl+Opt, in README eingetragen).
4. M3.1 Feen-Schweben und sanftes Atmen, M3.3 Startwelt als `welt.json` + `welten/fantasy-kino.json`.
Ehrlich im Stand festhalten, wie lesbar Text auf dem TV ist.

## NEUE VORGABE der Person (04.12., 23:13)
Die Welt soll in der Brille echt 3D wirken (Stereo baut der Bewegungs-Thread). Für dich: Tiefenhinweise stärken (Schatten, Abstände, Größen in echten Metern, Objekte in verschiedenen Entfernungen und Höhen statt alles in einer Ebene). Die Bau-Regeln für Claude entsprechend schärfen. Außerdem kommt Claude künftig über die Claude Code CLI statt über die API: die Bau-Befehle kommen dann als JSON-Liste `[{"tool": …, "input": …}]` und gehen weiterhin an `World.apply`. `World.werkzeuge` bleibt die Beschreibung des Befehlsformats; halte sie knapp und eindeutig, da sie als Text im Prompt landet.

## Ziel
Claude kann per Sprache sinnvolle, gut sichtbare Szenen bauen und ändern; die Welt bleibt erhalten und lässt sich verwalten.

## Aufgaben (Reihenfolge = Priorität)
1. **Eingaben absichern:** `apply` validieren (Grenzen für Position/Größe, unbekannte Form → klare Fehlermeldung als Rückgabetext, damit Claude sich korrigiert). Höchstzahl Objekte festlegen (Leistung in der Brille).
2. **Befehlsformat erweitern:** Drehung (`drehung` in Grad um y), `objekt_aendern` auch für `form`/`name`, mehrere Objekte auf einmal ändern. Schema in `World.werkzeuge` und Regeln in `World.bauRegeln` mitziehen.
3. **Rückgängig:** letzten Bauschritt zurücknehmen (Ctrl+Option+Z und als Tool `rueckgaengig`).
4. **Speichern/Laden:** benannte Welten (`welten/<name>.json`), Tools `welt_speichern`/`welt_laden`/`neue_welt`; Tasten K/L/N reserviert.
5. **Mehr Objektarten:** z. B. Mauer, Weg, Wasser, Lampe (Licht), Wolke, Berg. Je Art einfache SceneKit-Geometrie, nichts Fremdes.
6. Leistung: `rebuild()` baut bei jeder Änderung alles neu; nur betroffene Knoten aktualisieren.

## Grenzen
- `Claude.swift` gehört Sprache. Es reicht Tool-Aufrufe unverändert an `World.apply` weiter, du musst dort nichts ändern, um Tools hinzuzufügen.
- `SCNFloor` geht auf diesem Mac nicht, Boden bleibt `SCNPlane`.
- Kamera-Knoten bleibt in `World`, wird aber von Bewegung gesteuert; Startposition (0, 1,6, 0) nicht ohne Absprache ändern.
- Tasten frei für dich: Z L K N (siehe README).

## Stand
- 04.12. 23:05: Weltcode in `Objekte.swift`, Werkzeug-Schemas jetzt `World.werkzeuge`, Bau-Regeln `World.bauRegeln`. Verhalten unverändert. Ohne API-Schlüssel noch kein echter Bautest.
- 04.12. 23:12 (Objekte): Objekte.swift neu, gebaut und gestartet (log: [Objekte] Welt geladen). Erledigt: Aufgaben 1-6. Eingaben geprüft (Fehlertexte beginnen mit "Fehler"), max. 400 Objekte, x/z ±150, y -5..100. Tools: objekte_hinzufuegen, objekte_entfernen, objekte_aendern (ids, x/y/z, dx/dy/dz, drehung, form, name, breite/hoehe/tiefe; altes objekt_aendern geht weiter), umgebung (himmel, boden, tageszeit tag/morgen/abend/nacht, gitter), rueckgaengig, welt_speichern, welt_laden, welten_auflisten, neue_welt. Neue Formen: laubbaum, mauer, weg, wasser, lampe (echtes Licht, max. 6), wolke, berg, stein, blume, zaun, säule. Himmel jetzt Verlauf als Würfelkarte (Sterne nachts), weiche Schatten, gesprenkelter Boden, Kamera zFar 600. Nur betroffene Knoten werden neu gebaut.
- OFFEN für Planung: main.swift soll nach den anderen Tasten `world.tastenRegistrieren(melden: { [weak self] s in self?.show(s) })` aufrufen (Z rückgängig, K/L schnell speichern/laden unter "schnell", N neue Welt). Bis dahin gehen diese Tasten nicht, die Tools schon.
- Noch nicht gesehen: wie Himmel/Schatten in der Brille wirken (App wurde direkt nach dem Start per Ctrl+Opt+Q beendet). Ohne API-Schlüssel kein Test mit Claude.
- 04.12. 23:23 (Objekte): Blender-Modelle. modelle/modelle_bauen.py (Blender 5.2, im Hintergrund) baut 12 Modelle -> modelle/usdz/<form>.usdz: baum, laubbaum, haus, turm, lampe, stein, berg, wolke, blume, säule, bank (neu), brunnen (neu). 80-700 Dreiecke je Modell, je Form+Farbe geteilte Geometrie (für Stereo). Objekte.swift lädt sie, färbt Material "Haupt" ein, fehlt eine Datei -> einfache SceneKit-Form. Modelle neu bauen: /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python modelle/modelle_bauen.py -- ~/psvr-kino/welt/modelle/usdz ; danach App neu starten. Vorschau: modelle/vorschau.py, Offscreen-Test: modelle/test_main.swift.
- bauRegeln jetzt auf Tiefe ausgelegt (Staffelung nah/mittel/fern, echte Maße, Höhen). Testwelt welten/modelltest.json liegt gerade in welt.json; vorherige Welt (1 Tanne) als welten/vorher-modelltest.json.
- Hinweis an Sprache: Fehlertexte aus World.apply kommen seit der CLI nicht mehr bei Claude an.
- 04.12. 23:33 (Objekte): KI-Modelle (Tripo, gratis über die Website, Person lädt selbst herunter). Ablauf: .glb nach modelle/eingang/ legen, dann /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python modelle/importieren.py -- 4000 (max. Dreiecke). Ergebnis modelle/usdz/<dateiname>.usdz, Dateiname = neue Form. Objekte.swift liest Zusatzformen beim App-Start (zusatzFormen) und nennt sie Claude in bauRegeln; App danach neu starten. Getestet mit Testmodell 63k -> 4000 Dreiecke (liegt in modelle/test/).
- Stand 05.12. 00:10 (Objekte): 9 neue Detailmodelle aus Higgsfield-Vorlagen in Blender nachgebaut (modelle/modelle_detail.py, Vorlagen modelle/bilder + modelle/ansichten): auto, ruderboot, windmühle, statue, pferd, hund, katze, reh, drache. Jetzt feste Formen in Objekte.swift (+ Synonyme, groesse = Länge bei auto/ruderboot, Materialien Chrom/Scheinwerfer/Ruecklicht). Test: modelle/test_detail.swift. App per plan/bauen.sh objekte gebaut und gestartet.
- Stand 05.12. 00:25 (Objekte): Detailmodelle tragen jetzt Texturen aus den Higgsfield-Rundum-Ansichten (Fell, Streifen, Lack, Holz). In Befehlen farbe "natur" = Original-Muster, andere Farbe = einfarbig. App neu gebaut.
