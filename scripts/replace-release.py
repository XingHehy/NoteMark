#!/usr/bin/env python3
"""Prepare a Draft Release with the signed package for an existing NoteMark tag from GitHub Actions."""

import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Optional, Union


REPO_PATTERN = re.compile(r"^[A-Za-z0-9][A-Za-z0-9-]*[A-Za-z0-9]/[A-Za-z0-9_.-]+$")


def request(url: str, token: str, method: str = "GET", body: Optional[bytes] = None,
            content_type: Optional[str] = None) -> Optional[Union[dict, list]]:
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


def find_release(repo: str, tag: str, token: str) -> Optional[dict]:
    # The release-by-tag endpoint omits drafts.
    url = f"https://api.github.com/repos/{repo}/releases?per_page=100"
    page = 1
    while True:
        releases = request(url if page == 1 else f"{url}&page={page}", token)
        if not isinstance(releases, list):
            raise RuntimeError("Expected a GitHub release list")
        for release in releases:
            if release["tag_name"] == tag:
                return release
        if len(releases) < 100:
            return None
        page += 1


def upload_asset(repo: str, release_id: int, path: Path, name: str, token: str) -> dict:
    upload_url = (
        f"https://uploads.github.com/repos/{repo}/releases/{release_id}/assets?"
        + urllib.parse.urlencode({"name": name})
    )
    uploaded = request(upload_url, token, "POST", path.read_bytes(), "application/octet-stream")
    if not uploaded or uploaded.get("size") != path.stat().st_size or uploaded.get("state") != "uploaded":
        raise RuntimeError(f"Upload verification failed for {path.name}")
    return uploaded


def read_release_notes(tag: str) -> str:
    path = Path("docs/release-notes") / f"{tag}.md"
    if not path.is_file():
        raise RuntimeError(f"Missing release notes: {path}")
    body = path.read_text(encoding="utf-8").strip()
    if not body:
        raise RuntimeError(f"Empty release notes: {path}")
    return body


def publish(tag: str, body: str) -> None:
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    if not REPO_PATTERN.fullmatch(repo):
        raise RuntimeError(f"Invalid release repository: {repo}")
    token = os.environ["GITHUB_TOKEN"]
    archive = Path(".build/releases") / tag / f"NoteMark-{tag}-macOS.zip"
    checksum = archive.with_suffix(".zip.sha256")
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    if checksum.read_text().split() != [digest, archive.name]:
        raise RuntimeError("Archive SHA-256 or filename mismatch")

    base = f"https://api.github.com/repos/{repo}"
    release = find_release(repo, tag, token)
    if release is not None and release.get("draft") is not True:
        raise RuntimeError(f"{tag} is already published. Use a new tag.")
    if release is None:
        print(f"Creating Draft Release for {tag}")
        release = request(
            f"{base}/releases", token, "POST",
            json.dumps({"tag_name": tag, "draft": True}).encode(),
            "application/json",
        )
    else:
        print(f"Updating Draft Release for {tag}")
    if (not release or release.get("tag_name") != tag or release.get("immutable")
            or release.get("draft") is not True):
        raise RuntimeError("Expected a mutable Draft Release with the requested tag")
    release_id = release["id"]
    old_assets = {asset["name"]: asset for asset in release["assets"]}

    staged = []
    for path in (archive, checksum):
        temporary_name = f"{path.name}.upload-{uuid.uuid4().hex[:12]}"
        uploaded = upload_asset(repo, release_id, path, temporary_name, token)
        staged.append((path.name, uploaded["id"]))
        print(f"Uploaded replacement for {path.name}")

    for name, new_id in staged:
        if name in old_assets:
            old_id = old_assets[name]["id"]
            request(f"{base}/releases/assets/{old_id}", token, "DELETE")
        renamed = request(
            f"{base}/releases/assets/{new_id}", token, "PATCH",
            json.dumps({"name": name}).encode(), "application/json",
        )
        if not renamed or renamed.get("name") != name:
            raise RuntimeError(f"Could not finalize {name}; staged asset ID is {new_id}")
        print(f"Replaced {name}")

    # Keep uploads private until both assets have their final names.
    draft = os.environ.get("NOTEMARK_PUBLISH_RELEASE") != "true"
    updated = request(
        f"{base}/releases/{release_id}", token, "PATCH",
        json.dumps({
            "tag_name": tag,
            "body": body,
            "name": f"NoteMark {tag}",
            "draft": draft,
            "prerelease": False,
        }).encode(),
        "application/json",
    )
    if not updated or updated.get("tag_name") != tag or updated.get("draft") is not draft:
        raise RuntimeError(
            f"Could not verify final release state "
            f"(tag_name={updated.get('tag_name') if updated else None!r}, "
            f"draft={updated.get('draft') if updated else None!r})"
        )
    status = "Draft Release ready for manual review" if draft else "Published Release"
    print(f"{status}: {updated['html_url']}")


def main() -> None:
    if len(sys.argv) != 3 or sys.argv[1] not in ("--notes", "--publish"):
        raise RuntimeError("Usage: replace-release.py --notes|--publish vX.Y.Z")
    tag = sys.argv[2]
    if not re.fullmatch(r"v[0-9]+[.][0-9]+[.][0-9]+", tag):
        raise RuntimeError("Invalid release tag")
    body = read_release_notes(tag)
    if sys.argv[1] == "--notes":
        print(body)
    else:
        publish(tag, body)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Release operation failed: {error}", file=sys.stderr)
        sys.exit(1)
