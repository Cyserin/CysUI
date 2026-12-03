--------------------------------------------------------------------------------
-- Cys's UI - Flight Timer
--
-- While you are on a flight path, a small card: the faction mount icon, "Start > Destination", the time left in
-- big gold numbers, a slim line that fills as you get closer, and under it the two zones and when you land.
--
-- How long a flight takes is not something the game tells addons. The card uses, in order: a time you have flown
-- yourself (saved for the whole account), the built-in Classic flight times (CysFlightData.lua, with the
-- Frequent Flier perk applied), then an estimate (marked ~) from the trip the other way or two legs you have
-- flown. A route with none of those is timed on its first flight. Every finished flight saves its real time.
-- A flight you cut short (Request Stop) is not saved.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "flight", name = "Flight Timer",
    desc = "On a flight path: start and destination, the time left, a line that fills as you get closer and when you land. Built-in flight times, and every route you fly is saved.",
    open = function() CysUI:OpenConfig("Flight Timer") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T

CysUIDB.flight = CysUIDB.flight or {}
local db = CysUIDB.flight
db.times = db.times or {}   -- ["From>To"] = seconds, as flown (names)
db.ids = db.ids or {}       -- ["fromID>toID"] = seconds without speed bonuses (node IDs)
if db.width == nil then db.width = 320 end
if db.details == nil then db.details = true end

local MOVER = "flight"
local BUILTIN = CUI.FlightData or {}
local format, floor, max, min = string.format, math.floor, math.max, math.min
local WHITE = "Interface\\Buttons\\WHITE8X8"
local PAD = 9

--------------------------------------------------------------------------------
-- The card
--------------------------------------------------------------------------------
local f = CreateFrame("Frame", "CysFlightBar", UIParent)
f:SetSize(db.width, 62)
f:SetPoint("TOP", UIParent, "TOP", 0, -150)
f:SetFrameStrata("MEDIUM")
f:SetAlpha(0)

W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.88 }):SetAllPoints()
local shade = f:CreateTexture(nil, "BACKGROUND", nil, 1) -- a faint lift at the top so the card isn't flat
shade:SetTexture(WHITE)
shade:SetPoint("TOPLEFT", 1, -1)
shade:SetPoint("TOPRIGHT", -1, -1)
shade:SetHeight(20)
if shade.SetGradient and CreateColor then
    shade:SetGradient("VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.04))
else
    shade:SetVertexColor(1, 1, 1, 0.02)
end
W.Border(f, 1, T.border)

local icon = f:CreateTexture(nil, "ARTWORK")
icon:SetSize(18, 18)
icon:SetPoint("TOPLEFT", PAD, -8)
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
local iconEdge = CreateFrame("Frame", nil, f)
iconEdge:SetPoint("TOPLEFT", icon, -1, 1)
iconEdge:SetPoint("BOTTOMRIGHT", icon, 1, -1)
W.Border(iconEdge, 1, T.line, "OVERLAY")

local from = W.Text(f, 12, T.text)
from:SetPoint("LEFT", icon, "RIGHT", 7, 0)
from:SetWordWrap(false)
local arrow = W.Glyph(f, "right", 7, T.accent)
arrow:SetPoint("LEFT", from, "RIGHT", 6, 0)
local to = W.Text(f, 12, { 1, 1, 1 })
to:SetPoint("LEFT", arrow, "RIGHT", 6, 0)
to:SetWordWrap(false)

local timer = W.Text(f, 16, T.accent, "RIGHT")
timer:SetPoint("RIGHT", f, "TOPRIGHT", -PAD, -17)

local bar = CreateFrame("StatusBar", nil, f)
bar:SetPoint("TOPLEFT", PAD, -33)
bar:SetPoint("TOPRIGHT", -PAD, -33)
bar:SetHeight(5)
bar:SetStatusBarTexture(WHITE)
bar:SetMinMaxValues(0, 1)
bar:SetValue(0)
W.Texture(bar, "BACKGROUND", { T.field[1], T.field[2], T.field[3], 1 }):SetAllPoints()
local sheen = bar:CreateTexture(nil, "ARTWORK", nil, 2) -- top half of the fill a touch lighter
sheen:SetTexture(WHITE)
sheen:SetVertexColor(1, 1, 1, 0.18)
sheen:SetPoint("TOPLEFT", bar:GetStatusBarTexture(), "TOPLEFT")
sheen:SetPoint("BOTTOMRIGHT", bar:GetStatusBarTexture(), "RIGHT")
local head = bar:CreateTexture(nil, "OVERLAY") -- a small white tick where the plane is
head:SetTexture(WHITE)
head:SetVertexColor(1, 1, 1, 0.95)
head:SetSize(2, 9)
head:SetPoint("CENTER", bar:GetStatusBarTexture(), "RIGHT", 0, 0)

local function Recolor()
    bar:SetStatusBarColor(T.brand[1], T.brand[2], T.brand[3], 1)
end
Recolor()
if W.OnBorderStyle then W.OnBorderStyle(Recolor) end

local fromZone = W.Text(f, 10, T.dim)
fromZone:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 8) -- bottom row sits on the card's bottom edge, same 8 px as the icon up top
fromZone:SetWordWrap(false)
local toZone = W.Text(f, 10, T.dim, "RIGHT")
toZone:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 8)
toZone:SetWordWrap(false)
local status = W.Text(f, 10, T.desc, "CENTER")
status:SetPoint("BOTTOM", f, "BOTTOM", 0, 8)
status:SetWordWrap(false)

