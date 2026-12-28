import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import SwiftUI
import UIKit
import Vision

/// Compact cross-platform film recipe payload shared identically between Ag47 iOS and Ag47 Android:
/// - Ag47-R2 (default): 8-byte binary + CRC-16 + XOR + RS(16,10) 2×41 optical tritone strip & `Ag47-R2 · XXXX-XXXX-XXXX-XXXX` batch code
/// - Ag47-R1 / PLATA-R1 / PLATA1 (legacy decode): QR PNG, `Ag47-R1:...` short codes, and `plata://recipe?d=...` / `ag47://recipe?d=...`.
struct PlataRecipePayload: Codable, Equatable, Sendable, Identifiable {
    var id: String { "\(v)_\(b)_\(n)_\(h)_\(s)_\(g)_\(r)_\(f)_\(t)_\(c)_\(m)" }
    var v: Int = 1
    var n: String          // Recipe display name (up to 18 chars)
    var b: String          // Base built-in stock ID (e.g. "street_400")
    var h: Float           // Highlights (-5.0..+5.0)
    var s: Float           // Shadows (-5.0..+5.0)
    var g: Float           // Grade (-5.0..+5.0)
    var r: Float           // Grain (-5.0..+5.0)
    var f: String          // OpticalColorFilter rawValue ("OFF"/"Y2"/"O2"/"R25"/"G11"/"BM"/"ST")
    var t: String          // PaperToning rawValue ("SILVER"/"SELENIUM"/"WARM")
    var c: String          // DarkroomChemistryMode rawValue ("STD"/"2-BATH"/"2-TRAY"/"SPLIT")
    var m: String          // PrintMatStyle short code ("FULL"/"MAT"/"CARRIER"/"FILMSTRIP"/"OBSIDIAN"/"DOUBLERULE"/"INSTANT")

    static let codePrefix = "Ag47-R1:"
    static let urlPrefix = "plata://recipe?d="

    init(
        name: String,
        baseStockId: String,
        filter: OpticalColorFilter,
        params: DarkroomRecipeParams,
        version: Int = 1
    ) {
        let validBase = FilmStock.builtInStocks.contains(where: { $0.id == baseStockId })
            ? baseStockId
            : Self.inferBaseStockId(from: params)
        self.v = version
        self.n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(18))
        self.b = validBase
        self.h = (min(max(params.highlights, -5.0), 5.0) * 10).rounded() / 10
        self.s = (min(max(params.shadows, -5.0), 5.0) * 10).rounded() / 10
        self.g = (min(max(params.grade, -5.0), 5.0) * 10).rounded() / 10
        self.r = (min(max(params.grain, -5.0), 5.0) * 10).rounded() / 10
        self.f = filter.rawValue
        self.t = params.toning.rawValue
        self.c = params.chemistryMode.rawValue
        switch params.effectiveMatStyle {
        case .fullBleed:    self.m = "FULL"
        case .museumMat:    self.m = "MAT"
        case .filedCarrier: self.m = "CARRIER"
        case .filmStrip:    self.m = "FILMSTRIP"
        case .obsidianMat:  self.m = "OBSIDIAN"
        case .doubleRule:   self.m = "DOUBLERULE"
        case .instantPlate: self.m = "INSTANT"
        }
    }

    init(
        v: Int,
        n: String,
        b: String,
        h: Float,
        s: Float,
        g: Float,
        r: Float,
        f: String,
        t: String,
        c: String,
        m: String
    ) {
        self.v = v
        self.n = String(n.trimmingCharacters(in: .whitespacesAndNewlines).prefix(18))
        self.b = b
        self.h = (min(max(h, -5.0), 5.0) * 10).rounded() / 10
        self.s = (min(max(s, -5.0), 5.0) * 10).rounded() / 10
        self.g = (min(max(g, -5.0), 5.0) * 10).rounded() / 10
        self.r = (min(max(r, -5.0), 5.0) * 10).rounded() / 10
        self.f = f
        self.t = t
        self.c = c
        self.m = m
    }

    static func inferBaseStockId(from params: DarkroomRecipeParams) -> String {
        if params.spectralProfileIndex == -2 {
            return "infra_400"
        }
        var bestId = "street_400"
        var bestScore: Float = .greatestFiniteMagnitude
        for stock in FilmStock.builtInStocks {
            let p = stock.params
            let score = abs(p.filmWeightR - params.filmWeightR) * 2.0
                + abs(p.filmWeightG - params.filmWeightG) * 2.0
                + abs(p.filmWeightB - params.filmWeightB) * 2.0
                + abs(p.grainStrength - params.grainStrength) * 8.0
                + abs(p.grainMorphology - params.grainMorphology)
                + abs(p.baseContrast - params.baseContrast) * 0.6
                + abs(p.halationGlow - params.halationGlow) * 1.2
            if score < bestScore {
                bestScore = score
                bestId = stock.id
            }
        }
        if bestScore < 0.35 {
            return bestId
        }
        let idx = params.spectralProfileIndex
        if idx >= 0, idx < SpectralAtlasLookup.stockIds.count {
            return SpectralAtlasLookup.stockIds[idx]
        }
        return bestId
    }

    var resolvedBaseStock: FilmStock {
        FilmStock.findByIdIncludingLegacy(b) ?? FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
    }

    var resolvedFilter: OpticalColorFilter {
        OpticalColorFilter(rawValue: f.uppercased()) ?? .off
    }

    var resolvedToning: PaperToning {
        PaperToning(rawValue: t.uppercased()) ?? .silver
    }

    var resolvedChemistry: DarkroomChemistryMode {
        DarkroomChemistryMode(rawValue: c.uppercased()) ?? .standard
    }

    var resolvedMatStyle: PrintMatStyle {
        switch m.uppercased() {
        case "MAT", "卡纸", "画廊白卡": return .museumMat
        case "CARRIER", "黑框", "手工锉边": return .filedCarrier
        case "FILMSTRIP", "135 齿孔": return .filmStrip
        case "OBSIDIAN", "暗房黑卡": return .obsidianMat
        case "DOUBLERULE", "典藏双线": return .doubleRule
        case "INSTANT", "拍立得": return .instantPlate
        default: return .fullBleed
        }
    }

    var displayTitle: String {
        n.isEmpty ? "\(resolvedBaseStock.code) LAB" : n
    }

    /// Reconstructs full photochemical DarkroomRecipeParams from the compact wire payload.
    func toDarkroomParams() -> DarkroomRecipeParams {
        var p = resolvedBaseStock.params
        p.highlights = min(max(h, -5.0), 5.0)
        p.shadows = min(max(s, -5.0), 5.0)
        p.grade = min(max(g, -5.0), 5.0)
        p.grain = min(max(r, -5.0), 5.0)
        p.defaultFilter = resolvedFilter
        p.toning = resolvedToning
        p.chemistryMode = resolvedChemistry
        p.matStyle = resolvedMatStyle
        p.addDarkroomBorder = (resolvedMatStyle != .fullBleed)
        return p
    }
}

// MARK: - Ag47-R2 Non-QR Optical Strip & Batch Cipher Protocol (v1.1)

enum Ag47R2Codec {
    static let stocks: [String] = [
        "mono_m",      // 0
        "street_hc",   // 1
        "street_400",  // 2
        "instant_600", // 3
        "frost_100",   // 4
        "cine_250",    // 5
        "grit_3200",   // 6
        "infra_400"    // 7
    ]
    static let filters: [String] = ["OFF", "Y2", "O2", "R25", "G11", "BM", "ST"]
    static let tonings: [String] = ["SILVER", "SELENIUM", "WARM"]
    static let chemistries: [String] = ["STD", "2-BATH", "2-TRAY", "SPLIT"]
    static let mats: [String] = ["FULL", "MAT", "CARRIER", "FILMSTRIP", "OBSIDIAN", "DOUBLERULE", "INSTANT"]

    /// First 10 bytes of SHA256("Ag47-R2-CIPHER-KEY-V1")
    static let keyMask: [UInt8] = [0x9C, 0x9B, 0xF5, 0x1A, 0xD2, 0x4A, 0x2E, 0x5B, 0x36, 0xAF]

