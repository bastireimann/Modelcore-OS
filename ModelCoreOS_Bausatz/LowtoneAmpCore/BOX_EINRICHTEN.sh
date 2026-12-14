#!/bin/bash
# LOWTONE ModelCore Box - Raspberry Pi 5 als Proberaum-Box einrichten
# Starten mit:   bash BOX_EINRICHTEN.sh
#
#  1. Audio-Tuning: Echtzeit-Rechte fuer Audio, Prozessor dauerhaft auf Hoechstleistung
#  2. Autostart:    Pi startet direkt in den Desktop und oeffnet ModelCore
#  3. Hotspot:      eigenes WLAN "LOWTONE-ModelCore" (10.42.0.1) - springt nur an, wenn
#                   kein bekanntes WLAN da ist (zu Hause bleibt der Pi in deinem WLAN)
#  4. MIDI-Pedal:   Bluetooth-Pedal koppeln (USB-Pedale brauchen nichts, einfach anstecken)
#  5. Handy:        App per Bluetooth mit der Box verbinden (zusaetzlich zum WLAN)
# Jeder Schritt kann einzeln uebersprungen werden. Mehrfach ausfuehren schadet nicht.
set -e
ME="$(whoami)"
HOMEDIR="$HOME"
MODELCORE="$HOMEDIR/LOWTONE/ModelCore/ModelCore"

ask() {  # ask "Frage" -> 0 = ja
    local a
    read -r -p "$1 [J/n] " a
    [[ -z "$a" || "$a" =~ ^[JjYy] ]]
}

echo
echo "=== LOWTONE ModelCore Box einrichten (Benutzer: $ME) ==="
echo

# ------------------------------------------------------------------ 1. Audio-Tuning
if ask "1) Audio-Tuning (Echtzeit-Rechte + Prozessor auf Hoechstleistung)?"; then
    sudo usermod -aG audio "$ME"
    sudo tee /etc/security/limits.d/95-lowtone-audio.conf >/dev/null <<'EOF'
# LOWTONE: Audio-Programme duerfen mit Echtzeit-Prioritaet laufen
@audio   -  rtprio     95
@audio   -  memlock    unlimited
@audio   -  nice       -19
EOF
    sudo tee /etc/systemd/system/lowtone-performance.service >/dev/null <<'EOF'
[Unit]
Description=LOWTONE: Prozessor dauerhaft auf Hoechstleistung (kein Knacksen durch Hochtakten)

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo performance > "$g"; done'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    sudo systemctl daemon-reload
    sudo systemctl enable --now lowtone-performance.service
    echo "   -> fertig (wirkt komplett nach dem Neustart)"
fi
echo

# ------------------------------------------------------------------ 2. Autostart
if ask "2) Autostart: Pi startet in den Desktop und oeffnet ModelCore?"; then
    if [ ! -x "$MODELCORE" ]; then
        echo "   !!! $MODELCORE nicht gefunden - erst LowtoneAmpCore/BAUEN_LINUX.sh ausfuehren."
    else
        sudo raspi-config nonint do_boot_behaviour B4   # Desktop mit automatischer Anmeldung
        mkdir -p "$HOMEDIR/LOWTONE"
        cat > "$HOMEDIR/LOWTONE/modelcore_start.sh" <<EOF
#!/bin/bash
# LOWTONE: wartet kurz auf das USB-Interface, dann ModelCore starten
for i in \$(seq 1 20); do
    grep -qi "scarlett\|usb" /proc/asound/cards && break
    sleep 1
done
sleep 2
exec "$MODELCORE"
EOF
        chmod +x "$HOMEDIR/LOWTONE/modelcore_start.sh"
        mkdir -p "$HOMEDIR/.config/labwc"
        touch "$HOMEDIR/.config/labwc/autostart"
        if ! grep -q "modelcore_start.sh" "$HOMEDIR/.config/labwc/autostart"; then
            echo "$HOMEDIR/LOWTONE/modelcore_start.sh &" >> "$HOMEDIR/.config/labwc/autostart"
        fi
        echo "   -> fertig. Abschalten: die Zeile mit modelcore_start.sh aus ~/.config/labwc/autostart loeschen"
    fi
fi
echo

# ------------------------------------------------------------------ 3. Hotspot
if ask "3) Eigener Hotspot 'LOWTONE-ModelCore' fuer den Proberaum?"; then
    PW=""
    while [ ${#PW} -lt 8 ]; do
        read -r -s -p "   WLAN-Passwort fuer den Hotspot (mind. 8 Zeichen): " PW; echo
    done
    # 5 GHz: auf 2,4 GHz stoert der Hotspot das Bluetooth der Box (gleicher Funkchip, gleiche Antenne)
    sudo raspi-config nonint do_wifi_country DE >/dev/null 2>&1 || true
    sudo nmcli connection delete LOWTONE-Hotspot >/dev/null 2>&1 || true
    sudo nmcli connection add type wifi ifname wlan0 con-name LOWTONE-Hotspot \
        ssid "LOWTONE-ModelCore" mode ap \
        802-11-wireless.band a 802-11-wireless.channel 36 802-11-wireless.powersave 2 \
        ipv4.method shared ipv4.addresses 10.42.0.1/24 \
        wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$PW" \
        connection.autoconnect yes connection.autoconnect-priority -100 >/dev/null
    # bekannte WLANs (zu Hause) haben Vorrang: der Hotspot springt nur an, wenn keines da ist
    nmcli -t -f NAME,TYPE connection show | while IFS=: read -r NAME TYPE; do
        if [ "$TYPE" = "802-11-wireless" ] && [ "$NAME" != "LOWTONE-Hotspot" ]; then
            sudo nmcli connection modify "$NAME" connection.autoconnect-priority 10 || true
        fi
    done
    echo "   -> fertig. Im Proberaum (ohne bekanntes WLAN) erscheint 'LOWTONE-ModelCore'."
    echo "      Handy damit verbinden, in der App BOX -> 'Box-Hotspot (10.42.0.1)'."
    echo "      Zu Hause von Hand einschalten:  sudo nmcli connection up LOWTONE-Hotspot"
    echo "      (dann ist der Pi nicht mehr in deinem WLAN - zurueck: Neustart)"
    echo "      Der Hotspot funkt auf 5 GHz. Sieht ein altes Handy ihn nicht:"
    echo "      sudo nmcli connection modify LOWTONE-Hotspot 802-11-wireless.band bg 802-11-wireless.channel 6"
fi
echo

# ------------------------------------------------------------------ 4. MIDI-Pedal
if ask "4) MIDI-Pedal per Bluetooth koppeln (M-VAVE Chocolate)? (USB-Pedal: n)"; then
    bash "$(dirname "$0")/MIDI_PEDAL_KOPPELN.sh" || echo "   !!! Koppeln hat nicht geklappt - spaeter nochmal: bash MIDI_PEDAL_KOPPELN.sh"
fi
echo

# ------------------------------------------------------------------ 5. Handy per Bluetooth
if ask "5) Handy per Bluetooth koppeln (App-Verbindung ohne WLAN)?"; then
    bash "$(dirname "$0")/HANDY_KOPPELN.sh" || echo "   !!! Hat nicht geklappt - spaeter nochmal: bash HANDY_KOPPELN.sh"
fi
echo
echo "=============================================================="
echo " Alles erledigt. Jetzt einmal neu starten:   sudo reboot"
echo "=============================================================="
