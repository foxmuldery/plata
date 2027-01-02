# Ag47 模块快审与封版终审

## 先选范围

在仓库根目录运行。脚本使用本机 Python 3、已安装的 SDK 和离线依赖。可以在其他目录用脚本绝对路径启动。

```bash
./scripts/verify_module.sh --plan               # 只列文件、模块和平台
./scripts/verify_module.sh                      # 暂存区 + 未暂存 + 非忽略的新文件
./scripts/verify_module.sh --base HEAD~1 --plan # 再包含基线与 HEAD 的共同祖先以来的提交
./scripts/verify_module.sh --base HEAD~1        # 上例的实际检查
./scripts/verify_module.sh M1                   # 指定模块，覆盖它的两个平台
./scripts/verify_module.sh M6 M7                # 多选，不启动 iOS
./scripts/verify_module.sh M3 --fresh           # 不复用重型样本
./scripts/verify_module.sh --all --plan         # 只确认终审路由
./scripts/verify_module.sh --all                # 真正封版时使用
```

用实际分叉点或上一次验收的本地引用替换示例中的 `HEAD~1`。默认不猜上游，不联网。无业务差异只做静态检查，不能拿空 diff 验收已提交的改动。分开读取暂存和工作树，删除取旧路径，改名取新旧两端，文件名用 NUL 分隔。多模块取并集，同一平台的选择器合并。手动指定用于局部复核，完整快审仍需覆盖所有命中项。显式 M0、任一 M0 路径或 `--all` 优先于手动选择。脚本检查当前工作树，若暂存与本地内容不同，封版前须让候选内容与待提交内容一致。

## 模块地图

审查模块不改变编译边界。下表为增量构建、有依赖缓存的单审目标，包含反例和冒烟时间，非承诺值。路径从仓库根开始，花括号列举备选，`**` 表示子树。缩写 `P=PLATA`，`R=PLATA/Resources`，`V=PLATA/Views`，`B=PLATA/Models`，`S=android/app/src`，`A=android/app/src/main/java/com/plata/darkroom`，`T=android/app/src/test/java/com/plata/darkroom`，`D=android/app/src/main`。测试列中的 E、W、K 分别指 PlataEngineTests、Ag47EcosystemTests、PlataSensitometryTest 的相关方法。实际过滤器见 [路由表](../scripts/module_review.py) 的 KT、ENGINE 和 EXTRA。

