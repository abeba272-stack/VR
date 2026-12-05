# PSVR am Mac – Kinomodus, Fixbild und „PSVR Welt“

Eigene Swift-Tools, mit denen eine PlayStation-VR-Brille (PSVR1, über die Prozessor-Box) am Mac (Apple Silicon, macOS 14+) läuft. Es werden keine fremden Bibliotheken verwendet, nur Apple-Frameworks.

## Inhalt
| Pfad | Was |
|---|---|
| `psvrkino.swift` | Kommandozeilen-Tool: schaltet die Box in den Kinomodus (`psvrkino kino`) und hilft, wenn die Brille Bildsalat oder die USB-Meldung zeigt |
| `psvrsensor.swift` | Testtool zum Lesen der Bewegungssensoren der Brille |
| `fixbild/` | „PSVR Fixbild.app“: der Mac-Bildschirm bleibt im Raum stehen, auch wenn der Kopf sich dreht |
| `welt/` | „PSVR Welt.app“: 3D-Welt, die man per Sprache zusammen mit Claude baut, in Stereo-3D, mit Kopfsteuerung |
| `welt/plan/` | Arbeitsplan, Zuständigkeiten, Tastenbelegung und gemeinsames Bau-Skript (`plan/README.md` ausführlich) |
| `welt/modelle/` | Blender-Skripte und fertige 3D-Modelle (`usdz/`) für die Welt |
| `welt/welten/`, `welt.json` | gespeicherte Welten |

## Bauen
Voraussetzung: Xcode Command Line Tools (`xcode-select --install`).
```bash
# Kino-Tool
cd ~/psvr-kino && swiftc -O psvrkino.swift -o psvrkino
# Fixbild
/bin/bash ~/psvr-kino/fixbild/build.sh
# Welt (baut alles, beendet die laufende App und startet sie neu)
/bin/bash ~/psvr-kino/welt/plan/bauen.sh planung
```
Die Apps landen in `~/psvr-kino/` (`PSVR Welt.app`, `PSVR Fixbild.app`). Ist ein Apple-Development-Zertifikat vorhanden, signiert `welt/build.sh` damit, sodass die Mikrofon- und Spracherlaubnis nach einem Neubau nicht verloren geht.

## PSVR Welt starten
1. Box per HDMI und USB am Mac anschließen und die Brille einschalten.
2. Für 3D: In BetterDisplay „SIE HMD“ auf **RGB, voller Bereich** stellen. Mit dem Mac-Standard (YCbCr, begrenzt) bleibt das Bild im VR-Modus schwarz.
3. `PSVR Welt.app` per Doppelklick starten.
4. Claude läuft über die Claude-Code-Anmeldung auf dem Mac (`claude -p`, also über das Abo). Dafür ist kein API-Schlüssel nötig.

Tasten (die meisten mit Ctrl+Option):
- **Q** beendet die App (Notausgang, schaltet die Box zurück in den Kinomodus)
- **Leertaste**: sprechen
- **R** oder die Mikrofon-Taste der Brille: zentrieren
- **X**: zwischen 3D und Kino umschalten
- **W/A/S/D** ohne Ctrl+Option, nur im 3D-Modus: laufen
- **Z/K/L/N**: rückgängig, speichern, laden, neue Welt

Falls die Brille nach dem Beenden Bildsalat zeigt: `~/psvr-kino/psvrkino kino`.

## Nicht im Repo (absichtlich)
Schlüssel (`*_key.txt`, `.env`, Tripo-Konfiguration), Logs, gebaute Programme und Bildschirmfotos vom Mac-Schreibtisch. Optionale Schlüsseldateien wie `welt/elevenlabs_key.txt` legst du nach dem Klonen selbst wieder ab.
