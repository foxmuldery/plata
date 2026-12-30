import AVFoundation
import Combine
import ImageIO
import Metal
import MetalKit
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import PLATA

final class PlataEngineTests: XCTestCase {
    @MainActor
    func testLiveFrameStaysWithTopmostPreviewAndReturnsOnDetach() async throws {
        final class Preview: MTKView {
            var invalidations = 0
            override func setNeedsDisplay() {
                invalidations += 1
                super.setNeedsDisplay()
            }
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let camera = Preview()
        let peek = Preview()
        for preview in [camera, peek] {
            preview.isPaused = true
            preview.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
            preview.drawableSize = CGSize(width: 32, height: 32)
            window.addSubview(preview)
        }
        var pixel: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 8, 8, kCVPixelFormatType_32BGRA, nil, &pixel), kCVReturnSuccess)
        let buffer = try XCTUnwrap(pixel)
        let bridge = LiveFrameBridge()
        bridge.attach(camera)
        bridge.attach(peek)
        for _ in 0..<120 { bridge.attach(camera) }
        camera.invalidations = 0
        peek.invalidations = 0
        for _ in 0..<8 { bridge.publish(buffer) }
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(bridge.currentBufferAndFrame()?.1, 8)
        XCTAssertEqual(camera.invalidations, 0)
        XCTAssertEqual(peek.invalidations, 1)
        bridge.detach(peek)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(camera.invalidations, 1)
        XCTAssertEqual(peek.invalidations, 1)
        withExtendedLifetime(window) {}
    }

    func testShutterCannotEscapePresentationOrTransition() {
        for mask in 0..<32 {
            let route = CameraShutterRoute.resolve(active: mask & 1 != 0, frontmost: mask & 2 != 0,
                covered: mask & 4 != 0, switching: mask & 8 != 0, quick: mask & 16 != 0)
            XCTAssertEqual(route, mask == 3 ? .standard : mask == 19 ? .quick : .blocked, "mask \(mask)")
        }
    }

    @MainActor
    func testDisabledAndDismantledVolumeBridgeIgnorePendingEvents() {
        var count = 0
        let coordinator = VolumeShutterBridgeView.Coordinator { count += 1 }
        coordinator.fireIfEnabled()
        coordinator.isEnabled = false
        coordinator.fireIfEnabled()
        XCTAssertEqual(count, 1)
        coordinator.isEnabled = true
        coordinator.onShutterTrigger = { count += 10 }
        coordinator.fireIfEnabled()
        VolumeShutterBridgeView.dismantleUIView(UIView(), coordinator: coordinator)
        coordinator.fireIfEnabled()
        XCTAssertEqual(count, 11)
    }

    @MainActor
    func testHorizonSkipsIdlePublicationsButPreservesTiltFlatAndPocketDetection() {
        let horizon = HorizonLevelMonitor()
        var updates = 0
        let token = horizon.objectWillChange.sink { updates += 1 }
        defer { token.cancel() }
        for _ in 0..<120 { horizon.processGravity(x: 0, y: -1, z: 0) }
        XCTAssertEqual(updates, 1)
        XCTAssertTrue(horizon.isLevel)
        XCTAssertFalse(horizon.isFlatOrInactive)
        horizon.processGravity(x: .nan, y: 1, z: 0)
        horizon.processGravity(x: 1, y: 0, z: .infinity)
        XCTAssertEqual(updates, 1)
        horizon.processGravity(x: 0.5, y: -sqrt(0.75), z: 0)
        XCTAssertEqual(horizon.rollDegrees, 7.2, accuracy: 1e-6)
        XCTAssertFalse(horizon.isLevel)
        horizon.processGravity(x: 0, y: 1, z: 0)
        XCTAssertTrue(horizon.isPocketInverted)
        horizon.processGravity(x: 0, y: 0, z: 1)
        XCTAssertFalse(horizon.isPocketInverted)
        XCTAssertTrue(horizon.isFlatOrInactive)
        let flat = updates
        horizon.processGravity(x: 0, y: 0, z: -1)
        XCTAssertEqual(updates, flat)
        for _ in 0..<30 { horizon.processGravity(x: 1, y: 0, z: 0) }
        XCTAssertTrue(horizon.isLevel)
        XCTAssertFalse(horizon.isFlatOrInactive)
    }

    func testContactSheetHasATemporaryPageWithoutSkippingTheLatestNegative() {
        typealias Selection = DarkroomNegativeSelection
        let page = Selection.ContactPage(file: URL(fileURLWithPath: "/roll/frame_full.jpg"),
                                         capturedAt: Date(), stockID: "street_400",
                                         filter: .off, format: .threeFour)
        let latest = DarkroomNegative(id: "latest", createdAt: Date(), filename: "latest.jpg",
                                      capturedStockId: "mono", capturedFilter: .off, capturedFormat: .threeFour)
        let vault = [latest]
        let pages = page.pages(with: vault)
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(Selection.index(of: page.negative.id, in: pages), 0)
        XCTAssertEqual(pages[Selection.destination(activeIndex: 0, pending: nil, delta: 1, in: pages)], latest)
        XCTAssertEqual(pages[Selection.destination(activeIndex: 1, pending: nil, delta: -1, in: pages)], page.negative)
        XCTAssertEqual(page.pages(with: []), [page.negative])
        XCTAssertEqual(vault, [latest])
    }

    func testRapidNavigationResolvesPendingIDWhenVaultReorders() {
        let frames = (0..<5).map {
            DarkroomNegative(id: "shot\($0)", createdAt: Date(), filename: "\($0).jpg",
                             capturedStockId: "street_400", capturedFilter: .off, capturedFormat: .threeFour)
        }
        typealias Selection = DarkroomNegativeSelection
        let step = Selection.Step(target: frames[2], direction: 1)
        XCTAssertEqual(Selection.destination(activeIndex: 0, pending: step, delta: 1, in: frames), 3)
        XCTAssertEqual(Selection.destination(activeIndex: 0, pending: step, delta: -1, in: frames), 1)
        let updated = [frames[4]] + frames.dropLast()
        XCTAssertEqual(Selection.destination(activeIndex: 1, pending: step, delta: 1, in: updated), 4)
        XCTAssertEqual(Selection.destination(activeIndex: 0, pending: step, delta: 1, in: [frames[0], frames[1]]), 1)
        XCTAssertEqual(Selection.destination(activeIndex: 0, pending: nil, delta: -1, in: frames), -1)
    }

    @MainActor
    func testBackgroundNegativeSelectionKeepsOriginalAndRejectsCancelledOrMissingFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = NegativeVault(vaultDirectory: directory)
        let source = cameraTestImage()
        let saved = try XCTUnwrap(vault.saveNegative(image: source, stockId: "street_400", filter: .off, format: .threeFour))
        let cache = NegativeNavigationCache()
        let textures = SourceTextureCache()
        let request = NegativeNavigationCache.Request(file: vault.imageFileURL(for: saved), previewEdge: 160)
        let file = await vault.original(for: saved)
        let image = await cache.loadSelection(request, into: textures)
        XCTAssertEqual(file?.cgImage?.width, source.cgImage?.width)
        XCTAssertEqual(image?.cgImage?.height, source.cgImage?.height)
        let task = Task { @MainActor in await cache.loadSelection(request, into: textures) }
        task.cancel()
        let cancelled = await task.value
        XCTAssertNil(cancelled)
        try FileManager.default.removeItem(at: request.file)
        let missing = await cache.loadSelection(request, into: textures)
        XCTAssertNil(missing)
    }

    func testQuickSnapOverlapsOnlyAfterDurabilityAndNeverExceedsTwoSlots() {
        var gate = QuickSnapCaptureGate()
        XCTAssertTrue(gate.begin(1, tier: .flagship))
        XCTAssertFalse(gate.begin(2, tier: .flagship))
        gate.didCommitNegative(1)
        XCTAssertTrue(gate.canStart(tier: .balanced))
        XCTAssertFalse(gate.canStart(tier: .classic))
        XCTAssertTrue(gate.begin(2, tier: .flagship))
        gate.didCommitNegative(2)
        XCTAssertFalse(gate.begin(3, tier: .flagship))
        gate.finish(1)
        XCTAssertTrue(gate.begin(3, tier: .flagship))
        gate.finish(2)
        XCTAssertEqual(gate.pendingNegative, 3)
        XCTAssertFalse(gate.canStart(tier: .flagship))
        gate.finish(3)
        XCTAssertTrue(gate.outstanding.isEmpty)
    }

    func testQuickSnapFailedExposureAndStaleCompletionNeverUnlockNextCapture() {
        var gate = QuickSnapCaptureGate()
        XCTAssertTrue(gate.begin(7, tier: .balanced))
        gate.finish(7) // Failed sensor or failed vault plus completed fallback.
        XCTAssertTrue(gate.begin(8, tier: .balanced))
        gate.didCommitNegative(7)
        gate.finish(7)
        XCTAssertFalse(gate.canStart(tier: .balanced))
        gate.didCommitNegative(8)
        XCTAssertFalse(gate.begin(8, tier: .balanced))
        XCTAssertTrue(gate.canStart(tier: .balanced))
        gate.finish(8)
        XCTAssertTrue(gate.canStart(tier: .classic))
    }

    private func cameraTestImage(width: Int = 640, height: Int = 480) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: CGFloat(width), height: CGFloat(height))).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        }
    }

    private func cameraTestJPEG(_ image: UIImage, properties: [CFString: Any] = [:]) throws -> Data {
        let output = NSMutableData()
        let cgImage = try XCTUnwrap(image.cgImage)
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    func testCameraMiniThumbnailAppliesExifRotationAndRejectsInvalidFiles() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let jpeg = try cameraTestJPEG(cameraTestImage(), properties: [kCGImagePropertyOrientation: 6])
        try jpeg.write(to: url)
        let mini = try XCTUnwrap(CameraMiniThumbnail.makeFastMiniThumb(fileAt: url, maxEdge: 220))
        XCTAssertEqual(mini.imageOrientation, .up)
        XCTAssertEqual(mini.size, CGSize(width: 165, height: 220))
        try Data([0xff, 0xd8]).write(to: url)
        XCTAssertNil(CameraMiniThumbnail.makeFastMiniThumb(fileAt: url, maxEdge: 220))
    }

    func testCameraJPEGVaultPayloadAcceptsNormalExifAndOrientations() throws {
        let image = cameraTestImage()
        let jpeg = try cameraTestJPEG(image, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:15 12:34:56",
                kCGImagePropertyExifExposureTime: 1.0 / 125.0,
                kCGImagePropertyExifFNumber: 1.8
            ]
        ])

        let payload = try XCTUnwrap(CameraJPEGVaultPayload(validating: jpeg))
        let decoded = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(payload.pixelWidth, image.cgImage?.width)
        XCTAssertEqual(payload.pixelHeight, image.cgImage?.height)
        XCTAssertEqual(payload.exifOrientation, 6)
        XCTAssertEqual(decoded.imageOrientation, .right)
        XCTAssertTrue(payload.matchesDecodedImage(decoded))
        XCTAssertFalse(payload.matchesDecodedImage(cameraTestImage(width: 320, height: 240)))
    }

    func testCameraJPEGVaultPayloadRejectsWrongFormatMalformedDimensionsAndPrivateMetadata() throws {
        let image = cameraTestImage()
        let cleanJPEG = try cameraTestJPEG(image)
        let png = try XCTUnwrap(image.pngData())
        XCTAssertNil(CameraJPEGVaultPayload(validating: png), "The actual ImageIO container must be JPEG")
        XCTAssertNil(CameraJPEGVaultPayload(validating: Data(cleanJPEG.dropLast(2))), "A JPEG without EOI is incomplete")

        // ImageIO normalizes an out-of-range orientation to 1 during encoding.
        // Exercise the parser directly so this test actually presents malformed values.
        XCTAssertNil(CameraJPEGVaultPayload.validatedOrientation(9))
        XCTAssertNil(CameraJPEGVaultPayload.validatedOrientation(0))
        XCTAssertNil(CameraJPEGVaultPayload.validatedOrientation("invalid"))
        XCTAssertEqual(CameraJPEGVaultPayload.validatedOrientation(nil), 1)

        let privateMetadataCases: [[CFString: Any]] = [
            [kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.3317,
                kCGImagePropertyGPSLongitude: -122.0301
            ]],
            [kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "private note"]],
            [kCGImagePropertyExifDictionary: [kCGImagePropertyExifBodySerialNumber: "body-serial"]],
            [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "Photographer"]],
            [kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "Cupertino"]]
        ]
        for metadata in privateMetadataCases {
            let jpeg = try cameraTestJPEG(image, properties: metadata)
            XCTAssertNil(CameraJPEGVaultPayload(validating: jpeg), "Private metadata must use the sanitized UIImage fallback")
        }
    }

    @MainActor
    func testNegativeVaultReusesValidatedCameraJPEGBytesAndKeepsAtomicIndex() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let image = cameraTestImage()
        let cameraJPEG = try cameraTestJPEG(image, properties: [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:15 12:34:56",
                kCGImagePropertyExifExposureTime: 1.0 / 125.0
            ]
        ])
        let payload = try XCTUnwrap(CameraJPEGVaultPayload(validating: cameraJPEG))
        let vault = NegativeVault(vaultDirectory: directory)
        let savedResult = await vault.saveNegativeAsync(
            image: image,
            stockId: "street_400",
            filter: .off,
            format: .threeFour,
            cameraJPEG: payload
        )
        let saved = try XCTUnwrap(savedResult)

        XCTAssertEqual(try Data(contentsOf: vault.imageFileURL(for: saved)), cameraJPEG, "Eligible camera JPEG bytes should be stored unchanged")
        let indexURL = directory.appendingPathComponent("index.json")
        XCTAssertFalse(try Data(contentsOf: indexURL).isEmpty, "The existing index is committed after the atomic image write")

        let reopened = NegativeVault(vaultDirectory: directory)
        XCTAssertEqual(reopened.healthState, .healthy)
        XCTAssertEqual(reopened.latestNegative, saved)
        XCTAssertEqual(reopened.loadImage(for: saved)?.cgImage?.width, image.cgImage?.width)

        let other = cameraTestImage(width: 320, height: 240)
        let differentSize = await reopened.saveNegativeAsync(
            image: other, stockId: "street_400", filter: .off, format: .threeFour, cameraJPEG: payload
        )
        let different = try XCTUnwrap(differentSize)
        XCTAssertEqual(reopened.loadImage(for: different)?.cgImage?.width, other.cgImage?.width)
        let raw = CapturedNegativeBundle(negativeImage: image, rawDNGData: Data([1]),
                                         usedRawPipeline: true, pipelineTag: "RAW", cameraJPEG: payload)
        XCTAssertNil(raw.cameraJPEG)

        // No validated payload keeps the existing UIImage JPEG encoder as the failure fallback.
        let fallbackResult = await reopened.saveNegativeAsync(
            image: image,
            stockId: "street_400",
            filter: .off,
            format: .threeFour
        )
        let fallback = try XCTUnwrap(fallbackResult)
        let fallbackData = try Data(contentsOf: reopened.imageFileURL(for: fallback))
        XCTAssertEqual(CGImageSourceGetType(try XCTUnwrap(CGImageSourceCreateWithData(fallbackData as CFData, nil))) as String?, UTType.jpeg.identifier)
    }

    @MainActor
    func testQuickSnapDurableCountIsolatedCappedAtomicallyResetAndRestored() throws {
        let suite = "ag47-tests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = QuickSnapStore(defaults: defaults)
        store.mutate { state in
            state.recordDurableCapture(quickSnap: false, id: "professional")
            XCTAssertEqual(state.unreviewedQuickSnapCount, 0)
            for i in 0..<104 { state.recordDurableCapture(quickSnap: true, id: "quick-" + String(i)) }
            state.shutterCapInstalled = false
            state.lastRearFocal = 50
        }
        let reloaded = QuickSnapStore(defaults: defaults)
        XCTAssertEqual(reloaded.state.unreviewedQuickSnapCount, 99)
        XCTAssertEqual(reloaded.state.totalShutterCount, 105)
        XCTAssertEqual(reloaded.state.lastQuickSnapID, "quick-103")
        XCTAssertEqual(reloaded.serial, store.serial)
        reloaded.mutate { $0.openLatest() }
        let reviewed = QuickSnapStore(defaults: defaults).state
        XCTAssertEqual(reviewed.unreviewedQuickSnapCount, 0)
        XCTAssertEqual(reviewed.totalShutterCount, 105)
        XCTAssertEqual(reviewed.lastQuickSnapID, "quick-103")
        XCTAssertEqual(reviewed.lastRearFocal, 50)
        XCTAssertFalse(reviewed.shutterCapInstalled)
    }

    func testQuickSnapShutterOnlyFiresBelowTenAndTwistAccumulatesArcTravel() {
        var tap = QuickSnapShutterGesture()
        XCTAssertTrue(tap.release(translation: .init(width: 9.99, height: 0)).fire)
        var canceled = QuickSnapShutterGesture()
        XCTAssertEqual(canceled.update(translation: .init(width: 11, height: 0)).ticks, 1)
        XCTAssertFalse(canceled.release(translation: .zero).fire)
        var boundary = QuickSnapShutterGesture()
        XCTAssertFalse(boundary.update(translation: .init(width: 259.99, height: 0)).toggleCap)
        XCTAssertTrue(boundary.update(translation: .init(width: 260, height: 0)).toggleCap)
        XCTAssertFalse(boundary.release(translation: .init(width: 280, height: 0)).toggleCap)
        // Multi-stroke persistence across thumb twists (~2.8 turns total)
        var stroke1 = QuickSnapShutterGesture()
        XCTAssertFalse(stroke1.update(translation: .init(width: 130, height: 0)).toggleCap)
        var stroke2 = QuickSnapShutterGesture(carriedTravel: stroke1.travel)
        XCTAssertFalse(stroke2.update(translation: .init(width: 120, height: 0)).toggleCap)
        XCTAssertTrue(stroke2.update(translation: .init(width: 120, height: 15)).toggleCap)
        XCTAssertFalse(stroke2.release(translation: .zero).fire)

        // 26mm + 52mm 2x device (e.g. XS Max): stays 5-stop, 24->26 native, 28 stays 28 (zero collision!), 50->52 native
        // 26mm/52mm device (e.g. XS Max): universal 5-slot rail [👤 | 26 · 35 · 50 · 75]
        let native52 = [
            AdaptiveFocalStop(id: "native_13", mm: 13, zoomFactor: 1.0, lensTag: "0.5×", isNativeOptical: true),
            AdaptiveFocalStop(id: "native_26", mm: 26, zoomFactor: 2.0, lensTag: "1×", isNativeOptical: true),
            AdaptiveFocalStop(id: "native_52", mm: 52, zoomFactor: 4.0, lensTag: "2×", isNativeOptical: true)
        ]
        let classic52 = native52 + [
            AdaptiveFocalStop(id: "classic_35", mm: 35, zoomFactor: 2.69, lensTag: "1.3×", isNativeOptical: false)
        ]
        XCTAssertEqual(CameraSessionManager.detectWideMainMM(nativeStops: native52), 26)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 26, nativeStops: native52, classicStops: classic52)?.mm, 26)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 35, nativeStops: native52, classicStops: classic52)?.mm, 35)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 50, nativeStops: native52, classicStops: classic52)?.mm, 52)
        // Non-telephoto device retains true 75mm stop (synthesized zoom from 26mm main, never falls back to 52mm)
        let crop75 = CameraSessionManager.resolveQuickSnapRearStop(targetMM: 75, nativeStops: native52, classicStops: classic52)
        XCTAssertEqual(crop75?.mm, 75)
        XCTAssertEqual(Double(crop75?.zoomFactor ?? 0), 2.0 * (75.0 / 26.0), accuracy: 0.02)

        // 24mm + 72mm 3× telephoto device (e.g. Fold 8 / S22U / iPhone 15 Pro): [👤 | 24 · 35 · 50 · 75] where 75 snaps to 72mm 3× native!
        let native72 = [
            AdaptiveFocalStop(id: "native_14", mm: 14, zoomFactor: 0.5, lensTag: "0.5×", isNativeOptical: true),
            AdaptiveFocalStop(id: "native_24", mm: 24, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true),
            AdaptiveFocalStop(id: "native_72", mm: 72, zoomFactor: 3.0, lensTag: "3×", isNativeOptical: true)
        ]
        let classic72 = native72 + [
            AdaptiveFocalStop(id: "classic_35", mm: 35, zoomFactor: 1.46, lensTag: "1.5×", isNativeOptical: false),
            AdaptiveFocalStop(id: "classic_50", mm: 50, zoomFactor: 2.08, lensTag: "2.1×", isNativeOptical: false)
        ]
        XCTAssertEqual(CameraSessionManager.detectWideMainMM(nativeStops: native72), 24)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 24, nativeStops: native72, classicStops: classic72)?.mm, 24)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 35, nativeStops: native72, classicStops: classic72)?.mm, 35)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 50, nativeStops: native72, classicStops: classic72)?.mm, 50)
        XCTAssertEqual(CameraSessionManager.resolveQuickSnapRearStop(targetMM: 75, nativeStops: native72, classicStops: classic72)?.mm, 72)

        // Universal 5-slot selection state + legacy 28mm migration -> native wide main
        let teleSel = QuickSnapFocalSelection(isFront: false, lastRear: 75, wideMainMM: 24)
        XCTAssertEqual(teleSel.slotCount, 5)
        XCTAssertEqual(teleSel.detent, 4)
        XCTAssertEqual(teleSel.rearTarget, 75)
        let migrated28 = QuickSnapFocalSelection(isFront: false, lastRear: 28, wideMainMM: 26)
        XCTAssertEqual(migrated28.detent, 1)
        XCTAssertEqual(migrated28.rearTarget, 26)
    }

    func testQuickSnapLensRailAndDoubleTapShareTheLastRearDetent() {
        var lens = QuickSnapFocalSelection(isFront: false, lastRear: -1, wideMainMM: 24)
        XCTAssertEqual(lens.detent, 2)
        lens.select(3)
        XCTAssertEqual(lens.rearTarget, 50)
        lens.select(0)
        XCTAssertTrue(lens.isFront)
        XCTAssertNil(lens.rearTarget)
        lens.flip()
        XCTAssertEqual(lens.detent, 3)
        lens.flip()
        XCTAssertEqual(lens.detent, 0)
        lens.select(4)
        XCTAssertFalse(lens.isFront)
        XCTAssertEqual(lens.rearTarget, 75)
        lens.select(1)
        XCTAssertEqual(lens.rearTarget, 24)
    }

    @MainActor
    func testCoatedViewfinderWearNightGainAndHorizonHysteresis() {
        XCTAssertEqual(OpticalCoatedViewfinderOverlay.wearFraction(299), 0)
        XCTAssertEqual(OpticalCoatedViewfinderOverlay.wearFraction(1_650), 0.5)
        XCTAssertEqual(OpticalCoatedViewfinderOverlay.wearFraction(4_000), 1)
        XCTAssertEqual(OpticalCoatedViewfinderOverlay.glassGain(0), 0.5)
        XCTAssertEqual(OpticalCoatedViewfinderOverlay.glassGain(8), 1)
        var level = QuickSnapOpticalLevel()
        XCTAssertFalse(level.update(roll: 0.41))
        XCTAssertTrue(level.update(roll: 0.4))
        XCTAssertFalse(level.update(roll: 0.8))
        XCTAssertFalse(level.update(roll: 0))
        XCTAssertFalse(level.update(roll: 1.2))
        XCTAssertTrue(level.update(roll: 0))
        XCTAssertFalse(level.update(roll: nil))
    }

    @MainActor
    func testRollWriteFailureAndLateFrameDoNotAdvanceCounter() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let store = SuperSnapRollStore(directory: root)
        let stock = try XCTUnwrap(FilmStock.builtInStocks.first)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { ctx in
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let folder = root.appendingPathComponent("SuperSnapRolls")
        let index = folder.appendingPathComponent("rolls_manifest_v1.json")
        let first = store.activeRoll.id
        func record() async -> Bool {
            await store.appendShot(image: image, stock: stock, filter: .off, focusStop: .inf,
                shutterLabel: "1/15", iso: 400, evBias: 0, rollDegrees: 0, isBlurWarning: true,
                expectedRoll: first) != nil
        }
        try fm.createDirectory(at: index, withIntermediateDirectories: true)
        let failed = await record()
        XCTAssertFalse(failed)
        XCTAssertTrue(store.activeRoll.frames.isEmpty)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path), [index.lastPathComponent])
        try fm.removeItem(at: index)
        for _ in 0..<24 {
            let written = await record()
            XCTAssertTrue(written)
        }
        let late = await record()
        XCTAssertFalse(late)
        let reopened = SuperSnapRollStore(directory: root)
        XCTAssertTrue(reopened.activeRoll.frames.isEmpty)
        XCTAssertEqual(reopened.developedRolls.first?.frames.count, 24)
        XCTAssertEqual(reopened.developedRolls.first?.frames.last?.isBlurWarning, true)
    }


    @MainActor
    func testContactSheetMarkReusesProxyAndDoesNotPublishActiveRoll() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SuperSnapRollStore(directory: root)
        let stock = try XCTUnwrap(FilmStock.builtInStocks.first)
        let result = await store.appendShot(image: cameraTestImage(), stock: stock, filter: .off,
            focusStop: .inf, shutterLabel: "1/500", iso: 400, evBias: 0, rollDegrees: 0, isBlurWarning: false)
        let frame = try XCTUnwrap(result?.frame)
        let roll = try XCTUnwrap(store.developActiveRoll(nextStock: stock, nextFilter: .off))
        var changes = 0
        let subscription = store.$activeRoll.dropFirst().sink { _ in changes += 1 }
        defer { subscription.cancel() }
        let cache = ContactSheetThumbnails()
        let first = await cache.image(for: frame, in: store)
        XCTAssertNotNil(first)
        XCTAssertTrue(store.updateMark(rollId: roll.id, frameId: frame.id, mark: .keeper))
        let marked = try XCTUnwrap(store.roll(by: roll.id)?.frames.first)
        XCTAssertEqual(marked.mark, .keeper)
        XCTAssertEqual(changes, 0)
        let next = await cache.image(for: marked, in: store)
        XCTAssertTrue(first === next)
        let loupe = await cache.loupe(for: marked, in: store, shortEdge: 160)
        let original = await cache.original(for: marked, in: store)
        let preview = try XCTUnwrap(loupe?.cgImage)
        let full = try XCTUnwrap(original?.cgImage)
        XCTAssertLessThanOrEqual(min(preview.width, preview.height), 161)
        XCTAssertGreaterThan(full.width, preview.width)
        try FileManager.default.removeItem(at: root.appendingPathComponent("SuperSnapRolls").appendingPathComponent(frame.thumbFileName))
        let fallback = await ContactSheetThumbnails().image(for: frame, in: store)
        let cg = try XCTUnwrap(fallback?.cgImage)
        XCTAssertLessThanOrEqual(max(cg.width, cg.height), 512)
        XCTAssertEqual(SuperSnapRollStore(directory: root).roll(by: roll.id)?.frames.first?.mark, .keeper)
    }

    func testOpticalColorFilterWeightsSumToOne() {
        for filter in OpticalColorFilter.allCases {
            let w = filter.channelWeights
            let sum = w.x + w.y + w.z
            XCTAssertEqual(sum, 1.0, accuracy: 0.001, "Filter \(filter.rawValue) weights must sum to 1.0")
        }
    }

    func testBuiltInStocksCoverFineToGrittyRangeAndSpectralSumToOne() {
        let stocks = FilmStock.builtInStocks
        XCTAssertEqual(stocks.count, 8)
        XCTAssertEqual(OpticalColorFilter.allCases.count, 7)
        XCTAssertTrue(OpticalColorFilter.bm.isBlackMist)
        XCTAssertTrue(OpticalColorFilter.st.isStarFilter)
        for stock in stocks {
            let w = stock.params.filmWeights
            XCTAssertEqual(w.x + w.y + w.z, 1.0, accuracy: 0.001, "Stock \(stock.code) spectral weights must sum to 1.0")
            XCTAssertEqual(stock.params.defaultFilter, .off, "Stock \(stock.code) must default to UV/OFF with zero pre-baked color filter")
        }
        guard let monoM = stocks.first(where: { $0.id == "mono_m" }),
              let streetHC = stocks.first(where: { $0.id == "street_hc" }),
              let instant600 = stocks.first(where: { $0.id == "instant_600" }),
              let frost100 = stocks.first(where: { $0.id == "frost_100" }),
              let street400 = stocks.first(where: { $0.id == "street_400" }),
              let cine250 = stocks.first(where: { $0.id == "cine_250" }),
              let grit3200 = stocks.first(where: { $0.id == "grit_3200" }),
              let infra400 = stocks.first(where: { $0.id == "infra_400" }) else {
            return XCTFail("Missing one or more of the 8 curated Ag47 master stocks")
        }
        // Grain progression from clean MONO 125 to pushed GRIT 3200
        XCTAssertLessThan(monoM.params.grainStrength, grit3200.params.grainStrength)
        XCTAssertLessThan(monoM.params.grainSize, grit3200.params.grainSize)
        // HI-CON 400: crushed blacks, zero halation, heavy optical vignette, full-range grain
        XCTAssertEqual(streetHC.params.blackFloor, 0.0, accuracy: 0.001)
        XCTAssertEqual(streetHC.params.halationGlow, 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(streetHC.params.vignetteStrength, 1.0)
        XCTAssertEqual(streetHC.params.grainLumaMode, .fullRange)
        // INSTANT 640: lifted milky black floor & aged warm-cream paper tint
        XCTAssertGreaterThan(instant600.params.blackFloor, 0.07)
        XCTAssertEqual(instant600.params.baseTint, .polaroidWarmCream)
        // FROST 100: shadow-weighted grain & cool-silver tint
        XCTAssertEqual(frost100.params.grainLumaMode, .shadowWeighted)
        XCTAssertEqual(frost100.params.baseTint, .coolSilverFrost)
        // STREET 400: classic high-blue documentary negative; CINE 250: selenium deep shadows
        XCTAssertGreaterThan(street400.params.filmWeightB, 0.40)
        XCTAssertEqual(cine250.params.toning, .selenium)
        // GRIT 3200: lifted smoky fog + full-range clumped grain
        XCTAssertGreaterThan(grit3200.params.blackFloor, 0.035)
        XCTAssertEqual(grit3200.params.grainLumaMode, .fullRange)
        // INFRA 400: dedicated 720nm infrared silver emulsion (spectralProfileIndex == -2, ethereal halation)
        XCTAssertEqual(infra400.params.spectralProfileIndex, -2)
        XCTAssertEqual(infra400.params.filmWeightB, 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(infra400.params.halationGlow, 0.35)
        // Legacy retired stocks remain losslessly decodable & gracefully migrate active selection
        XCTAssertNotNil(FilmStock.findByIdIncludingLegacy("pan_50"))
        XCTAssertNotNil(FilmStock.findByIdIncludingLegacy("ortho_100"))
        XCTAssertNotNil(FilmStock.findByIdIncludingLegacy("noir_1600"))
        XCTAssertEqual(FilmStock.migratedActiveStockId(for: "noir_1600"), "street_hc")
        XCTAssertEqual(FilmStock.migratedActiveStockId(for: "pan_50"), "frost_100")
    }

    func testStylizedEmulsionArchetypesDeliverDistinctTonalSpectralAndSubstrateSeparation() throws {
        let stocks = FilmStock.builtInStocks
        let street = try XCTUnwrap(stocks.first { $0.id == "street_400" })
        XCTAssertEqual(street.params.baseTint, .neutral)
        XCTAssertEqual(street.params.toning, .silver)
        XCTAssertEqual(Set(stocks.map { $0.params.baseTint }).count, 8)
        XCTAssertEqual(StockBaseTint.allCases.map(\.rawValue), Array(0...8))
        for tint in StockBaseTint.allCases {
            XCTAssertEqual(try JSONDecoder().decode(StockBaseTint.self, from: JSONEncoder().encode(tint)), tint)
        }
        XCTAssertEqual(try JSONDecoder().decode(StockBaseTint.self, from: Data("42".utf8)), .neutral)
        for stock in stocks {
            for filter in OpticalColorFilter.allCases {
                XCTAssertFalse(stock.params.triggersOpticalBlock(with: filter, softGainCeiling: 12),
                               "\(stock.code) x \(filter.rawValue)")
            }
        }
        func params(_ id: String) throws -> DarkroomRecipeParams {
            try XCTUnwrap(stocks.first { $0.id == id }).params
        }
        let frost = try params("frost_100"), mono = try params("mono_m")
        let instant = try params("instant_600"), cine = try params("cine_250")
        XCTAssertEqual(frost.filmWeights, SIMD3<Float>(0.125, 0.495, 0.380))
        XCTAssertEqual(mono.filmWeights, SIMD3<Float>(0.420, 0.360, 0.220))
        XCTAssertEqual(1 / frost.opticalTransmission(with: .r25), 11.4416, accuracy: 0.002)
        XCTAssertGreaterThan(SensitometryMath.evalHDCurve(linearExposure: 0.18, params: frost), 0.51)
        XCTAssertLessThan(try SensitometryMath.evalHDCurve(linearExposure: 0.18, params: params("street_hc")), 0.36)
        XCTAssertLessThan(SensitometryMath.evalHDCurve(linearExposure: 1.44, params: cine), 0.86)
        XCTAssertGreaterThan(SensitometryMath.evalHDCurve(linearExposure: 0.01125, params: instant), 0.11)
        for id in ["instant_600", "cine_250", "grit_3200", "infra_400"] {
            XCTAssertGreaterThanOrEqual(try params(id).halationGlow, 0.50)
        }
        for y: Float in [0.12, 0.47, 0.81] {
            let neutral = SensitometryMath.applyPaperToning(ySRGB: y, toning: street.params.toning)
            XCTAssertEqual(neutral.x, neutral.y)
            XCTAssertEqual(neutral.y, neutral.z)
        }
        let film = OpticalColorFilter.off.emulsionOptics(params: instant)
        let mist = OpticalColorFilter.bm.emulsionOptics(params: instant)
        XCTAssertLessThan(mist.acutance, film.acutance)
        XCTAssertEqual(mist.acutance, -0.36, accuracy: 0.00001)
        XCTAssertEqual(mist.glow, 1.8972, accuracy: 0.00001)
        XCTAssertEqual(OpticalColorFilter.st.emulsionOptics(params: instant).threshold, 0.68, accuracy: 0.00001)
    }

    @MainActor
    func testInfraredDaylightFoliageRanksR25AboveUVAboveG11InMetal() throws {
        let stock = try XCTUnwrap(FilmStock.builtInStocks.first { $0.id == "infra_400" })
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let color = UIColor(red: 52.0 / 255, green: 148.0 / 255, blue: 42.0 / 255, alpha: 1)
        let leaf = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image {
            color.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        }
        func render(_ filter: OpticalColorFilter) throws -> Double {
            let result = try XCTUnwrap(MonochromeEngine.shared.renderFinalPrint(
                source: leaf, format: .square, config: MonochromeRenderConfig(params: stock.params, filter: filter), longEdge: 128))
            let image = try XCTUnwrap(result.cgImage)
            let patch = try XCTUnwrap(image.cropping(to: CGRect(x: 48, y: 48, width: 32, height: 32)))
            var pixel = [UInt8](repeating: 0, count: 4)
            try pixel.withUnsafeMutableBytes { raw in
                let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
                let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: 1, height: 1,
                    bitsPerComponent: 8, bytesPerRow: 4, space: srgb,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.interpolationQuality = .high
                context.draw(patch, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return 0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])
        }
        let red = try render(.r25), uv = try render(.off), green = try render(.g11)
        print(String(format: "INFRA 400 leaf Metal sRGB8: R25 %.3f > UV %.3f > G11 %.3f", red, uv, green))
        XCTAssertGreaterThan(red, uv)
        XCTAssertGreaterThan(uv, green)
    }

    func testLogRichardsHDCurveMatchesZoneCalibrationTable() {
        // Verify Zone I (-4EV), Zone III (-2EV), Zone V (0EV), Zone VIII (+3EV) monotonicity on all 7 curated stocks
        // and exact historical sensitometry on legacy retired reference emulsions
        let z1 = Float(0.18 * pow(2.0, -4.0))
        let z3 = Float(0.18 * pow(2.0, -2.0))
        let z5 = Float(0.18)
        let z8 = Float(0.18 * pow(2.0, 3.0))

        for stock in FilmStock.builtInStocks {
            let v1 = SensitometryMath.evalHDCurve(linearExposure: z1, params: stock.params)
            let v3 = SensitometryMath.evalHDCurve(linearExposure: z3, params: stock.params)
            let v5 = SensitometryMath.evalHDCurve(linearExposure: z5, params: stock.params)
            let v8 = SensitometryMath.evalHDCurve(linearExposure: z8, params: stock.params)
            XCTAssertTrue(v1 < v3 && v3 < v5 && v5 < v8, "\(stock.code) H&D curve must be strictly monotonic")
            XCTAssertGreaterThanOrEqual(v1, stock.params.blackFloor - 0.001, "\(stock.code) Z1 floor")
            XCTAssertLessThanOrEqual(v8, stock.params.whiteCeil + 0.001, "\(stock.code) Z8 ceiling")
        }

        let legacyExpected: [String: (Float, Float, Float, Float)] = [
            "pan_50":    (0.021, 0.104, 0.467, 0.965),
            "ortho_100": (0.035, 0.131, 0.471, 0.945),
            "noir_1600": (0.004, 0.037, 0.367, 0.935)
        ]

        for (id, exp) in legacyExpected {
            guard let stock = FilmStock.findByIdIncludingLegacy(id) else {
                XCTFail("Missing legacy stock \(id)")
                continue
            }
            XCTAssertEqual(SensitometryMath.evalHDCurve(linearExposure: z1, params: stock.params), exp.0, accuracy: 0.002, "\(stock.code) Z1")
            XCTAssertEqual(SensitometryMath.evalHDCurve(linearExposure: z3, params: stock.params), exp.1, accuracy: 0.002, "\(stock.code) Z3")
            XCTAssertEqual(SensitometryMath.evalHDCurve(linearExposure: z5, params: stock.params), exp.2, accuracy: 0.002, "\(stock.code) Z5")
            XCTAssertEqual(SensitometryMath.evalHDCurve(linearExposure: z8, params: stock.params), exp.3, accuracy: 0.002, "\(stock.code) Z8")
        }
    }

    func testOrthoRedFilterCollisionSoftGainCeilingAndDisplayP3Safety() {
        guard let ortho = FilmStock.findByIdIncludingLegacy("ortho_100"),
              let street = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) else {
            return XCTFail("Missing ortho_100 or street_400")
        }

        // ORTHO 100 x R25 triggers optical block (>12x gain required); normal combos do NOT
        XCTAssertTrue(ortho.params.triggersOpticalBlock(with: .r25))
        XCTAssertFalse(ortho.params.triggersOpticalBlock(with: .y2))
        XCTAssertFalse(ortho.params.triggersOpticalBlock(with: .o2))
        XCTAssertFalse(street.params.triggersOpticalBlock(with: .r25))

        // Neutral gray (0.18) through ORTHO x R25 with 12x soft ceiling yields ~0.18 * (12 * 0.015) = 0.0324 (-2.47 EV)
        let orthoRedOut = SensitometryMath.mixSpectralWithFilter(
            linearRGB: SIMD3<Float>(0.18, 0.18, 0.18),
            filmWeights: ortho.params.filmWeights,
            filterTrans: OpticalColorFilter.r25.linearTransmission,
            maxAutoGain: 12.0
        )
        XCTAssertEqual(orthoRedOut, 0.0324, accuracy: 0.001)

        // Saturated Display P3 pure green (0,1,0) and pure red (1,0,0) must NEVER produce negative energy
        let p3GreenSafe = SensitometryMath.displayP3ToLinearSRGBSafe(SIMD3<Float>(0, 1, 0))
        let p3RedSafe   = SensitometryMath.displayP3ToLinearSRGBSafe(SIMD3<Float>(1, 0, 0))
        XCTAssertGreaterThanOrEqual(p3GreenSafe.x, 0.0)
        XCTAssertGreaterThanOrEqual(p3RedSafe.y, 0.0)
        XCTAssertEqual(p3RedSafe.x, 1)
        XCTAssertEqual(p3GreenSafe.y, 1)

        let greenThroughR25 = SensitometryMath.mixSpectralWithFilter(
            linearRGB: p3GreenSafe,
            filmWeights: street.params.filmWeights,
            filterTrans: OpticalColorFilter.r25.linearTransmission
        )
        let redThroughOrtho = SensitometryMath.mixSpectralWithFilter(
            linearRGB: p3RedSafe,
            filmWeights: ortho.params.filmWeights,
            filterTrans: OpticalColorFilter.off.linearTransmission
        )
        XCTAssertGreaterThan(greenThroughR25, 0.0)
        XCTAssertGreaterThan(redThroughOrtho, 0.0)
    }

    func testPaperToningSeleniumDmaxBoostAndWarmBarytaRestraint() {
        let shadowSilver   = SensitometryMath.applyPaperToning(ySRGB: 0.18, toning: .silver)
        let shadowSelenium = SensitometryMath.applyPaperToning(ySRGB: 0.18, toning: .selenium)
        let shadowWarm     = SensitometryMath.applyPaperToning(ySRGB: 0.18, toning: .warm)

        // Selenium deepens deep shadow density relative to neutral silver while tilting subtly cool-plum
        let silverLum   = 0.2126 * shadowSilver.x + 0.7152 * shadowSilver.y + 0.0722 * shadowSilver.z
        let seleniumLum = 0.2126 * shadowSelenium.x + 0.7152 * shadowSelenium.y + 0.0722 * shadowSelenium.z
        XCTAssertLessThan(seleniumLum, silverLum)
        XCTAssertGreaterThan(shadowSelenium.z, shadowSelenium.y)

        // Warmtone baryta tilts gently warm (R > G > B) without collapsing blue channel like cheap sepia
        XCTAssertGreaterThan(shadowWarm.x, shadowWarm.y)
        XCTAssertGreaterThan(shadowWarm.y, shadowWarm.z)
        XCTAssertGreaterThan(shadowWarm.z, 0.10)
    }

    @MainActor
    func testSaveCustomRecipeStaysDecoupledFromCameraFilm() {
        let store = RecipeStore()
        store.selectStock("street_400")
        let base = FilmStock.builtInStocks[2]
        var customParams = base.params
        customParams.shadows = -2.0
        customParams.toning = .selenium

        let created = store.saveCustomRecipe(name: "TOKYO NIGHT", basedOn: base, params: customParams)
        XCTAssertTrue(store.stocks.contains(where: { $0.id == created.id && $0.isCustom }))
        // Saving a darkroom toning card must NEVER hijack the Camera's physical film selection
        XCTAssertEqual(store.selectedStockId, "street_400")
        XCTAssertEqual(store.stocks.filter { !$0.isCustom }.count, 8)
        // Quick shortcut pinning (R1 / R2 / R3)
        store.pinToningCard(created.id, toSlot: 1)
        XCTAssertEqual(store.pinnedToningCard(slot: 1)?.id, created.id)
        XCTAssertEqual(store.pinnedSlot(for: created.id), 1)
        store.pinToningCard(created.id, toSlot: 2)
        XCTAssertNil(store.pinnedToningCard(slot: 1))
        XCTAssertEqual(store.pinnedToningCard(slot: 2)?.id, created.id)
        let renamed = store.renameCustomRecipe(id: created.id, newName: "雨夜东京")
        XCTAssertEqual(renamed?.displayName, "雨夜东京")
        XCTAssertEqual(store.pinnedToningCard(slot: 2)?.displayName, "雨夜东京")
        store.deleteCustomRecipe(id: created.id)
        XCTAssertNil(store.pinnedToningCard(slot: 2))
    }

    func testMetalUniformsMemoryLayoutMatchesShader() {
        // 前 16 个向量不平移；实时 ISO 独占第 17 个向量的 x，后三槽为显式填充。
        typealias Uniforms = MonochromeUniformsSwift
        XCTAssertEqual(MemoryLayout<Uniforms>.size, 272)
        XCTAssertEqual(MemoryLayout<Uniforms>.stride, 272)
        XCTAssertEqual(MemoryLayout<Uniforms>.alignment, 16)
        XCTAssertEqual(MemoryLayout<Uniforms>.offset(of: \.darkroomCraft), 224)
        XCTAssertEqual(MemoryLayout<Uniforms>.offset(of: \.opticalAperture), 240)
        XCTAssertEqual(MemoryLayout<Uniforms>.offset(of: \.liveNoiseAndPadding), 256)
        XCTAssertEqual(MonochromeRenderConfig.normalizedLiveISO(200), 0)
        XCTAssertEqual(MonochromeRenderConfig.normalizedLiveISO(1800), 0.5)
        XCTAssertEqual(MonochromeRenderConfig.normalizedLiveISO(3200), 1)
        XCTAssertEqual(MonochromeRenderConfig.normalizedLiveISO(6400), 1)
    }

    func testInfra400SuppressesLowLightGreenNoiseSpikesWhilePreservingDaylightWoodEffect() throws {
        let engine = MonochromeEngine.shared
        let device = try XCTUnwrap(engine.device, "需运行实际 Metal 着色器；无 GPU 不能视为验收通过")
        let cmdQueue = try XCTUnwrap(engine.commandQueue)
        let infra = try XCTUnwrap(FilmStock.builtInStocks.first { $0.id == "infra_400" })
        let street = try XCTUnwrap(FilmStock.builtInStocks.first { $0.id == "street_400" })
        let width = 128
        let height = 96
        let bytesPerRow = width * 4
        let region = MTLRegionMake2D(0, 0, width, height)
        let inputDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        inputDesc.usage = [.shaderRead]
        inputDesc.storageMode = .shared
        let source = try XCTUnwrap(device.makeTexture(descriptor: inputDesc))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let color: (UInt8, UInt8, UInt8)
                if x >= 76 {
                    color = (52, 148, 42)
                } else if (24..<37).contains(x) || (x == 37 && y % 2 == 0) {
                    // 真正的暗部、纯黑及跨行交替边沿；保留胶卷颗粒和光晕，不关闭效果作弊。
                    color = (4, 18, 5)
                } else {
                    color = (0, 0, 0)
                }
                (rgba[index], rgba[index + 1], rgba[index + 2]) = color
                rgba[index + 3] = 255
            }
        }
        rgba.withUnsafeBytes { bytes in
            source.replace(region: region, mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: bytesPerRow)
        }

        func render(_ stock: FilmStock, isoNoiseFactor: Float, live: Bool, outputScale: Int = 1) throws -> [UInt8] {
            let renderWidth = width * outputScale
            let renderHeight = height * outputScale
            let outputDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: renderWidth, height: renderHeight, mipmapped: false
            )
            outputDesc.usage = [.renderTarget]
            outputDesc.storageMode = .shared
            let output = try XCTUnwrap(device.makeTexture(descriptor: outputDesc))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = output
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            let cmd = try XCTUnwrap(cmdQueue.makeCommandBuffer())
            let config = MonochromeRenderConfig(params: stock.params, filter: .off, isoNoiseFactor: isoNoiseFactor)
            let encoded = engine.encodePipeline(
                commandBuffer: cmd, finalPass: pass, sourceTexture: source,
                isDisplayP3: false, viewSize: CGSize(width: renderWidth, height: renderHeight),
                config: config, scratch: MonochromePassScratch(), isLivePreview: live
            )
            XCTAssertTrue(encoded)
            cmd.commit()
            cmd.waitUntilCompleted()
            XCTAssertEqual(cmd.status, .completed, "\(String(describing: cmd.error))")
            let outputRegion = MTLRegionMake2D(0, 0, renderWidth, renderHeight)
            var pixels = [UInt8](repeating: 0, count: renderWidth * renderHeight * 4)
            pixels.withUnsafeMutableBytes { bytes in
                output.getBytes(bytes.baseAddress!, bytesPerRow: renderWidth * 4, from: outputRegion, mipmapLevel: 0)
            }
            return pixels
        }

        func luminance(_ pixels: [UInt8], xs: Range<Int>, outputScale: Int = 1) -> (mean: Double, peak: Double) {
            let renderWidth = width * outputScale
            let renderHeight = height * outputScale
            let xsOnOutput = (xs.lowerBound * outputScale)..<(xs.upperBound * outputScale)
            let rows = (16 * outputScale)..<(renderHeight - 16 * outputScale)
            var sum = 0.0
            var peak = 0.0
            for y in rows {
                for x in xsOnOutput {
                    let i = (y * renderWidth + x) * 4
                    let y709 = 0.2126 * Double(pixels[i + 2]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i])
                    sum += y709
                    peak = max(peak, y709)
                }
            }
            return (sum / Double(xsOnOutput.count * rows.count), peak)
        }

        let highISO = try render(infra, isoNoiseFactor: 1, live: true)
        let daylightInfra = try render(infra, isoNoiseFactor: 0, live: true)
        let daylightStreet = try render(street, isoNoiseFactor: 0, live: true)
        let highISO2x = try render(infra, isoNoiseFactor: 1, live: true, outputScale: 2)
        let edge = luminance(highISO, xs: 22..<42)
        let edge2x = luminance(highISO2x, xs: 22..<42, outputScale: 2)
        let woods = luminance(daylightInfra, xs: 86..<110)
        let neutral = luminance(daylightStreet, xs: 86..<110)
        print(String(format: "INFRA 400 sRGB8: 暗绿边均值 %.3f 峰值 %.3f /255；日光叶 %.3f，对照 %.3f /255",
                     edge.mean, edge.peak, woods.mean, neutral.mean))
        XCTAssertLessThan(edge.mean, 20)
        XCTAssertLessThan(edge.peak, 34)
        // 同一张 128×96 源纹理在 256×192 FBO 上复验同一物理暗边，取样不得误用输出尺寸。
        print(String(format: "INFRA 400 2× 输出 sRGB8: 暗绿边均值 %.3f 峰值 %.3f /255", edge2x.mean, edge2x.peak))
        XCTAssertLessThan(edge2x.mean, 20)
        XCTAssertLessThan(edge2x.peak, 34)
        XCTAssertGreaterThan(woods.mean, neutral.mean + 20)
        XCTAssertEqual(try render(infra, isoNoiseFactor: 0, live: false),
                       try render(infra, isoNoiseFactor: 1, live: false),
                       "即使被误传实时 ISO，静态冲印输出字节也必须一致")
    }

    func testV260OpticalApertureModePhysicsMapping() {
        XCTAssertGreaterThan(OpticalApertureMode.shallow.bokehStrength, 0.5)
        XCTAssertEqual(OpticalApertureMode.shallow.deepClarityBoost, 0.0)
        XCTAssertEqual(OpticalApertureMode.balanced.bokehStrength, 0.0)
        XCTAssertEqual(OpticalApertureMode.balanced.deepClarityBoost, 0.0)
        XCTAssertEqual(OpticalApertureMode.deep.bokehStrength, 0.0)
        XCTAssertGreaterThan(OpticalApertureMode.deep.deepClarityBoost, 0.15)
    }

    func testSpectral81WLAtlasLoadedAndCrystalMorphologyProgression() {
        if MonochromeEngine.shared.device != nil {
            XCTAssertTrue(MonochromeEngine.shared.isSpectralAtlasLoaded, "384x320 FP16 81-wavelength spectral atlas must load from bundle")
        }
        guard let pan50 = FilmStock.findByIdIncludingLegacy("pan_50"),
              let frost100 = FilmStock.builtInStocks.first(where: { $0.id == "frost_100" }),
              let street400 = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }),
              let grit3200 = FilmStock.builtInStocks.first(where: { $0.id == "grit_3200" }) else {
            return XCTFail("Missing stocks")
        }
        // Tabular fine emulsion vs Cubic high-speed emulsion morphology & MTF roll-off
        XCTAssertLessThan(pan50.params.grainMorphology, 0.25)
        XCTAssertLessThan(frost100.params.grainMorphology, 0.30)
        XCTAssertGreaterThan(street400.params.grainMorphology, 0.70)
        XCTAssertLessThan(frost100.params.filmSoftness, street400.params.filmSoftness)
        XCTAssertLessThan(street400.params.filmSoftness, grit3200.params.filmSoftness)
        XCTAssertGreaterThan(street400.params.callierQ, pan50.params.callierQ)
    }

    @MainActor
    func testProCalibrationLabJSONRoundTripAndColorManagedJPEGExport() throws {
        let store = RecipeStore()
        defer { store.resetAllCalibrations() }

        var tuned = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" })).params
        tuned.baseContrast = 1.24
        tuned.callierQ = 0.31
        tuned.grainMorphology = 0.92
        store.updateBuiltInCalibration(stockId: "street_400", params: tuned)

        let json = try store.exportCalibrationJSON(notes: "Test Pro Session")
        XCTAssertTrue(json.contains("\"street_400\""))

        store.resetAllCalibrations()
        XCTAssertFalse(store.hasCalibrationOverrides)

        let importedCount = try store.importCalibrationJSON(json)
        XCTAssertEqual(importedCount, 8)
        let restored = try XCTUnwrap(store.stocks.first(where: { $0.id == "street_400" }))
        XCTAssertEqual(restored.params.baseContrast, 1.24, accuracy: 0.001)
        XCTAssertEqual(restored.params.callierQ, 0.31, accuracy: 0.001)
        XCTAssertEqual(restored.params.grainMorphology, 0.92, accuracy: 0.001)

        // Verify explicit sRGB ICC JPEG encoding produces valid JPEG bytes with digitalCapture XMP provenance
        let sample = PlataStarterPhoto.create(width: 240, height: 180)
        let meta = PrintExportMetadata(stockCode: "STREET 400", filterCode: "R25", toningCode: "SILVER", preset: .social1440)
        let jpeg = try XCTUnwrap(MonochromeEngine.shared.encodeColorManagedSRGBJPEG(sample, quality: 0.89, metadata: meta))
        XCTAssertGreaterThan(jpeg.count, 1024)
        XCTAssertEqual(jpeg[0], 0xFF)
        XCTAssertEqual(jpeg[1], 0xD8)
        let ascii = String(decoding: jpeg, as: UTF8.self)
        XCTAssertTrue(ascii.contains("digitalCapture"), "Exported JPEG must embed IPTC/XMP digitalCapture provenance")
        XCTAssertTrue(ascii.contains("Ag47 STREET 400"), "Exported JPEG must embed Ag47 recipe metadata")
    }

    func testMCU16PxAlignmentAndNeutralSilverPurity() throws {
        try XCTSkipUnless(MonochromeEngine.shared.device != nil, "Metal GPU unavailable in this test environment")
        let sample = PlataStarterPhoto.create(width: 640, height: 480)
        var params = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" })).params // STREET 400 (SILVER)
        params.addDarkroomBorder = true
        let cfg = MonochromeRenderConfig(params: params, filter: .off, exportGrainScaleBoost: PrintExportPreset.social1440.grainScaleBoost)
        let bordered = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeFour, config: cfg, longEdge: PrintExportPreset.social1440.longEdge)
        )
        let bw = Int(bordered.size.width.rounded())
        let bh = Int(bordered.size.height.rounded())
        XCTAssertEqual(bw % 16, 0, "Bordered export width \(bw) must be 16px MCU aligned")
        XCTAssertEqual(bh % 16, 0, "Bordered export height \(bh) must be 16px MCU aligned")

        // Verify strict R == G == B purity on unbordered SILVER print (zero YCbCr chroma blotches)
        params.addDarkroomBorder = false
        let plainCfg = MonochromeRenderConfig(params: params, filter: .off)
        let plain = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: plainCfg, longEdge: 320)
        )
        let cg = try XCTUnwrap(plain.cgImage)
        var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        var maxChromaDiff = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Int(px[i]), g = Int(px[i + 1]), b = Int(px[i + 2])
            maxChromaDiff = max(maxChromaDiff, abs(r - g), abs(b - g))
        }
        XCTAssertLessThanOrEqual(maxChromaDiff, 1, "Neutral SILVER mode must maintain strict R==G==B purity for 4:2:0 social compression")
    }

    @MainActor
    func testCameraFlashModeCyclingAndMappings() {
        let prevLang = PlataL10n.shared.language
        defer { PlataL10n.shared.language = prevLang }

        XCTAssertEqual(CameraFlashMode.auto.next(), .on)
        XCTAssertEqual(CameraFlashMode.on.next(), .off)
        XCTAssertEqual(CameraFlashMode.off.next(), .auto)

        XCTAssertEqual(CameraFlashMode.auto.shortLabel, "AUTO")
        XCTAssertEqual(CameraFlashMode.on.shortLabel, "ON")
        XCTAssertEqual(CameraFlashMode.off.shortLabel, "OFF")

        PlataL10n.shared.language = .zhHans
        XCTAssertEqual(CameraFlashMode.auto.localizedTitle, "自动")
        XCTAssertEqual(CameraFlashMode.on.localizedTitle, "开启")
        XCTAssertEqual(CameraFlashMode.off.localizedTitle, "已关闭")

        PlataL10n.shared.language = .en
        XCTAssertEqual(CameraFlashMode.auto.localizedTitle, "Auto")
        XCTAssertEqual(CameraFlashMode.on.localizedTitle, "On")
        XCTAssertEqual(CameraFlashMode.off.localizedTitle, "Off")

        XCTAssertEqual(CameraFlashMode.auto.sfSymbolName, "bolt.badge.automatic.fill")
        XCTAssertEqual(CameraFlashMode.on.sfSymbolName, "bolt.fill")
        XCTAssertEqual(CameraFlashMode.off.sfSymbolName, "bolt.slash.fill")

        XCTAssertEqual(CameraFlashMode.auto.avFlashMode, .auto)
        XCTAssertEqual(CameraFlashMode.on.avFlashMode, .on)
        XCTAssertEqual(CameraFlashMode.off.avFlashMode, .off)
    }

    func testLaunchDiagnosticsLoggerRetentionAndExport() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("plata_launch_diag_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var latestLogger: LaunchDiagnosticsLogger?

        for launchIndex in 1...12 {
            let logger = LaunchDiagnosticsLogger(storageDirectory: tempDir, maxSessions: 10)
            logger.startNewLaunchSession(metalDeviceName: "Apple Test GPU")
            let firstId = logger.activeSessionId()
            logger.startNewLaunchSession(metalDeviceName: "Apple Test GPU")
            XCTAssertEqual(logger.activeSessionId(), firstId)

            logger.log(category: "Camera", level: .info, "Launch #\(launchIndex) camera configured")
            if launchIndex == 12 {
                logger.log(category: "Camera", level: .warning, "Simulated flash fallback warning")
                logger.log(category: "Camera", level: .error, "Simulated photo pipeline error")
            }
            _ = logger.recentSessions()
            Thread.sleep(forTimeInterval: 0.005)
            latestLogger = logger
        }

        let logger = try XCTUnwrap(latestLogger)
        let sessions = logger.recentSessions()

        XCTAssertEqual(sessions.count, 10)

        let diskFiles = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "json" }
        XCTAssertEqual(diskFiles.count, 10)

        let newest = try XCTUnwrap(sessions.first)
        XCTAssertEqual(newest.metalDeviceName, "Apple Test GPU")
        XCTAssertEqual(newest.warningCount, 1)
        XCTAssertEqual(newest.errorCount, 1)
        XCTAssertTrue(newest.events.contains(where: { $0.message == "Launch #12 camera configured" }))

        let allMessages = sessions.flatMap { $0.events.map(\.message) }
        XCTAssertFalse(allMessages.contains("Launch #1 camera configured"))
        XCTAssertFalse(allMessages.contains("Launch #2 camera configured"))
        XCTAssertTrue(allMessages.contains("Launch #3 camera configured"))

        let exportURL = try logger.exportLastTenLaunchesFile()
        defer { try? FileManager.default.removeItem(at: exportURL) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: exportURL.path))
        XCTAssertTrue(exportURL.lastPathComponent.hasPrefix("Ag47_Diagnostics_Last10Launches_"))
        XCTAssertEqual(exportURL.pathExtension, "txt")

        let reportText = try String(contentsOf: exportURL, encoding: .utf8)
        XCTAssertFalse(reportText.isEmpty)
        XCTAssertTrue(reportText.contains("Ag47 — DIAGNOSTIC LAUNCH REPORT (LAST 10 LAUNCHES)"))
        XCTAssertTrue(reportText.contains("Sessions Included : 10 / 10"))
        XCTAssertTrue(reportText.contains("Apple Test GPU"))
        XCTAssertTrue(reportText.contains("ERROR & WARNING SUMMARY"))
        XCTAssertTrue(reportText.contains("Simulated photo pipeline error"))
        XCTAssertTrue(reportText.contains("Launch #12 camera configured"))
        XCTAssertFalse(reportText.contains("Launch #1 camera configured"))
    }

    func testMetal3PassPipelineRendersDistinctPhotochemicalStocksAndFilters() throws {
        try XCTSkipUnless(MonochromeEngine.shared.device != nil, "Metal GPU unavailable in this test environment")
        let sample = PlataStarterPhoto.create(width: 1200, height: 900)
        let mono = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "mono_m" }))
        let hicon = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_hc" }))
        let instant = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "instant_600" }))
        let frost = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "frost_100" }))
        let street = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" }))
        let cine = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "cine_250" }))
        let grit = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "grit_3200" }))
        let infra = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "infra_400" }))
        let legacyOrtho = try XCTUnwrap(FilmStock.findByIdIncludingLegacy("ortho_100"))

        let cases: [(String, FilmStock, OpticalColorFilter)] = [
            ("MONO 125 · OFF",    mono,        .off),
            ("HI-CON 400 · OFF",  hicon,       .off),
            ("INSTANT 640 · OFF", instant,     .off),
            ("FROST 100 · OFF",   frost,       .off),
            ("STREET 400 · OFF",  street,      .off),
            ("CINE 250 · OFF",    cine,        .off),
            ("GRIT 3200 · OFF",   grit,        .off),
            ("INFRA 400 · OFF",   infra,       .off),
            ("MONO 125 · BM",     mono,        .bm),
            ("MONO 125 · ST",     mono,        .st),
            ("ORTHO 100 · R25",   legacyOrtho, .r25)
        ]

        var rendered: [(String, UIImage, Double)] = []
        for (label, stock, filter) in cases {
            let cfg = MonochromeRenderConfig(params: stock.params, filter: filter, maxAutoGain: 12.0)
            let img = try XCTUnwrap(
                MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: cfg, longEdge: 720),
                "Failed to render \(label)"
            )
            let avg = try averageLuma(of: img)
            rendered.append((label, img, avg))
        }

        // Verify legacy ORTHO 100 x R25 is physically darkened (-2.47 EV soft ceiling) vs STREET 400 x OFF
        let streetAvg = rendered[4].2
        let orthoRedAvg = rendered[10].2
        XCTAssertLessThan(orthoRedAvg, streetAvg * 0.65, "ORTHO x R25 must be markedly darkened under 12x soft ceiling")

        // Verify HI-CON 400 crushed blacks + vignette yields darker average than INSTANT 640 lifted milky paper
        let hiconAvg = rendered[1].2
        let instantAvg = rendered[2].2
        XCTAssertLessThan(hiconAvg, instantAvg, "HI-CON 400 crushed shadows should yield lower mean than INSTANT 640 lifted milky blacks")

        // Optional contact sheet export for visual QA inspection
        if let outPath = ProcessInfo.processInfo.environment["PLATA_CONTACT_SHEET_OUT"], !outPath.isEmpty {
            let tileW: CGFloat = 480
            let tileH: CGFloat = 360
            let pad: CGFloat = 18
            let headerH: CGFloat = 36
            let cols = 3
            let rows = 3
            let canvasSize = CGSize(
                width: pad + CGFloat(cols) * (tileW + pad),
                height: pad + CGFloat(rows) * (tileH + headerH + pad)
            )
            let renderer = UIGraphicsImageRenderer(size: canvasSize)
            let sheet = renderer.image { ctx in
                UIColor(red: 0.08, green: 0.085, blue: 0.095, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: canvasSize))

                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .bold),
                    .foregroundColor: UIColor(white: 0.92, alpha: 1)
                ]
                for (idx, item) in rendered.enumerated() {
                    let c = idx % cols
                    let r = idx / cols
                    let x = pad + CGFloat(c) * (tileW + pad)
                    let y = pad + CGFloat(r) * (tileH + headerH + pad)
                    item.1.draw(in: CGRect(x: x, y: y, width: tileW, height: tileH))
                    let caption = String(format: "%@  (avg %.2f)", item.0, item.2)
                    (caption as NSString).draw(at: CGPoint(x: x + 6, y: y + tileH + 7), withAttributes: attrs)
                }
            }
            if let data = sheet.pngData() {
                try data.write(to: URL(fileURLWithPath: outPath))
            }
        }
    }

    func testOrganicGrainChangesAcrossSeedsAndExportsZoomedMicrostructureSheet() throws {
        try XCTSkipUnless(MonochromeEngine.shared.device != nil, "Metal GPU unavailable in this test environment")
        let sample = PlataStarterPhoto.create(width: 1200, height: 900)
        let grit = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "grit_3200" }))

        let cfgA = MonochromeRenderConfig(params: grit.params, filter: .off, zoom: 2.6, grainSeed: 17.3)
        let cfgB = MonochromeRenderConfig(params: grit.params, filter: .off, zoom: 2.6, grainSeed: 421.9)

        let imgA = try XCTUnwrap(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: cfgA, longEdge: 800))
        let imgB = try XCTUnwrap(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: cfgB, longEdge: 800))

        // Different frame/photo seeds must produce measurably distinct organic crystal distributions
        let diff = try meanAbsDiff(imgA, imgB)
        XCTAssertGreaterThan(diff, 0.015, "Different grain seeds must produce distinct organic crystal patterns")

        if let outPath = ProcessInfo.processInfo.environment["PLATA_GRAIN_CROP_OUT"], !outPath.isEmpty {
            let stocks = [
                ("PAN 50 (2.6× 放大)",      FilmStock.builtInStocks[0]),
                ("STREET 400 (2.6× 放大)",  FilmStock.builtInStocks[2]),
                ("NOIR 1600 (2.6× 放大)",   FilmStock.builtInStocks[4]),
                ("GRIT 3200 (2.6× 放大)",   FilmStock.builtInStocks[5])
            ]
            let tileW: CGFloat = 640
            let tileH: CGFloat = 480
            let pad: CGFloat = 20
            let headerH: CGFloat = 38
            let canvasSize = CGSize(width: pad + 2 * (tileW + pad), height: pad + 2 * (tileH + headerH + pad))
            let renderer = UIGraphicsImageRenderer(size: canvasSize)
            let sheet = renderer.image { ctx in
                UIColor(red: 0.08, green: 0.085, blue: 0.095, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: canvasSize))
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 20, weight: .bold),
                    .foregroundColor: UIColor(white: 0.92, alpha: 1)
                ]
                for (idx, item) in stocks.enumerated() {
                    let c = idx % 2
                    let r = idx / 2
                    let x = pad + CGFloat(c) * (tileW + pad)
                    let y = pad + CGFloat(r) * (tileH + headerH + pad)
                    let cfg = MonochromeRenderConfig(params: item.1.params, filter: .off, zoom: 2.6, pan: SIMD2<Float>(0.02, -0.04), grainSeed: Float(19 + idx * 73))
                    if let tile = MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: cfg, longEdge: 800) {
                        tile.draw(in: CGRect(x: x, y: y, width: tileW, height: tileH))
                    }
                    (item.0 as NSString).draw(at: CGPoint(x: x + 6, y: y + tileH + 8), withAttributes: attrs)
                }
            }
            if let data = sheet.pngData() {
                try data.write(to: URL(fileURLWithPath: outPath))
            }
        }
    }

    func testV130CaptureSourceModesAndSnapFocusCalibration() throws {
        // CaptureSourceMode cycling & badges
        XCTAssertEqual(CaptureSourceMode.autoRAW.next(), .bayerRAW)
        XCTAssertEqual(CaptureSourceMode.bayerRAW.next(), .proRAW)
        XCTAssertEqual(CaptureSourceMode.proRAW.next(), .processed)
        XCTAssertEqual(CaptureSourceMode.processed.next(), .autoRAW)

        // Street Snap Focus progression (AF -> 1.5m -> 3m -> ∞ -> AF)
        XCTAssertEqual(SnapFocusMode.af.next(), .m1_5)
        XCTAssertEqual(SnapFocusMode.m1_5.next(), .m3_0)
        XCTAssertEqual(SnapFocusMode.m3_0.next(), .infinity)
        XCTAssertEqual(SnapFocusMode.infinity.next(), .af)
        XCTAssertNil(SnapFocusMode.af.targetLensPosition)
        let p15 = try XCTUnwrap(SnapFocusMode.m1_5.targetLensPosition)
        let p30 = try XCTUnwrap(SnapFocusMode.m3_0.targetLensPosition)
        let pInf = try XCTUnwrap(SnapFocusMode.infinity.targetLensPosition)
        XCTAssertLessThan(p15, p30)
        XCTAssertLessThan(p30, pInf)
        XCTAssertEqual(pInf, 1.0, accuracy: 0.001)

        // Verify RAW optical source renders cleanly through Metal pipeline without over-softening
        try XCTSkipUnless(MonochromeEngine.shared.device != nil, "Metal GPU unavailable in this test environment")
        let sample = PlataStarterPhoto.create(width: 960, height: 720)
        let street = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" }))
        let cfg = MonochromeRenderConfig(
            params: street.params,
            filter: .y2,
            grainSeed: 99.0,
            isRawOpticalSource: true
        )
        let rendered = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeFour, config: cfg, longEdge: 960)
        )
        XCTAssertEqual(Int(rendered.size.width) % 16, 0)
        XCTAssertEqual(Int(rendered.size.height) % 16, 0)
    }

    func testV140DarkroomChemistryZoneMapAndExhibitionMounting() throws {
        XCTAssertEqual(DarkroomChemistryMode.standard.next(), .twoBathComp)
        XCTAssertEqual(DarkroomChemistryMode.twoBathComp.next(), .twoTrayDeep)
        XCTAssertEqual(DarkroomChemistryMode.twoTrayDeep.next(), .splitGrade)
        XCTAssertEqual(DarkroomChemistryMode.splitGrade.next(), .standard)

        XCTAssertEqual(PrintMatStyle.fullBleed.next(), .museumMat)
        XCTAssertEqual(PrintMatStyle.museumMat.next(), .filedCarrier)
        XCTAssertEqual(PrintMatStyle.filedCarrier.next(), .filmStrip)
        XCTAssertEqual(PrintMatStyle.instantPlate.next(), .fullBleed)

        try XCTSkipUnless(MonochromeEngine.shared.device != nil, "Metal GPU unavailable in this test environment")
        let sample = PlataStarterPhoto.create(width: 640, height: 480)
        let baseParams = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" })).params

        // Verify all 4 darkroom chemistry processes render cleanly and yield distinct tonal signatures
        var avgs: [DarkroomChemistryMode: Double] = [:]
        for mode in DarkroomChemistryMode.allCases {
            var p = baseParams
            p.chemistryMode = mode
            let img = try XCTUnwrap(
                MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: MonochromeRenderConfig(params: p, filter: .off), longEdge: 320)
            )
            avgs[mode] = try averageLuma(of: img)
        }
        // Compensating Two-Bath pulls high-EV highlights gently lower than standard single-bath
        XCTAssertLessThan(avgs[.twoBathComp]!, avgs[.standard]! + 0.01)
        // Two-Tray Deep Blacks anchors shadow Dmax distinctly
        XCTAssertNotEqual(avgs[.twoTrayDeep]!, avgs[.standard]!, accuracy: 0.002)
        // Split-Grade 3-emulsion produces valid distinct silver paper curve
        XCTAssertGreaterThan(avgs[.splitGrade]!, 0.10)
        XCTAssertLessThan(avgs[.splitGrade]!, 0.90)

        // Verify Filed Negative Carrier + Optical-Center Bottom-Weighted OLED Anti-Glare Museum Mat
        var mountParams = baseParams
        mountParams.matStyle = .filedCarrier
        mountParams.addDarkroomBorder = true
        let mounted = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: sample, format: .square, config: MonochromeRenderConfig(params: mountParams, filter: .off), longEdge: 480)
        )
        let mw = Int(mounted.size.width.rounded())
        let mh = Int(mounted.size.height.rounded())
        XCTAssertEqual(mw % 16, 0, "Exhibition mounted width must be 16px MCU aligned")
        XCTAssertEqual(mh % 16, 0, "Exhibition mounted height must be 16px MCU aligned")
        // Optical-center 1.38x bottom weighting makes 1:1 mounted canvas taller than wide
        XCTAssertGreaterThan(mh, mw, "1:1 optical-center bottom-weighted museum mat must have bottom pad > top pad")

        // Verify top-left paper white is OLED anti-glare (< 250, strictly NOT #FFFFFF 255)
        let cg = try XCTUnwrap(mounted.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        XCTAssertLessThan(Int(pixel[0]), 250, "Museum paper white must avoid harsh #FFFFFF OLED glare")
        XCTAssertGreaterThan(Int(pixel[0]), 230, "Museum paper white must remain bright archival baryta")

        if let outPath = ProcessInfo.processInfo.environment["PLATA_V140_EXHIBIT_OUT"], !outPath.isEmpty {
            var hiResParams = baseParams
            hiResParams.chemistryMode = .twoTrayDeep
            hiResParams.matStyle = .filedCarrier
            hiResParams.addDarkroomBorder = true
            hiResParams.toning = .selenium
            if let exhibit = MonochromeEngine.shared.renderFinalPrint(
                source: PlataStarterPhoto.create(width: 1440, height: 1080),
                format: .threeFour,
                config: MonochromeRenderConfig(params: hiResParams, filter: .y2),
                longEdge: 1200
            ), let data = exhibit.jpegData(compressionQuality: 0.92) {
                try data.write(to: URL(fileURLWithPath: outPath))
            }
        }
    }

    func testV145LinearDodgeBurnPreservesBlackPointAndEdgeLock() throws {
        XCTAssertEqual(MemoryLayout<DodgeBurnUniformsSwift>.stride, 1040, "DodgeBurnUniformsSwift must stay 16-byte aligned (1040 bytes)")

        try XCTSkipUnless(MonochromeEngine.shared.device != nil, "Metal GPU unavailable in this test environment")
        let baseParams = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" })).params

        // 1. Mid-gray patch: Burn darkens, Dodge brightens
        let midGray = makeSolidImage(r: 0.46, g: 0.46, b: 0.46, size: CGSize(width: 256, height: 256))
        let seedMid = MonochromeEngine.shared.sampleSeedLogLuma(image: midGray, uv: SIMD2<Float>(0.5, 0.5))
        let straightMid = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: midGray, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off), longEdge: 256)
        )
        let burnPrim = DodgeBurnPrimitive(strokeGroupId: 1, p0: SIMD2<Float>(0.5, 0.5), p1: SIMD2<Float>(0.5, 0.5), radius: 0.65, deltaEV: -1.0, seedLogLuma: seedMid, tool: .radialCard, edgeLock: true)
        let dodgePrim = DodgeBurnPrimitive(strokeGroupId: 2, p0: SIMD2<Float>(0.5, 0.5), p1: SIMD2<Float>(0.5, 0.5), radius: 0.65, deltaEV: 1.0, seedLogLuma: seedMid, tool: .radialCard, edgeLock: true)
        let burnedMid = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: midGray, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off, dodgeBurnPrimitives: [burnPrim]), longEdge: 256)
        )
        let dodgedMid = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: midGray, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off, dodgeBurnPrimitives: [dodgePrim]), longEdge: 256)
        )
        let lStraight = try averageLuma(of: straightMid)
        let lBurned   = try averageLuma(of: burnedMid)
        let lDodged   = try averageLuma(of: dodgedMid)
        XCTAssertLessThan(lBurned, lStraight - 0.05, "Physical linear Burn (-1 EV) must darken midtones")
        XCTAssertGreaterThan(lDodged, lStraight + 0.05, "Physical linear Dodge (+1 EV) must brighten midtones")

        // 2. Pure black patch: Linear Dodge (+2.0 EV) strictly preserves black point (0 * 2^2 = 0, zero sRGB gray mud!)
        let pureBlack = makeSolidImage(r: 0.0, g: 0.0, b: 0.0, size: CGSize(width: 256, height: 256))
        let blackBase = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: pureBlack, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off), longEdge: 256)
        )
        let strongDodge = DodgeBurnPrimitive(strokeGroupId: 3, p0: SIMD2<Float>(0.5, 0.5), p1: SIMD2<Float>(0.5, 0.5), radius: 0.70, deltaEV: 2.0, seedLogLuma: -6.0, tool: .radialCard, edgeLock: false)
        let blackDodged = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: pureBlack, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off, dodgeBurnPrimitives: [strongDodge]), longEdge: 256)
        )
        let lBlackBase = try averageLuma(of: blackBase)
        let lBlackDodged = try averageLuma(of: blackDodged)
        XCTAssertLessThan(abs(lBlackDodged - lBlackBase), 0.015, "Linear-domain Dodge must never lift pure black into washed-out gray mud")

        // 3. Seed-Luma Gaussian Affinity Edge-Lock suppresses spillover across high-contrast boundaries
        let brightSky = makeSolidImage(r: 0.85, g: 0.85, b: 0.85, size: CGSize(width: 256, height: 256))
        let skyStraight = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: brightSky, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off), longEdge: 256)
        )
        // Stroke seeded on dark shadow (-3.0 EV) crossing onto bright sky (+1.9 EV)
        let lockedSpill = DodgeBurnPrimitive(strokeGroupId: 4, p0: SIMD2<Float>(0.5, 0.5), p1: SIMD2<Float>(0.5, 0.5), radius: 0.70, deltaEV: -1.5, seedLogLuma: -3.0, tool: .wand, edgeLock: true)
        let unlockedSpill = DodgeBurnPrimitive(strokeGroupId: 5, p0: SIMD2<Float>(0.5, 0.5), p1: SIMD2<Float>(0.5, 0.5), radius: 0.70, deltaEV: -1.5, seedLogLuma: -3.0, tool: .wand, edgeLock: false)
        let skyLocked = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: brightSky, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off, dodgeBurnPrimitives: [lockedSpill]), longEdge: 256)
        )
        let skyUnlocked = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(source: brightSky, format: .square, config: MonochromeRenderConfig(params: baseParams, filter: .off, dodgeBurnPrimitives: [unlockedSpill]), longEdge: 256)
        )
        let lSkyStraight = try averageLuma(of: skyStraight)
        let lSkyLocked   = try averageLuma(of: skyLocked)
        let lSkyUnlocked = try averageLuma(of: skyUnlocked)
        let spillWithLock    = abs(lSkyLocked - lSkyStraight)
        let spillWithoutLock = abs(lSkyUnlocked - lSkyStraight)
        XCTAssertLessThan(spillWithLock, spillWithoutLock * 0.25, "Edge-Lock must cut cross-boundary spillover by >75%")

        // Optional side-by-side visual comparison sheet for director inspection
        if let outPath = ProcessInfo.processInfo.environment["PLATA_V145_DB_COMPARE_OUT"], !outPath.isEmpty {
            let sample = PlataStarterPhoto.create(width: 1200, height: 900)
            let skySeed = MonochromeEngine.shared.sampleSeedLogLuma(image: sample, uv: SIMD2<Float>(0.5, 0.14))
            let midSeed = MonochromeEngine.shared.sampleSeedLogLuma(image: sample, uv: SIMD2<Float>(0.5, 0.56))
            let leftPrint = try XCTUnwrap(
                MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: MonochromeRenderConfig(params: baseParams, filter: .y2), longEdge: 800)
            )
            let rightPrims = [
                DodgeBurnPrimitive(strokeGroupId: 1, p0: SIMD2<Float>(0.5, 0.05), p1: SIMD2<Float>(0.5, 0.44), radius: 0.16, deltaEV: -1.17, seedLogLuma: skySeed, tool: .linearGrad, edgeLock: true),
                DodgeBurnPrimitive(strokeGroupId: 2, p0: SIMD2<Float>(0.50, 0.56), p1: SIMD2<Float>(0.72, 0.56), radius: 0.24, deltaEV: 0.83, seedLogLuma: midSeed, tool: .radialCard, edgeLock: true)
            ]
            let rightPrint = try XCTUnwrap(
                MonochromeEngine.shared.renderFinalPrint(source: sample, format: .fourThree, config: MonochromeRenderConfig(params: baseParams, filter: .y2, dodgeBurnPrimitives: rightPrims), longEdge: 800)
            )
            let lw = leftPrint.size.width
            let lh = leftPrint.size.height
            let gap: CGFloat = 16
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: lw * 2 + gap, height: lh))
            let combined = renderer.image { ctx in
                UIColor(white: 0.07, alpha: 1.0).setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: lw * 2 + gap, height: lh))
                leftPrint.draw(in: CGRect(x: 0, y: 0, width: lw, height: lh))
                rightPrint.draw(in: CGRect(x: lw + gap, y: 0, width: lw, height: lh))
            }
            if let data = combined.jpegData(compressionQuality: 0.92) {
                try data.write(to: URL(fileURLWithPath: outPath))
            }
        }
    }

    func testV150ScreenOrientationModesAndMasks() {
        XCTAssertEqual(ScreenOrientationMode.portrait.next(), .standard)
        XCTAssertEqual(ScreenOrientationMode.standard.next(), .auto)
        XCTAssertEqual(ScreenOrientationMode.auto.next(), .portrait)

        XCTAssertTrue(ScreenOrientationMode.auto.interfaceOrientationMask.contains(.portrait))
        XCTAssertTrue(ScreenOrientationMode.auto.interfaceOrientationMask.contains(.landscapeLeft))
        XCTAssertTrue(ScreenOrientationMode.auto.interfaceOrientationMask.contains(.landscapeRight))
        XCTAssertEqual(ScreenOrientationMode.portrait.interfaceOrientationMask, .portrait)
        XCTAssertEqual(ScreenOrientationMode.standard.interfaceOrientationMask, .portrait)
    }

    func testImportedPhotoAspectMatching() {
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 4032, height: 3024), .fourThree)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 3024, height: 4032), .threeFour)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 6000, height: 4000), .threeTwo)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 3000, height: 3000), .square)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 3840, height: 2160), .cinemaWide)
        XCTAssertEqual(EaselFormat.threeFour.orientedForDimensions(width: 4032, height: 3024), .fourThree)
        XCTAssertEqual(EaselFormat.fourThree.orientedForDimensions(width: 3024, height: 4032), .threeFour)
        XCTAssertEqual(EaselFormat.twoThree.orientedForDimensions(width: 6000, height: 4000), .threeTwo)
        XCTAssertEqual(EaselFormat.threeTwo.orientedForDimensions(width: 4000, height: 6000), .twoThree)
    }

    private func makeSolidImage(r: CGFloat, g: CGFloat, b: CGFloat, size: CGSize) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            UIColor(red: r, green: g, blue: b, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func meanAbsDiff(_ a: UIImage, _ b: UIImage) throws -> Double {
        let cgA = try XCTUnwrap(a.cgImage)
        let cgB = try XCTUnwrap(b.cgImage)
        // Sample native 1:1 center 200x200 crop without downsampling away fine silver-halide crystals
        let w = min(200, min(cgA.width, cgB.width))
        let h = min(200, min(cgA.height, cgB.height))
        let cropRect = CGRect(x: (cgA.width - w) / 2, y: (cgA.height - h) / 2, width: w, height: h)
        let subA = try XCTUnwrap(cgA.cropping(to: cropRect))
        let subB = try XCTUnwrap(cgB.cropping(to: cropRect))
        var bA = [UInt8](repeating: 0, count: w * h * 4)
        var bB = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let cA = CGContext(data: &bA, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cB = CGContext(data: &bB, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw NSError(domain: "PLATA.Test", code: 2)
        }
        cA.draw(subA, in: CGRect(x: 0, y: 0, width: w, height: h))
        cB.draw(subB, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        for i in stride(from: 0, to: bA.count, by: 4) {
            sum += abs(Double(bA[i]) - Double(bB[i])) / 255.0
        }
        return sum / Double(w * h)
    }

    func testRecipeShareCodecAndRenderedRecipeCardQRRoundTrip() throws {
        var customParams = try XCTUnwrap(FilmStock.findByIdIncludingLegacy("noir_1600")).params // Legacy NOIR 1600 QR compatibility
        customParams.highlights = -1.2
        customParams.shadows = 0.8
        customParams.grade = 2.4
        customParams.grain = 1.6
        customParams.toning = .selenium
        customParams.chemistryMode = .twoBathComp
        customParams.matStyle = .filedCarrier
        customParams.addDarkroomBorder = true

        let payload = PlataRecipePayload(
            name: "TOKYO RAIN",
            baseStockId: "noir_1600",
            filter: .o2,
            params: customParams
        )

        // 1. Short code round-trip inside a noisy Xiaohongshu social caption (new Ag47-R1: + legacy PLATA-R1:/PLATA1: decode)
        let shortCode = RecipeShareCodec.encodeShortCode(payload)
        XCTAssertTrue(shortCode.hasPrefix("Ag47-R1:"))
        XCTAssertFalse(shortCode.contains("PLATA"))
        let socialCaption = "今天雨夜街头用 Ag47 扫街冲出来的黑白！配方口令放这里：\(shortCode) #黑白摄影 #胶片配方"
        let decodedFromCaption = try RecipeShareCodec.decode(from: socialCaption)
        XCTAssertEqual(decodedFromCaption, payload)

        // Legacy PLATA-R1: and PLATA1: codes MUST remain decodable for existing community recipes
        let rawToken = RecipeShareCodec.encodeToken(payload)
        XCTAssertEqual(try RecipeShareCodec.decode(from: "旧帖口令 PLATA-R1:\(rawToken) #胶片"), payload)
        XCTAssertEqual(try RecipeShareCodec.decode(from: "早期口令 PLATA1:\(rawToken)"), payload)

        // 2. plata:// deep link round-trip
        let deepLink = RecipeShareCodec.encodeDeepLink(payload)
        XCTAssertTrue(deepLink.hasPrefix("plata://recipe?d="))
        let decodedFromLink = try RecipeShareCodec.decode(from: deepLink)
        XCTAssertEqual(decodedFromLink, payload)

        // 3. Render full 1440x1920 Ag47-R2 Darkroom Recipe Card (NO QR) and decode via Level 1 optical strip!
        let sample = PlataStarterPhoto.create(width: 900, height: 1200)
        let previewPrint: UIImage = {
            if MonochromeEngine.shared.device != nil,
               let bw = MonochromeEngine.shared.renderFinalPrint(
                source: sample,
                format: .threeFour,
                config: MonochromeRenderConfig(params: customParams, filter: .o2, maxAutoGain: 12.0),
                longEdge: 720
               ) {
                return bw
            }
            return sample
        }()
        let cardImg = DarkroomRecipeCardRenderer.renderCard(
            payload: payload,
            previewPrint: previewPrint,
            cardWidth: 1440,
            cardHeight: 1920
        )
        XCTAssertEqual(Int(cardImg.size.width), 1440)
        XCTAssertEqual(Int(cardImg.size.height), 1920)

        let expectedR2Stock = Ag47R2Codec.stocks.contains(payload.resolvedBaseStock.id) ? payload.resolvedBaseStock.id : "street_400"
        let decodedCardRes = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(cardImg))
        XCTAssertEqual(decodedCardRes.level, .r2OpticalStrip, "1440x1920 R2 card must decode via Level 1 optical strip")
        XCTAssertEqual(decodedCardRes.payload.v, 2)
        XCTAssertEqual(decodedCardRes.payload.b, expectedR2Stock)
        XCTAssertEqual(decodedCardRes.payload.f, payload.f)
        XCTAssertEqual(decodedCardRes.payload.t, payload.t)
        XCTAssertEqual(decodedCardRes.payload.c, payload.c)
        XCTAssertEqual(decodedCardRes.payload.m, payload.m)
        XCTAssertEqual(decodedCardRes.payload.h, payload.h, accuracy: 0.05)
        XCTAssertEqual(decodedCardRes.payload.s, payload.s, accuracy: 0.05)
        XCTAssertEqual(decodedCardRes.payload.g, payload.g, accuracy: 0.05)
        XCTAssertEqual(decodedCardRes.payload.r, payload.r, accuracy: 0.05)

        let compactCard = DarkroomRecipeCardRenderer.renderCard(
            payload: payload,
            previewPrint: previewPrint,
            cardWidth: 720,
            cardHeight: 960
        )
        XCTAssertEqual(Int(compactCard.size.width), 720)
        XCTAssertEqual(Int(compactCard.size.height), 960)
        let decodedCompactRes = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(compactCard))
        XCTAssertEqual(decodedCompactRes.level, .r2OpticalStrip)
        XCTAssertEqual(decodedCompactRes.payload.b, expectedR2Stock)
        XCTAssertEqual(decodedCompactRes.payload.f, payload.f)
        XCTAssertEqual(decodedCompactRes.payload.h, payload.h, accuracy: 0.05)

        // Legacy R1 QR image MUST remain decodable via Level 3 fallback
        let legacyQR = try XCTUnwrap(RecipeShareCodec.generateQRCodeImage(for: payload, size: 360))
        let legacyRes = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(legacyQR))
        XCTAssertEqual(legacyRes.level, .r1LegacyQR)
        XCTAssertEqual(legacyRes.payload, payload)

        if let outPath = ProcessInfo.processInfo.environment["PLATA_RECIPE_CARD_OUT"], !outPath.isEmpty {
            if let png = cardImg.pngData() {
                try png.write(to: URL(fileURLWithPath: outPath))
            }
        }
    }

    @MainActor
    func testNegativeVaultDeleteNegativePersistsIndexAndRemovesFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Ag47VaultDelete-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let vault = NegativeVault(vaultDirectory: dir, maxStoredNegatives: 10)
        let img = PlataStarterPhoto.create(width: 120, height: 160)
        let n1 = try XCTUnwrap(vault.saveNegative(image: img, stockId: "mono_m", filter: .off, format: .threeFour))
        let n2 = try XCTUnwrap(vault.saveNegative(image: img, stockId: "street_400", filter: .o2, format: .threeFour))
        let n3 = try XCTUnwrap(vault.saveNegative(image: img, stockId: "grit_3200", filter: .r25, format: .threeFour))
        XCTAssertEqual(vault.negatives.count, 3)

        XCTAssertFalse(vault.deleteNegative(id: "missing-id"))
        XCTAssertEqual(vault.negatives.count, 3)

        let n2URL = vault.imageFileURL(for: n2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: n2URL.path))
        XCTAssertTrue(vault.deleteNegative(id: n2.id))
        XCTAssertEqual(vault.negatives.map(\.id), [n3.id, n1.id])

        // Verify persisted index survives reload
        let reloaded = NegativeVault(vaultDirectory: dir, maxStoredNegatives: 10)
        XCTAssertEqual(reloaded.negatives.map(\.id), [n3.id, n1.id])

        // Verify starring persists and protects against FIFO eviction at maxStoredNegatives
        let starVaultDir = FileManager.default.temporaryDirectory.appendingPathComponent("Ag47VaultStar-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: starVaultDir) }
        let sv = NegativeVault(vaultDirectory: starVaultDir, maxStoredNegatives: 2)
        let s1 = try XCTUnwrap(sv.saveNegative(image: img, stockId: "mono_m", filter: .off, format: .threeFour))
        let s2 = try XCTUnwrap(sv.saveNegative(image: img, stockId: "street_400", filter: .off, format: .threeFour))
        XCTAssertEqual(sv.toggleStar(id: s1.id), true)
        let s3 = try XCTUnwrap(sv.saveNegative(image: img, stockId: "grit_3200", filter: .off, format: .threeFour))
        XCTAssertEqual(Set(sv.negatives.map(\.id)), Set([s1.id, s3.id]), "Oldest unstarred s2 must be evicted before starred s1")
        XCTAssertTrue(sv.negatives.first(where: { $0.id == s1.id })?.isStarred == true)
        let svReloaded = NegativeVault(vaultDirectory: starVaultDir, maxStoredNegatives: 2)
        XCTAssertTrue(svReloaded.negatives.first(where: { $0.id == s1.id })?.isStarred == true)
        XCTAssertEqual(sv.toggleStar(id: s1.id), false)
        XCTAssertFalse(s2.id == s3.id)

        // Delete remaining down to empty vault
        XCTAssertTrue(vault.deleteNegative(id: n3.id))
        XCTAssertTrue(vault.deleteNegative(id: n1.id))
        XCTAssertTrue(vault.negatives.isEmpty)
        XCTAssertEqual(NegativeVault(vaultDirectory: dir, maxStoredNegatives: 10).negatives.count, 0)
    }

    @MainActor
    func testPaperBox24AndSelfTimerCycle() {
        XCTAssertEqual(StoreManager.freeDarkroomTrialLimit, 5, "Commercial launch trial test strip is 5 free darkroom prints")
        XCTAssertEqual(StoreManager.freeBuiltInStockIds, Set(["mono_m", "street_400", "street_hc"]), "3 curated master emulsions free forever; 5 specialty stocks in Ag47+")
        XCTAssertTrue(StoreManager.paywallEnabled, "App Store 1.0 submission build must enforce Ag47+ one-time buyout")
        XCTAssertEqual(SelfTimerMode.off.next(), .sec3)
        XCTAssertEqual(SelfTimerMode.sec3.next(), .sec10)
        XCTAssertEqual(SelfTimerMode.sec10.next(), .sec30)
        XCTAssertEqual(SelfTimerMode.sec30.next(), .off)
    }

    @MainActor
    func testAg47ProSevenPointEntitlementMatrixInSimulatedFreeTier() throws {
        let suite = "ag47-entitlements-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StoreManager(defaults: defaults)

        // Production unpurchased state enforces the exact 7-point Ag47+ matrix
        store.simulateFreeTierPreview = false
        XCTAssertTrue(store.isPaywallEnforced)
        XCTAssertFalse(store.hasProAccess)

        // 1. 3 free films, 5 Ag47+ films (derived directly from FilmStock.builtInStocks)
        let freeStockIDs: Set<String> = ["mono_m", "street_400", "street_hc"]
        let allStockIDs = Set(FilmStock.builtInStocks.map(\.id))
        XCTAssertEqual(allStockIDs.count, 8)
        XCTAssertTrue(freeStockIDs.isSubset(of: allStockIDs))
        for freeId in freeStockIDs {
            XCTAssertTrue(store.isStockUnlocked(freeId), "\(freeId) must be free")
        }
        let proStockIDs = allStockIDs.subtracting(freeStockIDs)
        XCTAssertEqual(proStockIDs.count, 5)
        for proId in proStockIDs.sorted() {
            XCTAssertFalse(store.isStockUnlocked(proId), "\(proId) must be Ag47+-locked in Free Tier")
        }

        // 2. UV + 3 classic filters free; R25 / BM / ST Ag47+
        for freeF in [OpticalColorFilter.off, .y2, .o2, .g11] {
            XCTAssertTrue(store.isFilterUnlocked(freeF), "\(freeF.rawValue) must be free")
        }
        for proF in [OpticalColorFilter.r25, .bm, .st] {
            XCTAssertFalse(store.isFilterUnlocked(proF), "\(proF.rawValue) must be Ag47+-locked")
        }

        // 3. Full-bleed & Gallery White Mat free; 5 museum mounts PRO
        XCTAssertTrue(store.isMatStyleUnlocked(.fullBleed))
        XCTAssertTrue(store.isMatStyleUnlocked(.museumMat))
        for proMat in [PrintMatStyle.filedCarrier, .filmStrip, .obsidianMat, .doubleRule, .instantPlate] {
            XCTAssertFalse(store.isMatStyleUnlocked(proMat), "\(proMat.rawValue) must be PRO-locked")
        }

        // 4. M1 free; M2/M3 PRO
        XCTAssertTrue(store.isMemorySlotUnlocked(1))
        XCTAssertFalse(store.isMemorySlotUnlocked(2))
        XCTAssertFalse(store.isMemorySlotUnlocked(3))

        // 5–7. Recipe card export, hide border plaque, custom recipes PRO; 5 free trial prints
        XCTAssertFalse(store.canExportRecipeCard)
        XCTAssertFalse(store.canHideBrandStamp)
        XCTAssertFalse(store.canSaveCustomRecipe)
        XCTAssertTrue(store.canExportFromDarkroom)
        XCTAssertEqual(store.remainingFreePrints, 5)

        // Full-bleed export must NEVER trigger brand-stamp paywall even if showBrandStamp is false
        XCTAssertNil(store.lockedPrintExportContext(matStyle: .fullBleed, showBrandStamp: false, dualCardExport: false))
        // Mounted border with hidden plaque triggers brand-stamp paywall
        XCTAssertEqual(
            store.lockedPrintExportContext(matStyle: .museumMat, showBrandStamp: false, dualCardExport: false),
            .brandStamp
        )
    }

    func testV170NineLanguagePhotographyTerminology() {
        let concreteLocales: [AppLanguage] = [
            .zhHans, .zhHant, .en, .ja, .ko, .de, .fr, .es, .it,
            .pt, .ru, .tr, .th, .idLang, .vi, .nl, .pl, .sv, .ar
        ]
        XCTAssertEqual(concreteLocales.count, 19)
        for lang in concreteLocales {
            XCTAssertFalse(PlataL10n.string(for: .darkroomTitle, in: lang).isEmpty)
            XCTAssertFalse(PlataL10n.string(for: .rawPipelineTitle, in: lang).isEmpty)
            XCTAssertFalse(PlataL10n.string(for: .paperBoxLabel, in: lang).isEmpty)
            XCTAssertFalse(PlataL10n.string(for: .languageTitle, in: lang).isEmpty)
        }
        XCTAssertEqual(PlataL10n.string(for: .darkroomTitle, in: .ja), "銀塩暗室")
        XCTAssertEqual(PlataL10n.string(for: .darkroomTitle, in: .de), "Dunkelkammer")
        XCTAssertEqual(PlataL10n.string(for: .darkroomTitle, in: .ar), "الغرفة المظلمة")
        XCTAssertEqual(PlataL10n.string(for: .grade, in: .ja), "号数")
        XCTAssertEqual(PlataL10n.string(for: .toningSelenium, in: .ja), "セレン")
    }

    func testV190ThinLensDOFSolverAndSuperSnapLadder() {
        // iPhone Pro 1/1.28" 24mm f/1.78 at recommended 2.5m home default
        let dof = ThinLensDOFSolver.compute(distanceMeters: 2.5)
        XCTAssertEqual(dof.hyperfocalStdM, 3.16, accuracy: 0.04)
        XCTAssertEqual(dof.nearStdM, 1.40, accuracy: 0.03)
        XCTAssertEqual(dof.farStdM ?? 0, 12.02, accuracy: 0.35)
        XCTAssertEqual(dof.nearStrictM, 1.69, accuracy: 0.03)
        XCTAssertEqual(dof.farStrictM ?? 0, 4.76, accuracy: 0.15)

        let infDof = ThinLensDOFSolver.compute(distanceMeters: nil)
        XCTAssertNil(infDof.farStdM)
        XCTAssertEqual(SuperSnapFocusStop.defaultStop, .m2_5)

        XCTAssertEqual(SuperSnapExposurePolicy.evaluate(ev100: 10.0).minShutterHz, 500)
        XCTAssertEqual(SuperSnapExposurePolicy.evaluate(ev100: 5.0).minShutterHz, 250)
        XCTAssertEqual(SuperSnapExposurePolicy.evaluate(ev100: 3.0).minShutterHz, 125)
        XCTAssertTrue(SuperSnapExposurePolicy.evaluate(ev100: 3.0).tier.isBlurRisk)
    }

    func testV190ContactSheetPosterRendererOutputsHighResProof() {
        let sample = PlataStarterPhoto.create()
        let frames = (1...5).map { idx in
            SuperSnapFrame(
                id: UUID(),
                frameIndex: idx,
                capturedAt: Date(),
                focusDistanceLabel: "2.5m",
                shutterLabel: "1/500s",
                iso: 400,
                evBias: -0.5,
                rollDegrees: 0.2,
                isBlurWarning: false,
                imageFileName: "f\(idx).jpg",
                thumbFileName: "t\(idx).jpg",
                mark: idx == 1 ? .keeper : (idx == 2 ? .print : (idx == 3 ? .reject : .none))
            )
        }
        let roll = SuperSnapRoll(
            id: UUID(),
            createdAt: Date(),
            developedAt: Date(),
            format: .roll24,
            stockId: "street_400",
            stockCode: "STREET 400",
            filterRawValue: "OFF",
            frames: frames
        )
        XCTAssertEqual(roll.frames[0].frameCode, "1A")
        XCTAssertEqual(roll.counterLabel, "005 / 024")
        let poster = ContactSheetPosterRenderer.render(roll: roll) { _ in sample }
        XCTAssertEqual(Int(poster.size.width), 1680)
        XCTAssertGreaterThan(poster.size.height, 900)
        XCTAssertNil(ContactSheetPosterRenderer.completePage(roll) { $0.frameIndex == 3 ? nil : sample })
    }

    @MainActor
    func testV192FullNineLanguageBundleLoadedAndTranslatesAllCoreScreens() {
        let prevLang = PlataL10n.shared.language
        defer { PlataL10n.shared.language = prevLang }

        let table = PlataL10n.phraseTable
        XCTAssertGreaterThanOrEqual(table.count, 875, "Bundled plata_l10n_9lang.json must contain >= 875 localized phrases across 19 locales")

        let targetLangCodes = [
            "zh-Hant", "en", "ja", "ko", "de", "fr", "es", "it",
            "pt", "ru", "tr", "th", "id", "vi", "nl", "pl", "sv", "ar"
        ]
        for (zhKey, translations) in table {
            for code in targetLangCodes {
                let val = translations[code]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                XCTAssertFalse(val.isEmpty, "Missing non-empty \(code) translation for key '\(zhKey)'")
            }
        }

        // Core screen sample keys: Settings, Camera, Darkroom, Super-Snap, Contact Sheet
        let coreKeys = [
            "机身设置与诊断",
            "机械音效",
            "胶卷盒与对比图",
            "曝光已锁定 · AE-L",
            "双浴补偿显影（大光比高光耗尽刹车）",
            "DODGE & BURN · 物理线性加减光",
            "触即击发 · 左右横滑盲切估焦 · 长按上方瞥视",
            "显影定影中 · 银盐接触印相表生成",
            "暗房调色卡",
            "个人署名"
        ]
        let nonSimplifiedLocales: [AppLanguage] = [
            .zhHant, .en, .ja, .ko, .de, .fr, .es, .it,
            .pt, .ru, .tr, .th, .idLang, .vi, .nl, .pl, .sv, .ar
        ]
        for lang in nonSimplifiedLocales {
            for key in coreKeys {
                let localized = PlataL10n.translate(key, in: lang)
                XCTAssertFalse(localized.isEmpty, "Empty translation for '\(key)' in \(lang.rawValue)")
                if lang != .zhHant {
                    XCTAssertNotEqual(localized, key, "Expected non-Chinese translation for '\(key)' in \(lang.rawValue)")
                }
            }
        }

        // Spot-check authentic photography terminology across all 8 target locales
        XCTAssertEqual(PlataL10n.translate("机身设置与诊断", in: .en), "Instrument & Diagnostics")
        XCTAssertEqual(PlataL10n.translate("机械音效", in: .ja), "機械シャッター音")
        XCTAssertEqual(PlataL10n.translate("机械音效", in: .de), "Mechanische Geräusche")
        XCTAssertEqual(PlataL10n.translate("胶卷盒与对比图", in: .ko), "필름 박스 및 비교")
        XCTAssertEqual(PlataL10n.translate("胶卷盒与对比图", in: .fr), "Boîtes & comparatif")
        XCTAssertEqual(PlataL10n.translate("导出印相表", in: .es), "Exportar hoja")
        XCTAssertEqual(PlataL10n.translate("导出印相表", in: .it), "Esporta provino")
        XCTAssertEqual(PlataL10n.translate("机身设置与诊断", in: .zhHant), "機身設定與診斷")

        // Verify reactive Model getters follow active language switches immediately
        let monoStock = FilmStock.builtInStocks.first(where: { $0.id == "mono_m" })!
        let streetStock = FilmStock.builtInStocks.first(where: { $0.id == "street_400" })!
        let infraStock = FilmStock.builtInStocks.first(where: { $0.id == "infra_400" })!
        PlataL10n.shared.language = .en
        XCTAssertEqual(OpticalColorFilter.r25.localizedTitle, "R25 Red")
        XCTAssertEqual(OpticalColorFilter.bm.localizedTitle, "BM Black Mist")
        XCTAssertEqual(OpticalColorFilter.st.localizedTitle, "ST Star 4×")
        XCTAssertEqual(DarkroomChemistryMode.twoBathComp.shortZh, "2-Bath")
        XCTAssertEqual(PrintMatStyle.museumMat.shortZh, "Mat")
        XCTAssertEqual(SuperSnapRollFormat.roll36.shortLabel, "36 EXP")
        XCTAssertEqual(ScreenOrientationMode.auto.shortBadge, "Pro")
        XCTAssertEqual(ScreenOrientationMode.standard.shortBadge, "Standard")
        XCTAssertEqual(ScreenOrientationMode.portrait.shortBadge, "Locked")
        XCTAssertEqual(monoStock.displayName, "Bare Mono 125")
        XCTAssertEqual(streetStock.displayName, "Reportage 400")
        XCTAssertEqual(infraStock.displayName, "Infrared 400")
        XCTAssertNotEqual(streetStock.summary, "经典高蓝敏立方形银盐与舒展宽容中灰，全天候耐拉纪实基准。")

        PlataL10n.shared.language = .ja
        XCTAssertEqual(OpticalColorFilter.y2.localizedTitle, "Y2 黄フィルター")
        XCTAssertEqual(OpticalColorFilter.bm.localizedTitle, "BM ブラックミスト")
        XCTAssertEqual(OpticalColorFilter.st.localizedTitle, "ST クロスフィルター")
        XCTAssertEqual(monoStock.displayName, "モノクローム 125")
        XCTAssertEqual(infraStock.displayName, "赤外線 400")

        PlataL10n.shared.language = .zhHans
        XCTAssertEqual(streetStock.displayName, "纪实全色 400")
        XCTAssertEqual(SuperSnapRollFormat.sessionBag.shortLabel, "暗袋 ∞")
    }

    private func averageLuma(of image: UIImage) throws -> Double {
        let cg = try XCTUnwrap(image.cgImage)
        let w = 64
        let h = 48
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "PLATA.Test", code: 1)
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            sum += (0.2126 * Double(bytes[i]) + 0.7152 * Double(bytes[i + 1]) + 0.0722 * Double(bytes[i + 2])) / 255.0
        }
        return sum / Double(w * h)
    }

    func testCloudDiagnosticsPayloadSchemaAndPrivacyDefaults() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("plata-diag-cloud-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let logger = LaunchDiagnosticsLogger(storageDirectory: tempDir, maxSessions: 10)
        logger.startNewLaunchSession(metalDeviceName: "Apple A12 GPU")
        logger.log(category: "Camera", level: .warning, "Simulated low memory warning")
        logger.log(category: "Export", level: .error, "Simulated write failure")

        let payload = logger.buildCloudPayload(triggerKind: "manual")
        XCTAssertEqual(payload.platform, "iOS")
        XCTAssertEqual(payload.triggerKind, "manual")
        XCTAssertEqual(payload.gpuName, "Apple A12 GPU")
        XCTAssertEqual(payload.launchCount, 1)
        XCTAssertEqual(payload.warningsCount, 1)
        XCTAssertEqual(payload.errorsCount, 1)
        XCTAssertTrue(payload.structuredEvents.contains(where: { $0.category == "Camera" && $0.level == "WARN" && $0.count == 1 }))
        XCTAssertTrue(payload.structuredEvents.contains(where: { $0.category == "Export" && $0.level == "ERROR" && $0.count == 1 }))

        // Verify JSON serialization produces strictly allowlisted Cloudflare Worker keys (zero free-form text)
        let data = try JSONEncoder().encode(payload)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["platform"] as? String, "iOS")
        XCTAssertEqual(obj["triggerKind"] as? String, "manual")
        XCTAssertNil(obj["reportText"])
        XCTAssertNil(obj["userNote"])
        XCTAssertEqual(obj["warningsCount"] as? Int, 1)
        XCTAssertEqual(obj["errorsCount"] as? Int, 1)

        // Verify unknown triggerKind normalizes safely to "manual"
        let normalized = logger.buildCloudPayload(triggerKind: "unexpected")
        XCTAssertEqual(normalized.triggerKind, "manual")

        // Verify localization collision fix: "关闭" -> "Close" in EN, "已关闭" -> "Off" in EN
        XCTAssertEqual(PlataL10n.translate("关闭", in: .en), "Close")
        XCTAssertEqual(PlataL10n.translate("已关闭", in: .en), "Off")
        XCTAssertEqual(PlataL10n.translate("一键上报给开发者", in: .en), "Send Log to Dev")
        XCTAssertEqual(PlataL10n.translate("Ag47 落款", in: .en), "Ag47 Mark")
        XCTAssertEqual(PlataL10n.translate("出片台", in: .en), "Print Room")
    }

    func testExhibitionPlaqueSpecRendersArchivalPrintWithSwatchesAndNote() throws {
        let img = PlataStarterPhoto.create()
        var params = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" })).params
        params.matStyle = .museumMat
        params.addDarkroomBorder = true
        params.toning = .selenium
        let cfg = MonochromeRenderConfig(params: params, filter: .y2)
        let plaque = ExhibitionPlaqueSpec(
            showFilmInfo: true,
            showTonalSwatches: true,
            showBrandStamp: true,
            artistNote: "Rain at Shinjuku",
            stockCode: "STREET 400",
            filterCode: "Y2",
            toningCode: "SELENIUM",
            paramsReadout: "HI +1.0  SH -0.5",
            dateStamp: "2026.12.06"
        )
        XCTAssertTrue(plaque.hasAnyContent)
        XCTAssertEqual(ExhibitionPlaqueSpec.swatchColors(for: .selenium).count, 7)

        let out = try XCTUnwrap(
            MonochromeEngine.shared.renderFinalPrint(
                source: img,
                format: .threeFour,
                config: cfg,
                longEdge: 800,
                plaque: plaque
            )
        )
        XCTAssertEqual(Int(out.size.width) % 16, 0)
        XCTAssertEqual(Int(out.size.height) % 16, 0)
        XCTAssertGreaterThan(out.size.height, 800)
    }

    func testTapToFocusViewToDeviceCoordinateMappingAllOrientations() {
        // Portrait (90 deg clockwise): visual top-left (0,0) -> sensor bottom-left (0,1); visual top-right (1,0) -> sensor top-left (0,0)
        let pTL = CameraSessionManager.mapViewPointToDevicePoint(CGPoint(x: 0.0, y: 0.0), rotationAngle: 90)
        XCTAssertEqual(pTL.x, 0.0, accuracy: 0.001)
        XCTAssertEqual(pTL.y, 1.0, accuracy: 0.001)

        let pTR = CameraSessionManager.mapViewPointToDevicePoint(CGPoint(x: 1.0, y: 0.0), rotationAngle: 90)
        XCTAssertEqual(pTR.x, 0.0, accuracy: 0.001)
        XCTAssertEqual(pTR.y, 0.0, accuracy: 0.001)

        let pCenter = CameraSessionManager.mapViewPointToDevicePoint(CGPoint(x: 0.5, y: 0.5), rotationAngle: 90)
        XCTAssertEqual(pCenter.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(pCenter.y, 0.5, accuracy: 0.001)

        // Landscape Right (0 deg): identity
        let l0 = CameraSessionManager.mapViewPointToDevicePoint(CGPoint(x: 0.25, y: 0.75), rotationAngle: 0)
        XCTAssertEqual(l0.x, 0.25, accuracy: 0.001)
        XCTAssertEqual(l0.y, 0.75, accuracy: 0.001)

        // Landscape Left (180 deg): inverted both axes
        let l180 = CameraSessionManager.mapViewPointToDevicePoint(CGPoint(x: 0.25, y: 0.75), rotationAngle: 180)
        XCTAssertEqual(l180.x, 0.75, accuracy: 0.001)
        XCTAssertEqual(l180.y, 0.25, accuracy: 0.001)

        // Upside Down (270 deg)
        let l270 = CameraSessionManager.mapViewPointToDevicePoint(CGPoint(x: 0.2, y: 0.8), rotationAngle: 270)
        XCTAssertEqual(l270.x, 0.2, accuracy: 0.001)
        XCTAssertEqual(l270.y, 0.2, accuracy: 0.001)
    }

    func testV270TruePhysicsShutterPriorityAndFocalModes() {
        XCTAssertEqual(ShutterSpeedMode.allCases.map(\.shortLabel), ["1/1000", "1/250", "A", "1/15", "1/4"])
        XCTAssertNil(ShutterSpeedMode.auto.targetDurationSeconds)
        XCTAssertEqual(ShutterSpeedMode.s1_1000.targetDurationSeconds ?? 0, 0.001, accuracy: 0.00001)
        XCTAssertEqual(ShutterSpeedMode.s1_250.targetDurationSeconds ?? 0, 0.004, accuracy: 0.00001)
        XCTAssertEqual(ShutterSpeedMode.s1_15.targetDurationSeconds ?? 0, 1.0 / 15.0, accuracy: 0.0001)
        XCTAssertEqual(ShutterSpeedMode.s1_4.targetDurationSeconds ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertFalse(ShutterSpeedMode.s1_1000.isMotionBlurStop)
        XCTAssertFalse(ShutterSpeedMode.auto.isMotionBlurStop)
        XCTAssertTrue(ShutterSpeedMode.s1_15.isMotionBlurStop)
        XCTAssertTrue(ShutterSpeedMode.s1_4.isMotionBlurStop)
        XCTAssertGreaterThanOrEqual(ShutterSpeedMode.s1_4.virtualNDFrameCount, 6)

        XCTAssertEqual(FocalLengthMode.allCases, [.classic, .native])
        XCTAssertTrue([HardwarePipelineTier.highSpeedOptical, .flagshipAdaptive].contains(HardwarePipelineTier.current))
    }

    @MainActor
    func testV280GalleryMountingStylesCropTransformAndPurePlaque() throws {
        let prevLang = PlataL10n.shared.language
        PlataL10n.shared.language = .zhHans
        defer { PlataL10n.shared.language = prevLang }

        // 1) All 7 curated mounting styles + Codable migration from legacy "卡纸"/"黑框"
        XCTAssertEqual(PrintMatStyle.allCases.count, 7)
        XCTAssertTrue(PrintMatStyle.obsidianMat.isDarkMount)
        XCTAssertTrue(PrintMatStyle.filmStrip.isDarkMount)
        XCTAssertFalse(PrintMatStyle.museumMat.isDarkMount)
        XCTAssertFalse(PrintMatStyle.filmStrip.supportsExhibitionPlaque)
        XCTAssertTrue(PrintMatStyle.obsidianMat.supportsExhibitionPlaque)
        XCTAssertTrue(PrintMatStyle.doubleRule.supportsExhibitionPlaque)
        XCTAssertTrue(PrintMatStyle.instantPlate.supportsExhibitionPlaque)

        let legacyMat = try JSONDecoder().decode(PrintMatStyle.self, from: Data("\"卡纸\"".utf8))
        let legacyCarrier = try JSONDecoder().decode(PrintMatStyle.self, from: Data("\"黑框\"".utf8))
        XCTAssertEqual(legacyMat, .museumMat)
        XCTAssertEqual(legacyCarrier, .filedCarrier)

        // 2) Social media aspect hints & PrintCropTransform math
        XCTAssertEqual(PrintCropAspect.square.socialHint, "IG 方图")
        XCTAssertEqual(PrintCropAspect.threeFour.socialHint, "小红书")
        XCTAssertEqual(PrintCropAspect.fourFive.socialHint, "IG 竖图")

        var crop = PrintCropTransform()
        XCTAssertTrue(crop.isIdentity)
        XCTAssertEqual(crop.resolvedRatio(baseFormat: .threeFour), 0.75, accuracy: 0.001)
        crop.rotateClockwise()
        XCTAssertEqual(crop.resolvedRatio(baseFormat: .threeFour), 4.0 / 3.0, accuracy: 0.001)
        crop.straightenDegrees = 10.0
        let scale10 = crop.straightenAutoScale(for: 4.0 / 3.0)
        XCTAssertGreaterThan(scale10, 1.15)

        // 3) Offscreen render of 35mm Sprocket Strip & Obsidian Dark Mat with cropTransform
        let img = PlataStarterPhoto.create()
        for style in [PrintMatStyle.filmStrip, .obsidianMat, .doubleRule, .instantPlate] {
            var p = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "street_400" })).params
            p.matStyle = style
            p.addDarkroomBorder = true
            let cfg = MonochromeRenderConfig(params: p, filter: .o2)
            let plaque = ExhibitionPlaqueSpec(
                showFilmInfo: true,
                showTonalSwatches: true,
                showBrandStamp: true,
                artistNote: "Gallery Test",
                stockCode: "STREET 400",
                filterCode: "O2",
                toningCode: "SILVER",
                paramsReadout: "",
                dateStamp: "2026.12.07"
            )
            let out = try XCTUnwrap(
                MonochromeEngine.shared.renderFinalPrint(
                    source: img,
                    format: .threeFour,
                    config: cfg,
                    longEdge: 640,
                    plaque: plaque,
                    cropTransform: crop
                )
            )
            XCTAssertEqual(Int(out.size.width) % 16, 0)
            XCTAssertEqual(Int(out.size.height) % 16, 0)
        }
    }

    func testStrictOneToOneNativeOpticalFocalDotsAcrossDeviceHardware() {
        // 1) iPhone XS Max: Dual rear lenses (26mm 1x wide + 52mm 2x tele, NO ultra-wide) -> EXACTLY 2 red dots!
        let xsMax = CameraSessionManager.buildAdaptiveFocalStops(
            hasUltraWide: false,
            hasTele: true,
            wideBaseMM: 26,
            switchFactors: [2.0],
            minZoom: 1.0,
            maxZoom: 10.0
        )
        let xsNativeDots = xsMax.classic.filter { $0.isNativeOptical }
        XCTAssertEqual(xsMax.native.count, 2)
        XCTAssertEqual(xsNativeDots.count, 2, "iPhone XS Max has 2 physical lenses and must NEVER show 3 native dots")
        XCTAssertEqual(xsNativeDots.map(\.mm), [26, 52])
        XCTAssertEqual(xsNativeDots.last?.zoomFactor ?? 0, 2.0, accuracy: 0.001, "52mm must engage physical 2.0x tele")
        XCTAssertEqual(xsMax.classic.map(\.mm), [26, 28, 35, 52, 75])

        // 2) iPhone 15 Dual (UltraWide + Wide): 13mm + 24mm -> EXACTLY 2 red dots!
        let ip15 = CameraSessionManager.buildAdaptiveFocalStops(
            hasUltraWide: true,
            hasTele: false,
            wideBaseMM: 24,
            switchFactors: [2.0],
            minZoom: 1.0,
            maxZoom: 10.0
        )
        XCTAssertEqual(ip15.classic.filter { $0.isNativeOptical }.map(\.mm), [13, 24])
        XCTAssertEqual(ip15.classic.map(\.mm), [13, 24, 28, 35, 50])

        // 3) iPhone 15 Pro Triple (13mm + 24mm + 77mm 3x): -> EXACTLY 3 red dots!
        let ip15Pro = CameraSessionManager.buildAdaptiveFocalStops(
            hasUltraWide: true,
            hasTele: true,
            wideBaseMM: 24,
            switchFactors: [2.0, 6.4],
            minZoom: 1.0,
            maxZoom: 15.0
        )
        XCTAssertEqual(ip15Pro.classic.filter { $0.isNativeOptical }.map(\.mm), [13, 24, 77])
        XCTAssertEqual(ip15Pro.classic.map(\.mm), [13, 24, 28, 35, 50, 77])

        // 4) Single-lens iPhone SE / XR (26mm only): -> EXACTLY 1 red dot!
        let single = CameraSessionManager.buildAdaptiveFocalStops(
            hasUltraWide: false,
            hasTele: false,
            wideBaseMM: 26,
            switchFactors: [],
            minZoom: 1.0,
            maxZoom: 5.0
        )
        XCTAssertEqual(single.classic.filter { $0.isNativeOptical }.map(\.mm), [26])
    }

    func testV294DarkroomAnisotropicAspectReframingAndPrintSync() {
        // 1) Portrait 3:4 negative framed in 16:9 easel at 1.0x zoom -> vertical reframing MUST unlock!
        let wideOnPortrait = EaselPanGeometry.compute(imageAspect: 0.75, viewAspect: 16.0 / 9.0, zoom: 1.0)
        XCTAssertTrue(wideOnPortrait.canPan, "16:9 crop on 3:4 photo must allow 1-finger vertical reframing at 1.0x")
        XCTAssertEqual(wideOnPortrait.scaleX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(wideOnPortrait.scaleY, 0.75 / (16.0 / 9.0), accuracy: 0.0005)
        XCTAssertEqual(wideOnPortrait.maxPanX, 0.0, accuracy: 0.0001)
        XCTAssertGreaterThan(wideOnPortrait.maxPanY, 0.28)

        // Exact 1:1 finger tracking + zero black-edge clamp
        let delta = wideOnPortrait.dragDelta(translation: CGSize(width: 80, height: 120), viewportSize: CGSize(width: 320, height: 180), zoom: 1.0)
        let clamped = wideOnPortrait.clamp(delta)
        XCTAssertEqual(clamped.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.y, min(wideOnPortrait.maxPanY, (120.0 / 180.0) * wideOnPortrait.scaleY), accuracy: 0.0005)

        // Bidirectional Darkroom <-> Print Room pan sync must roundtrip cleanly
        let mapped = wideOnPortrait.toPrintCropPan(clamped, zoom: 1.0)
        let roundtrip = wideOnPortrait.fromPrintCropPan(cropPanX: mapped.x, cropPanY: mapped.y, zoom: 1.0)
        XCTAssertEqual(roundtrip.x, clamped.x, accuracy: 0.0005)
        XCTAssertEqual(roundtrip.y, clamped.y, accuracy: 0.0005)

        // 2) Landscape 4:3 negative framed in 3:4 easel at 1.0x zoom -> horizontal reframing MUST unlock!
        let tallOnLandscape = EaselPanGeometry.compute(imageAspect: 4.0 / 3.0, viewAspect: 0.75, zoom: 1.0)
        XCTAssertTrue(tallOnLandscape.canPan, "3:4 crop on 4:3 photo must allow 1-finger horizontal reframing at 1.0x")
        XCTAssertGreaterThan(tallOnLandscape.maxPanX, 0.21)
        XCTAssertEqual(tallOnLandscape.maxPanY, 0.0, accuracy: 0.0001)

        // 3) Matching 3:4 negative in 3:4 easel at 1.0x -> zero slack, cannot pan (prevents black borders)
        let matched = EaselPanGeometry.compute(imageAspect: 0.75, viewAspect: 0.75, zoom: 1.0)
        XCTAssertFalse(matched.canPan)
        XCTAssertEqual(matched.clamp(SIMD2<Float>(0.25, -0.25)), .zero)

        // 4) Switching back from 16:9 to 3:4 clamps previous vertical pan cleanly back to zero
        XCTAssertEqual(matched.clamp(clamped), .zero)
    }

    func testAuditA04AsymmetricFlipRotateOrderAndStraightenCornerBounds() {
        // 1) Asymmetric 4-quadrant bitmap golden test: TL=Red, TR=Green, BL=Blue, BR=Yellow.
        // Unified cross-platform order p' = R(90° CW) · S_x · p (mirror first, then CW 90°):
        // Expected result: TL=Yellow, TR=Green, BL=Blue, BR=Red!
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        let quadImg = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40), format: fmt).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(red: 1, green: 0, blue: 0, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 20, height: 20))      // TL = Red
            cg.setFillColor(UIColor(red: 0, green: 1, blue: 0, alpha: 1).cgColor)
            cg.fill(CGRect(x: 20, y: 0, width: 20, height: 20))     // TR = Green
            cg.setFillColor(UIColor(red: 0, green: 0, blue: 1, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 20, width: 20, height: 20))     // BL = Blue
            cg.setFillColor(UIColor(red: 1, green: 1, blue: 0, alpha: 1).cgColor)
            cg.fill(CGRect(x: 20, y: 20, width: 20, height: 20))    // BR = Yellow
        }

        let transformed = MonochromeEngine.applyQuarterRotationAndFlip(
            quadImg,
            quarterTurns: 1,
            isFlippedHorizontal: true
        )
        guard let cg = transformed.cgImage else {
            XCTFail("Transformed image missing CGImage")
            return
        }
        let w = cg.width
        let h = cg.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        func sample(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let i = (y * w + x) * 4
            return (Int(rgba[i]), Int(rgba[i + 1]), Int(rgba[i + 2]))
        }
        let tl = sample(10, 10) // Yellow (255, 255, 0)
        let tr = sample(30, 10) // Green  (0, 255, 0)
        let bl = sample(10, 30) // Blue   (0, 0, 255)
        let br = sample(30, 30) // Red    (255, 0, 0)
        XCTAssertGreaterThan(tl.r, 200); XCTAssertGreaterThan(tl.g, 200); XCTAssertLessThan(tl.b, 50)
        XCTAssertLessThan(tr.r, 50);     XCTAssertGreaterThan(tr.g, 200); XCTAssertLessThan(tr.b, 50)
        XCTAssertLessThan(bl.r, 50);     XCTAssertLessThan(bl.g, 50);     XCTAssertGreaterThan(bl.b, 200)
        XCTAssertGreaterThan(br.r, 200); XCTAssertLessThan(br.g, 50);     XCTAssertLessThan(br.b, 50)

        // 2) Exact audit counterexample: 1:1, 1.0x, 10°, panX=0.075 -> clamped to (0, 0), all 4 corners in [0, 1]^2
        let corners: [(Double, Double)] = [(-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)]
        var squareAt10 = PrintCropTransform(aspect: .square, straightenDegrees: 10.0, cropZoom: 1.0, cropPanX: 0.075, cropPanY: 0.0)
        let sqClamped = squareAt10.clampedPan(srcAspect: 1.0, targetRatio: 1.0)
        XCTAssertEqual(sqClamped.x, 0.0, accuracy: 1e-4)
        XCTAssertEqual(sqClamped.y, 0.0, accuracy: 1e-4)
        for (vx, vy) in corners {
            let pt = squareAt10.inverseMapViewportPoint(vx: vx, vy: vy, srcAspect: 1.0, targetRatio: 1.0)
            XCTAssertGreaterThanOrEqual(pt.u, -1e-6); XCTAssertLessThanOrEqual(pt.u, 1.0 + 1e-6)
            XCTAssertGreaterThanOrEqual(pt.v, -1e-6); XCTAssertLessThanOrEqual(pt.v, 1.0 + 1e-6)
        }

        // 3) Zoomed 1.5x at 10° with panX=0.075 -> preserved, previewShaderPan == inverse center UV offset
        squareAt10.cropZoom = 1.5
        let zClamped = squareAt10.clampedPan(srcAspect: 1.0, targetRatio: 1.0)
        XCTAssertEqual(zClamped.x, 0.075, accuracy: 1e-4)
        let shaderPan = squareAt10.previewShaderPan(srcAspect: 1.0, targetRatio: 1.0)
        let centerUV = squareAt10.inverseMapViewportPoint(vx: 0.0, vy: 0.0, srcAspect: 1.0, targetRatio: 1.0)
        XCTAssertEqual(0.5 - Double(shaderPan.x), centerUV.u, accuracy: 1e-5)
        XCTAssertEqual(0.5 - Double(shaderPan.y), centerUV.v, accuracy: 1e-5)
        for (vx, vy) in corners {
            let pt = squareAt10.inverseMapViewportPoint(vx: vx, vy: vy, srcAspect: 1.0, targetRatio: 1.0)
            XCTAssertGreaterThanOrEqual(pt.u, -1e-6); XCTAssertLessThanOrEqual(pt.u, 1.0 + 1e-6)
            XCTAssertGreaterThanOrEqual(pt.v, -1e-6); XCTAssertLessThanOrEqual(pt.v, 1.0 + 1e-6)
        }
    }

    @MainActor
    func testAuditA09NegativeVaultCorruptIndexPreservationAndAtomicWrite() throws {
        let fm = FileManager.default
        let corruptDir = fm.temporaryDirectory.appendingPathComponent("ag47_vault_corrupt_\(UUID().uuidString)", isDirectory: true)
        let healthyDir = fm.temporaryDirectory.appendingPathComponent("ag47_vault_healthy_\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.removeItem(at: corruptDir)
            try? fm.removeItem(at: healthyDir)
        }
        try fm.createDirectory(at: corruptDir, withIntermediateDirectories: true)
        let corruptPayload = Data("{corrupt-json-index".utf8)
        let corruptIndexURL = corruptDir.appendingPathComponent("index.json")
        try corruptPayload.write(to: corruptIndexURL)

        let img = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { ctx in
            UIColor.gray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }

        // Corrupt index must enter read-only preserved state and NEVER overwrite index.json
        let corruptVault = NegativeVault(vaultDirectory: corruptDir)
        XCTAssertNotEqual(corruptVault.healthState, .healthy)
        XCTAssertNil(corruptVault.saveNegative(image: img, stockId: "street400", filter: .off, format: .threeFour))
        XCTAssertEqual(try Data(contentsOf: corruptIndexURL), corruptPayload, "Corrupt index.json must remain untouched on disk")

        // Healthy vault commits index atomically and caps retention cleanly
        let healthyVault = NegativeVault(vaultDirectory: healthyDir, maxStoredNegatives: 2)
        XCTAssertEqual(healthyVault.healthState, .healthy)
        XCTAssertNotNil(healthyVault.saveNegative(image: img, stockId: "s1", filter: .off, format: .threeFour))
        XCTAssertNotNil(healthyVault.saveNegative(image: img, stockId: "s2", filter: .off, format: .threeFour))
        XCTAssertNotNil(healthyVault.saveNegative(image: img, stockId: "s3", filter: .off, format: .threeFour))
        XCTAssertEqual(healthyVault.negatives.count, 2)
        XCTAssertEqual(healthyVault.negatives.first?.capturedStockId, "s3")

        // Reloading from disk must see the exact committed 2 items
        let reloaded = NegativeVault(vaultDirectory: healthyDir, maxStoredNegatives: 2)
        XCTAssertEqual(reloaded.healthState, .healthy)
        XCTAssertEqual(reloaded.negatives.count, 2)
        XCTAssertEqual(reloaded.negatives.first?.capturedStockId, "s3")
    }

    @MainActor
    func testVaultDeclinesStaleWriterAndMissingIndexWithoutEviction() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let img = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image {
            $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let first = NegativeVault(vaultDirectory: dir, maxStoredNegatives: 1)
        let stale = NegativeVault(vaultDirectory: dir, maxStoredNegatives: 1)
        let item = try XCTUnwrap(first.saveNegative(image: img, stockId: "one", filter: .off, format: .threeFour))
        let url = dir.appendingPathComponent("index.json")
        let index = try Data(contentsOf: url)
        let bytes = try Data(contentsOf: first.imageFileURL(for: item))
        XCTAssertNil(stale.saveNegative(image: img, stockId: "two", filter: .off, format: .threeFour))
        XCTAssertEqual(try Data(contentsOf: url), index)
        try fm.removeItem(at: url)
        XCTAssertNil(first.saveNegative(image: img, stockId: "three", filter: .off, format: .threeFour))
        XCTAssertNotEqual(NegativeVault(vaultDirectory: dir).healthState, .healthy)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), [item.filename])
        XCTAssertEqual(try Data(contentsOf: first.imageFileURL(for: item)), bytes)
    }

    @MainActor
    func testVaultKeepsShutterOrderWhenRAWFinishesLast() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let vault = NegativeVault(vaultDirectory: dir, maxStoredNegatives: 1)
        let early = vault.beginCapture(), later = vault.beginCapture()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image {
            $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let latest = await vault.saveNegativeAsync(image: image, stockId: "2", filter: .off, format: .threeFour, capture: later)
        let old = await vault.saveNegativeAsync(image: image, stockId: "1", filter: .off, format: .threeFour, capture: early)
        XCTAssertNil(old)
        XCTAssertNotNil(latest)
        XCTAssertEqual(NegativeVault(vaultDirectory: dir).latestNegative, latest)
    }

    func testAuditA02ExportMetadataBrandHygiene() throws {
        let img = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        let meta = PrintExportMetadata(stockCode: "STREET 400", filterCode: "R25", toningCode: "NEUTRAL", preset: .social1440)
        guard let data = MonochromeEngine.shared.encodeColorManagedSRGBJPEG(img, quality: 0.9, metadata: meta) else {
            XCTFail("Expected sRGB JPEG data")
            return
        }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            XCTFail("Failed to read encoded JPEG metadata")
            return
        }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let software = tiff?[kCGImagePropertyTIFFSoftware] as? String ?? ""
        XCTAssertTrue(software.contains("Ag47"), "TIFF Software must brand Ag47: \(software)")
        XCTAssertFalse(software.contains("PLATA"), "TIFF Software must not leak PLATA: \(software)")

        let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
        let keywords = iptc?[kCGImagePropertyIPTCKeywords] as? [String] ?? []
        XCTAssertTrue(keywords.contains("Ag47"))
        XCTAssertFalse(keywords.contains("PLATA"))
    }

    func testRound2AuditA02NineLanguageBundleZeroPlataLeak() throws {
        let bundleURL = try XCTUnwrap(Bundle.main.url(forResource: "plata_l10n_9lang", withExtension: "json"))
        let raw = try String(contentsOf: bundleURL, encoding: .utf8)
        XCTAssertFalse(raw.contains("PLATA"), "9-language L10n bundle must contain zero user-visible PLATA leaks")
        // Verify new A17 localized strings exist across all languages
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: [String: String]])
        for requiredKey in ["出片分享台", "进入出片分享台", "进入银盐暗房", "拍摄黑白照片", "取消自拍倒计时"] {
            let translations = try XCTUnwrap(dict[requiredKey], "Missing L10n key: \(requiredKey)")
            XCTAssertEqual(translations.count, 18, "Key \(requiredKey) must provide all 18 non-zh-Hans translations")
        }
    }

    func testRound2AuditA04SmallPan0049TriggersTransformAndShiftsPixels() {
        // 4:3 negative cropped to 1:1 with cropPanX = 0.0049 (previously below .005 deadzone!)
        let crop = PrintCropTransform(aspect: .square, cropZoom: 1.0, cropPanX: 0.0049, cropPanY: 0.0)
        XCTAssertTrue(crop.hasFineTransform, "cropPanX = 0.0049 must trigger hasFineTransform (no 0.005 deadzone)")

        // Render a vertical split negative (left half black, right half white) at 400x300 (4:3)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        let split = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: fmt).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 200, y: 0, width: 200, height: 300))
        }
        let shifted = MonochromeEngine.transformNegativeForPrint(split, baseFormat: .square, transform: crop, targetLongEdge: 400)
        // With panX = +0.0049 on 400px square, boundary moves right by ~2px so x=200 (was white) is now dark!
        guard let cg = shifted.cgImage else { XCTFail("Missing CGImage"); return }
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: -200, y: -200, width: cg.width, height: cg.height))
        XCTAssertLessThan(Int(px[0]), 64, "Exported pixel at x=200 must reflect +0.0049 pan shift")
    }

    @MainActor
    func testRound2AuditA09VaultWriteFailurePreservesPriorNegativesAndSurfacesError() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("ag47_vault_ro_\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? fm.removeItem(at: dir)
        }
        let img = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }

        let vault = NegativeVault(vaultDirectory: dir, maxStoredNegatives: 1)
        let first = try XCTUnwrap(vault.saveNegative(image: img, stockId: "first_keep", filter: .off, format: .threeFour))
        let firstImageURL = dir.appendingPathComponent(first.filename)
        XCTAssertTrue(fm.fileExists(atPath: firstImageURL.path))

        // Make vault directory read-only so subsequent write/atomic index commit fails cleanly
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        let second = vault.saveNegative(image: img, stockId: "second_fail", filter: .off, format: .threeFour)
        XCTAssertNil(second, "Write into read-only vault must return nil")
        XCTAssertNotNil(vault.lastPersistenceError, "Failure must populate lastPersistenceError")
        XCTAssertEqual(vault.negatives.count, 1, "Existing negative list must remain intact")
        XCTAssertEqual(vault.negatives.first?.capturedStockId, "first_keep")
        XCTAssertTrue(fm.fileExists(atPath: firstImageURL.path), "Existing negative file must NOT be deleted on failed save")
    }

    func testRound2AuditA12StructuredCloudPayloadHasNoFreeFormText() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag47_diag_struct_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let logger = LaunchDiagnosticsLogger(storageDirectory: tempDir, maxSessions: 5)
        logger.startNewLaunchSession(metalDeviceName: "Apple Test GPU")
        logger.log(category: "Camera", level: .warning, "Sensitive secret /Users/alice/private.jpg test@example.com")
        logger.log(category: "ArbitraryUserFreeTextCat", level: .error, "Should map strictly to Other")

        let payload = logger.buildCloudPayload(triggerKind: "auto_prev_session")
        let encoded = try JSONEncoder().encode(payload)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        XCTAssertFalse(jsonStr.contains("reportText"))
        XCTAssertFalse(jsonStr.contains("userNote"))
        XCTAssertFalse(jsonStr.contains("alice"))
        XCTAssertFalse(jsonStr.contains("test@example.com"))
        XCTAssertFalse(jsonStr.contains("ArbitraryUserFreeTextCat"))
        XCTAssertTrue(jsonStr.contains("structuredEvents"))
        XCTAssertEqual(payload.platform, "iOS")
        XCTAssertEqual(payload.triggerKind, "auto_prev_session")
        XCTAssertFalse(payload.osVersion.contains("."), "osVersion must be major-only (e.g. 'iOS 18'), got \(payload.osVersion)")
        XCTAssertTrue(payload.structuredEvents.contains(where: { $0.category == "Other" && $0.level == "ERROR" && $0.count == 1 }))
        XCTAssertEqual(payload.warningsCount, 1)
        XCTAssertEqual(payload.errorsCount, 1)
    }

    func testFrontAndBackCameraLandscapeVideoRotationAngles() {
        // Rear camera sensor 0° aligns with .landscapeRight (notch left), 180° with .landscapeLeft (notch right)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .portrait, isFrontCamera: false), 90)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .portraitUpsideDown, isFrontCamera: false), 270)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .landscapeRight, isFrontCamera: false), 0)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .landscapeLeft, isFrontCamera: false), 180)

        // Front camera faces the opposite side -> 180° opposite in landscape so live preview & capture stay upright
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .portrait, isFrontCamera: true), 90)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .portraitUpsideDown, isFrontCamera: true), 270)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .landscapeRight, isFrontCamera: true), 180)
        XCTAssertEqual(CameraSessionManager.videoRotationAngle(for: .landscapeLeft, isFrontCamera: true), 0)
    }

    @MainActor
    func testShaderVignetteGrainModeAndBaseTintCapabilities() throws {
        // 1. Verify backward-compatible Codable decoding when new fields are absent from legacy saved recipes
        let legacyJSON = #"{"highlights":0,"shadows":0,"grade":0,"grain":0}"#
        let decoded = try JSONDecoder().decode(DarkroomRecipeParams.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.vignetteStrength, 0.16, accuracy: 0.0001)
        XCTAssertEqual(decoded.grainLumaMode, .midtonePeak)
        XCTAssertEqual(decoded.baseTint, .neutral)

        // 2. Verify all 10 Deep-Research candidate tonal profiles render cleanly on real Metal GPU
        let candidates: [(String, DarkroomRecipeParams)] = [
            ("01_leica_mono", DarkroomRecipeParams(
                filmWeightR: 0.326, filmWeightG: 0.380, filmWeightB: 0.294,
                blackFloor: 0.008, whiteCeil: 0.976, pivotEV: -0.04, baseContrast: 1.02, nu: 1.42, eps: 0.0020,
                filmSoftness: 0.02, callierQ: 0.26, acutanceAmount: 0.34, acutanceRadius: 4.6,
                halationThresh: 1.05, halationGlow: 0.04, halationRadiusFrac: 0.006,
                grainStrength: 0.012, grainSize: 0.75, grainClumpMix: 0.10, grainShadowFloor: 0.08,
                grainMorphology: 0.12, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.24, grainLumaMode: .shadowWeighted, baseTint: .neutral
            )),
            ("02_pentax_mono", DarkroomRecipeParams(
                filmWeightR: 0.326, filmWeightG: 0.380, filmWeightB: 0.294,
                blackFloor: 0.002, whiteCeil: 0.994, pivotEV: 0.04, baseContrast: 1.28, nu: 1.02, eps: 0.0014,
                filmSoftness: 0.00, callierQ: 0.20, acutanceAmount: 0.42, acutanceRadius: 1.6,
                halationThresh: 1.20, halationGlow: 0.00, halationRadiusFrac: 0.004,
                grainStrength: 0.026, grainSize: 0.88, grainClumpMix: 0.22, grainShadowFloor: 0.10,
                grainMorphology: 0.48, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.10, grainLumaMode: .shadowWeighted, baseTint: .neutral
            )),
            ("03_gr_hi_bw", DarkroomRecipeParams(
                filmWeightR: 0.300, filmWeightG: 0.580, filmWeightB: 0.120,
                blackFloor: 0.000, whiteCeil: 1.000, pivotEV: 0.16, baseContrast: 1.62, nu: 0.58, eps: 0.0008,
                filmSoftness: 0.00, callierQ: 0.30, acutanceAmount: 0.48, acutanceRadius: 2.2,
                halationThresh: 1.30, halationGlow: 0.00, halationRadiusFrac: 0.004,
                grainStrength: 0.058, grainSize: 1.65, grainClumpMix: 0.58, grainShadowFloor: 0.22,
                grainMorphology: 0.94, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 1.12, grainLumaMode: .fullRange, baseTint: .neutral
            )),
            ("04_polaroid_bw", DarkroomRecipeParams(
                filmWeightR: 0.240, filmWeightG: 0.440, filmWeightB: 0.320,
                blackFloor: 0.082, whiteCeil: 0.948, pivotEV: -0.06, baseContrast: 1.36, nu: 0.86, eps: 0.0050,
                filmSoftness: 0.42, callierQ: 0.04, acutanceAmount: -0.22, acutanceRadius: 2.6,
                halationThresh: 0.68, halationGlow: 0.38, halationRadiusFrac: 0.018,
                grainStrength: 0.018, grainSize: 1.10, grainClumpMix: 0.26, grainShadowFloor: 0.14,
                grainMorphology: 0.32, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.78, grainLumaMode: .midtonePeak, baseTint: .polaroidWarmCream
            )),
            ("05_instax_mono", DarkroomRecipeParams(
                filmWeightR: 0.320, filmWeightG: 0.580, filmWeightB: 0.100,
                blackFloor: 0.046, whiteCeil: 0.988, pivotEV: 0.06, baseContrast: 1.46, nu: 0.72, eps: 0.0032,
                filmSoftness: 0.22, callierQ: 0.04, acutanceAmount: -0.06, acutanceRadius: 1.8,
                halationThresh: 0.88, halationGlow: 0.06, halationRadiusFrac: 0.008,
                grainStrength: 0.006, grainSize: 0.75, grainClumpMix: 0.10, grainShadowFloor: 0.06,
                grainMorphology: 0.08, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.48, grainLumaMode: .shadowWeighted, baseTint: .instaxCoolCyan
            )),
            ("06_acros_frost", DarkroomRecipeParams(
                filmWeightR: 0.280, filmWeightG: 0.610, filmWeightB: 0.110,
                blackFloor: 0.004, whiteCeil: 0.992, pivotEV: -0.04, baseContrast: 1.22, nu: 1.48, eps: 0.0018,
                filmSoftness: 0.00, callierQ: 0.18, acutanceAmount: 0.32, acutanceRadius: 1.8,
                halationThresh: 1.10, halationGlow: 0.02, halationRadiusFrac: 0.005,
                grainStrength: 0.026, grainSize: 0.92, grainClumpMix: 0.24, grainShadowFloor: 0.16,
                grainMorphology: 0.26, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.10, grainLumaMode: .shadowWeighted, baseTint: .coolSilverFrost
            )),
            ("07_reportage_400", DarkroomRecipeParams(
                filmWeightR: 0.190, filmWeightG: 0.360, filmWeightB: 0.450,
                blackFloor: 0.012, whiteCeil: 0.980, pivotEV: 0.00, baseContrast: 1.14, nu: 1.24, eps: 0.0024,
                filmSoftness: 0.12, callierQ: 0.22, acutanceAmount: 0.22, acutanceRadius: 2.2,
                halationThresh: 0.92, halationGlow: 0.08, halationRadiusFrac: 0.008,
                grainStrength: 0.040, grainSize: 1.42, grainClumpMix: 0.44, grainShadowFloor: 0.14,
                grainMorphology: 0.80, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.18, grainLumaMode: .midtonePeak, baseTint: .neutral
            )),
            ("08_cine_noir", DarkroomRecipeParams(
                filmWeightR: 0.230, filmWeightG: 0.410, filmWeightB: 0.360,
                blackFloor: 0.014, whiteCeil: 0.964, pivotEV: 0.06, baseContrast: 1.02, nu: 1.28, eps: 0.0026,
                filmSoftness: 0.20, callierQ: 0.24, acutanceAmount: 0.14, acutanceRadius: 6.0,
                halationThresh: 0.78, halationGlow: 0.26, halationRadiusFrac: 0.015,
                grainStrength: 0.032, grainSize: 1.28, grainClumpMix: 0.34, grainShadowFloor: 0.11,
                grainMorphology: 0.62, spectralProfileIndex: -1, toning: .selenium,
                vignetteStrength: 0.26, grainLumaMode: .midtonePeak, baseTint: .neutral
            )),
            ("09_ortho_ink", DarkroomRecipeParams(
                filmWeightR: 0.030, filmWeightG: 0.520, filmWeightB: 0.450,
                blackFloor: 0.004, whiteCeil: 0.992, pivotEV: -0.04, baseContrast: 1.24, nu: 1.34, eps: 0.0016,
                filmSoftness: 0.04, callierQ: 0.12, acutanceAmount: 0.34, acutanceRadius: 1.4,
                halationThresh: 1.15, halationGlow: 0.04, halationRadiusFrac: 0.004,
                grainStrength: 0.014, grainSize: 0.80, grainClumpMix: 0.16, grainShadowFloor: 0.08,
                grainMorphology: 0.16, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.20, grainLumaMode: .shadowWeighted, baseTint: .neutral
            )),
            ("10_night_push_3200", DarkroomRecipeParams(
                filmWeightR: 0.156, filmWeightG: 0.308, filmWeightB: 0.536,
                blackFloor: 0.040, whiteCeil: 0.968, pivotEV: 0.08, baseContrast: 1.26, nu: 0.96, eps: 0.0048,
                filmSoftness: 0.26, callierQ: 0.18, acutanceAmount: -0.06, acutanceRadius: 2.4,
                halationThresh: 0.68, halationGlow: 0.34, halationRadiusFrac: 0.018,
                grainStrength: 0.076, grainSize: 2.25, grainClumpMix: 0.72, grainShadowFloor: 0.26,
                grainMorphology: 0.84, spectralProfileIndex: -1, toning: .silver,
                vignetteStrength: 0.48, grainLumaMode: .fullRange, baseTint: .neutral
            ))
        ]

        if let outDir = ProcessInfo.processInfo.environment["AG47_BLIND_RENDER_DIR"], !outDir.isEmpty {
            let outURL = URL(fileURLWithPath: outDir, isDirectory: true)
            try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
            let scenes: [(String, String)] = [
                ("scene01_portrait", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_01_portrait_color_1796780041250.jpg"),
                ("scene02_street", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_02_street_color_1796780040653.jpg"),
                ("scene03_night", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_03_night_color_1796780040265.jpg")
            ]
            for (sceneKey, srcPath) in scenes {
                guard let img = UIImage(contentsOfFile: srcPath) else {
                    XCTFail("Missing test scene at \(srcPath)")
                    continue
                }
                for (tplKey, params) in candidates {
                    let cfg = MonochromeRenderConfig(params: params, filter: .off, maxAutoGain: 12.0, useSpectralLUT: false)
                    let rendered = try XCTUnwrap(
                        MonochromeEngine.shared.renderFinalPrint(source: img, format: .threeTwo, config: cfg, longEdge: 1440),
                        "Failed Metal render for \(sceneKey) x \(tplKey)"
                    )
                    let data = try XCTUnwrap(rendered.jpegData(compressionQuality: 0.93))
                    try data.write(to: outURL.appendingPathComponent("\(sceneKey)__\(tplKey).jpg"))
                }
            }
        } else if let bmDir = ProcessInfo.processInfo.environment["AG47_BM_TIER_PROOF_DIR"], !bmDir.isEmpty {
            let outURL = URL(fileURLWithPath: bmDir, isDirectory: true)
            try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
            let scenes: [(String, String)] = [
                ("scene01_portrait", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_01_portrait_color_1796780041250.jpg"),
                ("scene02_street", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_02_street_color_1796780040653.jpg"),
                ("scene03_night", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_03_night_color_1796780040265.jpg")
            ]
            let base = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "mono_m" })).params
            var tierA = base
            tierA.halationThresh = 0.64; tierA.halationGlow = 1.15; tierA.halationRadiusFrac = 0.032; tierA.filmSoftness = 0.14; tierA.acutanceAmount = base.acutanceAmount * 0.60
            var tierB = base
            tierB.halationThresh = 0.58; tierB.halationGlow = 1.65; tierB.halationRadiusFrac = 0.042; tierB.filmSoftness = 0.18; tierB.acutanceAmount = base.acutanceAmount * 0.48
            var tierC = base
            tierC.halationThresh = 0.52; tierC.halationGlow = 2.35; tierC.halationRadiusFrac = 0.052; tierC.filmSoftness = 0.22; tierC.acutanceAmount = base.acutanceAmount * 0.35
            let tiers: [(String, DarkroomRecipeParams)] = [
                ("UV", base),
                ("A_mid", tierA),
                ("B_cinema", tierB),
                ("C_dream", tierC)
            ]
            for (sceneKey, srcPath) in scenes {
                guard let img = UIImage(contentsOfFile: srcPath) else { continue }
                for (tKey, p) in tiers {
                    let cfg = MonochromeRenderConfig(params: p, filter: .off, maxAutoGain: 12.0, useSpectralLUT: false)
                    let rendered = try XCTUnwrap(
                        MonochromeEngine.shared.renderFinalPrint(source: img, format: .threeTwo, config: cfg, longEdge: 1440)
                    )
                    try XCTUnwrap(rendered.jpegData(compressionQuality: 0.93))
                        .write(to: outURL.appendingPathComponent("\(sceneKey)__\(tKey).jpg"))
                }
            }
        } else if let proofDir = ProcessInfo.processInfo.environment["AG47_FILTER_PROOF_DIR"], !proofDir.isEmpty {
            let outURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
            let scenes: [(String, String)] = [
                ("scene01_portrait", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_01_portrait_color_1796780041250.jpg"),
                ("scene02_street", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_02_street_color_1796780040653.jpg"),
                ("scene03_night", "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/test_scene_03_night_color_1796780040265.jpg")
            ]
            let monoStock = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "mono_m" }))
            let infraStock = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "infra_400" }))
            let cases: [(String, FilmStock, OpticalColorFilter)] = [
                ("UV", monoStock, .off),
                ("BM", monoStock, .bm),
                ("ST", monoStock, .st),
                ("INFRA400", infraStock, .off)
            ]
            for (sceneKey, srcPath) in scenes {
                guard let img = UIImage(contentsOfFile: srcPath) else {
                    XCTFail("Missing test scene at \(srcPath)")
                    continue
                }
                for (cKey, stock, filter) in cases {
                    let cfg = MonochromeRenderConfig(params: stock.params, filter: filter, maxAutoGain: 12.0, useSpectralLUT: false)
                    let rendered = try XCTUnwrap(
                        MonochromeEngine.shared.renderFinalPrint(source: img, format: .threeTwo, config: cfg, longEdge: 1440),
                        "Failed Metal Plan-B proof render for \(sceneKey) x \(cKey)"
                    )
                    let data = try XCTUnwrap(rendered.jpegData(compressionQuality: 0.93))
                    try data.write(to: outURL.appendingPathComponent("\(sceneKey)__\(cKey).jpg"))
                }
            }
        } else if MonochromeEngine.shared.device != nil {
            let sample = PlataStarterPhoto.create(width: 480, height: 320)
            let grCfg = MonochromeRenderConfig(params: candidates[2].1, filter: .off, maxAutoGain: 12.0, useSpectralLUT: false)
            let polCfg = MonochromeRenderConfig(params: candidates[3].1, filter: .off, maxAutoGain: 12.0, useSpectralLUT: false)
            let bmCfg = MonochromeRenderConfig(params: candidates[0].1, filter: .bm, maxAutoGain: 12.0, useSpectralLUT: false)
            let stCfg = MonochromeRenderConfig(params: candidates[0].1, filter: .st, maxAutoGain: 12.0, useSpectralLUT: false)
            let infraParams = try XCTUnwrap(FilmStock.builtInStocks.first(where: { $0.id == "infra_400" })).params
            let irStockCfg = MonochromeRenderConfig(params: infraParams, filter: .off, maxAutoGain: 12.0, useSpectralLUT: false)
            XCTAssertNotNil(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeTwo, config: grCfg, longEdge: 480))
            XCTAssertNotNil(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeTwo, config: polCfg, longEdge: 480))
            XCTAssertNotNil(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeTwo, config: bmCfg, longEdge: 480))
            XCTAssertNotNil(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeTwo, config: stCfg, longEdge: 480))
            XCTAssertNotNil(MonochromeEngine.shared.renderFinalPrint(source: sample, format: .threeTwo, config: irStockCfg, longEdge: 480))
        }
    }

    func testV2911ProposalDFilterMoodAndThreeTierPerformanceProfile() {
        // #884: Every optical filter has non-empty photography mood tagline & spec badge
        for f in OpticalColorFilter.allCases {
            XCTAssertFalse(f.moodTaglineZh.isEmpty, "Filter \(f.rawValue) missing moodTaglineZh")
            XCTAssertFalse(f.opticalSpecBadge.isEmpty, "Filter \(f.rawValue) missing opticalSpecBadge")
        }
        XCTAssertTrue(OpticalColorFilter.bm.prefersNightSample)
        XCTAssertTrue(OpticalColorFilter.st.prefersNightSample)
        XCTAssertFalse(OpticalColorFilter.r25.prefersNightSample)

        // #886: Universal 2.0x live viewfinder scale across all iPhone tiers + monotonic tier headroom
        for tier in DevicePerformanceTier.allCases {
            XCTAssertLessThanOrEqual(tier.liveViewfinderMaxScale, 2.0)
            XCTAssertGreaterThanOrEqual(tier.liveViewfinderMaxScale, 1.0)
        }
        XCTAssertLessThan(DevicePerformanceTier.classic.darkroomPreviewMaxEdge, DevicePerformanceTier.balanced.darkroomPreviewMaxEdge)
        XCTAssertLessThan(DevicePerformanceTier.balanced.darkroomPreviewMaxEdge, DevicePerformanceTier.flagship.darkroomPreviewMaxEdge)
        XCTAssertLessThan(DevicePerformanceTier.classic.liveHalationMaxCascades, DevicePerformanceTier.flagship.liveHalationMaxCascades)
        XCTAssertLessThan(DevicePerformanceTier.classic.maxConcurrentCaptures, DevicePerformanceTier.flagship.maxConcurrentCaptures)
    }

    @MainActor
    func testPrintTrialPersistsAfterTwoExportsAndStopsAfterFive() throws {
        let suite = "ag47-prints-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StoreManager(defaults: defaults)
        XCTAssertEqual(store.remainingFreePrints, 5)
        store.recordDarkroomPrintUsed()
        store.recordDarkroomPrintUsed()
        let reopened = StoreManager(defaults: defaults)
        XCTAssertEqual(reopened.remainingFreePrints, 3)
        XCTAssertEqual(reopened.totalSuccessfulPrints, 2)
        for _ in 0..<3 {
            XCTAssertTrue(reopened.canExportFromDarkroom)
            reopened.recordDarkroomPrintUsed()
        }
        XCTAssertEqual(reopened.remainingFreePrints, 0)
        XCTAssertEqual(reopened.totalSuccessfulPrints, 5)
        XCTAssertFalse(reopened.canExportFromDarkroom)
        XCTAssertEqual(reopened.lockedPrintExportContext(matStyle: .museumMat, showBrandStamp: true, dualCardExport: false),
                       .darkroomPrints)
    }

    @MainActor
    func testAg47PlusPersonalSignatureGating() throws {
        let suite = "ag47-signature-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sm = StoreManager(defaults: defaults)
        sm.simulateFreeTierPreview = true

        // Free Gallery White Mount + visible brand stamp + empty signature -> unlocked!
        XCTAssertNil(sm.lockedPrintExportContext(
            matStyle: .museumMat,
            showBrandStamp: true,
            dualCardExport: false,
            artistNote: ""
        ))

        // Non-empty personal signature on mounted border -> requires Ag47+!
        let ctx = sm.lockedPrintExportContext(
            matStyle: .museumMat,
            showBrandStamp: true,
            dualCardExport: false,
            artistNote: "— Tokyo, 2026"
        )
        XCTAssertEqual(ctx, Ag47PaywallContext.brandStamp)
    }

    func testP02CompanionArchiveSerialQueueEnforcesSingleInFlightFIFO() async {
        // 【并发与顺序回归测试】验证伴生原片串行限流队列在连续入队 6 项任务时，
        // 严格保证同一时刻最多仅 1 项在执行（杜绝多张 12MP–48MP 全彩大图并发编码 OOM）且保持 FIFO 顺序。
        actor Tracker {
            var active = 0
            var maxConcurrent = 0
            var completedOrder: [Int] = []

            func enter() {
                active += 1
                if active > maxConcurrent {
                    maxConcurrent = active
                }
            }

            func leave(_ index: Int) {
                active -= 1
                completedOrder.append(index)
            }
        }

        let queue = CompanionArchiveSerialQueue()
        let tracker = Tracker()

        for idx in 0..<6 {
            await queue.enqueue {
                await tracker.enter()
                try? await Task.sleep(nanoseconds: 20_000_000)
                await tracker.leave(idx)
            }
        }

        await queue.drain()

        let maxConcurrentObserved = await tracker.maxConcurrent
        let completedOrder = await tracker.completedOrder
        XCTAssertEqual(maxConcurrentObserved, 1, "CompanionArchiveSerialQueue must never run more than 1 archive job concurrently")
        XCTAssertEqual(completedOrder, [0, 1, 2, 3, 4, 5], "CompanionArchiveSerialQueue must preserve strict FIFO ordering")
    }

    func testP02OriginalSpoolDeduplicatesQueuedAndExecutingImportsAndAllowsRetry() async {
        actor Gate {
            var opened = false
            var waiting: [CheckedContinuation<Void, Never>] = []

            func wait() async {
                guard !opened else { return }
                await withCheckedContinuation { waiting.append($0) }
            }

            func open() {
                opened = true
                let current = waiting
                waiting.removeAll()
                for continuation in current { continuation.resume() }
            }
        }
        actor Journal {
            var count = 0
            func imported() { count += 1 }
        }
        let spool = MonochromeEngine.OriginalSpool()
        let queue = CompanionArchiveSerialQueue()
        let unblockQueue = Gate()
        let importStarted = Gate()
        let unblockImport = Gate()
        let journal = Journal()
        let file = URL(fileURLWithPath: "/tmp/ag47-test/Ag47_COLOR_Test.jpg")
        let alias = URL(fileURLWithPath: "/tmp/ag47-test/../ag47-test/Ag47_COLOR_Test.jpg")

        await queue.enqueue { await unblockQueue.wait() }
        let first = await spool.enqueue(file, on: queue) { _ in
            await journal.imported()
            await importStarted.open()
            await unblockImport.wait()
        }
        let whileQueued = await spool.enqueue(alias, on: queue) { _ in await journal.imported() }
        XCTAssertTrue(first)
        XCTAssertFalse(whileQueued)

        await unblockQueue.open()
        await importStarted.wait()
        let duringImport = await spool.enqueue(alias, on: queue) { _ in await journal.imported() }
        XCTAssertFalse(duringImport)
        await unblockImport.open()
        await queue.drain()
        let beforeRetry = await journal.count
        XCTAssertEqual(beforeRetry, 1)

        // 模拟系统照片写入失败后原文件仍在：结束首轮后同一路径允许重新归档。
        let retry = await spool.enqueue(file, on: queue) { _ in await journal.imported() }
        XCTAssertTrue(retry)
        await queue.drain()
        let afterRetry = await journal.count
        XCTAssertEqual(afterRetry, 2)
    }

    func testPrintSignatureKeepsDistinctFloatsAndFieldBoundaries() {
        func signature(_ seed: Float, _ gain: Float, _ crop: String, _ plaque: String) -> String {
            PrintExportSignatureBuilder.build(negativeIdentity: "N", stockId: "S", filterCode: "F",
                formatCode: "4:5", presetCode: "full", grainSeed: seed, maxAutoGain: gain, useSpectralLUT: false,
                paramsDescriptor: "p", cropDescriptor: crop, plaqueDescriptor: plaque)
        }
        let original = signature(1, 2, "a|b", "c")
        XCTAssertNotEqual(original, signature(Float(1).nextUp, 2, "a|b", "c"))
        XCTAssertNotEqual(original, signature(1, Float(2).nextUp, "a|b", "c"))
        XCTAssertNotEqual(original, signature(1, 2, "a", "b|c"))
        XCTAssertEqual(original, signature(1, 2, "a|b", "c"))
    }

    func testOptionAPrintExportCacheReuseAfterExposeAndShare() {
        var cache = PrintExportIdempotencyCache<String>()
        let sig = PrintExportSignatureBuilder.build(
            negativeIdentity: "neg-001",
            stockId: "street_400",
            filterCode: "OFF",
            formatCode: "4:5",
            presetCode: "social1440",
            grainSeed: 123.456,
            maxAutoGain: 1.5,
            useSpectralLUT: true,
            paramsDescriptor: "ev=0.0,grade=2.5,mat=museum",
            cropDescriptor: "aspect=original,rot=0",
            plaqueDescriptor: "info=1,brand=1"
        )

        // Fresh state: share must trigger expose + save
        XCTAssertNil(cache.reusableForShare(signature: sig))
        XCTAssertTrue(cache.shouldSaveToGallery(for: sig))

        // After exposeSave commits to Photos, share immediately reuses cached artifact with zero duplicate save
        cache.recordExport(signature: sig, artifact: "print_v1", savedToGallery: true)
        XCTAssertEqual(cache.reusableForShare(signature: sig), "print_v1")
        XCTAssertFalse(cache.shouldSaveToGallery(for: sig))

        // Repeated share taps continue hitting the same cached artifact
        XCTAssertEqual(cache.reusableForShare(signature: sig), "print_v1")
    }

    func testOptionAPrintExportCacheMissesOnAnyParameterOrNegativeChange() {
        var cache = PrintExportIdempotencyCache<String>()
        let baseSig = PrintExportSignatureBuilder.build(
            negativeIdentity: "neg-001",
            stockId: "street_400",
            filterCode: "OFF",
            formatCode: "4:5",
            presetCode: "social1440",
            grainSeed: 42.0,
            maxAutoGain: 1.5,
            useSpectralLUT: true,
            paramsDescriptor: "ev=0.0,mat=museum",
            cropDescriptor: "aspect=original",
            plaqueDescriptor: "info=1"
        )
        cache.recordExport(signature: baseSig, artifact: "print_base", savedToGallery: true)

        let changedNegative = PrintExportSignatureBuilder.build(
            negativeIdentity: "neg-002",
            stockId: "street_400",
            filterCode: "OFF",
            formatCode: "4:5",
            presetCode: "social1440",
            grainSeed: 42.0,
            maxAutoGain: 1.5,
            useSpectralLUT: true,
            paramsDescriptor: "ev=0.0,mat=museum",
            cropDescriptor: "aspect=original",
            plaqueDescriptor: "info=1"
        )
        let changedMat = PrintExportSignatureBuilder.build(
            negativeIdentity: "neg-001",
            stockId: "street_400",
            filterCode: "OFF",
            formatCode: "4:5",
            presetCode: "social1440",
            grainSeed: 42.0,
            maxAutoGain: 1.5,
            useSpectralLUT: true,
            paramsDescriptor: "ev=0.0,mat=fullBleed",
            cropDescriptor: "aspect=original",
            plaqueDescriptor: "info=1"
        )
        let changedCrop = PrintExportSignatureBuilder.build(
            negativeIdentity: "neg-001",
            stockId: "street_400",
            filterCode: "OFF",
            formatCode: "4:5",
            presetCode: "social1440",
            grainSeed: 42.0,
            maxAutoGain: 1.5,
            useSpectralLUT: true,
            paramsDescriptor: "ev=0.0,mat=museum",
            cropDescriptor: "aspect=1:1",
            plaqueDescriptor: "info=1"
        )
        let changedPlaque = PrintExportSignatureBuilder.build(
            negativeIdentity: "neg-001",
            stockId: "street_400",
            filterCode: "OFF",
            formatCode: "4:5",
            presetCode: "social1440",
            grainSeed: 42.0,
            maxAutoGain: 1.5,
            useSpectralLUT: true,
            paramsDescriptor: "ev=0.0,mat=museum",
            cropDescriptor: "aspect=original",
            plaqueDescriptor: "info=0"
        )

        for mutatedSig in [changedNegative, changedMat, changedCrop, changedPlaque] {
            XCTAssertNotEqual(mutatedSig, baseSig)
            XCTAssertNil(cache.reusableForShare(signature: mutatedSig))
            XCTAssertTrue(cache.shouldSaveToGallery(for: mutatedSig))
        }
    }

    func testOptionAPrintExportCacheDoesNotSuppressSaveAfterPermissionFailure() {
        var cache = PrintExportIdempotencyCache<String>()
        let sig = "neg-001|street_400|OFF|4:5"

        // Share rendered image while Photos permission was denied -> savedToGallery = false
        cache.recordExport(signature: sig, artifact: "fallback_img", savedToGallery: false)
        XCTAssertNil(cache.reusableForShare(signature: sig), "Unsaved fallback must not be treated as already-archived")
        XCTAssertTrue(cache.shouldSaveToGallery(for: sig), "Subsequent share/expose should retry saving to Photos")

        // Once permission is granted and save succeeds, cache becomes reusable
        cache.recordExport(signature: sig, artifact: "saved_img", savedToGallery: true)
        XCTAssertEqual(cache.reusableForShare(signature: sig), "saved_img")
        XCTAssertFalse(cache.shouldSaveToGallery(for: sig))

        // Negative switch invalidates completely
        cache.invalidate()
        XCTAssertNil(cache.reusableForShare(signature: sig))
        XCTAssertTrue(cache.shouldSaveToGallery(for: sig))
    }
}

