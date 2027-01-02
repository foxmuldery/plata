"""Offline Ag47 review router. See docs/MODULE_REVIEW_MAP.md."""
import argparse
import fnmatch
import hashlib
import zipfile
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess as sp
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

SRC = "android/app/src/"
PKG = "java/com/plata/darkroom/"
A = SRC + "main/" + PKG
T = SRC + "test/" + PKG
CACHE = Path("build/module-review")
CONTROL = {"scripts/verify_module.sh", "scripts/module_review.py", "scripts/test_module_review.py"}
# Prefixes ending in / are trees. Other entries match exact paths.
IOS = {
    "M1": "Engine/CameraSessionManager Engine/QuickSnapHardwareShaders.metal Engine/PlataObjCExceptionGuard.h Engine/PlataObjCExceptionGuard.m Models/HapticEngine Models/HorizonLevelMonitor Models/SoundEngine Views/CameraScreenView Views/QuickSnapScreenView Views/SuperSnapScreenView Views/OpticalCoatedViewfinderOverlay",
    "M2": "Views/ContactSheetView",
    "M3": "Engine/MonochromeEngine Engine/MonochromeShaders.metal Views/DarkroomScreenView Views/DarkroomStudioRedesignComponents Views/ProCalibrationLabSheet",
    "M4": "Models/RecipeShareCodec Views/FilmBoxArtView Views/FilmCatalogSheet Views/RecipeShareAndImportSheets",
    "M5": "Models/AppReviewPrompter Models/StoreReviewPolicy Models/StoreManager Models/LaunchDiagnosticsLogger Views/DarkroomPaywallSheet Views/DiagnosticsAboutSheet SharedEcosystem/Ag47GalleryFrameWidget SharedEcosystem/Ag47WidgetL10n SharedEcosystem/Ag47AppIntents",
}
ANDROID = {
    "M1": "camera/ audio/ ui/camera/ ui/components/MechanicalControls.kt ui/supersnap/SuperSnapScreen.kt model/CameraMemory.kt",
    "M2": "data/SampleNegativeGenerator.kt ui/supersnap/ContactSheetScreen.kt",
    "M3": "gl/ ui/darkroom/ ui/print/ ui/components/DarkroomStudioRedesignComponents.kt ui/diagnostics/ProCalibrationLabSheet.kt ui/diagnostics/RawPipelineGuideSheet.kt data/GalleryWriter.kt model/PrintExportIdempotencyCache.kt",
    "M4": "ui/catalog/ data/RecipeShareCodec.kt ui/components/FilmBoxArtView.kt",
    "M5": "license/ review/ ui/components/Ag47LicenseActivationSheet.kt ui/components/Ag47PaywallSheet.kt ui/diagnostics/DiagnosticsSheet.kt data/LaunchDiagnosticsLogger.kt",
    "M6": "updater/ HkRoute.kt",
}
# Kotlin filters are fully qualified. Mixed suites select methods, never the entire suite.
KT = {
    "M1": "camera.* audio.* QuickSnapTest model.CameraMemoryTest ui.components.VernierDragMathTest PlataSensitometryTest.v190SuperSnap*",
    "M2": "NegativeRecoveryTest ContactSheetExportTest data.ContactSheetSamplingTest data.NegativeStorageDeleteTest PlataSensitometryTest.round*AuditA10*",
    "M3": "gl.* PrintExportIdempotencyCacheTest PlataSensitometryTest.v140* PlataSensitometryTest.v145* PlataSensitometryTest.v28* PlataSensitometryTest.v295* PlataSensitometryTest.auditA04* PlataSensitometryTest.round2AuditA04* PlataSensitometryTest.stylized*",
    "M4": "data.Ag47R2RecipeCodecTest.goldenVectorsAndErrorCorrection PlataSensitometryTest.v160* PlataSensitometryTest.auditA02Recipe* PlataSensitometryTest.round3AuditRegression1*",
    "M5": "license.* review.* PlataSensitometryTest.launchDiagnostics* PlataSensitometryTest.cloudDiagnostics*",
    "M6": "updater.PlataUpdaterDeltaTest PlataSensitometryTest.chinaDirectOtaCandidatesPrioritizeCustomDomain",
}
ENGINE = {
    "M1": "LiveFrame Shutter Disabled Horizon QuickSnap Camera Coated RollWrite V130 V150 PaperBox V190Thin TapToFocus V270 StrictOne FrontAndBack LandscapeCapture ObjC CustomExposure Stale Unified",
    "M2": "Contact RapidNavigation BackgroundNegative Negative CameraJPEG CameraMini CatalogAndWarmed Cabinet Vault AuditA09 Round2AuditA09 P02 V190Contact",
    "M3": "NegativeZoom OpticalColor BuiltIn Stylized LogRichards Ortho PaperToning MetalUniforms V260 Spectral ProCalibration MCU16 V140 V145 ImportedPhoto Exhibition V280 V294 AuditA04 AuditA02 Round2AuditA04 V2911 PrintSignature OptionA MountShowcase InputTexture OrientedNegative ExportWith ShowcaseTexture PrintRoom PrintExport DarkroomAdaptive LandscapeImport",
    "M4": "SaveCustomRecipe RecipeShare CatalogAndWarmed",
    "M5": "LaunchDiagnostics Ag47Pro CloudDiagnostics Round2AuditA12 PrintTrial Ag47Plus",
}
EXTRA = {
    "M1": ["PlataObjCExceptionGuardTests", "Ag47EcosystemTests/testCameraMiniThumbnailDownsamplesPortraitAndLandscapeFilesTo220Pixels"],
    "M2": ["Ag47EcosystemTests/testDarkroomNegativeSelectionResolvesWidgetNegativeByIDAndTracksInsertions"],
    "M4": ["Ag47R2RecipeCodecTests/testGoldenVectorsAndErrorCorrection"],
    "M5": ["StoreReviewPolicyTests"],
}
SPECIAL = {
    "M1": ["PLATA/Resources/Sounds/", SRC+"main/res/raw/", "PLATATests/PlataObjCExceptionGuardTests.m"],
    "M3": ["PLATA/Resources/SpectralLUTs/", SRC+"main/assets/spectral_luts/", "scripts/bake_spectral_luts.py"],
    "M4": ["scripts/build_film_box_assets.py", "PLATATests/Ag47R2RecipeCodecTests.swift"],
    "M5": ["Ag47WidgetsExtension/Ag47WidgetsBundle.swift", "Ag47WidgetsExtension/Ag47ControlWidgets.swift",
           "PLATATests/StoreReviewPolicyTests.swift", *[SRC+v+"/"+PKG+"review/" for v in ("direct","play")]],
    "M6": ["scripts/apk_delta.py"],
    "M7": ["website/", "preview/", "cloudflare/ag47-website/src/", "cloudflare/plata-diagnostics/src/",
           ".nojekyll", "index.html", "naming.html", "scripts/check_worker.mjs", "scripts/test_delivery.py",
           "scripts/pack_previews.py", "scripts/sync_download_page.py", "scripts/android_public.json"],
}
MODULES = set(KT) | {"M7"}

