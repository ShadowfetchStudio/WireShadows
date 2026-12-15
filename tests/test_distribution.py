"""Release checks that run in source checkouts and unbundled source archives."""
import os
from pathlib import Path
import re
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("arch", ["universal", "x86_64", "amd64", "i386", "arm64e", ""])
def test_only_arm64_builds_are_permitted(tmp_path, arch):
    result = subprocess.run([ROOT / "build.sh", "--arch", arch], cwd=ROOT, env=dict(os.environ,
                            WIRE_BUILD_ROOT=str(tmp_path / "unexpected")), capture_output=True, text=True)
    assert result.returncode == 2 and "arm64 only" in result.stderr
    assert not (tmp_path / "unexpected").exists()


def test_local_documentation_links_resolve():
    broken = []
    for directory in (ROOT, ROOT / "docs", ROOT / "skills/wireshadows", ROOT / "tools/twitter-text"):
        for path in directory.glob("*.md"):
            for link in re.findall(r"\]\(([^)\n]+)\)", path.read_text()):
                part = link.split("#", 1)[0]
                if not part or part.startswith(("https://", "http://", "mailto:")):
                    continue
                target = (directory / part).resolve()
                if not target.is_relative_to(ROOT) or not target.exists():
                    broken.append((str(path.relative_to(ROOT)), part))
    assert not broken


def test_active_guides_and_workflow_only_describe_mac_product():
    for path in [ROOT / "README.md", ROOT / ".github/workflows/ci.yml", *(ROOT / "docs").glob("*.md")]:
        contents = path.read_text()
        assert not re.search(r"(?m)^(?:sudo |python3? )?(?:agent-newsbot |.*linux/(?:agent_newsbot|install\.sh))", contents), path
        assert not re.search(r"runs-on:\s*(?:windows|ubuntu)", contents), path
    assert not (ROOT / "linux").exists()
    assert (ROOT / "LICENSE").read_text().startswith("MIT License")


def test_vendored_parser_and_app_version_are_consistent():
    subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=ROOT / "Resources/vendor", check=True)
    app_version = re.search(r'let appVersion = "([^"]+)"', (ROOT / "Sources/APIContract.swift").read_text())[1]
    assert re.fullmatch(r"\d+\.\d+\.\d+", app_version)
    assert f"<key>CFBundleShortVersionString</key><string>{app_version}</string>" in (ROOT / "build.sh").read_text()
    skill = (ROOT / "skills/wireshadows/SKILL.md").read_text()
    assert f"version: {app_version}\n" in skill
    assert "Application Support/WireShadows/bridge.token" in skill
    assert not any((ROOT / "Resources").rglob("*.sqlite"))


def test_help_only_uses_bundled_local_references():
    source = (ROOT / "Sources/GuideView.swift").read_text()
    # macOS uses Command-Shift-/ for its own Help menu search.
    assert '.keyboardShortcut("/", modifiers: .command)' in (ROOT / "Sources/App.swift").read_text()
    assert '("Help", "⌘/")' in source and "⌘/" in (ROOT / "README.md").read_text()
    expected = set(re.findall(r'\("[^"]+", "([A-Z_]+)"\)', source))
    assert {"PRIVACY", "APPLICATION_RECOVERY", "DATA_RIGHTS", "API_CONTRACT"} <= expected
    assert "NewsEngine.shared" not in source and "SettingsStore.shared" not in source
    release = (ROOT / "tools/package_release.py").read_text()
    for name in expected:
        folder = ROOT if name == "PRIVACY" else ROOT / "docs"
        assert (folder / (name + ".md")).is_file() and f'"{name}.md"' in release
