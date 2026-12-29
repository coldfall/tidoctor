"""Build the Finder layout directly, without controlling Finder."""
import subprocess
import sys

from dmgbuild import build_dmg

def set_open_folder(mount_point, options):
    # Ask macOS to open the volume root when the disk image is mounted.
    result = subprocess.run(
        ["/usr/sbin/bless", "--folder", mount_point, "--openfolder", mount_point],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=False,
    )
    if result.returncode:
        print("Warning: could not set the volume open folder:", result.stderr.decode(errors="replace"), file=sys.stderr)


app, background, volume, output = sys.argv[1:]
build_dmg(
    output,
    volume,
    settings={
        "format": "UDZO",
        "create_hook": set_open_folder,
        "files": [(app, "钛医院.app")],
        "symlinks": {"Applications": "/Applications"},
        "background": background,
        "window_rect": ((100, 100), (640, 400)),
        "icon_size": 96,
        "text_size": 13,
        "icon_locations": {"钛医院.app": (160, 190), "Applications": (480, 190)},
        "show_toolbar": False,
        "show_status_bar": False,
        "show_sidebar": False,
        "include_icon_view_settings": True,
    },
)