def classify(path):
    if path.endswith((".sql", ".gradle", ".gradle.kts", ".xcconfig", ".xcprivacy", ".entitlements",
                      "/AndroidManifest.xml", "/Info.plist")) or "/migrations/" in path:
        return "M0"
    if path in CONTROL or path in ("AGENTS.md", "README.md", "CHANGELOG.md", "android/README.md") or (
            path.startswith("docs/") and path.endswith(".md")):
        return "meta"
    if path.startswith("docs/") and path.endswith((".html", ".js", ".css", ".nojekyll")):
        return "M7"
    if path.startswith("PLATA/Resources/Assets.xcassets/qs_"):
        return "M1"
    if path.startswith(("PLATA/Resources/Assets.xcassets/film_", "PLATA/Resources/Assets.xcassets/filter_",
                        SRC+"main/res/drawable-nodpi/film_")):
        return "M4"
    for mod, items in SPECIAL.items():
        if any(path.startswith(p) if p.endswith("/") else path == p for p in items):
            return mod
    for mod, items in IOS.items():
        if any(path == "PLATA/"+s+("" if "." in s else ".swift") for s in items.split()):
            return mod
    for mod, items in ANDROID.items():
        if any(path.startswith(A+s) if s.endswith("/") else path == A+s for s in items.split()):
            return mod
    if path.startswith(T) and path.endswith(".kt"):
        name = path[len(T):-3].replace("/", ".")
        for mod, filters in KT.items():
            if any(name == f or (f.endswith(".*") and name.startswith(f[:-1])) or
                   (name == "data.Ag47R2RecipeCodecTest" and f.startswith(name+".")) for f in filters.split()):
                return mod
    return "M0"  # shared models, persistence, migrations, build, shared suites, unknowns

