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

private struct RetainedCVTextureBox: @unchecked Sendable {
    let value: CVMetalTexture
}

/// Lock-protected live camera frame handoff from AVFoundation sample queue directly to MTKView,
/// avoiding 30–60 Hz SwiftUI view-tree diffing on physical devices.
final class LiveFrameBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var latestBuffer: CVPixelBuffer?
    private var frameCounter: UInt32 = 0
    private weak var targetView: MTKView?

    func attach(_ view: MTKView?) {
        lock.lock()
        targetView = view
        let hasFrame = latestBuffer != nil
        lock.unlock()
        if hasFrame, let view {
            DispatchQueue.main.async {
                view.setNeedsDisplay()
            }
        }
    }

    func publish(_ buffer: CVPixelBuffer) {
        lock.lock()
        latestBuffer = buffer
        frameCounter &+= 1
        let view = targetView
        lock.unlock()
        if let view {
            DispatchQueue.main.async {
                view.setNeedsDisplay()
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

/// Strictly 16-byte aligned 224-byte uniform block mirroring MonochromeUniforms in MonochromeShaders.metal.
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
}

private struct BlurUniformsSwift {
    var texelStep: SIMD2<Float>
    var useGreenChannel: Float
    var _pad: Float = 0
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
    var exportGrainScaleBoost: Float = 1.0
    /// True when source negative was captured via zero-sharpen Bayer RAW / linear ProRAW (reduces ISP anti-sharpen strength).
    var isRawOpticalSource: Bool = false
}

/// Real-photo EXIF / IPTC / XMP provenance metadata written into exported PLATA prints.
struct PrintExportMetadata: Sendable {
    var stockCode: String = "STREET 400"
    var filterCode: String = "OFF"
    var toningCode: String = "SILVER"
    var preset: PrintExportPreset = .archiveFull
}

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

/// Core 3-Pass 16-bit Float Metal monochrome silver-halide engine shared by the live Camera viewfinder,
/// Film Catalog A/B split comparison, Mechanical Darkroom easel, and full-resolution offscreen print exporter.
final class MonochromeEngine: @unchecked Sendable {
    static let shared = MonochromeEngine()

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

    func makeTexture(from image: UIImage) -> (MTLTexture, Bool)? {
        guard let cgImage = normalizedCGImage(image) else { return nil }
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

    func makeTexture(from pixelBuffer: CVPixelBuffer) -> (MTLTexture, CVMetalTexture, Bool)? {
        guard let cache = textureCache else { return nil }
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
        halationActive: Bool
    ) -> MonochromeUniformsSwift {
        let p = config.params
        let f = config.filter.linearTransmission
        let sh = p.toning.toneShadow
        let mid = p.toning.toneMid
        let hi = p.toning.toneHigh

        // Enable 81-wavelength spectral atlas when loaded, enabled, and matching a built-in stock's baseline RGB weights
        let stockIdx = p.spectralProfileIndex
        var use81WL = isSpectralAtlasLoaded && config.useSpectralLUT && stockIdx >= 0 && stockIdx < 6
        if use81WL, stockIdx < FilmStock.builtInStocks.count {
            let base = FilmStock.builtInStocks[stockIdx].params
            let weightDelta = abs(p.filmWeightR - base.filmWeightR) + abs(p.filmWeightG - base.filmWeightG) + abs(p.filmWeightB - base.filmWeightB)
            // If Pro Calibration Lab customized spectral RGB weights, seamlessly honor the custom weights
            if weightDelta > 0.005 {
                use81WL = false
            }
        }
        let tau81 = use81WL ? SpectralAtlasLookup.tau(stockIndex: stockIdx, filter: config.filter) : 1.0

        return MonochromeUniformsSwift(
            filmWeightsAndGain: SIMD4<Float>(p.filmWeightR, p.filmWeightG, p.filmWeightB, config.maxAutoGain),
            filterTransAndP3: SIMD4<Float>(f.x, f.y, f.z, isDisplayP3 ? 1.0 : 0.0),
            hdCore: SIMD4<Float>(p.blackFloor, p.whiteCeil, p.pivotEV, p.baseContrast),
            hdCurveAndOffsets: SIMD4<Float>(p.nu, p.eps, p.grade, p.highlights),
            acutanceAndBypass: SIMD4<Float>(p.shadows, p.acutanceAmount, p.acutanceRadius, config.bypassRaw ? 1.0 : 0.0),
            halationAndZoom: SIMD4<Float>(p.halationThresh, p.halationGlow, p.halationRadiusFrac, config.zoom),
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
            toneMidAndVignette: SIMD4<Float>(mid.x, mid.y, mid.z, 0.16),
            toneHighAndReserved: SIMD4<Float>(hi.x, hi.y, hi.z, halationActive ? 1.0 : 0.0),
            spectralTileAndTau: SIMD4<Float>(
                Float(stockIdx),
                Float(config.filter.spectralRowIndex),
                tau81,
                use81WL ? 1.0 : 0.0
            ),
            emulsionCraft: SIMD4<Float>(
                config.isRawOpticalSource ? min(p.filmSoftness * 0.35, 0.12) : p.filmSoftness,
                p.callierQ,
                p.grainMorphology,
                config.showHighlightZebra ? 1.0 : 0.0
            )
        )
    }

    /// Encodes the full 3-Pass 16-bit Float photochemical render pipeline onto `finalPass`.
    func encodePipeline(
        commandBuffer: MTLCommandBuffer,
        finalPass: MTLRenderPassDescriptor,
        sourceTexture: MTLTexture,
        isDisplayP3: Bool,
        viewSize: CGSize,
        config: MonochromeRenderConfig,
        scratch: MonochromePassScratch
    ) {
        guard let device else { return }

        // Fast path: raw color comparison (long-press in Darkroom)
        if config.bypassRaw {
            guard let bypassPipeline, let enc = commandBuffer.makeRenderCommandEncoder(descriptor: finalPass) else { return }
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
            return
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
            return
        }

        let halationActive = config.params.halationGlow > 0.001
        var uniforms = buildUniforms(
            sourceTexture: sourceTexture,
            isDisplayP3: isDisplayP3,
            viewSize: CGSize(width: targetW, height: targetH),
            config: config,
            halationActive: halationActive
        )

        // PASS 1: Full-res RGBA16Float (Linearize -> 81-WL Spectral x Filter -> Log-Richards H&D + Slope + Halation Energy)
        let baseDesc = MTLRenderPassDescriptor()
        baseDesc.colorAttachments[0].texture = baseTex
        baseDesc.colorAttachments[0].loadAction = .dontCare
        baseDesc.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: baseDesc) {
            enc.setRenderPipelineState(basePassPipeline)
            enc.setFragmentTexture(sourceTexture, index: 0)
            enc.setFragmentTexture(spectralAtlasTexture, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<MonochromeUniformsSwift>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        // PASS 2: Dual-Radius Separable Gaussian Halation Pyramid (1/4 res sigma1 + 1/8 res sigma2 = 2.5*sigma1)
        if halationActive {
            let shortEdge = Float(min(targetW, targetH))
            let sigma1Px = max(config.params.halationRadiusFrac * shortEdge, 1.5)
            // 9-tap Gaussian spans +/- 4 taps -> step ~ sigma / 2.2 in full-res pixels
            let narrowStepX = (sigma1Px / 2.2) / Float(targetW)
            let narrowStepY = (sigma1Px / 2.2) / Float(targetH)
            let wideStepX = (sigma1Px * 2.5 / 2.2) / Float(targetW)
            let wideStepY = (sigma1Px * 2.5 / 2.2) / Float(targetH)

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
        }

        // PASS 3: Full-res Composite (MTF DoG Acutance -> Linear Halation -> Beta-Bell Grain -> 3-Zone Toning)
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: finalPass) {
            enc.setRenderPipelineState(compositePipeline)
            enc.setFragmentTexture(baseTex, index: 0)
            enc.setFragmentTexture(halNarrowTex, index: 1)
            enc.setFragmentTexture(halWideTex, index: 2)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<MonochromeUniformsSwift>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }

    /// Full-resolution offscreen Metal print renderer with exact 16px MCU-aligned easel crop
    /// and optional 16px MCU-aligned museum fiber-paper border (eliminates 4:2:0 DCT ringing).
    func renderFinalPrint(
        source: UIImage,
        format: EaselFormat,
        config: MonochromeRenderConfig,
        longEdge: Int = 2400
    ) -> UIImage? {
        guard let device,
              let commandQueue,
              let (srcTex, isP3) = makeTexture(from: source) else {
            return nil
        }

        // Snap render dimensions to exact 16px MCU multiples for artifact-free YCbCr 4:2:0 JPEG encoding
        func snap16(_ value: Int) -> Int {
            max(16, (value / 16) * 16)
        }
        let ratio = format.ratio
        let outW = snap16(ratio >= 1.0 ? longEdge : Int((CGFloat(longEdge) * ratio).rounded()))
        let outH = snap16(ratio >= 1.0 ? Int((CGFloat(longEdge) / ratio).rounded()) : longEdge)

        var exportConfig = config
        exportConfig.showHighlightZebra = false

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
        encodePipeline(
            commandBuffer: cmdBuf,
            finalPass: finalPass,
            sourceTexture: srcTex,
            isDisplayP3: isP3,
            viewSize: CGSize(width: outW, height: outH),
            config: exportConfig,
            scratch: scratch
        )

        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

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
        return config.params.addDarkroomBorder ? applyMuseumPrintBorder(rendered) : rendered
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

        let recipeDesc = "Stock: PLATA \(metadata.stockCode) | Filter: \(metadata.filterCode) | Toning: \(metadata.toningCode) | Export: \(metadata.preset.rawValue)"
        let softwareTag = "PLATA Darkroom \(LaunchDiagnosticsLogger.appVersion)"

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
                kCGImagePropertyIPTCKeywords: ["PLATA", "Monochrome", metadata.stockCode, metadata.filterCode, metadata.toningCode]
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

    func saveToPhotoLibrary(
        _ image: UIImage,
        metadata: PrintExportMetadata = PrintExportMetadata(),
        pairedRawDNG: Data? = nil
    ) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "PLATA.Photos", code: 1, userInfo: [NSLocalizedDescriptionKey: "请在系统设置中允许「PLATA」保存照片到相册。"])
        }
        if let jpegData = encodeColorManagedSRGBJPEG(image, quality: metadata.preset.jpegQuality, metadata: metadata) {
            if let dngData = pairedRawDNG, !dngData.isEmpty {
                // Attempt native paired RAW+JPEG single asset so social apps see PLATA monochrome
                // while desktop RAW editors access the untouched DNG negative.
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        let req = PHAssetCreationRequest.forAsset()
                        let photoOpts = PHAssetResourceCreationOptions()
                        photoOpts.uniformTypeIdentifier = UTType.jpeg.identifier
                        req.addResource(with: .photo, data: jpegData, options: photoOpts)

                        let rawOpts = PHAssetResourceCreationOptions()
                        rawOpts.uniformTypeIdentifier = "com.adobe.raw-image"
                        rawOpts.originalFilename = "PLATA_\(metadata.stockCode.replacingOccurrences(of: " ", with: "_")).dng"
                        req.addResource(with: .alternatePhoto, data: dngData, options: rawOpts)
                    }
                    return
                } catch {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Photos",
                        level: .warning,
                        "Paired DNG+JPEG save rejected (\(error.localizedDescription)); falling back to standalone sRGB print"
                    )
                }
            }
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: jpegData, options: nil)
            }
        } else {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }

    /// 16px MCU-aligned Museum White Fiber Border: both inner photo and outer border width/height
    /// are exact multiples of 16px, eliminating YCbCr 4:2:0 DCT ringing along the photo boundary
    /// and concentrating up to 2.5x social bitrate onto the monochrome print.
    private func applyMuseumPrintBorder(_ image: UIImage) -> UIImage {
        let innerW = max(16, (Int(image.size.width.rounded()) / 16) * 16)
        let innerH = max(16, (Int(image.size.height.rounded()) / 16) * 16)
        let rawPad = Int((Double(min(innerW, innerH)) * 0.055).rounded())
        let pad = max(32, ((rawPad + 8) / 16) * 16)
        let canvasSize = CGSize(width: innerW + pad * 2, height: innerH + pad * 2)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard // Strict sRGB gamut parity for gallery & social export
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: fmt)
        return renderer.image { ctx in
            // Clean soft-white #F4F4F2 prevents nighttime OLED glare while maintaining zero DCT ringing
            UIColor(red: 0.957, green: 0.957, blue: 0.949, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))
            image.draw(in: CGRect(x: pad, y: pad, width: innerW, height: innerH))
            UIColor(white: 0.08, alpha: 0.80).setStroke()
            ctx.cgContext.setLineWidth(2.0)
            ctx.stroke(CGRect(x: pad, y: pad, width: innerW, height: innerH))
        }
    }

    private func normalizedCGImage(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let pixelSize = CGSize(
            width: max(1, (image.size.width * image.scale).rounded()),
            height: max(1, (image.size.height * image.scale).rounded())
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
        view.delegate = context.coordinator
        context.coordinator.config = config
        context.coordinator.frameBridge = frameBridge
        if let frameBridge {
            frameBridge.attach(view)
        } else if let img = sourceImage {
            context.coordinator.lastImage = img
            if let pair = MonochromeEngine.shared.makeTexture(from: img) {
                context.coordinator.staticTexture = pair.0
                context.coordinator.staticIsDisplayP3 = pair.1
            }
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.config = config
        if context.coordinator.frameBridge !== frameBridge {
            context.coordinator.frameBridge?.attach(nil)
            context.coordinator.frameBridge = frameBridge
            frameBridge?.attach(uiView)
        }
        if frameBridge != nil {
            context.coordinator.staticTexture = nil
        } else if let img = sourceImage, (context.coordinator.lastImage !== img || context.coordinator.staticTexture == nil) {
            context.coordinator.lastImage = img
            if let pair = MonochromeEngine.shared.makeTexture(from: img) {
                context.coordinator.staticTexture = pair.0
                context.coordinator.staticIsDisplayP3 = pair.1
            }
        }
        uiView.setNeedsDisplay()
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        coordinator.frameBridge?.attach(nil)
        uiView.delegate = nil
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var config = MonochromeRenderConfig(params: FilmStock.builtInStocks[2].params, filter: .off)
        var staticTexture: MTLTexture?
        var staticIsDisplayP3: Bool = false
        weak var lastImage: UIImage?
        var frameBridge: LiveFrameBridge?
        let scratch = MonochromePassScratch()

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if size.width > 0 && size.height > 0 {
                view.setNeedsDisplay()
            }
        }

        func draw(in view: MTKView) {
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
                MonochromeEngine.shared.encodePipeline(
                    commandBuffer: cmdBuf,
                    finalPass: pass,
                    sourceTexture: tex,
                    isDisplayP3: isP3,
                    viewSize: view.drawableSize,
                    config: drawConfig,
                    scratch: scratch
                )
            } else if let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) {
                enc.endEncoding()
            }

            if let retainedCVTex {
                let box = RetainedCVTextureBox(value: retainedCVTex)
                cmdBuf.addCompletedHandler { _ in
                    _ = box.value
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
