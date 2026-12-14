#!/bin/bash
# LOWTONE ModelCore OS - Copyright (C) 2026 Sebastian Reimann / LOWTONE AUDIO
# SPDX-License-Identifier: AGPL-3.0-only  (siehe LIZENZ.txt)
# =====================================================================
#  LOWTONE ModelCore OS bauen  -  eigenes Abbild fuer die Box (Raspberry Pi 5)
#
#  Laeuft AUF DEM PI (Raspberry Pi OS 64 Bit, Bookworm oder Trixie):
#      bash ~/LowtoneAmpCore/os/MODELCORE_OS_BAUEN.sh
#  oder vom PC aus: BOX_WERKZEUGE.bat -> Punkt 9.
#
#  Was passiert:
#   1. ModelCore-Programm suchen (oder bauen)
#   2. alles einsammeln, was die laufende Box ausmacht: Programm, Amps, Skins, Einstellungen,
#      gekoppelte Bluetooth-Geraete (Handy, Pedal), WLAN + Hotspot, Weboberflaeche
#   3. mit pi-gen (dem offiziellen Bauwerkzeug von Raspberry Pi) ein schlankes System ohne
#      Desktop bauen, das direkt in ModelCore startet
#  Ergebnis: ~/modelcore-os-bau/deploy/ModelCoreOS-....img.xz  -> mit dem Raspberry Pi Imager
#  ("Eigenes Image") auf eine ZWEITE SD-Karte schreiben. Die alte Karte bleibt als Reserve.
#
#  Dauer: ca. 45-90 Minuten, Platz: mind. 12 GB frei, Internet noetig.
#  Die Box spielt waehrenddessen weiter, nur nicht im Proberaum bauen (CPU-Last).
#  Optionen:  --neu      ModelCore vorher neu bauen
#             --weiter   abgebrochenen Bau fortsetzen (fertige Stufen werden uebersprungen)
# =====================================================================
set -euo pipefail

OSDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$OSDIR/.." && pwd)"                     # LowtoneAmpCore
ME="$(id -un)"
HOMEDIR="$HOME"
WORK="${LOWTONE_OS_WORK:-$HOMEDIR/modelcore-os-bau}"
STAGE_SRC="$OSDIR/stage-lowtone"
SUB="$STAGE_SRC/00-lowtone"
PAYLOAD="$SUB/files/payload"
LOG="$WORK/bau_log_os.txt"
REBUILD=0
CONTINUE=0
for a in "$@"; do
    case "$a" in
        --neu) REBUILD=1 ;;
        --weiter) CONTINUE=1 ;;
        *) echo "Unbekannte Option: $a"; exit 1 ;;
    esac
done

say()  { echo; echo "=== $* ==="; }
die()  { echo; echo "!!! $*"; exit 1; }

# --- in tmux weiterlaufen lassen: bricht die SSH-Verbindung ab, baut der Pi trotzdem weiter ---------
if [ -z "${TMUX:-}" ] && [ -z "${LOWTONE_NO_TMUX:-}" ]; then
    command -v tmux >/dev/null || sudo apt-get install -y tmux >/dev/null
    # alte, schon beendete Sitzung (wartet nur auf Enter) wegraeumen - eine laufende bleibt
    if tmux has-session -t osbau 2>/dev/null && ! pgrep -f "build.sh -c" >/dev/null; then
        tmux kill-session -t osbau
    fi
    echo "Der Bau laeuft in einer tmux-Sitzung 'osbau'. Faellt die Verbindung weg, baut der Pi weiter."
    echo "Wieder ansehen mit:  tmux attach -t osbau"
    sleep 2
    exec tmux new-session -A -s osbau "LOWTONE_NO_TMUX=1 bash '$OSDIR/MODELCORE_OS_BAUEN.sh' $*; echo; read -r -p 'Enter zum Schliessen ' _"
fi

echo
echo "=============================================================="
echo "  LOWTONE ModelCore OS bauen"
echo "=============================================================="

# ------------------------------------------------------------------ 0. Pruefungen
[ "$(uname -m)" = "aarch64" ] || die "Das geht nur auf dem Pi 5 mit 64-Bit-System (gefunden: $(uname -m))."
. /etc/os-release
CODENAME="${VERSION_CODENAME:-}"
case "$CODENAME" in
    trixie)   PIGEN_BRANCH="arm64" ;;
    bookworm) PIGEN_BRANCH="bookworm-arm64" ;;
    *) die "Unbekannte System-Version '$CODENAME' (erwartet: bookworm oder trixie)." ;;