def git(*args):
    return sp.check_output(["git", *args])

def changed(base):
    diffs = [[], ["--cached"]]
    if base:
        start = git("merge-base", "HEAD", git("rev-parse", "--verify", "--end-of-options",
                    base+"^{commit}").strip().decode()).strip().decode()
        diffs.append([start, "HEAD"])
    files = git("ls-files", "--others", "--exclude-standard", "-z")
    for rev in diffs:
        files += git("diff", "--no-renames", "--name-only", "-z", *rev, "--")
    return {os.fsdecode(p) for p in files.split(b"\0") if p}

def route(paths, requested):
    selected = set(requested)
    for p in paths:
        m = classify(p)
        if m == "meta":
            continue
        if m == "M0":
            return {"M0"}
        if not requested:
            selected.add(m)
    return selected

def run(*args, cwd=None, capture=False):
    print("+", *map(str, args), flush=True)
    proc = sp.run(args, cwd=cwd, stdout=sp.PIPE if capture else None,
                  stderr=sp.STDOUT if capture else None, text=True)
    if proc.returncode:
        if capture:
            print(proc.stdout[-4000:])
        raise SystemExit(proc.returncode)
    return proc.stdout

def require(ok, message):
    if not ok:
        raise SystemExit("BLOCKED — "+message)

def android_env():
    if Path("/opt/homebrew/opt/openjdk@17").exists():
        os.environ.setdefault("JAVA_HOME", "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home")
    os.environ.setdefault("ANDROID_HOME", str(Path.home()/"Library/Android/sdk"))

def gradle(*tasks):
    android_env()
    binary = os.getenv("GRADLE") or shutil.which("gradle") or next(
        (Path.home()/".gradle/wrapper/dists").glob("gradle-8.14-all/*/gradle-8.14/bin/gradle"), None)
    require(binary, "set GRADLE to installed Gradle 8.14")
    run(binary, "--offline", "--console=plain", "--max-workers=3", *tasks, cwd="android")

def android_tests(mods, variants, heavy=False):
    filters = sorted({"com.plata.darkroom."+f for m in mods for f in KT[m].split()})
    if heavy:
        filters.append("com.plata.darkroom.data.Ag47R2RecipeCodecTest.goldenImagesLevel1Level2ZeroBarcodeAndStressSuite")
    args = []
    for variant in variants:
        args += [":app:test"+variant+"DebugUnitTest", "--rerun"]
        for f in filters:
            args += ["--tests", f]
    gradle(*args)
    reports = []
    for v in variants:
        folder = Path("android/app/build/test-results/test"+v+"DebugUnitTest")
        suites = [ET.parse(p).getroot() for p in folder.glob("TEST-*.xml")]
        cases = [s.get("name")+"."+c.get("name") for s in suites for c in s.findall("testcase")]
        require(cases and all(int(s.get(k,"0")) == 0 for s in suites for k in ("errors","failures","skipped")),
                v+" empty/skipped/failed tests")
        if not filters:
            expected = {p.stem for p in Path(T).rglob("*Test.kt")}
            require(expected <= {s.get("name").split(".")[-1] for s in suites}, v+" missing test classes")
        for f in filters:
            require(any(fnmatch.fnmatchcase(c, f) or c.startswith(f+".") for c in cases), "empty filter "+f)
        print(v, len(cases), "JUnit cases")
        reports.extend(s.findtext("system-out","") for s in suites)
    return "\n".join(reports)

