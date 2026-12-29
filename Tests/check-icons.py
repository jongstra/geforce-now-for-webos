#!/usr/bin/env python3
"""Check all launcher packages against each other and optionally the original 1.4.7 player."""
import io
import json
import struct
import sys
import tarfile
from email.parser import BytesParser
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = "local.gfn.c9test"
VERSION = "1.4.7"
TITLE = "GFN C9 Test"
DIR = f"usr/palm/applications/{APP}"
PACKAGE = f"usr/palm/packages/{APP}/packageinfo.json"
PROGRAMS = ("gfn-app", "opennow-core")
LICENSES = ("GFNwebOS-GPL-3.0.txt", "Inter-OFL.txt", "OpenNOW-MIT.txt",
            "Opus-BSD.txt", "THIRD-PARTY-NOTICES.md")


def check(condition, message):
    if not condition:
        raise ValueError(message)


def unpack(path):
    """Read the three short-name ar members emitted by mkipk.py, entirely in memory."""
    with path.open("rb") as stream:
        def member(name):
            header = stream.read(60)
            check(header[:16].rstrip(b" /") == name and header[58:] == b"`\n", f"bad ar header for {name}")
            size = int(header[48:58])
            data = stream.read(size)
            check(len(data) == size, f"truncated {name}")
            stream.read(size % 2)
            return data

        def files(name):
            result = {}
            with tarfile.open(fileobj=io.BytesIO(member(name)), mode="r:gz") as archive:
                for entry in archive:
                    if entry.isdir():
                        continue
                    key = entry.name.removeprefix("./")
                    check(entry.isfile() and key not in result, f"unexpected or duplicate {key}")
                    result[key] = (archive.extractfile(entry).read(), entry.mode)
            return result

        check(stream.read(8) == b"!<arch>\n" and member(b"debian-binary") == b"2.0\n", "bad IPK")
        control = BytesParser().parsebytes(files(b"control.tar.gz")["control"][0])
        payload = files(b"data.tar.gz")
        check(not stream.read(1), "unexpected extra ar member")
        return control, payload


def verify(path, style=None):
    control, files = unpack(path)
    app = json.loads(files.pop(f"{DIR}/appinfo.json")[0])
    package = json.loads(files.pop(PACKAGE)[0])
    check((control["Package"], control["Version"], control["Architecture"]) == (APP, VERSION, "arm"), "control")
    check((app["id"], app["version"], app["title"], app["main"]) == (APP, VERSION, TITLE, "gfn-app"), "appinfo")
    check((package["id"], package["app"], package["version"], package["loc_name"]) ==
          (APP, APP, VERSION, TITLE), "packageinfo")
    programs = {}
    for name in PROGRAMS:
        data, mode = files.pop(f"{DIR}/{name}")
        check(data.startswith(b"\x7fELF") and mode == 0o755, f"invalid executable {name}")
        programs[name] = data
    if style is None:
        check((app["icon"], app["largeIcon"], app["extraLargeIcon"]) ==
              ("icon.png", "largeIcon.png", "largeIcon.png"), "expected the unmodified player IPK")
        for name in ("icon.png", "largeIcon.png"):
            files.pop(f"{DIR}/{name}")
    else:
        for field, size in (("icon", 80), ("largeIcon", 130), ("extraLargeIcon", 256)):
            name = f"c9-{style}-{size}.png"
            check(app[field] == name, f"wrong {field}")
            image, mode = files.pop(f"{DIR}/{name}")
            check(mode == 0o644 and image == (ROOT / "tv/icons" / style / f"{size}.png").read_bytes(),
                  f"source or mode mismatch for {name}")
            check(image[:16] == b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" and
                  struct.unpack(">IIBB", image[16:26]) == (size, size, 8, 2), f"invalid RGB PNG {name}")
    check(set(files) == {f"{DIR}/licenses/{name}" for name in LICENSES}, "missing license or extra files")
    check(all(data for data, _ in files.values()), "empty license")
    return programs, files


def main():
    if len(sys.argv) > 2:
        sys.exit(f"Usage: python3 Tests/check-icons.py [original-{VERSION}.ipk]")
    programs = licenses = None
    packages = [(None, Path(sys.argv[1]))] if len(sys.argv) == 2 else []
    for style in ("eclipse", "swirl", "sunset", "orbit", "fold", "racing", "ribbon"):
        folder = ROOT / "build" / ("" if style == "eclipse" else style)
        packages.append((style, folder / f"{APP}_{VERSION}_arm.ipk"))
    for style, path in packages:
        try:
            player, notices = verify(path, style)
            check(programs is None or player == programs, "player binaries differ")
            check(licenses is None or notices == licenses, "license files differ")
        except (ValueError, KeyError, tarfile.TarError, struct.error) as error:
            sys.exit(f"{path}: {error}")
        programs, licenses = player, notices
        print(f"{style or 'original player'} OK")


if __name__ == "__main__":
    main()