extension PlataEngineTests {
    @MainActor
    func testNegativeNavigationCacheKeepsOriginalAndHonorsCancellation() async throws {
        let cache = NegativeNavigationCache()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let jpeg = try cameraTestJPEG(cameraTestImage(), properties: [kCGImagePropertyOrientation: 6])
        try jpeg.write(to: url)
        let source = try XCTUnwrap(UIImage(data: jpeg))
        await cache.warm(.init(file: url, previewEdge: nil))
        XCTAssertNil(cache.take(url.appendingPathExtension("other")))
        let hit = try XCTUnwrap(cache.take(url))
        XCTAssertEqual(hit.imageOrientation, .right)
        XCTAssertEqual(hit.size, source.size)
        XCTAssertNil(cache.take(url))
        let pending = Task { await cache.warm(.init(file: url, previewEdge: nil)) }
        pending.cancel()
        await pending.value
        XCTAssertNil(cache.take(url))
        await cache.warm(.init(file: url, previewEdge: nil))
        cache.clear()
        XCTAssertNil(cache.take(url))
    }

    @MainActor
    func testNegativeNavigationTransfersOnlyTheMatchingPreview() async throws {
        let engine = MonochromeEngine.shared
        let device = try XCTUnwrap(engine.device)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try cameraTestJPEG(cameraTestImage(), properties: [kCGImagePropertyOrientation: 6]).write(to: url)
        let cache = NegativeNavigationCache()
        let textures = SourceTextureCache()
        let request = NegativeNavigationCache.Request(file: url, previewEdge: 320)
        await cache.warm(request)
        XCTAssertNil(cache.take(url.appendingPathExtension("other"), into: textures))
        let image = try XCTUnwrap(cache.take(url, into: textures))
        XCTAssertEqual(image.imageOrientation, .right)
        XCTAssertEqual(image.cgImage?.width, cameraTestImage().cgImage?.width)
        let hit = try XCTUnwrap(textures.lookup(image, maxLongEdge: 320, device: device))
        XCTAssertEqual(hit.0.width, 240)
        XCTAssertEqual(hit.0.height, 320)
        let texture = try XCTUnwrap(engine.makeTexture(from: image, maxLongEdge: 320, cache: textures))
        XCTAssertTrue(hit.0 === texture.0)
        XCTAssertNil(textures.lookup(image, maxLongEdge: nil, device: device))
        XCTAssertNil(textures.lookup(image, maxLongEdge: 240, device: device))
        XCTAssertNil(cache.take(url))
        await cache.warm(request)
        await cache.warm(nil)
        XCTAssertNil(cache.take(url))
        let pending = Task { await cache.warm(request) }
        try await Task.sleep(for: .milliseconds(20))
        cache.clear()
        await pending.value
        XCTAssertNil(cache.take(url))
    }

