# 2026-12-13 · Ag47 八支银盐胶卷高辨识度风格化重塑方案

- **仓库与分支**：`foxmuldery/plata` @ `feat/stylized-emulsion-archetypes`
- **基线 Commit SHA**：`1643df0408d2810d783038ddd5becd67ca922011`（`main`）
- **关联记录**：GitHub Issue [#7](https://github.com/foxmuldery/plata/issues/7)
- **当前状态**：`待执行`

---

## 一、全仓代码同步与根因审查分级

### `P0` 阻断视觉差异的核心问题
1. **Stage 6 着色器 `0.03` 色度硬阈值一刀切（`MonochromeShaders.metal` / `PlataShaders.kt`）**
   - 原因：`chromaSpread = max(|mult.r - mult.g|, |mult.b - mult.g|)` 在 `< 0.03` 时硬切回纯灰 `float3(yLin)`，直接抹杀了 `FROST 100` 冷银底色与 `CINE 250` 硒调中高光，并在跨越 `0.03` 时产生色阶跳变；同时 8 支胶卷中有 6 支 `baseTint = .neutral`。
   - 修复：将硬三元判断改为 `tintBlend = smoothstep(0.025, 0.036, chromaSpread)` 平滑过渡死区（确保 `STREET 400` 纯银中性 `chromaSpread <= 0.024` 仍维持严格 `R == G == B`），并为其余 7 支胶卷配备专属冷暖/分调银盐底色（`StockBaseTint` 扩展至 9 档）。
2. **H&D 特性曲线中灰锚点挤作一团（`FilmStock.swift` / `PlataModels.kt`）**
   - 原因：7 支胶卷 `pivotEV` 挤在 `[-0.06, +0.08]`、`baseContrast` 挤在 `1.02..1.36`，导致实拍 Zone V 全部聚拢在 `45%~47% sRGB`，与装裱铭牌 `ExhibitionPlaqueSpec.swatchColors` 展示的灰阶跨度严重脱节。
   - 修复：按 8 种独立摄影美学拉开 `blackFloor (0.000..0.118)`、`whiteCeil (0.912..1.000)`、`pivotEV (-0.28..+0.30)`、`baseContrast (0.96..2.05)` 与趾肩不对称度 `nu (0.46..1.68)`，使 Zone V 横跨 `0.331 (HI-CON 400)` 至 `0.536 (FROST 100)`。

### `P1` 光谱、光晕与实时取景体感瓶颈
1. **正色红盲与超全色高红敏光谱缺失（`FilmStock.swift` / `PlataModels.kt`）**
   - 原因：`ortho_100` 退役后现役 7 支非红外卷全部挤在 `R ∈ [0.156, 0.326]`，默认 `UV` 无滤镜直出时肤色、红唇、砖墙、蓝天明度趋同。
   - 修复：将 `FROST 100` 打造为准正色红盲冰川雕塑片 `(0.045, 0.515, 0.440)`（压暗红唇/红砖至 `49/255`、提亮天空至 `207/255`），将 `MONO 125` 打造为超全色人像白皙微雕片 `(0.480, 0.360, 0.160)`（肤色清透 `197/255`、红唇润泽 `148/255`、自然压深天空 `135/255`）。
2. **Tier-E 指数长尾溢光阈值踏空（`FilmStock.swift` / `PlataModels.kt`）**
   - 原因：着色器指数长尾光晕 `bloomMode = smoothstep(0.45, 0.95, halAmount)` 要求 `halationGlow > 0.45`，现役全部胶卷（最高 `0.42`）无一触发。
   - 修复：将 `INSTANT 640 (0.56, rad=0.025)`、`CINE 250 (0.64, rad=0.028)`、`GRIT 3200 (0.50, rad=0.022)`、`INFRA 400 (0.68, rad=0.028)` 正式推入无防光晕层指数长尾区间，且在实时取景器（`>= 0.22`）直接可见。
3. **实时取景跳过晶体塑形 & DoG 微反差过紧（`MonochromeShaders.metal` / `PlataShaders.kt`）**
   - 修复：`evalOrganicSilverGrain` 在 `fastLive` 分支保留 4 条 ALU 的扁平晶/立方晶塑形（`return shaped * 0.96`）；DoG 软限幅从 `0.08` 拓宽至 `0.115`（保留 `smoothstep(0.03, 0.16, y)` 暗部防噪门限）。

---

## 二、8 支风格化乳剂定量参数对照表

| 胶卷代号 | 风格定位 | 线性光谱 `(R, G, B)` | H&D `(Floor, Ceil, Pivot, Contrast, Nu)` | Zone `(Z1, Z3, Z5, Z8)` | 光晕 `(Thresh, Glow, Rad)` | 锐度 / 颗粒 `(Acu, GStr, Size, Mode)` | 专属底色 `StockBaseTint` (+相纸) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `MONO 125` | 超全色暖巴莱塔人像微雕 | `(0.480, 0.360, 0.160)` | `(0.010, 0.962, -0.10, 1.06, 1.62)` | `(0.046, 0.150, 0.467, 0.918)` | `(1.02, 0.06, 0.007)` | `(+0.38, 0.010, 0.74, shadow)` | `barytaWarmIvory` (`SILVER`) |
| `HI-CON 400` | 冷铁断崖黑墨街头刀锋 | `(0.240, 0.640, 0.120)` | `(0.000, 1.000, +0.30, 2.05, 0.46)` | `(0.000, 0.004, 0.331, 0.982)` | `(1.30, 0.00, 0.004)` | `(+0.58, 0.068, 1.72, full)` | `carbonCoolInk` (`SILVER`) |
| `STREET 400` | 经典高蓝敏纯银纪实基准 | `(0.180, 0.350, 0.470)` | `(0.012, 0.984, +0.02, 1.26, 1.18)` | `(0.028, 0.106, 0.455, 0.946)` | `(0.90, 0.10, 0.009)` | `(+0.26, 0.044, 1.45, mid)` | `neutral` (`SILVER`, 严格 `R=G=B`) |
| `INSTANT 640` | 复古即时相纸暖茶柔雾 | `(0.260, 0.440, 0.300)` | `(0.118, 0.918, -0.16, 1.42, 0.82)` | `(0.126, 0.188, 0.526, 0.895)` | `(0.58, 0.56, 0.025)` | `(-0.28, 0.016, 1.08, mid)` | `polaroidWarmCream` (`SILVER`) |
| `FROST 100` | 准正色红盲冰川铂银高调 | `(0.045, 0.515, 0.440)` | `(0.020, 0.996, -0.28, 1.16, 1.68)` | `(0.055, 0.168, 0.536, 0.970)` | `(1.08, 0.04, 0.005)` | `(+0.44, 0.022, 0.88, shadow)` | `coolSilverFrost` (`SILVER`) |
| `CINE 250` | 无防光晕层银幕青金分调 | `(0.340, 0.400, 0.260)` | `(0.042, 0.912, +0.04, 0.96, 1.36)` | `(0.075, 0.168, 0.430, 0.842)` | `(0.56, 0.64, 0.028)` | `(+0.10, 0.032, 1.28, mid)` | `cinemaTealTungsten` (`SELENIUM`) |
| `GRIT 3200` | 夜航橄榄烟熏爆粒版画 | `(0.150, 0.300, 0.550)` | `(0.064, 0.952, +0.14, 1.44, 0.84)` | `(0.069, 0.115, 0.435, 0.918)` | `(0.60, 0.50, 0.022)` | `(-0.08, 0.096, 2.45, full)` | `smokyOliveCharcoal` (`SILVER`) |
| `INFRA 400` | 720nm 红外雪叶玫瑰珠光 | `(0.820, 0.180, 0.000)` | `(0.004, 0.996, +0.04, 1.38, 1.04)` | `(0.013, 0.077, 0.450, 0.964)` | `(0.54, 0.68, 0.028)` | `(+0.18, 0.046, 1.54, mid)` | `infraredRosePearl` (`SILVER`) |

---

## 三、允许修改的文件白名单与验收标准

- **白名单文件**：
  1. `PLATA/Models/FilmStock.swift`
  2. `PLATA/Engine/MonochromeShaders.metal`
  3. `android/app/src/main/java/com/plata/darkroom/model/PlataModels.kt`
  4. `android/app/src/main/java/com/plata/darkroom/gl/PlataShaders.kt`
  5. `PLATATests/PlataEngineTests.swift`
  6. `android/app/src/test/java/com/plata/darkroom/PlataSensitometryTest.kt`
- **验收标准**：
  - [ ] `MonochromeUniformsSwift` 保持 `272` 字节 / `16` 字节对齐 ABI 不变。
  - [ ] `STREET 400` 纯银中性输出保持 `maxChromaDiff <= 1`（`testMCU16PxAlignmentAndNeutralSilverPurity` 通过）。
  - [ ] `INFRA 400` 暗光绿噪抑制与日光伍德效应单测（`edge.mean < 20, edge.peak < 34, woods.mean > neutral.mean + 20`）通过。
  - [ ] iOS `xcodebuild test` 与 Android `testDirectReleaseUnitTest testDirectFreeReleaseUnitTest assembleDirectDebug` 全绿且零商标词污染。