esac
echo "System der Box: $PRETTY_NAME  -> ModelCore OS wird ebenfalls auf '$CODENAME' gebaut"
echo "(gleiche Version, damit das fertige ModelCore-Programm darauf laeuft)"

mkdir -p "$WORK"
FS="$(stat -f -c %T "$WORK")"
case "$FS" in
    ext2/ext3|ext4|btrfs|xfs) ;;
    *) die "Der Bau-Ordner $WORK liegt auf '$FS'. Das braucht ein Linux-Dateisystem (ext4).
    Anderen Ordner waehlen:  LOWTONE_OS_WORK=/pfad/zum/ordner bash $0" ;;
esac
FREE_GB=$(df --output=avail -BG "$WORK" | tail -1 | tr -dc '0-9')
[ "$FREE_GB" -ge 12 ] || die "Nur $FREE_GB GB frei in $WORK - es werden mindestens 12 GB gebraucht.
    Tipp: USB-Stick/SSD mit ext4 anstecken und  LOWTONE_OS_WORK=/media/.../bau bash $0"
exec > >(tee -a "$LOG") 2>&1
echo "Bau-Ordner: $WORK  ($FREE_GB GB frei)   Protokoll: $LOG"

# ------------------------------------------------------------------ 1. ModelCore-Programm
say "1/5 ModelCore-Programm"
BUILD="$ROOT/plugin/build_linux"
find_bin() {
    local art="$BUILD/LowtoneAmpCore_artefacts"
    [ -d "$art" ] || return 0
    find "$art" -path "*Standalone*" -type f -executable 2>/dev/null | head -1
}
BIN="$(find_bin)"
if [ -z "$BIN" ] && [ -x "$HOMEDIR/LOWTONE/ModelCore/ModelCore" ] && [ "$REBUILD" = 0 ]; then
    BIN="$HOMEDIR/LOWTONE/ModelCore/ModelCore"
fi
if [ -z "$BIN" ] && [ -x /opt/lowtone/ModelCore ] && [ "$REBUILD" = 0 ]; then
    BIN=/opt/lowtone/ModelCore      # Box laeuft schon mit ModelCore OS
fi
if [ -z "$BIN" ] || [ "$REBUILD" = 1 ]; then
    echo "ModelCore wird gebaut (15-30 Minuten) ..."
    sudo apt-get update
    sudo apt-get install -y build-essential cmake git pkg-config \
        libasound2-dev libjack-jackd2-dev libfreetype-dev libfontconfig1-dev \
        libx11-dev libxcomposite-dev libxcursor-dev libxext-dev libxinerama-dev \
        libxrandr-dev libxrender-dev libgtk-3-dev
    JOBS="$(nproc)"; [ "$JOBS" -gt 3 ] && JOBS=3
    cmake -S "$ROOT/plugin" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release -DLOWTONE_ASIO=OFF
    cmake --build "$BUILD" --config Release -j "$JOBS"
    BIN="$(find_bin)"
    [ -n "$BIN" ] || die "Build fertig, aber kein ModelCore-Programm gefunden."
fi
echo "Programm: $BIN  ($(date -r "$BIN" '+%d.%m.%Y %H:%M'))"
if ldd "$BIN" | grep -q "not found"; then
    ldd "$BIN" | grep "not found"
    die "Dem Programm fehlen Bibliotheken (siehe oben) - erst mit --neu bauen."
fi

# ------------------------------------------------------------------ 2. Box einsammeln
say "2/5 Box einsammeln (Amps, Einstellungen, Bluetooth, WLAN)"
sudo rm -rf "$SUB/files"
mkdir -p "$PAYLOAD/opt/lowtone/share" "$PAYLOAD/usr/local/share/lowtone-web" "$PAYLOAD/usr/local/bin" \
         "$SUB/files/home"
install -m 755 "$BIN" "$PAYLOAD/opt/lowtone/ModelCore"
first() { for f in "$@"; do [ -e "$f" ] && { echo "$f"; return 0; }; done; return 1; }  # erste vorhandene Quelle
for D in Packs Skins; do
    SRC="$(first "$ROOT/plugin/$D" "/opt/lowtone/share/$D")" && cp -R "$SRC" "$PAYLOAD/opt/lowtone/share/$D"
