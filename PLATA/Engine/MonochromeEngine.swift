import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Metal
import MetalKit
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Contemporary art exhibition plaque metadata optionally printed into the archival cotton mat.
struct ExhibitionPlaqueSpec: Equatable, Sendable {
    var showFilmInfo: Bool = true
    var showTonalSwatches: Bool = true
    var showBrandStamp: Bool = true
    var artistNote: String = ""
    var stockCode: String = "STREET 400"
    var filterCode: String = "OFF"
    var toningCode: String = "SILVER"
    var paramsReadout: String = ""
    var dateStamp: String = ""

    var trimmedNote: String {
        artistNote.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasAnyContent: Bool {
        showFilmInfo || showTonalSwatches || showBrandStamp || !trimmedNote.isEmpty
    }

    /// 7-step silver-gelatin archival tonal palette matching the active paper toning.
    /// Film-stock-aware & chemistry-amplified 7-step silver-gelatin tonal wedge so each emulsion's
    /// characteristic H&D curve (high-key Frost vs crushed Hi-Con vs matte Cine vs infrared cliff)
    /// AND paper toning chemistry (Silver / Selenium plum / Warm sepia-ivory) are visibly distinct at a glance.
    static func swatchColors(for toning: PaperToning, stockCode: String = "") -> [UIColor] {
        let code = stockCode.uppercased()
        let stops: [CGFloat]
        var stockTint: (r: CGFloat, g: CGFloat, b: CGFloat) = (0, 0, 0)

        if code.contains("FROST") || code.contains("AIR") {
            // Luminous high-key platinum silver — visibly airy open shadows & bright steps
            stops = [0.22, 0.39, 0.55, 0.70, 0.83, 0.92, 0.98]
            stockTint = (-0.015, 0.005, 0.032)
        } else if code.contains("HI-CON") || code.contains("HICON") {
            // Razor-hard graphic street contrast — deep ink-black toe + steep midtone cliff
            stops = [0.02, 0.05, 0.14, 0.46, 0.83, 0.95, 0.99]
        } else if code.contains("INFRA") {
            // Infrared Wood-Effect cliff — pitch-black sky stops jumping into glowing white foliage stops
            stops = [0.01, 0.04, 0.18, 0.58, 0.88, 0.96, 1.00]
            stockTint = (0.012, -0.004, -0.016)
        } else if code.contains("GRIT") || code.contains("NOIR") {
            // Pushed low-light reportage — heavy dense shadows with punchy specular whites
            stops = [0.02, 0.07, 0.17, 0.37, 0.66, 0.87, 0.97]
        } else if code.contains("CINE") {
            // Classic cinema double-X — lifted charcoal matte shadows & smooth rolled highlights
            stops = [0.13, 0.23, 0.36, 0.49, 0.63, 0.76, 0.88]
            stockTint = (-0.008, 0.006, 0.012)
        } else if code.contains("INSTANT") {
            // Vintage instant peel-apart — lifted warm-matte blacks & creamy pearl whites
            stops = [0.16, 0.27, 0.40, 0.54, 0.68, 0.81, 0.92]
            stockTint = (0.024, 0.012, -0.022)
        } else if code.contains("MONO") || code.contains("PAN") {
            // Textbook German archival 7-zone linear staircase
            stops = [0.05, 0.18, 0.34, 0.50, 0.66, 0.82, 0.95]
        } else {
            // STREET 400 classic reportage S-curve
            stops = [0.03, 0.12, 0.28, 0.50, 0.73, 0.88, 0.97]
        }

        return stops.map { l in
            var r: CGFloat
            var g: CGFloat
            var b: CGFloat
            switch toning {
            case .silver:
                // Crisp cool steel-blue pure silver gelatin
                r = l * 0.955
                g = l * 0.985
                b = min(1.0, l * 1.038)
            case .selenium:
                // Distinct archival plum-aubergine selenium toning in deep shadows & midtones
                let p = sin(l * .pi) * 0.072 + (1.0 - l) * 0.052
                r = min(1.0, l + p * 0.68)
                g = max(0.0, l - p * 0.52)
                b = min(1.0, l + p * 1.18)
            case .warm:
                // Distinct warm chlorobromide sepia-amber & museum ivory highlights
                let w = sin(l * .pi) * 0.095 + l * 0.032
                r = min(1.0, l + w * 1.08)
                g = min(1.0, l + w * 0.44)
                b = max(0.0, l - w * 0.95)
            }
            let midWeight = sin(l * .pi) * 0.85 + 0.15
            r = min(1.0, max(0.0, r + stockTint.r * midWeight))
            g = min(1.0, max(0.0, g + stockTint.g * midWeight))
            b = min(1.0, max(0.0, b + stockTint.b * midWeight))
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        }
    }
}

private struct RetainedCVTextureBox: @unchecked Sendable {
    let value: CVMetalTexture
}

private final class WeakMTKViewBox {
    weak var view: MTKView?
    init(_ view: MTKView) { self.view = view }
}

/// Lock-protected live camera frame handoff from AVFoundation sample queue directly to MTKView,
/// avoiding 30–60 Hz SwiftUI view-tree diffing on physical devices.
/// Maintains a weak list of attached views so sheets, fullScreenCovers (Super-Snap), and orientation
/// swaps NEVER orphan the underlying Camera viewfinder MTKView!
final class LiveFrameBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var latestBuffer: CVPixelBuffer?
    private var frameCounter: UInt32 = 0
    private var isDisplayScheduled: Bool = false
    private var lastScheduleTime: CFTimeInterval = 0
    private var attachedViews: [WeakMTKViewBox] = []

    private func currentMinFrameInterval() -> CFTimeInterval {
        DevicePerformanceTier.currentThermalAware.liveMinFrameInterval
    }

    func attach(_ view: MTKView?) {
        guard let view else { return }
        lock.lock()
        // SwiftUI updates can arrive for an already attached, covered camera.
        // Only a new attachment may become the topmost preview.
        if attachedViews.last?.view === view || attachedViews.contains(where: { $0.view === view }) {
            lock.unlock()
            return
        }
        attachedViews.removeAll { $0.view == nil }
        attachedViews.append(WeakMTKViewBox(view))
        let hasFrame = latestBuffer != nil
        lock.unlock()
        if hasFrame {
            scheduleDisplay()
        }
    }

    /// Identity-checked detach: removes ONLY the dismantled view, keeping any active viewfinder alive!
    func detach(_ view: MTKView) {
        lock.lock()
        let wasTopmost = attachedViews.last?.view === view
        attachedViews.removeAll { $0.view == nil || $0.view === view }
        let revealPrevious = wasTopmost && !attachedViews.isEmpty && latestBuffer != nil
        lock.unlock()
        if revealPrevious { scheduleDisplay() }
    }

    func publish(_ buffer: CVPixelBuffer) {
        let now = CACurrentMediaTime()
        let minInterval = currentMinFrameInterval()
        lock.lock()
        latestBuffer = buffer
        frameCounter &+= 1
        attachedViews.removeAll { $0.view == nil }
        let hasView = !attachedViews.isEmpty
        let intervalOK = (minInterval <= 0.0) || (now - lastScheduleTime >= minInterval)
        let shouldSchedule = (hasView && !isDisplayScheduled && intervalOK)
        if shouldSchedule {
            isDisplayScheduled = true
            lastScheduleTime = now
        }
        lock.unlock()
        if shouldSchedule {
            scheduleDisplayOnMain()
        }
    }

    private func scheduleDisplay() {
        lock.lock()
        if isDisplayScheduled {
            lock.unlock()
            return
        }
        isDisplayScheduled = true
        lock.unlock()
        scheduleDisplayOnMain()
    }

    private func scheduleDisplayOnMain() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.isDisplayScheduled = false
            self.attachedViews.removeAll { $0.view == nil }
            let candidates = self.attachedViews.compactMap { $0.view }
            self.lock.unlock()
            // Redraw the topmost visible attached view (e.g. Peek view when peeking, else Camera viewfinder)
            for view in candidates.reversed() {
                if view.window != nil && !view.isHidden && view.drawableSize.width >= 2 && view.drawableSize.height >= 2 {
                    view.setNeedsDisplay()
                    break
                }
            }
        }
    }

    func currentBufferAndFrame() -> (CVPixelBuffer, UInt32)? {
        lock.lock()
        let buf = latestBuffer
        let frame = frameCounter
        lock.unlock()
        guard let buf else { return nil }
        return (buf, frame)
    }
}

/// Strictly 16-byte aligned 272-byte uniform block mirroring MonochromeUniforms in MonochromeShaders.metal.
struct MonochromeUniformsSwift {
    var filmWeightsAndGain: SIMD4<Float>
    var filterTransAndP3: SIMD4<Float>
    var hdCore: SIMD4<Float>
    var hdCurveAndOffsets: SIMD4<Float>
    var acutanceAndBypass: SIMD4<Float>
    var halationAndZoom: SIMD4<Float>
    var grainParams: SIMD4<Float>
    var grainSeedAndPan: SIMD4<Float>
    var sizes: SIMD4<Float>
    var toneShadowAndDmax: SIMD4<Float>
    var toneMidAndVignette: SIMD4<Float>
    var toneHighAndReserved: SIMD4<Float>
    var spectralTileAndTau: SIMD4<Float>
    var emulsionCraft: SIMD4<Float>
    var darkroomCraft: SIMD4<Float>
    var opticalAperture: SIMD4<Float>
    var liveNoiseAndPadding: SIMD4<Float> // 字节 256 起；后三槽固定为零，保持 Metal 16 字节对齐。
}

private struct BlurUniformsSwift {
    var texelStep: SIMD2<Float>
    var useGreenChannel: Float
    var _pad: Float = 0
}

/// Strictly 16-byte aligned 1040-byte uniform block mirroring DodgeBurnUniforms in MonochromeShaders.metal.
struct DodgeBurnUniformsSwift {
    var header: SIMD4<Float>
    var d0: (
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>
    )
    var d1: (
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>
    )

    static let empty = DodgeBurnUniformsSwift(
        header: .zero,
        d0: (.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,
             .zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero),
        d1: (.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,
             .zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero,.zero)
    )

    static func make(primitives: [DodgeBurnPrimitive], showMask: Bool) -> DodgeBurnUniformsSwift {
        var out = DodgeBurnUniformsSwift.empty
        let count = min(primitives.count, 32)
        out.header = SIMD4<Float>(Float(count), showMask ? 1.0 : 0.0, 0.90, 0.0)
        if count == 0 { return out }
        withUnsafeMutableBytes(of: &out.d0) { raw0 in
            let ptr0 = raw0.bindMemory(to: SIMD4<Float>.self)
            withUnsafeMutableBytes(of: &out.d1) { raw1 in
                let ptr1 = raw1.bindMemory(to: SIMD4<Float>.self)
                for i in 0..<count {
                    let s = primitives[i]
                    ptr0[i] = SIMD4<Float>(s.p0.x, s.p0.y, s.p1.x, s.p1.y)
                    let packedToolRadius = s.tool.shaderIndex + min(max(s.radius, 0.03), 0.85)
                    ptr1[i] = SIMD4<Float>(packedToolRadius, s.deltaEV, s.seedLogLuma, s.edgeLock ? 1.0 : 0.0)
                }
            }
        }
        return out
    }
}

struct MonochromeRenderConfig: Equatable, Sendable {
    var params: DarkroomRecipeParams
    var filter: OpticalColorFilter
    var bypassRaw: Bool = false
    var zoom: Float = 1.0
    var pan: SIMD2<Float> = .zero
    var grainSeed: Float = 1.0
    var maxAutoGain: Float = 12.0
    var useSpectralLUT: Bool = true
    var showHighlightZebra: Bool = false
    var showZoneMap: Bool = false
    var exportGrainScaleBoost: Float = 1.0
    /// True when source negative was captured via zero-sharpen Bayer RAW / linear ProRAW (reduces ISP anti-sharpen strength).
    var isRawOpticalSource: Bool = false
    var dodgeBurnPrimitives: [DodgeBurnPrimitive] = []
    var showDodgeBurnMask: Bool = false
    var opticalApertureMode: OpticalApertureMode = .balanced
    var opticalFocusPoint: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    /// 暗房、装裱和静态导出固定为零，配方渲染不受相机当前感光度影响。
    var isoNoiseFactor: Float = 0

    static func normalizedLiveISO(_ iso: Int) -> Float {
        min(max((Float(iso) - 400.0) / 2800.0, 0.0), 1.0)
    }
}

/// Real-photo EXIF / IPTC / XMP provenance metadata written into exported PLATA prints.
struct PrintExportMetadata: Sendable {
    var stockCode: String = "STREET 400"
    var filterCode: String = "OFF"
    var toningCode: String = "SILVER"
    var preset: PrintExportPreset = .archiveFull
}

/// Distinguishes explicit Print Room exposure saves from share-triggered expose-first exports.
enum PrintExportTriggerSource: Sendable, Equatable {
    case exposeSave
    case share
}

/// Deterministic parameter signature builder uniting Print Room "冲印保存 · EXPOSE" and "分享"
/// so identical darkroom/mat/crop/plaque/preset states share one idempotency cache key.
enum PrintExportSignatureBuilder {
    static func build(
        negativeIdentity: String,
        stockId: String,
        filterCode: String,
        formatCode: String,
        presetCode: String,
        grainSeed: Float,
        maxAutoGain: Float,
        useSpectralLUT: Bool,
        paramsDescriptor: String,
        cropDescriptor: String,
        plaqueDescriptor: String
    ) -> String {
        let fields = [negativeIdentity, stockId, filterCode, formatCode, presetCode,
                      String(grainSeed.bitPattern), String(maxAutoGain.bitPattern), useSpectralLUT ? "1" : "0",
                      paramsDescriptor, cropDescriptor, plaqueDescriptor]
        return fields.map { "\($0.utf8.count):\($0)" }.joined()
    }
}

