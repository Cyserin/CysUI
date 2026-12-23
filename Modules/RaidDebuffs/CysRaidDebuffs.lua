--------------------------------------------------------------------------------
-- Cys's Raid Debuffs (WoW Forever) - the raid debuffs on your target, from anyone
--
-- A small strip of spell icons beside the target frame: Sunder Armor, Faerie Fire, the Warlock curses,
-- Judgements, the spell vulnerabilities, Demoralizing Shout, Thunder Clap, Hunter's Mark and the like, whoever
-- cast them. An icon only shows while its debuff is up, with stacks and the time left.
--
-- WoW Forever locks other units' auras for addons in combat, so nothing here reads them: the strip is one of the
-- game's own aura containers, told which spells to show (any caster). The game fills it itself, in combat too.
-- The same spell list feeds the small raid-debuff row on Cys's nameplates (CUI.RaidDebuffs.AllIDs).
--------------------------------------------------------------------------------
local CUI = CysUI
local R = {}
CUI.RaidDebuffs = R

-- every rank of each raid debuff (Classic spell IDs)
R.LIST = {
    { name = "Sunder Armor",          ids = { 7386, 7405, 8380, 11596, 11597 } },
    { name = "Expose Armor",          ids = { 8647, 8649, 8650, 11197, 11198 } },
    { name = "Faerie Fire",           ids = { 770, 778, 9749, 9907, 16857, 17390, 17391, 17392 } },
    { name = "Curse of Recklessness", ids = { 704, 7658, 7659, 11717 } },
    { name = "Curse of the Elements", ids = { 1490, 11721, 11722 } },
    { name = "Curse of Shadow",       ids = { 17862, 17937 } },
    { name = "Shadow Vulnerability",  ids = { 17794, 17797, 17798, 17799, 17800 } },
    { name = "Shadow Weaving",        ids = { 15258 } },
    { name = "Winter's Chill",        ids = { 12579 } },
    { name = "Fire Vulnerability",    ids = { 22959 } },
    { name = "Judgements", max = 3,   ids = { 20185, 20344, 20345, 20346, 20186, 20354, 20355,
                                              21183, 20188, 20300, 20301, 20302, 20303 } },
    { name = "Demoralizing Shout",    ids = { 1160, 6190, 11554, 11555, 11556 } },
    { name = "Demoralizing Roar",     ids = { 99, 1735, 9490, 9747, 9898 } },
    { name = "Thunder Clap",          ids = { 6343, 8198, 8204, 8205, 11580, 11581 } },
    { name = "Hunter's Mark",         ids = { 1130, 14323, 14324, 14325 } },
    { name = "Scorpid Sting",         ids = { 3043, 14275, 14276, 14277 } },
    { name = "Stormstrike",           ids = { 17364 } },
    { name = "Insect Swarm",          ids = { 5570, 24974, 24975, 24976, 24977 } },
    { name = "Spell Vulnerability",   ids = { 23605 } }, -- Nightfall
}

-- Which of these show big, whoever cast them, on nameplates, the target frame and boss frames (Nameplates page).
-- "big" = with your own debuffs, "small" = in the small row, "off" = only when it is yours.
R.BIG = {
    { key = "armor",  label = "Sunder Armor, Expose Armor", names = { "Sunder Armor", "Expose Armor" } },
    { key = "faerie", label = "Faerie Fire", names = { "Faerie Fire" } },
    { key = "attack", label = "Demo Shout / Roar, Thunder Clap", names = { "Demoralizing Shout", "Demoralizing Roar", "Thunder Clap" } },
    { key = "curse",  label = "Warlock curses", names = { "Curse of Recklessness", "Curse of the Elements", "Curse of Shadow" } },
    { key = "judge",  label = "Judgements", names = { "Judgements" } },
    { key = "spell",  label = "Spell damage debuffs", names = { "Shadow Vulnerability", "Shadow Weaving", "Winter's Chill",
        "Fire Vulnerability", "Stormstrike", "Spell Vulnerability" } },
    { key = "other",  label = "Hunter's Mark, stings, Insect Swarm", names = { "Hunter's Mark", "Scorpid Sting", "Insect Swarm" } },
}
function R.Share(key)
    local big = CysUIDB and CysUIDB.raiddebuffs and CysUIDB.raiddebuffs.big
    if big and big[key] then return big[key] end
    local _, class = UnitClass("player")
    return key == "armor" and class == "WARRIOR" and "big" or "small"
