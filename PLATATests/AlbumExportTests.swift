import XCTest
import UIKit
@testable import PLATA

final class AlbumExportTests: XCTestCase {
    func testDraftKeepsCoverAndOrderIndependentOfVault() {
        let urls = ["a", "b", "c"].map { URL(fileURLWithPath: $0) }
        var draft = AlbumDraft(files: urls, preferredCover: urls[0])
        draft.move(urls[0], by: 1)
        XCTAssertEqual(draft.cover, urls[0])
        draft.excluded.insert(urls[0])
        XCTAssertEqual(draft.selection, [urls[1], urls[2]])
        XCTAssertEqual(draft.cover, urls[1])
        draft.excluded = Set(urls)
        XCTAssertNil(draft.cover)
        XCTAssertEqual(AlbumDraft.columns(60), 6)
    }
}

extension AlbumExportTests {
    @MainActor
    func testRenderKeepsSourceRatioContrastAndVault() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = NegativeVault(vaultDirectory: root)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        for size in [CGSize(width: 230, height: 137), CGSize(width: 117, height: 211)] {
            let src = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.black.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                UIColor.white.setFill()
                context.fill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
            }
            let saved = try XCTUnwrap(vault.saveNegative(image: src, stockId: "street_400", filter: .off, format: .square))
            XCTAssertEqual(vault.toggleStar(id: saved.id), true)
        }
        let files = vault.negatives.filter(\.isStarred).map { vault.imageFileURL(for: $0) }
        let index = root.appendingPathComponent("index.json")
        let originals = try (files + [index]).map { try Data(contentsOf: $0) }
        var params = DarkroomRecipeParams()
        params.addDarkroomBorder = true
        let exporter = AlbumExporter(config: .init(params: params, filter: .off, zoom: 3, pan: .init(0.3, 0.4)))
        for file in files {
            let source = try XCTUnwrap(UIImage(contentsOfFile: file.path))
            let proof = try await exporter.thumbnail(file)
            XCTAssertEqual(proof.size.width / proof.size.height, source.size.width / source.size.height, accuracy: 0.015)
            let image = try XCTUnwrap(proof.cgImage)
            var gray = [UInt8](repeating: 0, count: 100)
            let context = try XCTUnwrap(CGContext(data: &gray, width: 10, height: 10, bitsPerComponent: 8,
                                                   bytesPerRow: 10, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 10, height: 10))
            XCTAssertLessThan(gray[52], 60)
            XCTAssertGreaterThan(gray[57], 185)
        }
        params.chemistryMode = .splitGrade
        let split = AlbumExporter(config: .init(params: params, filter: .off))
        let standardProof = try await exporter.thumbnail(files[0])
        let splitProof = try await split.thumbnail(files[0])
        XCTAssertNotEqual(standardProof.pngData(), splitProof.pngData())
        let draft = AlbumDraft(files: files, title: "影集")
        let url = try await exporter.export(draft)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let pdf = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertEqual(pdf.numberOfPages, 4)
        XCTAssertEqual(pdf.page(at: 1)?.getBoxRect(.mediaBox).size, CGSize(width: 595, height: 842))
        var poster = draft
        poster.style = .darkGrid
        let jpeg = try await exporter.export(poster)
        defer { try? FileManager.default.removeItem(at: jpeg.deletingLastPathComponent()) }
        XCTAssertEqual(UIImage(contentsOfFile: jpeg.path)?.size.height, 4096)
        XCTAssertEqual(try (files + [index]).map { try Data(contentsOf: $0) }, originals)
    }

    func testStylesAndNames() {
        let urls = (0..<5).map { URL(fileURLWithPath: "/image-\($0)") }
        var draft = AlbumDraft(files: urls, title: "  街/巷:夜  ", style: .diptych)
        XCTAssertEqual(draft.pages, [.cover, .print(urls[0]), .print(urls[2]), .print(urls[4]), .index])
        draft.excluded.insert(urls[1])
        XCTAssertEqual(draft.pages, [.cover, .print(urls[0]), .print(urls[3]), .index])
        let day = Date()
        XCTAssertEqual(AlbumNaming.styled.filename(draft, styleName: "双联画册", date: day), "街-巷-夜_双联画册.pdf")
        XCTAssertEqual(AlbumNaming.dated.filename(draft, styleName: "双联画册", date: day), AlbumNaming.day(day) + "_街-巷-夜_双联画册.pdf")
        draft.style = .hero
        XCTAssertEqual(AlbumNaming.titleOnly.filename(draft, styleName: "主图海报", date: day), "街-巷-夜.jpg")
        draft.title = "../"
        XCTAssertEqual(AlbumNaming.titleOnly.filename(draft, styleName: "", date: day), "Ag47.jpg")
        draft.title = String(repeating: "雨", count: 200)
        XCTAssertLessThan(AlbumNaming.dated.filename(draft, styleName: "主图海报", date: day).utf8.count, 255)
    }

    func testMissingNegativeCannotPublishPartialAlbum() async {
        let exporter = AlbumExporter(config: .init(params: DarkroomRecipeParams(), filter: .off))
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            _ = try await exporter.export(AlbumDraft(files: [missing]))
            XCTFail("Unexpected PDF")
        } catch {
            XCTAssertEqual((error as NSError).code, CocoaError.fileReadCorruptFile.rawValue)
        }
    }
}
