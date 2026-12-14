#!/bin/bash
# LOWTONE ModelCore OS - Copyright (C) 2026 Sebastian Reimann / LOWTONE AUDIO
# SPDX-License-Identifier: AGPL-3.0-only  (siehe LIZENZ.txt)
# =====================================================================
#  ModelCore OS auf eine SD-Karte schreiben - am Mac (Kartenleser)
#
#  Doppelklick (oder im Terminal:  bash MODELCORE_OS_AUF_KARTE_MAC.command)
#   1. holt das neueste Abbild vom Pi (basti@modelcore.local) - oder nimmt eins, das schon da ist
#   2. zeigt NUR externe Laufwerke (Kartenleser) an, die interne Mac-Platte ist gesperrt
#   3. schreibt das Abbild und prueft es (Raspberry Pi Imager, falls installiert)
#  Danach die Karte in den Pi stecken. Die alte Karte bleibt als Reserve.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

PI="${LOWTONE_PI:-basti@modelcore.local}"
REMOTE="modelcore-os-bau/deploy"
LOCAL="$HOME/Downloads/ModelCoreOS"
IMAGER="/Applications/Raspberry Pi Imager.app/Contents/MacOS/rpi-imager"
MAX_GB=256

die() { echo; echo "!!! $*"; echo; read -r -p "Enter zum Schliessen " _; exit 1; }

echo
echo "=============================================================="
echo "  LOWTONE ModelCore OS -> SD-Karte"
echo "=============================================================="
mkdir -p "$LOCAL"

# ------------------------------------------------------------------ 1. Abbild holen
echo
echo "1/3 Abbild vom Pi holen ($PI) ..."
NEWEST="$(ssh -o ConnectTimeout=8 "$PI" "ls -t ~/$REMOTE/*.img.xz 2>/dev/null | head -1" 2>/dev/null || true)"
if [ -n "$NEWEST" ]; then
    NAME="$(basename "$NEWEST")"
    if [ -f "$LOCAL/$NAME" ]; then
        echo "   schon da: $NAME"
    else
        echo "   kopiere $NAME (einige hundert MB) ..."
        scp "$PI:$NEWEST" "$LOCAL/$NAME.part" && mv "$LOCAL/$NAME.part" "$LOCAL/$NAME"
    fi
else
    echo "   Pi nicht erreichbar oder noch kein Abbild gebaut - nehme das neueste in $LOCAL"
fi
IMG="$(ls -t "$LOCAL"/*.img.xz 2>/dev/null | head -1 || true)"
[ -n "$IMG" ] || die "Kein Abbild gefunden. Erst am PC: BOX_WERKZEUGE.bat -> 9 (ModelCore OS bauen)."
echo "   Abbild: $(basename "$IMG")  ($(du -h "$IMG" | cut -f1 | xargs))"

# ------------------------------------------------------------------ 2. Karte waehlen
echo
echo "2/3 SD-Karte in den Kartenleser stecken, dann Enter."
read -r _
DISKS=""
for D in $(diskutil list external physical 2>/dev/null | awk '/^\/dev\/disk[0-9]+/ {print $1}'); do
    INFO="$(diskutil info "$D")"
    echo "$INFO" | grep -q "Internal: *Yes" && continue
    BYTES="$(echo "$INFO" | sed -n 's/.*Disk Size:.*(\([0-9]*\) Bytes).*/\1/p' | head -1)"
    [ -n "$BYTES" ] || continue
    GB=$((BYTES / 1000000000))
    [ "$GB" -le "$MAX_GB" ] || continue
    MEDIA="$(echo "$INFO" | sed -n 's/.*Device \/ Media Name: *//p' | head -1)"
    DISKS="$DISKS $D"
    echo "   $D   $GB GB   $MEDIA"
done
[ -n "$DISKS" ] || die "Keine SD-Karte gefunden (nur externe Laufwerke bis $MAX_GB GB werden angeboten)."

echo
read -r -p "Welche? Nummer eingeben (z. B. 4 fuer /dev/disk4): " N
TARGET="/dev/disk$N"
case " $DISKS " in *" $TARGET "*) ;; *) die "$TARGET ist keine der angebotenen Karten - abgebrochen." ;; esac
echo
echo "   ALLES auf $TARGET wird geloescht:"
diskutil list "$TARGET" | sed 's/^/     /'
read -r -p "   Wirklich schreiben? Zum Bestaetigen JA eingeben: " OK
[ "$OK" = "JA" ] || die "Abgebrochen - nichts geschrieben."

# ------------------------------------------------------------------ 3. schreiben
echo
echo "3/3 Schreibe ... (Mac-Passwort wird abgefragt, dauert einige Minuten)"
diskutil unmountDisk "$TARGET" >/dev/null
if [ -x "$IMAGER" ]; then
    # offizieller Raspberry Pi Imager: entpackt, schreibt und prueft die Karte
    sudo "$IMAGER" --cli "$IMG" "/dev/r${TARGET#/dev/}" || die "Schreiben fehlgeschlagen."
else
    echo "   (Raspberry Pi Imager nicht gefunden - schreibe direkt, ohne Pruefung)"
    command -v python3 >/dev/null || die "Weder Raspberry Pi Imager noch python3 gefunden.
    Imager installieren: https://www.raspberrypi.com/software/"
    python3 -c 'import lzma,sys,shutil; shutil.copyfileobj(lzma.open(sys.argv[1]), sys.stdout.buffer, 4<<20)' "$IMG" \
        | sudo dd of="/dev/r${TARGET#/dev/}" bs=4m || die "Schreiben fehlgeschlagen."
    sync
fi
diskutil eject "$TARGET" >/dev/null 2>&1 || true

echo
echo "=============================================================="
echo " Fertig! Karte kann raus."
echo "  (Meldet der Mac 'Volume nicht lesbar': Auswerfen klicken - das ist normal,"
echo "   der Mac kann das Linux-Dateisystem nicht lesen.)"
echo
echo "  Karte in den Pi, einschalten. Der erste Start legt die Datenpartition an"
echo "  und startet einmal neu (ca. 1 Minute), danach laeuft ModelCore."
echo "=============================================================="
read -r -p "Enter zum Schliessen " _
