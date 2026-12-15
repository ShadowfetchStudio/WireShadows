"""Run the documented backup commands verbatim except the fixture resource path.
The test shim for defaults avoids reading any real preferences on the host.
"""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

import pytest

from test_worldmonitor import ROOT, article
from agent_newsbot.stories import StoryStore
from agent_newsbot import application_recovery, recovery


@pytest.mark.parametrize("kind", ["APPLICATION", "RESEARCH"])
@pytest.mark.parametrize("snapshots", [False, True])
def test_mac_terminal_recipes(tmp_path, kind, snapshots):
    profile = tmp_path / "Library/Application Support/WireShadows"
    StoryStore(profile / "stories.sqlite").ingest([article()])
    if snapshots:
        (profile / "Exports").mkdir()
        (profile / "Exports/latest.json").write_text("{}")
    config = tmp_path / "synthetic.plist"
    config.write_bytes(plistlib.dumps(dict(appearance="system")))
    resources = Path(os.environ.get("WIRE_TEST_RESOURCES", ROOT / "tools/recovery"))
    recipe = (ROOT / f"docs/{kind}_RECOVERY.md").read_text()
    script = re.search(r"(?s)\x60{3}sh\n(.*?)\n\x60{3}", recipe).group(1)
    script = script.replace("/Applications/WireShadows.app/Contents/Resources", str(resources))
    shim = """
defaults() {
  test "$1" = export && test "$2" = ai.shadowfetch.wireshadows || return 1
  cp "$TEST_SETTINGS" "$3"
}
python3() { "$TEST_PYTHON" "$@"; }
"""
    env = dict(os.environ, HOME=str(tmp_path), CFFIXED_USER_HOME=str(tmp_path),
               TEST_SETTINGS=str(config), TEST_PYTHON=sys.executable)
    result = subprocess.run(["/bin/bash", "-c", shim + script], env=env, capture_output=True, text=True, timeout=35)
    assert result.returncode == 0, result.stderr
    archive = next(tmp_path.glob("WireShadows-*/archive"))
    assert str(archive) in result.stdout
    if kind == "APPLICATION":
        info = application_recovery.verify(archive)
        assert ("exports/snapshots/latest.json" in info["files"]) is snapshots
        assert (archive / "configuration/settings.plist").read_bytes() == config.read_bytes()
        assert info["research"]["files"]["stories.sqlite"]["counts"]["stories"] == 1
    else:
        info = recovery.verify(archive)
        assert info["files"]["stories.sqlite"]["counts"]["stories"] == 1
        assert set(info["files"]) == {"stories.sqlite"}
