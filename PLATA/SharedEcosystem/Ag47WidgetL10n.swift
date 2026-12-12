import Foundation

/// Self-contained 19-language localized copy table for `Ag47WidgetsExtension` and shared AppIntents.
/// Explicitly isolated from main-app `PlataL10n` so WidgetKit Extension never relies on implicit bundle inheritance.
///
/// [P0-3b 修复说明]
/// - 修改原因：提交 `b10429c` 已将 `Ag47GalleryFrameWidget` 纯净化为“单面画廊展片相框 + 7 款博物馆装裱 + 桌面 ‹ / › 切图翻页 + StandBy 暗房安全红灯时钟”，
///   移除了早期原型中的“背面铅笔手记”与“黑白光比罗盘”翻面；但 `widget.gallery.desc` 在 19 国语言下仍声称支持这两项已移除功能，
///   在 iOS 小组件选择器中会引发功能不符（App Store 审核 Guideline 2.3 元数据准确性风险）。
/// - 合规与测试契约：同步更新全部 19 个语种的 `widget.gallery.desc` 为真实定稿特性，保留 `requiredKeys` 完整字典结构，
///   且严格通过 `Ag47EcosystemTests.testWidgetL10nCoversAll19LanguagesWithZeroForbiddenBrands()` 零违禁商标校验。
enum Ag47WidgetL10n {
    static func resolveLanguageCode(_ preferredRaw: String?) -> String {
        if let raw = preferredRaw, !raw.isEmpty, raw != "AUTO", table[raw] != nil {
            return raw
        }
        let sys = Locale.preferredLanguages.first ?? "en"
        if sys.hasPrefix("zh-Hant") || sys.hasPrefix("zh-TW") || sys.hasPrefix("zh-HK") || sys.hasPrefix("zh-MO") {
            return "zh-Hant"
        }
        if sys.hasPrefix("zh") { return "zh-Hans" }
        let prefix = String(sys.prefix(2)).lowercased()
        return table[prefix] != nil ? prefix : "en"
    }

    static func tr(_ key: String, langRaw: String? = nil) -> String {
        let code = resolveLanguageCode(langRaw)
        if let value = table[code]?[key] { return value }
        if let fallback = table["en"]?[key] { return fallback }
        return key
    }

    static let supportedLanguageCodes: [String] = [
        "en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "it",
        "pt", "ru", "tr", "th", "id", "vi", "nl", "pl", "sv", "ar"
    ]

    // Use one typed row per language. The compiler checks that every row supplies every label.
    private struct Labels {
        let widgetGalleryTitle: String
        let widgetGalleryDesc: String
        let widgetDeckTitle: String
        let widgetDeckDesc: String
        let widgetShoot: String
        let widgetSupersnap: String
        let widgetDarkroom: String
        let widgetRecentNeg: String
        let widgetNotesBack: String
        let widgetNotesHeader: String
        let widgetReprint: String
        let widgetCompassTitle: String
        let widgetCompassHard: String
        let widgetCompassSoft: String
        let widgetCompassNoon: String
        let widgetCompassNight: String
        let widgetShadowRatio: String
        let widgetRecommended: String
        let widgetSafelight: String
        let widgetEmptyGallery: String
        let controlShootTitle: String
        let controlSupersnapTitle: String
        let controlDarkroomTitle: String
        let mountGalleryWhite: String
        let mountFullBleed: String
        let mountDarkroomBlack: String
        let mountHandFiled: String
        let mountPerforated135: String
        let mountDoubleRule: String
        let mountInstantPlate: String

        var dictionary: [String: String] {
            [
                "widget.gallery.title": widgetGalleryTitle,
                "widget.gallery.desc": widgetGalleryDesc,
                "widget.deck.title": widgetDeckTitle,
                "widget.deck.desc": widgetDeckDesc,
                "widget.shoot": widgetShoot,
                "widget.supersnap": widgetSupersnap,
                "widget.darkroom": widgetDarkroom,
                "widget.recent_neg": widgetRecentNeg,
                "widget.notes_back": widgetNotesBack,
                "widget.notes_header": widgetNotesHeader,
                "widget.reprint": widgetReprint,
                "widget.compass_title": widgetCompassTitle,
                "widget.compass_hard": widgetCompassHard,
                "widget.compass_soft": widgetCompassSoft,
                "widget.compass_noon": widgetCompassNoon,
                "widget.compass_night": widgetCompassNight,
                "widget.shadow_ratio": widgetShadowRatio,
                "widget.recommended": widgetRecommended,
                "widget.safelight": widgetSafelight,
                "widget.empty_gallery": widgetEmptyGallery,
                "control.shoot.title": controlShootTitle,
                "control.supersnap.title": controlSupersnapTitle,
                "control.darkroom.title": controlDarkroomTitle,
                "mount.galleryWhite": mountGalleryWhite,
                "mount.fullBleed": mountFullBleed,
                "mount.darkroomBlack": mountDarkroomBlack,
                "mount.handFiled": mountHandFiled,
                "mount.perforated135": mountPerforated135,
                "mount.doubleRule": mountDoubleRule,
                "mount.instantPlate": mountInstantPlate,
            ]
        }
    }

