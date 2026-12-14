@echo off
rem LOWTONE ModelCore - alles fuer die Box (Raspberry Pi) per Doppelklick vom PC aus.
rem Liegt im Ordner LowtoneAmpCore (neben ModelCore_Pi.tar.gz). Die Befehle laufen per SSH auf dem Pi.
chcp 65001 >nul
cd /d "%~dp0"
set "PI=basti@modelcore.local"

:menu
echo.
echo   =====================================================
echo    LOWTONE ModelCore - Box-Werkzeuge   (Pi: %PI%)
echo   =====================================================
echo.
echo    1  Verbindung reparieren (Hotspot aus, Pi Connect an)
echo    2  ModelCore aktualisieren (Paket kopieren + bauen)
echo    3  Terminal auf dem Pi oeffnen
echo    4  Handy per Bluetooth koppeln (3 Minuten)
echo    5  MIDI-Pedal per Bluetooth koppeln
echo    6  Pi neu starten
echo    7  Pi herunterfahren
echo    8  Passwort nur noch einmal eingeben (SSH-Schluessel einrichten)
echo.
echo    B  Bluetooth-Bruecke + Hotspot 5 GHz auf die laufende Box
echo    9  ModelCore OS bauen (auf dem Pi, ca. 1 Stunde)
echo    A  ModelCore-OS-Abbild vom Pi auf den PC holen (nach Output\)
echo    W  ModelCore OS: Wartungsmodus an (System beschreibbar)
echo    S  ModelCore OS: Schreibschutz wieder an
echo    L  ModelCore-Meldungen live ansehen (Strg+C beendet)
echo    0  Ende
echo.
set "W="
set /p W="  Auswahl: "
if "%W%"=="1" goto fix
if "%W%"=="2" goto update
if "%W%"=="3" goto term
if "%W%"=="4" goto handy
if "%W%"=="5" goto pedal
if "%W%"=="6" goto reboot
if "%W%"=="7" goto off
if "%W%"=="8" goto key
if /i "%W%"=="B" goto btfix
if "%W%"=="9" goto osbau
if /i "%W%"=="A" goto oshol
if /i "%W%"=="W" goto wartan
if /i "%W%"=="S" goto wartaus
if /i "%W%"=="L" goto live
if "%W%"=="0" exit /b 0
goto menu

:fix
echo.
echo Verbinde mit dem Pi ... (Passwort von basti; beim Tippen erscheint nichts, das ist normal)
ping -n 1 -4 modelcore.local
ssh -o ConnectTimeout=10 -t %PI% "echo; echo '== Netz =='; nmcli -t -f NAME,DEVICE connection show --active; if nmcli -t -f NAME connection show --active | grep -q LOWTONE-Hotspot; then echo; echo 'Hotspot ist an - schalte ihn aus und gehe ins Heim-WLAN ...'; sudo nmcli connection down LOWTONE-Hotspot; sleep 10; nmcli -t -f NAME,DEVICE connection show --active; fi; echo; echo '== Pi Connect =='; rpi-connect on >/dev/null 2>&1; sleep 2; rpi-connect status; echo; echo 'Steht oben signed out: im Terminal (Punkt 3) rpi-connect signin eingeben.'"
goto done

:update
if not exist "ModelCore_Pi.tar.gz" (
  echo ModelCore_Pi.tar.gz fehlt in diesem Ordner.
  goto done
)
echo.
echo 1/2 Paket kopieren ...
scp ModelCore_Pi.tar.gz %PI%:~
if errorlevel 1 goto done
echo.
echo 2/2 Auspacken und bauen (dauert einige Minuten) ...
ssh -t %PI% "cd ~ && tar xzf ModelCore_Pi.tar.gz && cd LowtoneAmpCore && bash BAUEN_LINUX.sh && echo && echo 'Fertig - Pi startet neu ...' && sudo reboot"
goto done

:term
ssh -t %PI%
goto menu

