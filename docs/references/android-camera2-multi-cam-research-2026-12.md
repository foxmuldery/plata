# **2022–2026 主流安卓机型第三方 Camera2 多摄拓扑、焦段切镜、画幅规格与 ISP 画质保护深度架构调研报告**

针对采用 Camera2 API \+ OpenGL ES 实时预览 \+ 静态 JPEG/RAW 拍摄 并支持多画幅（4:3 / 3:2 / 2:3 / 1:1 / 16:9）与固定焦段切换的第三方独立相机应用，2022–2026 年主流安卓手机的底层相机子系统呈现出“顶层逻辑化收敛、独立物理子摄包名白名单封锁、像素合并（Pixel Binning）输出尺寸碎片化、以及 RAW 流与多帧 ISP 管线互斥”四大工程特征。线上高频出现的“长焦假变焦”、“2–3MP 分辨率塌陷”、“预览与成片视场（FOV）错位”及“第三方画质断崖式劣化”四类故障，根源均在于应用层沿用了理想化的 AOSP 几何相机假设，未能对齐各芯片与终端平台（Google Tensor、Qualcomm CamX / Chi-CDK、MediaTek Imagiq、Samsung Exynos）的私有 HAL 状态机边界。  
要从架构层面根除上述四类线上顽疾，自研相机引擎需建立四条核心设计准则（数据截至 2026 年 12 月最新公开固件、AOSP CameraX 源码与真机探测报告）：

> 1. **弃用顶层物理 ID 直开方案，全面转向逻辑主摄 CONTROL\_ZOOM\_RATIO 阈值对齐与异步校验**：除 Sony Xperia 部分机型及三星独立超广角（ID "2"）外，Google Pixel、Samsung、Xiaomi、OPPO/OnePlus、vivo、Honor 及 Nothing 均向普通包名第三方应用隐藏了顶层独立长焦 ID（或通过 vendor.camera.aux.packagelist 与 Chi HAL 包名白名单实施 SELinux 级拦截）。更关键的是，物理长焦镜头的**纯光学几何推算倍率普遍低于 HAL 内部设定的切镜触发阈值**——例如 Pixel 8/9/10 Pro 潜望几何倍率约 4.57x、Pixel 11 Pro 约 4.39x–4.42x，而系统预设切镜档位在 5.0x（且暗光下还会动态上浮）；OPPO Find X7 Ultra 的 65mm 潜望几何倍率为 2.84x，但标准档位在 3.0x；Sony Xperia 1 V/VI/VII 的 85mm 潜望几何倍率为 3.54x，实际 HAL 切镜步进点在 3.68x。应用层必须基于有效激活阵列修正几何推算，向上吸附对齐至 HAL 切镜阈值，并通过 CaptureResult.LOGICAL\_MULTI\_CAMERA\_ACTIVE\_PHYSICAL\_ID 做运行态闭环监测。  
> 2. **锁定 3400–4700px 长边（约 8.5MP–16.5MP）“黄金合并采样区间”，并将 4:3 宽高比容差放宽至 ±0.015**：主流四合一/九合一/十六合一传感器在常规 StreamConfigurationMap 中暴露的原生合并尺寸横跨 3648×2736（三星 10MP 3x）、4000×3000（12.0MP）、4032×3024（12.2MP）、4080×3060（三星 50MP/200MP 合并 12.48MP）、4080×3072（Pixel Tensor 12.53MP，实际宽高比为 1.3281 而非严格 1.3333）、4096×3072（Sony/OV 50MP 合并 12.58MP）及 4608×3456 / 4624×3468（64MP 合并 16MP）。若将选型长边上限硬编码为 3264px 或 4000px，在缺失中间兼容档位的机型上会直接跌落至 2048×1536 / 1920×1440（2–3MP）；反之盲选列表最大尺寸则会误触无多帧融合的 50MP/64MP/200MP 慢拍档甚至触发 HAL 异常返回低清图（如 OnePlus 13 请求 50MP JPEG 实返 1920×1440）。  
> 3. **采用“单一原生 4:3 会话双流 \+ OpenGL ES 与成片归一化同心裁切”管线**：绝大多数手机 CMOS 原生激活阵列为 4:3，且多款旗舰（如 Pixel 9/10 Pro）在 StreamConfigurationMap 中完全不提供 3:2 输出尺寸，或仅提供 1920×1920（3.68MP）的低分辨率 1:1 尺寸。将预览 SurfaceTexture（如 1440×1080）与拍照 ImageReader 恒定锁定在原生 4:3 比例，由 OpenGL ES 预览遮罩与 JPEG 成片裁剪共享同一套归一化中心 UV 矩形，可彻底消除不同画幅间的 HAL 非对称裁切与视场错位。  
> 4. **物理隔离“多帧计算摄影会话”与“专业 RAW 会话”**：在逻辑多摄会话中挂载 RAW\_SENSOR 输出流，会在 ColorOS/OxygenOS 触发 \-38 流组合拒绝错误或逻辑摄失效，在 Xiaomi 与 Sony 机型上停用底层多帧降噪（MFNR），在 CameraExtensionSession 中直接抛出 IllegalArgumentException，并在无 MultiResolutionImageReader 时阻断跨分辨率物理切镜。常规拍照应维持纯 PRIVATE \+ JPEG 双流会话（优先启用 Camera2 Extensions 的 AUTO/HDR/NIGHT 模式，或保留 TEMPLATE\_STILL\_CAPTURE 默认 HIGH\_QUALITY ISP 参数），仅在用户显式开启专业 DNG 模式时独立重建 RAW 会话。

## **模块一：主流品牌 Camera2 多摄拓扑与 ID 暴露总表**

自 Android 9（API 28）引入 LOGICAL\_MULTI\_CAMERA 规范以来，主流安卓厂商在顶层 CameraManager.getCameraIdList() 与子级 CameraCharacteristics.getPhysicalCameraIds() 的权限策略上分化为三种架构模式：**纯逻辑封装模式**（Google Pixel）、**部分独立暴露 \+ 高阶包名白名单模式**（Samsung、Sony），以及**顶层双摄极简封锁 \+ 逻辑变焦/白名单管控模式**（Xiaomi、OPPO/OnePlus/Realme、vivo、Honor、Nothing）。  
下表系统梳理了 2022–2026 年八大主流品牌代表系列在正规第三方包名（未伪造系统或白名单包名）调用下的 Camera2 暴露拓扑与多摄触发边界：

| 品牌 / 代表系列 (2022–2026) | Camera2 硬件级别 (INFO\_SUPPORTED\_HARDWARE\_LEVEL) | 默认后置逻辑主摄 ID | 是否暴露 physicalCameraIds | 独立物理 ID 是否出现在 getCameraIdList() | 辅助假镜头 / 冗余节点特征与过滤方法 | 第三方能否调用超广角与长焦（及触发条件） |
| :---- | :---- | :---- | :---- | :---- | :---- | :---- |
| **Google Pixel** Pixel 7/8/9/10/11 Pro、Pro XL、Pro Fold | FULL（Pixel 8 及 Pixel 10 Pro 逻辑主摄与各物理子摄实测均报 FULL） | "0" | **是**。Pixel 7/8/9 Pro 及 9 Pro Fold 暴露 \[2, 3, 4, 5, 6\]；Pixel 10 Pro 暴露 \[2, 3, 4, 5, 6, 9\]（10/11 Pro Fold 与 11 Pro 完整子 ID 列表待真机实测） | **否**。getCameraIdList() 仅返回 \["0", "1"\]（后置逻辑 "0"、前置逻辑 "1"） | 子 ID 5（主摄 48mm 2x 传感器内裁切）与 6（潜望 233mm 10x 传感器内裁切）属于虚拟 ISZ 节点而非独立镜头；旧代机型曾含无 BACKWARD\_COMPATIBLE 的红外镜头。通过校验 BACKWARD\_COMPATIBLE 及物理毫米焦距相等性去重。 | **能（全焦段开放）**。 1\. 标准路径：打开逻辑 "0"，驱动 CONTROL\_ZOOM\_RATIO（如 Pixel 10 Pro 范围 \[0.508, 30.0\]）自动切换超广、主摄及 5.0x 潜望。 2\. 物理子流路径：在 "0" 会话内调用 OutputConfiguration.setPhysicalCameraId 绑定物理子 ID。 |
| **Samsung Galaxy** S22/S23/S24/S25 Ultra、标准版/Plus、Z Fold 5/6/7/8、Z Flip 5/6/7/8 | 后置 "0" 与主摄物理节点为 LEVEL\_3；独立超广角 "2" 多为 LIMITED；前置 "1"/"3" 为 FULL | "0" | **是**。Ultra 系列 "0" 暴露 \[2, 5, 6, 7\]（2 超广、5 主摄、6 为 3x、7 为 5x/10x）；标准版/Plus/Fold 暴露 \[2, 5, 6\]；Flip 双摄暴露 \[2, 5\] | **仅超广角出现**。普通包名仅见 \["0", "1", "2", "3"\]（"2" 为后置超广角，"3" 为前置裁切视角）。独立物理长焦 52/54、物理主摄 56、超广 58 **仅对三星白名单包名开放**（如 scan3d、ruler、aweme）。 | "3" 是前置 "1" 的中心裁切虚拟节点（如 S24U "1" 为 4000×3000 25mm，"3" 为 3392×2544 30mm）；白名单下可见的 20/23 为合成逻辑冗余节点。同朝向按最大 SENSOR\_INFO\_PHYSICAL\_SIZE 保留真传感器。 | **能（必须通过逻辑 "0" 变焦，禁直开独立长焦 ID）**。 1\. 超广角：直开 "2" 或在 "0" 设 CONTROL\_ZOOM\_RATIO 至 0.6f。 2\. 3x 与 5x/10x 长焦：在逻辑 "0" 设 CONTROL\_ZOOM\_RATIO 为 3.0f / 5.0f / 10.0f。注意 S24/S25/Fold6/Flip6 部分物理子 ID 直绑已被 CameraX 列入死锁黑名单，且挂 RAW 时无法通过 "0" 切长焦。 |
| **Xiaomi / Redmi** 13/14/15 Pro/Ultra、Mix Fold 3/4 | LEVEL\_3（部分子摄或特定 MTK 平台机型为 FULL） | "0" | **是**。旗舰逻辑 "0" 暴露物理子摄（如小米 13 暴露 \[2, 3\]；15 Pro/Ultra 包含 2 主摄、3 超广、4 3x 长焦及 Ultra 的 5 潜望） | **否（受 vendor.camera.aux.packagelist 限制）**。普通应用仅见 \["0", "1"\]；部分高通固件泄漏 6/7/8/10 等虚拟视频/SAT 节点，盲开易崩溃。 | 部分骁龙固件暴露缺失焦距、缺失 PIXEL\_ARRAY\_SIZE 或无 BACKWARD\_COMPATIBLE 的景深/微距/多摄融合（SAT）虚拟 ID。必须校验 BACKWARD\_COMPATIBLE \+ 有效焦距 \+ \>2.3MP 像素阵列。 | **能（走逻辑 "0" 的 CONTROL\_ZOOM\_RATIO）**。 在逻辑 "0" 下发 0.6f、3.0f/3.2f、4.3f/5.0f 可触发超广与长焦切镜。**红线**：小米 15 Pro 与 15 Ultra 直绑物理子 ID \[2, 3, 4\] 已被 CameraX 列入 ExcludePhysicalCameraIdQuirk 黑名单，严禁直绑物理流。 |
| **OPPO / OnePlus / Realme** Find X7/X8 Pro/Ultra、Find N3/N5、OnePlus 12/13 | FULL 或 LEVEL\_3（多款 ColorOS / OxygenOS 机型主摄报 FULL） | "0" | **视机型与 oemlayer 而定**。部分机型在 "0" 暴露子 ID（但 Find N2/N3 Flip 的物理 ID 2/3 绑定会挂起断连）；部分机型由 camera.oemlayer.v2.so 屏蔽为空 (-) | **否（Chi HAL 强白名单封锁）**。独立物理 ID（如 OnePlus 13 的 2 主摄、3 超广、4 3x 长焦）仅对 com.oneplus.camera、com.oplus.camera、aweme、opencamera 等白名单包名可见。 | 中端机常含 2MP 凑数微距/黑白镜头（1600×1200，MINIMUM\_FOCUS\_DISTANCE \== 0）；折叠屏 Find N3 Flip 虚报前后并发能力导致绑定异常。 | **受限严重（国产白名单重灾区）**。 1\. 非白名单包名无法直开独立长焦 ID（如 OnePlus 12 在 Aegis Camera 中仅能用超广与主摄，Find X7 Ultra 社区亦反馈第三方无法调长焦），且多款机型逻辑 "0" 变焦从 1.0x 起跳（需查顶层是否有独立超广 ID）。 2\. 合规变通：优先接入官方支持的 Camera2 Extensions 会话变焦（非白名单下 3x/6x 物理切镜表现及 Find N3/N5 细节待真机实测）或向厂商申请白名单。 |
| **vivo / iQOO** X100/X200 Pro/Ultra、X Fold 3 / Pro | LEVEL\_3 或 FULL | "0" | **是**。旗舰逻辑 "0" 普遍暴露物理子 ID（如 \[2, 3, 4, 5\]） | **否（包名白名单限制）**。底层虽存在 0..6（6 为隐藏节点），普通第三方调用 getCameraIdList() 仅返回 \["0", "1"\]。 | 内部节点 6 为虚拟融合辅助 ID（在专业视频相机适配库中被显式隐藏）；部分中端系列含 2MP 虚化头。 | **能（依赖逻辑 "0" 的 CONTROL\_ZOOM\_RATIO）**。 通过逻辑 "0" 驱动 CONTROL\_ZOOM\_RATIO 调用超广角与 2 亿像素 HP9 潜望（X100P 4.3x；X100U/X200P 3.7x；X200U 因 35mm 主摄切点变为 2.4x–2.43x）；天玑机型需实测确认无私有变焦 Tag 依赖 。 |
| **Honor / Huawei** Magic 6/7 Pro/RSR；华为安卓兼容侧 | Honor Magic 6/7 Pro 为 LEVEL\_3；华为兼容侧待真机实测 | "0" | **Honor：是**（含主摄、超广及潜望子摄，社区反馈 GCam 下可见原生 \~2.5x 与裁切 3x 两个长焦节点）。华为兼容侧待真机实测。 | **否**。常规枚举仅见标准后置 "0" 与前置 "1"（专业 RAW 软件需借助子流自动探测发现超广与长焦）。 | 3D ToF / 前置深感摄像头（仅具 DEPTH\_OUTPUT，无标准彩色 BACKWARD\_COMPATIBLE 能力）。 | **Honor：能**。逻辑 "0" 变焦可切超广与 1.8 亿/2 亿像素潜望（2.5x/3.0x），但第三方无法控制主摄可变光圈（恒定锁死 f/2.0）且长焦无系统级防抖加成。 **Huawei（HarmonyOS / NEXT 安卓兼容层）**：缺乏公开独立实测数据，**待真机实测**。 |
| **Sony Xperia** Xperia 1 V / 1 VI / 1 VII | 逻辑主摄 "0" 与物理主摄为 FULL（1 VI 整机标称 FULL，早期机型副摄曾为 LIMITED） | "0"（逻辑融合摄） | **是**（逻辑 "0" 融合 24mm 主摄、16mm 超广、潜望长焦及 1 V 的 ToF），但 1 V（XQ-DQ72）物理子流 \[2, 3, 4\] 被 CameraX 列入排除黑名单 | **是（注意 ID 映射顺序怪癖）**。顶层暴露 0（逻辑 24mm）、1（前置）、2（85–125/170mm 长焦，部分相机引擎与物理主摄做 0↔2 互换映射）、3（16mm 超广）。 | 1 V 后置含 iToF 测距仪（封装于逻辑摄内，不具备独立 RGB 拍照流）；部分旧款 Xperia 顶层曾重复上报两个相同焦距主摄 ID。须按焦距 \+ LOGICAL\_MULTI\_CAMERA 标志识别而非硬编码 ID 号。 | **能（开放度高，连续光变须对齐倍率步进）**。 可直开独立 ID，或推荐在逻辑 "0" 驱动 CONTROL\_ZOOM\_RATIO（0.68x 超广、1.0x 主摄、3.68x–5.22x \[1 V\] 或 3.68x–6.80x \[1 VI/VII\] 驱动潜望镜组连续光学变焦）。 |
| **Motorola / Nothing / ASUS** Edge 50 Pro / Razr、Nothing Phone (2)/(3a)/(3)、Zenfone 10/11 Ultra / ROG 8/9 | LEVEL\_3 或 FULL | "0"（ASUS 存在 "0"→"3" 全功能节点重映射怪癖） | **分化明显**：ASUS 新旗舰与 Moto 部分暴露；Nothing OS 严密封锁辅助镜头；旧 ROG Phone 曾返回空数组 | **普遍为否**。Nothing Phone (3a)/(3) 及 CMF Phone 2 Pro 仅暴露主摄与前置；Moto 传统上隐藏独立超广 ID；ASUS 顶层暴露含帧率受限的克隆逻辑 ID。 | Nothing Phone (3a) Lite 与部分 ROG 机型含 2MP 微距头（1600×1200）；ASUS 存在指向同一 CMOS 但高帧率权限不同的多个 ID（如 Zenfone 9/10 的 0 与 3）。 | **Nothing：否（严重封锁）**！至 Nothing OS 5.0 仍通过 vendor.camera.aux.packagelist \+ SELinux 锁死超广角与长焦，强切即崩溃（仅 Phone 4a 系列起开始解禁）。 **Motorola / ASUS：能**，通过逻辑 "0" 驱动 CONTROL\_ZOOM\_RATIO（Moto 长焦变焦需做步进阻尼防直跳 10x）。 |

