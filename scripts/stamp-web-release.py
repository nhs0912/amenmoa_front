"""Version the mutable Flutter entry files with the deployed commit SHA."""
import json
import re
import sys
from pathlib import Path

release = sys.argv[1]
if not re.fullmatch(r"[a-f0-9]{40}", release):
    raise SystemExit("Expected a full Git commit SHA")
if len(sys.argv) > 3 or (len(sys.argv) == 3 and sys.argv[2].lower() not in {"true", "false"}):
    raise SystemExit("Expected an optional true/false force-update setting")
force_update = len(sys.argv) == 3 and sys.argv[2].lower() == "true"
manifest = Path("pubspec.yaml").read_text()
version = re.search(r"^version:\s*([^\s]+)", manifest, re.MULTILINE)
if version is None:
    raise SystemExit("Flutter app version missing from pubspec.yaml")
web = Path("build/web")
index = web / "index.html"
index.write_text(
    index.read_text()
    .replace('data-release="local"', f'data-release="{release}"')
    .replace('data-version="local"', f'data-version="{version.group(1)}"')
    .replace("?release=local", f"?release={release}")
)
bootstrap = web / "flutter_bootstrap.js"
source = bootstrap.read_text()
if '"mainJsPath":"main.dart.js"' not in source:
    raise SystemExit("Flutter entry point missing")
bootstrap.write_text(source.replace('"mainJsPath":"main.dart.js"', f'"mainJsPath":"main.dart.js?release={release}"'))
font_manifest = web / "assets" / "FontManifest.json"
if font_manifest.exists():
    families = json.loads(font_manifest.read_text())
    for family in families:
        for font in family.get("fonts", []):
            asset = font.get("asset", "")
            if asset and "?" not in asset and (web / "assets" / asset).exists():
                font["asset"] = f"{asset}?release={release}"
    font_manifest.write_text(json.dumps(families, separators=(",", ":")))
# Cached bootstraps still request this path. Keep it safe during upgrades.
(web / "flutter_service_worker.js").write_bytes((web / "amenmoa-worker.js").read_bytes())
(web / "amenmoa-release.json").write_text(
    json.dumps({"release": release, "forceUpdate": force_update})
)
