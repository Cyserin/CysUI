--------------------------------------------------------------------------------
-- Cys's UI - AV Reputation
--
-- How far you are from Exalted with your side of Alterac Valley:
--   * a small card that only shows inside Alterac Valley: your standing, what this battle gave you so far, and
--     about how many more battles you need
--   * a window (/cysav, or CysUI Home) with the same, your average, the time left and your last battles
-- What counts is how much is LEFT to Exalted, read when you enter and until a moment after you leave: the last
-- reputation often arrives with the end of the battle. Battles you joined late or left early are listed, but don't
-- count in the average. Saved per character in CysUICharDB.avrep.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "avrep", name = "AV Reputation",
    desc = "Alterac Valley: the reputation each battle gave you, your average, and about how many battles are left to Exalted.",
    open = function() CysUI:OpenConfig("AV Reputation") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret
local floor, ceil, max, min, format = math.floor, math.ceil, math.max, math.min, string.format

CysUIDB.avrep = CysUIDB.avrep or {}
local db = CysUIDB.avrep
for k, v in pairs({ card = true, say = true }) do if db[k] == nil then db[k] = v end end
CysUICharDB.avrep = CysUICharDB.avrep or {}
local me = CysUICharDB.avrep -- list = your battles, newest first; now = the one you are in; seen = standing as last read
me.list = me.list or {}

local AV = 30               -- instance ID
local AVERAGE_OF, KEEP, SHOWN = 10, 50, 10
local LATE = 120            -- joined more than this many seconds after the start = joined late
local AFTER = 3             -- seconds after leaving in which reputation still counts
local STALE = 900           -- back after a disconnect: the same battle for this long
local WIDTHS = { 36000, 3000, 3000, 3000, 6000, 12000, 21000 } -- reputation in each standing below Exalted
local STANDING = {          -- the colors of the reputation bar (CysXP.lua)
    { 0.75, 0.15, 0.15 }, { 0.80, 0.22, 0.18 }, { 0.85, 0.45, 0.15 }, { 0.78, 0.62, 0.12 },
    { 0.22, 0.62, 0.25 }, { 0.12, 0.60, 0.52 }, { 0.15, 0.45, 0.85 }, { 0.60, 0.28, 0.80 },
}
local WHITE, GREEN, GREY = { 0.95, 0.95, 0.95 }, { 0.31, 0.84, 0.42 }, W.GREY

local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v
end
local function Num(v) return not Secret(v) and type(v) == "number" and v or nil end
local function Now() return GetServerTime and GetServerTime() or time() end
local function Horde() return Ask(UnitFactionGroup, "player") == "Horde" end
local function FactionName() return Horde() and "Frostwolf Clan" or "Stormpike Guard" end

