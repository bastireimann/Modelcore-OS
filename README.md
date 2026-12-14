LOWTONE ModelCore OS  -  eigenes System fuer die Box (Raspberry Pi 5)
=====================================================================

Was es ist
  Ein schlankes Raspberry-Pi-System ohne Desktop, das direkt in ModelCore startet.
  Gebaut mit pi-gen (dem offiziellen Bauwerkzeug von Raspberry Pi), auf derselben
  System-Version wie die laufende Box (Bookworm oder Trixie).

  - startet ohne Desktop direkt ModelCore im Vollbild (cage) - mit Bildschirm/Touch oder ohne
  - Schreibschutz: das System laeuft schreibgeschuetzt (overlayroot). Stecker ziehen im
    Proberaum schadet der SD-Karte nicht mehr.
  - Datenpartition "LTDATA" (Rest der Karte): Amps, Einstellungen, Presets, gekoppelte
    Bluetooth-Geraete, WLAN, Hotspot, Meldungen und Absturzberichte bleiben immer erhalten
  - stuerzt ModelCore ab, ist es nach ca. 2 Sekunden wieder da, und der Absturz wird
    aufgezeichnet (coredumpctl list)
  - Meldungen ueberleben den Neustart (journalctl -b -1)
  - Hotspot auf 5 GHz (auf 2,4 GHz stoert er das Bluetooth der Box)
  - Bluetooth-Bruecke schreibt bei jeder Trennung Dauer, Datenmenge und Grund ins Log
  - Weboberflaeche, Handy-App per WLAN und Bluetooth, MIDI-Pedal: wie bisher
  - Pisound vorbereitet: in config.txt die Zeile "#dtoverlay=pisound" aktivieren

Bauen (vom PC aus)
  BOX_WERKZEUGE.bat -> 9   kopiert den Bausatz auf den Pi und baut dort (ca. 45-90 Minuten).
                            Fragt einmal nach dem Benutzer-Passwort fuer das neue System.
                            Die laufende Box wird dabei komplett eingesammelt: Programm, Amps,
                            Skins, Einstellungen, Bluetooth-Kopplungen, WLAN + Hotspot.
  BOX_WERKZEUGE.bat -> A   holt das fertige Abbild nach Output\ModelCoreOS-....img.xz

  Voraussetzungen: Internet am Pi, 12 GB frei (sonst USB-Stick/SSD mit ext4:
  LOWTONE_OS_WORK=/media/.../bau bash ~/LowtoneAmpCore/os/MODELCORE_OS_BAUEN.sh).
  Nicht im Proberaum bauen - der Pi ist dabei voll ausgelastet.
  Bricht die SSH-Verbindung ab, baut der Pi weiter:  tmux attach -t osbau
  Abgebrochen? Weiter mit:  bash ~/LowtoneAmpCore/os/MODELCORE_OS_BAUEN.sh --weiter
  ModelCore vorher neu bauen:  ... MODELCORE_OS_BAUEN.sh --neu

Auf die Box bringen - am Mac (Kartenleser), am einfachsten:
  os/MODELCORE_OS_AUF_KARTE_MAC.command doppelklicken. Holt das neueste Abbild direkt vom Pi,
  zeigt nur externe Laufwerke bis 256 GB an (die Mac-Platte ist gesperrt), fragt mit "JA" nach
  und schreibt + prueft die Karte (mit Raspberry Pi Imager, falls installiert).
  Startet es per Doppelklick nicht:  chmod +x MODELCORE_OS_AUF_KARTE_MAC.command

Oder von Hand
  1. Raspberry Pi Imager -> Betriebssystem -> "Eigenes Image" -> die .img.xz-Datei
  2. auf eine ZWEITE SD-Karte schreiben (die alte bleibt als Reserve)
     Die Frage nach "Einstellungen anpassen" mit NEIN beantworten - ist schon alles drin.
  3. Karte in den Pi, einschalten. Der erste Start legt die Datenpartition an und startet
     einmal neu (ca. 1 Minute). Danach laeuft ModelCore.

Wartung (per SSH, ssh basti@modelcore.local)
  lowtone-wartung status          Schreibschutz, Datenpartition, Dienste, Hotspot
  lowtone-wartung an              Wartungsmodus: System beschreibbar (z. B. sudo apt upgrade)
  lowtone-wartung aus             Schreibschutz wieder an
  lowtone-wartung hotspot 2g|5g   Hotspot-Band (falls ein altes Handy 5 GHz nicht sieht)
  journalctl -u modelcore -f      ModelCore-Meldungen live
  journalctl -b -1                Meldungen vom letzten Lauf (vor dem Neustart)
  coredumpctl list / info         Absturzberichte

  Neues ModelCore ohne neues Abbild: wie bisher BOX_WERKZEUGE.bat -> 2. Das auf der Box
  gebaute Programm liegt auf der Datenpartition und hat Vorrang vor dem im Abbild.
  (Dafuer vorher "lowtone-wartung an", weil der Build Pakete installiert - danach "aus".)

Aufbau
  os/MODELCORE_OS_BAUEN.sh            Bauskript (laeuft auf dem Pi)
  os/stage-lowtone/                   eigene pi-gen-Stufe
     00-lowtone/00-packages-nr        zusaetzliche Pakete (cage, overlayroot, ...)
     00-lowtone/01-packages-nr        wird beim Bau erzeugt: Bibliotheken fuer ModelCore
     00-lowtone/02-run.sh             kopiert alles ins System, fstab, cmdline, config.txt
     00-lowtone/03-run-chroot.sh      schaltet die Dienste ein
     00-lowtone/rootfs/               Dienste, Kiosk-Start, erster Start, Wartung
  Noch nicht drin (spaeter): Echtzeit-Kernel (PREEMPT_RT), A/B-Updates ohne SD-Wechsel.

Lizenz: AGPL-3.0-only, Copyright (C) 2026 Sebastian Reimann / LOWTONE AUDIO.
pi-gen: BSD-3-Clause, Raspberry Pi Ltd.
