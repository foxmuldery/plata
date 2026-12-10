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

    func testPendingActionStoreIsConsumeOnce() {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ag47_test_pending_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        Ag47PendingActionStore.enqueue(.shoot(memorySlot: 2), baseURL: tmpDir)
        let first = Ag47PendingActionStore.consume(baseURL: tmpDir)
        let second = Ag47PendingActionStore.consume(baseURL: tmpDir)
        XCTAssertEqual(first, .shoot(memorySlot: 2))
        XCTAssertNil(second, "Pending deep link must be consumed exactly once")
    }

    func testOfflineSolarLightCompassEvaluatesNoonHardLightAndNight() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(month: Int, day: Int, hour: Int, minute: Int) -> Date {
            var c = DateComponents()
            c.year = 2026; c.month = month; c.day = day; c.hour = hour; c.minute = minute
            return cal.date(from: c)!
        }

        // Summer noon at 35°N -> high overhead sun (> 70°), short shadow ratio < 0.4
        let noon = Ag47SolarLightCompass.evaluate(date: makeDate(month: 6, day: 21, hour: 12, minute: 0), calendar: cal, latitudeDeg: 35.0)
        XCTAssertEqual(noon.windowKind, .highOverhead)
        XCTAssertGreaterThan(noon.solarAltitudeDeg, 65.0)
        XCTAssertNotNil(noon.shadowRatio)
        XCTAssertEqual(noon.arcPoints.count, 25)

        // Late afternoon autumn sun (~16:30) -> hard long shadow window (6°..22°), HI-CON 400 + R25
        let lateAfternoon = Ag47SolarLightCompass.evaluate(date: makeDate(month: 10, day: 15, hour: 16, minute: 20), calendar: cal, latitudeDeg: 35.0)
        XCTAssertEqual(lateAfternoon.windowKind, .hardLongShadow)
        XCTAssertEqual(lateAfternoon.recommendedStock, "HI-CON 400")
        XCTAssertEqual(lateAfternoon.recommendedFilter, "R25")
        XCTAssertGreaterThan(lateAfternoon.shadowRatio ?? 0, 2.0)

        // Midnight -> blueHourNight, GRIT 3200, nil shadow ratio
        let midnight = Ag47SolarLightCompass.evaluate(date: makeDate(month: 10, day: 15, hour: 23, minute: 30), calendar: cal, latitudeDeg: 35.0)
        XCTAssertEqual(midnight.windowKind, .blueHourNight)
        XCTAssertEqual(midnight.recommendedStock, "GRIT 3200")
        XCTAssertNil(midnight.shadowRatio)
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
    func testRenderLiveSwiftUIWidgetVisualProofSheet() throws {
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
        let goldenDate = cal.date(from: dc) ?? Date()

        let snapshot = Ag47EcosystemSnapshot(
            updatedAt: goldenDate,
            appLanguageRaw: "zh-Hans",
            hasAg47Plus: true,
            activeStockCode: "STREET 400",
            activeFilterCode: "Y2",
            memorySlots: [
                Ag47MemorySlotSnapshot(slotIndex: 0, stockId: "mono_m", stockCode: "MONO 125", filterCode: "UV", focalMM: 35, evBias: 0.0, formatLabel: "3:4"),
                Ag47MemorySlotSnapshot(slotIndex: 1, stockId: "street_400", stockCode: "STREET 400", filterCode: "Y2", focalMM: 50, evBias: 0.0, formatLabel: "3:4"),
                Ag47MemorySlotSnapshot(slotIndex: 2, stockId: "street_hc", stockCode: "HI-CON 400", filterCode: "R25", focalMM: 28, evBias: -0.3, formatLabel: "3:2"),
            ],
            activeMemoryIndex: 0,
            superSnapShotCount: 14,
            superSnapCapacity: 36,
            superSnapFocusLabel: "2.5m",
            superSnapStockCode: "STREET 400",
            approximateLatitude: 31.2
        )

        let items = [
            Ag47GalleryPrintItem(id: "p1", thumbFilename: "p1.jpg", stockCode: "STREET 400", filterCode: "Y2", toningCode: "SELENIUM", formatLabel: "3:4", capturedAt: goldenDate, highlights: 0.8, shadows: -1.4, grade: 1.6, grain: 0.5, noteTitle: nil),
            Ag47GalleryPrintItem(id: "p2", thumbFilename: "p2.jpg", stockCode: "GRIT 3200", filterCode: "UV", toningCode: "SILVER", formatLabel: "3:4", capturedAt: goldenDate, highlights: 0.4, shadows: -1.8, grade: 2.0, grain: 2.1, noteTitle: nil),
        ]
        let manifest = Ag47GalleryManifest(updatedAt: goldenDate, items: items)
        let solar = Ag47SolarLightCompass.evaluate(date: goldenDate, calendar: cal, latitudeDeg: 31.2)

        func makeCfg(_ mount: Ag47WidgetMountOption) -> Ag47GalleryWidgetConfigIntent {
            let c = Ag47GalleryWidgetConfigIntent()
            c.mountStyle = mount
            c.hideBrandMark = false
            c.showStandByClock = true
            return c
        }

        func makeGalleryEntry(face: Ag47GalleryFaceMode, mount: Ag47WidgetMountOption, idx: Int = 0) -> Ag47GalleryEntry {
            Ag47GalleryEntry(
                date: goldenDate,
                snapshot: snapshot,
                manifest: manifest,
                interactiveState: Ag47WidgetInteractiveState(currentPhotoIndex: idx, faceMode: face, updatedAt: goldenDate),
                config: makeCfg(mount),
                solar: solar
            )
        }

        let deckEntry = Ag47CameraDeckEntry(date: goldenDate, snapshot: snapshot)

        let proofBoard = VStack(alignment: .leading, spacing: 22) {
            HStack {
                HStack(spacing: 8) {
                    Circle().fill(Ag47WidgetPalette.pilotCrimson).frame(width: 9, height: 9)
                    Text("Ag47 v1.1 · REAL SwiftUI WidgetKit Live Render QA (3× Retina)")
                        .font(.system(size: 18, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Ag47WidgetPalette.satinTitanium)
                }
                Spacer()
                Text("Gallery Frame (3 Faces · 7 Mounts · StandBy) + Camera Deck (Obsidian & Liquid Glass Clear)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Ag47WidgetPalette.titaniumMuted)
            }
            .padding(.bottom, 4)

            // Row 1: Gallery Frame — Small White + Medium Front + Medium Pencil Notes
            HStack(alignment: .top, spacing: 20) {
                qaTile("01 · 画廊白卡 Small") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeGalleryEntry(face: .print, mount: .galleryWhite, idx: 1),
                        previewFamily: .systemSmall,
                        previewThumbOverride: bwNight,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 170, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("02 · 画廊展片 Medium · 正面翻页") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeGalleryEntry(face: .print, mount: .galleryWhite, idx: 0),
                        previewFamily: .systemMedium,
                        previewThumbOverride: bwPortrait,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("03 · 翻面 1 · 相纸背面暗房铅笔手记") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeGalleryEntry(face: .notes, mount: .galleryWhite, idx: 0),
                        previewFamily: .systemMedium,
                        previewThumbOverride: bwPortrait,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }

            // Row 2: Medium Solar Compass + 135 Sprocket Mount + StandBy Safelight Clock
            HStack(alignment: .top, spacing: 20) {
                qaTile("04 · 翻面 2 · 离线黑白光比罗盘") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeGalleryEntry(face: .compass, mount: .galleryWhite, idx: 0),
                        previewFamily: .systemMedium,
                        previewThumbOverride: bwPortrait,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("05 · Ag47+ 135 齿孔装裱 Medium") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeGalleryEntry(face: .print, mount: .perforated135, idx: 1),
                        previewFamily: .systemMedium,
                        previewThumbOverride: bwNight,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("06 · StandBy 暗房安全红灯时钟") {
                    Ag47GalleryFrameWidgetView(
                        entry: makeGalleryEntry(face: .print, mount: .galleryWhite, idx: 1),
                        previewFamily: .systemSmall,
                        previewShowsBackground: false,
                        previewThumbOverride: bwNight,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 170, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }

            // Row 3: Camera Deck Small + Medium Obsidian + Medium iOS 26 Liquid Glass Clear
            HStack(alignment: .top, spacing: 20) {
                qaTile("07 · 机身快捷拨盘 Small") {
                    Ag47CameraDeckWidgetView(
                        entry: deckEntry,
                        previewFamily: .systemSmall,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 170, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("08 · 机身快捷拨盘 Medium（曜石黑阳极氧化）") {
                    Ag47CameraDeckWidgetView(
                        entry: deckEntry,
                        previewFamily: .systemMedium,
                        previewApplyContainerBackground: true
                    )
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                qaTile("09 · 机身快捷拨盘 Medium（iOS 26 Liquid Glass Clear 态）") {
                    ZStack {
                        // Simulated textured monochrome wallpaper behind frosted glass widget
                        Image(uiImage: bwNight)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 364, height: 170)
                            .blur(radius: 16)
                            .overlay(Color.black.opacity(0.32))
                        Ag47CameraDeckWidgetView(
                            entry: deckEntry,
                            previewFamily: .systemMedium,
                            previewAccentedGlass: true,
                            previewApplyContainerBackground: true
                        )
                        .environment(\.colorScheme, .dark)
                        .frame(width: 364, height: 170)
                    }
                    .frame(width: 364, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                    )
                }
            }
        }
        .padding(32)
        .background(Color(red: 0.043, green: 0.047, blue: 0.055))
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: proofBoard)
        renderer.scale = 2.0
        guard let uiImage = renderer.uiImage, let pngData = uiImage.pngData() else {
            return XCTFail("Failed to render live SwiftUI widget QA proof sheet")
        }
        let outURL = URL(fileURLWithPath: "/tmp/ag47_v11_live_widgets_qa.png")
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
