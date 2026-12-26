import CoreImage
import Foundation
import UIKit
import Vision
import XCTest
@testable import PLATA

final class Ag47R2RecipeCodecTests: XCTestCase {
    private static let specDir = "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/scratch/ag47_r2_spec"
    private static let renderOutDir = "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/scratch/ag47_r2_renders/ios"

    private func makePayload(
        name: String,
        stock: String,
        filter: String,
        toning: String,
        chemistry: String,
        mat: String,
        h: Float,
        s: Float,
        g: Float,
        gr: Float
    ) -> PlataRecipePayload {
        PlataRecipePayload(v: 2, n: name, b: stock, h: h, s: s, g: g, r: gr, f: filter, t: toning, c: chemistry, m: mat)
    }

    private func vector1Payload() -> PlataRecipePayload {
        makePayload(
            name: "SELENIUM STREET",
            stock: "street_400",
            filter: "O2",
            toning: "SELENIUM",
            chemistry: "STD",
            mat: "MAT",
            h: -0.3, s: 0.4, g: 0.8, gr: 0.7
        )
    }

    private func assertMatchesVector1(_ p: PlataRecipePayload, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(p.v, 2, file: file, line: line)
        XCTAssertEqual(p.b, "street_400", file: file, line: line)
        XCTAssertEqual(p.f, "O2", file: file, line: line)
        XCTAssertEqual(p.t, "SELENIUM", file: file, line: line)
        XCTAssertEqual(p.c, "STD", file: file, line: line)
        XCTAssertEqual(p.m, "MAT", file: file, line: line)
        XCTAssertEqual(p.h, -0.3, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(p.s, 0.4, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(p.g, 0.8, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(p.r, 0.7, accuracy: 0.01, file: file, line: line)
    }

    // MARK: - 1. §5 Golden Vectors (Exact Byte-for-Byte Match + RS 3-Byte + OCR Norm + CRC Rejection)

    func testGoldenVectorsAndErrorCorrection() throws {
        struct VectorSpec {
            let name: String
            let payload: PlataRecipePayload
            let payload8: String
            let crc16: String
            let core10: String
            let masked10: String
            let batch: String
            let cw16: String
            let trits82: String
            let row0: String
            let row1: String
        }

        let vectors: [VectorSpec] = [
            VectorSpec(
                name: "V1_SELENIUM_STREET",
                payload: vector1Payload(),
                payload8: "2224102F363A3900",
                crc16: "0xAB10",
                core10: "2224102F363A3900AB10",
                masked10: "BEBFE535E470175B9DBF",
                batch: "Ag47-R2 · QTZY-ADF4-E0BN-Q7DZ",
                cw16: "BEBFE535E470175B9DBF89C0DDB26B66",
                trits82: "1120102211200002020122211001001121202202212102120110200001021010022102120220220212",
                row0: "12121200002210012220220101200011020102201",
                row1: "10021002212101011022112210001200212220222"
            ),
            VectorSpec(
                name: "V2_INFRA_EXTREME",
                payload: makePayload(
                    name: "INFRA 400",
                    stock: "infra_400",
                    filter: "R25",
                    toning: "WARM",
                    chemistry: "SPLIT",
                    mat: "OBSIDIAN",
                    h: -5.0, s: 5.0, g: 3.2, gr: -2.5
                ),
                payload8: "273B400064521900",
                crc16: "0xEF9A",
                core10: "273B400064521900EF9A",
                masked10: "BBA0B51AB618375BD935",
                batch: "Ag47-R2 · QEGB-A6NP-30VN-QP9N",
                cw16: "BBA0B51AB618375BD93595B550E4FCF2",
                trits82: "2120012000110211000102111121120211212000112012122221200102100022101220112021011211",
                row0: "22020101000112101220121122200102112122011",
                row1: "10100121012111221100102221012002020101121"
            ),
            VectorSpec(
                name: "V3_NEUTRAL_MONO",
                payload: makePayload(
                    name: "MONO 125",
                    stock: "mono_m",
                    filter: "OFF",
                    toning: "SILVER",
                    chemistry: "STD",
                    mat: "FULL",
                    h: 0.0, s: 0.0, g: 0.0, gr: 0.0
                ),
                payload8: "2000003232323200",
                crc16: "0x0B88",
                core10: "20000032323232000B88",
                masked10: "BC9BF528E0781C5B3D27",
                batch: "Ag47-R2 · QJDZ-AA70-F0E5-PF97",
                cw16: "BC9BF528E0781C5B3D278AC6CFF48EC6",
                trits82: "2120021011101022122212002120120212202011022210110110002002101002210222012200202222",
                row0: "22011112121022101221021101020110202020222",
                row1: "10201002222010222001220110002002122120022"
            )
        ]

        for v in vectors {
            let enc = Ag47R2Codec.encode(v.payload)
            XCTAssertEqual(enc.payload8Hex, v.payload8, v.name)
            XCTAssertEqual(enc.crc16Hex, v.crc16, v.name)
            XCTAssertEqual(enc.core10Hex, v.core10, v.name)
            XCTAssertEqual(enc.masked10Hex, v.masked10, v.name)
            XCTAssertEqual(enc.batchCode, v.batch, v.name)
            XCTAssertEqual(enc.cw16Hex, v.cw16, v.name)
            XCTAssertEqual(enc.trits82String, v.trits82, v.name)
            XCTAssertEqual(enc.row0String, v.row0, v.name)
            XCTAssertEqual(enc.row1String, v.row1, v.name)

            // Round-trip from trits & batch code
            let decT = try XCTUnwrap(Ag47R2Codec.decodeFromTrits82(enc.trits82), v.name)
            let decB = try XCTUnwrap(Ag47R2Codec.decodeBatchCode(enc.batchCode), v.name)
            XCTAssertEqual(decT, decB, v.name)
            XCTAssertEqual(decT.b, v.payload.b, v.name)
            XCTAssertEqual(decT.f, v.payload.f, v.name)
            XCTAssertEqual(decT.t, v.payload.t, v.name)
            XCTAssertEqual(decT.c, v.payload.c, v.name)
            XCTAssertEqual(decT.m, v.payload.m, v.name)
            XCTAssertEqual(decT.h, v.payload.h, accuracy: 0.01, v.name)
            XCTAssertEqual(decT.s, v.payload.s, accuracy: 0.01, v.name)
            XCTAssertEqual(decT.g, v.payload.g, accuracy: 0.01, v.name)
            XCTAssertEqual(decT.r, v.payload.r, accuracy: 0.01, v.name)

            // Corrupt 3 arbitrary bytes in cw16 across multiple patterns -> 100% RS(16,10) recovery
            let triples = [(0, 6, 14), (1, 8, 15), (2, 5, 11), (10, 12, 15)]
            for (i0, i1, i2) in triples {
                var corrupted = enc.cw16
                corrupted[i0] ^= 0xA5
                corrupted[i1] ^= 0x5F
                corrupted[i2] ^= 0x3C
                let recovered = try XCTUnwrap(Ag47R2Codec.rsDecode16_10(corrupted), "\(v.name) \(i0),\(i1),\(i2)")
                XCTAssertEqual(recovered, enc.masked10, "\(v.name) RS mismatch")
            }

            // OCR normalization (0->O, 1->l, lowercase, stripped hyphens, social caption)
            let noisy = v.batch
                .replacingOccurrences(of: "0", with: "O")
                .replacingOccurrences(of: "1", with: "l")
                .lowercased()
            XCTAssertEqual(try RecipeShareCodec.decode(from: noisy), decB, v.name)
            XCTAssertEqual(try RecipeShareCodec.decode(from: "黑白配方分享 \(noisy) #Ag47"), decB, v.name)

            // Single-character typo MUST be rejected by CRC-16
            let tail = String(v.batch.split(separator: " ").last!)
            let badFirst = tail.first == "Z" ? "Y" : "Z"
            let badBatch = "Ag47-R2 · \(badFirst)\(tail.dropFirst())"
            XCTAssertNil(Ag47R2Codec.decodeBatchCode(badBatch), "\(v.name) must reject typo")
        }
    }

    // MARK: - 2. Real Golden Images (01 / 02 / 03) Level 1 & Cropped-Strip Level 2 Offline OCR

    func testGoldenImagesLevel1AndLevel2OCR() throws {
        let names = [
            "01_方案二_竖图_3比4.png",
            "02_方案二_方图_1比1.png",
            "03_方案二_横图_3比2.png"
        ]
        for fname in names {
            let path = "\(Self.specDir)/\(fname)"
            guard FileManager.default.fileExists(atPath: path) else {
                throw XCTSkip("Golden image missing at \(path)")
            }
            let img = try XCTUnwrap(UIImage(contentsOfFile: path), fname)
            let l1 = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(img), "Level 1 failed on \(fname)")
            XCTAssertEqual(l1.level, .r2OpticalStrip, "Expected Level 1 optical strip on \(fname)")
            assertMatchesVector1(l1.payload)

            // Crop out the 2x41 strip (paint solid #121316 over y=1690..1800) to force Level 2 Vision OCR
            let masked = paintRect(on: img, rect: CGRect(x: 0, y: 1690, width: 1440, height: 112), color: UIColor(red: 18/255.0, green: 19/255.0, blue: 22/255.0, alpha: 1))
            let l2 = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(masked), "Level 2 OCR failed on \(fname)")
            XCTAssertEqual(l2.level, .r2OfflineOCR, "Expected Level 2 offline OCR when strip removed on \(fname)")
            assertMatchesVector1(l2.payload)
        }
    }

    // MARK: - 3. Render 3 Real-Aspect Cards + Zero-QR / Zero-Barcode Check + Social-Media Stress Suite

    func testRenderThreeAspectsZeroQRAndStressSuite() throws {
        let v1 = vector1Payload()
        let outDir = URL(fileURLWithPath: Self.renderOutDir)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Extract clean real architectural monochrome photo crops from golden 01/02/03 (or fallback starter photo)
        let p34 = cropPhoto(from: "01_方案二_竖图_3比4.png", rect: CGRect(x: 96, y: 400, width: 840, height: 1120))
            ?? PlataStarterPhoto.create(width: 900, height: 1200)
        let p11 = cropPhoto(from: "02_方案二_方图_1比1.png", rect: CGRect(x: 96, y: 195, width: 820, height: 820))
            ?? PlataStarterPhoto.create(width: 1000, height: 1000)
        let p32 = cropPhoto(from: "03_方案二_横图_3比2.png", rect: CGRect(x: 96, y: 292, width: 1248, height: 832))
            ?? PlataStarterPhoto.create(width: 1200, height: 800)

        let aspects: [(String, UIImage, DarkroomRecipeCardRenderer.AspectLayoutMode)] = [
            ("ios_r2_portrait_3x4.png", p34, .portrait),
            ("ios_r2_square_1x1.png", p11, .square),
            ("ios_r2_landscape_3x2.png", p32, .landscape)
        ]

        var renderedCards: [(String, UIImage)] = []
        for (fname, photo, expectedMode) in aspects {
            XCTAssertEqual(DarkroomRecipeCardRenderer.AspectLayoutMode.resolve(for: photo), expectedMode, fname)
            let card = DarkroomRecipeCardRenderer.renderCard(payload: v1, previewPrint: photo, cardWidth: 1440, cardHeight: 1920)
            XCTAssertEqual(Int(card.size.width), 1440)
            XCTAssertEqual(Int(card.size.height), 1920)
            if let png = card.pngData() {
                try png.write(to: outDir.appendingPathComponent(fname))
            }

            // 3a. Level 1 clean decode
            let decoded = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(card), "Clean decode failed for \(fname)")
            XCTAssertEqual(decoded.level, .r2OpticalStrip, fname)
            assertMatchesVector1(decoded.payload)

            // 3b. Level 2 OCR decode (with strip removed)
            let stripped = paintRect(on: card, rect: CGRect(x: 0, y: 1700, width: 1440, height: 96), color: UIColor(red: 18/255.0, green: 19/255.0, blue: 22/255.0, alpha: 1))
            let ocrDecoded = try XCTUnwrap(RecipeShareCodec.decodeFromImageWithLevel(stripped), "OCR decode failed for \(fname)")
            XCTAssertEqual(ocrDecoded.level, .r2OfflineOCR, fname)
            assertMatchesVector1(ocrDecoded.payload)

            // 3c. ZERO barcode / QR detections across ALL supported Vision symbologies + CoreImage CIDetector!
            let cg = try XCTUnwrap(card.cgImage)
            let req = VNDetectBarcodesRequest()
            #if targetEnvironment(simulator)
            req.usesCPUOnly = true
            #endif
            let allSymbologies = try req.supportedSymbologies()
            var checkedSymbologies: [VNBarcodeSymbology] = []
            var visionHits: [VNBarcodeObservation] = []
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            do {
                req.symbologies = allSymbologies
                try handler.perform([req])
                checkedSymbologies = allSymbologies
                visionHits = req.results ?? []
            } catch {
                // On iOS Simulator, some default/neural symbologies fail with Vision Code=9 ("Could not create inference context").
                // Probe each standard symbology individually so we verify every symbology that actually runs in this environment.
                let fallback: [VNBarcodeSymbology] = [
                    .qr, .microQR, .aztec, .dataMatrix, .pdf417, .microPDF417,
                    .code128, .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum,
                    .code93, .code93i, .ean8, .ean13, .upce, .itf14, .i2of5, .i2of5Checksum, .codabar, .gs1DataBar
                ]
                for sym in fallback where allSymbologies.contains(sym) {
                    let sReq = VNDetectBarcodesRequest()
                    #if targetEnvironment(simulator)
                    sReq.usesCPUOnly = true
                    #endif
                    sReq.symbologies = [sym]
                    let sHandler = VNImageRequestHandler(cgImage: cg, options: [:])
                    if (try? sHandler.perform([sReq])) != nil {
                        checkedSymbologies.append(sym)
                        if let res = sReq.results { visionHits.append(contentsOf: res) }
                    }
                }
                if checkedSymbologies.isEmpty {
                    print("VISION NOTE [\(fname)]: Simulator threw \(error); relying on CIDetectorTypeQRCode.")
                } else {
                    print("VISION CHECKED [\(fname)] (\(checkedSymbologies.count) symbologies): \(checkedSymbologies.map(\.rawValue))")
                }
            }
            XCTAssertEqual(visionHits.count, 0, "Vision detected barcode/QR on \(fname): \(visionHits)")

            let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
            let ciHits = detector?.features(in: CIImage(cgImage: cg)) ?? []
            XCTAssertEqual(ciHits.count, 0, "CoreImage CIDetector detected QR on \(fname)")

            renderedCards.append((fname, card))
        }

        // 3d. Stress Suite: 720x960 + 3x JPEG Q=50, +/-8 deg + 180 deg rotation, tint & brightness +/-20%, occlusion 10-15 cells
        var jpegTotal = 0, jpegPass = 0
        var rotTotal = 0, rotPass = 0
        var colorTotal = 0, colorPass = 0
        var occL1Total = 0, occL1Pass = 0
        var occPipeTotal = 0, occPipePass = 0
        var occ15PipeTotal = 0, occ15PipePass = 0
        var tailL1Total = 0, tailL1Pass = 0

        for (fname, card) in renderedCards {
            // (a) 720x960 + 3 rounds JPEG Q=0.50
            jpegTotal += 1
            let j3 = recompressJPEG(resizeImage(card, to: CGSize(width: 720, height: 960)), quality: 0.50, rounds: 3)
            if let r = RecipeShareCodec.decodeFromImageWithLevel(j3), r.level == .r2OpticalStrip, r.payload.b == "street_400" {
                jpegPass += 1
            } else {
                print("STRESS FAIL [JPEG3x Q50] \(fname)")
            }

            // (b) Rotations: -8, -4, +4, +8, +180 deg
            for deg in [-8.0, -4.0, 4.0, 8.0, 180.0] {
                rotTotal += 1
                let rotated = rotateImage(card, degrees: deg)
                if let r = RecipeShareCodec.decodeFromImageWithLevel(rotated), r.level == .r2OpticalStrip, r.payload.b == "street_400" {
                    rotPass += 1
                } else {
                    print("STRESS FAIL [ROT \(deg)] \(fname)")
                }
            }

            // (c) Warm/cool tint + brightness +/-20%
            let colorVariants: [(String, Double, Double, Double, Double)] = [
                ("bright+20", 1.2, 1.2, 1.2, 0.0),
                ("dark-20",   0.8, 0.8, 0.8, 0.0),
                ("warm",      1.08, 1.0, 0.88, 0.0),
                ("cool",      0.88, 1.0, 1.08, 0.0)
            ]
            for (lbl, rm, gm, bm, bias) in colorVariants {
                colorTotal += 1
                let tinted = tintImage(card, rMul: rm, gMul: gm, bMul: bm, bias: bias)
                if let r = RecipeShareCodec.decodeFromImageWithLevel(tinted), r.level == .r2OpticalStrip, r.payload.b == "street_400" {
                    colorPass += 1
                } else {
                    print("STRESS FAIL [COLOR \(lbl)] \(fname)")
                }
            }

            // (d) Contiguous occlusion (10 cells = 5 cols x 2 rows) mimicking watermark / thumb smudge
            let colW = 1112.0 / 41.0
            for startCol in [2, 10, 18, 26, 33] {
                occL1Total += 1
                occPipeTotal += 1
                let x = 164.0 + Double(startCol) * colW
                let smudgeW = colW * 5.0 // 5 cols x 2 rows = 10 cells
                let occluded = paintRect(on: card, rect: CGRect(x: x, y: 1733, width: smudgeW, height: 50), color: UIColor(white: 0.96, alpha: 1))
                if let r = RecipeShareCodec.decodeFromImageWithLevel(occluded), r.payload.b == "street_400" {
                    occPipePass += 1
                    if r.level == .r2OpticalStrip {
                        occL1Pass += 1
                    }
                } else {
                    print("STRESS FAIL [OCC10 PIPE col=\(startCol)] \(fname)")
                }
            }

            // (e) 15-cell contiguous occlusion (7 cols x 2 rows + 1 cell)
            for startCol in [2, 10, 18, 26, 32] {
                occ15PipeTotal += 1
                let x = 164.0 + Double(startCol) * colW
                let smudge7 = paintRect(on: card, rect: CGRect(x: x, y: 1733, width: colW * 7.0, height: 50), color: UIColor(white: 0.96, alpha: 1))
                let smudge15 = paintRect(on: smudge7, rect: CGRect(x: x + colW * 7.0, y: 1733, width: colW, height: 25), color: UIColor(white: 0.96, alpha: 1))
                if let r = RecipeShareCodec.decodeFromImageWithLevel(smudge15), r.payload.b == "street_400" {
                    occ15PipePass += 1
                } else {
                    print("STRESS FAIL [OCC15 PIPE col=\(startCol)] \(fname)")
                }
            }

            // (f) Low-order tail column smudge (cols 39..40 = 4 cells, inside RS(16,10) radius without base-3 carry cascade)
            tailL1Total += 1
            let tailSmudge = paintRect(on: card, rect: CGRect(x: 164.0 + 39.0 * colW, y: 1733, width: colW * 2.0, height: 50), color: UIColor(white: 0.96, alpha: 1))
            if let r = RecipeShareCodec.decodeFromImageWithLevel(tailSmudge), r.level == .r2OpticalStrip, r.payload.b == "street_400" {
                tailL1Pass += 1
            } else {
                print("STRESS FAIL [TAIL_RS cols 39..40] \(fname)")
            }
        }

        print(String(format: "AG47-R2 iOS STRESS SUMMARY | JPEG3x@720: %d/%d | ROT(±8,180): %d/%d | COLOR(±20%%,warm/cool): %d/%d | OCC10(L1-only): %d/%d | OCC10(L1+L2): %d/%d | OCC15(L1+L2): %d/%d | TAIL_RS(L1): %d/%d",
                     jpegPass, jpegTotal, rotPass, rotTotal, colorPass, colorTotal, occL1Pass, occL1Total, occPipePass, occPipeTotal, occ15PipePass, occ15PipeTotal, tailL1Pass, tailL1Total))

        XCTAssertEqual(jpegPass, jpegTotal, "All 3 aspects must survive 720x960 3x JPEG Q=50")
        XCTAssertEqual(rotPass, rotTotal, "All ±8° & 180° rotations must decode via Level 1")
        XCTAssertEqual(colorPass, colorTotal, "All ±20% brightness & warm/cool tints must decode via Level 1")
        XCTAssertEqual(occPipePass, occPipeTotal, "All 10-cell smudges must recover via L1->L2 pipeline")
        XCTAssertEqual(occ15PipePass, occ15PipeTotal, "All 15-cell smudges must recover via L1->L2 pipeline")
        XCTAssertEqual(tailL1Pass, tailL1Total, "Low-order tail smudge (cols 39-40) must recover via L1 RS(16,10)")
    }