def fingerprint(files, label):
    h = hashlib.sha256(label.encode())
    for p in sorted(set(map(Path, files))):
        h.update(os.fsencode(p)+b"\0"+hashlib.sha256(p.read_bytes()).digest())
    return h.hexdigest()

def lut(fresh):
    script = Path("scripts/bake_spectral_luts.py")
    dirs = [Path("PLATA/Resources/SpectralLUTs"), Path(SRC+"main/assets/spectral_luts")]
    key = fingerprint([script], sys.version + platform.platform())
    saved = CACHE/"lut"/key
    def matches():
        files = sorted(p.name for p in saved.glob("*") if p.is_file())
        return bool(files) and all(files == sorted(p.name for p in d.iterdir()) and
            all((saved/name).read_bytes() == (d/name).read_bytes() for name in files) for d in dirs)
    if not fresh and matches():
        print("REPLAY LUT — exact measured bytes match both platforms")
        return
    with tempfile.TemporaryDirectory() as temp:
        copy = Path(temp)/script
        copy.parent.mkdir()
        shutil.copyfile(script, copy)
        run(sys.executable, copy)
        for d in dirs:
            baked = Path(temp)/d
            require(sorted(p.name for p in baked.iterdir()) == sorted(p.name for p in d.iterdir())
                    and all(p.read_bytes() == (d/p.name).read_bytes() for p in baked.iterdir()), "LUT drift "+str(d))
        saved.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(Path(temp)/dirs[0], saved, dirs_exist_ok=True)

def fixtures():
    # Both existing R2 suites refer to the same three external QA files.
    swift = Path("PLATATests/Ag47R2RecipeCodecTests.swift").read_text()
    kotlin = Path(T+"data/Ag47R2RecipeCodecTest.kt").read_text()
    folder = re.search(r'specDir = "([^"]+)"', swift)[1]
    names = sorted(set(re.findall(r'"(0[123]_方案二_[^"]+\.png)"', swift)))
    require(folder.endswith("/scratch/ag47_r2_spec") and folder in kotlin and len(names)==3
            and all(n in kotlin for n in names), "review R2 fixture paths")
    files = [Path(folder)/n for n in names]
    require(all(p.is_file() and not p.is_symlink() and p.stat().st_size for p in files),
            "R2 QA images missing — the original suites can silently skip them")
    return files

def xcode(*args):
    return run("xcodebuild", "-project", "PLATA.xcodeproj", "-scheme", "PLATA",
               "-derivedDataPath", CACHE/"DerivedData", "CODE_SIGNING_ALLOWED=NO",
               "CODE_SIGNING_REQUIRED=NO", *args, capture=True)

def ios_tests(mods, sim, heavy):
    require(re.fullmatch(r"[0-9a-fA-F-]{36}", sim), "set AG47_QA_SIMULATOR_ID to a disposable QA simulator UUID")
    tests = set(heavy)
    engine = Path("PLATATests/PlataEngineTests.swift").read_text()
    ecosystem = Path("PLATATests/Ag47EcosystemTests.swift").read_text()
    for m in mods:
        tests.update(EXTRA.get(m, []))
        found = [t for t in re.findall(r'func test(\w+)\(', engine) if t.startswith(tuple(ENGINE[m].split()))]
        require(found, "empty XCTest selection "+m)
        tests.update("PlataEngineTests/test"+t for t in found)
        if m in {"M4","M5"}:
            tests.update("Ag47EcosystemTests/test"+t for t in re.findall(r'func test(\w+)\(', ecosystem)
                         if (t.startswith("FilmCatalog") if m=="M4" else not t.startswith(("Render","FilmCatalog","CameraMini"))))
    log = xcode("-configuration","Debug","-destination","platform=iOS Simulator,id="+sim,
                "-parallel-testing-enabled","NO", *["-only-testing:PLATATests/"+t for t in sorted(tests)], "test")
    require("** TEST SUCCEEDED **" in log and not re.search(r"\b[1-9]\d* (?:tests? )?skipped|Test Case .* skipped", log, re.I),
            "skipped or incomplete XCTest")
    passed = [s for s in log.splitlines() if "Test Case" in s and "passed" in s]
    require(passed and all(any(all(word in s for word in t.split("/")) for s in passed) for t in tests),
            "missing XCTest case(s) in test log")
    if not tests:
        for source in Path("PLATATests").glob("*Tests.*"):
            names = re.findall(r"(?:func |\(void\))(test\w+)\b",source.read_text())
            require(names and all(any(source.stem in line and name in line for line in passed) for name in names),
                    "incomplete XCTest suite "+source.stem)
    print(len(passed), "XCTest cases")
    return log

