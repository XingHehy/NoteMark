"""Offline release checks. Run from the repository root with python3 Tests/test_replace_release.py."""

import contextlib
import hashlib
import io
import json
import os
import runpy
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch


main = runpy.run_path("scripts/replace-release.py")["main"]
tag = "v0.1.5"
archive = f"NoteMark-{tag}-macOS.zip"
notes = Path(f"docs/release-notes/{tag}.md").read_text().strip()


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.drafts = []
        self.calls = []
        self.next_id = 0
        self.fail_checksum = False
        self.stack = contextlib.ExitStack()
        self.addCleanup(self.stack.close)
        for manager in (
            patch.dict(os.environ, dict(GITHUB_REPOSITORY="XingHehy/NoteMark",
                                        GITHUB_TOKEN="offline", RELEASE_COMMIT="abc"), clear=True),
            patch.object(sys, "argv", ["replace-release.py", "--publish", tag]),
            patch("urllib.request.urlopen", side_effect=AssertionError("Unexpected network call")),
            patch.dict(main.__globals__, request=self.api),
            patch.object(Path, "read_bytes", return_value=b"zip"),
            patch.object(Path, "stat", return_value=SimpleNamespace(st_mode=0o100644, st_size=3)),
            patch.object(Path, "read_text", autospec=True, side_effect=lambda path, **kw:
                         notes if path.suffix == ".md" else hashlib.sha256(b"zip").hexdigest() + " " + archive),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.stack.enter_context(manager)

    def api(self, url, token, method="GET", body=None, content_type=None):
        route = url.split("/releases", 1)[1]
        self.calls.append((method, route))
        if route.startswith("/tags/"):
            raise RuntimeError("HTTP 404: draft hidden")
        if method == "GET":
            if route == "?per_page=100":
                return [{"tag_name": "v9.0.0"}] * 100
            self.assertEqual(route, "?per_page=100&page=2")
            return self.drafts
        if method == "POST" and not route:
            self.assertFalse(self.drafts, "duplicate creation")
            data = json.loads(body)
            self.assertIs(data["draft"], True)
            self.drafts.append(dict(data, id=42, assets=[], html_url="offline"))
            return self.drafts[0]
        release = self.drafts[0]
        self.assertIs(release["draft"], True)
        assets = release["assets"]
        if method == "POST" and route.startswith("/42/assets?name="):
            if self.fail_checksum and ".sha256" in route:
                raise RuntimeError("upload failed")
            self.next_id += 1
            assets.append(dict(id=self.next_id, name=route.split("=")[1], size=len(body), state="uploaded"))
            return assets[-1]
        if route.startswith("/assets/"):
            asset = next(a for a in assets if a["id"] == int(route.split("/")[-1]))
            if method == "DELETE":
                assets.remove(asset)
                return
            self.assertEqual(method, "PATCH")
            asset.update(json.loads(body))
            return asset
        self.assertEqual((method, route), ("PATCH", "/42"))
        self.assertCountEqual([a["name"] for a in assets], [archive, archive + ".sha256"])
        release.update(json.loads(body))
        self.assertEqual(release["body"], notes)
        return release

    def test_reject_invalid_repositories_before_api_calls(self):
        for repo in ("", "invalid", "a/b/c", "../repo"):
            with self.subTest(repo=repo):
                os.environ["GITHUB_REPOSITORY"] = repo
                with self.assertRaisesRegex(RuntimeError, "Invalid release repository"):
                    main()
                self.assertFalse(self.calls)

    def test_default_and_repeat(self):
        for value in (None, "false", "TRUE", "1", " true "):
            if value is not None:
                os.environ["NOTEMARK_PUBLISH_RELEASE"] = value
            main()
            self.assertIs(self.drafts[0]["draft"], True)
        self.assertEqual(self.calls.count(("POST", "")), 1)
        self.assertFalse(any("/tags/" in route for _, route in self.calls))

    def test_publish_new_or_existing_and_protect_public(self):
        for existing in (False, True):
            self.drafts.clear()
            os.environ["NOTEMARK_PUBLISH_RELEASE"] = "false"
            if existing:
                main()
            os.environ["NOTEMARK_PUBLISH_RELEASE"] = "true"
            main()
            self.assertIs(self.drafts[0]["draft"], False)
            self.calls.clear()
            with self.assertRaisesRegex(RuntimeError, "already published"):
                main()
            self.assertTrue(all(method == "GET" for method, _ in self.calls))

    def test_upload_failure_leaves_draft(self):
        self.fail_checksum = True
        os.environ["NOTEMARK_PUBLISH_RELEASE"] = "true"
        with self.assertRaisesRegex(RuntimeError, "upload failed"):
            main()
        self.assertIs(self.drafts[0]["draft"], True)

    def test_missing_or_empty_notes(self):
        for mode in ("--notes", "--publish"):
            sys.argv[1] = mode
            with patch.object(Path, "is_file", return_value=False):
                with self.assertRaisesRegex(RuntimeError, "Missing release notes"):
                    main()
            with patch.object(Path, "read_text", return_value="  \n"):
                with self.assertRaisesRegex(RuntimeError, "Empty release notes"):
                    main()
        self.assertFalse(self.calls)


if __name__ == "__main__":
    unittest.main()
