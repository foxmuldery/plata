# Ag47 · 极简快拍与镀膜光学视窗

- 基线：`1643df0408d2810d783038ddd5becd67ca922011`
- 目标：`feat/quicksnap-coated-viewfinder`（不合并主线，不发生产包）
- [设计规范与参考图](https://docs.google.com/document/d/1CNxTJdlUOTsWNpT7MvB0rkw-waZpZCdCIbXgxy2LcLk/edit)
- 独立开发：不携带旁轴候选、风格化乳剂候选或用户资料。

## 验收要点

| 范围 | 检查项 |
| --- | --- |
| 取景层 | 装饰只在取景 UI，普通相机可关闭，快拍不关闭；不作为 JPEG、DNG 或暗房渲染输入。亮线是构图标记，不把内外分成两种影调。 |
| 设置入口 | 「拍摄模式」标准模式／快拍模式，与左上机肩切换同源；从快拍机肩长按可回到设置。 |
| 固定相机参数 | 快拍使用 STREET 400、UV、零额外调色、关闭闪光、连续自动对焦，不遗留到专业相机。 |
| 快拍计数 | 落盘成功才加 1，上限 99；专业相机不计入；打开最近底片立即归零，不删除底片或重置终身累计。 |
| 机械快门 | 松手拍摄与拆装键帽互斥；10 点取消拍摄意图，42 点切换键帽；拍摄与切镜黑场分别 55ms 和 60ms。 |
| 焦段与自拍 | 默认 35mm；24/28/35/50 与自拍格双向联动，回到后摄恢复最近焦段。 |
| 视觉细节 | 三阶消光框、冷色折射、弧光、角落虹彩和亮线框；按横滚与低光联动；底部净空。 |

## 可复现验收

设计稿是视觉参考，不把效果图或模拟器当成实机硬件验收。硬件快门、镜头切换时序、声音和触感要用实际设备另验。

- iPhone 16 Pro 模拟器同一设备 UUID 全量 XCTest：72/72，零失败、零跳过。按名称的首次构建目的地解析超时，改为该设备 UUID，不替换机型。
- iPhone 17 模拟器 Maestro：设置选快拍、回标准通过；模拟快拍后进入最新底片通过，持久化检查为终身计数 1、待看 0、底片 ID 非空。
- iOS 标准相机延用已有水平仪；快拍使用受界面生命周期约束的无声重力采样，按 0.4° 入区、1.2° 回差单独触发提示，避免双重震动。
- iOS 快拍音用既有快门声资源区分两种播放包络，尊重静音设置和系统强制快门声；未用真机测量音震延迟。
- Python 交付门禁 7/7；基线的根目录裸命令缺少 scripts 模块路径，实际命令为 `PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`。两个字典字节一致：939 个词条，每行 18 个译文及 1 个简中键。
- 保留旧 SuperSnap 盲拍、不修改导出算法或存储格式。控制中心路由已编译，实际控制中心、物理按键、低光/镜头切换、相册写入与触感均待真机核对。
- 机身与四大总成已按视觉及工程总规范 v2.0 完成像素级精修（`#0E0F12 -> #14161A` 低频微磨砂冷锻机身底纹、168 齿银对银直纹滚花 + 8 段各向异性车床拉丝银、微凹暗绯红键帽反转碗面光影 + 120 齿滚花、裸柱 4 层 M3 内螺纹孔与暗黄铜撞针芯、右上 21pt 4 层放大镜计数器 + `00` 38% 静默态、底部 7pt 暗铣窄滑槽 + 5 纯黑钢珠凹窝 + 14.5pt 跨槽拉丝小银珠 + 手绘 1.2pt 自拍人像标与 `·` 刻度点、5 层镀膜视窗 `8.5pt` `rgba(180,186,198,0.28)` 钢印号与 `±1.5pt` 亮线微视差）。
- v2.0 复验记录（基于 `1643df0`）：
  - iOS `xcodebuild -project PLATA.xcodeproj -scheme PLATA -destination 'platform=iOS Simulator,id=4B9506C4-072D-422B-98F6-BF159001A42B' test`：**72/72 PASS**（0 失败）
  - Android 三风味单测 + `:app:compileDirectDebugKotlin`：`DirectDebug` **91/91**、`DirectFreeDebug` **91/91**、`PlayDebug` **91/91**（0 失败/错误/跳过）
  - 交付门禁：`PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`：**7/7 PASS**
  - 全量 `git diff 1643df0..HEAD` 第三方相机/胶卷商标词扫描：**0 命中**
  - 模拟器实拍图已生成双态全景对比图与 1:1 四大总成微距审计图（实拍 4 次快门计数器递增至 `04`，现场搓动 `>= 42pt` 拧下红帽露出 4 层 M3 内螺纹孔）。
- Android 最终三风味 JUnit 原始计数：DirectDebug 91/91；DirectFreeDebug 91/91；PlayDebug 91/91；均零失败/错误/跳过，Direct Debug Kotlin 编译通过。仓库未自带 Gradle wrapper，以本机 Gradle 8.14 串行、离线执行同一组任务；初次并行出现 Kotlin 内存／类缓存问题，隔离清理后通过。
- 两端使用精确水平提示与回差；iOS 快拍采用独立无提示的传感器采样，标准水平仪仍沿用既有逻辑。贴边装饰为屏幕 UI，模拟器已验证布局，非实体目镜。
- **Round 2 拟物质感精修（对照基准图 1/2 逐项升级，iOS & Android 1:1 同步）**：
  - **机身质感**：去除微蓝冷灰偏色，改为中性微暖黑漆氧化铝/黄铜底色（`#343436 -> #202022 -> #161617 -> #0F0F10`）配合 11 点钟方向光与 256×256 三角分布喷砂金属微颗粒纹理。
  - **三阶镀膜光学视窗（Panel 01）**：升级为 `~22.5pt` 厚体三阶内凹压铸金属消光阶梯框（`R32 -> R25 -> R18 -> R12`）、深黑台阶凹槽阴影、11 点与 5 点钟外肩香槟铜边（随快门次数递增露铜）、柔和无硬边球面弯月微光与四角品红/琥珀/青绿镀膜虹彩、`1.9pt` 亮线框与 `9pt` 水平针、底边加宽凹阶清晰刻字 `MULTI-COATED · SN XXXX`。
  - **顶部双肩与机械计数器（Panel 02）**：左上 `8.5pt` 内嵌釉红宝石与 `22.5pt` 哑光银 `Ag47`；右上升级为 `38pt` 深铣斜坡金属边框 + `26.5pt` 蓝宝石放大镜窥窗、`13.5pt` 清晰刻度字轮、上下五道长短刻度齿与凸面圆弧玻璃反光。
  - **双态 CNC 滚花快门（Panel 03）**：升级至 `98pt` 实体比例、78 齿紧实锥面 CNC 机械滚花（单齿受光/背光立体刻面）、收窄车床拉丝银坡面护圈；State A 绯红凹面帽放大至 `58%` 外径，重绘左上深暗内壁至右下 `4:45` 绒面高光的强反转凹碗光影与 14 圈车床同心细纹；State B 裸柱扩大至 `63.5%` 球面拉丝银柱、加宽 `24pt` 45° 倒角漏斗与 `15.6pt` 深黑 M3 螺孔（5 道交错螺旋机加工钢螺纹）。
  - **焦段球珠滑槽（Panel 04）**：滑槽宽度增至 `246pt`、槽深 `15.5pt` 配下缘金属倒角亮线，槽内 5 颗 `10pt` 亮黑铬钢滚珠配左上高光点（零红点），激活档为 `19pt` 跨槽拉丝不锈钢大钢珠，上方雕刻 `17pt` 统一冷银刻度 `[自拍标] | 24 · 28 · 35 · 50`。
- **Round 2 复验结果**：
  - iOS `xcodebuild test`（iPhone 16 Pro `4B9506C4-072D-422B-98F6-BF159001A42B`）：**72/72 PASS**
  - Android 串行三风味单测 + `:app:compileDirectDebugKotlin`：`DirectDebug` **91/91**、`DirectFreeDebug` **91/91**、`PlayDebug` **91/91**（0 失败/错误/跳过）
  - 交付门禁：`PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`：**7/7 PASS**
  - `git diff 1643df0..HEAD` 第三方相机/胶卷商标词扫描：**0 命中**
- **Round 3 实时 2.5D SDF PBR 物理光照 Shader 与全屏沉浸化（iOS 17+ Metal + Android 13+ AGSL `RuntimeShader`，API 26–32 自动回退 Round 2 Canvas）**：
  - **全屏隐藏系统状态栏**：iOS 启用 `UIViewControllerBasedStatusBarAppearance = YES` 并在 `QuickSnapScreenView` 应用 `.statusBarHidden(true)`（A 面专业相机维持原白字状态栏不变）；Android 在 `QuickSnapScreen` 通过 `WindowInsetsControllerCompat` 隐藏系统状态栏（下拉边缘临时呼出，退出快拍自动恢复）。
  - **统一 2.5D 解析 SDF 高度场与 PBR 光照管线**（`PLATA/Engine/QuickSnapHardwareShaders.metal` & `android/.../QuickSnapHardwareShaders.kt`）：
    1. **机身（`quicksnapChassisPBR`）**：微弧顶盖法线 + 逐像素喷砂微颗粒法线扰动 + 视窗凸起机壳向机身投射的解析方向软硬双层投影与接触 AO；
    2. **三阶镀膜视窗（`quicksnapBezelPBR`）**：三阶连续 3D 圆角倒角高度场（90° 圆角包角高光自然收尖、阶间深槽 AO、外肩香槟露铜随快门次数递增、实时联动陀螺仪倾斜角度，A/B 两面共用）；
    3. **蓝宝石放大镜计数器（`quicksnapCounterPBR` + `quicksnapCounterGlassPBR`）**：外凸内 45° 倒角金属环（自动在 4–5 点钟内斜坡形成亮边）+ 3D 凸面蓝宝石玻璃棚拍软箱反光；
    4. **双态 CNC 滚花快门（`quicksnapShutterPBR`）**：78 齿 3D 锥面滚花 + 右下圆柱侧壁厚度挤出与锯齿接触投影 + 各向异性车床拉丝银坡面护圈；State A 真 3D 抛物面凹碗法线（左上内壁深影 + 右下绒面绯红光泽，无塑料高光白点）；State B 球面拉丝银柱 + 45° 倒角漏斗 + M3 解析螺旋钢螺纹孔；
    5. **焦段球珠滑槽（`quicksnapFocalRailPBR`）**：3D 圆弧倒角铣槽 + 5 颗镜面黑铬钢滚珠（带环境反射带）+ 弹簧滑动 19.5pt 拉丝不锈钢大钢珠并实时向铣槽唇边和机身投射方向接触阴影。
- **Round 3 复验结果**：
  - iOS `xcodebuild test`（iPhone 16 Pro `4B9506C4-072D-422B-98F6-BF159001A42B`）：**72/72 PASS**
  - Android 串行三风味单测 + `:app:compileDirectDebugKotlin`：`DirectDebug` **91/91**、`DirectFreeDebug` **91/91**、`PlayDebug` **91/91**（0 失败/错误/跳过）
  - 交付门禁：`PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`：**7/7 PASS**
  - 全量 `git diff 1643df0..HEAD` 第三方相机/胶卷商标词扫描：**0 命中**
- **Round 4 Blender 5.1.1 Cycles GPU 真实 3D CAD 物理光追硬件层 + 棚拍机身亮度校准（iOS & Android 全版本像素级一致）**：
  - **全套 6 枚 3× Retina 真实 Cycles 光追硬件件**（总包体仅 `980 KB`，同步落入 iOS `Assets.xcassets` 与 Android `res/drawable-nodpi/`）：
    1. `qs_bezel_3d`：真实 3D 三阶凸起倒角压铸取景框、深黑阶间暗谷、香槟露铜肩线与真实光追方向阴影；中央透明区承接实时黑白预览、柔和四角镀膜晕彩、亮线框与底阶刻字 `MULTI-COATED · SN XXXX`（A 面专业模式维持自适应实时 Metal/AGSL 3D PBR 视窗框）。
    2. `qs_counter_housing_3d`：3D 深铣斜坡金属计数器框 + 实时滚动数字与 3D 凸面蓝宝石玻璃软箱反光。
    3. `qs_shutter_state_a_3d`：解决红帽与快门圈实体高低差——独立 3D 凹面绯红软快门帽通过螺柱高出下方平铣拉丝银快门圈，并在 4–6 点钟向银圈投出真实 Cycles 光追立体阴影，外圈 96 齿 3D 锥面 CNC 滚花。
    4. `qs_shutter_state_b_3d`：拧下红帽后的球面拉丝银裸柱、45° 倒角漏斗与深黑贯通 M3 螺孔（内含真实 3D 螺旋钢螺纹几何）。
    5. `qs_focal_groove_3d` + `qs_focal_bead_3d`：深铣 3D 胶囊焦段滑槽、5 颗高光黑铬钢滚珠与跨槽 21pt 拉丝不锈钢大钢珠（带真实光追方向阴影，随弹簧动画丝滑滑动）。
  - **机身明度校准**：按基准图实测明度曲线校准 `quicksnapChassisPBR`（左上棚拍软箱亮面 RGB ~76 顺滑衰减至右下 RGB ~19，配喷砂微法线颗粒），与深色 3D 硬件件拉开清晰前后层次；全屏隐藏状态栏保持不变。
- **Round 4 复验结果**：
  - iOS `xcodebuild test`（iPhone 16 Pro `4B9506C4-072D-422B-98F6-BF159001A42B`）：**72/72 PASS**
  - Android 串行三风味单测 + `:app:compileDirectDebugKotlin`：`DirectDebug` **91/91**、`DirectFreeDebug` **91/91**、`PlayDebug` **91/91**（0 失败/错误/跳过）
  - 交付门禁：`PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`：**7/7 PASS**
  - 全量 `git diff 1643df0..HEAD` 第三方相机/胶卷商标词扫描：**0 命中**
- **Round 4.5 快门双态立体阶差与红帽凹面光影精修（iOS & Android 同步更新 `qs_shutter_state_a_3d.png` / `qs_shutter_state_b_3d.png`）**：
  - **快门内圈高低差（State B）**：将外圈 96 齿滚花护环降至 `Z = 7.2pt`，独立拉高中央弧顶拉丝银快门内柱至 `Z = 12.95pt`（高出外护环 `+5.4pt`），清晰露出外露圆柱侧壁、机械缝隙投影、45° 倒角漏斗与深黑螺旋 M3 螺孔。
  - **红色快门帽凹陷光影（State A）**：加深绯红软快门帽球面抛物面凹碗深度（外唇 `Z = 16.4pt` 下凹至碗底 `Z = 8.4pt`，隐藏螺柱顶面压低至 `Z = 7.8pt`），将碗面各向异性压低至 `0.14` 丝滑哑光阳极绯红，彻底消除十字放射高光，呈现左上内壁深影平滑过渡至右下弧面受光带的真实凹面光线，并在 4–6 点钟向银色快门环投下明确高低差阴影。
- **Round 4.5 复验结果**：
  - iOS `xcodebuild test`（iPhone 16 Pro `4B9506C4-072D-422B-98F6-BF159001A42B`）：**72/72 PASS**
  - Android 串行三风味单测 + `:app:compileDirectDebugKotlin`：`DirectDebug` **91/91**、`DirectFreeDebug` **91/91**、`PlayDebug` **91/91**（0 失败/错误/跳过）
  - 交付门禁：`PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`：**7/7 PASS**
  - 全量 `git diff 1643df0..HEAD` 第三方相机/胶卷商标词扫描：**0 命中**
- **Round 5 全四总成轨道 A（Blender Cycles @3x 正交/长焦微距件 + 动态代码层）深度精修（iOS & Android 1:1 同步）**：
  - **Panel 03 快门总成**：将 96 齿尖锯齿升级为 **88 齿平顶梯形精密直纹滚花**（消除锯齿感）；State A 红帽外径扩至 `66.8%`（`r = 33.4pt`）、校准为哑光阳极绯红 `#B81D24` 并加深抛物面凹碗光影；State B 裸柱内圈抬高至 `Z = 13.45pt`（高于外护环 `+6.0pt`），采用环形 ShadowCatcher 保留深黑贯通内腔，实建 **ISO 519 锥形螺旋 M3 快门线内丝扣**（5.5 圈机加工钢螺纹向暗腔收窄）。
  - **Panel 02 蓝宝石计数器（`04`）**：环形 ShadowCatcher 还原深黑字轮腔，升级 `224×224` 高清倒角外环；重写 Metal / AGSL `quicksnapCounterGlassPBR`，移除中央泛白雾感，改为边缘弯月软箱高光弧 + 细锐菲涅尔反光；升级 7 齿精细刻线与修长等宽机械字轮（`15pt` `scaleX 0.88`）。
  - **Panel 04 焦段钢珠导轨**：滑槽升级为 `224×22pt` 饱满深铣槽（轨道宽收敛至 `228pt` 匹配基准图比例），5 颗黑铬钢珠放大至 `r = 7.8pt`，滑行车床拉丝大钢珠升级为 `r = 11.3pt` 严丝合缝跨槽滚动并带各向异性高光与真实投影，刻度改为克制哑光阳极刻字色阶。
  - **Panel 01 镀膜视窗与机肩**：收紧三阶压铸框内阶倒角半径、增强外肩香槟露铜高光；左右水平针加长至 `10.5pt` 并强化深色描边衬底，提升亮暗背景双端可读性；底阶刻字 `MULTI-COATED · SN XXXX` 与左上 `9.5pt` 红宝石/`23.5pt` `Ag47` 同步微调。
- **Round 5 复验结果**：
  - iOS `xcodebuild test`（iPhone 16 Pro `4B9506C4-072D-422B-98F6-BF159001A42B`）：**72/72 PASS**
  - Android 串行三风味单测 + `:app:compileDirectDebugKotlin`：`DirectDebug` **91/91**、`DirectFreeDebug` **91/91**、`PlayDebug` **91/91**（0 失败/错误/跳过）
  - 交付门禁：`PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py`：**7/7 PASS**
  - 全量 `git diff 1643df0..HEAD` 第三方相机/胶卷商标词扫描：**0 命中**
