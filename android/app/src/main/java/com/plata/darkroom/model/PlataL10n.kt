package com.plata.darkroom.model

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import java.io.File
import java.util.Locale

val LocalAppLanguage = compositionLocalOf { AppLanguage.SYSTEM }

@Composable
fun tr(zhHans: String): String = PlataL10n.tr(zhHans, LocalAppLanguage.current)

@Composable
fun trf(template: String, vararg args: Any): String = PlataL10n.trf(template, LocalAppLanguage.current, *args)

/**
 * 19-language silver-gelatin photography & darkroom terminology engine for Ag47 Android,
 * mirroring iOS PlataL10n.swift 1:1 (zh-Hans, zh-Hant, en, ja, ko, de, fr, es, it, pt, ru, tr, th, id, vi, nl, pl, sv, ar).
 */
enum class AppLanguage(
    val code: String,
    val nativeLabel: String,
    val shortBadge: String
) {
    SYSTEM("AUTO", "跟随系统 · Auto", "AUTO"),
    ZH_HANS("zh-Hans", "简体中文", "简中"),
    ZH_HANT("zh-Hant", "繁體中文", "繁中"),
    EN("en", "English", "EN"),
    JA("ja", "日本語", "日本語"),
    KO("ko", "한국어", "한국어"),
    DE("de", "Deutsch", "DE"),
    FR("fr", "Français", "FR"),
    ES("es", "Español", "ES"),
    IT("it", "Italiano", "IT"),
    PT("pt", "Português", "PT"),
    RU("ru", "Русский", "RU"),
    TR("tr", "Türkçe", "TR"),
    TH("th", "ไทย", "ไทย"),
    ID("id", "Indonesia", "ID"),
    VI("vi", "Tiếng Việt", "VI"),
    NL("nl", "Nederlands", "NL"),
    PL("pl", "Polski", "PL"),
    SV("sv", "Svenska", "SV"),
    AR("ar", "العربية", "AR");

    fun resolvedConcrete(): AppLanguage {
        if (this != SYSTEM) return this
        val tag = Locale.getDefault().toLanguageTag().lowercase(Locale.US)
        return when {
            tag.startsWith("zh-hant") || tag.startsWith("zh-tw") || tag.startsWith("zh-hk") || tag.startsWith("zh-mo") -> ZH_HANT
            tag.startsWith("zh") -> ZH_HANS
            tag.startsWith("ja") -> JA
            tag.startsWith("ko") -> KO
            tag.startsWith("de") -> DE
            tag.startsWith("fr") -> FR
            tag.startsWith("es") -> ES
            tag.startsWith("it") -> IT
            tag.startsWith("pt") -> PT
            tag.startsWith("ru") -> RU
            tag.startsWith("tr") -> TR
            tag.startsWith("th") -> TH
            tag.startsWith("id") || tag.startsWith("in") -> ID
            tag.startsWith("vi") -> VI
            tag.startsWith("nl") -> NL
            tag.startsWith("pl") -> PL
            tag.startsWith("sv") -> SV
            tag.startsWith("ar") -> AR
            else -> EN
        }
    }

    fun next(): AppLanguage {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

enum class L10nKey {
    DARKROOM_TITLE,
    RAW_PIPELINE_TITLE,
    RAW_PIPELINE_GUIDE_LINK,
    LANGUAGE_TITLE,
    PAPER_BOX_LABEL,
    GRADE,
    TONING_SELENIUM,
    DUAL_CARD,
    RECIPE_CARD
}

object PlataL10n {
    @Volatile
    private var phraseTable: Map<String, Map<String, String>> = emptyMap()

    @Volatile
    private var loaded: Boolean = false

    fun init(context: Context) {
        if (loaded) return
        runCatching {
            val raw = context.assets.open("plata_l10n_9lang.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            phraseTable = parseJsonTable(raw)
            loaded = true
        }
    }

    private fun ensureLoadedForJvmTest() {
        if (loaded) return
        val candidates = listOf(
            File("src/main/assets/plata_l10n_9lang.json"),
            File("app/src/main/assets/plata_l10n_9lang.json"),
            File("android/app/src/main/assets/plata_l10n_9lang.json")
        )
        for (f in candidates) {
            if (f.exists()) {
                runCatching {
                    phraseTable = parseJsonTable(f.readText(Charsets.UTF_8))
                    loaded = true
                }
                if (loaded) break
            }
        }
    }

    private fun parseJsonTable(raw: String): Map<String, Map<String, String>> {
        val out = HashMap<String, Map<String, String>>(400)
        var i = 0
        val n = raw.length

        fun skipWs() {
            while (i < n && raw[i].isWhitespace()) i++
        }

        fun readString(): String {
            skipWs()
            if (i >= n || raw[i] != '"') error("Expected '\"' at $i")
            i++
            val sb = StringBuilder()
            while (i < n) {
                val ch = raw[i++]
                when (ch) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (i >= n) error("Unterminated escape")
                        when (val esc = raw[i++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                val hex = raw.substring(i, i + 4)
                                sb.append(hex.toInt(16).toChar())
                                i += 4
                            }
                            else -> sb.append(esc)
                        }
                    }
                    else -> sb.append(ch)
                }
            }
            error("Unterminated string")
        }

        fun expect(c: Char) {
            skipWs()
            if (i >= n || raw[i] != c) error("Expected '$c' at $i")
            i++
        }

        expect('{')
        skipWs()
        while (i < n && raw[i] != '}') {
            val phraseKey = readString()
            expect(':')
            expect('{')
            val row = HashMap<String, String>(8)
            skipWs()
            while (i < n && raw[i] != '}') {
                val lang = readString()
                expect(':')
                val translated = readString()
                row[lang] = translated
                skipWs()
                if (i < n && raw[i] == ',') {
                    i++
                    skipWs()
                }
            }
            expect('}')
            out[phraseKey] = row
            skipWs()
            if (i < n && raw[i] == ',') {
                i++
                skipWs()
            }
        }
        return out
    }

    fun tableSize(): Int {
        ensureLoadedForJvmTest()
        return phraseTable.size
    }

    fun tr(zhHans: String, language: AppLanguage): String {
        val c = language.resolvedConcrete()
        if (c == AppLanguage.ZH_HANS) return zhHans
        ensureLoadedForJvmTest()
        val row = phraseTable[zhHans] ?: return zhHans
        return row[c.code] ?: row["en"] ?: zhHans
    }

    fun trf(template: String, language: AppLanguage, vararg args: Any): String {
        val localized = tr(template, language).replace("%@", "%s")
        return runCatching {
            String.format(Locale.US, localized, *args)
        }.getOrDefault(localized)
    }

    fun text(key: L10nKey, language: AppLanguage): String {
        val row = controlLabels.getValue(key)
        return row[language.resolvedConcrete().code] ?: row.getValue("en")
    }

    // Match AppLanguage.code, independent of the order of enum declarations.
    private val controlLabels = mapOf(
        L10nKey.DARKROOM_TITLE to mapOf(
            "zh-Hans" to "银盐暗房", "zh-Hant" to "银盐暗房", "en" to "Silver Darkroom", "ja" to "銀塩暗室", "ko" to "은염 암실",
            "de" to "Dunkelkammer", "fr" to "Chambre noire", "es" to "Cuarto oscuro", "it" to "Camera oscura",
            "pt" to "Câmara Escura", "ru" to "Тёмная комната", "tr" to "Karanlık Oda", "th" to "ห้องมืดซิลเวอร์",
            "id" to "Kamar Gelap", "vi" to "Phòng tối bạc", "nl" to "Donkere kamer", "pl" to "Ciemnia srebrowa",
            "sv" to "Mörkrum", "ar" to "الغرفة المظلمة",
        ),
        L10nKey.RAW_PIPELINE_TITLE to mapOf(
            "zh-Hans" to "原生 RAW 采集管线", "zh-Hant" to "原生 RAW 擷取管線", "en" to "Native RAW Pipeline",
            "ja" to "ネイティブ RAW 収録", "ko" to "네이티브 RAW 파이프라인", "de" to "Native RAW-Pipeline",
            "fr" to "Pipeline RAW natif", "es" to "Flujo RAW nativo", "it" to "Pipeline RAW nativa",
            "pt" to "Pipeline RAW Nativo", "ru" to "Нативный RAW-тракт", "tr" to "Doğal RAW Hattı",
            "th" to "ไปป์ไลน์ RAW แท้", "id" to "Alur RAW Asli", "vi" to "Luồng RAW gốc",
            "nl" to "Native RAW-pijplijn", "pl" to "Natywny potok RAW", "sv" to "Inbyggd RAW-kedja",
            "ar" to "مسار RAW الأصلي",
        ),
        L10nKey.RAW_PIPELINE_GUIDE_LINK to mapOf(
            "zh-Hans" to "原理详解", "zh-Hant" to "原理詳解", "en" to "Guide", "ja" to "詳細ガイド", "ko" to "원리 안내",
            "de" to "Anleitung", "fr" to "Guide", "es" to "Guía", "it" to "Guida", "pt" to "Guia", "ru" to "Гид",
            "tr" to "Rehber", "th" to "คู่มือ", "id" to "Panduan", "vi" to "Hướng dẫn", "nl" to "Gids",
            "pl" to "Przewodnik", "sv" to "Guide", "ar" to "الدليل",
        ),
        L10nKey.LANGUAGE_TITLE to mapOf(
            "zh-Hans" to "界面语言（19 语种暗房术语）", "zh-Hant" to "介面語言（19 語種暗房術語）",
            "en" to "Interface Language (19 Locales)", "ja" to "表示言語（19言語・暗室用語）", "ko" to "인터페이스 언어 (19개 언어)",
            "de" to "Sprache (19 Sprachen)", "fr" to "Langue (19 langues)", "es" to "Idioma (19 idiomas)",
            "it" to "Lingua (19 lingue)", "pt" to "Idioma (19 idiomas)", "ru" to "Язык интерфейса (19 языков)",
            "tr" to "Arayüz Dili (19 Dil)", "th" to "ภาษาอินเทอร์เฟซ (19 ภาษา)",
            "id" to "Bahasa Antarmuka (19 Bahasa)", "vi" to "Ngôn ngữ giao diện (19 ngôn ngữ)",
            "nl" to "Taal (19 talen)", "pl" to "Język interfejsu (19 języków)",
            "sv" to "Gränssnittsspråk (19 språk)", "ar" to "لغة الواجهة (19 لغة)",
        ),
        L10nKey.PAPER_BOX_LABEL to mapOf(
            "zh-Hans" to "5 张免费试印 · 一次买断绝无订阅", "zh-Hant" to "5 張免費試印 · 一次買斷絕無訂閱",
            "en" to "5 Free Trial Prints · One-Time Unlock, Zero Sub", "ja" to "5枚無料試印 · 買い切り（サブスクなし）",
            "ko" to "5매 무료 시험 인화 · 평생 1회 구매", "de" to "5 Probeabzüge · Einmalkauf, kein Abo",
            "fr" to "5 tirages offerts · Achat unique, sans abo",
            "es" to "5 copias gratis · Pago único, sin suscripción",
            "it" to "5 stampe prova · Acquisto unico, zero abbon.",
            "pt" to "5 cópias grátis · Compra única, sem assinatura",
            "ru" to "5 пробных отпечатков · Разовая покупка",
            "tr" to "5 ücretsiz baskı · Tek seferlik, abonelik yok", "th" to "ฟรี 5 ภาพห้องมืด · ซื้อขาดครั้งเดียว",
            "id" to "5 cetak gratis · Beli sekali, tanpa langganan",
            "vi" to "5 bản in thử · Mua 1 lần, không thuê bao",
            "nl" to "5 proefafdrukken · Eenmalig, geen abonnement",
            "pl" to "5 odbitek próbnych · Zakup raz, bez subskrypcji",
            "sv" to "5 provkopior · Engångsköp, ingen prenumeration",
            "ar" to "5 طبعات مجانية · شراء لمرة واحدة بلا اشتراك",
        ),
        L10nKey.GRADE to mapOf(
            "zh-Hans" to "反差", "zh-Hant" to "反差", "en" to "Grade", "ja" to "号数", "ko" to "호수", "de" to "Gradation",
            "fr" to "Grade", "es" to "Grado", "it" to "Grado", "pt" to "Grau", "ru" to "Контраст", "tr" to "Derece",
            "th" to "เกรด", "id" to "Kontras", "vi" to "Độ tương phản", "nl" to "Gradatie", "pl" to "Gradacja",
            "sv" to "Grad", "ar" to "التباين",
        ),
        L10nKey.TONING_SELENIUM to mapOf(
            "zh-Hans" to "硒调", "zh-Hant" to "硒調", "en" to "Selenium", "ja" to "セレン", "ko" to "셀레늄", "de" to "Selen",
            "fr" to "Sélénium", "es" to "Selenio", "it" to "Selenio", "pt" to "Selênio", "ru" to "Селен",
            "tr" to "Selenyum", "th" to "ซีลีเนียม", "id" to "Selenium", "vi" to "Selen", "nl" to "Seleen",
            "pl" to "Selen", "sv" to "Selen", "ar" to "سيلينيوم",
        ),
        L10nKey.DUAL_CARD to mapOf(
            "zh-Hans" to "双图", "zh-Hant" to "雙圖", "en" to "Card", "ja" to "処方", "ko" to "카드", "de" to "Karte",
            "fr" to "Fiche", "es" to "Ficha", "it" to "Scheda", "pt" to "Cartão", "ru" to "Карта", "tr" to "Kart",
            "th" to "การ์ด", "id" to "Kartu", "vi" to "Thẻ", "nl" to "Kaart", "pl" to "Karta", "sv" to "Kort",
            "ar" to "بطاقة",
        ),
        L10nKey.RECIPE_CARD to mapOf(
            "zh-Hans" to "配方卡", "zh-Hant" to "配方卡", "en" to "CARD", "ja" to "処方箋", "ko" to "레시피", "de" to "REZEPT",
            "fr" to "FICHE", "es" to "RECETA", "it" to "RICETTA", "pt" to "RECEITA", "ru" to "РЕЦЕПТ",
            "tr" to "REÇETE", "th" to "การ์ดสูตร", "id" to "RESEP", "vi" to "THẺ MÀU", "nl" to "RECEPT",
            "pl" to "RECEPTA", "sv" to "RECEPT", "ar" to "بطاقة",
        ),
    )
}
