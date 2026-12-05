# Aufgaben: Sprache
Zuständig für `Sprache.swift` und `Claude.swift`. Erst `README.md` lesen.

## AUFTRAG Fantasy-Kino (05.12., 01:23, von der Person freigegeben) – hat Vorrang
Grundlage: `plan/fantasy-kino-plan.md`.
Deine Teile:
1. Sofortbefehle ohne Claude: „auf die Couch“, „hinsetzen“, „aufs Sofa“ → `NotificationCenter.default.post(name: Notification.Name("welt.aufCouch"))`. „Schwebende Leinwand“ / „zurück zum Fernseher“ → Notification `welt.tvModus` mit `userInfo["modus"] = "leinwand"|"tv"` (Objekte beobachtet sie).
2. M3.2: Ende-zu-Ende-Test von der Couch aus (Mikrofon, ElevenLabs, HUD-Lesbarkeit in 3D); Fehler-Rücklauf aus `World.apply` ist schon drin, prüfen.

## NEUE VORGABE der Person (04.12., 23:13) – hat Vorrang vor allem darunter
**Kein API-Schlüssel.** Claude soll über das Abo/den Account der Person laufen, nicht über die bezahlte API. `api_key.txt` wird nicht mehr angelegt.
1. Prüfen, ob die Claude Code CLI (`claude`) auf dem Mac installiert und mit dem Abo angemeldet ist (`which claude`, `claude -p "Hallo" --output-format json`). Nicht installieren oder anmelden, ohne die Person zu fragen.
2. `Claude.swift` auf `claude -p` umbauen (Process, stdin/stdout, `--output-format json`, eigener System-Prompt, möglichst ohne Datei-/Shell-Werkzeuge der CLI). Werkzeug-Aufrufe ersetzen: Claude gibt die Bau-Befehle als JSON aus (`[{"tool": "...", "input": {...}}]` passend zu `World.werkzeuge`), `Claude.swift` parst sie und ruft für jeden `World.apply(tool:input:)` auf. Antwort zum Vorlesen getrennt davon. Schnittstelle `Gespraech(world:kontext:show:)` bleibt.
3. Gesprächsverlauf über `--resume`/`--continue` oder selbst mitschicken; Dauer pro Anfrage messen und ehrlich ins Log und in den Stand schreiben (die CLI ist deutlich langsamer als ein direkter API-Aufruf).
4. Prüfen, ob die Nutzung so im Rahmen der Nutzungsbedingungen des Abos liegt (persönliche Nutzung der eigenen CLI) und es im Stand festhalten.

## Ziel
Mit aufgesetzter Brille: Ctrl+Option+Leertaste, sprechen, nach kurzer Pause wird gesendet, Claude baut, Antwort wird vorgelesen. Zuverlässig, ohne die Brille abzunehmen.

## Aufgaben (Reihenfolge = Priorität)
1. **Leere Erkennung beheben.** Letzter Test: Rechte erteilt, Mikrofon 1 ch 48 kHz, Ergebnis `""`. Ursache finden statt raten: Pegel (RMS) der Audio-Puffer ins Log schreiben, Name des Eingabegeräts loggen, Erkennungsfehler loggen. Vermutung: AirPods-Mikro liefert Stille oder Bluetooth-Profilwechsel. Möglichkeiten: eingebautes Mikro bevorzugen, `requiresOnDeviceRecognition` prüfen (`supportsOnDeviceRecognition`), Fehlermeldung im HUD statt nur „nichts verstanden“.
2. **API-Aufruf prüfen**, sobald die Person `api_key.txt` abgelegt hat: Modell-ID, `anthropic-version`, Beta-Header und `output_config`/`fallbacks` gegen die aktuelle Doku prüfen (Skill `claude-api`), einen echten Testaufruf machen. Fehlertexte verständlich ins HUD. Den Schlüssel nie ausgeben.
3. **Verlauf begrenzen:** `messages` wächst unbegrenzt. Alte Runden kürzen (Welt-Zusammenfassung steht ohnehin in jeder Nachricht), ohne `tool_use`/`tool_result`-Paare zu zerreißen.
4. **Rückmeldung während Claude arbeitet** (Ton/HUD „baue …“ läuft schon; prüfen, ob es in der Brille lesbar ist, ggf. mit Planung abstimmen, da HUD in `main.swift` liegt).
5. Sprachausgabe: beste installierte deutsche Stimme wählen (Premium/Enhanced, falls vorhanden); bei neuem Sprechen sofort verstummen (geht schon).
6. Deprecation-Warnung `installTap` (macOS 27) prüfen, nur ändern, wenn es einen gleichwertigen Ersatz gibt.

