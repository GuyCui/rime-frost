---
doc_type: feature-ff-note
feature: flypy-whitelist-update
date: 2026-12-29
requirement:
tags: [rime, flypy, package, update]
---

## 做了什么
新增白名单构建器，后续从上游更新 Frost 后只重建 26 键 Flypy 运行闭包。词库 import_tables 使用递归 seen 闭包；移动端包排除字形覆盖风险最高的 `GB18030-2022` 扩展表；本地 raw preedit、hint、calculator、Flypy dependency algebra 补丁每次自动重施；已剔除方案不会因为上游文件重新出现而回流。

## 改了哪些
- `scripts/build_flypy_package.py` — 动态读取目标 schema 的词库/Lua/OpenCC 闭包，显式排除其它方案并验证必需成员与本地补丁。
- `README.md` — 增加 `git pull` 后白名单重建命令和 custom_phrase 保留规则。

## 怎么验证的
用当前完整 checkout 和既有 iCloud 包运行构建器，生成 81 文件 ZIP；确认无全拼、其它双拼、14 键、T9、笔画、五笔等文件，保留 `custom_phrase.txt`。从生成 ZIP 解压后用 librime 1.19.0 `rime_deployer --build`，并通过 C API 回归 `nihc` raw preedit、你好候选、V1+2、cat/hello、caret/partial hint。
