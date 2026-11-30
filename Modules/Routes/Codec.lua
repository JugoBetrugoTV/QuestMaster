--[[
    QuestMaster Routes - Codec
    --------------------------
    The text form of a package: what a route author exports, what a website
    hands to a customer, and what gets pasted into the import box.

    Why a line format and not serialised Lua: a Lua table has to be turned back
    into a table by running it, and running text that came off a website is the
    one thing a route format must never do. This parses instead. There is no
    loadstring here and there is nothing this decoder can produce except a plain
    table of numbers, strings and booleans - which Schema.ValidatePackage then
    checks before anything touches it.

    Why not a compressed blob: a blob cannot be read, diffed or repaired. This
    stays legible. A package is long, but chat only has to carry it once, and a
    customer pastes it rather than types it.

    The format, one record per line, fields separated by | :

      QMROUTE|<schemaVersion>
      P|packageId|contentVersion|name|author|publisher|language|synthetic
      M|productId|authorId|origin|buildId      (optional, provenance metadata)
      C|flavor|interfaceMin|interfaceMax
      R|routeId|name|levelMin|levelMax|faction|races|classes|description
      S|stepId|kind|map|x|y|questId|objective|optional|text|repeatable
      X|key=value,key=value                    (optional, extra step details)
      Q|requires|<condition>            a requirement of the step above
      Q|complete|<condition>            a completion test of the step above
      B|targetStepId|<condition>;<condition>...
      END|<checksum>

    A condition is written as  type:key=value,key=value .
    An empty field means "not set". Values are escaped: \p for |, \c for :,
    \s for ;, \m for ,, \n for a newline, \\ for a backslash.

    The final checksum is over everything above it. It is not security - anyone
    can recompute it - it catches the paste that lost its last third to a chat
    line limit, which is the failure that actually happens.
]]

local addonName, QM = ...

QM.Routes = QM.Routes or {}
local Routes = QM.Routes
local Schema = Routes.Schema

local Codec = {}
Routes.Codec = Codec

Codec.MAGIC = "QMROUTE"

-- ============================================================================
-- Limits on the raw text
-- ============================================================================
-- Applied before a single line is parsed. A paste is untrusted input, and the
-- cheapest way to survive a hostile or accidental one is to refuse it by size
-- rather than to discover the problem while building tables from it.
--
-- There is no compression, so these are also the limits on the decompressed
-- data: there is no second, larger size hiding behind them. If compression is
-- ever added, the decompressed size has to be capped *before* decompressing
-- into memory, and the cap has to be at most MAX_BYTES - a compressed format
-- whose only limit is on the compressed size is a decompression bomb.
Codec.MAX_BYTES = 2 * 1024 * 1024    -- 2 MB of text
Codec.MAX_LINES = 40000              -- a 2000-step route uses well under this
Codec.MAX_LINE_BYTES = 8 * 1024      -- one record; the longest is a step line
Codec.MAX_FIELDS_PER_LINE = 24       -- the widest record has 10

-- ============================================================================
-- Escaping
-- ============================================================================

local ESCAPES = {
    ["\\"] = "\\\\",
    ["|"]  = "\\p",
    [":"]  = "\\c",
    [";"]  = "\\s",
    [","]  = "\\m",
    ["\n"] = "\\n",
    ["\r"] = "",
}

local UNESCAPES = {
    ["\\"] = "\\",
    ["p"]  = "|",
    ["c"]  = ":",
    ["s"]  = ";",
    ["m"]  = ",",
    ["n"]  = "\n",
}

local function Escape(value)
    if value == nil then return "" end
    return (tostring(value):gsub("[\\|:;,\n\r]", ESCAPES))
end

local function Unescape(value)
    if value == nil or value == "" then return "" end
    return (value:gsub("\\(.)", function(c)
        return UNESCAPES[c] or c
    end))
end

-- Numbers are written with as few digits as they need, because a route file is
-- read by people. Coordinates keep two decimals - that is 1/100th of a zone
-- width, far finer than anyone can stand.
local function Num(value, decimals)
    if type(value) ~= "number" then return "" end
    if decimals then
        local text = string.format("%." .. decimals .. "f", value)
        -- strip trailing zeros, then a trailing dot
        text = text:gsub("(%..-)0+$", "%1"):gsub("%.$", "")
        return text
    end
    if value == math.floor(value) then
        return string.format("%d", value)
    end
    return tostring(value)
