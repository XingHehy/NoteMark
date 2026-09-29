#!/usr/bin/env python3
"""Replace assets and notes on an existing GitHub Release using the Git credential helper."""

import hashlib
import json
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Optional


def github_token() -> str:
    result = subprocess.run(
        ["git", "credential", "fill"],
        input="protocol=https\nhost=github.com\n\n",
        text=True,
        capture_output=True,
        check=True,
    )
    fields = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
    token = fields.get("password")
    if not token:
        raise RuntimeError("No GitHub token was found in the Git credential helper")
    return token


def request(url: str, token: str, method: str = "GET", body: Optional[bytes] = None,
            content_type: Optional[str] = None) -> Optional[dict]:
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "NoteMark-release-script",
    }
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=120) as response:
            payload = response.read()
            return json.loads(payload) if payload else None
    except urllib.error.HTTPError as error:
        detail = error.read(2048).decode("utf-8", "replace")
        raise RuntimeError(f"GitHub API {method} failed: HTTP {error.code}: {detail}") from error


def main() -> None:
    if len(sys.argv) != 6:
        raise RuntimeError("Usage: replace-release.py OWNER/REPO TAG ZIP SHA256 NOTES")
    repo, tag, zip_name, checksum_name, notes_name = sys.argv[1:]
    archive = Path(zip_name)
    checksum = Path(checksum_name)
    notes = Path(notes_name)
    if archive.name != f"NoteMark-{tag}-macOS.zip" or checksum.name != archive.name + ".sha256":
        raise RuntimeError("Release asset names do not match the tag")
    expected = checksum.read_text().split()[0]
    actual = hashlib.sha256(archive.read_bytes()).hexdigest()
    if actual != expected:
        raise RuntimeError("Archive SHA-256 does not match its checksum file")

    token = github_token()
    base = f"https://api.github.com/repos/{repo}"
    release = request(f"{base}/releases/tags/{urllib.parse.quote(tag)}", token)
    if not release or release.get("tag_name") != tag or release.get("immutable"):
        raise RuntimeError("Expected a mutable release with the requested tag")
    release_id = release["id"]
    old_assets = {asset["name"]: asset for asset in release["assets"]}
    for path in (archive, checksum):
        if path.name not in old_assets:
            raise RuntimeError(f"Existing release is missing {path.name}; refusing partial replacement")

    staged = []
    for path in (archive, checksum):
        temporary_name = f"{path.name}.upload-{uuid.uuid4().hex[:12]}"
        upload_url = (
            f"https://uploads.github.com/repos/{repo}/releases/{release_id}/assets?"
            + urllib.parse.urlencode({"name": temporary_name})
        )
        uploaded = request(upload_url, token, "POST", path.read_bytes(), "application/octet-stream")
        if not uploaded or uploaded.get("size") != path.stat().st_size or uploaded.get("state") != "uploaded":
            raise RuntimeError(f"Upload verification failed for {path.name}")
        staged.append((path.name, uploaded["id"]))
        print(f"Uploaded replacement for {path.name}")

    for name, new_id in staged:
        old_id = old_assets[name]["id"]
        request(f"{base}/releases/assets/{old_id}", token, "DELETE")
        renamed = request(
            f"{base}/releases/assets/{new_id}", token, "PATCH",
            json.dumps({"name": name}).encode(), "application/json",
        )
        if not renamed or renamed.get("name") != name:
            raise RuntimeError(f"Could not finalize {name}; staged asset ID is {new_id}")
        print(f"Replaced {name}")

    updated = request(
        f"{base}/releases/{release_id}", token, "PATCH",
        json.dumps({"body": notes.read_text(), "name": f"NoteMark {tag}"}).encode(),
        "application/json",
    )
    if not updated or updated.get("tag_name") != tag:
        raise RuntimeError("Release notes update could not be verified")
    print(updated["html_url"])


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Release replacement failed: {error}", file=sys.stderr)
        sys.exit(1)
