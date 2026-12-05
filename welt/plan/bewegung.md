# Aufgaben: Bewegung
Zuständig für `Bewegung.swift`. Erst `README.md` lesen.

## AUFTRAG Fantasy-Kino (05.12., 01:23, von der Person freigegeben) – hat Vorrang
Grundlage: `plan/fantasy-kino-plan.md`. **Abweichung:** M0.2 (30 Bilder/s) entfällt, es bleibt bei 60.
Deine Teile:
1. M1.4 „Auf die Couch“: Notification `welt.aufCouch` beobachten; Körperposition auf den Sitzpunkt aus Objekte (`World.sitzplatz` o. ä., mit Objekte abstimmen) setzen, Augenhöhe sitzend ~1,15 m, Blick zum TV, danach `head.recenter()`. Taste Ctrl+Opt+C.
2. Stehen/Sitzen sauber trennen (y-Höhe), Laufen von der Couch weg soll wieder Stehhöhe geben.
3. Prüfen, ob die Bildschirmaufnahme (Objekte) die Bildrate unter 60 drückt, und im Stand vermerken.

## NEUE VORGABE der Person (04.12., 23:13) – hat Vorrang vor allem darunter
**Die Welt soll in der Brille echt dreidimensional (stereoskopisch) sein**, nicht als flache Leinwand im Kinomodus.
1. VR-Modus der Box statt Kinomodus: Befehl 0x23 mit VR-Modus an, Bild 1920×1080 nebeneinander (linkes/rechtes Auge je 960×1080). Was die Box genau erwartet (Befehl, Bildrate, ob 60 Hz am Mac reicht), zuerst recherchieren und klein testen.
2. Zwei Kameras mit Augenabstand (~63 mm, einstellbar) als Kinder des Kopf-Knotens, links/rechts nebeneinander rendern, mit Linsenentzerrung (Tonnenverzerrung, z. B. per `SCNTechnique`/Metal-Shader). Ohne Entzerrung ist das Bild am Rand verzogen.
3. **Sicherheit:** Beim Beenden (auch Ctrl+Opt+Q, Absturz-nah) muss die Box zurück in den Kinomodus, sonst sieht die Person in der Brille nur noch Bildsalat. Dafür bitte `Kopfsteuerung.beenden()` anbieten; Planung ruft sie in `applicationWillTerminate` auf. Fallback für die Person: `~/psvr-kino/psvrkino kino`.
4. Was dafür in `main.swift` (Fenster, SCNView, HUD für zwei Augen) geändert werden muss, als konkrete Liste an den Planungs-Thread schicken, oder eine eigene View-Klasse in `Bewegung_Stereo.swift` liefern, die main.swift nur noch einsetzt.
5. Ehrlich bewerten und im Stand festhalten, wie gut es wirkt (Latenz, Bildrate, Übelkeit). Die PSVR ist für 90/120 Hz gebaut; bei 60 Hz kann es unangenehm werden.

## Ziel
Kopf drehen fühlt sich stabil an: richtige Achsen und Richtungen, kein spürbares Wegdriften, einfaches Zentrieren, möglichst wenig Verzögerung.

## Aufgaben (Reihenfolge = Priorität)
1. **Achsen und Vorzeichen mit echter Brille prüfen.** Die Zuordnung Gyro-Achse → Gier/Nick/Roll ist aus der Fixbild-App übernommen, aber in der 3D-Welt noch nicht bestätigt. Testweise Rohwerte loggen (`[Bewegung]`), Person nacheinander nach links, oben, zur Seite neigen lassen. Ergebnis fest im Code setzen, damit Y/P nur noch Notbehelf sind.
2. **Drift:** Kalibrierung nach 2000 Proben (~2 s) bleibt sonst fix. Ideen: Bias nachführen, wenn der Kopf ruhig ist; Beschleunigungssensor (im selben Bericht, Lage erst ermitteln) für Nick/Roll gegen Schwerkraft korrigieren (Komplementärfilter). Gier kann ohne Magnetometer nur per Zentrieren korrigiert werden; das ehrlich so dokumentieren.
3. **Rotationsreihenfolge:** `eulerAngles` direkt setzen führt bei Nick + Gier zu Verkippung. Auf Quaternion-Integration umstellen.
4. **Verzögerung:** Timer 90 Hz → besser im Render-Callback (`SCNSceneRendererDelegate`) aktualisieren. Falls dafür `main.swift` geändert werden muss, mit Planung abstimmen.
5. Komfort: Sichtfeld (FOV) an den Kinomodus anpassen, damit es nicht „verzoomt“ wirkt; Einstellungen (Vorzeichen, FOV) in einer kleinen Datei merken.
6. Optional später: Bewegen in der Welt per Taste (W/A/D/X sind für dich reserviert). Echter Stereo-VR-Modus (beide Augen + Linsenverzerrung) wäre ein großes, unsicheres Vorhaben; erst nach Rücksprache mit der Person.

