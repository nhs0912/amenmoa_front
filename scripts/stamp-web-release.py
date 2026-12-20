"""Version mutable Flutter entry files, content-hash fonts, and pre-compress static assets."""
import gzip
import hashlib
import json
import re
import shutil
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
font_versions: dict[str, str] = {}
font_manifest = web / "assets" / "FontManifest.json"
if font_manifest.exists():
    families = json.loads(font_manifest.read_text())
    for family in families:
        for font in family.get("fonts", []):
            asset = font.get("asset", "")
            font_path = web / "assets" / asset
            if asset and "?" not in asset and font_path.exists():
                digest = hashlib.sha256(font_path.read_bytes()).hexdigest()[:12]
                versioned = f"{asset}?v={digest}"
                font["asset"] = versioned
                font_versions[f"assets/{asset}"] = f"assets/{versioned}"
    font_manifest.write_text(json.dumps(families, separators=(",", ":")))

# CanvasKit JS and Wasm share an ABI. Give the entire set one cache key,
# including worker files loaded relative to the renderer's base URL.
renderer = web / "canvaskit"
digest = hashlib.sha256()
for path in sorted(renderer.rglob("*")):
    if path.is_file():
        digest.update(path.relative_to(renderer).as_posix().encode())
        digest.update(hashlib.sha256(path.read_bytes()).digest())
renderer_dir = f"canvaskit-{digest.hexdigest()[:16]}"
# Keep the original paths for clients still using the previous bootstrap.
shutil.copytree(renderer, web / renderer_dir)

index = web / "index.html"
index_html = (
    index.read_text()
    .replace("'canvaskit/", f"'{renderer_dir}/")
    .replace('data-release="local"', f'data-release="{release}"')
    .replace('data-version="local"', f'data-version="{version.group(1)}"')
    .replace("?release=local", f"?release={release}")
)
for raw_href, versioned_href in font_versions.items():
    index_html = index_html.replace(f'href="{raw_href}"', f'href="{versioned_href}"')
index.write_text(index_html)

bootstrap = web / "flutter_bootstrap.js"
source = bootstrap.read_text()
base = "new URL('canvaskit/', document.baseURI)"
if base not in source:
    raise SystemExit("CanvasKit base URL missing")
source = source.replace(base, f"new URL('{renderer_dir}/', document.baseURI)")
if '"mainJsPath":"main.dart.js"' not in source:
    raise SystemExit("Flutter entry point missing")
bootstrap.write_text(source.replace('"mainJsPath":"main.dart.js"', f'"mainJsPath":"main.dart.js?release={release}"'))
# Cached bootstraps still request this path. Keep it safe during upgrades.
(web / "flutter_service_worker.js").write_bytes((web / "amenmoa-worker.js").read_bytes())
(web / "amenmoa-release.json").write_text(
    json.dumps({"release": release, "forceUpdate": force_update})
)

# Pre-compress static assets at max level so Nginx gzip_static serves them with zero CPU overhead.
compressible = {".js", ".wasm", ".json", ".otf", ".ttf", ".svg", ".html", ".css"}
for path in web.rglob("*"):
    if not path.is_file() or path.suffix.lower() not in compressible:
        continue
    raw = path.read_bytes()
    if len(raw) < 256:
        continue
    compressed = gzip.compress(raw, compresslevel=9, mtime=0)
    if len(compressed) < len(raw):
        path.with_name(path.name + ".gz").write_bytes(compressed)