local function TextWidth(fs)
    local ok, w = pcall(fs.GetUnboundedStringWidth, fs)
    if not ok or type(w) ~= "number" then w = fs:GetStringWidth() or 0 end
    return w
end

-- The route line: each name takes what it needs, and a long pair shares what's left beside the timer.
local function FitRoute()
    local room = db.width - PAD * 2 - 18 - 7 - 26 - max(56, TextWidth(timer) + 12)
    from:SetWidth(0); to:SetWidth(0)
    local a, b = TextWidth(from), TextWidth(to)
    if a + b > room then
        local half = room / 2
        if a < half then b = room - a
        elseif b < half then a = room - b
        else a, b = half, half end
    end
    from:SetWidth(max(20, a + 1))
    to:SetWidth(max(20, b + 1))
end

local function Fit()
    f:SetWidth(db.width)
    f:SetHeight(db.details and 62 or 46)
    fromZone:SetShown(db.details); toZone:SetShown(db.details); status:SetShown(db.details)
    local third = (db.width - PAD * 2) / 3
    fromZone:SetWidth(third - 4); toZone:SetWidth(third - 4); status:SetWidth(third + 8)
    FitRoute()
end

CUI:RegisterMovable(f, MOVER, "Flight Timer", { point = "TOP", x = 0, y = -150 })

--------------------------------------------------------------------------------
-- Which flight
--------------------------------------------------------------------------------
local nodes, ids = {}, {}   -- flight map as last seen: [slot] = name / node ID
local here, hereID          -- the stop you are standing at
local flight                -- { src, dst, srcID, dstID, start (GetTime), known, est, early, test, air, resumed }

local function Short(name)
    if type(name) ~= "string" then return "?" end
    return (name:match("^(.-),")) or name -- "Thelsamar, Loch Modan" -> "Thelsamar"
end
local function Zone(name)
    if type(name) ~= "string" then return "" end
    return (name:match(",%s*(.+)$")) or ""
end
local function Clock(s)
    s = max(0, floor(s + 0.5))
    return format("%d:%02d", floor(s / 60), s % 60)
end
local function WallClock(seconds)
    local mil = GetCVarBool and GetCVarBool("timeMgrUseMilitaryTime")
    if mil then return date("%H:%M", seconds) end
    local s = date("%I:%M %p", seconds)
    return (s:gsub("^0", ""))
end

-- WoW Forever's Frequent Flier legacy perk (flight paths 20% faster). Bought per character, so it is read
-- for every flight. Built-in and node-ID times are stored without it.
local function SpeedFactor()
    local ok, r = pcall(function()
        local L = Constants and Constants.LegacyConsts
        if not (L and L.LEGACY_TREE_ADVENTURE_ID and C_Traits) then return 1 end
        local cfg = C_Traits.GetConfigIDByTreeID(L.LEGACY_TREE_ADVENTURE_ID)
        local node = cfg and C_Traits.GetNodeInfo(cfg, 110300)
        if node and (node.activeRank or 0) > 0 then return 1 / 1.2 end
        return 1
    end)
    return (ok and type(r) == "number") and r or 1
end

local function ReadMap()
    wipe(nodes); wipe(ids)
    here, hereID = nil, nil
    local ok = pcall(function()
        if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
            local current = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
            for _, n in ipairs(C_TaxiMap.GetAllTaxiNodes(GetTaxiMapID()) or {}) do
                if n.slotIndex and n.name then
                    nodes[n.slotIndex] = n.name
                    ids[n.slotIndex] = n.nodeID
                    if current ~= nil and n.state == current then here, hereID = n.name, n.nodeID end
                end
            end
        end
    end)
    if (not ok or not here) and NumTaxiNodes and TaxiNodeName and TaxiNodeGetType then
        pcall(function()
            for i = 1, NumTaxiNodes() do
                nodes[i] = nodes[i] or TaxiNodeName(i)
                if TaxiNodeGetType(i) == "CURRENT" then here = TaxiNodeName(i); hereID = hereID or ids[i] end
            end
        end)
    end
