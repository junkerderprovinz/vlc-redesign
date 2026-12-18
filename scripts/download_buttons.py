"""The download buttons the README shows, read by gen_download_buttons.py.

Each entry names a button the generator knows and where it leads. The rows,
their order, the colours and the words are the generator's, the same in every
repository.
"""

import json
from urllib.parse import quote

REPO = "vlc-redesign"
RELEASE = "https://github.com/junkerderprovinz/vlc-redesign/releases/latest/download/"

BUTTONS = {
    "windows": RELEASE + "vlc-redesign-windows-amd64-setup.exe",
    "windows-arm": RELEASE + "vlc-redesign-windows-arm64-setup.exe",
    "windows-portable": RELEASE + "vlc-redesign-windows-amd64.zip",
    "windows-portable-arm": RELEASE + "vlc-redesign-windows-arm64.zip",
    # Apple silicon and Intel are two disk images, and the release page offers both.
    "macos-split": "https://github.com/junkerderprovinz/vlc-redesign/releases/latest",
    "appimage": RELEASE + "vlc-redesign-linux-amd64.AppImage",
    "appimage-arm": RELEASE + "vlc-redesign-linux-arm64.AppImage",
    "flatpak": RELEASE + "vlc-redesign-linux-amd64.flatpak",
    "flatpak-arm": RELEASE + "vlc-redesign-linux-arm64.flatpak",
    # A release's "Source code (zip)" is the whole repository at that tag, and
    # GitHub gives the newest one no fixed address, so this leads to the release
    # that lists it.
    "source": "https://github.com/junkerderprovinz/vlc-redesign/releases/latest",
    # Not listed yet, so the button says it is coming.
    "f-droid": None,
    "obtainium": "https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/" + quote(json.dumps({
        "id": "io.github.junkerderprovinz.vlcredesign",
        "url": "https://github.com/junkerderprovinz/vlc-redesign",
        "author": "junkerderprovinz",
        "name": "VLC Redesign",
    }, separators=(",", ":")), safe=""),
    "apk": RELEASE + "vlc-redesign-android.apk",
}