def web():
    for file in [*Path("website").glob("*.js"), *Path("docs").glob("*.js")]:
        run("node", "--check", file)
    run("node","--experimental-strip-types","scripts/check_worker.mjs")
    run(sys.executable, "scripts/test_delivery.py", "DeliveryTests.test_public_download_page")
    with tempfile.TemporaryDirectory() as temp:
        run(sys.executable, "scripts/pack_previews.py", Path(temp)/"previews")

def static(paths, base):
    run("git","diff","--check")
    run("git","diff","--cached","--check")
    if base:
        ref = git("rev-parse","--verify","--end-of-options",base+"^{commit}").decode().strip()
        run("git","diff","--check",ref+"...HEAD","--")
    for p in sorted(paths | CONTROL):
        if p.startswith("-"):
            raise SystemExit("Unsafe option-like path "+p)
        if not Path(p).is_file():
            continue
        if p.endswith(".py"):
            compile(Path(p).read_bytes(), p, "exec")
        elif p.endswith(".sh"):
            run("bash","-n",p)
        elif p.endswith(".swift"):
            run("swiftc","-frontend","-parse",p)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("modules", nargs="*", metavar="M0..M7")
    cli.add_argument("--all", action="store_true")
    cli.add_argument("--base", help="also include commits since merge-base with REF")
    cli.add_argument("--plan", action="store_true", help="no execution")
    cli.add_argument("--fresh", action="store_true", help="ignore historical sample outputs")
    opts = cli.parse_args()
    if set(opts.modules) - MODULES - {"M0"}:
        cli.error("expected M0..M7")
    paths = changed(opts.base)
    mods = route(paths, opts.modules)
    full = opts.all or "M0" in mods
    auto = not opts.modules
    ios = {m for m in mods & ENGINE.keys() if not auto or any(classify(p)==m and not p.startswith("android/") for p in paths)}
    android = {m for m in mods & KT.keys() if not auto or any(classify(p)==m and not p.startswith(("PLATA/","PLATATests/","Ag47WidgetsExtension/")) for p in paths)}
    variants = ["Direct"]
    if "M5" in android:
        variants = ["Direct","Play"]
        if auto and all(p.startswith(SRC+"play/") for p in paths if classify(p) in android):
            variants = ["Play"]
    for p in sorted(paths):
        print(classify(p), p)
    print("FULL M0 / --all" if full else "QUICK "+" ".join(sorted(mods) or ["metadata only"]))
    if not full and not mods:
        print("No business paths selected. Use --base REF for committed changes.")
    if not full:
        print("iOS", sorted(ios), "Android", sorted(android), variants if android else [])
    if opts.plan:
        return
    for key in list(os.environ):
        if key.startswith(("AG47_KEY","PLATA_","AG47_BLIND_","AG47_FILTER_","AG47_BM_")):
            del os.environ[key]
    static(paths, opts.base)
    sim = os.getenv("AG47_QA_SIMULATOR_ID","")
    if full or paths & CONTROL:
        run(sys.executable,"scripts/test_module_review.py")
    if full:
        final(sim)
        return
    if "M7" in mods:
        web()
    if "M6" in mods:
        run(sys.executable,"scripts/test_delivery.py","DeliveryTests.test_draft_assets")
    if "M3" in mods:
        lut(opts.fresh)
    if android or ios:
        native(android, ios, variants, sim, opts.fresh)
    print("AUTOMATED CHECKS PASS — manual counterexample / smoke review still separate")

