# Ag47 商业化、双轨 OTA、暗光纹理边界与内存收口

状态：**待复验**（未合并、未部署 Worker、未发布 OTA）。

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
