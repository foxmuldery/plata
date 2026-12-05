import CoreGraphics
import CoreVideo
import Foundation
import Metal
import MetalKit
import Photos
import SwiftUI
import UIKit

struct MonochromeUniformsSwift {
    var channelWeights: SIMD3<Float>
    var highlights: Float
    var shadows: Float
    var grade: Float
    var grainAmount: Float
    var grainSize: Float
    var halationGlow: Float
    var bypassRaw: Float
    var zoom: Float
    var pan: SIMD2<Float>
    var imageSize: SIMD2<Float>
    var viewSize: SIMD2<Float>
    var shadowTint: SIMD3<Float>
    var highlightTint: SIMD3<Float>
    var grainSeed: Float
}

struct MonochromeRenderConfig: Equatable, Sendable {
    var params: DarkroomRecipeParams
    var filter: OpticalColorFilter
    var bypassRaw: Bool = false
    var zoom: Float = 1.0
    var pan: SIMD2<Float> = .zero
    var grainSeed: Float = 1.0
}

/// Core Metal monochrome silver-halide engine shared by BOTH the live Camera viewfinder
/// and the standalone Mechanical Darkroom + full-resolution offscreen print exporter.
final class MonochromeEngine: @unchecked Sendable {
    static let shared = MonochromeEngine()

    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?
    let pipelineState: MTLRenderPipelineState?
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

            if let library = dev.makeDefaultLibrary(),
               let vert = library.makeFunction(name: "plataQuadVertex"),
               let frag = library.makeFunction(name: "plataMonochromeFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vert
                desc.fragmentFunction = frag
                desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.pipelineState = try? dev.makeRenderPipelineState(descriptor: desc)
            } else {
                self.pipelineState = nil
            }
        } else {
            self.pipelineState = nil
        }
    }

    func makeTexture(from image: UIImage) -> MTLTexture? {
        guard let cgImage = normalizedCGImage(image),
              let loader = textureLoader else { return nil }
        return try? loader.newTexture(
            cgImage: cgImage,
            options: [
                .SRGB: false,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
                .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
            ]
        )
    }

    func makeTexture(from pixelBuffer: CVPixelBuffer) -> MTLTexture? {
        guard let cache = textureCache else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }

    func encodeDraw(
        encoder: MTLRenderCommandEncoder,
        sourceTexture: MTLTexture,
        viewSize: CGSize,
        config: MonochromeRenderConfig
    ) {
        guard let pipelineState else { return }
        var uniforms = MonochromeUniformsSwift(
            channelWeights: config.filter.channelWeights,
            highlights: config.params.highlights,
            shadows: config.params.shadows,
            grade: config.params.grade,
            grainAmount: config.params.grain,
            grainSize: config.params.grainSize,
            halationGlow: config.params.halationGlow,
            bypassRaw: config.bypassRaw ? 1.0 : 0.0,
            zoom: config.zoom,
            pan: config.pan,
            imageSize: SIMD2<Float>(Float(sourceTexture.width), Float(sourceTexture.height)),
            viewSize: SIMD2<Float>(Float(max(viewSize.width, 1)), Float(max(viewSize.height, 1))),
            shadowTint: config.params.toning.shadowTint,
            highlightTint: config.params.toning.highlightTint,
            grainSeed: config.grainSeed
        )
        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentTexture(sourceTexture, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MonochromeUniformsSwift>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Full-resolution offscreen Metal print renderer with exact easel aspect crop
    /// and optional darkroom fiber-paper border.
    func renderFinalPrint(
        source: UIImage,
        format: EaselFormat,
        config: MonochromeRenderConfig,
        longEdge: Int = 2400
    ) -> UIImage? {
        guard let device, let commandQueue, let srcTex = makeTexture(from: source) else {
            return nil
        }

        let ratio = format.ratio
        let outW = ratio >= 1.0 ? longEdge : Int((CGFloat(longEdge) * ratio).rounded())
        let outH = ratio >= 1.0 ? Int((CGFloat(longEdge) / ratio).rounded()) : longEdge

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

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = outTex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.035, 0.035, 0.043, 1.0)
        pass.colorAttachments[0].storeAction = .store

        if let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) {
            encodeDraw(
                encoder: enc,
                sourceTexture: srcTex,
                viewSize: CGSize(width: outW, height: outH),
                config: config
            )
            enc.endEncoding()
        }
        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

        let bytesPerRow = outW * 4
        var rawBytes = [UInt8](repeating: 0, count: bytesPerRow * outH)
        outTex.getBytes(&rawBytes, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, outW, outH), mipmapLevel: 0)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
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

    func saveToPhotoLibrary(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "PLATA.Photos", code: 1, userInfo: [NSLocalizedDescriptionKey: "请在系统设置中允许「PLATA」保存照片到相册。"])
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    private func applyMuseumPrintBorder(_ image: UIImage) -> UIImage {
        let pad = round(min(image.size.width, image.size.height) * 0.055)
        let canvasSize = CGSize(width: image.size.width + pad * 2, height: image.size.height + pad * 2)
        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        return renderer.image { ctx in
            UIColor(red: 0.95, green: 0.94, blue: 0.92, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))
            image.draw(in: CGRect(x: pad, y: pad, width: image.size.width, height: image.size.height))
            UIColor(white: 0.08, alpha: 0.85).setStroke()
            ctx.cgContext.setLineWidth(3.0)
            ctx.stroke(CGRect(x: pad, y: pad, width: image.size.width, height: image.size.height))
        }
    }

    private func normalizedCGImage(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return normalized.cgImage
    }
}

