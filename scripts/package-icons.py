#!/usr/bin/env python3
"""Apply the launcher designs without changing the player release."""
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[1]
APP = "local.gfn.c9test"
VERSION = "1.4.10"
DIR = f"usr/palm/applications/{APP}"
PKG = f"usr/palm/packages/{APP}/packageinfo.json"
COLORS = {
    "eclipse": "#000000", "swirl": "#01140F", "sunset": "#270126",
    "orbit": "#000000", "fold": "#00012D", "racing": "#111317",
    "ribbon": "#00180D",
}


def contents(ipk, member):
    raw = subprocess.check_output(["ar", "-p", str(ipk), member])
    with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as archive:
        return {entry.name.removeprefix("./"): (archive.extractfile(entry).read(), entry.mode)
                for entry in archive if entry.isfile()}


def build(source_root, ipk, out):
    # Reuse the pinned upstream format, owner, modes and timestamps.
    spec = importlib.util.spec_from_file_location("mkipk", source_root / "scripts/mkipk.py")
    mk = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mk)
    original = contents(ipk, "data.tar.gz")
    control = contents(ipk, "control.tar.gz")["control"][0].decode()
    info = json.loads(original[f"{DIR}/appinfo.json"][0])
    package = json.loads(original[PKG][0])
    if ((info["id"], info["version"], info["title"], info["main"]) != (APP, VERSION, "GFN", "gfn-app") or
            (package["id"], package["app"], package["version"], package["loc_name"]) != (APP, APP, VERSION, "GFN") or
            f"Version: {VERSION}" not in control.splitlines()):
        raise ValueError(f"Expected the GFN {VERSION} player")
    keep = {key: pair for key, pair in original.items()
            if key not in {f"{DIR}/appinfo.json", f"{DIR}/icon.png", f"{DIR}/largeIcon.png"}}
    for executable in ("gfn-app", "opennow-core"):
        if keep[f"{DIR}/{executable}"][1] != 0o755:
            raise ValueError("Missing TV executable")
    for style, color in COLORS.items():
        dest = out if style == "eclipse" else out / style
        dest.mkdir(parents=True, exist_ok=True)
        files = keep.copy()
        metadata = dict(info, iconColor=color)
        for key, size in (("icon", 80), ("largeIcon", 130), ("extraLargeIcon", 256)):
            image = (ROOT / "tv/icons" / style / f"{size}.png").read_bytes()
            if image[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">IIBB", image[16:26]) != (size, size, 8, 2):
                raise ValueError(f"Expected {size}px RGB PNG")
            metadata[key] = f"c9-{style}-{size}.png"
            files[f"{DIR}/{metadata[key]}"] = (image, 0o644)
        files[f"{DIR}/appinfo.json"] = (json.dumps(metadata, indent=2).encode(), 0o644)
        installed_kb = sum(len(data) for data, _ in files.values()) // 1024 + 1
        updated = {"Installed-Size": str(installed_kb)}
        lines = []
        for line in control.splitlines(keepends=True):
            key = line.partition(":")[0]
            lines.append(f"{key}: {updated[key]}\n" if key in updated else line)
        header = "".join(lines)
        data = [(key, body, mode) for key, (body, mode) in files.items()]
        result = mk.ar([("debian-binary", b"2.0\n"),
                        ("control.tar.gz", mk.tar_gz([("control", header.encode(), 0o644)])),
                        ("data.tar.gz", mk.tar_gz(data))])
        path = dest / f"{APP}_{VERSION}_arm.ipk"
        path.write_bytes(result)
        if contents(path, "data.tar.gz") != files or len(keep) + 4 != len(files):
            raise ValueError("Package integrity failure")
        print(style, hashlib.sha256(result).hexdigest(), path)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("Usage: package-icons.py UPSTREAM_DIR PLAYER_IPK OUTPUT_DIRECTORY")
    build(*map(Path, sys.argv[1:]))