/// Shared idempotency cache uniting Print Room expose/share and Recipe Card save/share flows.
/// - Reuses the cached artifact for share in 0ms iff the signature matches AND the artifact was
///   already committed to the photo library (`savedToGallery == true`).
/// - Recording an unsaved fallback (e.g. Photos permission denied during share) keeps
///   `savedToGallery == false` so future attempts still try to save once permission is granted.
struct PrintExportIdempotencyCache<Artifact> {
    private(set) var signature: String?
    private(set) var artifact: Artifact?
    private(set) var savedToGallery: Bool = false

    func reusableForShare(signature currentSignature: String) -> Artifact? {
        guard savedToGallery, signature == currentSignature else { return nil }
        return artifact
    }

    func shouldSaveToGallery(for currentSignature: String) -> Bool {
        !(savedToGallery && signature == currentSignature)
    }

    mutating func recordExport(signature newSignature: String, artifact newArtifact: Artifact, savedToGallery didSave: Bool) {
        self.signature = newSignature
        self.artifact = newArtifact
        self.savedToGallery = didSave
    }

    mutating func invalidate() {
        signature = nil
        artifact = nil
        savedToGallery = false
    }
}

extension PrintExportIdempotencyCache: Sendable where Artifact: Sendable {}

/// Per-view reusable RGBA16Float / RG16Float / R16Float scratch textures for the 3-pass photochemical pipeline.
/// Owned per MTKView Coordinator (and ephemerally for offscreen exports) to prevent allocations and thread contention.
final class MonochromePassScratch {
    private(set) var width: Int = 0
    private(set) var height: Int = 0
    private(set) var baseTex: MTLTexture?       // Full-res RG16Float: .r = y_hd, .g = halation energy
    private(set) var halQ1Tex: MTLTexture?      // 1/4-res R16Float horizontal blur scratch
    private(set) var halNarrowTex: MTLTexture?  // 1/4-res R16Float narrow Gaussian sigma1
    private(set) var halE1Tex: MTLTexture?      // 1/8-res R16Float horizontal blur scratch
    private(set) var halWideTex: MTLTexture?    // 1/8-res R16Float wide Gaussian sigma2 = 2.5 * sigma1

    func ensure(device: MTLDevice, width: Int, height: Int) -> Bool {
        let safeW = max(width, 4)
        let safeH = max(height, 4)
        if self.width == safeW, self.height == safeH,
           baseTex != nil, halQ1Tex != nil, halNarrowTex != nil, halE1Tex != nil, halWideTex != nil {
            return true
        }

        let qW = max(safeW / 4, 2)
        let qH = max(safeH / 4, 2)
        let eW = max(safeW / 8, 2)
        let eH = max(safeH / 8, 2)

        func makeRT(_ format: MTLPixelFormat, _ w: Int, _ h: Int) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format,
                width: w,
                height: h,
                mipmapped: false
            )
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .private
            return device.makeTexture(descriptor: desc)
        }

        baseTex      = makeRT(.rgba16Float, safeW, safeH)
        halQ1Tex     = makeRT(.r16Float, qW, qH)
        halNarrowTex = makeRT(.r16Float, qW, qH)
        halE1Tex     = makeRT(.r16Float, eW, eH)
        halWideTex   = makeRT(.r16Float, eW, eH)

        if baseTex != nil, halQ1Tex != nil, halNarrowTex != nil, halE1Tex != nil, halWideTex != nil {
            self.width = safeW
            self.height = safeH
            return true
        }
        return false
    }
}

/// 【串行原片归档限流器】确保连拍时同一时刻最多只有 1 张全彩原片（12MP–48MP）或原生 DNG 正在编码与写相册，
/// 彻底消除无上限 `Task.detached` 并发展开多张全彩大图引发的 iOS JetSam OOM。
actor CompanionArchiveSerialQueue {
    private var tailTask: Task<Void, Never>?

    func enqueue(_ operation: @escaping @Sendable () async -> Void) {
        let previous = tailTask
        let current = Task.detached(priority: .utility) {
            // 【内存契约】严格等待前一张伴生原片释放全部 CGImage / Data 缓冲区后再启动下一张
            await previous?.value
            await operation()
        }
        tailTask = current
    }

    /// 仅供单元测试与诊断等待队列排空使用
    func drain() async {
        await tailTask?.value
    }
}

/// 【Swift 6 并发安全后台保活令牌】封装 `UIApplication.beginBackgroundTask`，使用 `NSLock` 保证幂等单次结束：
/// 1. 避免捕获可变局部变量导致的 Swift 6 严格并发编译错误；
/// 2. 在主线程过期回调（expirationHandler）中同步立即执行 `endBackgroundTask`，严防 Watchdog 0x8badf00d；
/// 3. 确保用户按下快门后立刻锁屏或切后台时，伴生彩色原片 / DNG 仍能完整写入系统相册不丢失。
private final class BackgroundTaskToken: @unchecked Sendable {
    private let lock = NSLock()
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    @MainActor
    func begin(name: String) {
        let id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.endIfNeeded()
        }
        lock.lock()
        identifier = id
        lock.unlock()
    }

    func endIfNeeded() {
        lock.lock()
        let id = identifier
        identifier = .invalid
        lock.unlock()
        guard id != .invalid else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                UIApplication.shared.endBackgroundTask(id)
            }
        } else {
            DispatchQueue.main.async {
                UIApplication.shared.endBackgroundTask(id)
            }
        }
    }
}

/// Single entry, owned by one editing session or serial showcase renderer.
/// Only immutable input pixels are shared. Each view keeps its own render targets.
final class SourceTextureCache {
    private weak var image: UIImage?
    private var maxEdge: CGFloat?
    private var texture: (MTLTexture, Bool)?

    func lookup(_ source: UIImage, maxLongEdge: CGFloat?, device: MTLDevice?) -> (MTLTexture, Bool)? {
        guard image === source, maxEdge == maxLongEdge,
              let texture, texture.0.device === device else { return nil }
        return texture
    }

    func store(_ pair: (MTLTexture, Bool), for source: UIImage, maxLongEdge: CGFloat?) {
        image = source
        maxEdge = maxLongEdge
        texture = pair
    }

    func clear() {
        image = nil
        texture = nil
        maxEdge = nil
    }
}

/// An already rotated full-size negative. Fine cropping and output aspect are
/// deliberately excluded because they are applied later, using the original transform.
struct OrientedPrintSource: Sendable {
    private let original: UIImage
    private let turns: Int
    private let flipped: Bool
    private let image: UIImage

    init?(source: UIImage, transform: PrintCropTransform) {
        guard transform.normalizedQuarterTurns != 0 || transform.isFlippedHorizontal else { return nil }
        original = source
        turns = transform.normalizedQuarterTurns
        flipped = transform.isFlippedHorizontal
        image = MonochromeEngine.applyQuarterRotationAndFlip(
            source, quarterTurns: turns, isFlippedHorizontal: flipped
        )
    }

    func matching(_ source: UIImage, transform: PrintCropTransform) -> UIImage? {
        guard original === source, turns == transform.normalizedQuarterTurns,
              flipped == transform.isFlippedHorizontal else { return nil }
        return image
    }
}

/// Core 3-Pass 16-bit Float Metal monochrome silver-halide engine shared by the live Camera viewfinder,
/// Film Catalog A/B split comparison, Mechanical Darkroom easel, and full-resolution offscreen print exporter.
final class MonochromeEngine: @unchecked Sendable {
    static let shared = MonochromeEngine()

    private let companionArchiveQueue = CompanionArchiveSerialQueue()

    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?
    let bypassPipeline: MTLRenderPipelineState?
    let basePassPipeline: MTLRenderPipelineState?
    let blurPassPipeline: MTLRenderPipelineState?
    let compositePipeline: MTLRenderPipelineState?
    let spectralAtlasTexture: MTLTexture?
    private(set) var isSpectralAtlasLoaded: Bool = false
    private let textureLoader: MTKTextureLoader?
    private var textureCache: CVMetalTextureCache?

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()
        self.textureLoader = dev.map { MTKTextureLoader(device: $0) }

        if let dev {
            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &cache)
            self.textureCache = cache
            let (atlasTex, loaded) = Self.loadSpectralAtlasTexture(device: dev)
            self.spectralAtlasTexture = atlasTex
            self.isSpectralAtlasLoaded = loaded

