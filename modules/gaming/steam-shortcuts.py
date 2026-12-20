import binascii
import glob
import json
import os
import re
import shutil
import sys
import urllib.request

import vdf

ART = sys.argv[1]
NAME = "ES-DE"
EXE = '"/run/current-system/sw/bin/es-de"'
START_DIR = '"/run/current-system/sw/bin/"'
HEROIC_CACHE = os.path.expanduser("~/.config/heroic/store_cache")
HEROIC_LIBRARIES = [
    ("legendary_library.json", "library"),
    ("gog_library.json", "games"),
    ("nile_library.json", "library"),
]
LOCAL_ART = {"p": "cover", "": "wide", "_hero": "hero", "_logo": "logo"}


def app_id():
    crc = binascii.crc32((EXE + NAME).encode()) | 0x80000000
    return crc - 0x100000000


def field(shortcut, name):
    return shortcut.get(name, shortcut.get(name.lower(), ""))


def add_es_de(path):
    data = {"shortcuts": {}}
    if os.path.exists(path):
        with open(path, "rb") as f:
            data = vdf.binary_load(f)
    shortcuts = data.setdefault("shortcuts", {})
    if NAME not in [field(s, "AppName") for s in shortcuts.values()]:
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
    return shortcuts.values()


def heroic_games():
    games = {}
    for name, key in HEROIC_LIBRARIES:
        try:
            with open(os.path.join(HEROIC_CACHE, name)) as f:
                entries = json.load(f).get(key, [])
        except (OSError, ValueError):
            continue
        for game in entries:
            games[game.get("app_name")] = game
    return games


def copy_local(grid, appid, launcher):
    for suffix, picture in LOCAL_ART.items():
        source = os.path.join(ART, launcher, picture + ".png")
        shutil.copyfile(source, os.path.join(grid, f"{appid}{suffix}.png"))


def download(grid, appid, suffixes, url):
    if not url or glob.glob(os.path.join(grid, f"{appid}{suffixes[0]}.*")):
        return
    try:
        with urllib.request.urlopen(url, timeout=10) as response:
            picture = response.read()
    except OSError:
        return
    extension = "png" if picture.startswith(b"\x89PNG") else "jpg"
    for suffix in suffixes:
        tmp = os.path.join(grid, f".{appid}{suffix}.tmp")
        with open(tmp, "wb") as f:
            f.write(picture)
        os.replace(tmp, os.path.join(grid, f"{appid}{suffix}.{extension}"))


games = heroic_games()
root = os.path.expanduser("~/.local/share/Steam/userdata")
for config in glob.glob(os.path.join(root, "[1-9]*", "config")):
    grid = os.path.join(config, "grid")
    os.makedirs(grid, exist_ok=True)
    for shortcut in add_es_de(os.path.join(config, "shortcuts.vdf")):
        appid = shortcut.get("appid", 0) & 0xFFFFFFFF
        exe = field(shortcut, "Exe")
        options = field(shortcut, "LaunchOptions")
        game = re.search(r"appName=([^&\"]+)", options)
        if exe.endswith('/es-de"'):
            copy_local(grid, appid, "es-de")
        elif exe.endswith('/heroic"') and game:
            art = games.get(game.group(1), {})
            download(grid, appid, ["p"], art.get("art_square"))
            download(grid, appid, ["", "_hero"], art.get("art_cover"))
        elif exe.endswith('/heroic"'):
            copy_local(grid, appid, "heroic")
