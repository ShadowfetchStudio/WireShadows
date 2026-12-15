#!/usr/bin/env python3
"""Package one clean, signed WireShadows build locally. Never publishes."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "build" / "WireShadows.app"
RESOURCES = {
    "AppIcon.icns", "SKILL.md", "BuildInfo.json", "LICENSE.txt", "twitter-text.js",
    "twitter-text-LICENSE.txt", "punycode-LICENSE.txt", "twemoji-parser-LICENSE.txt",
    "recovery.py", "application_recovery.py", "maintenance.py", "retention.py", "migrate.py",
    "RESEARCH_RECOVERY.md", "APPLICATION_RECOVERY.md", "HISTORY_RETENTION.md",
    "SAVED_SEARCH_ALERTS.md", "OPERATIONS.md",
}


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_bundle(app, commit):
    root = app / "Contents"
    expected = {"Contents/" + name for name in (
        "MacOS/WireShadows", "Info.plist", "_CodeSignature/CodeResources")}
    expected.update("Contents/Resources/" + name for name in RESOURCES)
    found = set()
    for path in app.rglob("*"):
        if path.is_symlink() or not (path.is_dir() or path.is_file()):
            raise ValueError("linked or unexpected file in bundle")
        relative = path.relative_to(app).as_posix()
        if path.is_dir():
            if not any(item.startswith(relative + "/") for item in expected):
                raise ValueError("unexpected directory in bundle")
        else:
            found.add(relative)
    if expected != found:
        raise ValueError("bundle contents differ from the release allowlist")
    plist = plistlib.loads((root / "Info.plist").read_bytes())
    version = plist["CFBundleShortVersionString"]
    if (not re.fullmatch(r"\d+\.\d+\.\d+", version)
            or plist["CFBundleIdentifier"] != "ai.shadowfetch.wireshadows"
            or plist["CFBundleExecutable"] != "WireShadows"
            or plist["LSMinimumSystemVersion"] != "14.0"):
        raise ValueError("invalid bundle identity or deployment target")
    metadata = json.loads((root / "Resources/BuildInfo.json").read_text())
    if metadata["source_commit"] != commit or metadata["source_dirty"] is not False:
        raise ValueError("rebuild this clean commit before packaging")
    if metadata["architecture"] != "arm64" or run("lipo", "-archs", root / "MacOS/WireShadows") != "arm64":
        raise ValueError("expected a single arm64 executable")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    signature = subprocess.run(["codesign", "-dv", "--verbose=4", app],
                               text=True, capture_output=True, check=True).stderr
    signing = "ad-hoc" if "Signature=adhoc" in signature else "identity"
    if signing != metadata["signing"]:
        raise ValueError("signing metadata mismatch")
    return dict(version=version, source_commit=commit,
                mac=dict(architecture="arm64", minimum_macos="14.0", signing=signing, notarized=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="New directory outside build/")
    out = parser.parse_args().output.absolute()
    if out.exists() or out.is_symlink() or (ROOT / "build").resolve() in out.resolve().parents:
        parser.error("choose a new directory outside build/")
    if run("git", "status", "--porcelain"):
        parser.error("commit working-tree changes and rebuild before packaging")
    commit = run("git", "rev-parse", "HEAD")
    try:
        info = verify_bundle(APP, commit)
    except ValueError as error:
        parser.error(str(error))
    manifest = json.dumps(info, indent=2) + "\n"
    out.mkdir(parents=True)
    marker = out / "INCOMPLETE"
    marker.write_text("Do not distribute until verified.\n")
    with tempfile.TemporaryDirectory(prefix=".stage-", dir=out) as temporary:
        temp = Path(temporary)
        folder = temp / f"WireShadows-{info['version']}-macos-arm64-{info['mac']['signing']}"
        folder.mkdir()
        subprocess.run(["ditto", "--norsrc", APP, folder / APP.name], check=True)
        shutil.copyfile(ROOT / "docs/MAC_INSTALL.md", folder / "READ-ME-FIRST.md")
        shutil.copyfile(ROOT / "LICENSE", folder / "LICENSE")
        (folder / "RELEASE-INFO.json").write_text(manifest)
        archive = out / (folder.name + ".zip")
        subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", folder, archive], check=True)
        with zipfile.ZipFile(archive) as bundle:
            if bundle.testzip() is not None:
                raise ValueError("ZIP integrity check failed")
            actual = {i.filename for i in bundle.infolist() if not i.is_dir()}
            expected = {p.relative_to(temp).as_posix() for p in folder.rglob("*") if p.is_file()}
            if actual != expected:
                raise ValueError("unexpected ZIP contents")
        check = temp / "unpacked"
        subprocess.run(["ditto", "-x", "-k", archive, check], check=True)
        if verify_bundle(check / folder.name / APP.name, commit) != info:
            raise ValueError("extracted app differs from verified build")
    shutil.copyfile(ROOT / "Resources/AppIcon-1024.png", out / "WireShadows-icon.png")
    (out / "RELEASE-INFO.json").write_text(manifest)
    assets = sorted(p for p in out.iterdir() if p.is_file() and p != marker)
    (out / "SHA256SUMS").write_text("".join(f"{digest(p)}  {p.name}\n" for p in assets))
    marker.unlink()
    print(json.dumps(dict(directory=str(out), source_commit=commit,
                          assets=[p.name for p in assets] + ["SHA256SUMS"]), indent=2))


if __name__ == "__main__":
    main()
