-- hint_cycle: generic double-pinyin skin linkage processor.
--
-- The skin cannot see Rime's code length.  This processor counts the raw
-- double-pinyin letters before the Rime preedit caret and toggles a configurable
-- option. Two code letters complete one syllable; one pending letter shows its
-- vowel hint. Delimiters do not count, and non-pinyin commands are suppressed.
--
-- Schema configuration:
--   hint_cycle:
--     option: double_pinyin_hint
--     legacy_option: flypy_hint   # optional compatibility alias

local M = {}
local kNoop = 2
local special_prefixes = { V = true, R = true, U = true, N = true, uU = true }

local function before_cursor(text, caret_pos)
    text = text or ""
    if type(caret_pos) == "number" and caret_pos >= 0 and caret_pos <= #text then
        return text:sub(1, caret_pos)
    end
    return text:match("^(.-)‸") or text
end

local function count_letters(text)
    local count = 0
    for _ in (text or ""):gmatch("[a-zA-Z]") do
        count = count + 1
    end
    return count
end

local function show_for_preedit(text, caret_pos, special_inputs)
    -- Xiahe double-pinyin uses two letter keys per completed syllable.
    -- Count only keys before the current cursor; spaces and apostrophes are
    -- delimiters, not part of the parity calculation.
    local full = text or ""
    -- Recognizer/translator commands are not double-pinyin codes.  In
    -- particular, numeric, Unicode, calculator, and date inputs must not
    -- switch the keyboard's vowel-hint state, even when the caret is inside
    -- the command rather than at its end.
    if full:find("[^a-zA-Z' ]") then return false end
    local compact = full:gsub("[ ']+", "")
    -- Check the whole raw buffer, not just the prefix before the caret. This
    -- also catches a command following an already selected Chinese prefix.
    for trigger in pairs(special_inputs or {}) do
        if compact == trigger
            or (#compact > #trigger and compact:sub(-#trigger) == trigger)
            or (special_prefixes[trigger] and compact:sub(1, #trigger) == trigger) then
            return false
        end
    end
    local raw = before_cursor(full, caret_pos)
    return count_letters(raw) % 2 == 1
end

M._before_cursor = before_cursor
M._count_letters = count_letters
M._show_for_preedit = show_for_preedit

local function set_option_if_needed(ctx, name, show)
    if not name or name == "" then return end
    local ok, current = pcall(function() return ctx:get_option(name) end)
    if ok and current == show then return end
    pcall(function() ctx:set_option(name, show) end)
end

local function apply(env, ctx, show)
    set_option_if_needed(ctx, env.option_name, show)
    if env.legacy_option ~= env.option_name then
        set_option_if_needed(ctx, env.legacy_option, show)
    end
end

local function get_preedit_code(ctx)
    -- Context input is the full raw input buffer, even when a partial candidate
    -- has been selected and rendered preedit contains a Chinese prefix (for
    -- example 你好shij). The caret selects its raw prefix below; committed
    -- double-pinyin syllables contribute an even letter count and cancel out.
    local ok_input, input = pcall(function() return ctx.input end)
    local ok_caret, caret_pos = pcall(function() return ctx.caret_pos end)
    if ok_input and type(input) == "string" then
        return input, ok_caret and caret_pos or nil
    end

    -- Older hosts may not expose raw context input; fall back to rendered
    -- preedit as a best-effort compatibility path.
    local ok_preedit, preedit = pcall(function() return ctx:get_preedit() end)
    if not ok_preedit or not preedit then return "", nil end
    local text = type(preedit.text) == "string" and preedit.text or ""
    local display_caret = preedit.caret_pos
    return text, type(display_caret) == "number" and display_caret or nil
end

local function has_english_candidate(ctx)
    local ok, cand = pcall(function() return ctx:get_selected_candidate() end)
    if not ok or not cand then return false end
    local typ = cand.type or ""
    local text = cand.text or ""
    return (typ == "table" or typ == "completion" or typ == "user_table")
        and text:find("[A-Za-z]") ~= nil
end

local function recompute(env, ctx)
    if ctx:get_option("ascii_mode") then
        apply(env, ctx, false)
        return
    end
    if has_english_candidate(ctx) then
        apply(env, ctx, false)
        return
    end
    local text, caret_pos = get_preedit_code(ctx)
    apply(env, ctx, show_for_preedit(text, caret_pos, env.special_inputs))
end

function M.init(env)
    env.option_name = "double_pinyin_hint"
    env.legacy_option = nil
    env.special_inputs = {
        V = true,
        R = true,
        U = true,
        N = true,
        uU = true,
        date = true,
        time = true,
        week = true,
        datetime = true,
        timestamp = true,
        lunar = true,
    }
    local cfg = env.engine and env.engine.schema and env.engine.schema.config
    if cfg then
        local ok, name = pcall(function() return cfg:get_string("hint_cycle/option") end)
        if ok and name and name ~= "" then env.option_name = name end
        local ok_legacy, legacy = pcall(function() return cfg:get_string("hint_cycle/legacy_option") end)
        if ok_legacy and legacy and legacy ~= "" then env.legacy_option = legacy end
        for _, path in ipairs({
            "date_translator/date",
            "date_translator/time",
            "date_translator/week",
            "date_translator/datetime",
            "date_translator/timestamp",
            "lunar",
        }) do
            local ok_special, value = pcall(function() return cfg:get_string(path) end)
            if ok_special and value and value ~= "" then
                env.special_inputs[value] = true
            end
        end
    end
    local ctx = env.engine.context
    env._hint_conn = ctx.update_notifier:connect(function(c) recompute(env, c) end)
    recompute(env, ctx)
end

function M.fini(env)
    if env._hint_conn then
        pcall(function() env._hint_conn:disconnect() end)
        env._hint_conn = nil
    end
end

function M.func(key, env)
    return kNoop
end

return M