|模块|白话职责|生产路径 Glob|关联测试|目标|
|---|---|---|---|---|
|M0 公共底座|决定数据怎么保存、应用怎么启动、全局路由、语言和包怎么构建。任何一项变化都全审|见下方清单，未分类路径也到此处|全量 PLATATests、三个 Android 变体、离线门禁、Release 及人工签收|全量，不套 8 分钟上限|
|M1 拍摄|相机生命周期、快门、快拍、连拍、取景器、声音和触感|`P/Engine/{CameraSessionManager.swift,QuickSnapHardwareShaders.metal,PlataObjCExceptionGuard.h,PlataObjCExceptionGuard.m}`，`B/{HapticEngine,HorizonLevelMonitor,SoundEngine}.swift`，`V/{CameraScreenView,QuickSnapScreenView,SuperSnapScreenView,OpticalCoatedViewfinderOverlay}.swift`，`R/{Sounds/**,Assets.xcassets/qs_*/**}`，`A/{camera,audio,ui/camera}/**`，`A/{ui/components/MechanicalControls,ui/supersnap/SuperSnapScreen,model/CameraMemory}.kt`，`D/res/raw/**`|E 快门、曝光、对焦、旋转，ObjC guard，W 相机缩图，camera、audio、QuickSnapTest、CameraMemoryTest、VernierDragMathTest、K 连拍|3～6 分钟|
|M2 底片库|选片、缩图、替换删除、接触印样、恢复入口|`V/ContactSheetView.swift`，`A/{data/SampleNegativeGenerator,ui/supersnap/ContactSheetScreen}.kt`|E 底片索引、并发写入与缩图，W 选片，NegativeRecoveryTest、NegativeStorageDeleteTest、ContactSheet{Export,Sampling}Test、K A10|2～5 分钟|
|M3 暗房与渲染|显影、光谱、裁切校正、打印和导出|`P/Engine/{MonochromeEngine.swift,MonochromeShaders.metal}`，`V/{DarkroomScreenView,DarkroomStudioRedesignComponents,ProCalibrationLabSheet}.swift`，`R/SpectralLUTs/**`，`A/{gl,ui/darkroom,ui/print}/**`，`A/{ui/components/DarkroomStudioRedesignComponents,ui/diagnostics/ProCalibrationLabSheet,ui/diagnostics/RawPipelineGuideSheet,data/GalleryWriter,model/PrintExportIdempotencyCache}.kt`，`D/assets/spectral_luts/**`，`scripts/bake_spectral_luts.py`|E 成像、Metal、构图和导出，gl、PrintExportIdempotencyCacheTest、K 显影与裁切，双端 LUT 比对|4～8 分钟|
|M4 胶片与配方|选胶片、分享卡、导入、OCR 纠错|`B/RecipeShareCodec.swift`，`V/{FilmBoxArtView,FilmCatalogSheet,RecipeShareAndImportSheets}.swift`，`R/Assets.xcassets/{film_*,filter_*}/**`，`A/ui/catalog/**`，`A/{data/RecipeShareCodec,ui/components/FilmBoxArtView}.kt`，`D/res/drawable-nodpi/film_*`，`scripts/build_film_box_assets.py`|E 配方卡、W 目录缩图、双端 Ag47R2RecipeCodecTest(s)、K 配方兼容|3～8 分钟|
|M5 应用服务|授权、付费提示、评价、诊断和小组件入口|`B/{AppReviewPrompter,StoreReviewPolicy,StoreManager,LaunchDiagnosticsLogger}.swift`，`V/{DarkroomPaywallSheet,DiagnosticsAboutSheet}.swift`，`P/SharedEcosystem/{Ag47GalleryFrameWidget,Ag47WidgetL10n,Ag47AppIntents}.swift`，`Ag47WidgetsExtension/{Ag47WidgetsBundle,Ag47ControlWidgets}.swift`，`A/{license,review}/**`，`A/{ui/components/Ag47LicenseActivationSheet,ui/components/Ag47PaywallSheet,ui/diagnostics/DiagnosticsSheet,data/LaunchDiagnosticsLogger}.kt`，`S/{direct,play}/java/com/plata/darkroom/review/**`|双端 StoreReviewPolicyTest(s)、Ag47LicenseTest、E/K 诊断、W 路由与语言|2～5 分钟|
|M6 Android 更新|渠道、差分包、下载恢复和版本回退|`A/updater/**`，`A/HkRoute.kt`，`scripts/apk_delta.py`|PlataUpdaterDeltaTest、K.chinaDirectOtaCandidatesPrioritizeCustomDomain、DeliveryTests.test_draft_assets|2～4 分钟|
|M7 网站与服务端|官网、下载页、预览包、诊断和分发 Worker|`website/**`，`preview/**`，`{,docs/}{index.html,naming.html,.nojekyll}`，`docs/*.{html,js,css}`，`cloudflare/{ag47-website,plata-diagnostics}/src/**`，`scripts/{check_worker.mjs,test_delivery.py,pack_previews.py,sync_download_page.py,android_public.json}`|Node 语法、check_worker.mjs 内存库与模拟请求、DeliveryTests.test_public_download_page、六个离线预览入口|2～4 分钟|

### M0 与测试归属