    func testMountShowcaseMatchesSevenSeparatePrints() throws {
        let engine = MonochromeEngine.shared
        try XCTSkipUnless(engine.device != nil, "Metal unavailable")
        let source = try XCTUnwrap(UIImage(named: "SampleReferencePhoto"))
        let batch = try XCTUnwrap(MountShowcase(source: source))
        let stock = try XCTUnwrap(FilmStock.builtInStocks.first { $0.id == "street_400" })
        let styles: [PrintMatStyle] = [.filedCarrier, .filmStrip, .obsidianMat, .doubleRule, .instantPlate]
        XCTAssertEqual(batch.thumbnails.count, styles.count)
        for (index, style) in (styles + [.museumMat, .museumMat]).enumerated() {
            let clean = index == 6
            let plaque = ExhibitionPlaqueSpec(
                showFilmInfo: true, showTonalSwatches: true, showBrandStamp: !clean,
                artistNote: clean ? "EDITION 01/10" : "", stockCode: stock.code,
                filterCode: "UV", toningCode: "SILVER", dateStamp: "2026.12.10"
            )
            var params = stock.params
            params.matStyle = style
            params.addDarkroomBorder = true
            let cfg = MonochromeRenderConfig(params: params, filter: .off, grainSeed: 31)
            let reference = try XCTUnwrap(engine.renderFinalPrint(
                source: source, format: .threeFour, config: cfg, longEdge: 520, plaque: plaque
            ))
            let output = try XCTUnwrap(style == .museumMat
                ? (clean ? batch.clean : batch.withBrand) : batch.thumbnails[style])
            XCTAssertEqual(reference.size, output.size)
            XCTAssertEqual(try XCTUnwrap(reference.pngData()), try XCTUnwrap(output.pngData()), "Example \(index)")
        }
    }
}

