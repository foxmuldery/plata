import UIKit
import ImageIO

/// Only file references and selection state live in the editor. The vault remains read-only.
struct AlbumDraft: Equatable, Sendable {
    var files: [URL]
    var excluded = Set<URL>()
    var preferredCover: URL?
    var title = ""
    var selection: [URL] { files.filter { !excluded.contains($0) } }
    var cover: URL? {
        if let preferredCover, selection.contains(preferredCover) { return preferredCover }
        return selection.first
    }

    mutating func move(_ file: URL, by delta: Int) {
        guard let i = files.firstIndex(of: file), files.indices.contains(i + delta) else { return }
        files.swapAt(i, i + delta)
    }

    static func columns(_ count: Int) -> Int {
        count <= 2 ? 1 : max(2, Int(ceil(sqrt(Double(count) * 0.55))))
    }
}

enum AlbumPage: Equatable, Sendable {
    case cover, print(URL), index, poster
}

/// Serializes thumbnail, proof and print jobs so fast scrolling cannot queue simultaneous Metal uploads.
actor AlbumExporter {
    private let config: MonochromeRenderConfig
    private let thumbnails = NSCache<NSURL, UIImage>()
    private let paper = UIColor(red: 0.969, green: 0.957, blue: 0.925, alpha: 1)
    private let ink = UIColor(white: 0.075, alpha: 1)
    private let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    init(config: MonochromeRenderConfig) {
        var params = config.params
        params.matStyle = .fullBleed
        params.addDarkroomBorder = false
        self.config = MonochromeRenderConfig(params: params, filter: config.filter, grainSeed: config.grainSeed,
                                             maxAutoGain: config.maxAutoGain, useSpectralLUT: config.useSpectralLUT)
        thumbnails.totalCostLimit = 10 * 1024 * 1024
    }

    private func frame(_ file: URL, edge: Int) throws -> UIImage {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: edge
              ] as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let raster = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw CocoaError(.fileReadCorruptFile) }
        // ImageIO thumbnails can carry a different pixel format and transfer function from a full JPEG.
        // Normalize before uploading to Metal, which expects encoded sRGB.
        raster.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let input = raster.makeImage(),
              let result = MonochromeEngine.shared.developAlbumFrame(UIImage(cgImage: input), config: config)
        else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    func thumbnail(_ file: URL) throws -> UIImage {
        if let hit = thumbnails.object(forKey: file as NSURL) { return hit }
        let result = try autoreleasepool { try frame(file, edge: 240) }
        thumbnails.setObject(result, forKey: file as NSURL, cost: Int(result.size.width * result.size.height) * 4)
        return result
    }

    private func draw(_ draft: AlbumDraft, _ type: AlbumPage, preview: Bool) throws {
        let files = draft.selection
        guard let cover = draft.cover else { throw CocoaError(.fileReadNoSuchFile) }
        let dark = type == .poster
        let foreground = dark ? paper : ink
        (dark ? ink : paper).setFill()
        UIRectFill(page)
        let count = String(format: "%02d", files.count)
        func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                   width: CGFloat = 499, mono: Bool = true, right: Bool = false) {
            let font = mono ? UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
                            : UIFont.systemFont(ofSize: size, weight: .medium)
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: foreground]
            let measured = (text as NSString).size(withAttributes: attributes).width
            if measured > width { attributes[.font] = font.withSize(size * width / measured) }
            let actual = (text as NSString).size(withAttributes: attributes).width
            (text as NSString).draw(at: CGPoint(x: right ? x - actual : x, y: y), withAttributes: attributes)
        }
        func rule(_ y: CGFloat) {
            foreground.withAlphaComponent(0.55).setFill()
            UIRectFill(CGRect(x: 48, y: y, width: 499, height: 0.6))
        }
        @discardableResult func photo(_ file: URL, in rect: CGRect, edge: Int) throws -> CGRect {
            try autoreleasepool {
                let image = try preview && edge <= 240 ? thumbnail(file) : frame(file, edge: edge)
                let scale = min(rect.width / image.size.width, rect.height / image.size.height)
                let w = scale * image.size.width, h = scale * image.size.height
                let bounds = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
                image.draw(in: bounds)
                return bounds
            }
        }
        switch type {
        case .cover:
            label("01 — " + count, 48, 50, 11)
            rule(77)
            label(draft.title, 48, 98, 38, mono: false)
            try photo(cover, in: CGRect(x: 48, y: 202, width: 499, height: 536), edge: preview ? 900 : 2160)
            rule(780)
        case .print(let file):
            let number = (files.firstIndex(of: file) ?? 0) + 1
            label(draft.title, 48, 46, 13, width: 400, mono: false)
            label(String(format: "%02d / %@", number, count), 547, 48, 10, right: true)
            rule(73)
            try photo(file, in: CGRect(x: 48, y: 102, width: 499, height: 638), edge: preview ? 900 : 2400)
            rule(770)
            let p = config.params
            label(String(format: "H %+.1f    S %+.1f    G %+.1f    GR %+.1f", p.highlights, p.shadows, p.grade, p.grain), 48, 786, 10)
            label(config.filter.rawValue, 547, 786, 10, right: true)
        case .index, .poster:
            label(draft.title, 48, 47, 23, width: 420, mono: false)
            label(count, 547, 57, 12, right: true)
            rule(91)
            let columns = AlbumDraft.columns(files.count)
            let rows = (files.count + columns - 1) / columns
            let w = 511 / CGFloat(columns), h = min(680 / CGFloat(rows), w * 1.08 + 24)
            let top = 114 + (680 - h * CGFloat(rows)) / 2
            for (i, url) in files.enumerated() {
                let x = 48 + CGFloat(i % columns) * w, y = top + CGFloat(i / columns) * h
                let box = CGRect(x: x, y: y, width: w - 12, height: h - 24)
                let edge = Int(max(box.width, box.height) * (preview ? 1.5 : dark ? 4.87 : 3.5))
                let bounds = try photo(url, in: box, edge: min(2400, edge))
                label(String(format: "%02d", i + 1), bounds.minX, bounds.maxY + 5, 9)
            }
            rule(790)
        }
    }

    private func raster(_ draft: AlbumDraft, _ type: AlbumPage, height: Int) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let scale = CGFloat(height) / page.height
        let size = CGSize(width: (page.width * scale).rounded(), height: CGFloat(height))
        var failure: Error?
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.scaleBy(x: scale, y: scale)
            do { try draw(draft, type, preview: height < 4096) } catch { failure = error }
        }
        if let failure { throw failure }
        return image
    }

    func proof(_ draft: AlbumDraft, page: AlbumPage) throws -> UIImage {
        try autoreleasepool { try raster(draft, page, height: 1100) }
    }

    func export(_ draft: AlbumDraft, poster: Bool) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Ag47-Albums")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(poster ? "jpg" : "pdf")
        do {
            try Task.checkCancellation()
            if poster {
                try autoreleasepool {
                    let image = try raster(draft, .poster, height: 4096)
                    guard let data = image.jpegData(compressionQuality: 0.95) else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: url, options: .atomic)
                }
            } else {
                var failure: Error?
                try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { renderer in
                    for type in [.cover] + draft.selection.map(AlbumPage.print) + [.index] {
                        do {
                            try Task.checkCancellation()
                            renderer.beginPage()
                            try autoreleasepool { try draw(draft, type, preview: false) }
                        } catch { failure = error; break }
                    }
                }
                if let failure { throw failure }
            }
            try Task.checkCancellation()
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
