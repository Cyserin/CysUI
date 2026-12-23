--------------------------------------------------------------------------------
-- Cys's UI - Boss frames and the co-tank frame
--
--   * up to five boss frames: name, raid mark, percent, who the boss is hitting, your own debuffs beside it and its cast
--     under it (colored by your interrupt). The bar takes the threat color of the nameplates; gold edge = your target.
--   * one frame for the other tank of your group: health, what he is missing, a blue line while something is on him and
--     his debuffs big beside him, so you see when it is time to taunt. Only for tanks by default.
--
-- The frames are secure unit buttons from UnitFrames.lua in the clean look (FrameLook.lua). Who the co-tank is can only
-- change out of combat; the game shows and hides the boss frames by itself.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Plain = Compat.Plain

local BF = { bosses = {} }
CUI.BossFrames = BF

local COUNT = 5
local BOSS_W, BOSS_H, CAST_H, GAP = 206, 38, 14, 8
local TANK_W, TANK_H = 206, 40

local DEFAULTS = { bosses = true, cast = true, debuffs = true, debuffSize = 26, cotank = "tank", tankDebuffs = true, tankSize = 30, dock = true }
local function DB()
    CysUIDB.bossframes = CysUIDB.bossframes or {}
    local db = CysUIDB.bossframes
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    return db
end

local waiting = {}
local waiter = CreateFrame("Frame")
waiter:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local list = waiting
    waiting = {}
    for fn in pairs(list) do fn() end
end)
local function AfterCombat(fn) waiting[fn] = true; waiter:RegisterEvent("PLAYER_REGEN_ENABLED") end

--------------------------------------------------------------------------------
-- Bosses
--------------------------------------------------------------------------------
local function BossH(total) return math.max(20, math.floor((total + GAP) / COUNT) - GAP - CAST_H - 3) end

local function PlaceBosses()
    if not BF.anchor then return end
    if InCombatLockdown() then AfterCombat(PlaceBosses) return end
    local w, h = BF.anchor:GetWidth(), BossH(BF.anchor:GetHeight())
    for i, f in ipairs(BF.bosses) do
        f:SetSize(w, h)
        f:ClearAllPoints()
        f:SetPoint("TOPRIGHT", BF.anchor, "TOPRIGHT", 0, -(i - 1) * (h + 3 + CAST_H + GAP))
    end
end

