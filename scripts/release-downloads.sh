#!/bin/zsh
set -euo pipefail

python3 - <<'PY'
import json
import urllib.request

url = "https://api.github.com/repos/XingHehy/NoteMark/releases?per_page=100"
request = urllib.request.Request(
    url,
    headers={"Accept": "application/vnd.github+json", "User-Agent": "NoteMark-downloads"},
)
with urllib.request.urlopen(request, timeout=20) as response:
    releases = json.load(response)

total = 0
for release in releases:
    if release.get("draft"):
        continue
    assets = [asset for asset in release.get("assets", [])
              if asset.get("name", "").startswith("NoteMark-")
              and asset.get("name", "").endswith("-macOS.zip")]
    downloads = sum(asset.get("download_count", 0) for asset in assets)
    total += downloads
    print(f"{release['tag_name']}: {downloads} ZIP downloads")
print(f"Total: {total} ZIP downloads")
print("Download counts are not unique users or active users.")
PY