end

local function Paint()
    if not flight then
        if CUI.layoutMode then
            from:SetText("Auberdine"); to:SetText("Talrendis Point"); timer:SetText("3:37")
            fromZone:SetText("Darkshore"); toZone:SetText("Azshara"); status:SetText("Lands " .. WallClock(time() + 217))
            bar:SetValue(0.4)
            FitRoute()
            f:SetAlpha(1)
        else
            f:SetAlpha(0)
        end
        return
    end
    f:SetAlpha(1)
    from:SetText(Short(flight.src))
    to:SetText(flight.early and "Next stop" or Short(flight.dst))
    fromZone:SetText(Zone(flight.src))
    toZone:SetText(flight.early and "" or Zone(flight.dst))
    FitRoute()
end

local function Stop(save)
    if flight and save and not flight.early and not flight.test and not flight.resumed and flight.src and flight.dst then
        local took = GetTime() - flight.start
        if took > 5 then
            db.times[flight.src .. ">" .. flight.dst] = floor(took * 10 + 0.5) / 10
            if flight.srcID and flight.dstID then
                db.ids[flight.srcID .. ">" .. flight.dstID] = floor(took / SpeedFactor() * 10 + 0.5) / 10
            end
        end
    end
    flight = nil
    db.current = nil
    f:SetScript("OnUpdate", nil)
    Paint()
end

local acc = 0
local function Tick(_, elapsed)
    if not flight then return end
    local now = GetTime()
    local flown = now - flight.start
    acc = acc + elapsed
    if acc >= 0.2 then
        acc = 0
        if flight.test then
            if flown >= flight.known then Stop(false) return end
        elseif flight.air then
            if not UnitOnTaxi("player") then Stop(true) return end
        elseif UnitOnTaxi("player") then
            flight.air = true -- wheels up: the clock starts here
            flight.start = now
            flown = 0
            if not flight.resumed then
                db.current = { src = flight.src, dst = flight.dst, srcID = flight.srcID, dstID = flight.dstID, at = GetServerTime() }
            end
        elseif flown > 8 then
            Stop(false) -- never took off (not enough money, walked away)
            return
        end
        if flight.early then
            timer:SetText(Clock(flown))
            status:SetText("Landing early")
        elseif flight.known then
            local left = flight.known - flown
            if flight.est then
                -- an estimate: marked with ~, and if it runs out early, count the extra time up
                timer:SetText(left >= 0 and ("~" .. Clock(left)) or ("+" .. Clock(-left)))
                status:SetText(left >= 0 and ("Lands ~" .. WallClock(time() + left)) or "Almost there")
            else
                timer:SetText(Clock(left))
                status:SetText(left > 0 and ("Lands " .. WallClock(time() + left)) or "Landing")
            end
        else
            timer:SetText(Clock(flown))
            status:SetText("Timing this route")
        end
    end
    if flight.known and not flight.early then
        bar:SetValue(min(1, flown / flight.known))
    else
        bar:SetValue(0)
    end
end

-- How long a route takes. Returns seconds and true when it is only an estimate.
local function Built(a, b)
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    local t = fac and BUILTIN[fac] and BUILTIN[fac][a]
    return t and t[b]
end
local function Leg(a, b)
    return db.times[a .. ">" .. b] or db.times[b .. ">" .. a]
end
local function Lookup(src, dst, srcID, dstID)
    local speed = SpeedFactor()
    if srcID and dstID then
        local mine = db.ids[srcID .. ">" .. dstID]
        if mine then return mine * speed, false end
    end
    local exact = db.times[src .. ">" .. dst]
    if exact then return exact, false end
    if srcID and dstID then
        local b = Built(srcID, dstID)
        if b then return b * speed, false end
    end
    local back = db.times[dst .. ">" .. src]
    if back then return back, true end
    if srcID and dstID then
        local b = Built(dstID, srcID)
        if b then return b * speed, true end
    end
    local best
    local seen = {}
    for key in pairs(db.times) do
        local a, b = key:match("^(.-)>(.+)$")
        for _, mid in ipairs({ a, b }) do
            if mid and mid ~= src and mid ~= dst and not seen[mid] then
                seen[mid] = true
                local l1, l2 = Leg(src, mid), Leg(mid, dst)
                if l1 and l2 and (not best or l1 + l2 < best) then best = l1 + l2 end
            end
        end
    end
    if best then return best, true end
    return nil, false