extension PlataEngineTests {
    func testInputTextureReuseRequiresSameImageAndSizeLimit() throws {
        let engine = MonochromeEngine.shared
        try XCTSkipUnless(engine.device != nil, "Metal unavailable")
        let cache = SourceTextureCache()
        let day = try XCTUnwrap(UIImage(named: "SampleReferencePhoto"))
        let night = try XCTUnwrap(UIImage(named: "SampleNightReferencePhoto"))
        let first = try XCTUnwrap(engine.makeTexture(from: day, maxLongEdge: 320, cache: cache))
        let same = try XCTUnwrap(engine.makeTexture(from: day, maxLongEdge: 320, cache: cache))
        XCTAssertTrue(first.0 === same.0)
        XCTAssertEqual(first.1, same.1)
        let smaller = try XCTUnwrap(engine.makeTexture(from: day, maxLongEdge: 160, cache: cache))
        XCTAssertFalse(first.0 === smaller.0)
        XCTAssertEqual(max(smaller.0.width, smaller.0.height), 160)
        let changed = try XCTUnwrap(engine.makeTexture(from: night, maxLongEdge: 160, cache: cache))
        XCTAssertFalse(smaller.0 === changed.0)
        cache.clear()
        let reloaded = try XCTUnwrap(engine.makeTexture(from: night, maxLongEdge: 160, cache: cache))
        XCTAssertFalse(changed.0 === reloaded.0)
        let full = try XCTUnwrap(engine.makeTexture(from: night, cache: cache))
        XCTAssertEqual(full.0.width, night.cgImage?.width)
    }

