# 2026-12-13 · Ag47 八支银盐胶卷高辨识度风格化重塑方案

- **仓库与分支**：`foxmuldery/plata` @ `feat/stylized-emulsion-archetypes`
- **基线 Commit SHA**：`1643df0408d2810d783038ddd5becd67ca922011`（`main`）
- **关联记录**：GitHub Issue [#7](https://github.com/foxmuldery/plata/issues/7)
- **当前状态**：候选已实现；待人工终审，未合并、未发版。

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
   - 修复：采用终版 `FROST 100 (0.125, 0.495, 0.380)` 与 `MONO 125 (0.420, 0.360, 0.220)`。保留红敏分离，同时解除现役阵容的滤镜光学阻断；早期提案色块估算不沿用。
2. **Tier-E 指数长尾溢光阈值踏空（`FilmStock.swift` / `PlataModels.kt`）**
   - 原因：着色器指数长尾光晕 `bloomMode = smoothstep(0.45, 0.95, halAmount)` 要求 `halationGlow > 0.45`，现役全部胶卷（最高 `0.42`）无一触发。
   - 修复：将 `INSTANT 640 (0.56, rad=0.025)`、`CINE 250 (0.64, rad=0.028)`、`GRIT 3200 (0.50, rad=0.022)`、`INFRA 400 (0.68, rad=0.028)` 正式推入无防光晕层指数长尾区间，且在实时取景器（`>= 0.22`）直接可见。
3. **实时取景跳过晶体塑形 & DoG 微反差过紧（`MonochromeShaders.metal` / `PlataShaders.kt`）**
   - 修复：`evalOrganicSilverGrain` 在 `fastLive` 分支保留 4 条 ALU 的扁平晶/立方晶塑形（`return shaped * 0.96`）；DoG 软限幅从 `0.08` 拓宽至 `0.115`（保留 `smoothstep(0.03, 0.16, y)` 暗部防噪门限）。

---

## 二、8 支风格化乳剂定量参数对照表

| 胶卷代号 | 风格定位 | 线性光谱 `(R, G, B)` | H&D `(Floor, Ceil, Pivot, Contrast, Nu)` | Zone `(Z1, Z3, Z5, Z8)` | 光晕 `(Thresh, Glow, Rad)` | 锐度 / 颗粒 `(Acu, GStr, Size, Mode)` | 专属底色 `StockBaseTint` (+相纸) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `MONO 125` | 超全色暖巴莱塔人像微雕 | `(0.420, 0.360, 0.220)` | `(0.010, 0.962, -0.10, 1.06, 1.62)` | `(0.046, 0.150, 0.467, 0.918)` | `(1.02, 0.06, 0.007)` | `(+0.38, 0.010, 0.74, shadow)` | `barytaWarmIvory` (`SILVER`) |
| `HI-CON 400` | 冷铁断崖黑墨街头刀锋 | `(0.240, 0.640, 0.120)` | `(0.000, 1.000, +0.30, 2.05, 0.46)` | `(0.000, 0.004, 0.331, 0.982)` | `(1.30, 0.00, 0.004)` | `(+0.58, 0.068, 1.72, full)` | `carbonCoolInk` (`SILVER`) |
| `STREET 400` | 经典高蓝敏纯银纪实基准 | `(0.180, 0.350, 0.470)` | `(0.012, 0.984, +0.02, 1.26, 1.18)` | `(0.028, 0.106, 0.455, 0.946)` | `(0.90, 0.10, 0.009)` | `(+0.26, 0.044, 1.45, mid)` | `neutral` (`SILVER`, 严格 `R=G=B`) |
| `INSTANT 640` | 复古即时相纸暖茶柔雾 | `(0.260, 0.440, 0.300)` | `(0.118, 0.918, -0.16, 1.42, 0.82)` | `(0.126, 0.188, 0.526, 0.895)` | `(0.58, 0.56, 0.025)` | `(-0.28, 0.016, 1.08, mid)` | 暖茶乳白（旧序号 2，`SILVER`） |
| `FROST 100` | 低红敏冰川铂银高调 | `(0.125, 0.495, 0.380)` | `(0.020, 0.996, -0.28, 1.16, 1.68)` | `(0.055, 0.168, 0.536, 0.970)` | `(1.08, 0.04, 0.005)` | `(+0.44, 0.022, 0.88, shadow)` | `coolSilverFrost` (`SILVER`) |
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
  7. `PLATA/Engine/MonochromeEngine.swift`
  8. `android/app/src/main/java/com/plata/darkroom/gl/PlataGLPipeline.kt`
  9. 本 dev-log。
- **验收标准**：
  - [x] `MonochromeUniformsSwift` 保持 `272` 字节 / `16` 字节对齐 ABI 不变。
  - [x] `STREET 400` 纯银中性输出保持 `maxChromaDiff <= 1`（`testMCU16PxAlignmentAndNeutralSilverPurity` 通过）。
  - [x] `INFRA 400` 暗光绿噪抑制与日光伍德效应单测（`edge.mean < 20, edge.peak < 34, woods.mean > neutral.mean + 20`）通过。


## 四、56 组合终版与复测

- 两端各遍历 **8 × 7 = 56** 组合，均未触发 (12.0×) 光学阻断。FROST 100 × R25 的 `τ = 0.0874`，补偿 **11.4416×**；退役旧卷原有阻断用例保留。两端核对 216 个工厂字段及 81 个底色 Float32 值一致；旧底色序号 0–3 保留，也没有新增用户可见商标。
- BM 正锐度乘 0.48，负锐度减 0.08／最低 −0.45；阈值上限 0.58，光晕为 `min(1.55 + glow * 0.62, 2.02)`。INSTANT 640 −0.28 → −0.36。ST 阈值夹到 0.68–0.72，光晕下限 0.24。Swift 制服编码和光晕 pass 调度使用同一个结果。
- INFRA 400 用滤光红纯度控制长通和阻绿；阻绿是 `1 - smoothstep(0.18, 0.32, redPurity)`。UV/BM/ST 保留原曝光子式与乘法次序，不声称整张新配方输出与旧版逐比特相同。
- iPhone 16 Pro 模拟器实际 Metal 全量：**70/70**。红外绿叶成片 Rec.709 亮度（8-bit 尺度） **R25 253.281 > UV 219.488 > G11 117.280**。已有暗光绿噪用例原样通过（1× 均值/峰值 1.979/6.285；2× 1.533/5.285）。
- Android GLSL 补充探针：在 Mac WebGL2/SwiftShader 编译与链接当前 2D 输入的三段着色器，实际读回基础 pass 绿叶灰阶 **R25 238 > UV 217 > G11 118**。这是着色器实跑，不是 Android 真机、Camera2 OES 或完整成片读回。
- 严格白名单之外的色带/铭牌 UI 未改。CPU 纸基调色支持传入底色，但旧的 UI 调用保持原默认参数；安卓既有配方存储格式未改。暖/冷视觉差异以真正的渲染管线为准。
- Android 原始 JUnit XML：Direct Release **87/87**，Direct Free Release **87/87**；均 0 失败／错误／跳过。`assembleDirectDebug` 通过。仓库未自带 Gradle wrapper，使用本机缓存的 Gradle 8.14。Release 资源任务按原门禁注入一次性测试 P-256 公钥，未动门禁或生产签名，未打生产包。
