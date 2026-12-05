-- Next Step for The Blood of Dawnwalker (UE4SS Lua) - formerly "QuestDump"
-- Writes the quest journal, clock and player level to
--   %LOCALAPPDATA%\Dawnwalker\Saved\QuestDump\latest.json (+ latest.csv, + history\*.json)
--
-- Reads only. It reads properties and calls getter functions from the fixed whitelist below and
-- never calls anything that changes quests, time, the player or saves (e.g.
-- TimeSystemImpl:SetTime/AddTimeSegments are never touched). What it does change: its own menu
-- widgets on the HUD, a few labels in the journal, and (setting PauseWhileOpen) the game's pause
-- while the F6 menu is open.

local VERSION = "2.0.0-dev"
local TAG = "[NextStep] "
local function log(s) print(TAG .. tostring(s) .. "\n") end

-- Two settings files:
--   Scripts\config.lua  hotkeys and developer options (edit by hand, restart the game)
--   config.ini          player options, also editable in Mod Settings Menu (applied live)
local okCfg, cfg = pcall(require, "config")
if not okCfg or type(cfg) ~= "table" then cfg = {} end
local HOTKEY      = cfg.Hotkey or "F8"
if HOTKEY == "F5" or HOTKEY == "F9" then HOTKEY = "F8" end   -- game quicksave/quickload keys
local AUTO_DELAY  = tonumber(cfg.AutoDumpDelayMs) or 8000

local MOD_ID = "NextStep"
local MOD_DIR
do
    local src = (debug and debug.getinfo and debug.getinfo(1, "S").source) or ""
    MOD_DIR = src:match("^@(.*)[\\/][Ss]cripts[\\/][^\\/]+$")
    if not MOD_DIR then MOD_DIR = "Mods\\NextStep" end   -- UE4SS working dir is the ue4ss folder
end
local INI_PATH = MOD_DIR .. "\\config.ini"

local OPT_ORDER = { "PauseWhileOpen", "SpoilerPointers", "ShowUnfound", "JournalExtras", "SkipDefeatedLords",
                    "IncludeSmallActivities", "MissableWarnings", "AutoDumpOnLoad", "RefreshSeconds",
                    "KeepHistory", "WriteCsv" }
-- SpoilerPointers: 0 off, 1 hidden until the spoiler button is pressed, 2 always shown
-- ShowUnfound: quests not in the journal yet on the Quests page: 0 off, 1 up to your progress, 2 all
local OPT_DEFAULTS = { PauseWhileOpen = 1, SpoilerPointers = 1, ShowUnfound = 1, JournalExtras = 1, SkipDefeatedLords = 1,
                       IncludeSmallActivities = 1, MissableWarnings = 1, AutoDumpOnLoad = 1,
                       RefreshSeconds = 0, KeepHistory = 50, WriteCsv = 1 }
local opt = {}