## Grenzen
- Werkzeug-Definitionen und Bau-Regeln gehören Objekte (`World.werkzeuge`, `World.bauRegeln`). Wünsche dazu an den Objekte-Thread.
- Tasten: M (Mikrofon wechseln) und G (Gesprächsmodus) sind dir zugeteilt, S ist frei (siehe README).
- Dein Entwurf `~/psvr-kino/sprache-entwurf/Sprache.swift` gehört in `Sprache.swift`. Halte dabei die Schnittstelle `Gespraech(world:kontext:show:)` + `starten()` ein und registriere deine Tasten in `starten()` per `addHotkey`. CoreAudio und AudioToolbox sind in `build.sh` eingetragen.

## Stand
- 04.12. 23:05: Code aus main.swift in `Sprache.swift`/`Claude.swift` verschoben, Verhalten unverändert. Erkennung liefert leeren Text, API-Schlüssel fehlt.
- 04.12. 23:09 (Sprache): Neues Sprache.swift gebaut und gestartet. Mikrofonwahl per CoreAudio (Reihenfolge: Wunsch aus welt/mikrofon.txt > eingebaut > PS VR Audio > Rest, Bluetooth zuletzt), automatischer Wechsel nach 3 s Stille, Ctrl+Opt+M wechselt, Ctrl+Opt+G Gesprächsmodus (nach Antwort wieder zuhören, „Stopp“ oder 8 s Schweigen beendet). Wartet nach 2,0 s Sprechpause bis 1,5 s auf das Endergebnis (früher wurde mit task.finish() abgeschnitten, daher nur „Was“). Beste deutsche Stimme: nur Anna Grundqualität installiert. Claude.swift: Verlauf auf 6 Runden gekürzt, halbe Runden werden bei Fehlern zurückgerollt. Offen: Test durch die Person, API-Prüfung sobald api_key.txt da ist, installTap-Deprecation (Warnung, läuft).
- 04.12. 23:17 (Sprache): Claude.swift auf Abo umgebaut: ruft ~/.local/bin/claude (Claude Code 2.1.326, angemeldet per claude.ai, Login bis 15.12.) mit `-p --output-format json --tools "" --strict-mcp-config --model sonnet --system-prompt … --json-schema …` auf, Antwortformat {"antwort": Text, "aktionen": [{"werkzeug", "eingabe"}]}, jede Aktion geht unverändert an World.apply. Sitzung per --resume, nach 8 Runden frisch. Modell per welt/modell.txt änderbar (haiku/sonnet/opus). ANTHROPIC_API_KEY wird für den Kindprozess entfernt, kein API-Schlüssel mehr nötig. Gemessen im Terminal: 5 s (Mini-Anfrage), 6 s (sonnet, 3 Bäume + Haus, strukturiert) inkl. CLI-Start. Gebaut und gestartet, echter Sprachtest durch die Person steht aus; Zeiten stehen dann als "[Sprache] Claude (…) antwortete nach x s" in log.txt.
- 04.12. 23:35 (Sprache): Sprachbefehl "zentrieren"/"neu ausrichten"/"Mitte" postet Notification "welt.zentrieren" (ohne Claude). Bewegung muss sie beobachten (angefragt über Planung). Gebaut.
- 04.12. 23:45 (Sprache): ElevenLabs-Stimme eingebaut (REST /v1/text-to-speech/{voice_id}, mp3_44100_128, AVAudioPlayer). Schlüssel welt/elevenlabs_key.txt (Person legt ihn ab, nie lesen/ausgeben), optional welt/elevenlabs.json {"stimme","modell"}; Standard George (JBFqnCBsd6RMkjVDRZzb) + eleven_flash_v2_5. Ohne Schlüssel/bei Fehler Apple-Stimme. Gebaut. Test mit Schlüssel steht aus.
- 04.12. 23:55 (Sprache): ElevenLabs-Onboarding (npx @elevenlabs/cli onboard init) auf Wunsch der Person gelaufen: Schlüssel (endet 5c06) liegt in ~/psvr-kino/.env als ELEVENLABS_API_KEY (nie öffnen/ausgeben). Sprache.swift liest .env automatisch, kein SDK (bleibt reines Swift + REST). onboard check: Schlüssel gültig. Gebaut, App läuft.
