---
doc_type: feature-review
feature: 2026-12-29-flypy-whitelist-update
status: passed
reviewer: subagent
reviewed: 2026-12-29
round: 1
---

# flypy-whitelist-update 代码审查报告

## 1. Scope And Inputs

- Design: fastforward 用户需求与 `flypy-whitelist-update-ff-note.md`
- Checklist: none（fastforward）
- Implementation evidence: 当前 checkout 构建 81 文件 ZIP、禁入清单检查和 librime 1.19.0 部署回归
- Independent reviewer: 独立 Task agent 审查已完成；本地审查 + 实际 Rime 验证
- OCR: 未配置 endpoint，未运行

## 2. Diff Summary

- 新增：`scripts/build_flypy_package.py`、ff-note
- 修改：`README.md`
- 删除：无
- 风险热点：运行闭包、上游 schema 形状变化、词库导入

## 3. Adversarial Pass

- 假设的生产 bug：上游新增文件或调整 schema 后，构建器偷偷把已剔除方案带回，或漏掉新依赖。
- 主动攻击：只让目标 schema/import_tables/Lua/OpenCC 路径进入构建；构建结果断言必需文件和禁入文件；修改依赖 algebra 默认值后重新 deploy。
- 结果：当前版本未发现 blocking/important；上游 schema 形状变化会 fail fast 或需维护脚本。

## 4. Findings

### blocking

none

### important

none

### nit

- `PRESERVE_FILES` 常量曾未使用，已移除。

### suggestion

- 可在后续加入仓库级 package smoke 脚本，把当前临时 C API 回归固化。

### learning

- 更新包必须从显式依赖闭包构建，不能从旧 ZIP 或整个仓库反向复制。

### praise

- 构建器只复制目标词库 import、目标 Lua/OpenCC 引用，并在 ZIP 生成后断言禁入 schema，满足“已剔除不回流”。

## 5. Test And QA Focus

- 已验证：81 文件 ZIP、无 14key/其它方案/T9、custom_phrase 和 zh-moqi 模型保留；解压部署后 nihc/V1+2/cat/partial lunar 回归通过。
- QA 重点：上游更新后运行构建器，检查新增 import 是否按闭包进入；用户 custom_phrase 目录/ZIP 可被显式保留。

## 6. Residual Risk

- 上游可能改变 schema 结构、字段命名或词库 import 格式；脚本会在关键文件缺失时失败，需要维护者更新补丁，不应自动猜测。
- 依赖包仍提供兼容 algebra export；如果用户自行重新加入其它 schema，必须写匹配的 custom patch。

## 7. Verdict

- Status: passed
- Next: commit gate and push feature branch
