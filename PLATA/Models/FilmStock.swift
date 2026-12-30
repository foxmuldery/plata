import Foundation
import SwiftUI

/// Physical optical glass contrast filters mounted in front of a monochrome lens.
/// Multiplied with each emulsion's spectral sensitivity in linear RGB space BEFORE
/// grayscale luminance conversion, preserving true subtractive color-to-tone separation.
enum OpticalColorFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case off = "OFF"
    case y2  = "Y2"
    case o2  = "O2"
    case r25 = "R25"
    case g11 = "G11"
    case bm  = "BM"
    case st  = "ST"

    var id: String { rawValue }

    /// Symmetrical 7-plate camera barrel dial order: Left (ST · BM · G11) | Center (UV/OFF) | Right (Y2 · O2 · R25).
    static let dialOrder: [OpticalColorFilter] = [.st, .bm, .g11, .off, .y2, .o2, .r25]

    var isBlackMist: Bool { self == .bm }
    var isStarFilter: Bool { self == .st }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? "OFF"
        self = OpticalColorFilter(rawValue: raw) ?? .off
    }

    var localizedTitle: String {
        switch self {
        case .off: return PlataL10n.translate("无滤镜")
        case .y2:  return PlataL10n.translate("Y2 黄镜")
        case .o2:  return PlataL10n.translate("O2 橙镜")
        case .r25: return PlataL10n.translate("R25 红镜")
        case .g11: return PlataL10n.translate("G11 绿镜")
        case .bm:  return PlataL10n.translate("BM 黑柔")
        case .st:  return PlataL10n.translate("ST 星芒")
        }
    }

    /// Physical linear RGB optical glass transmission vector (fR, fG, fB).
    /// Multiplied channel-wise with the emulsion's spectral sensitivity vector
    /// and normalized with a soft physical gain ceiling.
    var linearTransmission: SIMD3<Float> {
        switch self {
        case .off: return SIMD3<Float>(1.00, 1.00, 1.00)  // Full visible transmission (UV cut <400nm)
        case .y2:  return SIMD3<Float>(0.88, 0.84, 0.08)  // Sharp long-pass 492nm 50% knee (~1 EV factor)
        case .o2:  return SIMD3<Float>(0.88, 0.36, 0.005) // Long-pass 555nm 50% knee (~2 EV factor)
        case .r25: return SIMD3<Float>(0.62, 0.02, 0.000) // Deep red long-pass 600nm 50% knee (~3 EV factor)
        case .g11: return SIMD3<Float>(0.16, 0.58, 0.10)  // 532nm bandpass portrait & foliage filter (~2 EV factor)
        case .bm:  return SIMD3<Float>(1.00, 1.00, 1.00)  // Black Mist 1 optical diffusion glass (color-neutral)
        case .st:  return SIMD3<Float>(1.00, 1.00, 1.00)  // 4-Point Cross-Screen diffraction star glass (color-neutral)
        }
    }

    /// Nominal normalized effective channel weights against standard panchromatic emulsion (STREET 400).
    var channelWeights: SIMD3<Float> {
        let base = SIMD3<Float>(0.21, 0.38, 0.41)
        let raw = base * linearTransmission
        let sum = max(raw.x + raw.y + raw.z, 1e-5)
        return raw / sum
    }

    /// Row index in the 384x320 81-wavelength spectral chromaticity atlas (0..4; 5 flags Pass 3 4-point Cross-Screen Star shader).
    var spectralRowIndex: Int {
        switch self {
        case .off, .bm: return 0
        case .y2:       return 1
        case .o2:       return 2
        case .r25:      return 3
        case .g11:      return 4
        case .st:       return 5
        }
    }

    var glassColor: Color {
        switch self {
        case .off: return Color(red: 0.14, green: 0.15, blue: 0.17)
        case .y2:  return Color(red: 0.88, green: 0.72, blue: 0.14)
        case .o2:  return Color(red: 0.86, green: 0.45, blue: 0.12)
        case .r25: return Color(red: 0.78, green: 0.15, blue: 0.15)
        case .g11: return Color(red: 0.16, green: 0.56, blue: 0.28)
        case .bm:  return Color(red: 0.62, green: 0.64, blue: 0.68)
        case .st:  return Color(red: 0.86, green: 0.90, blue: 0.98)
        }
    }

    var shortNameZh: String {
        switch self {
        case .off: return PlataL10n.translate("无滤镜")
        case .y2:  return PlataL10n.translate("黄镜")
        case .o2:  return PlataL10n.translate("橙镜")
        case .r25: return PlataL10n.translate("红镜")
        case .g11: return PlataL10n.translate("绿镜")
        case .bm:  return PlataL10n.translate("黑柔")
        case .st:  return PlataL10n.translate("星芒")
        }
    }

    var opticalSpecBadge: String {
        switch self {
        case .off: return "UV 400nm"
        case .y2:  return PlataL10n.translate("492nm 长通")
        case .o2:  return PlataL10n.translate("555nm 长通")
        case .r25: return PlataL10n.translate("600nm 长通")
        case .g11: return PlataL10n.translate("532nm 带通")
        case .bm:  return PlataL10n.translate("1/4 黑柔漫射")
        case .st:  return PlataL10n.translate("4线十字衍射")
        }
    }

    var filterFactorLabel: String {
        switch self {
        case .off, .bm, .st: return "0 EV"
        case .y2:            return "+1 EV"
        case .o2, .g11:      return "+2 EV"
        case .r25:           return "+3 EV"
        }
    }

    var prefersNightSample: Bool {
        self == .bm || self == .st
    }

    /// Concise photography-style effect mood phrase displayed under the Standing Filter Disc Shelf.
    var moodTaglineZh: String {
        switch self {
        case .off: return PlataL10n.translate("原色本底 · 自然灰阶")
        case .y2:  return PlataL10n.translate("轻压蓝天 · 街拍常挂")
        case .o2:  return PlataL10n.translate("立体云层 · 砖石肌理")
        case .r25: return PlataL10n.translate("暴风暗天 · 高反差人像")
        case .g11: return PlataL10n.translate("细腻肤质 · 葱郁枝叶")
        case .bm:  return PlataL10n.translate("电影光晕 · 柔焦暗部")
        case .st:  return PlataL10n.translate("夜景星芒 · 霓虹十字")
        }
    }

    var opticalSummaryZh: String {
        switch self {
        case .off: return PlataL10n.translate("全可见光谱直通，忠实呈现当前胶卷原始影调与银盐颗粒")
        case .y2:  return PlataL10n.translate("轻压蓝天凸显白云、轻微削减远景薄雾，日常街拍最百搭的常挂滤镜")
        case .o2:  return PlataL10n.translate("显著压暗蓝天并强化云层与砖石肌理，同时柔化人像肤色瑕疵")
        case .r25: return PlataL10n.translate("强力滤除蓝绿光：天空压至暴风墨黑、建筑反差凌厉，暖肤红唇亮如瓷白")
        case .g11: return PlataL10n.translate("532nm 绿带通：提亮绿叶草地层次，同时压深唇色、雕琢细腻人像立体感")
        case .bm:  return PlataL10n.translate("微粒光学漫射：在高光与灯源边缘柔化出电影感辉光，暗部黑位依然扎实")
        case .st:  return PlataL10n.translate("精密十字刻槽光学玻璃：夜景路灯、霓虹与水面反光点自然绽放四芒星光")
        }
    }

    /// 3 concise tone-response impact chips (`(label, delta)` where -2..+2 indicates darken/neutral/brighten).
    var toneImpactTags: [(label: String, delta: Int)] {
        switch self {
        case .off: return [(PlataL10n.translate("蓝天"), 0), (PlataL10n.translate("肤色"), 0), (PlataL10n.translate("绿叶"), 0)]
        case .y2:  return [(PlataL10n.translate("蓝天"), -1), (PlataL10n.translate("暖肤"), 1), (PlataL10n.translate("薄雾"), -1)]
        case .o2:  return [(PlataL10n.translate("蓝天"), -2), (PlataL10n.translate("砖石/云层"), 2), (PlataL10n.translate("暖肤"), 1)]
        case .r25: return [(PlataL10n.translate("蓝天"), -2), (PlataL10n.translate("红唇/暖肤"), 2), (PlataL10n.translate("绿叶"), -1)]
        case .g11: return [(PlataL10n.translate("绿叶"), 2), (PlataL10n.translate("人像立体"), 1), (PlataL10n.translate("红唇"), -1)]
        case .bm:  return [(PlataL10n.translate("高光辉光"), 2), (PlataL10n.translate("肤质柔化"), 1), (PlataL10n.translate("暗部黑位"), 0)]
        case .st:  return [(PlataL10n.translate("点光源星芒"), 2), (PlataL10n.translate("夜景氛围"), 2), (PlataL10n.translate("影调反差"), 0)]
        }
    }
}

/// Classic darkroom silver-gelatin paper toning options modeled via CIE D65
/// luminance-preserving 3-zone linear sRGB multipliers (shadows / midtones / paper base).
enum PaperToning: String, CaseIterable, Identifiable, Codable, Sendable {
    case silver   = "SILVER"
    case selenium = "SELENIUM"
    case warm     = "WARM"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .silver:   return PlataL10n.translate("纯银")
        case .selenium: return PlataL10n.translate("硒调")
        case .warm:     return PlataL10n.translate("暖调")
        }
    }

    /// Shadow-zone (L* ~ 16–20) luminance-preserving linear sRGB multiplier (mR, mG, mB).
    var toneShadow: SIMD3<Float> {
        switch self {
        case .silver:   return SIMD3<Float>(0.995, 1.000, 1.011)
        case .selenium: return SIMD3<Float>(1.102, 0.956, 1.133) // Restrained cool plum-eggplant deep silver blacks
        case .warm:     return SIMD3<Float>(1.234, 0.957, 0.736) // Rich chlorobromide charcoal brown
        }
    }

    /// Midtone-zone (L* ~ 50) luminance-preserving linear sRGB multiplier (mR, mG, mB).
    var toneMid: SIMD3<Float> {
        switch self {
        case .silver:   return SIMD3<Float>(0.998, 1.000, 1.012)
        case .selenium: return SIMD3<Float>(1.004, 0.995, 1.035) // Clean cool-neutral mid silver
        case .warm:     return SIMD3<Float>(1.096, 0.984, 0.872) // Subtle warm silver-brown
        }
    }

    /// Highlight paper-base (L* ~ 96) luminance-preserving linear sRGB multiplier (mR, mG, mB).
    var toneHigh: SIMD3<Float> {
        switch self {
        case .silver:   return SIMD3<Float>(0.999, 0.998, 1.022) // Crisp bright baryta fiber base
        case .selenium: return SIMD3<Float>(1.001, 0.998, 1.024) // Untouched pure highlight paper base
        case .warm:     return SIMD3<Float>(1.040, 0.994, 0.944) // OBA-free creamy museum baryta base (Δb* 3–6)
        }
    }

    /// Selenium chemical Dmax shadow density boost (reacts with thickest silver layers y < 0.45 first).
    var seleniumDmaxBoost: Float {
        switch self {
        case .silver:   return 0.0
        case .selenium: return 0.10
        case .warm:     return 0.0
        }
    }
}

/// Darkroom 4-blade steel easel aspect ratios & print borders.
enum EaselFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case threeFour  = "3:4"
    case twoThree   = "2:3"
    case fourThree  = "4:3"
    case threeTwo   = "3:2"
    case square     = "1:1"
    case cinemaWide = "16:9"

    var id: String { rawValue }

    var ratio: CGFloat {
        switch self {
        case .threeFour:  return 3.0 / 4.0
        case .twoThree:   return 2.0 / 3.0
        case .fourThree:  return 4.0 / 3.0
        case .threeTwo:   return 3.0 / 2.0
        case .square:     return 1.0
        case .cinemaWide: return 16.0 / 9.0
        }
    }

    func next() -> EaselFormat {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }

    /// Flips portrait-native formats (`3:4 -> 4:3`, `2:3 -> 3:2`) when framing or capturing in
    /// landscape so horizontal framing never gets center-cropped into a vertical strip.
    func orientedForLandscape(_ isLandscape: Bool) -> EaselFormat {
        guard isLandscape else { return self }
        switch self {
        case .threeFour: return .fourThree
        case .twoThree:  return .threeTwo
        default:         return self
        }
    }

    /// Selects the closest standard easel aspect ratio to a loaded image's natural dimensions.
    static func closestToDimensions(width: CGFloat, height: CGFloat) -> EaselFormat {
        guard width > 0, height > 0 else { return .threeFour }
        let src = Double(width / height)
        return Self.allCases.min(by: {
            abs(log(src / Double($0.ratio))) < abs(log(src / Double($1.ratio)))
        }) ?? .threeFour
    }

    /// Aligns portrait/landscape pair (`3:4 <-> 4:3`, `2:3 <-> 3:2`) to match a loaded negative's natural orientation.
    func orientedForDimensions(width: CGFloat, height: CGFloat) -> EaselFormat {
        if width > height {
            switch self {
            case .threeFour: return .fourThree
            case .twoThree:  return .threeTwo
            default:         return self
            }
        } else if height > width {
            switch self {
            case .fourThree: return .threeFour
            case .threeTwo:  return .twoThree
            default:         return self
            }
        }
        return self
    }

    /// Cycles formats cleanly without repeating equivalent landscape labels in landscape UI.
    /// Stores canonical portrait-paired bases (`.threeFour`, `.twoThree`, `.square`, `.cinemaWide`)
    /// so `orientedForLandscape(true)` shows `4:3`/`3:2` in landscape and automatically returns to
    /// portrait `3:4`/`2:3` when rotating back to portrait.
    func next(isLandscape: Bool) -> EaselFormat {
        guard isLandscape else { return next() }
        let canonicalCycle: [EaselFormat] = [.threeFour, .twoThree, .square, .cinemaWide]
        let canonical: EaselFormat
        switch self {
        case .fourThree: canonical = .threeFour
        case .threeTwo:  canonical = .twoThree
        default:         canonical = self
        }
        if let idx = canonicalCycle.firstIndex(of: canonical) {
            return canonicalCycle[(idx + 1) % canonicalCycle.count]
        }
        return .threeFour
    }
}