end

local function SetIcon()
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    icon:SetTexture(fac == "Horde" and "Interface\\Icons\\Ability_Mount_Wyvern_01" or "Interface\\Icons\\Ability_Mount_Gryphon_01")
end

local function Start(src, dst, opts)
    opts = opts or {}
    local known, est = Lookup(src, dst, opts.srcID, opts.dstID)
    flight = { src = src, dst = dst, start = GetTime(), known = known, est = est }
    for k, v in pairs(opts) do flight[k] = v end
    SetIcon()
    acc = 1
    Paint()
    Tick(nil, 0)
    f:SetScript("OnUpdate", Tick)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
if type(TakeTaxiNode) == "function" then
    hooksecurefunc("TakeTaxiNode", function(slot)
        if not nodes[slot] then pcall(ReadMap) end
        local dst = nodes[slot]
        if here and dst and not (flight and flight.air) then
            Start(here, dst, { srcID = hereID, dstID = ids[slot] })
        end
    end)
end
if type(TaxiRequestEarlyLanding) == "function" then
    hooksecurefunc("TaxiRequestEarlyLanding", function()
        if flight and not flight.test then flight.early = true; Paint() end
    end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("TAXIMAP_OPENED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, e)
    if e == "TAXIMAP_OPENED" then
        pcall(ReadMap)
        C_Timer.After(0.3, function() pcall(ReadMap) end) -- the map fills in a moment after it opens
    elseif not flight then
        -- logged in or reloaded in the air: pick the flight up again from what was saved at take-off
        local c = db.current
        if c and UnitOnTaxi and UnitOnTaxi("player") and c.src and c.dst and c.at then
            local gone = GetServerTime() - c.at
            Start(c.src, c.dst, { srcID = c.srcID, dstID = c.dstID, air = true, resumed = true })
            flight.start = GetTime() - max(0, gone)
        else
            db.current = nil
        end
    end
end)
if type(CUI.SetLayoutMode) == "function" then hooksecurefunc(CUI, "SetLayoutMode", Paint) end
SetIcon()
Fit()
Paint()

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
local function BuiltCount()
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    local n = 0
    for _, dsts in pairs(fac and BUILTIN[fac] or {}) do
        for _ in pairs(dsts) do n = n + 1 end
    end
    return n
end

CUI:RegisterPage("Flight Timer", function(page)
    local width = 480
    W.Header(page, "Flight Timer", width):SetPoint("TOPLEFT", 0, -4)
    W.Stepper(page, "Card width", function() return db.width end, function(v)
        db.width = v
        Fit()
        CUI:ApplyLayout(MOVER)
    end, 220, 600, 10, " px"):SetPoint("TOPLEFT", 4, -34)

    W.Checkbox(page, "Show the zones and landing time under the line", function() return db.details end, function(v)
        db.details = v and true or false
        Fit()
    end):SetPoint("TOPLEFT", 4, -66)

    local test = W.Button(page, 150, 22, "Show a test flight")
    test:SetPoint("TOPLEFT", 4, -100)
    test:SetScript("OnClick", function()
        if flight and not flight.test then return end
        Start("Auberdine, Darkshore", "Talrendis Point, Azshara", { test = true, known = 30, air = true })
    end)

    local count = W.Text(page, 12, T.text)
    count:SetPoint("LEFT", test, "RIGHT", 12, 0)
    local function Count()
        local n = 0
        for _ in pairs(db.times) do n = n + 1 end
        count:SetText(format("|cffffd100%d|r saved by you, |cffffd100%d|r built in", n, BuiltCount()))
    end
    local forget = W.Button(page, 150, 22, "Forget my saved times")
    forget:SetPoint("TOPLEFT", 4, -130)
    forget:SetScript("OnClick", function(self)
        if not self.armed then self.armed = true; self:SetLabel("Click again to forget"); return end
        self.armed = nil
        self:SetLabel("Forget my saved times")
        wipe(db.times)
        wipe(db.ids)
        Count()
    end)
    page:HookScript("OnShow", Count)
    Count()

    W.Notes(page, 4, -168, width, "", {
        "Shows only while you are on a flight path. Move it in Layout mode (Flight Timer).",
        "Most Classic flight paths are built in, so they count down from your first flight. The Frequent Flier perk is taken into account.",
        "Every flight you finish saves its real time for all your characters, and your own times always win over the built-in ones.",
        "A route nobody knows yet is timed on its first flight, or counts down from an estimate (marked ~): the trip the other way, or two legs you have flown that meet at a stop.",
        "A flight you cut short with Request Stop is not saved.",
    })
end, function() end)

    end,
})