# Replay measured values, never a boolean "passed" flag. The current assertions
# and fixtures form part of the key. A miss schedules the real test.
LEAF = "PlataEngineTests/testInfraredDaylightFoliageRanksR25AboveUVAboveG11InMetal"
OCR = "Ag47R2RecipeCodecTests/testGoldenImagesLevel1AndLevel2OCR"

def valid_sample(kind, raw):
    if kind == "metal":
        values = re.search(r"R25 (\d+\.\d+) > UV (\d+\.\d+) > G11 (\d+\.\d+)", raw)
        return values and float(values[1]) > float(values[2]) > float(values[3])
    if kind == "android-ocr":
        scores = dict(re.findall(r"([^|]+?): (\d+/\d+)", raw))
        return all(any(k.strip() == name and v == "3/3" for k,v in scores.items())
                   for name in ("L2 OCR", "JPEG3x@720"))
    return any(OCR.split("/")[1] in line and "passed" in line for line in raw.splitlines())

def sample_path(kind, sim):
    files = [Path(__file__), Path("project.yml")]
    env = platform.platform()
    if kind == "android-ocr":
        files += [Path(A+"data/RecipeShareCodec.kt"), Path(T+"data/Ag47R2RecipeCodecTest.kt"),
                  Path(A+"model/PlataModels.kt"), Path("android/app/libs/zxing-core-3.5.3.jar")]
        android_env()
        files += [Path("android/"+f) for f in ("app/build.gradle.kts","build.gradle.kts","settings.gradle.kts","gradle.properties")]
        env += sp.check_output([str(Path(os.getenv("JAVA_HOME","/usr"))/"bin/java"),"-version"], stderr=sp.STDOUT, text=True)
    else:
        files += [Path("PLATA.xcodeproj/project.pbxproj"), *[p for p in Path("PLATA/Engine").rglob("*") if p.is_file()],
                  *Path("PLATA/Models").glob("*.swift"), *Path("PLATA/Resources/SpectralLUTs").glob("*")]
        files.append(Path("PLATATests/"+("PlataEngineTests" if kind=="metal" else "Ag47R2RecipeCodecTests")+".swift"))
        env += sim + sp.check_output(["xcodebuild","-version"], text=True)
    if kind != "metal":
        files += fixtures()
    return CACHE/kind/(fingerprint(files, env)+".json")

def replay(path, kind):
    if not path.is_file():
        return False
    try:
        data = json.loads(path.read_text())
        raw = data["output"]
        return (data["sha256"] == hashlib.sha256((path.stem+raw).encode()).hexdigest()
                and bool(valid_sample(kind, raw)))
    except (ValueError, KeyError, TypeError):
        return False

def native(android, ios, variants, sim, fresh):
    if ios:
        require(sim, "set AG47_QA_SIMULATOR_ID for a disposable simulator")
    pending = {}
    for kind, needed in (("metal","M3" in ios), ("ios-ocr","M4" in ios), ("android-ocr","M4" in android)):
        if not needed:
            continue
        path = sample_path(kind, sim)
        if not fresh and replay(path,kind):
            print("REPLAY", kind, path.stem[:12])
        else:
            print("LIVE", kind)
            pending[kind] = path
    if android:
        # Only M5 needs both distribution implementations. Do not repeat M1–M4/M6 on Play.
        android_log = android_tests(android, variants[:1], "android-ocr" in pending)
        if len(variants) > 1:
            android_tests({"M5"}, variants[1:])
    if ios:
        tests = []
        if "metal" in pending:
            tests += [LEAF, "PlataEngineTests/testMetal3PassPipelineRendersDistinctPhotochemicalStocksAndFilters",
                      "PlataEngineTests/testInfra400SuppressesLowLightGreenNoiseSpikesWhilePreservingDaylightWoodEffect",
                      "PlataEngineTests/testOrganicGrainChangesAcrossSeedsAndExportsZoomedMicrostructureSheet"]
        if "ios-ocr" in pending:
            tests.append(OCR)
        ios_log = ios_tests(ios, sim, tests)
    for kind, path in pending.items():
        marker = {"android-ocr":"AG47-R2 ANDROID SUMMARY", "metal":"INFRA 400 leaf Metal",
                  "ios-ocr":OCR.split("/")[1]}[kind]
        log = android_log if kind=="android-ocr" else ios_log
        raw = "\n".join(line for line in log.splitlines() if marker in line)
        require(valid_sample(kind,raw), "missing/invalid measurement "+kind)
        require(path == sample_path(kind,sim), "sample inputs changed during review")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"output":raw,"sha256":hashlib.sha256((path.stem+raw).encode()).hexdigest()}))