/// Rangefinder optical bright-line frameline focal lengths (full-frame negative always stored).
enum FramelineFocal: String, CaseIterable, Identifiable, Codable, Sendable {
    case mm28 = "28mm"
    case mm35 = "35mm"
    case mm50 = "50mm"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .mm28: return "28"
        case .mm35: return "35"
        case .mm50: return "50"
        }
    }

    /// Relative linear frame size inside the native 28mm wide-angle sensor field.
    var frameScale: CGFloat {
        switch self {
        case .mm28: return 1.00
        case .mm35: return 0.80
        case .mm50: return 0.56
        }
    }

    func next() -> FramelineFocal {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// True physical Shutter Speed Priority (Tv) dial stops for monochrome still & motion-blur photography.
enum ShutterSpeedMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case s1_1000 = "1/1000"
    case s1_250  = "1/250"
    case auto    = "A"
    case s1_15   = "1/15"
    case s1_4    = "1/4"

    var id: String { rawValue }
    var shortLabel: String { rawValue }

    /// Target hardware exposure duration in seconds (`nil` = continuous Auto Exposure `A`).
    var targetDurationSeconds: Double? {
        switch self {
        case .s1_1000: return 1.0 / 1000.0
        case .s1_250:  return 1.0 / 250.0
        case .auto:    return nil
        case .s1_15:   return 1.0 / 15.0
        case .s1_4:    return 0.25
        }
    }

    var isMotionBlurStop: Bool {
        self == .s1_15 || self == .s1_4
    }

    /// Number of linear frames to temporally blend when bright daylight exceeds hardware min-ISO headroom (Virtual ND).
    var virtualNDFrameCount: Int {
        switch self {
        case .s1_15: return 4
        case .s1_4:  return 7
        default:     return 1
        }
    }

    var localizedTitle: String {
        switch self {
        case .s1_1000: return PlataL10n.translate("1/1000s · 极速凝固")
        case .s1_250:  return PlataL10n.translate("1/250s · 精细街拍")
        case .auto:    return PlataL10n.translate("A · 自动快门")
        case .s1_15:   return PlataL10n.translate("1/15s · 动态拖影")
        case .s1_4:    return PlataL10n.translate("1/4s · 慢门流光")
        }
    }
}

/// Dual focal-length wheel preset selectable in Body Settings (i).
enum FocalLengthMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case classic = "CLASSIC"
    case native  = "NATIVE"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .classic: return PlataL10n.translate("常用焦段")
        case .native:  return PlataL10n.translate("原生焦段")
        }
    }

    var localizedTitle: String {
        switch self {
        case .classic: return PlataL10n.translate("经典常用焦段（自动就近切换本机物理镜头并精准等效）")
        case .native:  return PlataL10n.translate("本机原生光学焦段（仅显示真实物理镜头，100% 零裁切）")
        }
    }
}

/// A single resolved focal stop on the adaptive multi-camera lens barrel wheel.
struct AdaptiveFocalStop: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let mm: Int
    /// Target `videoZoomFactor` on the active virtual/physical AVCaptureDevice.
    let zoomFactor: CGFloat
    /// Short physical lens tag e.g. "0.5×", "1×", "2×", "3×", "5×".
    let lensTag: String
    let isNativeOptical: Bool

    var shortLabel: String { "\(mm)" }
    var fullLabel: String { "\(mm)mm" }
}

/// Hardware-locked capture pipeline tier determined strictly by physical device RAM (zero manual user switches).
enum HardwarePipelineTier: String, Sendable {
    /// <= 4.5 GB RAM (iPhone XS / XS Max / XR / 11 / 12 / 13 / SE): hardcoded fast OPTICAL pipeline (~0.85s, zero Jetsam OOM).
    case highSpeedOptical = "OPTICAL-LOCKED"
    /// >= 6 GB RAM (iPhone 12 Pro / 13 Pro / 14–17): intelligent RAW single-shot + automatic burst/thermal/memory OPTICAL fallback.
    case flagshipAdaptive = "FLAGSHIP-SMART"

    static var current: HardwarePipelineTier {
        ProcessInfo.processInfo.physicalMemory <= 4_800_000_000 ? .highSpeedOptical : .flagshipAdaptive
    }

    var localizedSummary: String {
        switch self {
        case .highSpeedOptical:
            return PlataL10n.translate("高速光学管线（按本机内存自动锁定 · 极速出图零闪退）")
        case .flagshipAdaptive:
            return PlataL10n.translate("旗舰智能管线（单拍线性 RAW · 连拍/高温自动切高速流）")
        }
    }

    var shortBadge: String {
        switch self {
        case .highSpeedOptical: return PlataL10n.translate("高速锁定")
        case .flagshipAdaptive: return PlataL10n.translate("旗舰智能")
        }
    }
}

/// Three-tier hardware performance profile (iOS/iPadOS) with live thermal downshifting.
/// Director #886 consensus: ALL tiers (including Flagship) lock live monochrome viewfinder scale to 2.0×
/// to maximize frame rate, thermal headroom, and fast shutter/export turnaround; full-res export stays untouched.
enum DevicePerformanceTier: String, CaseIterable, Identifiable, Codable, Sendable {
    /// <= 4.8 GB RAM (iPhone XS / XS Max / XR / 11 / 12 / 13 / SE)
    case classic = "CLASSIC"
    /// 4.8–6.8 GB RAM (iPhone 12 Pro / 13 Pro / 14 / 15)
    case balanced = "BALANCED"
    /// >= 8 GB RAM (iPhone 15 Pro / 16 / 17 / M-series iPad)
    case flagship = "FLAGSHIP"

    var id: String { rawValue }

    static var detectedHardwareTier: DevicePerformanceTier {
        let mem = ProcessInfo.processInfo.physicalMemory
        if mem <= 4_800_000_000 { return .classic }
        if mem <= 6_800_000_000 { return .balanced }
        return .flagship
    }

    /// Thread-safe live tier automatically stepping down one level when device hits serious/critical thermal state.
    static var currentThermalAware: DevicePerformanceTier {
        let base = detectedHardwareTier
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .critical { return .classic }
        if thermal == .serious {
            switch base {
            case .flagship: return .balanced
            case .balanced, .classic: return .classic
            }
        }
        return base
    }

    var localizedLabel: String {
        switch self {
        case .classic:  return PlataL10n.translate("经典省电 (4GB)")
        case .balanced: return PlataL10n.translate("均衡流畅 (6GB)")
        case .flagship: return PlataL10n.translate("旗舰高帧 (8GB+)")
        }
    }

    /// Universal 2.0× live viewfinder Metal scale across ALL iPhone tiers (#886) for high FPS & cooler capture.
    var liveViewfinderMaxScale: CGFloat {
        ProcessInfo.processInfo.isiOSAppOnMac ? 1.0 : 2.0
    }

    /// Minimum interval between live camera viewfinder redraws (0.0 = unlocked native camera 60fps).
    var liveMinFrameInterval: CFTimeInterval {
        if ProcessInfo.processInfo.isiOSAppOnMac { return 1.0 / 24.0 }
        switch self {
        case .classic:  return 1.0 / 32.0
        case .balanced: return 0.0
        case .flagship: return 0.0
        }
    }

    /// Live Pass-2 halation cascade count cap (offscreen EXPOSE export always renders full cascades).
    var liveHalationMaxCascades: Int {
        switch self {
        case .classic:  return 2
        case .balanced: return 3
        case .flagship: return 4
        }
    }

    /// Working preview resolution cap in Darkroom & Print Room (untouched full-res negative used on EXPOSE).
    var darkroomPreviewMaxEdge: CGFloat {
        switch self {
        case .classic:  return 1600
        case .balanced: return 2400
        case .flagship: return 3200
        }
    }

    /// Dual comparison preview resolution cap in Film & Optical Filter catalogs.
    var catalogPreviewMaxEdge: CGFloat {
        switch self {
        case .classic:  return 768
        case .balanced: return 1024
        case .flagship: return 1120
        }
    }

    /// In-flight shutter capture pipeline concurrency cap.
    var maxConcurrentCaptures: Int {
        switch self {
        case .classic:  return 1
        case .balanced: return 2
        case .flagship: return 3
        }
    }
}

enum PerformanceProfilePreference: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "AUTO"
    case classic = "CLASSIC"
    case balanced = "BALANCED"
    case flagship = "FLAGSHIP"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .auto:     return PlataL10n.translate("自动适配")
        case .classic:  return PlataL10n.translate("省电稳定")
        case .balanced: return PlataL10n.translate("均衡高帧")
        case .flagship: return PlataL10n.translate("旗舰满血")
        }
    }
}

/// Three-stop combined Aperture × Shutter × Focus optical shortcut (kept for backward struct compatibility; unused on v2.7.0+ UI).
enum OpticalApertureMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case shallow  = "f/1.4"
    case balanced = "P"
    case deep     = "f/11"

    var id: String { rawValue }

    var shortLabel: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .shallow:  return PlataL10n.translate("大光圈 · 浅景深")
        case .balanced: return PlataL10n.translate("均衡曝光")
        case .deep:     return PlataL10n.translate("小光圈 · 超焦距全景深")
        }
    }

    var bokehStrength: Float {
        switch self {
        case .shallow:  return 0.85
        case .balanced: return 0.0
        case .deep:     return 0.0
        }
    }

    var deepClarityBoost: Float {
        switch self {
        case .shallow:  return 0.0
        case .balanced: return 0.0
        case .deep:     return 0.24
        }
    }
}

/// Anti-crush delivery presets calibrated for social platforms (WeChat / Xiaohongshu / IG / Threads)
/// and full-resolution exhibition archiving.
enum PrintExportPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case social1440  = "社媒1440"
    case moments2K   = "2K"
    case archiveFull = "归档"

    var id: String { rawValue }

    var localizedLabel: String {
        switch self {
        case .social1440:  return PlataL10n.translate("社媒1440")
        case .moments2K:   return "2K"
        case .archiveFull: return PlataL10n.translate("4K 原图")
        }
    }

    var longEdge: Int {
        switch self {
        case .social1440:  return 1920 // 3:4 -> 1440x1920 exact 16px MCU match for Xiaohongshu / IG / Threads
        case .moments2K:   return 2560 // WeChat Moments 2K HD threshold
        case .archiveFull: return 4096 // Full-fidelity darkroom print master
        }
    }

    var jpegQuality: CGFloat {
        switch self {
        case .social1440:  return 0.89 // Sweet spot: avoids Q100 bloat recompression while keeping crisp grain
        case .moments2K:   return 0.89
        case .archiveFull: return 0.95
        }
    }

    /// Output-resolution grain scale compensation so fine grain survives ~0.5 bpp social transcoding (67.5% -> 95.8% energy).
    var grainScaleBoost: Float {
        switch self {
        case .social1440:  return 1.28
        case .moments2K:   return 1.16
        case .archiveFull: return 1.00
        }
    }

    var stripGPS: Bool {
        self != .archiveFull
    }

    func next() -> PrintExportPreset {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Hardware capture pipeline routing: bypasses smartphone ISP oversharpening via native Bayer RAW
/// in daylight while protecting low-light SNR with ProRAW or controlled linear anti-sharpening.
enum CaptureSourceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case autoRAW   = "AUTO RAW"
    case bayerRAW  = "BAYER RAW"
    case proRAW    = "ProRAW"
    case processed = "STANDARD"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .autoRAW:   return "RAW·A"
        case .bayerRAW:  return "RAW"
        case .proRAW:    return "PRO"
        case .processed: return "STD"
        }
    }

    var localizedTitle: String {
        switch self {
        case .autoRAW:   return PlataL10n.translate("智能 RAW（日光零锐化 / 暗光护噪）")
        case .bayerRAW:  return PlataL10n.translate("纯 12MP Bayer RAW（零算法底片）")
        case .proRAW:    return PlataL10n.translate("线性 ProRAW（零局部映射）")
        case .processed: return PlataL10n.translate("标准光学流（前端双向反锐化）")
        }
    }

    func next() -> CaptureSourceMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Street-photography Snap Focus (zone-focusing) presets that bypass AF hunting delay.
enum SnapFocusMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case af       = "AF"
    case m1_5     = "1.5m"
    case m3_0     = "3m"
    case infinity = "∞"

    var id: String { rawValue }

    var shortLabel: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .af:       return PlataL10n.translate("连续自动对焦 (AF)")
        case .m1_5:     return PlataL10n.translate("估焦 1.5m（街头近距抓拍）")
        case .m3_0:     return PlataL10n.translate("估焦 3m（28mm 超焦距盲拍）")
        case .infinity: return PlataL10n.translate("无穷远锁定 (∞)")
        }
    }

    /// Calibrated AVFoundation normalized lensPosition [0.0=near .. 1.0=infinity] for wide primary lens.
    var targetLensPosition: Float? {
        switch self {
        case .af:       return nil
        case .m1_5:     return 0.56
        case .m3_0:     return 0.80
        case .infinity: return 1.00
        }
    }

    func next() -> SnapFocusMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Classical silver-gelatin darkroom chemical development & paper exposure processes modeled in linear light.
