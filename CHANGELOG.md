# Ag47 更新日志

> 记录 Ag47（iOS / Android / 官网）已合入主干（`main`）及正式发版的核心功能与稳定性修复。

## [iOS 1.0.5 (Build 79) · Android v2.9.59 (Build 102) 全四渠道发版] - 2026-12-31（`f2b7d89`、`22374c1` · Tag `android-v2.9.59-b102` · 官方单轨 OTA + 官网 + Google Play `alpha` + App Store `MANUAL` 合并提审）

### 按 `@foxlaoy msg 1995 / 1999 / 2003 / 2009`：程序全四渠道发布（营销图文/关键词/CPP 留由营销线程接管；iOS 设 `MANUAL` 与 App Event `6854592310` 合并提审）

- **P0 修复**：`AppReviewPrompter` 将 `isBusyProvider()` 实时校验后移至 700ms settle delay 之后，并在 `RecipeShareAndImportSheets.swift` 改为先 `dismiss()` 再回调 `onRecipeSaved`，根治 `.customRecipeSaved` 死代码。
- **P1 漏斗补齐**：双端接入标准相机/QuickSnap 静默计数（绝不打断取景与连拍）及进入暗房空闲评估、暗房分享完成（`UIActivityViewController` 回调 / Android 回前台）与 1680px 印相表导出里程碑；`StoreReviewHistory` 兼容旧版 JSON 缺省解码。
- **P2 体验与渠道隔离**：双端设置页新增等权重中立「问题反馈 / 技术支持」（`https://ag47.foxlaoy.com/support`）；Android 仅 `play` 风味接入 `com.google.android.play:review-ktx:2.0.2` 与 Google Play 评分直链（`direct`/`directFree` 零依赖隔离）；补齐 19 语种词条（iOS `1028` / Android `1031`）。
- **验证门禁与四渠道回执**：
  - 测试：iOS `PLATATests` exit `0`（`120.21s`，`StoreReviewPolicyTests` `11` 条）；Android 三风味 **`549/549 PASS`**（`183/183/183`，`StoreReviewPolicyTest` `8/8` × 3）；`scripts/test_delivery.py` **`7/7 PASS`**。
  - **Android 官方单轨 `pro` OTA `v2.9.59 (Build 102)`**（未发 `--track free`）：`Ag47-Android-v2.9.59-Build102.apk`（`16,604,313 B`，SHA-256 `dc8c3d1504a63f905076ac6393972b2cd4bf44d77e1773aeee63fcf3ba5c9b72`，已归档主库）；Manifest `3334027265dec43fd0531f13fe3da8e89885afe5b138386aa911be8e78bb7c83` / Sig `88a57425c80efca5ef4b81d265a746e971f4e6e30548c857b77ce6f3af52eab1` 三源（TOS/CF/GH）逐字节一致，ECDSA P-256 **`Verified OK`**，**`10/10` `.agdelta`（`b92–b101 → b102`，`4.73–5.19 MB`，北京 TOS 全部 `200/206`）**，19 语种 `notesI18n` 与真实中文 `notes`。
  - **官网 `https://ag47.foxlaoy.com/`**：Cloudflare Worker `fa17b202-61f7-4701-b54c-8f85e031fca0`，实测返回 `2.9.59 / Build 102 / android-v2.9.59-b102`。
  - **Google Play `alpha`**：`Ag47-v2.9.59-b102-play-release.aab`（`16,438,215 B`，SHA-256 `38649b83e5d796ff49e81b33cb3d4dcff860cc8b5e98af05bd91f4afd965cfd9`，`jarsigner` 验证通过，`ELF_16KB_CHECK: checked=4 bad=[]`，Edit `17136032568711853493`，API 回读 `('2.9.59 (102)', ['102'], 'completed')`），一次性合批带齐 `b97–b102` 全部更新与 Play 原生 In-App Review。
  - **iOS App Store `1.0.5 (Build 79)`**（`MANUAL` 过审后手动发布，带齐灵动岛/顶部光缝灯、真居中、`4K 原图`、横幅自动匹配及评分修复）：`Ag47.ipa`（`10,299,268 B`，SHA-256 `a1a36fbbf98186540cd9748658e7c9f1f715986f2e385b852b8aa70cf317d52f`），Build `905aa4dc-1892-4eeb-beea-ffb360c1f370`（`VALID`），Version `54ca3bbb-3e4b-4121-8298-d757f187af05`，已按 `msg 2009` 撤回原 `10106c9d` 并将 **App Event `6854592310`**（`Ag47_202701_Winter720nmIR_SpecialEvent`）与 `1.0.5` 合并提交 **`18f9d602-5ebc-4a8d-8379-406b5fb43a65`**（`WAITING_FOR_REVIEW`，19/19 `What's New`）；`14dfe72b`（3 个 CPP）未触碰保持 `WAITING_FOR_REVIEW`。
- **客观备注与交接**：本机无 `download.hisscraft.com` 阿里云 OSS 凭证（`403`），本次 `hisscraftHk=false` 走 `TOS → CF → GH` 标准三源；`Ag47_Screenshots_V2_Canonical_20261231`（`38/38 PASS`，`228` 张双端新图）与 19 语新版宣传文本留由营销线程接管。

## [Android v2.9.58 (Build 101) 官方单轨 `pro` OTA + 官网热更新（回滚 `b100` 改版，仅保留灵动岛/顶部光缝灯）] - 2026-12-30（`45f5527` · Tag `android-v2.9.58-b101`）

### 按 `@foxlaoy msg 1950 / 1980 / 1987` 决策：先紧急回滚 `v2.9.57 (b100)` 至 `v2.9.56 (b99)`，再发布仅替换顶部灯光并保留全部原版控件的新版；App Store（在审 `1.0.4 b78`）与 Google Play `alpha`（`b96`）保持暂缓

- **恢复原版 UI + 仅改灵动岛 / 顶部光学灯**
  - 暗房与装裱室全部布局、材质与控件完整恢复为 `v2.9.56 (Build 99)`（`053634d`）原貌。
  - 仅移除竖屏挂式放大头与轨道射灯，替换为 `DynamicIslandLampOverlay`（iOS）与 `AndroidStudioTopLightOverlay`（Android），**光线严格垫在钢尺画架与白卡画作后方**，零压画面、零发灰。
- **细节与文案修正**
  - 装裱室竖屏顶部「`• Ag47 · 装裱室`」改用 `ZStack` / `Box` 真水平居中。
  - 导出规格「归档」更名为语义清晰的 **`4K 原图`**（保留 `archiveFull` / `ARCHIVE_FULL` 存储键兼容），并补齐双端 19 语种词条（`4K 原图`、`精调`）。
  - 保留横幅底片打开自动匹配（`orientedForDimensions`）。
- **验证门禁与线上产物**
  - 预发测试：iOS `PLATATests` **`124/124 PASS`**（`0` 失败，`106.33s`）；Android 三变体单测 **`525/525 PASS`**（`175/175/175`，`0` 失败）；`scripts/test_delivery.py` **`7/7 PASS`**；4 张真实 iOS 模拟器截图（`iPhone 16 Pro` + `iPhone 17e`）已获 `@foxlaoy` 确认（`msg 1987`）。
  - **Android 官方单轨 `pro` OTA `v2.9.58 (Build 101)`**（Tag `android-v2.9.58-b101`，GitHub `Latest`，未发 `--track free`）：`Ag47-Android-v2.9.58-Build101.apk`（`16,570,985 B`，SHA-256 `5997a9e8bda0fbf60f220c4da08067eca8b68e609f98cbe5bebe78425390e744`）；Manifest `f5b617fa87b2711db919ba3aa438e5f6b7c25e0959b84c4a9150900dd7eaea46` / Sig `fde05ae41abe614e554e4ecec23aca2f267f8be791003fc0a94c0877b4d48d47` 三源（TOS / CF / GH）逐字节一致，ECDSA P-256 **`Verified OK`**，**`10/10` `.agdelta` 增量包（`b91–b100 → b101`）**，19 语种 `notesI18n` 与真实中文 `notes`。
  - **官网 `https://ag47.foxlaoy.com/`**：Cloudflare Worker `054acb0b-ec91-443c-82e9-7e213f55b46e`，返回 `2.9.58 / Build 101 / android-v2.9.58-b101`。
  - **APK 归档**：已回存主库 `/Users/tusun/Downloads/plata/android/Ag47-Android-v2.9.58-Build101.apk`（SHA-256 校验一致）。
- **客观备注**：本机无 `download.hisscraft.com` 阿里云 OSS 凭证（返回 `403`），本次 `hisscraftHk=false` 走 `TOS → CF → GH` 标准三源；`v2.9.57 (b100)` 已保持 `Pre-release`（含 `b100 → b101` 增量包便于少量已装机用户 5 MB 回切）。
- **Drive 日报归档**：`2026-12-30 Ag47每日更新报告.md`（ID `1TX-f9vPJq-_UUAPQnUvg7wQWVjj4RL3N`，`dups=0`）；iOS `1.0.4 (b78)` 已于 2026-12-31 核验 `READY_FOR_SALE`。

## [Android v2.9.57 (Build 100) 官方单轨 `pro` OTA + 官网热更新] - 2026-12-30（`96ce046`、`053634d`、`8599dcf` · Tag `android-v2.9.57-b100`）

### 按 `@foxlaoy msg 1937` 策略仅推送 Android 官方单轨 `pro` OTA 与官网更新；App Store（在审 `1.0.4 b78`）与 Google Play `alpha`（`b96`）均保持暂缓，待下个 3 天合批窗口推进

- **暗房 C + 装帧室 B 简洁化改版（`96ce046`，双端源码同步合入 `main`）**
  - **暗房 C**：用 `AndroidStudioTopLightOverlay`（iOS 为 `DynamicIslandLampOverlay`，`safeAreaInsets.top >= 58` 适配灵动岛、零 Private API / 零 Live Activity）替换挂式放大机头；上线 **8 卷胶片实时缩略图一指直切带**（`DarkroomLiveFilmStrip` / `DarkroomLiveFilmStripView`），整合画幅菜单与滤镜微键；去掉粗螺钉边框、参数上方重复小字、`纯银` 重复标题与 `PRINT` 重复副标；iOS `qrcode` 图标换为 `barcode` / `barcode.viewfinder`。
  - **装帧室 B**：顶部暖钨丝光池照亮作品，全屏收走多余小红点、纯白胶囊与大红底；右上角暖纸色「保存」为唯一主按钮；装帧条改用极细锁标 + 暖白底线 + 右渐隐（去黑底 `Ag+` 角标）；底部为无框 5 图标工具栏（`暗房 / 裁切 / 展签 / 规格 / 分享`）。
  - **横幅自动匹配修复 & 19 语种**：iOS 补齐 `DarkroomScreenView.swift:514` 与 `CameraScreenView.swift:2222` 两处 `orientedForDimensions` 漏口并新增 `testLandscapeImportAndOpenFormatAlignment`；双端补齐 7 条 19 语种短键（iOS `1024` / Android `1027`）。
- **合入并发 `android-v2.9.56-b99` 香港线路代码（`053634d`）**：保留 `HkRoute.kt` 及 `scripts/publish_android_ota.sh` 镜像一致性校验；因本机无 `download.hisscraft.com` OSS 凭证，本次 `b100` 以默认 `hisscraftHk=false` 发布（走 `TOS → CF → GH` 三源标准路径）。
- **验证门禁与线上产物**
  - 预发测试：Android 三风味单测 **`525/525 PASS`**（`175/175/175`，`0` 失败）；iOS `PLATATests` **`124/124 PASS`**（`0` 失败，分支 `96ce046` 已过）；`scripts/test_delivery.py` **`7/7 PASS`**。
  - **Android 官方单轨 `pro` OTA `v2.9.57 (Build 100)`**（Tag `android-v2.9.57-b100`，GitHub `Latest`，未发 `--track free`）：`Ag47-Android-v2.9.57-Build100.apk`（`16,587,101 B`，SHA-256 `c30b1573116e3484d2af698c4089733a2faa5ae6008c065503d0a887cf000a64`，GH `HTTP/2 200`）；Manifest `daf1d40d5a7ff84359a58c414901c313dbe391c4cdffd40287d61e4f1696e20e` / Sig `b271550244e300f5654194a3fdce5041be07ab1bc6ccabb0fdd8afe2f43133bb` 三源（TOS / CF / GH）逐字节一致，ECDSA P-256 **`Verified OK`**，19 语种 `notesI18n`，Fail-Closed TOS/CF 均 `404`。
  - **官网 `https://ag47.foxlaoy.com/`**：Cloudflare Worker `22a2144f-2b34-49f6-a16b-4e2bd130145b`，返回 `2.9.57 / Build 100 / android-v2.9.57-b100`。
- **客观备注**：干净隔离 worktree 无历史旧 APK，`deltas: 0`（客户端自动平滑走全量签名 APK `16,587,101 B`）；`notes` 回退字段为常规文案，`notesI18n` 含完整 19 语种说明；Android 端尚待真机/模拟器出图视觉核验，iOS 灵动岛真机对齐待真机复核；主目录 `/Users/tusun/Downloads/plata` 中另有未触碰的无关修改（`website/*` 国区文案与 `HkRoute.kt` 副本）保持原样未纳入本次提交。

## [iOS 1.0.4 (Build 78) · Android v2.9.55 (Build 98) 独立审计 17/17 全清发版] - 2026-12-29（`3ac4fce`、`dca728a`、`1b45fc4` · Tag `android-v2.9.55-b98` · 官方单轨 OTA + 官网 + App Store 先传后撤重提）

### 全量收口独立代码评估（基准 `7108ba3`）全部 4 项 P1、11 项 P2 与 2 项 P3 问题，重点加固底片资产保护、大图解码内存与宽限期续租