def final(sim):
    # Offline checks only. Never invoke a publish, signing, upload or store command.
    run("bash","scripts/check_offline.sh")
    require(shutil.which("swiftc"), "Swift toolchain required")
    require(sim, "set AG47_QA_SIMULATOR_ID for a disposable simulator")
    images = fixtures()
    out = images[0].parent.parent/"ag47_r2_renders/ios"
    require(str(out) in Path("PLATATests/Ag47R2RecipeCodecTests.swift").read_text()
            and not out.exists() and not out.is_symlink() and not out.parent.is_symlink()
            and not os.path.lexists("/tmp/ag47_v11_final_4widgets_qa.png"),
            "archive previous R2/widget QA outputs before running the original full suite")
    require("AG47_OTA_PUBKEY_B64" in os.environ, "existing direct Release public-key prerequisite missing")
    xcode("-sdk","iphonesimulator","-destination","generic/platform=iOS Simulator","build-for-testing")
    ios_tests(set(),sim,[])
    xcode("-configuration","Release","-destination","generic/platform=iOS","build")
    app = CACHE/"DerivedData/Build/Products/Release-iphoneos/PLATA.app"
    run("plutil","-lint",app/"Info.plist",app/"PrivacyInfo.xcprivacy")
    require((app/"PLATA").stat().st_size and (app/"plata_l10n_9lang.json").read_bytes() ==
            Path("PLATA/Resources/plata_l10n_9lang.json").read_bytes(), "iOS payload missing or stale")
    print("iOS Release bytes",sum(p.stat().st_size for p in app.rglob("*") if p.is_file()))
    variants = ["Direct","DirectFree","Play"]
    reports = android_tests(set(),variants)
    require(reports.count("AG47-R2 ANDROID SUMMARY") >= len(variants), "missing Android OCR results")
    gradle(":app:assembleDirectDebug",":app:assemblePlayDebug",":app:assembleDirectRelease",
           ":app:assembleDirectFreeRelease",":app:assemblePlayRelease",":app:bundlePlayRelease")
    root = Path("android/app/build/outputs")
    for pattern in ("apk/direct/release/*.apk","apk/directFree/release/*.apk",
                    "apk/play/release/*.apk","bundle/playRelease/*.aab"):
        packages = list(root.glob(pattern))
        require(len(packages)==1, "expected one unambiguous package for "+pattern)
        with zipfile.ZipFile(packages[0]) as z:
            prefix = "base/" if pattern.endswith("aab") else ""
            names = z.namelist()
            require(not z.testzip() and any(n.endswith("AndroidManifest.xml") for n in names)
                    and z.read(prefix+"assets/plata_l10n_9lang.json")==Path(SRC+"main/assets/plata_l10n_9lang.json").read_bytes(),
                    "invalid Android package "+pattern)
        print(packages[0],packages[0].stat().st_size,"bytes")
    print("AUTOMATION COMPLETE. PENDING manual upgrade, device, privacy, size and localization sign-off. See review map.")
    raise SystemExit(2)

if __name__ == "__main__":
    start = time.monotonic()
    try:
        main()
    finally:
        print(f"Elapsed {time.monotonic()-start:.2f}s")