enum DarkroomChemistryMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard    = "STD"
    case twoBathComp = "2-BATH"
    case twoTrayDeep = "2-TRAY"
    case splitGrade  = "SPLIT"

    var id: String { rawValue }

    var labelZh: String {
        PlataL10n.translate(rawValue)
    }

    var shaderIndex: Float {
        switch self {
        case .standard:    return 0.0
        case .twoBathComp: return 1.0
        case .twoTrayDeep: return 2.0
        case .splitGrade:  return 3.0
        }
    }

    var shortZh: String {
        switch self {
        case .standard:    return PlataL10n.translate("标准")
        case .twoBathComp: return PlataL10n.translate("双浴")
        case .twoTrayDeep: return PlataL10n.translate("双盘")
        case .splitGrade:  return PlataL10n.translate("分级")
        }
    }

    var localizedTitle: String {
        switch self {
        case .standard:    return PlataL10n.translate("标准银盐显影（经典 H&D 曲线）")
        case .twoBathComp: return PlataL10n.translate("双浴补偿显影（大光比高光耗尽刹车）")
        case .twoTrayDeep: return PlataL10n.translate("双盘压黑显影（软高光 + 满额 Dmax）")
        case .splitGrade:  return PlataL10n.translate("三乳剂分级曝光（00# 软光 × 5# 硬光）")
        }
    }

    func next() -> DarkroomChemistryMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Exhibition silver-gelatin mounting styles with OLED anti-glare paper whites (never #FFFFFF),
/// optical-center bottom weighting, dark archival boards, and 35mm film sprocket strip.
enum PrintMatStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case fullBleed    = "满幅"
    case museumMat    = "画廊白卡"
    case filedCarrier = "手工锉边"
    case filmStrip    = "135 齿孔"
    case obsidianMat  = "暗房黑卡"
    case doubleRule   = "典藏双线"
    case instantPlate = "即影展片"

    var id: String { rawValue }

    var shortZh: String {
        PlataL10n.translate(rawValue)
    }

    var isDarkMount: Bool {
        self == .obsidianMat || self == .filmStrip
    }

    var supportsExhibitionPlaque: Bool {
        self != .fullBleed && self != .filmStrip
    }

    var localizedTitle: String {
        switch self {
        case .fullBleed:    return PlataL10n.translate("满幅无边框")
        case .museumMat:    return PlataL10n.translate("画廊白卡（博物馆光学重心留白）")
        case .filedCarrier: return PlataL10n.translate("手工锉边黑框 + 博物馆卡纸")
        case .filmStrip:    return PlataL10n.translate("135 胶片齿孔片边（Ag47 片号暗刻）")
        case .obsidianMat:  return PlataL10n.translate("暗房黑卡（深炭哑光博物馆黑卡纸）")
        case .doubleRule:   return PlataL10n.translate("典藏双线（温润巴莱塔画册双细线框）")
        case .instantPlate: return PlataL10n.translate("即影展片（经典厚底留白手写卡）")
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "满幅": self = .fullBleed
        case "卡纸", "画廊白卡": self = .museumMat
        case "黑框", "手工锉边": self = .filedCarrier
        case "135 齿孔": self = .filmStrip
        case "暗房黑卡": self = .obsidianMat
        case "典藏双线": self = .doubleRule
        case "即影展片", "拍立得": self = .instantPlate
        default: self = PrintMatStyle(rawValue: raw) ?? .museumMat
        }
    }

    func next() -> PrintMatStyle {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Print & Framing Studio aspect ratios with calibrated social-media platform guidance.
enum PrintCropAspect: String, CaseIterable, Identifiable, Codable, Sendable {
    case original      = "原图"
    case threeFour     = "3:4"
    case square        = "1:1"
    case fourFive      = "4:5"
    case threeTwo      = "3:2"
    case cinemaWide    = "16:9"
    case storyVertical = "9:16"

    var id: String { rawValue }

    var shortRatioLabel: String {
        self == .original ? PlataL10n.translate("原图") : rawValue
    }

    var socialHint: String {
        switch self {
        case .original:      return PlataL10n.translate("原生")
        case .threeFour:     return PlataL10n.translate("小红书")
        case .square:        return PlataL10n.translate("IG 方图")
        case .fourFive:      return PlataL10n.translate("IG 竖图")
        case .threeTwo:      return PlataL10n.translate("135 经典")
        case .cinemaWide:    return PlataL10n.translate("电影横屏")
        case .storyVertical: return PlataL10n.translate("故事壁纸")
        }
    }

    var explicitRatio: CGFloat? {
        switch self {
        case .original:      return nil
        case .threeFour:     return 3.0 / 4.0
        case .square:        return 1.0
        case .fourFive:      return 4.0 / 5.0
        case .threeTwo:      return 3.0 / 2.0
        case .cinemaWide:    return 16.0 / 9.0
        case .storyVertical: return 9.0 / 16.0
        }
    }
}

/// Non-destructive framing geometry for the Gallery Print & Framing Studio (WYSIWYG preview + offscreen export).
struct PrintCropTransform: Equatable, Codable, Sendable {
    var aspect: PrintCropAspect = .original
    /// Clockwise 90-degree rotation count normalized to 0...3.
    var quarterTurns: Int = 0
    /// Fine horizon straighten angle in degrees (-15.0 ... +15.0).
    var straightenDegrees: Double = 0.0
    /// Horizontal mirror flip.
    var isFlippedHorizontal: Bool = false
    /// Additional framing zoom inside Print Room (1.0 ... 3.0).
    var cropZoom: Float = 1.0
    /// Normalized pan offsets in viewport units (-0.5 ... +0.5).
    var cropPanX: Float = 0.0
    var cropPanY: Float = 0.0

    var normalizedQuarterTurns: Int {
        ((quarterTurns % 4) + 4) % 4
    }

    var hasFineTransform: Bool {
        abs(straightenDegrees) >= 0.01 ||
        abs(cropZoom - 1.0) >= 0.0005 ||
        abs(cropPanX) >= 0.0001 ||
        abs(cropPanY) >= 0.0001
    }

    var isIdentity: Bool {
        aspect == .original &&
        normalizedQuarterTurns == 0 &&
        !isFlippedHorizontal &&
        !hasFineTransform
    }

    func resolvedRatio(baseFormat: EaselFormat) -> CGFloat {
        if let explicit = aspect.explicitRatio {
            return explicit
        }
        let base = baseFormat.ratio
        return (normalizedQuarterTurns % 2 == 1) ? (1.0 / max(base, 0.25)) : base
    }

    /// Exact minimum uniform scale so rotating a rectangle of aspect `ratio` by `straightenDegrees`
    /// never exposes dark triangular corner gaps.
    func straightenAutoScale(for ratio: CGFloat) -> CGFloat {
        let rad = abs(straightenDegrees) * .pi / 180.0
        guard rad > 0.0001 else { return 1.0 }
        let r = max(ratio, 1.0 / max(ratio, 0.25))
        return CGFloat(cos(rad) + sin(rad) * Double(r))
    }

    func effectiveScale(for ratio: CGFloat) -> CGFloat {
        CGFloat(max(1.0, min(3.0, cropZoom))) * straightenAutoScale(for: ratio)
    }

    /// Exact 4-corner inverse-transform pan bounds in rotated normalized source coordinates.
    /// Guarantees EVERY viewport corner `(±0.5, ±0.5)` maps strictly inside `[0, 1] × [0, 1]`
    /// of the oriented negative with ZERO uncovered black/white corners at any straighten angle.
    func rotatedPanLimits(srcAspect: CGFloat, targetRatio: CGFloat) -> (lx: Double, ly: Double) {
        let safeSrc = max(Double(srcAspect), 0.01)
        let rv = max(Double(targetRatio), 0.01)
        let coverW = safeSrc > rv ? (safeSrc / rv) : 1.0
        let coverH = safeSrc < rv ? (rv / safeSrc) : 1.0
        let scale = Double(effectiveScale(for: targetRatio))
        let rad = straightenDegrees * .pi / 180.0
        let absC = abs(cos(rad))
        let absS = abs(sin(rad))
        let lx = max(0.0, (scale * rv * coverW - (absC * rv + absS)) * 0.5)
        let ly = max(0.0, (scale * coverH - (absS * rv + absC)) * 0.5)
        return (lx, ly)
    }

    func canPan(srcAspect: CGFloat, targetRatio: CGFloat) -> Bool {
        let lim = rotatedPanLimits(srcAspect: srcAspect, targetRatio: targetRatio)
        return lim.lx > 0.002 || lim.ly > 0.002
    }

    /// Orthogonally projects `(cropPanX, cropPanY)` onto the exact 4-corner-safe rotated feasibility box.
    func clampedPan(srcAspect: CGFloat, targetRatio: CGFloat) -> (x: Float, y: Float) {
        let rv = max(Double(targetRatio), 0.01)
        let rad = straightenDegrees * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let lim = rotatedPanLimits(srcAspect: srcAspect, targetRatio: targetRatio)
        let px = Double(cropPanX) * rv
        let py = Double(cropPanY)
        let dx = min(max(c * px + s * py, -lim.lx), lim.lx)
        let dy = min(max(-s * px + c * py, -lim.ly), lim.ly)
        let outX = (c * dx - s * dy) / rv
        let outY = s * dx + c * dy
        return (Float(outX), Float(outY))
    }

    /// Exact Metal shader UV pan matching `MonochromeEngine.transformNegativeForPrint` 1:1 when the
    /// preview applies `.scaleEffect(rotScale).rotationEffect(.degrees(straightenDegrees))`.
    func previewShaderPan(srcAspect: CGFloat, targetRatio: CGFloat) -> SIMD2<Float> {
        let safeSrc = max(Double(srcAspect), 0.01)
        let rv = max(Double(targetRatio), 0.01)
        let coverW = safeSrc > rv ? (safeSrc / rv) : 1.0
        let coverH = safeSrc < rv ? (rv / safeSrc) : 1.0
        let scaleX = 1.0 / coverW
        let scaleY = 1.0 / coverH
        let scale = max(Double(effectiveScale(for: targetRatio)), 1.0)
        let clamped = clampedPan(srcAspect: srcAspect, targetRatio: targetRatio)
        let rad = straightenDegrees * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let dx = c * (Double(clamped.x) * rv) + s * Double(clamped.y)
        let dy = -s * (Double(clamped.x) * rv) + c * Double(clamped.y)
        return SIMD2<Float>(
            Float((dx * scaleX) / (scale * rv)),
            Float((dy * scaleY) / scale)
        )
    }

    /// Maps a normalized viewport point `(vx, vy) ∈ [-0.5, +0.5]^2` into oriented-negative UV `[0, 1]^2`.
    func inverseMapViewportPoint(vx: Double, vy: Double, srcAspect: CGFloat, targetRatio: CGFloat) -> (u: Double, v: Double) {
        let safeSrc = max(Double(srcAspect), 0.01)
        let rv = max(Double(targetRatio), 0.01)
        let coverW = safeSrc > rv ? (safeSrc / rv) : 1.0
        let coverH = safeSrc < rv ? (rv / safeSrc) : 1.0
        let scale = max(Double(effectiveScale(for: targetRatio)), 1.0)
        let clamped = clampedPan(srcAspect: srcAspect, targetRatio: targetRatio)
        let rad = straightenDegrees * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let relX = (vx - Double(clamped.x)) * rv
        let relY = vy - Double(clamped.y)
        let xs = (c * relX + s * relY) / scale
        let ys = (-s * relX + c * relY) / scale
        let u = 0.5 + xs / (rv * coverW)
        let v = 0.5 + ys / coverH
        return (u, v)
    }

    mutating func rotateClockwise() {
        quarterTurns = (normalizedQuarterTurns + 1) % 4
    }

    mutating func rotateCounterClockwise() {
        quarterTurns = (normalizedQuarterTurns + 3) % 4
    }

    mutating func reset() {
        self = PrintCropTransform()
    }
}

/// Exact anisotropic Darkroom Easel pan/crop geometry matching `computeCoverUv` in `MonochromeShaders.metal`.
/// Enables 1-finger reframing immediately at `zoom == 1.0` whenever easel aspect ratio crops the negative
/// (e.g. 3:4 photo framed inside 16:9 or 1:1 easel) with zero black edges and 1:1 finger-to-pixel tracking.
struct EaselPanGeometry: Equatable, Sendable {
    let scaleX: Float
    let scaleY: Float
    let maxPanX: Float
    let maxPanY: Float

    var canPan: Bool {
        maxPanX > 0.002 || maxPanY > 0.002
    }

    static func compute(imageAspect: Float, viewAspect: Float, zoom: Float) -> EaselPanGeometry {
        let safeImg = max(imageAspect, 0.001)
        let safeView = max(viewAspect, 0.001)
        let safeZoom = max(zoom, 1.0)
        let scaleX: Float = safeView > safeImg ? 1.0 : (safeView / safeImg)
        let scaleY: Float = safeView > safeImg ? (safeImg / safeView) : 1.0
        let maxPanX = max(0.0, 0.5 * (1.0 - scaleX / safeZoom))
        let maxPanY = max(0.0, 0.5 * (1.0 - scaleY / safeZoom))
        return EaselPanGeometry(scaleX: scaleX, scaleY: scaleY, maxPanX: maxPanX, maxPanY: maxPanY)
    }

    func clamp(_ pan: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2<Float>(
            min(max(pan.x, -maxPanX), maxPanX),
            min(max(pan.y, -maxPanY), maxPanY)
        )
    }

    func dragDelta(translation: CGSize, viewportSize: CGSize, zoom: Float) -> SIMD2<Float> {
        let w = max(Float(viewportSize.width), 1.0)
        let h = max(Float(viewportSize.height), 1.0)
        let z = max(zoom, 1.0)
        return SIMD2<Float>(
            (Float(translation.width) / w) * (scaleX / z),
            (Float(translation.height) / h) * (scaleY / z)
        )
    }

    /// Converts Darkroom shader-UV pan into Print Room viewport-normalized offset (`cropPanX/Y`).
    func toPrintCropPan(_ pan: SIMD2<Float>, zoom: Float) -> (x: Float, y: Float) {
        let z = max(zoom, 1.0)
        let coverW = 1.0 / max(scaleX, 0.001)
        let coverH = 1.0 / max(scaleY, 0.001)
        return (pan.x * coverW * z, pan.y * coverH * z)
    }

    /// Converts Print Room viewport-normalized offset (`cropPanX/Y`) back into clamped Darkroom shader-UV pan.
    func fromPrintCropPan(cropPanX: Float, cropPanY: Float, zoom: Float) -> SIMD2<Float> {
        let z = max(zoom, 1.0)
        return clamp(SIMD2<Float>(cropPanX * scaleX / z, cropPanY * scaleY / z))
    }
}

/// Viewfinder metering overlay mode: Off -> Highlight Zebra (Zone IX-X) -> 6-Tier Ansel Adams Zone Map.
enum ViewfinderMeterOverlay: String, CaseIterable, Identifiable, Sendable {
    case off     = "OFF"
    case zebra   = "ZEBRA"
    case zoneMap = "ZONE"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .off:     return PlataL10n.translate("测光叠层 · 关闭")
        case .zebra:   return PlataL10n.translate("Zone IX–X 高光过曝斑马纹")
        case .zoneMap: return PlataL10n.translate("亚当斯 Zone 0–X 六阶区域透视")
        }
    }

    func next() -> ViewfinderMeterOverlay {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Physical enlarger local exposure manipulation tool shapes.
enum DodgeBurnTool: String, CaseIterable, Identifiable, Codable, Sendable {
    case wand       = "遮挡棒"
    case linearGrad = "斜遮卡"
    case radialCard = "聚光卡"

    var id: String { rawValue }

    var labelZh: String {
        PlataL10n.translate(rawValue)
    }

    var shaderIndex: Float {
        switch self {
        case .wand:       return 0.0
        case .linearGrad: return 1.0
        case .radialCard: return 2.0
        }
    }

    func next() -> DodgeBurnTool {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Local exposure direction: Burn (add light to paper -> darker) vs Dodge (withhold light -> brighter).
enum DodgeBurnAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case burn  = "加光"
    case dodge = "减光"

    var id: String { rawValue }

    var labelZh: String {
        PlataL10n.translate(rawValue)
    }

    /// Exposure EV sign in positive print radiometry (Burn = -EV darker, Dodge = +EV brighter).
    var evSign: Float {
        switch self {
        case .burn:  return -1.0
        case .dodge: return 1.0
        }
    }
}

/// User-selectable landscape behavior mode for Camera & Darkroom:
/// - `portrait` ("不变"): locked portrait skeleton, icons/text stay 0°.
/// - `standard` ("标准"): locked portrait skeleton, icons/labels rotate in place with gravity (iPhone default).
/// - `auto` ("进阶"): dedicated landscape camera deck when rotated/unfolded (iPad default).
enum ScreenOrientationMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case portrait = "PORTRAIT"
    case standard = "STANDARD"
    case auto     = "AUTO"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .portrait: return PlataL10n.translate("不变")
        case .standard: return PlataL10n.translate("标准")
        case .auto:     return PlataL10n.translate("进阶")
        }
    }

    var localizedTitle: String {
        switch self {
        case .portrait: return PlataL10n.translate("锁定竖屏，按键与文字都不随手机旋转")
        case .standard: return PlataL10n.translate("保持竖版按键位置，横持时图标与文字转正")
        case .auto:     return PlataL10n.translate("横持或展开时切换为独立横向相机界面")
        }
    }

    var interfaceOrientationMask: UIInterfaceOrientationMask {
        switch self {
        case .portrait, .standard: return [.portrait]
        case .auto:                return [.portrait, .landscapeLeft, .landscapeRight]
        }
    }

    func next() -> ScreenOrientationMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Mechanical self-timer delay modes including 30s accessibility & tripod long self-timer.
enum SelfTimerMode: Int, CaseIterable, Identifiable, Codable, Sendable {
    case off   = 0
    case sec3  = 3
    case sec10 = 10
    case sec30 = 30

    var id: Int { rawValue }

    var shortLabel: String {
        switch self {
        case .off:   return "OFF"
        case .sec3:  return "3s"
        case .sec10: return "10s"
        case .sec30: return "30s"
        }
    }

    var localizedTitle: String {
        switch self {
        case .off:   return PlataL10n.translate("自拍倒计时 · 关闭")
        case .sec3:  return PlataL10n.translate("自拍倒计时 · 3 秒")
        case .sec10: return PlataL10n.translate("自拍倒计时 · 10 秒")
        case .sec30: return PlataL10n.translate("自拍倒计时 · 30 秒（三脚架 / 无障碍长延时）")
        }
    }

    func next() -> SelfTimerMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Resolution-independent non-destructive local linear Dodge & Burn primitive.
/// Applied strictly BEFORE the H&D / chemistry curve via L' = L * 2^(deltaEV), with optional
/// seed-luma Gaussian affinity edge-locking to prevent single-finger boundary halo spillover.
struct DodgeBurnPrimitive: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var strokeGroupId: Int
    var p0: SIMD2<Float>
    var p1: SIMD2<Float>
    var radius: Float
    var deltaEV: Float
    var seedLogLuma: Float
    var tool: DodgeBurnTool
    var edgeLock: Bool
}

/// Complete photochemical emulsion + darkroom print recipe.
/// Combines intrinsic emulsion sensitometry (spectral weights, Log-Richards H&D curve,
/// pre-grain MTF adjacency acutance, linear halation, Siedentopf Beta-Bell dual-scale grain)
/// with interactive darkroom vernier adjustments (-5.0 ... +5.0).
/// Luminance distribution envelope governing how silver-halide grain scales from shadows to highlights.
enum GrainLumaMode: Int, Codable, CaseIterable, Sendable {
    /// Classic Siedentopf Beta-Bell peaking across midtones (default for traditional 35mm films).
    case midtonePeak = 0
    /// Clean porcelain highlights with wave-like organic silver grain concentrated in shadows & lower midtones (ACROS / Bare sensor style).
    case shadowWeighted = 1
    /// Gritty push-processed grain spanning highlights, midtones, and shadows alike (GR Hi-BW / EI 3200 pushed style).
    case fullRange = 2

    var shaderIndex: Float { Float(rawValue) }
}

/// Optional stock-intrinsic emulsion/paper substrate tint layered gently under darkroom paper toning.
enum StockBaseTint: Int, Codable, CaseIterable, Sendable {
    /// Pure neutral substrate (1.0x across R/G/B; preserves exact YCbCr Cb=Cr=0 purity on STREET 400).
    case neutral = 0
    /// Glacier platinum-cyan cool silver substrate (FROST 100).
    case coolSilverFrost = 1
    /// Vintage peel-apart aged warm tea-cream paper substrate (INSTANT 640).
    case polaroidWarmCream = 2
    /// Cool cyan instant substrate (kept at rawValue 3 for legacy recipe compatibility).
    case instaxCoolCyan = 3
    /// Museum warm baryta ivory highlight / neutral-graphite shadow split substrate (MONO 125).
    case barytaWarmIvory = 4
    /// Cold carbon-steel ink shadow substrate (HI-CON 400).
    case carbonCoolInk = 5
    /// Motion-picture cool teal-indigo shadow / warm tungsten-amber highlight split substrate (CINE 250).
    case cinemaTealTungsten = 6
    /// Pushed developer smoky olive-charcoal fog substrate (GRIT 3200).
    case smokyOliveCharcoal = 7
    /// 720nm infrared aubergine-violet shadow / warm rose-pearl highlight substrate (INFRA 400).
    case infraredRosePearl = 8

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(Int.self)) ?? 0
        self = StockBaseTint(rawValue: raw) ?? .neutral
    }

    var shadowMult: SIMD3<Float> {
        switch self {
        case .neutral:            return SIMD3<Float>(1.000, 1.000, 1.000)
        case .coolSilverFrost:    return SIMD3<Float>(0.865, 1.005, 1.165)
        case .polaroidWarmCream:  return SIMD3<Float>(1.240, 0.975, 0.745)
        case .instaxCoolCyan:     return SIMD3<Float>(0.895, 1.015, 1.125)
        case .barytaWarmIvory:    return SIMD3<Float>(0.985, 0.995, 1.020)
        case .carbonCoolInk:      return SIMD3<Float>(0.905, 0.985, 1.115)
        case .cinemaTealTungsten: return SIMD3<Float>(0.885, 1.012, 1.105)
        case .smokyOliveCharcoal: return SIMD3<Float>(1.065, 1.045, 0.885)
        case .infraredRosePearl:  return SIMD3<Float>(1.095, 0.930, 1.125)
        }
    }

    var midMult: SIMD3<Float> {
        switch self {
        case .neutral:            return SIMD3<Float>(1.000, 1.000, 1.000)
        case .coolSilverFrost:    return SIMD3<Float>(0.915, 1.006, 1.115)
        case .polaroidWarmCream:  return SIMD3<Float>(1.145, 1.005, 0.815)
        case .instaxCoolCyan:     return SIMD3<Float>(0.945, 1.005, 1.065)
        case .barytaWarmIvory:    return SIMD3<Float>(1.048, 1.006, 0.935)
        case .carbonCoolInk:      return SIMD3<Float>(0.952, 0.994, 1.062)
        case .cinemaTealTungsten: return SIMD3<Float>(0.975, 1.005, 1.010)
        case .smokyOliveCharcoal: return SIMD3<Float>(1.055, 1.028, 0.905)
        case .infraredRosePearl:  return SIMD3<Float>(1.072, 0.972, 1.015)
        }
    }

    var highMult: SIMD3<Float> {
        switch self {
        case .neutral:            return SIMD3<Float>(1.000, 1.000, 1.000)
        case .coolSilverFrost:    return SIMD3<Float>(0.948, 1.004, 1.072)
        case .polaroidWarmCream:  return SIMD3<Float>(1.085, 1.018, 0.865)
        case .instaxCoolCyan:     return SIMD3<Float>(0.962, 1.002, 1.046)
        case .barytaWarmIvory:    return SIMD3<Float>(1.068, 1.014, 0.918)
        case .carbonCoolInk:      return SIMD3<Float>(0.988, 0.998, 1.020)
        case .cinemaTealTungsten: return SIMD3<Float>(1.075, 1.012, 0.902)
        case .smokyOliveCharcoal: return SIMD3<Float>(1.042, 1.015, 0.932)
        case .infraredRosePearl:  return SIMD3<Float>(1.062, 0.992, 0.955)
        }
    }
}