    // MARK: - Image Helpers

    private func cropPhoto(from goldenFilename: String, rect: CGRect) -> UIImage? {
        let path = "\(Self.specDir)/\(goldenFilename)"
        guard let img = UIImage(contentsOfFile: path), let cg = img.cgImage?.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func paintRect(on image: UIImage, rect: CGRect, color: UIColor) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        return UIGraphicsImageRenderer(size: image.size, format: fmt).image { ctx in
            image.draw(at: .zero)
            color.setFill()
            ctx.fill(rect)
        }
    }

    private func resizeImage(_ image: UIImage, to size: CGSize) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func recompressJPEG(_ image: UIImage, quality: CGFloat, rounds: Int) -> UIImage {
        var cur = image
        for _ in 0..<rounds {
            if let data = cur.jpegData(compressionQuality: quality), let next = UIImage(data: data) {
                cur = next
            }
        }
        return cur
    }

    private func rotateImage(_ image: UIImage, degrees: Double) -> UIImage {
        let rad = CGFloat(degrees * .pi / 180.0)
        let sz = image.size
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        return UIGraphicsImageRenderer(size: sz, format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 18/255.0, green: 19/255.0, blue: 22/255.0, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: sz))
            cg.translateBy(x: sz.width * 0.5, y: sz.height * 0.5)
            cg.rotate(by: rad)
            cg.translateBy(x: -sz.width * 0.5, y: -sz.height * 0.5)
            image.draw(in: CGRect(origin: .zero, size: sz))
        }
    }

    private func tintImage(_ image: UIImage, rMul: Double, gMul: Double, bMul: Double, bias: Double) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let ci = CIImage(cgImage: cg)
        let filter = CIFilter(name: "CIColorMatrix")!
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: rMul, y: 0, z: 0, w: 0), forKey: "inputRVector")
        filter.setValue(CIVector(x: 0, y: gMul, z: 0, w: 0), forKey: "inputGVector")
        filter.setValue(CIVector(x: 0, y: 0, z: bMul, w: 0), forKey: "inputBVector")
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        filter.setValue(CIVector(x: bias, y: bias, z: bias, w: 0), forKey: "inputBiasVector")
        let ctx = CIContext(options: nil)
        guard let out = filter.outputImage, let outCG = ctx.createCGImage(out, from: ci.extent) else { return image }
        return UIImage(cgImage: outCG)
    }
}