            if let library = dev.makeDefaultLibrary(),
               let vert = library.makeFunction(name: "plataQuadVertex") {
                func buildPipeline(fragment name: String, format: MTLPixelFormat) -> MTLRenderPipelineState? {
                    guard let frag = library.makeFunction(name: name) else { return nil }
                    let desc = MTLRenderPipelineDescriptor()
                    desc.vertexFunction = vert
                    desc.fragmentFunction = frag
                    desc.colorAttachments[0].pixelFormat = format
                    return try? dev.makeRenderPipelineState(descriptor: desc)
                }

                self.bypassPipeline    = buildPipeline(fragment: "plataBypassFragment", format: .bgra8Unorm)
                self.basePassPipeline  = buildPipeline(fragment: "plataBasePassFragment", format: .rgba16Float)
                self.blurPassPipeline  = buildPipeline(fragment: "plataBlurPassFragment", format: .r16Float)
                self.compositePipeline = buildPipeline(fragment: "plataCompositePassFragment", format: .bgra8Unorm)
            } else {
                self.bypassPipeline = nil
                self.basePassPipeline = nil
                self.blurPassPipeline = nil
                self.compositePipeline = nil
            }
        } else {
            self.bypassPipeline = nil
            self.basePassPipeline = nil
            self.blurPassPipeline = nil
            self.compositePipeline = nil
            self.spectralAtlasTexture = nil
            self.isSpectralAtlasLoaded = false
        }
    }

    /// Loads the pre-baked 384x320 IEEE-754 Float16 81-wavelength (380-780 nm) spectral chromaticity atlas.
    private static func loadSpectralAtlasTexture(device: MTLDevice) -> (MTLTexture?, Bool) {
        let width = 384
        let height = 320
        let expectedBytes = width * height * 2

        let candidateBundles = [Bundle.main, Bundle(for: MonochromeEngine.self)]
        var binData: Data?
        for b in candidateBundles {
            if let url = b.url(forResource: "plata_spectral_81wl_384x320_f16", withExtension: "bin", subdirectory: "SpectralLUTs")
                ?? b.url(forResource: "plata_spectral_81wl_384x320_f16", withExtension: "bin"),
               let data = try? Data(contentsOf: url),
               data.count == expectedBytes {
                binData = data
                break
            }
        }

        if let binData {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .r16Float,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            desc.storageMode = .shared
            if let tex = device.makeTexture(descriptor: desc) {
                binData.withUnsafeBytes { ptr in
                    if let base = ptr.baseAddress {
                        tex.replace(
                            region: MTLRegionMake2D(0, 0, width, height),
                            mipmapLevel: 0,
                            withBytes: base,
                            bytesPerRow: width * 2
                        )
                    }
                }
                return (tex, true)
            }
        }

        // Safe 1x1 fallback texture so Pass 1 binding is always non-nil
        let fbDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: 1, height: 1, mipmapped: false)
        fbDesc.usage = [.shaderRead]
        fbDesc.storageMode = .shared
        let fb = device.makeTexture(descriptor: fbDesc)
        var oneThird: UInt16 = 0x3555 // ~0.3333 in FP16
        fb?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &oneThird, bytesPerRow: 2)
        return (fb, false)
    }

    func makeTexture(
        from image: UIImage, maxLongEdge: CGFloat? = nil, cache: SourceTextureCache? = nil
    ) -> (MTLTexture, Bool)? {
        guard let cache else { return uploadTexture(image, maxLongEdge: maxLongEdge) }
        if let pair = cache.lookup(image, maxLongEdge: maxLongEdge, device: device) {
            return pair
        }
        cache.clear()
        guard let pair = uploadTexture(image, maxLongEdge: maxLongEdge) else { return nil }
        cache.store(pair, for: image, maxLongEdge: maxLongEdge)
        return pair
    }

    private func uploadTexture(_ image: UIImage, maxLongEdge: CGFloat?) -> (MTLTexture, Bool)? {
        guard let cgImage = normalizedCGImage(image, maxLongEdge: maxLongEdge) else { return nil }
        let isP3 = (cgImage.colorSpace?.name == CGColorSpace.displayP3)
        if let loader = textureLoader,
           let tex = try? loader.newTexture(
               cgImage: cgImage,
               options: [
                   .SRGB: false,
                   .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
                   .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
               ]
           ) {
            return (tex, isP3)
        }
        if let fallback = makeTextureDirectFallback(from: cgImage) {
            // Direct fallback redraws into sRGB color space cleanly.
            return (fallback, false)
        }
        return nil
    }

    /// Infallible BGRA8Unorm sRGB CPU->GPU texture upload fallback when MTKTextureLoader rejects
    /// wide-gamut, 16-bit, or non-standard CGImage pixel layouts.
    private func makeTextureDirectFallback(from cgImage: CGImage) -> MTLTexture? {
        guard let device else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var raw = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: &raw,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        raw.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                tex.replace(
                    region: MTLRegionMake2D(0, 0, width, height),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: bytesPerRow
                )
            }
        }
        return tex
    }

    func flushMemoryCaches() {
        if let cache = textureCache {
            CVMetalTextureCacheFlush(cache, 0)
        }
    }

    func makeTexture(from pixelBuffer: CVPixelBuffer) -> (MTLTexture, CVMetalTexture, Bool)? {
        guard let cache = textureCache else { return nil }
        // CRITICAL: Must flush CVMetalTextureCache every frame so recycled CVPixelBuffers are returned
        // immediately to AVCaptureVideoDataOutput's ~15-frame hardware pool (otherwise camera freezes after 0.5s!).
        CVMetalTextureCacheFlush(cache, 0)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex, let metalTex = CVMetalTextureGetTexture(cvTex) else {
            return nil
        }
        let primaries = CVBufferCopyAttachment(pixelBuffer, kCVImageBufferColorPrimariesKey, nil) as? String
        let isP3 = (primaries == (kCVImageBufferColorPrimaries_P3_D65 as String))
        return (metalTex, cvTex, isP3)
    }

    private func buildUniforms(
        sourceTexture: MTLTexture,
        isDisplayP3: Bool,
        viewSize: CGSize,
        config: MonochromeRenderConfig,
        halationActive: Bool,
        isLivePreview: Bool = false
    ) -> MonochromeUniformsSwift {
        let p = config.params
        let f = config.filter.linearTransmission
        let sh = p.toning.toneShadow * p.baseTint.shadowMult
        let mid = p.toning.toneMid * p.baseTint.midMult
        let hi = p.toning.toneHigh * p.baseTint.highMult

        // Enable 81-wavelength spectral atlas when loaded, enabled, and matching a legacy/built-in stock's baseline RGB weights
        let stockIdx = p.spectralProfileIndex
        var use81WL = isSpectralAtlasLoaded && config.useSpectralLUT && !config.filter.isStarFilter && stockIdx >= 0 && stockIdx < 6
        if use81WL, stockIdx < SpectralAtlasLookup.stockIds.count,
           let baseStock = FilmStock.findByIdIncludingLegacy(SpectralAtlasLookup.stockIds[stockIdx]) {
            let base = baseStock.params
            let weightDelta = abs(p.filmWeightR - base.filmWeightR) + abs(p.filmWeightG - base.filmWeightG) + abs(p.filmWeightB - base.filmWeightB)
            // If Pro Calibration Lab customized spectral RGB weights, seamlessly honor the custom weights
            if weightDelta > 0.005 {
                use81WL = false
            }
        }
        let tau81 = use81WL ? SpectralAtlasLookup.tau(stockIndex: stockIdx, filter: config.filter) : 1.0

        // Physical Black Mist 1 (Tier E) & 4-Point Cross-Screen Star Filter (ST) optical glass parameters
        let isBlackMist = config.filter.isBlackMist
        let baseSoftness = config.isRawOpticalSource ? min(p.filmSoftness * 0.35, 0.12) : p.filmSoftness
        let effSoftness = isBlackMist ? min(max(baseSoftness + 0.18, 0.18), 0.46) : baseSoftness
        let optics = config.filter.emulsionOptics(params: p)

        return MonochromeUniformsSwift(
            filmWeightsAndGain: SIMD4<Float>(p.filmWeightR, p.filmWeightG, p.filmWeightB, config.maxAutoGain),
            filterTransAndP3: SIMD4<Float>(f.x, f.y, f.z, isDisplayP3 ? 1.0 : 0.0),
            hdCore: SIMD4<Float>(p.blackFloor, p.whiteCeil, p.pivotEV, p.baseContrast),
            hdCurveAndOffsets: SIMD4<Float>(p.nu, p.eps, p.grade, p.highlights),
            acutanceAndBypass: SIMD4<Float>(p.shadows, optics.acutance, p.acutanceRadius, config.bypassRaw ? 1.0 : 0.0),
            halationAndZoom: SIMD4<Float>(optics.threshold, optics.glow, optics.radius, config.zoom),
            grainParams: SIMD4<Float>(
                p.grainStrength,
                p.grainSize * max(config.exportGrainScaleBoost, 0.5),
                p.grainClumpMix,
                p.grainShadowFloor
            ),
            grainSeedAndPan: SIMD4<Float>(p.grain, config.grainSeed, config.pan.x, config.pan.y),
            sizes: SIMD4<Float>(
                Float(sourceTexture.width),
                Float(sourceTexture.height),
                Float(max(viewSize.width, 1)),
                Float(max(viewSize.height, 1))
            ),
            toneShadowAndDmax: SIMD4<Float>(sh.x, sh.y, sh.z, p.toning.seleniumDmaxBoost),
            toneMidAndVignette: SIMD4<Float>(mid.x, mid.y, mid.z, p.vignetteStrength),
            toneHighAndReserved: SIMD4<Float>(hi.x, hi.y, hi.z, halationActive ? 1.0 : 0.0),
            spectralTileAndTau: SIMD4<Float>(
                Float(stockIdx),
                Float(config.filter.spectralRowIndex),
                tau81,
                use81WL ? 1.0 : 0.0
            ),
            emulsionCraft: SIMD4<Float>(
                effSoftness,
                p.callierQ,
                p.grainMorphology,
                config.showHighlightZebra ? 1.0 : 0.0
            ),
            darkroomCraft: SIMD4<Float>(
                p.chemistryMode.shaderIndex,
                config.showZoneMap ? 1.0 : 0.0,
                isLivePreview ? 2.0 : 1.0,
                p.grainLumaMode.shaderIndex
            ),
            opticalAperture: SIMD4<Float>(
                config.opticalApertureMode.bokehStrength,
                config.opticalFocusPoint.x,
                config.opticalFocusPoint.y,
                config.opticalApertureMode.deepClarityBoost
            ),
            // 即使误将实时配置传给静态冲印，着色器也只能收到确定性的零。
            liveNoiseAndPadding: SIMD4<Float>(isLivePreview ? config.isoNoiseFactor : 0, 0, 0, 0)
        )
    }

    /// Encodes the full 3-Pass 16-bit Float photochemical render pipeline onto `finalPass`.
    /// Returns `true` ONLY when the final render pass actually encoded draw commands onto `finalPass`.
    @discardableResult
    func encodePipeline(
        commandBuffer: MTLCommandBuffer,
        finalPass: MTLRenderPassDescriptor,
        sourceTexture: MTLTexture,
        isDisplayP3: Bool,
        viewSize: CGSize,
        config: MonochromeRenderConfig,
        scratch: MonochromePassScratch,
        isLivePreview: Bool = false
    ) -> Bool {
        guard let device else { return false }

        // Fast path: raw color comparison (long-press in Darkroom)
        if config.bypassRaw {
            guard let bypassPipeline, let enc = commandBuffer.makeRenderCommandEncoder(descriptor: finalPass) else { return false }
            var uniforms = buildUniforms(
                sourceTexture: sourceTexture,
                isDisplayP3: isDisplayP3,
                viewSize: viewSize,
                config: config,
                halationActive: false
            )
            enc.setRenderPipelineState(bypassPipeline)
            enc.setFragmentTexture(sourceTexture, index: 0)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<MonochromeUniformsSwift>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
            return true
        }

        let targetW = max(Int(viewSize.width.rounded()), 4)
        let targetH = max(Int(viewSize.height.rounded()), 4)
        guard let basePassPipeline,
              let blurPassPipeline,
              let compositePipeline,
              scratch.ensure(device: device, width: targetW, height: targetH),
              let baseTex = scratch.baseTex,
              let halQ1Tex = scratch.halQ1Tex,
              let halNarrowTex = scratch.halNarrowTex,
              let halE1Tex = scratch.halE1Tex,
              let halWideTex = scratch.halWideTex else {
            return false
        }

        let isBlackMist = config.filter.isBlackMist
        let isStarFilter = config.filter.isStarFilter
        let optics = config.filter.emulsionOptics(params: config.params)
        let effHalGlow = optics.glow
        let effHalRadius = optics.radius
        // #899 Optimization 3: Skip multi-pass live halation pyramid on everyday low-halation stocks (6 passes -> 2 passes!),
        // while keeping full live bloom/star glow on CINE 250 / INFRA 400 / BM / ST and 100% full halation on every capture/export!
        let halationActive = isLivePreview
            ? (effHalGlow >= 0.22 || isBlackMist || isStarFilter)
            : (effHalGlow > 0.001 || isStarFilter)
        var uniforms = buildUniforms(
            sourceTexture: sourceTexture,
            isDisplayP3: isDisplayP3,
            viewSize: CGSize(width: targetW, height: targetH),
            config: config,
            halationActive: halationActive,
            isLivePreview: isLivePreview
        )

        // PASS 1: Full-res RGBA16Float (Linearize -> 81-WL Spectral x Filter -> Log-Richards H&D + Slope + Halation Energy)
        // PASS 1: Full-res Linearize -> Spectral x Filter -> Linear Dodge/Burn -> H&D Curve + Halation Energy
        var dbUniforms = DodgeBurnUniformsSwift.make(
            primitives: config.dodgeBurnPrimitives,
            showMask: config.showDodgeBurnMask
        )
        let baseDesc = MTLRenderPassDescriptor()
        baseDesc.colorAttachments[0].texture = baseTex
        baseDesc.colorAttachments[0].loadAction = .dontCare
        baseDesc.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: baseDesc) {
            enc.setRenderPipelineState(basePassPipeline)
            enc.setFragmentTexture(sourceTexture, index: 0)
            enc.setFragmentTexture(spectralAtlasTexture, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<MonochromeUniformsSwift>.stride, index: 0)
            enc.setFragmentBytes(&dbUniforms, length: MemoryLayout<DodgeBurnUniformsSwift>.stride, index: 1)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        // PASS 2: Dual-Radius Separable Gaussian Halation Pyramid (1/4 res sigma1 + 1/8 res sigma2 = 2.5*sigma1)
        if halationActive {
            let shortEdge = Float(min(targetW, targetH))
            let sigma1Px = max(effHalRadius * shortEdge, 1.5)
            // Keep Pass 2a (baseTex -> 1/4 res) strictly Nyquist-bandlimited (<= 5.5 full-res px/tap; <= 2.2px for razor-crisp ST star cores)
            let narrowCap: Float = isStarFilter ? 2.2 : 5.5
            let narrowStepPx = min(sigma1Px / 2.2, narrowCap)
            let narrowStepX = narrowStepPx / Float(targetW)
            let narrowStepY = narrowStepPx / Float(targetH)
            // Keep first 1/8-res pass <= 13 full-res px/tap (<= 1.6 eighth-res texels) for 100% smooth circular falloff
            let wideStepPx = min(sigma1Px * 2.5 / 2.2, 13.0)
            let wideStepX = wideStepPx / Float(targetW)
            let wideStepY = wideStepPx / Float(targetH)

            func runBlur(src: MTLTexture, dst: MTLTexture, step: SIMD2<Float>, useGreen: Bool) {
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = dst
                pass.colorAttachments[0].loadAction = .dontCare
                pass.colorAttachments[0].storeAction = .store
                guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
                var b = BlurUniformsSwift(texelStep: step, useGreenChannel: useGreen ? 1.0 : 0.0)
                enc.setRenderPipelineState(blurPassPipeline)
                enc.setFragmentTexture(src, index: 0)
                enc.setFragmentBytes(&b, length: MemoryLayout<BlurUniformsSwift>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }

            runBlur(src: baseTex, dst: halQ1Tex, step: SIMD2<Float>(narrowStepX, 0), useGreen: true)
            runBlur(src: halQ1Tex, dst: halNarrowTex, step: SIMD2<Float>(0, narrowStepY), useGreen: false)
            runBlur(src: halNarrowTex, dst: halE1Tex, step: SIMD2<Float>(wideStepX, 0), useGreen: false)
            runBlur(src: halE1Tex, dst: halWideTex, step: SIMD2<Float>(0, wideStepY), useGreen: false)
            // Nyquist-safe tightly-overlapping 1/8-res cascaded Gaussian passes for silky, isotropic Black-Mist bloom
            if effHalRadius > 0.020 {
                let scale: Float = min(max(effHalRadius / 0.020, 1.0), 2.8)
                let basePasses = effHalRadius > 0.044 ? 4 : (effHalRadius > 0.032 ? 3 : 2)
                let passes = isLivePreview
                    ? min(basePasses, DevicePerformanceTier.currentThermalAware.liveHalationMaxCascades)
                    : basePasses
                for pIdx in 0..<passes {
                    let mult = (1.15 + Float(pIdx) * 0.28) * min(1.0 + (scale - 1.0) * 0.25, 1.45)
                    let stepX = wideStepX * mult
                    let stepY = wideStepY * mult
                    runBlur(src: halWideTex, dst: halE1Tex, step: SIMD2<Float>(stepX, 0), useGreen: false)
                    runBlur(src: halE1Tex, dst: halWideTex, step: SIMD2<Float>(0, stepY), useGreen: false)
                }
            }
        }

        // PASS 3: Full-res Composite (MTF DoG Acutance -> Linear Halation -> Beta-Bell Grain -> 3-Zone Toning)
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: finalPass) else {
            return false
        }
        enc.setRenderPipelineState(compositePipeline)
        enc.setFragmentTexture(baseTex, index: 0)
        enc.setFragmentTexture(halNarrowTex, index: 1)
        enc.setFragmentTexture(halWideTex, index: 2)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<MonochromeUniformsSwift>.stride, index: 0)
        enc.setFragmentBytes(&dbUniforms, length: MemoryLayout<DodgeBurnUniformsSwift>.stride, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        return true
    }

    /// Applies exact 90° quarter-turns and optional horizontal mirror flip to a source negative.
    /// Used both for instant Print Room preview orientation and offscreen full-res export.
    static func applyQuarterRotationAndFlip(
        _ source: UIImage,
        quarterTurns: Int,
        isFlippedHorizontal: Bool
    ) -> UIImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        if turns == 0 && !isFlippedHorizontal {
            return source
        }
        let srcW = max(1, source.size.width * source.scale)
        let srcH = max(1, source.size.height * source.scale)
        let swapDims = (turns % 2 == 1)
        let outSize = CGSize(width: swapDims ? srcH : srcW, height: swapDims ? srcW : srcH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        return UIGraphicsImageRenderer(size: outSize, format: fmt).image { ctx in
            let cg = ctx.cgContext
            // Unified cross-platform transform order: p' = R(turns * 90° CW) · S_x · p
            // (horizontal mirror FIRST in source coordinates, THEN clockwise quarter-turn rotation).
            // CoreGraphics CTM post-multiplies, so call rotate BEFORE scaleBy.
            cg.translateBy(x: outSize.width * 0.5, y: outSize.height * 0.5)
            if turns != 0 {
                cg.rotate(by: CGFloat(turns) * .pi * 0.5)
            }
            if isFlippedHorizontal {
                cg.scaleBy(x: -1.0, y: 1.0)
            }
            source.draw(in: CGRect(x: -srcW * 0.5, y: -srcH * 0.5, width: srcW, height: srcH))
        }
    }

    /// Pre-crops and straightens a color negative in exact WYSIWYG parity with the Gallery Print Room
    /// before running the silver-gelatin Metal shader, keeping silver grain 100% razor-sharp with zero black corners.
    static func transformNegativeForPrint(
        _ source: UIImage,
        baseFormat: EaselFormat,
        transform: PrintCropTransform,
        targetLongEdge: Int,
        orientedSource: OrientedPrintSource? = nil
    ) -> UIImage {
        let oriented = orientedSource?.matching(source, transform: transform)
            ?? applyQuarterRotationAndFlip(
                source,
                quarterTurns: transform.normalizedQuarterTurns,
                isFlippedHorizontal: transform.isFlippedHorizontal
            )
        guard transform.hasFineTransform else {
            return oriented
        }

        let ratio = transform.resolvedRatio(baseFormat: baseFormat)
        let outW = max(64, ratio >= 1.0 ? targetLongEdge : Int((CGFloat(targetLongEdge) * ratio).rounded()))
        let outH = max(64, ratio >= 1.0 ? Int((CGFloat(targetLongEdge) / ratio).rounded()) : targetLongEdge)
        let outSize = CGSize(width: outW, height: outH)

        let srcW = max(1, oriented.size.width * oriented.scale)
        let srcH = max(1, oriented.size.height * oriented.scale)
        let srcAspect = srcW / srcH
        let drawW: CGFloat
        let drawH: CGFloat
        if srcAspect > ratio {
            drawH = outSize.height
            drawW = outSize.height * srcAspect
        } else {
            drawW = outSize.width
            drawH = outSize.width / max(srcAspect, 0.01)
        }

        let effScale = transform.effectiveScale(for: ratio)
        let clampedPan = transform.clampedPan(srcAspect: srcAspect, targetRatio: ratio)
        let angleRad = CGFloat(transform.straightenDegrees) * .pi / 180.0

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        return UIGraphicsImageRenderer(size: outSize, format: fmt).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .high
            cg.translateBy(
                x: outSize.width * 0.5 + CGFloat(clampedPan.x) * outSize.width,
                y: outSize.height * 0.5 + CGFloat(clampedPan.y) * outSize.height
            )
            cg.rotate(by: angleRad)
            cg.scaleBy(x: effScale, y: effScale)
            oriented.draw(in: CGRect(x: -drawW * 0.5, y: -drawH * 0.5, width: drawW, height: drawH))
        }
    }

    /// Full-resolution offscreen Metal print renderer with exact 16px MCU-aligned easel crop,
    /// Print Room crop/rotate/straighten transform, and 7 museum archival mounting styles.
    func renderFinalPrint(
        source: UIImage,
        format: EaselFormat,
        config: MonochromeRenderConfig,
        longEdge: Int = 2400,
        plaque: ExhibitionPlaqueSpec? = nil,
        cropTransform: PrintCropTransform = PrintCropTransform(),
        orientedSource: OrientedPrintSource? = nil,
        sourceCache: SourceTextureCache? = nil
    ) -> UIImage? {
        let preparedSource = Self.transformNegativeForPrint(
            source,
            baseFormat: format,
            transform: cropTransform,
            targetLongEdge: longEdge,
            orientedSource: orientedSource
        )
        guard let device,
              let commandQueue,
              let (srcTex, isP3) = makeTexture(from: preparedSource, cache: sourceCache) else {
            return nil
        }

        // Snap render dimensions to exact 16px MCU multiples (matching Android PlataOffscreenExporter.snap16)
        func snap16(_ value: Int) -> Int {
            max(16, ((value + 8) / 16) * 16)
        }
        let ratio = cropTransform.resolvedRatio(baseFormat: format)
        let outW = snap16(ratio >= 1.0 ? longEdge : Int((CGFloat(longEdge) * ratio).rounded()))
        let outH = snap16(ratio >= 1.0 ? Int((CGFloat(longEdge) / ratio).rounded()) : longEdge)

        var exportConfig = config
        if cropTransform.hasFineTransform {
            // `transformNegativeForPrint` already baked zoom/pan/straighten into `preparedSource` at `ratio`;
            // zero shader zoom/pan so the framing is never double-applied or clipped with black borders.
            exportConfig.zoom = 1.0
            exportConfig.pan = .zero
        }
        exportConfig.showHighlightZebra = false
        exportConfig.showZoneMap = false
        exportConfig.showDodgeBurnMask = false

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: outW,
            height: outH,
            mipmapped: false
        )
        texDesc.usage = [.renderTarget, .shaderRead]
        texDesc.storageMode = .shared
        guard let outTex = device.makeTexture(descriptor: texDesc),
              let cmdBuf = commandQueue.makeCommandBuffer() else { return nil }

        let finalPass = MTLRenderPassDescriptor()
        finalPass.colorAttachments[0].texture = outTex
        finalPass.colorAttachments[0].loadAction = .clear
        finalPass.colorAttachments[0].clearColor = MTLClearColorMake(0.035, 0.035, 0.043, 1.0)
        finalPass.colorAttachments[0].storeAction = .store

        let scratch = MonochromePassScratch()
        let encoded = encodePipeline(
            commandBuffer: cmdBuf,
            finalPass: finalPass,
            sourceTexture: srcTex,
            isDisplayP3: isP3,
            viewSize: CGSize(width: outW, height: outH),
            config: exportConfig,
            scratch: scratch
        )
        guard encoded else {
            LaunchDiagnosticsLogger.shared.log(
                category: "Metal",
                level: .error,
                "Offscreen Metal encodePipeline returned false (missing pipeline state or scratch FBO)"
            )
            return nil
        }

        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

        guard cmdBuf.status == .completed else {
            LaunchDiagnosticsLogger.shared.log(
                category: "Metal",
                level: .error,
                "Offscreen Metal command buffer failed (status=\(cmdBuf.status.rawValue), error=\(cmdBuf.error?.localizedDescription ?? "unknown"))"
            )
            return nil
        }

        let bytesPerRow = outW * 4
        var rawBytes = [UInt8](repeating: 0, count: bytesPerRow * outH)
        outTex.getBytes(&rawBytes, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, outW, outH), mipmapLevel: 0)

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: &rawBytes,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ), let cgImg = ctx.makeImage() else { return nil }

        let rendered = UIImage(cgImage: cgImg, scale: 1.0, orientation: .up)
        let matStyle = config.params.effectiveMatStyle
        return matStyle == .fullBleed
            ? rendered
            : applyExhibitionMount(rendered, ratio: ratio, toning: config.params.toning, matStyle: matStyle, plaque: plaque)
    }

    /// Encodes a UIImage into a color-managed sRGB JPEG with explicit sRGB ICC profile,
    /// upright Orientation=1, PLATA recipe EXIF/IPTC metadata, and XMP DigitalSourceType=digitalCapture
    /// (anti-AI-mislabeling provenance compliant with GB 45438-2025 & social platform checks).
    func encodeColorManagedSRGBJPEG(
        _ image: UIImage,
        quality: CGFloat = 0.94,
        metadata: PrintExportMetadata = PrintExportMetadata()
    ) -> Data? {
        guard let cg = normalizedSRGBCGImage(image) else {
            return image.jpegData(compressionQuality: quality)
        }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return image.jpegData(compressionQuality: quality)
        }

        let recipeDesc = "Stock: Ag47 \(metadata.stockCode) | Filter: \(metadata.filterCode) | Toning: \(metadata.toningCode) | Export: \(metadata.preset.rawValue)"
        let softwareTag = "Ag47 Darkroom \(LaunchDiagnosticsLogger.appVersion)"

        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImageDestinationOptimizeColorForSharing: true,
            kCGImagePropertyOrientation: 1,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFSoftware: softwareTag,
                kCGImagePropertyTIFFOrientation: 1
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: recipeDesc
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCCaptionAbstract: recipeDesc,
                kCGImagePropertyIPTCKeywords: ["Ag47", "Monochrome", metadata.stockCode, metadata.filterCode, metadata.toningCode]
            ]
        ]

        // Note: Rendered CGImages contain zero GPS data by construction (privacy clean for social exports).

        // Attach XMP iptcExt:DigitalSourceType = digitalCapture provenance via CGImageMetadata
        let xmpMeta = CGImageMetadataCreateMutable()
        _ = CGImageMetadataRegisterNamespaceForPrefix(
            xmpMeta,
            "http://iptc.org/std/Iptc4xmpExt/2008-02-29/" as CFString,
            "Iptc4xmpExt" as CFString,
            nil
        )
        _ = CGImageMetadataSetValueWithPath(
            xmpMeta,
            nil,
            "Iptc4xmpExt:DigitalSourceType" as CFString,
            "http://cv.iptc.org/newscodes/digitalsourcetype/digitalCapture" as CFString
        )
        _ = CGImageMetadataSetValueWithPath(
            xmpMeta,
            nil,
            "dc:description" as CFString,
            recipeDesc as CFString
        )

        CGImageDestinationAddImageAndMetadata(dest, cg, xmpMeta, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return image.jpegData(compressionQuality: quality)
        }
        return mutableData as Data
    }

    private func normalizedSRGBCGImage(_ image: UIImage) -> CGImage? {
        guard let srcCG = normalizedCGImage(image) else { return nil }
        if srcCG.colorSpace?.name == CGColorSpace.sRGB {
            return srcCG
        }
        let w = srcCG.width
        let h = srcCG.height
        guard w > 0, h > 0,
              let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: w,
                  height: h,
                  bitsPerComponent: 8,
                  bytesPerRow: w * 4,
                  space: srgb,
                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else {
            return srcCG
        }
        ctx.draw(srcCG, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    enum PhotoWriteFailure: Error { case accessDenied }

    struct CaptureSaveResult: Sendable {
        enum PrintState { case renderFailed, denied, failed, saved }
        enum OriginalState { case off, denied, queued, saved, failed }
        var print: PrintState = .renderFailed
        var original: OriginalState = .off
        var originalRetained: Bool { original == .queued || original == .saved }
    }

    private func canAddPhotos() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    func saveToPhotoLibrary(_ image: UIImage, metadata: PrintExportMetadata = PrintExportMetadata()) async throws {
        guard await canAddPhotos() else { throw PhotoWriteFailure.accessDenied }
        try await writePrint(image, metadata: metadata)
    }

    // Rendering, committing a print and retaining the original are independent outcomes.
    func saveCameraCapture(_ printImage: UIImage?, metadata: PrintExportMetadata, colorOriginal: UIImage?,
                           rawDNG: Data?) async -> CaptureSaveResult {
        var result = CaptureSaveResult()
        let hasRaw = rawDNG?.isEmpty == false
        guard printImage != nil || colorOriginal != nil || hasRaw else { return result }
        guard await canAddPhotos() else {
            if printImage != nil { result.print = .denied }
            if colorOriginal != nil || hasRaw { result.original = .denied }
            return result
        }
        if let printImage {
            do {
                try await writePrint(printImage, metadata: metadata)
                result.print = .saved
            } catch {
                result.print = .failed
                LaunchDiagnosticsLogger.shared.log(category: "Photos", level: .error, "Print save failed: \(error.localizedDescription)")
            }
        }
        if let rawDNG, !rawDNG.isEmpty {
            result.original = await stageOriginal(rawDNG, raw: true, code: metadata.stockCode)
            if result.originalRetained { return result }
        }
        if let colorOriginal {
            let encoded = await Task.detached(priority: .utility) { [self] in
                autoreleasepool {
                    self.encodeColorManagedSRGBJPEG(colorOriginal, quality: 0.94, metadata: metadata)
                }
            }.value
            guard let bytes = encoded, !bytes.isEmpty else {
                result.original = .failed
                LaunchDiagnosticsLogger.shared.log(category: "Photos", level: .error, "Original JPEG encoding failed")
                return result
            }
            result.original = await stageOriginal(bytes, raw: false, code: metadata.stockCode)
        }
        return result
    }

    private func writePrint(_ image: UIImage, metadata: PrintExportMetadata) async throws {
        try Task.checkCancellation()
        let filename = "Ag47_\(metadata.stockCode.replacingOccurrences(of: " ", with: "_")).jpg"
        let jpegData: Data? = await Task.detached(priority: .utility) { [self] in
            autoreleasepool {
                self.encodeColorManagedSRGBJPEG(image, quality: metadata.preset.jpegQuality, metadata: metadata)
            }
        }.value
        try Task.checkCancellation()
        if let jpegData, !jpegData.isEmpty {
            // Save the silver-gelatin sRGB print immediately (avoids PhotoKit PHPhotosErrorDomain 3300
            // rejected paired .alternatePhoto mutations that waste ~650ms on aspect-cropped prints).
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                let photoOpts = PHAssetResourceCreationOptions()
                photoOpts.originalFilename = filename
                photoOpts.uniformTypeIdentifier = UTType.jpeg.identifier
                req.addResource(with: .photo, data: jpegData, options: photoOpts)
            }
        } else {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }

    private static var originalDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Ag47OriginalQueue", isDirectory: true)
    }

    actor OriginalSpool {
        // Bound persistent backlog while Photos is unavailable. Never evict a pending original.
        private let limit = 256 * 1024 * 1024
        private var inFlightPaths: Set<String> = []

        func claimInFlight(_ url: URL) -> Bool {
            inFlightPaths.insert(url.standardizedFileURL.path).inserted
        }

        func releaseInFlight(_ url: URL) {
            inFlightPaths.remove(url.standardizedFileURL.path)
        }

        /// 先占位再跨 actor 入队；后台恢复与新原片归档重叠时，同一文件只能入队一次。
        @discardableResult
        func enqueue(_ file: URL, on queue: CompanionArchiveSerialQueue,
                     operation: @escaping @Sendable (URL) async -> Void) async -> Bool {
            let key = file.standardizedFileURL
            guard claimInFlight(key) else { return false }
            await queue.enqueue { await self.finish(key, operation: operation) }
            return true
        }

        private func finish(_ file: URL, operation: @Sendable (URL) async -> Void) async {
            // 直接在持有占位的 actor 上释放，确保失败、提前返回及重入均可重试。
            defer { releaseInFlight(file) }
            await operation(file)
        }

        func stage(_ data: Data, at url: URL) throws -> Bool {
            guard !data.isEmpty, data.count <= limit else { return false }
            var directory = url.deletingLastPathComponent()
            let fm = FileManager.default
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            var options = URLResourceValues()
            options.isExcludedFromBackup = true
            try directory.setResourceValues(options)
            let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
            var remaining = limit - data.count
            for file in files where file.lastPathComponent.hasPrefix("Ag47_") {
                remaining -= (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if remaining < 0 { return false }
            }
            guard remaining >= 0 else { return false }
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        }
    }

    private let spool = OriginalSpool()

    private func stageOriginal(_ data: Data, raw: Bool, code: String) async -> CaptureSaveResult.OriginalState {
        guard !data.isEmpty else { return .failed }
        let safe = code.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        let name = "Ag47_\(raw ? "RAW" : "COLOR")_\(safe)_\(UUID().uuidString).\(raw ? "dng" : "jpg")"
        let url = Self.originalDirectory.appendingPathComponent(name)
        if (try? await spool.stage(data, at: url)) == true {
            await enqueueOriginal(url)
            return .queued
        }
        // Bound memory by applying back-pressure to this capture if staging failed.
        return await Self.importOriginal(url, data: data) ? .saved : .failed
    }

    func resumePendingOriginals() async {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        guard status == .authorized || status == .limited,
              let files = try? FileManager.default.contentsOfDirectory(at: Self.originalDirectory,
                  includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
        for file in files where file.lastPathComponent.hasPrefix("Ag47_") && ["dng", "jpg"].contains(file.pathExtension) {
            await enqueueOriginal(file)
        }
    }

    private func enqueueOriginal(_ file: URL) async {
        await spool.enqueue(file, on: companionArchiveQueue) { reservedFile in
            guard FileManager.default.fileExists(atPath: reservedFile.path) else { return }
            _ = await Self.importOriginal(reservedFile, data: nil)
        }
    }

    private static func importOriginal(_ file: URL, data: Data?) async -> Bool {
        let token = BackgroundTaskToken()
        await token.begin(name: "Ag47.ArchiveOriginal")
        defer { token.endIfNeeded() }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = file.lastPathComponent
                options.uniformTypeIdentifier = (file.pathExtension == "dng" ? UTType.rawImage : UTType.jpeg).identifier
                if let data {
                    request.addResource(with: .photo, data: data, options: options)
                } else {
                    options.shouldMoveFile = true
                    request.addResource(with: .photo, fileURL: file, options: options)
                }
            }
            if data == nil { try? FileManager.default.removeItem(at: file) }
            return true
        } catch {
            LaunchDiagnosticsLogger.shared.log(category: "Photos", level: .warning,
                "Companion archive failed: \(error.localizedDescription)")
            return false
        }
    }

    /// 16px MCU-aligned Exhibition Silver-Gelatin Mounting:
    /// - Optical-center bottom-weighted margins (1.35x-1.38x) countering visual gravity
    /// - Spectrophotometric OLED anti-glare paper whites (#F2F2F4 / #F2F0EF / #F5F1EC, never harsh #FFFFFF)
    /// - Optional restrained 1.3% hand-filed negative carrier black frame anchored to real silver Dmax (sRGB ~12)
    /// - Exact 16px MCU multiples on inner photo, margins, and outer canvas for artifact-free social compression.
    /// Supports all 7 curated exhibition mounts (Museum Mat, Filed Carrier, 35mm Sprocket Film Strip,
    /// Obsidian Dark Mat, Double-Rule Fine Art, Instant Exhibition Plate).
    func applyExhibitionMount(
        _ image: UIImage,
        ratio: CGFloat,
        toning: PaperToning,
        matStyle: PrintMatStyle,
        plaque: ExhibitionPlaqueSpec? = nil
    ) -> UIImage {
        func snap16(_ v: Int, minVal: Int = 16) -> Int {
            max(minVal, ((v + 8) / 16) * 16)
        }
        let innerW = snap16(Int(image.size.width.rounded()))
        let innerH = snap16(Int(image.size.height.rounded()))
        let shortEdge = Double(min(innerW, innerH))

        // Dedicated 35mm Sprocket Film Strip Renderer
        if matStyle == .filmStrip {
            return apply35mmFilmStripMount(
                image,
                innerW: innerW,
                innerH: innerH,
                shortEdge: shortEdge,
                ratio: ratio,
                stockCode: plaque?.stockCode ?? "STREET 400"
            )
        }

        let hasPlaque = (plaque?.hasAnyContent == true) && matStyle.supportsExhibitionPlaque
        let hasNote = !(plaque?.trimmedNote.isEmpty ?? true)
        let isSquareish = abs(ratio - 1.0) < 0.08

        let isPortraitInstant = (matStyle == .instantPlate) && (ratio < 0.96)
        let leftPad: Int
        let rightPad: Int
        let topPad: Int
        let bottomPad: Int
        switch matStyle {
        case .instantPlate:
            // Orientation-aware Instant Plate ("半张白底"):
            // Portrait photo (ratio < 0.96) -> thin borders on L/T/B + generous ~42% white signature panel on RIGHT;
            // Landscape / square photo (ratio >= 0.96) -> thin borders on L/T/R + generous ~42% white signature panel on BOTTOM.
            let thin = snap16(Int((shortEdge * 0.055).rounded()), minVal: 24)
            if isPortraitInstant {
                leftPad = thin
                topPad = thin
                bottomPad = thin
                rightPad = snap16(Int((Double(innerW) * 0.78).rounded()), minVal: thin * 6)
            } else {
                leftPad = thin
                rightPad = thin
                topPad = thin
                let panelMult = (ratio < 1.06) ? 0.68 : 0.78
                bottomPad = snap16(Int((Double(innerH) * panelMult).rounded()), minVal: thin * 6)
            }
        case .doubleRule:
            let side = snap16(Int((shortEdge * 0.185).rounded()), minVal: 72)
            leftPad = side
            rightPad = side
            topPad = side
            let baseB = snap16(Int((Double(topPad) * 1.34).rounded()), minVal: side + 16)
            let plaqueMin = snap16(Int((shortEdge * (hasNote ? 0.27 : 0.235)).rounded()), minVal: baseB)
            bottomPad = hasPlaque ? max(baseB, plaqueMin) : baseB
        case .obsidianMat:
            let side = snap16(Int((shortEdge * (isSquareish ? 0.15 : 0.135)).rounded()), minVal: 48)
            leftPad = side
            rightPad = side
            topPad = side
            let baseB = snap16(Int((Double(topPad) * 1.36).rounded()), minVal: side + 16)
            let plaqueMin = snap16(Int((shortEdge * (hasNote ? 0.245 : 0.205)).rounded()), minVal: baseB)
            bottomPad = hasPlaque ? max(baseB, plaqueMin) : baseB
        default:
            // Museum Mat & Filed Carrier
            let sideFrac: Double = isSquareish ? 0.15 : 0.13
            let bottomWeightMult: Double = (ratio >= 1.45 || isSquareish) ? 1.38 : 1.35
            let side = snap16(Int((shortEdge * sideFrac).rounded()), minVal: 48)
            leftPad = side
            rightPad = side
            topPad = side
            let baseB = snap16(Int((Double(topPad) * bottomWeightMult).rounded()), minVal: side + 16)
            let plaqueMin = snap16(Int((shortEdge * (hasNote ? 0.245 : 0.205)).rounded()), minVal: baseB)
            bottomPad = hasPlaque ? max(baseB, plaqueMin) : baseB
        }

        let canvasW = snap16(innerW + leftPad + rightPad)
        let canvasH = snap16(innerH + topPad + bottomPad)
        let canvasSize = CGSize(width: canvasW, height: canvasH)
        let photoX = isPortraitInstant ? leftPad : (canvasW - innerW) / 2
        let photoY = topPad

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: fmt)
        return renderer.image { ctx in
            let cg = ctx.cgContext

            let paperColor: UIColor
            if matStyle == .obsidianMat {
                paperColor = UIColor(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 20.0 / 255.0, alpha: 1.0)
            } else if matStyle == .doubleRule {
                paperColor = UIColor(red: 245.0 / 255.0, green: 242.0 / 255.0, blue: 235.0 / 255.0, alpha: 1.0)
            } else if matStyle == .instantPlate {
                paperColor = UIColor(red: 244.0 / 255.0, green: 243.0 / 255.0, blue: 239.0 / 255.0, alpha: 1.0)
            } else {
                // OLED anti-glare spectrophotometric baryta / 4-ply museum cotton paper whites (L* 95.0-95.5)
                paperColor = switch toning {
                case .silver:   UIColor(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 244.0 / 255.0, alpha: 1.0)
                case .selenium: UIColor(red: 242.0 / 255.0, green: 240.0 / 255.0, blue: 239.0 / 255.0, alpha: 1.0)
                case .warm:     UIColor(red: 245.0 / 255.0, green: 241.0 / 255.0, blue: 236.0 / 255.0, alpha: 1.0)
                }
            }
            paperColor.setFill()
            cg.fill(CGRect(origin: .zero, size: canvasSize))

            // Subtle museum cotton fiber micro-weave grain
            cg.saveGState()
            var seed: UInt64 = 0x51A7A140
            let fiberAlpha: CGFloat = (matStyle == .obsidianMat) ? 0.022 : 0.014
            for _ in 0..<2400 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let rx = CGFloat((seed >> 33) % UInt64(canvasW))
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let ry = CGFloat((seed >> 33) % UInt64(canvasH))
                let shade: CGFloat = ((seed & 1) == 0) ? 0.0 : 1.0
                cg.setFillColor(UIColor(white: shade, alpha: fiberAlpha).cgColor)
                cg.fill(CGRect(x: rx, y: ry, width: 2.0, height: 1.5))
            }
            cg.restoreGState()

            let photoRect = CGRect(x: photoX, y: photoY, width: innerW, height: innerH)

            switch matStyle {
            case .filedCarrier:
                let carrierW = max(12.0, CGFloat((shortEdge * 0.024).rounded()))
                let outerCarrierRect = photoRect.insetBy(dx: -carrierW, dy: -carrierW)
                let dmaxColor: UIColor = switch toning {
                case .silver:   UIColor(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 13.0 / 255.0, alpha: 1.0)
                case .selenium: UIColor(red: 13.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
                case .warm:     UIColor(red: 16.0 / 255.0, green: 13.0 / 255.0, blue: 10.0 / 255.0, alpha: 1.0)
                }
                cg.saveGState()
                let path = CGMutablePath()
                let steps = 56
                let amp = max(1.4, CGFloat(shortEdge * 0.0022))
                func jitter(_ idx: Int, _ salt: Int) -> CGFloat {
                    let v = sin(Double(idx) * 1.73 + Double(salt) * 4.19) * 0.6 + cos(Double(idx) * 3.11 + Double(salt)) * 0.4
                    return CGFloat(v) * amp
                }
                path.move(to: CGPoint(x: outerCarrierRect.minX, y: outerCarrierRect.minY))
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    path.addLine(to: CGPoint(x: outerCarrierRect.minX + outerCarrierRect.width * t, y: outerCarrierRect.minY + jitter(i, 1)))
                }
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    path.addLine(to: CGPoint(x: outerCarrierRect.maxX + jitter(i, 2), y: outerCarrierRect.minY + outerCarrierRect.height * t))
                }
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    path.addLine(to: CGPoint(x: outerCarrierRect.maxX - outerCarrierRect.width * t, y: outerCarrierRect.maxY + jitter(i, 3)))
                }
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    path.addLine(to: CGPoint(x: outerCarrierRect.minX + jitter(i, 4), y: outerCarrierRect.maxY - outerCarrierRect.height * t))
                }
                path.closeSubpath()
                cg.setShadow(offset: .zero, blur: 1.4, color: dmaxColor.withAlphaComponent(0.55).cgColor)
                cg.setFillColor(dmaxColor.cgColor)
                cg.addPath(path)
                cg.fillPath()
                cg.restoreGState()

            case .obsidianMat:
                // Satin-silver beveled hairline window inside dark archival museum board
                let outerRule = photoRect.insetBy(dx: -max(4.0, CGFloat(shortEdge * 0.004)), dy: -max(4.0, CGFloat(shortEdge * 0.004)))
                UIColor(white: 0.85, alpha: 0.24).setStroke()
                cg.setLineWidth(max(1.2, CGFloat(shortEdge * 0.0011)))
                cg.stroke(outerRule)
                UIColor(white: 0.92, alpha: 0.36).setStroke()
                cg.setLineWidth(max(1.0, CGFloat(shortEdge * 0.0008)))
                cg.stroke(photoRect.insetBy(dx: -0.6, dy: -0.6))

            case .doubleRule:
                // Collector fine-art double engraved plate-mark hairline border
                let ruleGap = max(12.0, CGFloat((shortEdge * 0.016).rounded()))
                let outerFrame = photoRect.insetBy(dx: -ruleGap, dy: -ruleGap)
                UIColor(red: 40.0 / 255.0, green: 38.0 / 255.0, blue: 36.0 / 255.0, alpha: 0.34).setStroke()
                cg.setLineWidth(max(1.4, CGFloat(shortEdge * 0.0012)))
                cg.stroke(outerFrame)
                let midFrame = photoRect.insetBy(dx: -ruleGap * 0.45, dy: -ruleGap * 0.45)
                UIColor(red: 40.0 / 255.0, green: 38.0 / 255.0, blue: 36.0 / 255.0, alpha: 0.16).setStroke()
                cg.setLineWidth(max(0.9, CGFloat(shortEdge * 0.0007)))
                cg.stroke(midFrame)
                UIColor(white: 0.12, alpha: 0.48).setStroke()
                cg.setLineWidth(1.5)
                cg.stroke(photoRect.insetBy(dx: -0.75, dy: -0.75))

            case .instantPlate:
                // Iconic recessed glossy Polaroid film-pocket shadow bezel
                let pocketPad = max(3.5, CGFloat(shortEdge * 0.0038))
                let pocketRect = photoRect.insetBy(dx: -pocketPad, dy: -pocketPad)
                UIColor(white: 0.0, alpha: 0.22).setFill()
                cg.fill(pocketRect)
                UIColor(white: 0.0, alpha: 0.30).setStroke()
                cg.setLineWidth(max(2.0, CGFloat(shortEdge * 0.0020)))
                cg.stroke(pocketRect)

            default:
                // Classic Museum Mat crisp bevel window hairline
                UIColor(white: 0.12, alpha: 0.45).setStroke()
                cg.setLineWidth(1.5)
                cg.stroke(photoRect.insetBy(dx: -0.75, dy: -0.75))
            }

            image.draw(in: photoRect)

            if let plaque, hasPlaque {
                if isPortraitInstant {
                    drawInstantRightPanelPlaque(
                        in: cg,
                        photoRect: photoRect,
                        canvasW: CGFloat(canvasW),
                        shortEdge: CGFloat(shortEdge),
                        toning: toning,
                        plaque: plaque
                    )
                } else if matStyle == .instantPlate {
                    drawInstantBottomPanelPlaque(
                        in: cg,
                        photoRect: photoRect,
                        bottomPad: CGFloat(bottomPad),
                        shortEdge: CGFloat(shortEdge),
                        toning: toning,
                        plaque: plaque
                    )
                } else {
                    drawContemporaryExhibitionPlaque(
                        in: cg,
                        photoRect: photoRect,
                        bottomPad: CGFloat(bottomPad),
                        shortEdge: CGFloat(shortEdge),
                        toning: toning,
                        isDarkMount: matStyle.isDarkMount,
                        isInstantPlate: false,
                        plaque: plaque
                    )
                }
            }
        }
    }

    /// Authentic 35mm dark acetate film strip mount with rounded rectangular sprocket perforations
    /// and warm amber-gold laser-etched Ag47 rebate edge lettering.
    private func apply35mmFilmStripMount(
        _ image: UIImage,
        innerW: Int,
        innerH: Int,
        shortEdge: Double,
        ratio: CGFloat,
        stockCode: String
    ) -> UIImage {
        func snap16(_ v: Int, minVal: Int = 16) -> Int {
            max(minVal, ((v + 8) / 16) * 16)
        }
        let horizontalSprockets = ratio > 1.22
        let sprocketBand = snap16(Int((shortEdge * 0.145).rounded()), minVal: 64)
        let endPad = snap16(Int((shortEdge * 0.035).rounded()), minVal: 24)

        let canvasW = snap16(horizontalSprockets ? (innerW + endPad * 2) : (innerW + sprocketBand * 2))
        let canvasH = snap16(horizontalSprockets ? (innerH + sprocketBand * 2) : (innerH + endPad * 2))
        let photoX = (canvasW - innerW) / 2
        let photoY = (canvasH - innerH) / 2
        let canvasSize = CGSize(width: canvasW, height: canvasH)
        let photoRect = CGRect(x: photoX, y: photoY, width: innerW, height: innerH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        return UIGraphicsImageRenderer(size: canvasSize, format: fmt).image { ctx in
            let cg = ctx.cgContext
            // Deep 35mm black acetate film base
            UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: canvasSize))

            // Draw crisp rounded rectangular translucent sprocket holes
            let holeFill = UIColor(red: 36.0 / 255.0, green: 36.0 / 255.0, blue: 39.0 / 255.0, alpha: 1.0)
            let holeRim = UIColor(white: 1.0, alpha: 0.14)
            let amberInk = UIColor(red: 214.0 / 255.0, green: 152.0 / 255.0, blue: 62.0 / 255.0, alpha: 0.90)
            let rebateText = "Ag47 \(stockCode)  ·  14A ▸"
            let fontSize = max(12.0, CGFloat((shortEdge * 0.017).rounded()))
            let rebateAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: amberInk,
                .kern: fontSize * 0.12
            ]

            if horizontalSprockets {
                let holeW = CGFloat(sprocketBand) * 0.42
                let holeH = CGFloat(sprocketBand) * 0.50
                let targetPitch = holeW * 1.95
                let safeInset = holeW * 0.65
                let usableSpan = max(holeW, CGFloat(canvasW) - safeInset * 2)
                let count = max(6, Int(floor((usableSpan - holeW) / targetPitch)) + 1)
                let actualPitch = count > 1 ? (usableSpan - holeW) / CGFloat(count - 1) : 0
                let startX = safeInset
                for i in 0..<count {
                    let x = startX + CGFloat(i) * actualPitch
                    for yCenter in [CGFloat(sprocketBand) * 0.42, CGFloat(canvasH) - CGFloat(sprocketBand) * 0.42] {
                        let r = CGRect(x: x, y: yCenter - holeH * 0.5, width: holeW, height: holeH)
                        let p = UIBezierPath(roundedRect: r, cornerRadius: holeW * 0.22)
                        holeFill.setFill()
                        p.fill()
                        holeRim.setStroke()
                        p.lineWidth = max(1.0, CGFloat(shortEdge * 0.001))
                        p.stroke()
                    }
                }
                // Engraved amber film rebate markings along inner top & bottom margin
                NSString(string: rebateText).draw(at: CGPoint(x: photoRect.minX, y: photoRect.minY - fontSize * 1.38), withAttributes: rebateAttrs)
                NSString(string: "13A        14        14A").draw(at: CGPoint(x: photoRect.minX, y: photoRect.maxY + fontSize * 0.24), withAttributes: rebateAttrs)
            } else {
                let holeW = CGFloat(sprocketBand) * 0.48
                let holeH = CGFloat(sprocketBand) * 0.36
                let targetPitch = holeH * 1.95
                let safeInset = holeH * 0.65
                let usableSpan = max(holeH, CGFloat(canvasH) - safeInset * 2)
                let count = max(6, Int(floor((usableSpan - holeH) / targetPitch)) + 1)
                let actualPitch = count > 1 ? (usableSpan - holeH) / CGFloat(count - 1) : 0
                let startY = safeInset
                for i in 0..<count {
                    let y = startY + CGFloat(i) * actualPitch
                    for xCenter in [CGFloat(sprocketBand) * 0.42, CGFloat(canvasW) - CGFloat(sprocketBand) * 0.42] {
                        let r = CGRect(x: xCenter - holeW * 0.5, y: y, width: holeW, height: holeH)
                        let p = UIBezierPath(roundedRect: r, cornerRadius: holeH * 0.24)
                        holeFill.setFill()
                        p.fill()
                        holeRim.setStroke()
                        p.lineWidth = max(1.0, CGFloat(shortEdge * 0.001))
                        p.stroke()
                    }
                }
                // Rotated vertical amber rebate markings along left & right edges
                let textSize = NSString(string: rebateText).size(withAttributes: rebateAttrs)
                cg.saveGState()
                cg.translateBy(x: photoRect.minX - fontSize * 0.32, y: CGFloat(canvasH) * 0.5 + textSize.width * 0.5)
                cg.rotate(by: -.pi * 0.5)
                NSString(string: rebateText).draw(at: .zero, withAttributes: rebateAttrs)
                cg.restoreGState()

                let rightRebateText = "13A        14        14A"
                let rightTextSize = NSString(string: rightRebateText).size(withAttributes: rebateAttrs)
                cg.saveGState()
                cg.translateBy(x: photoRect.maxX + fontSize * 1.22, y: CGFloat(canvasH) * 0.5 - rightTextSize.width * 0.5)
                cg.rotate(by: .pi * 0.5)
                NSString(string: rightRebateText).draw(at: .zero, withAttributes: rebateAttrs)
                cg.restoreGState()
            }

            // Crisp negative gate hairline + monochrome image
            UIColor(white: 1.0, alpha: 0.10).setStroke()
            cg.setLineWidth(1.2)
            cg.stroke(photoRect.insetBy(dx: -0.6, dy: -0.6))
            image.draw(in: photoRect)
        }
    }

    /// Contemporary gallery plaque: ZERO darkroom HI/SH/GR/GN recipe sliders.
    /// Pairs clean Film Info (stock / filter / toning + date) directly WITH the 7-step silver-gelatin
    /// tonal swatch strip on the left cluster, balanced by the disciplined crimson ● Ag47 colophon on the right.
    /// Editorial bottom white signature panel for Landscape/Square Instant Plate (横图/方图 -> 底下白),
    /// matching `PrintRoomScreenView.instantBottomPanelPlaque` 1:1 with a 2-line centered artist note above the footer.
    private func drawInstantBottomPanelPlaque(
        in cg: CGContext,
        photoRect: CGRect,
        bottomPad: CGFloat,
        shortEdge: CGFloat,
        toning: PaperToning,
        plaque: ExhibitionPlaqueSpec
    ) {
        let inkPrimary = UIColor(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0, alpha: 0.92)
        let inkSecondary = UIColor(red: 98.0 / 255.0, green: 98.0 / 255.0, blue: 104.0 / 255.0, alpha: 0.88)
        let crimsonDot = UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 1.0)

        let leftX = photoRect.minX
        let rightX = photoRect.maxX
        let availableW = photoRect.width
        let titleFontSize = max(14.0, (shortEdge * 0.018).rounded())
        let metaFontSize = max(11.5, (shortEdge * 0.0135).rounded())
        let noteFontSize = max(16.0, (shortEdge * 0.022).rounded())
        let brandSize = max(25.0, (shortEdge * 0.037).rounded())
        let showDate = plaque.showFilmInfo && !plaque.dateStamp.isEmpty
        let note = plaque.trimmedNote
        let rowH = max(metaFontSize * 1.2, max(12.0, (shortEdge * 0.015).rounded()))
        let bottomMargin = max(20.0, shortEdge * 0.062)

        let titleStep = plaque.showFilmInfo ? (titleFontSize * 1.38) : 0
        let metaStep = (showDate || plaque.showTonalSwatches) ? rowH : 0
        let footerH = max(titleStep + metaStep, plaque.showBrandStamp ? brandSize : 0)
        let footerTop = photoRect.maxY + max(bottomPad * 0.24, bottomPad - bottomMargin - footerH)
        let leftColMaxW = plaque.showBrandStamp ? availableW * 0.72 : availableW

        if !note.isEmpty {
            let noteStyle = NSMutableParagraphStyle()
            noteStyle.alignment = .left
            noteStyle.lineBreakMode = .byTruncatingTail
            let noteFont = UIFont(name: "Georgia-Italic", size: noteFontSize)
                ?? UIFont.italicSystemFont(ofSize: noteFontSize)
            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: noteFont,
                .foregroundColor: inkPrimary,
                .paragraphStyle: noteStyle
            ]
            let maxNoteH = noteFont.lineHeight * 2.15
            let noteTopBound = photoRect.maxY + max(16.0, shortEdge * 0.03)
            let noteBottomBound = footerTop - max(12.0, shortEdge * 0.018)
            let availH = max(noteFont.lineHeight, noteBottomBound - noteTopBound)
            let nsNote = NSString(string: "“\(note)”")
            let measured = nsNote.boundingRect(
                with: CGSize(width: availableW, height: min(maxNoteH, availH)),
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                attributes: noteAttrs,
                context: nil
            )
            let drawH = min(maxNoteH, max(noteFont.lineHeight, ceil(measured.height)))
            let drawY = max(noteTopBound, noteTopBound + (availH - drawH) * 0.5)
            nsNote.draw(
                with: CGRect(x: leftX, y: drawY, width: availableW, height: drawH),
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                attributes: noteAttrs,
                context: nil
            )
        }

        var cursorY = footerTop
        if plaque.showFilmInfo {
            let filterPart = plaque.filterCode == "OFF" ? "" : " · \(plaque.filterCode)"
            let headline = "\(plaque.stockCode)\(filterPart) · \(plaque.toningCode)"
            let headlineAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: titleFontSize, weight: .semibold),
                .foregroundColor: inkPrimary,
                .kern: titleFontSize * 0.10
            ]
            NSString(string: headline).draw(
                in: CGRect(x: leftX, y: cursorY, width: leftColMaxW, height: titleFontSize * 1.42),
                withAttributes: headlineAttrs
            )
            cursorY += titleFontSize * 1.38
        }

        if showDate || plaque.showTonalSwatches {
            var xCursor = leftX
            if showDate {
                let dateAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: metaFontSize, weight: .regular),
                    .foregroundColor: inkSecondary,
                    .kern: metaFontSize * 0.06
                ]
                let dateSize = NSString(string: plaque.dateStamp).size(withAttributes: dateAttrs)
                NSString(string: plaque.dateStamp).draw(
                    at: CGPoint(x: xCursor, y: cursorY + (rowH - dateSize.height) * 0.5),
                    withAttributes: dateAttrs
                )
                xCursor += dateSize.width + max(12.0, shortEdge * 0.016)
            }
            if plaque.showTonalSwatches {
                let swatches = ExhibitionPlaqueSpec.swatchColors(for: toning, stockCode: plaque.stockCode)
                let swatchW = max(15.0, (shortEdge * 0.020).rounded())
                let swatchH = max(11.0, (shortEdge * 0.014).rounded())
                let gap = max(1.5, (shortEdge * 0.0022).rounded())
                let swY = cursorY + (rowH - swatchH) * 0.5
                cg.saveGState()
                for (idx, color) in swatches.enumerated() {
                    let rect = CGRect(x: xCursor + CGFloat(idx) * (swatchW + gap), y: swY, width: swatchW, height: swatchH)
                    cg.setFillColor(color.cgColor)
                    cg.fill(rect)
                    cg.setStrokeColor(UIColor(white: 0.12, alpha: 0.16).cgColor)
                    cg.setLineWidth(max(0.8, shortEdge * 0.0007))
                    cg.stroke(rect)
                }
                cg.restoreGState()
            }
            cursorY += rowH
        }

        if plaque.showBrandStamp {
            let brandFont = UIFont.systemFont(ofSize: brandSize, weight: .bold)
            let brandText = "Ag47"
            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: brandFont,
                .foregroundColor: inkPrimary,
                .kern: -brandSize * 0.028
            ]
            let textSize = NSString(string: brandText).size(withAttributes: brandAttrs)
            let textY = (footerTop + footerH) - textSize.height
            let textX = rightX - textSize.width
            NSString(string: brandText).draw(at: CGPoint(x: textX, y: textY), withAttributes: brandAttrs)

            let dotD = max(9.6, brandSize * 0.32)
            let dotGap = max(6.0, brandSize * 0.22)
            let dotRect = CGRect(
                x: textX - dotGap - dotD,
                y: textY + (textSize.height - dotD) * 0.5 + brandSize * 0.02,
                width: dotD,
                height: dotD
            )
            cg.saveGState()
            cg.setFillColor(crimsonDot.cgColor)
            cg.fillEllipse(in: dotRect)
            cg.restoreGState()
        }
    }

    private func drawContemporaryExhibitionPlaque(
        in cg: CGContext,
        photoRect: CGRect,
        bottomPad: CGFloat,
        shortEdge: CGFloat,
        toning: PaperToning,
        isDarkMount: Bool,
        isInstantPlate: Bool = false,
        plaque: ExhibitionPlaqueSpec
    ) {
        let inkPrimary = isDarkMount
            ? UIColor(red: 232.0 / 255.0, green: 228.0 / 255.0, blue: 221.0 / 255.0, alpha: 0.92)
            : UIColor(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0, alpha: 0.92)
        let inkSecondary = isDarkMount
            ? UIColor(red: 158.0 / 255.0, green: 154.0 / 255.0, blue: 147.0 / 255.0, alpha: 0.88)
            : UIColor(red: 98.0 / 255.0, green: 98.0 / 255.0, blue: 104.0 / 255.0, alpha: 0.88)
        let galleryHairline = isDarkMount
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0, alpha: 0.14)
        let crimsonDot = UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 1.0)

        let leftX = photoRect.minX
        let rightX = photoRect.maxX
        let titleFontSize = max(14.0, (shortEdge * 0.018).rounded())
        let metaFontSize = max(11.5, (shortEdge * 0.0135).rounded())
        let noteFontSize = max(15.0, (shortEdge * 0.020).rounded())
        let showDate = plaque.showFilmInfo && !plaque.dateStamp.isEmpty
        let note = plaque.trimmedNote
        let rowH = max(metaFontSize * 1.2, max(12.0, (shortEdge * 0.015).rounded()))
        let brandSize = max(25.0, (shortEdge * 0.037).rounded())

        let plaqueTop: CGFloat = {
            guard isInstantPlate else {
                return photoRect.maxY + bottomPad * 0.24
            }
            // Anchor the instant plate footer flush near the bottom edge so the wide upper-middle
            // chin stays completely open for handwriting/notes (1:1 match with Print Room preview).
            let bottomMargin = max(20.0, shortEdge * 0.062)
            let titleStep = plaque.showFilmInfo ? (titleFontSize * 1.38) : 0
            let metaStep = (showDate || plaque.showTonalSwatches) ? rowH : 0
            let noteGap = (!note.isEmpty && (showDate || plaque.showTonalSwatches)) ? max(8.0, shortEdge * 0.010) : 0
            let noteStep = !note.isEmpty ? (noteGap + noteFontSize * 1.15) : 0
            let clusterH = max(titleStep + metaStep + noteStep, plaque.showBrandStamp ? brandSize : 0)
            return photoRect.maxY + max(bottomPad * 0.24, bottomPad - bottomMargin - clusterH)
        }()
        let availableW = photoRect.width

        // Subtle Swiss gallery hairline divider (omitted on Polaroid instant plate for authentic open chin!)
        if !isInstantPlate {
            cg.saveGState()
            cg.setFillColor(galleryHairline.cgColor)
            cg.fill(CGRect(x: leftX, y: plaqueTop - max(10, shortEdge * 0.012), width: availableW, height: max(1.0, shortEdge * 0.0009)))
            cg.restoreGState()
        }

        let leftColMaxW = availableW * 0.72
        var cursorY = plaqueTop

        // Left cluster: Clean Film Stock Info (ZERO recipe numbers) paired TOGETHER with 7-Step Tonal Swatch Strip
        if plaque.showFilmInfo {
            let filterPart = plaque.filterCode == "OFF" ? "" : " · \(plaque.filterCode)"
            let headline = "\(plaque.stockCode)\(filterPart) · \(plaque.toningCode)"
            let headlineAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: titleFontSize, weight: .semibold),
                .foregroundColor: inkPrimary,
                .kern: titleFontSize * 0.10
            ]
            NSString(string: headline).draw(
                in: CGRect(x: leftX, y: cursorY, width: leftColMaxW, height: titleFontSize * 1.42),
                withAttributes: headlineAttrs
            )
            cursorY += titleFontSize * 1.38
        }

        // Row 2 Left: Clean DateStamp + 7-Step Silver-Gelatin Tonal Swatch Strip side-by-side
        if showDate || plaque.showTonalSwatches {
            var xCursor = leftX
            if showDate {
                let dateAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: metaFontSize, weight: .regular),
                    .foregroundColor: inkSecondary,
                    .kern: metaFontSize * 0.06
                ]
                let dateSize = NSString(string: plaque.dateStamp).size(withAttributes: dateAttrs)
                NSString(string: plaque.dateStamp).draw(
                    at: CGPoint(x: xCursor, y: cursorY + (rowH - dateSize.height) * 0.5),
                    withAttributes: dateAttrs
                )
                xCursor += dateSize.width + max(12.0, shortEdge * 0.016)
            }
            if plaque.showTonalSwatches {
                let swatches = ExhibitionPlaqueSpec.swatchColors(for: toning, stockCode: plaque.stockCode)
                let swatchW = max(15.0, (shortEdge * 0.020).rounded())
                let swatchH = max(11.0, (shortEdge * 0.014).rounded())
                let gap = max(1.5, (shortEdge * 0.0022).rounded())
                let swY = cursorY + (rowH - swatchH) * 0.5
                cg.saveGState()
                for (idx, color) in swatches.enumerated() {
                    let rect = CGRect(
                        x: xCursor + CGFloat(idx) * (swatchW + gap),
                        y: swY,
                        width: swatchW,
                        height: swatchH
                    )
                    cg.setFillColor(color.cgColor)
                    cg.fill(rect)
                    cg.setStrokeColor(isDarkMount ? UIColor(white: 1.0, alpha: 0.22).cgColor : UIColor(white: 0.12, alpha: 0.16).cgColor)
                    cg.setLineWidth(max(0.8, shortEdge * 0.0007))
                    cg.stroke(rect)
                }
                cg.restoreGState()
            }
            cursorY += rowH + max(8.0, shortEdge * 0.010)
        }

        if !note.isEmpty {
            let noteStyle = NSMutableParagraphStyle()
            noteStyle.lineBreakMode = .byTruncatingTail
            let noteFont = UIFont(name: "Georgia-Italic", size: noteFontSize)
                ?? UIFont.italicSystemFont(ofSize: noteFontSize)
            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: noteFont,
                .foregroundColor: inkPrimary,
                .paragraphStyle: noteStyle
            ]
            NSString(string: "“\(note)”").draw(
                in: CGRect(x: leftX, y: cursorY, width: leftColMaxW, height: noteFontSize * 1.42),
                withAttributes: noteAttrs
            )
        }

        // Right column: Tight Swiss-German geometric sans Ag47 Archival Signature flush-bottom-aligned with balance line!
        if plaque.showBrandStamp {
            let brandFont = UIFont.systemFont(ofSize: brandSize, weight: .bold)
            let brandText = "Ag47"
            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: brandFont,
                .foregroundColor: inkPrimary,
                .kern: -brandSize * 0.028
            ]
            let textSize = NSString(string: brandText).size(withAttributes: brandAttrs)
            let bottomBalanceY: CGFloat = {
                if !note.isEmpty {
                    return cursorY + noteFontSize * 1.15
                }
                return max(plaqueTop + brandFont.ascender, cursorY - max(8.0, shortEdge * 0.010))
            }()
            let textX = rightX - textSize.width
            let textY = bottomBalanceY - brandFont.ascender
            NSString(string: brandText).draw(at: CGPoint(x: textX, y: textY), withAttributes: brandAttrs)

            let dotD = max(9.5, (brandSize * 0.32).rounded())
            let dotRect = CGRect(
                x: textX - dotD - max(6.0, brandSize * 0.22),
                y: bottomBalanceY - brandFont.capHeight * 0.5 - dotD * 0.5,
                width: dotD,
                height: dotD
            )
            cg.saveGState()
            cg.setFillColor(crimsonDot.cgColor)
            cg.fillEllipse(in: dotRect)
            cg.restoreGState()
        }
    }

    /// Editorial right-side white signature panel for Portrait Instant Plate (竖图 -> 右边白).
    private func drawInstantRightPanelPlaque(
        in cg: CGContext,
        photoRect: CGRect,
        canvasW: CGFloat,
        shortEdge: CGFloat,
        toning: PaperToning,
        plaque: ExhibitionPlaqueSpec
    ) {
        let inkPrimary = UIColor(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0, alpha: 0.92)
        let inkSecondary = UIColor(red: 98.0 / 255.0, green: 98.0 / 255.0, blue: 104.0 / 255.0, alpha: 0.88)
        let crimsonDot = UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 1.0)

        let panelLeft = photoRect.maxX
        let panelW = max(1, canvasW - panelLeft)
        let inset = max(24.0, (shortEdge * 0.072).rounded())
        let textX = panelLeft + inset
        let textMaxW = max(40.0, panelW - inset * 2)
        let rightX = canvasW - inset

        let titleSize = max(14.0, (shortEdge * 0.020).rounded())
        let metaSize = max(11.5, (shortEdge * 0.0155).rounded())
        let noteSize = max(15.0, (shortEdge * 0.022).rounded())

        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right
        rightStyle.lineBreakMode = .byTruncatingTail

        var cursorY = photoRect.minY + max(16.0, (shortEdge * 0.045).rounded())
        if plaque.showFilmInfo {
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: titleSize, weight: .semibold),
                .foregroundColor: inkPrimary,
                .kern: titleSize * 0.08,
                .paragraphStyle: rightStyle
            ]
            NSString(string: plaque.stockCode).draw(
                in: CGRect(x: textX, y: cursorY, width: textMaxW, height: titleSize * 1.4),
                withAttributes: titleAttrs
            )
            cursorY += titleSize * 1.42

            let filterPart = plaque.filterCode == "OFF" ? "" : "\(plaque.filterCode) · "
            let subline = "\(filterPart)\(plaque.toningCode)"
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: metaSize, weight: .medium),
                .foregroundColor: inkSecondary,
                .kern: metaSize * 0.07,
                .paragraphStyle: rightStyle
            ]
            NSString(string: subline).draw(
                in: CGRect(x: textX, y: cursorY, width: textMaxW, height: metaSize * 1.4),
                withAttributes: subAttrs
            )
            cursorY += metaSize * 1.38

            if !plaque.dateStamp.isEmpty {
                let dateAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: metaSize, weight: .regular),
                    .foregroundColor: inkSecondary,
                    .kern: metaSize * 0.05,
                    .paragraphStyle: rightStyle
                ]
                NSString(string: plaque.dateStamp).draw(
                    in: CGRect(x: textX, y: cursorY, width: textMaxW, height: metaSize * 1.4),
                    withAttributes: dateAttrs
                )
                cursorY += metaSize * 1.48
            }
        }

        if plaque.showTonalSwatches {
            let swatches = ExhibitionPlaqueSpec.swatchColors(for: toning, stockCode: plaque.stockCode)
            let gap = max(1.5, (shortEdge * 0.0024).rounded())
            let maxTotalW = min(textMaxW, max(120.0, shortEdge * 0.175))
            let swatchW = max(10.0, ((maxTotalW - gap * 6.0) / 7.0).rounded(.down))
            let swatchH = max(8.0, (swatchW * 0.72).rounded())
            let totalSwW = swatchW * CGFloat(swatches.count) + gap * CGFloat(max(0, swatches.count - 1))
            let swStartX = rightX - totalSwW
            cg.saveGState()
            for (idx, color) in swatches.enumerated() {
                let rect = CGRect(
                    x: swStartX + CGFloat(idx) * (swatchW + gap),
                    y: cursorY,
                    width: swatchW,
                    height: swatchH
                )
                cg.setFillColor(color.cgColor)
                cg.fill(rect)
                cg.setStrokeColor(UIColor(white: 0.12, alpha: 0.16).cgColor)
                cg.setLineWidth(max(0.8, shortEdge * 0.0007))
                cg.stroke(rect)
            }
            cg.restoreGState()
            cursorY += swatchH + max(14.0, shortEdge * 0.025)
        }

        let note = plaque.trimmedNote
        if !note.isEmpty {
            let noteStyle = NSMutableParagraphStyle()
            noteStyle.alignment = .right
            noteStyle.lineBreakMode = .byWordWrapping
            noteStyle.lineSpacing = noteSize * 0.25
            let noteFont = UIFont(name: "Georgia-Italic", size: noteSize)
                ?? UIFont.italicSystemFont(ofSize: noteSize)
            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: noteFont,
                .foregroundColor: inkPrimary,
                .paragraphStyle: noteStyle
            ]
            let midY = max(cursorY + shortEdge * 0.04, photoRect.midY - noteSize * 1.6)
            NSString(string: "“\(note)”").draw(
                in: CGRect(x: textX, y: midY, width: textMaxW, height: noteSize * 5.2),
                withAttributes: noteAttrs
            )
        }

        if plaque.showBrandStamp {
            let brandSize = max(25.0, (shortEdge * 0.039).rounded())
            let brandFont = UIFont.systemFont(ofSize: brandSize, weight: .bold)
            let brandText = "Ag47"
            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: brandFont,
                .foregroundColor: inkPrimary,
                .kern: -brandSize * 0.028
            ]
            let textSize = NSString(string: brandText).size(withAttributes: brandAttrs)
            let bottomBaselineY = photoRect.maxY - max(10.0, shortEdge * 0.014)
            let bx = rightX - textSize.width
            let by = bottomBaselineY - brandFont.ascender
            NSString(string: brandText).draw(at: CGPoint(x: bx, y: by), withAttributes: brandAttrs)

            let dotD = max(9.5, (brandSize * 0.32).rounded())
            let dotRect = CGRect(
                x: bx - dotD - max(6.0, brandSize * 0.22),
                y: bottomBaselineY - brandFont.capHeight * 0.5 - dotD * 0.5,
                width: dotD,
                height: dotD
            )
            cg.saveGState()
            cg.setFillColor(crimsonDot.cgColor)
            cg.fillEllipse(in: dotRect)
            cg.restoreGState()
        }
    }

    /// Samples a 9x9 linear-light neighborhood around normalized UV [0..1] to produce an exact
    /// pre-curve seed log-luma anchor (log2(L / 0.18)) for single-finger Edge-Lock Dodge & Burn.
    func sampleSeedLogLuma(image: UIImage, uv: SIMD2<Float>) -> Float {
        guard let cg = normalizedCGImage(image) else { return 0.0 }
        let w = cg.width
        let h = cg.height
        guard w > 0, h > 0 else { return 0.0 }
        let cx = min(max(Int((Float(w) * uv.x).rounded()), 0), w - 1)
        let cy = min(max(Int((Float(h) * uv.y).rounded()), 0), h - 1)
        let x0 = max(0, cx - 4)
        let y0 = max(0, cy - 4)
        let rw = min(9, w - x0)
        let rh = min(9, h - y0)
        guard let crop = cg.cropping(to: CGRect(x: x0, y: y0, width: rw, height: rh)),
              let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return 0.0 }
        var px = [UInt8](repeating: 0, count: rw * rh * 4)
        guard let ctx = CGContext(
            data: &px, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4,
            space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0.0 }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: rw, height: rh))

        func eotf(_ u: UInt8) -> Float {
            let v = Float(u) / 255.0
            return (v <= 0.04045) ? (v / 12.92) : pow((v + 0.055) / 1.055, 2.4)
        }
        var sum: Float = 0.0
        let count = rw * rh
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = eotf(px[i])
            let g = eotf(px[i + 1])
            let b = eotf(px[i + 2])
            sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        let avgLin = max(sum / Float(max(count, 1)), 1e-5)
        return log2(avgLin / 0.18)
    }

    private func normalizedCGImage(_ image: UIImage, maxLongEdge: CGFloat? = nil) -> CGImage? {
        let rawW = max(1, (image.size.width * image.scale).rounded())
        let rawH = max(1, (image.size.height * image.scale).rounded())
        let longest = max(rawW, rawH)
        let needsScale = (maxLongEdge != nil) && (longest > (maxLongEdge ?? longest))
        if !needsScale, image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let ratio = (needsScale && longest > 0) ? ((maxLongEdge ?? longest) / longest) : 1.0
        let pixelSize = CGSize(
            width: max(1, (rawW * ratio).rounded()),
            height: max(1, (rawH * ratio).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: pixelSize))
        }
        return normalized.cgImage
    }
}

