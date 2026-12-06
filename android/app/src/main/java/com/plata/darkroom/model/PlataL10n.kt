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
 * 9-language silver-gelatin photography & darkroom terminology engine for PLATA Android,
 * mirroring iOS PlataL10n.swift 1:1 (zh-Hans, zh-Hant, en, ja, ko, de, fr, es, it).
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
    IT("it", "Italiano", "IT");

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
        val c = language.resolvedConcrete()
        return when (key) {
            L10nKey.DARKROOM_TITLE -> when (c) {
                AppLanguage.ZH_HANS, AppLanguage.ZH_HANT -> "银盐暗房"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Silver Darkroom"
                AppLanguage.JA -> "銀塩暗室"
                AppLanguage.KO -> "은염 암실"
                AppLanguage.DE -> "Dunkelkammer"
                AppLanguage.FR -> "Chambre noire"
                AppLanguage.ES -> "Cuarto oscuro"
                AppLanguage.IT -> "Camera oscura"
            }
            L10nKey.RAW_PIPELINE_TITLE -> when (c) {
                AppLanguage.ZH_HANS -> "原生 RAW 采集管线"
                AppLanguage.ZH_HANT -> "原生 RAW 擷取管線"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Native RAW Pipeline"
                AppLanguage.JA -> "ネイティブ RAW 収録"
                AppLanguage.KO -> "네이티브 RAW 파이프라인"
                AppLanguage.DE -> "Native RAW-Pipeline"
                AppLanguage.FR -> "Pipeline RAW natif"
                AppLanguage.ES -> "Flujo RAW nativo"
                AppLanguage.IT -> "Pipeline RAW nativa"
            }
            L10nKey.RAW_PIPELINE_GUIDE_LINK -> when (c) {
                AppLanguage.ZH_HANS -> "原理详解"
                AppLanguage.ZH_HANT -> "原理詳解"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Guide"
                AppLanguage.JA -> "詳細ガイド"
                AppLanguage.KO -> "원리 안내"
                AppLanguage.DE -> "Anleitung"
                AppLanguage.FR -> "Guide"
                AppLanguage.ES -> "Guía"
                AppLanguage.IT -> "Guida"
            }
            L10nKey.LANGUAGE_TITLE -> when (c) {
                AppLanguage.ZH_HANS -> "界面语言（9 语种暗房术语）"
                AppLanguage.ZH_HANT -> "介面語言（9 語種暗房術語）"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Interface Language (9 Locales)"
                AppLanguage.JA -> "表示言語（暗室専門用語対応）"
                AppLanguage.KO -> "인터페이스 언어 (암실 전문 용어)"
                AppLanguage.DE -> "Sprache (Dunkelkammer-Begriffe)"
                AppLanguage.FR -> "Langue (Termes argentiques)"
                AppLanguage.ES -> "Idioma (Términos de laboratorio)"
                AppLanguage.IT -> "Lingua (Terminologia camera oscura)"
            }
            L10nKey.PAPER_BOX_LABEL -> when (c) {
                AppLanguage.ZH_HANS -> "24 张免费试印相纸盒 · 一次买断绝无订阅"
                AppLanguage.ZH_HANT -> "24 張免費試印相紙盒 · 一次買斷絕無訂閱"
                AppLanguage.EN, AppLanguage.SYSTEM -> "24-Sheet Trial Box · One-Time Unlock, Zero Sub"
                AppLanguage.JA -> "24枚テスト印画紙付 · 買い切り（サブスクなし）"
                AppLanguage.KO -> "24매 테스트 인화지 · 평생 1회 구매 (구독 없음)"
                AppLanguage.DE -> "24-Blatt Testbox · Einmalkauf, kein Abo"
                AppLanguage.FR -> "Boîte 24 tirages · Achat unique, sans abonnement"
                AppLanguage.ES -> "Caja 24 copias · Pago único, sin suscripción"
                AppLanguage.IT -> "Scatola 24 stampe · Acquisto unico, zero abbonamenti"
            }
            L10nKey.GRADE -> when (c) {
                AppLanguage.ZH_HANS, AppLanguage.ZH_HANT -> "反差"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Grade"
                AppLanguage.JA -> "号数"
                AppLanguage.KO -> "호수"
                AppLanguage.DE -> "Gradation"
                AppLanguage.FR -> "Grade"
                AppLanguage.ES -> "Grado"
                AppLanguage.IT -> "Grado"
            }
            L10nKey.TONING_SELENIUM -> when (c) {
                AppLanguage.ZH_HANS -> "硒调"
                AppLanguage.ZH_HANT -> "硒調"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Selenium"
                AppLanguage.JA -> "セレン"
                AppLanguage.KO -> "셀레늄"
                AppLanguage.DE -> "Selen"
                AppLanguage.FR -> "Sélénium"
                AppLanguage.ES -> "Selenio"
                AppLanguage.IT -> "Selenio"
            }
            L10nKey.DUAL_CARD -> when (c) {
                AppLanguage.ZH_HANS -> "双图"
                AppLanguage.ZH_HANT -> "雙圖"
                AppLanguage.EN, AppLanguage.SYSTEM -> "Card"
                AppLanguage.JA -> "処方"
                AppLanguage.KO -> "카드"
                AppLanguage.DE -> "Karte"
                AppLanguage.FR -> "Fiche"
                AppLanguage.ES -> "Ficha"
                AppLanguage.IT -> "Scheda"
            }
            L10nKey.RECIPE_CARD -> when (c) {
                AppLanguage.ZH_HANS, AppLanguage.ZH_HANT -> "配方卡"
                AppLanguage.EN, AppLanguage.SYSTEM -> "CARD"
                AppLanguage.JA -> "処方箋"
                AppLanguage.KO -> "레시피"
                AppLanguage.DE -> "REZEPT"
                AppLanguage.FR -> "FICHE"
                AppLanguage.ES -> "RECETA"
                AppLanguage.IT -> "RICETTA"
            }
        }
    }
}