- **4 项 P1 严重问题（`3ac4fce`）**
  - `AG47-01`（双端满库全星标保护）：[NegativeVault.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/NegativeVault.swift) 不再兜底淘汰最旧星标底片，且 [CameraScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/CameraScreenView.swift) 仍将新拍成片（及可选原片/DNG）保存至系统相册并明示状态；[NegativeStorage.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/NegativeStorage.kt) 排除星标项与刚提交的新片（`protectedFileName`），两端旧星标与新拍结果均有明确安全路径。
  - `AG47-02`（iOS 配方卡识别防 OOM/卡顿）：[RecipeShareAndImportSheets.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/RecipeShareAndImportSheets.swift) 将读图、50 MB 上限、2048px `ImageIO` 下采样及解码全部移至后台 `Task.detached` 并支持取消。
  - `AG47-03`（Android 星标持久化与串行安全）：[NegativeStorage.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/NegativeStorage.kt) 新增 `setStarredCheckedInDir` 并通过 `coordinator.runSerialized` 串行化星标/删除/淘汰；[MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 写入失败时不再假报成功。
  - `AG47-04`（Android 直装版 `GRACE_EXPIRED` 续租）：[MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) `ON_RESUME` 允许宽限期过期且持有合法历史授权的用户回到前台自动静默续租。
  - 回归单测：[NegativeStorageDeleteTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/data/NegativeStorageDeleteTest.kt) 新增满库全星标保护与星标写盘失败 2 条单测。
- **11 项 P2 + 2 项 P3 问题（`dca728a`）**
  - `AG47-05..10`：Android 删片 `isDeletingNegative` 门禁与目录强制刷新；iOS `CIRAWFilter` 失败回退标签降级为 `OPTICAL-FALLBACK` 及 `website/support.html` `sRGB 8-bit` 口径修正；Android `RecipeShareSheet` 显影失败改用深色 `CONTACT PRINT` 占位（禁回退彩色原图）；iOS 导出试印按开始快照结算；双端手动诊断报告默认脱敏且移除用户配方名；`AndroidManifest.xml` 补齐 `ag47://recipe` 深链。
  - `AG47-11..12`：双端 `plata_l10n_9lang.json` 补齐 18 条 19 语种译文（iOS `1017` / Android `1020` 键，`ja` 零泄漏），[PlataOtaDownloadService.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/updater/PlataOtaDownloadService.kt) 全部状态与通知实现 19 语种本地化。
  - `AG47-13..15`：[publish_android_ota.sh](file:///Users/tusun/Downloads/plata/scripts/publish_android_ota.sh) 恢复草稿亦强制跑 `notesI18n verify` 并拒绝生产 `--track free`；[sync_profiles_and_upload.py](file:///Users/tusun/Downloads/plata/scripts/sync_profiles_and_upload.py) 删旧 profile 前先校验 Bundle ID `APP_GROUPS` 能力并断言 2 处替换锚点。
  - `AG47-16..17`：[README.md](file:///Users/tusun/Downloads/plata/README.md) 更新为现行 8 卷 / 7 档滤镜 / 5 次试印 / `Ag47+`；[PlataEngineTests.swift](file:///Users/tusun/Downloads/plata/PLATATests/PlataEngineTests.swift) 改为遍历实际 `FilmStock.builtInStocks`（覆盖 `instant_600` / `frost_100`）。
- **验证门禁与线上产物**
  - 预发测试：iOS `PLATATests` **`123/123 PASS`**（`0` 失败）、Android 三风味单测 **`525/525 PASS`**（`175/175/175`，`0` 失败）、`scripts/test_delivery.py` **`7/7 PASS`**、双端词典校验通过。
  - **Android 官方单轨 `pro` OTA `v2.9.55 (Build 98)`**（Tag `android-v2.9.55-b98`，GitHub `Latest`，耗时 `9m23s`）：`Ag47-Android-v2.9.55-Build98.apk`（`16,569,801 B`，SHA-256 `13f4fa2750fb3c19aa27bc02950cd0402f1e7a300cc0094763f278e23fd752b8`，Manifest `a1515c700ac79c178401d028faee2a33ad5c004c54d497fae77ef891f37e8c5d` / Sig `be9743c23b5b970463555bf274d3ef0cc817af708723c9e9aae9c7ded67acec2` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b97→b98` = `5,156,889 B`，TOS `HEAD 200` / `Range 206`；Fail-Closed TOS/CF 均 `HTTP 404`）。
  - **官网 `https://ag47.foxlaoy.com/`**：Worker `fc700b77-2f8f-4934-ae19-3e46d623c999`，返回 `2.9.55 / Build 98 / android-v2.9.55-b98`，`/support` 实测含中英 `sRGB 8-bit` 口径说明。
  - **iOS App Store `1.0.4 (Build 78)`**（严格先上传 `b78` 并确认 `VALID` 后，再撤回 `b77` 提审单 `9534a69c-bd00-40dd-86e0-d0f1462433b9` 重提）：`Ag47.ipa`（`10,296,533 B`，SHA-256 `e98cd689702d32491ff1ddf252afd3674270e7a79f7208e4aca916ef34204d74`），Build ID `f844dfb3-751a-4868-9126-db8ab079b300`（`VALID`），Version ID `4a037699-6043-4b42-a119-c2e295a903ef`，新提审单 `190a13c0-db85-46c5-b430-3c7ab2db3704`（`WAITING_FOR_REVIEW`，`19/19` 校验 `missing_R2=[] empty_wn=[] trademark=[] ja_leaks=[]`）。
  - **未变更 / 保留项与客观备注**：Google Play `alpha` 保持 `v2.9.53 (b96)`（按 3 天合批节奏推进）；`iOS` 满库全星标保护本轮为源码核验 + 既有 `123/123` 通过（尚未补专门的 60 张满库单测）；真机拍摄/低内存曲线与实际 StoreKit / 授权续租仍待真机端到端观察。
  - **归档与守护状态补记（`14:36–15:09 CST`）**：
    - 官网快照与更新日志同步提交 `c20d93b`（`main` 与 `weekly/android-2026-W52` 已快进对齐）；`git rev-list --count android-v2.9.55-b98..HEAD -- android/` = `0`（今晚 `00:00 CST` Cron 将自动跳过）。
    - Google Drive 日报：`2026-12-29 Ag47每日更新报告.md`（ID `19htzoQDkq0bTxLyP7XiDTkbT8q_6ZZW7`，`dups=0`）。
    - 后台守护复核：检查发现原每日 `00:00 CST` 自动 OTA Cron（`task-23715`）已为 `CLEARED` 状态，已按 `@foxlaoy msg 1530` 原授权重挂 **`task-25252`**（`0 0 * * *`，单轨 `pro`）；0-Token Telegram 桥保持唯一在线（`task-25262`）。
    - `GLOBAL_MEMORY.md` 已更新时间戳与 `Ag47` 状态行（未改其他项目条目，总大小 `12,729 B`）。

## [iOS 1.0.4 (Build 77) · Android v2.9.54 (Build 97) 文案与口径 P0 修正重提] - 2026-12-28（`927c04b` · Tag `android-v2.9.54-b97` · 官方单轨 OTA + 官网 + App Store 重提）

### 统一全端 `Ag47-R2` 无二维码光学条配方卡文案、清除日语文案中文汉字泄漏，并精准化双端 RAW / 8-bit JPEG / 离线与价格边界

- **应用内 UI 与 19 语种同步（`927c04b`）**
  - [DarkroomPaywallSheet.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/DarkroomPaywallSheet.swift) / [RecipeShareAndImportSheets.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/RecipeShareAndImportSheets.swift) / [Ag47PaywallSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/Ag47PaywallSheet.kt) / [RecipeShareAndImportSheets.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/catalog/RecipeShareAndImportSheets.kt) / [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt)：将付费墙、导出双图说明与相册导入提示中过时的“二维码 / QR / 可扫码”统一改为 `Ag47-R2` 无二维码光学条配方卡（兼容旧版 QR 导入），并将 iOS 图标 `qrcode` 换为 `barcode`、Android 徽章 `QR` 换为 `R2`；双端 `plata_l10n_9lang.json` 同步写入 8 条原生 19 语种词条（iOS `1000` / Android `1004` 键）。
- **官网 19 语种与暗房笔记口径修正（`927c04b`，Worker `038f9106-d37f-4769-909e-889bc7bd897f`）**
  - 修复 `website/locales/ja.json` 中 `4濾鏡` / `7濾鏡` / `試印` 中文泄漏（全站 19 语种零泄漏自动断言通过）。
  - 官网与支持页明确区分：**App Store 标准买断 `$14.99 / ¥2,200 / ¥68`** vs **Android 直装早鸟 `$9.99`**（不改价）；明确 **iOS `CIRAWFilter` 线性 RAW** vs **Android JPEG 工作图（旗舰 `FORCE_RAW` 另存 DNG）** 及 **8-bit JPEG 成片导出**（无 16-bit TIFF / HEIC）；将“100% 离线”收敛为“成像、暗房与导出 100% 离线，照片永不上传”。
- **验证门禁与线上产物（Google Play `alpha` 保持今日 `v2.9.53 b96`，待下个 3 天合批窗口合入 `b97`）**
  - 预发测试：iOS `PLATATests` **`123/123 PASS`**（`0` 失败）、Android 三风味 **`519/519 PASS`**（`173/173/173`）、`scripts/test_delivery.py` **`7/7 PASS`**、`build_l10n_bundle` 双端校验通过。
  - **Android 官方单轨 `pro` OTA `v2.9.54 (Build 97)`**（Tag `android-v2.9.54-b97`，GitHub `Latest`，耗时 `10m17s`）：`Ag47-Android-v2.9.54-Build97.apk`（`16,561,937 B`，SHA-256 `056cc86e8f1eac5d9ce6ad077adb93d6ed6a6dd7720c31e67400c9c4d92ba2ca`，Manifest `83cb0ddd9e9b6aceecd52128dd809401f506e6f4880a027e2dd7c128d548f62b` / Sig `be4245a3201fafb35d307028c7cd2e1bbb6f1d0c239b2e88445c3fb9b1cddee0` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b96→b97` = `5,149,218 B`，TOS `HEAD 200` / `Range 206`；Fail-Closed TOS/CF 均 `HTTP 404`）。
  - **iOS App Store `1.0.4 (Build 77)`**（已撤回旧 `Build 76` 提审单 `6e223123...` 后重提）：`Ag47.ipa`（`10,286,793 B`，SHA-256 `418837f3e543792404cbcd42844cf9e71addd464a080584bfa82c15314df1cf2`），Build ID `f52dfac1-a9cf-4e9e-886d-2f8f12bc9229`（`VALID`），Version ID `4a037699-6043-4b42-a119-c2e295a903ef`，新提审单 `9534a69c-bd00-40dd-86e0-d0f1462433b9`（`WAITING_FOR_REVIEW`，`19/19` 语种描述均含 `Ag47-R2` 与准确边界说明，`missing_R2=[]`）。

## [iOS 1.0.4 (Build 76) · Android v2.9.53 (Build 96) 双端全量发版] - 2026-12-28（`90e6e7b` · Tag `android-v2.9.53-b96` · 官方单轨 OTA + 官网 + Google Play `alpha` + App Store 审核）

### 新增横屏三档模式与重力旋转正向出片、印相室自动画幅匹配与独立创作者签名开关，并完成 26 项双端交叉审计及 Codex 盲审稳定性加固

- **横屏三档模式（`b7f9f7e`，双端 1:1）**
  - 新增 `横屏：不变 / 标准 / 进阶` 三档切换，结合重力感应旋转实现正向 JPEG / DNG 落盘保存。
- **印相室画幅自动匹配与独立创作者签名开关（`422f542`、`7fa14ec`）**
  - 印相室导入照片自动匹配画幅比例，并新增可持久化的独立创作者签名开关；同步完成 5 High + 8 Medium/Low 印相室深度修复。
- **26 项双端交叉审计 + 3 轮 Codex（`gpt-5.6-sol`）独立盲审收口（`cd084c9`、`76719c3`、`6043c06`、`086bc7c`、`cc7f2b2`、`c086996`、`b04efd3`）**
  - **高危 P0（5 项全清）**：解图失败示例图回退清零真实底片身份；删除确认绑定捕获底片 ID 与星标快照防误删；Android 调色卡导入/应用同步 `selectedRecipe` 与 `effectivePhysicalRecipe()`；相机直出暗房剥离付费装裱与覆盖层；Android `ON_RESUME` 与操作前实时 `evaluateOffline()` 复核。
  - **中/低危 P1–P2（17 项全清）**：独立配方卡分享前权限复核、iOS 相机页旧缩略图清理、Android 导出同片校验与 640px 显影黑白预览、创作者注释实时 Pro 门禁与双行排版、`activeToningCardId` 切物理胶卷清零、`PrintBannerTone` 状态图标、竖版 135 齿孔边码统一为 `"13A        14        14A"`、历史长名称/注释允许缩短等。
  - **Codex 盲审加固定点收口（10 项全清）**：移除 Android `developedCardPreview` 手动提前 `prev.recycle()` 并增加载态防闪彩；补齐 `isImportingNegative` / `isBusyLoadingNegative` 与冻结 `freshLicensed`；iOS `RecipeShareSheet` 单调 `exportSequence` 与 `(token, task)` 贯穿写入并加 `try Task.checkCancellation()`。
- **验证门禁与四轨道发布产物（注：因 iOS `1.0.3 (Build 75)` 已于 12-26 通过审核并在售 `READY_FOR_SALE`，本次 iOS 升级为新版本 `1.0.4 (Build 76)` 提审）**
  - 预发测试：iOS `PLATATests` **`123/123 PASS`**（`0` 失败，`b04efd3`）、Android 三风味单测 **`519/519 PASS`**（`directDebug` / `directFreeDebug` / `playDebug` 各 `173/173`）、`scripts/test_delivery.py` **`7/7 PASS`**。
  - **Android 官方单轨 `pro` OTA `v2.9.53 (Build 96)`**（Tag `android-v2.9.53-b96`，GitHub `Latest`，耗时 `7m54s`）：`Ag47-Android-v2.9.53-Build96.apk`（`16,555,017 B`，SHA-256 `d663d7c82d52cf3349f538faf9e28bf6f2b008968c80ba72190c25ae8f62c309`，Manifest `0c3bf20bf480af73b6e7a49ebe8b94786b188a4ac374ed5cb67c52c74639a8e3` / Sig `c2407d3c76901e7916330b398b7032788146bd976417cfe17eb622dcd5e2e6fa` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b95→b96` = `4,685,448 B`，TOS `HEAD 200` / `Range 206`；Fail-Closed TOS/CF 均 `HTTP 404`）。
  - **Google Play `alpha` `v2.9.53 (Build 96)`**：`Ag47-v2.9.53-b96-play-release.aab`（`16,127,531 B`，SHA-256 `b31c16032d42d3489c3737ed91948b301e18549b6350e4c2fbe14e7c18e5c6e5`，edit `16821129138312658448` 已 `completed` 提交）。
  - **iOS App Store `1.0.4 (Build 76)`**（Version ID `4a037699-6043-4b42-a119-c2e295a903ef`，Build ID `49229e65-50e0-45dc-9ecb-1c8495e55cbc`，`Ag47.ipa` `10,279,972 B`，SHA-256 `bebd9ec76d77abbbc1f3e5ae44f7f713314b4d08ad89188128028983bd1652cc`，`VALID`）：19/19 语种 `whatsNew` 全量同步（零商标词），提审单 `6e223123-42b1-468f-8573-b55ce841615e`（`WAITING_FOR_REVIEW`，`AFTER_APPROVAL`）。
  - 已知基线保留：`FILED_CARRIER` / `INSTANT_PLATE` / `OBSIDIAN_MAT` / `DOUBLE_RULE` 四款装裱预览与导出内外边距差异属既有基线，本次未改动（画廊白卡及全部 7 款装裱几何零变动）。

## [Android v2.9.52 (Build 95) · 首个官方单轨 `pro` OTA] - 2026-12-28（`a38b138` · Tag `android-v2.9.52-b95` · 官方单轨 OTA + 官网直发）

### 拍立得（即影展片）导出图底栏文字改为贴底对齐，与 App 内预览 1:1 一致，中上部宽白底完整留空供书写

- **拍立得导出底栏贴底留白（`e165d2a`，双端对齐）**
  - [MonochromeEngine.swift](file:///Users/tusun/Downloads/plata/PLATA/Engine/MonochromeEngine.swift) / [PlataOffscreenExporter.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/gl/PlataOffscreenExporter.kt)：将 `instantPlate` / `INSTANT_PLATE` 离屏导出底栏从原 `0.60 * bottomPad` 改为按实际可见文字行高从底边反推锚定（`bottomMargin = max(20, 0.062 * shortEdge)`，与左/右/上 `0.055` 细白边视觉对称，宽白底中上部约 80%+ 留空供书写留言）；**画廊白卡及其他 6 款装裱样式零改动**。iOS 同步合入 `main` 待下一轮商店发版。
- **验证门禁与线上产物（首个单轨 `pro` 自动 OTA；`free` 轨已永久停发；商店按 3 天合批节奏本次不发）**
  - 预发测试：Android 三风味单测 **`516/516 PASS`**（`directDebug` / `directFreeDebug` / `playDebug` 各 `172/172`）、`scripts/test_delivery.py` **`7/7 PASS`**、iOS `build-for-testing` 通过（`TEST BUILD SUCCEEDED`）。
  - **Android 官方单轨 `v2.9.52 (Build 95)`**（Tag `android-v2.9.52-b95`，GitHub `Latest`，发布耗时 `14m11s`）：`Ag47-Android-v2.9.52-Build95.apk`（`16,536,233 B`，SHA-256 `6e6db44c9b1c7a4675789a745d0d393f34014519bdbd4506487e825b7abeb660`，Manifest `3127708ec6f8` / Sig `5a1d8fdd0048` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b94→b95` = `4,322,473 B`，TOS `HEAD 200` / `Range 206`）。
  - Fail-Closed 校验：`TOS` 不存在 APK 返回 `HTTP 404`，`CF` 越权路径返回 `HTTP 404`。

## [Android v2.9.51 (Build 94) · Free 轨落幕自动桥接] - 2026-12-27（`f48e9a5` · Tag `android-v2.9.51-b94` / `android-free-v2.9.51-b94` · 官方 OTA + 官网直发）

### `directFree` 无缝 1 步自动并入官方 `Pro` 轨（`b95+` 永久停发 `free` 轨），并精简已激活状态下的授权管理页

- **`directFree` → 官方 `Pro` 自动桥接合并（`f48e9a5`）**
  - [build.gradle.kts](file:///Users/tusun/Downloads/plata/android/app/build.gradle.kts)：`directFree` 风味切换为 `PAYWALL_ENABLED = true`、`OTA_TRACK = "pro"`（同包名 `com.plata.darkroom`、同签名证书 `b2dd4da3...`）。老 `directFree`（`<= b93`）用户通过内置 `latest.json` OTA 一键升级到 `b94` 后自动转为官方正式版（照片、设置与已有授权全保留，后续自动连接 `pro/latest.json`；未激活设备升级后正常弹出官方授权入口）。
  - 自 `v2.9.52 (b95)` 起每日 `00:00 CST` 自动发版 Cron 永久切换为**单轨 `pro`**，不再构建或发布 `--track free`。
  - 同步更新 [PlataSensitometryTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/PlataSensitometryTest.kt) 与 [Ag47LicenseTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/license/Ag47LicenseTest.kt) 中 `direct-free` 断言。
- **已激活授权页精简（`f48e9a5`，19 语种）**
  - [Ag47LicenseActivationSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/Ag47LicenseActivationSheet.kt)：已激活状态下默认仅展示绿色状态卡（在「刷新状态」旁新增紧凑「复制设备码」按钮），隐藏冗余的输入框卡片与底部设备码大卡片；底部保留低调居中「更换激活码」/「续费 / 更换激活码」按需展开入口（激活成功后自动收起）。双端 `plata_l10n_9lang.json` 同步补齐 19 语种词条。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不发 Play / App Store）**
  - 预发测试：Android 三风味单测 **`516/516 PASS`**（`directDebug` / `directFreeDebug` / `playDebug` 各 `172/172`）、`scripts/test_delivery.py` **`7/7 PASS`**、双端 `plata_l10n_9lang.json` 校验通过（iOS `987` / Android `991`）。
  - **Android 官方正式轨 `v2.9.51 (Build 94)`**（Tag `android-v2.9.51-b94`，GitHub `Latest`）：`Ag47-Android-v2.9.51-Build94.apk`（`16,536,233 B`，SHA-256 `99119a1e4a9d2a6304ee40a19f72340ba189abcbc53d95acbb6d5596aaec9229`，Manifest `50dde77bfcbf` / Sig `d2a88282dd90` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b93→b94` = `4,664,185 B`，TOS `HEAD 200` / `Range 206`）。
  - **Android Free 落幕桥接轨 `v2.9.51 (Build 94)`**（Tag `android-free-v2.9.51-b94`，`--latest=false`，**最后一版**）：`Ag47-Android-free-v2.9.51-Build94.apk`（`16,536,233 B`，SHA-256 `62c71e95354b73b23f05b6f5f6a953ac1acc60f604da2264095fcdf1d34ef598`，Manifest `57ab648a3ae9` / Sig `16c3841ba9b2` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b93→b94` = `4,664,044 B`，TOS `HEAD 200` / `Range 206`）。
  - Fail-Closed 校验：`TOS` 不存在 APK 返回 `HTTP 404`，`CF` 越权路径返回 `HTTP 404`。

## [Android v2.9.50 (Build 93)] - 2026-12-27（`e79db39` · Tag `android-v2.9.50-b93` / `android-free-v2.9.50-b93` · 官方 OTA + 官网直发）

### 全部机械震动反馈整体增强一档（含 Android 原语强度与降级预设、iOS CoreHaptics 波形同步升档，保留慢门防抖保护）

- **全系机械触觉反馈 +1 档（`e1639e0`，双端已同步合入 `main`）**
  - Android [HapticPattern.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/audio/HapticPattern.kt) / [PlataAudioHaptics.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/audio/PlataAudioHaptics.kt)：全部原语脉冲强度上调一档（上限 `1.0f`，快门后帘 `THUD` `0.70→0.92`、拨盘刻度 `DETENT` `0.50→0.78`、水平仪 `LEVEL` `0.38→0.65`、滤镜 `0.60→0.85`、开关 `0.70→0.95`、慢门 `0.85→1.00`、前帘 `0.92→1.00`、暗房/盲拍/上卷/倒卷/庆祝伴随脉冲全面增强；保留原有 `vibrator?.vibrate(effect)` 兼容路径，降级预设 `SLOW_SHUTTER`/`SWITCH`/`FRONT_CURTAIN` → `HEAVY`、`DETENT`/`FOCUS_STEP` → `CLICK`）。
  - iOS [HapticEngine.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/HapticEngine.swift)：同步增强全部 CoreHaptics 波形与 UIKit fallback（随下一轮 iOS 发版生效）。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不发 Play / App Store）**
  - 预发测试：Android 三风味单测 **`516/516 PASS`**（`directDebug` / `directFreeDebug` / `playDebug` 各 `172/172`）、`scripts/test_delivery.py` **`7/7 PASS`**、iOS `build-for-testing` 通过（`TEST BUILD SUCCEEDED`）。
  - **Android 收费正式轨 `v2.9.50 (Build 93)`**（Tag `android-v2.9.50-b93`，GitHub `Latest`）：`Ag47-Android-v2.9.50-Build93.apk`（`16,519,405 B`，SHA-256 `1f6ca8a2374c505682550ec8543fd1acafe604dfefaa514284fd44494714fff3`，Manifest `51b40aef1b47` / Sig `177d7156cbdb` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b92→b93` = `4,776,121 B`，TOS `HEAD 200` / `Range 206`）。
  - **Android 免费公测轨 `v2.9.50 (Build 93)`**（Tag `android-free-v2.9.50-b93`，`--latest=false`）：`Ag47-Android-free-v2.9.50-Build93.apk`（`16,519,405 B`，SHA-256 `f8f194ef3ab050d7048ac633558d42beefa0b8864cf4bbcbe6c3cc8d13d7adfb`，Manifest `04a45ce98a03` / Sig `006c8bf041cb` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b92→b93` = `4,776,980 B`，TOS `HEAD 200` / `Range 206`）。
  - Fail-Closed 校验：`TOS` 不存在 APK 返回 `HTTP 404`，`CF` 越权路径返回 `HTTP 404`。

## [iOS 1.0.3 (Build 75) · Android v2.9.49 (Build 92) 双端合批] - 2026-12-26（`d871967` · Tag `android-v2.9.49-b92` / `android-free-v2.9.49-b92` · 官方 OTA + 官网 + Google Play `alpha` + App Store 审核）

### 升级 `Ag47-R2` 无二维码独立暗房配方卡（v1.1 方案二三画幅），并新增装裱室底片星标（免自动淘汰）与单张移除

- **`Ag47-R2` 无二维码独立暗房配方卡（`78a6048`，双端对齐）**
  - [RecipeShareCodec.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/RecipeShareCodec.swift) / [RecipeShareCodec.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/RecipeShareCodec.kt)：彻底移除独立暗房配方卡二维码，改为瑞士无框网格（`#121316`）+ 竖（3:4）/ 方（1:1 `6×6`）/ 横（3:2）三套零裁切模板 + 裸浮 `2×41` 三阶光学条（RS(16,10) + CRC-16 + 180° 正反双方向解码）+ `16px` Crockford Base32 批号兜底 OCR（Android 零依赖纯 Kotlin `~10 KB`，6 套正体等宽模板）；100% 兼容旧版 `Ag47-R1` / `PLATA-R1` / `PLATA1` / 深链与旧 QR PNG；**画廊白卡与全部 7 款装裱样式零改动**。
- **装裱室底片「星标 + 单张移除」（`ba1afe5`，双端对齐，19 语种）**
  - [NegativeVault.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/NegativeVault.swift) / [NegativeStorage.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/NegativeStorage.kt) / [DarkroomScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/DarkroomScreenView.swift) / [PrintRoomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/print/PrintRoomScreen.kt)：底部切换胶囊升级为 **`[ ☆ | ‹ N / M › | 🗑 ]`**（星标在左、垃圾桶在右防误触，单张 `1 / 1` 可见）；星标状态持久化（iOS `index.json` 向后兼容 `isStarred`；Android 原子侧车 `.starred_negatives`），**满额自动淘汰（Android 40 / iOS 60）优先跳过星标底片**；移除仅删 App 私有底片库副本并明确弹窗提示不删系统相册原图（星标底片额外警告）。
- **验证门禁与四轨道发布产物**
  - 预发测试：iOS 全量 `PLATATests` **`121/121 PASS`**（`Ag47-R2` 全压测 `3/3 | 15/15 | 12/12 | 15/15 | 15/15 | 3/3`，Vision + `CIDetector` `0` 条码/QR 检出）、Android 三风味 **`516/516 PASS`**（ZXing 全码制 `0` 检出）、`scripts/test_delivery.py` **`7/7 PASS`**。
  - **Android 收费正式轨 `v2.9.49 (Build 92)`**（`android-v2.9.49-b92`）：APK `16,535,789 B`（仅增 `52 KB`），19 语种 `notesI18n`，三源同步发布。
  - **Android 免费公测轨 `v2.9.49 (Build 92)`**（`android-free-v2.9.49-b92`）：APK `16,535,789 B`，19 语种 `notesI18n`，三源同步发布。
  - **Google Play `alpha` `v2.9.49 (Build 92)`**：`Ag47-v2.9.49-b92-play-release.aab`（`16,096,958 B`，SHA-256 `f740fa6c12015777663f29b1cdc03f3a91d168094981a4aa3dccf75d39260afb`，edit `06020066214327143036` 已 `completed` 提交）。
  - **iOS App Store `1.0.3 (Build 75)`**（Build ID `7f32344f-a884-45ef-9e0a-47cb66a8c4ff`，`Ag47.ipa` `9,962 KB`，`VALID`，`usesNonExemptEncryption=false`）：19/19 语种元数据齐全（无缺失字段），提审单 `813a9fff-29cc-4d07-93f5-5805c65a0d22`（`WAITING_FOR_REVIEW`，`AFTER_APPROVAL`）。

## [Android v2.9.48 (Build 91)] - 2026-12-25（`305a51b` · Tag `android-v2.9.48-b91` / `android-free-v2.9.48-b91` · 官方 OTA + 官网直发）

### 隐藏设置与授权页易误解的「宽限期至」内部日期，统一清晰展示「永久有效」，并精修 19 语种更新检查提示文案

- **授权状态文案去歧义化（`305a51b`）**
  - [DiagnosticsSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/diagnostics/DiagnosticsSheet.kt) / [Ag47LicenseActivationSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/Ag47LicenseActivationSheet.kt)：不再向用户暴露内部离线证书续签窗口（`宽限期至`），永久买断授权直白清晰地展示 `LIC-xxxx · 永久有效`，限时授权展示 `有效期至`；底层 `<3 天` 后台静默自动续签逻辑保持不变。
- **更新检查提示语精修（`305a51b`，19 语种全量同步）**
  - [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) / [plata_l10n_9lang.json](file:///Users/tusun/Downloads/plata/android/app/src/main/assets/plata_l10n_9lang.json)：将手动检查更新时的过时提示「正在连接 GitHub Releases 更新源...」统一精修为 19 语种「正在检查更新...」。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不发 Play / App Store）**
  - Android 三风味单测全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.48 (Build 91)`**（Tag `android-v2.9.48-b91`，GitHub `Latest`）：`Ag47-Android-v2.9.48-Build91.apk`（`16,483,117 B`，SHA-256 `533bbabddc8b00d3e54773ae3ea83fac56ce5a209af07d917bf181691962794d`，Manifest SHA `50a35d8699cc` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b90→b91` = `4,614,057 B`）。
  - **Android 免费公测轨 `v2.9.48 (Build 91)`**（Tag `android-free-v2.9.48-b91`，`--latest=false`）：`Ag47-Android-free-v2.9.48-Build91.apk`（`16,483,117 B`，SHA-256 `512e767af48fa8834041f3426b005727f3e15c2117b004c1b319467f7e2fcc33`，Manifest SHA `fab8f48f53c0` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b90→b91` = `4,611,393 B`）。

## [Android v2.9.47 (Build 90) & iOS Cross-Device Text-Clipping Polish] - 2026-12-24（`1f2381d` · Tag `android-v2.9.47-b90` / `android-free-v2.9.47-b90` · 官方 OTA + 官网直发）

### 主题层彻底根治 Android Material3 `24.sp` 行高继承导致的紧凑小字裁切，并完成双端全机型/大字号/19 语种 10+ 处控件防截断加固

- **Android 主题层系统性根治（`1f2381d`）**
  - [PlataTheme.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/theme/PlataTheme.kt)：自定义 `PlataTypography`，将 `bodyLarge/Medium/Small` 与 `labelLarge/Medium/Small` 的默认行高设为 `TextUnit.Unspecified` 并全套开启 `PlatformTextStyle(includeFontPadding = false)`，彻底消除 `OPPO Sans` / `MiSans` / 鸿蒙等系统字体及大字号模式下紧凑小字隐式继承 `24.sp` 行高而溢框裁切的全局根因。
- **双端 10+ 处紧凑机械件与长语种防裁切/防断词加固（Android + iOS 1:1 同步）**
  - Android [MechanicalControls.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/MechanicalControls.kt) / [DarkroomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/darkroom/DarkroomScreen.kt) / [SuperSnapScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/supersnap/SuperSnapScreen.kt) / [FilmCatalogSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/catalog/FilmCatalogSheet.kt) / [PrintRoomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/print/PrintRoomScreen.kt) / [Ag47PaywallSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/Ag47PaywallSheet.kt)：将相机快门/EV 机械读数窗（原 `18–19dp` 固定高）、折叠滤镜胶囊与「对比」键、胶卷柜台黄铜铭牌、暗房「R 调色卡」键与 `R1` 徽章、记忆槽「清空」键、盲拍 6 档估焦标尺、付费墙 `M1/M2/M3` 徽章以及印相室「水平」标签（防英文 `Level` / 德文 `Horizont` / 俄文 `Уровень` 截断）与 `CropKey`/`SpecChip` 统一升级为弹性 `widthIn(min = ...)` / `heightIn(min = ...)` + 单行保护。
  - iOS [DarkroomScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/DarkroomScreenView.swift) / [PlataDesignTokens.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/PlataDesignTokens.swift)：同步将印相室「水平」标签、比例胶囊、记忆槽「清空」键、快门/EV 读数窗改为弹性 `minWidth`/`minHeight` + `minimumScaleFactor`，并在 `iPhone 17e` 德语 + XXL 特大字号压测中顺手根治印相室 `Dunkelkammer` 断词折行与 `Belichten & Sichern · EXPOSE` 贴边问题。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不发 Play / App Store；iOS `1.0.2 Build 74` 已 `READY_FOR_SALE` 在售）**
  - iOS `PLATATests` **117/117 PASS** + `iPhone 17e` 德语 + XXL 特大字号实机截图复核全通过；Android 三风味单测全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.47 (Build 90)`**（Tag `android-v2.9.47-b90`，GitHub `Latest`）：`Ag47-Android-v2.9.47-Build90.apk`（`16,482,821 B`，SHA-256 `ef96dfb1a75149514a357c88a174ddb66d6772cc599b3ff218923cf993cbff5b`，Manifest SHA `67c68eb90656` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b89→b90` = `4,735,759 B`）。
  - **Android 免费公测轨 `v2.9.47 (Build 90)`**（Tag `android-free-v2.9.47-b90`，`--latest=false`）：`Ag47-Android-free-v2.9.47-Build90.apk`（`16,482,821 B`，SHA-256 `7a50991ee58bae9ed044092715c027e3acaaa0356ebdc380be14ed13c81ce94d`，Manifest SHA `3cad2b30863d` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b89→b90` = `4,735,618 B`）。

## [Android v2.9.46 (Build 89)] - 2026-12-24（`90bd63f` · Tag `android-v2.9.46-b89` / `android-free-v2.9.46-b89` · 官方 OTA + 官网直发）

### 修复暗房按键数值下缘裁切问题（关闭额外字体内边距 + 弹性最小高度），并同步精修「无滤镜」按钮文案

- **暗房按键防裁切修复（`90bd63f`，iOS + Android 双端同步）**
  - [DarkroomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/darkroom/DarkroomScreen.kt)：暗房「高光 / 低光 / 反差 / 颗粒」按键文字显式设置 `PlatformTextStyle(includeFontPadding = false)` 与紧凑 `lineHeight`（`13.sp / 12.sp`），并将按键、胶卷/滤镜行与画幅条由固定高度改为弹性 `heightIn(min = ...)`，彻底消除 `OPPO PKJ110` 等机型默认字体与大字号下 `+0.0` 下半截被裁切的问题；iOS [DarkroomScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/DarkroomScreenView.swift) 同步改为 `minHeight` 兼容 Dynamic Type。
- **光学滤镜页文案精修（`f15ed24`，19 语种全量同步）**
  - [FilmCatalogSheet.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/FilmCatalogSheet.swift) / [FilmCatalogSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/catalog/FilmCatalogSheet.kt)：将滤镜选单选择无滤镜时的按钮文案由别扭的「使用无滤镜」统一精修为干净直白的「无滤镜」（全库排查确认无其他类似拼接文案）。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不发 Play / App Store；iOS `1.0.2 Build 74` 已正式 `READY_FOR_SALE` 上架）**
  - Android 三风味单测全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.46 (Build 89)`**（Tag `android-v2.9.46-b89`，GitHub `Latest`）：`Ag47-Android-v2.9.46-Build89.apk`（`16,482,821 B`，SHA-256 `8918a231391dda507ff4363c46b5dc1069f7ff9fc57279ceb81de5fab1f8b96b`，Manifest SHA `0372bad09156` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b88→b89` = `4,733,444 B`）。
  - **Android 免费公测轨 `v2.9.46 (Build 89)`**（Tag `android-free-v2.9.46-b89`，`--latest=false`）：`Ag47-Android-free-v2.9.46-Build89.apk`（`16,482,821 B`，SHA-256 `0dc22d0809487480689ae1bbd78c5b9faa6344346b0f87edb3c75afcaa853fc9`，Manifest SHA `baeb313d937d` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b88→b89` = `4,733,787 B`）。

## [Android v2.9.45 (Build 88) & iOS Darkroom Photo-First] - 2026-12-24（`6fb8ba7` · Tag `android-v2.9.45-b88` / `android-free-v2.9.45-b88` · 官方 OTA + 官网直发）

### 双端暗房升级为 3 档屏高自适应「照片优先（Photo-First）」布局，根治大屏/小屏预览偏小与钢尺外框比例畸变

- **iOS + Android 1:1 3 档屏高自适应暗房（`6fb8ba7`）**
  - [DarkroomScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/DarkroomScreenView.swift) 新增 `DarkroomAdaptiveLayoutMetrics`（`compact <710pt` / `standard 710–795pt` / `tall ≥795pt`）与 `computeEaselPhotoSize`，并与 [DarkroomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/darkroom/DarkroomScreen.kt) / [MechanicalControls.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/MechanicalControls.kt) 1:1 对齐：
    - 顶部放大机头按屏高自适应贴顶（`46 / 52 / 58 pt`），光锥柔和投射至压纸框顶缘不抢垂直高度；
    - 四叶拉丝钢尺压纸框精工窄边化（单侧 `12–14.5 pt`，原 `27 pt`），刻度与 8 颗一字螺丝按刃宽等比精雕，并将 `format.ratio` 精确锚定在照片内框本身、钢尺向外包边，彻底消除旧版外框内扣导致的内图画幅畸变；
    - 底部机械控制台紧凑精修，空槽时自动隐藏 `R1/R2/R3` 调色条（底部 `R` 键保持一键可达）；印相房同步收窄左右留白（`74pt → 26–38pt`）；
    - 实测全系 8 档 iPhone 暗房 3:4 竖图面积提升 **`2.78×–12.25×`**（iPhone 15/17 Pro Max 占满 82%–87% 屏宽，iPhone 17e 6.1 寸标准屏占满 84% 屏宽），[PlataEngineTests.swift](file:///Users/tusun/Downloads/plata/PLATATests/PlataEngineTests.swift) 新增全系屏高与零畸变回归单测。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不推 Google Play / 不动审核中 iOS `1.0.2 Build 74`）**
  - iOS `PLATATests` **117/117 PASS** + 多机型模拟器实机视觉验收全通过（`iPhone 17 Pro Max` 暗房竖/横屏 & 印相房、`iPhone 17e` 暗房 & 印相房）；Android 三风味单测全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.45 (Build 88)`**（Tag `android-v2.9.45-b88`，GitHub `Latest`）：`Ag47-Android-v2.9.45-Build88.apk`（`16,482,821 B`，SHA-256 `e44c9deec6fa2e534907b70563120b5b2594803d445f6d4ba550e1f65fa2e4c6`，Manifest SHA `61db603996a5` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b87→b88` = `4,734,027 B`）。
  - **Android 免费公测轨 `v2.9.45 (Build 88)`**（Tag `android-free-v2.9.45-b88`，`--latest=false`）：`Ag47-Android-free-v2.9.45-Build88.apk`（`16,482,821 B`，SHA-256 `115fac2d42975d4b7fb8a0a3ceac7e804e719a492c2a34d51938a0e9bed0114f`，Manifest SHA `1820988cb1d1` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b87→b88` = `4,734,311 B`）。

## [Android v2.9.44 (Build 87)] - 2026-12-24（`7dbde94` · Tag `android-v2.9.44-b87` / `android-free-v2.9.44-b87` · 官方 OTA + 官网直发）

### 参照主流系统相机重写自动方向机制：无视系统竖屏方向锁定，物理重力传感器双保险保障横屏 UI 与 JPEG / RAW DNG 始终正向

- **UI 自动方向切至物理传感器驱动（`7dbde94`）**
  - [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt)：将 `ScreenOrientationMode.AUTO` 由受系统锁屏开关制约的 `SCREEN_ORIENTATION_USER` 切换为 `SCREEN_ORIENTATION_SENSOR`，与系统自带相机保持一致——即便手机开启系统方向锁定，横持手机仍可顺滑进入横屏取景；App 内手动选择的「锁定竖屏 / 锁定横屏」仍严格生效。
- **物理重力 `OrientationEventListener` 双保险（`7dbde94`）**
  - [Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) / [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt)：新增带 `±15°` 防抖滞回与平放（`ORIENTATION_UNKNOWN`）过滤的 `stabilizePhysicalDisplayRotationDegrees` 及 `computeCaptureOrientationDegrees`；在 `AUTO` 模式下同步驱动 `JPEG_ORIENTATION`、RAW DNG 方向及快门横竖画幅（`4:3` / `3:2` vs `3:4` / `2:3`），即便部分 ROM/分屏阻止窗口旋转，拍出的成片与 DNG 仍 100% 正向；点按对焦/测光严格隔离使用 UI 屏幕旋转（`effectiveViewToSensorOrientationDegrees`）避免坐标错位，并在 [PlataSensitometryTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/PlataSensitometryTest.kt) 补齐前后摄四向与滞回单元测试。
- **验证门禁与线上产物（商店按 3 天合批节奏本次不发 Play / App Store）**
  - Android 三风味单测全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.44 (Build 87)`**（Tag `android-v2.9.44-b87`，GitHub `Latest`）：`Ag47-Android-v2.9.44-Build87.apk`（`16,482,821 B`，SHA-256 `b895853b17b8dabbaacf5f3cd99c1def8a3ea389328ec92dbcae5870f531b173`，Manifest SHA `4002882301d6` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b86→b87` = `4,275,795 B`）。
  - **Android 免费公测轨 `v2.9.44 (Build 87)`**（Tag `android-free-v2.9.44-b87`，`--latest=false`）：`Ag47-Android-free-v2.9.44-Build87.apk`（`16,482,821 B`，SHA-256 `a21c959c57be48a48a6697089571f711da2df1a437083923f23ec34b3abdc7ae`，Manifest SHA `cdb9033e6dc2` 三源一致，ECDSA P-256 `Verified OK`，19 语种，10 档 `.agdelta`，`b86→b87` = `4,275,924 B`）。

## [Android v2.9.43 (Build 86)] - 2026-12-24（`dc476ae` · Tag `android-v2.9.43-b86` / `android-free-v2.9.43-b86` · 官方 OTA + 官网直发）

### 根治“像素画质差”四重折损漏斗（底片 0 压缩原样落盘 + 真 12MP–16MP 满血输出）、保护小米/索尼/前摄 MFNR 降噪、升级云端诊断 v4 结构化数值遥测，并全面落地全球 19 语种 OTA 更新提醒

- **底片 0 压缩原样入库 & 预览/导出彻底解耦（`dc476ae`）**
  - [NegativeStorage.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/NegativeStorage.kt)：相机 `saveRawJpegNegative` 改为将 Camera2 原生 JPEG 字节零重压、零缩像素原子落盘（保留 `4096×3072` / `4000×3000` 全分辨率与完整 EXIF），同时相册导入（`stageGalleryUriWithoutPersisting` / `commitStagedGalleryImport`）对原 JPEG 同样原样保留；暗房 UI 仅在内存解码 `2048px` 轻量化预览位图，新增 `loadNegativeFileForExport()` 供导出时按目标规格回读磁盘原件。
  - [PlataModels.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt) / [RecipeRepository.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/RecipeRepository.kt) / [PlataOffscreenExporter.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/gl/PlataOffscreenExporter.kt) / [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt)：修复 `ARCHIVE_FULL (2400px) < MOMENTS_2K (2560px)` 历史倒挂 Bug，将 `ARCHIVE_FULL` 升至 **`4624px`（JPEG Q98，按硬件内存分级 `FLAGSHIP 4624 / BALANCED 4096 / CLASSIC 3200` + 自动 OOM 降档兜底）** 并将印相房默认档位切至 `ARCHIVE_FULL`；落地方式 1 策略——相机直拍与印相房「保存」默认无压缩满血输出，点「分享」自动走 `MOMENTS_2K (2560px, Q92)` 社媒防二次压缩优化且不向相册写入重复低分副片。
- **举一反三：小米/索尼及前摄 MFNR 多帧降噪保护（`dc476ae`）**
  - 基于小米 15 Pro (`2410DPN6CC / haotian`) 实机日志发现前摄在 `AUTO_RAW` 下误开 `RAW_SENSOR` 流的问题，[OemCameraQuirks.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/OemCameraQuirks.kt) 与 [Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) 新增 `forbidAutoRawStream`（Xiaomi/Redmi/POCO/Sony）与前摄隔离，避免停用硬件 MFNR/HDR，并将 `2410DPN6CC` 纳入物理流黑名单。
- **一键云端诊断升级 `ag47.diag.v4` 结构化数值遥测（`dc476ae`，Cloudflare Worker 版本 `9656b311`）**
  - [cloudflare/plata-diagnostics/src/index.ts](file:///Users/tusun/Downloads/plata/cloudflare/plata-diagnostics/src/index.ts) 与 [LaunchDiagnosticsLogger.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/LaunchDiagnosticsLogger.kt)：在保持 **零自由文本/零用户隐私** 合规红线与 100% 兼容 `v3` 客户端的前提下，新增白名单结构化 `cameraTelemetry`（协商 `previewSize`/`captureSize`/物理镜头数/焦段/硬件档位）、`exportTelemetry`（`route`/`preset`/`sourceSize`/`outputSize`/JPEG 质量/画幅/装裱）与 `recentSessions`（最近 10 次启动各自计数 + 固定枚举错误码），用户一键上报一次即可完成画质与相机排障。
- **全球 19 语种 OTA 更新提醒与发版门禁（`dc476ae`）**
  - [PlataAppUpdater.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/updater/PlataAppUpdater.kt) / [DiagnosticsSheet.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/diagnostics/DiagnosticsSheet.kt) / [plata_l10n_9lang.json](file:///Users/tusun/Downloads/plata/android/app/src/main/assets/plata_l10n_9lang.json) / [publish_android_ota.sh](file:///Users/tusun/Downloads/plata/scripts/publish_android_ota.sh)：支持 4 级本地化回退的 `notesI18n`（全部 19 语种 fail-closed 覆盖门禁），补齐更新卡片「暂停 / 增量 / 全量 / 继续断点续传」19 语种本地化。
- **验证门禁与线上产物（商店按每 3 天合批节奏本次不发 Google Play / App Store；iOS `1.0.2 Build 74` 保持 `IN_REVIEW` 未触碰）**
  - Android 三风味单测（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.43 (Build 86)`**（Tag `android-v2.9.43-b86`，GitHub `Latest`）：`Ag47-Android-v2.9.43-Build86.apk`（`16,482,821 B`，SHA-256 `15f27ccc655bce37d01ed79f120c4976858af449cd2ebc6f2d91e300b458fbbb`，Manifest SHA `5d3877f0ddd7` 三源一致，ECDSA P-256 `Verified OK`，19 语种全覆盖，10 档 `.agdelta` 增量补丁，`b85→b86` = `5,064,162 B`）。
  - **Android 免费公测轨 `v2.9.43 (Build 86)`**（Tag `android-free-v2.9.43-b86`，`--latest=false`）：`Ag47-Android-free-v2.9.43-Build86.apk`（`16,482,821 B`，SHA-256 `4eab25a16f1329d96e3150d51407474e6ae544f07750135225e3d6b052c4195b`，Manifest SHA `737eebac3bd1` 三源一致，ECDSA P-256 `Verified OK`，19 语种全覆盖，10 档 `.agdelta` 增量补丁，`b85→b86` = `5,064,195 B`）。

## [Android v2.9.42 (Build 85)] - 2026-12-23（`2a355da` / `5e093c9` / `6600a9c` / `79d6c6f` · Tag `android-v2.9.42-b85` / `android-free-v2.9.42-b85` · Google Play `alpha`）

### 全 App 9 项状态持久化（装裱室 6 项 + 相机 3 项）、焦段点击接入独立长焦切换，并补齐 Build 75/77 火山北京 TOS 高速增量更新补丁

- **装裱室 6 项 + 相机 3 项状态全量持久化（`2a355da` / `5e093c9`，iOS + Android 1:1 同步）**
  - [RecipeRepository.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/RecipeRepository.kt) / [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 与 iOS [FilmStock.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/FilmStock.swift) / [DarkroomScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/DarkroomScreenView.swift) / [CameraScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/CameraScreenView.swift) 完整持久化装裱室 **个人署名、胶卷与色卡开关、Ag47 落款开关、默认装裱款式（含满幅）、输出规格（社媒 1440 / 2K / 归档）、配方卡** 与相机 **画幅比例、取景器网格/辅助叠层、常用光学滤镜**；退出界面或重启应用均保持固定默认值，无需重复输入重选。
  - 同步修复 Android 相机焦段滚轮点击回调（`onSelectAdaptiveFocalStop`）改走 `cameraController.updateFocalStop(nextStop)`，完整支持顶层独立物理长焦切换与熔断回退。
- **补齐 Build 75 / Build 77 火山北京 TOS 高速增量补丁覆盖（`6600a9c`）**
  - 修复 [publish_android_ota.sh](file:///Users/tusun/Downloads/plata/scripts/publish_android_ota.sh) 增量基线发现规则仅匹配 `Build*.apk` 导致历史 `Ag47-v2.9.34-b77-pro-release.apk` / `b75` 遗漏、旧版手机更新被迫回退全量海外下载掉速的问题；`b77 → b85`（`4.06 MB`）与 `b75 → b85` 现已直走火山引擎北京 TOS 满速下发。
- **验证门禁与三渠道产物（三渠道统一 API 36；iOS `1.0.2 Build 74` 保持 App Store `WAITING_FOR_REVIEW` 未触碰）**
  - Android 三风味单测（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`：**168/168 × 3**）全绿、iOS `PLATATests` **116/116 PASS**、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.42-b85-play-release.aab`（`16,031,212 B`，SHA-256 `f4ae890c2fa9f44505a60c94c1c762cae26faf49a8475b2d57604587e2c820b2`，`jarsigner -verify` 与 16 KB ELF `0x4000` 全通过），Edit `17262950727329930869` 以 `status = completed` 提交。
  - **Android 收费正式轨 `v2.9.42 (Build 85)`**（Tag `android-v2.9.42-b85`，GitHub `Latest`）：`Ag47-Android-v2.9.42-Build85.apk`（`16,463,229 B`，SHA-256 `2119dc5155615de66d7c699bfb2257087654b564749c755da2bfa4ac261bbc40`，含 10 档 `.agdelta` 增量补丁，覆盖 `b84–b74` 含 `b77`/`b75`）。
  - **Android 免费公测轨 `v2.9.42 (Build 85)`**（Tag `android-free-v2.9.42-b85`，`--latest=false`）：`Ag47-Android-free-v2.9.42-Build85.apk`（`16,463,229 B`，SHA-256 `79200d38936447ded069b5a2f1c559b26a7a7e16dde6519228e1dace80db9753`，含 10 档 `.agdelta` 增量补丁，覆盖 `b84–b74` 含 `b77`/`b75`）。

## [Android v2.9.41 (Build 84)] - 2026-12-23（`0c9c10c` / `a8fe91c` · Tag `android-v2.9.41-b84` / `android-free-v2.9.41-b84` · Google Play `alpha`）

### 重写暗房游标尺与装裱水平尺手势引擎、落地 Android 全品牌多摄长焦 1–4 条规则，并加固双端导出与横屏快拍稳定性

- **Android 暗房游标尺 & 旋转拉直尺手势彻底重写（`0c9c10c`）**
  - [MechanicalControls.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/components/MechanicalControls.kt) 新增 `VernierDragMath`，重写 `KnurledVernierSlider` 为单一 `pointerInput(Unit)` + `awaitEachGesture`、未量化连续 `rawValue` 累加器、仅输出侧 `±0.14f` 中心归零磁吸与 GPU `graphicsLayer { translationX }` 平移，彻底解决 120Hz/240Hz 屏幕上慢滑吞位移、中心粘死、快滑拖尾与偶发断触；同步新增 [VernierDragMathTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/ui/components/VernierDragMathTest.kt)。
  - [PrintRoomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/print/PrintRoomScreen.kt) 旋转拉直尺同步切至同一套手势与连续累加引擎，支持双击归零 `0°`。
- **Android 全品牌多摄长焦规则 1–4 落地（`0c9c10c`）**
  - [Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) / [PlataModels.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt) / [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt)：① 保持 `NATIVE` 红点严格对应实测物理镜头，对 OPPO Find X6 Pro (`PGEM10`) 等隐藏长焦 ID 的高变焦旗舰（`maxZ ≥ 6.0×`）在 Classic 模式解锁 `75mm`（灰点、`≥3.0×` 对齐 OEM 切镜阈值）；② 扫描顶层独立后摄物理 ID，支持 `updateFocalStop` 切换 `openCameraId` 并附带 `failedStandaloneCameraIds` 熔断回退逻辑主摄及进入 QuickSnap 自动复位；③ 维持多摄变焦 RAW 隔离，并在诊断指纹补齐 `topLenses=[...]`；沉淀 9 品牌多摄矩阵文档 [android-mainstream-multi-cam-matrix-2026.md](file:///Users/tusun/Downloads/plata/docs/references/android-mainstream-multi-cam-matrix-2026.md) 与 [Camera2TelephotoAndQualityTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/camera/Camera2TelephotoAndQualityTest.kt) 回归测试。
- **双端 3 项稳定性加固（`0c9c10c`）**
  - [PlataOffscreenExporter.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/gl/PlataOffscreenExporter.kt) 移除进程共享 `EGL_DEFAULT_DISPLAY` 上的 `EGL14.eglTerminate` 调用；
  - [QuickSnapScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/camera/QuickSnapScreen.kt) 与 iOS [QuickSnapScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/QuickSnapScreenView.swift) 横屏 `lowerDeckTarget` 计入快门外框尺寸，防止底部 5 档焦段槽裁切；
  - iOS [PlataObjCExceptionGuard.h](file:///Users/tusun/Downloads/plata/PLATA/Engine/PlataObjCExceptionGuard.h) / [PlataObjCExceptionGuard.m](file:///Users/tusun/Downloads/plata/PLATA/Engine/PlataObjCExceptionGuard.m) / [CameraSessionManager.swift](file:///Users/tusun/Downloads/plata/PLATA/Engine/CameraSessionManager.swift) 补齐 `videoRotationAngle` / `isVideoMirrored` / `AVCapturePhotoSettings` / 切前后摄事务纯 ObjC `@try/@catch` 护盾（随后续 iOS 版本放出，不触碰审核中的 `1.0.2 Build 71`）。
- **验证门禁与三渠道产物（每晚 00:00 CST 自动批量发布，三渠道统一 API 36；iOS `1.0.2 Build 71` 保持 App Store `WAITING_FOR_REVIEW` 未触碰）**
  - Android 三风味单测（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`：**168/168 × 3**）全绿、iOS `PLATATests` **114/114 PASS**、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.41-b84-play-release.aab`（`16,029,662 B`，SHA-256 `731a31622cb25f08b5a31ab93a49d2b47243a6b3a1db2fe5d33a2a1b9d9850ba`，`jarsigner -verify` 与 16 KB ELF `0x4000` 全通过），Edit `17406873960618988497` 以 `status = completed` 提交。
  - **Android 收费正式轨 `v2.9.41 (Build 84)`**（Tag `android-v2.9.41-b84`，GitHub `Latest`）：`Ag47-Android-v2.9.41-Build84.apk`（`16,463,229 B`，SHA-256 `0a71001507b0b4f2c818a85eecf82205cc8a243035cc0103ff7c57ab7b90a380`，含 10 档 `.agdelta` 增量补丁）。
  - **Android 免费公测轨 `v2.9.41 (Build 84)`**（Tag `android-free-v2.9.41-b84`，`--latest=false`）：`Ag47-Android-free-v2.9.41-Build84.apk`（`16,463,229 B`，SHA-256 `d13e1410b8ffdfb2fb45439dbff3cc55f4e92f0f7ae24ab6290d27883d163910`，含 10 档 `.agdelta` 增量补丁）。

## [Android v2.9.40 (Build 83)] - 2026-12-22（`595287c` / `ba29a0f` / `95974fd` / `b87e4c3` · Tag `android-v2.9.40-b83` / `android-free-v2.9.40-b83` · Google Play `alpha`）

### 全面提升相机响应与交互稳定性、将震动触感移出 Android UI 线程，并升级官网 19 语宣传片 V2.10.2

- **相机响应速度与全链路交互稳定性升级（`ba29a0f`）**
  - 恢复小屏设备的胶卷陈列柜滚动与拖拽手感，加固快门路由（新增 [ShutterRoute.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/ShutterRoute.kt)）、设备操作队列（新增 [CameraDeviceQueue.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/CameraDeviceQueue.kt)）、记忆档模型（新增 [CameraMemory.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/CameraMemory.kt)）与静态纹理上传缓存（[StaticBitmapUploadCache.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/gl/StaticBitmapUploadCache.kt)），保护快门与审片状态，减少冗余预览渲染工作，并补齐 7 组回归单元测试。
- **Android 震动触感服务彻底移出 UI 主线程（`95974fd`）**
  - 新增 [HapticQueue.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/audio/HapticQueue.kt) 与 [HapticQueueTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/audio/HapticQueueTest.kt)，将震动调用串行化至独立工作线程，静音/暂停/释放时即时作废队列中待发指令，防止系统服务卡顿后滞后触发陈旧触感。
- **官网 19 语宣传片与封面升级至 V2.10.2（`595287c`）**
  - 全量更新 19 语宣传片海报与官网下载页元数据，同步部署至 `https://ag47.foxlaoy.com/`。
- **验证门禁与三渠道产物（每晚 00:00 CST 自动批量发布，三渠道统一 API 36；iOS `1.0.2 Build 70` 保持 App Store `WAITING_FOR_REVIEW` 未触碰）**
  - Android 三风味单测（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全绿、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.40-b83-play-release.aab`（`16,021,111 B`，SHA-256 `686ad83290cddae6971c9f3f628d501756e8e1d89fd1892b14cb2548337deb0f`，`jarsigner -verify` 与 16 KB ELF `0x4000` 全通过），Edit `04685479788406686567` 以 `status = completed` 提交。
  - **Android 收费正式轨 `v2.9.40 (Build 83)`**（Tag `android-v2.9.40-b83`，GitHub `Latest`）：`Ag47-Android-v2.9.40-Build83.apk`（`16,446,845 B`，SHA-256 `dff6194e518b91e679975027788387e54020a5239f403a3329ee98c246e63675`，含 10 档 `.agdelta` 增量补丁）。
  - **Android 免费公测轨 `v2.9.40 (Build 83)`**（Tag `android-free-v2.9.40-b83`，`--latest=false`）：`Ag47-Android-free-v2.9.40-Build83.apk`（`16,446,845 B`，SHA-256 `d176851f174ddbf30d490533da300ecc1c466d2c7a4387d978df9e49ad87cd09`，含 10 档 `.agdelta` 增量补丁）。

## [Android v2.9.39 (Build 82)] - 2026-12-21（`8ba2e20` / `8a0ab53` / `045d071` · Tag `android-v2.9.39-b82` / `android-free-v2.9.39-b82` · Google Play `alpha`）

### 全场景保留焦段/变焦、修复原生焦段滚轮与状态清理，并合入 iOS 27 / iPhone 18 Pro 快门盘 P0 闪退根治代码

- **横竖屏旋转、暗房返回、后台恢复与前后摄切换全场景保留用户焦段/变焦（`8ba2e20` / `8a0ab53`）**
  - [PlataModels.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt) 新增 `AdaptiveFocalStop.resolveDetectedStop`，[MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 引入 `hasInitializedRearFocal` / `lastRearFocalStopBeforeFront`：仅冷启动默认主摄 1×，此后旋转、进出暗房/装裱室、后台恢复与前后摄切回均保留用户所选焦段。
  - 修复 `MainActivity.kt` 未将 `focalLengthMode == NATIVE` 焦段表传入取景器滚轮、`reviewQuickSnap()` 进暗房前漏备份 `cameraAspectRatioBeforeEditor`；前后摄切换清除旧 `isAeLocked`/`activeMeteringRect`，横竖屏旋转清空旧 `focusReticleNorm`，并补充 Android 9/10（API < 30）主相机 `SCALER_CROP_REGION` 变焦兼容回退（[Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) / [CameraScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/camera/CameraScreen.kt)）。
- **同步合入 iOS 27 / iPhone 18 Pro 快门转盘 P0 闪退根治与全量 ObjC 异常防护（`0532d47` / `4533f60` / `bcfb1c6`，经第三方只读复验全线 PASS）**
  - 新增纯 Objective-C 异常边界 [PlataObjCExceptionGuard.h](file:///Users/tusun/Downloads/plata/PLATA/Engine/PlataObjCExceptionGuard.h) / [PlataObjCExceptionGuard.m](file:///Users/tusun/Downloads/plata/PLATA/Engine/PlataObjCExceptionGuard.m) 与 [PLATA-Bridging-Header.h](file:///Users/tusun/Downloads/plata/PLATA/PLATA-Bridging-Header.h)，全面下沉 `AVCaptureDevice` / `AVCapturePhotoOutput` / `replaceControls` 事务至纯 ObjC `@try/@catch/@finally`，适配 iOS 27 原生快门优先（`autoLensAperture` + 锁 `duration` + `autoISO`）与 `supportsExposureModeCustom` 预检，并以单写者 `ExposureControlState` + 单调 `epoch` / `deviceUniqueID` 门控硬件与 `MainActor` UI 写入；随后续 iOS `1.0.2 (Build 70)` 推出。
- **验证门禁与三渠道产物（三渠道统一 API 36）**
  - Android 三风味单测全绿、iOS `PLATATests` **105/105 PASS**（含纯 ObjC 替身测试 3/3）、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.39-b82-play-release.aab`（`15,950,661 B`，SHA-256 `3c7e09753ec6bd467226c3b3617243775f28262376ed01cfa5d4f71acf8a6477`，`jarsigner -verify` 与 16 KB ELF `0x4000` 全通过），Edit `10535667047609076180` 以 `status = completed` 提交。
  - **Android 收费正式轨 `v2.9.39 (Build 82)`**（Tag `android-v2.9.39-b82`，GitHub `Latest`）：`Ag47-Android-v2.9.39-Build82.apk`（`16,381,309 B`，SHA-256 `085edacf0502d68ee6dd0c16328da2eff9835225fb4885f66b046de76adb5671`，含 10 档 `.agdelta` 补丁）；官网 `https://ag47.foxlaoy.com/` 同步热更新（含 19 语 4K 宣传片与暗房笔记中心）。
  - **Android 免费公测轨 `v2.9.39 (Build 82)`**（Tag `android-free-v2.9.39-b82`，`--latest=false`）：`Ag47-Android-free-v2.9.39-Build82.apk`（`16,381,309 B`，SHA-256 `159685a2d58bd7d7d3ce795251b55e2e7d3e0f6b9d8729f0b448a77e324873df`，含 10 档 `.agdelta` 补丁）。

## [Android v2.9.38 (Build 81)] - 2026-12-20（`17d456b` / `b53c271` · Tag `android-v2.9.38-b81` / `android-free-v2.9.38-b81` · Google Play `alpha`）

### 修复竖屏取景器卡在 4:3 横框、优化前台恢复方向同步与直装版前台节流更新复查

- **隔离暗房/装裱室与相机画幅，根治返回竖屏相机后取景器卡横框（`17d456b`）**
  - [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 新增 `cameraAspectRatioBeforeEditor` 状态：进入暗房（`onOpenDarkroom`）或装裱室（`onOpenPrintRoom`）适配横图底片前备份相机画幅，返回相机（`onBackToCamera`）时无条件还原相机自身画幅（与 iOS 隔离行为 1:1 对齐）。
  - [PlataModels.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt) `nextForOrientation(true)` 与 iOS [FilmStock.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/FilmStock.swift) `next(isLandscape: true)` 统一存储规范竖屏基准对（`3:4` / `2:3` / `1:1` / `16:9`）：横屏下仍呈现并拍摄 `4:3` / `3:2`，旋转回竖屏自动恢复竖框；竖屏主动切换仍保留完整 6 画幅选择。
  - [CameraScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/camera/CameraScreen.kt) 竖屏取景器分支统一采用 `effectiveAspectRatio`。
- **即时同步屏幕方向与直装版前台节流更新复查（`17d456b`）**
  - [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 在 `onRendererCreated`、`Lifecycle.Event.ON_RESUME` 及相机重启时立即调用 `syncDisplayRotationNow()`，消除切回前台/冷启动的过期旋转帧。
  - 直装版（`ENABLE_SELF_UPDATER = true`）新增切回前台 `≥ 10 分钟` 节流静默 OTA 复查，无需划掉后台重启即可及时发现新版红点。
- **验证门禁与三渠道产物（每晚 00:00 CST 自动批量发布，三渠道统一 API 36；iOS `1.0.1 Build 69` 保持按周发版未触碰）**
  - Android 三风味单测（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全绿、iOS `PLATATests` **96/96 PASS**、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.38-b81-play-release.aab`（`15,949,168 B`，SHA-256 `13d6d6041d1123b78f8c7d3e1c9e0883541e230c089982891c0e8bdbdaf9a3bc`，`jarsigner -verify` 与 16 KB ELF 页对齐 `0x4000` 全通过），经 Play API Edit `17951156755550875850` 以 `status = completed` 提交并线上只读回读确认 `versionCodes: ["81"]`。
  - **Android 收费正式轨 `v2.9.38 (Build 81)`**（Tag `android-v2.9.38-b81`，GitHub `Latest`）：`Ag47-Android-v2.9.38-Build81.apk`（`16,381,309 B`，SHA-256 `a6683091f316f25ac8c1225ae056b5625d8778bd0d353feae4a630cca613ab64`，含 10 档 `.agdelta` 增量补丁），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`fe19c1636567c5f2...`）+ ECDSA P-256 `Verified OK`，GitHub `Latest` `plata-android-latest.json` 保持 `HTTP 404`（Fail-Closed）；官网 `https://ag47.foxlaoy.com/` 同步热更新至 `v2.9.38 Build 81`，Cloudflare 与 GitHub 直连 APK 均 `HEAD HTTP 200`。
  - **Android 免费公测轨 `v2.9.38 (Build 81)`**（Tag `android-free-v2.9.38-b81`，`--latest=false`）：`Ag47-Android-free-v2.9.38-Build81.apk`（`16,381,309 B`，SHA-256 `0fd9f773241fa089247781215aa158de42c1e7316e474bf523a4696293be06f2`，含 10 档 `.agdelta` 增量补丁），三源清单逐字节一致（`2eea36e4c2d0e209...`）+ ECDSA P-256 `Verified OK`。

## [Android v2.9.37 (Build 80)] - 2026-12-19（`50c609f` / `157ac17` / `ec9dae0` / `0439ee0` · Tag `android-v2.9.37-b80` / `android-free-v2.9.37-b80` · Google Play `alpha`）

### 修复装裱室「水平」旋转预览、严格遵循旋转锁定并落地 Android Camera2 多摄与画质全量升级

- **修复 Android 装裱室「水平」游标旋转预览不动（`50c609f`）**
  - 根因定位：`PlataGLViewport` 底层为 `GLSurfaceView`（`SurfaceView`），Compose 的 `Modifier.graphicsLayer { rotationZ; scaleX; scaleY }` 对其静默失效，导致拖动「水平」滑块时仅导出端旋转、预览画面纹丝不动。
  - 修复方案：将 `straightenDegrees` 与防黑边自动放大系数（`effectiveScale`）迁入 OpenGL ES 3.0 着色器 `uTexMatrix` 4×4 变换矩阵（[PlataGLRenderer.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/gl/PlataGLRenderer.kt) / [PlataModels.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt) / [PrintRoomScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/print/PrintRoomScreen.kt)），离线导出端显式锁定 `straightenDegrees = 0f` 防双重旋转（[PlataOffscreenExporter.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/gl/PlataOffscreenExporter.kt)），并新增 [PrintRoomStraightenMatrixTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/gl/PrintRoomStraightenMatrixTest.kt) 校验四角与导出端几何误差 `< 1e-4`。
- **严格遵循系统与应用内旋转锁定（Android & iOS 1:1 对齐，`ec9dae0`）**
  - 按产品拍板移除锁屏旋转时的物理重力强转（Android 移除 `OrientationEventListener`，iOS 移除 5 Hz `CMMotionManager`）：用户锁定竖屏或横屏时 100% 所见即所得，不再违背用户意图强行旋转。
  - 完整保留真横屏模式下的所见即所得横画幅裁切（`4:3` / `3:2`）、QuickSnap 横屏 `3:2`、画幅切换无重名与 Android 暗房/装裱室按底片尺寸自动对齐（iOS 在售 `1.0.1 Build 69` 本轮保持不变，改动已合入 `main` 待下次 iOS 发版）。
- **落地《Android Camera2 多摄与画质调研》5 项工程升级（`157ac17`）**
  - 新增纯 Kotlin OEM 适配模块 [OemCameraQuirks.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/OemCameraQuirks.kt) 与单测 [OemCameraQuirksTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/camera/OemCameraQuirksTest.kt)，并在 [Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) 全量接入：
    1. 三阶 `[3400, 4700]` 黄金四合一 JPEG 分辨率选择 + `getHighResolutionOutputSizes` 并集 + `±0.015` 4:3 容差（覆盖 Pixel `4080×3072`、OPPO/Realme `4624×3468`），规避 50/64/200MP 慢帧与 `joyeuse` `9280×6944` 崩溃，安全预览上限 `≤ 1600×1200` 避开 AOSP `1920×1440` 卡死坑。
    2. 5 步假镜头与虚拟 ISZ 清洗（0.1 mm 焦距聚类保留最大物理面积主摄、剔除 Pixel 2× 虚拟子 ID、剔除 `≤2.3MP` 微距/景深及 `MONO`/`NIR` 辅助传感器，前置优先最大传感器面积避开三星裁剪节点）。
    3. 多 OEM HAL 切镜阈值对齐（Google `4.20–4.99 → 5.0`、Sony `3.45–3.67 → 3.68`、OPPO/OnePlus/Realme `3.0× / 6.0×`、Samsung `3× / 5× / 10×`，并将主摄等效焦距范围放宽至 `20..36mm` 兼容 vivo X200 Ultra `35mm + 85mm`）。
    4. ISP 与多流稳定红线（`AE_LOCK=true` 显式保持 `AE_PRECAPTURE_TRIGGER_IDLE` 防死锁；OPlus 机型禁止 Preview+RAW+JPEG 三流防 `-38` 崩溃；变焦 `>1.01×` 提升 `JPEG_QUALITY=100`；显式启用 `CONTROL_ENABLE_ZSL=true`）。
    5. 结构化 `camera2_diag_v2026_12` 开机硬件指纹与实时切镜遥测日志（SOC、传感器数组、前 5 JPEG / HighRes、API 31+ Extensions、实时物理镜头切换参数）。
- **验证门禁与三渠道产物（全渠道统一 `compileSdk = 36` / `targetSdk = 36`）**
  - Android 三风味单测（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）**124×3 PASS**、iOS `PLATATests` **96/96 PASS**、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.37-b80-play-release.aab`（`15,947,041 B`，SHA-256 `4c5149214b31038d8a7bc05b942811e500650d5e7b2f92b2958af61407d0e8fd`，`jarsigner -verify` 与 16 KB ELF 页对齐 `0x4000` 全通过），经 Play API Edit `07252348440790097273` 以 `status = completed` 提交并线上只读回读确认 `versionCodes: ["80"]`。
  - **Android 收费正式轨 `v2.9.37 (Build 80)`**（Tag `android-v2.9.37-b80`，GitHub `Latest`）：`Ag47-Android-v2.9.37-Build80.apk`（`16,381,309 B`，SHA-256 `0f1e40fd21cb939eb772043ae9a72692c867fb2327bdac243ab574d9049d8e7f`，含 10 档 `.agdelta` 增量补丁），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`e3ca72fdfd0c6510...`）+ ECDSA P-256 `Verified OK`，GitHub `Latest` `plata-android-latest.json` 保持 `HTTP 404`（Fail-Closed）；官网 `https://ag47.foxlaoy.com/` 同步热更新至 `v2.9.37 Build 80`，Cloudflare 与 GitHub 直连 APK 均 `HEAD HTTP 200`。
  - **Android 免费公测轨 `v2.9.37 (Build 80)`**（Tag `android-free-v2.9.37-b80`，`--latest=false`）：`Ag47-Android-free-v2.9.37-Build80.apk`（`16,381,309 B`，SHA-256 `280c93d8713f0c867d7a1c5a0a135bff87723a5db4faf64cf05a1418e58e6d9d`，含 10 档 `.agdelta` 增量补丁），三源清单逐字节一致（`fb7146f525ded684...`）+ ECDSA P-256 `Verified OK`。

## [Android v2.9.36 (Build 79)] - 2026-12-18（`9ac0eb2` / `180ee1f` · Tag `android-v2.9.36-b79` / `android-free-v2.9.36-b79` · Google Play `alpha`）

### 修复横屏拍摄出图仍按竖画幅中部裁切并接入双端物理重力方向感应（三渠道统一 API 36）

- **根治 Android 横屏出图被按竖画幅中部裁切（`9ac0eb2`）**
  - [PlataModels.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt) 新增 `EaselAspectRatio.orientedForLandscape()`、`orientedForDimensions()` 与 `nextForOrientation()`，将 `3:4 → 4:3`、`2:3 → 3:2` 的横竖画幅转换统一收口，并消除横屏下画幅切换按钮重复标签。
  - [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 与 [CameraScreen.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/ui/camera/CameraScreen.kt) 修复 `requestStill` 快门导出漏用 `effectiveAspectRatio` 导致横屏正立成片仍按默认 `3:4` 竖画幅从中部裁切的 P1 缺陷；同步修复暗房/冲印室打开横图底片及翻片切换时的画幅方向对齐。
- **双端接入物理重力方向感应（iOS & Android 1:1 同步，锁系统竖屏也能横拍出横图）**
  - **Android**（[Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) / [MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt)）：接入 `OrientationEventListener`（带 ±15° 对角滞回与平放保护）分离预览显示方向（`displayRotationDegrees`）与拍照物理方向（`captureRotationDegrees`），并兼容竖屏原生手机与横屏原生折叠屏/平板。
  - **iOS**（[FilmStock.swift](file:///Users/tusun/Downloads/plata/PLATA/Models/FilmStock.swift) / [CameraSessionManager.swift](file:///Users/tusun/Downloads/plata/PLATA/Engine/CameraSessionManager.swift) / [CameraScreenView.swift](file:///Users/tusun/Downloads/plata/PLATA/Views/CameraScreenView.swift)）：接入 5 Hz 轻量级 `CMMotionManager` 物理重力方向检测（独立于预览方向），锁系统竖屏横握拍摄时同样输出正立横图与 `4:3`/`3:2` 横画幅；iOS 代码已合入 `main` 待下周周迭代发版（在售 `1.0.1 Build 69` 保持不变）。
- **验证门禁与三渠道产物（全渠道统一 `compileSdk = 36` / `targetSdk = 36`）**
  - 新增 Android [LandscapeCaptureOrientationTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/camera/LandscapeCaptureOrientationTest.kt) 与 iOS `testLandscapeCaptureGravityOrientationAndAspectResolution` 回归单测；Android 三风味单测 **118×3 PASS**、iOS `PLATATests` **96/96 PASS**、`scripts/test_delivery.py` **7/7 PASS**。
  - **Google Play 封闭测试轨（`alpha`）**：`Ag47-v2.9.36-b79-play-release.aab`（`15,934,920 B`，SHA-256 `b7e483d5729000db53c680325c5efe68e473529bcabcc02baf16c323c6f7b894`，16 KB 页对齐 `0x4000` 与 `jarsigner -verify` 通过），经 Play API Edit `14135114242237239224` 以 `status = completed` 提交并只读回读确认 `versionCodes: ["79"]`。
  - **Android 收费正式轨 `v2.9.36 (Build 79)`**（Tag `android-v2.9.36-b79`，GitHub `Latest`）：`Ag47-Android-v2.9.36-Build79.apk`（`16,364,925 B`，SHA-256 `8a6462e0241ec806a258870bfa5eab9ef626afebdf70723402ddc2c62873f8e1`），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`39050615749b1a54...`）+ ECDSA P-256 `Verified OK`，GitHub `Latest` 免费清单保持 `HTTP 404`；官网 Worker `4d1107bd-c6a9-4ee6-947b-97504116c7a5` 已部署，GitHub 与 Cloudflare 直连 APK 均 `HEAD HTTP 200`。
  - **Android 免费公测轨 `v2.9.36 (Build 79)`**（Tag `android-free-v2.9.36-b79`，`--latest=false`）：`Ag47-Android-free-v2.9.36-Build79.apk`（`16,364,925 B`，SHA-256 `e8f3de163c82f208ad60c42377a235a2b6f34a282827e460225d3355401085ce`），三源清单逐字节一致（`ec55ff918b23981d...`）+ ECDSA P-256 `Verified OK`。

## [Android v2.9.35 (Build 78)] - 2026-12-18（`110d303` / `0f8563a` · Tag `android-v2.9.35-b78` / `android-free-v2.9.35-b78` · Google Play AAB）

### 修复 Google Pixel 及原生安卓逻辑多摄长焦切镜阈值与成像画质劣化（三渠道同步发版）

- **修复原生安卓逻辑多摄长焦切镜识别与硬件切镜阈值（`110d303`）**
  - [Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) 优化 `selectCameraId` 与 `discoverPhysicalRearLenses`：优先选择包含完整 `physicalCameraIds` 且变焦范围最宽的后置 `LOGICAL_MULTI_CAMERA`；基于 `ACTIVE_ARRAY / PIXEL_ARRAY` 比例校正 35mm 等效焦距，过滤非主成像辅助传感器（`MONO` / `NIR`），并在 OEM 隐藏 `physicalCameraIds` 时回退至逻辑镜头焦距表。
  - 新增 `buildAdaptiveFocalStopsPure` 与 `snapOpticalTeleZoomRatio`：支持最多 2 颗物理光学长焦（如 `3× + 5×` / `3× + 10×`），并将物理光学推算倍率（如 Pixel 5× 潜望镜原始 `4.4–4.8×` 或 3× 长焦 `2.7–2.95×`）向上吸附对齐至标准硬件切镜阈值（`2.0× / 3.0× / 3.5× / 4.0× / 5.0× / 10.0×`），解决 Pixel 等机型 UI 显示 5× 但 HAL 停留在 1× 主摄数码裁切的问题。
- **修复原生安卓高画质 JPEG 成片流与底片解码上限（`110d303`）**
  - [Camera2Controller.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/camera/Camera2Controller.kt) 将拍照 JPEG 尺寸上限由 `3264×2448` 提升至 `4200×3200`（解锁 Google Pixel 原生 `4080×3072` 12.5MP 输出，避免退回 2–3MP 小图），预览上限提升至 `1920×1440`。
  - 在多摄设备默认 `AUTO_RAW` 模式下改用纯净 `PREVIEW + JPEG` 会话（恢复 Pixel HDR+、Super Res Zoom 与物理长焦切镜能力；仅显式 `FORCE_RAW` 挂载 `RAW_SENSOR`，且变焦/长焦/超广角拍摄自动绕过 RAW 流）。
  - 移除 `TEMPLATE_STILL_CAPTURE` 中错误关闭 JPEG 管线的 `EDGE_MODE_OFF` 与 `NOISE_REDUCTION_MODE_OFF`，改为显式启用 `NOISE_REDUCTION_MODE_HIGH_QUALITY`、`EDGE_MODE_HIGH_QUALITY`、`COLOR_CORRECTION_ABERRATION_MODE_HIGH_QUALITY` 与 `JPEG_QUALITY = 97`；新增 `onDiagnosticsLog` 实时记录物理摄像头及 API 29+ `ACTIVE_PHYSICAL_ID` 切镜事件。
  - [NegativeStorage.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/data/NegativeStorage.kt) 将底片最大长边解码上限由 `2400px` 提升至 `3200px`；[MainActivity.kt](file:///Users/tusun/Downloads/plata/android/app/src/main/java/com/plata/darkroom/MainActivity.kt) 启动默认焦段锁定至原生 1× 光学主摄。
- **验证门禁与三渠道产物**
  - 新增 [Camera2TelephotoAndQualityTest.kt](file:///Users/tusun/Downloads/plata/android/app/src/test/java/com/plata/darkroom/camera/Camera2TelephotoAndQualityTest.kt) 6 项核心回归单测；Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）各 **113/113 PASS**；`scripts/test_delivery.py` **7/7 PASS**。
  - **Android 收费正式轨 `v2.9.35 (Build 78)`**（Tag `android-v2.9.35-b78`，GitHub `Latest`）：`Ag47-Android-v2.9.35-Build78.apk`（`16,364,921 B`，APK SHA-256 `9a45693689b43ea91fd0ccff739a478860d45a94710318e4b39156624f9cfbf0`，含 8 档 `.agdelta` 增量补丁），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`beb742b305d8ceca...`）+ ECDSA P-256 `Verified OK`；GitHub `Latest` 免费清单保持 `HTTP 404`；官网 `https://ag47.foxlaoy.com/`（Worker `9b98eccf-9e26-4246-9a5d-0b9ee12e2896`）同步切换至 `v2.9.35 Build 78`（0 免费包泄漏，GitHub/Cloudflare 直连 APK 均 `HEAD HTTP 200`）。
  - **Android 免费公测轨 `v2.9.35 (Build 78)`**（Tag `android-free-v2.9.35-b78`，`--latest=false`）：`Ag47-Android-free-v2.9.35-Build78.apk`（`16,364,921 B`，APK SHA-256 `be32b0ffde0b6efb9072674ea9055173e458e47037164a80b1cdcd9b436771ee`，含 10 档 `.agdelta` 增量补丁），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`e7c7bff93d1741c3...`）+ ECDSA P-256 `Verified OK`。
  - **Google Play 封闭测试轨签名 AAB（`alpha` 轨已正式提交）**：升级 `compileSdk = 36` / `targetSdk = 36`（全 64 位 `.so` 16 KB ELF 页对齐 `0x4000` 通过），`Ag47-v2.9.35-b78-play-release.aab`（`15,932,397 B`，SHA-256 `c7661949da0a647d76c87bdc4b83c8357879b6ec160dc298e690122dc4ce4f91`，`jarsigner -verify` 通过，`PAYWALL_ENABLED=false` / `ENABLE_SELF_UPDATER=false` / `ENABLE_LICENSE_CODE=false`）已通过 Google Play Developer API（Edit `16981956346212881202`）以 `status = completed` 提交至 `alpha` 封闭测试轨（`2.9.35 (78) — Closed Testing`，含 `zh-CN` / `en-US` 版本说明，不重置 14 天测试倒计时）。

## [iOS 1.0.1 (Build 69) · Android v2.9.34 (Build 77)] - 2026-12-16（`1e469c6` · Tag `android-v2.9.34-b77` / `android-free-v2.9.34-b77`）

### 修复胶卷陈列柜滚动锁死与选卷交互（补齐 3 处点击装入 + 底部胶卷窗左右轻滑切卷）并更新 App Store 19 语种副标题

- **根治 iOS 胶卷陈列柜与暗房配方箱 ScrollView 滚动锁死（`1e469c6`）**
  - [FilmCatalogSheet.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Views/FilmCatalogSheet.swift) 与 [DarkroomScreenView.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Views/DarkroomScreenView.swift) 将原 `@State` 拖拽变量全面改为自动复位的 `@GestureState`（`activeFilmDrag` / `activeToningDrag`），彻底消除手势被系统/滚动/边缘返回打断时 `.onEnded` 未回调导致 `ScrollView` 永久 `.scrollDisabled(true)` 的死锁 Bug；同时将长按拖拽阈值由 `0.22s` 调整为 `LongPressGesture(minimumDuration: 0.38, maximumDistance: 10)`，确保日常上下滑动零误触、零阻力。
- **补齐 3 处零门槛点击装入入口（iOS & Android 1:1 同步，完整保留长按拖入片仓仪式感）**
  - [FilmCatalogSheet.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Views/FilmCatalogSheet.swift) 与 [FilmCatalogSheet.kt](file:///private/tmp/ag47-beta-b60-b68/android/app/src/main/java/com/plata/darkroom/ui/catalog/FilmCatalogSheet.kt) 同步新增：① 底部 35mm 片仓支持直接点击上膛（显示 `装入胶卷 · <胶卷名>` / `已装入 · <胶卷名>`）；② 胶卷详情卡右侧新增单行排版的红色「装入胶卷」按钮（未解锁 Ag+ 胶卷并排保留香槟金 `🔒 Ag47+` 入口）；③ 「数据」列表每行右侧新增「装入胶卷」快捷按钮。
- **主界面底部胶卷窗左右轻滑切卷 + 竖屏入口复位（iOS & Android 1:1 同步）**
  - [CameraScreenView.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Views/CameraScreenView.swift) 与 [CameraScreen.kt](file:///private/tmp/ag47-beta-b60-b68/android/app/src/main/java/com/plata/darkroom/ui/camera/CameraScreen.kt) 为竖屏及横屏底部 `VintageFilmMemoWindow` 增加左右轻滑快速切换内置胶卷手势（轻点依然打开完整陈列柜）；同步修复 iOS 竖屏点击底部胶卷窗漏复位 `catalogInitialFocus = .film` 导致此前点过滤镜后胶卷抽屉默认折叠的问题。
- **App Store Connect 19 语种副标题更新与双端全渠道发布**
  - App Store `1.0.1`（`AppInfo 362b6634-326a-455f-882a-10b26711c4fc`）19 个区服副标题全部精修同步（简中：`黑白胶片街拍 · 影展装帧分享`；英文：`B&W Street Film & Print Frames`；均 ≤30 字符）。
  - 验证门禁：iOS `PLATATests` **95/95 PASS** + iPhone 16 Pro 模拟器实拍验图通过；Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全量通过；`scripts/test_delivery.py` **7/7 PASS**。
  - **iOS `1.0.1 (Build 69)`**（Build ID `b042c596-d43f-4d4f-91f3-62e4a5408b88`，`Ag47.ipa` `9,818,452 B`，`VALID`）：TestFlight 内部组「PLATA 内部测试」（`IN_BETA_TESTING`）已生效、外部「公测」组已挂载并提交 Beta 审核（`WAITING_FOR_BETA_REVIEW`）；App Store `1.0.1` 已由 Build 68 替换为 Build 69 并重新提交审核（提交单 `50b130a4-e892-4a9b-a4ce-22c3f64d891b`，`WAITING_FOR_REVIEW`，`AFTER_APPROVAL`）；在售 `1.0`（Build 56）保持 `READY_FOR_SALE`。
  - **Android 收费正式轨 `v2.9.34 (Build 77)`**（Tag `android-v2.9.34-b77`，GitHub `Latest`）：`Ag47-Android-v2.9.34-Build77.apk`（`16,364,925 B`，APK SHA-256 `28e77ee5bf35ceace030101dda9a620700cf8e4f7cd9d2c1612ff641dfdcfbdd`，含 9 档 `.agdelta` 增量补丁），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`3dbe26b59a512e24...`）+ ECDSA P-256 `Verified OK`；GitHub `Latest` 免费清单保持 `HTTP 404`；官网 `https://ag47.foxlaoy.com/`（Worker `57b4e75e-8997-4189-9834-f451dee69483`）同步切换至 `v2.9.34 Build 77`（0 免费包泄漏，直连 APK `HEAD HTTP 200`）。
  - **Android 免费公测轨 `v2.9.34 (Build 77)`**（Tag `android-free-v2.9.34-b77`，`--latest=false`）：`Ag47-Android-free-v2.9.34-Build77.apk`（`16,364,925 B`，APK SHA-256 `2a7246f4cbb624ead77151f5084cf9b66c029cdad15a0bbd3e9e2493e6b32a8c`，含 10 档 `.agdelta` 增量补丁），北京 TOS + Cloudflare + GitHub 三源清单逐字节一致（`06fb31ff71bcf3e8...`）+ ECDSA P-256 `Verified OK`。

## [iOS 1.0 (Build 67) · Android v2.9.33 (Build 76)] - 2026-12-16（`f062132` · Tag `android-v2.9.33-b76` / `android-free-v2.9.33-b76`）

### 快拍、暗房预览与连续翻片

- 快拍在底片写入后即可准备下一张。缩略图、音效等工作移出关键路径，Android 在满足条件时直接复用相机的 JPEG。
- 暗房减少重复解码、上传纹理和渲染。连续翻片时，Android 合并过时的切换请求，iOS 预读相邻底片，并修复从小组件打开旧照片时的定位。
- 胶片目录和配方预览按需生成，接触印样复用图片，导出减少启动等待。
- iOS 模拟器 95 项测试、Android 三个构建变体各 107 项单元测试、7 项交付检查、31 项更新代理检查通过。
- iOS Build 67 已通过 TestFlight 外测审核并加入内部测试和公测组。App Store 正式版保持待开发者发布。
- Android 收费版 9 个、免费版 10 个增量补丁逐一还原成功。两条通道的 Build 75 升级补丁均约 4.15 MB，完整安装包各约 16.35 MB。
- 更新代理测试覆盖历史兼容边界和新版本的渠道隔离。发布脚本并发回读北京源文件，校验大小、SHA-256 和分段下载结果后再发布。

## [iOS 1.0 (Build 66) · Android v2.9.32 (Build 75)] - 2026-12-15（`76d7807` · Tag `android-v2.9.32-b75` / `android-free-v2.9.32-b75`）

### QuickSnap 全机型统一 5 档焦段轨（合并 `24/28` 为主摄原生焦段 + 全机型保留 `75mm`）与设置主页精简（独立「诊断与日志 ›」二级页）

- **QuickSnap 全机型统一 5 档经典焦段轨（`54f4f37`，iOS & Android 1:1 同步）**
  - 合并重合度较高的 `24/28` 档位为当前设备后置 1× 主摄原生等效焦段（`20..30mm`，如 `24` 或 `26`），并在**全部机型**统一保留 `75mm` 档位——底部回归统一 5 档 5 钢珠精密滑槽 **`👤 | <主摄原生焦段> · 35 · 50 · 75`**（`qs_focal_groove_3d.png`）。
  - 具备 `56..85mm` 原生 3× 物理长焦的机型（如 Galaxy Z Fold 8 `72mm`、S22 Ultra `70mm`、iPhone 15 Pro `77mm`）直连原生物理长焦；无长焦机型精准合成真实 `75mm` 变焦档位（彻底杜绝静默回落 `50mm`）；老版本已保存的 `28mm` 偏好平滑迁移至主摄原生广角档。
- **设置主页精简与独立「诊断与日志 ›」二级页（`3f0e5ea`，iOS & Android 1:1 同步）**
  - [DiagnosticsAboutSheet.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Views/DiagnosticsAboutSheet.swift) 与 [DiagnosticsSheet.kt](file:///private/tmp/ag47-beta-b60-b68/android/app/src/main/java/com/plata/darkroom/ui/diagnostics/DiagnosticsSheet.kt) 移除设置主页底部大段内嵌启动日志墙、异常自动上报开关及常驻底部导出/上报操作栏，收口为底部单行低调入口 **`诊断与日志 ›`**；点击后进入独立二级页（iOS 独立 Sheet / Android 带返回键二级面板），完整保留异常自动上报开关、近 10 次启动记录、导出记录与一键云端上报。
  - 新增 2 条 UI 文案补齐 19 语种（双端 `plata_l10n_9lang.json` 同步至 `962 phrases / 17,316 translations`）。
- **OTA 发布链路鲁棒性加固（`76d7807`）**
  - [publish_android_ota.sh](file:///private/tmp/ag47-beta-b60-b68/scripts/publish_android_ota.sh) 新增 `tos_cp_with_retry()` 封装（单文件 `75s` 断流超时 + 5 次自动重试），消除北京 TOS 上传单连接 TCP 假死风险。
- **验证门禁与双端发布**
  - iOS `PLATATests` **74/74 PASS** + iPhone 16 Pro 模拟器实拍验图通过（5 档焦段轨 + 设置主页底部 + 独立「诊断与日志」二级页）；Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全量通过；`scripts/test_delivery.py` **7/7 PASS**；商标词扫描 0 命中。
  - **iOS `1.0 (Build 66)`**（Build ID `42854f51-9d7c-4aa7-9271-1c73220d98e9`，`Ag47.ipa` `9,640,742 B`）：TestFlight 内部组（`VALID`）与外部「公测」组（`4dacec6e-b11f-4e73-8fbb-53f759d1d887`，`BETA_APPROVED`）均已生效；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费正式轨 `v2.9.32 (Build 75)`**（Tag `android-v2.9.32-b75`，GitHub `Latest`）：`Ag47-Android-v2.9.32-Build75.apk`（`16,348,541 B`，APK SHA-256 `bf5cbfbcf1ddb20115ce1a5e81dbdb2118c96848e981fa75eb01af4a951aad9b`，含 `b74 → b75` `4.70 MB` 及 `b65–b73 → b75` 8 档增量补丁），北京 TOS + Cloudflare + GitHub 三源逐字节一致（`0fe29923ed841856...`）+ ECDSA P-256 `Verified OK`；GitHub `Latest` 免费清单保持 `HTTP 404`；官网 `https://ag47.foxlaoy.com/`（Worker `44a671fe-e226-4f36-9096-f39c9a79e436`）同步切换至 `v2.9.32 Build 75`（直连 APK `HEAD HTTP 200`）。
  - **Android 免费公测轨 `v2.9.32 (Build 75)`**（Tag `android-free-v2.9.32-b75`，`--latest=false`）：`Ag47-Android-free-v2.9.32-Build75.apk`（`16,348,541 B`，APK SHA-256 `c68fac3505e30a384eb8c2e40b7b1836c669cc588487307ae0a01ff119c19a88`，含 `b64–b74 → b75` 10 档增量补丁），北京 TOS + Cloudflare + GitHub 三源逐字节一致（`b020b56ae8638ce1...`）+ ECDSA P-256 `Verified OK`。

## [iOS 1.0 (Build 65) · Android v2.9.31 (Build 74)] - 2026-12-15（`339e327` · Tag `android-v2.9.31-b74` / `android-free-v2.9.31-b74`）

### Ag47+ 已激活权益视图（香槟黄铜金铭牌）、首次激活胜利音效、双侧金属彩带与上手指引（双端 1:1 同步）

- **修复已激活用户点「查看权益」误显未购付费墙的问题（iOS & Android 1:1 同步）**
  - [Ag47PaywallSheet.kt](file:///private/tmp/ag47-beta-b60-b68/android/app/src/main/java/com/plata/darkroom/ui/components/Ag47PaywallSheet.kt) 与 [DarkroomPaywallSheet.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Views/DarkroomPaywallSheet.swift) 新增已解锁权益态：已激活用户点进「查看权益」彻底隐藏「免费版含 5 张暗房试印」「前往官网永久买断」「继续免费试看」，改为 Ag47 原生 **香槟黄铜金（`#E2C894`）+ 暗房黑曜石** 永久解锁铭牌（Android 展示离线证书 ID 与永久有效），每项功能图标右下角叠加香槟金 `✓` 徽章，底部仅保留「返回拍摄」与「查看证书与授权管理」。
- **首次激活 / 买断成功专属欢迎体验（真实单轨胜利音效 + 金属彩带 + 4 大权益上手指引）**
  - 首次输入激活码成功（Android）或完成买断 / 兑换优惠码（iOS）时，立即触发：
    1. **实录奖杯胜利音效（选定方案 D）**：基于 Mixkit 真实无损单轨（`mixkit_2016_magic_sweep_trophy.mp3`，`2.53s / 44.1kHz 16-bit mono`，零 DSP 合成）接入 [SoundEngine.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Models/SoundEngine.swift)、[HapticEngine.swift](file:///private/tmp/ag47-beta-b60-b68/PLATA/Models/HapticEngine.swift) 与 [PlataAudioHaptics.kt](file:///private/tmp/ag47-beta-b60-b68/android/app/src/main/java/com/plata/darkroom/audio/PlataAudioHaptics.kt) 配套庆贺震动脉冲；
    2. **双侧金属礼炮彩带动画**：左右双角喷射香槟黄铜金、暗红与铂银金属彩带（不遮挡标题，自动遵循系统减弱动态效果）；
    3. **「恭喜！欢迎加入 Ag47+」上手指引**：逐条指引立刻可用的 4 大已解锁能力（胶卷轮/滤镜、无限暗房+M1–M3 记忆档、5 款新画廊装裱+自定义署名、暗房配方分享卡与 7 阶色卡），主按钮「开始创作」直回取景器。
  - 全部 18 条新增 UI 文案已补齐 19 语种（双端 `plata_l10n_9lang.json` 同步至 `960 phrases / 17,280 translations`）。
- **验证门禁与双端发布**
  - iOS `PLATATests` 全绿 + iPhone 16 Pro 模拟器实拍验图通过；Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全量通过；`scripts/test_delivery.py` **7/7 PASS**；商标词扫描 0 命中。
  - **iOS `1.0 (Build 65)`**（Build ID `36b7ab7d-30c4-4a2a-84e7-de1334824c9b`，`Ag47.ipa` `9,618,100 B`）：TestFlight 内部组（`VALID` / `IN_BETA_TESTING`）与外部「公测」组（`BETA_APPROVED`）均已生效；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费正式轨 `v2.9.31 (Build 74)`**（Tag `android-v2.9.31-b74`，GitHub `Latest`）：`Ag47-Android-v2.9.31-Build74.apk`（`16,331,237 B`，APK SHA-256 `1c6ea03b42293b03a8159b8ddf6a81f8c39e8e7c408b866d4e9964468d933483`，含 `b73 → b74` `5.05 MB` 及 `b65–b72 → b74` 7 档增量补丁），北京 TOS + Cloudflare + GitHub 三源一致（`8a2f4a0ea5a441cc...`）+ ECDSA `Verified OK`；GitHub `Latest` 免费清单保持 `HTTP 404`；官网 `https://ag47.foxlaoy.com/`（Worker `62bfc2b3-0262-48f9-bc6c-ab7fe5f058e5`）同步切换至 `v2.9.31 Build 74`。
  - **Android 免费公测轨 `v2.9.31 (Build 74)`**（Tag `android-free-v2.9.31-b74`，`--latest=false`）：`Ag47-Android-free-v2.9.31-Build74.apk`（`16,331,237 B`，APK SHA-256 `1f03acc63d4ed0a546e76ac8b967ad1303fed210d8f9f31df85920c348b9e0b3`，含 `b63–b73 → b74` 10 档增量补丁），北京 TOS + Cloudflare + GitHub 三源一致（`679d5c4da07159c3...`）+ ECDSA `Verified OK`。

## [iOS 1.0 (Build 64) · Android v2.9.30 (Build 73)] - 2026-12-15（`1251dd3` · Tag `android-v2.9.30-b73` / `android-free-v2.9.30-b73`）

### 快拍自适应 `75mm` 长焦档位（修复 `24/28` 吸附重合）、Android 主界面光圈快拍入口与官网直达买断收银台

- **快拍模式自适应 6 档焦段滑轨 + 紧致物理镜头吸附（iOS & Android 1:1 同步）**
  - 当设备后置具备 `> 55mm` 原生物理长焦镜头（如 Galaxy Z Fold 8 `14/24/72mm`、S22 Ultra `13/24/70/230mm`、iPhone 15 Pro `13/24/77mm`、iPhone 16 Pro `13/24/120mm`）时，快拍底部焦段滑轨自动由 5 档扩展为 **6 档（`👤 | 24 · 28 · 35 · 50 · 75`）**，并配用 Blender Cycles 5.1.1 光追重渲的 6 钢珠滑槽资产（`qs_focal_groove_6_3d.png`，`840×156`）；无 `> 55mm` 原生长焦机型继续保持经典 5 档（`👤 | 24 · 28 · 35 · 50`）。
  - 修复旧版 `±6mm` 吸附阈值导致 `24mm` 主摄机型上 `28mm` 档位误吸附回 `24mm (1.0×)` 的重合问题：广角/中焦档（`24 / 28 / 35 / 50`）收紧为 `±2mm` 且唯一最近物理镜头归属；新增 `75` 档优先直连 `56–85mm` 原生物理 3× 长焦（如 Fold 8 `72mm 3×`、S22 Ultra `70mm 3×`、iPhone 15 Pro `77mm 3×`），超出范围时平滑落回最近 `75mm` 焦段。
- **Android 主相机右上角补齐可见「光圈」快拍快捷入口（竖屏 + 横屏/折叠屏双布局）**
  - 在 `CameraScreen.kt` 竖屏与横屏/折叠屏右上角工具栏补齐与 iOS `camera.aperture` 1:1 对齐的 6 叶片光学光圈矢量图标（`QuickSnapApertureIcon`），点击即刻切换快拍模式；左上角 `• Ag47` 徽标同步恢复为与 iOS 一致的「单击进设置与诊断 / 长按弹模式菜单」。
- **官网直装版点击买断 302 直达收银台（Google Play 风味零侵入）**
  - 官网边缘新增 `website/_redirects`（`https://ag47.foxlaoy.com/buy` → **`HTTP/2 302`** 直达 Creem 买断收银台），Android `direct` / `directFree` 付费墙与激活码页购买主入口直指 `/buy`，省去中转落地页且保留自有域名灵活切换能力；`play` 风味编译期 `ENABLE_LICENSE_CODE = false` 维持零侵入。
- **发布脚本鲁棒性加固**
  - `scripts/publish_android_ota.sh` 补强北京 TOS Phase 1 回读 `--http1.1 --retry 5 --retry-delay 2 --retry-all-errors` 及 GitHub Draft 上传 `--clobber` 自动重试，抵御跨境弱网断流。
- **验证门禁与双端发布**
  - iOS `PLATATests` 全绿 + iPhone 16 Pro 模拟器实机视觉验图通过（6 钢珠滑轨对齐）；Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全量通过；`scripts/test_delivery.py` **7/7 PASS**；商标词扫描 0 命中。
  - **iOS `1.0 (Build 64)`**（Build ID `8bea723e-8c39-4cb5-ae31-1903193081c6`，`Ag47.ipa` `9,372,387 B`）：TestFlight 内部组（`VALID` / `IN_BETA_TESTING`）与外部「公测」组（`BETA_APPROVED`）均已生效；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费正式轨 `v2.9.30 (Build 73)`**（Tag `android-v2.9.30-b73`，GitHub `Latest`）：`Ag47-Android-v2.9.30-Build73.apk`（`16,097,681 B`，APK SHA-256 `68c8b9c9c349dea238cb5d5b74cf00e280ad1220fbe5826a9976f54230a4e745`，含 `b72 → b73` `4.53 MB` 及 `b65–b71 → b73` 6 档增量补丁），北京 TOS + Cloudflare + GitHub 三源同步；官网 `https://ag47.foxlaoy.com/` 同步切换至 `v2.9.30 Build 73`。
  - **Android 免费公测轨 `v2.9.30 (Build 73)`**（Tag `android-free-v2.9.30-b73`，`--latest=false`）：`Ag47-Android-free-v2.9.30-Build73.apk`（`16,097,681 B`，APK SHA-256 `ebbf4d0d57fc6b1f3779bce3fed8b150fbef96348648caa98d54d4a9a649a36e`，含 `b62–b72 → b73` 10 档增量补丁），北京 TOS + Cloudflare + GitHub 隔离同步。

## [Android v2.9.29 (Build 72)] - 2026-12-15（`84bbab1` · Tag `android-v2.9.29-b72` / `android-free-v2.9.29-b72`）

### 安卓官网直装版付费墙与激活码页直连官网买断 / 找回激活码（Google Play 风味零侵入）

- **付费墙与激活码页官网购买闭环（严格仅限 `direct` / `directFree`，`play` 风味编译期隔离）**
  - `Ag47PaywallSheet` 红色主按钮升级为「前往官网永久买断 · 获取激活码」（调用系统浏览器直达 `https://ag47.foxlaoy.com/#buy` 自动弹出买断收银台），下方保留「已有激活码？输入激活 / 换绑」与「继续免费试看」。
  - `Ag47LicenseActivationSheet` 新增「前往官网购买激活码（`#buy`）」与「已付款？找回激活码（`#redeem`）」双直达入口；设置页未解锁状态改为高亮「解锁 Ag47+」主入口。
  - 全部 4 条新增 UI 文案已补齐 19 语种（`PLATA/Resources/plata_l10n_9lang.json` 与 `android/app/src/main/assets/plata_l10n_9lang.json` 同步 `943 phrases / 16,974 translations`），`Ag47LicenseTest` 新增官网链接锁定与 Google Play 隔离断言。
- **验证门禁与双轨发布**
  - Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全量通过；`scripts/test_delivery.py` **7/7 PASS**；商标词扫描 0 命中。
  - **Android 收费正式轨 `v2.9.29 (Build 72)`**（Tag `android-v2.9.29-b72`，GitHub `Latest`）：`Ag47-Android-v2.9.29-Build72.apk`（`16,031,129 B`，APK SHA-256 `9e7a530b104200939a08e4d594e4b90496dae2e58e0d88653bd0937ca1761eb8`，含 `b71/b70/b69/b66/b65 → b72` 增量补丁），北京 TOS + Cloudflare + GitHub 三源同步；官网 `https://ag47.foxlaoy.com/`（Worker `60d35780-5efc-47e6-9b5c-06daf9ffd506`）同步切换至 `v2.9.29 Build 72`。
  - **Android 免费公测轨 `v2.9.29 (Build 72)`**（Tag `android-free-v2.9.29-b72`，`--latest=false`）：`Ag47-Android-free-v2.9.29-Build72.apk`（`16,031,129 B`，APK SHA-256 `1c7d2edde88018fa5e895b167ff6739709814d1b27057c8f6832df03193952ee`，含 `b61–b71 → b72` 10 档增量补丁），北京 TOS + Cloudflare + GitHub 隔离同步。

## [iOS 1.0 (Build 63) · Android v2.9.28 (Build 71)] - 2026-12-14（`55dcd28` · Tag `android-v2.9.28-b71` / `android-free-v2.9.28-b71`）

### 快拍模式三层实体快门、曲面玻璃多镀膜光影、M3 螺纹旋钮拆装与原生物理镜头自动路由

- **三层实体快门结构重建与质感升级（Blender Cycles 5.1.1 光追重渲）**
  - 按三层实体工业结构重渲 `qs_shutter_state_a_3d.png`（有小红帽）与 `qs_shutter_state_b_3d.png`（拆帽裸 M3 螺孔）并 1:1 同步至 iOS 与 Android：外层 92 齿直纹滚花快门底座 + 中层抬高 `+8.5pt` 的独立拉丝银色快门钮（完整承接上层实体阴影、消除红光串色）+ 顶层再抬高 `+12.8pt` 的 96 齿冷宝石红凹面阳极氧化铝帽；拆帽后底座与快门钮像素级无缝对齐。
- **曲面玻璃多镀膜光学着色器精调（iOS Metal & Android AGSL 1:1 同步）**
  - 去除原先偏灰的顶部暗罩，重构左上「玫粉 → 珠白 → 淡薄荷绿」曲面弯月反光与右下「暖琥珀金 → 淡玫 → 玉绿」厚玻璃折角微辉光，右上/左下保持 98% 净透，四周仅留极窄镜片入槽细阴影。
- **快拍交互、音效、触觉与后置镜头物理路由升级**
  - **消除 iOS 快拍双重快门声**：快拍抓拍显式传入 `suppressSystemSound: true`（保持日韩合规策略不变），彻底避免原生快门音与自定义机械快门音重叠。
  - **机械计数器回弹归零声效与触觉**：点击右上角机械计数器时触发清脆发条回弹归零音效（真实 WAV 采样，零 DSP 合成）与 `CoreHaptics` 机械复位震动，配合 `120ms` 归零停顿反馈。
  - **多圈 M3 螺纹旋拧拆装快门帽**：拆装行程由 `42pt` 升级至 `260pt`（约 `2.8` 整圈 / `1008°`，支持多指接力续拧），叠加细腻的 M3 螺旋金属摩擦震动（`CoreHaptics` 26ms 连续细纹 + 扭矩脉冲）与拧脱/拧紧落位感及轴向微抬升动画。
  - **后置物理镜头自动匹配**：底部焦段拨盘（`24 / 28 / 35 / 50mm`）优先路由至 `±6mm` 内最接近的真实原生后置物理光学镜头（如 `26mm` 主摄配 `24mm`、`52mm` 2× 长焦配 `50mm`），冷启动自动同步焦段状态。
- **验证门禁全绿（`55dcd28`）**
  - iOS `PLATATests` **74/74 PASS**；Android 三风味单元测试（`DirectDebug` / `DirectFreeDebug` / `PlayDebug`）全量通过；交付回归测试 `scripts/test_delivery.py` **7/7 PASS**；全量 diff 零第三方品牌词命中。
- **双端正式发版与三源同步**
  - **iOS `1.0 (Build 63)`**（Build ID `1f36f691-dab5-4049-96bd-b9f3bed14d09`，`Ag47.ipa` `9,330,600 B`）：已进入 TestFlight 内部测试组「PLATA 内部测试」（`VALID` / `IN_BETA_TESTING`），外部「公测」组提交即刻过审生效（`BETA_APPROVED`）；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费正式轨 `v2.9.28 (Build 71)`**（Tag `android-v2.9.28-b71`，GitHub `Latest`）：`Ag47-Android-v2.9.28-Build71.apk`（`16,029,729 B`，APK SHA-256 `eae791ee04d5c8f8be7ec7bb339a8ee81429ef6e9c566795ec348ef4e1cf173b`，含 `b65/b66/b69/b70 → b71` 4 档增量补丁），北京 TOS `ag47/ota/pro/` + GitHub + Cloudflare 三源同步。
  - **Android 免费内测/公测轨 `v2.9.28 (Build 71)`**（Tag `android-free-v2.9.28-b71`，`--latest=false`）：`Ag47-Android-free-v2.9.28-Build71.apk`（`16,029,729 B`，APK SHA-256 `b9e9cf2b92860395c33286fe95ec7c5a11fda570ca58b7991e89d36aed4e933d`，含 `b60–b64/b66–b70 → b71` 10 档增量补丁），北京 TOS `ag47/ota/latest.json(.sig)` 与 Cloudflare `/ota/android/latest.json` 隔离同步。
  - **官网 `https://ag47.foxlaoy.com/`** 及主干 `scripts/android_public.json` 同步切换至正式收费版 `v2.9.28 Build 71`。

## [iOS 1.0 (Build 62) · Android v2.9.27 (Build 70)] - 2026-12-14（`5784ea1` · Tag `android-v2.9.27-b70` / `android-free-v2.9.27-b70`）

### 快拍模式 `2:3`（横屏 `3:2`）光学取景窗与所见即所得出片、Android 底部焦段滑轨对齐修复

- **快拍模式取景窗与成片比例统一升级为经典 `2:3`（横屏 `3:2`）**
  - Blender Cycles 5.1.1 按精确内窗比例重渲竖幅 `2:3`（`qs_bezel_3d.png`，`790×1186`）与横幅 `3:2`（`qs_bezel_3d_land.png`，`1186×790`）三阶微距露铜边框并落盘 iOS / Android 双端。
  - iOS `EaselFormat` 与 Android `EaselAspectRatio` 新增 `2:3` 画幅，快拍模式预览视窗与实际成片同步切换为 `2:3`（横屏自动 `3:2`），做到所见即所得；同步对齐四边内壁与底部刻字露台坐标。
- **Android 底部焦段滑轨居中对齐与顶部安全留白修复**
  - 移除 `QuickSnapFocalRail` 对超出容器宽度的滑槽图片叠加的重复水平偏移，S22 Ultra 真机实测滑槽中心与 `👤 | 24 · 28 · 35 · 50` 居中误差从 `-16.5px` 收敛至 `±0.5px`；同步补足 `18dp` 顶部防切角安全留白。
- **验证门禁全绿（`5784ea1`）**
  - iOS `PLATATests` **74/74 PASS**；Android 三风味单元测试 + `lintVitalDirectFreeRelease` 全部通过；交付回归测试 `scripts/test_delivery.py` **7/7 PASS**；全量 diff 零第三方品牌词命中。
- **双端正式发版与三源同步**
  - **iOS `1.0 (Build 62)`**（Build ID `131310d3-0849-496f-966a-33ba5813d965`，`Ag47.ipa` `9,294,517 B`）：已进入 TestFlight 内部测试组「PLATA 内部测试」（`VALID` / `IN_BETA_TESTING`），已更新中英文更新日志、过期旧内测 Build 61 并将 Build 62 送入外部「公测」组 Beta 审核（`WAITING_FOR_BETA_REVIEW`）；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费正式轨 `v2.9.27 (Build 70)`**（Tag `android-v2.9.27-b70`，GitHub `Latest`）：`Ag47-Android-v2.9.27-Build70.apk`（`15,998,037 B`，APK SHA-256 `89e5d5be76582d4c3ac193dcc01770ac4e4323279d49639532e8de55b3e27861`，含 `b65/b66/b69 → b70` 3 档增量补丁），北京 TOS `ag47/ota/pro/` + GitHub + Cloudflare 三源同步。
  - **Android 免费内测/公测轨 `v2.9.27 (Build 70)`**（Tag `android-free-v2.9.27-b70`，`--latest=false`）：`Ag47-Android-free-v2.9.27-Build70.apk`（`15,998,037 B`，APK SHA-256 `1c7601b8aabbe33a638c132ba540983ccfd5339d242db57bfdcf94d312bb9aac`，含 `b59–b64/b66–b69 → b70` 10 档增量补丁），北京 TOS `ag47/ota/latest.json(.sig)` 与 Cloudflare `/ota/android/latest.json` 隔离同步。
  - **官网 `https://ag47.foxlaoy.com/`**（Worker `a15e4311-26da-4c8b-94c4-1acfb5e92cce`）及主干 `scripts/android_public.json` 同步切换至正式收费版 `v2.9.27 Build 70`。

## [iOS 1.0 (Build 61) · Android v2.9.26 (Build 69)] - 2026-12-13（`b7a3f8b` · Tag `android-v2.9.26-b69` / `android-free-v2.9.26-b69`）

### 极简快拍模式 v2.0、5 层镀膜光学视窗、8 支银盐胶卷深度风格化与设置模式持久化

- **极简快拍模式 v2.0（QuickSnap v2.0）与 5 层镀膜光学视窗（`7d58868` / `b7a3f8b`）**
  - 快拍工业外壳升级至 Round 5 高精度离线 Cycles 3D CAD 工业渲染资产，统一隐藏顶部状态栏，Android 开启 `LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES` 全画幅沉浸延伸至挖孔区，顶部机身比例自然舒展。
  - A 面标准模式取景框收紧至 `5.5pt` 极细零漏光三层哑光精密金属边框（`rOuter = 11pt`），彻底消除四角边缘渗光；A/B 双面取景窗统一搭载实时 3D 弧面镀膜光学目镜玻璃着色器（`quicksnapOpticalGlassPBR` / `OPTICAL_GLASS_AGSL`），呈现克制的四角弧面镜片反光与内檐微景深。
- **后台设置页拍摄模式持久化切换（`40e04c8`）**
  - iOS 与 Android 后台设置页顶部新增硬件风格双态分段开关（`标准模式` / `快拍模式`），独立持久化记忆（`UserDefaults` / `SharedPreferences`），冷启动直接进入上次选定模式，切回主界面时无缝生效。
- **8 支银盐胶卷全系深度风格化改造（`24ff171`）**
  - 重构全套 8 支黑白胶卷的感光特性曲线、影调肩趾部、微颗粒结构与 7 枚光学滤镜矩阵（全部 56 组胶卷 × 滤镜组合），拉大各卷种视觉辨识度与暗房冲印张力，双端金属管线/GLSL 管线保持数值对齐。
- **验证门禁全绿（`b7a3f8b`）**
  - iOS `PLATATests`（iPhone 16 Pro）**74/74 PASS**；Android 三风味单元测试与编译 `DirectDebug` **92/92** / `DirectFreeDebug` **92/92** / `PlayDebug` **92/92**；交付回归测试 `scripts/test_delivery.py` **7/7 PASS**；全量 diff 零第三方品牌词命中。
- **双端正式发版与三源同步**
  - **iOS `1.0 (Build 61)`**（Build ID `42d98271-494d-491e-a959-4f7288662a3f`，`Ag47.ipa` `8,976,703 B`）：已上传并进入 TestFlight 内部测试组「PLATA 内部测试」（`VALID` / `IN_BETA_TESTING`），同时更新中英文更新日志并提交外部「公测」组 Beta 审核（`WAITING_FOR_BETA_REVIEW`）；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费正式轨 `v2.9.26 (Build 69)`**（Tag `android-v2.9.26-b69`，GitHub `Latest`）：`Ag47-Android-v2.9.26-Build69.apk`（`15,477,801 B`，APK SHA-256 `54fade05a0fdddd25490ca5e49717ebe813a0191eb5fb53f8331065d0e007729`，含 `b65/b66 → b69` 2 档增量补丁），北京 TOS `ag47/ota/pro/` + GitHub + Cloudflare 三源同步。
  - **Android 免费内测/公测轨 `v2.9.26 (Build 69)`**（Tag `android-free-v2.9.26-b69`，`--latest=false`）：`Ag47-Android-free-v2.9.26-Build69.apk`（`15,477,801 B`，APK SHA-256 `685aa5d94cadd454dd8bbc695e177246e2eb965e9a2250d6d207260a41bb37e4`，含 `b57–b64/b66/b67 → b69` 10 档增量补丁），北京 TOS `ag47/ota/latest.json(.sig)` 与 Cloudflare `/ota/android/latest.json` 隔离同步。
  - **官网 `https://ag47.foxlaoy.com/`**（Worker `c3231a30-cc30-44f9-b354-0d8dbad4a1f7`）及主干 `scripts/android_public.json` 同步切换至正式收费版 `v2.9.26 Build 69`。

## [iOS 1.0 (Build 59) · Android v2.9.23 (Build 66)] - 2026-12-13（`4d7588e` / `31e702b` · Tag `android-v2.9.23-b66` / `android-free-v2.9.23-b66`）

### INFRA 400 暗光修复、双轨 OTA 加固与双端内存收口

- **PR #5（`23d3c1f`）｜INFRA 400 暗光高 ISO 边缘闪斑修复**
  - iOS Metal 改为按源纹理真实尺寸计算十字邻域步长，新增 128×96 → 256×192 `2×` 暗边回归；Android 缓存采样 uniform 并以同帧 `texMatrix` 可见子矩形内缩半像素约束 OES UV，防止跨边界采样伪影。
  - 真机实测通过：iPhone XS Max（Apple A12 GPU）`PLATATests` **68/68**（`INFRA 400 2×` 暗绿边均值 `1.459` / 峰值 `5.000/255`，日光叶 `214.137` vs 对照 `85.012/255`）；S22 Ultra（Adreno GLES 3.0）暗场 `1/15s` 与黑柔（BM）竖屏/横屏 0°/90°/270° 无边缘采样伪影。
- **PR #6（`bc8ec60`）｜双轨 OTA 强隔离、原片归档与暗房内存收口**
  - Cloudflare Worker `plata-diagnostics`（Version `88590969-5ed3-4879-9dca-e87bc7155873`）在 `/latest.json` 与 `/ota/android/v/<tag>/...` 不可变入口均执行 Free / Pro 白名单校验，错轨与 `beta-debug` 返回 `502` + `cache-control: no-store`，放行时原样透传上游签名字节；Android 免费端更新器同步拒绝 `beta-debug`。
  - iOS 原片 JPEG 编码移入后台 `.utility` 任务并由 `OriginalSpool` 占位去重，防止反复前后台切换重复归档；Android 暗房仅对确已淘汰且不再被当前底片/样片引用的候选 `Bitmap` 执行回收，S22 Ultra 真机实测快速切底片、取消导入与导入中段竞态零崩溃。
- **双端正式发版与三源同步**
  - **iOS `1.0 (Build 59)`**（Build ID `ec8fc950-7c61-4bc0-a9cc-14e4789589ee`，`Ag47.ipa` `8,200,994 B`）：已上传并进入 TestFlight 内部测试组「PLATA 内部测试」（`VALID` / `IN_BETA_TESTING` / `usesNonExemptEncryption = false`）；App Store 首发 `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
  - **Android 收费轨 `v2.9.23 (Build 66)`**（Tag `android-v2.9.23-b66`，GitHub `Latest`）：`Ag47-Android-v2.9.23-Build66.apk`（`14,585,921 B`，APK SHA-256 `ffe405a956655b9c7b8a8b9e1d7ff82dc60f8f483e019fe8d81776ff5a85af8f`，含 `b65 → b66` `3.90 MB` 增量补丁），北京 TOS `ag47/ota/pro/` + GitHub + Cloudflare 三源同步；S22 Ultra 正式签名包安装冷启动零崩溃。
  - **Android 免费内测轨 `v2.9.23 (Build 66)`**（Tag `android-free-v2.9.23-b66`，`--latest=false`）：`Ag47-Android-free-v2.9.23-Build66.apk`（`14,585,921 B`，APK SHA-256 `be82dfa9ede62cb2e3d2f16a775b245e35e49b7992cfb2347b434111c7c9910e`，含 `b61–b64 → b66` 4 档增量补丁），北京 TOS `ag47/ota/latest.json(.sig)` 与 Cloudflare `/ota/android/latest.json` 隔离同步。
  - **官网 `https://ag47.foxlaoy.com/`**（Worker `9f5ac77c-a666-48e6-9c15-1ffe53dcdcaf`）及主干 `scripts/android_public.json` 同步切换至 `v2.9.23 Build 66`。

## [Android v2.9.22 (Build 65) · 商业化收费版与双轨 OTA 隔离] - 2026-12-12（`e0b24d5` · Tag `android-v2.9.22-b65`）

### 商业化付费正式启用与双轨 OTA 隔离发布

- **Android `v2.9.22 (Build 65)` — 官网 / GitHub `Latest` 切换为正式商业化收费直装版**
  - 直装公开发行风味（`direct`）正式开启 `PAYWALL_ENABLED = true` 与 `OTA_TRACK = "pro"`，启用全部 7 项 Ag47+ 权益付费墙及 `license.foxlaoy.com` Ed25519 离线激活码验证（`Ag47-Android-v2.9.22-Build65.apk`，`14,585,921 B`，APK SHA-256 `2e77ac5c1572f977132966fcc0da26bed12f78f881a0d3f66155714ec755db4e`，证书 SHA-256 `b2dd4da308aab999300f89942b9d0d170732702dfb077ef3d18f7b97fc878b83`）。
  - iOS 端 `1.0 (Build 58)` 已在 TestFlight 默认开启 `StoreManager.paywallEnabled = true`，无需重编；App Store `1.0 (Build 56)` 保持 `PENDING_DEVELOPER_RELEASE` 未触碰。
- **双轨 OTA 硬隔离（收费版永升收费、免费内测版永升免费）**
  - **收费轨（`pro`）**：清单采用独立 `plata-android-pro-latest.json(.sig)` 与签名信道 `"channel": "production-pro"`，通过北京 TOS `ag47/ota/pro/latest.json(.sig)`、Cloudflare `plata-diag.foxlaoy.com/ota/android/pro/latest.json(.sig)` 及 GitHub `Latest` 三源原子同步。
  - **既有免费内测轨（`free`，含已安装 `Build 54–64` 与新增 `directFree` 风味）**：继续锁定北京 TOS `ag47/ota/latest.json(.sig)`（`v2.9.21 Build 64`，`"channel": "production"`）；Cloudflare `/ota/android/latest.json(.sig)`（Worker `f8ae1e22-3019-4c53-9dc4-4d30950c78d2`）改指北京 TOS 免费轨，且 GitHub `Latest` 刻意不含 `plata-android-latest.json`（HTTP 404 Fail-Closed），彻底杜绝老免费用户误升收费版。
  - `PlataAppUpdater` 新增加密签名级 `channel` 校验（`pro` 仅接受 `production-pro`，`free` 拒绝 `production-pro`），`publish_android_ota.sh` 支持 `--track pro|free`。
- **验证与官网同步**
  - Android 单元测试 `direct` **85/85**、`directFree` **85/85**、`play` **85/85**、`lintVitalDirectRelease` 及 `test_delivery.py` **7/7** 全部通过；真机 `SM-S9080` 原地升级安装与冷启动零崩溃。
  - 官网 `https://ag47.foxlaoy.com/` 与 `/support.html`（Worker `095ab27e-eac8-4ca6-b497-85026cfd8c46`）及 `scripts/android_public.json` 同步切换至 `v2.9.22 Build 65`。

## [iOS 1.0 (Build 58) · Android v2.9.21 (Build 64)] - 2026-12-12（`d5c2414` / `6a7489e` · Tag `android-v2.9.21-b64`）

### 双端正式发版与发布验证

- **iOS `1.0 (Build 58)` — TestFlight 内部测试正式上线**
  - 正式 App Store 分发描述文件签发归档（`Ag47.ipa`，`8,194,707 B`，Build ID `634c4ab6-4329-4ce1-a505-5e5b824e2a8b`），App Store Connect 状态 `VALID`、`usesNonExemptEncryption = false`，已自动分发至内部测试组「PLATA 内部测试」（`IN_BETA_TESTING`）并写入中/英测试说明。
  - 原 App Store 首发 `1.0 (Build 56)` 已过审并保持 `PENDING_DEVELOPER_RELEASE` 手动待发状态，未被触碰。
  - 单元测试 `PLATATests` **66/66 全部通过**，模拟器冷启动无崩溃。
- **Android `v2.9.21 (Build 64)` — 公开生产 OTA 三源原子发布**
  - 正式签名包：`Ag47-Android-v2.9.21-Build64.apk`（`14,585,921 B`，`CN=Ag47 Release`，APK Signature v2+v3，非 debuggable），APK SHA-256 `af13d856acec1d82c8385d348bb36735bc7897aea4cb3612dbb310e3dd2ce4f2`，证书 SHA-256 `b2dd4da308aab999300f89942b9d0d170732702dfb077ef3d18f7b97fc878b83`。
  - 生成并发布 `b54–b62 → b64` 共 **9 档字节级增量补丁**（约 `4.28–4.32 MB`，省流 `68.9%–69.3%`；已彻底清理未发布的旧草稿 `android-v2.9.20-b63`），离线重建 `b62 → b64` 逐字节 SHA-256 完全一致。
  - 火山引擎北京 TOS（`foxlaoy-public-ota/ag47/ota/`）+ GitHub Releases + Cloudflare 加速代理三源清单与 ECDSA P-256 签名逐字节一致（`Verified OK`），全量 APK 与 9 档增量均通过 HTTP `200`/`206` 实测。
  - 单元测试 Direct **84/84**、Play **84/84**、`lintVitalDirectRelease` 全部通过；Android 真机（`SM-S9080`）实测 `Build 62 → Build 64` 原地覆盖升级（`adb install -r`）与冷启动（`1889ms`）零崩溃。
- **官网 `https://ag47.foxlaoy.com/` 商业化与下载同步上线（Worker `35af6095-3402-4805-b8ba-82d3b50524f7`）**
  - 收银台统一收敛为单一早鸟买断 CTA（`$9.99`）并支持 Creem 优惠码直通，完善 19 语种本地化与地球仪语言切换入口。
  - 首页与 `/support.html` 同步更新至 `v2.9.21 Build 64 / 14.6 MB`、Cloudflare 加速直链与精确 SHA-256 校验指纹，同步更新主干 `scripts/android_public.json`（`test_delivery.py` 7/7 通过）。

### 核心功能与稳定性修复（PR #4 · `d5c2414` & 装裱共享管道 · `a28e15e`）

- **连拍顺序与底片库索引保护**
  - 连拍时按快门时间顺序提交预览与底片，减少较早回调覆盖新照片；写入底片库与胶卷前校验活态索引，遇到冲突时完整保留原文件并保护损坏胶卷。
  - 加固 Android 暂存租约（staging leases）与崩溃恢复边界，保持最新编辑选中态。
- **「保留彩色原片」全链路独立兜底**
  - 开启「保留彩色原片」后，iOS 在黑白成片渲染或相册写入失败时仍独立尝试保留彩色原片，并限制待处理原片队列上限防内存飙升。
  - Android 统一相册写入路径，优先归档 DNG 并自动清理临时文件，DNG 不可用或失败时自动兜底保存相机 JPEG。
- **长卷联系表分页断点续存与缺图显式报错**
  - 长卷联系表按每页最多 36 张导出；同一存卷会话内重试时自动跳过已保存且未改动的页面，缺图时明确提示失败，并推迟冲印完成标记直至底片可读。
- **装裱出图与配方卡共享幂等缓存（iOS + Android）**
  - 统一双端装裱室曝光与分享流水线（`PrintExportIdempotencyCache` + `PrintExportSignatureBuilder`），原子发布缓存文件，精准区分「缓存分享」与「配方卡补存/重试」，消除保存后立即分享或补存配方卡重复写入相册及重复计次问题。
  - 已落盘底片在等待系统相册回调前即先计入有效底片，避免漏计或双计。
- **19 语种全集对齐、离线回归与发布门禁**
  - 补全 43 条遗漏多语种词条，以类型化映射表替换深层嵌套语言分支并清理已废弃未引用原生控件。
  - 将本机设备授权数据排除出系统备份，补充离线回归测试、发布身份/下载页快照校验脚本（`sync_download_page.py` / `test_delivery.py`）。

### 审查闭环与全端稳定性加固（PR #2 · `6bdd647`，关闭 #1 / #3）

- **Android 逐帧彩色原片兜底与 RAW 状态解耦（P0-1）**
  - `Camera2Controller` 新增受 `rawSyncLock` 保护的每帧归档计划 FIFO 队列与不可变 `RawWriteSnapshot.saveDngToGallery` 快照，消除快门后切换开关的跨线程竞态。
  - 关闭「保留彩色原片」时跳过 RAW 评估，避免前置/副摄误弹 RAW 降级横幅及额外 RAW 开销；开启但当前帧未挂载 RAW 通道（副摄/前置、`PROCESSED` 模式、夜拍高 ISO、连拍/温控/高速档降级）时 100% 兜底保存彩色原片 JPEG，挂载 RAW 通道时仅保存 DNG 避免双存。
- **iOS 伴生原片串行归档与后台保活（P0-2）**
  - 新增 `CompanionArchiveSerialQueue` 串行限流器与 Swift 6 并发安全幂等 `BackgroundTaskToken`，确保连拍时同一时刻最多仅编码/落盘 1 张伴生 DNG 或全彩原片（防 JetSam OOM），并在锁屏/切后台时保活完成相册写入。
- **iOS 桌面小组件解码离主线程与 19 语种对齐（P0-3）**
  - 将画廊小组件缩略图解码移出主线程，并同步补全 19 语种画廊描述本地化。
- **iOS 评价弹窗里程碑留存（P1-1）**
  - 修复 Super-Snap 胶卷冲印完成后视图切换导致评分提示里程碑丢失的问题（`StoreReviewPolicyTests` 7/7 通过）。
- **双端 19 语种评分与优惠码兑换词条补齐（P1-2）**
  - iOS 与 Android 词典同步补齐「去 App Store 评个分」「兑换优惠码」全部 19 语种翻译，消除 10 个语种回退英文的问题。
- **官网版本号对齐与领码脚本加固（P1-3）**
  - `website/app.js` 补全 `#redeem` 订单领码超时容错、DOM 安全与剪贴板回退修复。
- **iOS 内购推广意图防重入与装裱分享存图去重（P2-1）**
  - `StoreManager.listenForPromotedPurchaseIntents()` 增加 `!isPurchasing` 互斥防护与诊断日志，防止并发重复拉起支付面板。

---

## [v2.9.19 (Build 62)] - 2026-12-12（Android OTA `16e8b21` · Tag `android-v2.9.19-b62`）

- **火山引擎北京 TOS + GitHub Releases 双源原子发布**：
  - 新建华北2（北京）公网共享桶 `foxlaoy-public-ota`（`STANDARD` / 单 AZ / 按量付费，0 资源包购买）与最小权限发布账号 `foxlaoy-ota-publisher`（策略禁止删桶）。
  - `latest.json(.sig)` 与 `b54–b61 → b62` 八档 `.agdelta` 增量补丁接入北京 TOS 直连（两阶段不可变校验后原子切流，三源清单与签名 SHA-256 逐字节一致）；因火山引擎 TOS 默认域名禁止直出 `.apk`（`HTTP 400 ApkDownloadForbidden`，需 ICP 备案自定义域名 CNAME），全量 APK 走 Cloudflare + GitHub 多源兜底。
- **单流 HTTP 206 断点续传升级（实测提速 20–26 倍）**：
  - 应用内更新下载全面升级为 128 KB 缓冲单流 HTTP `206` 断点续传，跨线路共用 `.part` 断点文件，彻底消除旧版 512 KB 并发小分片触发的 CDN 冷回源放大（全量 14.61 MB APK 实测由约 `95 KB/s` 提升至 `1.90–2.51 MB/s`，耗时 `5.8–7.7 s`）。
  - 正式签名 APK：`14,612,521 B`，SHA-256 `f60785169c06989141ae56310da805a5df76e0c43c53c51e404220f4222c8081`，ECDSA P-256 清单自检 `Verified OK`。
- **多 App 公共基础设施规范沉淀**：将该共享桶接入规范固化至全局长期记忆与自动技能 `foxlaoy-tos-ota`，供后续各 App 按 `<app_slug>/` 前缀直接复用。

---

## [v2.9.18 (Build 61)] - 2026-12-11（iOS + Android `0cf6858` / `44adf0e`）

- **装裱室/配方卡分享自动存相册**：点击系统分享时自动将最终出图版本同步保存至系统相册。
- **设置页新增「保留彩色原片」开关**：覆盖全 19 语种；关闭时仅保存黑白成片且不影响暗房底片库，开启时按机型能力自动归档 DNG 或彩色原片。
- **官网 Ag47+ 商业化与合规页上线（`07e0b94`）**：集成 Creem.io 正式收银台、`#redeem` 订单领码找回以及服务条款、退款政策页面。