-- your debuffs on the boss, left of its frame (the first of your list sits closest)
local function BossDebuffs(f)
    if f.cysBossAuras then
        pcall(f.cysBossAuras.SetEnabled, f.cysBossAuras, false)
        f.cysBossAuras:Hide()
        f.cysBossAuras = nil
    end
    local db = DB()
    if not db.debuffs then return end
    local groups, listed = {}, {}
    for i, d in ipairs(CUI.UnitFrames.MyDebuffs()) do
        local ids = {}
        for _, id in ipairs(d.ids) do ids[id] = true; listed[id] = true end
        groups[#groups + 1] = { key = "set" .. i, filter = d.any and "HARMFUL" or "HARMFUL|PLAYER", max = d.max or 1, cand = { includeSpellIDs = ids }, sameLine = true }
    end
    groups[#groups + 1] = { key = "mine", filter = "HARMFUL|PLAYER", max = #groups > 0 and 2 or 4, cand = { excludeSpellIDs = listed }, sameLine = true }
    f.cysBossAuras = Compat.AuraContainer(f, f.unit, {
        point = { "TOPRIGHT", f, "TOPLEFT", -5, -math.max(0, (BOSS_H - db.debuffSize) / 2) }, anchor = "TOPRIGHT", growH = "LEFT",
        size = db.debuffSize, gap = 3, lineWidth = 400, timerText = "bottom", lowTime = true, countInside = true, noMouse = true, groups = groups,
    })
end

function BF.RebuildAuras() for _, f in ipairs(BF.bosses) do BossDebuffs(f) end end

local function BuildBosses()
    local UF, BL = CUI.UnitFrames, CUI.BigLook
    local db = DB()
    local total = COUNT * (BOSS_H + 3 + CAST_H + GAP) - GAP
    local anchor = CreateFrame("Frame", "CysUIBossAnchor", UIParent)
    anchor:SetSize(BOSS_W, total)
    BF.anchor = anchor
    for i = 1, COUNT do
        local unit = "boss" .. i
        local f = UF.CreateUnitFrame({ unit = unit, name = "CysUIBossFrame" .. i, w = BOSS_W, h = BOSS_H })
        BL.Dress(f, "boss")
        for _, e in ipairs({ "UNIT_TARGET", "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }) do pcall(f.RegisterUnitEvent, f, e, unit) end
        pcall(f.RegisterEvent, f, "INSTANCE_ENCOUNTER_ENGAGE_UNIT")
        f:HookScript("OnEvent", function(self, e)
            if e == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" and self.cysBossAuras then Compat.AuraContainerUnit(self.cysBossAuras) end
        end)
        RegisterUnitWatch(f)
        UF.frames[unit] = f
        BF.bosses[i] = f
        BossDebuffs(f)
        if db.cast and CUI.CastBar then CUI.CastBar.Attach(unit, unit, f, CAST_H) end
    end
    -- a little left of the right edge: the quest tracker lives there
    CUI:RegisterMovable(anchor, "boss", "Boss Frames", { point = "RIGHT", x = -270, y = 60, resizable = true,
        minW = 120, maxW = 400, minH = 180, maxH = 600, onResize = PlaceBosses })
    PlaceBosses()
    UF.HideBlizzard("boss")
end

--------------------------------------------------------------------------------
-- Co-tank
--------------------------------------------------------------------------------
-- under the target of target while that is docked to the target frame, else beside the target frame
function BF.Dock()
    local f, m = BF.cotank, CUI.movers and CUI.movers.cotank
    if not (f and m and m.mover) then return end
    if InCombatLockdown() then AfterCombat(BF.Dock) return end
    local UF = CUI.UnitFrames
    local t, tot = UF.frames.target, UF.frames.targettarget
    f:ClearAllPoints()
    if DB().dock and t then
        local drop = tot and tot.cysDocked and UF.DebuffsUnder() and (Plain(tot:GetHeight()) or 30) + (t.cysBig and 14 or 34) or 0
        f:SetPoint("TOPLEFT", t, "TOPRIGHT", 6, -drop)
        m.mover:ClearAllPoints()
        m.mover:SetPoint("CENTER", f, "CENTER", 0, 0)
        f.cysDocked = true
    else
        if f.cysDocked then m.mover:ClearAllPoints() end -- it sat on the frame: two frames can't hang off each other
        f:SetPoint("CENTER", m.mover, "CENTER", 0, 0)
        if f.cysDocked then f.cysDocked = nil; CUI:ApplyLayout("cotank") end
    end
end

local function TankDebuffs(f)
    if f.cysTankAuras then
        pcall(f.cysTankAuras.SetEnabled, f.cysTankAuras, false)
        f.cysTankAuras:Hide()
        f.cysTankAuras = nil
    end
    local db = DB()
    if not db.tankDebuffs then return end
    f.cysTankAuras = Compat.AuraContainer(f, f.unit ~= "none" and f.unit or nil, {
        point = { "TOPLEFT", f, "TOPRIGHT", 5, -math.max(0, (TANK_H - db.tankSize) / 2) }, anchor = "TOPLEFT",
        size = db.tankSize, gap = 3, lineWidth = 400, timerText = "bottom", lowTime = true, countInside = true, noMouse = true,
        groups = { { key = "all", filter = "HARMFUL", max = 4 } },
    })
end

local function Wanted()
    local mode = DB().cotank
    if mode == "off" or not IsInGroup() then return nil end
    local NP = CUI.Nameplates
    if mode == "tank" and not (NP and NP.autoRole == "tank") then return nil end
    return NP and NP.Tanks and NP.Tanks()[1] or nil
end

-- point the frame at the other tank; secure, so out of combat only
function BF.RefreshTank()
    local f = BF.cotank
    if not f or f.cysFake then return end
    local unit = Wanted() or "none"
    if f.unit == unit then return end
    if InCombatLockdown() then AfterCombat(BF.RefreshTank) return end
    f.unit = unit
    f:SetAttribute("unit", unit)
    f.cysGone, f.cysBigKey = nil, nil
    for _, e in ipairs(CUI.UnitFrames.UNIT_EVENTS) do
        if e ~= "UNIT_AURA" and e ~= "UNIT_TARGET" then
            pcall(f.UnregisterEvent, f, e)
            if unit ~= "none" then pcall(f.RegisterUnitEvent, f, e, unit) end
        end
    end
    pcall(f.UnregisterEvent, f, "UNIT_THREAT_SITUATION_UPDATE")
    if unit ~= "none" then
        pcall(f.RegisterUnitEvent, f, "UNIT_THREAT_SITUATION_UPDATE", unit)
        if f.cysTankAuras then Compat.AuraContainerUnit(f.cysTankAuras, unit) end
        RegisterUnitWatch(f)
        CUI.UnitFrames:Update(f)
    else
        pcall(UnregisterUnitWatch, f)
        f:Hide()
    end
end

local function BuildTank()
    local UF, BL = CUI.UnitFrames, CUI.BigLook
    local f = UF.CreateUnitFrame({ unit = "none", name = "CysUICoTankFrame", w = TANK_W, h = TANK_H })
    BL.Dress(f, "cotank")
    CUI.GroupLook.SetRole(f, "TANK")
    BL.Layout(f)
    f:Hide()
    BF.cotank = f
    UF.frames.cotank = f
    TankDebuffs(f)
    CUI:RegisterMovable(f, "cotank", "Co-tank", { point = "CENTER", x = 462, y = -214, resizable = true, minW = 100, maxW = 400, minH = 20, maxH = 80 })
    hooksecurefunc(CUI, "ApplyLayout", function(_, key) if key == "cotank" and f.cysDocked then BF.Dock() end end)
    BF.Dock()
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end
    -- a moment later: the list of tanks and your own role settle first
    ev:SetScript("OnEvent", function() C_Timer.After(0.3, BF.RefreshTank) end)
    C_Timer.NewTicker(3, BF.RefreshTank) -- your own role can change with a talent or stance switch
end

--------------------------------------------------------------------------------
-- Preview
--------------------------------------------------------------------------------
local RED, GREEN, BLUE, ORANGE = { 0.9, 0.2, 0.2 }, { 0.3, 0.85, 0.4 }, { 0.25, 0.55, 1 }, { 1, 0.5, 0 }
local FAKE = {
    { name = "Golemagg", pct = 0.72, color = GREEN, who = "on you", target = true, mark = 8 },
    { name = "Core Rager", pct = 0.88, color = BLUE, who = "Bulwark", mark = 7 },
    { name = "Core Rager", pct = 0.54, color = ORANGE, who = "Emberlyn" },
}
local FAKE_DPS = { RED, RED, ORANGE }
function BF.Test(on)
    if InCombatLockdown() then CUI:Print("The preview waits until you leave combat.") return end
    if on == nil then on = not BF.preview end
    BF.preview = on
    local BL = CUI.BigLook
    local NP = CUI.Nameplates
    local tank = NP and NP.autoRole == "tank"
    for i, f in ipairs(BF.bosses) do
        local d = FAKE[i]
        if on then
            pcall(UnregisterUnitWatch, f)
            f:SetShown(d ~= nil)
            if d then
                BL.Fake(f, { name = d.name, pct = d.pct, color = tank and d.color or FAKE_DPS[i], who = (not tank and i == 3) and "on you" or (not tank and i == 1) and "Bulwark" or d.who, target = d.target, mark = d.mark })
            end
        else
            BL.FakeOff(f)
            f:Hide()
            RegisterUnitWatch(f)
            if UnitExists(f.unit) then CUI.UnitFrames:Update(f) end
        end
    end
    local f = BF.cotank
    if f then
        if on then
            pcall(UnregisterUnitWatch, f)
            f:Show()
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS.WARRIOR or { r = 0.78, g = 0.61, b = 0.43 }
            BL.Fake(f, { name = "Bulwark", pct = 0.84, color = { c.r, c.g, c.b }, missing = "-1.1K", strip = BL.BLUE })
        else
            BL.FakeOff(f)
            f:Hide()
            f.unit = ""
            BF.RefreshTank()
        end
    end
    CUI:Print("Boss and co-tank preview " .. (on and "ON - press Preview again to turn it off" or "off"))
end
do -- a real fight ends the preview before the frames are locked
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_REGEN_DISABLED")
    ev:SetScript("OnEvent", function() if BF.preview and not InCombatLockdown() then BF.Test(false) end end)
end

function BF.Enable()
    if InCombatLockdown() then CUI:Print("|cFFFF9F43Boss frames: can't start in combat. Reload out of combat.|r") return end
    local db = DB()
    if db.bosses then BuildBosses() end
    if db.cotank ~= "off" then BuildTank() end
    CUI.BigLook.Start()
end

CUI:RegisterModule({
    key = "bossframes",
    name = "Boss & Co-tank Frames",
    addon = "CysUI",
    desc = "A frame for every boss of the fight with its threat color, cast and your debuffs, and one for the other tank with his debuffs.",
    onEnable = BF.Enable,
    open = function() CUI:OpenConfig("Boss & Co-tank") end,
})

CUI:RegisterPage("Boss & Co-tank", function(page)
    local db = DB()
    local width = 480
    local y = -34
    local function Check(label, key, live)
        W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on and true or false; if live then live() end end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function BossAuras() for _, f in ipairs(BF.bosses) do BossDebuffs(f) end end
    local function TankAuras() if BF.cotank then TankDebuffs(BF.cotank) end end

    W.Header(page, "Boss frames", width):SetPoint("TOPLEFT", 0, -4)
    Check("Show a frame for every boss (reload)", "bosses")
    Check("Its cast bar under the frame (reload)", "cast")
    Check("Your debuffs beside it", "debuffs", BossAuras)
    W.Stepper(page, "Debuff icon size", function() return db.debuffSize end, function(v) db.debuffSize = v; BossAuras() end, 16, 40, 2, " px"):SetPoint("TOPLEFT", 4, y - 4)
    y = y - 48

    W.Header(page, "Co-tank frame", width):SetPoint("TOPLEFT", 0, y)
    y = y - 30
    W.Dropdown(page, 340, { { "tank", "when I am a tank" }, { "always", "always, for every role" }, { "off", "never (reload)" } },
        function() return db.cotank end, function(v)
            db.cotank = v
            if v ~= "off" and not BF.cotank then CUI:Print("Type /reload to bring the co-tank frame back.") end
            BF.RefreshTank()
        end, "Show it: "):SetPoint("TOPLEFT", 4, y)
    y = y - 34
    Check("Sit beside the target frame (off: place it in layout mode)", "dock", function() BF.Dock() end)
    Check("His debuffs beside him, with stacks and time", "tankDebuffs", TankAuras)
    W.Stepper(page, "His debuff icon size", function() return db.tankSize end, function(v) db.tankSize = v; TankAuras() end, 16, 44, 2, " px"):SetPoint("TOPLEFT", 4, y - 4)
    y = y - 40

    local test = W.Button(page, 240, 22, "Preview (on / off)")
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", function() BF.Test() end)
    y = y - 48

    W.Notes(page, 4, y, width, "", {
        { "Boss colors", "the same as your nameplates (Threat coloring on the Nameplates page). Tank: green = on you, yellow = losing it, blue = on your co-tank, orange = loose. Damage and healers: orange = on you." },
        { "Second line", "who the boss is hitting right now." },
        { "Co-tank", "the first other player in your group with the Tank role or raid main tank. The blue line on top means something is on him. If the tanks change mid-fight, the frame follows after it." },
        "Both can be moved and resized in layout mode (/cui layout).",
        "Blizzard's boss frames are hidden while these are on.",
    })
end)