extension OpticalColorFilter {
    func emulsionOptics(params p: DarkroomRecipeParams) -> (acutance: Float, threshold: Float, glow: Float, radius: Float) {
        if isBlackMist {
            // Negative acutance must become softer, not approach zero.
            return (p.acutanceAmount >= 0 ? p.acutanceAmount * 0.48 : max(p.acutanceAmount - 0.08, -0.45),
                    min(p.halationThresh, 0.58), min(1.55 + p.halationGlow * 0.62, 2.02),
                    max(p.halationRadiusFrac, 0.042))
        }
        if isStarFilter {
            return (p.acutanceAmount, max(min(p.halationThresh, 0.72), 0.68),
                    max(p.halationGlow, 0.24), max(p.halationRadiusFrac, 0.010))
        }
        return (p.acutanceAmount, p.halationThresh, p.halationGlow, p.halationRadiusFrac)
    }
}

struct DarkroomRecipeParams: Codable, Equatable, Sendable {
    // MARK: Interactive Darkroom Vernier Controls (-5.0 ... +5.0; 0.0 = factory stock baseline)
    var highlights: Float = 0.0
    var shadows: Float = 0.0
    var grade: Float = 0.0
    var grain: Float = 0.0

    // MARK: Intrinsic Emulsion Spectral Sensitivity (Linear sRGB wR, wG, wB; sum = 1.0)
    var filmWeightR: Float = 0.21
    var filmWeightG: Float = 0.38
    var filmWeightB: Float = 0.41

    // MARK: Generalized Asymmetric Log-Richards H&D Characteristic Curve
    var blackFloor: Float = 0.014    // Dmin base fog / paper Dmax floor (sRGB)
    var whiteCeil: Float = 0.978     // Paper highlight shoulder ceiling (sRGB)
    var pivotEV: Float = 0.00        // Midtone shift (+ for push underexposure)
    var baseContrast: Float = 1.02   // Intrinsic film Gbar × standard Grade 2.5 paper slope
    var nu: Float = 1.22             // Toe/shoulder asymmetry (>1 open toe, <1 crushed toe)
    var eps: Float = 0.0025          // Optical flare / fog log floor

    // MARK: Stage 3a Pre-Grain Film Resolution MTF Roll-Off & Callier Scattering
    /// Linear-domain high-frequency MTF roll-off (0.0 = digital razor sharp, 0.36 = thick high-speed emulsion).
    /// Counters smartphone multi-frame over-sharpening so the photograph is physically formed by silver grain.
    var filmSoftness: Float = 0.16
    /// Metallic silver Callier Q-factor mid-density micro-contrast bite peaking around D ~ 1.2-1.5 (y ~ 0.42).
    var callierQ: Float = 0.22

    // MARK: Stage 3b Pre-Grain MTF Adjacency Micro-Contrast (DoG Clarity)
    var acutanceAmount: Float = 0.20 // Positive = cubic adjacency edge bite; negative = thick-emulsion soften
    var acutanceRadius: Float = 2.2  // Reference pixel radius @ 3000px short edge

    // MARK: Stage 4 Linear-Space Dual-Radius Halation & Irradiation
    var halationThresh: Float = 0.92     // Linear exposure trigger threshold on Stage 2 L_lin
    var halationGlow: Float = 0.12       // Optical bloom intensity
    var halationRadiusFrac: Float = 0.008 // Narrow σ1 radius as fraction of short edge (wide σ2 = 2.5 * σ1)

    // MARK: Stage 5 Siedentopf × Print-Slope Beta-Bell Dual-Scale Silver Grain
    var grainStrength: Float = 0.036     // Calibrated sRGB noise standard deviation at midtone peak
    var grainSize: Float = 1.5           // Fine crystal diameter @ 3000px reference
    var grainClumpMix: Float = 0.38      // Coarse clump vs fine crystal ratio (0.15 .. 0.65)
    var grainShadowFloor: Float = 0.124  // Paper shadow base grain floor (0.06 .. 0.28)
    /// Silver-halide crystal geometry: 0.0 = silky flat tabular crystal, 1.0 = crisp 3D faceted cubic silver.
    var grainMorphology: Float = 0.78

    // MARK: 81-Wavelength Spectral Chromaticity Atlas Profile (-1 = 3-channel fallback, 0..5 = built-in emulsion)
    var spectralProfileIndex: Int = 2

    // MARK: Stage 6 Paper Toning, Darkroom Chemistry & Exhibition Mounting
    var toning: PaperToning = .silver
    var defaultFilter: OpticalColorFilter = .off
    var addDarkroomBorder: Bool = false
    var chemistryMode: DarkroomChemistryMode = .standard
    var matStyle: PrintMatStyle = .fullBleed
    /// Optical corner falloff strength (default 0.16 matches legacy subtle falloff; >0.35 unlocks dramatic street/instant vignette).
    var vignetteStrength: Float = 0.16
    /// Luminance distribution envelope for silver grain (midtonePeak / shadowWeighted / fullRange).
    var grainLumaMode: GrainLumaMode = .midtonePeak
    /// Optional stock-intrinsic emulsion/paper tint layered cleanly beneath user darkroom toning.
    var baseTint: StockBaseTint = .neutral

    var effectiveMatStyle: PrintMatStyle {
        if matStyle != .fullBleed { return matStyle }
        return addDarkroomBorder ? .museumMat : .fullBleed
    }

    var filmWeights: SIMD3<Float> {
        SIMD3<Float>(filmWeightR, filmWeightG, filmWeightB)
    }

    /// Physical optical transmission factor tau = dot(filmWeights, filter.linearTransmission).
    func opticalTransmission(with filter: OpticalColorFilter) -> Float {
        let w = filmWeights * filter.linearTransmission
        return max(w.x + w.y + w.z, 1e-5)
    }

    /// True when the emulsion × filter pair exceeds the 12x (+3.58 EV) automatic metering ceiling
    /// (physically occurs for orthochromatic red-blind emulsions paired with deep red R25).
    func triggersOpticalBlock(with filter: OpticalColorFilter, softGainCeiling: Float = 12.0) -> Bool {
        (1.0 / opticalTransmission(with: filter)) > softGainCeiling
    }

    init(
        highlights: Float = 0.0,
        shadows: Float = 0.0,
        grade: Float = 0.0,
        grain: Float = 0.0,
        filmWeightR: Float = 0.21,
        filmWeightG: Float = 0.38,
        filmWeightB: Float = 0.41,
        blackFloor: Float = 0.014,
        whiteCeil: Float = 0.978,
        pivotEV: Float = 0.00,
        baseContrast: Float = 1.02,
        nu: Float = 1.22,
        eps: Float = 0.0025,
        filmSoftness: Float = 0.16,
        callierQ: Float = 0.22,
        acutanceAmount: Float = 0.20,
        acutanceRadius: Float = 2.2,
        halationThresh: Float = 0.92,
        halationGlow: Float = 0.12,
        halationRadiusFrac: Float = 0.008,
        grainStrength: Float = 0.036,
        grainSize: Float = 1.5,
        grainClumpMix: Float = 0.38,
        grainShadowFloor: Float = 0.124,
        grainMorphology: Float = 0.78,
        spectralProfileIndex: Int = 2,
        toning: PaperToning = .silver,
        defaultFilter: OpticalColorFilter = .off,
        addDarkroomBorder: Bool = false,
        chemistryMode: DarkroomChemistryMode = .standard,
        matStyle: PrintMatStyle = .fullBleed,
        vignetteStrength: Float = 0.16,
        grainLumaMode: GrainLumaMode = .midtonePeak,
        baseTint: StockBaseTint = .neutral
    ) {
        self.highlights = highlights
        self.shadows = shadows
        self.grade = grade
        self.grain = grain
        self.filmWeightR = filmWeightR
        self.filmWeightG = filmWeightG
        self.filmWeightB = filmWeightB
        self.blackFloor = blackFloor
        self.whiteCeil = whiteCeil
        self.pivotEV = pivotEV
        self.baseContrast = baseContrast
        self.nu = nu
        self.eps = eps
        self.filmSoftness = filmSoftness
        self.callierQ = callierQ
        self.acutanceAmount = acutanceAmount
        self.acutanceRadius = acutanceRadius
        self.halationThresh = halationThresh
        self.halationGlow = halationGlow
        self.halationRadiusFrac = halationRadiusFrac
        self.grainStrength = grainStrength
        self.grainSize = grainSize
        self.grainClumpMix = grainClumpMix
        self.grainShadowFloor = grainShadowFloor
        self.grainMorphology = grainMorphology
        self.spectralProfileIndex = spectralProfileIndex
        self.toning = toning
        self.defaultFilter = defaultFilter
        self.addDarkroomBorder = addDarkroomBorder
        self.chemistryMode = chemistryMode
        self.matStyle = matStyle
        self.vignetteStrength = vignetteStrength
        self.grainLumaMode = grainLumaMode
        self.baseTint = baseTint
    }

