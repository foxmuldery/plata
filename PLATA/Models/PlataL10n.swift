import Foundation
import SwiftUI

/// 19-language photography & darkroom terminology localization engine for Ag47.
/// Uses authentic silver-gelatin terminology across major photography markets:
/// zh-Hans, zh-Hant, en, ja, ko, de, fr, es, it, pt, ru, tr, th, id, vi, nl, pl, sv, ar.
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
    case pt     = "pt"
    case ru     = "ru"
    case tr     = "tr"
    case th     = "th"
    case idLang = "id"
    case vi     = "vi"
    case nl     = "nl"
    case pl     = "pl"
    case sv     = "sv"
    case ar     = "ar"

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
        case .pt:     return "Português"
        case .ru:     return "Русский"
        case .tr:     return "Türkçe"
        case .th:     return "ไทย"
        case .idLang: return "Indonesia"
        case .vi:     return "Tiếng Việt"
        case .nl:     return "Nederlands"
        case .pl:     return "Polski"
        case .sv:     return "Svenska"
        case .ar:     return "العربية"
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
        case .pt:     return "PT"
        case .ru:     return "RU"
        case .tr:     return "TR"
        case .th:     return "ไทย"
        case .idLang: return "ID"
        case .vi:     return "VI"
        case .nl:     return "NL"
        case .pl:     return "PL"
        case .sv:     return "SV"
        case .ar:     return "AR"
        }
    }

    /// Resolves `.system` against `Locale.preferredLanguages` into one of the 19 concrete locales.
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
        if pref.hasPrefix("pt") { return .pt }
        if pref.hasPrefix("ru") { return .ru }
        if pref.hasPrefix("tr") { return .tr }
        if pref.hasPrefix("th") { return .th }
        if pref.hasPrefix("id") || pref.hasPrefix("in") { return .idLang }
        if pref.hasPrefix("vi") { return .vi }
        if pref.hasPrefix("nl") { return .nl }
        if pref.hasPrefix("pl") { return .pl }
        if pref.hasPrefix("sv") { return .sv }
        if pref.hasPrefix("ar") { return .ar }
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
        Self.currentResolvedLocale
    }

    /// Re-read the system preference only when it may have changed, never once
    /// per translated label in every frame of a drag.
    func refreshSystemLanguage() {
        guard language == .system else { return }
        let current = language.resolvedConcrete
        guard current != Self.currentResolvedLocale else { return }
        Self.setCachedLocale(current)
        objectWillChange.send()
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
        let row = labels[key]
        return row?[lang.resolvedConcrete] ?? row?[.en] ?? key.rawValue
    }

    // Keep these short control labels available even when the phrase bundle is unavailable.
    private nonisolated static let labels: [L10nKey: [AppLanguage: String]] = [
        .cameraBack: [
            .zhHans: "相机", .zhHant: "相机", .en: "Camera", .ja: "カメラ", .ko: "카메라", .de: "Kamera", .fr: "Appareil",
            .es: "Cámara", .it: "Fotocamera", .pt: "Câmera", .ru: "Камера", .tr: "Kamera", .th: "กล้อง",
            .idLang: "Kamera", .vi: "Máy ảnh", .nl: "Camera", .pl: "Aparat", .sv: "Kamera", .ar: "الكاميرا",
        ],
        .importPhoto: [
            .zhHans: "导入", .zhHant: "匯入", .en: "Import", .ja: "読込", .ko: "가져오기", .de: "Import", .fr: "Importer",
            .es: "Importar", .it: "Importa", .pt: "Importar", .ru: "Импорт", .tr: "İçe Aktar", .th: "นำเข้า",
            .idLang: "Impor", .vi: "Nhập", .nl: "Import", .pl: "Importuj", .sv: "Importera", .ar: "استيراد",
        ],
        .darkroomTitle: [
            .zhHans: "银盐暗房", .zhHant: "银盐暗房", .en: "Silver Darkroom", .ja: "銀塩暗室", .ko: "은염 암실", .de: "Dunkelkammer",
            .fr: "Chambre noire", .es: "Cuarto oscuro", .it: "Camera oscura", .pt: "Câmara Escura",
            .ru: "Тёмная комната", .tr: "Karanlık Oda", .th: "ห้องมืดซิลเวอร์", .idLang: "Kamar Gelap",
            .vi: "Phòng tối bạc", .nl: "Donkere kamer", .pl: "Ciemnia srebrowa", .sv: "Mörkrum",
            .ar: "الغرفة المظلمة",
        ],
        .filmCatalogSub: [
            .zhHans: "实体胶卷盒 · 实时风格对比", .zhHant: "實體底片盒 · 即時風格對比", .en: "Physical Film Cartons · Live A/B",
            .ja: "フィルムパッケージ · リアルタイム比較", .ko: "필름 패키지 · 실시간 A/B 비교", .de: "Filmkartons · Live-Vergleich",
            .fr: "Boîtes de pellicule · Comparaison", .es: "Carretes físicos · Comparación",
            .it: "Pellicole fisiche · Confronto", .pt: "Rolos físicos · Comparação A/B",
            .ru: "Плёнки · Сравнение A/B", .tr: "Fiziksel Filmler · Canlı A/B", .th: "ฟิล์มจริง · เทียบสด A/B",
            .idLang: "Rol Film Fisik · Banding A/B", .vi: "Cuộn phim · So sánh A/B", .nl: "Fysieke films · Live A/B",
            .pl: "Filmy fizyczne · Porównanie A/B", .sv: "Fysiska filmer · Live A/B",
            .ar: "أفلام فعلية · مقارنة فورية",
        ],
        .importRecipe: [
            .zhHans: "导入", .zhHant: "匯入", .en: "Import", .ja: "取込", .ko: "불러오기", .de: "Import", .fr: "Importer",
            .es: "Importar", .it: "Importa", .pt: "Importar", .ru: "Импорт", .tr: "İçe Aktar", .th: "นำเข้า",
            .idLang: "Impor", .vi: "Nhập", .nl: "Import", .pl: "Importuj", .sv: "Importera", .ar: "استيراد",
        ],
        .settingsTitle: [
            .zhHans: "机身设置与诊断", .zhHant: "機身設定與診斷", .en: "Instrument & Diagnostics", .ja: "機器設定・診断",
            .ko: "기기 설정 및 진단", .de: "Gerät & Diagnose", .fr: "Boîtier & Diagnostics", .es: "Ajustes y diagnóstico",
            .it: "Strumento e diagnostica", .pt: "Ajustes e Diagnóstico", .ru: "Настройки и диагностика",
            .tr: "Gövde ve Tanılama", .th: "ตั้งค่ากล้องและวินิจฉัย", .idLang: "Pengaturan & Diagnostik",
            .vi: "Thiết lập & Chẩn đoán", .nl: "Instellingen & Diagnose", .pl: "Ustawienia i diagnostyka",
            .sv: "Inställningar & Diagnostik", .ar: "إعدادات الكاميرا والتشخيص",
        ],
        .rawPipelineTitle: [
            .zhHans: "原生 RAW 采集管线", .zhHant: "原生 RAW 擷取管線", .en: "Native RAW Pipeline", .ja: "ネイティブ RAW 収録",
            .ko: "네이티브 RAW 파이프라인", .de: "Native RAW-Pipeline", .fr: "Pipeline RAW natif", .es: "Flujo RAW nativo",
            .it: "Pipeline RAW nativa", .pt: "Pipeline RAW Nativo", .ru: "Нативный RAW-тракт",
            .tr: "Doğal RAW Hattı", .th: "ไปป์ไลน์ RAW แท้", .idLang: "Alur RAW Asli", .vi: "Luồng RAW gốc",
            .nl: "Native RAW-pijplijn", .pl: "Natywny potok RAW", .sv: "Inbyggd RAW-kedja", .ar: "مسار RAW الأصلي",
        ],
        .rawPipelineGuideLink: [
            .zhHans: "原理详解", .zhHant: "原理詳解", .en: "Guide", .ja: "詳細ガイド", .ko: "원리 안내", .de: "Anleitung",
            .fr: "Guide", .es: "Guía", .it: "Guida", .pt: "Guia", .ru: "Гид", .tr: "Rehber", .th: "คู่มือ",
            .idLang: "Panduan", .vi: "Hướng dẫn", .nl: "Gids", .pl: "Przewodnik", .sv: "Guide", .ar: "الدليل",
        ],
        .languageTitle: [
            .zhHans: "界面语言（19 语种暗房术语）", .zhHant: "介面語言（19 語種暗房術語）", .en: "Interface Language (19 Locales)",
            .ja: "表示言語（19言語・暗室用語）", .ko: "인터페이스 언어 (19개 언어)", .de: "Sprache (19 Sprachen)",
            .fr: "Langue (19 langues)", .es: "Idioma (19 idiomas)", .it: "Lingua (19 lingue)",
            .pt: "Idioma (19 idiomas)", .ru: "Язык интерфейса (19 языков)", .tr: "Arayüz Dili (19 Dil)",
            .th: "ภาษาอินเทอร์เฟซ (19 ภาษา)", .idLang: "Bahasa Antarmuka (19 Bahasa)",
            .vi: "Ngôn ngữ giao diện (19 ngôn ngữ)", .nl: "Taal (19 talen)", .pl: "Język interfejsu (19 języków)",
            .sv: "Gränssnittsspråk (19 språk)", .ar: "لغة الواجهة (19 لغة)",
        ],
        .paperBoxLabel: [
            .zhHans: "5 张免费试印 · 一次买断绝无订阅", .zhHant: "5 張免費試印 · 一次買斷絕無訂閱",
            .en: "5 Free Trial Prints · One-Time Unlock, Zero Sub", .ja: "5枚無料試印 · 買い切り（サブスクなし）",
            .ko: "5매 무료 시험 인화 · 평생 1회 구매", .de: "5 Probeabzüge · Einmalkauf, kein Abo",
            .fr: "5 tirages offerts · Achat unique, sans abo", .es: "5 copias gratis · Pago único, sin suscripción",
            .it: "5 stampe prova · Acquisto unico, zero abbon.",
            .pt: "5 cópias grátis · Compra única, sem assinatura", .ru: "5 пробных отпечатков · Разовая покупка",
            .tr: "5 ücretsiz baskı · Tek seferlik, abonelik yok", .th: "ฟรี 5 ภาพห้องมืด · ซื้อขาดครั้งเดียว",
            .idLang: "5 cetak gratis · Beli sekali, tanpa langganan",
            .vi: "5 bản in thử · Mua 1 lần, không thuê bao", .nl: "5 proefafdrukken · Eenmalig, geen abonnement",
            .pl: "5 odbitek próbnych · Zakup raz, bez subskrypcji",
            .sv: "5 provkopior · Engångsköp, ingen prenumeration",
            .ar: "5 طبعات مجانية · شراء لمرة واحدة بلا اشتراك",
        ],
        .highlights: [
            .zhHans: "高光", .zhHant: "高光", .en: "Highs", .ja: "ハイライト", .ko: "하이라이트", .de: "Lichter",
            .fr: "Hautes lum.", .es: "Altas luces", .it: "Alte luci", .pt: "Realces", .ru: "Света", .tr: "Parlaklar",
            .th: "ไฮไลต์", .idLang: "Sorotan", .vi: "Vùng sáng", .nl: "Hooglicht", .pl: "Światła", .sv: "Högdager",
            .ar: "الإضاءة",
        ],
        .shadows: [
            .zhHans: "低光", .zhHant: "低光", .en: "Shadows", .ja: "シャドウ", .ko: "섀도우", .de: "Tiefen", .fr: "Ombres",
            .es: "Sombras", .it: "Ombre", .pt: "Sombras", .ru: "Тени", .tr: "Gölgeler", .th: "เงามืด",
            .idLang: "Bayangan", .vi: "Vùng tối", .nl: "Schaduw", .pl: "Cienie", .sv: "Skuggor", .ar: "الظلال",
        ],
        .grade: [
            .zhHans: "反差", .zhHant: "反差", .en: "Grade", .ja: "号数", .ko: "호수", .de: "Gradation", .fr: "Grade",
            .es: "Grado", .it: "Grado", .pt: "Grau", .ru: "Контраст", .tr: "Derece", .th: "เกรด", .idLang: "Kontras",
            .vi: "Độ tương phản", .nl: "Gradatie", .pl: "Gradacja", .sv: "Grad", .ar: "التباين",
        ],
        .grain: [
            .zhHans: "颗粒", .zhHant: "顆粒", .en: "Grain", .ja: "粒状", .ko: "입자", .de: "Korn", .fr: "Grain",
            .es: "Grano", .it: "Grana", .pt: "Grão", .ru: "Зерно", .tr: "Gren", .th: "เกรน", .idLang: "Butiran",
            .vi: "Hạt phim", .nl: "Korrel", .pl: "Ziarno", .sv: "Korn", .ar: "التحبب",
        ],
        .dodgeBurn: [
            .zhHans: "加减", .zhHant: "加減", .en: "D&B", .ja: "覆焼", .ko: "닷지", .de: "D&B", .fr: "Maq.", .es: "D&B",
            .it: "D&B", .pt: "D&B", .ru: "D&B", .tr: "D&B", .th: "D&B", .idLang: "D&B", .vi: "D&B", .nl: "D&B",
            .pl: "D&B", .sv: "D&B", .ar: "D&B",
        ],
        .dualCard: [
            .zhHans: "双图", .zhHant: "雙圖", .en: "Card", .ja: "処方", .ko: "카드", .de: "Karte", .fr: "Fiche",
            .es: "Ficha", .it: "Scheda", .pt: "Cartão", .ru: "Карта", .tr: "Kart", .th: "การ์ด", .idLang: "Kartu",
            .vi: "Thẻ", .nl: "Kaart", .pl: "Karta", .sv: "Kort", .ar: "بطاقة",
        ],
        .toningSilver: [
            .zhHans: "纯银", .zhHant: "純銀", .en: "Silver", .ja: "純銀", .ko: "순은", .de: "Silber", .fr: "Argent",
            .es: "Plata", .it: "Argento", .pt: "Prata", .ru: "Серебро", .tr: "Gümüş", .th: "เงินแท้",
            .idLang: "Perak", .vi: "Bạc thuần", .nl: "Zilver", .pl: "Srebro", .sv: "Silver", .ar: "فضي",
        ],
        .toningSelenium: [
            .zhHans: "硒调", .zhHant: "硒調", .en: "Selenium", .ja: "セレン", .ko: "셀레늄", .de: "Selen", .fr: "Sélénium",
            .es: "Selenio", .it: "Selenio", .pt: "Selênio", .ru: "Селен", .tr: "Selenyum", .th: "ซีลีเนียม",
            .idLang: "Selenium", .vi: "Selen", .nl: "Seleen", .pl: "Selen", .sv: "Selen", .ar: "سيلينيوم",
        ],
        .toningWarm: [
            .zhHans: "暖调", .zhHant: "暖調", .en: "Warm", .ja: "温黒調", .ko: "웜톤", .de: "Warm", .fr: "Chaud",
            .es: "Cálido", .it: "Caldo", .pt: "Quente", .ru: "Тёплый", .tr: "Sıcak", .th: "โทนอุ่น",
            .idLang: "Hangat", .vi: "Tông ấm", .nl: "Warm", .pl: "Ciepły", .sv: "Varm", .ar: "دافئ",
        ],
        .chemStandard: [
            .zhHans: "标准", .zhHant: "標準", .en: "STD", .ja: "標準", .ko: "표준", .de: "STD", .fr: "STD", .es: "STD",
            .it: "STD", .pt: "STD", .ru: "STD", .tr: "STD", .th: "STD", .idLang: "STD", .vi: "STD", .nl: "STD",
            .pl: "STD", .sv: "STD", .ar: "STD",
        ],
        .chemTwoBath: [
            .zhHans: "双浴", .zhHant: "雙浴", .en: "2-BATH", .ja: "二浴", .ko: "2욕", .de: "2-BAD", .fr: "2-BAIN",
            .es: "2-BAÑO", .it: "2-BAGNI", .pt: "2-BATH", .ru: "2-BATH", .tr: "2-BATH", .th: "2-BATH",
            .idLang: "2-BATH", .vi: "2-BATH", .nl: "2-BATH", .pl: "2-BATH", .sv: "2-BATH", .ar: "2-BATH",
        ],
        .chemTwoTray: [
            .zhHans: "双盘", .zhHant: "雙盤", .en: "2-TRAY", .ja: "二皿", .ko: "2트레이", .de: "2-SCH.", .fr: "2-CUV.",
            .es: "2-BAND", .it: "2-VASC", .pt: "2-TRAY", .ru: "2-TRAY", .tr: "2-TRAY", .th: "2-TRAY",
            .idLang: "2-TRAY", .vi: "2-TRAY", .nl: "2-TRAY", .pl: "2-TRAY", .sv: "2-TRAY", .ar: "2-TRAY",
        ],
        .chemSplitGrade: [
            .zhHans: "分级", .zhHant: "分级", .en: "SPLIT", .ja: "多階調", .ko: "분할", .de: "SPLIT", .fr: "SPLIT",
            .es: "SPLIT", .it: "SPLIT", .pt: "SPLIT", .ru: "SPLIT", .tr: "SPLIT", .th: "SPLIT", .idLang: "SPLIT",
            .vi: "SPLIT", .nl: "SPLIT", .pl: "SPLIT", .sv: "SPLIT", .ar: "SPLIT",
        ],
        .matFull: [
            .zhHans: "满幅", .zhHant: "满幅", .en: "Full", .ja: "全面", .ko: "가득", .de: "Voll", .fr: "Plein", .es: "Pleno",
            .it: "Pieno", .pt: "Cheio", .ru: "Полный", .tr: "Tam", .th: "เต็มกรอบ", .idLang: "Penuh",
            .vi: "Tràn viền", .nl: "Vol", .pl: "Pełny", .sv: "Full", .ar: "كامل",
        ],
        .matMuseum: [
            .zhHans: "卡纸", .zhHant: "卡紙", .en: "Mat", .ja: "マット", .ko: "매트", .de: "Passep.", .fr: "Marge",
            .es: "Paspartú", .it: "Passep.", .pt: "Paspatur", .ru: "Паспарту", .tr: "Paspartu", .th: "ขอบขาว",
            .idLang: "Bingkai", .vi: "Khung trắng", .nl: "Passep.", .pl: "Passep.", .sv: "Passep.", .ar: "إطار",
        ],
        .matCarrier: [
            .zhHans: "黑框", .zhHant: "黑框", .en: "Carrier", .ja: "黒縁", .ko: "캐리어", .de: "Rahmen", .fr: "Bord",
            .es: "Marco", .it: "Bordo", .pt: "Borda", .ru: "Рамка", .tr: "Çerçeve", .th: "ขอบดำ",
            .idLang: "Tepi Hitam", .vi: "Viền đen", .nl: "Rand", .pl: "Ramka", .sv: "Ram", .ar: "إطار أسود",
        ],
        .recipeCard: [
            .zhHans: "配方卡", .zhHant: "配方卡", .en: "CARD", .ja: "処方箋", .ko: "레시피", .de: "REZEPT", .fr: "FICHE",
            .es: "RECETA", .it: "RICETTA", .pt: "RECEITA", .ru: "РЕЦЕПТ", .tr: "REÇETE", .th: "การ์ดสูตร",
            .idLang: "RESEP", .vi: "THẺ MÀU", .nl: "RECEPT", .pl: "RECEPTA", .sv: "RECEPT", .ar: "بطاقة",
        ],
        .exposePrint: [
            .zhHans: "EXPOSE", .zhHant: "EXPOSE", .en: "EXPOSE", .ja: "EXPOSE", .ko: "EXPOSE", .de: "EXPOSE",
            .fr: "EXPOSE", .es: "EXPOSE", .it: "EXPOSE", .pt: "EXPOSE", .ru: "EXPOSE", .tr: "EXPOSE", .th: "EXPOSE",
            .idLang: "EXPOSE", .vi: "EXPOSE", .nl: "EXPOSE", .pl: "EXPOSE", .sv: "EXPOSE", .ar: "EXPOSE",
        ],
        .formatLabel: [
            .zhHans: "画幅", .zhHant: "畫幅", .en: "RATIO", .ja: "比率", .ko: "비율", .de: "FORMAT", .fr: "FORMAT",
            .es: "FORMATO", .it: "FORMATO", .pt: "FORMATO", .ru: "ФОРМАТ", .tr: "ORAN", .th: "สัดส่วน",
            .idLang: "RASIO", .vi: "TỶ LỆ", .nl: "FORMAAT", .pl: "FORMAT", .sv: "FORMAT", .ar: "النسبة",
        ],
        .filterLabel: [
            .zhHans: "滤镜", .zhHant: "濾鏡", .en: "FILTER", .ja: "フィルター", .ko: "필터", .de: "FILTER", .fr: "FILTRE",
            .es: "FILTRO", .it: "FILTRO", .pt: "FILTRO", .ru: "ФИЛЬТР", .tr: "FİLTRE", .th: "ฟิลเตอร์",
            .idLang: "FILTER", .vi: "BỘ LỌC", .nl: "FILTER", .pl: "FILTR", .sv: "FILTER", .ar: "فلتر",
        ],
        .volumeShutterTitle: [
            .zhHans: "实体音量键盲拍快门", .zhHant: "實體音量鍵盲拍快門", .en: "Volume-Button Blind Shutter", .ja: "音量ボタン・ブラインドシャッター",
            .ko: "볼륨 버튼 블라인드 셔터", .de: "Lautstärketaste als Auslöser", .fr: "Déclencheur par touche volume",
            .es: "Disparador con botón de volumen", .it: "Scatto con tasto volume",
            .pt: "Disparo pelo botão de volume", .ru: "Спуск кнопкой громкости", .tr: "Ses Tuşuyla Deklanşör",
            .th: "กดชัตเตอร์ด้วยปุ่มระดับเสียง", .idLang: "Rana Tombol Volume", .vi: "Chụp nhanh bằng phím âm lượng",
            .nl: "Volumeknop als ontspanknop", .pl: "Spust migawki przyciskiem głośności",
            .sv: "Volymknapp som avtryckare", .ar: "الغالق عبر زر مستوى الصوت",
        ],
        .horizonLevelTitle: [
            .zhHans: "陀螺仪电子水平仪", .zhHant: "陀螺儀電子水平儀", .en: "Gyroscope Optical Horizon Level", .ja: "ジャイロ電子水準器",
            .ko: "자이로 광학 수평계", .de: "Optische Wasserwaage", .fr: "Niveau d'horizon optique",
            .es: "Nivel de horizonte óptico", .it: "Livella ottica giroscopica",
            .pt: "Nível de horizonte giroscópico", .ru: "Оптический уровень горизонта",
            .tr: "Jiroskoplu Ufuk Terazisi", .th: "ระดับน้ำไจโรสโคป", .idLang: "Level Horizon Giroskop",
            .vi: "Cân bằng chân trời con quay", .nl: "Optische horizonwaterpas", .pl: "Poziomica horyzontu",
            .sv: "Optisk horisontnivå", .ar: "ميزان الأفق البصري",
        ],
        .selfTimerTitle: [
            .zhHans: "自拍倒计时", .zhHant: "自拍倒數計時", .en: "Self-Timer", .ja: "セルフタイマー", .ko: "셀프 타이머",
            .de: "Selbstauslöser", .fr: "Retardateur", .es: "Temporizador", .it: "Autoscatto", .pt: "Temporizador",
            .ru: "Автоспуск", .tr: "Zamanlayıcı", .th: "ตั้งเวลาถ่าย", .idLang: "Pewaktu Otomatis",
            .vi: "Hẹn giờ chụp", .nl: "Zelfontspanner", .pl: "Samowyzwalacz", .sv: "Självutlösare",
            .ar: "المؤقت الذاتي",
        ],
        .orientationTitle: [
            .zhHans: "横屏操作界面模式", .zhHant: "橫屏操作介面模式", .en: "Landscape / Orientation Mode", .ja: "横画面レイアウト設定",
            .ko: "가로 화면 레이아웃 모드", .de: "Querformat-Modus", .fr: "Mode Paysage / Orientation",
            .es: "Modo horizontal / Orientación", .it: "Modalità Orizzontale", .pt: "Modo Paisagem / Orientação",
            .ru: "Режим ориентации экрана", .tr: "Yatay / Yönlendirme Modu", .th: "โหมดแนวนอนและการหมุนจอ",
            .idLang: "Mode Lanskap / Orientasi", .vi: "Chế độ ngang / Xoay màn hình",
            .nl: "Landschap- / oriëntatiemodus", .pl: "Tryb poziomy / Orientacja",
            .sv: "Liggande / Orienteringsläge", .ar: "وضع الشاشة الأفقية",
        ],
    ]
}