    func testOrientedNegativeRequiresMatchingSourceRotationAndFlip() throws {
        let source = try XCTUnwrap(UIImage(named: "SampleReferencePhoto"))
        let other = try XCTUnwrap(UIImage(named: "SampleNightReferencePhoto"))
        XCTAssertNil(OrientedPrintSource(source: source, transform: PrintCropTransform()))
        var transform = PrintCropTransform(quarterTurns: -1, isFlippedHorizontal: true)
        let prepared = try XCTUnwrap(OrientedPrintSource(source: source, transform: transform))
        XCTAssertNil(prepared.matching(other, transform: transform))
        transform.quarterTurns = 3
        let reused = try XCTUnwrap(prepared.matching(source, transform: transform))
        XCTAssertTrue(reused === MonochromeEngine.transformNegativeForPrint(
            source, baseFormat: .threeFour, transform: transform, targetLongEdge: 480, orientedSource: prepared
        ))
        transform.isFlippedHorizontal = false
        XCTAssertNil(prepared.matching(source, transform: transform))
        transform.isFlippedHorizontal = true
        transform.quarterTurns = 2
        XCTAssertNil(prepared.matching(source, transform: transform))
        let fallback = MonochromeEngine.transformNegativeForPrint(
            source, baseFormat: .threeFour, transform: transform, targetLongEdge: 480, orientedSource: prepared
        )
        XCTAssertTrue(fallback.size.width > fallback.size.height)
    }