    /// Backward-compatible Codable decoding so saved custom recipes from earlier versions load cleanly.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        highlights         = try c.decodeIfPresent(Float.self, forKey: .highlights) ?? 0.0
        shadows            = try c.decodeIfPresent(Float.self, forKey: .shadows) ?? 0.0
        grade              = try c.decodeIfPresent(Float.self, forKey: .grade) ?? 0.0
        grain              = try c.decodeIfPresent(Float.self, forKey: .grain) ?? 0.0
        filmWeightR        = try c.decodeIfPresent(Float.self, forKey: .filmWeightR) ?? 0.21
        filmWeightG        = try c.decodeIfPresent(Float.self, forKey: .filmWeightG) ?? 0.38
        filmWeightB        = try c.decodeIfPresent(Float.self, forKey: .filmWeightB) ?? 0.41
        blackFloor         = try c.decodeIfPresent(Float.self, forKey: .blackFloor) ?? 0.014
        whiteCeil          = try c.decodeIfPresent(Float.self, forKey: .whiteCeil) ?? 0.978
        pivotEV            = try c.decodeIfPresent(Float.self, forKey: .pivotEV) ?? 0.00
        baseContrast       = try c.decodeIfPresent(Float.self, forKey: .baseContrast) ?? 1.02
        nu                 = try c.decodeIfPresent(Float.self, forKey: .nu) ?? 1.22
        eps                = try c.decodeIfPresent(Float.self, forKey: .eps) ?? 0.0025
        filmSoftness       = try c.decodeIfPresent(Float.self, forKey: .filmSoftness) ?? 0.16
        callierQ           = try c.decodeIfPresent(Float.self, forKey: .callierQ) ?? 0.22
        acutanceAmount     = try c.decodeIfPresent(Float.self, forKey: .acutanceAmount) ?? 0.20
        acutanceRadius     = try c.decodeIfPresent(Float.self, forKey: .acutanceRadius) ?? 2.2
        halationThresh     = try c.decodeIfPresent(Float.self, forKey: .halationThresh) ?? 0.92
        halationGlow       = try c.decodeIfPresent(Float.self, forKey: .halationGlow) ?? 0.12
        halationRadiusFrac = try c.decodeIfPresent(Float.self, forKey: .halationRadiusFrac) ?? 0.008
        grainStrength      = try c.decodeIfPresent(Float.self, forKey: .grainStrength) ?? 0.036
        grainSize          = try c.decodeIfPresent(Float.self, forKey: .grainSize) ?? 1.5
        grainClumpMix      = try c.decodeIfPresent(Float.self, forKey: .grainClumpMix) ?? 0.38
        grainShadowFloor   = try c.decodeIfPresent(Float.self, forKey: .grainShadowFloor) ?? 0.124
        grainMorphology    = try c.decodeIfPresent(Float.self, forKey: .grainMorphology) ?? 0.78
        spectralProfileIndex = try c.decodeIfPresent(Int.self, forKey: .spectralProfileIndex) ?? -1
        toning             = try c.decodeIfPresent(PaperToning.self, forKey: .toning) ?? .silver
        defaultFilter      = try c.decodeIfPresent(OpticalColorFilter.self, forKey: .defaultFilter) ?? .off
        addDarkroomBorder  = try c.decodeIfPresent(Bool.self, forKey: .addDarkroomBorder) ?? false
        chemistryMode      = try c.decodeIfPresent(DarkroomChemistryMode.self, forKey: .chemistryMode) ?? .standard
        matStyle           = try c.decodeIfPresent(PrintMatStyle.self, forKey: .matStyle) ?? (addDarkroomBorder ? .museumMat : .fullBleed)
        vignetteStrength   = try c.decodeIfPresent(Float.self, forKey: .vignetteStrength) ?? 0.16
        grainLumaMode      = try c.decodeIfPresent(GrainLumaMode.self, forKey: .grainLumaMode) ?? .midtonePeak
        baseTint           = try c.decodeIfPresent(StockBaseTint.self, forKey: .baseTint) ?? .neutral
    }

    /// Clean neutral digital Rec.709 grayscale reference used for A/B film comparison.
    static let neutralDigitalReference = DarkroomRecipeParams(
        highlights: 0,
        shadows: 0,
        grade: 0,
        grain: 0,
        filmWeightR: 0.2126,
        filmWeightG: 0.7152,
        filmWeightB: 0.0722,
        blackFloor: 0.0,
        whiteCeil: 1.0,
        pivotEV: 0.0,
        baseContrast: 0.88,
        nu: 1.0,
        eps: 0.001,
        filmSoftness: 0.0,
        callierQ: 0.0,
        acutanceAmount: 0.0,
        acutanceRadius: 1.0,
        halationThresh: 1.5,
        halationGlow: 0.0,
        halationRadiusFrac: 0.004,
        grainStrength: 0.0,
        grainSize: 1.0,
        grainClumpMix: 0.0,
        grainShadowFloor: 0.0,
        grainMorphology: 0.0,
        spectralProfileIndex: -1,
        toning: .silver,
        defaultFilter: .off,
        addDarkroomBorder: false
    )
}

/// CPU mirror of the Metal Fragment Shader sensitometric math for exact TonalZoneStrip preview
/// and unit-test verification against Zone I–IX calibration tables.
enum SensitometryMath {
    static func srgbEOTF(_ v: Float) -> Float {
        let a = abs(v)
        let lin = (a <= 0.04045) ? (a / 12.92) : pow((a + 0.055) / 1.055, 2.4)
        return v < 0 ? -lin : lin
    }

    static func srgbOETF(_ lin: Float) -> Float {
        let x = max(lin, 0.0)
        return (x <= 0.0031308) ? (12.92 * x) : (1.055 * pow(x, 1.0 / 2.4) - 0.055)
    }

    /// Exact D65 Display P3 -> Linear sRGB conversion with the same SDR bounds as the Metal shader.
    static func displayP3ToLinearSRGBSafe(_ p3Encoded: SIMD3<Float>) -> SIMD3<Float> {
        let lin = SIMD3<Float>(srgbEOTF(p3Encoded.x), srgbEOTF(p3Encoded.y), srgbEOTF(p3Encoded.z))
        let r =  1.2249402 * lin.x - 0.2249402 * lin.y
        let g = -0.0420570 * lin.x + 1.0420570 * lin.y
        let b = -0.0196376 * lin.x - 0.0786360 * lin.y + 1.0982736 * lin.z
        return SIMD3<Float>(min(1, max(r, 0)), min(1, max(g, 0)), min(1, max(b, 0)))
    }

    /// Stage 2: Emulsion spectral sensitivity × optical contrast filter with soft gain ceiling.
    static func mixSpectralWithFilter(
        linearRGB: SIMD3<Float>,
        filmWeights: SIMD3<Float>,
        filterTrans: SIMD3<Float>,
        maxAutoGain: Float = 12.0
    ) -> Float {
        let wRaw = filmWeights * filterTrans
        let tau = wRaw.x + wRaw.y + wRaw.z
        let gain = min(1.0 / max(tau, 1e-4), maxAutoGain)
        return max((linearRGB.x * wRaw.x + linearRGB.y * wRaw.y + linearRGB.z * wRaw.z) * gain, 0.0)
    }

    /// Stage 3: Generalized Asymmetric Log-Richards H&D characteristic curve + darkroom vernier offsets.
    static func evalHDCurve(linearExposure: Float, params: DarkroomRecipeParams) -> Float {
        let m: Float = 0.4614
        let effectiveContrast = min(max(params.baseContrast * pow(2.0, params.grade * 0.145), 0.30), 3.20)
        let effectiveNu = min(max(params.nu * (1.0 - params.grade * 0.035), 0.38), 2.20)

        let mPowNu = pow(m, effectiveNu)
        let q = (1.0 / mPowNu) - 1.0
        let B = effectiveContrast * (effectiveNu / (m * (1.0 - mPowNu))) * 0.215

        let x0 = log2(params.eps / (0.18 + params.eps)) - params.pivotEV
        let r0 = pow(1.0 + q * exp(-B * x0), -1.0 / effectiveNu)

        let x = log2((max(linearExposure, 0.0) + params.eps) / (0.18 + params.eps)) - params.pivotEV
        let r = pow(1.0 + q * exp(-B * x), -1.0 / effectiveNu)

        let yNorm = min(max((r - r0) / max(1.0 - r0, 1e-5), 0.0), 1.0)
        var y = params.blackFloor + (params.whiteCeil - params.blackFloor) * yNorm

        if abs(params.shadows) > 1e-4 || abs(params.highlights) > 1e-4 {
            let shadowMask = pow(1.0 - y, 2.15)
            let highlightMask = pow(y, 1.95)
            y = min(max(y + (params.shadows * 0.034) * shadowMask + (params.highlights * 0.032) * highlightMask, 0.0), 1.0)
        }
        return y
    }

