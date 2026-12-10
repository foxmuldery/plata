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
            case .en, .system: return "Camera"
            case .ja: return "カメラ"
            case .ko: return "카메라"
            case .de: return "Kamera"
            case .fr: return "Appareil"
            case .es: return "Cámara"
            case .it: return "Fotocamera"
            case .pt: return "Câmera"
            case .ru: return "Камера"
            case .tr: return "Kamera"
            case .th: return "กล้อง"
            case .idLang: return "Kamera"
            case .vi: return "Máy ảnh"
            case .nl: return "Camera"
            case .pl: return "Aparat"
            case .sv: return "Kamera"
            case .ar: return "الكاميرا"
            }
        case .importPhoto:
            switch c {
            case .zhHans: return "导入"
            case .zhHant: return "匯入"
            case .en, .system: return "Import"
            case .ja: return "読込"
            case .ko: return "가져오기"
            case .de: return "Import"
            case .fr: return "Importer"
            case .es: return "Importar"
            case .it: return "Importa"
            case .pt: return "Importar"
            case .ru: return "Импорт"
            case .tr: return "İçe Aktar"
            case .th: return "นำเข้า"
            case .idLang: return "Impor"
            case .vi: return "Nhập"
            case .nl: return "Import"
            case .pl: return "Importuj"
            case .sv: return "Importera"
            case .ar: return "استيراد"
            }
        case .darkroomTitle:
            switch c {
            case .zhHans, .zhHant: return "银盐暗房"
            case .en, .system: return "Silver Darkroom"
            case .ja: return "銀塩暗室"
            case .ko: return "은염 암실"
            case .de: return "Dunkelkammer"
            case .fr: return "Chambre noire"
            case .es: return "Cuarto oscuro"
            case .it: return "Camera oscura"
            case .pt: return "Câmara Escura"
            case .ru: return "Тёмная комната"
            case .tr: return "Karanlık Oda"
            case .th: return "ห้องมืดซิลเวอร์"
            case .idLang: return "Kamar Gelap"
            case .vi: return "Phòng tối bạc"
            case .nl: return "Donkere kamer"
            case .pl: return "Ciemnia srebrowa"
            case .sv: return "Mörkrum"
            case .ar: return "الغرفة المظلمة"
            }
        case .filmCatalogSub:
            switch c {
            case .zhHans: return "实体胶卷盒 · 实时风格对比"
            case .zhHant: return "實體底片盒 · 即時風格對比"
            case .en, .system: return "Physical Film Cartons · Live A/B"
            case .ja: return "フィルムパッケージ · リアルタイム比較"
            case .ko: return "필름 패키지 · 실시간 A/B 비교"
            case .de: return "Filmkartons · Live-Vergleich"
            case .fr: return "Boîtes de pellicule · Comparaison"
            case .es: return "Carretes físicos · Comparación"
            case .it: return "Pellicole fisiche · Confronto"
            case .pt: return "Rolos físicos · Comparação A/B"
            case .ru: return "Плёнки · Сравнение A/B"
            case .tr: return "Fiziksel Filmler · Canlı A/B"
            case .th: return "ฟิล์มจริง · เทียบสด A/B"
            case .idLang: return "Rol Film Fisik · Banding A/B"
            case .vi: return "Cuộn phim · So sánh A/B"
            case .nl: return "Fysieke films · Live A/B"
            case .pl: return "Filmy fizyczne · Porównanie A/B"
            case .sv: return "Fysiska filmer · Live A/B"
            case .ar: return "أفلام فعلية · مقارنة فورية"
            }
        case .importRecipe:
            switch c {
            case .zhHans: return "导入"
            case .zhHant: return "匯入"
            case .en, .system: return "Import"
            case .ja: return "取込"
            case .ko: return "불러오기"
            case .de: return "Import"
            case .fr: return "Importer"
            case .es: return "Importar"
            case .it: return "Importa"
            case .pt: return "Importar"
            case .ru: return "Импорт"
            case .tr: return "İçe Aktar"
            case .th: return "นำเข้า"
            case .idLang: return "Impor"
            case .vi: return "Nhập"
            case .nl: return "Import"
            case .pl: return "Importuj"
            case .sv: return "Importera"
            case .ar: return "استيراد"
            }
        case .settingsTitle:
            switch c {
            case .zhHans: return "机身设置与诊断"
            case .zhHant: return "機身設定與診斷"
            case .en, .system: return "Instrument & Diagnostics"
            case .ja: return "機器設定・診断"
            case .ko: return "기기 설정 및 진단"
            case .de: return "Gerät & Diagnose"
            case .fr: return "Boîtier & Diagnostics"
            case .es: return "Ajustes y diagnóstico"
            case .it: return "Strumento e diagnostica"
            case .pt: return "Ajustes e Diagnóstico"
            case .ru: return "Настройки и диагностика"
            case .tr: return "Gövde ve Tanılama"
            case .th: return "ตั้งค่ากล้องและวินิจฉัย"
            case .idLang: return "Pengaturan & Diagnostik"
            case .vi: return "Thiết lập & Chẩn đoán"
            case .nl: return "Instellingen & Diagnose"
            case .pl: return "Ustawienia i diagnostyka"
            case .sv: return "Inställningar & Diagnostik"
            case .ar: return "إعدادات الكاميرا والتشخيص"
            }
        case .rawPipelineTitle:
            switch c {
            case .zhHans: return "原生 RAW 采集管线"
            case .zhHant: return "原生 RAW 擷取管線"
            case .en, .system: return "Native RAW Pipeline"
            case .ja: return "ネイティブ RAW 収録"
            case .ko: return "네이티브 RAW 파이프라인"
            case .de: return "Native RAW-Pipeline"
            case .fr: return "Pipeline RAW natif"
            case .es: return "Flujo RAW nativo"
            case .it: return "Pipeline RAW nativa"
            case .pt: return "Pipeline RAW Nativo"
            case .ru: return "Нативный RAW-тракт"
            case .tr: return "Doğal RAW Hattı"
            case .th: return "ไปป์ไลน์ RAW แท้"
            case .idLang: return "Alur RAW Asli"
            case .vi: return "Luồng RAW gốc"
            case .nl: return "Native RAW-pijplijn"
            case .pl: return "Natywny potok RAW"
            case .sv: return "Inbyggd RAW-kedja"
            case .ar: return "مسار RAW الأصلي"
            }
        case .rawPipelineGuideLink:
            switch c {
            case .zhHans: return "原理详解"
            case .zhHant: return "原理詳解"
            case .en, .system: return "Guide"
            case .ja: return "詳細ガイド"
            case .ko: return "원리 안내"
            case .de: return "Anleitung"
            case .fr: return "Guide"
            case .es: return "Guía"
            case .it: return "Guida"
            case .pt: return "Guia"
            case .ru: return "Гид"
            case .tr: return "Rehber"
            case .th: return "คู่มือ"
            case .idLang: return "Panduan"
            case .vi: return "Hướng dẫn"
            case .nl: return "Gids"
            case .pl: return "Przewodnik"
            case .sv: return "Guide"
            case .ar: return "الدليل"
            }
        case .languageTitle:
            switch c {
            case .zhHans: return "界面语言（19 语种暗房术语）"
            case .zhHant: return "介面語言（19 語種暗房術語）"
            case .en, .system: return "Interface Language (19 Locales)"
            case .ja: return "表示言語（19言語・暗室用語）"
            case .ko: return "인터페이스 언어 (19개 언어)"
            case .de: return "Sprache (19 Sprachen)"
            case .fr: return "Langue (19 langues)"
            case .es: return "Idioma (19 idiomas)"
            case .it: return "Lingua (19 lingue)"
            case .pt: return "Idioma (19 idiomas)"
            case .ru: return "Язык интерфейса (19 языков)"
            case .tr: return "Arayüz Dili (19 Dil)"
            case .th: return "ภาษาอินเทอร์เฟซ (19 ภาษา)"
            case .idLang: return "Bahasa Antarmuka (19 Bahasa)"
            case .vi: return "Ngôn ngữ giao diện (19 ngôn ngữ)"
            case .nl: return "Taal (19 talen)"
            case .pl: return "Język interfejsu (19 języków)"
            case .sv: return "Gränssnittsspråk (19 språk)"
            case .ar: return "لغة الواجهة (19 لغة)"
            }
        case .paperBoxLabel:
            switch c {
            case .zhHans: return "5 张免费试印 · 一次买断绝无订阅"
            case .zhHant: return "5 張免費試印 · 一次買斷絕無訂閱"
            case .en, .system: return "5 Free Trial Prints · One-Time Unlock, Zero Sub"
            case .ja: return "5枚無料試印 · 買い切り（サブスクなし）"
            case .ko: return "5매 무료 시험 인화 · 평생 1회 구매"
            case .de: return "5 Probeabzüge · Einmalkauf, kein Abo"
            case .fr: return "5 tirages offerts · Achat unique, sans abo"
            case .es: return "5 copias gratis · Pago único, sin suscripción"
            case .it: return "5 stampe prova · Acquisto unico, zero abbon."
            case .pt: return "5 cópias grátis · Compra única, sem assinatura"
            case .ru: return "5 пробных отпечатков · Разовая покупка"
            case .tr: return "5 ücretsiz baskı · Tek seferlik, abonelik yok"
            case .th: return "ฟรี 5 ภาพห้องมืด · ซื้อขาดครั้งเดียว"
            case .idLang: return "5 cetak gratis · Beli sekali, tanpa langganan"
            case .vi: return "5 bản in thử · Mua 1 lần, không thuê bao"
            case .nl: return "5 proefafdrukken · Eenmalig, geen abonnement"
            case .pl: return "5 odbitek próbnych · Zakup raz, bez subskrypcji"
            case .sv: return "5 provkopior · Engångsköp, ingen prenumeration"
            case .ar: return "5 طبعات مجانية · شراء لمرة واحدة بلا اشتراك"
            }
        case .highlights:
            switch c {
            case .zhHans, .zhHant: return "高光"
            case .en, .system: return "Highs"
            case .ja: return "ハイライト"
            case .ko: return "하이라이트"
            case .de: return "Lichter"
            case .fr: return "Hautes lum."
            case .es: return "Altas luces"
            case .it: return "Alte luci"
            case .pt: return "Realces"
            case .ru: return "Света"
            case .tr: return "Parlaklar"
            case .th: return "ไฮไลต์"
            case .idLang: return "Sorotan"
            case .vi: return "Vùng sáng"
            case .nl: return "Hooglicht"
            case .pl: return "Światła"
            case .sv: return "Högdager"
            case .ar: return "الإضاءة"
            }
        case .shadows:
            switch c {
            case .zhHans, .zhHant: return "低光"
            case .en, .system: return "Shadows"
            case .ja: return "シャドウ"
            case .ko: return "섀도우"
            case .de: return "Tiefen"
            case .fr: return "Ombres"
            case .es: return "Sombras"
            case .it: return "Ombre"
            case .pt: return "Sombras"
            case .ru: return "Тени"
            case .tr: return "Gölgeler"
            case .th: return "เงามืด"
            case .idLang: return "Bayangan"
            case .vi: return "Vùng tối"
            case .nl: return "Schaduw"
            case .pl: return "Cienie"
            case .sv: return "Skuggor"
            case .ar: return "الظلال"
            }
        case .grade:
            switch c {
            case .zhHans, .zhHant: return "反差"
            case .en, .system: return "Grade"
            case .ja: return "号数"
            case .ko: return "호수"
            case .de: return "Gradation"
            case .fr: return "Grade"
            case .es: return "Grado"
            case .it: return "Grado"
            case .pt: return "Grau"
            case .ru: return "Контраст"
            case .tr: return "Derece"
            case .th: return "เกรด"
            case .idLang: return "Kontras"
            case .vi: return "Độ tương phản"
            case .nl: return "Gradatie"
            case .pl: return "Gradacja"
            case .sv: return "Grad"
            case .ar: return "التباين"
            }
        case .grain:
            switch c {
            case .zhHans: return "颗粒"
            case .zhHant: return "顆粒"
            case .en, .system: return "Grain"
            case .ja: return "粒状"
            case .ko: return "입자"
            case .de: return "Korn"
            case .fr: return "Grain"
            case .es: return "Grano"
            case .it: return "Grana"
            case .pt: return "Grão"
            case .ru: return "Зерно"
            case .tr: return "Gren"
            case .th: return "เกรน"
            case .idLang: return "Butiran"
            case .vi: return "Hạt phim"
            case .nl: return "Korrel"
            case .pl: return "Ziarno"
            case .sv: return "Korn"
            case .ar: return "التحبب"
            }
        case .dodgeBurn:
            switch c {
            case .zhHans: return "加减"
            case .zhHant: return "加減"
            case .en, .system: return "D&B"
            case .ja: return "覆焼"
            case .ko: return "닷지"
            case .de: return "D&B"
            case .fr: return "Maq."
            case .es: return "D&B"
            case .it: return "D&B"
            case .pt, .ru, .tr, .th, .idLang, .vi, .nl, .pl, .sv, .ar: return "D&B"
            }
        case .dualCard:
            switch c {
            case .zhHans: return "双图"
            case .zhHant: return "雙圖"
            case .en, .system: return "Card"
            case .ja: return "処方"
            case .ko: return "카드"
            case .de: return "Karte"
            case .fr: return "Fiche"
            case .es: return "Ficha"
            case .it: return "Scheda"
            case .pt: return "Cartão"
            case .ru: return "Карта"
            case .tr: return "Kart"
            case .th: return "การ์ด"
            case .idLang: return "Kartu"
            case .vi: return "Thẻ"
            case .nl: return "Kaart"
            case .pl: return "Karta"
            case .sv: return "Kort"
            case .ar: return "بطاقة"
            }
        case .toningSilver:
            switch c {
            case .zhHans: return "纯银"
            case .zhHant: return "純銀"
            case .en, .system: return "Silver"
            case .ja: return "純銀"
            case .ko: return "순은"
            case .de: return "Silber"
            case .fr: return "Argent"
            case .es: return "Plata"
            case .it: return "Argento"
            case .pt: return "Prata"
            case .ru: return "Серебро"
            case .tr: return "Gümüş"
            case .th: return "เงินแท้"
            case .idLang: return "Perak"
            case .vi: return "Bạc thuần"
            case .nl: return "Zilver"
            case .pl: return "Srebro"
            case .sv: return "Silver"
            case .ar: return "فضي"
            }
        case .toningSelenium:
            switch c {
            case .zhHans: return "硒调"
            case .zhHant: return "硒調"
            case .en, .system: return "Selenium"
            case .ja: return "セレン"
            case .ko: return "셀레늄"
            case .de: return "Selen"
            case .fr: return "Sélénium"
            case .es: return "Selenio"
            case .it: return "Selenio"
            case .pt: return "Selênio"
            case .ru: return "Селен"
            case .tr: return "Selenyum"
            case .th: return "ซีลีเนียม"
            case .idLang: return "Selenium"
            case .vi: return "Selen"
            case .nl: return "Seleen"
            case .pl: return "Selen"
            case .sv: return "Selen"
            case .ar: return "سيلينيوم"
            }
        case .toningWarm:
            switch c {
            case .zhHans: return "暖调"
            case .zhHant: return "暖調"
            case .en, .system: return "Warm"
            case .ja: return "温黒調"
            case .ko: return "웜톤"
            case .de: return "Warm"
            case .fr: return "Chaud"
            case .es: return "Cálido"
            case .it: return "Caldo"
            case .pt: return "Quente"
            case .ru: return "Тёплый"
            case .tr: return "Sıcak"
            case .th: return "โทนอุ่น"
            case .idLang: return "Hangat"
            case .vi: return "Tông ấm"
            case .nl: return "Warm"
            case .pl: return "Ciepły"
            case .sv: return "Varm"
            case .ar: return "دافئ"
            }
        case .chemStandard:
            switch c {
            case .zhHans: return "标准"
            case .zhHant: return "標準"
            case .ja: return "標準"
            case .ko: return "표준"
            default: return "STD"
            }
        case .chemTwoBath:
            switch c {
            case .zhHans: return "双浴"
            case .zhHant: return "雙浴"
            case .ja: return "二浴"
            case .ko: return "2욕"
            case .de: return "2-BAD"
            case .fr: return "2-BAIN"
            case .es: return "2-BAÑO"
            case .it: return "2-BAGNI"
            default: return "2-BATH"
            }
        case .chemTwoTray:
            switch c {
            case .zhHans: return "双盘"
            case .zhHant: return "雙盤"
            case .ja: return "二皿"
            case .ko: return "2트레이"
            case .de: return "2-SCH."
            case .fr: return "2-CUV."
            case .es: return "2-BAND"
            case .it: return "2-VASC"
            default: return "2-TRAY"
            }
        case .chemSplitGrade:
            switch c {
            case .zhHans, .zhHant: return "分级"
            case .ja: return "多階調"
            case .ko: return "분할"
            default: return "SPLIT"
            }
        case .matFull:
            switch c {
            case .zhHans, .zhHant: return "满幅"
            case .en, .system: return "Full"
            case .ja: return "全面"
            case .ko: return "가득"
            case .de: return "Voll"
            case .fr: return "Plein"
            case .es: return "Pleno"
            case .it: return "Pieno"
            case .pt: return "Cheio"
            case .ru: return "Полный"
            case .tr: return "Tam"
            case .th: return "เต็มกรอบ"
            case .idLang: return "Penuh"
            case .vi: return "Tràn viền"
            case .nl: return "Vol"
            case .pl: return "Pełny"
            case .sv: return "Full"
            case .ar: return "كامل"
            }
        case .matMuseum:
            switch c {
            case .zhHans: return "卡纸"
            case .zhHant: return "卡紙"
            case .en, .system: return "Mat"
            case .ja: return "マット"
            case .ko: return "매트"
            case .de: return "Passep."
            case .fr: return "Marge"
            case .es: return "Paspartú"
            case .it: return "Passep."
            case .pt: return "Paspatur"
            case .ru: return "Паспарту"
            case .tr: return "Paspartu"
            case .th: return "ขอบขาว"
            case .idLang: return "Bingkai"
            case .vi: return "Khung trắng"
            case .nl: return "Passep."
            case .pl: return "Passep."
            case .sv: return "Passep."
            case .ar: return "إطار"
            }
        case .matCarrier:
            switch c {
            case .zhHans, .zhHant: return "黑框"
            case .en, .system: return "Carrier"
            case .ja: return "黒縁"
            case .ko: return "캐리어"
            case .de: return "Rahmen"
            case .fr: return "Bord"
            case .es: return "Marco"
            case .it: return "Bordo"
            case .pt: return "Borda"
            case .ru: return "Рамка"
            case .tr: return "Çerçeve"
            case .th: return "ขอบดำ"
            case .idLang: return "Tepi Hitam"
            case .vi: return "Viền đen"
            case .nl: return "Rand"
            case .pl: return "Ramka"
            case .sv: return "Ram"
            case .ar: return "إطار أسود"
            }
        case .recipeCard:
            switch c {
            case .zhHans, .zhHant: return "配方卡"
            case .en, .system: return "CARD"
            case .ja: return "処方箋"
            case .ko: return "레시피"
            case .de: return "REZEPT"
            case .fr: return "FICHE"
            case .es: return "RECETA"
            case .it: return "RICETTA"
            case .pt: return "RECEITA"
            case .ru: return "РЕЦЕПТ"
            case .tr: return "REÇETE"
            case .th: return "การ์ดสูตร"
            case .idLang: return "RESEP"
            case .vi: return "THẺ MÀU"
            case .nl: return "RECEPT"
            case .pl: return "RECEPTA"
            case .sv: return "RECEPT"
            case .ar: return "بطاقة"
            }
        case .exposePrint:
            return "EXPOSE"
        case .formatLabel:
            switch c {
            case .zhHans: return "画幅"
            case .zhHant: return "畫幅"
            case .en, .system: return "RATIO"
            case .ja: return "比率"
            case .ko: return "비율"
            case .de, .fr: return "FORMAT"
            case .es, .it, .pt: return "FORMATO"
            case .ru: return "ФОРМАТ"
            case .tr: return "ORAN"
            case .th: return "สัดส่วน"
            case .idLang: return "RASIO"
            case .vi: return "TỶ LỆ"
            case .nl: return "FORMAAT"
            case .pl: return "FORMAT"
            case .sv: return "FORMAT"
            case .ar: return "النسبة"
            }
        case .filterLabel:
            switch c {
            case .zhHans: return "滤镜"
            case .zhHant: return "濾鏡"
            case .en, .system, .de, .nl, .sv: return "FILTER"
            case .ja: return "フィルター"
            case .ko: return "필터"
            case .fr: return "FILTRE"
            case .es, .it, .pt: return "FILTRO"
            case .ru: return "ФИЛЬТР"
            case .tr: return "FİLTRE"
            case .th: return "ฟิลเตอร์"
            case .idLang: return "FILTER"
            case .vi: return "BỘ LỌC"
            case .pl: return "FILTR"
            case .ar: return "فلتر"
            }
        case .volumeShutterTitle:
            switch c {
            case .zhHans: return "实体音量键盲拍快门"
            case .zhHant: return "實體音量鍵盲拍快門"
            case .en, .system: return "Volume-Button Blind Shutter"
            case .ja: return "音量ボタン・ブラインドシャッター"
            case .ko: return "볼륨 버튼 블라인드 셔터"
            case .de: return "Lautstärketaste als Auslöser"
            case .fr: return "Déclencheur par touche volume"
            case .es: return "Disparador con botón de volumen"
            case .it: return "Scatto con tasto volume"
            case .pt: return "Disparo pelo botão de volume"
            case .ru: return "Спуск кнопкой громкости"
            case .tr: return "Ses Tuşuyla Deklanşör"
            case .th: return "กดชัตเตอร์ด้วยปุ่มระดับเสียง"
            case .idLang: return "Rana Tombol Volume"
            case .vi: return "Chụp nhanh bằng phím âm lượng"
            case .nl: return "Volumeknop als ontspanknop"
            case .pl: return "Spust migawki przyciskiem głośności"
            case .sv: return "Volymknapp som avtryckare"
            case .ar: return "الغالق عبر زر مستوى الصوت"
            }
        case .horizonLevelTitle:
            switch c {
            case .zhHans: return "陀螺仪电子水平仪"
            case .zhHant: return "陀螺儀電子水平儀"
            case .en, .system: return "Gyroscope Optical Horizon Level"
            case .ja: return "ジャイロ電子水準器"
            case .ko: return "자이로 광학 수평계"
            case .de: return "Optische Wasserwaage"
            case .fr: return "Niveau d'horizon optique"
            case .es: return "Nivel de horizonte óptico"
            case .it: return "Livella ottica giroscopica"
            case .pt: return "Nível de horizonte giroscópico"
            case .ru: return "Оптический уровень горизонта"
            case .tr: return "Jiroskoplu Ufuk Terazisi"
            case .th: return "ระดับน้ำไจโรสโคป"
            case .idLang: return "Level Horizon Giroskop"
            case .vi: return "Cân bằng chân trời con quay"
            case .nl: return "Optische horizonwaterpas"
            case .pl: return "Poziomica horyzontu"
            case .sv: return "Optisk horisontnivå"
            case .ar: return "ميزان الأفق البصري"
            }
        case .selfTimerTitle:
            switch c {
            case .zhHans: return "自拍倒计时"
            case .zhHant: return "自拍倒數計時"
            case .en, .system: return "Self-Timer"
            case .ja: return "セルフタイマー"
            case .ko: return "셀프 타이머"
            case .de: return "Selbstauslöser"
            case .fr: return "Retardateur"
            case .es: return "Temporizador"
            case .it: return "Autoscatto"
            case .pt: return "Temporizador"
            case .ru: return "Автоспуск"
            case .tr: return "Zamanlayıcı"
            case .th: return "ตั้งเวลาถ่าย"
            case .idLang: return "Pewaktu Otomatis"
            case .vi: return "Hẹn giờ chụp"
            case .nl: return "Zelfontspanner"
            case .pl: return "Samowyzwalacz"
            case .sv: return "Självutlösare"
            case .ar: return "المؤقت الذاتي"
            }
        case .orientationTitle:
            switch c {
            case .zhHans: return "横屏操作界面模式"
            case .zhHant: return "橫屏操作介面模式"
            case .en, .system: return "Landscape / Orientation Mode"
            case .ja: return "横画面レイアウト設定"
            case .ko: return "가로 화면 레이아웃 모드"
            case .de: return "Querformat-Modus"
            case .fr: return "Mode Paysage / Orientation"
            case .es: return "Modo horizontal / Orientación"
            case .it: return "Modalità Orizzontale"
            case .pt: return "Modo Paisagem / Orientação"
            case .ru: return "Режим ориентации экрана"
            case .tr: return "Yatay / Yönlendirme Modu"
            case .th: return "โหมดแนวนอนและการหมุนจอ"
            case .idLang: return "Mode Lanskap / Orientasi"
            case .vi: return "Chế độ ngang / Xoay màn hình"
            case .nl: return "Landschap- / oriëntatiemodus"
            case .pl: return "Tryb poziomy / Orientacja"
            case .sv: return "Liggande / Orienteringsläge"
            case .ar: return "وضع الشاشة الأفقية"
            }
        }
    }
}
