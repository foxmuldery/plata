import SwiftUI
import WidgetKit
import XCTest
import UIKit
@testable import PLATA

final class Ag47EcosystemTests: XCTestCase {

    func testCameraControlFilmTitlesMatchAll8BuiltInStocks() {
        let titles = CameraSessionManager.hardwareFilmStockTitles
        let expected = FilmStock.builtInStocks.map(\.code)
        XCTAssertEqual(titles.count, 8, "Camera Control must expose all 8 built-in silver-gelatin film stocks")
        XCTAssertEqual(titles, expected)
        XCTAssertFalse(titles.contains("PAN 50"))
        XCTAssertFalse(titles.contains("ORTHO 100"))
        XCTAssertFalse(titles.contains("NOIR 1600"))
        XCTAssertTrue(titles.contains("GRIT 3200"))
        XCTAssertTrue(titles.contains("INFRA 400"))
    }

    func testAmbiguousGalleryLinkIsRejected() throws {
        let url = try XCTUnwrap(URL(string: "ag47://print?negId=first&negid=second"))
        XCTAssertNil(Ag47DeepLink.parse(url))
    }

    func testAg47DeepLinkRoundTripsAllRoutes() {
        let cases: [Ag47DeepLink] = [
            .shoot(memorySlot: nil),
            .shoot(memorySlot: 0),
            .shoot(memorySlot: 1),
            .shoot(memorySlot: 2),
            .superSnap,
            .darkroomLatest,
            .printRoom(negativeId: nil),
            .printRoom(negativeId: "NEG-1234-ABCD"),
        ]
        for expected in cases {
            let parsed = Ag47DeepLink.parse(expected.url)
            XCTAssertEqual(parsed, expected, "Failed round-trip for \(expected.url.absoluteString)")
        }
        XCTAssertNil(Ag47DeepLink.parse(URL(string: "https://ag47.foxlaoy.com/")!))
        XCTAssertNil(Ag47DeepLink.parse(URL(string: "plata://recipe?d=abc")!))
    }

    func testDarkroomNegativeSelectionResolvesWidgetNegativeByIDAndTracksInsertions() {
        func negative(_ id: String) -> DarkroomNegative {
            DarkroomNegative(
                id: id,
                createdAt: Date(),
                filename: "\(id).jpg",
                capturedStockId: "street_400",
                capturedFilter: .off,
                capturedFormat: .threeFour
            )
        }

        let negatives = [negative("latest"), negative("middle"), negative("widget-target")]
        XCTAssertEqual(DarkroomNegativeSelection.index(of: "widget-target", in: negatives), 2)
        XCTAssertEqual(
            DarkroomNegativeSelection.index(of: "widget-target", in: [negative("newer")] + negatives),
            3
        )
        XCTAssertNil(DarkroomNegativeSelection.index(of: "missing", in: negatives))
        XCTAssertNil(DarkroomNegativeSelection.index(of: nil, in: negatives))
    }

    func testPendingActionStoreIsConsumeOnce() {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ag47_test_pending_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        Ag47PendingActionStore.enqueue(.shoot(memorySlot: 2), baseURL: tmpDir)
        let first = Ag47PendingActionStore.consume(baseURL: tmpDir)
        let second = Ag47PendingActionStore.consume(baseURL: tmpDir)
        XCTAssertEqual(first, .shoot(memorySlot: 2))
        XCTAssertNil(second, "Pending deep link must be consumed exactly once")
    }

    func testGalleryThumbnailBakeCandidatesStopAtVisibleSix() {
        let negatives = (0..<12).map { index in
            DarkroomNegative(
                id: "negative-\(index)",
                createdAt: Date(timeIntervalSince1970: TimeInterval(index)),
                filename: "negative-\(index).jpg",
                capturedStockId: "street_400",
                capturedFilter: .off,
                capturedFormat: .threeFour
            )
        }

        let candidates = Ag47EcosystemBridge.visibleGalleryBakeCandidates(from: negatives)

        XCTAssertEqual(candidates.count, Ag47GalleryManifest.visibleItemLimit)
        XCTAssertEqual(candidates.map(\.id), Array(negatives.prefix(Ag47GalleryManifest.visibleItemLimit)).map(\.id))
    }