    /// Stage 6: 3-Zone linear-reflectance paper toning + Selenium Dmax boost.
    static func applyPaperToning(ySRGB: Float, toning: PaperToning, baseTint: StockBaseTint = .neutral) -> SIMD3<Float> {
        var yAdj = min(max(ySRGB, 0.0), 1.0)
        if toning.seleniumDmaxBoost > 0.0 {
            let t = min(max(yAdj / 0.45, 0.0), 1.0)
            let shadowMask = pow(1.0 - t, 2.0)
            yAdj = max(yAdj * (1.0 - toning.seleniumDmaxBoost * shadowMask), 0.0)
        }
        let yLin = srgbEOTF(yAdj)
        let tLow = smoothstep(0.18, 0.47, yAdj)
        let tHigh = smoothstep(0.47, 0.95, yAdj)
        let shadow = toning.toneShadow * baseTint.shadowMult
        let mid = toning.toneMid * baseTint.midMult
        let high = toning.toneHigh * baseTint.highMult
        let lowMid = shadow + (mid - shadow) * tLow
        let raw = lowMid + (high - lowMid) * tHigh
        let spread = max(abs(raw.x - raw.y), abs(raw.z - raw.y))
        let neutral = SIMD3<Float>(repeating: 1)
        let mult = neutral + (raw - neutral) * smoothstep(0.025, 0.036, spread)
        let outLin = SIMD3<Float>(
            min(max(yLin * mult.x, 0.0), 1.0),
            min(max(yLin * mult.y, 0.0), 1.0),
            min(max(yLin * mult.z, 0.0), 1.0)
        )
        return SIMD3<Float>(srgbOETF(outLin.x), srgbOETF(outLin.y), srgbOETF(outLin.z))
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = min(max((x - edge0) / max(edge1 - edge0, 1e-5), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }
}

/// Global photochemical preferences controlling orthochromatic × deep red filter behavior
/// and the 81-wavelength (380-780 nm) continuous spectral chromaticity engine.
@MainActor
final class OpticalPreferences: ObservableObject {
    static let shared = OpticalPreferences()

    private let softProtectionKey = "plata_ortho_soft_protection_v1"
    private let spectralEngineKey = "plata_spectral_81wl_enabled_v1"
    private let captureSourceModeKey = "plata_capture_source_mode_v1"
    private let saveRawDNGKey = "plata_save_raw_dng_to_photos_v1"
    private let orientationModeKey = "plata_screen_orientation_mode_v1"
    private let volumeShutterKey = "plata_volume_shutter_enabled_v1"
    private let horizonLevelKey = "plata_horizon_level_enabled_v1"
    private let dualCardExportKey = "plata_dual_card_export_enabled_v1"
    private let focalLengthModeKey = "ag47_focal_length_mode_v1"
    private let performanceProfileKey = "ag47_performance_profile_v1"
    private let printExportPresetKey = "ag47_print_export_preset_v1"
    private let printMatStyleKey = "ag47_print_mat_style_v1"
    private let printShowFilmInfoKey = "ag47_print_show_film_info_v1"
    private let printShowSwatchesKey = "ag47_print_show_swatches_v1"
    private let printShowBrandStampKey = "ag47_print_show_brand_stamp_v1"
    private let printArtistNoteKey = "ag47_print_artist_note_v1"
    private let printShowArtistNoteKey = "ag47_print_show_artist_note_v1"
    private let cameraFormatKey = "ag47_camera_format_v1"
    private let cameraMeterOverlayKey = "ag47_camera_meter_overlay_v1"
    private let cameraOpticalFilterKey = "ag47_camera_optical_filter_v1"

    /// Hardware-tiered capture pipeline hardcoded strictly by device physical RAM.
    let hardwarePipelineTier: HardwarePipelineTier = HardwarePipelineTier.current

    /// User-overridable performance tier (default AUTO: RAM detection + live thermal protection).
    @Published var performanceProfile: PerformanceProfilePreference {
        didSet {
            UserDefaults.standard.set(performanceProfile.rawValue, forKey: performanceProfileKey)
        }
    }

    var effectivePerformanceTier: DevicePerformanceTier {
        switch performanceProfile {
        case .auto:     return DevicePerformanceTier.currentThermalAware
        case .classic:  return .classic
        case .balanced: return .balanced
        case .flagship: return .flagship
        }
    }

    /// Default ON: caps auto-metering gain at 12.0× (+3.58 EV) so ORTHO 100 × R25 yields
    /// an authentic darkened silhouette instead of digital noise explosion.
    /// Turning OFF enables raw physical optical cutoff (1.0× gain ceiling, >6 EV dark frame).
    @Published var orthoSoftProtectionEnabled: Bool {
        didSet {
            UserDefaults.standard.set(orthoSoftProtectionEnabled, forKey: softProtectionKey)
        }
    }

    /// Default ON: uses pre-baked 81-wavelength (380-780 nm) continuous spectral chromaticity
    /// lookup tables for built-in emulsions. Can be toggled in Pro Calibration Lab for A/B testing.
    @Published var spectralEngineEnabled: Bool {
        didSet {
            UserDefaults.standard.set(spectralEngineEnabled, forKey: spectralEngineKey)
        }
    }

    /// Default AUTO RAW: captures single-frame 12MP Bayer RAW in daylight (ISO < 1200) to bypass
    /// smartphone ISP oversharpening, and uses ProRAW / controlled anti-sharpen in low light.
    @Published var captureSourceMode: CaptureSourceMode {
        didSet {
            UserDefaults.standard.set(captureSourceMode.rawValue, forKey: captureSourceModeKey)
        }
    }

    /// When enabled, pairs the untouched raw DNG negative alongside the monochrome JPEG in Photos.
    @Published var saveRawDNGToPhotos: Bool {
        didSet {
            UserDefaults.standard.set(saveRawDNGToPhotos, forKey: saveRawDNGKey)
        }
    }

    /// Interface orientation preference governing both Camera and Darkroom layouts (default AUTO).
    @Published var screenOrientationMode: ScreenOrientationMode {
        didSet {
            UserDefaults.standard.set(screenOrientationMode.rawValue, forKey: orientationModeKey)
            NotificationCenter.default.post(name: Self.orientationModeDidChangeNotification, object: screenOrientationMode)
        }
    }

    /// Hardware Volume Up/Down blind shutter trigger (default ON for street photography).
    @Published var volumeShutterEnabled: Bool {
        didSet {
            UserDefaults.standard.set(volumeShutterEnabled, forKey: volumeShutterKey)
        }
    }

    /// Gyroscope optical horizon level reticle with ±1° haptic center detent (default ON).
    @Published var horizonLevelEnabled: Bool {
        didSet {
            UserDefaults.standard.set(horizonLevelEnabled, forKey: horizonLevelKey)
        }
    }

    /// Xiaohongshu Dual-Image Flow: when ON, Darkroom EXPOSE saves Image 1 (clean zero-watermark print)
    /// AND Image 2 (archival Darkroom Recipe Card with H&D curve & offline QR). Default OFF for pure single-print export.
    @Published var dualCardExportEnabled: Bool {
        didSet {
            UserDefaults.standard.set(dualCardExportEnabled, forKey: dualCardExportKey)
        }
    }

    /// Dual focal-length wheel preset: Classic street focal lengths mapped to nearest hardware lens vs Native 0-crop hardware lenses.
    @Published var focalLengthMode: FocalLengthMode {
        didSet {
            UserDefaults.standard.set(focalLengthMode.rawValue, forKey: focalLengthModeKey)
        }
    }

    /// Persistent Print Room output resolution preset (社媒 1440 / 2K / 归档).
    @Published var printExportPreset: PrintExportPreset {
        didSet {
            UserDefaults.standard.set(printExportPreset.rawValue, forKey: printExportPresetKey)
        }
    }

    /// Persistent Print Room preferred gallery mount style (`nil` before user's first explicit selection).
    @Published var printMatStyle: PrintMatStyle? {
        didSet {
            if let style = printMatStyle {
                UserDefaults.standard.set(style.rawValue, forKey: printMatStyleKey)
            } else {
                UserDefaults.standard.removeObject(forKey: printMatStyleKey)
            }
        }
    }

    /// Persistent exhibition plaque switches & personal artist signature.
    @Published var printShowFilmInfo: Bool {
        didSet {
            UserDefaults.standard.set(printShowFilmInfo, forKey: printShowFilmInfoKey)
        }
    }

    @Published var printShowSwatches: Bool {
        didSet {
            UserDefaults.standard.set(printShowSwatches, forKey: printShowSwatchesKey)
        }
    }

    @Published var printShowBrandStamp: Bool {
        didSet {
            UserDefaults.standard.set(printShowBrandStamp, forKey: printShowBrandStampKey)
        }
    }

    @Published var printArtistNote: String {
        didSet {
            let capped = String(printArtistNote.prefix(42))
            if printArtistNote != capped {
                printArtistNote = capped
                return
            }
            UserDefaults.standard.set(capped, forKey: printArtistNoteKey)
        }
    }

    @Published var printShowArtistNote: Bool {
        didSet {
            UserDefaults.standard.set(printShowArtistNote, forKey: printShowArtistNoteKey)
        }
    }

    /// Persistent camera viewfinder aspect format (3:4 / 2:3 / 1:1 / 16:9).
    @Published var cameraFormat: EaselFormat {
        didSet {
            UserDefaults.standard.set(cameraFormat.rawValue, forKey: cameraFormatKey)
        }
    }

    /// Persistent viewfinder meter/grid overlay (OFF / Zebra / Zone Map / etc.).
    @Published var cameraMeterOverlay: ViewfinderMeterOverlay {
        didSet {
            UserDefaults.standard.set(cameraMeterOverlay.rawValue, forKey: cameraMeterOverlayKey)
        }
    }

    /// Persistent optical color filter (`nil` before user explicitly selects one; defaults to active stock's filter).
    @Published var cameraOpticalFilter: OpticalColorFilter? {
        didSet {
            if let f = cameraOpticalFilter {
                UserDefaults.standard.set(f.rawValue, forKey: cameraOpticalFilterKey)
            } else {
                UserDefaults.standard.removeObject(forKey: cameraOpticalFilterKey)
            }
        }
    }

    static let orientationModeDidChangeNotification = Notification.Name("PLATAOrientationModeDidChange")

    var activeMaxAutoGain: Float {
        orthoSoftProtectionEnabled ? 12.0 : 1.0
    }

    private init() {
        if UserDefaults.standard.object(forKey: softProtectionKey) == nil {
            self.orthoSoftProtectionEnabled = true
        } else {
            self.orthoSoftProtectionEnabled = UserDefaults.standard.bool(forKey: softProtectionKey)
        }
        if UserDefaults.standard.object(forKey: spectralEngineKey) == nil {
            self.spectralEngineEnabled = true
        } else {
            self.spectralEngineEnabled = UserDefaults.standard.bool(forKey: spectralEngineKey)
        }
        if let raw = UserDefaults.standard.string(forKey: captureSourceModeKey),
           let parsed = CaptureSourceMode(rawValue: raw) {
            self.captureSourceMode = parsed
        } else {
            self.captureSourceMode = .autoRAW
        }
        if UserDefaults.standard.object(forKey: saveRawDNGKey) == nil {
            self.saveRawDNGToPhotos = true
        } else {
            self.saveRawDNGToPhotos = UserDefaults.standard.bool(forKey: saveRawDNGKey)
        }
        let defaultOrientationMode: ScreenOrientationMode =
            (UIDevice.current.userInterfaceIdiom == .pad) ? .auto : .standard
        if let rawOri = UserDefaults.standard.string(forKey: orientationModeKey) {
            if rawOri == "LANDSCAPE" {
                self.screenOrientationMode = .auto
            } else if let parsedOri = ScreenOrientationMode(rawValue: rawOri) {
                self.screenOrientationMode = parsedOri
            } else {
                self.screenOrientationMode = defaultOrientationMode
            }
        } else {
            self.screenOrientationMode = defaultOrientationMode
        }
        if UserDefaults.standard.object(forKey: volumeShutterKey) == nil {
            self.volumeShutterEnabled = true
        } else {
            self.volumeShutterEnabled = UserDefaults.standard.bool(forKey: volumeShutterKey)
        }
        if UserDefaults.standard.object(forKey: horizonLevelKey) == nil {
            self.horizonLevelEnabled = true
        } else {
            self.horizonLevelEnabled = UserDefaults.standard.bool(forKey: horizonLevelKey)
        }
        if UserDefaults.standard.object(forKey: dualCardExportKey) == nil {
            self.dualCardExportEnabled = false
        } else {
            self.dualCardExportEnabled = UserDefaults.standard.bool(forKey: dualCardExportKey)
        }
        if let rawFocalMode = UserDefaults.standard.string(forKey: focalLengthModeKey),
           let parsedFocalMode = FocalLengthMode(rawValue: rawFocalMode) {
            self.focalLengthMode = parsedFocalMode
        } else {
            self.focalLengthMode = .classic
        }
        if let rawPerf = UserDefaults.standard.string(forKey: performanceProfileKey),
           let parsedPerf = PerformanceProfilePreference(rawValue: rawPerf) {
            self.performanceProfile = parsedPerf
        } else {
            self.performanceProfile = .auto
        }
        if let rawPreset = UserDefaults.standard.string(forKey: printExportPresetKey),
           let parsedPreset = PrintExportPreset(rawValue: rawPreset) {
            self.printExportPreset = parsedPreset
        } else {
            self.printExportPreset = .social1440
        }
        if let rawMat = UserDefaults.standard.string(forKey: printMatStyleKey),
           let parsedMat = PrintMatStyle(rawValue: rawMat) {
            self.printMatStyle = parsedMat
        } else {
            self.printMatStyle = nil
        }
        if UserDefaults.standard.object(forKey: printShowFilmInfoKey) == nil {
            self.printShowFilmInfo = true
        } else {
            self.printShowFilmInfo = UserDefaults.standard.bool(forKey: printShowFilmInfoKey)
        }
        if UserDefaults.standard.object(forKey: printShowSwatchesKey) == nil {
            self.printShowSwatches = true
        } else {
            self.printShowSwatches = UserDefaults.standard.bool(forKey: printShowSwatchesKey)
        }
        if UserDefaults.standard.object(forKey: printShowBrandStampKey) == nil {
            self.printShowBrandStamp = true
        } else {
            self.printShowBrandStamp = UserDefaults.standard.bool(forKey: printShowBrandStampKey)
        }
        let savedArtistNote = String((UserDefaults.standard.string(forKey: printArtistNoteKey) ?? "").prefix(42))
        self.printArtistNote = savedArtistNote
        if savedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.printShowArtistNote = false
        } else if UserDefaults.standard.object(forKey: printShowArtistNoteKey) == nil {
            self.printShowArtistNote = true
        } else {
            self.printShowArtistNote = UserDefaults.standard.bool(forKey: printShowArtistNoteKey)
        }
        if let rawFmt = UserDefaults.standard.string(forKey: cameraFormatKey),
           let parsedFmt = EaselFormat(rawValue: rawFmt) {
            self.cameraFormat = parsedFmt
        } else {
            self.cameraFormat = .threeFour
        }
        if let rawOverlay = UserDefaults.standard.string(forKey: cameraMeterOverlayKey),
           let parsedOverlay = ViewfinderMeterOverlay(rawValue: rawOverlay) {
            self.cameraMeterOverlay = parsedOverlay
        } else {
            self.cameraMeterOverlay = .off
        }
        if let rawFilter = UserDefaults.standard.string(forKey: cameraOpticalFilterKey),
           let parsedFilter = OpticalColorFilter(rawValue: rawFilter) {
            self.cameraOpticalFilter = parsedFilter
        } else {
            self.cameraOpticalFilter = nil
        }
    }
}

/// Exact D65 81-wavelength optical transmission tau(stock, filter) baked by bake_spectral_luts.py.
enum SpectralAtlasLookup {
    static let stockIds = ["pan_50", "ortho_100", "street_400", "cine_250", "noir_1600", "grit_3200"]

    private static let tauTable: [[Float]] = [
        // OFF,      Y2,       O2,       R25,      G11
        [1.000000, 0.443741, 0.244970, 0.094940, 0.258700], // 0: pan_50
        [1.000000, 0.365200, 0.044500, 0.001170, 0.312500], // 1: ortho_100
        [1.000000, 0.517400, 0.319800, 0.155160, 0.274800], // 2: street_400
        [1.000000, 0.482200, 0.281500, 0.127340, 0.268400], // 3: cine_250
        [1.000000, 0.502100, 0.298000, 0.136680, 0.278200], // 4: noir_1600
        [1.000000, 0.491000, 0.335000, 0.212450, 0.214500]  // 5: grit_3200
    ]

    /// Loaded dynamically from bundled plata_spectral_meta.json when available, falling back to baked constants.
    private static let loadedMetaTau: [String: [String: Float]] = {
        let url = Bundle.main.url(forResource: "plata_spectral_meta", withExtension: "json", subdirectory: "SpectralLUTs")
            ?? Bundle.main.url(forResource: "plata_spectral_meta", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tauObj = root["tau"] as? [String: [String: Double]] else {
            return [:]
        }
        var out: [String: [String: Float]] = [:]
        for (k, v) in tauObj {
            out[k] = v.mapValues { Float($0) }
        }
        return out
    }()

    static func tau(stockIndex: Int, filter: OpticalColorFilter) -> Float {
        guard stockIndex >= 0, stockIndex < stockIds.count else { return 1.0 }
        let sid = stockIds[stockIndex]
        if let exact = loadedMetaTau[sid]?[filter.rawValue] {
            return exact
        }
        let row = min(max(filter.spectralRowIndex, 0), 4)
        return tauTable[stockIndex][row]
    }
}

/// Portable JSON calibration schema shared identically between iOS and Android Pro Calibration Labs.
struct StockCalibrationPack: Codable, Sendable {
    var schemaVersion: Int = 1
    var appVersion: String
    var exportedAtISO8601: String
    var notes: String
    var stocks: [String: DarkroomRecipeParams]
}

/// Represents either one of the 6 built-in classic monochrome film stocks
/// or a user-created custom recipe saved from the standalone darkroom.
struct FilmStock: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var code: String           // Short engraving shown in the camera film window (e.g. "STREET 400")
    private var rawDisplayName: String
    var iso: Int
    private var rawSummary: String
    var isCustom: Bool
    var params: DarkroomRecipeParams

    var displayName: String {
        get { isCustom ? rawDisplayName : PlataL10n.translate(rawDisplayName) }
        set { rawDisplayName = newValue }
    }

    var summary: String {
        get { PlataL10n.translate(rawSummary) }
        set { rawSummary = newValue }
    }

    enum CodingKeys: String, CodingKey {
        case id, code, iso, isCustom, params
        case rawDisplayName = "displayName"
        case rawSummary = "summary"
    }

    init(
        id: String,
        code: String,
        displayName: String,
        iso: Int,
        summary: String,
        isCustom: Bool,
        params: DarkroomRecipeParams
    ) {
        self.id = id
        self.code = code
        self.rawDisplayName = displayName
        self.iso = iso
        self.rawSummary = summary
        self.isCustom = isCustom
        self.params = params
    }

