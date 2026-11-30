--[[
    QuestMaster settings transfer
    -----------------------------
    Export the settings of the active profile as text, and import such a text
    again - to keep a backup, to move to another account, to give a friend
    your setup. The window and the two buttons are in Options -> Advanced;
    there is no slash command for it.

    The text is a line format, parsed - never run as Lua: a settings string
    comes from a chat or a website, and running text from there is exactly
    what this must not do. The decoder can produce nothing but numbers,
    strings and booleans, each checked against the profile's defaults before
    anything is written.

      QMSETTINGS~<format>~<addon version>
      <path>~<type>~<value>        path: section.key.key, numeric keys #n
      END~<checksum>

    type n = number, b = boolean (1 or 0), s = string. "~" separates the
    fields and is escaped inside them; so are "\", "|", newlines (and "." in
    a path), so the text has no raw pipe character - the game's edit boxes
    double those.

    What is left out, on purpose: the interface language and the enabled and
    debug switches (not a look), where windows sit (x, y, point: another
    screen), and which route is playing.

    The checksum is not security (anyone can recompute it); it catches the
    paste that lost its end to a chat line limit.
]]

local addonName, QM = ...

QM.SettingsTransfer = QM.SettingsTransfer or {}
local ST = QM.SettingsTransfer

ST.MAGIC = "QMSETTINGS"
ST.FORMAT = 1

-- Limits on the raw text, applied before a line is parsed
ST.MAX_BYTES = 256 * 1024
ST.MAX_LINES = 6000
ST.MAX_LINE_BYTES = 1024
ST.MAX_DEPTH = 6
ST.MAX_STRING = 400
ST.MAX_NUMBER = 1e9

-- Never exported, never imported
ST.SKIP_ROOT = {enabled = true, language = true, debug = true}
ST.SKIP_KEY = {x = true, y = true, point = true, relPoint = true, relativePoint = true}
ST.SKIP_PATH = {["routes.activePackageId"] = true, ["routes.activeRouteId"] = true}

-- ============================================================================
-- Text
-- ============================================================================

local ESCAPE = {["\\"] = "\\\\", ["~"] = "\\t", ["\n"] = "\\n", ["\r"] = "\\r", ["|"] = "\\p", ["."] = "\\d"}
local UNESCAPE = {["\\"] = "\\", t = "~", n = "\n", r = "\r", p = "|", d = "."}

local function EscapeValue(s)
    return (s:gsub("[\\~\n\r|]", ESCAPE))
end

local function EscapeSegment(s)
    return (s:gsub("[\\~\n\r|%.]", ESCAPE))
end

-- nil, "bad escape" for a backslash followed by anything unknown
local function Unescape(s)
    local bad = false
    local out = s:gsub("\\(.?)", function(c)
        local v = UNESCAPE[c]
        if v == nil then bad = true return "" end
        return v
    end)
    if bad then return nil end
    return out
end

-- Adler-32 as eight hex digits
function ST.Checksum(text)
    local a, b = 1, 0
    for i = 1, #text do
        a = (a + text:byte(i)) % 65521
        b = (b + a) % 65521
    end
    return string.format("%08x", b * 65536 + a)
end

local function NumberText(n)
    if n == math.floor(n) and math.abs(n) < 1e15 then return string.format("%d", n) end
    return string.format("%.10g", n)
end

-- ============================================================================
-- What the profile is compared with
-- ============================================================================

function ST.Defaults()
    local db = QM.db
    return db and db.defaults and db.defaults.profile or nil
end

local function SegmentText(key)
    if type(key) == "number" then return "#" .. NumberText(key) end
    return EscapeSegment(tostring(key))
end

local function SortKeys(keys)
    table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta == "number" end
        return a < b
    end)
end

-- ============================================================================
-- Export
-- ============================================================================

local function Skipped(path, key, depth)
    if depth == 0 and ST.SKIP_ROOT[key] then return true end
    if type(key) == "string" and ST.SKIP_KEY[key] then return true end
    return ST.SKIP_PATH[path] == true
end