### **辅助假镜头与虚拟冗余节点的五步工程清洗管线**

在部分高通 CamX 未收敛固件、中端多摄机型或自定义 ROM 上，直接遍历 getCameraIdList() 或展开 getPhysicalCameraIds() 会混入 ToF 测距头、2MP 景深/微距凑数头、黑白滤镜头、红外人脸识别头或裁切克隆节点，若不过滤会导致焦段栏出现多个 1x 按钮甚至触发 openCamera 闪退。工程侧应在初始化阶段按以下顺序执行五步过滤：

> 1. **校验基础彩色输出能力（剔除 ToF / 纯景深 / 红外镜头）**：检查 CameraCharacteristics.REQUEST\_AVAILABLE\_CAPABILITIES 是否包含 REQUEST\_AVAILABLE\_CAPABILITIES\_BACKWARD\_COMPATIBLE，并验证 LENS\_INFO\_AVAILABLE\_FOCAL\_LENGTHS 与 SENSOR\_INFO\_PIXEL\_ARRAY\_SIZE 非空且数值大于零。例如 Pixel 4 前置红外人脸解锁传感器（ID 6、7）及独立 ToF 模组均因缺失 BACKWARD\_COMPATIBLE 在此步被精准拦截。  
> 2. **剔除原生黑白副摄**：在 API 28+ 检查 REQUEST\_AVAILABLE\_CAPABILITIES\_MONOCHROME，在 API 29+ 同步检查 SENSOR\_INFO\_COLOR\_FILTER\_ARRANGEMENT 是否为 MONO 或 NIR，避免黑白人像测光副摄混入常规彩色焦段列表。  
> 3. **拦截 2MP / 5MP 凑数微距假镜头**：计算 SENSOR\_INFO\_PIXEL\_ARRAY\_SIZE 总像素数，凡总像素 ≤ 2.3MP（典型如 1600×1200 2MP 微距/景深头）直接剔除；对总像素 ≤ 5.2MP（2592×1944）且 LENS\_INFO\_MINIMUM\_FOCUS\_DISTANCE \== 0f（定焦无自动对焦能力）的顶层独立节点一并剔除，防止其因等效焦距接近 24–27mm 而伪装成第二颗 1x 主摄。  
> 4. **同朝向物理靶面与物理焦距聚类去重（剔除三星前置 "3" 与 Pixel 虚拟 Crop "5","6"）**：三星顶层暴露的前置 "3" 是前置物理传感器 "1" 的软件裁切模式（靶面尺寸与像素阵列均缩水）；Pixel 逻辑 "0" 下的物理子摄 "5" 与 "6" 则是主摄与潜望的 2x 传感器内裁切（ISZ）虚拟节点，其物理毫米焦距（LENS\_INFO\_AVAILABLE\_FOCAL\_LENGTHS\[0\]）与母传感器完全一致而申报靶面减半。因此，前置镜头在单屏状态下仅保留物理传感器面积（SENSOR\_INFO\_PHYSICAL\_SIZE 宽 × 高）最大的一颗；后置子摄若与主摄或潜望的物理毫米焦距差值 \< 0.05mm，应归类为母镜头的 ISZ 数码变焦档位而非独立光学镜头。  
> 5. **对齐 CameraX 物理子流黑名单**：对命中 ExcludePhysicalCameraIdQuirk 的机型（如 Galaxy S25/S25U、Xiaomi 15 Pro/Ultra、OPPO Find N3 Flip、Xperia 1 V），仅读取子摄静态 CameraCharacteristics 用于计算 UI 焦段预设倍率，取流阶段严禁调用 OutputConfiguration.setPhysicalCameraId()，统一由逻辑主摄 "0" 的 CONTROL\_ZOOM\_RATIO 驱动切镜。

## **模块二：等效 35mm 焦距计算误差与 HAL 物理切镜倍率阈值表**

线上第 1 类故障（**“UI 显示 5x，但底层死锁在 1x 主摄数码裁切”**），源于应用直接采用传感器全物理宽度与物理焦距的比值来推算切镜倍率：  
\\text{Ratio}\_{\\text{geom}} \= \\frac{f\_{\\text{tele}} / \[span\_69\](start\_span)\[span\_69\](end\_span)W\_{\\text{tele}}}{f\_{\\text{main}} / W\_{\\text{main}}}  
在真实商用手机 HAL 中，上述朴素几何推算与底层实际切镜 CONTROL\_ZOOM\_RATIO 阈值之间横亘着三重系统性偏差。第一重偏差来自**厂商整倍数 UI 档位设计与传感器内预裁切凑整**：为了在系统相机界面呈现整洁的 3x、5x、6x 按钮，OEM 普遍在 HAL 状态机中将切镜门槛设定在整数倍率（如 5.0f 或 3.0f），即便潜望镜头的纯光学物理倍率仅有 4.39x–4.88x 或 2.84x（切入潜望瞬间由 ISP 自动叠加 1.02x–1.14x 的中心微裁切以对齐目标视场）。一旦第三方相机将几何算出的 4.57f 或 2.84f 下发给 CONTROL\_ZOOM\_RATIO，由于未触及 HAL 的 5.0f / 3.0f 触发线，底层便一直停留在主摄数码放大。  
第二重偏差来自 **ACTIVE\_ARRAY\_SIZE 相对 PIXEL\_ARRAY\_SIZE 的有效读出区域缩减**。传感器的默认有效成像区域（SENSOR\_INFO\_ACTIVE\_ARRAY\_SIZE）往往小于包含黑电平校准边或防抖余量的全像素阵列（SENSOR\_INFO\_PIXEL\_ARRAY\_SIZE），部分大底潜望（如荣耀 Magic 6/7 Pro 将约 2.5x–2.6x 光学镜头在大底上裁切输出为 3x）更是重度依赖有效阵列裁剪。根据 Camera2 光学几何规范，真实有效水平物理宽度 W\_{\\text{eff}} 与水平视场角 \\text{FOV}\_x 必须按激活阵列占比修正：  
W\_{\\text{eff}} \= W\_{\\text{physical}} \\times \\frac{\\text{ACTIVE\\\_ARRAY.width}}{\\text{PIXEL\\\_ARRAY.width}}, \\quad \\text{FOV}\_x \= 2 \\arctan\\left(\\frac{W\_{\\text{eff}}}{2f}\\right)  
第三重偏差来自 **35mm 全画幅等效基准的宽高比差异**。全画幅 36mm × 24mm 为 3:2（对角线 \\sqrt{36^2 \+ 24^2} \\approx 43.267\\text{ mm}），而手机传感器多为 4:3（或 Pixel 的 4080×3072 1.328:1）。按对角线等效 f\_{\\text{eq}} \= f \\times (43.267 / \\sqrt{W\_{\\text{eff}}^2 \+ H\_{\\text{eff}}^2}) 与按水平宽度等效计算出的焦距在跨画幅镜头间亦会产生约 0.4%–1.5% 的浮点偏移，若在边界处不做向上吸附，极易因 4.98f \< 5.00f 导致切镜踏空。  
如上图所示，Google Pixel 7–11 Pro 全系潜望模组、OPPO Find X7 Ultra 的 65mm 潜望以及 Sony Xperia 1 V/VI/VII 的 85mm 潜望起点均呈现出明显的负向切镜缺口。其中 2026 年发布的 **Pixel 11 Pro** 将潜望传感器面积从 23.5mm²（1/2.51"）扩大至 32mm²（1/1.95"），但等效焦距由 110mm 缩短至 106mm（相对 24mm 主摄的光学几何倍率降至 4.39x–4.42x），而官方光学变焦档位依旧定义为 5.0x；与之相对，**vivo X200 Ultra** 因主摄由常规 23mm 改为原生 35mm 人文焦段，其 85mm 2 亿像素潜望镜头的切镜倍率随之收敛至 2.4x–2.43x，彻底打破了“潜望必为 3x 或 5x”的硬编码假设。  
下表汇总了八大品牌核心代表机型的光学规格、ACTIVE\_ARRAY 裁切特性、切镜阈值、LOGICAL\_MULTI\_CAMERA\_ACTIVE\_PHYSICAL\_ID 回传表现及暗光/近距回退规律：