    static let builtInStocks: [FilmStock] = [
        FilmStock(
            id: "mono_m",
            code: "MONO 125",
            displayName: "裸硅微雕 125",
            iso: 125,
            summary: "德系无拜耳真黑白倾向，全光谱平权油润灰阶、丝滑高光肩与极细暗部微粒。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.420, filmWeightG: 0.360, filmWeightB: 0.220,
                blackFloor: 0.010, whiteCeil: 0.962, pivotEV: -0.10,
                baseContrast: 1.06, nu: 1.62, eps: 0.0022,
                filmSoftness: 0.02, callierQ: 0.28,
                acutanceAmount: 0.38, acutanceRadius: 4.2,
                halationThresh: 1.02, halationGlow: 0.06, halationRadiusFrac: 0.007,
                grainStrength: 0.010, grainSize: 0.74, grainClumpMix: 0.10, grainShadowFloor: 0.07,
                grainMorphology: 0.10, spectralProfileIndex: -1,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 0.22, grainLumaMode: .shadowWeighted, baseTint: .barytaWarmIvory
            )
        ),
        FilmStock(
            id: "street_hc",
            code: "HI-CON 400",
            displayName: "暗巷高反差 400",
            iso: 400,
            summary: "硬核街头机内高反差倾向，零柔化零光晕压黑切白，配全域粗粒与重暗角。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.240, filmWeightG: 0.640, filmWeightB: 0.120,
                blackFloor: 0.000, whiteCeil: 1.000, pivotEV: 0.30,
                baseContrast: 2.05, nu: 0.46, eps: 0.0006,
                filmSoftness: 0.00, callierQ: 0.34,
                acutanceAmount: 0.58, acutanceRadius: 2.0,
                halationThresh: 1.30, halationGlow: 0.00, halationRadiusFrac: 0.004,
                grainStrength: 0.068, grainSize: 1.72, grainClumpMix: 0.64, grainShadowFloor: 0.26,
                grainMorphology: 0.96, spectralProfileIndex: -1,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 1.28, grainLumaMode: .fullRange, baseTint: .carbonCoolInk
            )
        ),
        FilmStock(
            id: "street_400",
            code: "STREET 400",
            displayName: "纪实全色 400",
            iso: 400,
            summary: "经典高蓝敏立方形银盐与舒展宽容中灰，全天候耐拉纪实基准。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.180, filmWeightG: 0.350, filmWeightB: 0.470,
                blackFloor: 0.012, whiteCeil: 0.984, pivotEV: 0.02,
                baseContrast: 1.26, nu: 1.18, eps: 0.0022,
                filmSoftness: 0.12, callierQ: 0.24,
                acutanceAmount: 0.26, acutanceRadius: 2.2,
                halationThresh: 0.90, halationGlow: 0.10, halationRadiusFrac: 0.009,
                grainStrength: 0.044, grainSize: 1.45, grainClumpMix: 0.46, grainShadowFloor: 0.15,
                grainMorphology: 0.82, spectralProfileIndex: -1,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 0.22, grainLumaMode: .midtonePeak, baseTint: .neutral
            )
        ),
        FilmStock(
            id: "instant_600",
            code: "INSTANT 640",
            displayName: "暖雾相纸 640",
            iso: 640,
            summary: "一次性银盐即时相纸倾向，高抬暖乳灰黑场、柔焦乳白光晕与陈化暖棕纸基。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.260, filmWeightG: 0.440, filmWeightB: 0.300,
                blackFloor: 0.118, whiteCeil: 0.918, pivotEV: -0.16,
                baseContrast: 1.42, nu: 0.82, eps: 0.0065,
                filmSoftness: 0.44, callierQ: 0.04,
                acutanceAmount: -0.28, acutanceRadius: 2.8,
                halationThresh: 0.58, halationGlow: 0.56, halationRadiusFrac: 0.025,
                grainStrength: 0.016, grainSize: 1.08, grainClumpMix: 0.24, grainShadowFloor: 0.14,
                grainMorphology: 0.28, spectralProfileIndex: -1,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 0.94, grainLumaMode: .midtonePeak, baseTint: .polaroidWarmCream
            )
        ),
        FilmStock(
            id: "frost_100",
            code: "FROST 100",
            displayName: "冷银微霜 100",
            iso: 100,
            summary: "日系清冷细腻倾向，中高调通透锐利、亮部洁净无粒而暗部泛起波纹细粒。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.125, filmWeightG: 0.495, filmWeightB: 0.380,
                blackFloor: 0.020, whiteCeil: 0.996, pivotEV: -0.28,
                baseContrast: 1.16, nu: 1.68, eps: 0.0032,
                filmSoftness: 0.00, callierQ: 0.20,
                acutanceAmount: 0.44, acutanceRadius: 1.6,
                halationThresh: 1.08, halationGlow: 0.04, halationRadiusFrac: 0.005,
                grainStrength: 0.022, grainSize: 0.88, grainClumpMix: 0.20, grainShadowFloor: 0.16,
                grainMorphology: 0.20, spectralProfileIndex: -1,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 0.08, grainLumaMode: .shadowWeighted, baseTint: .coolSilverFrost
            )
        ),
        FilmStock(
            id: "cine_250",
            code: "CINE 250",
            displayName: "银幕柔肩 250",
            iso: 250,
            summary: "经典黑白电影负片倾向，均衡光谱、丝滑高光滚降、柔和银白溢光与深沉硒调暗位。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.340, filmWeightG: 0.400, filmWeightB: 0.260,
                blackFloor: 0.042, whiteCeil: 0.912, pivotEV: 0.04,
                baseContrast: 0.96, nu: 1.36, eps: 0.0038,
                filmSoftness: 0.22, callierQ: 0.22,
                acutanceAmount: 0.10, acutanceRadius: 6.4,
                halationThresh: 0.56, halationGlow: 0.64, halationRadiusFrac: 0.028,
                grainStrength: 0.032, grainSize: 1.28, grainClumpMix: 0.36, grainShadowFloor: 0.12,
                grainMorphology: 0.60, spectralProfileIndex: -1,
                toning: .selenium, defaultFilter: .off,
                vignetteStrength: 0.38, grainLumaMode: .midtonePeak, baseTint: .cinemaTealTungsten
            )
        ),
        FilmStock(
            id: "grit_3200",
            code: "GRIT 3200",
            displayName: "夜航迫冲 3200",
            iso: 3200,
            summary: "暗光迫冲粗粒乳剂，微抬烟熏底雾、全域粗大有机团簇颗粒与夜景柔光灯晕。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.150, filmWeightG: 0.300, filmWeightB: 0.550,
                blackFloor: 0.064, whiteCeil: 0.952, pivotEV: 0.14,
                baseContrast: 1.44, nu: 0.84, eps: 0.0056,
                filmSoftness: 0.28, callierQ: 0.22,
                acutanceAmount: -0.08, acutanceRadius: 2.4,
                halationThresh: 0.60, halationGlow: 0.50, halationRadiusFrac: 0.022,
                grainStrength: 0.096, grainSize: 2.45, grainClumpMix: 0.80, grainShadowFloor: 0.34,
                grainMorphology: 0.88, spectralProfileIndex: -1,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 0.62, grainLumaMode: .fullRange, baseTint: .smokyOliveCharcoal
            )
        ),
        FilmStock(
            id: "infra_400",
            code: "INFRA 400",
            displayName: "红外梦境 400",
            iso: 400,
            summary: "720nm 经典红外银盐倾向，树叶如雪发白、天空沉如墨砚，伴无防光晕层柔白光晕与空灵粗粒。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.0, shadows: 0.0, grade: 0.0, grain: 0.0,
                filmWeightR: 0.820, filmWeightG: 0.180, filmWeightB: 0.000,
                blackFloor: 0.004, whiteCeil: 0.996, pivotEV: 0.04,
                baseContrast: 1.38, nu: 1.04, eps: 0.0016,
                filmSoftness: 0.16, callierQ: 0.18,
                acutanceAmount: 0.18, acutanceRadius: 2.2,
                halationThresh: 0.54, halationGlow: 0.68, halationRadiusFrac: 0.028,
                grainStrength: 0.046, grainSize: 1.54, grainClumpMix: 0.50, grainShadowFloor: 0.15,
                grainMorphology: 0.76, spectralProfileIndex: -2,
                toning: .silver, defaultFilter: .off,
                vignetteStrength: 0.44, grainLumaMode: .midtonePeak, baseTint: .infraredRosePearl
            )
        )
    ]

    /// Read-only legacy emulsion definitions kept for lossless decoding of existing user vaults & shared recipe QR codes.
    static let legacyRetiredStocks: [FilmStock] = [
        FilmStock(
            id: "pan_50", code: "PAN 50", displayName: "极细银盐 50", iso: 50,
            summary: "早截止全色乳剂，极净深黑与高频蚀刻锐度，近零光晕。", isCustom: false,
            params: DarkroomRecipeParams(
                filmWeightR: 0.15, filmWeightG: 0.34, filmWeightB: 0.51,
                blackFloor: 0.004, whiteCeil: 0.996, pivotEV: -0.02, baseContrast: 1.28, nu: 1.35, eps: 0.0012,
                filmSoftness: 0.04, callierQ: 0.06, acutanceAmount: 0.22, acutanceRadius: 1.2,
                halationThresh: 1.15, halationGlow: 0.04, halationRadiusFrac: 0.004,
                grainStrength: 0.012, grainSize: 0.8, grainClumpMix: 0.15, grainShadowFloor: 0.06,
                grainMorphology: 0.12, spectralProfileIndex: 0, toning: .silver, defaultFilter: .off
            )
        ),
        FilmStock(
            id: "ortho_100", code: "ORTHO 100", displayName: "正色人像 100", iso: 100,
            summary: "红光盲正色光谱，压深红唇砖墙并雕塑肌理，配暖调巴莱塔。", isCustom: false,
            params: DarkroomRecipeParams(
                filmWeightR: 0.01, filmWeightG: 0.44, filmWeightB: 0.55,
                blackFloor: 0.008, whiteCeil: 0.988, pivotEV: -0.05, baseContrast: 1.14, nu: 1.40, eps: 0.0018,
                filmSoftness: 0.08, callierQ: 0.08, acutanceAmount: 0.18, acutanceRadius: 1.4,
                halationThresh: 1.15, halationGlow: 0.04, halationRadiusFrac: 0.004,
                grainStrength: 0.016, grainSize: 0.9, grainClumpMix: 0.18, grainShadowFloor: 0.08,
                grainMorphology: 0.16, spectralProfileIndex: 1, toning: .warm, defaultFilter: .off
            )
        ),
        FilmStock(
            id: "noir_1600", code: "NOIR 1600", displayName: "迫冲暗光 1600", iso: 1600,
            summary: "迫冲两档死黑剪影与凌厉陡升反差，团簇颗粒伴高反差白晕。", isCustom: false,
            params: DarkroomRecipeParams(
                filmWeightR: 0.19, filmWeightG: 0.39, filmWeightB: 0.42,
                blackFloor: 0.003, whiteCeil: 0.994, pivotEV: 0.32, baseContrast: 1.38, nu: 0.58, eps: 0.0012,
                filmSoftness: 0.28, callierQ: 0.30, acutanceAmount: 0.24, acutanceRadius: 3.0,
                halationThresh: 0.78, halationGlow: 0.28, halationRadiusFrac: 0.012,
                grainStrength: 0.062, grainSize: 1.9, grainClumpMix: 0.55, grainShadowFloor: 0.08,
                grainMorphology: 0.90, spectralProfileIndex: 4, toning: .selenium, defaultFilter: .off
            )
        ),
        FilmStock(
            id: "deep_sky_r25", code: "SKY R25", displayName: "墨空巨石", iso: 200,
            summary: "经典深红滤镜高反差风光归档配方。", isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.8, shadows: -1.2, grade: 2.2, grain: -0.5,
                filmWeightR: 0.21, filmWeightG: 0.38, filmWeightB: 0.41,
                blackFloor: 0.004, whiteCeil: 0.992, pivotEV: 0.04, baseContrast: 1.24, nu: 1.15, eps: 0.0016,
                filmSoftness: 0.08, callierQ: 0.24, acutanceAmount: 0.26, acutanceRadius: 1.8,
                halationThresh: 0.96, halationGlow: 0.10, halationRadiusFrac: 0.007,
                grainStrength: 0.024, grainSize: 1.2, grainClumpMix: 0.28, grainShadowFloor: 0.08,
                grainMorphology: 0.48, spectralProfileIndex: 2, toning: .silver, defaultFilter: .r25
            )
        ),
        FilmStock(
            id: "selenium_gallery", code: "SELENIUM", displayName: "硒调典藏", iso: 100,
            summary: "经典硒调归档配方。", isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.8, shadows: -1.4, grade: 1.6, grain: -1.0,
                filmWeightR: 0.15, filmWeightG: 0.34, filmWeightB: 0.51,
                blackFloor: 0.003, whiteCeil: 0.994, pivotEV: 0.02, baseContrast: 1.26, nu: 1.25, eps: 0.0014,
                filmSoftness: 0.06, callierQ: 0.14, acutanceAmount: 0.24, acutanceRadius: 1.5,
                halationThresh: 1.05, halationGlow: 0.08, halationRadiusFrac: 0.005,
                grainStrength: 0.014, grainSize: 0.85, grainClumpMix: 0.16, grainShadowFloor: 0.06,
                grainMorphology: 0.18, spectralProfileIndex: 0, toning: .selenium, defaultFilter: .y2
            )
        ),
        FilmStock(
            id: "warm_baryta", code: "BARYTA", displayName: "暖调人文", iso: 200,
            summary: "经典暖调归档配方。", isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.6, shadows: 0.9, grade: 0.8, grain: 0.4,
                filmWeightR: 0.21, filmWeightG: 0.38, filmWeightB: 0.41,
                blackFloor: 0.016, whiteCeil: 0.976, pivotEV: -0.04, baseContrast: 1.06, nu: 1.24, eps: 0.0024,
                filmSoftness: 0.16, callierQ: 0.20, acutanceAmount: 0.18, acutanceRadius: 2.0,
                halationThresh: 0.90, halationGlow: 0.15, halationRadiusFrac: 0.009,
                grainStrength: 0.030, grainSize: 1.35, grainClumpMix: 0.32, grainShadowFloor: 0.11,
                grainMorphology: 0.64, spectralProfileIndex: 2, toning: .warm, defaultFilter: .o2
            )
        ),
        FilmStock(
            id: "high_key_air", code: "AIR 100", displayName: "海天留白", iso: 100,
            summary: "经典高调归档配方。", isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 2.2, shadows: 2.6, grade: -0.9, grain: -1.6,
                filmWeightR: 0.15, filmWeightG: 0.34, filmWeightB: 0.51,
                blackFloor: 0.022, whiteCeil: 0.998, pivotEV: -0.22, baseContrast: 0.92, nu: 1.42, eps: 0.0028,
                filmSoftness: 0.05, callierQ: 0.06, acutanceAmount: 0.14, acutanceRadius: 1.2,
                halationThresh: 1.08, halationGlow: 0.06, halationRadiusFrac: 0.005,
                grainStrength: 0.010, grainSize: 0.75, grainClumpMix: 0.12, grainShadowFloor: 0.05,
                grainMorphology: 0.10, spectralProfileIndex: 0, toning: .silver, defaultFilter: .g11
            )
        )
    ]

    static func findByIdIncludingLegacy(_ id: String) -> FilmStock? {
        builtInStocks.first(where: { $0.id == id })
            ?? legacyRetiredStocks.first(where: { $0.id == id })
    }

    static func migratedActiveStockId(for legacyId: String) -> String {
        if builtInStocks.contains(where: { $0.id == legacyId }) {
            return legacyId
        }
        switch legacyId {
        case "pan_50", "high_key_air", "selenium_gallery": return "frost_100"
        case "noir_1600", "deep_sky_r25":                  return "street_hc"
        case "ortho_100":                                  return "mono_m"
        case "warm_baryta":                                return "instant_600"
        default:                                           return "street_400"
        }
    }
}