/// SwiftUI wrapper around MTKView for 60fps monochrome silver-halide preview.
struct MonochromeMetalView: UIViewRepresentable {
    var sourceImage: UIImage?
    var livePixelBuffer: CVPixelBuffer?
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
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.config = config
        if let pb = livePixelBuffer {
            context.coordinator.liveBuffer = pb
            context.coordinator.staticTexture = nil
        } else if let img = sourceImage, context.coordinator.lastImage !== img {
            context.coordinator.lastImage = img
            context.coordinator.liveBuffer = nil
            context.coordinator.staticTexture = MonochromeEngine.shared.makeTexture(from: img)
        }
        uiView.setNeedsDisplay()
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var config = MonochromeRenderConfig(params: FilmStock.builtInStocks[2].params, filter: .y2)
        var staticTexture: MTLTexture?
        weak var lastImage: UIImage?
        var liveBuffer: CVPixelBuffer?

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let pass = view.currentRenderPassDescriptor,
                  let queue = MonochromeEngine.shared.commandQueue,
                  let cmdBuf = queue.makeCommandBuffer() else { return }

            let activeTex: MTLTexture? = liveBuffer.flatMap { MonochromeEngine.shared.makeTexture(from: $0) } ?? staticTexture
            guard let tex = activeTex else { return }

            if let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) {
                MonochromeEngine.shared.encodeDraw(
                    encoder: enc,
                    sourceTexture: tex,
                    viewSize: view.drawableSize,
                    config: config
                )
                enc.endEncoding()
            }
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}

/// High-contrast sunlit urban architectural starter frame for Simulator & first-launch Darkroom.
enum PlataStarterPhoto {
    static func create(width: Int = 1200, height: Int = 900) -> UIImage {
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // Deep blue sky (so switching R25 red vs OFF shows dramatic tonal shift!)
            let skyColors = [
                UIColor(red: 0.14, green: 0.34, blue: 0.66, alpha: 1).cgColor,
                UIColor(red: 0.42, green: 0.64, blue: 0.88, alpha: 1).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: skyColors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size.height * 0.6), options: [])
            }

            // Warm sunlit stone facade on right
            UIColor(red: 0.86, green: 0.72, blue: 0.56, alpha: 1).setFill()
            cg.fill(CGRect(x: size.width * 0.56, y: size.height * 0.08, width: size.width * 0.44, height: size.height * 0.72))

            // Deep shadowed architectural monolith on left
            UIColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: size.width * 0.42, height: size.height * 0.85))

            // Diagonal sunlit street slash
            let street = UIBezierPath()
            street.move(to: CGPoint(x: size.width * 0.42, y: size.height * 0.55))
            street.addLine(to: CGPoint(x: size.width, y: size.height * 0.55))
            street.addLine(to: CGPoint(x: size.width, y: size.height))
            street.addLine(to: CGPoint(x: size.width * 0.62, y: size.height))
            street.close()
            UIColor(red: 0.78, green: 0.72, blue: 0.64, alpha: 1).setFill()
            street.fill()

            // Deep cast shadow across foreground street
            let shadow = UIBezierPath()
            shadow.move(to: CGPoint(x: 0, y: size.height * 0.55))
            shadow.addLine(to: CGPoint(x: size.width * 0.44, y: size.height * 0.55))
            shadow.addLine(to: CGPoint(x: size.width * 0.68, y: size.height))
            shadow.addLine(to: CGPoint(x: 0, y: size.height))
            shadow.close()
            UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1).setFill()
            shadow.fill()

            // Lone pedestrian silhouette standing in the shaft of light
            UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: size.width * 0.485, y: size.height * 0.42, width: 28, height: 28))
            cg.fill(CGRect(x: size.width * 0.482, y: size.height * 0.455, width: 34, height: 88))
        }
    }
}