| 品牌 / 代表机型 | 标称镜头组（超广 / 主摄 / 中长焦 / 潜望） | 传感器物理尺寸与 ACTIVE\_ARRAY 裁切说明 | 几何推算倍率 vs HAL 实际切镜 CONTROL\_ZOOM\_RATIO 阈值 | ACTIVE\_PHYSICAL\_ID (API 29+) 回传是否可靠 | 暗光 / 近距时 HAL 静默回退主摄裁切的典型行为 |
| :---- | :---- | :---- | :---- | :---- | :---- |
| **Google Pixel 7 Pro** | 13mm 超广 \+ 24mm 主摄 (f=6.81mm) \+ 117mm 5x 潜望 (f=19.0mm) | 主摄 50MP GN1 (1/1.31")，潜望 48MP GM5 (1/2.55")；默认输出均为 4080×3072 (1.328:1) | 超广：\~0.55x（取 ZOOM\_RATIO\_RANGE.lower） 潜望：几何 **4.88x** vs 标准档位 **5.0x** | **可靠，含 300–500ms 异步延迟**（约 20–30 帧预览回调后物理 ID 与 LENS\_FOCAL\_LENGTH 才完成切换） | **动态上浮切点**。Tensor HAL 依据环境照度动态延后切镜点；室内灯光或阴天傍晚常需放大至 5.5x–6.0x 才切入潜望，极暗光下全程锁定主摄数码裁切。 |
| **Google Pixel 8 / 9 / 10 Pro、Pro XL & 9 Pro Fold** | 12–13mm 超广 \+ 24–25mm 主摄 (f=6.90mm) \+ 110–113mm 5x 潜望 (f≈18.0mm) | 主摄 50MP GNK/GNV (1/1.3", 72mm²)，超广与潜望为 48MP IMX858 (1/2.55"–1/2.51", 23.5mm²)；输出 4080×3072（10 Pro Fold 具体靶面待真机实测） | 超广：Pixel 8 为 0.549x，Pixel 10 Pro 为 0.508x 潜望：几何 **4.52x–4.58x** vs 标准档位 **5.0x** | **可靠（同样存在 300–500ms 软切先行、硬切跟进延迟）** | 同上。即使在室内开启全部常规照明，有时仍因 Tensor 测光判定信噪比劣于主摄 2x ISZ（子 ID 5）而在 5.0x 滞留主摄裁切。 |
| **Google Pixel 11 Pro / Pro XL（及 11 Pro Fold）** | 13mm 超广 \+ 24mm 主摄 \+ **106mm** 5x 潜望（11 Pro Fold 为 48MP 主摄，副摄细节待真机实测） | 11 Pro 主摄 50MP (1/1.3", 72mm²)，超广 48MP (1/2.51", 23.5mm²)，潜望升级为 48MP (1/1.95", 32mm²) | 超广：\~0.5x（取 ZOOM\_RATIO\_RANGE.lower） 潜望：几何 **4.39x–4.42x** (106/24) vs 官方档位 **5.0x**（明光下精确静态触发浮点值待真机实测） | **可靠**（沿用 Tensor 逻辑多摄管线） | 11 Pro 潜望最近物理对焦距离为 **32cm**；物距 \< 32cm 近拍或暗光下自动回退至主摄/超广角微距裁切。 |
| **Samsung Galaxy S22 / S23 Ultra** | 13–14mm 超广 \+ 23mm 主摄 (f=6.30mm) \+ 67–70mm 3x \+ 230mm 10x 潜望 (f=27.2mm) | 主摄 108MP / 200MP HP2 (1/1.3") 输出 4000×3000 / 4080×3060；3x 与 10x 均为 10MP IMX754 (1/3.52", 原生阵列 3648×2736) | 超广：0.6x 3x 长焦：几何 2.99x vs HAL **3.0x** 10x 潜望：几何 10.28x vs HAL **10.0x** | **可靠**（逻辑 "0" 在 "2"、"5"、"6"、"7" 之间切换） | 10x 潜望光圈仅 f/4.9，室内或傍晚设 10.0x 高频回退至 3x（ID 6）甚至主摄（ID 5）数码放大；近距对焦受限时同步回退。 |
| **Samsung Galaxy S24 / S25 Ultra（及标准版/Plus/Z Fold 5–8）** | Ultra: 13–14mm (f=2.2mm) \+ 22–24mm (f\[span\_46\](start\_span)\[span\_46\](end\_span)\[span\_49\](start\_span)\[span\_49\](end\_span)=6.3mm) \+ 61–67mm 3x (f=7.9mm) \+ 111–115mm 5x (f=18.6mm)；标准版/Fold 含超广+主摄+3x | S24U/S25U 主摄 HP2 输出 4080×3060；3x 原生 3648×2736（HAL 输出拉齐至 4000×3000 / 4080×3060）；5x 50MP 输出 4080×3060；Fold 5–8 主摄 50MP (8160×6120 合并 4080×3060/4000×3000) | 超广：0.6x（或直开 ID "2" 0.5x） 3x 长焦：几何 2.77x–2.99x vs HAL **3.0x** 5x 潜望（Ultra）：几何 5.06x vs HAL **5.0x** | **可靠**（逻辑 "0" 实时回传 "2" / "5" / "6" / "7"） | S24U NDK 实测 3x 最近对焦 2.5 diopters（**40cm**），5x 最近对焦 1.25 diopters（**80cm**）！物距 \< 80cm 拍桌面物体或暗光下设 5.0x，One UI 静默回退至主摄或 3x 裁切。 |
| **Xiaomi 13 / 14 / 15 Pro & Ultra、Mix Fold 3/4** | Xiaomi 13: 0.7x \+ 1x \+ 3x/3.2x；15 Ultra: 14mm 超广 \+ 24mm 主摄 \+ 72mm (\~3x) \+ 100mm (4.3x 200MP 潜望) | 14U/15U 主摄 1 英寸 LYT-900 (4096×3072)，中长焦 IMX858 (4096×3072)，15U 潜望 200MP 合并输出 4096×3072 | 超广：0.5x–0.7x（取 ZOOM\_RATIO\_RANGE.lower） 中长焦：13/14 系约 3.0x–3.2x，15U 为 **3.0x** (72/24) 潜望：13U/14U/15P 标称 **5.0x**，15U 为 **4.3x** (100mm)（各机型精确切镜浮点值待真机实测） | **骁龙旗舰逻辑 "0" 支持回传**（天玑 T 系列及 Mix Fold 4 回传细节待真机实测） | 虽物理浮动长焦具备微距对焦能力，但在第三方标准逻辑会话暗光场景下，ISP 仍倾向滞留 1 英寸大底主摄裁切以压制暗部噪点。 |
| **OPPO Find X7/X8 Pro & Ultra、OnePlus 12/13、Find N3/N5** | X7U: 14mm \+ 23mm (f=8.67mm) \+ 65mm (f=15.38mm) \+ 135mm (f=22.36mm) X8P: 15mm \+ 23mm \+ 73mm \+ 135mm X7/OP12/13: 超广 \+ 23mm \+ 70–73mm 3x | X7U/X8P/X8U/OP13 主副摄全面采用 50MP 传感器（LYT-900 / LYT-808 / IMX890 / LYT-600 / IMX858），合并输出统一为 4096×3072 | X7U 65mm 潜望：几何 **2.84x** vs 档位 **3.0x**；X8P 73mm 潜望：几何 3.17x vs 标称 3x；135mm 潜望：几何 5.87x–6.03x vs **6.0x**（非白名单包名下实际切镜触发表现及 Find N3/N5 阈值待真机实测） | **受限**。若机型加载 camera.oemlayer.v2.so 屏蔽了 physicalCameraIds（报 \-），则无物理子 ID 回传 | X7U 3x 最近对焦 25cm、6x 为 35cm（X8U 评测记录 3x 支持 10cm 微距而 6x 近摄受限至 95cm）；6x 光圈仅 f/4.3，暗光与近距下高频回退至 3x 或主摄裁切。 |
| **vivo X100/X200 Pro & Ultra、X Fold 3** | X100P: 4.3x 潜望 X100U/X200P: 14–15mm \+ 23mm \+ 85mm (3.7x HP9) X200U: 14mm \+ **35mm** \+ **85mm** (f=22.48mm, 2.4x HP9) | X200U 超广与主摄同为 1/1.28" 50MP LYT-818（等效裁切系数 3.46），潜望为 1/1.4" 200MP HP9（裁切系数 3.75），默认均合并输出 12MP/12.5MP | X100P：**4.3x** X100U & X200P：0.6x / 1.0x / **3.7x** (几何 3.71x) X200U：超广 \~0.4x / 主摄 1.0x (35mm) / 潜望 **2.4x–2.43x**（X Fold 系列精确阈值待真机实测） | **骁龙 Ultra 机型支持回传**；天玑旗舰在部分应用中需同步私有变焦参数，标准回传稳定性待真机实测 | HP9 具备 1/1.4" 大底与 **16cm** 长焦微距对焦能力，近距保持率显著优于 Pixel/Samsung，仅在极暗光或 \< 16cm 时回退主摄。切忌在 X200U 上硬编码 3.7x！ |
| **Honor Magic 6/7 Pro & RSR** | 12–13mm 超广 \+ 23–24mm 主摄 \+ 潜望（Magic 6 Pro 180MP 2.5x；Magic 7 Pro/RSR 200MP 3x） | 潜望采用 1/1.4" 级大底，**物理镜头原生倍率仅约 2.5x–2.6x**，Magic 7 Pro/RSR 通过裁切有效阵列实现 3.0x 标称视场 | 超广：\~0.5x–0.6x 潜望：Magic 6 Pro 为 **2.5x**；Magic 7 Pro/RSR 为 **3.0x**（未裁切原生几何约 2.6x） | 待真机实测 | Magic 7 RSR 潜望光圈达 f/1.88，暗光抗回退能力较强；但标准暗光临界区与近距下仍会回退主摄裁切。 |
| **Sony Xperia 1 V / 1 VI / 1 VII** | 16mm 超广 \+ 24mm 主摄 \+ 连续光变潜望（1 V: 85–125mm；1 VI & 1 VII: 85–170mm） | 主摄 IMX888 为 52MP 多画幅总阵列（4:3 有效 48MP），Camera2 暴露固定 4:3 12MP (4000×3000)；潜望 1/3.5" 12MP (4000×3000)；1 VII 超广升级 1/1.56" 48MP 合并 12MP | 超广：**0.68x** 潜望起点：几何 3.54x (85/24) vs HAL **3.68x**！ 潜望终点：1 V 几何 5.21x vs HAL **5.22x**；1 VI/VII 几何 7.08x (170/24) vs HAL **6.80x** | **可靠** | **典型阈值踏空陷阱**：若按宣传页 3.5x 下发 3.50f，因未达 3.68f 切镜步进，将停留在 24mm 主摄数码裁切；跨越 3.68f 后镜组方可执行无损连续光学变焦。 |
| **ASUS / Motorola / Nothing** | Zenfone 11U / ROG 8P: 12.7mm \+ 23.8–24mm \+ 65.3mm (3x) Nothing 3a Pro / 3: 超广 \+ 主摄 \+ 3x 长焦 Moto Edge 50 Pro: 超广 \+ 主摄 \+ 3x 长焦 | Zenfone 11U 主摄 1/1.56" IMX890 (50MP)，3x 长焦 1/3.2" (32MP)；Nothing 3 主摄 OV50H，3x 为 JN5 | Zenfone 11U / ROG 8P 3x：几何 2.72x (65.3/24) vs 标称 **3.0x**（Moto 与 ASUS 精确 HAL 切镜浮点值及 ACTIVE\_PHYSICAL\_ID 回传待真机实测；Nothing 辅助头对第三方锁死） | 待真机实测 | Nothing OS 5.0 及以下非白名单包名完全无法切出主摄；Moto 在第三方变焦时存在阻尼异常易直跳 10x 的现象。 |

## **模块三：主流传感器（12MP / 12.5MP / 16MP / 50MP / 64MP / 200MP）Camera2 精确输出尺寸与宽高比全表**

线上第 2 类与第 3 类故障（**“成片分辨率跌落至 2–3MP 糊图或误触 50MP/200MP 慢拍 OOM”** 与 **“多画幅预览/成片视场错位”**），源于 Quad-Bayer（四合一）、Nona-Bayer（九合一）及 Tetra²pixel（十六合一）传感器在 Camera2 中的双层流配置机制与非标像素对齐。  
在 Android 12（API 31）及更高版本中，标准 HAL 将传感器置于默认合并模式（SENSOR\_PIXEL\_MODE\_DEFAULT），通过常规 SCALER\_STREAM\_CONFIGURATION\_MAP 暴露 10MP–16MP 像素合并尺寸，而将未合并的 48MP / 50MP / 64MP / 200MP 全尺寸单独隔离至 SCALER\_STREAM\_CONFIGURATION\_MAP\[span\_125\](start\_span)\[span\_125\](end\_span)\_MAXIMUM\_R\[span\_126\](start\_span)\[span\_126\](end\_span)ESOLUTION（且三星 One UI、Google Pixel、Sony Xperia 及加载 camera.oemlayer.v2.so 的 OnePlus 新固件普遍在标准 Camera2 中隐藏或限制 MAXIMUM\_RESOLUTION JPEG 直出）。然而，**不同传感器家族合并后的“12MP 级”精确长宽涵盖了 4000×3000、4032×3024、4080×3060、4080×3072、4096×3072 五种不同规格，64MP 四合一合并更达到 4608×3456 / 4624×3468**，同时部分旧款或中端固件仍将 64MP（如 Redmi Note 9 Pro 9280×6944）或 50MP（8160×6144）直接混入常规 Map。

### **1\. 主流传感器 Camera2 输出分辨率与五画幅精确规格表**

下表详列了主流传感器在常规 SCALER\_STREAM\_CONFIGURATION\_MAP（含 getHighResolutionOutputSizes）与 API 31+ MAXIMUM\_RESOLUTION 模式下的精确像素规格。需特别注意：**表中带 \* 标记的 3:2 与高像素 1:1 尺寸，在绝大多数手机的 HAL StreamConfigurationMap 中并不原生提供**（例如 Pixel 9 Pro / 10 Pro 原生 Map 完全不提供任何 3:2 档位，1:1 档位最大仅提供 1920×1920 的 3.68MP 缩水尺寸）；它们代表**从原生 4:3 主流输出帧按偶数像素对齐执行同心内接裁剪（Inscribed Crop）后的精确几何规格**。  
\| 传感器类别与典型芯片（代表机型） \| 模式归属 (DEFAULT vs MAX\_RES) \| 原生 4:3 精确 JPEG 尺寸 (百万像素 / 精确宽高比) \| 3:2 尺寸（横向满宽内接 / 竖屏 2:3 旋转对应） \| 16:9 精确尺寸（HAL 原生或满宽内接） \| 1:1 精确尺寸（满短边内接 vs HAL 常见缩水档） \| 推荐匹配的 4:3 预览 SurfaceTexture 尺寸 \| \| :--- \| :--- \| :--- \| :--- \| :--- \| :--- \| :--- \| \| **10MP 独立 3x 长焦** Sony IMX754 / S5K3K1（Galaxy S22–S25 全系、Z Fold 5–7 3x 子摄） \| 常规 DEFAULT（原生无合并） \| **3648 × 2736** (9.98 MP, 1.3333) \| 3648 × 2432\* \| 3648 × 2052 \| 2736 × 2736\* \| 1440 × 1080 或 1920 × 1440 \| \| **12MP 标准原生 / 48MP 合并** IMX563 / IMX650 / IMX888 合并 / 三星通用兼容档（Xperia 1 V–VII 全焦段、三星超广角与兼容档） \| 常规 DEFAULT \| **4000 × 3000** (12.00 MP, 1.3333) \| 4000 × 2666\* \| 4000 × 2250 或 3840 × 2160 \| 3000 × 3000*（部分旧 HAL 报 2976 × 2976） \| 1440 × 1080 或 1920 × 1440 \| \| **12.2MP Dual-Pixel 原生 / 兼容档** IMX363 / IMX555 / Pixel 全系第二顺位兼容档 \| 常规 DEFAULT \| **4032 × 3024** (12.19 MP, 1.3333) \| 4032 × 2688* \| 4032 × 2268 或 3840 × 2160 \| 3024 × 3024\* \| 1440 × 1080 或 1600 × 1200 \| \| **12.5MP 三星系四合一 / 十六合一** 50MP GN3 / 200MP HP2 / HP9（S23U/S24U/S25U、S22–S25、Z Fold 5–8、部分 vivo） \| 常规 DEFAULT（4-in-1 / 16-in-1） \| **4080 × 3060** (12.48 MP, **1.3333** 严格 4:3) \| 4080 × 2720\* \| 4080 × 2294\* 或 3840 × 2160 \| 3060 × 3060\* \| 1440 × 1080（注意 S24U 预览最高常用 1080p 级流） \| \| **12.53MP Google Pixel Tensor 合并** 50MP GN1 / GNK / GNV & 48MP IMX858 Tensor 输出（Pixel 7/8/9/10/11 Pro 全焦段） \| 常规 DEFAULT（4-in-1） \| **4080 × 3072** (12.53 MP, **1.3281** 即 170:128！) \| 4080 × 2720\* \| 4080 × 2296、4032 × 2268 或 3840 × 2160 \| 3072 × 3072（Pixel 9 Pro 原生 Map 仅报 1920×1920） \| 1440 × 1080 或 1920 × 1440（Shader 需补偿 0.39% 比例微差） \| \| **12.58MP Sony / OV 系 50MP 四合一** IMX989 / LYT-900 / LYT-818 / LYT-808 / IMX890 / OV50H（Xiaomi 13–15 全系、Find X7/X8、OnePlus 12/13、vivo X100/200、Nothing 2/3） \| 常规 DEFAULT（4-in-1） \| **4096 × 3072** (12.58 MP, 1.3333) \| 4096 × 2730\* \| 4096 × 2304 或 3840 × 2160 \| 3072 × 3072\* \| 1440 × 1080 或 1920 × 1440 \| \| **16MP（64MP 四合一合并）** OV64B / ISOCELL GW1 / GW3 / IMX686（Find X7 标准版 3x、Realme / Redmi 及部分副摄） \| 常规 DEFAULT（部分机型置于 HighResolution 列表） \| **4608 × 3456** (15.93 MP) 或 **4624 × 3468** (16.04 MP, 1.3333) \| 4608 × 3072\* / 4624 × 3082\* \| 4608 × 2592\* / 4624 × 2600\* 或 3840 × 2160 \| 3456 × 3456\* / 3468 × 3468\* \| 1440 × 1080 \| \| **48MP / 50MP 未合并全尺寸** IMX858 (8000×6000)、三星 GN3 (8160×6120)、Pixel GN1/GNK (8160×6144)、Sony/OV (8192×6144) \| MAXIMUM\_RESOLUTION（少数旧 HAL 混入 DEFAULT） \| **8000 × 6000** (48.0 MP) **8160 × 6120** (49.9 MP) **8160 × 6144** (50.1 MP) **8192 × 6144** (50.3 MP) \| 8000 × 5332\* \~ 8192 × 5460\* \| 8160 × 4592 / 8192 × 4608 \| 6000 × 6000\* \~ 6144 × 6144\* \| **常规模式禁选**（须设 SENSOR\_PIXEL\_MODE\_MAXIMUM\_RESOLUTION，且不可与普通非超高像素流同帧混发） \| \| **64MP / 200MP 未合并全尺寸** OV64B/GW1 (9248×6936 / 9280×6944)、三星 HP2/HP3/HP9 (16320×12240) \| MAXIMUM\_RESOLUTION（Redmi Note 9 Pro 混入 DEFAULT 触发故障） \| **9248 × 6936** (64.1 MP) **9280 × 6944** (64.4 MP) **16320 × 12240** (199.8 MP) \| 9248 × 6164\* / 16320 × 10880\* \| 9248 × 5202\* / \[span\_25\](start\_span)\[span\_25\](end\_span)\[span\_29\](start\_span)\[span\_29\](end\_span)16320 × 9180\* \| 6936 × 6936\* / 12240 × 12240\* \| **严禁默认启用**（单张 JPEG 20–40MB、ARGB 解码高达 799MB、无多帧合成且快门极慢） \|

### **2\. 高画质标准输出选型策略与五画幅 FOV 零误差对齐规范**

为同时阻断“跌落 2–3MP 低清档”与“误选 50MP/200MP 慢拍 OOM 档”，高画质标准输出应锁定在 **10MP–16MP 像素合并甜点带（核心主力旗舰集中在 12MP–16MP，长边像素区间 \[3400px, 4700px\]，主力峰值 \[4000px, 4624px\]）**。在查询候选集时，必须将 StreamConfigurationMap.getOutputSizes(ImageFormat.JPEG) 与 API 23+ getHighResolutionOutputSizes(ImageFormat.JPEG) 取并集——因为在 Realme RMX3472 等机型上，常规列表最大仅返回 3264×2448（8MP），而真正的四合一 16MP 原生输出 4624×3468 被归入了 getHighResolutionOutputSizes（代表高帧耗时 \> 50ms 的常规模式高分档，绝非 API 31 的 SCALER\_STREAM\_CONFIGURATION\_MAP\_MAXIMUM\_RESOLUTION）。同时，4:3 比例过滤器严禁使用 width \* 3 \== height \* 4 的整数等式，必须放宽至 abs((longEdge.toDouble() / shortEdge) \- 4.0 / 3.0) \<= 0.015，以囊括 Google Pixel 全系 4080×3072（比例 1.328125）的 Tensor ISP 原生尺寸。当独立超广角（如 8MP 3264×2448）或前置镜头在 \[34\[span\_293\](start\_span)\[span\_293\](end\_span)00px, 4700px\] 第一梯队无匹配项时，再平滑降级至 \[2400px, 3399px\] 第二梯队取最大值，从而彻底消灭跳跃式退化至 2048×1536 的现象。  
在多画幅切换与预览视场（FOV）对齐方面，Camera2 HAL 的底层裁剪契约规定：每个输出流均以 SCALER\_CROP\_REGION（或 CONTROL\_ZOOM\_RATIO 对应的有效激活阵列）为基准，在硬件 Scaler 中各自做最小化中心裁切（Letterbox 或 Pillarbox）以匹配目标 Surface 的宽高比。如果应用在切换 16:9、3:2、1:1 时动态重配不同比例的预览 SurfaceTexture 与 JPEG ImageReader，不仅每次切画幅都会因重建 CameraCaptureSession 产生 300–600ms 黑屏卡顿，还会掉入三大陷阱：一是多款机型根本没有 3:2 JPEG 档位，或 1:1 仅有 1920×1920 低清档；二是部分机型在 1920×1440 等特定预览/分析尺寸下存在画面冻结 Bug（如 AOSP Issue 365877975）；三是部分三星机型在非原生比例多流并发时会触发 ExtraCroppingQuirk，导致预览与成片裁切区域不一致。  
实现五画幅零延迟切换且确保预览与成片 FOV 严格重合的最稳健工程方案，是将底层 CameraCaptureSession 恒定锁定在**原生 4:3 预览流（优先选择 1440×1080，高分屏可选经安全验证的 1600×1200）+ 原生 4:3 黄金区间 JPEG 流**。在此基础上，需严格区分竖屏握持（后置传感器 SENSOR\_ORIENTATION \= 90°，屏幕摆正后原生画面呈竖幅 3:4，宽高比 0.75）下的 2:3 与 3:2 语义：当用户竖屏选择 **2:3 竖画幅**（目标宽高比 0.6667 \< 0.75）时，裁剪框保留完整竖向长边（如 4096px）、仅左右微裁短边至 2730px（2730×4096，11.18MP，传感器面积利用率 88.9%）；当用户竖屏强制选择 **3:2 横画幅框**（目标宽高比 1.50 \> 0.75，即在竖屏中央开一扇横向复古取景窗）时，裁剪框只能保留竖屏短边全宽（3072px）、上下裁切高度至 2048px（3072×2048，6.29MP，利用率 50%），而一旦陀螺仪检测到手机横置握持（0°/180°），3:2 则自动贴合传感器长边扩展为 4096×2730（11.18MP）。设按屏幕握持方向旋转摆正后的原生图像宽高为 W\_{\\text{rot}} \\times H\_{\\text{rot}}，目标画幅宽高比为 R\_{\\text{target}}，预览 Shader 视口与成片 BitmapRegionDecoder / 无损 JPEG 裁剪共享以下归一化同心内接计算式（对于 Pixel 4080×3072 与 1440×1080 预览之间 0.39% 的原生宽高比微差，预先以两者的交集比例做一次基准 UV 归一化即可消除边缘像素级视差）：

\\text{若 } \\frac{W\_{\\text{rot}}}{H\_{\\text{rot}}} \> R\_{\\text{target}}: \\quad W\_{\\text{crop}} \= 2 \\left\\lfloor \\frac{H\_{\\text{rot}} \\cdot R\_{\\text{target}}}{2} \\right\\rfloor, \\quad H\_{\\text{crop}} \= H\_{\\text{rot}} \\text{若 } \\frac{W\_{\\text{rot}}}{H\_{\\text{rot}}} \\le R\_{\\text{target}}: \\quad W\_{\\text{crop}} \= W\_{\\text{rot}}, \\quad H\_{\\text{crop}} \= 2 \\left\\lfloor \\frac{W\_{\\text{rot}} / R\_{\\text{target}}}{2} \\right\\rfloor

## **模块四：画质保护与 OEM 红线矩阵（RAW / HDR+ / Camera2 Extensions / ISP 参数）**

第三方相机在安卓端出现“宽容度崩塌、暗部彩噪剧增或锐化涂抹失真”，核心诱因通常不是缺乏私有算法，而是**在常规会话中混绑了 RAW\_SENSOR 输出流，或下发了破坏 OEM 多帧管线的 CaptureRequest 参数，亦或是忽略了 Android 12+ 的 Camera2 Extensions 官方多帧通道**。

### **1\. 八大品牌 ISP 管线保护、RAW 互斥与 Camera2 Extensions 矩阵**

| 品牌 | 逻辑摄挂载 RAW\_SENSOR 的后果与红线 | Camera2 Extensions (API 31+) 官方支持机型范围 | Extensions 与自定义 OpenGL ES 预览 / 手动曝光的冲突边界 | TEMPLATE\_STILL\_CAPTURE 安全 ISP 参数组合与专有禁忌 |
| :---- | :---- | :---- | :---- | :---- |
| **Google Pixel** (7–11 Pro / Fold) | **阻断扩展多帧与跨分辨率切镜**。 1\. CameraExtensionSession（承载官方开放的 HDR/NIGHT/AUTO 合成）完全不支持 RAW\_SENSOR，添加即抛 IllegalArgumentException。 2\. 标准会话下主摄（50MP）与副摄（48MP）原始阵列尺寸不同，绑定单尺寸 RAW\_SENSOR 会导致逻辑多摄无法切入副摄（API 31+ 必须改用 MultiResolutionImageReader）。（另注：Pixel 9 Pro 仅开放 10-bit RAW10，Pixel 10 Pro 起开放 12-bit DCG RAW12）。 | **全系标杆支持**。Google 官方支持表覆盖 Pixel 6–9 全系（含 9 Pro / Pro XL / Pro Fold / Pixel Fold），Pixel 10/11 原生支持 Android 16/17 Extensions（覆盖 AUTO、HDR、NIGHT、BOKEH、FACE\_RETOUCH）。 | 1\. **OpenGL 预览**：支持将 OpenGL SurfaceTexture 包装为 Surface 传入 ExtensionSessionConfiguration（分辨率须取自 getExtensionSupportedSizes(ext, SurfaceTexture.class)），但 setRepeatingRequest **仅允许绑定 1 个 Target**（禁止同时挂 YUV 分析流）。 2\. **手动控制**：**强冲突**！仅 getAvailableCaptureRequestKeys() 声明的少量键（如变焦、曝光补偿、JPEG\_QUALITY）生效，手动 ISO/快门、AE/AWB Lock、手动对焦与微距闪光均被底层扩展强制接管或禁用。 | 标准会话保持 EDGE\_MODE\_HIGH\_QUALITY、NOISE\_REDUCTION\_MODE\_HIGH\_QUALITY、COLOR\_CORRECTION\_ABERRATION\_MODE\_HIGH\_QUALITY 及默认 CONTR\[span\_27\](start\_span)\[span\_27\](end\_span)\[span\_31\](start\_span)\[span\_31\](end\_span)OL\_ENABLE\_ZSL \= true。 **致命红线**：严禁在 CONTROL\_AE\_LOCK \= true 状态下发送 CONTROL\_AE\_PRECAPTURE\_TRIGGER \= START，否则 Tensor（及 Exynos/骁龙）3A 状态机死锁，传感器增益钉死最大值导致成片永久死白过曝！ |
| **Samsung** (S22–S25U, Fold 5–8, Flip 5–8) | **锁死逻辑切镜并损失多帧合成**。 1\. 逻辑 "0" 仅暴露合并后的 12.5MP (4080×3060) RAW；挂 RAW\_SENSOR 会阻断多帧堆栈且无法在逻辑摄上无缝切入 3x/5x 潜望。 2\. S25 Ultra 首发固件 Camera2 副摄 RAW 流存在异常；Z Fold 8 隐藏主摄节点 56 仅支持 RAW\_SENSOR/RAW\_PRIVATE 而不支持 RAW10。 | **全主力线覆盖**。官方列表涵盖 S20–S25 / S25+ / S25 Edge / S25 Ultra、Z Fold 2–6 及 Z Flip 3–6 等。在非专业手动模式下接入 EXTENSION\_AUTO / HDR / NIGHT 是获取三星原生多帧动态范围的首选方案。 | 遵守 Android 标准 CameraExtensionSession 单预览流与自动曝光约束。注意：部分三星新固件在频繁解绑重绑（Rebind）Extensions 会话后偶发拍照超时（已被 CameraX 专项修复），切换扩展模式时务必等待旧会话 onClosed() 回调完成。 | **严禁在三星上自建 TEMPLATE\_ZERO\_SHUTTER\_LAG 重处理管线**（S22 / S24 / S25 / S25U / Fold4 / Fold6 全部命中 ZslDisablerQuirk）。保持 NOISE\_REDUCTION 与 EDGE\_MODE 为 HIGH\_QUALITY（仅远古 Galaxy S7 需设 EDGE\_MODE\_OFF 规避蠕虫伪影，现代机型设 OFF 会导致满屏彩噪）。 |
| **Xiaomi** (13–15 Pro/Ultra, Mix Fold 3/4) | **底层强制关闭多帧降噪（MFNR）**！ 专业相机实测证实，在 MIUI / HyperOS 上只要会话包含 RAW 格式流，**硬件多帧降噪（MFNR）即被停用**，同出的相机 JPEG 暗部信噪比大幅劣化。（另注：15 Ultra 在 HyperOS 3 下可用 current\_mode=3 开启免 Root 14-bit DCG RAW，但传入旧 HyperOS 2 的 4/6 会直接导致相机启动失败）。 | **高度开放**。官方列表覆盖 Xiaomi 13 / 13 Ultra / 13T / 14 / 14 Pro / 14 Ultra / 14T / 15 / 15 Pro / 15 Ultra、MIX Fold 3 / 4、MIX Flip（Android 14+ 还可通过 Extensions 拍出 Ultra HDR 图像）。 | 同标准 CameraExtensionSession 约束。当用户切入手动 ISO / 快门模式时，必须退出 CameraExtensionSession 切回标准 CameraCaptureSession。此外小米开发者文档指明：开启 HDR 或超级夜景会自动关闭 ZSL，且夜景模式严禁开启闪光灯。 | 1\. 手动指定 ISO 拍照时须采用 TEMPLATE\_STILL\_CAPTURE。 2\. **严禁下发自定义 TONEMAP\_MODE 曲线**！高通 CamX HAL（如 Redmi Note 13 Pro Garnet 等）在自定义 Tonemap 下 AE 测光会持续向暗处漂移，Lut/曲线一律在 OpenGL 或成片后处理执行。 3\. 小米 14 / 15 全系严禁盲传私有 Vendor Session Mode，否则直接引发 HAL 崩溃。 |
| **OPPO / OnePlus / Realme** (Find X7/X8, Find N3, OP 12/13) | **会话直接崩溃或不出流（最高危红线）**！ 1\. OnePlus 13 实测在逻辑主摄 "0" 上请求 RAW\_SENSOR **完全不工作**。 2\. OPPO 高通 CamX HAL 同时绑定 Preview \+ RAW\_SENSOR \+ JPEG 会直接报错 \-38 Unsupported set of inputs/outputs（命中 SimultaneousRawJpegNotSupportedQuirk）。 | **旗舰全面覆盖**。官方列表涵盖 Find X7 / X7 Ultra、Find X8 / X8s / X8 Ultra、Find N3 Flip、Reno 11/12、OnePlus 12 / 13 / Ace 3、Realme GT5 Pro。 | 同标准 CameraExtensionSession 约束。自动拍照模式强烈建议启用 EXTENSION\_AUTO 或 EXTENSION\_HDR 以调动 ColorOS HyperTone 多帧融合能力。 | 常规会话绝不挂 RAW；即便在专业 RAW 模式下，OPlus 系也必须采用**纯 Preview \+ RAW\_SENSOR 双流**（若需 JPEG+DNG 同出，由 App 从 RAW 软冲印生成 JPEG，切勿双绑 HAL RAW+JPEG 流）。此外 AWB 开启时切勿将暗角校正（SHADING\_MODE）设为 OFF，以防触发高通分屏偏色 Bug。 |
| **vivo / iQOO** (X100/X200 Pro/Ultra, X Fold 3\) | 挂载 RAW 流会旁路多帧堆栈算法，且在天玑版（如 X200 Pro）上 RAW 流帧率上限锁死 30fps。 | **覆盖 X100 全系与折叠屏**。官方列表包含 vivo X90 / X100 / X100 Pro / X100 Ultra、X Fold3、V30 Pro（X200 系列 Extensions 暴露情况待真机实测）。 | 同标准 CameraExtensionSession 约束。 | 保持 TEMPLATE\_STILL\_CAPTURE 默认 HIGH\_QUALITY 降噪、锐化与色差校正组合。部分中端骁龙 vivo 机型底层强制常开预览/视频 MFNR，无法通过标准键值彻底关停。 |
| **Honor / Huawei** (Magic 6/7 Pro/RSR) | Honor 支持主摄与潜望 RAW 流，但无系统多帧合成；且当请求帧率 \> 48fps（如 50/60fps）时，RAW 容器会在 4:3 与 16:9 之间异常跳变损坏（≤ 30fps 稳定）。 | **Honor 全面支持**。官方列表覆盖荣耀 Magic 5 / 6 / 6 Pro / 7 / 7 Pro、Magic V2 / V3 及数字 200/300/400 系列（且支持 Extensions Ultra HDR）。华为兼容侧不支持标准新 Extensions。 | 同标准 CameraExtensionSession 约束。因荣耀对第三方锁死主摄 f/2.0 光圈，接入 EXTENSION\_NIGHT / HDR 是补偿弱光进光量的核心手段。 | 预览请求切勿强设 \[24, 24\] 固定 24fps 帧率区间（部分 Magic 旗舰设 24p 会直接崩溃或丢失半幅画面，应使用 \[15, 30\] 或 \[30, 30\]）。 |
| **Sony Xperia** (1 V / 1 VI / 1 VII) | 挂 RAW 会停用 MFNR，且每次变更分辨率必须重开 CameraDevice；Sony 原生 RAW 暗角校正质量较差（建议在 DNG 冲印管线中自行做暗角标定）。 | **Xperia 1 VI 正式列入官方支持表**（1 V 未列入；1 VII 继承情况待真机实测）。 | **Sony 最致命画质红线**：若未注入 com.sonymobile.\* 三个私有激活 Tag（vagueControlMode=1、usecase=1、yuvFrameDrawMode=1，且 1 V 要求 Byte 类型、1 IV 要求 Int32，类型错配即被静默丢弃），标准 Camera2 HAL **会彻底旁路 EXCAL → BIONZ XR 图像处理器**，直接吐出未经多帧处理的素帧 ！因此在 1 VI+ 上优先开启 CameraExtensionSession 是合规激活 BIONZ XR 的关键路径。 | 标准 TEMPLATE\_STILL\_CAPTURE 下保持 HIGH\_QUALITY 组合；注意从手动白平衡（Manual WB）切回自动白平衡（Auto WB）时需重开相机或重建会话，否则易残留冷色调偏色 Bug 。 |
| **Motorola / Nothing / ASUS** | 遵循高通/MTK 通用规律：挂 RAW 关闭多帧降噪；Nothing 辅助镜头不可取 RAW。 | **Nothing 与 Moto 支持，ASUS 缺席**。官方列表含 Nothing Phone (1)/(2)/(2a)/(3a)、CMF Phone 1 及 Moto Edge 50 Pro / Fusion；ASUS 未列入。 | **机型崩溃红线**：Motorola razr 5G 启用 EXTENSION\_BOKEH 会导致**预览永久黑屏**（已被 CameraX 硬编码拉黑禁用）！ | 全部品牌统一遵守 TEMPLATE\_STILL\_CAPTURE 默认 HIGH\_QUALITY 参数；此外**在所有机型上当 CONTROL\_ZOOM\_RATIO \> 1.0f 时强制设 JPEG\_QUALITY \= 100**（1.0x 时设 95），避免数码裁切放大 JPEG 8×8 离散余弦块伪影。 |

### **2\. AOSP CameraX camera-camera2 核心机型 Quirk 清单**

Google CameraX 团队在 AOSP androidx/camera/camera2/.../compat/quirk/ 目录下沉淀了大量针对 OEM HAL 缺陷的真机兼容规则。独立 Camera2 应用无需绑定 CameraX 框架，但建议将以下 8 项与多摄拓扑、尺寸、视场裁切及画质强相关的核心 Quirk 同步至自研硬件兼容层：

| CameraX Quirk 类名 | HAL 故障机理与线上表现 | 受影响代表品牌与机型（AOSP 源码记录） | 自研 Camera2 引擎落地规避方案 |
| :---- | :---- | :---- | :---- |
| **ExcludePhysicalCameraIdQuirk** | 逻辑多摄虽上报了 physicalCameraIds，但直接配置物理子流会导致会话挂起超时、断连或不出帧。 | **Samsung** S25 Ultra (SM-S938: 2,3,4)、S25 (SM-S931: 2,3,4)、S24 (SM-S921: 2,6)、Z Fold 6 (SM-F956/F966: 2,5,6；F968: 2,3,4)、Z Flip 6 (F741: 2,5；F766: 2,3,4)；**Xiaomi** 15 Pro (24129PN74: 2,3,4)、15 Ultra (25010PN30: 2,3,4)；**OPPO** Find N3 Flip (PHT110: 2,3)、Find N2 Flip (CPH2437: 2)；**Sony** Xperia 1 V (XQ-DQ72: 2,3,4)；**Pixel** 4 (6,7)。 | 仅读取物理子 ID 的 CameraCharacteristics 用于光学焦段推算，严禁对黑名单 ID 调用 OutputConfiguration.setPhysicalCameraId()，统一走逻辑摄 CONTROL\_ZOOM\_RATIO。 |
| **ExcludedSupportedSizesQuirk** | StreamConfigurationMap 虚报未调通尺寸，选中后预览卡死、图像严重扭曲畸变或直接闪退。 | **Redmi** Note 9 Pro (joyeuse ID "0" 的 9280×6944 JPEG)；**Samsung** Z Fold 4（展开态前置特定畸变 YUV 尺寸）、SM-A057G、J7 系列；**OnePlus** 6/6T (4000×3000)；部分机型 1920×1440 YUV 冻结（Issue 365877975）。 | 通过 \[3400px, 4700px\] 黄金合并区间天然拦截 9280×6944 等超高像素故障档，并对已知畸变预览/YUV 尺寸建立表驱动剔除过滤器。 |
| **ZslDisablerQuirk** | 开启应用层 TEMPLATE\_ZERO\_SHUTTER\_LAG（PRIVATE 重处理）会导致拍照卡死，或并发流出现 U/V 色度通道反转（画面变蓝绿）。 | **Samsung** Galaxy S22 系列、S24 系列、**S25 / S25 Ultra**、Z Fold 4、**Z Fold 6**；**Xiaomi** Mi 8、Redmi Note 12 系列 (topaz / tapas)。 | 放弃在第三方层自建 PRIVATE ZSL 重处理环，统一使用标准 TEMPLATE\_STILL\_CAPTURE 或官方 CameraExtensionSession 。 |
| **SimultaneousRawJpegNotSupportedQuirk** | Qualcomm CamX HAL 无法同时承载预览 \+ 最大尺寸 RAW\_SENSOR \+ 最大尺寸 JPEG 三流，直接返回 \-38 错误码。 | **OPPO** Reno10 Pro 5G (CPH2525 / op56dbl1) 及同架构 ColorOS / OxygenOS CamX 平台机型。 | 常规拍照不绑 RAW；专业 DNG 模式下在 OPlus 系仅绑 Preview \+ RAW\_SENSOR 双流，由应用层从 RAW 软编码导出伴生 JPEG 。 |
| **ExtraCroppingQuirk** | 绑定非原生比例或特定尺寸的 PRIV/YUV/JPEG 多流时，三星 HAL 内部施加隐式非对称裁切，破坏预览与成片 FOV 一致性。 | **Samsung** 多款 One UI 设备（自早期 SM-G 系列延续的 Scaler 裁切兼容策略）。 | 坚持“单一原生 4:3 预览流（1440×1080）+ 原生 4:3 JPEG 流”，绝不混绑 16:9 预览与 4:3 拍照流。 |
| **ImageCapturePixe\[span\_355\](start\_span)\[span\_355\](end\_span)\[span\_357\](start\_span)\[span\_357\](end\_span)lHDRPlusQuirk** | 早期 Pixel 需显式平衡 CONTROL\_ENABLE\_ZSL 以控制底层 HDR+ 合成触发与快门延迟。 | **Google** Pixel 早期世代（Pixel 2/3 XL 等；API 26+ 现代 Pixel 在 TEMPLATE\_STILL\_CAPTURE 下默认开启 ZSL 即可触发底层多帧合成）。 | 在 Pixel 标准拍照请求中勿将 CONTROL\_ENABLE\_ZSL 设为 false，或直接走 CameraExtensionSession (EXTENSION\_AUTO/HDR)。 |
| **JpegHalCorruptImageQuirk** | 极少数 HAL 硬件 JPEG 编码器偶发吐出纯绿或纯单色损坏文件。 | 部分特定 Samsung 骁龙载体型号（如 heroqltevzw 等 FULL/LEVEL\_3 设备）。 | 在 JPEG 解码落盘前做极轻量级文件头与尾部 0xFFD9 / 采样点色度校验，异常时可提示重试或走 YUV 软编码兜底。 |
| **TorchIsClosedAfterImageCap\[span\_323\](start\_span)\[span\_323\](end\_span)\[span\_325\](start\_span)\[span\_325\](end\_span)turingQuirk** | 开启 FLASH\_MODE\_TORCH 常亮补光时，触发一次静态拍照后 HAL 擅自关闭补光灯。 | **Redmi** Note 系列等多款机型（如 Issue 377144569）。 | 若 UI 处于常亮手电补光态，在拍照 onCaptureCompleted 回调后检查并重新在预览 Repeating Request 中补发 FLASH\_MODE\_TORCH。 |

## **模块五：可直接落地的工程化自适配规范与诊断埋点清单**

### **1\. “通用特征推算优先 \+ 最小化 OEM Quirk 兜底表”核心适配伪代码**

以下架构级 Kotlin 策略将**物理假镜头去噪、有效激活阵列等效焦距推算、HAL 切镜阈值向上吸附、三阶黄金分辨率匹配、单 4:3 流 \+ OpenGL 同心画幅映射、以及安全会话物理隔离**封装为无侵入式自适配引擎：  
`// ============================================================================`  
`// 1. 最小化 OEM Quirk 兜底表（仅处理纯静态 CameraCharacteristics 无法推导的 HAL 硬编码行为）`  
`// ============================================================================`  
`object OemCameraQuirks {`  
    `// 同步 AOSP ExcludePhysicalCameraIdQuirk：禁止直绑 OutputConfiguration.setPhysicalCameraId 的机型前缀`  
    `private val EXCLUDE_PHYSICAL_STREAM_MODELS = mapOf(`  
        `"SM-S938" to setOf("2", "3", "4"),   // Galaxy S25 Ultra`  
        `"SM-S931" to setOf("2", "3", "4"),   // Galaxy S25`  
        `"SM-S921" to setOf("2", "6"),        // Galaxy S24`  
        `"SM-F956" to setOf("2", "5", "6"),   // Galaxy Z Fold 6 (Global)`  
        `"SM-F966" to setOf("2", "5", "6"),   // Galaxy Z Fold 6 (US)`  
        `"SM-F968" to setOf("2", "3", "4"),   // Galaxy Z Fold 6 Ultra`  
        `"SM-F741" to setOf("2", "5"),        // Galaxy Z Flip 6 (Global)`  
        `"SM-F766" to setOf("2", "3", "4"),   // Galaxy Z Flip 6`  
   `[span_91](start_span)[span_91](end_span)     "24129PN74" to setOf("2", "3", "4"), // Xiaomi 15 Pro`  
        `"25010PN30" to setOf("2", "3", "4"), // Xiaomi 15 Ultra`  
        `"PHT110" to setOf("2", "3"),         // OPPO Find N3 Flip`  
        `"CPH2437" to setOf("2"),             // OPPO Find N2 Flip`  
        `"XQ-DQ72" to setOf("2", "3", "4")    // Sony Xperia 1 V`  
    `)`

    `// HAL 物理切镜倍率向上吸附对齐（解决几何推算 4.39x-4.88x < HAL 5.0x 等死锁陷阱）`  
    `fun alignToHalSwitchThreshold(manufacturer: String, rawGeomRatio: Float): Float {`  
        `val mfg = manufacturer.lowercase()`  
        `return when {`  
            `// Google Pixel 7-11 Pro 潜望：几何倍率 4.39x~4.88x，标准切镜档位恒对齐至 5.0f`  
            `mfg == "google" && rawGeomRatio in 4.20f..4.99f -> 5.00f`  
            `// Sony Xperia 1 V / VI / VII 85mm 潜望起点：几何 3.54x (85/24)，HAL 实际切镜步进为 3.68f`  
            `mfg == "sony" && rawGeomRatio in 3.45f..3.67f -> 3.68f`  
            `// OPPO / OnePlus / Realme 65-70mm 潜望：几何 2.83x~2.99x，对齐至 3.0f`  
            `mfg in setOf("oppo", "oneplus", "realme") && rawGeomRatio in 2.75f..2.99f -> 3.00f`  
            `// OPPO 135mm 潜望：几何 ~5.87x，对齐至 6.0f`  
            `mfg in setOf("oppo", "oneplus") && rawGeomRatio in 5.80f..5.99f -> 6.00f`  
            `// Samsung 3x / 5x / 10x：几何略低于整数档位时向上吸附至标准整数阈值`  
            `mfg == "samsung" && rawGeomRatio in 2.70f..2.99f -> 3.00f`  
            `mfg == "samsung" && rawGeomRatio in 4.80f..4.99f -> 5.00f`  
            `mfg == "samsung" && rawGeomRatio in 9.60f..9.99f -> 10.00f`  
            `// 通用浮点边界保护：若某长焦几何倍率比最近整数低 0.01x~0.15x（如 2.88x），向上吸附至该整数`  
            `else -> {`  
                `val nearestInt = kotlin.math.round(rawGeomRatio)`  
                `if (nearestInt >= 2.0f && rawGeomRatio < nearestInt && (nearestInt - rawGeomRatio) <= 0.15f) {`  
                    `nearestInt`  
                `} else {`  
                    `rawGeomRatio`  
                `}`  
            `}`  
        `}`  
    `}`

    `fun isBokehExtensionBlacklisted(manufacturer: String, model: String): Boolean {`  
     `[span_33](start_span)[span_33](end_span)[span_35](start_span)[span_35](end_span)   return manufacturer.equals("motorola", true) && model.contains("razr 5G", ignoreCase = true)`  
    `}`

    `fun forbidSimultaneousRawAndJpeg(manufacturer: String): Boolean {`  
        `return manufacturer.lowercase() in setOf("oppo", "oneplus", "realme")`  
    `}`  
`}`

`// ============================================================================`  
`// 2. 摄像头拓扑探测、假镜头过滤与固定焦段档位生成`  
`// ============================================================================`  
`data class FocalPreset(`  
    `val uiLabel: String,             // 如 "0.6x", "1x", "3x", "5x"`  
    `val eq35mm: Int,                 // 如 14, 24, 70, 113`  
    `val openCameraId: String,        // 实际传给 openCamera() 的顶层逻辑/独立 ID`  
    `val expectedPhysicalId: String?, // 用于 CaptureResult.LOGICAL_MULTI_CAMERA_ACTIVE_PHYSICAL_ID 校验`  
    `val targetZoomRatio: Float       // 传给 CaptureRequest.CONTROL_ZOOM_RATIO 的倍率`  
`)`

`fun discoverRearFocalPresets(cameraManager: CameraManager): List<FocalPreset> {`  
    `val topIds = cameraManager.cameraIdList.toList()`  
    `// 1. 选出默认后置逻辑主摄（优先含 LOGICAL_MULTI_CAMERA 的首个合规后置 ID，通常为 "0"）`  
    `val backIds = topIds.filter { id ->`  
        `val c = cameraManager.getCameraCharacteristics(id)`  
        `c.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK &&`  
            `isValidRgbSensor(c, isSubSensor = false)`  
    `}`  
    `val mainLogicalId = backIds.firstOrNull { id ->`  
        `val caps = cameraManager.getCameraCharacteristics(id)`  
            `.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)`  
        `caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA)`  
    `} ?: backIds.first()`

    `val mainChars = cameraManager.getCameraCharacteristics(mainLogicalId)`  
    `val zoomRange = mainChars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE) ?: Range(1.0f, 1.0f)`  
    `val physicalIds = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {`  
        `mainChars.physicalCameraIds`  
    `} else emptySet()`

    `// 基于 ACTIVE_ARRAY / PIXEL_ARRAY 修正有效物理尺寸，返回 Pair(水平焦宽比 f/W_eff, 对角线35mm等效焦距)`  
    `fun calcEffectiveOptics(c: CameraCharacteristics): Pair<Float, Float> {`  
        `val f = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)!!.first()`  
        `val phys = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)!!`  
        `val pixArr = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)`  
        `val actArr = c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)`  
        `val ratioW = if (pixArr != null && actArr != null && pixArr.width > 0)`  
            `actArr.width.toFloat() / pixArr.width.toFloat() else 1.0f`  
        `val ratioH = if (pixArr != null && actArr != null && pixArr.height > 0)`  
            `actArr.height.toFloat() / pixArr.height.toFloat() else 1.0f`  
        `val wEff = phys.width * ratioW`  
        `val hEff = phys.height * ratioH`  
        `val diagEff = kotlin.math.hypot(wEff.toDouble(), hEff.toDouble()).toFloat()`  
        `val eqMm = f * (43.2666f / diagEff)`  
        `return Pair(f / wEff, eqMm)`  
    `}`

    `val (baseFactor, baseEqMm) = calcEffectiveOptics(mainChars)`  
    `val mainPhysicalFocal = mainChars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)!!.first()`  
    `val presets = mutableListOf<FocalPreset>()`

    `// 加入 1x 主摄基准`  
    `presets += FocalPreset("1x", kotlin.math.round(baseEqMm).toInt(), mainLogicalId, null, 1.0f)`

    `// 2. 超广角探测：优先采用逻辑主摄的 CONTROL_ZOOM_RATIO_RANGE.lower (< 0.90f)`  
    `if (zoomRange.lower < 0.90f) {`  
        `val uwZoom = zoomRange.lower`  
        `val uwEq = kotlin.math.round(baseEqMm * uwZoom).toInt()`  
        `val label = String.format(java.util.Locale.US, "%.1fx", kotlin.math.round(uwZoom * 10f) / 10f)`  
        `presets += FocalPreset(label, uwEq, mainLogicalId, null, uwZoom)`  
    `} else {`  
        `// 双路兜底：针对逻辑 "0" zoomRange 从 1.0 起跳但顶层暴露了独立超广角 ID 的机型（如部分三星/OnePlus/Sony）`  
        `backIds.filter { it != mainLogicalId }.forEach { id ->`  
            `val c = cameraManager.getCameraCharacteristics(id)`  
            `val (factor, eqMm) = calcEffectiveOptics(c)`  
            `if (factor < baseFactor * 0.85f) {`  
                `val ratio = (factor / baseFactor)`  
                `val label = String.format(java.util.Locale.US, "%.1fx", kotlin.math.round(ratio * 10f) / 10f)`  
                `presets += FocalPreset(label, kotlin.math.round(eqMm).toInt(), id, id, 1.0f)`  
            `}`  
        `}`  
    `}`

    `// 3. 长焦与潜望探测：解析清洗后的物理子摄并执行 HAL 切镜阈值对齐`  
    `val subCameras = physicalIds.mapNotNull { pid ->`  
        `runCatching { pid to cameraManager.getCameraCharacteristics(pid) }.getOrNull()`  
    `}.filter { (_, c) -> isValidRgbSensor(c, isSubSensor = true) }`

    `// 收集全部物理焦距以过滤 Pixel 子 ID 5/6 这类与母镜头物理焦距完全相同的 2x ISZ 虚拟裁切节点`  
    `val distinctOpticalSubs = subCameras.groupBy { (_, c) ->`  
        `val f = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)!!.first()`  
        `kotlin.math.round(f * 10f).toInt() // 按 0.1mm 精度聚类同一物理镜头`  
    `}.map { (_, group) ->`  
        `// 同一物理焦距若有原画幅与 ISZ 裁切两个节点，保留传感器物理面积最大的母节点`  
        `group.maxBy { (_, c) ->`  
            `val s = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)!!`  
            `s.width * s.height`  
        `}`  
    `}`

    `distinctOpticalSubs.forEach { (pid, subChars) ->`  
        `val subF = subChars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)!!.first()`  
        `if (kotlin.math.abs(subF - mainPhysicalFocal) < 0.08f) return@forEach // 跳过主摄自身`

        `val (subFactor, subEqMm) = calcEffectiveOptics(subChars)`  
        `val rawGeomRatio = subFactor / baseFactor`  
        `if (rawGeomRatio > 1.60f) {`  
            `val alignedRatio = OemCameraQuirks.alignToHalSwitchThreshold(`  
                `Build.MANUFACTURER, rawGeomRatio`  
            `).coerceIn(zoomRange.lower, zoomRange.upper)`

            `val label = if (kotlin.math.abs(alignedRatio - kotlin.math.round(alignedRatio)) <= 0.12f)`  
                `"${kotlin.math.round(alignedRatio).toInt()}x"`  
            `else String.format(java.util.Locale.US, "%.1fx", alignedRatio)`

            `presets += FocalPreset(label, kotlin.math.round(subEqMm).toInt(), mainLogicalId, pid, alignedRatio)`  
        `}`  
    `}`

    `return presets.distinctBy { kotlin.math.round(it.targetZoomRatio * 10f).toInt() }`  
        `.sortedBy { if (it.openCameraId == mainLogicalId) it.targetZoomRatio else 0.5f }`  
`}`

`fun isValidRgbSensor(chars: CameraCharacteristics, isSubSensor: Boolean): Boolean {`  
    `val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: return false`  
    `if (!caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE)) return false`  
    `if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&`  
        `caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MONOCHROME)) return false`  
    `val focals = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)`  
    `if (focals == null || focals.isEmpty() || focals[0] <= 0f) return false`  
    `val pixelArr = chars.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE) ?: return false`  
    `val mp = (pixelArr.width.toLong() * pixelArr.height.toLong()) / 1_000_000.0`  
    `// 剔除 <= 2.3MP (1600x1200) 的景深/微距假镜头，以及 <= 5.2MP 的无自动对焦定焦凑数头`  
    `if (mp <= 2.3) return false`  
    `val minFocus = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f`  
    `if (mp <= 5.2 && minFocus == 0f && !isSubSensor) return false`  
    `return true`  
`}`

`// ============================================================================`  
`// 3. 三阶黄金合并分辨率匹配与五画幅归一化同心 UV 裁切`  
`// ============================================================================`  
`fun selectGolden43JpegSize(chars: CameraCharacteristics): Size {`  
    `val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)!!`  
    `val regular = map.getOutputSizes(ImageFormat.JPEG)?.toList().orEmpty()`  
    `val highRes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {`  
        `map.getHighResolutionOutputSizes(ImageFormat.JPEG)?.toList().orEmpty()`  
    `} else emptyList()`

    `// 合并常规与 HighResolution 列表（兼容 Realme 4624x3468），但严禁读取 MAXIMUM_RESOLUTION Map`  
    `val candidates = (regular + highRes).distinct().filterNot { s ->`  
        `Build.DEVICE.equals("joyeuse", true) && s.width == 9280 && s.height == 6944`  
    `}`

    `// 容差 ±0.015：兼容严格 4:3 (1.3333) 与 Google Pixel 全系 4080x3072 (1.3281)`  
    `val native43 = candidates.filter { s ->`  
        `val ratio = maxOf(s.width, s.height).toDouble() / minOf(s.width, s.height).toDouble()`  
        `kotlin.math.abs(ratio - (4.0 / 3.0)) <= 0.015`  
    `}`

    `// Tier 1: [3400, 4700] 黄金像素合并区间 (10MP 3648 ~ 12.5MP 4080/4096 ~ 16MP 4624)`  
    `val tier1 = native43.filter { maxOf(it.width, it.height) in 3400..4700 }`  
    `if (tier1.isNotEmpty()) return tier1.maxBy { it.width.toLong() * it.height.toLong() }`

    `// Tier 2: [2400, 3399] 8MP 超广角/前置兜底区间 (如 3264x2448)`  
    `val tier2 = native43.filter { maxOf(it.width, it.height) in 2400..3399 }`  
    `if (tier2.isNotEmpty()) return tier2.maxBy { it.width.toLong() * it.height.toLong() }`

    `// Tier 3: 拦截 > 5500px 未合并全像素档后的最大面积保底`  
    `return native43.filter { maxOf(it.width, it.height) <= 5500 }`  
        `.maxByOrNull { it.width.toLong() * it.height.toLong() }`  
        `?: candidates.filter { maxOf(it.width, it.height) <= 4700 }`  
            `.maxBy { it.width.toLong() * it.height.toLong() }`  
`}`

`// 计算屏幕摆正坐标系下的同心裁剪偶数像素框（供 OpenGL ES 预览遮罩与成片裁剪严格复用）`  
`fun computeConcentricCropRect(rotatedFrameW: Int, rotatedFrameH: Int, targetAspect: Double): Rect {`  
    `val currentAspect = rotatedFrameW.toDouble() / rotatedFrameH.toDouble()`  
    `val (cropW, cropH) = if (currentAspect > targetAspect) {`  
        `val w = ((rotatedFrameH * targetAspect).toInt() / 2) * 2`  
        `w to rotatedFrameH`  
    `} else {`  
        `val h = ((rotatedFrameW / targetAspect).toInt() / 2) * 2`  
        `rotatedFrameW to h`  
    `}`  
    `val left = (rotatedFrameW - cropW) / 2`  
    `val top = (rotatedFrameH - cropH) / 2`  
    `return Rect(left, top, left + cropW, top + cropH)`  
`}`

`// ============================================================================`  
`// 4. 安全会话创建与 CaptureRequest 红线防护`  
`// ============================================================================`  
`enum class SessionMode { AUTO_COMPUTATIONAL, MANUAL_PRO_JPEG, PRO_RAW_DNG }`

`fun buildSafeStillRequest(`  
    `device: CameraDevice,`  
    `jpegSurface: Surface,`  
    `zoomRatio: Float,`  
    `isAeLocked: Boolean`  
`): CaptureRequest.Builder {`  
    `// 统一采用 TEMPLATE_STILL_CAPTURE，规避三星/小米 ZslDisablerQuirk 崩溃与色度反转`  
    `val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)`  
    `builder.addTarget(jpegSurface)`

    `if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {`  
        `builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, zoomRatio)`  
    `}`  
    `// 保护底层多帧 ISP 管线：显式维持 HIGH_QUALITY，严禁设 OFF 或下发自定义 TONEMAP_MODE`  
    `builder.set(CaptureRequest.NOISE_REDUCTION_MODE, CaptureRequest.NOISE_REDUCTION_MODE_HIGH_QUALITY)`  
    `builder.set(CaptureRequest.EDGE_MODE, CaptureRequest.EDGE_MODE_HIGH_QUALITY)`  
    `builder.set(`  
        `CaptureRequest.COLOR_CORRECTION_ABERRATION_MODE,`  
        `CaptureRequest.COLOR_CORRECTION_ABERRATION_MODE_HIGH_QUALITY`  
    `)`  
    `// 变焦 > 1.0x 时强制 JPEG 质量为 100，消除数码裁切块伪影放大`  
    `val jpegQuality: Byte = if (zoomRatio > 1.01f) 100 else 95`  
    `builder.set(CaptureRequest.JPEG_QUALITY, jpegQuality)`

    `// Tensor / Exynos / 骁龙 3A 红线：AE_LOCK 为 true 时严禁触发 AE_PRECAPTURE_TRIGGER_START！`  
    `if (isAeLocked) {`  
        `builder.set(CaptureRequest.CONTROL_AE_LOCK, true)`  
        `builder.set(`  
            `CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER,`  
            `CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER_IDLE`  
        `)`  
    `}`  
    `return builder`  
`}`

在创建会话的调度层，按 SessionMode 执行严格的三路物理隔离：

> 1. **AUTO\_COMPUTATIONAL（自动高画质模式，Android 12+）**：先查询 CameraManager.getCameraExtensionCharacteristics(cameraId)，若设备支持 EXTENSION\_AUTO 或 EXTENSION\_HDR（涵盖 Pixel、Samsung、Xiaomi、OPPO/OnePlus、vivo X100 系、Honor Magic 系及**急需激活 BIONZ XR 管线的 Sony Xperia 1 VI+**），直接创建 CameraExtensionSession，仅绑定 1440×1080（或扩展支持列表中匹配的 4:3 尺寸）OpenGL SurfaceTexture 与黄金区间 4:3 JPEG ImageReader 双流。  
> 2. **MANUAL\_PRO\_JPEG（手动 ISO/快门模式或不支持 Extensions 的设备）**：回退至标准 CameraCaptureSession，**仅绑定 SurfaceTexture \+ JPEG ImageReader 双流**，绝对不预挂载空闲的 RAW\_SENSOR Surface，从而完整保留底层 MFNR、ZSL HDR+ 与无缝长焦切镜能力。  
> 3. **PRO\_RAW\_DNG（专业 RAW 拍摄模式）**：独立重建会话；在 API 31+ 逻辑多摄上优先查询 MultiResolutionImageReader 支持性，且凡命中 OemCameraQuirks.forbidSimultaneousRawAndJpeg（OPPO / OnePlus / Realme）时仅绑 Preview \+ RAW\_SENSOR 双流，由应用端软冲印伴生预览图或 JPEG。

### **2\. App 匿名诊断日志 Camera2 硬件指纹字段清单**

由于各厂商 OTA 升级可能随时变更 HAL 暴露策略（如加载新的 oemlayer 动态库、调整物理子摄白名单或变更私有 Tag），建议在首次启动相机及每次捕获切镜异常/会话错误时，生成如下结构的脱敏 JSON 硬件指纹与切镜轨迹切片（GZIP 压缩后仅约 3–5 KB），可覆盖多摄拓扑、尺寸回退、切镜回退与会话配置异常的核心排障维度，实现单份日志闭环定位：  
`{`  
  `"report_schema": "camera2_diag_v2026_12",`  
  `"device_build": {`  
    `"manufacturer": "Build.MANUFACTURER",`  
    `"brand": "Build.BRAND",`  
    `"model": "Build.MODEL",`  
    `"device": "Build.DEVICE",`  
    `"product": "Build.PRODUCT",`  
    `"hardware": "Build.HARDWARE",`  
    `"soc_model": "Build.SOC_MODEL (API 31+)",`  
    `"sdk_int": 36,`  
    `"display_build_id": "Build.DISPLAY",`  
    `"top_level_camera_id_list": ["0", "1"]`  
  `},`  
  `"camera_nodes": [`  
    `{`  
      `"camera_id": "0",`  
      `"is_physical_sub_node": false,`  
      `"parent_logical_id": null,`  
      `"facing": "BACK",`  
      `"hardware_level": "LEVEL_3 | FULL | LIMITED | LEGACY",`  
      `"sensor_orientation": 90,`  
      `"capabilities": [`  
        `"BACKWARD_COMPATIBLE",`  
        `"LOGICAL_MULTI_CAMERA",`  
        `"RAW",`  
        `"ULTRA_HIGH_RESOLUTION_SENSOR"`  
      `],`  
      `"physical_camera_ids": ["2", "3", "4", "5", "6"],`  
      `"logical_sync_type": "CALIBRATED | APPROXIMATE",`  
      `"zoom_ratio_range": [0.5078, 30.0],`  
      `"max_digital_zoom": 30.0,`  
      `"focal_lengths_mm": [6.9],`  
      `"apertures": [1.68],`  
      `"min_focus_distance_diopters": 10.0,`  
      `"hyperfocal_distance_diopters": 0.15,`  
      `"ois_modes": ["OFF", "ON"],`  
      `"sensor_physical_size_mm": "9.80x7.35",`  
      `"sensor_pixel_array_size": "8160x6144",`  
      `"sensor_active_array_size": "Rect(0, 0 - 4080, 3072)",`  
      `"sensor_pre_correction_active_array": "Rect(0, 0 - 4080, 3072)",`  
      `"raw_formats_supported": ["RAW_SENSOR(32)", "RAW10(37)", "RAW12(38)"],`  
      `"top_8_regular_jpeg_sizes_and_stall_ms": [`  
        `"4080x3072 (r=1.3281, stall=42ms)",`  
        `"4032x3024 (r=1.3333, stall=40ms)",`  
        `"4000x3000 (r=1.3333, stall=38ms)",`  
        `"4032x2268 (r=1.7778, stall=33ms)",`  
        `"3264x2448 (r=1.3333, stall=30ms)"`  
      `],`  
      `"high_resolution_jpeg_sizes": ["4624x3468"],`  
      `"maximum_resolution_map_jpeg_sizes_api31": ["8160x6144"],`  
      `"top_5_surface_texture_4_3_sizes": ["4080x3072", "1920x1440", "1440x1080", "1024x768"],`  
      `"multi_resolution_raw_supported_api31": true,`  
      `"extensions_api31": {`  
        `"supported_extensions": ["AUTO", "HDR", "NIGHT", "BOKEH"],`  
        `"auto_supported_jpeg_top_3": ["4080x3072", "4032x3024", "4000x3000"],`  
        `"auto_available_request_keys": ["CONTROL_ZOOM_RATIO", "CONTROL_AE_EXPOSURE_COMPENSATION", "JPEG_QUALITY"]`  
      `}`  
    `}`  
  `],`  
  `"active_session_snapshot": {`  
    `"session_mode": "AUTO_COMPUTATIONAL | MANUAL_PRO_JPEG | PRO_RAW_DNG",`  
    `"extension_type_active": "EXTENSION_AUTO",`  
    `"bound_surfaces": ["SurfaceTexture(1440x1080)", "JPEG(4080x3072)"],`  
    `"ui_selected_aspect": "2:3",`  
    `"shared_crop_rect_px": "Rect(682, 0 - 3398, 4080)",`  
    `"active_physical_id_switch_log": [`  
      `{`  
        `"elapsed_ms": 0,`  
        `"ui_focal_button": "5x",`  
        `"req_zoom_ratio": 5.0,`  
        `"res_zoom_ratio": 1.0,`  
        `"res_active_physical_id": "2",`  
        `"res_lens_focal_mm": 6.9,`  
        `"res_focus_distance_diopters": 1.1,`  
        `"res_iso": 100,`  
        `"res_exposure_ns": 8333333`  
      `},`  
      `{`  
        `"elapsed_ms": 390,`  
        `"ui_focal_button": "5x",`  
        `"req_zoom_ratio": 5.0,`  
        `"res_zoom_ratio": 5.0,`  
        `"res_active_physical_id": "4",`  
        `"res_lens_focal_mm": 18.0,`  
        `"res_focus_distance_diopters": 1.08,`  
        `"res_iso": 220,`  
        `"res_exposure_ns": 10000000`  
      `}`  
    `],`  
    `"last_camera_error_code": null`  
  `}`  
`}`

依托该硬件指纹日志，线上客诉排障可直接收敛为三条确定性判据：首先，观察 active\_physical\_id\_switch\_log ——若 req\_zoom\_ratio 小于目标档位（如 4.57）导致 res\_active\_physical\_id 未切换，属切镜阈值吸附漏配；若 req\_zoom\_ratio 已达 5.0 且 elapsed\_ms \> 600ms 后物理 ID 仍停留在主摄 "2"，同时伴随高 res\_iso 或高屈光度 res\_focus\_distance\_diopters（例如 S24 Ultra 5x 潜望最近对焦限值为 1.25 diopters 即 80cm，当实测屈光度为 2.5 即物距 40cm 时），则可明确界定为 **HAL 近距/暗光保护性回退**，并在 UI 层给出“距离过近，已自动切换为主摄微距裁切”的友好提示。其次，核对 top\_8\_regular\_jpeg\_sizes\_and\_stall\_ms、high\_resolution\_jpeg\_sizes 与 bound\_surfaces 即可秒级识别任何特殊非标宽高比或藏于 HighResolution 列表的合并分辨率。最后，比对 extensions\_api31.supported\_extensions 与 bound\_surfaces 中是否混入 RAW\_SENSOR，即可直接定位第三方成片动态范围或暗部噪点劣化的管线根因。

#### **引用的文献**

1\. Camera2 replacing one logical stream with two physical streams in, https\://stackoverflow.com/questions/55923506/camera2-replacing-one-logical-stream-with-two-physical-streams-in-android-api-29 2\. no 60fps from camera capture · Issue \#4675 \- SAMSUNG A72 \- GitHub, https\://github.com/Genymobile/scrcpy/issues/4675 3\. GitHub \- RandoTeam/OpOpenCam-Camera: Rootless OnePlus 13, https\://github.com/RandoTeam/OpOpenCam-Camera 4\. Diff \- platform/frameworks/support \- Git at Google \- Google Git, https\://android.1.googlesource.com/platform/frameworks/support/+/9db1992d3b73b60d2640417ab3b51eadd40d9bfa%5E%21/ 5\. \[APP\] RealCamMI \- 09/10/2026 \- XDA Forums, https\://xdaforums.com/t/app-realcammi-09-10-2026.4793171/ 6\. 5080f9c47ae9c71f54ecca64d7356ad12aaad690 \- platform, https\://android.googlesource.com/platform/frameworks/support/+/5080f9c47ae9c71f54ecca64d7356ad12aaad690 7\. Nothing OS 5.0 and Still No Third-Party Camera Access to Other, https\://nothing.community/d/63825-nothing-os-50-and-still-no-third-party-camera-access-to-other-lenses 8\. Google's new Pixel 11 phones have the camera upgrades that count, https\://www\.dpreview.com/news/google-pixel-11-pro-announcement-camera-improvements/ 9\. Uncropped mode with lens selection instead of continuous zoom \#522, https\://github.com/GrapheneOS/Camera/issues/522 10\. Oppo Find X7 Ultra 5G PHY110 Dual Sim 256GB Black (16GB RAM, https\://www\.etoren.com/products/oppo-find-x7-ultra-5g-phy110-dual-sim-256gb-black-16gb-ram-china-version 11\. About the OPPO Find X7 Ultra Camera｜PG \- note, https\://note.com/nt5014/n/nebc0f1e714f2?hl=en 12\. Sony Xperia 1 VII review – A dream smartphone for content creators, https\://www\.notebookcheck.net/Sony-Xperia-1-VII-review-A-dream-smartphone-for-content-creators-and-photo-enthusiasts.1121056.0.html 13\. Sony Xperia — mcpro35mm user guide \- mcpro24fps, https\://mcpro24fps.com/guide/mcpro35mm/devices/sony-xperia 14\. What is the Android Camera2 API equivalent of Camera.Parameters, https\://stackoverflow.com/questions/39965408/what-is-the-android-camera2-api-equivalent-of-camera-parameters-gethorizontalvie 15\. Device report: Google Pixel 10 Pro : r/HeliosCam \- Reddit, https\://www\.reddit.com/r/HeliosCam/comments/1xwafad/device\_report\_google\_pixel\_10\_pro/ 16\. GCAM(AGC9.2) Mod for Fold5 \-- all lenses working \+ tuned config, https\://xdaforums.com/t/gcam-agc9-2-mod-for-fold5-all-lenses-working-tuned-config.4801671/ 17\. \[camera\_android\_camerax\] ResolutionPreset.max does not select, https\://github.com/flutter/flutter/issues/188310 18\. CameraX output is cropped \[230013960\] \- Issue Tracker \- Google, https\://issuetracker.google.com/issues/230013960 19\. camera \- Pixel 9 Pro: Any way to record video with both wide-angle, https\://android.stackexchange.com/questions/259131/pixel-9-pro-any-way-to-record-video-with-both-wide-angle-and-normal-lens-both 20\. Diff \- platform/frameworks/support \- Git at Google, https\://android.googlesource.com/platform/frameworks/support/+/c627b8dd09986f7e11a26346c4d9bb6bf69f704f%5E2..c627b8dd09986f7e11a26346c4d9bb6bf69f704f/ 21\. Diff \- platform/frameworks/av \- Git at Google \- Android GoogleSource, https\://android.googlesource.com/platform/frameworks/av/+/a0cbfd71452376400d035c9bfc5eeedf85a1d25b%5E2..a0cbfd71452376400d035c9bfc5eeedf85a1d25b/ 22\. Xiaomi, POCO, Redmi, Black Shark — mcpro35mm user guide, https\://mcpro24fps.com/guide/mcpro35mm/devices/xiaomi-poco-redmi-black-shark 23\. tests/tests/hardware/src/android/hardware/camera2/cts, https\://android.googlesource.com/platform/cts/+/38271c7/tests/tests/hardware/src/android/hardware/camera2/cts/CameraDeviceTest.java 24\. Android 10 features and APIs, https\://developer.android.com/about/versions/10/features 25\. Which Nothing Phone 3 model should you buy? \- Android Central, https\://www\.androidcentral.com/phones/nothing-phones/which-nothing-phone-3-model-should-you-buy 26\. Comparison of ROG Phone 9 Pro and similarly sized ... \- yourfones, https\://yourfones.net/en/list/samesize/rog-phone-9-pro/?vtype=spec\&target=%2F\&page=15/ 27\. Submit a Request Here \- mcpro24fps \| Forum, https\://forum.mcpro24fps.com/viewtopic.php?t=19 28\. Support for Honor Magic phones? : r/MotionCamPro \- Reddit, https\://www\.reddit.com/r/MotionCamPro/comments/1r1rziz/support\_for\_honor\_magic\_phones/ 29\. Google Pixel 11 Pro & 11 Pro XL Technical Specs & Features, https\://store.google.com/us/product/pixel\_11\_pro\_specs?hl=en-US 30\. Vivo X200 Ultra \- The Death of the compact Camera \- phillipreeve.net, https\://phillipreeve.net/blog/vivo-x200-ultra-the-death-of-the-compact-camera/ 31\. 功能和API 概览 \- Android Developers, https\://developer.android.com/about/versions/12/features?hl=zh-cn 32\. \[fairlady\] 20261126 build no longer exposes ... \- GitHub, https\://github.com/LineageOS/issues/issues/1232 33\. MandatoryStreamCombination.MandatoryStreamInformation, https\://developer.android.com/reference/android/hardware/camera2/params/MandatoryStreamCombination.MandatoryStreamInformation 34\. Camera 2 API Get Maximum Supported resolution same as default, https\://stackoverflow.com/questions/79060464/camera-2-api-get-maximum-supported-resolution-same-as-default-camera-application 35\. Get Image has 12000x9000 with Camera2 API, https\://forum.developer.samsung.com/t/detail?id=5134-Get-Image-has-12000x9000-with-Camera2-API 36\. Camera Configuration for LAVA LZX417 \| PDF \- Scribd, https\://www\.scribd.com/document/905647961/log-20250813 37\. S24 ultra setup help : r/MotionCamPro \- Reddit, https\://www\.reddit.com/r/MotionCamPro/comments/1jepuh2/s24\_ultra\_setup\_help/ 38\. Xperia 1 V Guide: How to Decide If It's Right for You, https\://electronics.alibaba.com/buyingguides/xperia-1-v-guide-should-you-buy-it-in-2024 39\. \[Android 5.0+\] Bacon Camera \| Page 31 \- XDA Forums, https\://xdaforums.com/t/android-5-0-bacon-camera.3253278/page-31 40\. Z Fold 8向けのGCam？ : r/GCamPort \- Reddit, https\://www\.reddit.com/r/GCamPort/comments/1via825/gcam\_for\_z\_fold\_8/?tl=ja 41\. Capture 48MP/50MP/100MP images of vivo X60 pro+ with Camera2, https\://stackoverflow.com/questions/68182933/capture-48mp-50mp-100mp-images-of-vivo-x60-pro-with-camera2-api 42\. \[Feature Request\] Expose 12-bit DCG (ImageFormat.RAW12, https\://issuetracker.google.com/issues/595731454 43\. スペックとサービス・機能 \| arrows We2 F-52E \- NTTドコモ, https\://www\.docomo.ne.jp/product/f52e/spec.html 44\. CameraX \- Can not get supported output size under ... \- Issue Tracker, https\://issuetracker.google.com/issues/265653156 45\. Working No-Root 14-bit DCG RAW Values on Xiaomi 15 Ultra \- Reddit, https\://www\.reddit.com/r/MotionCamPro/comments/1ych3tp/working\_noroot\_14bit\_dcg\_raw\_values\_on\_xiaomi\_15/ 46\. Question Regarding Shutter Speed : r/HeliosCam \- Reddit, https\://www\.reddit.com/r/HeliosCam/comments/1xsxuuc/question\_regarding\_shutter\_speed/ 47\. Oppo Find X7 \- Full Phone Specifications (Dec 2026), https\://gadgets.beebom.com/mobile/oppo-find-x7 48\. Unable to get 64MP image using CameraX, https\://forum.developer.samsung.com/t/detail?id=14162-Unable-to-get-64MP-image-using-CameraX 49\. Galaxy Z Fold8, https\://www\.enel.it/content/dam/asset/documenti/smartphone-tablet/galaxy-z-fold8.pdf 50\. Redmi Note 14 Pro 5G｜価格比較・SIMフリー・最新情報, https\://kakaku.com/keitai/smartphone/model/M0000001123/ 51\. Search results for: 'cameras' \- Scan Malta, https\://www\.scanmalta.com/shop/catalogsearch/result/index/?megapixels=10938\&mic\_connection=9414\&q=cameras\&raw=5512\&screen\_features=7873\&wall\_charger\_included=10966\&wifi=6648 52\. Media Specifications \- Samsung Developer, https\://developer.samsung.com/smarttv/develop/specifications/media-specifications.html 53\. No. Pixel 11 Pro Does NOT Take Better Close Up Photos Than The, https\://somegadgetguy.com/2026/08/20/no-pixel-11-pro-does-not-take-better-close-up-photos-than-the-pixel-10-pro/ 54\. Preview freeze when setting resolution strategy for ImageAnalysis, https\://issuetracker.google.com/issues/365877975 55\. Diff \- platform/frameworks/support.git \- Android GoogleSource, https\://android.googlesource.com/platform/frameworks/support.git/+/227f993d8fec042ff1b24d43de77c0624de15bbc%5E2..227f993d8fec042ff1b24d43de77c0624de15bbc/ 56\. Camera landscape preview in portrait mode \- Stack Overflow, https\://stackoverflow.com/questions/48157420/camera-landscape-preview-in-portrait-mode 57\. camera/camera-camera2/src/main/java/androidx/camera/camera2, https\://android.googlesource.com/platform/frameworks/support/+/f2e05c341382db64d127118a13451dcaa554b702/camera/camera-camera2/src/main/java/androidx/camera/camera2/internal/compat/quirk/JpegHalCorruptImageQuirk.java 58\. SmileID,CameraX ile Kimlik Doğrulamayı 18.000'den Fazla Android, https\://developer.android.com/blog/posts/smileid-camerax-android-identity-verification?hl=tr