/// SwiftUI wrapper around MTKView for 60fps monochrome silver-halide preview.
struct MonochromeMetalView: UIViewRepresentable {
    var sourceImage: UIImage?
    var frameBridge: LiveFrameBridge?
    var sourceCache: SourceTextureCache? = nil
    var config: MonochromeRenderConfig

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MonochromeEngine.shared.device
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0.035, 0.035, 0.043, 1.0)
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.framebufferOnly = true
        // Universal 2.0× live viewfinder Metal scale across ALL iPhone tiers (#886) for silky high FPS & cooler shutter turnaround.
        // Static Darkroom/Catalog views cap at 2.0× on Classic/Balanced and keep native scale on Flagship; full-res EXPOSE export is untouched.
        let nativeScale = UIScreen.main.scale
        let tier = OpticalPreferences.shared.effectivePerformanceTier
        if frameBridge != nil {
            view.contentScaleFactor = min(nativeScale, tier.liveViewfinderMaxScale)
        } else if tier != .flagship {
            view.contentScaleFactor = min(nativeScale, 2.0)
        }
        view.delegate = context.coordinator
        context.coordinator.config = config
        context.coordinator.frameBridge = frameBridge
        if let frameBridge {
            frameBridge.attach(view)
        } else if let img = sourceImage {
            context.coordinator.lastImage = img
            context.coordinator.staticMaxEdge = tier.darkroomPreviewMaxEdge
            if let pair = MonochromeEngine.shared.makeTexture(from: img, maxLongEdge: tier.darkroomPreviewMaxEdge, cache: sourceCache) {
                context.coordinator.staticTexture = pair.0
                context.coordinator.staticIsDisplayP3 = pair.1
            }
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        // Unrelated SwiftUI changes (banners, counters) do not change a static print.
        // Always honor the first draw, resizing, live frames and texture load retries.
        let coordinator = context.coordinator
        if let frameBridge, coordinator.frameBridge === frameBridge,
           coordinator.config == config, coordinator.lastLiveDrawSize == uiView.drawableSize {
            // New sensor buffers schedule their own redraw. No new rendering work
            // for an unrelated status banner or shutter animation.
            return
        }
        let edge = frameBridge == nil ? OpticalPreferences.shared.effectivePerformanceTier.darkroomPreviewMaxEdge : nil
        if frameBridge == nil, coordinator.staticMaxEdge == edge, coordinator.frameBridge == nil,
           let sourceImage, coordinator.lastImage === sourceImage,
           coordinator.staticTexture != nil, coordinator.config == config,
           coordinator.lastStaticDrawSize == uiView.drawableSize {
            return
        }
        coordinator.lastStaticDrawSize = nil
        coordinator.lastLiveDrawSize = nil
        coordinator.config = config
        if context.coordinator.frameBridge !== frameBridge {
            context.coordinator.frameBridge?.detach(uiView)
            context.coordinator.frameBridge = frameBridge
        }
        // Always ensure active view is attached (protects against orientation-swap race conditions)
        if let frameBridge {
            frameBridge.attach(uiView)
            context.coordinator.staticTexture = nil
        } else if sourceImage == nil {
            // An asynchronous source change must not show the previous photo.
            coordinator.lastImage = nil
            coordinator.staticTexture = nil
        } else if let img = sourceImage, let edge,
                  coordinator.lastImage !== img || coordinator.staticTexture == nil || coordinator.staticMaxEdge != edge {
            context.coordinator.lastImage = img
            context.coordinator.staticTexture = nil
            coordinator.staticMaxEdge = edge
            if let pair = MonochromeEngine.shared.makeTexture(from: img, maxLongEdge: edge, cache: sourceCache) {
                context.coordinator.staticTexture = pair.0
                context.coordinator.staticIsDisplayP3 = pair.1
            }
        }
        if uiView.window != nil && uiView.drawableSize.width >= 2 && uiView.drawableSize.height >= 2 {
            uiView.setNeedsDisplay()
        }
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        // Identity-checked detach: never clear a newly rotated orientation's MTKView!
        coordinator.frameBridge?.detach(uiView)
        uiView.delegate = nil
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var config = MonochromeRenderConfig(params: FilmStock.builtInStocks[2].params, filter: .off)
        var staticTexture: MTLTexture?
        var staticIsDisplayP3: Bool = false
        weak var lastImage: UIImage?
        var staticMaxEdge: CGFloat?
        var lastStaticDrawSize: CGSize?
        var lastLiveDrawSize: CGSize?
        var frameBridge: LiveFrameBridge?
        let scratch = MonochromePassScratch()

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if size.width > 0 && size.height > 0 {
                view.setNeedsDisplay()
            }
        }

        func draw(in view: MTKView) {
            // Skip invalid/zero-sized or detached views during rotation animations to prevent CAMetalLayer drawable hang
            guard view.window != nil,
                  !view.isHidden,
                  view.drawableSize.width >= 2,
                  view.drawableSize.height >= 2 else { return }
            guard let drawable = view.currentDrawable,
                  let pass = view.currentRenderPassDescriptor,
                  let queue = MonochromeEngine.shared.commandQueue,
                  let cmdBuf = queue.makeCommandBuffer() else { return }

            let livePair = frameBridge?.currentBufferAndFrame()
            let liveTriple = livePair.flatMap { MonochromeEngine.shared.makeTexture(from: $0.0) }
            let activeTex: MTLTexture? = liveTriple?.0 ?? staticTexture
            let retainedCVTex = liveTriple?.1
            let isP3: Bool = liveTriple?.2 ?? staticIsDisplayP3

            // For live camera sensor frames, advance the organic grain seed per incoming frame
            // so crystals evolve like live photon shot noise instead of sticking to the screen glass.
            var drawConfig = config
            if let frameIdx = livePair?.1 {
                drawConfig.grainSeed = Float((frameIdx % 997) + 1) * 1.6180339
            }

            if let tex = activeTex {
                let encoded = MonochromeEngine.shared.encodePipeline(
                    commandBuffer: cmdBuf,
                    finalPass: pass,
                    sourceTexture: tex,
                    isDisplayP3: isP3,
                    viewSize: view.drawableSize,
                    config: drawConfig,
                    scratch: scratch,
                    isLivePreview: (frameBridge != nil)
                )
                lastStaticDrawSize = encoded && frameBridge == nil ? view.drawableSize : nil
                lastLiveDrawSize = encoded && frameBridge != nil ? view.drawableSize : nil
            } else if let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) {
                enc.endEncoding()
            }

            if let retainedCVTex {
                let box = RetainedCVTextureBox(value: retainedCVTex)
                cmdBuf.addCompletedHandler { _ in
                    // Keep CVMetalTexture alive until GPU finishes reading it; next frame flushes cache cleanly
                    withExtendedLifetime(box) {}
                }
            }
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}

