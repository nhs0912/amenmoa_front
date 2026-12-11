"""Version the mutable Flutter entry files with the deployed commit SHA."""
import json
import re
import sys
from pathlib import Path

release = sys.argv[1]
if not re.fullmatch(r"[a-f0-9]{40}", release):
    raise SystemExit("Expected a full Git commit SHA")
web = Path("build/web")
index = web / "index.html"
index.write_text(index.read_text().replace('data-release="local"', f'data-release="{release}"').replace(
    "?release=local", f"?release={release}"
))
bootstrap = web / "flutter_bootstrap.js"
source = bootstrap.read_text()
if '"mainJsPath":"main.dart.js"' not in source:
    raise SystemExit("Flutter entry point missing")
bootstrap.write_text(source.replace('"mainJsPath":"main.dart.js"', f'"mainJsPath":"main.dart.js?release={release}"'))
# Cached bootstraps still request this path. Keep it safe during upgrades.
(web / "flutter_service_worker.js").write_bytes((web / "amenmoa-worker.js").read_bytes())
(web / "amenmoa-release.json").write_text(json.dumps({"release": release}))
