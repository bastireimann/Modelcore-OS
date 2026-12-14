#!/bin/bash -e
# LOWTONE ModelCore OS - Dienste einschalten (laeuft im neuen System)

# ModelCore startet ohne Desktop direkt im Vollbild
systemctl set-default graphical.target
systemctl enable modelcore.service
systemctl disable getty@tty1.service || true

# Box-Dienste
systemctl enable lowtone-firstboot.service
systemctl enable lowtone-performance.service
systemctl enable lowtone-web.service
systemctl enable lowtone-bt-bruecke.service
systemctl enable lowtone-midi-bt.service
systemctl enable NetworkManager.service bluetooth.service avahi-daemon.service || true

# die Root-Partition wird nicht vergroessert - der Rest der Karte wird Datenpartition
systemctl disable rpi-resize.service 2>/dev/null || true        # Trixie
systemctl disable resize2fs_once 2>/dev/null || true            # Bookworm
update-rc.d resize2fs_once remove 2>/dev/null || true

# nichts, was im Proberaum ungefragt Rechenzeit oder Internet braucht
for T in apt-daily.timer apt-daily-upgrade.timer man-db.timer e2scrub_all.timer fstrim.timer; do
	systemctl disable "$T" 2>/dev/null || true
done

# Benutzer darf Audio mit Echtzeit-Prioritaet, Bildschirm und Eingabegeraete
U="$(getent passwd 1000 | cut -d: -f1)"
for G in audio video render input bluetooth; do
	getent group "$G" >/dev/null && adduser "$U" "$G" >/dev/null || true
done