local function Commas(n)
    local s = tostring(floor((n or 0) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return s
end
local function Span(secs)
    local m = floor((secs or 0) / 60 + 0.5)
    if m >= 60 then return format("%dh %02dm", floor(m / 60), m % 60) end
    return format("%dm", m)
end
local function Battles(n) return n == 1 and "1 more battle" or Commas(n) .. " more battles" end
local function StandingName(rank) return _G["FACTION_STANDING_LABEL" .. rank] or "" end

--------------------------------------------------------------------------------
-- Reading
--------------------------------------------------------------------------------
-- { rank, have, of, left }: left = reputation still to go to Exalted. nil while the game keeps it locked
local function Read()
    local d = C_Reputation and Ask(C_Reputation.GetFactionDataByID, Horde() and 729 or 730)
    if type(d) ~= "table" then return nil end
    local rank = Num(d.reaction)
    if not rank or rank < 1 or rank > 8 then return nil end
    local s
    if rank == 8 then
        s = { rank = 8, have = 1, of = 1, left = 0 }
    else
        local lo, hi, v = Num(d.currentReactionThreshold), Num(d.nextReactionThreshold), Num(d.currentStanding)
        if not lo or not hi or not v or hi <= lo or v < lo or v > hi then return nil end
        local left = hi - v
        for i = rank + 1, 7 do left = left + WIDTHS[i] end
        s = { rank = rank, have = v - lo, of = hi - lo, left = left }
    end
    me.seen = s
    return s
end

local function InAV()
    local ok, _, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
    return ok and not Secret(kind) and kind == "pvp" and Num(id) == AV
end

local function State() return C_PvP and Num(Ask(C_PvP.GetActiveMatchState)) end

local function Winner() -- true = your side won, false = lost, nil = not known
    local w = Num(Ask(GetBattlefieldWinner)) or (C_PvP and Num(Ask(C_PvP.GetActiveMatchWinner)))
    if w ~= 0 and w ~= 1 then return nil end -- 0 Horde, 1 Alliance
    return (w == 0) == Horde()
end

-- what a full battle gives and takes, from the last ones
local function Average()
    local rep, secs, n = 0, 0, 0
    for _, m in ipairs(me.list) do
        if m.full and not m.cap then
            rep, secs, n = rep + m.rep, secs + m.secs, n + 1
            if n == AVERAGE_OF then break end
        end
    end
    if n == 0 or rep <= 0 then return nil, nil, n end
    return rep / n, secs / n, n
end

-- battles and seconds left to Exalted
local function ToGo()
    local s, avg, secs = me.seen, Average()
    if not s or s.left <= 0 or not avg then return nil end
    local n = ceil(s.left / avg)
    return n, n * secs
end

--------------------------------------------------------------------------------
-- The battle you are in
--------------------------------------------------------------------------------
local inside, leaving = false, false
local Paint -- the card and the window

local function Sample()
    local n = me.now
    local s = Read()
    if not n then return end
    n.seen = Now()
    if s then
        if not n.start then n.start, n.late = s.left, true end -- couldn't be read when you came in
        n.last = s.left
    end
end

local function Over()
    local n = me.now
    if not n or not inside then return end
    if not n.over then n.over = Now() end
    if n.won == nil then n.won = Winner() end
end

local function Tick()
    local n = me.now
    if not inside or not n then return end
    Sample()
    local state = State()
    if n.late == nil and state == 3 then -- 3 = the battle is on
        local run = Num(Ask(C_PvP.GetActiveMatchDuration))
        if run and run > 0 then n.late = run - (Now() - n.at) > LATE end
    end
    if state and Enum and Enum.PvPMatchState and state == Enum.PvPMatchState.Complete
        and Now() - n.at > 30 then Over() end -- (right after the loading screen it can still be the last battle's)
    Paint()
end

local function Finish()
    local n = me.now
    leaving, me.now = false, nil
    if not n or not n.start or n.start <= 0 then return end -- never readable, or Exalted already
    local rep = max(0, n.start - (n.last or n.start))
    local secs = max(0, (n.over or n.out or n.seen or n.at) - n.at)
    if rep == 0 and secs < 60 then return end -- in and right out again
    local m = { rep = rep, secs = secs, at = n.at, won = n.won, late = n.late and true or nil,
                full = n.over and not n.late and true or false, cap = n.last == 0 or nil }
    tinsert(me.list, 1, m)
    while #me.list > KEEP do table.remove(me.list) end
    if db.say then
        local text = format("Alterac Valley: |cFF4FD66B+%s|r reputation.", Commas(rep))
        local left = ToGo()
        if n.last == 0 then text = text .. " You are Exalted with the " .. FactionName() .. "!"
        elseif left then text = text .. " About " .. Battles(left) .. " to Exalted."
        elseif me.seen then text = text .. " " .. Commas(me.seen.left) .. " to go to Exalted." end
        CUI:Print(text)
    end
end

local function Zone(login, reload)
    local was = me.now
    inside = InAV()
    if inside then
        if was and (leaving or not (login or reload) or Now() - (was.seen or 0) > STALE) then Finish() end
        if not me.now then
            local before = me.seen -- the last reading before the loading screen, in case the game locks it in here
            local s = Read() or before
            me.now = { at = Now(), seen = Now(), start = s and s.left, last = s and s.left, late = (login or reload) and true or nil }
        end
        Tick()
    elseif was and login then -- you left while the game was closed: what was last seen counts
        Finish()
        Read()
    elseif was and not leaving then
        was.out, leaving = Now(), true
        C_Timer.After(AFTER, function()
            if not leaving then return end
            Sample()
            Finish()
            Paint()
        end)
    elseif not was then
        Read()
    end
    Paint()
end

-- AV Rep Tracker kept the same: take its battles over once, for the first character of battleground level that logs in with both
local function TakeOver()
    local theirs = _G.AVRepTrackerDB
    if db.tookOver or #me.list > 0 or type(theirs) ~= "table" or type(theirs.history) ~= "table" or #theirs.history == 0 then return end
    if (UnitLevel("player") or 0) < 51 then return end
    for _, m in ipairs(theirs.history) do
        if type(m) == "table" and type(m.rep) == "number" and #me.list < KEEP then
            local secs, full = tonumber(m.duration) or 0, m.complete and not m.partial and true or false
            me.list[#me.list + 1] = { rep = m.rep, secs = secs, at = (tonumber(m.date) or Now()) - secs, full = full,
                                      late = m.complete and m.partial and true or nil, cap = m.capped or nil }
        end
    end
    db.tookOver = true
end

--------------------------------------------------------------------------------
-- The card
--------------------------------------------------------------------------------
local INK, EDGE, TRACK = { 0.043, 0.051, 0.063, 0.92 }, { 0.235, 0.259, 0.298, 0.6 }, { 0.118, 0.137, 0.169 }
local CARD_W, CARD_H = 260, 72
local card, test

local function RepBar(parent, w, h, size)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(w, h)
    W.Texture(b, "BACKGROUND", TRACK):SetAllPoints()
    b.fill = W.Texture(b, "ARTWORK", STANDING[4])
    b.fill:SetPoint("TOPLEFT"); b.fill:SetPoint("BOTTOMLEFT")
    b.text = W.Text(b, size, WHITE, "CENTER")
    b.text:SetPoint("CENTER", 0, 0)
    b.text:SetShadowColor(0, 0, 0, 0.9); b.text:SetShadowOffset(1, -1)
    function b:Set(s)
        local c = STANDING[s and s.rank or 4]
        local part = s and s.of > 0 and max(0, min(1, s.have / s.of)) or 0
        self.fill:SetColorTexture(c[1], c[2], c[3], 0.85)
        self.fill:SetShown(part > 0)
        self.fill:SetWidth(max(1, w * part))
        self.text:SetText(not s and "Not known yet" or s.rank == 8 and StandingName(8)
            or format("%s  %s / %s", StandingName(s.rank), Commas(s.have), Commas(s.of)))
    end
    return b
end

local function BuildCard()
    card = CreateFrame("Frame", "CysAVRepCard", UIParent)
    card:SetSize(CARD_W, CARD_H)
    card:SetPoint("TOP", UIParent, "TOP", -330, -150)
    card:SetFrameStrata("MEDIUM")
    card:Hide()
    CUI:RegisterMovable(card, "avrep", "AV Reputation", { point = "TOP", x = -330, y = -150 })
    -- the same card as the PvP Timers
    local out = W.Texture(card, "BACKGROUND", EDGE, -3)
    out:SetPoint("TOPLEFT", -1, 1); out:SetPoint("BOTTOMRIGHT", 1, -1)
    W.Texture(card, "BACKGROUND", { 0, 0, 0, 1 }, -2):SetAllPoints()
    local ink = W.Texture(card, "BACKGROUND", INK, -1)
    ink:SetPoint("TOPLEFT", 1, -1); ink:SetPoint("BOTTOMRIGHT", -1, 1)
    local function Line(size, color, justify, y)
        local t = W.Text(card, size, color, justify)
        t:SetShadowColor(0, 0, 0, 0.9); t:SetShadowOffset(1, -1)
        t:SetPoint(justify == "RIGHT" and "TOPRIGHT" or "TOPLEFT", justify == "RIGHT" and -9 or 9, y)
        return t
    end
    card.name = Line(13, GREY, "LEFT", -8)
    card.gain = Line(14, GREEN, "RIGHT", -7)
    card.bar = RepBar(card, CARD_W - 18, 16, 12)
    card.bar:SetPoint("TOPLEFT", 9, -27)
    card.avg = Line(12, GREY, "LEFT", -50)
    card.left = Line(12, WHITE, "RIGHT", -50)
end

local function PaintCard()
    local n = me.now
    local on = test or (db.card and inside and n and n.start ~= 0)
    if not on then if card then card:Hide() end return end
    if not card then BuildCard() end
    if test then
        card.name:SetText("This battle")
        card.gain:SetText("+340")
        card.bar:Set({ rank = 7, have = 7980, of = 21000 })
        card.avg:SetText("Average 465")
        card.left:SetText("About 28 more battles")
    else
        local avg, left = Average(), ToGo()
        card.name:SetText(n.over and "Battle over" or "This battle")
        card.gain:SetText(n.start and "+" .. Commas(max(0, n.start - (n.last or n.start))) or "")
        card.bar:Set(me.seen)
        card.avg:SetText(avg and "Average " .. Commas(avg) or "")
        card.left:SetText(me.seen and (me.seen.left == 0 and "Exalted!" or left and "About " .. Battles(left) or Commas(me.seen.left) .. " to Exalted") or "")
    end
    card:Show()
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local WIN_W, HEADER_H, INNER, ROW_H = 480, 44, 448, 24
local TOP_H = 172 -- everything between the header and the rows
local win

local function Day(at)
    if date("%x", at) == date("%x", Now()) then return "Today" end
    if date("%x", at) == date("%x", Now() - 86400) then return "Yesterday" end
    return date("%b %d", at)
end

local function BuildWindow()
    local f = CreateFrame("Frame", "CysAVRepFrame", UIParent)
    win = f
    f:SetSize(WIN_W, HEADER_H + TOP_H + SHOWN * ROW_H + 40)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide() -- built shown otherwise, and the first /cysav would close it
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4]) else f:SetPoint("CENTER", 0, 60) end
    tinsert(UISpecialFrames, "CysAVRepFrame")
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    W.Texture(header, "BACKGROUND", T.header):SetAllPoints()
    local rule = W.Texture(header, "BORDER", T.line)
    rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT"); rule:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint(1)
        if p then db.pos = { p, rp, x, y } end
    end)
    local crest = header:CreateTexture(nil, "ARTWORK")
    crest:SetTexture("Interface\\AddOns\\CysUI\\Media\\CysLogo")
    crest:SetSize(30, 30)
    crest:SetPoint("LEFT", 10, 0)
    local title = W.Text(header, 15, T.accent)
    title:SetPoint("LEFT", crest, "RIGHT", 10, 0)
    title:SetText("AV Reputation")
    local close = CreateFrame("Button", nil, header)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -10, 0)
    close.text = W.CloseGlyph(close, { 1, 1, 1 })
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(1, 1, 1) end)
    close:SetScript("OnClick", function() f:Hide() end)
    f.cysHide, f.cysTrim = { header }, HEADER_H -- inside CysUI Home, which has its own title and close button

    local y = -(HEADER_H + 14)
    f.faction = W.Text(f, 15, WHITE)
    f.faction:SetPoint("TOPLEFT", 16, y)
    f.toGo = W.Text(f, 13, GREY, "RIGHT")
    f.toGo:SetPoint("TOPRIGHT", -16, y - 2)
    f.bar = RepBar(f, INNER, 20, 13)
    f.bar:SetPoint("TOPLEFT", 16, y - 24)

    -- three numbers
    f.nums = {}
    local w = (INNER - 16) / 3
    for i, label in ipairs({ "Average per battle", "Battles left", "Time in battle left" }) do
        local b = CreateFrame("Frame", nil, f)
        b:SetSize(w, 48)
        b:SetPoint("TOPLEFT", 16 + (i - 1) * (w + 8), y - 54)
        W.Texture(b, "BACKGROUND", T.card):SetAllPoints()
        W.Border(b, 1, T.line, "BORDER")
        b.value = W.Text(b, 17, WHITE)
        b.value:SetPoint("TOPLEFT", 10, -6)
        local l = W.Text(b, 12, GREY)
        l:SetPoint("BOTTOMLEFT", 10, 6)
        l:SetText(label)
        f.nums[i] = b
    end

    local head = W.Text(f, 14, T.accent)
    head:SetPoint("TOPLEFT", 16, y - 118)
    head:SetText("Last battles")
    local line = W.Texture(f, "ARTWORK", T.line)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 16, y - 139); line:SetPoint("TOPRIGHT", -16, y - 139)
    f.rows = {}
    for i = 1, SHOWN do
        local r = CreateFrame("Frame", nil, f)
        r:SetSize(INNER, ROW_H)
        r:SetPoint("TOPLEFT", 16, -(HEADER_H + TOP_H - 16) - (i - 1) * ROW_H)
        local under = W.Texture(r, "BORDER", { T.line[1], T.line[2], T.line[3], 0.6 })
        under:SetPoint("BOTTOMLEFT"); under:SetPoint("BOTTOMRIGHT"); under:SetHeight(1)
        r.day = W.Text(r, 13, GREY); r.day:SetPoint("LEFT", 2, 0)
        r.result = W.Text(r, 13, WHITE); r.result:SetPoint("LEFT", 120, 0)
        r.time = W.Text(r, 13, GREY, "RIGHT"); r.time:SetPoint("RIGHT", -110, 0)
        r.rep = W.Text(r, 13, GREEN, "RIGHT"); r.rep:SetPoint("RIGHT", -2, 0)
        f.rows[i] = r
    end
    f.empty = W.Text(f, 13, GREY, "CENTER")
    f.empty:SetPoint("TOP", f.rows[3], "TOP", 0, 0)
    f.empty:SetText("No battles yet. Your first one shows here when you leave it.")
    local note = W.Text(f, 12, GREY)
    note:SetPoint("BOTTOMLEFT", 16, 14)
    note:SetText("The average is your last " .. AVERAGE_OF .. " full battles. Joined late or left early doesn't count.")
