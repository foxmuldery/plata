# Ag47 商业化、双轨 OTA、暗光纹理边界与内存收口

状态：**已复验、合并并正式发版**（2026-12-13：PR #5 / PR #6 已合入 `main`，加固版 Worker 已部署，Android 双轨 OTA `v2.9.23 Build 66`、官网及 iOS TestFlight `1.0 Build 59` 均已上线核验）。

## 审查基线与受测提交

| 分支 | 基线 | 受测代码提交 |
| --- | --- | --- |
| `fix/infra400-lowlight-edge-flicker`，草稿 PR #5 | `097cad42443899ed3b0960fecfa8b6a4561844db` | `1aa6378043f72a350e63463a2466e1a82f26f4d3` |
| `fix/audit-20261212-ota-web-memory` | `05577b7ea638e0ac73fcb1cc9e2da5fa1f6076a7` | `501ff3c36f297074b726722a1840871ed2ac3821` |

后一分支在受测代码提交之后只增加本日志。

## 修复摘要

- PR #5：Metal 用源纹理实际宽高计算十字邻域步长；增加 128×96 源对 256×192 输出的暗部回归。Android 把两个输入 uniform 的位置查找移到链接后；2D 用源纹素半像素内缩，OES 用当前合成纹理变换映射得到生产者有效区域内的可见子矩形，再内缩半像素。在四文件白名单内不改渲染器接口、不另传原始生产者矩阵。可见子矩形是更保守的取样范围，不等同 HAL 完整裁切窗。
- 官网：首屏静态文字和简中、英文、日文购买文案一致。iOS 通过 App Store，Android 官网直装版通过激活码永久解锁；价格以对应结账页为准。
- OTA：Worker 在可变与不可变清单入口分别执行 Free / Pro 白名单；Free 保留低于 B65 的历史命名兼容。拒绝响应为 502、禁止缓存；通过时原样转发签名清单字节。Android Free 更新器仅收 production 或无信道的历史清单。
- 保存与内存：iOS 原片 JPEG 编码移到后台，Photos 待处理的同一路径排队或执行中不重复进入，完成后可重试。Android 只在候选确已淘汰、胶卷或成片处理结束且不再被当前底片或样片引用时回收。

## 终端验收（本地，无生产请求）

| 检查 | 实际结果 |
| --- | --- |
| `node scripts/check_worker.mjs` | 审计分支 28/28：两轨允许／拒绝、502 与 no-store、原始清单字节及原 Range 用例 |
| `PYTHONPATH=scripts python3 -m unittest scripts/test_delivery.py` | 审计分支 7/7。原样运行缺少同目录模块搜索路径，补环境后通过，未改脚本 |
| `testDirectDebugUnitTest testDirectFreeDebugUnitTest testPlayDebugUnitTest` | 库内无 Gradle Wrapper，用本机 Gradle 8.14 顺序复跑；PR #5 每变体 85/85，审计分支每变体 86/86，均 0 失败、错误或跳过。并发编译曾遇 Kotlin JVM 堆不足，顺序执行通过 |
| `xcodebuild … -only-testing:PLATATests test` | iPhone 16 Pro 模拟器按 UUID，两个分支各 67/67，0 失败、0 跳过；审计分支实跑排队／执行中去重及释放后重试 |
| PR #5 Metal 数值 | 暗部 1× 均值 1.443、峰值 5；2× 均值 1.452、峰值 5（均以 255 为分母）。日光绿叶 INFRA 214.141 vs STREET 85.016 |
| 补充 | 官网内联 JS 和三语文案静态核验通过；OES 取样边界用合成矩阵核查，桌面离线编译只覆盖可移植的 GLSL 公共体 |

## 人工门禁

S22 Ultra 真机切横竖屏、暗光 1/15 秒连续预览和实际 Camera2 OES 裁切仍待验。iPhone 真机反复前后台、原片归档与 Photos 授权异常仍待验。此处不声称线上结账实购、原生 GLES/HAL 或 OTA 安装验收。

## 2026-12-13 独立复验、合并与正式发版闭环

### 1. 独立复验与双真机实测

