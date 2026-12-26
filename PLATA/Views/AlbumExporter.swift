import UIKit
import ImageIO

enum AlbumStyle: String, CaseIterable, Sendable {
    case warm = "暖纸画册", black = "黑纸画册", diptych = "双联画册"
    case darkGrid = "黑底印样", lightGrid = "白底印样", hero = "主图海报"

    var poster: Bool { self == .darkGrid || self == .lightGrid || self == .hero }
    var dark: Bool { self == .black || self == .darkGrid }
    var perPage: Int { self == .diptych ? 2 : 1 }
}

enum AlbumNaming: String, CaseIterable, Sendable {
    case styled = "标题和款式", dated = "日期、标题和款式", titleOnly = "仅标题"

    static func day(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func component(_ text: String, limit: Int) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>|\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}")
            .union(.controlCharacters).union(.newlines)
        var result = ""
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            let part = unsafe.contains(scalar) ? "-" : String(scalar)
            if result.utf8.count + part.utf8.count > limit { break }
            result += part
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".-")))
        return result.isEmpty ? "Ag47" : result
    }

    func filename(_ draft: AlbumDraft, styleName: String, date: Date) -> String {
        var parts = [component(draft.title, limit: 144)]
        if self == .dated { parts.insert(Self.day(date), at: 0) }
        if self != .titleOnly { parts.append(component(styleName, limit: 72)) }
        return parts.joined(separator: "_") + (draft.style.poster ? ".jpg" : ".pdf")
    }
}

/// Only file references and selection state live in the editor. The vault remains read-only.
struct AlbumDraft: Equatable, Sendable {
    var files: [URL]
    var excluded = Set<URL>()
    var preferredCover: URL?
    var title = ""
    var style: AlbumStyle = .warm
    var pages: [AlbumPage] {
        let photos = selection
        return [.cover] + stride(from: 0, to: photos.count, by: style.perPage).map { .print(photos[$0]) } + [.index]
    }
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
        let dark = draft.style.dark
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
            if draft.style == .black {
                try photo(cover, in: CGRect(x: 26, y: 48, width: 543, height: 590), edge: preview ? 900 : 2160)
                rule(676)
                label(draft.title, 48, 706, 32, width: 420, mono: false)
                label(count, 547, 720, 12, right: true)
                return
            }
            if draft.style == .diptych {
                label(draft.title, 48, 56, 32, width: 418, mono: false)
                label(count, 547, 68, 12, right: true)
                rule(114)
                let pair = [cover] + files.filter { $0 != cover }.prefix(1)
                for (index, url) in pair.enumerated() {
                    let box = CGRect(x: 48, y: 148 + index * 314, width: 499, height: pair.count == 1 ? 603 : 290)
                    try photo(url, in: box, edge: preview ? 850 : 1900)
                }
                rule(780)
                return
            }
            label("01 — " + count, 48, 50, 11)
            rule(77)
            label(draft.title, 48, 98, 38, mono: false)
            try photo(cover, in: CGRect(x: 48, y: 202, width: 499, height: 536), edge: preview ? 900 : 2160)
            rule(780)
        case .print(let file):
            guard let position = files.firstIndex(of: file) else { throw CocoaError(.fileReadNoSuchFile) }
            let first = position - position % draft.style.perPage
            let paired = draft.style == .diptych && first + 1 < files.count
            let range = String(format: "%02d", first + 1) + (paired ? String(format: "–%02d", first + 2) : "")
            label(draft.title, 48, 46, 13, width: 400, mono: false)
            label(range + " / " + count, 547, 48, 10, right: true)
            rule(73)
            if paired {
                for i in 0...1 {
                    let box = CGRect(x: 48, y: 98 + i * 337, width: 499, height: 309)
                    try photo(files[first + i], in: box, edge: preview ? 850 : 1900)
                }
            } else {
                let inset: CGFloat = dark ? 26 : 48
                try photo(file, in: CGRect(x: inset, y: 102, width: 595 - inset * 2, height: 638), edge: preview ? 900 : 2400)
            }
            rule(770)
            let p = config.params
            label(String(format: "H %+.1f    S %+.1f    G %+.1f    GR %+.1f", p.highlights, p.shadows, p.grade, p.grain), 48, 786, 10)
            label(config.filter.rawValue, 547, 786, 10, right: true)
        case .index, .poster:
            label(draft.title, 48, 47, 23, width: 420, mono: false)
            label(count, 547, 57, 12, right: true)
            rule(91)
            let hero = draft.style == .hero
            let entries = files.enumerated().filter { !hero || $0.element != cover }
            let available: CGFloat = hero ? (entries.count > 16 ? 370 : 228) : 680
            if hero {
                let height = entries.isEmpty ? 640 : 632 - available
                let bounds = try photo(cover, in: CGRect(x: 48, y: 114, width: 499, height: height), edge: preview ? 900 : 2400)
                label(String(format: "%02d", (files.firstIndex(of: cover) ?? 0) + 1), bounds.minX, bounds.maxY + 5, 9)
            }
            if !entries.isEmpty {
                let columns = hero ? min(entries.count, max(3, Int(ceil(sqrt(CGFloat(entries.count) * 1.4))))) : AlbumDraft.columns(entries.count)
                let rows = (entries.count + columns - 1) / columns
                let w = 511 / CGFloat(columns), h = min(available / CGFloat(rows), w * 1.08 + 24)
                let top = 794 - (available + h * CGFloat(rows)) / 2
                for (i, entry) in entries.enumerated() {
                    let x = 48 + CGFloat(i % columns) * w, y = top + CGFloat(i / columns) * h
                    let box = CGRect(x: x, y: y, width: w - 12, height: h - 24)
                    let edge = Int(max(box.width, box.height) * (preview ? 1.5 : type == .poster ? 4.87 : 3.5))
                    let bounds = try photo(entry.element, in: box, edge: min(2400, edge))
                    label(String(format: "%02d", entry.offset + 1), bounds.minX, bounds.maxY + 5, 9)
                }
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

    func export(_ draft: AlbumDraft, naming: AlbumNaming = .styled, styleName: String? = nil, date: Date = Date()) throws -> URL {
        guard !draft.selection.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }
        let name = naming.filename(draft, styleName: styleName ?? draft.style.rawValue, date: date)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Ag47-Albums").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        do {
            try Task.checkCancellation()
            if draft.style.poster {
                try autoreleasepool {
                    let image = try raster(draft, .poster, height: 4096)
                    guard let data = image.jpegData(compressionQuality: 0.95) else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: url, options: .atomic)
                }
            } else {
                var failure: Error?
                try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { renderer in
                    for type in draft.pages {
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
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