local function Walk(profile, defaults, segments, out, depth)
    if depth > ST.MAX_DEPTH then return end
    local seen, keys = {}, {}
    for k in pairs(profile) do
        if not seen[k] then seen[k] = true; keys[#keys + 1] = k end
    end
    for k in pairs(defaults or {}) do
        if not seen[k] then seen[k] = true; keys[#keys + 1] = k end
    end
    SortKeys(keys)
    for _, key in ipairs(keys) do
        local ktype = type(key)
        if ktype == "string" or ktype == "number" then
            local segment = SegmentText(key)
            segments[depth + 1] = segment
            local path = table.concat(segments, ".", 1, depth + 1)
            if not Skipped(path, key, depth) then
                local value = profile[key]
                local vtype = type(value)
                if vtype == "table" then
                    local sub = defaults and type(defaults[key]) == "table" and defaults[key] or nil
                    Walk(value, sub, segments, out, depth + 1)
                elseif vtype == "number" then
                    if value == value and math.abs(value) <= ST.MAX_NUMBER then
                        out[#out + 1] = path .. "~n~" .. NumberText(value)
                    end
                elseif vtype == "boolean" then
                    out[#out + 1] = path .. "~b~" .. (value and "1" or "0")
                elseif vtype == "string" then
                    if #value <= ST.MAX_STRING then
                        out[#out + 1] = path .. "~s~" .. EscapeValue(value)
                    end
                end
            end
            segments[depth + 1] = nil
        end
    end
end

-- The settings of the active profile as text, and how many there are
function ST.Export(profile, defaults)
    profile = profile or (QM.db and QM.db.profile)
    if type(profile) ~= "table" then return nil, 0 end
    defaults = defaults or ST.Defaults()
    local lines = {}
    Walk(profile, defaults, {}, lines, 0)
    local head = string.format("%s~%d~%s", ST.MAGIC, ST.FORMAT, EscapeValue(tostring(QM.version or "?")))
    local body = head .. "\n" .. table.concat(lines, "\n") .. "\n"
    return body .. "END~" .. ST.Checksum(body) .. "\n", #lines
end

-- ============================================================================
-- Import: inspect first, write only when asked
-- ============================================================================

local function Split(line)
    local fields, pos = {}, 1
    while true do
        local i = line:find("~", pos, true)
        if not i then fields[#fields + 1] = line:sub(pos) break end
        fields[#fields + 1] = line:sub(pos, i - 1)
        pos = i + 1
        if #fields > 8 then break end
    end
    return fields
end

-- A path text as a list of keys; nil and a reason when it does not parse
local function ParsePath(text)
    local keys = {}
    local pos = 1
    while true do
        local i = text:find(".", pos, true)
        local raw = text:sub(pos, (i or #text + 1) - 1)
        if raw == "" then return nil, "empty key" end
        if raw:sub(1, 1) == "#" then
            local n = tonumber(raw:sub(2))
            if not n or n ~= n or n == math.huge or n == -math.huge then return nil, "bad number key" end
            keys[#keys + 1] = n
        else
            local plain = Unescape(raw)
            if not plain or plain == "" then return nil, "bad key" end
            keys[#keys + 1] = plain
        end
        if not i then break end
        pos = i + 1
    end
    if #keys > ST.MAX_DEPTH + 1 then return nil, "too deep" end
    return keys
end

-- The path as Export writes it (so the skip lists match both ways)
local function PlainPath(keys)
    local parts = {}
    for i, k in ipairs(keys) do parts[i] = SegmentText(k) end
    return table.concat(parts, ".")
end

-- What the defaults say about a place: its kind ("table", "number",
-- "string", "boolean") and true, or nil, false when they have nothing there.
-- A third value is true when the path runs through a setting that is not a
-- section (arrow.scale.deep): nothing can live inside it.
local function DefaultKind(defaults, keys)
    local node = defaults
    for i = 1, #keys do
        if type(node) ~= "table" then return nil, false, true end
        node = node[keys[i]]
        if node == nil then return nil, false end
    end
    return type(node), true
end

-- Read a pasted text. Returns a report:
--   ok            the text is a QuestMaster settings export (header, size,
--                 checksum); settings may still be rejected one by one
--   error         why not, when ok is false
--   version       the addon version it was exported from
--   accepted      {{keys = {...}, path = "a.b", value = v}, ...}
--   rejected      {{line = n, path = "...", reason = "..."}, ...}
function ST.Inspect(text, defaults)
    local report = {ok = false, accepted = {}, rejected = {}}
    if type(text) ~= "string" then report.error = "no text" return report end
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    text = text:gsub("^%s+", ""):gsub("%s+$", "") .. "\n"
    if #text > ST.MAX_BYTES then report.error = "too big" return report end

    local lines = {}
    for line in text:gmatch("([^\n]*)\n") do
        if #line > ST.MAX_LINE_BYTES then report.error = "a line is too long" return report end
        lines[#lines + 1] = line
        if #lines > ST.MAX_LINES then report.error = "too many lines" return report end
    end
    if #lines < 2 then report.error = "not a settings text" return report end

    local head = Split(lines[1])
    if head[1] ~= ST.MAGIC then report.error = "not a QuestMaster settings text" return report end
    if tonumber(head[2]) ~= ST.FORMAT then report.error = "a format this version does not know" return report end
    report.version = Unescape(head[3] or "") or "?"

    local last = Split(lines[#lines])
    if last[1] ~= "END" or not last[2] then report.error = "the end is missing (cut off?)" return report end
    local bodyLines = {}
    for i = 1, #lines - 1 do bodyLines[i] = lines[i] end
    local body = table.concat(bodyLines, "\n") .. "\n"
    if ST.Checksum(body) ~= last[2] then report.error = "the checksum does not match (changed or cut off?)" return report end
    report.ok = true

    defaults = defaults or ST.Defaults()
    local function Reject(n, path, reason)
        report.rejected[#report.rejected + 1] = {line = n, path = path, reason = reason}
    end

    local seenPath = {}
    for n = 2, #lines - 1 do
        local fields = Split(lines[n])
        if lines[n] ~= "" then
            if #fields ~= 3 then
                Reject(n, "", "not path, type and value")
            else
                local keys, why = ParsePath(fields[1])
                if not keys then
                    Reject(n, fields[1], why)
                else
                    local path = PlainPath(keys)
                    local root = keys[1]
                    local kind, known, blocked = DefaultKind(defaults, keys)
                    local rootKind = DefaultKind(defaults, {root})
                    local skipKey = false
                    for i = 1, #keys do
                        if type(keys[i]) == "string" and ST.SKIP_KEY[keys[i]] then skipKey = true end
                    end
                    if seenPath[path] then
                        Reject(n, path, "twice")
                    elseif type(root) ~= "string" then
                        Reject(n, path, "not a setting")
                    elseif skipKey or ST.SKIP_PATH[path] or (#keys == 1 and ST.SKIP_ROOT[root]) then
                        Reject(n, path, "not transferred")
                    elseif blocked then
                        Reject(n, path, "inside a setting that is not a section")
                    elseif #keys >= 2 and defaults and rootKind ~= "table" then
                        Reject(n, path, "not a section of the settings")
                    elseif #keys == 1 and defaults and not known then
                        Reject(n, path, "not a setting")
                    else
                        local t, raw = fields[2], fields[3]
                        local value, vtype
                        if t == "n" then
                            value, vtype = tonumber(raw), "number"
                            if value == nil or value ~= value or math.abs(value) > ST.MAX_NUMBER then
                                value = nil
                                Reject(n, path, "not a usable number")
                            end
                        elseif t == "b" then
                            vtype = "boolean"
                            if raw == "1" then value = true elseif raw == "0" then value = false
                            else Reject(n, path, "not 1 or 0") end
                        elseif t == "s" then
                            vtype = "string"
                            value = Unescape(raw)
                            if value == nil then Reject(n, path, "bad escape")
                            elseif #value > ST.MAX_STRING then value = nil; Reject(n, path, "too long") end
                        else
                            Reject(n, path, "unknown type")
                        end
                        if value ~= nil then
                            if known and kind ~= vtype then
                                Reject(n, path, "the setting is a " .. tostring(kind) .. ", not a " .. vtype)
                            else
                                seenPath[path] = true
                                report.accepted[#report.accepted + 1] = {keys = keys, path = path, value = value}
                            end
                        end
                    end
                end
            end
        end
    end
    return report
end

-- Write what Inspect accepted into the profile. Returns how many settings.
function ST.Apply(report, profile)
    profile = profile or (QM.db and QM.db.profile)
    if type(profile) ~= "table" or type(report) ~= "table" or not report.ok then return 0 end
    local applied = 0
    for _, entry in ipairs(report.accepted or {}) do
        local node = profile
        local keys = entry.keys
        for i = 1, #keys - 1 do
            local nextNode = node[keys[i]]
            if type(nextNode) ~= "table" then
                nextNode = {}
                node[keys[i]] = nextNode
            end
            node = nextNode
        end
        node[keys[#keys]] = entry.value
        applied = applied + 1
    end
    return applied
end