end
function R.SetShare(key, v)
    CysUIDB.raiddebuffs = CysUIDB.raiddebuffs or {}
    CysUIDB.raiddebuffs.big = CysUIDB.raiddebuffs.big or {}
    CysUIDB.raiddebuffs.big[key] = v
end
-- the big ones in a fixed order ({ key, ids, max }), then two id sets: the small row's and the switched off ones
function R.Sets()
    local byName, big, small, off = {}, {}, {}, {}
    for _, c in ipairs(R.LIST) do byName[c.name] = c end
    for _, g in ipairs(R.BIG) do
        local mode = R.Share(g.key)
        for _, name in ipairs(g.names) do
            local c = byName[name]
            if mode == "big" then big[#big + 1] = { key = g.key, ids = c.ids, max = c.max or 1 }
            else for _, id in ipairs(c.ids) do (mode == "off" and off or small)[id] = true end end
        end
    end
    return big, small, off
end

local allIDs
function R.AllIDs()
    if not allIDs then
        allIDs = {}
        for _, c in ipairs(R.LIST) do for _, id in ipairs(c.ids) do allIDs[id] = true end end
    end
    return allIDs
end

CUI:RegisterModule({
    key = "raiddebuffs", name = "Raid Debuffs",
    desc = "WoW Forever: raid debuffs on your target from anyone (Sunder Armor, Faerie Fire, curses, Judgements, vulnerabilities...) as spell icons beside the target frame, only while they are up. Works in combat.",
    open = function() CUI:OpenConfig("Raid Debuffs") end,
    body = function()
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

CysUIDB.raiddebuffs = CysUIDB.raiddebuffs or {}
local db = CysUIDB.raiddebuffs
local DEFAULTS = { show = "group", attach = true, size = 24, perRow = 7, timer = true }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end

local MOVER = "raiddebuffs"
local holder = CreateFrame("Frame", "CysRaidDebuffsMover", UIParent)
holder:SetSize(7 * 26, 2 * 26)
holder:SetPoint("CENTER", UIParent, "CENTER", 380, -150)
CUI:RegisterMovable(holder, MOVER, "Raid Debuffs", { point = "CENTER", x = 380, y = -150 })

local strip = CreateFrame("Frame", "CysRaidDebuffs", UIParent)
strip:SetFrameStrata("MEDIUM")
strip:Hide()
local box

local function Place()
    if InCombatLockdown() then R.placePending = true return end
    R.placePending = nil
    strip:ClearAllPoints()
    local tf = _G.CysUITargetFrame
    if db.attach and tf then
        strip:SetPoint("TOPLEFT", tf, "TOPRIGHT", 6, 0)
    else
        strip:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    end
end

local function Build()
    if box then
        pcall(box.SetEnabled, box, false)
        box:Hide()
        box = nil
    end
    local size, per = db.size, db.perRow
    local lineGap = db.timer and 12 or 2
    local w, h = per * (size + 2), 2 * size + lineGap + (db.timer and 12 or 0)
    holder:SetSize(w, h)
    strip:SetSize(w, h)
    box = CysUICompat.AuraContainer(strip, "target", {
        point = { "TOPLEFT", strip, "TOPLEFT", 0, 0 }, anchor = "TOPLEFT",
        size = size, gap = 2, lineGap = lineGap, lineWidth = w,
        timerText = db.timer and "below" or nil,
        groups = { { key = "raid", filter = "HARMFUL", max = per * 2, cand = { includeSpellIDs = R.AllIDs() } } },
    })
    if not box then
        CUI:Print("|cFFFF9F43Raid Debuffs: this client has no aura containers, so the strip is idle.|r")
    end
end

local function WantShown()
    if not box or not UnitExists("target") then return false end
    -- Cys's target frame already lists them in the small row under your own debuffs
    local UF = CUI.UnitFrames
    if db.attach and UF and UF.DebuffsUnder and UF.DebuffsUnder() then return false end
    if db.show == "raid" and not IsInRaid() then return false end
    if db.show == "group" and not IsInGroup() then return false end
    local ok, attack = pcall(UnitCanAttack, "player", "target")
    if not ok or Secret(attack) then return true end -- locked: show (an empty strip draws nothing)
    return attack and true or false
end

function R.Refresh()
    local show = WantShown()
    strip:SetShown(show)
    if show then CysUICompat.AuraContainerUnit(box, "target") end
end

function R.Rebuild()
    Build()
    Place()
    R.Refresh()
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED" }) do
    ev:RegisterEvent(e)
end
local built
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" and not built then
        built = true
        R.Rebuild()
        C_Timer.After(1, Place) -- after the unit frames have their spot
        return
    end
    if event == "PLAYER_REGEN_ENABLED" and R.placePending then Place() end
    R.Refresh()
end)

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Raid Debuffs", function(page)
    local width = 480
    W.Header(page, "Raid Debuffs", width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 11, T.text)
    intro:SetPoint("TOPLEFT", 4, -38)
    intro:SetWidth(width)
    intro:SetJustifyH("LEFT")
    intro:SetSpacing(3)
    intro:SetText("Raid debuffs on your target from anyone in your group, as spell icons with stacks and time left. "
        .. "An icon only shows while that debuff is up. The game fills the icons itself, so it keeps working in combat.")
    local y = -86

    local lab = W.Text(page, 12, T.accent)
    lab:SetPoint("TOPLEFT", 24, y)
    lab:SetText("Show the strip")
    local dd = W.Dropdown(page, 230, { { "group", "In a party or raid" }, { "raid", "Only in a raid" }, { "always", "Always" } },
        function() return db.show end, function(v) db.show = v; R.Refresh() end)
    dd:SetPoint("TOPLEFT", 24, y - 18)
    dd:Refresh()
    y = y - 56

    local function Check(label, key)
        local cb = W.Checkbox(page, label, function() return db[key] end,
            function(on) db[key] = on and true or false; R.Rebuild() end)
        cb:SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Check("Sit beside the target frame", "attach")
    Check("Show the time left under each icon", "timer")
    local hint = W.Text(page, 11, T.desc)
    hint:SetPoint("TOPLEFT", 28, y + 2)
    hint:SetWidth(width - 28)
    hint:SetJustifyH("LEFT")
    hint:SetSpacing(3)
    hint:SetText("With Target debuffs set to under the frame (Unit Frames), these icons already sit in the small row there and this strip stays hidden. Untick Sit beside the target frame to place the strip yourself in Layout mode.")
    y = y - 54

    local s1 = W.Stepper(page, "Icon size", function() return db.size end,
        function(v) db.size = v; R.Rebuild() end, 16, 40, 2, " px")
    s1:SetPoint("TOPLEFT", 4, y)
    y = y - 30
    local s2 = W.Stepper(page, "Icons per row", function() return db.perRow end,
        function(v) db.perRow = v; R.Rebuild() end, 4, 12, 1)
    s2:SetPoint("TOPLEFT", 4, y)
    y = y - 40

    local head = W.Text(page, 12, T.accent)
    head:SetPoint("TOPLEFT", 4, y)
    head:SetText("Tracked debuffs")
    y = y - 20
    local names = {}
    for _, c in ipairs(R.LIST) do names[#names + 1] = c.name end
    local list = W.Text(page, 11, T.text)
    list:SetPoint("TOPLEFT", 4, y)
    list:SetWidth(width)
    list:SetJustifyH("LEFT")
    list:SetSpacing(3)
    list:SetText(table.concat(names, "  |cFFFFD100•|r  "))
    page.contentHeight = -y + 80
end)
    end,
})
