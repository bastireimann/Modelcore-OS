#!/bin/bash
# LOWTONE: haelt das Bluetooth-MIDI-Pedal verbunden (MAC steht in midi_bt.conf)
CONF=/home/@USER@/LOWTONE/midi_bt.conf
while true; do
    MAC=$(head -n1 "$CONF" 2>/dev/null)
    if [ -n "$MAC" ] && ! bluetoothctl info "$MAC" 2>/dev/null | grep -q "Connected: yes"; then
        timeout 12 bluetoothctl connect "$MAC" >/dev/null 2>&1 || true
    fi
    sleep 5
done
