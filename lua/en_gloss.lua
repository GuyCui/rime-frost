-- 单词翻译（释义显示在候选词后面，而不是当成候选词）
--
-- 数据源就是方案里原本给 simplifier@chinese_english 用的两张 opencc 词表：
--   opencc/chinese_english.txt   中文 → 英文（约 5.4 万条）
--   opencc/english_chinese.txt   英文 → 中文（约 4.4 万条）
-- 词表每行是「词条<TAB>词条 释义」。原设计里 simplifier 会按不换行空格（U+00A0）
-- 把释义拆成多条候选，本滤镜把整行释义整理成一句挂到 cand.comment 上。
--
-- 开关沿用方案里的 chinese_english（翻译关 / 翻译开）。
-- 用法：engine/filters 里用 lua_filter@*en_gloss 替换 simplifier@chinese_english
--
-- en_gloss:
--   max_len: 32    # 释义最长显示字符数，超出截断加 …（0 表示不截断）
--   translate_english: true   # 打英文时也显示中文释义；只要「中文 → 英文释义」就设 false
--   prefix: " 〔"  # 释义前面的分隔（默认「空格 + 全角左括号」，把释义和候选词拉开）
--   suffix: "〕"   # 释义的收尾
--   first_only: false  # 只给第一个候选加释义，其余候选保持干净

local M = {}

-- 两个方向分别懒加载：日常中文输入不需要把英译中表也放进内存。
local function new_cache()
    return {
    zh2en = nil,
    en2zh = nil,
    en2zh_lower = nil,
    zh_count = 0,
    en_count = 0,
    }
end
local caches = {}
local instance_counts = {}

local function clear_cache(cache)
    cache.zh2en = nil
    cache.en2zh = nil
    cache.en2zh_lower = nil
    cache.zh_count = 0
    cache.en_count = 0
end

local NBSP = '\194\160' -- U+00A0，opencc 词表里用来分隔多个释义

