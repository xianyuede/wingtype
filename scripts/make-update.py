"""Stage an appcast and its full ZIP locally. Never publish or create a key."""
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from urllib.parse import urljoin
sys.dont_write_bytecode = True
from sparkle import ROOT, RELEASE_ID, LAB_ID, command, prepare, require, settings


def stage(profile, source, destination):
    require(profile in ("release", "test"), "Use release or test")
    expected = settings(profile)
    require(source.is_file() and not source.is_symlink() and source.suffix == ".zip", "Expected regular ZIP")
    require(not destination.exists() and not destination.is_symlink(), "Choose a new staging directory")
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        work = Path(tmp)
        prepare(work)
        result = work / "result"
        result.mkdir()
        archive = result / source.name
        shutil.copyfile(source, archive)
        with zipfile.ZipFile(archive) as package:
            names = package.namelist()
            require(len(set(names)) == len(names) and all(name.startswith("WingType.app/")
                    and ".." not in name.split("/") for name in names), "Unexpected ZIP entries")
        command("/usr/bin/ditto", "-x", "-k", archive, work / "extracted")
        app = work / "extracted/WingType.app"
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
        require(re.fullmatch(r"[0-9]+(\.[0-9]+){1,2}", version) and re.fullmatch(r"[1-9][0-9]*", build)
                and source.name == f"WingType-{version}.zip", "Invalid archive name or version")
        require(info["SUFeedURL"] == expected["SUFeedURL"] and info["SUPublicEDKey"] == expected["SUPublicEDKey"],
                "Wrong update channel or public key")
        command("/bin/bash", ROOT/"scripts/check-resources.sh", app, profile)
        if profile == "release":
            require(info["CFBundleIdentifier"] == RELEASE_ID, "Invalid release identity")
            previous = Path(os.environ["QV_PREVIOUS_APP"])
            command("/bin/bash", ROOT/"scripts/verify-upgrade.sh", "--release", previous, app)
            prior = plistlib.loads((previous/"Contents/Info.plist").read_bytes())
            require(int(build) > int(prior["CFBundleVersion"]), "Build must increase")
            require(prior.get("SUPublicEDKey", info["SUPublicEDKey"]) == info["SUPublicEDKey"],
                    "Signing key rotation requires separate review")
            command("/usr/bin/xcrun", "stapler", "validate", app)
            command("/usr/sbin/spctl", "--assess", "--type", "execute", app)
            signing = ["--account", "studio.xianyue.wingtype.updates"]
        else:
            require(info["CFBundleIdentifier"].startswith(LAB_ID), "Invalid lab identity")
            signing = ["--ed-key-file", "-"]  # ephemeral test seed on stdin only
        signature = command(work/"bin/sign_update", *signing, "-p", archive)
        command("/usr/bin/swift", "-module-cache-path", ROOT/".build/ModuleCache",
                ROOT/"scripts/verify-update.swift", archive, info["SUPublicEDKey"], signature)
        feed = ET.Element("rss", version="2.0", attrib={"xmlns:sparkle":"http://www.andymatuschak.org/xml-namespaces/sparkle"})
        channel = ET.SubElement(feed, "channel")
        ET.SubElement(channel, "title").text = "WingType"
        item = ET.SubElement(channel, "item")
        ET.SubElement(item, "title").text = "WingType " + version
        for field, value in [("version",build), ("shortVersionString",version), ("minimumSystemVersion",info["LSMinimumSystemVersion"])]:
            ET.SubElement(item,"sparkle:"+field).text = value
        ET.SubElement(item,"enclosure",{"url":urljoin(info["SUFeedURL"],archive.name),
                    "type":"application/octet-stream", "length":str(archive.stat().st_size),
                    "sparkle:edSignature":signature})
        ET.ElementTree(feed).write(result/"appcast.xml", encoding="utf-8", xml_declaration=True)
        result.rename(destination)
        print("PASS signed final ZIP, verified embedded public key, staged", version, build)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("Usage: make-update.py release|test FINAL.zip NEW_OUTPUT")
    try:
        stage(sys.argv[1],Path(sys.argv[2]).absolute(),Path(sys.argv[3]).absolute())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        print("BLOCK update:", getattr(error, "output", None) or error, file=sys.stderr)
        sys.exit(3)