    private static let crockfordChars: [Character] = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let crockfordMap: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (idx, ch) in crockfordChars.enumerated() {
            map[ch] = UInt8(idx)
        }
        map["O"] = 0
        map["I"] = 1
        map["L"] = 1
        return map
    }()

    // GF(256) with primitive polynomial 0x11D, fcr=0, prim=1
    private static let gfTables: (exp: [UInt8], log: [Int]) = {
        var exp = [UInt8](repeating: 0, count: 512)
        var log = [Int](repeating: 0, count: 256)
        var x = 1
        for i in 0..<255 {
            exp[i] = UInt8(x)
            log[x] = i
            x <<= 1
            if (x & 0x100) != 0 {
                x ^= 0x11D
            }
        }
        for i in 255..<512 {
            exp[i] = exp[i - 255]
        }
        return (exp, log)
    }()

    private static let rsGen6: [UInt8] = {
        var g: [UInt8] = [1]
        for i in 0..<6 {
            g = gfPolyMul(g, [1, gfTables.exp[i]])
        }
        return g
    }()

    struct EncodedPacket: Equatable, Sendable {
        let payload8: [UInt8]
        let crc16: UInt16
        let core10: [UInt8]
        let masked10: [UInt8]
        let batchCode: String
        let cw16: [UInt8]
        let trits82: [UInt8]
        let row0: [UInt8]
        let row1: [UInt8]

        var payload8Hex: String { payload8.map { String(format: "%02X", $0) }.joined() }
        var crc16Hex: String { String(format: "0x%04X", crc16) }
        var core10Hex: String { core10.map { String(format: "%02X", $0) }.joined() }
        var masked10Hex: String { masked10.map { String(format: "%02X", $0) }.joined() }
        var cw16Hex: String { cw16.map { String(format: "%02X", $0) }.joined() }
        var trits82String: String { trits82.map(String.init).joined() }
        var row0String: String { row0.map(String.init).joined() }
        var row1String: String { row1.map(String.init).joined() }
    }

    // MARK: - Quantization & CRC-16/CCITT-FALSE

    static func quantize10(_ value: Float) -> UInt8 {
        let q = Int(((Double(value) + 5.0) * 10.0).rounded())
        return UInt8(min(100, max(0, q)))
    }

    static func crc16CCITTFalse(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in data {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                if (crc & 0x8000) != 0 {
                    crc = (crc << 1) ^ 0x1021
                } else {
                    crc <<= 1
                }
            }
        }
        return crc
    }

    // MARK: - GF(256) & RS(16, 10)

    private static func gfMul(_ a: UInt8, _ b: UInt8) -> UInt8 {
        if a == 0 || b == 0 { return 0 }
        return gfTables.exp[gfTables.log[Int(a)] + gfTables.log[Int(b)]]
    }

    private static func gfDiv(_ a: UInt8, _ b: UInt8) -> UInt8 {
        precondition(b != 0)
        if a == 0 { return 0 }
        let idx = (gfTables.log[Int(a)] - gfTables.log[Int(b)] + 255) % 255
        return gfTables.exp[idx]
    }

    private static func gfPolyMul(_ p: [UInt8], _ q: [UInt8]) -> [UInt8] {
        var r = [UInt8](repeating: 0, count: p.count + q.count - 1)
        for i in 0..<p.count {
            for j in 0..<q.count {
                r[i + j] ^= gfMul(p[i], q[j])
            }
        }
        return r
    }

    private static func polyEval(_ poly: [UInt8], _ x: UInt8) -> UInt8 {
        var y: UInt8 = 0
        for c in poly {
            y = gfMul(y, x) ^ c
        }
        return y
    }

    private static func polyScale(_ p: [UInt8], _ x: UInt8) -> [UInt8] {
        p.map { gfMul($0, x) }
    }

    private static func polyAdd(_ p: [UInt8], _ q: [UInt8]) -> [UInt8] {
        let n = max(p.count, q.count)
        var r = [UInt8](repeating: 0, count: n)
        for i in 0..<p.count { r[n - p.count + i] ^= p[i] }
        for i in 0..<q.count { r[n - q.count + i] ^= q[i] }
        return r
    }

    static func rsEncode16_10(_ msg10: [UInt8]) -> [UInt8] {
        precondition(msg10.count == 10)
        var buf = msg10 + [UInt8](repeating: 0, count: 6)
        for i in 0..<10 {
            let coef = buf[i]
            if coef != 0 {
                for j in 1..<rsGen6.count {
                    buf[i + j] ^= gfMul(rsGen6[j], coef)
                }
            }
        }
        return msg10 + Array(buf[10..<16])
    }

    static func rsDecode16_10(_ cw16: [UInt8]) -> [UInt8]? {
        guard cw16.count == 16 else { return nil }
        let nsym = 6
        var msg = cw16
        var synd = [UInt8](repeating: 0, count: nsym)
        var maxSynd: UInt8 = 0
        for i in 0..<nsym {
            let s = polyEval(msg, gfTables.exp[i])
            synd[i] = s
            if s > maxSynd { maxSynd = s }
        }
        if maxSynd == 0 {
            return Array(msg[0..<10])
        }

        // Berlekamp-Massey
        var errLoc: [UInt8] = [1]
        var oldLoc: [UInt8] = [1]
        for i in 0..<nsym {
            var delta = synd[i]
            if errLoc.count > 1 {
                for j in 1..<errLoc.count {
                    delta ^= gfMul(errLoc[errLoc.count - 1 - j], synd[i - j])
                }
            }
            oldLoc.append(0)
            if delta != 0 {
                if oldLoc.count > errLoc.count {
                    let newLoc = polyScale(oldLoc, delta)
                    oldLoc = polyScale(errLoc, gfDiv(1, delta))
                    errLoc = newLoc
                }
                errLoc = polyAdd(errLoc, polyScale(oldLoc, delta))
            }
        }

        while errLoc.count > 1 && errLoc[0] == 0 {
            errLoc.removeFirst()
        }
        let numErrs = errLoc.count - 1
        guard numErrs > 0 && numErrs * 2 <= nsym else { return nil }

        // Chien search
        var errPos: [Int] = []
        for pos in 0..<msg.count {
            let power = msg.count - 1 - pos
            let xInv: UInt8 = (power == 0) ? 1 : gfTables.exp[(255 - power) % 255]
            if polyEval(errLoc, xInv) == 0 {
                errPos.append(pos)
            }
        }
        guard errPos.count == numErrs else { return nil }

        // Forney algorithm (fcr = 0)
        let lamAsc = Array(errLoc.reversed())
        var omegaAsc = [UInt8](repeating: 0, count: nsym)
        for i in 0..<nsym {
            for j in 0..<lamAsc.count where i + j < nsym {
                omegaAsc[i + j] ^= gfMul(synd[i], lamAsc[j])
            }
        }

        for pos in errPos {
            let power = msg.count - 1 - pos
            let xInv: UInt8 = (power == 0) ? 1 : gfTables.exp[(255 - power) % 255]
            var num: UInt8 = 0
            var xp: UInt8 = 1
            for c in omegaAsc {
                num ^= gfMul(c, xp)
                xp = gfMul(xp, xInv)
            }
            var den: UInt8 = 0
            var j = 1
            while j < lamAsc.count {
                let xj = gfTables.exp[((j - 1) * ((255 - power) % 255)) % 255]
                den ^= gfMul(lamAsc[j], xj)
                j += 2
            }
            guard den != 0 else { return nil }
            let xk = gfTables.exp[power % 255]
            let mag = gfMul(xk, gfDiv(num, den))
            msg[pos] ^= mag
        }

        // Post-correction syndrome verification
        for i in 0..<nsym {
            if polyEval(msg, gfTables.exp[i]) != 0 { return nil }
        }
        return Array(msg[0..<10])
    }

    // MARK: - Crockford Base32 (10 bytes <-> 16 chars)

    static func encodeCrockford10(_ data: [UInt8]) -> String {
        precondition(data.count == 10)
        var hi: UInt64 = 0
        for i in 0..<8 { hi = (hi << 8) | UInt64(data[i]) }
        let lo: UInt64 = (UInt64(data[8]) << 8) | UInt64(data[9])
        var chars: [Character] = []
        chars.reserveCapacity(16)
        for idx in 0..<16 {
            let shift = 75 - idx * 5
            let fiveBits: Int
            if shift >= 16 {
                fiveBits = Int((hi >> (shift - 16)) & 0x1F)
            } else if shift <= 11 {
                fiveBits = Int((lo >> shift) & 0x1F)
            } else {
                // Straddles hi/lo boundary (shift == 15)
                let top = (hi & 0x0F) << 1
                let bot = (lo >> 15) & 0x01
                fiveBits = Int((top | bot) & 0x1F)
            }
            chars.append(crockfordChars[fiveBits])
        }
        let s = String(chars)
        let i4 = s.index(s.startIndex, offsetBy: 4)
        let i8 = s.index(s.startIndex, offsetBy: 8)
        let i12 = s.index(s.startIndex, offsetBy: 12)
        return "\(s[..<i4])-\(s[i4..<i8])-\(s[i8..<i12])-\(s[i12...])"
    }

    static func decodeCrockford10(_ text: String) -> [UInt8]? {
        let stripSet = Set<Character>(["-", " ", "\t", "\n", "\r", "_", "·", ".", ":", "•"])
        var cleaned = String(text.uppercased().filter { !stripSet.contains($0) })
        if cleaned.hasPrefix("AG47R2") {
            cleaned.removeFirst(6)
        }
        guard cleaned.count == 16 else { return nil }
        var hi: UInt64 = 0
        var lo: UInt64 = 0
        for ch in cleaned {
            guard let v = crockfordMap[ch] else { return nil }
            let carry = (lo >> 11) & 0x1F
            hi = (hi << 5) | carry
            lo = ((lo << 5) | UInt64(v)) & 0xFFFF
        }
        var out = [UInt8](repeating: 0, count: 10)
        for i in 0..<8 {
            out[i] = UInt8((hi >> ((7 - i) * 8)) & 0xFF)
        }
        out[8] = UInt8((lo >> 8) & 0xFF)
        out[9] = UInt8(lo & 0xFF)
        return out
    }

    // MARK: - 128-bit <-> 82 Trits (Pure Big-Endian Byte-Array Math)

    static func cw16ToTrits82(_ cw16: [UInt8]) -> [UInt8] {
        precondition(cw16.count == 16)
        var num = cw16
        var body = [UInt8](repeating: 0, count: 81)
        for i in stride(from: 80, through: 0, by: -1) {
            var rem = 0
            for k in 0..<16 {
                let cur = (rem << 8) | Int(num[k])
                num[k] = UInt8(cur / 3)
                rem = cur % 3
            }
            body[i] = UInt8(rem)
        }
        let sum = body.reduce(0) { $0 + Int($1) }
        let parity = UInt8(sum % 3)
        return [parity] + body
    }

    static func trits82ToCw16(_ trits82: [UInt8]) -> [UInt8]? {
        guard trits82.count == 82 else { return nil }
        var num = [UInt8](repeating: 0, count: 16)
        for idx in 1..<82 {
            let t = Int(trits82[idx])
            guard t >= 0 && t <= 2 else { return nil }
            var carry = t
            for k in stride(from: 15, through: 0, by: -1) {
                let cur = Int(num[k]) * 3 + carry
                num[k] = UInt8(cur & 0xFF)
                carry = cur >> 8
            }
            if carry != 0 { return nil }
        }
        return num
    }

    // MARK: - High-Level Encode / Decode

    static func encode(_ payload: PlataRecipePayload) -> EncodedPacket {
        let stockIdx = stocks.firstIndex(of: payload.resolvedBaseStock.id) ?? 2
        let filterIdx = filters.firstIndex(of: payload.resolvedFilter.rawValue) ?? 0
        let toningIdx = tonings.firstIndex(of: payload.resolvedToning.rawValue) ?? 0
        let chemIdx = chemistries.firstIndex(of: payload.resolvedChemistry.rawValue) ?? 0
        let matCode: String = {
            switch payload.resolvedMatStyle {
            case .fullBleed:    return "FULL"
            case .museumMat:    return "MAT"
            case .filedCarrier: return "CARRIER"
            case .filmStrip:    return "FILMSTRIP"
            case .obsidianMat:  return "OBSIDIAN"
            case .doubleRule:   return "DOUBLERULE"
            case .instantPlate: return "INSTANT"
            }
        }()
        let matIdx = mats.firstIndex(of: matCode) ?? 0

        let b0 = UInt8((0x2 << 4) | (stockIdx & 0x0F))
        let b1 = UInt8(((filterIdx & 0x0F) << 4) | ((toningIdx & 0x03) << 2) | (chemIdx & 0x03))
        let b2 = UInt8((matIdx & 0x0F) << 4) // flags = 0x0
        let payload8: [UInt8] = [
            b0, b1, b2,
            quantize10(payload.h),
            quantize10(payload.s),
            quantize10(payload.g),
            quantize10(payload.r),
            0x00
        ]
        let crc = crc16CCITTFalse(payload8)
        let core10 = payload8 + [UInt8((crc >> 8) & 0xFF), UInt8(crc & 0xFF)]
        var masked10 = [UInt8](repeating: 0, count: 10)
        for i in 0..<10 { masked10[i] = core10[i] ^ keyMask[i] }

        let batch = "Ag47-R2 · \(encodeCrockford10(masked10))"
        let cw16 = rsEncode16_10(masked10)
        let trits82 = cw16ToTrits82(cw16)

        var row0 = [UInt8](repeating: 0, count: 41)
        var row1 = [UInt8](repeating: 0, count: 41)
        for c in 0..<41 {
            row0[c] = trits82[c * 2]
            row1[c] = trits82[c * 2 + 1]
        }

        return EncodedPacket(
            payload8: payload8,
            crc16: crc,
            core10: core10,
            masked10: masked10,
            batchCode: batch,
            cw16: cw16,
            trits82: trits82,
            row0: row0,
            row1: row1
        )
    }

    static func encodeBatchCode(_ payload: PlataRecipePayload) -> String {
        encode(payload).batchCode
    }

    static func unpackMasked10(_ masked10: [UInt8]) -> PlataRecipePayload? {
        guard masked10.count == 10 else { return nil }
        var core10 = [UInt8](repeating: 0, count: 10)
        for i in 0..<10 { core10[i] = masked10[i] ^ keyMask[i] }
        let payload8 = Array(core10[0..<8])
        let expectedCrc = (UInt16(core10[8]) << 8) | UInt16(core10[9])
        guard crc16CCITTFalse(payload8) == expectedCrc else { return nil }

        let ver = Int(payload8[0] >> 4)
        guard ver == 2 else { return nil }

        let stockIdx = Int(payload8[0] & 0x0F)
        let filterIdx = Int(payload8[1] >> 4)
        let toningIdx = Int((payload8[1] >> 2) & 0x03)
        let chemIdx = Int(payload8[1] & 0x03)
        let matIdx = Int(payload8[2] >> 4)

        guard stockIdx < stocks.count,
              filterIdx < filters.count,
              toningIdx < tonings.count,
              chemIdx < chemistries.count,
              matIdx < mats.count else {
            return nil
        }

        let qH = payload8[3], qS = payload8[4], qG = payload8[5], qR = payload8[6]
        guard qH <= 100, qS <= 100, qG <= 100, qR <= 100 else { return nil }

        let stockId = stocks[stockIdx]
        let filterCode = filters[filterIdx]
        let stockCode = FilmStock.findByIdIncludingLegacy(stockId)?.code ?? stockId.uppercased()
        let defaultName = (filterCode == "OFF") ? "\(stockCode) LAB" : "\(stockCode) · \(filterCode)"

        return PlataRecipePayload(
            v: 2,
            n: defaultName,
            b: stockId,
            h: Float(Int(qH) - 50) / 10.0,
            s: Float(Int(qS) - 50) / 10.0,
            g: Float(Int(qG) - 50) / 10.0,
            r: Float(Int(qR) - 50) / 10.0,
            f: filterCode,
            t: tonings[toningIdx],
            c: chemistries[chemIdx],
            m: mats[matIdx]
        )
    }

    static func decodeFromTrits82(_ trits82: [UInt8]) -> PlataRecipePayload? {
        guard let cw16 = trits82ToCw16(trits82),
              let masked10 = rsDecode16_10(cw16) else { return nil }
        return unpackMasked10(masked10)
    }

    static func decodeBatchCode(_ rawText: String) -> PlataRecipePayload? {
        if let masked10 = decodeCrockford10(rawText),
           let payload = unpackMasked10(masked10) {
            return payload
        }
        let prefixPattern = #"(?:Ag47[\-\s]?R2)[\s·:.\-•]*([0-9A-Za-z][0-9A-Za-z\-\s]{14,24}[0-9A-Za-z])"#
        if let re = try? NSRegularExpression(pattern: prefixPattern, options: [.caseInsensitive]) {
            let ns = rawText as NSString
            let matches = re.matches(in: rawText, range: NSRange(location: 0, length: ns.length))
            for m in matches where m.numberOfRanges >= 2 {
                let candidate = ns.substring(with: m.range(at: 1))
                if let masked10 = decodeCrockford10(candidate),
                   let payload = unpackMasked10(masked10) {
                    return payload
                }
            }
        }
        let barePattern = #"\b([0-9A-Za-z]{4}[\-\s][0-9A-Za-z]{4}[\-\s][0-9A-Za-z]{4}[\-\s][0-9A-Za-z]{4})\b"#
        if let re = try? NSRegularExpression(pattern: barePattern, options: []) {
            let ns = rawText as NSString
            let matches = re.matches(in: rawText, range: NSRange(location: 0, length: ns.length))
            for m in matches where m.numberOfRanges >= 2 {
                let candidate = ns.substring(with: m.range(at: 1))
                if let masked10 = decodeCrockford10(candidate),
                   let payload = unpackMasked10(masked10) {
                    return payload
                }
            }
        }
        return nil
    }

    // MARK: - Level 1: 2x41 Optical Tritone Strip Decoder (Zero-QR, Anti-+ Hardened)

    private struct RGBAImage {
        let width: Int
        let height: Int
        let pixels: [UInt8]

        func lumaBilinear(x: Double, y: Double) -> Double {
            let cx = min(max(x, 0.0), Double(width - 1))
            let cy = min(max(y, 0.0), Double(height - 1))
            let x0 = Int(floor(cx)), y0 = Int(floor(cy))
            let x1 = min(x0 + 1, width - 1), y1 = min(y0 + 1, height - 1)
            let fx = cx - Double(x0), fy = cy - Double(y0)
            func lumaAt(_ px: Int, _ py: Int) -> Double {
                let off = (py * width + px) * 4
                return 0.299 * Double(pixels[off]) + 0.587 * Double(pixels[off + 1]) + 0.114 * Double(pixels[off + 2])
            }
            let l00 = lumaAt(x0, y0), l10 = lumaAt(x1, y0)
            let l01 = lumaAt(x0, y1), l11 = lumaAt(x1, y1)
            return (l00 * (1 - fx) + l10 * fx) * (1 - fy) + (l01 * (1 - fx) + l11 * fx) * fy
        }

        func medianLumaPatch(cx: Double, cy: Double, ux: Double, uy: Double, vx: Double, vy: Double, halfU: Double, halfV: Double) -> Double {
            var vals = [Double]()
            vals.reserveCapacity(25)
            for iv in -2...2 {
                let dv = (Double(iv) / 2.0) * halfV
                for iu in -2...2 {
                    let du = (Double(iu) / 2.0) * halfU
                    vals.append(lumaBilinear(x: cx + du * ux + dv * vx, y: cy + du * uy + dv * vy))
                }
            }
            vals.sort()
            return vals[vals.count / 2]
        }
    }

    private static func extractRGBA(_ cgImage: CGImage) -> RGBAImage? {
        let w = cgImage.width
        let h = cgImage.height
        guard w >= 120, h >= 120 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                  ) else { return false }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? RGBAImage(width: w, height: h, pixels: buf) : nil
    }

    private struct RedBlob {
        let cx: Double
        let cy: Double
        let area: Int
        let bboxW: Int
        let bboxH: Int
        let fillRatio: Double
        let centerRedness: Double
    }

    private static func findRedPilotBlobs(in img: RGBAImage, yMin: Int, yMax: Int, minRedDelta: Int, minR: Int) -> [RedBlob] {
        let w = img.width
        let roiH = max(0, yMax - yMin)
        guard roiH > 4 else { return [] }
        var mask = [UInt8](repeating: 0, count: w * roiH)
        let pix = img.pixels

        for y in yMin..<yMax {
            let rowOff = y * w * 4
            let mOff = (y - yMin) * w
            for x in 0..<w {
                let p = rowOff + x * 4
                let r = Int(pix[p])
                let g = Int(pix[p + 1])
                let b = Int(pix[p + 2])
                let mx = max(g, b)
                if r >= minR && (r - mx) >= minRedDelta && r * 10 >= mx * 13 {
                    mask[mOff + x] = 1
                }
            }
        }

        var visited = [UInt8](repeating: 0, count: w * roiH)
        var blobs: [RedBlob] = []
        var queue = [Int]()
        queue.reserveCapacity(256)

        let scale = Double(w) / 1440.0
        let minArea = max(4, Int((8.0 * scale * scale).rounded()))
        let maxArea = max(120, Int((1800.0 * scale * scale).rounded()))
        let maxDim = max(14, Int((46.0 * scale).rounded()))

        for idx in 0..<(w * roiH) {
            if mask[idx] == 0 || visited[idx] != 0 { continue }
            visited[idx] = 1
            queue.removeAll(keepingCapacity: true)
            queue.append(idx)
            var head = 0

            var sumX = 0.0, sumY = 0.0, sumW = 0.0
            var minX = w, maxX = 0, minBY = roiH, maxBY = 0

            while head < queue.count {
                let cur = queue[head]
                head += 1
                let bx = cur % w
                let by = cur / w
                if bx < minX { minX = bx }
                if bx > maxX { maxX = bx }
                if by < minBY { minBY = by }
                if by > maxBY { maxBY = by }

                let gy = yMin + by
                let p = (gy * w + bx) * 4
                let redScore = max(1.0, Double(Int(pix[p]) - max(Int(pix[p + 1]), Int(pix[p + 2]))))
                sumX += Double(bx) * redScore
                sumY += Double(gy) * redScore
                sumW += redScore

                if bx > 0 {
                    let n = cur - 1
                    if mask[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
                if bx + 1 < w {
                    let n = cur + 1
                    if mask[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
                if by > 0 {
                    let n = cur - w
                    if mask[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
                if by + 1 < roiH {
                    let n = cur + w
                    if mask[n] != 0 && visited[n] == 0 { visited[n] = 1; queue.append(n) }
                }
            }

            let area = queue.count
            guard area >= minArea && area <= maxArea else { continue }
            let bw = maxX - minX + 1
            let bh = maxBY - minBY + 1
            guard bw <= maxDim && bh <= maxDim else { continue }
            let aspect = Double(min(bw, bh)) / Double(max(bw, bh))
            guard aspect >= 0.45 else { continue }
            let fillRatio = Double(area) / Double(bw * bh)
            let cx = sumX / sumW
            let cy = sumY / sumW
            let icx = min(max(Int(cx.rounded()), 0), w - 1)
            let icy = min(max(Int(cy.rounded()), 0), img.height - 1)
            let cp = (icy * w + icx) * 4
            let cRed = Double(Int(pix[cp]) - max(Int(pix[cp + 1]), Int(pix[cp + 2])))
            // Reject hollow rings or ultra-thin crosses whose centroid is dark background
            guard cRed >= Double(minRedDelta) * 0.55 else { continue }

            blobs.append(RedBlob(
                cx: cx, cy: cy, area: area, bboxW: bw, bboxH: bh,
                fillRatio: fillRatio, centerRedness: cRed
            ))
        }
        return blobs
    }

    private struct CandidatePair {
        let left: RedBlob
        let right: RedBlob
        let flipped180: Bool
        let score: Double
    }

    private static func evaluatePair(img: RGBAImage, pL: RedBlob, pR: RedBlob) -> CandidatePair? {
        let dx = pR.cx - pL.cx
        let dy = pR.cy - pL.cy
        let dist = hypot(dx, dy)
        let w = Double(img.width)
        guard dist >= w * 0.58 && dist <= w * 0.965 else { return nil }
        let angleDeg = abs(atan2(dy, dx) * 180.0 / .pi)
        guard angleDeg <= 18.0 else { return nil }

        let ux = dx / 1224.0
        let uy = dy / 1224.0
        let vx = -uy
        let vy = ux

        let vOff = 15.33
        let lTop = img.medianLumaPatch(cx: pL.cx + 31.0 * ux - vOff * vx, cy: pL.cy + 31.0 * uy - vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let lMid = img.medianLumaPatch(cx: pL.cx + 31.0 * ux,             cy: pL.cy + 31.0 * uy,             ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let lBot = img.medianLumaPatch(cx: pL.cx + 31.0 * ux + vOff * vx, cy: pL.cy + 31.0 * uy + vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)

        let rTop = img.medianLumaPatch(cx: pL.cx + 1193.0 * ux - vOff * vx, cy: pL.cy + 1193.0 * uy - vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let rMid = img.medianLumaPatch(cx: pL.cx + 1193.0 * ux,             cy: pL.cy + 1193.0 * uy,             ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let rBot = img.medianLumaPatch(cx: pL.cx + 1193.0 * ux + vOff * vx, cy: pL.cy + 1193.0 * uy + vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)

        let normLeftMono = (lTop + 14.0 < lMid) && (lMid + 14.0 < lBot)
        let normRightMono = (rBot + 14.0 < rMid) && (rMid + 14.0 < rTop)
        let normContrast = (lBot - lTop) + (rTop - rBot)

        let flipLeftMono = (lBot + 14.0 < lMid) && (lMid + 14.0 < lTop)
        let flipRightMono = (rTop + 14.0 < rMid) && (rMid + 14.0 < rBot)
        let flipContrast = (lTop - lBot) + (rBot - rTop)

        let normHits = (normLeftMono ? 1 : 0) + (normRightMono ? 1 : 0)
        let flipHits = (flipLeftMono ? 1 : 0) + (flipRightMono ? 1 : 0)

        guard normHits > 0 || flipHits > 0 else { return nil }

        let isFlipped = (flipHits > normHits) || (flipHits == normHits && flipContrast > normContrast)
        let hits = isFlipped ? flipHits : normHits
        let contrast = isFlipped ? flipContrast : normContrast
        guard contrast >= 55.0 else { return nil }

        let solidityBonus = (pL.fillRatio + pR.fillRatio) * 40.0
        let bottomBonus = ((pL.cy + pR.cy) * 0.5 / Double(img.height)) * 25.0
        let score = Double(hits) * 1000.0 + contrast + solidityBonus + bottomBonus
        return CandidatePair(left: pL, right: pR, flipped180: isFlipped, score: score)
    }

    private static func decodePair(_ img: RGBAImage, pair: CandidatePair) -> PlataRecipePayload? {
        let p0x = pair.flipped180 ? pair.right.cx : pair.left.cx
        let p0y = pair.flipped180 ? pair.right.cy : pair.left.cy
        let p1x = pair.flipped180 ? pair.left.cx : pair.right.cx
        let p1y = pair.flipped180 ? pair.left.cy : pair.right.cy

        let ux = (p1x - p0x) / 1224.0
        let uy = (p1y - p0y) / 1224.0
        let vx = -uy
        let vy = ux

        let vOff = 15.33
        let lB = img.medianLumaPatch(cx: p0x + 31.0 * ux - vOff * vx, cy: p0y + 31.0 * uy - vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let lG = img.medianLumaPatch(cx: p0x + 31.0 * ux,             cy: p0y + 31.0 * uy,             ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let lW = img.medianLumaPatch(cx: p0x + 31.0 * ux + vOff * vx, cy: p0y + 31.0 * uy + vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)

        let rW = img.medianLumaPatch(cx: p0x + 1193.0 * ux - vOff * vx, cy: p0y + 1193.0 * uy - vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let rG = img.medianLumaPatch(cx: p0x + 1193.0 * ux,             cy: p0y + 1193.0 * uy,             ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)
        let rB = img.medianLumaPatch(cx: p0x + 1193.0 * ux + vOff * vx, cy: p0y + 1193.0 * uy + vOff * vy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: 4.5, halfV: 3.0)

        let lOk = (lB + 14.0 < lG) && (lG + 14.0 < lW)
        let rOk = (rB + 14.0 < rG) && (rG + 14.0 < rW)
        let leftRef = lOk ? (lB, lG, lW) : (rB, rG, rW)
        let rightRef = rOk ? (rB, rG, rW) : (lB, lG, lW)

        let cellW = (1112.0 - 4.8 * 40.0) / 41.0
        let stepX = cellW + 4.8

        func sampleWithJitter(du: Double, dv: Double) -> (lumas: [Double], refs: [(Double, Double, Double)]) {
            var lumas = [Double](repeating: 0, count: 82)
            var refs = [(Double, Double, Double)](repeating: (0, 0, 0), count: 82)
            for c in 0..<41 {
                let uNorm = (Double(c) + 0.5) / 41.0
                let refB = (1.0 - uNorm) * leftRef.0 + uNorm * rightRef.0
                let refG = (1.0 - uNorm) * leftRef.1 + uNorm * rightRef.1
                let refW = (1.0 - uNorm) * leftRef.2 + uNorm * rightRef.2
                let uCenter = 56.0 + Double(c) * stepX + cellW * 0.5 + du
                for r in 0..<2 {
                    let vCenter = (r == 0 ? -13.0 : 13.0) + dv
                    let cx = p0x + uCenter * ux + vCenter * vx
                    let cy = p0y + uCenter * uy + vCenter * vy
                    let lum = img.medianLumaPatch(cx: cx, cy: cy, ux: ux, uy: uy, vx: vx, vy: vy, halfU: cellW * 0.24, halfV: 4.8)
                    let idx = c * 2 + r
                    lumas[idx] = lum
                    refs[idx] = (refB, refG, refW)
                }
            }
            return (lumas, refs)
        }

        func classifyAndDecode(lumas: [Double], refs: [(Double, Double, Double)], threshShiftRatio: Double) -> PlataRecipePayload? {
            var trits = [UInt8](repeating: 0, count: 82)
            var runnerUp = [UInt8](repeating: 0, count: 82)
            var margins = [Double](repeating: 0, count: 82)
            for i in 0..<82 {
                let (b, g, w) = refs[i]
                let shift = (w - b) * threshShiftRatio
                let t1 = (b + g) * 0.5 + shift
                let t2 = (g + w) * 0.5 + shift
                let l = lumas[i]
                if l < t1 {
                    trits[i] = 0
                    runnerUp[i] = 1
                    margins[i] = t1 - l
                } else if l < t2 {
                    trits[i] = 1
                    let dLow = l - t1
                    let dHigh = t2 - l
                    runnerUp[i] = (dLow < dHigh) ? 0 : 2
                    margins[i] = min(dLow, dHigh)
                } else {
                    trits[i] = 2
                    runnerUp[i] = 1
                    margins[i] = l - t2
                }
            }
            if let ok = decodeFromTrits82(trits) { return ok }

            let weakest = (0..<82).sorted { margins[$0] < margins[$1] }
            let k = min(4, weakest.count)
            for mask in 1..<(1 << k) {
                var trial = trits
                for bit in 0..<k where (mask & (1 << bit)) != 0 {
                    let pos = weakest[bit]
                    trial[pos] = runnerUp[pos]
                }
                if let ok = decodeFromTrits82(trial) { return ok }
            }
            return nil
        }

        let baseSample = sampleWithJitter(du: 0, dv: 0)
        for shift in [0.0, -0.04, 0.04, -0.08, 0.08] {
            if let ok = classifyAndDecode(lumas: baseSample.lumas, refs: baseSample.refs, threshShiftRatio: shift) {
                return ok
            }
        }
        for (du, dv) in [(0.0, -1.5), (0.0, 1.5), (-1.5, 0.0), (1.5, 0.0), (0.0, -3.0), (0.0, 3.0)] {
            let s = sampleWithJitter(du: du, dv: dv)
            for shift in [0.0, -0.05, 0.05] {
                if let ok = classifyAndDecode(lumas: s.lumas, refs: s.refs, threshShiftRatio: shift) {
                    return ok
                }
            }
        }
        return nil
    }

    static func decodeFromOpticalStrip(_ cgImage: CGImage) -> PlataRecipePayload? {
        guard let img = extractRGBA(cgImage) else { return nil }
        let h = img.height
        let rois: [(Int, Int)] = [
            (Int(Double(h) * 0.74), min(h, Int(Double(h) * 0.995))),
            (0, h)
        ]
        for (yMin, yMax) in rois {
            for (minRedDelta, minR) in [(40, 95), (24, 65)] {
                let blobs = findRedPilotBlobs(in: img, yMin: yMin, yMax: yMax, minRedDelta: minRedDelta, minR: minR)
                guard blobs.count >= 2 else { continue }
                let sorted = blobs.sorted { $0.cx < $1.cx }
                var pairs: [CandidatePair] = []
                for i in 0..<sorted.count {
                    for j in (i + 1)..<sorted.count {
                        if let pair = evaluatePair(img: img, pL: sorted[i], pR: sorted[j]) {
                            pairs.append(pair)
                        }
                    }
                }
                pairs.sort { $0.score > $1.score }
                for pair in pairs.prefix(6) {
                    if let payload = decodePair(img, pair: pair) {
                        return payload
                    }
                    // The B/G/W reference anchors are 180°-point-symmetric (L: B-G-W, R: W-G-B),
                    // so always probe the opposite orientation as well; CRC-16 rejects the wrong one.
                    let flipped = CandidatePair(left: pair.left, right: pair.right, flipped180: !pair.flipped180, score: pair.score)
                    if let payload = decodePair(img, pair: flipped) {
                        return payload
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Level 2: Native Offline Vision OCR Fallback

    static func decodeFromBottomOCR(_ cgImage: CGImage) -> PlataRecipePayload? {
        let w = cgImage.width
        let h = cgImage.height
        let rois: [CGRect] = [
            // ROI #0 sits strictly below the 2x41 optical strip so smudges/bright cells never distort colophon OCR
            CGRect(x: 0, y: Int(Double(h) * 0.935), width: w, height: h - Int(Double(h) * 0.935)),
            CGRect(x: 0, y: Int(Double(h) * 0.85), width: w, height: h - Int(Double(h) * 0.85)),
            CGRect(x: 0, y: Int(Double(h) * 0.75), width: w, height: h - Int(Double(h) * 0.75))
        ]
        for roi in rois {
            guard roi.width >= 32, roi.height >= 16, let cropped = cgImage.cropping(to: roi) else { continue }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            req.minimumTextHeight = 0.008
            req.recognitionLanguages = ["en-US"]
            let handler = VNImageRequestHandler(cgImage: cropped, options: [:])
            guard (try? handler.perform([req])) != nil, let obs = req.results else { continue }

            var lines: [String] = []
            for o in obs {
                for cand in o.topCandidates(3) {
                    let s = cand.string
                    if let decoded = decodeBatchCode(s) {
                        return decoded
                    }
                    lines.append(s)
                }
            }
            if !lines.isEmpty, let decoded = decodeBatchCode(lines.joined(separator: " ")) {
                return decoded
            }
        }
        return nil
    }
}

// MARK: - Unified 4-Level Recipe Codec (Ag47-R2 + Legacy Ag47-R1 / PLATA-R1)

enum RecipeShareCodec {
    private static let qrRenderContext = CIContext(options: [.useSoftwareRenderer: false])

    enum DecodeLevel: Int, Equatable, Sendable {
        case r2OpticalStrip = 1
        case r2OfflineOCR = 2
        case r1LegacyQR = 3
        case textCode = 4
    }

    enum CodecError: LocalizedError {
        case invalidPayload
        case unsupportedVersion(Int)
        case qrNotFoundInImage

        var errorDescription: String? {
            switch self {
            case .invalidPayload:
                return "未识别到有效的 Ag47 胶片配方口令或配方卡"
            case .unsupportedVersion(let ver):
                return "配方版本 v\(ver) 需要更新 Ag47 后导入"
            case .qrNotFoundInImage:
                return "图片中未检测到 Ag47 暗房配方条、批号或旧版二维码，请确认图片完整清晰"
            }
        }
    }

    static func encodeToken(_ payload: PlataRecipePayload) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload) else { return "" }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func encodeShortCode(_ payload: PlataRecipePayload) -> String {
        PlataRecipePayload.codePrefix + encodeToken(payload)
    }

    static func encodeR2BatchCode(_ payload: PlataRecipePayload) -> String {
        Ag47R2Codec.encodeBatchCode(payload)
    }

    static func encodeDeepLink(_ payload: PlataRecipePayload) -> String {
        PlataRecipePayload.urlPrefix + encodeToken(payload)
    }

    static func decode(from rawText: String) throws -> PlataRecipePayload {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CodecError.invalidPayload }

        if let r2 = Ag47R2Codec.decodeBatchCode(trimmed) {
            return r2
        }

        var token: String?
        if let urlRange = trimmed.range(of: #"(?:ag47|plata)://recipe\?d=[A-Za-z0-9_\-]+"#, options: [.regularExpression, .caseInsensitive]) {
            let matched = String(trimmed[urlRange])
            if let comps = URLComponents(string: matched),
               let d = comps.queryItems?.first(where: { $0.name == "d" })?.value {
                token = d
            }
        }
        if token == nil,
           let codeRange = trimmed.range(of: #"(?:Ag47-R1|PLATA-R1|PLATA1):[A-Za-z0-9_\-]+"#, options: .regularExpression) {
            let matched = String(trimmed[codeRange])
            if let colonIdx = matched.firstIndex(of: ":") {
                token = String(matched[matched.index(after: colonIdx)...])
            }
        }
        if token == nil,
           trimmed.range(of: #"^[A-Za-z0-9_\-]{20,}$"#, options: .regularExpression) != nil {
            token = trimmed
        }
        guard let cleanToken = token else { throw CodecError.invalidPayload }

        var b64 = cleanToken
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem != 0 {
            b64 += String(repeating: "=", count: 4 - rem)
        }
        guard let data = Data(base64Encoded: b64) else { throw CodecError.invalidPayload }
        let payload = try JSONDecoder().decode(PlataRecipePayload.self, from: data)
        guard payload.v <= 2 else { throw CodecError.unsupportedVersion(payload.v) }
        return payload
    }

    /// Legacy R1 QR generator (retained solely for backward-compat unit tests; NOT used on Ag47-R2 recipe cards).
    static func generateQRCodeImage(for payload: PlataRecipePayload, size: CGFloat = 320) -> UIImage? {
        let text = encodeDeepLink(payload)
        guard let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let extent = output.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scale = max(1.0, floor(size / max(extent.width, extent.height)))
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = qrRenderContext.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func decodeFromImageWithLevel(_ image: UIImage) -> (payload: PlataRecipePayload, level: DecodeLevel)? {
        guard let cgImage = normalizedCGImage(image) else { return nil }

        // Level 1: 2x41 tritone optical strip
        if let r2Strip = Ag47R2Codec.decodeFromOpticalStrip(cgImage) {
            return (r2Strip, .r2OpticalStrip)
        }

        // Level 2: Native offline Vision OCR on bottom batch code
        if let r2OCR = Ag47R2Codec.decodeFromBottomOCR(cgImage) {
            return (r2OCR, .r2OfflineOCR)
        }

        // Level 3: Legacy Ag47-R1 / PLATA-R1 QR fallback
        var candidateStrings: [String] = []
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        if (try? handler.perform([request])) != nil,
           let results = request.results {
            for obs in results {
                if let str = obs.payloadStringValue {
                    candidateStrings.append(str)
                }
            }
        }
        if candidateStrings.isEmpty {
            let ciImg = CIImage(cgImage: cgImage)
            let detector = CIDetector(
                ofType: CIDetectorTypeQRCode,
                context: nil,
                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
            )
            if let features = detector?.features(in: ciImg) as? [CIQRCodeFeature] {
                for feat in features {
                    if let str = feat.messageString {
                        candidateStrings.append(str)
                    }
                }
            }
        }
        for str in candidateStrings {
            if let decoded = try? decode(from: str) {
                return (decoded, .r1LegacyQR)
            }
        }
        return nil
    }

    static func decodeFromImage(_ image: UIImage) throws -> PlataRecipePayload {
        if let result = decodeFromImageWithLevel(image) {
            return result.payload
        }
        throw CodecError.qrNotFoundInImage
    }

    private static func normalizedCGImage(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let pxSize = CGSize(
            width: max(1, (image.size.width * image.scale).rounded()),
            height: max(1, (image.size.height * image.scale).rounded())
        )
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: pxSize, format: fmt)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: pxSize))
        }.cgImage
    }
}

// MARK: - Ag47-R2 Scheme 2 Swiss Frameless Darkroom Recipe Card Renderer (1440×1920, Zero-QR, 3-Aspect Zero-Crop)

enum DarkroomRecipeCardRenderer {
    enum AspectLayoutMode: Equatable {
        case portrait   // r < 0.88
        case square     // 0.88 <= r <= 1.15
        case landscape  // r > 1.15

        static func resolve(for image: UIImage?) -> AspectLayoutMode {
            guard let img = image, img.size.height > 0, img.size.width > 0 else { return .portrait }
            let r = img.size.width / img.size.height
            if r < 0.88 { return .portrait }
            if r <= 1.15 { return .square }
            return .landscape
        }
    }

    private static let colorCrimson = UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 1.0)
    private static let colorWarmSilver = UIColor(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0, alpha: 1.0)
    private static let colorCurveSilver = UIColor(red: 245.0 / 255.0, green: 236.0 / 255.0, blue: 214.0 / 255.0, alpha: 1.0)
    private static let colorAmber = UIColor(red: 245.0 / 255.0, green: 199.0 / 255.0, blue: 92.0 / 255.0, alpha: 1.0)
    private static let colorTextPrimary = UIColor(red: 247.0 / 255.0, green: 245.0 / 255.0, blue: 240.0 / 255.0, alpha: 1.0)
    private static let colorTextBody = UIColor(red: 242.0 / 255.0, green: 240.0 / 255.0, blue: 235.0 / 255.0, alpha: 1.0)

    static func renderCard(
        payload: PlataRecipePayload,
        previewPrint: UIImage?,
        cardWidth: Int = 1440,
        cardHeight: Int = 1920
    ) -> UIImage {
        let size = CGSize(width: cardWidth, height: cardHeight)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)

        let params = payload.toDarkroomParams()
        let baseStock = payload.resolvedBaseStock
        let filter = payload.resolvedFilter
        let encoded = Ag47R2Codec.encode(payload)
        let mode = AspectLayoutMode.resolve(for: previewPrint)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            let designW: CGFloat = 1440
            let designH: CGFloat = 1920
            let scale = min(size.width / designW, size.height / designH)
            let offsetX = (size.width - designW * scale) * 0.5
            let offsetY = (size.height - designH * scale) * 0.5

            UIColor(red: 18.0 / 255.0, green: 19.0 / 255.0, blue: 22.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            cg.saveGState()
            cg.translateBy(x: offsetX, y: offsetY)
            cg.scaleBy(x: scale, y: scale)

            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor(red: 25.0 / 255.0, green: 27.0 / 255.0, blue: 32.0 / 255.0, alpha: 1.0).cgColor,
                    UIColor(red: 18.0 / 255.0, green: 19.0 / 255.0, blue: 22.0 / 255.0, alpha: 1.0).cgColor
                ] as CFArray,
                locations: [0.0, 1.0]
            ) {
                let center = CGPoint(x: designW * 0.30, y: designH * 0.22)
                cg.drawRadialGradient(
                    grad,
                    startCenter: center,
                    startRadius: 0,
                    endCenter: center,
                    endRadius: designH * 0.70,
                    options: [.drawsAfterEndLocation]
                )
            }

            let padX: CGFloat = 96
            let padTop: CGFloat = 96
            let contentW: CGFloat = 1248

            // Top Brand Bar (shared across all 3 aspect modes)
            let dotSize: CGFloat = 16
            let brandY = padTop
            colorCrimson.setFill()
            cg.fillEllipse(in: CGRect(x: padX, y: brandY + 6, width: dotSize, height: dotSize))

            drawText(
                "Ag47 · DARKROOM SHEET",
                at: CGPoint(x: padX + dotSize + 14, y: brandY),
                font: .monospacedSystemFont(ofSize: 24, weight: .bold),
                color: colorTextBody,
                kern: 3.0
            )

            let topRightLabel = (mode == .square) ? "6×6 SILVER-HALIDE" : "35mm SILVER-HALIDE"
            drawRightAlignedText(
                topRightLabel,
                rightX: padX + contentW,
                y: brandY + 5,
                font: .monospacedSystemFont(ofSize: 16, weight: .regular),
                color: UIColor(white: 1.0, alpha: 0.44),
                kern: 2.2
            )

            let brandDividerY = brandY + 53 // 149
            drawHairline(cg, from: CGPoint(x: padX, y: brandDividerY), to: CGPoint(x: padX + contentW, y: brandDividerY), alpha: 0.14)

            let specRows = buildSpecRows(payload: payload, filter: filter, compact: (mode == .portrait))

            switch mode {
            case .portrait:
                drawHeroTitleRow(
                    title: payload.displayTitle.uppercased(),
                    emulsion: "\(baseStock.code) · ISO \(baseStock.iso)",
                    padX: padX,
                    contentW: contentW,
                    y: brandDividerY + 38
                )
                let midTop: CGFloat = 304
                let midH: CGFloat = 1120
                let photoW: CGFloat = 840
                let colGap: CGFloat = 52
                let railX = padX + photoW + colGap
                let railW = contentW - photoW - colGap

                drawUncroppedPhoto(previewPrint, in: CGRect(x: padX, y: midTop, width: photoW, height: midH), cg: cg)
                drawHairline(cg, from: CGPoint(x: railX, y: midTop), to: CGPoint(x: railX, y: midTop + midH), alpha: 0.12)

                let innerX = railX + 36
                let innerW = railW - 36

                drawText(
                    "H&D CURVE · ZONE I – IX",
                    at: CGPoint(x: innerX, y: midTop),
                    font: .monospacedSystemFont(ofSize: 13, weight: .regular),
                    color: UIColor(white: 1.0, alpha: 0.40),
                    kern: 2.2
                )
                drawFramelessHDCurve(
                    cg: cg,
                    rect: CGRect(x: innerX, y: midTop + 32, width: min(318, innerW), height: 232),
                    params: params
                )
                drawSpecTable(
                    cg: cg,
                    x: innerX,
                    y: midTop + 476,
                    width: innerW,
                    rows: specRows,
                    valueFontSize: 21,
                    rowGap: 20,
                    padBottom: 14
                )
                drawTelemetryGrid(
                    cg: cg,
                    x: innerX,
                    y: midTop + midH - 224,
                    width: innerW,
                    payload: payload,
                    gaugeWidth: 142,
                    colGap: 22,
                    rowGap: 28
                )

            case .square:
                let upperTop: CGFloat = brandDividerY + 46
                let sqSide: CGFloat = 820
                let gapH: CGFloat = 48
                let railX = padX + sqSide + gapH
                let railW = contentW - sqSide - gapH

                drawUncroppedPhoto(previewPrint, in: CGRect(x: padX, y: upperTop, width: sqSide, height: sqSide), cg: cg)
                drawHairline(cg, from: CGPoint(x: railX, y: upperTop), to: CGPoint(x: railX, y: upperTop + sqSide), alpha: 0.12)

                let innerX = railX + 36
                let innerW = railW - 36

                colorCrimson.setFill()
                cg.fill(CGRect(x: innerX, y: upperTop + 6, width: 28, height: 3))
                drawText(
                    "MEDIUM FORMAT",
                    at: CGPoint(x: innerX + 40, y: upperTop),
                    font: .monospacedSystemFont(ofSize: 13, weight: .regular),
                    color: UIColor(white: 1.0, alpha: 0.48),
                    kern: 2.4
                )
                drawText(
                    "PLATE 01 · 6×6",
                    at: CGPoint(x: innerX, y: upperTop + 40),
                    font: .monospacedSystemFont(ofSize: 13, weight: .regular),
                    color: colorWarmSilver.withAlphaComponent(0.72),
                    kern: 2.1
                )

                let titleFont = UIFont.systemFont(ofSize: 64, weight: .bold)
                let stackedLines = wrapTitleIntoTwoLines(payload.displayTitle.uppercased(), maxWidth: innerW, font: titleFont, kern: 0.6)
                let titleBaseY = upperTop + 292
                for (i, line) in stackedLines.enumerated() {
                    drawFittedText(
                        line,
                        x: innerX,
                        y: titleBaseY + CGFloat(i) * 70,
                        maxWidth: innerW,
                        font: titleFont,
                        color: colorTextPrimary,
                        kern: 0.6
                    )
                }
                let emulSubY = titleBaseY + CGFloat(stackedLines.count) * 70 + 20
                drawText(
                    "\(baseStock.code) · ISO \(baseStock.iso)",
                    at: CGPoint(x: innerX, y: emulSubY),
                    font: .monospacedSystemFont(ofSize: 14, weight: .regular),
                    color: colorWarmSilver.withAlphaComponent(0.78),
                    kern: 1.5
                )
                let emulType = (baseStock.id == "infra_400") ? "INFRARED" : "PANCHROMATIC"
                drawText(
                    emulType,
                    at: CGPoint(x: innerX, y: emulSubY + 24),
                    font: .monospacedSystemFont(ofSize: 14, weight: .regular),
                    color: colorWarmSilver.withAlphaComponent(0.78),
                    kern: 1.5
                )

                let notesTop = upperTop + sqSide - 152
                drawHairline(cg, from: CGPoint(x: innerX, y: notesTop), to: CGPoint(x: railX + railW, y: notesTop), alpha: 0.10)
                drawText("6×6 SQUARE SPECIMEN", at: CGPoint(x: innerX, y: notesTop + 24), font: .monospacedSystemFont(ofSize: 12.5, weight: .regular), color: UIColor(white: 1.0, alpha: 0.58), kern: 2.0)
                drawText("PURE SILVER-HALIDE EMULSION", at: CGPoint(x: innerX, y: notesTop + 50), font: .monospacedSystemFont(ofSize: 12, weight: .regular), color: UIColor(white: 1.0, alpha: 0.38), kern: 1.8)
                drawText("100% ON-DEVICE DARKROOM", at: CGPoint(x: innerX, y: notesTop + 76), font: .monospacedSystemFont(ofSize: 12, weight: .regular), color: UIColor(white: 1.0, alpha: 0.38), kern: 1.8)
                colorCrimson.setFill()
                cg.fillEllipse(in: CGRect(x: innerX, y: notesTop + 114, width: 8, height: 8))
                drawText("ZERO SHARPENING", at: CGPoint(x: innerX + 18, y: notesTop + 111), font: .monospacedSystemFont(ofSize: 11.5, weight: .regular), color: UIColor(white: 1.0, alpha: 0.46), kern: 2.0)

                let lowerDivY = upperTop + sqSide + 48
                drawTwoColBottomTelemetry(
                    cg: cg,
                    padX: padX,
                    contentW: contentW,
                    dividerY: lowerDivY,
                    padTop: 42,
                    curveHeight: 290,
                    params: params,
                    payload: payload,
                    specRows: specRows
                )

            case .landscape:
                drawHeroTitleRow(
                    title: payload.displayTitle.uppercased(),
                    emulsion: "\(baseStock.code) · ISO \(baseStock.iso)",
                    padX: padX,
                    contentW: contentW,
                    y: brandDividerY + 38
                )
                let photoTop: CGFloat = 292
                let maxPhotoH: CGFloat = 832
                let imgRatio: CGFloat = {
                    guard let p = previewPrint, p.size.height > 0 else { return 1.5 }
                    return max(1.15, p.size.width / p.size.height)
                }()
                let photoH = min(maxPhotoH, (contentW / imgRatio).rounded())
                drawUncroppedPhoto(previewPrint, in: CGRect(x: padX, y: photoTop, width: contentW, height: photoH), cg: cg)

                let lowerDivY = photoTop + photoH + 46
                let availableH = max(320, 1615 - lowerDivY)
                let curveH = min(286, max(210, availableH - 130))
                drawTwoColBottomTelemetry(
                    cg: cg,
                    padX: padX,
                    contentW: contentW,
                    dividerY: lowerDivY,
                    padTop: 38,
                    curveHeight: curveH,
                    params: params,
                    payload: payload,
                    specRows: specRows
                )
            }

            // Fixed Bottom 3-Part Footer (Identical Coordinates Across All 3 Aspect Modes)
            drawFixedFooter(
                cg: cg,
                padX: padX,
                contentW: contentW,
                encoded: encoded,
                scale: scale,
                offsetX: offsetX,
                offsetY: offsetY
            )

            cg.restoreGState()
        }
    }

    private struct SpecRow {
        let key: String
        let value: String
        let subtitle: String
        let isAmber: Bool
    }

    private static func buildSpecRows(payload: PlataRecipePayload, filter: OpticalColorFilter, compact: Bool) -> [SpecRow] {
        let filterSub: String = {
            switch filter {
            case .off: return "无滤镜"
            case .y2:  return compact ? "黄镜" : "黄镜 · 轻压晴空"
            case .o2:  return compact ? "橙镜" : "橙镜 · 压暗天空"
            case .r25: return compact ? "红镜" : "红镜 · 暴风剧照"
            case .g11: return compact ? "绿镜" : "绿镜 · 人像柔肤"
            case .bm:  return compact ? "黑柔" : "黑柔 · 高光晕染"
            case .st:  return compact ? "星芒" : "星芒 · 四芒高光"
            }
        }()
        let toningSub = compact ? payload.resolvedToning.localizedTitle : "\(payload.resolvedToning.localizedTitle)相纸"
        let mountSub: String = {
            switch payload.resolvedMatStyle {
            case .fullBleed:    return "无框满幅"
            case .museumMat:    return "画廊白卡"
            case .filedCarrier: return "手工锉边"
            case .filmStrip:    return "135 齿孔"
            case .obsidianMat:  return "暗房黑卡"
            case .doubleRule:   return "典藏双线"
            case .instantPlate: return "拍立得"
            }
        }()
        return [
            SpecRow(key: "FILTER", value: filter.rawValue, subtitle: filterSub, isAmber: filter != .off),
            SpecRow(key: "CHEMISTRY", value: payload.resolvedChemistry.rawValue, subtitle: "\(payload.resolvedChemistry.shortZh)显影", isAmber: false),
            SpecRow(key: "TONING", value: payload.resolvedToning.rawValue, subtitle: toningSub, isAmber: false),
            SpecRow(key: "MOUNT", value: payload.m, subtitle: mountSub, isAmber: false)
        ]
    }

    private static func drawHeroTitleRow(title: String, emulsion: String, padX: CGFloat, contentW: CGFloat, y: CGFloat) {
        drawFittedText(
            title,
            x: padX,
            y: y,
            maxWidth: contentW - 330,
            font: .systemFont(ofSize: 74, weight: .bold),
            color: colorTextPrimary,
            kern: 0.8
        )
        drawRightAlignedText(
            emulsion,
            rightX: padX + contentW,
            y: y + 52,
            font: .monospacedSystemFont(ofSize: 20, weight: .regular),
            color: colorWarmSilver.withAlphaComponent(0.78),
            kern: 1.8
        )
    }

    private static func drawUncroppedPhoto(_ image: UIImage?, in slot: CGRect, cg: CGContext) {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            UIColor(red: 14.0 / 255.0, green: 15.0 / 255.0, blue: 18.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(slot)
            drawCenteredText(
                "CONTACT PRINT",
                centerX: slot.midX,
                y: slot.midY - 14,
                font: .monospacedSystemFont(ofSize: 22, weight: .medium),
                color: UIColor(white: 1.0, alpha: 0.28),
                kern: 2.5
            )
            return
        }
        let fitScale = min(slot.width / image.size.width, slot.height / image.size.height)
        let drawW = (image.size.width * fitScale).rounded()
        let drawH = (image.size.height * fitScale).rounded()
        let drawRect = CGRect(
            x: (slot.midX - drawW * 0.5).rounded(),
            y: (slot.midY - drawH * 0.5).rounded(),
            width: drawW,
            height: drawH
        )
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: 28), blur: 72, color: UIColor.black.withAlphaComponent(0.58).cgColor)
        UIColor.black.setFill()
        cg.fill(drawRect)
        cg.restoreGState()

        image.draw(in: drawRect)
    }

    private static func drawTwoColBottomTelemetry(
        cg: CGContext,
        padX: CGFloat,
        contentW: CGFloat,
        dividerY: CGFloat,
        padTop: CGFloat,
        curveHeight: CGFloat,
        params: DarkroomRecipeParams,
        payload: PlataRecipePayload,
        specRows: [SpecRow]
    ) {
        drawHairline(cg, from: CGPoint(x: padX, y: dividerY), to: CGPoint(x: padX + contentW, y: dividerY), alpha: 0.12)
        let topY = dividerY + padTop
        let colGap: CGFloat = 56
        let leftW = ((contentW - colGap) * (1.04 / 2.0)).rounded()
        let rightX = padX + leftW + colGap
        let rightW = contentW - leftW - colGap

        drawText(
            "H&D CHARACTERISTIC CURVE · ZONE I – IX",
            at: CGPoint(x: padX, y: topY),
            font: .monospacedSystemFont(ofSize: 13, weight: .regular),
            color: UIColor(white: 1.0, alpha: 0.40),
            kern: 2.2
        )
        let curveW = min(550, leftW - 48)
        drawFramelessHDCurve(
            cg: cg,
            rect: CGRect(x: padX, y: topY + 42, width: curveW, height: curveHeight),
            params: params
        )
        let colHeight = max(curveHeight + 92, 412)
        drawHairline(cg, from: CGPoint(x: padX + leftW, y: topY), to: CGPoint(x: padX + leftW, y: topY + colHeight), alpha: 0.12)

        drawSpecTable(
            cg: cg,
            x: rightX,
            y: topY,
            width: rightW,
            rows: specRows,
            valueFontSize: 23,
            rowGap: 13,
            padBottom: 10
        )
        drawTelemetryGrid(
            cg: cg,
            x: rightX,
            y: topY + 218,
            width: rightW,
            payload: payload,
            gaugeWidth: 198,
            colGap: 28,
            rowGap: 18
        )
    }

    private static func drawFramelessHDCurve(cg: CGContext, rect: CGRect, params: DarkroomRecipeParams) {
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.08).cgColor)
        cg.setLineWidth(1.0)
        for col in 0...8 {
            let x = rect.minX + rect.width * CGFloat(col) / 8.0
            cg.move(to: CGPoint(x: x, y: rect.minY))
            cg.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        for row in 0...4 {
            let y = rect.minY + rect.height * CGFloat(row) / 4.0
            cg.move(to: CGPoint(x: rect.minX, y: y))
            cg.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        cg.strokePath()

        let steps = 64

        cg.saveGState()
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.24).cgColor)
        cg.setLineWidth(1.8)
        cg.setLineDash(phase: 0, lengths: [7, 7])
        let refParams = DarkroomRecipeParams.neutralDigitalReference
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let ev = -4.0 + t * 8.0
            let yVal = SensitometryMath.evalHDCurve(linearExposure: 0.18 * pow(2.0, ev), params: refParams)
            let pt = CGPoint(x: rect.minX + CGFloat(t) * rect.width, y: rect.maxY - CGFloat(yVal) * rect.height)
            if i == 0 { cg.move(to: pt) } else { cg.addLine(to: pt) }
        }
        cg.strokePath()
        cg.restoreGState()

        cg.saveGState()
        cg.setStrokeColor(colorCurveSilver.cgColor)
        cg.setLineWidth(3.6)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let ev = -4.0 + t * 8.0
            let yVal = SensitometryMath.evalHDCurve(linearExposure: 0.18 * pow(2.0, ev), params: params)
            let pt = CGPoint(x: rect.minX + CGFloat(t) * rect.width, y: rect.maxY - CGFloat(yVal) * rect.height)
            if i == 0 { cg.move(to: pt) } else { cg.addLine(to: pt) }
        }
        cg.strokePath()

        let zvY = SensitometryMath.evalHDCurve(linearExposure: 0.18, params: params)
        let zvPt = CGPoint(x: rect.midX, y: rect.maxY - CGFloat(zvY) * rect.height)
        let dotR: CGFloat = 6.5
        let dotRect = CGRect(x: zvPt.x - dotR, y: zvPt.y - dotR, width: dotR * 2, height: dotR * 2)
        colorCrimson.setFill()
        cg.fillEllipse(in: dotRect)
        cg.setStrokeColor(UIColor(red: 17.0 / 255.0, green: 18.0 / 255.0, blue: 21.0 / 255.0, alpha: 1.0).cgColor)
        cg.setLineWidth(2.0)
        cg.strokeEllipse(in: dotRect)
        cg.restoreGState()

        let labels = ["I", "III", "V", "VII", "IX"]
        for (idx, lbl) in labels.enumerated() {
            let cx = rect.minX + rect.width * CGFloat(idx) / 4.0
            let col = (idx == 2)
                ? UIColor(red: 224.0 / 255.0, green: 68.0 / 255.0, blue: 76.0 / 255.0, alpha: 1.0)
                : UIColor(white: 1.0, alpha: 0.42)
            drawCenteredText(
                lbl,
                centerX: cx,
                y: rect.maxY + 14,
                font: .monospacedSystemFont(ofSize: 15, weight: idx == 2 ? .bold : .regular),
                color: col,
                kern: 0.4
            )
        }
    }

    private static func drawSpecTable(
        cg: CGContext,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        rows: [SpecRow],
        valueFontSize: CGFloat,
        rowGap: CGFloat,
        padBottom: CGFloat
    ) {
        var curY = y
        let rowH: CGFloat = valueFontSize + 6
        for row in rows {
            drawText(
                row.key,
                at: CGPoint(x: x, y: curY + (valueFontSize - 14) * 0.55),
                font: .monospacedSystemFont(ofSize: 14, weight: .regular),
                color: UIColor(white: 1.0, alpha: 0.42),
                kern: 1.8
            )
            let valColor = row.isAmber ? colorAmber : colorTextBody
            let valAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: valueFontSize, weight: .semibold),
                .foregroundColor: valColor
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 14.5, weight: .regular),
                .foregroundColor: UIColor(white: 1.0, alpha: 0.50)
            ]
            let combined = NSMutableAttributedString(string: row.value, attributes: valAttrs)
            combined.append(NSAttributedString(string: "  \(row.subtitle)", attributes: subAttrs))
            let sz = combined.size()
            combined.draw(at: CGPoint(x: x + width - sz.width, y: curY))

            let lineY = curY + rowH + padBottom * 0.5
            drawHairline(cg, from: CGPoint(x: x, y: lineY), to: CGPoint(x: x + width, y: lineY), alpha: 0.08)
            curY = lineY + rowGap
        }
    }

    private static func drawTelemetryGrid(
        cg: CGContext,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        payload: PlataRecipePayload,
        gaugeWidth: CGFloat,
        colGap: CGFloat,
        rowGap: CGFloat
    ) {
        let colW = (width - colGap) * 0.5
        let items: [(String, Float)] = [
            ("HIGHLIGHTS", payload.h),
            ("SHADOWS", payload.s),
            ("GRADE", payload.g),
            ("GRAIN", payload.r)
        ]
        for (idx, item) in items.enumerated() {
            let col = idx % 2
            let row = idx / 2
            let cx = x + CGFloat(col) * (colW + colGap)
            let cy = y + CGFloat(row) * (88 + rowGap)
            drawText(
                item.0,
                at: CGPoint(x: cx, y: cy),
                font: .monospacedSystemFont(ofSize: 13, weight: .regular),
                color: UIColor(white: 1.0, alpha: 0.42),
                kern: 1.8
            )
            drawText(
                String(format: "%+.1f", item.1),
                at: CGPoint(x: cx, y: cy + 20),
                font: .monospacedSystemFont(ofSize: 38, weight: .bold),
                color: colorWarmSilver,
                kern: 0.4
            )
            drawMiniTickGauge(
                cg: cg,
                x: cx,
                y: cy + 68,
                width: min(gaugeWidth, colW),
                height: 18,
                value: item.1
            )
        }
    }

    private static func drawMiniTickGauge(cg: CGContext, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, value: Float) {
        let midY = y + height * 0.5
        let midX = x + width * 0.5
        let halfSpan = width * 0.44

        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.18).cgColor)
        cg.setLineWidth(1.0)
        cg.move(to: CGPoint(x: x + width * 0.06, y: midY))
        cg.addLine(to: CGPoint(x: x + width * 0.94, y: midY))
        cg.strokePath()

        for i in -5...5 {
            let tx = midX + (CGFloat(i) / 5.0) * halfSpan
            let halfH: CGFloat = (i % 5 == 0) ? 4.0 : 2.5
            cg.setStrokeColor(i == 0 ? colorCrimson.cgColor : UIColor(white: 1.0, alpha: 0.34).cgColor)
            cg.setLineWidth(i == 0 ? 1.6 : 1.0)
            cg.move(to: CGPoint(x: tx, y: midY - halfH))
            cg.addLine(to: CGPoint(x: tx, y: midY + halfH))
            cg.strokePath()
        }

        let pct = CGFloat(min(max(value / 5.0, -1.0), 1.0))
        let px = midX + pct * halfSpan
        let indR: CGFloat = 4.2
        colorWarmSilver.setFill()
        cg.fillEllipse(in: CGRect(x: px - indR, y: midY - indR, width: indR * 2, height: indR * 2))
    }

    private static func drawFixedFooter(
        cg: CGContext,
        padX: CGFloat,
        contentW: CGFloat,
        encoded: Ag47R2Codec.EncodedPacket,
        scale: CGFloat,
        offsetX: CGFloat,
        offsetY: CGFloat
    ) {
        let bandY: CGFloat = 1643
        let bandH: CGFloat = 44
        let stripY: CGFloat = 1721
        let colophonY: CGFloat = 1811

        drawHairline(cg, from: CGPoint(x: padX, y: bandY), to: CGPoint(x: padX + contentW, y: bandY), alpha: 0.12)
        drawHairline(cg, from: CGPoint(x: padX, y: bandY + bandH), to: CGPoint(x: padX + contentW, y: bandY + bandH), alpha: 0.12)

        let textY = bandY + 14.5
        let markY = bandY + 13.0
        let markColor = colorCrimson.withAlphaComponent(0.82)
        let sideColor = UIColor(white: 1.0, alpha: 0.42)

        drawText("+", at: CGPoint(x: padX + 2, y: markY), font: .monospacedSystemFont(ofSize: 14, weight: .bold), color: markColor, kern: 0)
        drawText("ELEMENT 47 · SILVER", at: CGPoint(x: padX + 24, y: textY), font: .monospacedSystemFont(ofSize: 12, weight: .regular), color: sideColor, kern: 2.3)

        drawCenteredText(
            "A QUIET NOD TO FILM",
            centerX: padX + contentW * 0.5,
            y: textY,
            font: .monospacedSystemFont(ofSize: 12, weight: .regular),
            color: colorWarmSilver.withAlphaComponent(0.52),
            kern: 2.6
        )

        let rightPlusX = padX + contentW - 11
        drawText("+", at: CGPoint(x: rightPlusX, y: markY), font: .monospacedSystemFont(ofSize: 14, weight: .bold), color: markColor, kern: 0)
        drawRightAlignedText(
            "IMPORT IN Ag47",
            rightX: rightPlusX - 14,
            y: textY,
            font: .monospacedSystemFont(ofSize: 12, weight: .regular),
            color: sideColor,
            kern: 2.3
        )

        drawBareTritoneStrip(
            cg: cg,
            x0: padX,
            y0: stripY,
            width: contentW,
            height: 64,
            row0: encoded.row0,
            row1: encoded.row1,
            scale: scale,
            offsetX: offsetX,
            offsetY: offsetY
        )

        drawText(
            encoded.batchCode,
            at: CGPoint(x: padX, y: colophonY),
            font: .monospacedSystemFont(ofSize: 16, weight: .regular),
            color: colorWarmSilver.withAlphaComponent(0.70),
            kern: 1.9
        )
        drawRightAlignedText(
            "OFFLINE RECIPE · ZERO WATERMARK",
            rightX: padX + contentW,
            y: colophonY + 1,
            font: .monospacedSystemFont(ofSize: 15, weight: .regular),
            color: UIColor(white: 1.0, alpha: 0.36),
            kern: 2.0
        )
    }

    private static func drawBareTritoneStrip(
        cg: CGContext,
        x0: CGFloat,
        y0: CGFloat,
        width: CGFloat,
        height: CGFloat,
        row0: [UInt8],
        row1: [UInt8],
        scale: CGFloat,
        offsetX: CGFloat,
        offsetY: CGFloat
    ) {
        let toneColors: [UIColor] = [
            UIColor(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 26.0 / 255.0, alpha: 1.0),
            UIColor(red: 124.0 / 255.0, green: 128.0 / 255.0, blue: 136.0 / 255.0, alpha: 1.0),
            UIColor(red: 244.0 / 255.0, green: 241.0 / 255.0, blue: 234.0 / 255.0, alpha: 1.0)
        ]

        func snapRect(_ r: CGRect) -> CGRect {
            let px0 = (offsetX + r.minX * scale).rounded()
            let py0 = (offsetY + r.minY * scale).rounded()
            let px1 = (offsetX + r.maxX * scale).rounded()
            let py1 = (offsetY + r.maxY * scale).rounded()
            return CGRect(
                x: (px0 - offsetX) / scale,
                y: (py0 - offsetY) / scale,
                width: max(1.0 / scale, (px1 - px0) / scale),
                height: max(1.0 / scale, (py1 - py0) / scale)
            )
        }

        let pilotX: CGFloat = 12
        let anchorW: CGFloat = 18
        let anchorGap: CGFloat = 16
        let anchorLeftX: CGFloat = 34
        let gridX0 = anchorLeftX + anchorW + anchorGap
        let gridX1 = width - anchorLeftX - anchorW - anchorGap
        let gridW = gridX1 - gridX0

        let cols = 41
        let gapX: CGFloat = 4.8
        let gapY: CGFloat = 6.0
        let cellW = (gridW - gapX * CGFloat(cols - 1)) / CGFloat(cols)
        let coreH: CGFloat = 46.0
        let barTop = height - coreH - 4.0
        let cellH = (coreH - gapY) / 2.0

        for c in 0...cols {
            var tx = gridX0 + CGFloat(c) * (cellW + gapX) - gapX * 0.5
            if c == 0 { tx = gridX0 }
            else if c == cols { tx = gridX1 }
            let th: CGFloat = (c % 5 == 0) ? 8.0 : 4.0
            let op: CGFloat = (c % 5 == 0) ? 0.55 : 0.22
            cg.setStrokeColor(colorWarmSilver.withAlphaComponent(op).cgColor)
            cg.setLineWidth(1.1)
            cg.move(to: CGPoint(x: x0 + tx, y: y0 + barTop - 6.0 - th))
            cg.addLine(to: CGPoint(x: x0 + tx, y: y0 + barTop - 6.0))
            cg.strokePath()
        }

        let segGap: CGFloat = 2.0
        let segH = (coreH - segGap * 2.0) / 3.0
        let anchorConfigs: [(CGFloat, [Int])] = [
            (anchorLeftX, [0, 1, 2]),
            (width - anchorLeftX - anchorW, [2, 1, 0])
        ]
        for (ax, order) in anchorConfigs {
            for (i, tone) in order.enumerated() {
                let sy = barTop + CGFloat(i) * (segH + segGap)
                let rect = snapRect(CGRect(x: x0 + ax, y: y0 + sy, width: anchorW, height: segH))
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 1.8)
                toneColors[tone].setFill()
                path.fill()
                if tone == 0 {
                    UIColor(white: 1.0, alpha: 0.28).setStroke()
                    path.lineWidth = 0.9
                    path.stroke()
                }
            }
        }

        drawHairline(cg, from: CGPoint(x: x0 + gridX0 - anchorGap * 0.5, y: y0 + barTop), to: CGPoint(x: x0 + gridX0 - anchorGap * 0.5, y: y0 + barTop + coreH), alpha: 0.14)
        drawHairline(cg, from: CGPoint(x: x0 + gridX1 + anchorGap * 0.5, y: y0 + barTop), to: CGPoint(x: x0 + gridX1 + anchorGap * 0.5, y: y0 + barTop + coreH), alpha: 0.14)

        let rowsData = [row0, row1]
        for r in 0..<2 {
            let cy = barTop + CGFloat(r) * (cellH + gapY)
            for c in 0..<cols {
                let tone = Int(rowsData[r][c])
                let cx = gridX0 + CGFloat(c) * (cellW + gapX)
                let rect = snapRect(CGRect(x: x0 + cx, y: y0 + cy, width: cellW, height: cellH))
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 2.2)
                toneColors[tone].setFill()
                path.fill()
                if tone == 0 {
                    UIColor(white: 1.0, alpha: 0.20).setStroke()
                    path.lineWidth = 0.9
                    path.stroke()
                }
            }
        }

        let midY = y0 + barTop + coreH * 0.5
        for px in [x0 + pilotX, x0 + width - pilotX] {
            let innerR: CGFloat = 5.0
            let outerR: CGFloat = 9.5
            colorCrimson.setFill()
            cg.fillEllipse(in: CGRect(x: px - innerR, y: midY - innerR, width: innerR * 2, height: innerR * 2))
            cg.setStrokeColor(colorCrimson.withAlphaComponent(0.48).cgColor)
            cg.setLineWidth(1.2)
            cg.strokeEllipse(in: CGRect(x: px - outerR, y: midY - outerR, width: outerR * 2, height: outerR * 2))
        }
    }

    private static func splitTitleIntoTwoLines(_ title: String) -> [String] {
        let parts = title.split(separator: " ").map(String.init)
        if parts.count >= 2 {
            let mid = max(1, parts.count / 2)
            return [parts[..<mid].joined(separator: " "), parts[mid...].joined(separator: " ")]
        }
        if title.count > 8 {
            let splitIdx = title.index(title.startIndex, offsetBy: (title.count + 1) / 2)
            return [String(title[..<splitIdx]), String(title[splitIdx...])]
        }
        return [title]
    }

    private static func drawHairline(_ cg: CGContext, from p0: CGPoint, to p1: CGPoint, alpha: CGFloat) {
        cg.setStrokeColor(UIColor(white: 1.0, alpha: alpha).cgColor)
        cg.setLineWidth(1.0)
        cg.move(to: p0)
        cg.addLine(to: p1)
        cg.strokePath()
    }

    private static func drawText(_ string: String, at point: CGPoint, font: UIFont, color: UIColor, kern: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .kern: kern
        ]
        (string as NSString).draw(at: point, withAttributes: attrs)
    }

    private static func wrapTitleIntoTwoLines(_ title: String, maxWidth: CGFloat, font: UIFont, kern: CGFloat) -> [String] {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
        func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: attrs).width }
        if width(title) <= maxWidth / 0.55 {
            return [title]
        }
        let words = title.split(separator: " ").map(String.init)
        var bestLine1 = ""
        var bestLine2 = ""
        var bestMaxW = CGFloat.greatestFiniteMagnitude
        if words.count >= 2 {
            for split in 1..<words.count {
                let l1 = words[..<split].joined(separator: " ")
                let l2 = words[split...].joined(separator: " ")
                let m = max(width(l1), width(l2))
                if m < bestMaxW {
                    bestMaxW = m
                    bestLine1 = l1
                    bestLine2 = l2
                }
            }
        }
        let chars = Array(title)
        if chars.count >= 2 && bestMaxW > maxWidth / 0.55 {
            for idx in 1..<chars.count {
                let l1 = String(chars[..<idx]).trimmingCharacters(in: .whitespaces)
                let l2 = String(chars[idx...]).trimmingCharacters(in: .whitespaces)
                guard !l1.isEmpty, !l2.isEmpty else { continue }
                let m = max(width(l1), width(l2))
                if m < bestMaxW {
                    bestMaxW = m
                    bestLine1 = l1
                    bestLine2 = l2
                }
            }
        }
        return (!bestLine1.isEmpty && !bestLine2.isEmpty) ? [bestLine1, bestLine2] : [title]
    }

    private static func drawFittedText(_ string: String, x: CGFloat, y: CGFloat, maxWidth: CGFloat, font: UIFont, color: UIColor, kern: CGFloat) {
        var curFont = font
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: curFont, .foregroundColor: color, .kern: kern, .paragraphStyle: style]
        var sz = (string as NSString).size(withAttributes: attrs)
        if sz.width > maxWidth && sz.width > 1 {
            let ratio = max(0.48, maxWidth / sz.width)
            curFont = UIFont(descriptor: font.fontDescriptor, size: (font.pointSize * ratio).rounded(.down))
            attrs[.font] = curFont
            sz = (string as NSString).size(withAttributes: attrs)
        }
        let dy = (font.pointSize - curFont.pointSize) * 0.45
        if sz.width > maxWidth {
            let rect = CGRect(x: x, y: y + dy, width: maxWidth, height: curFont.lineHeight * 1.15)
            (string as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs, context: nil)
        } else {
            (string as NSString).draw(at: CGPoint(x: x, y: y + dy), withAttributes: attrs)
        }
    }

    private static func drawRightAlignedText(_ string: String, rightX: CGFloat, y: CGFloat, font: UIFont, color: UIColor, kern: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: kern]
        let sz = (string as NSString).size(withAttributes: attrs)
        (string as NSString).draw(at: CGPoint(x: rightX - sz.width, y: y), withAttributes: attrs)
    }

    private static func drawCenteredText(_ string: String, centerX: CGFloat, y: CGFloat, font: UIFont, color: UIColor, kern: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: kern]
        let sz = (string as NSString).size(withAttributes: attrs)
        (string as NSString).draw(at: CGPoint(x: centerX - sz.width * 0.5, y: y), withAttributes: attrs)
    }
}
