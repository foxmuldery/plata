import Foundation
import SwiftUI

/// 9-language photography & darkroom terminology localization engine for PLATA.
/// Uses authentic silver-gelatin terminology across major photography markets:
/// zh-Hans, zh-Hant, en, ja, ko, de, fr, es, it (with automatic system locale resolution).
enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "AUTO"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en     = "en"
    case ja     = "ja"
    case ko     = "ko"
    case de     = "de"
    case fr     = "fr"
    case es     = "es"
    case it     = "it"

    var id: String { rawValue }

    var nativeLabel: String {
        switch self {
        case .system: return "跟随系统 · Auto"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en:     return "English"
        case .ja:     return "日本語"
        case .ko:     return "한국어"
        case .de:     return "Deutsch"
        case .fr:     return "Français"
        case .es:     return "Español"
        case .it:     return "Italiano"
        }
    }

    var shortBadge: String {
        switch self {
        case .system: return "AUTO"
        case .zhHans: return "简中"
        case .zhHant: return "繁中"
        case .en:     return "EN"
        case .ja:     return "日本語"
        case .ko:     return "한국어"
        case .de:     return "DE"
        case .fr:     return "FR"
        case .es:     return "ES"
        case .it:     return "IT"
        }
    }

    /// Resolves `.system` against `Locale.preferredLanguages` into one of the 9 concrete locales.
    var resolvedConcrete: AppLanguage {
        guard self == .system else { return self }
        let pref = Locale.preferredLanguages.first?.lowercased() ?? "en"
        if pref.hasPrefix("zh-hant") || pref.hasPrefix("zh-tw") || pref.hasPrefix("zh-hk") || pref.hasPrefix("zh-mo") {
            return .zhHant
        }
        if pref.hasPrefix("zh") { return .zhHans }
        if pref.hasPrefix("ja") { return .ja }
        if pref.hasPrefix("ko") { return .ko }
        if pref.hasPrefix("de") { return .de }
        if pref.hasPrefix("fr") { return .fr }
        if pref.hasPrefix("es") { return .es }
        if pref.hasPrefix("it") { return .it }
        return .en
    }

    func next() -> AppLanguage {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Curated terminology keys for PLATA's Camera, Darkroom, Film Catalog, Settings & RAW Guide.
enum L10nKey: String, Sendable {
    // Navigation & Sections
    case cameraBack
    case importPhoto
    case darkroomTitle
    case filmCatalogSub
    case importRecipe
    case settingsTitle
    case rawPipelineTitle
    case rawPipelineGuideLink
    case languageTitle
    case paperBoxLabel

    // Darkroom Controls (Authentic Silver-Gelatin Terminology)
    case highlights
    case shadows
    case grade
    case grain
    case dodgeBurn
    case dualCard
    case toningSilver
    case toningSelenium
    case toningWarm
    case chemStandard
    case chemTwoBath
    case chemTwoTray
    case chemSplitGrade
    case matFull
    case matMuseum
    case matCarrier
    case recipeCard
    case exposePrint

    // Camera Controls
    case formatLabel
    case filterLabel
    case volumeShutterTitle
    case horizonLevelTitle
    case selfTimerTitle
    case orientationTitle
}

private final class L10nBundleToken {}

@MainActor
final class PlataL10n: ObservableObject {
    static let shared = PlataL10n()
    private let storageKey = "plata_app_language_v1"

    /// Thread-safe mirror of active resolved concrete locale for non-MainActor model getters.
    private nonisolated(unsafe) static var cachedLocale: AppLanguage = .en
    private nonisolated static let localeLock = NSLock()

    /// Loaded once from bundled `plata_l10n_9lang.json`: [zhHans: [langCode: translation]].
    nonisolated static let phraseTable: [String: [String: String]] = {
        let bundles = [Bundle.main, Bundle(for: L10nBundleToken.self)]
        for bundle in bundles {
            if let url = bundle.url(forResource: "plata_l10n_9lang", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([String: [String: String]].self, from: data) {
                return decoded
            }
        }
        return [:]
    }()

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: storageKey)
            Self.setCachedLocale(language.resolvedConcrete)
        }
    }

    private init() {
        let initial: AppLanguage
        if let raw = UserDefaults.standard.string(forKey: storageKey),
           let parsed = AppLanguage(rawValue: raw) {
            initial = parsed
        } else {
            initial = .system
        }
        self.language = initial
        Self.setCachedLocale(initial.resolvedConcrete)
    }

    private nonisolated static func setCachedLocale(_ locale: AppLanguage) {
        localeLock.lock()
        cachedLocale = locale
        localeLock.unlock()
    }

    nonisolated static var currentResolvedLocale: AppLanguage {
        localeLock.lock()
        let v = cachedLocale
        localeLock.unlock()
        return v
    }

    var activeLocale: AppLanguage {
        language.resolvedConcrete
    }

    func t(_ key: L10nKey) -> String {
        Self.string(for: key, in: activeLocale)
    }

    func tr(_ zhHans: String) -> String {
        Self.translate(zhHans, in: activeLocale)
    }

    func trf(_ template: String, _ args: CVarArg...) -> String {
        let localizedTemplate = Self.translate(template, in: activeLocale)
        return String(format: localizedTemplate, arguments: args)
    }

    nonisolated static func translate(_ zhHans: String, in lang: AppLanguage? = nil) -> String {
        let c = (lang ?? currentResolvedLocale).resolvedConcrete
        if c == .zhHans { return zhHans }
        guard let row = phraseTable[zhHans] else { return zhHans }
        return row[c.rawValue] ?? row["en"] ?? zhHans
    }

    nonisolated static func translateFormat(_ template: String, in lang: AppLanguage? = nil, _ args: CVarArg...) -> String {
        let localizedTemplate = translate(template, in: lang)
        return String(format: localizedTemplate, arguments: args)
    }

    nonisolated static func string(for key: L10nKey, in lang: AppLanguage) -> String {
        let c = lang.resolvedConcrete
        switch key {
        case .cameraBack:
            switch c {
            case .zhHans, .zhHant: return "相机"
            case .en: return "Camera"
            case .ja: return "カメラ"
            case .ko: return "카메라"
            case .de: return "Kamera"
            case .fr: return "Appareil"
            case .es: return "Cámara"
            case .it: return "Fotocamera"
            case .system: return "Camera"
            }
        case .importPhoto:
            switch c {
            case .zhHans: return "导入"
            case .zhHant: return "匯入"
            case .en: return "Import"
            case .ja: return "読込"
            case .ko: return "가져오기"
            case .de: return "Import"
            case .fr: return "Importer"
            case .es: return "Importar"
            case .it: return "Importa"
            case .system: return "Import"
            }
        case .darkroomTitle:
            switch c {
            case .zhHans, .zhHant: return "银盐暗房"
            case .en: return "Silver Darkroom"
            case .ja: return "銀塩暗室"
            case .ko: return "은염 암실"
            case .de: return "Dunkelkammer"
            case .fr: return "Chambre noire"
            case .es: return "Cuarto oscuro"
            case .it: return "Camera oscura"
            case .system: return "Silver Darkroom"
            }
        case .filmCatalogSub:
            switch c {
            case .zhHans: return "实体胶卷盒 · 实时风格对比"
            case .zhHant: return "實體底片盒 · 即時風格對比"
            case .en: return "Physical Film Cartons · Live A/B"
            case .ja: return "フィルムパッケージ · リアルタイム比較"
            case .ko: return "필름 패키지 · 실시간 A/B 비교"
            case .de: return "Filmkartons · Live-Vergleich"
            case .fr: return "Boîtes de pellicule · Comparaison"
            case .es: return "Carretes físicos · Comparación"
            case .it: return "Pellicole fisiche · Confronto"
            case .system: return "Physical Film Cartons · Live A/B"
            }
        case .importRecipe:
            switch c {
            case .zhHans: return "导入"
            case .zhHant: return "匯入"
            case .en: return "Import"
            case .ja: return "取込"
            case .ko: return "불러오기"
            case .de: return "Import"
            case .fr: return "Importer"
            case .es: return "Importar"
            case .it: return "Importa"
            case .system: return "Import"
            }
        case .settingsTitle:
            switch c {
            case .zhHans: return "机身设置与诊断"
            case .zhHant: return "機身設定與診斷"
            case .en: return "Instrument & Diagnostics"
            case .ja: return "機器設定・診断"
            case .ko: return "기기 설정 및 진단"
            case .de: return "Gerät & Diagnose"
            case .fr: return "Boîtier & Diagnostics"
            case .es: return "Ajustes y diagnóstico"
            case .it: return "Strumento e diagnostica"
            case .system: return "Instrument & Diagnostics"
            }
        case .rawPipelineTitle:
            switch c {
            case .zhHans: return "原生 RAW 采集管线"
            case .zhHant: return "原生 RAW 擷取管線"
            case .en: return "Native RAW Pipeline"
            case .ja: return "ネイティブ RAW 収録"
            case .ko: return "네이티브 RAW 파이프라인"
            case .de: return "Native RAW-Pipeline"
            case .fr: return "Pipeline RAW natif"
            case .es: return "Flujo RAW nativo"
            case .it: return "Pipeline RAW nativa"
            case .system: return "Native RAW Pipeline"
            }
        case .rawPipelineGuideLink:
            switch c {
            case .zhHans: return "原理详解"
            case .zhHant: return "原理詳解"
            case .en: return "Guide"
            case .ja: return "詳細ガイド"
            case .ko: return "원리 안내"
            case .de: return "Anleitung"
            case .fr: return "Guide"
            case .es: return "Guía"
            case .it: return "Guida"
            case .system: return "Guide"
            }
        case .languageTitle:
            switch c {
            case .zhHans: return "界面语言（9 语种暗房术语）"
            case .zhHant: return "介面語言（9 語種暗房術語）"
            case .en: return "Interface Language (9 Locales)"
            case .ja: return "表示言語（暗室専門用語対応）"
            case .ko: return "인터페이스 언어 (암실 전문 용어)"
            case .de: return "Sprache (Dunkelkammer-Begriffe)"
            case .fr: return "Langue (Termes argentiques)"
            case .es: return "Idioma (Términos de laboratorio)"
            case .it: return "Lingua (Terminologia camera oscura)"
            case .system: return "Interface Language"
            }
        case .paperBoxLabel:
            switch c {
            case .zhHans: return "24 张免费试印相纸盒 · 一次买断绝无订阅"
            case .zhHant: return "24 張免費試印相紙盒 · 一次買斷絕無訂閱"
            case .en: return "24-Sheet Trial Box · One-Time Unlock, Zero Sub"
            case .ja: return "24枚テスト印画紙付 · 買い切り（サブスクなし）"
            case .ko: return "24매 테스트 인화지 · 평생 1회 구매 (구독 없음)"
            case .de: return "24-Blatt Testbox · Einmalkauf, kein Abo"
            case .fr: return "Boîte 24 tirages · Achat unique, sans abonnement"
            case .es: return "Caja 24 copias · Pago único, sin suscripción"
            case .it: return "Scatola 24 stampe · Acquisto unico, zero abbonamenti"
            case .system: return "24-Sheet Trial Box · One-Time Unlock"
            }
        case .highlights:
            switch c {
            case .zhHans, .zhHant: return "高光"
            case .en: return "Highs"
            case .ja: return "ハイライト"
            case .ko: return "하이라이트"
            case .de: return "Lichter"
            case .fr: return "Hautes lum."
            case .es: return "Altas luces"
            case .it: return "Alte luci"
            case .system: return "Highs"
            }
        case .shadows:
            switch c {
            case .zhHans, .zhHant: return "低光"
            case .en: return "Shadows"
            case .ja: return "シャドウ"
            case .ko: return "섀도우"
            case .de: return "Tiefen"
            case .fr: return "Ombres"
            case .es: return "Sombras"
            case .it: return "Ombre"
            case .system: return "Shadows"
            }
        case .grade:
            switch c {
            case .zhHans, .zhHant: return "反差"
            case .en: return "Grade"
            case .ja: return "号数"
            case .ko: return "호수"
            case .de: return "Gradation"
            case .fr: return "Grade"
            case .es: return "Grado"
            case .it: return "Grado"
            case .system: return "Grade"
            }
        case .grain:
            switch c {
            case .zhHans: return "颗粒"
            case .zhHant: return "顆粒"
            case .en: return "Grain"
            case .ja: return "粒状"
            case .ko: return "입자"
            case .de: return "Korn"
            case .fr: return "Grain"
            case .es: return "Grano"
            case .it: return "Grana"
            case .system: return "Grain"
            }
        case .dodgeBurn:
            switch c {
            case .zhHans: return "加减"
            case .zhHant: return "加減"
            case .en: return "D&B"
            case .ja: return "覆焼"
            case .ko: return "닷지"
            case .de: return "D&B"
            case .fr: return "Maq."
            case .es: return "D&B"
            case .it: return "D&B"
            case .system: return "D&B"
            }
        case .dualCard:
            switch c {
            case .zhHans: return "双图"
            case .zhHant: return "雙圖"
            case .en: return "Card"
            case .ja: return "処方"
            case .ko: return "카드"
            case .de: return "Karte"
            case .fr: return "Fiche"
            case .es: return "Ficha"
            case .it: return "Scheda"
            case .system: return "Card"
            }
        case .toningSilver:
            switch c {
            case .zhHans: return "纯银"
            case .zhHant: return "純銀"
            case .en: return "Silver"
            case .ja: return "純銀"
            case .ko: return "순은"
            case .de: return "Silber"
            case .fr: return "Argent"
            case .es: return "Plata"
            case .it: return "Argento"
            case .system: return "Silver"
            }
        case .toningSelenium:
            switch c {
            case .zhHans: return "硒调"
            case .zhHant: return "硒調"
            case .en: return "Selenium"
            case .ja: return "セレン"
            case .ko: return "셀레늄"
            case .de: return "Selen"
            case .fr: return "Sélénium"
            case .es: return "Selenio"
            case .it: return "Selenio"
            case .system: return "Selenium"
            }
        case .toningWarm:
            switch c {
            case .zhHans: return "暖调"
            case .zhHant: return "暖調"
            case .en: return "Warm"
            case .ja: return "温黒調"
            case .ko: return "웜톤"
            case .de: return "Warm"
            case .fr: return "Chaud"
            case .es: return "Cálido"
            case .it: return "Caldo"
            case .system: return "Warm"
            }
        case .chemStandard:
            switch c {
            case .zhHans: return "标准"
            case .zhHant: return "標準"
            case .en: return "STD"
            case .ja: return "標準"
            case .ko: return "표준"
            case .de: return "STD"
            case .fr: return "STD"
            case .es: return "STD"
            case .it: return "STD"
            case .system: return "STD"
            }
        case .chemTwoBath:
            switch c {
            case .zhHans: return "双浴"
            case .zhHant: return "雙浴"
            case .en: return "2-BATH"
            case .ja: return "二浴"
            case .ko: return "2욕"
            case .de: return "2-BAD"
            case .fr: return "2-BAIN"
            case .es: return "2-BAÑO"
            case .it: return "2-BAGNI"
            case .system: return "2-BATH"
            }
        case .chemTwoTray:
            switch c {
            case .zhHans: return "双盘"
            case .zhHant: return "雙盤"
            case .en: return "2-TRAY"
            case .ja: return "二皿"
            case .ko: return "2트레이"
            case .de: return "2-SCH."
            case .fr: return "2-CUV."
            case .es: return "2-BAND"
            case .it: return "2-VASC"
            case .system: return "2-TRAY"
            }
        case .chemSplitGrade:
            switch c {
            case .zhHans, .zhHant: return "分级"
            case .en: return "SPLIT"
            case .ja: return "多階調"
            case .ko: return "분할"
            case .de: return "SPLIT"
            case .fr: return "SPLIT"
            case .es: return "SPLIT"
            case .it: return "SPLIT"
            case .system: return "SPLIT"
            }
        case .matFull:
            switch c {
            case .zhHans, .zhHant: return "满幅"
            case .en: return "Full"
            case .ja: return "全面"
            case .ko: return "가득"
            case .de: return "Voll"
            case .fr: return "Plein"
            case .es: return "Pleno"
            case .it: return "Pieno"
            case .system: return "Full"
            }
        case .matMuseum:
            switch c {
            case .zhHans: return "卡纸"
            case .zhHant: return "卡紙"
            case .en: return "Mat"
            case .ja: return "マット"
            case .ko: return "매트"
            case .de: return "Passep."
            case .fr: return "Marge"
            case .es: return "Paspartú"
            case .it: return "Passep."
            case .system: return "Mat"
            }
        case .matCarrier:
            switch c {
            case .zhHans: return "黑框"
            case .zhHant: return "黑框"
            case .en: return "Carrier"
            case .ja: return "黒縁"
            case .ko: return "캐리어"
            case .de: return "Rahmen"
            case .fr: return "Bord"
            case .es: return "Marco"
            case .it: return "Bordo"
            case .system: return "Carrier"
            }
        case .recipeCard:
            switch c {
            case .zhHans: return "配方卡"
            case .zhHant: return "配方卡"
            case .en: return "CARD"
            case .ja: return "処方箋"
            case .ko: return "레시피"
            case .de: return "REZEPT"
            case .fr: return "FICHE"
            case .es: return "RECETA"
            case .it: return "RICETTA"
            case .system: return "CARD"
            }
        case .exposePrint:
            return "EXPOSE"
        case .formatLabel:
            switch c {
            case .zhHans: return "画幅"
            case .zhHant: return "畫幅"
            case .en: return "RATIO"
            case .ja: return "比率"
            case .ko: return "비율"
            case .de: return "FORMAT"
            case .fr: return "FORMAT"
            case .es: return "FORMATO"
            case .it: return "FORMATO"
            case .system: return "RATIO"
            }
        case .filterLabel:
            switch c {
            case .zhHans: return "滤镜"
            case .zhHant: return "濾鏡"
            case .en: return "FILTER"
            case .ja: return "フィルター"
            case .ko: return "필터"
            case .de: return "FILTER"
            case .fr: return "FILTRE"
            case .es: return "FILTRO"
            case .it: return "FILTRO"
            case .system: return "FILTER"
            }
        case .volumeShutterTitle:
            switch c {
            case .zhHans: return "实体音量键盲拍快门"
            case .zhHant: return "實體音量鍵盲拍快門"
            case .en: return "Volume-Button Blind Shutter"
            case .ja: return "音量ボタン・ブラインドシャッター"
            case .ko: return "볼륨 버튼 블라인드 셔터"
            case .de: return "Lautstärketaste als Auslöser"
            case .fr: return "Déclencheur par touche volume"
            case .es: return "Disparador con botón de volumen"
            case .it: return "Scatto con tasto volume"
            case .system: return "Volume-Button Blind Shutter"
            }
        case .horizonLevelTitle:
            switch c {
            case .zhHans: return "陀螺仪电子水平仪"
            case .zhHant: return "陀螺儀電子水平儀"
            case .en: return "Gyroscope Optical Horizon Level"
            case .ja: return "ジャイロ電子水準器"
            case .ko: return "자이로 광학 수평계"
            case .de: return "Optische Wasserwaage"
            case .fr: return "Niveau d'horizon optique"
            case .es: return "Nivel de horizonte óptico"
            case .it: return "Livella ottica giroscopica"
            case .system: return "Gyroscope Optical Horizon Level"
            }
        case .selfTimerTitle:
            switch c {
            case .zhHans: return "自拍倒计时"
            case .zhHant: return "自拍倒數計時"
            case .en: return "Self-Timer"
            case .ja: return "セルフタイマー"
            case .ko: return "셀프 타이머"
            case .de: return "Selbstauslöser"
            case .fr: return "Retardateur"
            case .es: return "Temporizador"
            case .it: return "Autoscatto"
            case .system: return "Self-Timer"
            }
        case .orientationTitle:
            switch c {
            case .zhHans: return "横屏操作界面模式"
            case .zhHant: return "橫屏操作介面模式"
            case .en: return "Landscape / Orientation Mode"
            case .ja: return "横画面レイアウト設定"
            case .ko: return "가로 화면 레이아웃 모드"
            case .de: return "Querformat-Modus"
            case .fr: return "Mode Paysage / Orientation"
            case .es: return "Modo horizontal / Orientación"
            case .it: return "Modalità Orizzontale"
            case .system: return "Landscape / Orientation Mode"
            }
        }
    }
}
