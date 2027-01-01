-- 来源 https://github.com/yanhuacuo/98wubi-tables > http://98wb.ysepan.com/
-- 数字、金额大写
-- 触发前缀默认为 recognizer/patterns/number 的第 2 个字符，即 R

local function splitNumPart(str)
    local part = {}
    part.int, part.dot, part.dec = string.match(str, "^(%d*)(%.?)(%d*)")
    return part
end

local LOWER_DIGIT_UNIT = { "", "十", "百", "千" }
local UPPER_DIGIT_UNIT = { "", "拾", "佰", "仟" }
local LOWER_FIGURE = { "〇", "一", "二", "三", "四", "五", "六", "七", "八", "九" }
local UPPER_FIGURE = { "零", "壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖" }
local LOWER_LARGE_UNIT = { "万", "亿" }
local UPPER_LARGE_UNIT = { "萬", "億" }
local LOWER_POINT_FIGURE = { "〇", "一", "十", "点" }
local UPPER_POINT_FIGURE = { "零", "壹", "拾", "点" }
local LOWER_CURRENCY_FIGURE = { "〇", "一", "十", "元" }
local UPPER_CURRENCY_FIGURE = { "零", "壹", "拾", "元" }
local LOWER_INTEGER_FIGURE = { "〇", "一", "十", "" }
local UPPER_INTEGER_FIGURE = { "零", "壹", "拾", "" }
local DECIMAL_UNIT = { [1] = "角", [2] = "分", [3] = "厘", [4] = "毫" }
local LOWER_DECIMAL_FIGURE = { [0] = "〇", "一", "二", "三", "四", "五", "六", "七", "八", "九" }
local UPPER_DECIMAL_FIGURE = { [0] = "零", "壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖" }

local function decimal_func(str, posMap, valMap)
    local dec
    posMap = posMap or DECIMAL_UNIT
    valMap = valMap or UPPER_DECIMAL_FIGURE
    if #str > 4 then dec = string.sub(tostring(str), 1, 4) else dec = tostring(str) end
    dec = string.gsub(dec, "0+$", "")

    if dec == "" then return "整" end

    local result = ""
    for pos = 1, #dec do
        local val = tonumber(string.sub(dec, pos, pos))
        if val ~= 0 then result = result .. valMap[val] .. posMap[pos] else result = result .. valMap[val] end
    end
    result = result:gsub(valMap[0] .. valMap[0], valMap[0])
    return result:gsub(valMap[0] .. valMap[0], valMap[0])
end

-- 把数字串按千分位四位数分割，进行转换为中文
local function formatNum(num, t)
    local digitUnit, wordFigure
    local result = ""
    num = tostring(num)
    if tonumber(t) < 1 then
        digitUnit, wordFigure = LOWER_DIGIT_UNIT, LOWER_FIGURE
    else
        digitUnit, wordFigure = UPPER_DIGIT_UNIT, UPPER_FIGURE
    end
    if string.len(num) > 4 or tonumber(num) == 0 then return wordFigure[1] end
    local lens = string.len(num)
    for i = 1, lens do
        local n = wordFigure[tonumber(string.sub(num, -i, -i)) + 1]
        if n ~= wordFigure[1] then result = n .. digitUnit[i] .. result else result = n .. result end
    end
    result = result:gsub(wordFigure[1] .. wordFigure[1], wordFigure[1])
    result = result:gsub(wordFigure[1] .. "$", "")
    result = result:gsub(wordFigure[1] .. "$", "")

    return result
end