local function loadOpts()
    for k, v in pairs(OPT_DEFAULTS) do opt[k] = v end
    local f = io.open(INI_PATH, "r")
    if not f then
        -- first run: write the defaults so Mod Settings Menu has a file to edit
        local w = io.open(INI_PATH, "w")
        if w then
            w:write("; Next Step player settings. Also editable in Mod Settings Menu (applied without restart).\n[NextStep]\n")
            for _, k in ipairs(OPT_ORDER) do w:write(k .. " = " .. tostring(OPT_DEFAULTS[k]) .. "\n") end
            w:close()
        end
        return
    end
    local section, seen, endsWithNewline = nil, {}, true
    for line in f:lines() do
        local s = line:match("^%s*%[(.-)%]")
        if s then section = s
        elseif section == "NextStep" or section == "QuestDump" then   -- old name still read
            local k, v = line:match("^%s*([%w_]+)%s*=%s*([%-%d%.]+)")
            if k and OPT_DEFAULTS[k] ~= nil then opt[k] = tonumber(v); seen[k] = true end
        end
    end
    f:seek("end", -1)
    local last = f:read(1)
    if last and last ~= "\n" then endsWithNewline = false end
    f:close()
    -- Upgrade from 1.x: Mod Settings Menu refuses the whole page if one of its keys is missing,
    -- so append any new keys with their defaults. Existing lines and values are left untouched.
    local missing = {}
    for _, k in ipairs(OPT_ORDER) do if not seen[k] then missing[#missing + 1] = k end end
    if #missing > 0 then
        local w = io.open(INI_PATH, "a")
        if w then
            if not endsWithNewline then w:write("\n") end
            if section ~= "NextStep" and section ~= "QuestDump" then w:write("[NextStep]\n") end
            for _, k in ipairs(missing) do w:write(k .. " = " .. tostring(OPT_DEFAULTS[k]) .. "\n") end
            w:close()
            log("config.ini: added missing settings " .. table.concat(missing, ", "))
        end
    end
end
loadOpts()
local function on(k) return (tonumber(opt[k]) or 0) ~= 0 end
local function num(k) return tonumber(opt[k]) or OPT_DEFAULTS[k] or 0 end

local OUT_DIR  = (os.getenv("LOCALAPPDATA") or ".") .. "\\Dawnwalker\\Saved\\QuestDump"
local HIST_DIR = OUT_DIR .. "\\history"

---------------------------------------------------------------- game-thread scheduler
-- ALL timed work runs on the game thread from ONE loop registered once
-- (LoopInGameThreadAfterFrames, as MinimapOwn does). ExecuteWithDelay runs its callbacks on a
-- UE4SS helper thread; a steady stream of those (3 s watcher + refresh + journal flushes) was
-- the likely cause of the 2026-11-29 crash ("Abort signal" inside UE4SS's Lua right as the
-- tracker line was built). Only hotkeys still hop threads, once per key press.
local SCHED = { tasks = {}, tick = 0 }
local function schedTick()
    SCHED.tick = SCHED.tick + 1
    local list = SCHED.tasks
    if #list == 0 then return end
    local now, keep, due = os.time(), {}, {}
    for _, t in ipairs(list) do
        if (t.at and t.at <= SCHED.tick) or (t.t and t.t <= now) then due[#due + 1] = t else keep[#keep + 1] = t end
    end
    SCHED.tasks = keep
    for _, t in ipairs(due) do
        local ok, err = pcall(t.fn)
        if not ok then log("task error: " .. tostring(err)) end
    end
end
local SCHED_ON = false
if type(LoopInGameThreadAfterFrames) == "function" then
    SCHED_ON = pcall(LoopInGameThreadAfterFrames, 2, function() pcall(schedTick) end)
end
-- later(n): run fn on the game thread after ~n loop ticks (1 tick = 2 frames, ~15-30 ms)
-- laterSec(s): run fn on the game thread after ~s seconds
log(SCHED_ON and "timers: game-thread frame loop" or "timers: frame loop unavailable, using delayed callbacks")
local function later(ticks, fn)
    if SCHED_ON then
        SCHED.tasks[#SCHED.tasks + 1] = { at = SCHED.tick + math.max(1, ticks), fn = fn }
    else
        ExecuteWithDelay(math.max(1, ticks) * 30, function() ExecuteInGameThread(fn) end)
    end
end
local function laterSec(sec, fn)
    if SCHED_ON then
        SCHED.tasks[#SCHED.tasks + 1] = { t = os.time() + math.max(1, math.floor(sec + 0.5)), fn = fn }
    else
        ExecuteWithDelay(math.floor(sec * 1000), function() ExecuteInGameThread(fn) end)
    end
end

---------------------------------------------------------------- small helpers
local function live(o)
    if o == nil then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v == true
end

local function str(v)
    if v == nil then return nil end
    local t = type(v)
    if t == "string" then return v end
    if t == "number" or t == "boolean" then return tostring(v) end
    local ok, r = pcall(function() return v:ToString() end)
    if ok and type(r) == "string" then return r end
    return nil
end

local function get(o, k)
    local ok, v = pcall(function() return o[k] end)
    if ok then return v end
    return nil
end

local function fullname(o)
    local ok, v = pcall(function() return o:GetFullName() end)
    return ok and v or nil
end

local function objpath(o)
    -- "Quest /Game/x/y.y" -> "/Game/x/y.y"
    local fn = fullname(o)
    if not fn then return nil end
    return fn:match("^%S+%s+(.+)$") or fn
end

local function trim(s)
    if type(s) ~= "string" then return s end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function ensureDirs()
    for _, d in ipairs({ OUT_DIR, HIST_DIR }) do
        local f = io.open(d .. "\\.probe", "w")
        if f then f:close(); os.remove(d .. "\\.probe")
        else os.execute('mkdir "' .. d .. '" >nul 2>nul') end
    end
end

---------------------------------------------------------------- JSON
local function jstr(s)
    s = tostring(s)
    s = s:gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\"
        elseif c == "\n" then return "\\n" elseif c == "\r" then return "\\r"
        elseif c == "\t" then return "\\t" end
        return string.format("\\u%04x", c:byte())
    end)
    return '"' .. s .. '"'
end

local NULL = setmetatable({}, { __tostring = function() return "null" end })

local function isArray(t)
    if next(t) == nil then return t.__array == true end
    local n = 0
    for k in pairs(t) do
        if k == "__array" then
        elseif type(k) ~= "number" then return false
        else n = n + 1 end
    end
    return n == #t
end

local function encode(v, ind, out)
    ind = ind or ""
    local t = type(v)
    if v == nil or v == NULL then out[#out + 1] = "null"
    elseif t == "boolean" then out[#out + 1] = tostring(v)
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "null"
        elseif math.type and math.type(v) == "integer" then out[#out + 1] = tostring(v)
        elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = string.format("%d", v)
        else out[#out + 1] = string.format("%.4g", v) end
    elseif t == "string" then out[#out + 1] = jstr(v)
    elseif t == "table" then
        local ni = ind .. "  "
        if isArray(v) then
            if #v == 0 then out[#out + 1] = "[]"; return end
            out[#out + 1] = "[\n"
            for i, x in ipairs(v) do
                out[#out + 1] = ni; encode(x, ni, out)
                out[#out + 1] = (i < #v) and ",\n" or "\n"
            end
            out[#out + 1] = ind .. "]"
        else
            local keys = v.__order or {}
            if not v.__order then
                for k in pairs(v) do if k ~= "__array" then keys[#keys + 1] = k end end
                table.sort(keys)
            end
            out[#out + 1] = "{\n"
            local first = true
            for _, k in ipairs(keys) do
                if v[k] ~= nil then
                    if not first then out[#out + 1] = ",\n" end
                    first = false
                    out[#out + 1] = ni .. jstr(k) .. ": "; encode(v[k], ni, out)
                end
            end
            out[#out + 1] = "\n" .. ind .. "}"
        end
    else out[#out + 1] = jstr(tostring(v)) end
end

-- ordered object helper
local function obj(order, t) t.__order = order; return t end

---------------------------------------------------------------- game lookups
local cache = {}
local function instanceOf(className)
    local o = cache[className]
    if live(o) then return o end
    o = nil
    local ok, r = pcall(FindFirstOf, className)
    if ok and live(r) then
        local n = fullname(r) or ""
        if not n:find("Default__", 1, true) then o = r end
    end
    if not o then
        local ok2, all = pcall(FindAllOf, className)
        if ok2 and type(all) == "table" then
            for _, x in ipairs(all) do
                local n = fullname(x) or ""
                if live(x) and not n:find("Default__", 1, true) then o = x; break end
            end
        end
    end
    cache[className] = o
    return o
end

local function cdo(path)
    local key = "cdo:" .. path
    if live(cache[key]) then return cache[key] end
    local ok, r = pcall(StaticFindObject, path)
    if ok and live(r) then cache[key] = r; return r end
    return nil
end

-- whitelist of read-only calls: object, function name, args...
local function call(o, fn, ...)
    if not live(o) then return nil end
    local args = { ... }
    local ok, r = pcall(function() return o[fn](o, table.unpack(args)) end)
    if ok then return r end
    return nil
end

local function structTime(t)
    -- FDayTime-like struct/table -> h, m
    if t == nil then return nil end
    local h = get(t, "Hour"); local m = get(t, "Minute")
    if type(h) ~= "number" then return nil end
    return h, (type(m) == "number" and m or 0)
end

---------------------------------------------------------------- enums
local QUEST_STATE = { [0] = "not_started", [1] = "active", [2] = "completed", [3] = "failed" }
local OBJ_STATE   = { [0] = "hidden", [1] = "active", [2] = "completed", [3] = "failed" }
local DAY_PHASE   = { [0] = "any", [1] = "day", [2] = "night" }
local NEW_TYPE    = { [0] = "main_goal", [1] = "story", [2] = "nano_poi" }
local TIME_PROG   = { [0] = "None", [1] = "Minimal", [2] = "Small", [3] = "Medium", [4] = "Large",
                      [5] = "Huge", [6] = "HalfDay", [7] = "FullDay", [8] = "Custom" }

local segCache = {}
local function segmentsFor(timeSys, prog)
    if type(prog) ~= "number" or prog == 0 then return 0 end
    if segCache[prog] ~= nil then return segCache[prog] end
    local n = call(timeSys, "GetQuestTimeProgressionTypeSegmentCount", prog)
    if type(n) ~= "number" then n = NULL end
    segCache[prog] = n
    return n
end

---------------------------------------------------------------- categorising
local function courtOf(quest, path)
    local tagName
    local lib = cdo("/Script/DogwoodQuest.Default__QuestHelperBlueprintLibrary")
    if lib then
        local tag = call(lib, "GetQuestCourtTag", quest)
        if tag ~= nil then tagName = str(get(tag, "TagName")) end
        if tagName == "None" or tagName == "" then tagName = nil end
    end
    local p = (path or ""):lower()
    local who
    if p:find("ambruspoi", 1, true) or p:find("/oa1", 1, true) then who = "Ambrus"
    elseif p:find("bakir_pois", 1, true) or p:find("/ob1", 1, true) then who = "Bakir"
    elseif p:find("xanthe_pois", 1, true) or p:find("/ox1", 1, true) then who = "Xanthe" end
    if not who and tagName then
        who = tagName:match("Ambrus") or tagName:match("Bakir") or tagName:match("Xanthe")
    end
    return who, tagName
end

local function categoryOf(newType, path, court, courtTag)
    if newType == 0 then return "main" end
    if court or courtTag then return "court_activity" end
    local p = (path or ""):lower()
    if p:find("/_side_quests/", 1, true) then return "side" end
    if p:find("/quest/q%d") then return "main" end
    if newType == 2 or p:find("/_open_world/", 1, true) or p:find("poi", 1, true) then return "activity" end
    return "side"
end

local WAIT_PATTERNS = { "^give .+ a day", "^give .+ time", "^wait", "return tomorrow", "come back tomorrow",
                        "some time has passed", "in a day", "next day" }
local function waitHint(text, desc)
    local s = ((text or "") .. " | " .. (desc or "")):lower()
    for _, p in ipairs(WAIT_PATTERNS) do
        if s:find(p) then return true end
    end
    return false
end

---------------------------------------------------------------- reading
local function readObjectives(quest, timeSys)
    local current, done = {}, {}
    current.__array = true; done.__array = true
    local arr = get(quest, "Objectives")
    if arr == nil then return current, done end
    pcall(function()
        arr:ForEach(function(_, e)
            local o = e:get()
            local st = get(o, "State")
            if st == 1 then
                local text = trim(str(get(o, "Text")))
                local desc = trim(str(get(o, "ActiveObjectiveDescription")))
                local prog = get(o, "CompletedObjectiveTimeProgression")
                local maxc = get(o, "MaxCount")
                local entry = obj({ "text", "description", "segment_cost", "time_progression", "day_phase",
                                    "optional", "time_sensitive", "waiting", "progress" }, {
                    text = text or "",
                    description = desc,
                    segment_cost = segmentsFor(timeSys, prog),
                    time_progression = TIME_PROG[prog] or prog,
                    day_phase = DAY_PHASE[get(o, "DayPhase")] or get(o, "DayPhase"),
                    optional = get(o, "bIsOptional") == true,
                    time_sensitive = get(o, "bIsTimeSensitive") == true,
                    waiting = waitHint(text, desc),
                })
                if type(maxc) == "number" and maxc > 0 then
                    entry.progress = string.format("%d/%d", math.floor(get(o, "CurrentCount") or 0), maxc)
                end
                current[#current + 1] = entry
            elseif st == 2 or st == 3 then
                done[#done + 1] = (st == 3 and "[failed] " or "") .. (trim(str(get(o, "Text"))) or "")
            end
        end)
    end)
    return current, done
end

---------------------------------------------------------------- route table (route.lua)
-- Suggested play order, missable warnings and tips, keyed by in-game quest name.
-- Built from public guides (credits in route\SOURCES.md). Optional: the mod works without it.
-- Matched by quest asset path first (same in every game language), then name, id and name tail.
local ROUTE, ROUTE_BY_ID, ROUTE_BY_TAIL, ROUTE_BY_ASSET = {}, {}, {}, {}
do
    local ok, t = pcall(require, "route")
    if ok and type(t) == "table" then
        ROUTE = t
        for name, r in pairs(t) do
            if type(r) == "table" then
                if r.id and r.id ~= "" then ROUTE_BY_ID[r.id] = r end
                if r.asset and r.asset ~= "" then ROUTE_BY_ASSET[r.asset] = r end
                local tail = name:match(":%s*(.+)$")
                if tail then ROUTE_BY_TAIL[tail:lower()] = r end
            end
        end
    end
end

local function routeFor(name, id, asset)
    local r = asset and ROUTE_BY_ASSET[asset]
    if not r and not name then return nil end
    r = r or ROUTE[name] or (id and ROUTE_BY_ID[id])
    if not r then
        local tail = name:match(":%s*(.+)$")
        if tail then r = ROUTE_BY_TAIL[tail:lower()] end
    end
    if r and r.phase and r.phase:match("^0") then return nil end   -- "0 Meta" parent/collection rows
    return r
end

local function readQuest(q, key, timeSys)
    local asset = get(q, "QuestAssetPtr")
    local path = live(asset) and objpath(asset) or nil
    local newType = get(q, "NewType")
    local court, courtTag = courtOf(q, path)
    local state = get(q, "State")
    local rec = obj({ "name", "id", "asset", "category", "court", "status", "day_phase", "current_objectives",
                      "completed_objectives" }, {
        name = trim(str(get(q, "Title"))) or "?",
        id = str(get(q, "InstanceId")) or key,
        asset = path,
        category = categoryOf(newType, path, court, courtTag),
        court = court,
        status = QUEST_STATE[state] or tostring(state),
        day_phase = DAY_PHASE[get(q, "DayPhase")],
    })
    if courtTag then rec.court_tag = courtTag; table.insert(rec.__order, 6, "court_tag") end
    if state == 1 then
        rec.current_objectives, rec.completed_objectives = readObjectives(q, timeSys)
    end
    local r = routeFor(rec.name, rec.id, rec.asset)
    if r then
        -- pointer and spoiler: a step-specific pair when the route has one for a current step, else the quest's own
        local hint, spoiler = r.hint, r.spoiler
        if type(r.steps) == "table" then
            for _, o in ipairs(rec.current_objectives or {}) do
                local s = o.text and r.steps[o.text]
                if s then hint, spoiler = s.hint or hint, s.spoiler or spoiler; break end
            end
        end
        rec.route = obj({ "order", "phase", "region", "level", "missable", "warning", "tip", "hint", "spoiler" }, {
            order = r.order, phase = r.phase, region = r.region ~= "" and r.region or nil,
            level = r.level ~= "" and r.level or nil, missable = r.missable == true,
            warning = r.warning ~= "" and r.warning or nil, tip = r.tip ~= "" and r.tip or nil,
            hint = (hint and hint ~= "") and hint or nil,
            spoiler = (spoiler and spoiler ~= "") and spoiler or nil,
        })
        table.insert(rec.__order, "route")
    end
    return rec
end

local function readMap(journal, mapName, timeSys, into)
    local m = get(journal, mapName)
    if m == nil then return 0 end
    local n = 0
    pcall(function()
        m:ForEach(function(k, v)
            local q = v:get()
            if live(q) then
                n = n + 1
                into[#into + 1] = readQuest(q, str(k:get()), timeSys)
            end
        end)
    end)
    return n
end

-- Time-segment settings from the game's DogwoodSystemSettings defaults (read once).
local segSettings
local function readSegSettings()
    if segSettings then return segSettings end
    local s = { per12 = 8, start = 8, day = {}, night = {} }
    local cfgObj = cdo("/Script/DogwoodSystem.Default__DogwoodSystemSettings")
    if cfgObj then
        local p = get(cfgObj, "TimeSegmentsPer12H"); if type(p) == "number" and p > 0 then s.per12 = p end
        local st = get(cfgObj, "DaytimeStartHour"); if type(st) == "number" then s.start = st end
        for _, pair in ipairs({ { "DayTimeNamesByStartSegment", s.day }, { "NightTimeNamesByStartSegment", s.night } }) do
            local m = get(cfgObj, pair[1])
            if m then
                pcall(function()
                    m:ForEach(function(k, v)
                        local idx = k:get(); local name = str(v:get())
                        if type(idx) == "number" and name then pair[2][#pair[2] + 1] = { idx, name } end
                    end)
                end)
                table.sort(pair[2], function(a, b) return a[1] < b[1] end)
            end
        end
    end
    segSettings = s
    return s
end

local function segmentInfo(hour)
    local s = readSegSettings()
    local since = (hour - s.start) % 24
    local isDay = since < 12
    local segLen = 12 / s.per12
    local idx = math.floor((since % 12) / segLen + 1e-6)
    if idx >= s.per12 then idx = s.per12 - 1 end
    local name
    for _, e in ipairs(isDay and s.day or s.night) do
        if e[1] <= idx then name = e[2] end
    end
    -- segments left before the phase flips (day->night or night->day), counting the current one
    return isDay, idx + 1, s.per12, name, s.per12 - idx
end

local function readClock(timeSys)
    local c = obj({ "day", "time", "phase", "segment", "segment_index", "segments_per_phase",
                    "segments_left_in_phase", "is_day", "coronation_day", "days_until_coronation", "playtime" }, {})
    if not timeSys then return c end
    c.day = call(timeSys, "GetCurrentDay")
    local t = call(timeSys, "GetCurrentDayTime")
    local h, m = structTime(t)
    if h then c.time = string.format("%02d:%02d", h, m) end
    local hour = call(timeSys, "GetCurrentDayTimeAsFloat")
    if type(hour) ~= "number" and h then hour = h + m / 60 end
    if type(hour) == "number" then
        local isDay, idx, per, name, left = segmentInfo(hour)
        c.is_day = isDay
        c.phase = isDay and "day" or "night"
        c.segment = name
        c.segment_index = idx
        c.segments_per_phase = per
        c.segments_left_in_phase = left
    end
    local goal = call(timeSys, "GetMainGoalDay")
    if type(goal) == "number" and goal > 0 then
        c.coronation_day = goal
        -- matches the journal's "Days Until Brencis's Coronation" (day 17, goal 31 -> 13)
        if type(c.day) == "number" then c.days_until_coronation = goal - c.day - 1 end
    end
    c.playtime = NULL
    return c
end

local function readPlayer()
    local p = obj({ "level", "xp", "infamy" }, {})
    local cd = instanceOf("CharacterDevelopmentSubsystem")
    if cd then
        p.level = call(cd, "GetCurrentLevel")
        p.xp = call(cd, "GetCurrentXP")
    end
    local court = instanceOf("CourtSubsystem")
    if court then
        p.infamy = obj({ "alert_level", "threshold_level", "stage", "percent" }, {
            alert_level = call(court, "GetAlertLevel"),
            threshold_level = call(court, "GetCurrentAlertThresholdLevel"),
            stage = call(court, "GetAlertStage"),
            percent = call(court, "GetAlertLevelPercentage"),
        })
    end
    return p
end

---------------------------------------------------------------- court (read-only getters)
local COURT_STATUS = { [0] = "hidden", [1] = "revealed", [2] = "resolved" }
local POWER_STATE  = { [0] = "full", [1] = "mid", [2] = "low", [3] = "depleted" }
local ALLEGIANCE   = { [0] = "none", [1] = "Brencis", [2] = "Ambrus", [3] = "Xanthe", [4] = "Bakir" }
local ALERT_STAGE  = { [0] = "low", [1] = "medium", [2] = "high" }

local function readCourtEntry(e, wc, depth, seen)
    if not live(e) or depth > 4 then return nil end
    local key = fullname(e) or tostring(e)
    if seen[key] then return nil end
    seen[key] = true
    local cls = ""
    pcall(function() cls = e:GetClass():GetFName():ToString() end)
    local r = obj({ "name", "allegiance", "kind", "status", "power", "power_state", "activities_resolved",
                    "activities_total", "quest", "children" }, {
        name = trim(str(get(e, "DisplayName"))),
        allegiance = ALLEGIANCE[get(e, "Allegiance")],
        kind = cls:gsub("CourtEntry$", ""):gsub("^$", "Entry"),
    })
    local st = call(e, "GetCourtEntryStatus", wc); r.status = COURT_STATUS[st] or st
    local pw = call(e, "GetPowerLevel", wc); if type(pw) == "number" then r.power = math.floor(pw * 100 + 0.5) / 100 end
    local ps = call(e, "GetCourtEntryPowerState", wc); r.power_state = POWER_STATE[ps] or ps
    local tot = call(e, "GetChildActivityCount")
    if type(tot) == "number" and tot > 0 then
        r.activities_total = tot
        r.activities_resolved = call(e, "GetResolvedChildActivityCount", wc)
    end
    local tq = get(e, "TargetQuest")
    if live(tq) then r.quest = trim(str(get(tq, "Title"))) end
    local kids = get(e, "Children")
    if kids then
        local list = { __array = true }
        pcall(function()
            kids:ForEach(function(_, c)
                local child = readCourtEntry(c:get(), wc, depth + 1, seen)
                if child then list[#list + 1] = child end
            end)
        end)
        if #list > 0 then r.children = list end
    end
    return r
end

local function readCourt()
    local court = instanceOf("CourtSubsystem")
    if not court then return nil end
    local wc = instanceOf("PlayerController") or court
    local c = obj({ "infamy", "infamy_threshold", "infamy_stage", "infamy_percent", "tree" }, {
        infamy = call(court, "GetAlertLevel"),
        infamy_threshold = call(court, "GetCurrentAlertThresholdLevel"),
        infamy_stage = ALERT_STAGE[call(court, "GetAlertStage")],
        infamy_percent = call(court, "GetAlertLevelPercentage"),
    })
    local root = get(court, "CourtEntryRoot")
    if not live(root) then root = call(court, "GetRootEntry") end
    if live(root) then c.tree = readCourtEntry(root, wc, 0, {}) end
    return c
end

---------------------------------------------------------------- timers (experimental probe)
-- The game keeps a timer's start time in native code. We record what is reflected:
-- running wait controllers (type + the condition they belong to, if reachable) and when each
-- active objective was revealed, to see whether exact "segments left" can be computed.
local function readTimers(qs)
    local out = { __array = true }
    local wcMap = get(qs, "WaitControllers")
    if not wcMap then return out end
    pcall(function()
        wcMap:ForEach(function(k, v)
            local ctl = v:get()
            if live(ctl) then
                local cls = ""
                pcall(function() cls = ctl:GetClass():GetFName():ToString() end)
                if cls:find("Time") or cls:find("Day") or cls:find("Timer") or cls:find("Wait") then
                    local rec = obj({ "controller", "outer", "condition", "days", "game_time", "seconds" }, {
                        controller = cls,
                    })
                    local okO, outer = pcall(function() return ctl:GetOuter() end)
                    if okO and live(outer) then rec.outer = fullname(outer) end
                    -- condition object may be reachable as a property on some controllers
                    for _, pn in ipairs({ "Condition", "ConditionType", "Node", "OwnerNode" }) do
                        local cnd = get(ctl, pn)
                        if live(cnd) then
                            rec.condition = fullname(cnd)
                            local gt = get(cnd, "GameTimeToPass")
                            if gt then
                                rec.game_time = string.format("%dd %02d:%02d", get(gt, "Day") or 0,
                                    get(gt, "Hour") or 0, get(gt, "Minute") or 0)
                            end
                            local d = get(cnd, "Day"); if type(d) == "number" then rec.days = d end
                            local s = get(cnd, "TotalTime"); if type(s) == "number" then rec.seconds = s end
                            break
                        end
                    end
                    out[#out + 1] = rec
                end
            end
        end)
    end)
    return out
end

local CAT_ORDER = { main = 1, side = 2, court_activity = 3, activity = 4 }
local ST_ORDER  = { active = 1, failed = 2, completed = 3 }

local function build()
    local qs = instanceOf("QuestSystemImpl")
    local journal = qs and get(qs, "Journal")
    if not live(journal) then return nil, "quest journal not found (is a save loaded?)" end
    local timeSys = instanceOf("TimeSystemImpl")

    local quests = { __array = true }
    local nOpen = readMap(journal, "OpenedQuests", timeSys, quests)
    local nDone = readMap(journal, "FinishedQuests", timeSys, quests)
    if nOpen + nDone == 0 then return nil, "journal is empty (main menu?)" end
    table.sort(quests, function(a, b)
        local sa, sb = ST_ORDER[a.status] or 9, ST_ORDER[b.status] or 9
        if sa ~= sb then return sa < sb end
        local ca, cb = CAT_ORDER[a.category] or 9, CAT_ORDER[b.category] or 9
        if ca ~= cb then return ca < cb end
        return a.name < b.name
    end)

    local counts = { active = 0, completed = 0, failed = 0 }
    for _, q in ipairs(quests) do counts[q.status] = (counts[q.status] or 0) + 1 end

    local tracked = obj({ "quest", "main_quest" }, {})
    local tq = call(journal, "GetTrackedQuest");     if live(tq) then tracked.quest = trim(str(get(tq, "Title"))) end
    local tm = call(journal, "GetTrackedMainQuest"); if live(tm) then tracked.main_quest = trim(str(get(tm, "Title"))) end

    local okC, court = pcall(readCourt)
    return obj({ "generated", "mod_version", "clock", "player", "tracked", "counts", "court",
                 "quests" }, {
        generated = os.date("%Y-%m-%d %H:%M:%S"),
        mod_version = VERSION,
        clock = readClock(timeSys),
        player = readPlayer(),
        tracked = tracked,
        counts = counts,
        court = okC and court or nil,
        quests = quests,
    })
end

---------------------------------------------------------------- writing
local function csvField(s)
    s = tostring(s == nil and "" or s)
    if s:find('[,"\n\r]') then s = '"' .. s:gsub('"', '""') .. '"' end
    return s
end

local function writeFile(path, text)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write(text); f:close()
    return true
end

local function writeCsv(data)
    local lines = { "name,internal_id,asset,category,status,current_objective,segment_cost,day_phase" }
    for _, q in ipairs(data.quests) do
        local objs = q.current_objectives or {}
        local texts, segs, phases = {}, {}, {}
        for _, o in ipairs(objs) do
            texts[#texts + 1] = o.text
            segs[#segs + 1] = (o.segment_cost == NULL) and "?" or tostring(o.segment_cost)
            phases[#phases + 1] = o.day_phase
        end
        lines[#lines + 1] = table.concat({ csvField(q.name), csvField(q.id), csvField(q.asset), csvField(q.category),
            csvField(q.status), csvField(table.concat(texts, " / ")), csvField(table.concat(segs, " / ")),
            csvField(table.concat(phases, " / ")) }, ",")
    end
    -- UTF-8 BOM so Excel shows accents correctly
    return writeFile(OUT_DIR .. "\\latest.csv", "\239\187\191" .. table.concat(lines, "\r\n") .. "\r\n")
end

local function pruneHistory(newFile)
    local KEEP = num("KeepHistory")
    if KEEP <= 0 then return end
    local idx = HIST_DIR .. "\\index.txt"
    local list = {}
    local f = io.open(idx, "r")
    if f then for line in f:lines() do if line ~= "" then list[#list + 1] = line end end; f:close() end
    list[#list + 1] = newFile
    while #list > KEEP do os.remove(HIST_DIR .. "\\" .. table.remove(list, 1)) end
    writeFile(idx, table.concat(list, "\n") .. "\n")
end

local lastBody = nil
local lastDumpTime, lastDumpReason = nil, nil
-- prebuilt: data already read by the caller (the F6 menu); onlyIfChanged: skip when nothing changed
local function dump(reason, periodic, prebuilt, onlyIfChanged)
    local t0 = os.clock()
    local data, err = prebuilt, nil
    if not data then data, err = build() end
    if not data then
        if not periodic then log("nothing written: " .. tostring(err)) end
        return false
    end
    local out = {}
    encode(data, "", out)
    local json = table.concat(out) .. "\n"
    local body = json:gsub('"generated": "[^"]*"', "", 1)
    if onlyIfChanged and body == lastBody then return true end
    if periodic then
        -- background refresh: only rewrite latest.* when something changed, no history, no log line
        if body == lastBody then return true end
        lastBody = body
        if writeFile(OUT_DIR .. "\\latest.json", json) and on("WriteCsv") then writeCsv(data) end
        lastDumpTime, lastDumpReason = os.date("%H:%M:%S"), "background refresh"
        return true
    end
    lastBody = body
    lastDumpTime, lastDumpReason = os.date("%H:%M:%S"), reason
    ensureDirs()
    if not writeFile(OUT_DIR .. "\\latest.json", json) then log("could not write latest.json"); return false end
    local stamp = os.date("%Y%m%d_%H%M%S")
    local day = (data.clock and data.clock.day) or 0
    local hist = string.format("questdump_%s_day%s.json", stamp, tostring(day))
    if writeFile(HIST_DIR .. "\\" .. hist, json) then pruneHistory(hist) end
    if on("WriteCsv") then writeCsv(data) end
    log(string.format("%s: day %s, %d active / %d completed / %d failed -> latest.json (%.2f s)",
        reason, tostring(data.clock.day), data.counts.active or 0, data.counts.completed or 0,
        data.counts.failed or 0, os.clock() - t0))
    return true
end

---------------------------------------------------------------- triggers
local busy = false
-- dumpNow: call only on the game thread (scheduler tasks, hooks, console commands)
local function dumpNow(reason)
    if busy then return end
    busy = true
    local ok, err = pcall(dump, reason)
    if not ok then log("dump failed: " .. tostring(err)) end
    if cfg.Discovery then
        local okD, discover = pcall(require, "discovery")
        if okD and type(discover) == "function" then
            local ok2, e2 = pcall(discover)
            if not ok2 then log("discovery failed: " .. tostring(e2)) end
        end
    end
    busy = false
end
-- runDump: safe from any thread (hotkeys); hops to the game thread once
local function runDump(reason)
    if busy then return end
    ExecuteInGameThread(function() dumpNow(reason) end)
end

if Key[HOTKEY] then
    RegisterKeyBind(Key[HOTKEY], function() runDump("hotkey") end)
else
    log("unknown Hotkey '" .. tostring(HOTKEY) .. "' in config.lua, hotkey disabled")
end
RegisterConsoleCommandHandler("questdump", function() runDump("console"); return true end)
RegisterConsoleCommandHandler("nextstep", function() runDump("console"); return true end)

-- Developer: UI discovery on F7 (only when UiDiscovery = true in config.lua)
if cfg.UiDiscovery and Key.F7 then
    local okU, uiDiscover = pcall(require, "discovery_ui")
    if okU and type(uiDiscover) == "function" then
        RegisterKeyBind(Key.F7, function()
            ExecuteInGameThread(function()
                local ok, err = pcall(uiDiscover)
                if not ok then log("UI discovery failed: " .. tostring(err)) end
            end)
        end)
        log("UI discovery armed on F7")
    else
        log("UI discovery not loaded: " .. tostring(uiDiscover))
    end
end

-- Developer: quest catalog on F7 (only when QuestCatalog = true in config.lua)
if cfg.QuestCatalog and Key.F7 and not cfg.UiDiscovery then
    -- The script file is re-read on every press, so it can be updated without restarting the game.
    local catalogPath = package.searchpath and package.searchpath("discovery_quests", package.path)
    if catalogPath then
        RegisterKeyBind(Key.F7, function()
            ExecuteInGameThread(function()
                local okL, catalog = pcall(dofile, catalogPath)
                if not okL or type(catalog) ~= "function" then
                    log("quest catalog not loaded: " .. tostring(catalog)); return
                end
                local ok, err = pcall(catalog)
                if not ok then log("quest catalog failed: " .. tostring(err)) end
            end)
        end)
        log("quest catalog armed on F7: " .. catalogPath)
    else
        log("quest catalog: discovery_quests.lua not found on package.path")
    end
end

---------------------------------------------------------------- in-game console summary ("qd")
-- Type `qd` in the game console (~ or F10) to print a planner summary there.
-- `qd all` also lists activities in "Do now". Reads live data; writes nothing.
local SEGS_PER_DAY = 16

local function summaryLines(data, showAll)
    local L = {}
    local function add(s) L[#L + 1] = s end
    local c, p = data.clock or {}, data.player or {}
    local phase = c.phase or (c.is_day and "day" or "night")
    add(string.format("=== Next Step  |  Day %s  %s %s (%s/%s)  %s  |  Lv %s ===",
        tostring(c.day), phase == "day" and "DAY" or "NIGHT", c.segment or "", tostring(c.segment_index or "?"),
        tostring(c.segments_per_phase or "?"), c.time or "", tostring(p.level or "?")))
    add(string.format("Last dump to file: %s%s", lastDumpTime or "none this session",
        lastDumpReason and (" (" .. lastDumpReason .. ")") or ""))

    -- time budget
    local left = c.segments_left_in_phase or 0
    local per = c.segments_per_phase or 8
    local today = left + ((phase == "day") and per or 0)
    local need, needOpt = 0, 0
    local doNow, timers = {}, {}
    for _, q in ipairs(data.quests or {}) do
        if q.status == "active" then
            for _, o in ipairs(q.current_objectives or {}) do
                local cost = (type(o.segment_cost) == "number") and o.segment_cost or 0
                if o.optional then needOpt = needOpt + cost else need = need + cost end
                if o.waiting then
                    timers[#timers + 1] = string.format("  ~ %s  (%s)", o.text, q.name)
                elseif (o.day_phase == "any" or o.day_phase == phase)
                    and (showAll or q.category ~= "activity" or cost > 0) then
                    doNow[#doNow + 1] = { o = o, q = q, cost = cost, locked = (o.day_phase == phase) }
                end
            end
        end
    end
    if c.days_until_coronation then
        add(string.format("Coronation in %d days  |  ~%d segments left (%d x %d + %d today)  |  current steps cost %d%s",
            c.days_until_coronation, c.days_until_coronation * SEGS_PER_DAY + today, c.days_until_coronation,
            SEGS_PER_DAY, today, need, needOpt > 0 and string.format(" (+%d optional)", needOpt) or ""))
    end

    table.sort(doNow, function(a, b)
        if a.locked ~= b.locked then return a.locked end
        if a.cost ~= b.cost then return a.cost > b.cost end
        return a.q.name < b.q.name
    end)
    add(string.format("-- Do now (%s, %d segments left in it) --", phase, left))
    for i, e in ipairs(doNow) do
        if i > 12 then add(string.format("  ... +%d more (qd all)", #doNow - 12)); break end
        local tag = e.locked and (phase == "day" and "[day] " or "[night] ") or ""
        local cost = e.cost > 0 and string.format("  [%d seg]", e.cost) or ""
        local warn = (e.cost > left) and ("  ! runs into " .. (phase == "day" and "night" or "day")) or ""
        add(string.format("  %s%s%s%s  - %s%s", tag, e.o.text, cost, warn, e.q.name,
            e.q.court and (" [" .. e.q.court .. "]") or ""))
    end
    if #doNow == 0 then add("  nothing available in this phase") end

    if #timers > 0 then
        add("-- Waiting --")
        for _, t in ipairs(timers) do add(t) end
    end

    local court = data.court
    if court then
        add(string.format("-- Court -- infamy %s, stage %s (%s%%)", tostring(court.infamy), tostring(court.infamy_stage),
            court.infamy_percent and tostring(math.floor(court.infamy_percent * 100 + 0.5)) or "?"))
        local open = {}
        for _, q in ipairs(data.quests or {}) do
            if q.status == "active" and q.court then open[q.court] = (open[q.court] or 0) + 1 end
        end
        local tree = court.tree or {}
        for _, ch in ipairs(tree.children or {}) do
            add(string.format("  %-7s %-9s power %-8s %s/%s done, %d open", ch.name or ch.allegiance or "?",
                ch.status or "?", ch.power_state or "?", tostring(ch.activities_resolved or "?"),
                tostring(ch.activities_total or "?"), open[ch.allegiance or ch.name] or 0))
        end
    end
    return L
end

local function printSummary(Ar, params)
    local showAll = params and params[1] == "all"
    local data, err = build()
    local lines = data and summaryLines(data, showAll) or { "Next Step: " .. tostring(err) }
    for _, line in ipairs(lines) do
        local ok = Ar and pcall(function() Ar:Log(line) end)
        if not ok then print(line .. "\n") end
    end
end

for _, cmd in ipairs({ "qd", "quests" }) do
    RegisterConsoleCommandHandler(cmd, function(_, Parameters, Ar)
        local ok, err = pcall(printSummary, Ar, Parameters)
        if not ok then log("summary failed: " .. tostring(err)) end
        return true
    end)
end

-- Auto dump after a save loads. ClientRestart fires whenever the player controller gets a pawn
-- (main menu, save load, fast travel). We debounce it and only dump once the player character
-- exists and the journal has quests, so the main menu writes nothing.
local pending = false
local function isPlayerInWorld(pc)
    local pawn = get(pc, "Pawn")
    if not live(pawn) then return false end
    local n = fullname(pawn) or ""
    return n:find("PlayerCharacter", 1, true) ~= nil
end

do  -- hook always registered; the AutoDumpOnLoad setting is checked when it fires
    local ok = pcall(RegisterHook, "/Script/Engine.PlayerController:ClientRestart", function(ctx)
        if pending then return end
        local pc = nil
        pcall(function() pc = ctx:get() end)
        pending = true
        laterSec(AUTO_DELAY / 1000, function()
            pending = false
            local okp, inWorld = pcall(isPlayerInWorld, pc)
            if okp and inWorld and on("AutoDumpOnLoad") then
                dumpNow("auto (save loaded)")
            end
        end)
    end)
    if not ok then log("could not hook ClientRestart; auto dump disabled (hotkey still works)") end
end

-- Start the planner overlay alongside the game. It is a separate read-only window that exits
-- by itself when Dawnwalker.exe closes, and refuses to start twice.
if cfg.LaunchOverlay and type(cfg.OverlayPath) == "string" then
    local f = io.open(cfg.OverlayPath, "r")
    if f then
        f:close()
        os.execute('start "" pythonw "' .. cfg.OverlayPath .. '"')
        log("overlay started")
    else
        log("overlay not found at " .. cfg.OverlayPath)
    end
end

-- Background refresh: every RefreshSeconds (setting, min 10, 0 = off) rewrite latest.* if
-- changed. The interval is re-read each round, so changing it in
-- Mod Settings applies without a restart. Functions are created once.
local function refreshBody()
    if busy then return end
    busy = true
    pcall(dump, "refresh", true)
    busy = false
end
local function refreshTick()
    local period = num("RefreshSeconds")
    if period > 0 then
        refreshBody()
        if period < 10 then period = 10 end
        laterSec(period, refreshTick)
    else
        laterSec(10, refreshTick)   -- off: just check the setting again later
    end
end
laterSec(math.max(10, num("RefreshSeconds")), refreshTick)

---------------------------------------------------------------- on-screen text (UI only)
-- Everything below only changes text that the game draws (labels in the journal, the toast /
-- banner). It never touches quests, time, the player or saves.
local TEXTLIB
local function toText(s)
    if not live(TEXTLIB) then
        local ok, l = pcall(StaticFindObject, "/Script/Engine.Default__KismetTextLibrary")
        TEXTLIB = ok and l or nil
    end
    if not live(TEXTLIB) then return nil end
    local ok, t = pcall(function() return TEXTLIB:Conv_StringToText(s) end)
    return ok and t or nil
end

local function labelText(w)
    if not live(w) then return nil end
    local ok, t = pcall(function() return w:GetText():ToString() end)
    return ok and t or nil
end

local function setLabel(w, s)
    if not live(w) then return false end
    local txt = toText(s)
    if txt == nil then return false end
    return pcall(function() w:SetText(txt) end)
end

local function phaseWord(c) return (c.phase == "day") and "day" or "night" end

-- "Small" activities: nano POIs such as destroyed shrines, banners, attics, wisps, treasure maps.
-- Hidden from "Next" when the IncludeSmallActivities setting is off.
local function isSmallActivity(q)
    local id = (q.id or ""):lower()
    local asset = (q.asset or ""):lower()
    return id:find("^npoi") ~= nil or id:find("^nanopoi") ~= nil or asset:find("/nanopoi", 1, true) ~= nil
end
local function allowedForNext(q)
    return on("IncludeSmallActivities") or not isSmallActivity(q)
end

-- A court activity whose lord is already defeated (court entry "resolved", e.g. Ambrus) no longer
-- weakens anyone, so spending time segments on it is not advisable.
local function lordDefeated(data, q)
    if not q.court then return false end
    if not on("SkipDefeatedLords") then return false end
    local tree = data.court and data.court.tree
    for _, ch in ipairs((tree and tree.children) or {}) do
        if (ch.allegiance == q.court or ch.name == q.court) then
            return ch.status == "resolved" or ch.power_state == "depleted"
        end
    end
    return false
end

-- (c) journal additions: hooks on the journal widgets' own update functions
local JOURNAL = "/Game/_Dawnwalker/UI/_Unified/GameHub/Journal/"
local journalHooks = {
    { JOURNAL .. "WBP_Journal_Timeline.WBP_Journal_Timeline_C:Update Current Time", "timeline" },
    { JOURNAL .. "WBP_Journal_QuestList_QuestEntry.WBP_Journal_QuestList_QuestEntry_C:Update Quest Info", "quest" },
}
local hookedJ = {}
local journalCache = nil   -- built once per journal opening (cheap, ~0.05 s)
local journalCacheAt = 0

local function journalData()
    local now = os.clock()
    if journalCache and now - journalCacheAt < 2 then return journalCache end
    journalCache = build()
    journalCacheAt = now
    return journalCache
end

local function onTimeline(w)
    if not live(w) then return end
    local data = journalData(); if not data then return end
    local c = data.clock or {}
    local lbl = w.DayCountLabel
    local cur = labelText(lbl)
    if not cur or cur:find("segments", 1, true) then return end
    local left = c.segments_left_in_phase or 0
    local per = c.segments_per_phase or 8
    local today = left + ((c.phase == "day") and per or 0)
    local total = (c.days_until_coronation or 0) * 16 + today
    setLabel(lbl, string.format("%s   (~%d segments  ·  %d left this %s)", cur, total, left, phaseWord(c)))
end

local function onQuestEntry(w)
    if not live(w) then return end
    local q = w["Shown Quest"]
    if not live(q) then return end
    local asset = get(q, "QuestAssetPtr")
    local path = live(asset) and objpath(asset) or nil
    local court = courtOf(q, path)
    local r = (get(q, "State") == 1) and routeFor(trim(str(get(q, "Title"))), str(get(q, "InstanceId")), path) or nil
    local add = ""
    if court then
        local data = journalData()
        local dead = data and lordDefeated(data, { court = court })
        add = add .. "  [" .. court .. (dead and ", defeated" or "") .. "]"
    end
    if r and r.missable and on("MissableWarnings") then add = add .. "  (missable)" end
    if add ~= "" then
        local lbl = w.QuestNameLabel
        local cur = labelText(lbl)
        if cur and not cur:find(add, 1, true) then setLabel(lbl, cur .. add) end
    end
    -- objective rows: mark waiting steps
    local box = w.ObjectiveEntryBox
    if not live(box) then return end
    local okC, kids = pcall(function() return box:GetAllChildren() end)
    if not okC or kids == nil then return end
    pcall(function()
        kids:ForEach(function(_, e)
            local row = e:get()
            if live(row) then
                local o = row["Shown Objective"]
                local text = o and trim(str(get(o, "Text")))
                local desc = o and trim(str(get(o, "ActiveObjectiveDescription")))
                if text and waitHint(text, desc) then
                    local lbl = row.ObjectiveNameLabel
                    local cur = labelText(lbl)
                    if cur and not cur:find("(waiting)", 1, true) then setLabel(lbl, cur .. "  (waiting)") end
                end
            end
        end)
    end)
end

-- One queue, one pending flush. Functions passed to ExecuteWithDelay / ExecuteInGameThread are
-- created once here, not per row.
local jQueue, jFlushPending = {}, false
local function flushJournal()
    local q = jQueue
    jQueue = {}
    jFlushPending = false
    if not on("JournalExtras") then return end
    local done = {}
    local okN, errN = 0, nil
    for _, it in ipairs(q) do
        local key = fullname(it.w) or tostring(it.w)
        if not done[key] and live(it.w) then
            done[key] = true
            local ok, err = pcall(it.kind == "timeline" and onTimeline or onQuestEntry, it.w)
            if ok then okN = okN + 1 else errN = err end
        end
    end
    if errN then log("journal extras error: " .. tostring(errN)) end
end

local function queueJournal(w, kind)
    jQueue[#jQueue + 1] = { w = w, kind = kind }
    if not jFlushPending then
        jFlushPending = true
        later(8, flushJournal)   -- ~0.1-0.25 s, on the game thread
    end
end

local function hookJournal()
    local left = 0
    for i, h in ipairs(journalHooks) do
        if not hookedJ[i] then
            local kind = h[2]
            -- Blueprint functions need BOTH a pre and a post callback in this UE4SS build: with only
            -- one, UE4SS logs "Ref was not function" and crashed the game (2026-11-27, 2nd journal
            -- open). We only remember the widget in the pre hook and do the work after the
            -- function has finished, from the game thread, on a fresh liveness check.
            local pending = {}
            local seen = { pre = 0, post = 0, run = 0 }
            local function note(what, extra)
                seen[what] = seen[what] + 1
                if seen[what] <= 2 then log(string.format("journal %s: %s #%d %s", kind, what, seen[what], extra or "")) end
            end
            local function grab(ctx)
                local w
                if ctx ~= nil then pcall(function() w = ctx:get() end) end
                return w
            end
            -- Observed 2026-11-27: on these Blueprint functions only the PRE callback ever runs, but
            -- a POST function must still be supplied. Scheduling one delayed callback PER ROW
            -- (100+ when the journal opens) crashed UE4SS on the 2nd opening ("Ref was not
            -- function"), so the pre hook now only queues the widget, and a single shared flush
            -- per journal opening does the work on the game thread.
            local function post() end
            local function pre(ctx)
                local w = grab(ctx)
                note("pre", live(w) and "(widget ok)" or "(no widget)")
                if w then queueJournal(w, kind) end
            end
            local ok = pcall(RegisterHook, h[1], pre, post)
            if ok then
                hookedJ[i] = { pre = pre, post = post }   -- keep strong references to the callbacks
                log("journal hook on: " .. kind)
            else
                left = left + 1
            end
        end
    end
    return left
end

-- Journal widget classes load the first time the menu opens; retry cheaply until hooked.
-- Hooks are only installed while JournalExtras is on; switching it off later just stops the
-- text changes (the queue is dropped in flushJournal).
local jTries, jPolling = 0, false
local function journalPoll()
    jTries = jTries + 1
    if on("JournalExtras") and hookJournal() > 0 and jTries < 400 then
        laterSec(3, journalPoll)
    else
        jPolling = false
    end
end
local function startJournalHooks()
    if jPolling or not on("JournalExtras") then return end
    jPolling, jTries = true, 0
    laterSec(3, journalPoll)
end
startJournalHooks()

---------------------------------------------------------------- Mod Settings Menu (live apply)
-- Dawnwalker Mod Menu writes config.ini when you press Apply and then notifies us through its
-- small API (dmm_api.lua, copied from the menu's integration kit). We just re-read the file.
local function onSettingsApplied()
    loadOpts()
    startJournalHooks()
    log("settings applied from Mod Settings Menu")
    later(1, refreshBody)    -- rewrite the dump with the new options (game thread)
end
do
    local okA, API = pcall(require, "dmm_api")
    if okA and type(API) == "table" and type(API.subscribe) == "function" then
        local okS, err = pcall(API.subscribe, MOD_ID, onSettingsApplied)
        if okS then log("Mod Settings Menu linked") else log("Mod Settings Menu link failed: " .. tostring(err)) end
    end
end

---------------------------------------------------------------- the F6 menu (menu.lua)
-- The planner menu replaces the old HUD "Next" line and the F6 summary toast (both removed in 2.0).
-- Never bind F5/F9: the game uses them for quicksave/quickload.
local RESERVED = { F5 = true, F9 = true }
local ROUTE_COUNT = 0
for _, r in pairs(ROUTE) do if type(r) == "table" then ROUTE_COUNT = ROUTE_COUNT + 1 end end
local menu = nil
do
    local okM, makeMenu = pcall(require, "menu")
    if okM and type(makeMenu) == "function" then
        local okC, m = pcall(makeMenu, {
            log = log, live = live, get = get, cdo = cdo, toText = toText, later = later, build = build,
            -- the menu passes the data it just read; latest.* (and a history copy) only when changed
            dumpFromMenu = function(data)
                if busy then return end
                busy = true
                local ok, err = pcall(dump, "menu (F6)", false, data, true)
                if not ok then log("dump failed: " .. tostring(err)) end
                busy = false
            end,
            on = on, num = num, phaseWord = phaseWord, allowedForNext = allowedForNext,
            lordDefeated = lordDefeated, route = ROUTE, routeCount = ROUTE_COUNT,
        })
        if okC then menu = m else log("menu could not start: " .. tostring(m)) end
    else
        log("menu.lua not loaded: " .. tostring(makeMenu))
    end
end
local function toggleMenu()
    if not menu then return end
    local ok, err = pcall(menu.toggle)
    if not ok then log("menu failed: " .. tostring(err)) end
end

local MENU_KEY = cfg.MenuHotkey or cfg.ToastHotkey or "F6"
if RESERVED[MENU_KEY] then
    log("MenuHotkey " .. MENU_KEY .. " is a game key (quicksave/quickload); using F6 instead")
    MENU_KEY = "F6"
end
if Key[MENU_KEY] then
    RegisterKeyBind(Key[MENU_KEY], function() ExecuteInGameThread(toggleMenu) end)
else
    log("unknown MenuHotkey '" .. tostring(MENU_KEY) .. "' in config.lua, menu key disabled")
end

-- Optional controller button that opens/closes the menu. UE4SS key binds are keyboard-only, so the
-- button state is read from the player controller (IsInputKeyDown, a read-only query) every few
-- frames by a loop registered ONCE. Off by default ("" in config.lua).
local PAD_BUTTON = cfg.MenuGamepadButton or ""
if PAD_BUTTON ~= "" and type(LoopInGameThreadAfterFrames) == "function" then
    local padKey = nil
    local padWasDown, padPC, padWait = false, nil, 0
    local function padCheck()
        if not live(padPC) then
            padPC = nil
            if padWait > 0 then padWait = padWait - 1; return end
            padWait = 50                                  -- look for the controller ~every 5 s at most
            local ok, pc = pcall(FindFirstOf, "PlayerController")
            if ok and live(pc) then padPC = pc else return end
        end
        if not padKey then padKey = { KeyName = FName(PAD_BUTTON) } end
        local ok, down = pcall(function() return padPC:IsInputKeyDown(padKey) end)
        down = ok and down == true
        if down and not padWasDown then toggleMenu() end
        padWasDown = down
    end
    local okL, errL = pcall(LoopInGameThreadAfterFrames, 6, function() pcall(padCheck) end)
    log(okL and ("controller menu button: " .. PAD_BUTTON) or ("controller button loop failed: " .. tostring(errL)))
end

log(string.format("v%s loaded. %s = menu, %s = dump, auto dump on load = %s",
    VERSION, MENU_KEY, HOTKEY, tostring(on("AutoDumpOnLoad"))))
