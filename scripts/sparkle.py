"""Offline Sparkle dependency, bundle checks and signing for WingType."""
import base64
import hashlib
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
RELEASE_ID = "studio.xianyue.wingtype"
LAB_ID = RELEASE_ID + ".updatelab."
FEED = "https://wingtype.com/updates/appcast.xml"
ARCHIVE = Path(os.environ.get("WT_SPARKLE_ARCHIVE", ROOT / ".build/Sparkle-2.11.2.tar.xz")).resolve()
DIGEST = "5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528"
FRAMEWORK = "Sparkle.framework"
LICENSE = "Sparkle-LICENSE.txt"
OPTIONS = dict(SUEnableAutomaticChecks=False, SUAutomaticallyUpdate=False, SUSendProfileInfo=False,
               SUEnableSystemProfiling=False, SUVerifyUpdateBeforeExtraction=True)
# Leaf code first, then the enclosing framework. No --deep signing.
COMPONENTS = ["XPCServices/Downloader.xpc", "XPCServices/Installer.xpc", "Updater.app", "Autoupdate", "."]
BINARIES = {"Sparkle", "Autoupdate", "Updater.app/Contents/MacOS/Updater",
            "XPCServices/Installer.xpc/Contents/MacOS/Installer",
            "XPCServices/Downloader.xpc/Contents/MacOS/Downloader"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def command(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True).strip()


def settings(profile):
    if profile == "release":
        key = (ROOT / "scripts/update-public-key.txt").read_text().strip()
        url = FEED
    else:
        require(profile == "test", "Unsupported update profile")
        key = os.environ.get("WT_TEST_PUBLIC_KEY", "")
        url = os.environ.get("WT_TEST_FEED", "")
        require(re.fullmatch(r"http://127\.0\.0\.1:[1-9][0-9]{0,4}/feed.xml", url)
                and int(url.split(":")[-1].split("/")[0]) < 65536, "Expected a loopback test feed")
    decoded = base64.b64decode(key, validate=True)
    require(len(decoded) == 32 and base64.b64encode(decoded).decode() == key and any(decoded),
            "Invalid Sparkle public key")
    return dict(OPTIONS, SUFeedURL=url, SUPublicEDKey=key)


def prepare(folder):
    require(hashlib.sha256(ARCHIVE.read_bytes()).hexdigest() == DIGEST, "Wrong Sparkle archive")
    # Only extract the framework, its notices and the signing tool, never the sample app.
    command("/usr/bin/tar", "-xf", ARCHIVE, "-C", folder,
            "./Sparkle.framework", "./LICENSE", "./bin/sign_update")
    command("/usr/bin/codesign", "--verify", "--deep", "--strict", folder / FRAMEWORK)


def embed(app, vendor, profile, identity):
    contents = app / "Contents"
    plist = contents / "Info.plist"
    info = plistlib.loads(plist.read_bytes())
    require((profile == "release" and info["CFBundleIdentifier"] == RELEASE_ID and identity != "-")
            or (profile == "test" and info["CFBundleIdentifier"].startswith(LAB_ID) and identity == "-"),
            "Update identity/profile mismatch")
    info.update(settings(profile))
    if profile == "test":
        info["NSAppTransportSecurity"] = {"NSAllowsLocalNetworking": True}
    plist.write_bytes(plistlib.dumps(info))
    framework = contents / "Frameworks" / FRAMEWORK
    command("/usr/bin/ditto", vendor / "LICENSE", contents / "Resources" / LICENSE)
    # Reuse requires the independently recorded fingerprint of a known good,
    # notarized release. Never derive the expected hash from an untrusted input.
    pin = os.environ.get("WT_SIGNED_SPARKLE_SHA256", "")
    if profile == "release" and pin:
        previous = os.environ.get("QV_PREVIOUS_APP", "")
        require(previous and re.fullmatch("[a-f0-9]{64}", pin), "Expected previous release and signed Sparkle SHA-256")
        require(re.fullmatch("[0-9A-Fa-f]{40}", identity), "Expected certificate fingerprint")
        source = Path(previous) / "Contents/Frameworks" / FRAMEWORK
        require(source.is_dir() and not source.is_symlink(), "Missing prior framework")
        command("/usr/bin/ditto", source, framework)
        require(framework_digest(framework) == pin, "Prior signed Sparkle changed")
        for item in COMPONENTS:
            command("/usr/bin/codesign", "--verify", "--strict", '-R=certificate leaf = H"' + identity + '"',
                    framework / "Versions/B" / item)
        command("/usr/bin/codesign", "--verify", "--strict", "--deep", framework)
        audit(app, profile, vendor)
        print("PASS reused verified signed Sparkle; no component signing required")
        return
    command("/usr/bin/ditto", vendor / FRAMEWORK, framework)
    for item in COMPONENTS:
        path = framework / "Versions/B" / item
        flags = ["--timestamp"] if profile == "release" else ["--timestamp=none"]
        command("/usr/bin/codesign", "--force", "--sign", identity, "--options", "runtime",
                "--preserve-metadata=identifier", *flags, path)
    command("/usr/bin/codesign", "--verify", "--strict", "--deep", framework)


def inventory(root):
    root = root.resolve(strict=True)
    result = {}
    for item in root.rglob("*"):
        name = item.relative_to(root).as_posix()
        if item.is_symlink():
            target = os.readlink(item)
            require(not os.path.isabs(target) and item.resolve(strict=True).is_relative_to(root),
                    "External or broken framework link " + name)
            result[name] = ("link", target)
        elif item.is_dir():
            result[name] = ("dir",)
        else:
            require(item.is_file(), "Non-regular entry " + name)
            result[name] = ("file", bool(item.stat().st_mode & 0o111))
    return result


def framework_digest(framework):
    # Include all nested signatures, paths, executable bits and symlink targets.
    digest = hashlib.sha256(bytes.fromhex(DIGEST))
    for name, kind in sorted(inventory(framework).items()):
        digest.update(os.fsencode(name) + b"\0" + repr(kind).encode() + b"\0")
        if kind[0] == "file":
            digest.update(hashlib.sha256((framework / name).read_bytes()).digest())
    return digest.hexdigest()


def audit(app, profile, vendor):
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    expected = settings(profile)
    require({k:v for k,v in info.items() if k.startswith("SU")} == expected, "Update settings mismatch")
    if profile == "release":
        require(info["CFBundleIdentifier"] == RELEASE_ID and "NSAppTransportSecurity" not in info,
                "Unexpected release identity or transport override")
    else:
        require(info["CFBundleIdentifier"].startswith(LAB_ID), "Not the update lab")
    framework = contents / "Frameworks" / FRAMEWORK
    original = vendor / FRAMEWORK
    require(not framework.is_symlink() and framework.is_dir(), "Missing embedded Sparkle")
    require((contents / "Resources" / LICENSE).read_bytes() == (vendor / "LICENSE").read_bytes(),
            "Sparkle notices changed")
    tree = inventory(framework)
    require(tree == inventory(original), "Changed framework paths, types, links or executable permissions")
    for path, kind in tree.items():
        if kind[0] != "file" or path.endswith("/_CodeSignature/CodeResources"):
            continue
        if path in {"Versions/B/" + f for f in BINARIES}:
            continue
        require((framework / path).read_bytes() == (original / path).read_bytes(), "Changed file " + path)
    for item in COMPONENTS:
        path = Path("Versions/B") / item
        signed = command("/usr/bin/codesign", "-dvv", framework / path)
        upstream = command("/usr/bin/codesign", "-dvv", original / path)
        identifier = re.search(r"^Identifier=.+$", upstream, re.M).group()
        require(identifier in signed.splitlines() and re.search(r"^CodeDirectory .*flags=.*runtime", signed, re.M),
                "Wrong helper identity or runtime " + item)
        if profile == "release":
            team = os.environ.get("QV_TEAM_ID","")
            require(re.fullmatch("[A-Z0-9]{10}", team) and "TeamIdentifier="+team in signed.splitlines()
                    and "Authority=Developer ID Application:" in signed and "Timestamp=" in signed,
                    "Missing team or secure timestamp " + item)
        command("/usr/bin/codesign", "--verify", "--strict", framework / path)
    binary = contents / "MacOS/WingType"
    deps = [line.strip().split()[0] for line in command("/usr/bin/otool","-L",binary).splitlines()[1:]]
    require([dep for dep in deps if not dep.startswith(("/usr/lib/","/System/Library/"))]
            == ["@rpath/Sparkle.framework/Versions/B/Sparkle"], "Unexpected linked framework")
    require("path @executable_path/../Frameworks " in command("/usr/bin/otool","-l",binary), "Missing rpath")
    print("PASS Sparkle layout, links, resources, settings, notices and nested signatures")


if __name__ == "__main__":
    try:
        action, profile, *args = sys.argv[1:]
        if action == "prepare":
            settings(profile)
            folder = Path(tempfile.mkdtemp(dir=ROOT / ".build", prefix="sparkle-"))
            prepare(folder)
            print(folder)
        elif action == "embed":
            embed(Path(args[0]),Path(args[1]),profile,args[2])
        elif action == "audit":
            with tempfile.TemporaryDirectory(dir=ROOT / ".build") as tmp:
                prepare(Path(tmp))
                audit(Path(args[0]).resolve(),profile,Path(tmp))
        else:
            raise ValueError("Unknown Sparkle operation")
    except (OSError, ValueError, subprocess.CalledProcessError, KeyError) as error:
        print("BLOCK Sparkle:", getattr(error, "output", None) or error, file=sys.stderr)
        sys.exit(3)
