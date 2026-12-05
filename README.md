# PLATA（银室）— 精密黑白相机与古典机械银盐暗房 (iOS 17+)

原生 **Swift 6 + SwiftUI + AVFoundation + Metal + CoreHaptics + StoreKit 2** 打造的纯黑白模拟摄影与独立机械银盐暗房 App。

## 核心架构
- **A 面 · 免费精密黑白快拍相机 (`CameraScreenView.swift`)**：
  - 德系古典精密工业设计（哑光炭黑阳极氧化铝 + 拉丝银滚花 + 唯一红点快门）。
  - 6 款默认经典黑白胶卷（`PAN 50` 极细颗粒 → `ORTHO 100` → `STREET 400` → `CINE 250` → `NOIR 1600` → `GRIT 3200` 粗粒挑衅），支持左滚轮单指切换。
  - 5 片实体光学玻璃色镜（`OFF / Y2 黄 / O2 橙 / R25 红 / G11 绿`），在 Metal 线性光空间实时完成通道混合，拍前所见即所得；拍完直出同时静默留存彩色数字底片至 `NegativeVault`。
- **B 面 · 独立古典机械银盐暗房 (`DarkroomScreenView.swift`)**：
  - 与 A 面 100% 统一材质：顶部 Focomat 式哑光放大机 + 中央纯平正视四边拉丝钢尺框 + 底部博朗风机械指针表盘（零数码 LED）。
  - 手机单拇指极简操控：**4 颗内凹机械琴键**（`HIGHLIGHTS 高光` / `SHADOWS 低光` / `GRADE 反差` / `GRAIN 颗粒`）+ **1 根通栏拉丝银滚花游标尺（`-5` 到 `+5`）** + 3 档机械相纸调色开关（纯银 / 硒调 / 暖调）。
  - 支持 **`SAVE RECIPE`** 保存为个人默认胶卷，直接同步回 A 面相机滚轮随时快拍。
- **商业模式 (`StoreManager.swift` & `Plata.storekit`)**：
  - A 面拍照、6 款胶卷与 5 片光学色镜**永久免费**；
  - B 面独立暗房赠送 3 次完整试印导出，之后**一次性买断永久解锁（`com.plata.darkroom.pro`，无订阅）**。

## 生成 Xcode 工程并运行
```bash
cd /Users/tusun/Documents/plata-ios
xcodegen generate
open PLATA.xcodeproj
```
在 Xcode 中将 `Plata.storekit` 挂入 Scheme 的 StoreKit Configuration 即可本地测试完整买断流程。