    func testGalleryManifestVisibleItemsUseSharedSixItemLimit() {
        let date = Date(timeIntervalSince1970: 1)
        let items = (0..<12).map { index in
            Ag47GalleryPrintItem(
                id: "print-\(index)",
                thumbFilename: "print-\(index)_600.jpg",
                stockCode: "STREET 400",
                filterCode: "UV",
                toningCode: "SILVER",
                formatLabel: "3:4",
                capturedAt: date,
                highlights: 0,
                shadows: 0,
                grade: 0,
                grain: 0,
                noteTitle: nil
            )
        }
        let manifest = Ag47GalleryManifest(updatedAt: date, items: items)

        XCTAssertEqual(manifest.visibleItems.count, Ag47GalleryManifest.visibleItemLimit)
        XCTAssertEqual(manifest.visibleItems.map(\.id), Array(items.prefix(Ag47GalleryManifest.visibleItemLimit)).map(\.id))
    }

    func testMonochromeWidgetThumbnailEnforces600pxMemoryCeiling() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let largeImage = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1800), format: format).image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
            UIColor.systemRed.setFill()
            ctx.fill(CGRect(x: 600, y: 400, width: 1200, height: 1000))
        }

        let stock = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
        guard let data = Ag47EcosystemBridge.bakeMonochromeWidgetThumbnail(
            from: largeImage,
            stock: stock,
            filter: .r25,
            maxLongEdge: 600
        ), let decoded = UIImage(data: data) else {
            return XCTFail("Failed to bake monochrome widget thumbnail")
        }

        XCTAssertLessThanOrEqual(max(decoded.size.width, decoded.size.height), 600.0)
        XCTAssertEqual(decoded.imageOrientation, .up)
        XCTAssertLessThan(data.count, 160_000, "Baked widget thumbnail should stay compact for 30 MB WidgetKit ceiling")
    }

    func testCameraMiniThumbnailDownsamplesPortraitAndLandscapeFilesTo220Pixels() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag47_camera_mini_thumb_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        func writeJPEG(width: Int, height: Int, name: String) throws -> URL {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
                UIColor.systemBlue.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                UIColor.systemRed.setFill()
                context.fill(CGRect(x: width / 3, y: height / 3, width: width / 3, height: height / 3))
            }
            let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
            let url = folder.appendingPathComponent(name)
            try data.write(to: url)
            return url
        }

        let fixtures = [
            ("portrait.jpg", 1200, 1800, true),
            ("landscape.jpg", 1800, 1200, false)
        ]
        for (name, width, height, isPortrait) in fixtures {
            let url = try writeJPEG(width: width, height: height, name: name)
            let thumb = try XCTUnwrap(CameraMiniThumbnail.makeFastMiniThumb(fileAt: url, maxEdge: 220))
            let cgImage = try XCTUnwrap(thumb.cgImage)
            XCTAssertEqual(max(cgImage.width, cgImage.height), 220)
            XCTAssertEqual(thumb.imageOrientation, .up)
            XCTAssertEqual(cgImage.height > cgImage.width, isPortrait)
        }
    }

    func testFilmCatalogPreviewPoliciesKeepUserSourceAndAutoSwitchDayNight() {
        XCTAssertEqual(CatalogPreviewSource.available(hasUserPhoto: true), [.daylight, .night, .myShot])
        XCTAssertEqual(CatalogPreviewSource.available(hasUserPhoto: false), [.daylight, .night])
        XCTAssertEqual(
            CatalogPreviewSource.initial(defaultToUserPhoto: true, hasUserPhoto: true, filter: .bm),
            .myShot
        )
        XCTAssertEqual(
            CatalogPreviewSource.initial(defaultToUserPhoto: true, hasUserPhoto: false, filter: .bm),
            .night
        )
        XCTAssertEqual(CatalogPreviewSource.autoSwitching(from: .daylight, for: .bm), .night)
        XCTAssertEqual(CatalogPreviewSource.autoSwitching(from: .night, for: .y2), .daylight)
        XCTAssertEqual(CatalogPreviewSource.autoSwitching(from: .night, for: .off), .night)
        XCTAssertEqual(CatalogPreviewSource.autoSwitching(from: .myShot, for: .bm), .myShot)
    }

    func testFilmCatalogPreviewDownsampleCapsPortraitAndLandscapeWithoutStretching() {
        let fixtures = [(2400, 1600), (1600, 2400)]
        for (width, height) in fixtures {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let source = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
                UIColor.systemBlue.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                UIColor.systemRed.setFill()
                context.fill(CGRect(x: width / 3, y: height / 3, width: width / 3, height: height / 3))
            }

            let preview = FilmCatalogPreviewImageLoader.downsample(source, maxLongEdge: 768)
            let cgImage = preview.cgImage
            XCTAssertNotNil(cgImage)
            guard let cgImage else { continue }
            XCTAssertLessThanOrEqual(max(cgImage.width, cgImage.height), 768)
            XCTAssertEqual(max(cgImage.width, cgImage.height), 768)
            XCTAssertEqual(Double(cgImage.width) / Double(cgImage.height), Double(width) / Double(height), accuracy: 0.005)
            XCTAssertEqual(preview.imageOrientation, .up)
        }
    }

    func testFilmCatalogUserFilePreviewUsesBoundedImageIODownsample() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag47_catalog_preview_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600), format: format).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
        }
        let url = folder.appendingPathComponent("negative.jpg")
        try XCTUnwrap(source.jpegData(compressionQuality: 0.9)).write(to: url)

        let preview = try XCTUnwrap(FilmCatalogPreviewImageLoader.load(
            mode: .myShot,
            userImage: nil,
            userURL: url,
            maxLongEdge: 768
        ))
        let cgImage = try XCTUnwrap(preview.cgImage)
        XCTAssertLessThanOrEqual(max(cgImage.width, cgImage.height), 768)
        XCTAssertEqual(max(cgImage.width, cgImage.height), 768)
        XCTAssertEqual(preview.imageOrientation, .up)
        XCTAssertGreaterThan(cgImage.width, cgImage.height)
    }

    func testWidgetL10nCoversAll19LanguagesWithZeroForbiddenBrands() {
        XCTAssertEqual(Ag47WidgetL10n.supportedLanguageCodes.count, 19)
        let forbidden = ["AG47", "PLATA", "PRO", "Kodak", "Ilford", "Fujifilm", "Leica", "Braun", "Focomat", "Ricoh", "Polaroid"]

        for lang in Ag47WidgetL10n.supportedLanguageCodes {
            guard let dict = Ag47WidgetL10n.table[lang] else {
                XCTFail("Missing widget localization dictionary for \(lang)")
                continue
            }
            for key in Ag47WidgetL10n.requiredKeys {
                let value = dict[key] ?? ""
                XCTAssertFalse(value.isEmpty, "Missing key '\(key)' in widget L10n for '\(lang)'")
                for bad in forbidden {
                    if bad == "PRO" || bad == "AG47" || bad == "PLATA" {
                        let pattern = "\\b\(bad)\\b"
                        XCTAssertNil(value.range(of: pattern, options: .regularExpression), "Forbidden token '\(bad)' in \(lang).\(key): \(value)")
                    } else {
                        XCTAssertFalse(value.localizedCaseInsensitiveContains(bad), "Forbidden trademark '\(bad)' in \(lang).\(key): \(value)")
                    }
                }
            }
        }
    }

    @MainActor
    func testRenderFinalPureGallery4WidgetProofSheet() throws {
        guard ProcessInfo.processInfo.environment["AG47_RENDER_WIDGET_QA"] == "1" else { return }

        let stockStreet = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
        let stockGrit   = FilmStock.builtInStocks.first(where: { $0.id == "grit_3200" }) ?? stockStreet
        let rawPortrait = UIImage(named: "SampleReferencePhoto") ?? PlataStarterPhoto.create()
        let rawNight    = UIImage(named: "SampleNightReferencePhoto") ?? PlataStarterPhoto.create()
        let bwPortrait  = Ag47EcosystemBridge.bakeMonochromeWidgetThumbnail(from: rawPortrait, stock: stockStreet, filter: .y2).flatMap(UIImage.init) ?? rawPortrait
        let bwNight     = Ag47EcosystemBridge.bakeMonochromeWidgetThumbnail(from: rawNight, stock: stockGrit, filter: .off).flatMap(UIImage.init) ?? rawNight

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        var dc = DateComponents(); dc.year = 2026; dc.month = 12; dc.day = 10; dc.hour = 16; dc.minute = 18
        let refDate = cal.date(from: dc) ?? Date()

        let snapshot = Ag47EcosystemSnapshot(
            updatedAt: refDate,
            appLanguageRaw: "zh-Hans",
            hasAg47Plus: true,
            activeStockCode: "STREET 400",
            activeFilterCode: "Y2",
            memorySlots: Ag47EcosystemSnapshot.fallback.memorySlots,
            activeMemoryIndex: 0,
            superSnapShotCount: 14,
            superSnapCapacity: 36,
            superSnapFocusLabel: "2.5m",
            superSnapStockCode: "STREET 400"
        )

        let items = [
            Ag47GalleryPrintItem(id: "p1", thumbFilename: "p1.jpg", stockCode: "STREET 400", filterCode: "Y2", toningCode: "SELENIUM", formatLabel: "3:4", capturedAt: refDate, highlights: 0.8, shadows: -1.4, grade: 1.6, grain: 0.5, noteTitle: nil),
            Ag47GalleryPrintItem(id: "p2", thumbFilename: "p2.jpg", stockCode: "GRIT 3200", filterCode: "UV", toningCode: "SILVER", formatLabel: "3:4", capturedAt: refDate, highlights: 0.4, shadows: -1.8, grade: 2.0, grain: 2.1, noteTitle: nil),
        ]
        let manifest = Ag47GalleryManifest(updatedAt: refDate, items: items)

        func makeEntry(mount: Ag47WidgetMountOption, idx: Int) -> Ag47GalleryEntry {
            let c = Ag47GalleryWidgetConfigIntent()
            c.mountStyle = mount
            c.hideBrandMark = false
            c.showStandByClock = true
            return Ag47GalleryEntry(
                date: refDate,
                snapshot: snapshot,
                manifest: manifest,
                interactiveState: Ag47WidgetInteractiveState(currentPhotoIndex: idx, updatedAt: refDate),
                config: c
            )
        }

        let proofBoard = VStack(alignment: .leading, spacing: 20) {
            HStack {
                HStack(spacing: 8) {
                    Circle().fill(Ag47WidgetPalette.pilotCrimson).frame(width: 8.5, height: 8.5)
                    Text("Ag47 v1.1 定稿 · 纯净画廊展片小组件实装验收（01 / 02 / 05 / 06）")
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Ag47WidgetPalette.satinTitanium)
                }
                Spacer()
                Text("Zero Clutter · 7 Mounts · StandBy Safelight · Control Center × 3")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Ag47WidgetPalette.titaniumMuted)
            }

            HStack(alignment: .top, spacing: 20) {
                qaTile("01 · 画廊白卡 Small（免费）") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeEntry(mount: .galleryWhite, idx: 1),
                        previewFamily: .systemSmall,
                        previewThumbOverride: bwNight,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 170, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("02 · 画廊展片 Medium · 纯净翻页（免费白卡）") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeEntry(mount: .galleryWhite, idx: 0),
                        previewFamily: .systemMedium,
                        previewThumbOverride: bwPortrait,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }

            HStack(alignment: .top, spacing: 20) {
                qaTile("05 · Ag47+ 135 齿孔装裱 Medium（7 款装裱任选）") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeEntry(mount: .perforated135, idx: 1),
                        previewFamily: .systemMedium,
                        previewThumbOverride: bwNight,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("06 · StandBy 暗房安全红灯时钟") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeEntry(mount: .galleryWhite, idx: 1),
                        previewFamily: .systemSmall,
                        previewShowsBackground: false,
                        previewThumbOverride: bwNight,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 170, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
        }
        .padding(30)
        .background(Color(red: 0.043, green: 0.047, blue: 0.055))
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: proofBoard)
        renderer.scale = 2.0
        guard let uiImage = renderer.uiImage, let pngData = uiImage.pngData() else {
            return XCTFail("Failed to render final 4-widget QA proof sheet")
        }
        let outURL = URL(fileURLWithPath: "/tmp/ag47_v11_final_4widgets_qa.png")
        try pngData.write(to: outURL, options: .atomic)
        XCTAssertGreaterThan(pngData.count, 50_000)
    }

    @MainActor
    private func qaTile<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Ag47WidgetPalette.titaniumMuted)
            content()
                .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
        }
    }
}
