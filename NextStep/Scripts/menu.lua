-- Next Step: the F6 planner menu.
-- A panel drawn on top of the game's own HUD, built from the game's text widget and style (the
-- recipe MinimapOwn and the old tracker line used safely). Four pages: Today, Quests,
-- Time-sensitive, Court. Opening it can pause the game (setting PauseWhileOpen); that is the only
-- thing it changes besides its own widgets. It never touches quests, time, the player or saves.
--
-- Widgets are created once per HUD (the HUD is rebuilt after each save load), a few per frame
-- while the game is paused, then only their text, colour and position change.

return function(ctx)
    local log, live, get, cdo, toText = ctx.log, ctx.live, ctx.get, ctx.cdo, ctx.toText
    local M = {}

    ------------------------------------------------------------ steps log (each message once)
    local said = {}
    local function step(s)
        if not said[s] then said[s] = true; log("menu: " .. s) end
    end

    ------------------------------------------------------------ look
    local PW, PH = 1500, 840                      -- panel size in layout units (1920x1080 reference)
    -- The game's UI is authored at a 4K reference (its HUD font is sized for that), so layout units
    -- are multiplied by K = screen size in UI units / 1920x1080. Measured at build, 2 if that fails.
    local K = 2
    local DPX, DPW, DBOTTOM = 1136, 336, 732      -- details pane: left edge, width, last usable y
    local function rgb(r, g, b, a) return { R = r, G = g, B = b, A = a or 1 } end
    local C = {
        text   = rgb(0.94, 0.91, 0.85),
        dim    = rgb(0.66, 0.62, 0.56),
        faint  = rgb(0.46, 0.43, 0.39),
        soft   = rgb(0.79, 0.75, 0.68),
        gold   = rgb(0.89, 0.72, 0.32),
        orange = rgb(0.89, 0.47, 0.29),
        red    = rgb(0.80, 0.36, 0.33),
        beige  = rgb(0.79, 0.72, 0.60),
        green  = rgb(0.56, 0.70, 0.54),
        panel  = rgb(0.055, 0.047, 0.043, 0.95),
        shade  = rgb(0, 0, 0, 0.55),
        line   = rgb(0.24, 0.20, 0.16, 1),
        selbg  = rgb(0.89, 0.72, 0.32, 0.12),
        empty  = rgb(0.16, 0.14, 0.11, 1),
        clear  = rgb(0, 0, 0, 0),
    }
    local CAT = {
        goal = { "Main goal", C.orange }, main = { "Main quest", C.gold }, side = { "Side quest", C.gold },
        court_activity = { "Court activity", C.red }, activity = { "Activity", C.beige },
        lord = { "Court", C.red }, info = { "Overview", C.soft },
    }
    local VIS_SHOWN, VIS_COLLAPSED = 3, 1         -- HitTestInvisible: never takes the mouse

    ------------------------------------------------------------ widget state
    local W = {}                                  -- all our widgets by key
    local ui = { hud = nil, tree = nil, root = nil, canvas = nil, built = false, building = false,
                 queue = nil, failed = false }
    local ROWS = 10
    local ROW_Y0, ROW_H = 196, 56

    -- Lua wrappers of the same UObject are not ==; compare addresses (SkillNames lesson).
    local function sameObj(a, b)
        if not live(a) or not live(b) then return false end
        local okA, x = pcall(function() return a:GetAddress() end)
        local okB, y = pcall(function() return b:GetAddress() end)
        return okA and okB and x == y
    end

    local function widgetClass(o)
        local ok, n = pcall(function() return o:GetClass():GetFName():ToString() end)
        return ok and n or "?"
    end

    local function placeIn(canvas, w, x, y, ww, hh, full)
        local slot
        pcall(function() slot = canvas:AddChildToCanvas(w) end)
        if not live(slot) then return nil end
        if full then
            pcall(function() slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } }) end)
            pcall(function() slot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 }) end)
        else
            pcall(function() slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } }) end)
            pcall(function() slot:SetAlignment({ X = 0, Y = 0 }) end)
            pcall(function() slot:SetAutoSize(false) end)
            pcall(function() slot:SetSize({ X = ww * K, Y = hh * K }) end)
            pcall(function() slot:SetPosition({ X = (x - PW / 2) * K, Y = (y - PH / 2) * K }) end)
        end
        return slot
    end

    local function move(key, x, y)
        local e = W[key]
        if not e or not live(e.slot) then return end
        if e.x == x and e.y == y then return end
        e.x, e.y = x, y
        pcall(function() e.slot:SetPosition({ X = (x - PW / 2) * K, Y = (y - PH / 2) * K }) end)
    end

    -- box size in layout units (before the widget's own render scale)
    local function resize(key, w, h)
        local e = W[key]
        if not e or not live(e.slot) then return end
        if h < 1 then h = 1 end
        if e.bw == w and e.bh == h then return end
        e.bw, e.bh = w, h
        pcall(function() e.slot:SetSize({ X = w * K, Y = h * K }) end)
    end

    -- rough wrapped line count for the details pane (about 9 layout units per character at scale 1)
    local function estLines(s, scale)
        if not s or s == "" then return 0 end
        local cpl = math.max(10, math.floor(DPW / (9.0 * scale)))
        local n = 0
        for par in (s .. "\n"):gmatch("(.-)\n") do
            n = n + math.max(1, math.ceil(#par * 1.1 / cpl))
        end
        return n
    end

    local function newImage(key, x, y, w, h, color, full)
        local im
        pcall(function() im = StaticConstructObject(ui.imageCls, ui.tree) end)
        if not live(im) then step("could not create an image"); return end
        pcall(function() im:SetColorAndOpacity(color) end)
        local slot = placeIn(ui.canvas, im, x, y, w, h, full)
        W[key] = { w = im, slot = slot, kind = "image", color = color, x = x, y = y }
    end

    -- justify: 0 left, 1 centre, 2 right. scale: render scale (the box keeps its size).
    local function newText(key, x, y, w, h, justify, scale, color, wrap)
        local tb
        pcall(function() tb = StaticConstructObject(ui.textCls, ui.tree) end)
        if not live(tb) then step("could not create a text widget"); return end
        if live(ui.style) then pcall(function() tb:SetStyle(ui.style) end) end
        pcall(function() tb:SetJustification(justify or 0) end)
        scale = scale or 1
        if scale ~= 1 then
            local px = (justify == 2) and 1 or ((justify == 1) and 0.5 or 0)
            pcall(function() tb:SetRenderTransformPivot({ X = px, Y = 0 }) end)
            pcall(function() tb:SetRenderScale({ X = scale, Y = scale }) end)
        end
        if wrap then pcall(function() tb:SetAutoWrapText(true) end) end
        pcall(function() tb:SetClipping(1) end)
        local slot = placeIn(ui.canvas, tb, x, y, w, h)
        W[key] = { w = tb, slot = slot, kind = "text", text = nil, color = nil, x = x, y = y }
        if color then
            pcall(function() tb:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end)
            W[key].color = color
        end
        pcall(function() tb:SetText(toText("")) end)
        W[key].text = ""
    end

    local function setText(key, s, color)
        local e = W[key]
        if not e or not live(e.w) then return end
        s = s or ""
        if e.text ~= s then
            local t = toText(s)
            if t ~= nil then pcall(function() e.w:SetText(t) end) end
            e.text = s
        end
        if color and e.color ~= color then
            pcall(function() e.w:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end)
            e.color = color
        end
    end

    local function setColor(key, color)
        local e = W[key]
        if not e or not live(e.w) or e.color == color then return end
        pcall(function() e.w:SetColorAndOpacity(color) end)
        e.color = color
    end

    ------------------------------------------------------------ finding the HUD
    -- The HUD counts as on screen only while the quest tracker and every HUD widget between it and
    -- the frontend are visible: game menus (map, journal, hubs, pause) hide part of that chain, while
    -- the outermost frontend widget itself always stays visible.
    local function vis(w)
        local v = false
        pcall(function() v = w:IsVisible() end)
        return live(w) and v == true
    end
    local function hudShown()
        if not vis(ui.tracker) then return false end
        for _, w in ipairs(ui.hudChain or {}) do
            if not vis(w) then return false end
        end
        return true
    end

    local function findHud()
        if live(ui.hud) and live(ui.tracker) then
            if hudShown() then return ui.hud end
            -- a game menu may hide the tracker we know: look again, a new HUD may have been built
        end
        local ok, all = pcall(FindAllOf, "WBP_HUD_QuestInfo_C")
        if not ok or type(all) ~= "table" then step("HUD quest tracker not found"); return nil end
        local qi
        for _, w in ipairs(all) do
            if vis(w) then qi = w; break end
        end
        if not qi then step("no visible HUD quest tracker"); return nil end
        -- climb from the tracker to the outermost HUD widget: widget -> WidgetTree -> UserWidget ...
        -- widgets whose visibility says "HUD on screen": the tracker's panel parents in each tree
        -- and each HUD UserWidget on the way up (the chosen outermost one is left out below)
        local watch = {}
        local function addWithParents(w)
            local cur = w
            for _ = 1, 12 do
                if not live(cur) then break end
                watch[#watch + 1] = cur
                local par
                pcall(function() par = cur:GetParent() end)
                cur = par
            end
        end
        addWithParents(qi)
        local best, chain, o = nil, {}, qi
        for _ = 1, 8 do
            local outer
            pcall(function() outer = o:GetOuter() end)
            if not live(outer) then break end
            local cls = widgetClass(outer)
            if cls == "WidgetTree" then
                local uw
                pcall(function() uw = outer:GetOuter() end)
                if not live(uw) then break end
                chain[#chain + 1] = widgetClass(uw)
                local rootW
                pcall(function() rootW = uw.WidgetTree.RootWidget end)
                local rc = live(rootW) and widgetClass(rootW) or "none"
                -- wrappers (InvalidationBox, RetainerBox, ScaleBox...) hold one child: look inside
                for _ = 1, 3 do
                    if rc == "CanvasPanel" or rc == "Overlay" or not live(rootW) then break end
                    local inner
                    pcall(function() inner = rootW:GetContent() end)
                    if not live(inner) then break end
                    rootW = inner
                    rc = rc .. ">" .. widgetClass(inner)
                    if rc:find("CanvasPanel$") or rc:find("Overlay$") then break end
                end
                chain[#chain] = chain[#chain] .. "(" .. rc .. ")"
                local kind = rc:match("CanvasPanel$") and "canvas" or (rc:match("Overlay$") and "overlay") or nil
                if kind then best = { uw = uw, root = rootW, kind = kind, nWatch = #watch } end
                addWithParents(uw)
                o = uw
            else
                break
            end
        end
        step("HUD chain: " .. table.concat(chain, " > "))
        if not best then step("no HUD canvas or overlay found"); return nil end
        if not ui.hudKind or not sameObj(ui.hudRoot, best.root) then
            step("attaching to " .. widgetClass(best.uw) .. " (" .. best.kind .. ")")
        end
        ui.hudRoot = best.root
        ui.hudKind = best.kind
        -- watch everything below the widget we attach to (it and its parents always stay visible)
        local hc = {}
        for i = 1, best.nWatch do hc[#hc + 1] = watch[i] end
        ui.hudChain = hc
        ui.tracker = qi
        if not hudShown() then step("a game menu is covering the HUD"); return nil end
        return best.uw
    end

    ------------------------------------------------------------ building (spread over frames)
    local function layoutQueue()
        local q = {}
        local function add(f) q[#q + 1] = f end
        local ROW_X, ROW_W = 236, 860
        add(function() newImage("shade", 0, 0, 0, 0, C.shade, true) end)
        add(function() newImage("bg", 0, 0, PW, PH, C.panel) end)
        add(function() newText("title", 32, 18, 300, 40, 0, 1.5, C.text) end)
        add(function() newText("subtitle", 34, 52, 300, 24, 0, 0.8, C.dim) end)
        add(function() setText("title", "Next Step"); setText("subtitle", "Loading...") end)
        add(function() newImage("ln_head", 0, 84, PW, 1, C.line) end)
        add(function() newImage("ln_foot", 0, PH - 58, PW, 1, C.line) end)
        add(function() newImage("ln_side", 220, 85, 1, PH - 143, C.line) end)
        add(function() newImage("ln_det", 1108, 85, 1, PH - 143, C.line) end)
        add(function() newText("clock", 420, 16, 660, 30, 1, 1, C.text) end)
        for i = 1, 8 do
            add(function() newImage("seg" .. i, 560 + (i - 1) * 48, 54, 44, 8, C.empty) end)
        end
        add(function() newText("days", 1140, 14, 330, 34, 2, 1.3, C.gold) end)
        add(function() newText("days2", 1140, 50, 330, 24, 2, 0.8, C.dim) end)
        -- sidebar
        add(function() newImage("tab_sel", 0, 0, 219, 50, C.selbg) end)
        add(function() newImage("tab_edge", 0, 0, 3, 50, C.gold) end)
        for i = 1, 4 do
            add(function() newText("tab" .. i, 28, 104 + (i - 1) * 54 + 12, 180, 30, 0, 1, C.soft) end)
        end
        add(function() newText("stats", 28, 620, 190, 150, 0, 0.85, C.dim, true) end)
        -- page heading
        add(function() newText("ptitle", 252, 100, 500, 44, 0, 1.4, C.text) end)
        add(function() newText("phint", 640, 112, 440, 26, 2, 0.85, C.dim) end)
        add(function() newText("filter", 252, 152, 840, 28, 0, 0.9, C.soft) end)
        -- rows
        for i = 1, ROWS do
            local y = ROW_Y0 + (i - 1) * ROW_H
            add(function()
                newImage("rsel" .. i, ROW_X, y, ROW_W, ROW_H - 4, C.clear)
                newImage("redge" .. i, ROW_X, y, 3, ROW_H - 4, C.clear)
                newImage("rdia" .. i, ROW_X + 22, y + 13, 12, 12, C.clear)
                pcall(function() W["rdia" .. i].w:SetRenderTransformAngle(45) end)
            end)
            add(function() newText("rname" .. i, ROW_X + 50, y + 4, 560, 28, 0, 1, C.text) end)
            add(function() newText("robj" .. i, ROW_X + 50, y + 28, 640, 30, 0, 0.82, C.soft) end)
            add(function() newText("rnote" .. i, ROW_X + 500, y + 5, 340, 30, 2, 0.8, C.dim) end)
            add(function() newText("rcost" .. i, ROW_X + 700, y + 27, 140, 30, 2, 0.85, C.gold) end)
        end
        add(function() newText("more", 252, ROW_Y0 + ROWS * ROW_H - 2, 840, 22, 2, 0.75, C.dim) end)
        -- details
        local DX, DW = 1136, 336
        add(function() newText("dcat", DX, 104, DW, 22, 0, 0.8, C.gold) end)
        add(function() newText("dtitle", DX, 128, DW / 1.3, 80, 0, 1.3, C.text, true) end)
        add(function() newText("dregion", DX, 232, DW, 24, 0, 0.85, C.dim) end)
        add(function() newImage("ln_d1", DX, 264, DW, 1, C.line) end)
        add(function() newText("dlab1", DX, 280, DW, 30, 0, 0.75, C.dim) end)
        add(function() newText("dstep", DX, 304, DW, 100, 0, 1, C.text, true) end)
        add(function() newText("dchips", DX, 412, DW, 26, 0, 0.85, C.gold) end)
        add(function() newText("ddesc", DX, 400, DW / 0.8, 120, 0, 0.8, C.dim, true) end)
        add(function() newText("dlab2", DX, 456, DW, 30, 0, 0.75, C.dim) end)
        add(function() newText("dtip", DX, 480, DW / 0.92, 220, 0, 0.92, C.soft, true) end)
        add(function() newText("dlab3", DX, 600, DW, 30, 0, 0.75, C.gold) end)
        add(function() newText("dspoil", DX, 480, DW / 0.82, 300, 0, 0.82, C.soft, true) end)
        add(function() newText("dfoot", DX, 740, DW, 24, 0, 0.8, C.dim) end)
        -- footer
        add(function() newText("keys", 32, PH - 44, 1100, 30, 0, 0.9, C.soft) end)
        add(function() newText("paused", 1180, PH - 44, 290, 30, 2, 0.8, C.gold) end)
        return q
    end

    local function startBuild(hud)
        for k in pairs(W) do W[k] = nil end
        ui.built, ui.failed = false, false
        ui.hud = hud
        pcall(function() ui.tree = hud.WidgetTree end)
        if not live(ui.textCls) then
            ui.textCls = cdo("/Game/_Dawnwalker/UI/_Unified/BaseWidgets/DWW_Text.DWW_Text_C")
            if not live(ui.textCls) then ui.textCls = cdo("/Script/CommonUI.CommonTextBlock") end
        end
        if not live(ui.style) then
            ui.style = cdo("/Game/_Dawnwalker/UI/_Unified/HUD/Styles/DWS_Text_BaseHUD.DWS_Text_BaseHUD_C")
        end
        ui.imageCls = ui.imageCls or cdo("/Script/UMG.Image")
        ui.canvasCls = ui.canvasCls or cdo("/Script/UMG.CanvasPanel")
        if not (live(ui.tree) and live(ui.textCls) and live(ui.imageCls) and live(ui.canvasCls) and live(ui.hudRoot)) then
            step(string.format("cannot build (tree %s, text %s, image %s, canvas %s, root %s)",
                tostring(live(ui.tree)), tostring(live(ui.textCls)), tostring(live(ui.imageCls)),
                tostring(live(ui.canvasCls)), tostring(live(ui.hudRoot))))
            ui.failed = true
            return false
        end
        -- layout scale: screen size in UI units (pixels / DPI scale) against 1920x1080
        do
            local px, py, dpi
            pcall(function()
                local lib = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
                local sz = lib:GetViewportSize(hud)
                px, py = sz.X, sz.Y
                dpi = lib:GetViewportScale(hud)
            end)
            local k
            if type(px) == "number" and type(py) == "number" and type(dpi) == "number" and dpi > 0 and px > 0 and py > 0 then
                k = math.min(px / dpi / 1920, py / dpi / 1080)
            end
            if k and k >= 0.75 and k <= 4 then K = k else K = 2 end
            step(string.format("layout scale %.2f (viewport %s x %s, DPI scale %s)", K, tostring(px), tostring(py), tostring(dpi)))
        end
        local cv
        pcall(function() cv = StaticConstructObject(ui.canvasCls, ui.tree) end)
        if not live(cv) then step("could not create the menu canvas"); ui.failed = true; return false end
        local slot
        if ui.hudKind == "overlay" then
            -- an Overlay draws its children in order: the last one added is on top
            pcall(function() slot = ui.hudRoot:AddChildToOverlay(cv) end)
            if not live(slot) then step("could not add the menu to the HUD overlay"); ui.failed = true; return false end
            pcall(function() slot:SetHorizontalAlignment(0) end) -- HAlign_Fill
            pcall(function() slot:SetVerticalAlignment(0) end)   -- VAlign_Fill
        else
            pcall(function() slot = ui.hudRoot:AddChildToCanvas(cv) end)
            if not live(slot) then step("could not add the menu to the HUD"); ui.failed = true; return false end
            pcall(function() slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } }) end)
            pcall(function() slot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 }) end)
            pcall(function() slot:SetZOrder(10000) end)
        end
        pcall(function() cv:SetVisibility(VIS_SHOWN) end)
        ui.canvas = cv
        ui.queue = layoutQueue()
        ui.qi = 1
        ui.building = true
        ui.t0 = os.clock()
        step("building the menu (" .. #ui.queue .. " steps)")
        return true
    end

    local function buildSome()
        local t0 = os.clock()
        local n = 0
        while ui.qi <= #ui.queue do
            local ok, err = pcall(ui.queue[ui.qi])
            if not ok then step("build step " .. ui.qi .. " failed: " .. tostring(err)) end
            ui.qi = ui.qi + 1
            n = n + 1
            if n >= 2 and os.clock() - t0 > 0.025 then break end
        end
        if ui.qi > #ui.queue then
            ui.building, ui.built = false, true
            log(string.format("menu: built in %.1f s", os.clock() - ui.t0))
        end
    end

    ------------------------------------------------------------ data -> pages
    local st = { open = false, page = 1, sel = {}, top = {}, filter = 1, data = nil, model = nil }

    ------------------------------------------------------------ which device the player uses
    -- The game's CommonUI input subsystem knows keyboard/mouse vs gamepad and the gamepad's name.
    -- Without it, the last device that pressed one of the menu's keys decides.
    local CI, ciTried = nil, false
    local LABELS = {
        kbm  = { page = "Q / E", choose = "Up / Down", filter = "Left / Right", spoiler = "R", close = "F6  ·  Backspace" },
        xbox = { page = "LB / RB", choose = "D-pad", filter = "D-pad Left / Right", spoiler = "Y", close = "B" },
        ps   = { page = "L1 / R1", choose = "D-pad", filter = "D-pad Left / Right", spoiler = "Triangle", close = "Circle" },
    }
    local function inputStyle()
        if not live(CI) and not ciTried then
            ciTried = true
            local ok, s = pcall(FindFirstOf, "CommonInputSubsystem")
            CI = (ok and live(s)) and s or nil
        end
        local kind, name
        if live(CI) then
            pcall(function()
                local t = CI:GetCurrentInputType()
                if type(t) == "number" then kind = (t == 1) and "pad" or "kbm" end
            end)
            pcall(function()
                local n = CI:GetCurrentGamepadName()
                if n ~= nil then name = n:ToString() end
            end)
        end
        local from = kind and "game" or "key presses"
        kind = kind or st.lastDevice or "kbm"
        name = name or ""
        local style = "kbm"
        if kind == "pad" then
            local l = name:lower()
            style = (l:find("ps") or l:find("sony") or l:find("dual") or l:find("playstation")) and "ps" or "xbox"
        end
        step(string.format("input: %s, gamepad '%s' -> %s labels (from %s)", kind, name, style, from))
        return style
    end
    local PAGES = { "today", "quests", "time", "court" }
    local FILTERS = { { "all", "All" }, { "main", "Main" }, { "side", "Side" }, { "activity", "Activities" }, { "court_activity", "Court" } }

    local function trunc(s, n)
        s = tostring(s or "")
        if #s <= n then return s end
        return s:sub(1, n - 3):gsub("[\192-\255][\128-\191]*$", "") .. "..."
    end
    local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

    local function catKey(q, data)
        local mainq = data.tracked and data.tracked.main_quest
        if q.name == mainq or (q.route and q.route.region == "Main") then return "goal" end
        if CAT[q.category or ""] then return q.category end
        return "side"
    end

    local function bestObjective(q, ph, data)
        local best, bestKey
        for _, o in ipairs(q.current_objectives or {}) do
            if not o.waiting and not o.optional and (o.day_phase == "any" or o.day_phase == ph) then
                local cost = (type(o.segment_cost) == "number") and o.segment_cost or 0
                if not (ctx.lordDefeated(data, q) and cost > 0) then
                    local key = (o.day_phase == ph) and 0 or 1
                    if not best or key < bestKey then best, bestKey = o, key end
                end
            end
        end
        return best
    end

    local function costText(o)
        local c = (o and type(o.segment_cost) == "number") and o.segment_cost or 0
        if c <= 0 then return "" end
        return plural(c, "segment", "segments")
    end

    -- court lords: the game marks a beaten lord's court entry "resolved" (power "depleted").
    -- It does not say whether the lord died or was spared, so the menu says "defeated".
    local function lordOf(q)
        if q.court and q.court ~= "" then return q.court end
        return q.court_tag and q.court_tag:match("^Court%.([^%.]+)") or nil
    end
    local function lordNode(data, name)
        local tree = data.court and data.court.tree
        if not tree or not name then return nil end
        if tree.allegiance == name or tree.name == name then return tree end
        for _, ch in ipairs(tree.children or {}) do
            if ch.allegiance == name or ch.name == name then return ch end
        end
        return nil
    end
    local function nodeDefeated(n) return n ~= nil and (n.status == "resolved" or n.power_state == "depleted") end
    -- returns defeated (bool), lord name
    local function questLordDefeated(data, q)
        local name = lordOf(q)
        local n = lordNode(data, name)
        return nodeDefeated(n), (n and n.name) or name
    end

    local function questDetail(q, o, data, extraChips)
        local ck = catKey(q, data)
        local r = q.route or {}
        local chips = {}
        if o then
            local c = (type(o.segment_cost) == "number") and o.segment_cost or 0
            if c > 0 then chips[#chips + 1] = plural(c, "segment", "segments") end
            chips[#chips + 1] = (o.day_phase == "day" and "Day only") or (o.day_phase == "night" and "Night only") or "Day or night"
            if o.progress then chips[#chips + 1] = o.progress end
        end
        if data.tracked and q.name == data.tracked.quest then chips[#chips + 1] = "Tracked" end
        if r.missable then chips[#chips + 1] = "Missable" end
        local dead, lordName = questLordDefeated(data, q)
        if dead then chips[#chips + 1] = (lordName or "Lord") .. " defeated" end
        for _, c in ipairs(extraChips or {}) do chips[#chips + 1] = c end
        -- pointer: the spoiler-free hint when written, else the short route tip
        local hint = r.hint or ""
        local tip = (hint ~= "") and hint or (r.tip or "")
        if r.missable and r.warning and r.warning ~= "" then tip = r.warning .. (tip ~= "" and ("\n\n" .. tip) or "") end
        -- the game's own text for the current step
        local desc = (o and o.description) or ""
        if tip == "" and desc ~= "" then tip, desc = desc, "" end
        local lab2 = (tip == "") and "" or ((hint ~= "") and "POINTER" or "ROUTE TIP")
        local stepText = o and o.text or ""
        if stepText == "" then
            local firstObj = (q.current_objectives or {})[1]
            stepText = firstObj and firstObj.text or ""
        end
        return {
            cat = CAT[ck][1], catColor = CAT[ck][2], title = q.name,
            region = (r.region and r.region ~= "") and r.region or "Not in the route table",
            lab1 = "CURRENT STEP", step = stepText, desc = desc, chips = table.concat(chips, "  ·  "),
            lab2 = lab2, tip = tip, spoiler = r.spoiler,
            foot = r.order and ("Route step " .. r.order .. " of " .. (ctx.routeCount or "?")) or "",
        }
    end

    local function questRow(q, o, data, note, rank)
        local ck = catKey(q, data)
        local row = {
            name = (rank and (rank .. ".  ") or "") .. trunc(q.name, 48),
            obj = trunc((o and o.text or "") .. ((o and o.progress) and ("  (" .. o.progress .. ")") or ""), 70),
            note = trunc(note or "", 34), cost = costText(o), dia = CAT[ck][2],
            detail = questDetail(q, o, data),
        }
        -- a defeated lord's activity: greyed out, with the reason in the note
        local dead, lordName = questLordDefeated(data, q)
        if dead then
            row.lordDead = true
            row.nameColor, row.objColor, row.costColor, row.noteColor = C.dim, C.faint, C.faint, C.faint
            row.dia = C.faint
            local why = (lordName or "Lord") .. " defeated"
            -- drop the "<Lord> court" part of the note: "<Lord> defeated" already names the court
            local keep, court = {}, (lordName or "") .. " court"
            for part in ((note or "") .. " · "):gmatch("(.-)%s*·%s*") do
                if part ~= "" and part ~= court then keep[#keep + 1] = part end
            end
            local rest = table.concat(keep, " · ")
            row.note = trunc(why .. ((rest ~= "") and ("  ·  " .. rest) or ""), 34)
        end
        return row
    end

    local function phaseNote(o, ph)
        if not o or o.day_phase == "any" then return nil end
        return (o.day_phase == "day") and "Day only" or "Night only"
    end

    -- Today: one row per quest you can work on in this phase, ranked like the old toast.
    local function pageToday(data)
        local c = data.clock or {}
        local ph = ctx.phaseWord(c)
        local tracked = data.tracked and data.tracked.quest
        local cands = {}
        for _, q in ipairs(data.quests or {}) do
            if q.status == "active" and ctx.allowedForNext(q) then
                local o = bestObjective(q, ph, data)
                if o then
                    local order = (q.route and q.route.order) or 9999
                    if ctx.lordDefeated(data, q) then order = order + 100000 end
                    cands[#cands + 1] = { q = q, o = o, order = order, tracked = (q.name == tracked),
                                          locked = (o.day_phase == ph),
                                          cost = (type(o.segment_cost) == "number") and o.segment_cost or 0 }
                end
            end
        end
        table.sort(cands, function(a, b)
            if a.tracked ~= b.tracked then return a.tracked end
            if a.order ~= b.order then return a.order < b.order end
            if a.locked ~= b.locked then return a.locked end
            return a.cost > b.cost
        end)
        local rows = {}
        for i, e in ipairs(cands) do
            if i > 30 then break end
            local notes = {}
            if e.tracked then notes[#notes + 1] = "Tracked" end
            if e.q.route and e.q.route.missable then notes[#notes + 1] = "Missable" end
            local pn = phaseNote(e.o, ph); if pn then notes[#notes + 1] = pn end
            if e.q.route and e.q.route.region and e.q.route.region ~= "" then notes[#notes + 1] = e.q.route.region end
            local row = questRow(e.q, e.o, data, table.concat(notes, " · "), i)
            if not row.lordDead then row.noteColor = (e.q.route and e.q.route.missable) and C.orange or nil end
            rows[#rows + 1] = row
        end
        -- how many of the top steps fit in what is left of this phase
        local left = c.segments_left_in_phase or 0
        local used, fit = 0, 0
        for _, e in ipairs(cands) do
            if used + e.cost > left then break end
            used, fit = used + e.cost, fit + 1
        end
        local word = (ph == "day") and "Today" or "Tonight"
        local hint = string.format("%s: %s left", word, plural(left, "segment", "segments"))
        if fit > 0 and used > 0 then hint = hint .. string.format("  ·  steps 1-%d use %d", fit, used) end
        if #rows == 0 then
            rows[1] = { name = "Nothing you can do in this phase", obj = "Check Time-sensitive for steps waiting for day or night.",
                        detail = { cat = "", title = "Nothing to do now", step = "" } }
        end
        return { title = "Recommended next", hint = hint, rows = rows }
    end

    -- quests the route table knows that are not in the journal yet, per region
    local function unseenByRegion(data)
        local have, maxPhase = {}, 0
        for _, q in ipairs(data.quests or {}) do
            have[q.name] = true
            if q.asset then have["asset:" .. q.asset] = true end
            -- furthest story phase reached (route phases "1".."9"; "10 Anytime filler" does not count)
            -- (the overall main goal sits in the last phase from the start, so it is skipped)
            local pn = tonumber(((q.route and q.route.phase) or ""):match("^(%d+)") or "")
            local mainGoal = (q.asset or ""):match("/Dawnwalker_main%.Dawnwalker_main$")
            if pn and pn < 10 and pn > maxPhase and not mainGoal then maxPhase = pn end
            local tail = q.name:match(":%s*(.+)$")
            if tail then have["tail:" .. tail:lower()] = true end
        end
        local per, known, total, lists = {}, {}, 0, {}
        for name, r in pairs(ctx.route or {}) do
            if type(r) == "table" and not (r.phase or ""):match("^0") then
                local region = (r.region and r.region ~= "") and r.region or "Unknown"
                known[region] = true
                local tail = name:match(":%s*(.+)$")
                local found = (r.asset and have["asset:" .. r.asset]) or have[name] or (tail and have["tail:" .. tail:lower()])
                local small = (region == "Anywhere")
                -- Show Unfound Quests: 2 all; 0 and 1 only up to the furthest phase reached (plus anytime filler),
                -- so later story quests and endings are not spoiled by name
                local pn = tonumber((r.phase or ""):match("^(%d+)") or "") or 10
                local inReach = ctx.num("ShowUnfound") >= 2 or pn >= 10 or pn <= maxPhase
                if not found and inReach and (ctx.on("IncludeSmallActivities") or not small) then
                    per[region] = (per[region] or 0) + 1
                    total = total + 1
                    lists[region] = lists[region] or {}
                    table.insert(lists[region], { name = name, r = r })
                end
            end
        end
        return per, known, total, lists
    end

    -- route category of a quest that is not in the journal (blank in the table for some rows)
    local function routeCat(r)
        if r.cat and r.cat ~= "" then return r.cat end
        if (r.region or ""):match("court$") then return "court_activity" end
        return nil
    end

    -- a dimmed row for a route quest that is not in the journal yet; details use the find texts
    local function unseenRow(name, r)
        local hint = r.find or ""
        local tip = (hint ~= "") and hint or (r.tip or "")
        if r.missable and r.warning and r.warning ~= "" then tip = r.warning .. (tip ~= "" and ("\n\n" .. tip) or "") end
        local chips = {}
        if r.missable then chips[#chips + 1] = "Missable" end
        if r.level and r.level ~= "" then chips[#chips + 1] = "Level " .. r.level end
        return {
            name = trunc(name, 48), obj = "Not found yet",
            note = r.missable and "Missable" or "", noteColor = r.missable and C.orange or C.faint,
            nameColor = C.dim, objColor = C.faint, dia = C.faint, unseen = true,
            detail = {
                cat = "Not found yet", catColor = C.soft, title = name,
                region = (r.region and r.region ~= "") and r.region or "Unknown",
                lab1 = "", step = "", desc = "", chips = table.concat(chips, "  ·  "),
                lab2 = (tip == "") and "" or ((hint ~= "") and "WHERE TO FIND IT" or "ROUTE TIP"), tip = tip,
                spoiler = r.findsp,
                foot = r.order and ("Route step " .. r.order .. " of " .. (ctx.routeCount or "?")) or "",
            },
        }
    end

    local function pageQuests(data)
        local c = data.clock or {}
        local ph = ctx.phaseWord(c)
        local want = FILTERS[st.filter][1]
        local counts = { all = 0 }
        local groups, gorder = {}, {}
        for _, q in ipairs(data.quests or {}) do
            if q.status == "active" then
                local cat = q.category or "side"
                counts.all = counts.all + 1
                counts[cat] = (counts[cat] or 0) + 1
                if want == "all" or want == cat then
                    local region = (q.route and q.route.region and q.route.region ~= "") and q.route.region or "Not in the route table"
                    if not groups[region] then
                        groups[region] = { name = region, order = 99999, list = {} }
                        gorder[#gorder + 1] = region
                    end
                    local g = groups[region]
                    local ord = (q.route and q.route.order) or 9999
                    if ord < g.order then g.order = ord end
                    -- with Skip Defeated Lords on, a defeated lord's activities go last in their region
                    local sink = ctx.on("SkipDefeatedLords") and (questLordDefeated(data, q)) or false
                    g.list[#g.list + 1] = { q = q, order = ord, sink = sink }
                end
            end
        end
        local per, known, total, lists = unseenByRegion(data)
        -- route quests not in the journal yet, under their region (filtered like the active ones)
        if ctx.num("ShowUnfound") <= 0 then lists = {} end
        for region, list in pairs(lists) do
            for _, u in ipairs(list) do
                if want == "all" or routeCat(u.r) == want then
                    if not groups[region] then
                        groups[region] = { name = region, order = 99999, list = {} }
                        gorder[#gorder + 1] = region
                    end
                    local g = groups[region]
                    g.unseen = g.unseen or {}
                    g.unseen[#g.unseen + 1] = u
                    local ord = u.r.order or 9999
                    if ord < g.order then g.order = ord end
                end
            end
        end
        table.sort(gorder, function(a, b) return groups[a].order < groups[b].order end)
        local rows = {}
        for _, region in ipairs(gorder) do
            local g = groups[region]
            local n = per[region]
            rows[#rows + 1] = { header = true, name = region:upper(),
                                note = n and (n .. " not found yet") or (known[region] and "All found" or ""),
                                detail = { cat = "Region", catColor = C.soft, title = region,
                                           step = n and plural(n, "quest", "quests") .. " from the route table not found yet." or "Every quest the route table lists here is in your journal.",
                                           lab1 = "NOT FOUND YET", foot = "" } }
            table.sort(g.list, function(a, b)
                if a.sink ~= b.sink then return b.sink end
                return a.order < b.order
            end)
            for _, e in ipairs(g.list) do
                local o = bestObjective(e.q, ph, data) or (e.q.current_objectives or {})[1]
                local notes = {}
                if o and o.waiting then notes[#notes + 1] = "Waiting" end
                local pn = phaseNote(o, ph); if pn then notes[#notes + 1] = pn end
                if e.q.route and e.q.route.missable then notes[#notes + 1] = "Missable" end
                local row = questRow(e.q, o, data, table.concat(notes, " · "))
                if not row.lordDead then row.noteColor = (e.q.route and e.q.route.missable) and C.orange or nil end
                rows[#rows + 1] = row
            end
            if g.unseen then
                table.sort(g.unseen, function(a, b) return (a.r.order or 9999) < (b.r.order or 9999) end)
                for _, u in ipairs(g.unseen) do rows[#rows + 1] = unseenRow(u.name, u.r) end
            end
        end
        if #rows == 0 then rows[1] = { name = "No active quests in this group", obj = "", detail = { cat = "", title = "", step = "" } } end
        local fparts = {}
        for i, f in ipairs(FILTERS) do
            local label = f[2] .. " " .. tostring(counts[f[1]] or 0)
            fparts[#fparts + 1] = (i == st.filter) and ("[ " .. label .. " ]") or label
        end
        return { title = "Active quests", hint = plural(total, "quest", "quests") .. " not found yet across the map",
                 filter = table.concat(fparts, "     ") .. "        Left / Right: filter", rows = rows, counts = counts }
    end

    local function pageTime(data)
        local c = data.clock or {}
        local ph = ctx.phaseWord(c)
        local rows = {}
        for _, q in ipairs(data.quests or {}) do
            if q.status == "active" then
                local notes, pick, chips = {}, nil, {}
                local r = q.route or {}
                if r.missable then notes[#notes + 1] = "Missable"; chips[#chips + 1] = "Missable" end
                for _, o in ipairs(q.current_objectives or {}) do
                    if o.time_sensitive then notes[#notes + 1] = "Timed"; pick = pick or o end
                    if o.waiting then notes[#notes + 1] = "Waiting"; pick = pick or o end
                    if o.day_phase == "day" or o.day_phase == "night" then
                        local now = (o.day_phase == ph) and " (now)" or ""
                        notes[#notes + 1] = ((o.day_phase == "day") and "Day only" or "Night only") .. now
                        pick = pick or o
                    end
                end
                if #notes > 0 then
                    pick = pick or (q.current_objectives or {})[1]
                    local seen, uniq = {}, {}
                    for _, n in ipairs(notes) do if not seen[n] then seen[n] = true; uniq[#uniq + 1] = n end end
                    local row = questRow(q, pick, data, table.concat(uniq, " · "))
                    if r.missable and r.warning and r.warning ~= "" then row.obj = trunc(r.warning, 70) end
                    if not row.lordDead then row.noteColor = r.missable and C.orange or nil end
                    row.sortKey = (r.missable and 0 or 1) * 100000 + (r.order or 9999)
                    rows[#rows + 1] = row
                end
            end
        end
        table.sort(rows, function(a, b) return a.sortKey < b.sortKey end)
        local d = c.days_until_coronation
        local mainq = data.tracked and data.tracked.main_quest or "The Blood of Dawnwalker"
        rows[#rows + 1] = { name = trunc(mainq, 48), obj = (d and plural(d, "day", "days") or "?") .. " until the coronation",
                            note = "Main goal", noteColor = C.orange, dia = C.orange,
                            detail = { cat = "Main goal", catColor = C.orange, title = mainq, lab1 = "COUNTDOWN",
                                       step = (d and plural(d, "day", "days") or "?") .. " until the coronation (day " .. tostring(c.coronation_day or "?") .. ").",
                                       foot = "" } }
        return { title = "Time-sensitive", hint = "Missable steps, timers, waits and day or night locks", rows = rows }
    end

    local POWER = { full = "Full power", mid = "Weakened", low = "Low power", depleted = "Depleted" }
    local function pageCourt(data)
        local court = data.court or {}
        local tree = court.tree
        local rows = {}
        local pct = math.floor((court.infamy_percent or 0) * 100 + 0.5)
        rows[#rows + 1] = { name = "Infamy: " .. tostring(court.infamy_stage or "?"), obj = pct .. "% of the next infamy level",
                            dia = C.soft, detail = { cat = "Overview", catColor = C.soft, title = "Infamy",
                            step = "Stage " .. tostring(court.infamy_stage or "?") .. ", " .. pct .. "% of the next level.", foot = "" } }
        if not tree then
            rows[#rows + 1] = { name = "Court not found", obj = "Load a save first.", detail = { title = "", step = "" } }
            return { title = "Court", hint = "", rows = rows }
        end
        -- "Defeated" or "Alive  ·  <power>"
        local function lifeText(n)
            if nodeDefeated(n) then return "Defeated" end
            local pw = POWER[n.power_state] or n.power_state
            return "Alive" .. (pw and pw ~= "" and ("  ·  " .. pw) or "")
        end
        local function lordDetail(n, isLord)
            local d = { cat = "Court", catColor = C.red, title = n.name,
                        step = string.format("%d of %d activities resolved.", n.activities_resolved or 0, n.activities_total or 0),
                        lab1 = "ACTIVITIES", chips = isLord and lifeText(n) or (POWER[n.power_state] or (n.power_state or "")),
                        lab2 = n.quest and "LORD'S QUEST" or "", tip = n.quest or "", foot = "" }
            if isLord and nodeDefeated(n) then
                d.desc = "Beaten: the game marks this court resolved. Its remaining activities no longer weaken anyone."
            end
            return d
        end
        rows[#rows + 1] = { name = tree.name or "Brencis",
                            obj = string.format("%d of %d activities resolved", tree.activities_resolved or 0,
                                tree.activities_total or 0),
                            note = lifeText(tree), noteColor = nodeDefeated(tree) and C.green or C.orange,
                            dia = C.red, detail = lordDetail(tree, true) }
        for _, lord in ipairs(tree.children or {}) do
            local dead = nodeDefeated(lord)
            rows[#rows + 1] = { header = true, name = (lord.name or "?"):upper() .. (dead and "   ·   DEFEATED" or "   ·   ALIVE"),
                                note = lifeText(lord),
                                noteColor = dead and C.green or C.orange, detail = lordDetail(lord, true) }
            rows[#rows + 1] = { name = lord.name or "?",
                                obj = string.format("%d of %d done%s", lord.activities_resolved or 0, lord.activities_total or 0,
                                    lord.quest and ("  ·  " .. lord.quest) or ""),
                                note = dead and "Defeated" or "Alive", noteColor = dead and C.green or C.orange,
                                nameColor = dead and C.dim or nil, objColor = dead and C.faint or nil,
                                dia = dead and C.faint or C.red, detail = lordDetail(lord, true) }
            local hiddenN, hiddenTot, hiddenDone = 0, 0, 0
            for _, a in ipairs(lord.children or {}) do
                if a.status == "hidden" then
                    hiddenN = hiddenN + 1
                    hiddenTot = hiddenTot + (a.activities_total or 0)
                    hiddenDone = hiddenDone + (a.activities_resolved or 0)
                else
                    local done = (a.status == "resolved")
                    local grey = done or dead
                    rows[#rows + 1] = { name = "      " .. (a.name or "?"),
                                        obj = done and "Resolved" or (dead and "Lord defeated" or (POWER[a.power_state] or "")),
                                        cost = string.format("%d/%d", a.activities_resolved or 0, a.activities_total or 0),
                                        nameColor = grey and C.dim or nil, objColor = grey and C.faint or nil,
                                        costColor = dead and C.faint or nil, dia = C.clear, detail = lordDetail(a) }
                end
            end
            if hiddenN > 0 then
                rows[#rows + 1] = { name = "      " .. plural(hiddenN, "more activity", "more activities") .. " still hidden",
                                    obj = "", cost = string.format("%d/%d", hiddenDone, hiddenTot), nameColor = C.dim, dia = C.clear,
                                    detail = { cat = "Court", catColor = C.red, title = "Hidden activities",
                                               step = "You have not discovered these yet.", foot = "" } }
            end
        end
        return { title = (tree.name or "Brencis") .. "'s court", hint = "Activities resolved per lord", rows = rows }
    end

    local BUILDERS = { pageToday, pageQuests, pageTime, pageCourt }

    local function rebuildModel()
        local data = st.data
        if not data then st.model = nil; return end
        local ok, m = pcall(BUILDERS[st.page], data)
        if not ok then
            log("menu: page error: " .. tostring(m))
            m = { title = "Error", hint = "", rows = { { name = "This page failed to build", obj = tostring(m):sub(1, 70),
                  detail = { title = "", step = "" } } } }
        end
        st.model = m
        local sel = st.sel[st.page] or 1
        -- never select a region/lord header if a row below it exists
        if m.rows[sel] and m.rows[sel].header and m.rows[sel + 1] then sel = sel + 1 end
        if sel > #m.rows then sel = #m.rows end
        if sel < 1 then sel = 1 end
        st.sel[st.page] = sel
    end

    ------------------------------------------------------------ drawing
    local TABS = { "Today", "Quests", "Time-sensitive", "Court" }
    local function render()
        if not ui.built then return end
        local data, m = st.data, st.model
        if not data or not m then return end
        local c = data.clock or {}
        local ph = ctx.phaseWord(c)
        setText("subtitle", "Planner")
        setText("clock", string.format("Day %s  ·  %s  ·  %s left", tostring(c.day or "?"), c.segment or ph,
            plural(c.segments_left_in_phase or 0, ph .. " segment", ph .. " segments")))
        local per, idx = c.segments_per_phase or 8, c.segment_index or 1
        for i = 1, 8 do
            local col = C.empty
            if i <= per then
                if i < idx then col = C.gold elseif i == idx then col = rgb(0.89, 0.72, 0.32, 0.5) end
            else
                col = C.clear
            end
            setColor("seg" .. i, col)
        end
        local d = c.days_until_coronation
        setText("days", d and plural(d, "day left", "days left") or "")
        setText("days2", "until the coronation")
        -- sidebar
        local active = (data.counts and data.counts.active) or 0
        local labels = { "Today", "Quests   " .. active, "Time-sensitive", "Court" }
        for i = 1, 4 do setText("tab" .. i, labels[i], (i == st.page) and C.text or C.soft) end
        local ty = 104 + (st.page - 1) * 54
        move("tab_sel", 0, ty); move("tab_edge", 0, ty)
        local p = data.player or {}
        local inf = data.court and data.court.infamy_stage
        setText("stats", string.format("Level %s\nInfamy: %s\n%d active\n%d done", tostring(p.level or "?"),
            tostring(inf or "?"), active, (data.counts and data.counts.completed) or 0))
        -- heading
        setText("ptitle", m.title or TABS[st.page])
        setText("phint", m.hint or "")
        setText("filter", m.filter or "")
        -- rows (the list starts higher when there is no filter line)
        local y0 = m.filter and ROW_Y0 or (ROW_Y0 - 40)
        local rowsN = m.filter and ROWS or ROWS
        local sel = st.sel[st.page] or 1
        local top = st.top[st.page] or 1
        if sel < top then top = sel end
        if sel > top + rowsN - 1 then top = sel - rowsN + 1 end
        if top < 1 then top = 1 end
        st.top[st.page] = top
        for i = 1, ROWS do
            local r = m.rows[top + i - 1]
            local y = y0 + (i - 1) * ROW_H
            move("rsel" .. i, 236, y); move("redge" .. i, 236, y); move("rdia" .. i, 258, y + 13)
            move("rname" .. i, 286, y + 4); move("robj" .. i, 286, y + 29)
            move("rnote" .. i, 736, y + 6); move("rcost" .. i, 936, y + 28)
            if r then
                local isSel = (top + i - 1 == sel)
                setColor("rsel" .. i, isSel and C.selbg or C.clear)
                setColor("redge" .. i, isSel and C.gold or C.clear)
                if r.header then
                    setColor("rdia" .. i, C.clear)
                    setText("rname" .. i, r.name, C.dim)
                    setText("robj" .. i, "")
                    setText("rnote" .. i, r.note or "", r.noteColor or C.soft)
                    setText("rcost" .. i, "")
                else
                    setColor("rdia" .. i, r.dia or C.gold)
                    setText("rname" .. i, r.name or "", r.nameColor or C.text)
                    setText("robj" .. i, r.obj or "", r.objColor or C.soft)
                    setText("rnote" .. i, r.note or "", r.noteColor or C.dim)
                    setText("rcost" .. i, r.cost or "", r.costColor or C.gold)
                end
            else
                setColor("rsel" .. i, C.clear); setColor("redge" .. i, C.clear); setColor("rdia" .. i, C.clear)
                setText("rname" .. i, ""); setText("robj" .. i, ""); setText("rnote" .. i, ""); setText("rcost" .. i, "")
            end
        end
        local below = #m.rows - (top + ROWS - 1)
        local more = ""
        if top > 1 and below > 0 then more = "more above and below"
        elseif below > 0 then more = below .. " more below"
        elseif top > 1 then more = "more above" end
        setText("more", more)
        move("more", 252, y0 + ROWS * ROW_H - 2)
        -- details
        local dt = (m.rows[sel] and m.rows[sel].detail) or {}
        setText("dcat", (dt.cat or ""):upper(), dt.catColor or C.gold)
        setText("dtitle", dt.title or "")
        -- region and divider sit right under the title (1 or 2 lines at scale 1.3, ~40 units each)
        local tl = math.max(1, math.min(2, estLines(dt.title or "", 1.3)))
        local yr = 128 + tl * 40 + 2
        local region = dt.region or ""
        setText("dregion", region); move("dregion", DPX, yr)
        local yl = (region ~= "") and (yr + 32) or (yr + 6)
        move("ln_d1", DPX, yl)
        local L = LABELS[st.style or "kbm"] or LABELS.kbm
        -- spoiler: setting SpoilerPointers 0 off, 1 hidden until R / Y, 2 always shown.
        -- A reveal only lasts while the same row stays selected.
        local spMode = ctx.num("SpoilerPointers")
        local spoil = dt.spoiler or ""
        if spMode == 0 then spoil = "" end
        local rk = st.page .. ":" .. tostring(sel) .. ":" .. tostring(dt.title)
        if st.revealFor ~= rk then st.reveal = false; st.revealFor = rk end
        local showSpoil = spoil ~= "" and (spMode == 2 or st.reveal)
        st.canReveal = (spoil ~= "" and spMode == 1)
        -- stack the blocks under each other (sizes estimated from the text length)
        local y = yl + 14
        local lab1 = dt.lab1 or ((dt.step and dt.step ~= "") and "DETAILS" or "")
        setText("dlab1", lab1); move("dlab1", DPX, y)
        if lab1 ~= "" then y = y + 24 end
        local stepTxt = dt.step or ""
        setText("dstep", stepTxt); move("dstep", DPX, y)
        local nl = math.min(3, estLines(stepTxt, 1))
        if nl > 0 then y = y + nl * 31 + 4 end
        local desc = showSpoil and "" or (dt.desc or "")
        nl = math.min(4, estLines(desc, 0.8))
        setText("ddesc", desc); move("ddesc", DPX, y); resize("ddesc", DPW / 0.8, math.max(1, nl * 30.5))
        if nl > 0 then y = y + nl * 24.5 + 8 end
        local chips = dt.chips or ""
        setText("dchips", chips); move("dchips", DPX, y)
        if chips ~= "" then y = y + 32 end
        y = y + 10
        local lab2 = showSpoil and "SPOILER" or (dt.lab2 or "")
        setText("dlab2", lab2, showSpoil and C.gold or C.dim); move("dlab2", DPX, y)
        if lab2 ~= "" then y = y + 24 end
        if showSpoil then
            setText("dtip", "")
            setText("dspoil", spoil); move("dspoil", DPX, y)
            resize("dspoil", DPW / 0.82, math.max(1, (DBOTTOM - y) / 0.82))
            setText("dlab3", "")
        else
            setText("dspoil", "")
            local tipTxt = dt.tip or ""
            setText("dtip", tipTxt); move("dtip", DPX, y)
            resize("dtip", DPW / 0.92, math.max(1, (DBOTTOM - y) / 0.92))
            nl = estLines(tipTxt, 0.92)
            if nl > 0 then y = y + nl * 28 + 14 end
            if spoil ~= "" then
                setText("dlab3", "SPOILER HIDDEN   ·   " .. L.spoiler .. "  to show"); move("dlab3", DPX, math.min(y, DBOTTOM - 22))
            else
                setText("dlab3", "")
            end
        end
        setText("dfoot", dt.foot or "")
        -- footer
        local keys = L.page .. "   change page        " .. L.choose .. "   choose"
        if st.page == 2 then keys = keys .. "        " .. L.filter .. "   filter" end
        if st.canReveal then keys = keys .. "        " .. L.spoiler .. "   spoiler" end
        setText("keys", keys .. "        " .. L.close .. "   close")
        setText("paused", st.pausedByUs and "GAME PAUSED" or "")
    end

    ------------------------------------------------------------ pause
    local GS
    local function stats() if not live(GS) then GS = cdo("/Script/Engine.Default__GameplayStatics") end; return GS end
    local function isPaused(pc)
        local g = stats(); if not g or not live(pc) then return false end
        local ok, v = pcall(function() return g:IsGamePaused(pc) end)
        return ok and v == true
    end
    local function setPaused(pc, on)
        local g = stats(); if not g or not live(pc) then return false end
        local ok = pcall(function() g:SetGamePaused(pc, on) end)
        return ok
    end

    ------------------------------------------------------------ input (polled while open)
    local KEYS = {
        up = { "Up", "Gamepad_DPad_Up", "Gamepad_LeftStick_Up" },
        down = { "Down", "Gamepad_DPad_Down", "Gamepad_LeftStick_Down" },
        left = { "Left", "Gamepad_DPad_Left" },
        right = { "Right", "Gamepad_DPad_Right" },
        prev = { "Q", "Gamepad_LeftShoulder" },
        next = { "E", "Gamepad_RightShoulder" },
        close = { "Gamepad_FaceButton_Right", "BackSpace" },
        spoiler = { "R", "Gamepad_FaceButton_Top" },
    }
    local keyStructs = nil
    local held = {}
    local pc = nil

    local function getPC()
        if live(pc) then return pc end
        local h = live(ui.pcHud) and ui.pcHud or ui.hud
        if live(h) then
            local okO, owner = pcall(function() return h:GetOwningPlayer() end)
            if okO and live(owner) then pc = owner; return pc end
        end
        local ok, p = pcall(FindFirstOf, "PlayerController")
        pc = (ok and live(p)) and p or nil
        return pc
    end

    local function down(action)
        if not keyStructs then
            keyStructs = {}
            for a, list in pairs(KEYS) do
                keyStructs[a] = {}
                for _, k in ipairs(list) do
                    keyStructs[a][#keyStructs[a] + 1] = { s = { KeyName = FName(k) }, pad = (k:sub(1, 8) == "Gamepad_") }
                end
            end
        end
        for _, k in ipairs(keyStructs[action]) do
            local ok, v = pcall(function() return pc:IsInputKeyDown(k.s) end)
            if ok and v == true then st.lastDevice = k.pad and "pad" or "kbm"; return true end
        end
        return false
    end

    -- true on press, then repeating while held
    local function pressed(action, repeatable)
        local now = os.clock()
        local d = down(action)
        local h = held[action]
        if not d then held[action] = nil; return false end
        if not h then held[action] = { t0 = now, last = now }; return true end
        if repeatable and now - h.t0 > 0.35 and now - h.last > 0.09 then h.last = now; return true end
        return false
    end

    local function moveSel(delta)
        local m = st.model; if not m then return end
        local sel = (st.sel[st.page] or 1) + delta
        if sel < 1 then sel = 1 end
        if sel > #m.rows then sel = #m.rows end
        -- skip header rows when moving
        local guard = 0
        while m.rows[sel] and m.rows[sel].header and guard < 3 do
            local nxt = sel + (delta >= 0 and 1 or -1)
            if nxt < 1 or nxt > #m.rows then break end
            sel = nxt; guard = guard + 1
        end
        st.sel[st.page] = sel
    end

    local function setPage(p)
        if p < 1 then p = #PAGES end
        if p > #PAGES then p = 1 end
        st.page = p
        rebuildModel()
    end

    local closeMenu

    -- after the planner closed for a game menu: resume our pause once the HUD is back
    local function watchResume()
        if not st.resumeWatch or st.open then st.resumeWatch = nil; return end
        if os.clock() - st.resumeWatch > 600 then st.resumeWatch = nil; return end
        if hudShown() then
            st.resumeWatch = nil
            if live(pc) and isPaused(pc) then
                setPaused(pc, false)
                step("resumed the game after the game menu closed")
            end
            return
        end
        ctx.later(10, watchResume)
    end

    local function poll()
        if not st.open then return end
        if not live(ui.canvas) or not live(ui.hud) then closeMenu("HUD gone"); return end
        if st.pausedByUs and not isPaused(pc) then closeMenu("the game resumed"); return end
        if not hudShown() then closeMenu("a game menu opened"); return end
        if ui.building then
            buildSome()
            if ui.built then rebuildModel(); render() end
            ctx.later(1, poll)
            return
        end
        if not live(pc) then getPC() end
        if live(pc) then
            local changed = false
            -- follow the device the player switches to (checked every ~10 ticks)
            st.styleTick = (st.styleTick or 0) + 1
            if st.styleTick >= 10 then
                st.styleTick = 0
                local s = inputStyle()
                if s ~= st.style then st.style = s; changed = true end
            end
            if pressed("up", true) then moveSel(-1); changed = true end
            if pressed("down", true) then moveSel(1); changed = true end
            if pressed("prev") then setPage(st.page - 1); changed = true end
            if pressed("next") then setPage(st.page + 1); changed = true end
            if st.page == 2 then
                if pressed("left") then st.filter = (st.filter - 2) % #FILTERS + 1; st.sel[2] = 1; st.top[2] = 1; rebuildModel(); changed = true end
                if pressed("right") then st.filter = st.filter % #FILTERS + 1; st.sel[2] = 1; st.top[2] = 1; rebuildModel(); changed = true end
            end
            if pressed("spoiler") and st.canReveal then st.reveal = not st.reveal; changed = true end
            if pressed("close") then closeMenu("closed"); return end
            if changed then render() end
        end
        ctx.later(1, poll)
    end

    closeMenu = function(why)
        if not st.open then return end
        st.open = false
        if live(ui.canvas) then pcall(function() ui.canvas:SetVisibility(VIS_COLLAPSED) end) end
        if why == "a game menu opened" then
            -- leave the pause to the game's menu; if the game is still paused once the HUD is back,
            -- resume it then (the pause was ours)
            if st.pausedByUs then
                st.resumeWatch = os.clock()
                ctx.later(10, watchResume)
            end
        elseif st.pausedByUs and why ~= "the game resumed" then
            setPaused(pc, false)
        end
        st.pausedByUs = false
        step("closed (" .. tostring(why) .. ")")
    end

    local function openMenu()
        local hud = findHud()
        if not hud then log("menu: no HUD to attach to (load a save, leave menus and dialogue first; see the first menu: lines)"); return end
        local data, err = ctx.build()
        if not data then log("menu: no data: " .. tostring(err)); return end
        st.data = data
        if not sameObj(ui.hud, hud) then pc = nil end
        ui.pcHud = hud
        getPC()
        if live(pc) and isPaused(pc) then
            log("menu: not opening, the game is already paused (close the game menu or dialogue first)")
            return
        end
        -- (re)build the widgets when the HUD changed (save loaded) or the first time
        local sameHud = sameObj(ui.hud, hud)
        if not (ui.built or ui.building) or not sameHud or not live(ui.canvas) then
            if ui.failed and sameHud then log("menu: could not be built on this HUD (see earlier lines)"); return end
            if not startBuild(hud) then return end
        else
            pcall(function() ui.canvas:SetVisibility(VIS_SHOWN) end)
        end
        st.open = true
        held = { close = { t0 = os.clock(), last = os.clock() } }    -- ignore a B already held
        if not live(CI) then ciTried = false end                      -- the subsystem may exist now
        st.style = inputStyle()
        if ctx.on("PauseWhileOpen") and live(pc) and not isPaused(pc) then
            st.pausedByUs = setPaused(pc, true)
        end
        rebuildModel()
        render()
        step("opened")
        ctx.later(1, poll)
        -- refresh the quest dump file from the same data, a few ticks later so the menu shows first
        if ctx.dumpFromMenu then
            ctx.later(5, function() pcall(ctx.dumpFromMenu, data) end)
        end
    end

    function M.toggle()
        if st.open then closeMenu("F6") else
            local ok, err = pcall(openMenu)
            if not ok then log("menu: open failed: " .. tostring(err)) end
        end
    end
    function M.isOpen() return st.open end

    return M
end