/// High-contrast sunlit urban architectural starter frame for Simulator & first-launch Darkroom.
enum PlataStarterPhoto {
    static func create(width: Int = 1200, height: Int = 900) -> UIImage {
        if let bundled = UIImage(named: "SampleReferencePhoto") {
            return bundled
        }
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let skyColors = [
                UIColor(red: 0.14, green: 0.34, blue: 0.66, alpha: 1).cgColor,
                UIColor(red: 0.42, green: 0.64, blue: 0.88, alpha: 1).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: skyColors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size.height * 0.6), options: [])
            }

            UIColor(red: 0.86, green: 0.72, blue: 0.56, alpha: 1).setFill()
            cg.fill(CGRect(x: size.width * 0.56, y: size.height * 0.08, width: size.width * 0.44, height: size.height * 0.72))

            UIColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: size.width * 0.42, height: size.height * 0.85))

            let street = UIBezierPath()
            street.move(to: CGPoint(x: size.width * 0.42, y: size.height * 0.55))
            street.addLine(to: CGPoint(x: size.width, y: size.height * 0.55))
            street.addLine(to: CGPoint(x: size.width, y: size.height))
            street.addLine(to: CGPoint(x: size.width * 0.62, y: size.height))
            street.close()
            UIColor(red: 0.78, green: 0.72, blue: 0.64, alpha: 1).setFill()
            street.fill()

            let shadow = UIBezierPath()
            shadow.move(to: CGPoint(x: 0, y: size.height * 0.55))
            shadow.addLine(to: CGPoint(x: size.width * 0.44, y: size.height * 0.55))
            shadow.addLine(to: CGPoint(x: size.width * 0.68, y: size.height))
            shadow.addLine(to: CGPoint(x: 0, y: size.height))
            shadow.close()
            UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1).setFill()
            shadow.fill()

            UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: size.width * 0.485, y: size.height * 0.42, width: 28, height: 28))
            cg.fill(CGRect(x: size.width * 0.482, y: size.height * 0.455, width: 34, height: 88))
        }
    }
}
