-- Original data-only JSON storage. State is never evaluated as Lua code.
local M = {}
local function finite(n) return type(n) == "number" and n == n and math.abs(n) ~= math.huge end
local function quote(s)
    return '"' .. s:gsub('[%z\1-\31\\"]', function(c)
        if c == '"' then return '\\"' end
        if c == '\\' then return '\\\\' end
        return string.format('\\u%04x', c:byte())
    end) .. '"'
end
function M.encode(value)
    if type(value) == "string" then return quote(value) end
    if type(value) == "number" then
        assert(finite(value), "Non-finite number")
        return (string.format("%.17g", value):gsub(",", "."))
    end
    assert(type(value) == "table", "State contains unsupported JSON value")
    local keys, entries = {}, {}
    for key in pairs(value) do assert(type(key) == "string", "State keys must be strings"); keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do entries[#entries + 1] = quote(key) .. ":" .. M.encode(value[key]) end
    return "{" .. table.concat(entries, ",") .. "}"
end
function M.decode(text)
    assert(type(text) == "string" and #text <= 1048576, "State exceeds size limit")
    local position, read_value = 1, nil
    local function space() local _, e = text:find("^%s*", position); position = (e or position - 1) + 1 end
    local function hex4()
        local h = text:sub(position, position + 3)
        assert(#h == 4 and h:match("^%x+$"), "Invalid Unicode escape")
        position = position + 4
        return tonumber(h, 16)
    end
    local function string_value()
        assert(text:sub(position, position) == '"', "Expected JSON string")
        position = position + 1
        local out = {}
        while position <= #text do
            local c = text:sub(position, position); position = position + 1
            if c == '"' then return table.concat(out) end
            assert(c:byte() >= 32, "Unescaped control character")
            if c == '\\' then
                c = text:sub(position, position); position = position + 1
                local escapes = {['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'}
                if c == 'u' then
                    local code = hex4()
                    if code >= 0xd800 and code <= 0xdbff then
                        assert(text:sub(position, position + 1) == '\\u', "Missing low surrogate")
                        position = position + 2
                        local low = hex4()
                        assert(low >= 0xdc00 and low <= 0xdfff, "Invalid low surrogate")
                        code = 0x10000 + (code - 0xd800) * 1024 + low - 0xdc00
                    else assert(code < 0xdc00 or code > 0xdfff, "Unpaired surrogate") end
                    out[#out + 1] = utf8.char(code)
                else assert(escapes[c], "Unknown escape"); out[#out + 1] = escapes[c] end
            else out[#out + 1] = c end
        end
        error("Unterminated JSON string")
    end
    read_value = function(depth)
        assert(depth <= 8, "State nesting exceeds limit")
        space()
        local c = text:sub(position, position)
        if c == '"' then return string_value() end
        if c == '{' then
            position = position + 1; space()
            local result, seen = {}, {}
            if text:sub(position, position) == '}' then position = position + 1; return result end
            while true do
                space(); local key = string_value(); space()
                assert(not seen[key], "Duplicate JSON key"); seen[key] = true
                assert(text:sub(position, position) == ':', "Missing colon")
                position = position + 1; result[key] = read_value(depth + 1); space()
                c = text:sub(position, position); position = position + 1
                if c == '}' then return result end
                assert(c == ',', "Missing object separator")
            end
        end
        local token = text:match("^([^,%}%s]+)", position)
        assert(token, "Expected JSON value")
        assert(token:match("^-?%d+$") or token:match("^-?%d+%.%d+$")
            or token:match("^-?%d+[eE][+-]?%d+$") or token:match("^-?%d+%.%d+[eE][+-]?%d+$"), "Invalid number")
        assert(not token:match("^-?0%d"), "Leading zero in number")
        local n = tonumber(token); assert(finite(n), "Invalid finite number")
        position = position + #token; return n
    end
    local value = read_value(0); space()
    assert(position > #text, "Trailing state data")
    return value
end
local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local contents = f:read(1048577); f:close()
    return contents
end
function M.load(path, Model)
    local primary = read(path)
    if primary then
        local ok, state = pcall(function() return Model.new(M.decode(primary)) end)
        if ok then return state, false end
    end
    local backup = read(path .. ".bak")
    if backup then
        local ok, state = pcall(function() return Model.new(M.decode(backup)) end)
        if ok then return state, true end
    end
    assert(not primary and not backup, "Both state files are invalid; original data preserved")
    return Model.new(), false
end
function M.save(path, state, Model)
    local document = state:export()
    local encoded = M.encode(document)
    Model.new(M.decode(encoded)) -- Validate the actual serialized representation before changing files.
    local f = assert(io.open(path .. ".tmp", "wb"))
    assert(f:write(encoded .. "\n")); assert(f:flush()); assert(f:close())
    assert(read(path .. ".tmp") == encoded .. "\n", "Temporary state write verification failed")
    local current = read(path)
    if current then
        -- Never replace an existing corrupt primary during recovery.
        local ok = pcall(function() Model.new(M.decode(current)) end)
        assert(ok, "Primary is corrupt; preserve it for explicit recovery")
        if read(path .. ".bak") then assert(os.remove(path .. ".bak")) end
        assert(os.rename(path, path .. ".bak"))
    end
    local renamed, err = os.rename(path .. ".tmp", path)
    if not renamed then
        if current then os.rename(path .. ".bak", path) end
        error(err)
    end
end
return M