    static let requiredKeys: [String] = [
        "widget.gallery.title", "widget.gallery.desc", "widget.deck.title", "widget.deck.desc", "widget.shoot",
        "widget.supersnap", "widget.darkroom", "widget.recent_neg", "widget.notes_back", "widget.notes_header",
        "widget.reprint", "widget.compass_title", "widget.compass_hard", "widget.compass_soft",
        "widget.compass_noon", "widget.compass_night", "widget.shadow_ratio", "widget.recommended",
        "widget.safelight", "widget.empty_gallery", "control.shoot.title", "control.supersnap.title",
        "control.darkroom.title", "mount.galleryWhite", "mount.fullBleed", "mount.darkroomBlack",
        "mount.handFiled", "mount.perforated135", "mount.doubleRule", "mount.instantPlate",
    ]

    static let table: [String: [String: String]] = [
        "en": Labels(
            widgetGalleryTitle: "Gallery Print Frame",
            widgetGalleryDesc: "Silver-gelatin exhibition frame with 7 museum mounts, desktop print stepping, and StandBy darkroom safelight clock.",
            widgetDeckTitle: "Camera Deck",
            widgetDeckDesc: "Precision top-plate launcher for M1–M3 memory banks, SuperSnap, and Darkroom.",
            widgetShoot: "Shoot", widgetSupersnap: "SuperSnap", widgetDarkroom: "Darkroom",
            widgetRecentNeg: "Latest Neg", widgetNotesBack: "Notes", widgetNotesHeader: "DARKROOM PENCIL NOTES",
            widgetReprint: "Reprint →", widgetCompassTitle: "B&W LIGHT COMPASS",
            widgetCompassHard: "Long Shadow Window", widgetCompassSoft: "Balanced Tonal Light",
            widgetCompassNoon: "High Overhead Light", widgetCompassNight: "Low-Light Grain Hour",
            widgetShadowRatio: "Shadow", widgetRecommended: "Suggested", widgetSafelight: "DARKROOM SAFELIGHT",
            widgetEmptyGallery: "Capture your first silver print", controlShootTitle: "Ag47 Camera",
            controlSupersnapTitle: "Ag47 SuperSnap", controlDarkroomTitle: "Ag47 Darkroom",
            mountGalleryWhite: "Gallery White", mountFullBleed: "Full Bleed", mountDarkroomBlack: "Darkroom Black",
            mountHandFiled: "Hand-Filed", mountPerforated135: "135 Sprocket", mountDoubleRule: "Double Rule",
            mountInstantPlate: "Instant Plate"
        ).dictionary,
        "zh-Hans": Labels(
            widgetGalleryTitle: "画廊展片相框", widgetGalleryDesc: "无酸白卡银盐展片相框，支持 7 款博物馆装裱、桌面切图翻页与 StandBy 暗房安全红灯时钟。",
            widgetDeckTitle: "机身快捷拨盘", widgetDeckDesc: "复刻德系阳极氧化机顶甲板，一步直达 M1–M3 记忆档、SuperSnap 盲拍与暗房。",
            widgetShoot: "拍摄", widgetSupersnap: "盲拍", widgetDarkroom: "暗房", widgetRecentNeg: "最近底片",
            widgetNotesBack: "翻面", widgetNotesHeader: "相纸背面 · 暗房铅笔手记", widgetReprint: "重印 →",
            widgetCompassTitle: "黑白光比罗盘 · 离线", widgetCompassHard: "长影硬光窗口", widgetCompassSoft: "柔光层次窗口",
            widgetCompassNoon: "正午硬顶光", widgetCompassNight: "暗夜粗粒时刻", widgetShadowRatio: "影长",
            widgetRecommended: "建议组合", widgetSafelight: "暗房安全红灯", widgetEmptyGallery: "拍下你的第一张银盐展片",
            controlShootTitle: "Ag47 拍摄", controlSupersnapTitle: "Ag47 盲拍", controlDarkroomTitle: "Ag47 暗房",
            mountGalleryWhite: "画廊白卡", mountFullBleed: "满幅原片", mountDarkroomBlack: "暗房黑卡", mountHandFiled: "手工锉边",
            mountPerforated135: "135 齿孔", mountDoubleRule: "典藏双线", mountInstantPlate: "即影展片"
        ).dictionary,
        "zh-Hant": Labels(
            widgetGalleryTitle: "畫廊展片相框", widgetGalleryDesc: "無酸白卡銀鹽展片相框，支援 7 款博物館裝裱、桌面切圖翻頁與 StandBy 暗房安全紅燈時鐘。",
            widgetDeckTitle: "機身快捷撥盤", widgetDeckDesc: "復刻精密陽極氧化機頂甲板，一鍵直達 M1–M3 記憶檔、SuperSnap 盲拍與暗房。",
            widgetShoot: "拍攝", widgetSupersnap: "盲拍", widgetDarkroom: "暗房", widgetRecentNeg: "最近底片",
            widgetNotesBack: "翻面", widgetNotesHeader: "相紙背面 · 暗房鉛筆手記", widgetReprint: "重印 →",
            widgetCompassTitle: "黑白光比羅盤 · 離線", widgetCompassHard: "長影硬光窗口", widgetCompassSoft: "柔光層次窗口",
            widgetCompassNoon: "正午硬頂光", widgetCompassNight: "暗夜粗粒時刻", widgetShadowRatio: "影長",
            widgetRecommended: "建議組合", widgetSafelight: "暗房安全紅燈", widgetEmptyGallery: "拍下你的第一張銀鹽展片",
            controlShootTitle: "Ag47 拍攝", controlSupersnapTitle: "Ag47 盲拍", controlDarkroomTitle: "Ag47 暗房",
            mountGalleryWhite: "畫廊白卡", mountFullBleed: "滿幅原片", mountDarkroomBlack: "暗房黑卡", mountHandFiled: "手工銼邊",
            mountPerforated135: "135 齒孔", mountDoubleRule: "典藏雙線", mountInstantPlate: "即影展片"
        ).dictionary,
        "ja": Labels(
            widgetGalleryTitle: "ギャラリー展片フレーム",
            widgetGalleryDesc: "バライタ紙の銀塩展片フレーム。7種の美術館マット、デスクトップ切替、StandBy暗室赤灯時計に対応。", widgetDeckTitle: "カメラトップデッキ",
            widgetDeckDesc: "M1–M3メモリー、SuperSnap、暗室へワンタップ起動。", widgetShoot: "撮影", widgetSupersnap: "ブラインド",
            widgetDarkroom: "暗室", widgetRecentNeg: "最新ネガ", widgetNotesBack: "裏面", widgetNotesHeader: "暗室プリントメモ",
            widgetReprint: "再焼付 →", widgetCompassTitle: "モノクロ光比コンパス", widgetCompassHard: "長い影の硬光帯",
            widgetCompassSoft: "均衡した斜光", widgetCompassNoon: "トップライト帯", widgetCompassNight: "低照度グレイン帯",
            widgetShadowRatio: "影比", widgetRecommended: "推奨", widgetSafelight: "暗室セーフライト",
            widgetEmptyGallery: "最初の銀塩写真を撮影", controlShootTitle: "Ag47 撮影", controlSupersnapTitle: "Ag47 盲拍",
            controlDarkroomTitle: "Ag47 暗室", mountGalleryWhite: "白マット", mountFullBleed: "フルブリード",
            mountDarkroomBlack: "暗室黒マット", mountHandFiled: "手ヤスリ縁", mountPerforated135: "135パーフォ",
            mountDoubleRule: "ダブルライン", mountInstantPlate: "インスタント"
        ).dictionary,
        "ko": Labels(
            widgetGalleryTitle: "갤러리 프린트 액자",
            widgetGalleryDesc: "바라이타 은염 프린트 액자. 7종 뮤지엄 매트, 데스크톱 사진 전환 및 StandBy 암실 적등 시계 지원.",
            widgetDeckTitle: "카메라 데크", widgetDeckDesc: "M1–M3 메모리, SuperSnap, 암실로 즉시 진입합니다.", widgetShoot: "촬영",
            widgetSupersnap: "블라인드", widgetDarkroom: "암실", widgetRecentNeg: "최근 네거", widgetNotesBack: "뒷면",
            widgetNotesHeader: "암실 연필 노트", widgetReprint: "재인화 →", widgetCompassTitle: "흑백 광비 나침반",
            widgetCompassHard: "긴 그림자 하드 라이트", widgetCompassSoft: "균형 잡힌 사광", widgetCompassNoon: "정오 탑 라이트",
            widgetCompassNight: "저조도 그레인 타임", widgetShadowRatio: "그림자", widgetRecommended: "추천",
            widgetSafelight: "암실 세이프라이트", widgetEmptyGallery: "첫 은염 사진을 촬영하세요", controlShootTitle: "Ag47 촬영",
            controlSupersnapTitle: "Ag47 블라인드", controlDarkroomTitle: "Ag47 암실", mountGalleryWhite: "갤러리 화이트",
            mountFullBleed: "풀블리드", mountDarkroomBlack: "다크룸 블랙", mountHandFiled: "수작업 파일",
            mountPerforated135: "135 필름", mountDoubleRule: "더블라인", mountInstantPlate: "인스턴트"
        ).dictionary,
        "de": Labels(
            widgetGalleryTitle: "Galerie-Bilderrahmen",
            widgetGalleryDesc: "Silbergelatine-Rahmen mit 7 Museums-Passepartouts, Direktblättern und StandBy-Dunkelkammer-Rotlichtuhr.",
            widgetDeckTitle: "Kamera-Deck",
            widgetDeckDesc: "Direktzugriff auf M1–M3 Speicher, SuperSnap und Dunkelkammer.", widgetShoot: "Aufnahme",
            widgetSupersnap: "SuperSnap", widgetDarkroom: "Dunkelkammer", widgetRecentNeg: "Letztes Neg.",
            widgetNotesBack: "Notiz", widgetNotesHeader: "DUNKELKAMMER-NOTIZEN", widgetReprint: "Abzug →",
            widgetCompassTitle: "S/W-LICHTKOMPASS", widgetCompassHard: "Hartes Langschattenlicht",
            widgetCompassSoft: "Ausgewogenes Seitenlicht", widgetCompassNoon: "Steiles Mittagslicht",
            widgetCompassNight: "Nachtlicht & Korn", widgetShadowRatio: "Schatten", widgetRecommended: "Empfehlung",
            widgetSafelight: "DUNKELKAMMER-ROTLICHT", widgetEmptyGallery: "Ersten Silberabzug aufnehmen",
            controlShootTitle: "Ag47 Kamera", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Ag47 Dunkelkammer", mountGalleryWhite: "Galerie Weiß", mountFullBleed: "Randlos",
            mountDarkroomBlack: "Dunkelkammer Schwarz", mountHandFiled: "Handgefeilt",
            mountPerforated135: "135 Filmrand", mountDoubleRule: "Doppellinie", mountInstantPlate: "Sofortbild"
        ).dictionary,
        "fr": Labels(
            widgetGalleryTitle: "Cadre Galerie",
            widgetGalleryDesc: "Cadre d’exposition argentique avec 7 passe-partout musée, défilement direct et horloge rouge StandBy.",
            widgetDeckTitle: "Capot Boîtier",
            widgetDeckDesc: "Accès direct aux mémoires M1–M3, SuperSnap et chambre noire.", widgetShoot: "Photo",
            widgetSupersnap: "SuperSnap", widgetDarkroom: "Chambre noire", widgetRecentNeg: "Dernier nég.",
            widgetNotesBack: "Verso", widgetNotesHeader: "NOTES DE CHAMBRE NOIRE", widgetReprint: "Retirer →",
            widgetCompassTitle: "BOUSSOLE LUMIÈRE N&B", widgetCompassHard: "Ombres longues dures",
            widgetCompassSoft: "Lumière modelée", widgetCompassNoon: "Lumière zénithale",
            widgetCompassNight: "Heure basse lumière", widgetShadowRatio: "Ombre", widgetRecommended: "Conseil",
            widgetSafelight: "LUMIÈRE INACTINIQUE", widgetEmptyGallery: "Capturez votre premier tirage",
            controlShootTitle: "Ag47 Photo", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Ag47 Labo", mountGalleryWhite: "Blanc Galerie", mountFullBleed: "Plein Cadre",
            mountDarkroomBlack: "Noir Labo", mountHandFiled: "Bord Limé", mountPerforated135: "Perforations 135",
            mountDoubleRule: "Double Filet", mountInstantPlate: "Instantané"
        ).dictionary,
        "es": Labels(
            widgetGalleryTitle: "Marco de Galería",
            widgetGalleryDesc: "Marco de gelatina de plata con 7 paspartús de museo, cambio de copia en pantalla y reloj rojo StandBy.",
            widgetDeckTitle: "Panel de Cámara",
            widgetDeckDesc: "Acceso directo a memorias M1–M3, SuperSnap y cuarto oscuro.", widgetShoot: "Disparar",
            widgetSupersnap: "SuperSnap", widgetDarkroom: "Cuarto oscuro", widgetRecentNeg: "Último neg.",
            widgetNotesBack: "Dorso", widgetNotesHeader: "NOTAS DE CUARTO OSCURO", widgetReprint: "Reimprimir →",
            widgetCompassTitle: "BRÚJULA DE LUZ B&N", widgetCompassHard: "Sombras largas duras",
            widgetCompassSoft: "Luz lateral equilibrada", widgetCompassNoon: "Luz cenital intensa",
            widgetCompassNight: "Hora nocturna de grano", widgetShadowRatio: "Sombra", widgetRecommended: "Sugerido",
            widgetSafelight: "LUZ ROJA DE LABORATORIO", widgetEmptyGallery: "Captura tu primera copia",
            controlShootTitle: "Cámara Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Cuarto oscuro Ag47", mountGalleryWhite: "Blanco Galería",
            mountFullBleed: "A Sangre", mountDarkroomBlack: "Negro Lab", mountHandFiled: "Borde Limado",
            mountPerforated135: "Perforación 135", mountDoubleRule: "Doble Línea", mountInstantPlate: "Instantáneo"
        ).dictionary,
        "it": Labels(
            widgetGalleryTitle: "Cornice Galleria",
            widgetGalleryDesc: "Cornice ai sali d’argento con 7 passepartout museali, scorrimento stampe e orologio a luce rossa StandBy.",
            widgetDeckTitle: "Plancia Fotocamera",
            widgetDeckDesc: "Avvio rapido per memorie M1–M3, SuperSnap e camera oscura.", widgetShoot: "Scatta",
            widgetSupersnap: "SuperSnap", widgetDarkroom: "Camera oscura", widgetRecentNeg: "Ultimo neg.",
            widgetNotesBack: "Retro", widgetNotesHeader: "APPUNTI DI CAMERA OSCURA", widgetReprint: "Ristampa →",
            widgetCompassTitle: "BUSSOLA LUCE B&N", widgetCompassHard: "Ombre lunghe nette",
            widgetCompassSoft: "Luce laterale bilanciata", widgetCompassNoon: "Luce zenitale",
            widgetCompassNight: "Ora notturna e grana", widgetShadowRatio: "Ombra", widgetRecommended: "Consiglio",
            widgetSafelight: "LUCE ROSSA CAMERA OSCURA", widgetEmptyGallery: "Scatta la tua prima stampa",
            controlShootTitle: "Ag47 Scatta", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Ag47 Camera Oscura", mountGalleryWhite: "Bianco Galleria",
            mountFullBleed: "Pieno Formato", mountDarkroomBlack: "Nero Lab", mountHandFiled: "Bordo Limato",
            mountPerforated135: "Fori 135", mountDoubleRule: "Doppia Linea", mountInstantPlate: "Istantanea"
        ).dictionary,
        "pt": Labels(
            widgetGalleryTitle: "Moldura Galeria",
            widgetGalleryDesc: "Moldura de gelatina de prata com 7 paspaturs de museu, troca de cópias na tela e relógio vermelho StandBy.",
            widgetDeckTitle: "Painel da Câmera",
            widgetDeckDesc: "Acesso rápido a memórias M1–M3, SuperSnap e câmara escura.", widgetShoot: "Fotografar",
            widgetSupersnap: "SuperSnap", widgetDarkroom: "Câmara escura", widgetRecentNeg: "Último neg.",
            widgetNotesBack: "Verso", widgetNotesHeader: "NOTAS DE CÂMARA ESCURA", widgetReprint: "Reimprimir →",
            widgetCompassTitle: "BÚSSOLA DE LUZ P&B", widgetCompassHard: "Sombras longas",
            widgetCompassSoft: "Luz lateral equilibrada", widgetCompassNoon: "Luz zenital",
            widgetCompassNight: "Baixa luz e grão", widgetShadowRatio: "Sombra", widgetRecommended: "Sugestão",
            widgetSafelight: "LUZ DE SEGURANÇA", widgetEmptyGallery: "Capture sua primeira cópia",
            controlShootTitle: "Câmera Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Câmara Ag47", mountGalleryWhite: "Branco Galeria", mountFullBleed: "Sangria Total",
            mountDarkroomBlack: "Preto Lab", mountHandFiled: "Borda Limada", mountPerforated135: "Perfuração 135",
            mountDoubleRule: "Linha Dupla", mountInstantPlate: "Instantânea"
        ).dictionary,
        "ru": Labels(
            widgetGalleryTitle: "Галерейная рамка",
            widgetGalleryDesc: "Серебряно-желатиновая рамка: 7 музейных паспарту, перелистывание снимков и часы с красным фонарём StandBy.",
            widgetDeckTitle: "Панель камеры",
            widgetDeckDesc: "Быстрый запуск памяти M1–M3, SuperSnap и фотолаборатории.", widgetShoot: "Снять",
            widgetSupersnap: "SuperSnap", widgetDarkroom: "Лаборатория", widgetRecentNeg: "Негатив",
            widgetNotesBack: "Оборот", widgetNotesHeader: "ЗАМЕТКИ ЛАБОРАТОРИИ", widgetReprint: "Печать →",
            widgetCompassTitle: "КОМПАС СВЕТА Ч/Б", widgetCompassHard: "Длинные тени",
            widgetCompassSoft: "Мягкий боковой свет", widgetCompassNoon: "Верхний полуденный свет",
            widgetCompassNight: "Ночной свет и зерно", widgetShadowRatio: "Тень", widgetRecommended: "Совет",
            widgetSafelight: "КРАСНЫЙ ФОНАРЬ", widgetEmptyGallery: "Сделайте первый отпечаток",
            controlShootTitle: "Камера Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Лаборатория Ag47", mountGalleryWhite: "Белое паспарту", mountFullBleed: "Без полей",
            mountDarkroomBlack: "Чёрное паспарту", mountHandFiled: "Опиленный край",
            mountPerforated135: "Перфорация 135", mountDoubleRule: "Двойная рамка", mountInstantPlate: "Моментальный"
        ).dictionary,
        "tr": Labels(
            widgetGalleryTitle: "Galeri Baskı Çerçevesi",
            widgetGalleryDesc: "7 müze paspartusu, masaüstü baskı geçişi ve StandBy karanlık oda kırmızı ışık saatiyle gümüş baskı çerçevesi.",
            widgetDeckTitle: "Kamera Paneli", widgetDeckDesc: "M1–M3 hafıza, SuperSnap ve karanlık odaya tek dokunuş.",
            widgetShoot: "Çek", widgetSupersnap: "SuperSnap", widgetDarkroom: "Karanlık Oda",
            widgetRecentNeg: "Son Neg.", widgetNotesBack: "Arka", widgetNotesHeader: "KARANLIK ODA NOTLARI",
            widgetReprint: "Yeniden →", widgetCompassTitle: "S&B IŞIK PUSULASI",
            widgetCompassHard: "Uzun Gölge Penceresi", widgetCompassSoft: "Dengeli Yanal Işık",
            widgetCompassNoon: "Dik Öğle Işığı", widgetCompassNight: "Gece Gren Saati", widgetShadowRatio: "Gölge",
            widgetRecommended: "Öneri", widgetSafelight: "KARANLIK ODA IŞIĞI",
            widgetEmptyGallery: "İlk gümüş baskını çek", controlShootTitle: "Ag47 Kamera",
            controlSupersnapTitle: "Ag47 SuperSnap", controlDarkroomTitle: "Ag47 Karanlık Oda",
            mountGalleryWhite: "Galeri Beyaz", mountFullBleed: "Tam Kare", mountDarkroomBlack: "Karanlık Siyah",
            mountHandFiled: "El Eğesi", mountPerforated135: "135 Şerit", mountDoubleRule: "Çift Çizgi",
            mountInstantPlate: "Anlık Çerçeve"
        ).dictionary,
        "th": Labels(
            widgetGalleryTitle: "กรอบภาพแกลเลอรี",
            widgetGalleryDesc: "กรอบภาพซิลเวอร์เจลาติน พร้อมแมตต์พิพิธภัณฑ์ 7 แบบ สลับภาพบนหน้าจอ และนาฬิกาไฟแดงห้องมืด StandBy",
            widgetDeckTitle: "แผงกล้อง", widgetDeckDesc: "เข้าสู่ M1–M3, SuperSnap และห้องมืดทันที",
            widgetShoot: "ถ่ายภาพ", widgetSupersnap: "SuperSnap", widgetDarkroom: "ห้องมืด",
            widgetRecentNeg: "ฟิล์มล่าสุด", widgetNotesBack: "ด้านหลัง", widgetNotesHeader: "บันทึกห้องมืด",
            widgetReprint: "อัดใหม่ →", widgetCompassTitle: "เข็มทิศแสงขาวดำ", widgetCompassHard: "ช่วงเงายาวแสงคม",
            widgetCompassSoft: "แสงเฉียงนุ่มนวล", widgetCompassNoon: "แสงเที่ยงด้านบน",
            widgetCompassNight: "แสงน้อยเกรนจัด", widgetShadowRatio: "เงา", widgetRecommended: "แนะนำ",
            widgetSafelight: "ไฟแดงห้องมืด", widgetEmptyGallery: "ถ่ายภาพซิลเวอร์ใบแรกของคุณ",
            controlShootTitle: "กล้อง Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "ห้องมืด Ag47", mountGalleryWhite: "ขาวแกลเลอรี", mountFullBleed: "เต็มขอบ",
            mountDarkroomBlack: "ดำห้องมืด", mountHandFiled: "ขอบตะไบ", mountPerforated135: "หนามเตย 135",
            mountDoubleRule: "เส้นคู่", mountInstantPlate: "กรอบอินสแตนท์"
        ).dictionary,
        "id": Labels(
            widgetGalleryTitle: "Bingkai Galeri",
            widgetGalleryDesc: "Bingkai perak-gelatin dengan 7 mat museum, navigasi cetak di layar, dan jam lampu merah StandBy.",
            widgetDeckTitle: "Dek Kamera", widgetDeckDesc: "Pintasan instan ke M1–M3, SuperSnap, dan kamar gelap.",
            widgetShoot: "Potret", widgetSupersnap: "SuperSnap", widgetDarkroom: "Kamar Gelap",
            widgetRecentNeg: "Negatif", widgetNotesBack: "Balik", widgetNotesHeader: "CATATAN KAMAR GELAP",
            widgetReprint: "Cetak →", widgetCompassTitle: "KOMPAS CAHAYA B&W", widgetCompassHard: "Bayangan Panjang",
            widgetCompassSoft: "Cahaya Samping Seimbang", widgetCompassNoon: "Cahaya Atas Siang",
            widgetCompassNight: "Malam & Grain", widgetShadowRatio: "Bayangan", widgetRecommended: "Saran",
            widgetSafelight: "LAMPU AMAN KAMAR GELAP", widgetEmptyGallery: "Ambil cetak perak pertamamu",
            controlShootTitle: "Kamera Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Kamar Gelap Ag47", mountGalleryWhite: "Putih Galeri", mountFullBleed: "Penuh",
            mountDarkroomBlack: "Hitam Lab", mountHandFiled: "Tepi Kikir", mountPerforated135: "Lubang 135",
            mountDoubleRule: "Garis Ganda", mountInstantPlate: "Bingkai Instan"
        ).dictionary,
        "vi": Labels(
            widgetGalleryTitle: "Khung Ảnh Triển Lãm",
            widgetGalleryDesc: "Khung ảnh bạc-gelatin với 7 kiểu bo bảo tàng, chuyển ảnh trực tiếp và đồng hồ đèn đỏ phòng tối StandBy.",
            widgetDeckTitle: "Bàn Phím Máy Ảnh", widgetDeckDesc: "Mở nhanh M1–M3, SuperSnap và Phòng Tối.",
            widgetShoot: "Chụp", widgetSupersnap: "SuperSnap", widgetDarkroom: "Phòng Tối",
            widgetRecentNeg: "Âm bản mới", widgetNotesBack: "Mặt sau", widgetNotesHeader: "GHI CHÚ PHÒNG TỐI",
            widgetReprint: "In lại →", widgetCompassTitle: "LA BÀN ÁNH SÁNG B&W", widgetCompassHard: "Khung Bóng Dài",
            widgetCompassSoft: "Ánh Sáng Cân Bằng", widgetCompassNoon: "Ánh Sáng Đỉnh Trưa",
            widgetCompassNight: "Giờ Hạt Đêm", widgetShadowRatio: "Bóng", widgetRecommended: "Gợi ý",
            widgetSafelight: "ĐÈN ĐỎ PHÒNG TỐI", widgetEmptyGallery: "Chụp bức ảnh bạc đầu tiên",
            controlShootTitle: "Máy Ảnh Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Phòng Tối Ag47", mountGalleryWhite: "Trắng Triển Lãm", mountFullBleed: "Tràn Viền",
            mountDarkroomBlack: "Đen Phòng Tối", mountHandFiled: "Viền Giũa Tay", mountPerforated135: "Lỗ Phim 135",
            mountDoubleRule: "Viền Đôi", mountInstantPlate: "Khung Tức Thì"
        ).dictionary,
        "nl": Labels(
            widgetGalleryTitle: "Galerijlijst",
            widgetGalleryDesc: "Zilvergelatine-lijst met 7 museale passe-partouts, direct bladeren en StandBy-doka-roodlichtklok.",
            widgetDeckTitle: "Cameradek", widgetDeckDesc: "Direct naar M1–M3 geheugen, SuperSnap en Doka.",
            widgetShoot: "Opname", widgetSupersnap: "SuperSnap", widgetDarkroom: "Doka",
            widgetRecentNeg: "Laatste neg.", widgetNotesBack: "Notitie", widgetNotesHeader: "DOKA-POTLOODNOTITIES",
            widgetReprint: "Herdruk →", widgetCompassTitle: "Z/W-LICHTKOMPAS", widgetCompassHard: "Lange Schaduwen",
            widgetCompassSoft: "Gebalanceerd Zijlicht", widgetCompassNoon: "Hoog Middaglicht",
            widgetCompassNight: "Avondlicht & Korrel", widgetShadowRatio: "Schaduw", widgetRecommended: "Advies",
            widgetSafelight: "DOKA-ROODLICHT", widgetEmptyGallery: "Maak je eerste zilverafdruk",
            controlShootTitle: "Ag47 Camera", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Ag47 Doka", mountGalleryWhite: "Galerij Wit", mountFullBleed: "Randloos",
            mountDarkroomBlack: "Doka Zwart", mountHandFiled: "Handgevijld", mountPerforated135: "135 Perforatie",
            mountDoubleRule: "Dubbele Lijn", mountInstantPlate: "Directkader"
        ).dictionary,
        "pl": Labels(
            widgetGalleryTitle: "Ramka Galeryjna",
            widgetGalleryDesc: "Srebrowa ramka wystawowa: 7 muzealnych passe-partout, przełączanie odbitek i czerwony zegar ciemni StandBy.",
            widgetDeckTitle: "Panel Aparatu", widgetDeckDesc: "Szybki dostęp do M1–M3, SuperSnap i Ciemni.",
            widgetShoot: "Zdjęcie", widgetSupersnap: "SuperSnap", widgetDarkroom: "Ciemnia",
            widgetRecentNeg: "Ostatni neg.", widgetNotesBack: "Odwrot", widgetNotesHeader: "NOTATKI Z CIEMNI",
            widgetReprint: "Odbitka →", widgetCompassTitle: "KOMPAS ŚWIATŁA B&W", widgetCompassHard: "Długie Cienie",
            widgetCompassSoft: "Wyważone Światło", widgetCompassNoon: "Ostre Południe",
            widgetCompassNight: "Nocne Ziarno", widgetShadowRatio: "Cień", widgetRecommended: "Polecane",
            widgetSafelight: "ŚWIATŁO OCHRONNE", widgetEmptyGallery: "Zrób pierwszą odbitkę",
            controlShootTitle: "Aparat Ag47", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Ciemnia Ag47", mountGalleryWhite: "Białe Passe-Partout",
            mountFullBleed: "Bez Ramki", mountDarkroomBlack: "Czarna Ciemnia", mountHandFiled: "Piłowana Ramka",
            mountPerforated135: "Perforacja 135", mountDoubleRule: "Podwójna Linia",
            mountInstantPlate: "Karta Natychmiastowa"
        ).dictionary,
        "sv": Labels(
            widgetGalleryTitle: "Galleriram",
            widgetGalleryDesc: "Silvergelatinram med 7 museipassepartouter, direktbläddring och StandBy-klocka i mörkrumsrött.",
            widgetDeckTitle: "Kameradäck", widgetDeckDesc: "Snabbstart till M1–M3, SuperSnap och Mörkrum.",
            widgetShoot: "Fota", widgetSupersnap: "SuperSnap", widgetDarkroom: "Mörkrum",
            widgetRecentNeg: "Senaste neg.", widgetNotesBack: "Baksida", widgetNotesHeader: "MÖRKRUMSNOTERINGAR",
            widgetReprint: "Kopiera →", widgetCompassTitle: "S/V-LJUSKOMPASS", widgetCompassHard: "Långa Skuggor",
            widgetCompassSoft: "Balanserat Sidoljus", widgetCompassNoon: "Högt Mittljus",
            widgetCompassNight: "Nattljus & Korn", widgetShadowRatio: "Skugga", widgetRecommended: "Förslag",
            widgetSafelight: "MÖRKRUMSLJUS", widgetEmptyGallery: "Ta din första silverkopia",
            controlShootTitle: "Ag47 Kamera", controlSupersnapTitle: "Ag47 SuperSnap",
            controlDarkroomTitle: "Ag47 Mörkrum", mountGalleryWhite: "Galleri Vit", mountFullBleed: "Utfallande",
            mountDarkroomBlack: "Mörkrum Svart", mountHandFiled: "Handfilad", mountPerforated135: "135 Perforering",
            mountDoubleRule: "Dubbel Linje", mountInstantPlate: "Direktbild"
        ).dictionary,
        "ar": Labels(
            widgetGalleryTitle: "إطار المعرض الفضي",
            widgetGalleryDesc: "إطار طباعة فضية مع 7 حوامل متحفية وتبديل الصور وساعة ضوء الأمان الأحمر في وضع الاستعداد.",
            widgetDeckTitle: "لوحة الكاميرا", widgetDeckDesc: "وصول فوري إلى M1–M3 وSuperSnap والغرفة المظلمة.",
            widgetShoot: "تصوير", widgetSupersnap: "SuperSnap", widgetDarkroom: "الغرفة المظلمة",
            widgetRecentNeg: "آخر سلبية", widgetNotesBack: "ملاحظات", widgetNotesHeader: "ملاحظات الغرفة المظلمة",
            widgetReprint: "إعادة طبع ←", widgetCompassTitle: "بوصلة الضوء الأحادي",
            widgetCompassHard: "نافذة الظلال الطويلة", widgetCompassSoft: "إضاءة جانبية متوازنة",
            widgetCompassNoon: "إضاءة ظهيرة عمودية", widgetCompassNight: "ساعة التحبب الليلي",
            widgetShadowRatio: "الظل", widgetRecommended: "المقترح", widgetSafelight: "ضوء الأمان الأحمر",
            widgetEmptyGallery: "التقط أول طباعة فضية", controlShootTitle: "كاميرا Ag47",
            controlSupersnapTitle: "Ag47 SuperSnap", controlDarkroomTitle: "غرفة Ag47 المظلمة",
            mountGalleryWhite: "أبيض المعرض", mountFullBleed: "ملء الإطار", mountDarkroomBlack: "أسود الغرفة",
            mountHandFiled: "حافة مبردة", mountPerforated135: "ثقوب 135", mountDoubleRule: "خط مزدوج",
            mountInstantPlate: "إطار فوري"
        ).dictionary,
    ]
}
