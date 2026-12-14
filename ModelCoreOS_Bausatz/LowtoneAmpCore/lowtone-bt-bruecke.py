#!/usr/bin/env python3
# LOWTONE ModelCore Box - Bluetooth-Bruecke fuer die Handy-App
#
# Meldet bei BlueZ einen Bluetooth-Dienst (RFCOMM, UUID der App) an. Verbindet sich ein gekoppeltes Handy,
# reicht die Bruecke die Bytes 1:1 an ModelCore weiter (127.0.0.1:50777, derselbe Weg wie im WLAN).
# Koppeln geht nur, solange HANDY_KOPPELN.sh das Fenster offen hat (Datei /run/lowtone-bt-koppeln).
# Laeuft als Dienst: lowtone-bt-bruecke.service (eingerichtet von HANDY_KOPPELN.sh)
import os
import socket
import threading
import time

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

SERVICE_UUID = "eb8f3dc8-c370-58dd-b825-48b12b267104"   # = mcremote::kBluetoothServiceUuid
CHANNEL = 23
MODELCORE = ("127.0.0.1", 50777)
PAIR_FLAG = "/run/lowtone-bt-koppeln"
PROFILE_PATH = "/lowtone/modelcore/profile"
AGENT_PATH = "/lowtone/modelcore/agent"


def log(*a):
    print("[lowtone-bt]", *a, flush=True)


def pump(src, dst, other, name, stats):
    """Bytes von src nach dst. Merkt sich, wer die Verbindung zuerst beendet hat (fuers Log)."""
    reason = None
    try:
        while True:
            data = src.recv(16384)
            if not data:
                reason = name + " hat beendet"
                break
            dst.sendall(data)
            stats[name] += len(data)
    except OSError as e:
        reason = "%s: %s" % (name, e.strerror or e)
    stats.setdefault("grund", reason or "unbekannt")   # der Erste gewinnt
    for s in (src, dst, other):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


def fmt_bytes(n):
    return "%d B" % n if n < 2048 else "%.1f kB" % (n / 1024.0)


def bridge(fd, who):
    bt = socket.socket(fileno=fd)
    try:
        tcp = socket.create_connection(MODELCORE, timeout=5)
        tcp.settimeout(None)
        tcp.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    except OSError as e:
        log("ModelCore nicht erreichbar:", e)
        bt.close()
        return
    log("Handy verbunden:", who)
    t0 = time.monotonic()
    stats = {"Handy": 0, "ModelCore": 0}
    t = threading.Thread(target=pump, args=(bt, tcp, bt, "Handy", stats), daemon=True)
    t.start()
    pump(tcp, bt, tcp, "ModelCore", stats)
    t.join(1)
    bt.close()
    tcp.close()
    log("Handy getrennt nach %.1f s (Handy->Box %s, Box->Handy %s) - Grund: %s"
        % (time.monotonic() - t0, fmt_bytes(stats["Handy"]), fmt_bytes(stats["ModelCore"]), stats.get("grund")))


class Profile(dbus.service.Object):
    @dbus.service.method("org.bluez.Profile1", in_signature="", out_signature="")
    def Release(self):
        pass

    @dbus.service.method("org.bluez.Profile1", in_signature="oha{sv}", out_signature="")
    def NewConnection(self, device, fd, properties):
        who = str(device).rsplit("/", 1)[-1].replace("dev_", "").replace("_", ":")
        threading.Thread(target=bridge, args=(fd.take(), who), daemon=True).start()

    @dbus.service.method("org.bluez.Profile1", in_signature="o", out_signature="")
    def RequestDisconnection(self, device):
        pass


class Rejected(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.Rejected"


def pairing_open():
    return os.path.exists(PAIR_FLAG)


def trust(device):  # gleich vertrauen, dann verbindet sich das Handy spaeter ohne Rueckfrage
    def later():
        try:
            dev = dbus.Interface(dbus.SystemBus().get_object("org.bluez", device), "org.freedesktop.DBus.Properties")
            dev.Set("org.bluez.Device1", "Trusted", dbus.Boolean(True))
        except dbus.DBusException:
            pass
        return False
    GLib.timeout_add_seconds(2, later)  # nicht mitten im Koppeln


class Agent(dbus.service.Object):
    """Koppeln ohne Bildschirm: nur waehrend des Koppel-Fensters wird alles bestaetigt."""

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Release(self):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def AuthorizeService(self, device, uuid):
        return  # gekoppelte Geraete duerfen den Dienst benutzen

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="s")
    def RequestPinCode(self, device):
        if not pairing_open():
            raise Rejected("Koppeln ist zu")
        return "0000"

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="u")
    def RequestPasskey(self, device):
        if not pairing_open():
            raise Rejected("Koppeln ist zu")
        return dbus.UInt32(0)

    @dbus.service.method("org.bluez.Agent1", in_signature="ouq", out_signature="")
    def DisplayPasskey(self, device, passkey, entered):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def DisplayPinCode(self, device, pincode):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="ou", out_signature="")
    def RequestConfirmation(self, device, passkey):
        if not pairing_open():
            raise Rejected("Koppeln ist zu")
        log("Koppeln bestaetigt:", device)
        trust(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="")
    def RequestAuthorization(self, device):
        if not pairing_open():
            raise Rejected("Koppeln ist zu")
        log("Koppeln bestaetigt:", device)
        trust(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Cancel(self):
        pass


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    # auf bluetoothd warten (Dienst startet beim Booten evtl. frueher)
    for _ in range(30):
        try:
            bus.get_object("org.bluez", "/org/bluez")
            break
        except dbus.DBusException:
            time.sleep(1)

    Profile(bus, PROFILE_PATH)
    Agent(bus, AGENT_PATH)

    manager = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.ProfileManager1")
    manager.RegisterProfile(PROFILE_PATH, SERVICE_UUID, {
        "Name": "LOWTONE ModelCore",
        "Role": "server",
        "Channel": dbus.UInt16(CHANNEL),
        "RequireAuthentication": dbus.Boolean(True),   # nur gekoppelte Handys
        "RequireAuthorization": dbus.Boolean(False),
        "AutoConnect": dbus.Boolean(False),
    })
    agents = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.AgentManager1")
    agents.RegisterAgent(AGENT_PATH, "NoInputNoOutput")

    def be_default():  # andere Programme (bluetoothctl, Desktop) koennen den Standard-Agenten uebernehmen
        try:
            agents.RequestDefaultAgent(AGENT_PATH)
        except dbus.DBusException:
            pass
        return True

    be_default()
    GLib.timeout_add_seconds(20, be_default)
    log("bereit (Kanal %d)" % CHANNEL)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