done
SRC="$(first "$ROOT/web" /usr/local/share/lowtone-web)" || die "Weboberflaeche (web/) nicht gefunden."
install -m 755 "$SRC/lowtone-web.py" "$PAYLOAD/usr/local/share/lowtone-web/lowtone-web.py"
install -m 644 "$SRC/index.html"     "$PAYLOAD/usr/local/share/lowtone-web/index.html"
SRC="$(first "$ROOT/lowtone-bt-bruecke.py" /usr/local/bin/lowtone-bt-bruecke.py)" || die "lowtone-bt-bruecke.py fehlt."
install -m 755 "$SRC" "$PAYLOAD/usr/local/bin/lowtone-bt-bruecke.py"
for S in HANDY_KOPPELN.sh MIDI_PEDAL_KOPPELN.sh; do
    SRC="$(first "$ROOT/$S" "/opt/lowtone/share/$S")" && install -m 755 "$SRC" "$PAYLOAD/opt/lowtone/share/$S"
done

# Heimatordner: nur was ModelCore braucht (Amps, Einstellungen, Presets, Pedal, SSH-Schluessel)
H="$SUB/files/home"
copy_home() {  # copy_home <Pfad relativ zu ~>
    local rel="$1"
    [ -e "$HOMEDIR/$rel" ] || return 0
    mkdir -p "$H/$(dirname "$rel")"
    cp -a "$HOMEDIR/$rel" "$H/$rel"
    echo "   + ~/$rel"
}
copy_home ".config/user-dirs.dirs"
DOCS="$(xdg-user-dir DOCUMENTS 2>/dev/null || echo "$HOMEDIR/Documents")"
DOCS_REL="${DOCS#"$HOMEDIR"/}"
[ "$DOCS_REL" = "$DOCS" ] && DOCS_REL="Documents"
copy_home "$DOCS_REL/LOWTONE Archive"
copy_home "LOWTONE/midi_bt.conf"
copy_home ".ssh/authorized_keys"
while IFS= read -r -d '' C; do
    copy_home "${C#"$HOMEDIR"/}"
done < <(find "$HOMEDIR/.config" -maxdepth 1 -mindepth 1 \( -iname "*lowtone*" -o -iname "*modelcore*" -o -iname "*ampcore*" \) -print0 2>/dev/null)
echo "$DOCS_REL" > "$SUB/files/docs_dir"

# Bluetooth-Kopplungen (Handy + Pedal funktionieren auf derselben Box ohne neu zu koppeln)
if sudo test -d /var/lib/bluetooth; then
    sudo mkdir -p "$PAYLOAD/var/lib"
    sudo cp -a /var/lib/bluetooth "$PAYLOAD/var/lib/bluetooth"
    echo "   + Bluetooth-Kopplungen"
fi

# WLAN: bekannte Netze uebernehmen, Hotspot auf 5 GHz (2,4 GHz stoert Bluetooth)
NMDIR="$PAYLOAD/etc/NetworkManager/system-connections"
sudo mkdir -p "$NMDIR"
if sudo test -d /etc/NetworkManager/system-connections; then
    sudo cp -a /etc/NetworkManager/system-connections/. "$NMDIR/" 2>/dev/null || true
fi
# Trixie: WLAN-Netze stehen oft in netplan statt in NetworkManager
if sudo test -d /etc/netplan; then
    sudo mkdir -p "$PAYLOAD/etc/netplan"
    sudo cp -a /etc/netplan/. "$PAYLOAD/etc/netplan/"
    echo "   + netplan: $(sudo ls /etc/netplan | paste -sd ' ')"
