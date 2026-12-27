"""Enough of BlueZ for the Bluetooth panel: one adapter and one unpaired device.

As in BlueZ, a pairing made while the adapter is not pairable is not bonded, and
is gone once the device disconnects. A device named by FAIL_PAIR refuses to pair.
"""
import os

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

ADAPTER = "/org/bluez/hci0"
DEVICE = ADAPTER + "/dev_00_11_22_33_44_55"
PROPS = "org.freedesktop.DBus.Properties"


class Thing(dbus.service.Object):
    def __init__(self, bus, path, iface, props):
        super().__init__(bus, path)
        self.iface, self.props = iface, props

    def put(self, **values):
        self.props.update(values)
        self.PropertiesChanged(self.iface, values, [])

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        return self.props[name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return self.props if iface == self.iface else {}

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, iface, name, value):
        self.put(**{str(name): value})

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, invalidated):
        pass


class Device(Thing):
    @dbus.service.method("org.bluez.Device1", async_callbacks=("ok", "err"))
    def Pair(self, ok, err):
        bonded = bool(adapter.props["Pairable"])

        def finish():
            if os.path.exists(os.environ["FAIL_PAIR"]):
                err(dbus.DBusException("refused", name="org.bluez.Error.AuthenticationFailed"))
            else:
                self.put(Paired=True, Bonded=bonded, Connected=True)
                ok()

        GLib.timeout_add(300, finish)

    @dbus.service.method("org.bluez.Device1")
    def Connect(self):
        self.put(Connected=True)

    @dbus.service.method("org.bluez.Device1")
    def Disconnect(self):
        self.put(Connected=False, Paired=self.props["Bonded"])


class Root(dbus.service.Object):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return {dbus.ObjectPath(p): {t.iface: t.props} for p, t in ((ADAPTER, adapter), (DEVICE, device))}


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
adapter = Thing(bus, ADAPTER, "org.bluez.Adapter1", {
    "Address": "AA:AA:AA:AA:AA:AA", "Name": "test", "Alias": "test", "Powered": True, "PowerState": "on",
    "Discoverable": False, "DiscoverableTimeout": dbus.UInt32(180), "Discovering": False,
    "Pairable": False, "PairableTimeout": dbus.UInt32(0)})
device = Device(bus, DEVICE, "org.bluez.Device1", {
    "Address": "00:11:22:33:44:55", "Name": "Headset", "Alias": "Headset", "Icon": "audio-headset",
    "Paired": False, "Bonded": False, "Connected": False, "Trusted": False, "Blocked": False,
    "WakeAllowed": False, "Adapter": dbus.ObjectPath(ADAPTER)})
root = Root(bus, "/")
name = dbus.service.BusName("org.bluez", bus)
GLib.MainLoop().run()
