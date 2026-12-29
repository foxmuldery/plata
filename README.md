# Ag47 — 精密黑白银盐相机与独立机械暗房 (iOS 17+ / Android)

原生 **Swift 6 + SwiftUI + AVFoundation + Metal + CoreHaptics + StoreKit 2**（iOS）与 **Kotlin + Jetpack Compose + Camera2 + OpenGL ES**（Android）打造的黑白模拟摄影与独立机械银盐暗房 App。

## 核心架构
- **A 面 · 精密黑白快拍相机 (`CameraScreenView.swift` / `CameraScreen.kt`)**：
  - 德系古典精密工业设计（哑光炭黑阳极氧化铝 + 拉丝银滚花 + 唯一红点快门）。
  - 8 卷经典黑白银盐胶卷（3 卷永久免费：`MONO 125`、`HI-CON 400`、`STREET 400`；5 卷 `Ag47+`：`INSTANT 600`、`FROST 100`、`CINE 250`、`GRIT 3200`、`INFRA 400`）。
  - 7 档光学玻璃滤镜（`UV` 裸镜 + 6 片光学色镜：`Y2`、`O2`、`G11` 免费；`R25`、`BM 1/4`、`ST 4` `Ag47+`）。
  - 兼容 iOS 机型与镜头支持 `CIRAWFilter` 零锐化解码（sRGB 8-bit 中间图送入 16-bit 浮点 Metal 暗房管线）；Android 暗房使用 JPEG 工作图，兼容旗舰机（>6 GB RAM）可在强制 RAW 模式下另存原始 DNG。
- **B 面 · 独立机械暗房与装裱室 (`DarkroomScreenView.swift` / `PrintRoomScreen.kt`)**：
  - 高光 / 低光 / 反差 / 颗粒四项机械精调 + 3 档相纸调色（纯银 / 硒调 / 暖调）。
  - 7 款画廊装裱（满幅与画廊白卡永久免费）、`Ag47-R2` 无二维码光学条配方卡（向下兼容旧版 QR 导入）与 `R1–R3` 快捷调色卡槽。
  - 双端成片导出均为高质量 8-bit JPEG（不含 16-bit TIFF / HEIC 导出）。
- **商业模式 (`StoreManager.swift` & `Plata.storekit`)**：
  - A 面基础 3 卷胶卷、4 档滤镜（`UV/Y2/O2/G11`）、满幅无水印与画廊白卡、以及好友配方导入**永久免费**；
  - 暗房赠送 **5 次完整试印导出**，之后一次性买断永久解锁 **`Ag47+`（`com.plata.darkroom.ag47plus`，零订阅）**。

## 生成 Xcode 工程并运行
```bash
xcodegen generate
open PLATA.xcodeproj
```
在 Xcode 中将 `PLATA/Resources/Plata.storekit` 挂入 Scheme 的 StoreKit Configuration 即可本地测试完整买断流程。