    func testExportWithOrientedNegativePreservesFramingAndPixels() throws {
        let engine = MonochromeEngine.shared
        try XCTSkipUnless(engine.device != nil, "Metal unavailable")
        let source = try XCTUnwrap(UIImage(named: "SampleReferencePhoto"))
        let cfg = MonochromeRenderConfig(params: FilmStock.builtInStocks[0].params, filter: .off, grainSeed: 31)
        for turns in 0...3 {
            for flip in [false, true] where turns != 0 || flip {
                var crop = PrintCropTransform(quarterTurns: turns, isFlippedHorizontal: flip)
                let prepared = try XCTUnwrap(OrientedPrintSource(source: source, transform: crop))
                for aspect in [PrintCropAspect.original, .threeTwo] {
                    crop.aspect = aspect
                    crop.cropZoom = 1.2
                    crop.straightenDegrees = 4.5
                    crop.cropPanX = 0.02
                    crop.cropPanY = -0.01
                    let expected = try XCTUnwrap(engine.renderFinalPrint(
                        source: source, format: .threeFour, config: cfg, longEdge: 320, cropTransform: crop
                    ))
                    let actual = try XCTUnwrap(engine.renderFinalPrint(
                        source: source, format: .threeFour, config: cfg, longEdge: 320,
                        cropTransform: crop, orientedSource: prepared
                    ))
                    XCTAssertEqual(expected.size, actual.size)
                    XCTAssertEqual(try XCTUnwrap(expected.pngData()), try XCTUnwrap(actual.pngData()))
                }
            }
        }
    }

