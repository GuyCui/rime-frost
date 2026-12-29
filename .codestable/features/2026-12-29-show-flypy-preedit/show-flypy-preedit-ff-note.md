---
doc_type: feature-ff-note
feature: show-flypy-preedit
date: 2026-12-29
requirement:
tags: [rime, flypy, preedit]
---

## 做了什么
Frost 26 键小鹤双拼预编辑区现在显示连续原始小鹤码（如 `nihc`），不展开成全拼或插入自动音节空格。保留内部 delimiter、手动单引号消歧、候选注释配置和小鹤拼写 algebra；动态韵母提示按 Rime raw input 光标前的字母数奇偶计算，识别英文候选并屏蔽数字/运算符、Unicode、金额和日期等特殊输入。

## 改了哪些
- `rime_frost_double_pinyin_flypy.schema.yaml` — 预编辑格式仅折叠自动分音节空格，计算器 pattern 保持大写 V，避免吞掉小鹤 v 声母。
- `lua/hint_cycle.lua` — 按 Rime raw input 与 caret 更新韵母提示，过滤英文候选、数字/命令输入及已提交文本。
- `melt_eng.schema.yaml`、`radical_pinyin.schema.yaml` — 默认依赖 algebra 固定为 Flypy，同时保留其它 algebra 导出兼容。
- `default.yaml`、`README.md`、`Hamster3-Frost-适配说明.md` — 默认只列 26 键 Flypy，并同步安装/显示说明。
- `others/test/frost_14key_smoke.sh` — 不再要求默认方案列表必须列出 14 键；可选测试按文件存在性工作，并复制测试模型。

## 怎么验证的
PyYAML 解析 schema，确认 speller algebra/comment/calculator 设置未被预编辑改动；LuaJIT 编译和 raw-code/caret/特殊输入用例通过。用 librime 1.19.0 部署从最终 ZIP 解出的包后，C API 实测 `nihc` 与 `ni hc` 均显示 `nihc` 且有“你好”候选，单引号仍保留；验证光标位置 0–4、逐键、退格、部分候选上屏后 hint 状态；`v`/`ve` 仍有“这”候选，`V1+2` 结果为 3；金额、Unicode、日期/农历等特殊输入不误开 hint。14 键回归 smoke test 通过。
