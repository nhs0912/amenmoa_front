"""Number each platform workflow run and retry in the disposable CI checkout."""
import os
from pathlib import Path
import re

run = int(os.environ["GITHUB_RUN_NUMBER"])
attempt = int(os.environ["GITHUB_RUN_ATTEMPT"])
number = run * 100 + attempt
if not 1 <= attempt < 100 or not 0 < number <= 2100000000:
    raise SystemExit("Build number out of range")
manifest = Path("pubspec.yaml")
text = manifest.read_text()
match = re.search(r"^version: ([^+\s]+)\+\d+$", text, re.M)
if not match:
    raise SystemExit("Expected a Flutter version and build number")
version = f"{match[1]}+{number}"
manifest.write_text(text[:match.start()] + "version: " + version + text[match.end():])
with open(os.environ["GITHUB_ENV"], "a") as env:
    print(f"AMENMOA_VERSION={version}", file=env)