/// Manages built-in film stocks, non-destructive Pro Calibration Lab overrides,
/// and user-saved custom darkroom recipes.
@MainActor
final class RecipeStore: ObservableObject {
    @Published private(set) var stocks: [FilmStock] = []
    @Published var selectedStockId: String = "street_400"
    @Published private(set) var calibrationOverrides: [String: DarkroomRecipeParams] = [:]
    /// Persisted Darkroom Quick Toning Card shortcuts (`1 -> R1`, `2 -> R2`, `3 -> R3`).
    @Published private(set) var pinnedToningCardSlots: [Int: String] = [:]

    private let customKey = "plata_custom_recipes_v1"
    private let selectedKey = "plata_selected_stock_id_v1"
    private let calibrationKey = "plata_pro_calibration_overrides_v1"
    private let pinnedToningKey = "plata_pinned_toning_cards_v1"

    init() {
        load()
    }

    var hasCalibrationOverrides: Bool {
        !calibrationOverrides.isEmpty
    }

    var selectedStock: FilmStock {
        stocks.first(where: { $0.id == selectedStockId && !$0.isCustom })
            ?? stocks.first(where: { $0.id == "street_400" })
            ?? stocks.first(where: { !$0.isCustom })
            ?? FilmStock.builtInStocks[2]
    }

    func selectStock(_ id: String) {
        selectedStockId = id
        UserDefaults.standard.set(id, forKey: selectedKey)
    }

    /// Saves a non-destructive Pro Photographer calibration override for a built-in stock.
    func updateBuiltInCalibration(stockId: String, params: DarkroomRecipeParams) {
        guard FilmStock.builtInStocks.contains(where: { $0.id == stockId }) else { return }
        calibrationOverrides[stockId] = params
        persistCalibrationOverrides()
        load()
    }

    func resetBuiltInCalibration(stockId: String) {
        calibrationOverrides.removeValue(forKey: stockId)
        persistCalibrationOverrides()
        load()
    }

    func resetAllCalibrations() {
        calibrationOverrides.removeAll()
        persistCalibrationOverrides()
        load()
    }

    func exportCalibrationJSON(notes: String = "") throws -> String {
        var map: [String: DarkroomRecipeParams] = [:]
        for base in FilmStock.builtInStocks {
            map[base.id] = calibrationOverrides[base.id] ?? base.params
        }
        let pack = StockCalibrationPack(
            schemaVersion: 1,
            appVersion: LaunchDiagnosticsLogger.appVersion,
            exportedAtISO8601: ISO8601DateFormatter().string(from: Date()),
            notes: notes.isEmpty ? "Ag47 Pro Photographer Sensitometric Calibration Profile" : notes,
            stocks: map
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(pack)
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    func importCalibrationJSON(_ jsonString: String) throws -> Int {
        guard let data = jsonString.data(using: .utf8) else {
            throw NSError(domain: "PLATA.Calibration", code: 1, userInfo: [NSLocalizedDescriptionKey: "JSON 文本编码无效"])
        }
        let pack = try JSONDecoder().decode(StockCalibrationPack.self, from: data)
        var applied = 0
        for base in FilmStock.builtInStocks {
            if let incoming = pack.stocks[base.id] {
                var clean = incoming
                // Preserve built-in spectral profile index if omitted
                if clean.spectralProfileIndex < 0 {
                    clean.spectralProfileIndex = base.params.spectralProfileIndex
                }
                calibrationOverrides[base.id] = clean
                applied += 1
            }
        }
        guard applied > 0 else {
            throw NSError(domain: "PLATA.Calibration", code: 2, userInfo: [NSLocalizedDescriptionKey: "未在 JSON 中找到有效的 Ag47 胶卷校准条目"])
        }
        persistCalibrationOverrides()
        load()
        return applied
    }

    func saveCustomRecipe(name: String, basedOn stock: FilmStock, params: DarkroomRecipeParams) -> FilmStock {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = trimmed.isEmpty ? "MY \(customRecipes().count + 1)" : String(trimmed.prefix(12)).uppercased()
        let newStock = FilmStock(
            id: "custom_\(UUID().uuidString.prefix(8))",
            code: code,
            displayName: trimmed.isEmpty ? "自定义配方 \(customRecipes().count + 1)" : trimmed,
            iso: stock.iso,
            summary: "保存自 Ag47 独立银盐暗房的个人调色卡。",
            isCustom: true,
            params: params
        )
        var customs = customRecipes()
        customs.insert(newStock, at: 0)
        persistCustomRecipes(customs)
        load()
        autoPinIfSlotFree(newStock.id)
        return newStock
    }

    func importSharedRecipe(_ payload: PlataRecipePayload) -> FilmStock {
        let base = payload.resolvedBaseStock
        let params = payload.toDarkroomParams()
        let displayTitle = payload.displayTitle
        let code = String(displayTitle.prefix(12)).uppercased()
        let newStock = FilmStock(
            id: "custom_\(UUID().uuidString.prefix(8))",
            code: code,
            displayName: displayTitle,
            iso: base.iso,
            summary: "导入自离线暗房配方卡（基于 \(base.code) · \(payload.resolvedFilter.rawValue) · \(payload.resolvedChemistry.shortZh)显影）。",
            isCustom: true,
            params: params
        )
        var customs = customRecipes()
        customs.insert(newStock, at: 0)
        persistCustomRecipes(customs)
        load()
        autoPinIfSlotFree(newStock.id)
        return newStock
    }

    func deleteCustomRecipe(id: String) {
        let customs = customRecipes().filter { $0.id != id }
        persistCustomRecipes(customs)
        var changedPin = false
        for (slot, pinnedId) in pinnedToningCardSlots where pinnedId == id {
            pinnedToningCardSlots.removeValue(forKey: slot)
            changedPin = true
        }
        if changedPin {
            persistPinnedToningCardSlots()
        }
        load()
        if selectedStockId == id {
            selectStock("street_400")
        }
    }

    @discardableResult
    func renameCustomRecipe(id: String, newName: String) -> FilmStock? {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var customs = customRecipes()
        guard let idx = customs.firstIndex(where: { $0.id == id }) else { return nil }
        let safeTitle = String(trimmed.prefix(16))
        customs[idx].displayName = safeTitle
        customs[idx].code = String(safeTitle.prefix(12)).uppercased()
        let updated = customs[idx]
        persistCustomRecipes(customs)
        load()
        return updated
    }

    // MARK: - Darkroom Quick Toning Card Shortcuts (R1 / R2 / R3)

    func pinnedToningCard(slot: Int) -> FilmStock? {
        guard let id = pinnedToningCardSlots[slot] else { return nil }
        return stocks.first(where: { $0.id == id && $0.isCustom })
    }

    func pinnedSlot(for cardId: String) -> Int? {
        for slot in 1...3 {
            if pinnedToningCardSlots[slot] == cardId { return slot }
        }
        return nil
    }

    func pinToningCard(_ cardId: String, toSlot slot: Int) {
        guard (1...3).contains(slot) else { return }
        for (existingSlot, existingId) in pinnedToningCardSlots where existingId == cardId {
            pinnedToningCardSlots.removeValue(forKey: existingSlot)
        }
        pinnedToningCardSlots[slot] = cardId
        persistPinnedToningCardSlots()
    }

    func unpinToningCard(slot: Int) {
        pinnedToningCardSlots.removeValue(forKey: slot)
        persistPinnedToningCardSlots()
    }

    @discardableResult
    func toggleQuickPin(for cardId: String, preferredSlot: Int? = nil) -> Int? {
        if let preferred = preferredSlot, (1...3).contains(preferred) {
            if pinnedToningCardSlots[preferred] == cardId {
                unpinToningCard(slot: preferred)
                return nil
            }
            pinToningCard(cardId, toSlot: preferred)
            return preferred
        }
        if let existing = pinnedSlot(for: cardId) {
            unpinToningCard(slot: existing)
            return nil
        }
        for slot in 1...3 where pinnedToningCard(slot: slot) == nil {
            pinToningCard(cardId, toSlot: slot)
            return slot
        }
        pinToningCard(cardId, toSlot: 3)
        return 3
    }

    private func autoPinIfSlotFree(_ cardId: String) {
        guard pinnedSlot(for: cardId) == nil else { return }
        for slot in 1...3 where pinnedToningCard(slot: slot) == nil {
            pinToningCard(cardId, toSlot: slot)
            return
        }
    }

    private func loadPinnedToningCardSlots(validIds: Set<String>) -> [Int: String] {
        guard let data = UserDefaults.standard.data(forKey: pinnedToningKey),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        var out: [Int: String] = [:]
        for (k, v) in raw {
            if let slot = Int(k), (1...3).contains(slot), validIds.contains(v) {
                out[slot] = v
            }
        }
        return out
    }

    private func persistPinnedToningCardSlots() {
        var raw: [String: String] = [:]
        for (slot, id) in pinnedToningCardSlots {
            raw[String(slot)] = id
        }
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: pinnedToningKey)
        }
    }

    private func customRecipes() -> [FilmStock] {
        guard let data = UserDefaults.standard.data(forKey: customKey),
              let decoded = try? JSONDecoder().decode([FilmStock].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persistCustomRecipes(_ list: [FilmStock]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: customKey)
        }
    }

    private func loadCalibrationOverrides() -> [String: DarkroomRecipeParams] {
        guard let data = UserDefaults.standard.data(forKey: calibrationKey),
              let decoded = try? JSONDecoder().decode([String: DarkroomRecipeParams].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func persistCalibrationOverrides() {
        if let data = try? JSONEncoder().encode(calibrationOverrides) {
            UserDefaults.standard.set(data, forKey: calibrationKey)
        }
    }

    private func load() {
        if calibrationOverrides.isEmpty {
            let stored = loadCalibrationOverrides()
            if !stored.isEmpty {
                calibrationOverrides = stored
            }
        }
        let resolvedBuiltIns = FilmStock.builtInStocks.map { base -> FilmStock in
            if let overrideParams = calibrationOverrides[base.id] {
                var copy = base
                copy.params = overrideParams
                return copy
            }
            return base
        }
        let loadedCustoms = customRecipes()
        stocks = resolvedBuiltIns + loadedCustoms
        let validCustomIds = Set(loadedCustoms.map { $0.id })
        pinnedToningCardSlots = loadPinnedToningCardSlots(validIds: validCustomIds)
        if let saved = UserDefaults.standard.string(forKey: selectedKey) {
            if stocks.contains(where: { $0.id == saved }) {
                selectedStockId = saved
            } else {
                selectedStockId = FilmStock.migratedActiveStockId(for: saved)
            }
        } else {
            selectedStockId = "street_400"
        }
    }
}

/// Persistent camera body memory preset (M1 / M2 / M3) capturing the active shooting configuration.
struct CameraMemoryPreset: Codable, Equatable, Sendable {
    var slotIndex: Int // 0 = M1, 1 = M2, 2 = M3
    var stockId: String
    var filterRaw: String
    var formatRaw: String
    var evBias: Float
    var focalMM: Int
    var flashModeRaw: String
    var timerSec: Int
    var isManualFocus: Bool

    var label: String { "M\(slotIndex + 1)" }

    var resolvedFilter: OpticalColorFilter {
        OpticalColorFilter(rawValue: filterRaw) ?? .off
    }

    var resolvedFormat: EaselFormat {
        EaselFormat(rawValue: formatRaw) ?? .threeFour
    }

    var resolvedTimer: SelfTimerMode {
        SelfTimerMode(rawValue: timerSec) ?? .off
    }

    static let defaults: [CameraMemoryPreset] = [
        CameraMemoryPreset(
            slotIndex: 0,
            stockId: "mono_m",
            filterRaw: OpticalColorFilter.off.rawValue,
            formatRaw: EaselFormat.threeFour.rawValue,
            evBias: 0.0,
            focalMM: 35,
            flashModeRaw: "AUTO",
            timerSec: 0,
            isManualFocus: false
        ),
        CameraMemoryPreset(
            slotIndex: 1,
            stockId: "street_400",
            filterRaw: OpticalColorFilter.off.rawValue,
            formatRaw: EaselFormat.threeFour.rawValue,
            evBias: 0.0,
            focalMM: 50,
            flashModeRaw: "OFF",
            timerSec: 0,
            isManualFocus: false
        ),
        CameraMemoryPreset(
            slotIndex: 2,
            stockId: "street_hc",
            filterRaw: OpticalColorFilter.off.rawValue,
            formatRaw: EaselFormat.threeTwo.rawValue,
            evBias: -0.3,
            focalMM: 28,
            flashModeRaw: "OFF",
            timerSec: 0,
            isManualFocus: false
        )
    ]
}

@MainActor
final class CameraMemoryStore: ObservableObject {
    static let shared = CameraMemoryStore()

    private let storageKey = "ag47_camera_memory_presets_v290"
    private let activeSlotKey = "ag47_camera_memory_active_slot_v291"

    @Published var slots: [CameraMemoryPreset] = CameraMemoryPreset.defaults
    /// `nil` = Free shooting mode ("M", no active preset); `0, 1, 2` = M1, M2, M3.
    @Published var activeSlotIndex: Int? = nil

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([CameraMemoryPreset].self, from: data),
           decoded.count == 3 {
            self.slots = decoded
        }
        if let savedIdx = UserDefaults.standard.object(forKey: activeSlotKey) as? Int,
           (0..<3).contains(savedIdx) {
            self.activeSlotIndex = savedIdx
        } else {
            self.activeSlotIndex = nil
        }
    }

    var activePreset: CameraMemoryPreset? {
        guard let idx = activeSlotIndex, slots.indices.contains(idx) else { return nil }
        return slots[idx]
    }

    var buttonLabel: String {
        guard let idx = activeSlotIndex else { return "M" }
        return "M\(idx + 1)"
    }

    /// Cycles cleanly: M (nil) -> M1 (0) -> M2 (1) -> M3 (2) -> M (nil reset).
    func cycleNext() -> CameraMemoryPreset? {
        if let cur = activeSlotIndex {
            if cur >= 2 {
                activeSlotIndex = nil
                UserDefaults.standard.removeObject(forKey: activeSlotKey)
                return nil
            } else {
                let next = cur + 1
                activeSlotIndex = next
                UserDefaults.standard.set(next, forKey: activeSlotKey)
                return slots[next]
            }
        } else {
            activeSlotIndex = 0
            UserDefaults.standard.set(0, forKey: activeSlotKey)
            return slots[0]
        }
    }

    func saveCurrent(_ preset: CameraMemoryPreset) {
        let idx = min(max(preset.slotIndex, 0), slots.count - 1)
        var updated = preset
        updated.slotIndex = idx
        slots[idx] = updated
        activeSlotIndex = idx
        UserDefaults.standard.set(idx, forKey: activeSlotKey)
        if let encoded = try? JSONEncoder().encode(slots) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}