fi
HS="$(sudo grep -l "^ssid=LOWTONE-ModelCore" "$NMDIR"/* 2>/dev/null | head -1 || true)"
if [ -z "$HS" ]; then
    PW=""
    while [ ${#PW} -lt 8 ]; do
        read -r -s -p "WLAN-Passwort fuer den Box-Hotspot 'LOWTONE-ModelCore' (mind. 8 Zeichen): " PW; echo
    done
    HS="$NMDIR/LOWTONE-Hotspot.nmconnection"
    sudo tee "$HS" >/dev/null <<EOF
[connection]
id=LOWTONE-Hotspot
uuid=$(cat /proc/sys/kernel/random/uuid)
type=wifi
interface-name=wlan0
autoconnect=true
autoconnect-priority=-100

[wifi]
mode=ap
ssid=LOWTONE-ModelCore
powersave=2

[wifi-security]
key-mgmt=wpa-psk
psk=$PW

[ipv4]
method=shared
address1=10.42.0.1/24

[ipv6]
method=ignore
EOF
fi
sudo sed -i -e '/^band=/d' -e '/^channel=/d' "$HS"
sudo sed -i -e 's/^\[wifi\]$/[wifi]\nband=a\nchannel=36/' "$HS"
sudo chmod 600 "$NMDIR"/* 2>/dev/null || true
sudo chown -R root:root "$NMDIR"
echo "   + WLAN: $(sudo ls "$NMDIR" | sed 's/\.nmconnection$//' | paste -sd ', ')"
echo "   + Hotspot auf 5 GHz (Kanal 36) gestellt"

# ------------------------------------------------------------------ 3. Laufzeit-Bibliotheken
say "3/5 Benoetigte Pakete ermitteln"
declare -A PK=()
add_lib() {  # Paket zur Bibliothek finden
    local f="$1" p=""
    for c in "$f" "$(readlink -f "$f")" "/usr$f"; do
        # "diversion by ... from: ..."-Zeilen von dpkg ueberspringen, nur echte Paketnamen
        p="$(dpkg -S "$c" 2>/dev/null | grep -v '^diversion' | head -1 | cut -d: -f1 | cut -d, -f1)" || p=""
        [[ "$p" =~ ^[a-z0-9][a-z0-9+.-]+$ ]] && break
        p=""
    done
    [ -n "$p" ] && PK["$p"]=1
    return 0
}
while read -r L; do add_lib "$L"; done < <(ldd "$BIN" | awk '/=> \//{print $3} /^[[:space:]]*\/lib/{print $1}')
# JUCE laedt X11, JACK usw. erst zur Laufzeit nach - die sieht ldd nicht
for SO in libX11.so.6 libXext.so.6 libXrandr.so.2 libXinerama.so.1 libXcursor.so.1 libXrender.so.1 \
          libXcomposite.so.1 libXfixes.so.3 libfreetype.so.6 libfontconfig.so.1 libasound.so.2 libjack.so.0; do
    F="$(/sbin/ldconfig -p | awk -v s="$SO" '$1==s && /aarch64|AArch64/ {print $NF; exit}')"
    [ -n "$F" ] && add_lib "$F"
done
# und was das laufende ModelCore tatsaechlich geladen hat
PID="$(pgrep -f "ModelCore$" | head -1 || true)"
if [ -n "$PID" ] && [ -r "/proc/$PID/maps" ]; then
    while read -r L; do add_lib "$L"; done < <(awk '$6 ~ /\.so/ {print $6}' "/proc/$PID/maps" | sort -u)
fi
printf '%s\n' "${!PK[@]}" | sort > "$SUB/01-packages-nr"
echo "$(wc -l < "$SUB/01-packages-nr") Pakete: $(paste -sd ' ' "$SUB/01-packages-nr")"

# ------------------------------------------------------------------ 4. Einstellungen fuer das Abbild
say "4/5 Einstellungen"
HOSTN="$(hostname)"
echo "Name der Box:   $HOSTN   (http://$HOSTN.local)"
echo "Benutzer:       $ME"
UPW=""; UPW2="x"
while [ -z "$UPW" ] || [ "$UPW" != "$UPW2" ]; do
    read -r -s -p "Passwort fuer $ME im neuen System (wie bisher): " UPW; echo
    read -r -s -p "Nochmal: " UPW2; echo
    [ "$UPW" = "$UPW2" ] || echo "   Passwoerter verschieden - nochmal."
done
echo "$ME" > "$SUB/files/user"

PIGEN="$WORK/pi-gen"
CONFIG="$WORK/config"
NOPW_SUDO=0
sudo -n -l 2>/dev/null | grep -q "NOPASSWD: *ALL" && NOPW_SUDO=1
trap 'rm -f "$CONFIG"' EXIT      # enthaelt das Passwort - nie liegen lassen
umask 077
{
    echo "IMG_NAME=ModelCoreOS"
    echo "PI_GEN_RELEASE='LOWTONE ModelCore OS'"
    echo "RELEASE=$CODENAME"
    echo "TARGET_HOSTNAME=$(printf '%q' "$HOSTN")"
    echo "FIRST_USER_NAME=$(printf '%q' "$ME")"
    echo "FIRST_USER_PASS=$(printf '%q' "$UPW")"
    echo "DISABLE_FIRST_BOOT_USER_RENAME=1"
    echo "ENABLE_SSH=1"
    [ "$NOPW_SUDO" = 1 ] && echo "PASSWORDLESS_SUDO=1"   # wie auf der jetzigen Box
    echo "ENABLE_CLOUD_INIT=0"
    echo "LOCALE_DEFAULT=de_DE.UTF-8"
    echo "KEYBOARD_KEYMAP=de"
    echo "KEYBOARD_LAYOUT=German"
    echo "TIMEZONE_DEFAULT=Europe/Berlin"
    echo "WPA_COUNTRY=DE"
    echo "DEPLOY_COMPRESSION=xz"
    echo "WORK_DIR=$(printf '%q' "$WORK/work")"
    echo "DEPLOY_DIR=$(printf '%q' "$WORK/deploy")"
    echo "STAGE_LIST='$PIGEN/stage0 $PIGEN/stage1 $PIGEN/stage2 $PIGEN/stage-lowtone'"
} > "$CONFIG"
umask 022
unset UPW UPW2

# ------------------------------------------------------------------ 5. pi-gen
say "5/5 System bauen (pi-gen, Zweig $PIGEN_BRANCH)"
if [ -d "$PIGEN/.git" ]; then
    git -C "$PIGEN" fetch -q --depth 1 origin "$PIGEN_BRANCH" && git -C "$PIGEN" checkout -q -f FETCH_HEAD \
        || die "pi-gen konnte nicht aktualisiert werden (Internet?)"
else
    git clone -q --depth 1 -b "$PIGEN_BRANCH" https://github.com/RPi-Distro/pi-gen "$PIGEN" \
        || die "pi-gen konnte nicht geladen werden (Internet?)"
fi
echo "Bauwerkzeuge installieren ..."
# shellcheck disable=SC2046
sudo apt-get install -y $(sed -e 's/#.*//' -e 's/^[^:]*://' "$PIGEN/depends" | xargs) >/dev/null
sudo rm -rf "$PIGEN/stage-lowtone"
sudo cp -a "$STAGE_SRC" "$PIGEN/stage-lowtone"
sudo chmod +x "$PIGEN/stage-lowtone/prerun.sh" "$PIGEN/stage-lowtone/00-lowtone/"*-run.sh
touch "$PIGEN/stage2/SKIP_IMAGES"            # nur unser Abbild ausgeben, nicht das normale Lite
if [ "$CONTINUE" = 0 ] && [ -d "$WORK/work/stage-lowtone/rootfs" ]; then
    read -r -p "Ein abgebrochener Bau ist da. Dort weitermachen (spart ca. 30 Minuten)? [J/n] " A
    [[ -z "$A" || "$A" =~ ^[JjYy] ]] && CONTINUE=1
fi
if [ "$CONTINUE" = 1 ]; then
    # eine Stufe gilt als fertig, wenn die naechste schon angefangen hat
    NEXT=(stage1 stage2 stage-lowtone)
    i=0
    for S in stage0 stage1 stage2; do
        rm -f "$PIGEN/$S/SKIP"
        [ -d "$WORK/work/${NEXT[$i]}/rootfs" ] && touch "$PIGEN/$S/SKIP" && echo "   $S schon fertig - uebersprungen"
        i=$((i+1))
    done
else
    rm -f "$PIGEN"/stage{0,1,2}/SKIP
fi

START=$(date +%s)
( cd "$PIGEN" && sudo ./build.sh -c "$CONFIG" ) || {
    rm -f "$CONFIG"
    die "Der Bau ist abgebrochen. Bitte die letzten 60 Zeilen schicken:
    tail -n 60 \"$LOG\"
  Danach weiterbauen mit:  bash $0 --weiter"
}
rm -f "$CONFIG"
sudo rm -rf "$SUB/files"   # enthaelt WLAN-Passwoerter - nicht liegen lassen

IMG="$(ls -t "$WORK/deploy/"*.img.xz 2>/dev/null | head -1 || true)"
MIN=$(( ($(date +%s) - START) / 60 ))
echo
echo "=============================================================="
echo " Fertig nach $MIN Minuten!"
echo "  Abbild:  $IMG"
echo
echo " So kommt es auf die Box:"
echo "  1. Am PC: BOX_WERKZEUGE.bat -> Punkt A (holt das Abbild nach Output\\)"
echo "  2. Raspberry Pi Imager -> Betriebssystem -> 'Eigenes Image' -> diese Datei,"
echo "     auf eine ZWEITE SD-Karte schreiben. Die Frage nach 'Einstellungen anpassen'"
echo "     mit NEIN beantworten (ist schon alles drin)."
echo "  3. Karte in den Pi, einschalten. Der erste Start richtet die Datenpartition ein"
echo "     und startet einmal neu (ca. 1 Minute), danach laeuft ModelCore."
echo "=============================================================="
