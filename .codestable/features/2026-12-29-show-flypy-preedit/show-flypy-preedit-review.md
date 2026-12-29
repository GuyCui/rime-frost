---
doc_type: feature-review
feature: 2026-12-29-show-flypy-preedit
status: passed
reviewer: subagent
reviewed: 2026-12-29
round: 3
---

# show-flypy-preedit 代码审查报告

## 1. Scope And Inputs

- Design: feature-ff 原始用户需求与 `show-flypy-preedit-ff-note.md`
- Checklist: none（fastforward）
- Evidence pack: none
- Gate results: start gate passed；commit gate待提交前执行
- Implementation evidence: linked worktree diff、最终 ZIP librime 1.19.0 部署和 C API 回归
- Diff basis: `git status --short`、`git diff`、未跟踪 Lua/说明/ff-note
- Baseline dirty files: coordinator `rime-frost` 中已有适配 dirty 变更；本审查只针对 linked worktree 当前 feature diff

### Independent Review

- Detection: native subagent available and completed；OCR CLI installed但因无 LLM endpoint 不可用
- 环节 A 独立隔离 Task agent: native-agent + completed
- 环节 B OCR CLI: not-available（`ocr llm test` 无有效 endpoint）
- OCR severity mapping: 未执行
- Merge policy: 独立 reviewer 结论逐条用实际仓库和最终 librime 回归核验后合并
- Gate effect: OCR 不可用不阻塞；reviewer 为 `subagent`

## 2. Diff Summary

- 新增：`lua/hint_cycle.lua`、`Hamster3-Frost-适配说明.md`、fastforward note
- 修改：`default.yaml`、`rime_frost_double_pinyin_flypy.schema.yaml`、`melt_eng.schema.yaml`、`radical_pinyin.schema.yaml`、`others/test/frost_14key_smoke.sh`、`README.md`
- 删除：无
- 风险热点：Rime schema、Lua processor、候选分段、预编辑和计算器用户可见行为

## 3. Adversarial Pass

- 假设的生产 bug：清空双拼展开格式后，候选查码或动态提示在光标移动、部分上屏、英文混输、特殊命令中失效。
- 主动攻击过的反例：`nihc`、`ni hc`、`ni'hc`、逐键/退格、caret 0–4、部分候选后剩余码、部分候选后接 lunar、`v`/`ve`、`V1+2`/`v1+2`、`cat`/`hello`、`R123`、`U4e8c`、日期/农历命令。
- 结果：未发现 blocking/important；特殊命令前缀和英文候选误亮问题已在复审中修正并重新验证。

## 4. Findings

### blocking

none

### important

none

### nit

- `README.md` 与 `Hamster3-Frost-适配说明.md` 是交付说明，未包含独立 C API smoke 源码；验证命令记录在 ff-note，后续如需持续 CI 可把 smoke 程序正式纳入仓库。

### suggestion

- 将当前临时 C API 回归用例抽成仓库内的 26 键 smoke test，覆盖 `preedit_format`、hint、英文候选和计算器；本轮不阻塞提交。

### learning

- `translator.preedit_format` 同时影响预编辑显示和原始编码提交；用空格 xform 可保留 raw double-pinyin 并压平自动音节空格。
- `melt_eng` 英文候选在实际 librime 中表现为 `table`/`completion` 类型且文本含 ASCII 字母，中文主候选为 `phrase`；hint processor 用此事实跳过英文提示。

### praise

- 保留了 `speller.algebra`、`comment_format`、`spelling_hints` 和 calculator translator，仅改变显示投影，且用真实 librime 验证候选“你好”和 `V1+2`。
- hint processor 使用 `ctx.input` 与 caret，处理部分候选上屏的 raw buffer；`set_option_if_needed` 避免重复写 option，`fini` 断开 notifier。
- 14 键 smoke 改为检查 schema 文件并注入临时 schema_list，同时复制模型，避免与“默认只列 Flypy”互相冲突。

## 5. Test And QA Focus

- QA 必须重点复核：Hamster3 真机输入 `nihc`、多音节、退格、光标移动、候选部分上屏；候选注释；Shift+Enter raw commit；中英混输 `cat/hello`；V 计算器和小写 v 声母。
- Evidence pack residual risks / gate warnings: OCR endpoint 未配置；旧 host 不暴露 `ctx.input` 时会走渲染 preedit fallback。
- 建议新增或加强的测试：仓库级 26 键 C API smoke；当前已用临时 C API 程序完成同等回归。
- 不能靠 review 完全确认的点：Hamster3 真 UI 对 `preedit_format` 和 Shift+Enter 的具体呈现，需要真机验收。

## 6. Residual Risk

- 预编辑空格 xform 会影响 Shift+Enter 原始码投影，这是需求明确接受的行为；真机需确认交互符合预期。
- 完整源码中其它 schema 文件仍存在，但 `melt_eng`/`radical_pinyin` 默认已固定 Flypy；用户手工恢复其它 schema 时必须按 README 加 custom algebra patch。
- OCR 未执行，独立 reviewer 已完成并给出 passed。

## 7. Verdict

- Status: passed
- Next: 进入 fastforward 收尾：commit gate、scoped commit、推送 feature 分支；真机 UI 验收仍建议在导入后执行。
