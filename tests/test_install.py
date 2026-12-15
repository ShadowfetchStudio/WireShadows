"""Exercise the shipping installer with inert bundles inside pytest's temporary directory."""
import os
import plistlib
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

pytestmark = pytest.mark.skipif(sys.platform != "darwin", reason="Mac installer")


def test_installer_preserves_occupied_paths_and_rolls_back(tmp_path):
    tools = tmp_path / "scripts"
    tools.mkdir()
    installer = tools / "install.sh"
    shutil.copy(Path(__file__).parents[1] / "scripts/install.sh", installer)
    apps = tmp_path / "Test Applications"
    apps.mkdir()
    build = tmp_path / "build"
    target = apps / "WireShadows.app"
    product = build / target.name
    executable = product / "Contents/MacOS/WireShadows"
    executable.parent.mkdir(parents=True)
    executable.write_text("candidate")
    executable.chmod(0o755)
    (product / "Contents/Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier="ai.shadowfetch.wireshadows", CFBundleShortVersionString="1.0")))

    def stub(path, body):
        path.write_text("#!/bin/bash\n" + body + "\n")
        path.chmod(0o755)

    stub(tmp_path / "build.sh", "exit 0")
    stub(tools / "security", "exit 0")
    stub(tools / "pgrep", "exit 1")
    stub(tools / "codesign", '[[ "$FAIL_AT" != "${!#}" ]]')

    def install(ok=False, fail_at=""):
        env = dict(os.environ, INSTALL_DIR=str(apps), BUILD_ROOT=str(build),
                   PATH=f"{tools}:/usr/bin:/bin", FAIL_AT=str(fail_at))
        result = subprocess.run(["/bin/bash", installer], env=env, capture_output=True, text=True)
        assert (result.returncode == 0) == ok, result.stderr

    staging = apps / ".WireShadows.app.installing"
    staging.mkdir()
    (staging / "keep").write_text("untouched")
    install()
    assert (staging / "keep").read_text() == "untouched"
    staging.rename(tmp_path / "occupied")
    target.mkdir()
    install()
    target.rmdir()
    target.symlink_to(product)
    install()
    assert target.is_symlink()
    target.unlink()
    install(ok=True)
    installed = target / executable.relative_to(product)
    installed.write_text("previous")
    install(fail_at=target)
    assert installed.read_text() == "previous"
    install(ok=True)
    assert installed.read_text() == "candidate"
    assert list(apps.iterdir()) == [target]
