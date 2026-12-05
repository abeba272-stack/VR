#!/bin/bash
# Gemeinsames Bau-Skript für alle Threads. Aufruf:  ~/psvr-kino/welt/plan/bauen.sh <bereich> [--nicht-starten]
# Ablauf: Sperre plan/BUILD.lock setzen -> laufende App beenden -> build.sh -> App starten -> Sperre lösen.
# Ist die Sperre von jemand anderem gesetzt und jünger als 10 Minuten, bricht das Skript ab (Exit 3). Dann später erneut versuchen.
WER="${1:?Bitte Bereich angeben: sprache | bewegung | objekte | planung}"
DIR="$(cd "$(dirname "$0")/.." && pwd)"
LOCK="$DIR/plan/BUILD.lock"
if [ -f "$LOCK" ]; then
  ALT=$(( $(date +%s) - $(stat -f %m "$LOCK") ))
  if [ "$ALT" -lt 600 ]; then echo "GESPERRT von: $(cat "$LOCK") (seit ${ALT}s). Abbruch."; exit 3; fi
  echo "Alte Sperre (${ALT}s) wird übernommen: $(cat "$LOCK")"; rm -f "$LOCK"
fi
set -o noclobber
if ! echo "$WER $(date '+%H:%M:%S') pid $$" > "$LOCK" 2>/dev/null; then echo "GESPERRT (gleichzeitig). Abbruch."; exit 3; fi
set +o noclobber
trap 'rm -f "$LOCK"' EXIT
echo "$(date) [Bau] $WER baut" >> "$DIR/log.txt"
if [ "$2" != "--nicht-starten" ]; then pkill -x PSVRWelt; sleep 1; fi   # mit --nicht-starten läuft die alte Fassung weiter
if ! /bin/bash "$DIR/build.sh"; then echo "$(date) [Bau] $WER: BAU FEHLGESCHLAGEN" >> "$DIR/log.txt"; echo "BAU FEHLGESCHLAGEN"; exit 1; fi
if [ "$2" != "--nicht-starten" ]; then open "$HOME/psvr-kino/PSVR Welt.app"; echo "App gestartet."; fi
echo "$(date) [Bau] $WER fertig" >> "$DIR/log.txt"