-- 数值转换为中文
local function number2cnChar(num, flag, digitUnit, wordFigure) --flag=0中文小写反之为大写
    local result = ""

    if tonumber(flag) < 1 then
        digitUnit = digitUnit or LOWER_LARGE_UNIT
        wordFigure = wordFigure or LOWER_CURRENCY_FIGURE
    else
        digitUnit = digitUnit or UPPER_LARGE_UNIT
        wordFigure = wordFigure or UPPER_CURRENCY_FIGURE
    end
    local lens = string.len(num)
    if lens < 5 then
        result = formatNum(num, flag)
    elseif lens < 9 then
        result = formatNum(string.sub(num, 1, -5), flag) .. digitUnit[1] .. formatNum(string.sub(num, -4, -1), flag)
    elseif lens < 13 then
        result = formatNum(string.sub(num, 1, -9), flag) ..
            digitUnit[2] ..
            formatNum(string.sub(num, -8, -5), flag) .. digitUnit[1] .. formatNum(string.sub(num, -4, -1), flag)
    else
        result = ""
    end

    result = result:gsub("^" .. wordFigure[1], "")
    result = result:gsub(wordFigure[1] .. digitUnit[1], "")
    result = result:gsub(wordFigure[1] .. digitUnit[2], "")
    result = result:gsub(wordFigure[1] .. wordFigure[1], wordFigure[1])
    result = result:gsub(wordFigure[1] .. "$", "")
    if lens > 4 then result = result:gsub("^" .. wordFigure[2] .. wordFigure[3], wordFigure[3]) end
    if result ~= "" then result = result .. wordFigure[4] else result = "数值超限！" end

    return result
end

local function number2zh(num, t)
    local result, wordFigure
    result = ""
    if tonumber(t) < 1 then
        wordFigure = LOWER_FIGURE
    else
        wordFigure = UPPER_FIGURE
    end
    if tostring(num) == nil then return "" end
    for pos = 1, string.len(num) do
        result = result .. wordFigure[tonumber(string.sub(num, pos, pos) + 1)]
    end
    result = result:gsub(wordFigure[1] .. wordFigure[1], wordFigure[1])
    return result:gsub(wordFigure[1] .. wordFigure[1], wordFigure[1])
end

local function number_translatorFunc(num)
    local numberPart = splitNumPart(num)
    local result = {}
    if numberPart.dot ~= "" then
        table.insert(result,
            { number2cnChar(numberPart.int, 0, LOWER_LARGE_UNIT, LOWER_POINT_FIGURE) .. number2zh(numberPart.dec, 0),
                "〔数字小写〕" })
        table.insert(result,
            { number2cnChar(numberPart.int, 1, UPPER_LARGE_UNIT, UPPER_POINT_FIGURE) .. number2zh(numberPart.dec, 1),
                "〔数字大写〕" })
    else
        table.insert(result, { number2cnChar(numberPart.int, 0, LOWER_LARGE_UNIT, LOWER_INTEGER_FIGURE), "〔数字小写〕" })
        table.insert(result, { number2cnChar(numberPart.int, 1, UPPER_LARGE_UNIT, UPPER_INTEGER_FIGURE), "〔数字大写〕" })
    end
    table.insert(result,
        { number2cnChar(numberPart.int, 0) .. decimal_func(numberPart.dec, DECIMAL_UNIT, LOWER_DECIMAL_FIGURE), "〔金额小写〕" })

    local number2cnCharInt = number2cnChar(numberPart.int, 1)
    local number2cnCharDec = decimal_func(numberPart.dec, DECIMAL_UNIT, UPPER_DECIMAL_FIGURE)
    if string.len(numberPart.int) > 4 and number2cnCharInt:find('^拾[壹贰叁肆伍陆柒捌玖]?') and number2cnCharInt:find('[万亿]')  then -- 简易地规避 utf8 匹配问题
        local number2cnCharInt_var = number2cnCharInt:gsub('^拾', '壹拾')
        table.insert(result, { number2cnCharInt_var .. number2cnCharDec , "〔金额大写〕"})
        -- 会计书写要求 https://github.com/iDvel/rime-ice/issues/989
    else
        table.insert(result, { number2cnCharInt .. number2cnCharDec , "〔金额大写〕"})
    end
    return result
end

local function number_translator(input, seg, env)
    -- 获取 recognizer/patterns/number 的第 2 个字符作为触发前缀
    env.number_keyword = env.number_keyword or
        env.engine.schema.config:get_string('recognizer/patterns/number'):sub(2, 2)
    local str, numberPart
    if env.number_keyword ~= '' and input:sub(1, 1) == env.number_keyword then
        str = string.gsub(input, "^(%a+)", "")
        numberPart = number_translatorFunc(str)
        if str and #str > 0 and #numberPart > 0 then
            for i = 1, #numberPart do
                yield(Candidate(input, seg.start, seg._end, numberPart[i][1], numberPart[i][2]))
            end
        end
    end
end

-- print(#number_translatorFunc(3355.433))
return number_translator
