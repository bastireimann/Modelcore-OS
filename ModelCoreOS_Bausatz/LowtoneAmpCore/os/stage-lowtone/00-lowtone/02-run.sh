#!/bin/bash -e
# LOWTONE ModelCore OS - Dateien ins System kopieren (laeuft auf dem Bau-Rechner als root)
# ROOTFS_DIR, FIRST_USER_NAME kommen von pi-gen.

U="${FIRST_USER_NAME}"
HOMEDIR="${ROOTFS_DIR}/home/${U}"

# --- feste Systemdateien (Dienste, Kiosk, Wartung) - @USER@ wird ersetzt -------------------------
# Rechte vereinheitlichen: per scp von Windows kopierte Ordner haben oft 700 - das wuerde sonst auch
# /etc, /usr, /opt im neuen System fuer normale Benutzer sperren (cp -a uebernimmt die Rechte).
find rootfs -type d -exec chmod 755 {} +
find rootfs -type f -exec chmod 644 {} +
sed -i 's/\r$//' rootfs/opt/lowtone/bin/* rootfs/usr/local/bin/*   # falls Windows-Zeilenenden
cp -r --no-preserve=mode,ownership rootfs/. "${ROOTFS_DIR}/"
grep -rlZ "@USER@" rootfs | sed -z "s#^rootfs#${ROOTFS_DIR}#" | xargs -0 -r sed -i "s/@USER@/${U}/g"
chmod 755 "${ROOTFS_DIR}"/opt/lowtone/bin/* "${ROOTFS_DIR}"/usr/local/bin/lowtone-*
chmod 755 "${ROOTFS_DIR}"/opt "${ROOTFS_DIR}"/opt/lowtone "${ROOTFS_DIR}"/opt/lowtone/bin

# --- eingesammelte Box (MODELCORE_OS_BAUEN.sh): Programm, Web, Bluetooth, WLAN --------------------
find files/payload/opt files/payload/usr -type d -exec chmod 755 {} + 2>/dev/null || true
cp -a files/payload/. "${ROOTFS_DIR}/"
chown -R root:root "${ROOTFS_DIR}/opt/lowtone" "${ROOTFS_DIR}/usr/local"
if [ -d "${ROOTFS_DIR}/etc/NetworkManager/system-connections" ]; then
	chown -R root:root "${ROOTFS_DIR}/etc/NetworkManager/system-connections"
	chmod 600 "${ROOTFS_DIR}"/etc/NetworkManager/system-connections/* 2>/dev/null || true
fi
[ -d "${ROOTFS_DIR}/var/lib/bluetooth" ] && chown -R root:root "${ROOTFS_DIR}/var/lib/bluetooth"

# --- Heimatordner: Amps, Einstellungen, Presets, Pedal ------------------------------------------
cp -a files/home/. "${HOMEDIR}/"
DOCS_REL="$(cat files/docs_dir 2>/dev/null || echo Documents)"
ARCHIV="${HOMEDIR}/${DOCS_REL}/LOWTONE Archive"
mkdir -p "${ARCHIV}/Skins" "${HOMEDIR}/LOWTONE"
for D in "${ROOTFS_DIR}"/opt/lowtone/share/Packs/*/; do   # mitgelieferte Amps, falls noch nicht da
	[ -d "$D" ] || continue
	N="$(basename "$D")"
	[ -e "${ARCHIV}/${N}" ] || cp -R "$D" "${ARCHIV}/${N}"
done
for D in "${ROOTFS_DIR}"/opt/lowtone/share/Skins/*/; do
	[ -d "$D" ] || continue
	N="$(basename "$D")"
	[ -e "${ARCHIV}/Skins/${N}" ] || cp -R "$D" "${ARCHIV}/Skins/${N}"
done
[ -d "${HOMEDIR}/.ssh" ] && chmod 700 "${HOMEDIR}/.ssh" && chmod 600 "${HOMEDIR}"/.ssh/* 2>/dev/null || true
chown -R 1000:1000 "${HOMEDIR}"

# --- Boot: kein Vergroessern der Root-Partition (die Datenpartition kommt beim ersten Start dazu),
#     Interrupts als Threads (bessere Audio-Latenz) -----------------------------------------------
CMDLINE="${ROOTFS_DIR}/boot/firmware/cmdline.txt"
# Trixie: "resize"-Schalter, Bookworm: init=.../firstboot vergroessern beide die Root-Partition
sed -i -e 's/ resize\b//' -e 's/ init=[^ ]*\(firstboot\|init_resize\)[^ ]*//' "$CMDLINE"
grep -q threadirqs "$CMDLINE" || sed -i 's/$/ threadirqs/' "$CMDLINE"

CONFIG="${ROOTFS_DIR}/boot/firmware/config.txt"
if ! grep -q "LOWTONE" "$CONFIG"; then
	cat >> "$CONFIG" <<'EOF'

[all]
# --- LOWTONE ModelCore OS ---
# Pisound-Soundkarte: Zeile unten aktivieren (# entfernen)
#dtoverlay=pisound
EOF
fi

# --- Datenpartition + was darauf liegt (eingehaengt per Bind, ueberlebt den Schreibschutz) -------
mkdir -p "${ROOTFS_DIR}/data" "${ROOTFS_DIR}/var/log/journal" "${ROOTFS_DIR}/var/lib/systemd/coredump"
if ! grep -q "LTDATA" "${ROOTFS_DIR}/etc/fstab"; then
	cat >> "${ROOTFS_DIR}/etc/fstab" <<EOF
# --- LOWTONE ModelCore OS: Datenpartition (Amps, Einstellungen, Kopplungen, WLAN, Logs) ---
LABEL=LTDATA  /data  ext4  defaults,noatime,nofail,x-systemd.device-timeout=10s  0  2
/data/home        /home/${U}                              none  bind,nofail,x-systemd.requires-mounts-for=/data  0  0
/data/bluetooth   /var/lib/bluetooth                      none  bind,nofail,x-systemd.requires-mounts-for=/data  0  0
/data/network     /etc/NetworkManager/system-connections  none  bind,nofail,x-systemd.requires-mounts-for=/data  0  0
/data/journal     /var/log/journal                        none  bind,nofail,x-systemd.requires-mounts-for=/data  0  0
/data/coredump    /var/lib/systemd/coredump               none  bind,nofail,x-systemd.requires-mounts-for=/data  0  0
EOF
fi

# --- Begruessung beim Anmelden per SSH -------------------------------------------------------------
cat > "${ROOTFS_DIR}/etc/motd" <<'EOF'

  LOWTONE ModelCore OS
  --------------------
  lowtone-wartung status      Schreibschutz, Datenpartition, Dienste
  lowtone-wartung an          System beschreibbar machen (fuer Updates), Neustart
  lowtone-wartung aus         Schreibschutz wieder an, Neustart
  lowtone-wartung hotspot 2g|5g   Hotspot-Band umstellen
  journalctl -u modelcore -f  ModelCore-Meldungen live
  coredumpctl list            Absturzberichte

EOF
