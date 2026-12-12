"""Offline regression tests. No credentials, remote writes or network connections."""
import ast
import hashlib
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

import build_l10n_bundle as l10n
import sync_download_page as pages
import sync_asc_all19_and_resubmit as asc


class SubmissionTests(unittest.TestCase):
    def setUp(self):
        api = patch.object(asc, "api")
        self.api = api.start()
        self.addCleanup(api.stop)
        self.api.return_value = (200, {"data": [{"id": "one"}, {"id": "two"}]})

    def test_local_default(self):
        with patch.object(asc, "get_token", side_effect=AssertionError), patch.object(sys, "argv", ["sync"]):
            asc.main()
        self.api.assert_not_called()

    def test_multiple_submissions_or_partial_list(self):
        for response in (self.api.return_value[1], {"data": [{"id": "one"}], "links": {"next": "next"}}):
            self.api.return_value = (200, response)
            with self.assertRaises(RuntimeError):
                asc.cancel_active_review_submission("test", "one")
        self.assertTrue(all(c.args[1] == "GET" for c in self.api.call_args_list))

    def test_unrelated_version(self):
        self.api.side_effect = [(200, {"data": [{"id": "one"}]}),
                                (200, {"data": [{}], "included": [{"type": "appStoreVersions", "id": "other"}]})]
        with patch.object(asc, "version_state", return_value="IN_REVIEW"), self.assertRaises(RuntimeError):
            asc.cancel_active_review_submission("test", "one")
        self.assertTrue(all(c.args[1] == "GET" for c in self.api.call_args_list))

    def test_timeout_stops_after_one_explicit_cancellation(self):
        items = [{"type": "appStoreVersions", "id": asc.VERSION_ID},
                 {"type": "inAppPurchaseVersions", "id": "iap"}]
        self.api.side_effect = [(200, {"data": [{"id": "one"}]}), (200, {"data": [{}, {}], "included": items}),
                                (200, {"data": [{"id": "iap"}]}), (200, {})]
        with patch.object(asc, "version_state", return_value="IN_REVIEW"), patch.object(asc.time, "sleep"):
            with self.assertRaises(TimeoutError):
                asc.cancel_active_review_submission("test", "one")
        writes = [c.args[1:3] for c in self.api.call_args_list if c.args[1] != "GET"]
        self.assertEqual(writes, [("PATCH", "/v1/reviewSubmissions/one")])


class DeliveryTests(unittest.TestCase):
    def test_public_download_page(self):
        pages.sync()
        data = json.loads(pages.SNAPSHOT.read_text())
        for fields in ({"draft": True}, {"prerelease": True}, {"published_at": None}):
            with self.assertRaises(ValueError):
                pages.metadata({**data, **fields})

    def test_dictionary(self):
        with tempfile.TemporaryDirectory() as folder:
            src, dest = (Path(folder) / name for name in ("source", "target"))
            original = l10n.IOS.read_bytes()
            dest.write_bytes(original)
            table = l10n.validate(original)
            table["test %d"] = {lang: "test %d" for lang in l10n.LANGS}
            src.write_text(json.dumps(table))
            with self.assertRaises(ValueError):
                l10n.sync(src, dest)
            self.assertEqual(dest.read_bytes(), original)
            l10n.sync(src, dest, write=True)
            with self.assertRaises(ValueError):
                l10n.sync(l10n.IOS, dest, write=True)
            self.assertEqual(dest.read_bytes(), src.read_bytes())
            table["test %d"]["en"] = "test %@"
            with self.assertRaises(ValueError):
                l10n.validate(json.dumps(table))
            with self.assertRaises(ValueError):
                l10n.validate('{"a":1,"a":2}')

    def test_draft_assets(self):
        text = (l10n.ROOT / "scripts/publish_android_ota.sh").read_text()
        blocks = re.findall(r"<<'PY'\n(.*?)\nPY\n", text, re.S)
        for block in blocks:
            ast.parse(block)
        review = next(block for block in blocks if "expected_patches =" in block)
        with tempfile.TemporaryDirectory() as folder:
            file = Path(folder) / "delta.agdelta"
            file.write_bytes(b"abc")
            url = "https://example.invalid/app.apk"
            entry = dict(patchUrl="https://example.invalid/delta.agdelta", patchSizeBytes=3,
                         patchSha256=hashlib.sha256(file.read_bytes()).hexdigest())
            data = dict(sha256="a", signerCertSha256="b", gitCommit="c", apkUrl=url, sizeBytes=9,
                        versionCode=63, versionName="2.9.20", channel="production", deltas=[entry])
            manifest = file.with_name("test.json")
            manifest.write_text(json.dumps(data))
            with patch.object(sys, "argv", ["-", str(manifest), "a", "b", "c", url, "63", "2.9.20", "9", "production"]):
                exec(review, {})
                file.write_bytes(b"xyz")
                with self.assertRaises(SystemExit):
                    exec(review, {})
            file.write_bytes(b"abc")
            data["channel"] = "production-pro"
            manifest.write_text(json.dumps(data))
            with patch.object(sys, "argv", ["-", str(manifest), "a", "b", "c", url, "63", "2.9.20", "9", "production-pro"]):
                exec(review, {})
            with patch.object(sys, "argv", ["-", str(manifest), "a", "b", "c", url, "63", "2.9.20", "9", "production"]):
                with self.assertRaises(SystemExit):
                    exec(review, {})


if __name__ == "__main__":
    unittest.main()
