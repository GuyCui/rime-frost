-- 日期时间命令与节气。白霜统一使用斜杠入口：/rq /sj /jq。
local function yield_cand(seg, text, comment)
    local cand = Candidate('', seg.start, seg._end, text, comment or '')
    cand.quality = 100
    yield(cand)
end

local week_tab = {'日', '一', '二', '三', '四', '五', '六'}

-- 24 节气：从 1900-01-06 02:05（东八区）起的分钟偏移。
local SOLAR_TERM_NAMES = {
    '小寒', '大寒', '立春', '雨水', '惊蛰', '春分',
    '清明', '谷雨', '立夏', '小满', '芒种', '夏至',
    '小暑', '大暑', '立秋', '处暑', '白露', '秋分',
    '寒露', '霜降', '立冬', '小雪', '大雪', '冬至',
}
local SOLAR_TERM_OFFSETS = {
    0, 21208, 42467, 63836, 85337, 107014,
    128867, 150921, 173149, 195551, 218072, 240693,
    263343, 285989, 308563, 331033, 353350, 375494,
    397447, 419210, 440795, 462224, 483532, 504758,
}
local SOLAR_BASE_EPOCH = -2208578100 -- 1900-01-05 18:05 UTC = 东八区 02:05

local function solar_terms(year, cache)
    if cache and cache[year] then return cache[year] end
    local terms = {}
    for i = 1, #SOLAR_TERM_NAMES do
        -- Rime 的 Lua 运行时要求 os.date 的时间戳为整数。
        local timestamp = math.floor(
            SOLAR_BASE_EPOCH
            + 31556925.9747 * (year - 1900)
            + SOLAR_TERM_OFFSETS[i] * 60
            + 0.5
        )
        local date = os.date('%Y-%m-%d', timestamp)
        terms[#terms + 1] = {
            name = SOLAR_TERM_NAMES[i],
            date = date,
            ymd = date:gsub('-', ''),
            timestamp = timestamp,
        }
    end
    if cache then cache[year] = terms end
    return terms
end

local function ymd_to_day(ymd)
    local y, m, d = ymd:match('^(%d%d%d%d)(%d%d)(%d%d)$')
    if not y then return nil end
    return os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
end

local function day_diff(ymd, today)
    local a = ymd_to_day(ymd)
    local b = today or ymd_to_day(os.date('%Y%m%d'))
    if not a or not b then return 0 end
    return math.floor((a - b) / 86400 + 0.5)
end

local M = {}

function M.init(env)
    local config = env.engine.schema.config
    env.name_space = env.name_space:gsub('^*', '')
    env.date = config:get_string(env.name_space .. '/date') or '/rq'
    env.week = config:get_string(env.name_space .. '/week') or '/xq'
    env.datetime = config:get_string(env.name_space .. '/datetime') or '/sj'
    env.timestamp = config:get_string(env.name_space .. '/timestamp') or '/ts'
    env.jq = config:get_string(env.name_space .. '/jq') or '/jq'
    env.solar_cache = {}
end

function M.func(input, seg, env)
    if input == env.date then
        local now = os.time()
        yield_cand(seg, os.date('%Y-%m-%d', now))
        yield_cand(seg, os.date('%Y/%m/%d', now))
        yield_cand(seg, os.date('%Y.%m.%d', now))
        yield_cand(seg, os.date('%Y%m%d', now))
        yield_cand(seg, os.date('%Y年%m月%d日', now):gsub('年0', '年'):gsub('月0', '月'))

    elseif input == env.datetime then
        -- 首位使用普通人最容易阅读的格式；其它候选也保持可读，
        -- 不输出 ISO 8601 的 T、时区和偏移量串。
        local now = os.time()
        local year = os.date('%Y', now)
        local month = tonumber(os.date('%m', now))
        local day = tonumber(os.date('%d', now))
        local clock = os.date('%H:%M:%S', now)
        yield_cand(seg, os.date('%Y-%m-%d %H:%M:%S', now))
        yield_cand(seg, string.format('%s年%d月%d日 %s', year, month, day, clock))
        yield_cand(seg, os.date('%Y/%m/%d %H:%M:%S', now))
        yield_cand(seg, os.date('%Y.%m.%d %H:%M:%S', now))
        yield_cand(seg, string.format('%s年%d月%d日 %s', year, month, day,
            os.date('%H点%M分%S秒', now)))

    elseif input == env.week then
        local text = week_tab[tonumber(os.date('%w', os.time()) + 1)]
        yield_cand(seg, '星期' .. text)
        yield_cand(seg, '礼拜' .. text)
        yield_cand(seg, '周' .. text)

    elseif input == env.timestamp then
        yield_cand(seg, string.format('%d', os.time()))

    elseif input == env.jq then
        local year = tonumber(os.date('%Y'))
        local terms = solar_terms(year, env.solar_cache)
        local today = ymd_to_day(os.date('%Y%m%d'))
        for _, term in ipairs(terms) do
            term.diff = day_diff(term.ymd, today)
        end
        table.sort(terms, function(a, b)
            local da, db = a.diff, b.diff
            local ra = da == 0 and 0 or (da > 0 and 1 or 2)
            local rb = db == 0 and 0 or (db > 0 and 1 or 2)
            if ra ~= rb then return ra < rb end
            if ra == 2 then return a.timestamp > b.timestamp end -- 已过：最近的在前
            return a.timestamp < b.timestamp -- 未来：由近到远
        end)
        for _, term in ipairs(terms) do
            local diff = term.diff
            local comment
            if diff == 0 then
                comment = '〔今天〕'
            elseif diff > 0 then
                comment = string.format('〔还有%d天〕', diff)
            else
                comment = string.format('〔已过%d天〕', -diff)
            end
            yield_cand(seg, term.name .. ' ' .. term.date, comment)
        end
    end
end

return M