- **分支与自动化复验**：PR #5（`1aa6378043f72a350e63463a2466e1a82f26f4d3`）iOS 模拟器 `67/67`、Android 三变体各 `85/85`；PR #6（`bb360507b7cd1f5110ad38b1981556505882a9e6`）`check_worker.mjs` `28/28`、`test_delivery.py` `7/7`、iOS 模拟器 `67/67`、Android 三变体各 `86/86`。合入后 `PLATATests` 在模拟器与物理 iPhone XS Max 真机均 **68/68** 通过。
- **iPhone XS Max 真机（`iPhone11,6`，iOS `18.7.12`，Apple A12 GPU）**：`1.0 (Build 59)` 真机安装启动零报错（`765ms` 启动后置双镜头 `AVCaptureSession`）；实机 Metal 回归 `INFRA 400 1×` 暗绿边均值 `1.457` / 峰值 `5.000/255`，`2×` 均值 `1.459` / 峰值 `5.000/255`，日光叶 `214.137` vs 对照 `85.012/255`；`OriginalSpool` 去重与重试真机通过；并经人工实机确认。
- **Samsung Galaxy S22 Ultra 真机（`SM-S9080`，Android 16 API 36）**：Adreno GLES 3.0 `RGBA16F FBO` 下完成 `INFRA 400` 暗场 `1/15s`（竖屏 0°、横屏 90°/270° 边缘均值 `1.18–1.20` / 峰值 `4/255`）与黑柔（BM）明暗反差边缘取景及 `1440×1920` 离屏成片实测无白斑伪影；暗房 24 次高频切底片、相册导入取消、真实选图导入中段切底片竞态与二次导入取消均零崩溃、无 `recycled bitmap` 异常；正式签名包 `v2.9.23 (Build 66)`（`af37c9b7`）实装冷启动通过。

### 2. 合并、部署与正式发版记录

| 发布面 | 版本 / 标识 | 提交 / 资产指纹与线上核验 |
| --- | --- | --- |
| GitHub `main` | PR #5 + PR #6 + iOS b59 + Android b66 | PR #5 `23d3c1f` → PR #6 `bc8ec60` → iOS b59 `4d7588e` → Android b66 `31e702b` → 快照与日志 `d816d6c` |
| Cloudflare OTA Worker | `plata-diagnostics` | Version `88590969-5ed3-4879-9dca-e87bc7155873`（`plata-diag.foxlaoy.com`）；线上实测 `pro` / `free` 各自返回 `200`，跨轨不可变清单返回 `502` + `no-store` |
| Android 收费轨（`pro`） | `v2.9.23 (Build 66)` · Tag `android-v2.9.23-b66`（`Latest`） | `Ag47-Android-v2.9.23-Build66.apk`（`14,585,921 B`，SHA-256 `ffe405a956655b9c7b8a8b9e1d7ff82dc60f8f483e019fe8d81776ff5a85af8f`）；含 `b65 → b66` `3.90 MB` 增量补丁；GitHub + 北京 TOS `ag47/ota/pro/` + Cloudflare 三源校验通过 |
| Android 免费轨（`free`） | `v2.9.23 (Build 66)` · Tag `android-free-v2.9.23-b66`（`--latest=false`） | `Ag47-Android-free-v2.9.23-Build66.apk`（`14,585,921 B`，SHA-256 `be82dfa9ede62cb2e3d2f16a775b245e35e49b7992cfb2347b434111c7c9910e`）；含 `b61–b64 → b66` 4 档增量补丁；GitHub + 北京 TOS `ag47/ota/latest.json(.sig)` + Cloudflare 三源校验通过 |
| 官网静态站 | `ag47-website`（`https://ag47.foxlaoy.com/`） | Version `9f5ac77c-a666-48e6-9c15-1ffe53dcdcaf`（`793f1aa`），首页与 `/support.html` 同步至 `v2.9.23 Build 66` 与精确 SHA-256 |
| iOS TestFlight / App Store | TestFlight `1.0 (Build 59)` | Build ID `ec8fc950-7c61-4bc0-a9cc-14e4789589ee`（`Ag47.ipa` `8,200,994 B`），`VALID` / `IN_BETA_TESTING`（`PLATA 内部测试`）；App Store `1.0 (Build 56)` 维持 `PENDING_DEVELOPER_RELEASE` 未触碰 |
