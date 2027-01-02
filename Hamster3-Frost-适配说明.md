# Frost × Hamster3 适配说明

这个适配用于仅保留 26 键 `rime_frost_double_pinyin_flypy` 的 Hamster3 精简包，包含该方案所需的 Frost 词库、Lua、OpenCC 依赖：

1. `lua/hint_cycle.lua` 是双拼皮肤联动处理器。它按 Rime `ctx.input` 中光标前剩余的小鹤字母码计数：奇数键数表示当前音节还差韵母，显示韵母提示；偶数键数隐藏提示。空格和手工单引号不计数；数字/运算符、Unicode、金额、日期等特殊输入不参与提示。部分候选上屏后，即使预编辑文本前面带已确认的中文，仍按 raw input 计数。方案通过 `hint_cycle.option` 指定状态名，当前使用 `double_pinyin_hint`，并以 `legacy_option: flypy_hint` 兼容旧皮肤。
2. 小鹤双拼 schema 显式接入 `lua_processor@*hint_cycle`，声明 `double_pinyin_hint` 开关，并显式声明 `calculator.trigger: V`。Frost 自带 `lua/calculator.lua`，因此舒服皮肤工具集里的 `V` 入口会进入同一套计算器：数字、`.`、`+ - * /` 在计算器模式下按 Rime 字符输入。
3. 小鹤双拼预编辑区保留连续原始码，例如输入 `nihc` 显示 `nihc`，不展开为 `nihao`，也不显示自动音节空格。内部仍保留 Rime 音节 delimiter，手动单引号分隔也可用；候选注释/纠错配置不变。`Shift+Enter` 提交原始码时也得到连续小鹤码。

4. 可选的 `aux_hint` 开关用于学习墨奇辅助码。默认关闭；在方案开关中打开「辅码提示」后，候选注释会追加 `你 〔rx〕`、`事实 〔gy bd〕` 这类提示。它复用现有墨奇辅码表，不改变候选排序；关闭开关后不加载辅码表，普通输入也不会产生辅码提示。

5. 上屏联想使用官方 `librime-predict` 插件（`predictor` 处理器 + `predict_translator` 翻译器）和随包的固定联想库 `predict.db`（LufsX 数据，Rime::Predict/1.0 格式）。默认开启；方案开关「联想关 / 联想开」可关闭或打开。它会按最近上屏内容查找对应映射：例如「北京」→「地铁、天气、出差、旅游」、「中国」→「人、的天气、有多少人、的历史」、「苹果」→「手机、好吃吗、更新、多少钱」。北京只是示例，不是硬编码；最多 4 个候选、连续 1 轮。当前库是静态映射，不会像本机用户词典那样自动为未收录的新词学习生成联想。白霜的 `pin_cand_filter` 仍是输入编码时置顶候选，两者互不替代。

6. 日期时间统一使用斜杠入口：`/rq` 日期、`/sj` 日期时间（首位为 `YYYY-MM-DD HH:MM:SS`，另有中文日期、斜线日期、点号日期和“时分秒”可读格式），`/jq` 24 节气、`/xq` 星期、`/ts` 时间戳、`/nl` 农历。`/sj` 不输出带 `T`、时区偏移的 ISO 字符串；`/jq` 先显示今天的节气，再显示未来节气，已过节气排在后面。

## 导入

把这个 ZIP 放进 Hamster3 的 Rime 用户目录后部署，在方案列表选择 **白霜小鹤双拼**（`rime_frost_double_pinyin_flypy`）。皮肤使用同目录的 `舒服·小鹤双拼动态提示.cskin`，导入后选择它。

## 计算器入口

工具集 → 计算器会先送入 `V`，再切到数字页；例如输入 `1 + 2` 后候选应出现 `3` 和 `1+2=3`。直接输入 `V1+2` 也仍然有效。Frost 的十四键双拼方案没有计算器接线，需使用普通 26 键小鹤双拼方案才能使用该皮肤入口。

## 与万象切换

皮肤优先读取通用 option `double_pinyin_hint`，也保留 `flypy_hint` 兼容层。Frost 与万象的 schema、词库名和 userdb 不同，两个方案可以并存；不要直接把 `wanxiang_pro` 的 userdb 改名覆盖 Frost 的 userdb。