- iOS 底座包括 `P/App/**`、`B/{FilmStock,NegativeVault,SuperSnapModels,Ag47EcosystemBridge,PlataL10n}.swift`、`P/SharedEcosystem/Ag47EcosystemModels.swift`、`V/PlataDesignTokens.swift`、`P/PLATA-Bridging-Header.h`、`R/{*.plist,*.xcprivacy,*.entitlements,*.storekit,*.lproj/**,plata_l10n_9lang.json}`、`PLATA.xcodeproj/**`、`project.yml`。
- Android 底座包括 `A/{MainActivity,model/PlataModels,model/SuperSnapModels,model/PlataL10n,data/NegativeStorage,data/RecipeRepository,data/SuperSnapRollStore,ui/components/PlataDesignTokens,ui/theme/PlataTheme}.kt`、`D/assets/plata_l10n_9lang.json`、`D/res/{values*,xml}/**`、`S/*/AndroidManifest.xml`、`android/{gradle.properties,*.gradle.kts,app/*.gradle.kts,app/proguard-rules.pro,app/libs/**}`。
- `**/*.sql`、`**/migrations/**`、隐私与授权清单、`cloudflare/*/wrangler.jsonc`、`scripts/{check_offline.sh,build_l10n_bundle.py,publish_android_ota.sh,pull_diagnostics.sh,sync_asc_*.py,sync_profiles_and_upload.py}` 以及所有未分类路径统一全审。即使升级也不执行发布脚本。
- 修改共享测试文件 `PLATATests/{PlataEngineTests,Ag47EcosystemTests}.swift` 或 `T/PlataSensitometryTest.kt` 时走 M0。独立测试文件按上表同名类归属。Android 的 `T/{camera,audio}/**`、`T/gl/**`、`T/{license,review}/**` 分别归 M1、M3、M5。其余新测试未匹配前保守全审。
- `AGENTS.md`、`README.md`、`android/README.md`、`CHANGELOG.md`、`docs/**/*.md` 只走静态检查。新入口 `scripts/{verify_module.sh,module_review.py,test_module_review.py}` 有独立的路由反例测试，不会覆盖或降级同时出现的 M0。

## 第一档 · 模块快审

1. 先看计划。自动模式只测受影响平台，跨端脚本按对应双端检查。Android 平时用 DirectDebug，M5 共享实现加 PlayDebug，单独 Play 文件只测 Play。无 Gradle Wrapper 时设置 `GRADLE` 为本地可执行文件，或使用 PATH、已缓存的 Gradle 8.14。iOS 使用 `AG47_QA_SIMULATOR_ID` 指定专用空白模拟器 UUID。不要指向日常使用的设备。依赖或样本缺失就报告阻塞。
2. 静态差异检查、改动脚本语法、Swift 解析、XCTest 的 `-only-testing`、Gradle 的 `--tests` 或网页离线检查。Gradle 仅强制所选测试任务重跑，编译增量复用。过滤结果为空或跳过均不可通过。原生仍共用工程，首次编译可能超过目标。禁止借超时删测试。
3. **每次至少一条新反例**。按差异设计，写下触发条件、预期、实际和证据。可用临时合成数据、现有测试入口或隔离 QA 手动复现，不将已有绿灯当成新反例。例如 M2 在缩图解码中途同路径换图后删除，M6 在续传时切换渠道并收到旧版本标识。涉及新增重型反例必须跑实机或真实引擎并保留单独证据。
4. **整次最多两个冒烟场景**。按风险选，例如 M1 快拍触顶再返回，M2/M3 选片进暗房后中断返回，M4 遮挡识别条再导入，M5 评价取消，M6 本机 HTTP 206 续传，M7 窄屏打开下载页。纯逻辑无界面影响可为零，注明原因。仓库无独立 UI 自动化目标，脚本不会声称已人工点过。
5. 自动退出 0 只说明命令通过。反例和适用的冒烟也通过才可记模块 PASS。失败时保留命令、退出码和失败用例，修复后只复验涉及的模块。多模块改动要完整覆盖，不得只报其中一个。

### 重型历史样本

历史记录见 [CHANGELOG](../CHANGELOG.md) 的 Build 79、101。iOS 全套曾耗 120.21 和 106.33 秒，Android 曾三变体各跑 183 条。原 [离线门禁](../scripts/check_offline.sh) 每次检查词典、交付流程、网站、Worker、重新烘焙光谱表和 Swift 全量解析。其 Android 选项再编两个 Debug 包，iOS 选项使用临时 DerivedData。Vision 遮挡识别、旋转压缩、Metal 多胶片输出和小组件整张样张都不适合陪跑普通文案改动。没有逐项计时的地方不声称加速倍数。