-- 把一行词表中的「词条<TAB>词条 释义」整理成一句可读的释义
local function make_gloss(key, raw)
    -- 词表里的不换行空格既有当分隔符用的，也有误混进短语中间的，
    -- 一律当普通空格处理，保证「一劳永逸 → get it done once and for all」这类短语完整
    raw = raw:gsub(NBSP, ' ')
    -- 去掉开头的词条自身
    if raw:sub(1, #key) == key then
        local rest = raw:sub(#key + 1)
        if rest:sub(1, 1) == ' ' then
            raw = rest
        end
    end
    raw = raw:gsub('%s+', ' '):gsub('^ +', ''):gsub(' +$', '')
    if raw == '' then
        return nil
    end
    return raw
end

local function load_dict(path, out)
    local file = io.open(path, 'r')
    if not file then
        return 0
    end
    local count = 0
    for line in file:lines() do
        -- 表头注释行以连续 -- 开头；保留合法的连字符词条，如 -foo。
        if line ~= '' and line:sub(1, 2) ~= '--' then
            local key, value = line:match('^([^\t]+)\t(.+)$')
            if key then
                local gloss = make_gloss(key, value)
                if gloss then
                    out[key] = gloss
                    count = count + 1
                end
            end
        end
    end
    file:close()
    return count
end

local function data_dir()
    local dir = rime_api.get_user_data_dir()
    return dir, rime_api.get_shared_data_dir and rime_api.get_shared_data_dir() or nil
end

local function load_direction(kind, cache)
    if kind == 'zh2en' and cache.zh2en then
        return cache.zh2en
    end
    if kind == 'en2zh' and cache.en2zh then
        return cache.en2zh
    end

    local filename = kind == 'zh2en' and 'chinese_english.txt' or 'english_chinese.txt'
    local dir, shared = cache.dir, cache.shared
    local out = {}
    local count = load_dict(dir .. '/opencc/' .. filename, out)
    if count == 0 and shared then
        count = load_dict(shared .. '/opencc/' .. filename, out)
    end

    if kind == 'zh2en' then
        cache.zh2en = out
        cache.zh_count = count
    else
        cache.en2zh = out
        cache.en_count = count
        -- lower 索引继续延迟到 exact/folded key 都未命中时构建。
        cache.en2zh_lower = nil
    end
    return out
end

local function build_lower_index(out, cache)
    -- 英文词条大小写不敏感：Hello / hello / HELLO 都能查。
    local lower = {}
    local collision = false
    for key, value in pairs(out) do
        local folded = key:lower()
        -- 全小写键已经能直接 exact 命中，不再复制一份 key。
        -- 若词表同时存在大小写版本，优先保留 exact 的全小写词条。
        if key ~= folded and out[folded] == nil then
            if lower[folded] ~= nil then
                collision = true
                break
            end
            lower[folded] = value
        end
    end
    -- 词表出现大小写折叠冲突时保留旧版全量回退语义，避免静默改候选。
    if collision then
        lower = {}
        for key, value in pairs(out) do
            lower[key:lower()] = value
        end
    end
    cache.en2zh_lower = lower
    return lower
end

local function truncate(text, max_len)
    if max_len <= 0 or utf8.len(text) == nil or utf8.len(text) <= max_len then
        return text
    end
    local cut = utf8.offset(text, max_len + 1)
    if not cut then
        return text
    end
    return text:sub(1, cut - 1) .. '…'
end

local function contains_han(text)
    for _, codepoint in utf8.codes(text) do
        if (codepoint >= 0x3400 and codepoint <= 0x4DBF)
            or (codepoint >= 0x4E00 and codepoint <= 0x9FFF)
            or (codepoint >= 0x20000 and codepoint <= 0x323AF) then
            return true
        end
    end
    return false
end

function M.init(env)
    local config = env.engine.schema.config
    env.name_space = env.name_space:gsub('^*', '')
    env.max_len = config:get_int(env.name_space .. '/max_len') or 32
    local flag = config:get_bool(env.name_space .. '/translate_english')
    env.translate_english = (flag == nil) and true or flag
    env.prefix = config:get_string(env.name_space .. '/prefix') or ' 〔'
    env.suffix = config:get_string(env.name_space .. '/suffix') or '〕'
    env.first_only = config:get_bool(env.name_space .. '/first_only') or false
    -- 释义开关关闭时不解析两张大词表；首次真正启用时再按方向懒加载。
    if not env._en_gloss_registered then
        local dir, shared = data_dir()
        env.cache_key = dir .. '\0' .. (shared or '')
        env.cache = caches[env.cache_key]
        if not env.cache then
            env.cache = new_cache()
            env.cache.dir = dir
            env.cache.shared = shared
            caches[env.cache_key] = env.cache
        end
        instance_counts[env.cache_key] = (instance_counts[env.cache_key] or 0) + 1
        env._en_gloss_registered = true
    end
end

function M.fini(env)
    if env._en_gloss_registered then
        local count = (instance_counts[env.cache_key] or 1) - 1
        instance_counts[env.cache_key] = count
        env._en_gloss_registered = false
        if count <= 0 then
            instance_counts[env.cache_key] = nil
            caches[env.cache_key] = nil
            clear_cache(env.cache)
        end
    end
end

function M.func(input, env)
    if not env.engine.context:get_option('chinese_english') then
        if (instance_counts[env.cache_key] or 1) <= 1 then
            clear_cache(env.cache)
        end
        for cand in input:iter() do
            yield(cand)
        end
        return
    end
    local index = 0
    for cand in input:iter() do
        index = index + 1
        local text = cand.text
        local gloss
        if not (env.first_only and index > 1) then
            -- 中文候选只加载中→英表；英文候选需要英→中表。
            if not contains_han(text) and text:match('%a') then
                if env.translate_english then
                    local en2zh = load_direction('en2zh', env.cache)
                    gloss = en2zh[text]
                    if not gloss then
                        local folded = text:lower()
                        -- 先复用词表里的全小写 exact key，再查稀疏大小写索引。
                        gloss = en2zh[folded]
                        if not gloss then
                            local lower = env.cache.en2zh_lower or build_lower_index(en2zh, env.cache)
                            gloss = lower[folded]
                        end
                    end
                end
            else
                local zh2en = load_direction('zh2en', env.cache)
                gloss = zh2en[text]
            end
        end
        if gloss then
            -- 用前后缀把释义和候选词隔开，避免糊成一串
            local decorated = env.prefix .. truncate(gloss, env.max_len) .. env.suffix
            local comment = cand.comment or ''
            if comment == '' then
                cand.comment = decorated
            else
                cand.comment = comment .. decorated
            end
        end
        yield(cand)
    end
end

return M