end

local function ToNumber(text)
    if text == nil or text == "" then return nil end
    return tonumber(text)
end

local function ToBool(text)
    if text == "1" then return true end
    if text == "0" then return false end
    return nil
end

-- ============================================================================
-- Checksum
-- ============================================================================
-- A plain additive-rotate checksum over the body. Deliberately simple: it has
-- to produce the same value in a route builder outside the game as it does
-- here, and every language has these three operators.

function Codec.Checksum(text)
    local sum = 5381
    for i = 1, #text do
        sum = (sum * 33 + text:byte(i)) % 4294967296
    end
    return string.format("%08x", sum)
end

-- ============================================================================
-- Encoding
-- ============================================================================

local function EncodeCondition(cond)
    local def = Schema.CONDITION_TYPES[cond.type]
    if not def then return nil end

    local parts = {}
    -- Sorted, so the same condition always encodes to the same text and two
    -- exports of an unchanged route compare equal.
    local names = {}
    for name in pairs(def.fields) do names[#names + 1] = name end
    table.sort(names)

    for _, name in ipairs(names) do
        local value = cond[name]
        if value ~= nil then
            local text
            if type(value) == "boolean" then
                text = value and "1" or "0"
            elseif type(value) == "number" then
                text = Num(value, (name == "x" or name == "y") and 2 or nil)
            else
                text = Escape(value)
            end
            parts[#parts + 1] = name .. "=" .. text
        end
    end

    return Escape(cond.type) .. ":" .. table.concat(parts, ",")
end

local function EncodeConditionList(list)
    if not list or #list == 0 then return "" end
    local out = {}
    for _, cond in ipairs(list) do
        local text = EncodeCondition(cond)
        if text then out[#out + 1] = text end
    end
    return table.concat(out, ";")
end

local function Join(...)
    return table.concat({...}, "|")
end

-- Turn a validated package table into the text a customer pastes.
function Codec.Encode(pkg)
    if type(pkg) ~= "table" then return nil, "not a package" end

    local lines = {}
    lines[#lines + 1] = Codec.MAGIC .. "|" .. Num(pkg.schemaVersion or Schema.SCHEMA_VERSION)

    lines[#lines + 1] = Join("P",
        Escape(pkg.packageId),
        Num(pkg.contentVersion),
        Escape(pkg.name),
        Escape(pkg.author),
        Escape(pkg.publisher),
        Escape(pkg.language),
        pkg.synthetic and "1" or "0")

    -- Provenance, on its own record so a package written before these existed
    -- still reads. Metadata only - see Schema.lua and the handoff document.
    if pkg.productId or pkg.authorId or pkg.origin or pkg.buildId then
        lines[#lines + 1] = Join("M",
            Escape(pkg.productId),
            Escape(pkg.authorId),
            Escape(pkg.origin),
            Escape(pkg.buildId))
    end

    local client = pkg.client
    if type(client) == "table" then
        lines[#lines + 1] = Join("C",
            Escape(client.flavor),
            Num(client.interfaceMin),
            Num(client.interfaceMax))
    end

    for _, route in ipairs(pkg.routes or {}) do
        lines[#lines + 1] = Join("R",
            Escape(route.routeId),
            Escape(route.name),
            Num(route.levelMin),
            Num(route.levelMax),
            Escape(route.faction),
            Escape(table.concat(route.races or {}, ",")),
            Escape(table.concat(route.classes or {}, ",")),
            Escape(route.description))

        for _, step in ipairs(route.steps or {}) do
            local line = Join("S",
                Escape(step.stepId),
                Escape(step.kind),
                Num(step.map),
                Num(step.x, 2),
                Num(step.y, 2),
                Num(step.questId),
                Num(step.objective),
                step.optional and "1" or "",
                Escape(step.text))

            -- `repeatable` is field 11, appended only when set. A step that is
            -- not repeatable encodes exactly as it did before the field
            -- existed, so every package written by an earlier build still
            -- re-encodes to the same bytes and keeps its checksum.
            if step.repeatable then
                line = line .. "|1"
            end

            lines[#lines + 1] = line

            -- The extra fields go on their own record rather than widening
            -- the step line, which is already ten fields. Written only when
            -- something is set, and only the fields that are set, so a step
            -- that uses none of them encodes exactly as it did before they
            -- existed - and a reader that has never seen an X record has
            -- nothing to misread.
            local extras = {}
            local names = {}
            for name in pairs(Schema.STEP_EXTRA_FIELDS) do names[#names + 1] = name end
            table.sort(names)

            for _, name in ipairs(names) do
                local value = step[name]
                if value ~= nil then
                    local spec = Schema.STEP_EXTRA_FIELDS[name]
                    local text = (spec.kind == "number") and Num(value) or Escape(value)
                    extras[#extras + 1] = name .. "=" .. text
                end
            end

            if #extras > 0 then
                lines[#lines + 1] = Join("X", table.concat(extras, ","))
            end

            local requires = EncodeConditionList(step.requires)
            if requires ~= "" then
                lines[#lines + 1] = Join("Q", "requires", requires)
            end
            local complete = EncodeConditionList(step.completeWhen)
            if complete ~= "" then
                lines[#lines + 1] = Join("Q", "complete", complete)
            end

            for _, branch in ipairs(step.branch or {}) do
                lines[#lines + 1] = Join("B",
                    Escape(branch.target),
                    EncodeConditionList(branch.when))
            end
        end
    end

    local body = table.concat(lines, "\n")
    return body .. "\nEND|" .. Codec.Checksum(body)
end

-- ============================================================================
-- Decoding
-- ============================================================================

local function SplitFields(line)
    local fields = {}
    local start = 1
    while true do
        -- A | that is escaped as \p never appears here, so a plain find is safe
        local found = line:find("|", start, true)
        if not found then
            fields[#fields + 1] = line:sub(start)
            break
        end
        fields[#fields + 1] = line:sub(start, found - 1)
        start = found + 1

        -- A line of nothing but separators is not a record. Capped so a
        -- malformed one cannot build an arbitrarily long table.
        if #fields > Codec.MAX_FIELDS_PER_LINE then
            fields[#fields + 1] = line:sub(start)
            break
        end
    end
    return fields
end

local function SplitList(text, sep)
    local out = {}
    if not text or text == "" then return out end
    local start = 1
    while true do
        local found = text:find(sep, start, true)
        if not found then
            out[#out + 1] = text:sub(start)
            break
        end
        out[#out + 1] = text:sub(start, found - 1)
        start = found + 1
    end
    return out
end

local function DecodeCondition(text, errors, lineNo)
    local colon = text:find(":", 1, true)
    local typeName, rest
    if colon then
        typeName = Unescape(text:sub(1, colon - 1))
        rest = text:sub(colon + 1)
    else
        typeName = Unescape(text)
        rest = ""
    end

    local def = Schema.CONDITION_TYPES[typeName]
    if not def then
        errors[#errors + 1] = string.format("line %d: unknown condition '%s'", lineNo, typeName)
        return nil
    end

    local cond = {type = typeName}
    for _, pair in ipairs(SplitList(rest, ",")) do
        if pair ~= "" then
            local name, value = pair:match("^([%w_]+)=(.*)$")
            if not name then
                errors[#errors + 1] = string.format("line %d: '%s' is not key=value", lineNo, pair)
                return nil
            end
            local field = def.fields[name]
            if not field then
                errors[#errors + 1] = string.format("line %d: '%s' is not a field of '%s'", lineNo, name, typeName)
                return nil
            end
            if field.kind == "number" then
                local num = ToNumber(value)
                if not num then
                    errors[#errors + 1] = string.format("line %d: %s.%s is not a number", lineNo, typeName, name)
                    return nil
                end
                cond[name] = num
            elseif field.kind == "boolean" then
                cond[name] = ToBool(value)
            else
                cond[name] = Unescape(value)
            end
        end
    end

    return cond
end

local function DecodeConditionList(text, errors, lineNo)
    local list = {}
    for _, part in ipairs(SplitList(text, ";")) do
        if part ~= "" then
            local cond = DecodeCondition(part, errors, lineNo)
            if not cond then return nil end
            list[#list + 1] = cond
        end
    end
    return list
end

-- Turn pasted text back into a package table. Returns pkg, errors. The package
-- is NOT validated here - the caller runs Schema.ValidatePackage, which is the
-- single place that decides whether a package is usable.
Codec.CHECKSUM_MISMATCH = "the package does not match its own checksum - it was cut off or changed in transit"

local function DecodeExact(text)
    local errors = {}

    if type(text) ~= "string" or text == "" then
        errors[#errors + 1] = "nothing to import"
        return nil, errors
    end

    -- Size first, before anything is parsed or allocated from it.
    if #text > Codec.MAX_BYTES then
        errors[#errors + 1] = string.format(
            "this is %d KB; a route package may be at most %d KB",
            math.floor(#text / 1024), math.floor(Codec.MAX_BYTES / 1024))
        return nil, errors
    end

    -- Strip the whitespace a copy through a browser and a chat box adds
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")

    local rawLines = SplitList(text, "\n")
    if #rawLines > Codec.MAX_LINES then
        errors[#errors + 1] = string.format("this has %d lines; the limit is %d",
            #rawLines, Codec.MAX_LINES)
        return nil, errors
    end

    local lines = {}
    for _, line in ipairs(rawLines) do
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" then
            if #trimmed > Codec.MAX_LINE_BYTES then
                errors[#errors + 1] = string.format(
                    "line %d is %d bytes; a single record may be at most %d",
                    #lines + 1, #trimmed, Codec.MAX_LINE_BYTES)
                return nil, errors
            end
            lines[#lines + 1] = trimmed
        end
    end

    if #lines < 2 then
        errors[#errors + 1] = "this does not look like a route package"
        return nil, errors
    end

    local header = SplitFields(lines[1])
    if header[1] ~= Codec.MAGIC then
        errors[#errors + 1] = "this does not start with " .. Codec.MAGIC .. " - is it a route package?"
        return nil, errors
    end

    local schemaVersion = ToNumber(header[2])
    if not schemaVersion then
        errors[#errors + 1] = "the package does not say which schema it uses"
        return nil, errors
    end

    -- Checksum before parsing: a truncated paste produces nonsense errors
    -- otherwise, and "your paste is incomplete" is the useful message.
    local last = SplitFields(lines[#lines])
    if last[1] ~= "END" then
        errors[#errors + 1] = "the package is cut off - the last line is missing. Copy it again, all of it."
        return nil, errors
    end

    local bodyLines = {}
    for i = 1, #lines - 1 do bodyLines[#bodyLines + 1] = lines[i] end
    local body = table.concat(bodyLines, "\n")
    local expected = Codec.Checksum(body)
    if last[2] and last[2] ~= "" and last[2]:lower() ~= expected then
        errors[#errors + 1] = Codec.CHECKSUM_MISMATCH
        return nil, errors
    end

    local pkg = {schemaVersion = schemaVersion, routes = {}}
    local route, step

    for i = 2, #lines - 1 do
        local fields = SplitFields(lines[i])
        local tag = fields[1]

        if tag == "P" then
            pkg.packageId = Unescape(fields[2])
            pkg.contentVersion = ToNumber(fields[3])
            pkg.name = Unescape(fields[4])
            pkg.author = Unescape(fields[5])
            pkg.publisher = Unescape(fields[6])
            pkg.language = Unescape(fields[7])
            pkg.synthetic = (fields[8] == "1")
            if pkg.author == "" then pkg.author = nil end
            if pkg.publisher == "" then pkg.publisher = nil end
            if pkg.language == "" then pkg.language = nil end

        elseif tag == "M" then
            pkg.productId = Unescape(fields[2])
            pkg.authorId = Unescape(fields[3])
            pkg.origin = Unescape(fields[4])
            pkg.buildId = Unescape(fields[5])
            for _, name in ipairs({"productId", "authorId", "origin", "buildId"}) do
                if pkg[name] == "" then pkg[name] = nil end
            end

        elseif tag == "C" then
            pkg.client = {
                flavor = Unescape(fields[2]),
                interfaceMin = ToNumber(fields[3]),
                interfaceMax = ToNumber(fields[4]),
            }
            if pkg.client.flavor == "" then pkg.client.flavor = nil end

        elseif tag == "R" then
            local races, classes = Unescape(fields[7]), Unescape(fields[8])
            route = {
                routeId = Unescape(fields[2]),
                name = Unescape(fields[3]),
                levelMin = ToNumber(fields[4]),
                levelMax = ToNumber(fields[5]),
                faction = Unescape(fields[6]),
                races = races ~= "" and SplitList(races, ",") or nil,
                classes = classes ~= "" and SplitList(classes, ",") or nil,
                description = Unescape(fields[9]),
                steps = {},
            }
            if route.faction == "" then route.faction = nil end
            if route.description == "" then route.description = nil end
            pkg.routes[#pkg.routes + 1] = route
            step = nil

        elseif tag == "S" then
            if not route then
                errors[#errors + 1] = string.format("line %d: a step before any route", i)
                return nil, errors
            end
            step = {
                stepId = Unescape(fields[2]),
                kind = Unescape(fields[3]),
                map = ToNumber(fields[4]),
                x = ToNumber(fields[5]),
                y = ToNumber(fields[6]),
                questId = ToNumber(fields[7]),
                objective = ToNumber(fields[8]),
                optional = fields[9] == "1" or nil,
                text = Unescape(fields[10]),
                -- Absent in packages written before this field existed, which
                -- decode to nil here and behave exactly as they always did.
                repeatable = fields[11] == "1" or nil,
            }
            if step.text == "" then step.text = nil end
            route.steps[#route.steps + 1] = step

        elseif tag == "X" then
            if not step then
                errors[#errors + 1] = string.format("line %d: step details before any step", i)
                return nil, errors
            end

            for _, pair in ipairs(SplitList(fields[2] or "", ",")) do
                if pair ~= "" then
                    local name, value = pair:match("^([%w_]+)=(.*)$")
                    if not name then
                        errors[#errors + 1] = string.format("line %d: '%s' is not key=value", i, pair)
                        return nil, errors
                    end

                    local spec = Schema.STEP_EXTRA_FIELDS[name]
                    if not spec then
                        errors[#errors + 1] = string.format(
                            "line %d: '%s' is not a step detail this version knows", i, name)
                        return nil, errors
                    end

                    if spec.kind == "number" then
                        local number = ToNumber(value)
                        if not number then
                            errors[#errors + 1] = string.format(
                                "line %d: %s is not a number", i, name)
                            return nil, errors
                        end
                        step[name] = number
                    else
                        step[name] = Unescape(value)
                    end
                end
            end

        elseif tag == "Q" then
            if not step then
                errors[#errors + 1] = string.format("line %d: a condition before any step", i)
                return nil, errors
            end
            local list = DecodeConditionList(fields[3], errors, i)
            if not list then return nil, errors end
            if fields[2] == "requires" then
                step.requires = list
            elseif fields[2] == "complete" then
                step.completeWhen = list
            else
                errors[#errors + 1] = string.format("line %d: '%s' is neither requires nor complete", i, tostring(fields[2]))
                return nil, errors
            end

        elseif tag == "B" then
            if not step then
                errors[#errors + 1] = string.format("line %d: a branch before any step", i)
                return nil, errors
            end
            local when = DecodeConditionList(fields[3], errors, i)
            if not when then return nil, errors end
            step.branch = step.branch or {}
            step.branch[#step.branch + 1] = {target = Unescape(fields[2]), when = when}

        else
            -- An unknown record from a newer writer. The schema check above
            -- already rejected a newer schema, so this is a stray line.
            errors[#errors + 1] = string.format("line %d: unknown record '%s'", i, tostring(tag))
            return nil, errors
        end
    end

    return pkg, errors
end

-- An export shown in a WoW edit box as it is loses characters on its way out:
-- the box reads "||" as one "|", "|n" as a line break and "|r", "|h" as codes,
-- and a copy takes what the box shows. A route author's export (Micland, 2.15.0)
-- came back with "X|npcId=" broken over two lines, "Q|complete|hasItem" run
-- together and empty fields gone - and the import then said only that the
-- schema was missing. With every "|" doubled the box shows, and a copy takes,
-- the text exactly as it is. Decode reads the doubled form too, should a box
-- hand that back.
function Codec.ForEditBox(text)
    return (tostring(text or ""):gsub("|", "||"))
end

-- What such a damaged copy is told, instead of a puzzle about schemas and checksums
Codec.COPY_DAMAGED = "this text lost characters when it was copied out of the game (the export window of "
    .. "QuestMaster before 2.16.0 showed it unprotected). Export it again with 2.16.0 or newer and copy it once more."

local RECORD_TAGS = {P = true, M = true, C = true, R = true, S = true, X = true, Q = true, B = true, END = true}

-- A line that no writer makes: no record tag in front, or a condition record
-- that is neither requires nor complete ("Q|requires" loses "|r" in such a copy)
function Codec.LooksCopyDamaged(text)
    if type(text) ~= "string" then return false end
    local seenHeader = false
    for line in (text:gsub("\r\n", "\n"):gsub("\r", "\n") .. "\n"):gmatch("([^\n]*)\n") do
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" then
            local tag = trimmed:match("^([^|]*)")
            if not seenHeader then
                if tag ~= Codec.MAGIC then return false end
                seenHeader = true
            elseif not RECORD_TAGS[tag] then
                return true
            elseif tag == "Q" then
                local list = trimmed:match("^Q|([^|]*)")
                if list ~= "requires" and list ~= "complete" then return true end
            end
        end
    end
    return false
end

-- A route pasted into an edit box can come back with one more escape layer on
-- it: the box doubles every "|" ("QMROUTE||1"), and may double the
-- backslashes too. Found by SushiCode (QuestMasterCompanion, MIT) on WoW
-- Forever. Only when the header shows it, the layer is taken off - first the
-- pipes alone, then the backslashes as well; the checksum decides whether a
-- reading is the package, so a wrong guess cannot slip through.
function Codec.Decode(text)
    local pkg, errors = DecodeExact(text)
    if pkg or type(text) ~= "string" then return pkg, errors end
    local reading = text
    local first = text:match("^%s*([^\r\n]+)") or ""
    if first:sub(1, #Codec.MAGIC + 2) == Codec.MAGIC .. "||" then
        local pipes = text:gsub("||", "|")
        local fromPipes, pipeErrors = DecodeExact(pipes)
        if fromPipes then return fromPipes, pipeErrors end
        local fromBoth, bothErrors = DecodeExact((pipes:gsub("\\\\", "\\")))
        if fromBoth then return fromBoth, bothErrors end
        -- What the package says once the box's layer is off: the doubled
        -- reading only ever finds "no schema", which helps nobody
        reading, errors = pipes, pipeErrors
    end
    -- Only a text that also fails its checksum: a hand-written file with a bad
    -- line is told about that line
    if errors[1] == Codec.CHECKSUM_MISMATCH and Codec.LooksCopyDamaged(reading) then
        table.insert(errors, 1, Codec.COPY_DAMAGED)
    end
    return pkg, errors
end

-- A one-line description used in the import preview, before anything is stored.
function Codec.Describe(pkg)
    if type(pkg) ~= "table" then return "?" end

    local steps = 0
    for _, route in ipairs(pkg.routes or {}) do
        steps = steps + #(route.steps or {})
    end

    return string.format("%s v%s - %d route(s), %d step(s)",
        tostring(pkg.name or pkg.packageId), tostring(pkg.contentVersion),
        #(pkg.routes or {}), steps)
end

-- ============================================================================
-- Fingerprint
-- ============================================================================
-- Two pastes of the same package produce the same fingerprint, which is how an
-- import can say "you already have exactly this" instead of making a second
-- copy. Encoding is stable, so this is well defined.
--
-- It is a content fingerprint and nothing else. It says two texts are the same
-- text. It does not say who wrote them, that they were paid for, or that they
-- came from anywhere in particular - anyone can produce a package with any
-- fingerprint. See docs/NEXUS_DISTRIBUTION_HANDOFF.md.
function Codec.Fingerprint(pkg)
    local text = Codec.Encode(pkg)
    if not text then return nil end
    return Codec.Checksum(text)
end