:handy
ssh %PI% "mkdir -p ~/LowtoneAmpCore"
scp HANDY_KOPPELN.sh lowtone-bt-bruecke.py %PI%:~/LowtoneAmpCore/
ssh -t %PI% "cd ~/LowtoneAmpCore && bash HANDY_KOPPELN.sh"
goto done

:pedal
ssh %PI% "mkdir -p ~/LowtoneAmpCore"
scp MIDI_PEDAL_KOPPELN.sh %PI%:~/LowtoneAmpCore/
ssh -t %PI% "cd ~/LowtoneAmpCore && bash MIDI_PEDAL_KOPPELN.sh"
goto done

:reboot
ssh -t %PI% "sudo reboot"
goto done

:off
ssh -t %PI% "sudo poweroff"
echo Nach ca. 15 Sekunden (gruene LED aus) kannst du den Stecker ziehen.
goto done

:key
if not exist "%USERPROFILE%\.ssh\id_ed25519.pub" (
  echo Erzeuge einen SSH-Schluessel auf dem PC - einfach 3x Enter druecken ...
  ssh-keygen -t ed25519 -f "%USERPROFILE%\.ssh\id_ed25519"
)
echo Uebertrage den Schluessel auf den Pi (ein letztes Mal Passwort) ...
type "%USERPROFILE%\.ssh\id_ed25519.pub" | ssh %PI% "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && echo Schluessel eingerichtet."
goto done

:btfix
echo.
echo Neue Bluetooth-Bruecke kopieren und Hotspot auf 5 GHz stellen ...
ssh %PI% "mkdir -p ~/LowtoneAmpCore"
scp lowtone-bt-bruecke.py BOX_EINRICHTEN.sh %PI%:~/LowtoneAmpCore/
if errorlevel 1 goto done
ssh -t %PI% "sudo install -m 755 ~/LowtoneAmpCore/lowtone-bt-bruecke.py /usr/local/bin/lowtone-bt-bruecke.py && sudo systemctl restart lowtone-bt-bruecke && sudo raspi-config nonint do_wifi_country DE; if nmcli -t -f NAME connection show | grep -qx LOWTONE-Hotspot; then sudo nmcli connection modify LOWTONE-Hotspot 802-11-wireless.band a 802-11-wireless.channel 36 && echo 'Hotspot: 5 GHz (Kanal 36)'; fi; echo; echo 'Bruecke neu gestartet. Meldungen: journalctl -u lowtone-bt-bruecke -f'"
goto done

:osbau
echo.
echo ModelCore-OS-Bausatz auf den Pi kopieren ...
ssh %PI% "mkdir -p ~/LowtoneAmpCore"
scp -r os web lowtone-bt-bruecke.py BOX_EINRICHTEN.sh HANDY_KOPPELN.sh MIDI_PEDAL_KOPPELN.sh %PI%:~/LowtoneAmpCore/
if errorlevel 1 goto done
echo.
echo Bau startet auf dem Pi. Bricht die Verbindung ab, baut der Pi weiter -
echo wieder ansehen mit Punkt 3 und dann:  tmux attach -t osbau
ssh -t %PI% "bash ~/LowtoneAmpCore/os/MODELCORE_OS_BAUEN.sh"
goto done

:oshol
if not exist "Output" mkdir "Output"
echo.
echo Hole das neueste Abbild ...
scp %PI%:~/modelcore-os-bau/deploy/*.img.xz Output\
if errorlevel 1 goto done
echo.
echo Fertig: Output\  - mit dem Raspberry Pi Imager auf eine ZWEITE SD-Karte schreiben
echo ("Eigenes Image", Frage nach Einstellungen mit NEIN beantworten).
goto done

:wartan
ssh -t %PI% "sudo lowtone-wartung an"
goto done

:wartaus
ssh -t %PI% "sudo lowtone-wartung aus"
goto done

:live
ssh -t %PI% "journalctl -f -u modelcore -u lowtone-bt-bruecke -u lowtone-web"
goto done

:done
echo.
pause
goto menu
