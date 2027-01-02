"""Adversarial tests for path routing. Only the throwaway repository is edited."""
from pathlib import Path
import hashlib
import json
import os
from unittest.mock import patch
import subprocess
import tempfile
import unittest

import module_review as gate


class RoutingTests(unittest.TestCase):
    def test_shared_overrides_manual(self):
        for path in ("PLATA/Models/NegativeVault.swift", "android/app/build.gradle.kts",
                     gate.A+"data/NegativeStorage.kt", "cloudflare/plata-diagnostics/schema.sql",
                     "project.yml", "new schema.sql", "PLATA/Resources/PrivacyInfo.xcprivacy"):
            self.assertEqual(gate.route([path], ["M1"]), {"M0"})

    def test_multiple_and_empty(self):
        self.assertEqual(gate.route(["PLATA/Views/CameraScreenView.swift", gate.A+"gl/PlataShaders.kt",
                                     "docs/MODULE_REVIEW_MAP.md"], []), {"M1","M3"})
        self.assertEqual(gate.route([], []), set())
        self.assertEqual(gate.route(["scripts/verify_module.sh"], ["M6"]), {"M6"})

    def test_platform_files_and_shared_exceptions(self):
        for m, path in enumerate(("website/new/migrations/v1.sql", gate.A+"camera/NewLens.kt",
                                  "PLATA/Views/ContactSheetView.swift","PLATA/Engine/MonochromeShaders.metal",
                                  gate.T+"data/Ag47R2RecipeCodecTest.kt","Ag47WidgetsExtension/Ag47ControlWidgets.swift",
                                  gate.A+"updater/ApkDeltaPatcher.kt","cloudflare/ag47-website/src/index.ts")):
            self.assertEqual(gate.classify(path), "M"+str(m))

    def test_changed_or_corrupt_evidence_is_not_replayed(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)/"fixture"
            path.write_bytes(b"A")
            before = gate.fingerprint([path],"same")
            path.write_bytes(b"B")
            self.assertNotEqual(gate.fingerprint([path],"same"), before)
            raw = "R25 8.100 > UV 7.200 > G11 5.300"
            record = {"output":raw, "sha256":hashlib.sha256((path.stem+raw).encode()).hexdigest()}
            path.write_text(json.dumps(record))
            self.assertTrue(gate.replay(path,"metal"))
            path.write_text(json.dumps({**record,"output":raw+"!"}))
            self.assertFalse(gate.replay(path,"metal"))
            self.assertFalse(gate.valid_sample("metal", "R25 1.000 > UV 7.200 > G11 5.300"))
            self.assertFalse(gate.valid_sample("android-ocr","L2 OCR: 2/3 | JPEG3x@720: 3/3"))

    def test_only_affected_platforms(self):
        for paths, expected in [
                ({"PLATA/Views/CameraScreenView.swift"}, (set(),{"M1"})),
                ({gate.A+"updater/PlataAppUpdater.kt"}, ({"M6"},set())),
                ({gate.A+"camera/New.kt","PLATA/Views/ContactSheetView.swift"}, ({"M1"},{"M2"}))]:
            with patch("sys.argv",["verify"]), patch.object(gate,"changed",return_value=paths), \
                    patch.object(gate,"static"), patch.object(gate,"run"), patch.object(gate,"final") as full, \
                    patch.object(gate,"native") as native, patch.dict(os.environ), patch("builtins.print"):
                gate.main()
                full.assert_not_called()
                self.assertEqual(native.call_args.args[:2], expected)

    def test_full_cannot_be_downgraded(self):
        for args, paths in [(["M1"], {"project.yml"}), (["--all"],set()), (["M0"],set())]:
            with patch("sys.argv",["verify"]+args), patch.object(gate,"changed",return_value=paths), \
                    patch.object(gate,"static"), patch.object(gate,"run"), patch.object(gate,"final") as full, \
                    patch.object(gate,"native") as native, patch.dict(os.environ), patch("builtins.print"):
                gate.main()
                full.assert_called_once()
                native.assert_not_called()

    def test_git_rename_staging_deletion_and_base(self):
        old = Path.cwd()
        clean = {k:v for k,v in os.environ.items() if not k.startswith("GIT_")}
        with tempfile.TemporaryDirectory() as temp, patch.dict(os.environ,clean,clear=True):
            os.chdir(temp)
            try:
                def git(*args):
                    subprocess.run(["git","-c","user.name=QA","-c","user.email=qa@example.invalid",
                                    "-c","commit.gpgsign=false","-c","core.hooksPath=/dev/null",*args],check=True)
                git("init","-q")
                source = Path("PLATA/Models/FilmStock.swift")
                source.parent.mkdir(parents=True)
                source.write_text("A")
                Path("index.html").write_text("A")
                git("add",".")
                git("commit","-qm","fixture")
                Path("index.html").write_text("B")
                git("commit","-qam","candidate")
                self.assertEqual(gate.changed("HEAD~1"), {"index.html"})
                git("mv",str(source),"PLATA/Models/SoundEngine.swift")
                Path("index.html").unlink()
                Path("new file\nname.kt").touch()
                self.assertEqual(gate.changed(None), {str(source),"PLATA/Models/SoundEngine.swift",
                                                       "index.html","new file\nname.kt"})
            finally:
                os.chdir(old)


if __name__ == "__main__":
    unittest.main()
