import binascii
import glob
import os

import vdf

NAME = "ES-DE"
EXE = '"/run/current-system/sw/bin/es-de"'
START_DIR = '"/run/current-system/sw/bin/"'


def app_id():
    crc = binascii.crc32((EXE + NAME).encode()) | 0x80000000
    return crc - 0x100000000


def names(shortcuts):
    return [s.get("AppName", s.get("appname")) for s in shortcuts.values()]


root = os.path.expanduser("~/.local/share/Steam/userdata")
for config in glob.glob(os.path.join(root, "[1-9]*", "config")):
    path = os.path.join(config, "shortcuts.vdf")
    data = {"shortcuts": {}}
    if os.path.exists(path):
        with open(path, "rb") as f:
            data = vdf.binary_load(f)
    shortcuts = data.setdefault("shortcuts", {})
    if NAME in names(shortcuts):
        continue
    key = str(max([int(k) for k in shortcuts] + [-1]) + 1)
    shortcuts[key] = {
        "appid": app_id(),
        "AppName": NAME,
        "Exe": EXE,
        "StartDir": START_DIR,
        "icon": "",
        "ShortcutPath": "",
        "LaunchOptions": "",
        "IsHidden": 0,
        "AllowDesktopConfig": 1,
        "AllowOverlay": 1,
        "OpenVR": 0,
        "Devkit": 0,
        "DevkitGameID": "",
        "DevkitOverrideAppID": 0,
        "LastPlayTime": 0,
        "FlatpakAppID": "",
        "tags": {},
    }
    tmp = path + ".tmp"
    with open(tmp, "wb") as f:
        vdf.binary_dump(data, f)
    os.replace(tmp, path)
