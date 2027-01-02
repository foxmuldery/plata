# Ag47 审查入口

先读 [模块地图](docs/MODULE_REVIEW_MAP.md)。日常用 `./scripts/verify_module.sh --plan` 看范围，再用 `./scripts/verify_module.sh` 自动快审。含已提交的修改时两条命令都加 `--base <基线引用>`。手动复核可用 `./scripts/verify_module.sh M1`，不能用它漏审另一命中模块。每次补一条针对当前差异的新反例，整次至多选两个相关冒烟场景。

公共底座 M0 或未分类代码自动全审。准备合并或打包前，对同一候选执行一次 `./scripts/verify_module.sh --all`，按地图补齐人工证据。自动通过、跳过、缺样本和待人工核验都不能单独作为封版通过依据。只用隔离 QA 数据，不改工程、不签名上传、不自动提交、合并或发布。