end

local function PaintWindow()
    if not win or not win:IsShown() then return end
    local s, avg = me.seen, Average()
    local left, secs = ToGo()
    win.faction:SetText(FactionName())
    win.toGo:SetText(not s and "" or s.left == 0 and "Nothing left to earn" or Commas(s.left) .. " to Exalted")
    win.bar:Set(s)
    win.nums[1].value:SetText(avg and "+" .. Commas(avg) or "-")
    win.nums[2].value:SetText(s and s.left == 0 and "Done" or left and Commas(left) or "-")
    win.nums[3].value:SetText(s and s.left == 0 and "Done" or left and Span(secs) or "-")
    for i, r in ipairs(win.rows) do
        local m = me.list[i]
        r:SetShown(m ~= nil)
        if m then
            local text, c = "Played to the end", WHITE
            if m.late then text, c = "Joined late", GREY
            elseif not m.full then text, c = "Left early", GREY
            elseif m.won == true then text, c = "Won", GREEN
            elseif m.won == false then text, c = "Lost", { 0.92, 0.35, 0.30 } end
            r.day:SetText(Day(m.at))
            r.result:SetText(text); r.result:SetTextColor(c[1], c[2], c[3])
            r.time:SetText(Span(m.secs))
            r.rep:SetText("+" .. Commas(m.rep))
        end
    end
    win.empty:SetShown(#me.list == 0)
end

Paint = function() PaintCard(); PaintWindow() end

local function Toggle()
    if not win then BuildWindow() end
    if win:IsShown() then win:Hide() return end
    if not me.now then Read() end
    win:Show()
    PaintWindow()
end

local function Test(on)
    if on == nil then on = not test end
    test = on and true or nil
    PaintCard()
end
if not card then BuildCard() end -- layout mode needs it to be there
local wasLayout
hooksecurefunc(CUI, "SetLayoutMode", function(_, on)
    if on then wasLayout = not test; Test(true) elseif wasLayout then wasLayout = nil; Test(false) end
end)

-- the line under it in CysUI Home's Favorites
CUI.AVRep = { Live = function()
    if not me.now then Read() end
    local n = ToGo()
    if n then return "About " .. Battles(n) end
    return me.seen and (me.seen.left == 0 and "Exalted" or Commas(me.seen.left) .. " to Exalted") or nil
end }

SLASH_CYSAVREP1 = "/cysav"
SlashCmdList.CYSAVREP = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "test" then Test() else Toggle() end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
TakeOver()
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_FACTION", "PVP_MATCH_COMPLETE", "PLAYER_LOGOUT" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, a, b)
    if e == "PLAYER_ENTERING_WORLD" then
        Zone(a, b)
    elseif e == "PVP_MATCH_COMPLETE" then
        Over(); Tick()
    elseif e == "PLAYER_LOGOUT" then
        if inside or leaving then Sample() end
    elseif inside then
        Tick()
    elseif not me.now then
        Read()
        PaintWindow()
    end
end)
C_Timer.NewTicker(2, Tick)

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("AV Reputation", function(page)
    local width = 480
    W.Header(page, "AV Reputation", width):SetPoint("TOPLEFT", 0, -4)
    W.Checkbox(page, "Show the card in Alterac Valley", function() return db.card end, function(on) db.card = on; Paint() end):SetPoint("TOPLEFT", 4, -34)
    W.Checkbox(page, "Say in chat what each battle gave", function() return db.say end, function(on) db.say = on end):SetPoint("TOPLEFT", 4, -60)
    local open = W.Button(page, 150, 22, "Open the window", true)
    open:SetPoint("TOPLEFT", 4, -98)
    open:SetScript("OnClick", function() if not (CUI.Home and CUI.Home.Tool and CUI.Home.Tool("avrep")) then Toggle() end end)
    local tb = W.Button(page, 150, 22, "Show an example")
    tb:SetPoint("LEFT", open, "RIGHT", 8, 0)
    tb:SetScript("OnClick", function(self)
        Test()
        self.label:SetText(test and "Hide the example" or "Show an example")
    end)
    W.Notes(page, 4, -140, width, "", {
        "The card only shows inside Alterac Valley, and not once you are Exalted. Move it in Layout mode: AV Reputation.",
        "/cysav opens the window with your standing, your average and your last battles. It is in CysUI Home too.",
        "The number of battles left comes from your last " .. AVERAGE_OF .. " full battles, so it needs one battle played to the end.",
    })
end)

    end,
})