只在本机忽略目录 `build/module-review/` 保存基准。M3 先在临时目录真实烘焙，后续比较两端每个 LUT 二进制和 JSON 字节。Metal 记录实测 R25、UV、G11 亮度次序，Android R2 核对 3/3 OCR 和 3/3 JPEG 的摘要。iOS R2 原用例只输出断言记录，复用的是对应 XCTest 结果，不能据此宣称做了像素或 OCR 文本复比。每次仍执行所选轻量断言。基准键包含相关底层源码、测试、输入、工具环境的 SHA-256，输出校验损坏、首次、依赖变更或 `--fresh` 时重新运行对应真引擎。禁止手填通过记录。

按原测试的最小独立单元复用，单独新增的反例单独实跑。两端 R2 都把三张图写在同一个方法里，改其中一张会重跑该组三图；没有改测试源码将其拆开。只认测试内指定的三个专用 QA 图。缺失时阻塞，防止 Android 提前返回或 iOS 跳过。历史复比目标秒级，编译、启动和新样本另计。终审禁止用历史记录替代实跑。

## 第二档 · 封版终审

快审通过后，在合并主干或打包提审前对同一候选只做一次。M0 直接升级，这次全审可计入该候选封版，前提是后续没有再变更。保留候选 SHA、未提交差异、构建环境和原始结果。原门禁任何失败均停止，不通过重写词典或降低阈值放行。

- 自动部分先原样执行 `bash scripts/check_offline.sh`。再做 iOS 通用模拟器 build-for-testing、无过滤 PLATATests、无签名真机 Release 构建，校验包内 Info、PrivacyInfo 与语言包。Android 全跑 Direct、DirectFree、Play 的 Debug 单测，保留 Direct 和 Play Debug 编译，增加三种 Release APK 和 Play Release AAB。检验归档完整性、清单、词典并报告大小。Direct Release 沿用既有公钥前置条件。脚本去除签名变量，不提取凭据，不发包。
- 使用干净 QA 环境。原版 R2 测试写固定的 `scratch/ag47_r2_renders/ios`，小组件写 `/tmp/ag47_v11_final_4widgets_qa.png`。已有输出先由验收人归档，脚本拒绝覆盖。不从真实用户设备、正式相册或生产库取样。
- 历史兼容必须保留全套中的旧格式解码、索引损坏恢复、写入失败、旧配方、旧评价历史和跨渠道防回退测试。另用旧版生成的合成底片库、配方及偏好，在隔离设备做覆盖升级与二次启动，逐项核对数量、顺序、原片、导出和权益。记录旧版、候选、平台及结果。
- 人工核对 19 语种界面及更新说明、隐私清单与实际权限、包体相对上版变化、签名候选的安装升级、完整关键流程、真机 Release 交互和 120 Hz 帧表现。保留原有独立验收、截图及各渠道发布前检查。缺任一项不得合并或提审。本工具不运行商店、上传、签名或线上操作。
- 终审任何失败按原失败返回。仅当出现 `AUTOMATION COMPLETE. PENDING` 且退出 2，才表示自动部分完成、人工证据待签；其他非零状态均不可放行。人工签收写入本次验收记录，不重复跑同一候选，也不把脚本当作发版授权。

## 单模块只读快审口令 · 模式 B

```text
只验不改 Ag47。基线 <ref>，候选 <SHA/工作树>，模块 <Mx>，本次修复 <预期>。
先读 docs/MODULE_REVIEW_MAP.md，再运行 ./scripts/verify_module.sh --base <ref> --plan。
核对新旧文件、暂存和未跟踪项。发现 M0 就报告升级，不能以手选覆盖；其他命中模块列为待独立复核。
确认仅本模块后执行同一命令去掉 --plan。使用隔离 QA 数据，只写测试临时产物。
围绕本次差异设计一条没跑过的新反例并实测。重型新样本必须跑真引擎。只选 0～2 个相关冒烟场景。
报告基线、文件和行号、命令、实际用例数、耗时、退出码、基准复用与真跑范围、新反例的预期与实际、未测项。
结论只给 PASS、FAIL 或 BLOCKED。证据不足不得判通过。不得改源码、工程、线上配置、提交、合并、推送或发布。
```
