# Ag47 更新日志

> 记录 Ag47（iOS / Android / 官网）已合入主干（`main`）及正式发版的核心功能与稳定性修复。

## [Unreleased] - 2026-12-12

### iOS 1.0 (58) · Android 2.9.21 (64) 候选更新

- 连拍时按快门顺序处理预览和底片，减少较早的回调覆盖新照片的情况。存卷前核对索引，遇到冲突时保留原文件。
- 开启「保留彩色原片」后，iOS 在黑白成片渲染或写入失败时也会尝试保留原片。Android 优先归档 DNG，失败时尝试相机 JPEG。
- 长卷按每页最多 36 张导出。同一存卷会话内重试会跳过已保存且未修改的页面，缺图时明确提示失败。
- 修正成片缓存命中条件，减少保存后立即分享或补存配方卡时重复写入相册的情况。
- 同步 19 种语言的提示，补充离线回归测试、更新清单校验和发布前检查。

### 审查闭环与全端稳定性加固（PR #2 · `6bdd647`，关闭 #1 / #3）

- **Android 逐帧彩色原片兜底与 RAW 状态解耦（P0-1）**
  - `Camera2Controller` 新增受 `rawSyncLock` 保护的每帧归档计划 FIFO 队列与不可变 `RawWriteSnapshot.saveDngToGallery` 快照，消除快门后切换开关的跨线程竞态。
  - 关闭「保留彩色原片」时跳过 RAW 评估，避免前置/副摄误弹 RAW 降级横幅及额外 RAW 开销；开启但当前帧未挂载 RAW 通道（副摄/前置、`PROCESSED` 模式、夜拍高 ISO、连拍/温控/高速档降级）时 100% 兜底保存彩色原片 JPEG，挂载 RAW 通道时仅保存 DNG 避免双存。
  - 新增单元测试 `p01PerShotColorArchivePlanCoversRawAndFallbackMatrix`（Android 71/71 全通过）。
- **iOS 伴生原片串行归档与后台保活（P0-2）**
  - 新增 `CompanionArchiveSerialQueue` 串行限流器与 Swift 6 并发安全幂等 `BackgroundTaskToken`，确保连拍时同一时刻最多仅编码/落盘 1 张伴生 DNG 或全彩原片（防 JetSam OOM），并在锁屏/切后台时保活完成相册写入。
  - 统一 `saveToPhotoLibrary` 的主通道与 fallback 路径均接入伴生原片归档，新增并发顺序单测 `testP02CompanionArchiveSerialQueueEnforcesSingleInFlightFIFO`。
- **iOS 桌面小组件解码离主线程与 19 语种对齐（P0-3）**
  - 将画廊小组件缩略图解码移出主线程，并同步补全 19 语种画廊描述本地化。
- **iOS 评价弹窗里程碑留存（P1-1）**
  - 修复 Super-Snap 胶卷冲印完成后视图切换导致评分提示里程碑丢失的问题，补充回归测试（`StoreReviewPolicyTests` 7/7 通过）。
- **双端 19 语种评分与优惠码兑换词条补齐（P1-2）**
  - iOS 与 Android 词典同步补齐「去 App Store 评个分」「兑换优惠码」全部 19 语种翻译；`DiagnosticsAboutSheet` 与 `DarkroomPaywallSheet` 统一接入词典，消除 10 个语种回退英文的问题。
- **官网版本号对齐与领码脚本加固（P1-3）**
  - `website/index.html` 对齐 `Ag47 v2.9.18` / `v2.9.18 Build 61`，脚本缓存升级为 `app.js?v=3`；`website/app.js` 补全 `#redeem` 订单领码容错与剪贴板回退修复。
- **iOS 内购推广意图防重入与装裱分享存图去重（P2-1）**
  - `StoreManager.listenForPromotedPurchaseIntents()` 增加 `!isPurchasing` 互斥防护与诊断日志，防止并发重复拉起支付面板。
  - `DarkroomScreenView` 增加基于源底片标识、胶卷、滤镜、画幅、暗房参数、裁剪与展签配置的幂等签名判重，避免对同一成片多次打开分享面板重复写入相册。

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