    @MainActor
    func testShowcaseTextureReuseKeepsFilmAndFilterOutputsIndependent() async throws {
        let engine = MonochromeEngine.shared
        try XCTSkipUnless(engine.device != nil, "Metal unavailable")
        let renderer = ShowcaseRenderer()
        let day = try XCTUnwrap(UIImage(named: "SampleReferencePhoto"))
        let night = try XCTUnwrap(UIImage(named: "SampleNightReferencePhoto"))
        let stock = try XCTUnwrap(FilmStock.builtInStocks.first { $0.id == "street_400" })
        for (image, filter) in [(day, OpticalColorFilter.off), (day, .r25), (night, .bm), (night, .st), (day, .off)] {
            let config = MonochromeRenderConfig(params: stock.params, filter: filter, grainSeed: 23)
            let result = await renderer.preview(image, config, edge: 440)
            let reference = try XCTUnwrap(engine.renderFinalPrint(
                source: image, format: .threeFour, config: config, longEdge: 440
            ))
            XCTAssertEqual(try XCTUnwrap(result?.pngData()), try XCTUnwrap(reference.pngData()))
        }
    }

    func testLandscapeCaptureFormatStrictlyRespectsInterfaceOrientationLock() {
        // 1) Portrait UI (including when Portrait Lock is enabled) stays portrait 1:1 with viewfinder
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .threeFour,
                isQuickSnap: false,
                interfaceIsLandscape: false
            ),
            .threeFour
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .twoThree,
                isQuickSnap: false,
                interfaceIsLandscape: false
            ),
            .twoThree
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .threeFour,
                isQuickSnap: true,
                interfaceIsLandscape: false
            ),
            .twoThree
        )

        // 2) Landscape UI flips 3:4 -> 4:3, 2:3 -> 3:2, QuickSnap -> 3:2; keeps 1:1 & 16:9 intact
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .threeFour,
                isQuickSnap: false,
                interfaceIsLandscape: true
            ),
            .fourThree
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .twoThree,
                isQuickSnap: false,
                interfaceIsLandscape: true
            ),
            .threeTwo
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .threeFour,
                isQuickSnap: true,
                interfaceIsLandscape: true
            ),
            .threeTwo
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .square,
                isQuickSnap: false,
                interfaceIsLandscape: true
            ),
            .square
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCaptureFormat(
                baseFormat: .cinemaWide,
                isQuickSnap: false,
                interfaceIsLandscape: true
            ),
            .cinemaWide
        )

        // 3) Landscape format cycling has no duplicate labels and returns to portrait cleanly
        let landStep1 = EaselFormat.threeFour.next(isLandscape: true)
        XCTAssertEqual(landStep1, .twoThree)
        XCTAssertEqual(landStep1.orientedForLandscape(true), .threeTwo)
        XCTAssertEqual(landStep1.orientedForLandscape(false), .twoThree)
        XCTAssertEqual(landStep1.next(isLandscape: true), .square)
        XCTAssertEqual(EaselFormat.square.next(isLandscape: true), .cinemaWide)
        let landWrap = EaselFormat.cinemaWide.next(isLandscape: true)
        XCTAssertEqual(landWrap, .threeFour)
        XCTAssertEqual(landWrap.orientedForLandscape(true), .fourThree)
        XCTAssertEqual(landWrap.orientedForLandscape(false), .threeFour)
        XCTAssertEqual(EaselFormat.fourThree.next(isLandscape: true), .twoThree)
        XCTAssertEqual(EaselFormat.threeTwo.next(isLandscape: true), .square)
    }

    func testObjCExceptionGuardCatchesAVFoundationStyleNSException() {
        var didRunCleanBlock = false
        XCTAssertNoThrow(try PlataObjCExceptionGuard.perform {
            didRunCleanBlock = true
        })
        XCTAssertTrue(didRunCleanBlock)

        // Verify NSInvalidArgumentException (as thrown by AVCaptureDevice.setExposureModeCustom on unsupported formats)
        // is safely converted to a Swift Error instead of aborting the process.
        do {
            try PlataObjCExceptionGuard.perform {
                NSException(
                    name: .invalidArgumentException,
                    reason: "setExposureModeCustom unsupported on virtual multi-cam",
                    userInfo: nil
                ).raise()
            }
            XCTFail("Expected PlataObjCExceptionGuard.perform to throw when NSException is raised")
        } catch let error as NSError {
            XCTAssertEqual(error.domain, PlataObjCExceptionErrorDomain)
            XCTAssertEqual(error.userInfo["NSExceptionName"] as? String, NSExceptionName.invalidArgumentException.rawValue)
            XCTAssertTrue(error.localizedDescription.contains("virtual multi-cam"))
        }

        // Verify NSRangeException (as thrown by out-of-range duration/ISO/EV bias) is caught cleanly.
        do {
            try PlataObjCExceptionGuard.perform {
                _ = NSArray().object(at: 0)
            }
            XCTFail("Expected NSRangeException to be converted into Swift Error")
        } catch let error as NSError {
            XCTAssertEqual(error.domain, PlataObjCExceptionErrorDomain)
            XCTAssertEqual(error.userInfo["NSExceptionName"] as? String, NSExceptionName.rangeException.rawValue)
        }
    }

    func testCustomExposureStrategyRoutingForIOS27AndVirtualMultiCam() {
        // iOS 27+ variable-aperture Pro device (e.g. iPhone 18 Pro) supporting native Shutter Priority
        // even when locked currentLensAperture + duration + ISO is unsupported on builtInTripleCamera:
        XCTAssertEqual(
            CameraSessionManager.resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: true,
                supportsNativeShutterPriority: true,
                supportsManualDurationAndISO: false
            ),
            .nativeShutterPriority
        )

        // When both native Shutter Priority and manual are supported, honor preference:
        XCTAssertEqual(
            CameraSessionManager.resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: true,
                supportsNativeShutterPriority: true,
                supportsManualDurationAndISO: true
            ),
            .nativeShutterPriority
        )
        XCTAssertEqual(
            CameraSessionManager.resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: false,
                supportsNativeShutterPriority: true,
                supportsManualDurationAndISO: true
            ),
            .manualDurationAndISO
        )

        // Virtual multi-cam where isExposureModeSupported(.custom) is true, but activeFormat rejects both modes:
        XCTAssertEqual(
            CameraSessionManager.resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: true,
                supportsNativeShutterPriority: false,
                supportsManualDurationAndISO: false
            ),
            .virtualNDAndAutoExposure
        )

        // Runtime ObjC exception latch permanently forces safe Virtual ND + AE until lens switch:
        XCTAssertEqual(
            CameraSessionManager.resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: true,
                preferNativeShutterPriority: true,
                supportsNativeShutterPriority: true,
                supportsManualDurationAndISO: true
            ),
            .virtualNDAndAutoExposure
        )

        // Legacy virtual dual-cam where isExposureModeSupported(.custom) == false:
        XCTAssertEqual(
            CameraSessionManager.resolveCustomExposureStrategy(
                supportsCustomMode: false,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: true,
                supportsNativeShutterPriority: true,
                supportsManualDurationAndISO: true
            ),
            .virtualNDAndAutoExposure
        )
    }

    func testStaleMeteringTicketsRejectedAcrossModeSwitchDeviceSwitchAndEVChange() {
        var state = CameraSessionManager.ExposureControlState()
        state.resetForDeviceSwitch(deviceUniqueID: "rear-triple-cam", resetShutterToAuto: true)
        let manualEpoch = state.setShutterMode(.s1_15)

        let staleTicket = CameraSessionManager.TvMeteringTicket(
            deviceUniqueID: "rear-triple-cam",
            shutterMode: .s1_15,
            epoch: manualEpoch,
            targetSeconds: 1.0 / 15.0,
            targetISO: 200,
            overexposed: true
        )

        // (1) Positive control: matching ticket is accepted exactly once.
        var hardwareWrites = 0
        var ndWrites = 0
        if state.shouldAcceptMeteringTicket(staleTicket, currentDeviceUniqueID: "rear-triple-cam") {
            hardwareWrites += 1
            let res = state.reduceCustomExposureOutcome(.appliedManualDurationAndISO, mode: staleTicket.shutterMode, overexposed: staleTicket.overexposed)
            if res.virtualNDActive { ndWrites += 1 }
        }
        XCTAssertEqual(hardwareWrites, 1)
        XCTAssertEqual(ndWrites, 1)

        // (2) P1-01 Case A: 1/15 -> A -> 1/15 (same mode returns, epoch bumped) -> old ticket must do 0 writes!
        _ = state.setShutterMode(.auto)
        let reenteredEpoch = state.setShutterMode(.s1_15)
        XCTAssertGreaterThan(reenteredEpoch, manualEpoch)
        XCTAssertFalse(state.shouldAcceptMeteringTicket(staleTicket, currentDeviceUniqueID: "rear-triple-cam"))
        XCTAssertFalse(state.needsVirtualND)

        // (3) P1-01 Case B: Rear -> Front -> Rear device switch -> old ticket must do 0 writes!
        let rearTicketBeforeSwitch = CameraSessionManager.TvMeteringTicket(
            deviceUniqueID: "rear-triple-cam",
            shutterMode: .s1_15,
            epoch: reenteredEpoch,
            targetSeconds: 1.0 / 15.0,
            targetISO: 250,
            overexposed: true
        )
        state.resetForDeviceSwitch(deviceUniqueID: "front-wide-cam", resetShutterToAuto: true)
        XCTAssertFalse(state.shouldAcceptMeteringTicket(rearTicketBeforeSwitch, currentDeviceUniqueID: "front-wide-cam"))
        state.resetForDeviceSwitch(deviceUniqueID: "rear-triple-cam", resetShutterToAuto: true)
        let postSwitchEpoch = state.setShutterMode(.s1_15)
        XCTAssertFalse(state.shouldAcceptMeteringTicket(rearTicketBeforeSwitch, currentDeviceUniqueID: "rear-triple-cam"))

        // (4) P1-01 Case C: EV bias update bumps epoch -> old ticket from before EV change must do 0 writes!
        let preEVTicket = CameraSessionManager.TvMeteringTicket(
            deviceUniqueID: "rear-triple-cam",
            shutterMode: .s1_15,
            epoch: postSwitchEpoch,
            targetSeconds: 1.0 / 15.0,
            targetISO: 320,
            overexposed: false
        )
        let postEVEpoch = state.setEVBias(1.0)
        XCTAssertGreaterThan(postEVEpoch, postSwitchEpoch)
        XCTAssertFalse(state.shouldAcceptMeteringTicket(preEVTicket, currentDeviceUniqueID: "rear-triple-cam"))

        // (5) Latest ticket matching current epoch + device + mode is accepted cleanly.
        let freshTicket = CameraSessionManager.TvMeteringTicket(
            deviceUniqueID: "rear-triple-cam",
            shutterMode: .s1_15,
            epoch: postEVEpoch,
            targetSeconds: 1.0 / 15.0,
            targetISO: 640,
            overexposed: false
        )
        XCTAssertTrue(state.shouldAcceptMeteringTicket(freshTicket, currentDeviceUniqueID: "rear-triple-cam"))
    }

    func testObjCTransactionGuardCommitsExactlyOnceOnMidTransactionExceptionAndRecovers() {
        var beginCount = 0
        var commitCount = 0

        // P1-02: Inject an NSException after begin succeeds; commit must run exactly once and error must surface.
        do {
            try PlataObjCExceptionGuard.performTransaction(
                begin: { beginCount += 1 },
                body: {
                    NSException(
                        name: .invalidArgumentException,
                        reason: "Mid-transaction Camera Control exception",
                        userInfo: nil
                    ).raise()
                },
                commit: { commitCount += 1 }
            )
            XCTFail("Expected performTransaction to throw on mid-transaction NSException")
        } catch let error as NSError {
            XCTAssertEqual(error.domain, PlataObjCExceptionErrorDomain)
            XCTAssertEqual(error.userInfo["NSExceptionName"] as? String, NSExceptionName.invalidArgumentException.rawValue)
            XCTAssertTrue(error.localizedDescription.contains("Camera Control"))
        }
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(commitCount, 1)

        // Subsequent clean transaction must succeed normally (no wedged session state).
        var bodyRan = false
        XCTAssertNoThrow(
            try PlataObjCExceptionGuard.performTransaction(
                begin: { beginCount += 1 },
                body: { bodyRan = true },
                commit: { commitCount += 1 }
            )
        )
        XCTAssertTrue(bodyRan)
        XCTAssertEqual(beginCount, 2)
        XCTAssertEqual(commitCount, 2)
    }

    func testUnifiedExposureOutcomeReducerStopsSoftwareLoopOnNativeAndFallsBackOnUnsupportedOrException() {
        // P2-01 Case A: When EV or 6Hz path receives .appliedNativeShutterPriority, software loop stops immediately.
        var nativeState = CameraSessionManager.ExposureControlState()
        nativeState.resetForDeviceSwitch(deviceUniqueID: "rear-triple-cam", resetShutterToAuto: true)
        let ep1 = nativeState.setShutterMode(.s1_250)
        let nativeRes = nativeState.reduceCustomExposureOutcome(.appliedNativeShutterPriority, mode: .s1_250, overexposed: false)
        XCTAssertTrue(nativeState.nativeShutterPriorityActive)
        XCTAssertFalse(nativeRes.shouldApplyContinuousAutoExposure)
        XCTAssertTrue(nativeRes.shouldApplyExposureTargetBias)
        let ticket = CameraSessionManager.TvMeteringTicket(
            deviceUniqueID: "rear-triple-cam",
            shutterMode: .s1_250,
            epoch: ep1,
            targetSeconds: 1.0 / 250.0,
            targetISO: 400,
            overexposed: false
        )
        XCTAssertFalse(nativeState.shouldAcceptMeteringTicket(ticket, currentDeviceUniqueID: "rear-triple-cam"))

        // P2-01 Case B: .unsupported immediately falls back to continuous AE + EV bias + Virtual ND for slow stops.
        var unsupportedState = CameraSessionManager.ExposureControlState()
        unsupportedState.resetForDeviceSwitch(deviceUniqueID: "rear-triple-cam", resetShutterToAuto: true)
        _ = unsupportedState.setShutterMode(.s1_15)
        let unsupportedRes = unsupportedState.reduceCustomExposureOutcome(.unsupported, mode: .s1_15, overexposed: false)
        XCTAssertFalse(unsupportedState.nativeShutterPriorityActive)
        XCTAssertFalse(unsupportedState.hardwareCustomExposureBlocked)
        XCTAssertTrue(unsupportedRes.shouldApplyContinuousAutoExposure)
        XCTAssertTrue(unsupportedRes.shouldApplyExposureTargetBias)
        XCTAssertTrue(unsupportedRes.virtualNDActive)
        XCTAssertTrue(unsupportedState.needsVirtualND)
        XCTAssertTrue(unsupportedRes.shouldLogUnsupportedInfo)

        // P2-01 Case C: .failedObjCException latches hardwareCustomExposureBlocked and forces fallback.
        var blockedState = CameraSessionManager.ExposureControlState()
        blockedState.resetForDeviceSwitch(deviceUniqueID: "rear-triple-cam", resetShutterToAuto: true)
        let epBlocked = blockedState.setShutterMode(.s1_4)
        let exRes = blockedState.reduceCustomExposureOutcome(.failedObjCException("NSInvalidArgumentException"), mode: .s1_4, overexposed: false)
        XCTAssertTrue(blockedState.hardwareCustomExposureBlocked)
        XCTAssertFalse(blockedState.nativeShutterPriorityActive)
        XCTAssertTrue(exRes.shouldApplyContinuousAutoExposure)
        XCTAssertTrue(exRes.shouldApplyExposureTargetBias)
        XCTAssertTrue(exRes.virtualNDActive)
        XCTAssertEqual(exRes.exceptionWarningReason, "NSInvalidArgumentException")
        let blockedTicket = CameraSessionManager.TvMeteringTicket(
            deviceUniqueID: "rear-triple-cam",
            shutterMode: .s1_4,
            epoch: epBlocked,
            targetSeconds: 0.25,
            targetISO: 100,
            overexposed: false
        )
        XCTAssertFalse(blockedState.shouldAcceptMeteringTicket(blockedTicket, currentDeviceUniqueID: "rear-triple-cam"))
    }

    @MainActor
    func testStaleVirtualNDAndTelemetryCallbacksDroppedAfterEVChangeAndDeviceSwitch() {
        let manager = CameraSessionManager()
        let initialEpoch: UInt64 = manager.mutateExposureStateForTesting { state in
            state.resetForDeviceSwitch(deviceUniqueID: "rear-triple-cam", resetShutterToAuto: true)
            return state.setShutterMode(.s1_15)
        }

        // Baseline valid UI writes at initialEpoch succeed:
        XCTAssertTrue(manager.publishVirtualNDIfCurrent(false, epoch: initialEpoch, deviceUniqueID: "rear-triple-cam"))
        XCTAssertTrue(manager.publishTelemetryIfCurrent(
            isoVal: 200,
            shutterText: "1/15s",
            exposureSec: 1.0 / 15.0,
            meter: 9.0,
            epoch: initialEpoch,
            deviceUniqueID: "rear-triple-cam"
        ))
        XCTAssertFalse(manager.isVirtualNDActive)
        XCTAssertEqual(manager.currentISO, 200)
        XCTAssertEqual(manager.shutterLabel, "1/15s")

        // Case A: User updates EV bias (bumps epoch WITHOUT publishing a new ND update yet).
        // A held stale ND/telemetry callback from initialEpoch must do ZERO UI writes!
        let postEVEpoch: UInt64 = manager.mutateExposureStateForTesting { state in
            state.setEVBias(0.7)
        }
        XCTAssertGreaterThan(postEVEpoch, initialEpoch)
        XCTAssertFalse(manager.publishVirtualNDIfCurrent(true, epoch: initialEpoch, deviceUniqueID: "rear-triple-cam"))
        XCTAssertFalse(manager.isVirtualNDActive, "Stale ND callback after EV bump must not overwrite UI")
        XCTAssertFalse(manager.publishTelemetryIfCurrent(
            isoVal: 999,
            shutterText: "1/4s",
            exposureSec: 0.25,
            meter: 3.0,
            epoch: initialEpoch,
            deviceUniqueID: "rear-triple-cam"
        ))
        XCTAssertEqual(manager.currentISO, 200)
        XCTAssertEqual(manager.shutterLabel, "1/15s")

        // Case B: User switches to front camera (changes deviceUniqueID + bumps epoch).
        // Held callbacks from rear camera (postEVEpoch) must do ZERO UI writes!
        let frontEpoch: UInt64 = manager.mutateExposureStateForTesting { state in
            state.resetForDeviceSwitch(deviceUniqueID: "front-wide-cam", resetShutterToAuto: true)
            return state.epoch
        }
        XCTAssertFalse(manager.publishVirtualNDIfCurrent(true, epoch: postEVEpoch, deviceUniqueID: "rear-triple-cam"))
        XCTAssertFalse(manager.publishTelemetryIfCurrent(
            isoVal: 1600,
            shutterText: "1/500s",
            exposureSec: 0.002,
            meter: 12.0,
            epoch: postEVEpoch,
            deviceUniqueID: "rear-triple-cam"
        ))
        XCTAssertFalse(manager.isVirtualNDActive)
        XCTAssertEqual(manager.currentISO, 200)

        // Positive control: fresh callback matching current front camera + frontEpoch updates UI cleanly.
        XCTAssertTrue(manager.publishTelemetryIfCurrent(
            isoVal: 320,
            shutterText: "1/60s",
            exposureSec: 1.0 / 60.0,
            meter: 8.5,
            epoch: frontEpoch,
            deviceUniqueID: "front-wide-cam"
        ))
        XCTAssertEqual(manager.currentISO, 320)
        XCTAssertEqual(manager.shutterLabel, "1/60s")
    }

    func testObjCExceptionGuardConfiguresPhotoSettingsAndBridgesExceptions() throws {
        let settings = AVCapturePhotoSettings()
        try PlataObjCExceptionGuard.configurePhotoSettings(
            settings,
            qualityPrioritization: .balanced,
            applyFlash: false,
            flashMode: .off,
            suppressShutterSound: false
        )
        XCTAssertEqual(settings.photoQualityPrioritization, .balanced)

        // Verify pure ObjC @try/@catch bridges NSException to NSError without unwinding Swift frames.
        var committed = false
        do {
            try PlataObjCExceptionGuard.performTransaction(
                begin: {},
                body: {
                    NSException(name: .invalidArgumentException, reason: "synthetic hardware guard check", userInfo: nil).raise()
                },
                commit: {
                    committed = true
                }
            )
            XCTFail("Expected bridged NSError from synthetic NSException")
        } catch let err as NSError {
            XCTAssertTrue(committed, "Transaction commit must run in @finally even when body raises NSException")
            XCTAssertEqual(err.domain, PlataObjCExceptionErrorDomain)
        }
    }

    @MainActor
    func testPrintRoomPlaqueSignatureAndSpecPreferencesPersistToUserDefaults() {
        let prefs = OpticalPreferences.shared
        let prevPreset = prefs.printExportPreset
        let prevMat = prefs.printMatStyle
        let prevFilm = prefs.printShowFilmInfo
        let prevSwatches = prefs.printShowSwatches
        let prevBrand = prefs.printShowBrandStamp
        let prevNote = prefs.printArtistNote
        defer {
            prefs.printExportPreset = prevPreset
            prefs.printMatStyle = prevMat
            prefs.printShowFilmInfo = prevFilm
            prefs.printShowSwatches = prevSwatches
            prefs.printShowBrandStamp = prevBrand
            prefs.printArtistNote = prevNote
        }

        prefs.printExportPreset = .archiveFull
        prefs.printMatStyle = .obsidianMat
        prefs.printShowFilmInfo = false
        prefs.printShowSwatches = false
        prefs.printShowBrandStamp = false
        prefs.printArtistNote = "FOXLAOY · 2026"

        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_print_export_preset_v1"), PrintExportPreset.archiveFull.rawValue)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_print_mat_style_v1"), PrintMatStyle.obsidianMat.rawValue)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "ag47_print_show_film_info_v1") as? Bool, false)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "ag47_print_show_swatches_v1") as? Bool, false)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "ag47_print_show_brand_stamp_v1") as? Bool, false)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_print_artist_note_v1"), "FOXLAOY · 2026")
    }

    @MainActor
    func testCameraFormatOverlayAndFilterPreferencesPersistToUserDefaults() {
        let prefs = OpticalPreferences.shared
        let prevFmt = prefs.cameraFormat
        let prevOverlay = prefs.cameraMeterOverlay
        let prevFilter = prefs.cameraOpticalFilter
        defer {
            prefs.cameraFormat = prevFmt
            prefs.cameraMeterOverlay = prevOverlay
            prefs.cameraOpticalFilter = prevFilter
        }

        prefs.cameraFormat = .twoThree
        prefs.cameraMeterOverlay = .zebra
        prefs.cameraOpticalFilter = .y2

        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_camera_format_v1"), EaselFormat.twoThree.rawValue)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_camera_meter_overlay_v1"), ViewfinderMeterOverlay.zebra.rawValue)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_camera_optical_filter_v1"), OpticalColorFilter.y2.rawValue)
    }

    @MainActor
    func testPrintExportPresetOrderAndArtistNote42CharCap() {
        XCTAssertGreaterThan(PrintExportPreset.archiveFull.longEdge, PrintExportPreset.moments2K.longEdge)
        XCTAssertGreaterThan(PrintExportPreset.moments2K.longEdge, PrintExportPreset.social1440.longEdge)

        let prefs = OpticalPreferences.shared
        let prevNote = prefs.printArtistNote
        defer { prefs.printArtistNote = prevNote }

        let overlong = String(repeating: "A", count: 60)
        prefs.printArtistNote = overlong
        XCTAssertEqual(prefs.printArtistNote.count, 42)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "ag47_print_artist_note_v1")?.count, 42)
    }

    func testDarkroomAdaptiveLayoutAllIPhoneClassesAndZeroAspectDistortion() {
        // Verify 3-tier classification across all active iPhone safe heights (SE -> 17 Pro Max)
        let compact = DarkroomAdaptiveLayoutMetrics.forViewportHeight(647)   // iPhone SE 2/3
        let standard = DarkroomAdaptiveLayoutMetrics.forViewportHeight(759)  // iPhone 15 / 15 Pro / 16
        let tall = DarkroomAdaptiveLayoutMetrics.forViewportHeight(839)      // iPhone 15 Pro Max / 16 Plus

        XCTAssertEqual(compact.tier, .compact)
        XCTAssertEqual(standard.tier, .standard)
        XCTAssertEqual(tall.tier, .tall)

        // Enlarger head and easel frame inset must stay compact so photo preview dominates
        XCTAssertLessThanOrEqual(compact.enlargerHeight, 48)
        XCTAssertLessThanOrEqual(standard.enlargerHeight, 54)
        XCTAssertLessThanOrEqual(tall.enlargerHeight, 60)
        XCTAssertLessThanOrEqual(tall.frameInset, 15.0)

        // Exact inner aspect ratio preservation (fixes legacy outer-frame padding distortion!)
        let testViewports: [(CGFloat, CGFloat)] = [
            (375, 360), // SE / compact stage
            (393, 450), // iPhone 15 Pro stage
            (430, 520), // iPhone 15 Pro Max stage
            (440, 540), // iPhone 16/17 Pro Max stage
        ]
        for (stageW, stageH) in testViewports {
            let m = DarkroomAdaptiveLayoutMetrics.forViewportHeight(stageH + 320)
            for ratio in [CGFloat(0.75), CGFloat(1.0), CGFloat(4.0 / 3.0), CGFloat(2.0 / 3.0)] {
                let res = DarkroomAdaptiveLayoutMetrics.computeEaselPhotoSize(
                    stageSize: CGSize(width: stageW, height: stageH),
                    formatRatio: ratio,
                    frameInset: m.frameInset
                )
                XCTAssertEqual(res.photo.width / res.photo.height, ratio, accuracy: 0.001)
                XCTAssertLessThanOrEqual(res.outer.width, stageW)
                XCTAssertLessThanOrEqual(res.outer.height, stageH)
            }
        }

        // Specifically verify iPhone 15 Pro Max (430pt wide, ~520pt easel stage) gives >320pt wide 3:4 preview
        let proMax34 = DarkroomAdaptiveLayoutMetrics.computeEaselPhotoSize(
            stageSize: CGSize(width: 430, height: 520),
            formatRatio: 0.75,
            frameInset: tall.frameInset
        )
        XCTAssertGreaterThan(proMax34.photo.width, 320)
        XCTAssertGreaterThan(proMax34.photo.height, 430)
    }

    func testLandscapeImportAndOpenFormatAlignment() {
        XCTAssertEqual(EaselFormat.threeFour.orientedForDimensions(width: 4032, height: 3024), .fourThree)
        XCTAssertEqual(EaselFormat.twoThree.orientedForDimensions(width: 4500, height: 3000), .threeTwo)
        XCTAssertEqual(EaselFormat.fourThree.orientedForDimensions(width: 3024, height: 4032), .threeFour)
        XCTAssertEqual(EaselFormat.threeTwo.orientedForDimensions(width: 3000, height: 4500), .twoThree)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 4032, height: 3024), .fourThree)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 3840, height: 2160), .cinemaWide)
        XCTAssertEqual(EaselFormat.closestToDimensions(width: 3000, height: 3000), .square)
    }
}
