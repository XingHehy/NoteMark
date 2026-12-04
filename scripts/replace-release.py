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


def verify_assets(tag: str, zip_name: str, checksum_name: str, notes_name: str) -> tuple[Path, Path, Path]:
    archive = Path(zip_name)
    checksum = Path(checksum_name)
    notes = Path(notes_name)
    if archive.name != f"NoteMark-{tag}-macOS.zip" or checksum.name != archive.name + ".sha256":
        raise RuntimeError("Release asset names do not match the tag")
    expected = checksum.read_text().split()[0]
    actual = hashlib.sha256(archive.read_bytes()).hexdigest()
    if actual != expected:
        raise RuntimeError("Archive SHA-256 does not match its checksum file")
    return archive, checksum, notes


def release_exists(repo: str, tag: str, token: str) -> Optional[dict]:
    url = f"https://api.github.com/repos/{repo}/releases/tags/{urllib.parse.quote(tag)}"
    try:
        return request(url, token)
    except RuntimeError as error:
        if "HTTP 404:" in str(error):
            return None
        raise


def upload_asset(repo: str, release_id: int, path: Path, name: str, token: str) -> dict:
    upload_url = (
        f"https://uploads.github.com/repos/{repo}/releases/{release_id}/assets?"
        + urllib.parse.urlencode({"name": name})
    )
    uploaded = request(upload_url, token, "POST", path.read_bytes(), "application/octet-stream")
    if not uploaded or uploaded.get("size") != path.stat().st_size or uploaded.get("state") != "uploaded":
        raise RuntimeError(f"Upload verification failed for {path.name}")
    return uploaded


def extract_release_notes(notes_path: Path, tag: str) -> str:
    version = tag.lstrip("vV")
    prefixes = (f"## v{version}", f"## V{version}", f"## {version}")
    separators = (" ", "·", "(", "（", "—", "-")
    lines = notes_path.read_text().splitlines()
    collecting = False
    section: list[str] = []
    for line in lines:
        if collecting:
            if line.startswith("## "):
                break
            section.append(line)
            continue
        for prefix in prefixes:
            if line.startswith(prefix):
                rest = line[len(prefix):]
                if not rest or rest[0] in separators:
                    collecting = True
                    break
    body = "\n".join(section).strip()
    if not body:
        raise RuntimeError(f"No changelog section found for {tag} in {notes_path}")
    return body


def create_release(repo: str, tag: str, zip_name: str, checksum_name: str, notes_name: str) -> None:
    archive, checksum, notes = verify_assets(tag, zip_name, checksum_name, notes_name)
    body = extract_release_notes(notes, tag)
    token = github_token()
    if release_exists(repo, tag, token) is not None:
        raise RuntimeError(f"Release {tag} already exists; refusing to overwrite it")
    base = f"https://api.github.com/repos/{repo}"
    created = request(
        f"{base}/releases",
        token,
        "POST",
        json.dumps({
            "tag_name": tag,
            "target_commitish": "main",
            "name": f"NoteMark {tag}",
            "body": body,
            "draft": False,
            "prerelease": False,
        }).encode(),
        "application/json",
    )
    if not created or created.get("tag_name") != tag:
        raise RuntimeError(f"Could not verify created release {tag}")
    release_id = created["id"]
    for path in (archive, checksum):
        upload_asset(repo, release_id, path, path.name, token)
        print(f"Uploaded {path.name}")
    print(created["html_url"])


def update_release_notes(repo: str, tag: str, notes_name: str) -> None:
    body = extract_release_notes(Path(notes_name), tag)
    token = github_token()
    base = f"https://api.github.com/repos/{repo}"
    release = request(f"{base}/releases/tags/{urllib.parse.quote(tag)}", token)
    if not release or release.get("tag_name") != tag or release.get("immutable"):
        raise RuntimeError("Expected a mutable release with the requested tag")
    updated = request(
        f"{base}/releases/{release['id']}",
        token,
        "PATCH",
        json.dumps({"body": body, "name": f"NoteMark {tag}"}).encode(),
        "application/json",
    )
    if not updated or updated.get("tag_name") != tag:
        raise RuntimeError("Release notes update could not be verified")
    print(updated["html_url"])


def replace_release(repo: str, tag: str, zip_name: str, checksum_name: str, notes_name: str) -> None:
    archive, checksum, notes = verify_assets(tag, zip_name, checksum_name, notes_name)
    body = extract_release_notes(notes, tag)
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
        uploaded = upload_asset(repo, release_id, path, temporary_name, token)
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
        json.dumps({"body": body, "name": f"NoteMark {tag}"}).encode(),
        "application/json",
    )
    if not updated or updated.get("tag_name") != tag:
        raise RuntimeError("Release notes update could not be verified")
    print(updated["html_url"])


def main() -> None:
    args = sys.argv[1:]
    if len(args) == 3 and args[0] == "--check-missing":
        repo, tag = args[1], args[2]
        token = github_token()
        if release_exists(repo, tag, token) is not None:
            raise RuntimeError(f"Release {tag} already exists; refusing to overwrite it")
        return
    if len(args) == 4 and args[0] == "--update-notes":
        update_release_notes(*args[1:])
        return
    if len(args) == 6 and args[0] in ("--create", "--replace"):
        fn = create_release if args[0] == "--create" else replace_release
        fn(*args[1:])
        return
    if len(args) == 5 and not args[0].startswith("--"):
        replace_release(*args)
        return
    raise RuntimeError(
        "Usage: replace-release.py [--create|--replace] OWNER/REPO TAG ZIP SHA256 NOTES | --update-notes OWNER/REPO TAG NOTES | --check-missing OWNER/REPO TAG"
    )


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Release operation failed: {error}", file=sys.stderr)
        sys.exit(1)