## Grenzen
- Die Kamera-Knoten erzeugt `World` (Objekte); du darfst ihn zur Laufzeit bewegen und `camera.camera`-Werte (FOV) setzen.
- Kinomodus-Befehle 0x17/0x23 nicht entfernen (sonst USB-Meldung in der Brille).
- Tasten frei für dich: + - [ ] W A D X (siehe README).

## Stand
- 04.12. 23:05: `PSVR`, `Head` und neue Klasse `Kopfsteuerung` in `Bewegung.swift`, Verhalten unverändert. Echter Test mit Brille steht aus.
- 04.12. 23:10 (Bewegung): Neue Fassung von `Bewegung.swift` gebaut (mit dem Bau von Sprache um 23:08 mitgebaut, läuft). Inhalt:
  - Quaternion-Integration statt eulerAngles (Aufgabe 3 erledigt).
  - Neigung per Beschleunigungssensor (Mahony, P-Anteil 0,5/s); Gyro-Nullpunkt wird bei >1 s Stillstand nachgeführt (Aufgabe 2). Gier-Drift lässt sich ohne Kompass nur verringern, nicht abschaffen -> Ctrl+Opt+R.
  - Beschleunigung liegt im Bericht bei Probe+10/+12/+14 (s16), Achsen wie Gyro (x=[1], y=[0], z=-[2]). Erster Lauf bestätigt: ruhig ≈ (2147, 15943, -4291) roh, also ~16384 pro g, +y = oben. Damit stimmen die Achsen von Beschleunigung und Gyro-Gierachse überein.
  - Kalibrierung ~1,5 s, startet neu bei Bewegung; neu bei jeder neuen USB-Verbindung. Bildschirmwechsel öffnet keine zweite Sensorverbindung mehr (vorher hätte sich die Drehung verdoppelt).
  - Zentrieren (R) setzt nur die Blickrichtung zurück, Horizont bleibt.
  - Achsentest im Log: `[Bewegung] Achsentest: …°` bei jeder deutlichen Kopfbewegung (Aufgabe 1, wartet auf Test mit Brille).
  - Sichtfeld per Ctrl+Opt + (bzw. =/]) und ß (bzw. -/[) in 2°-Schritten, Start 40°. Einstellungen in `~/psvr-kino/welt/bewegung.json` (fov, yawSign, pitchSign).
  - Y/P drehen das Gyro-Vorzeichen und schalten dann die Neigungskorrektur ab (Notbehelf).
  - Offen: Render-Callback braucht in main.swift `view.delegate = kopf.renderDelegate(for: world.camera)` (bei Planung angefragt). Bis dahin läuft der 90-Hz-Timer weiter.
- 04.12. 23:12 (Bewegung): Render-Callback ist in main.swift verdrahtet (Planung, Bau 23:11). Offen nur noch: Achsentest + Sichtfeld mit Brille auf dem Kopf.
- 04.12. 23:25 (Bewegung): Stereo-3D geschrieben und typgeprüft (`Bewegung_Stereo.swift` + `Bewegung.swift.neu`), Einbau bei Planung angefragt.
  - VR-Modus: 0x23 mit Byte 1 (Kino 0). Standard beim Start: VR (bewegung.json "stereo"), Ctrl+Opt+X schaltet um.
  - Zwei Augenkameras (63 mm) als Kinder von world.camera, Render über SCNRenderer in 2 Texturen (1,3× überabgetastet), Linsenentzerrung + Farbsaum per Metal-Shader (zur Laufzeit übersetzt), Werte wie OpenHMD, in stereo.json einstellbar.
  - Sicherheit: `kopf.beenden()` + eigene SIGTERM/SIGINT/SIGHUP-Behandlung -> Box zurück in Kinomodus.
  - Ehrliche Einschätzung vorab: Laut PSVRFramework-Wiki meldet die Brille per EDID nur bis 60 Hz (61 Hz max). Der Mac schickt also 60 Hz; die PSVR ist für 90/120 Hz gebaut -> mehr Flimmern/Nachziehen, Übelkeit möglich. Ob die Box 60 Hz im VR-Modus überhaupt anzeigt, ist ungetestet. Linsenwerte sind aus OpenHMD übernommen, nicht an dieser Brille vermessen.
- 04.12. 23:40 (Bewegung): VR-Modus der Box zeigt mit dem Mac-Signal (1920×1080@60, nur das bietet die EDID an) nur Schwarz – auch beim nackten Schreibtisch (Test mit Person 23:33, /tmp/psvrmodus an/vr/track/kino). „VR-Tracking an“ (0x11) ändert nichts. Vermutete Ursache: Bildrate (90/120 Hz nötig) oder Farbformat (YCbCr statt RGB). Stereo-Rendering selbst funktioniert (im Kinomodus als zwei Kreise sichtbar). App startet bis auf Weiteres im Kinomodus (bewegung.json stereo=false). Nächster Schritt nach Entscheidung der Person: BetterDisplay (RGB / eigene Bildrate).
- 04.12. 23:40: Zentrieren per Sprache (Notification "welt.zentrieren") und Mikrofon-Taste der Brille (Byte 0, Bit 0x08, ungetestet; Log „Brillen-Tasten“).
- 05.12. 00:03 (Bewegung): URSACHE GEFUNDEN: Mac schickte YCbCr (begrenzt). Mit BetterDisplay Farbmodus der SIE HMD auf RGB 8 Bit voller Bereich -> VR-Modus zeigt Bild, auch bei 60 Hz. BetterDisplay muss laufen (Konfigurationsschutz an). stereo=true wieder aktiv, App läuft im 3D-Modus; Rückmeldung der Person zu Tiefe/Größe steht aus.
- 05.12. 00:16 (Bewegung): Kalibrier-Notfallstart (max 2,5 s, unplausibler Nullpunkt > 0,03 rad/s wird verworfen – hatte Dauerdrehen verursacht), Mauszeiger im VR-Modus in Ecke geparkt, Augenbild mit Rand-Faktor 1,6 (stereo.json "rand") gegen schwarze Ränder; Augen-Textur 1996×2246, weiter 60 fps.
- 05.12. 00:21 (Bewegung): STAND 3D: Echtes Stereo-3D ist in der Brille sichtbar (Person bestätigt 00:04 „die Welt ist 3D geworden“), Voraussetzung BetterDisplay mit RGB voll für SIE HMD. Kopfdrehung funktioniert (Achsentest im Log). Offen: Feinabstimmung Größe/Ränder (Sichtfeld auf 103,57° zurückgesetzt, rand 1,6), Rückmeldung Person.
- W/A/S/D-Hotkeys: Carbon-Hotkeys gehören dem Prozess; bei Absturz/Beenden gibt macOS sie frei. Nur wenn die App HÄNGT, bleiben sie belegt -> dann `pkill -x PSVRWelt` (SIGTERM-Handler schaltet auch die Box zurück) bzw. Ctrl+Opt+Q.
- 05.12. 00:24 (Bewegung): Drehen in 30°-Schritten mit Q/E bzw. ←/→ (ohne Modifier, nur im VR-Modus, Head.koerperGier). Linsenrand: Sampler clamp_to_edge statt Schwarz.
- 05.12. 00:30 (Bewegung): Drift: Stillstand-Schwelle 0,06 rad/s / 0,5 s, Nullpunkt wird in bewegung.json ("nullpunkt") gespeichert (alle 60 s + beim Beenden) und bei unruhigem Start genutzt. HUD im VR-Modus per SKCameraNode (Skalierung rand×1,4) verkleinert; beim Wechsel zu Kino wieder entfernt.
- 05.12. 00:34 (Bewegung): Q/E/←/→: Tippen 1°, Halten 30°/s (drehTempo). Rand oben/unten vermutlich physische Displaykante (Shader liefert bis Kante Bild); Person gefragt, ob weiche Vignette gewünscht.

- 05.12. 00:50: Schwarze Ränder oben/unten behoben. Ursache: HUD-Overlay mit scaleMode .aspectFit hat SceneKit das Augenbild auf einen 16:9-Streifen beschnitten; jetzt .aspectFill + HUD-Kamera ×2. Drift: alte Nullpunkt-Nachführung (<0,06 rad/s) lernte langsame Kopfbewegung -> entfernt. Nullpunkt nur noch bei wirklich ruhig liegender Brille (Spanne <0,025 rad/s, 2 s), wird dann in bewegung.json gespeichert. Alter falscher Wert gelöscht.
