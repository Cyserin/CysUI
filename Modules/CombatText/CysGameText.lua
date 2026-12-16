--------------------------------------------------------------------------------
-- Cys's Combat Text (WoW Forever), 2 of 3: the game's own floating numbers
--
-- The numbers Blizzard draws in the world, over the enemies. Only game settings here: off, the ones you pick, or
-- left alone. Picked ones can have the Cys font (read by the game at login: needs a full restart), a size, and a
-- spread to the sides. Colors and wording ("161 (Block)") come from the game itself.
--------------------------------------------------------------------------------
local CT = CysUI.CombatText
local Game = {}
CT.Game = Game

-- Newer game clients (WoW Forever among them) renamed some of these settings with a "_v2" ending and dropped
-- the old names, so every setting is looked up under both and the one the game knows is used.
local function Get(name)
    local ok, v
    if C_CVar and C_CVar.GetCVar then ok, v = pcall(C_CVar.GetCVar, name) end
    if (not ok or v == nil) and GetCVar then ok, v = pcall(GetCVar, name) end
    if ok then return v end
end
local function Put(name, value)
    if C_CVar and C_CVar.SetCVar and pcall(C_CVar.SetCVar, name, value) then return end
    if SetCVar then pcall(SetCVar, name, value) end
end
local real = {}
local function Real(name)
    if real[name] == nil then
        if Get(name .. "_v2") ~= nil then real[name] = name .. "_v2"
        elseif Get(name) ~= nil then real[name] = name
        else real[name] = false end
    end
    return real[name] or nil
end

-- set a game setting, keeping its old value the first time so it can be put back
local function Set(name, value)
    local cv = Real(name)
    if not cv then return end
    local backup = CysUIDB.gameText.backup
    if backup[name] == nil then backup[name] = Get(cv) end
    if Get(cv) ~= tostring(value) then Put(cv, tostring(value)) end
end

local SPREAD_SCALE, SPREAD_OFFSET = "floatingCombatTextCombatDamageDirectionalScale", "floatingCombatTextCombatDamageDirectionalOffset"
local SHOW = {
    damage = { "floatingCombatTextCombatDamage" },
    misses = { "floatingCombatTextDodgeParryMiss" },
    pets  = { "floatingCombatTextPetMeleeDamage", "floatingCombatTextPetSpellDamage" },
    dots  = { "floatingCombatTextCombatLogPeriodicSpells" },
    heals = { "floatingCombatTextCombatHealing" },
}
function Game.HasSpread() return Real(SPREAD_SCALE) ~= nil end

-- the game's settings as they were before we changed them
function Game.Restore()
    local gt, st = CysUIDB.gameText, CysUIDB.scrollText
    if type(gt) == "table" and type(gt.backup) == "table" then
        for name, value in pairs(gt.backup) do
            local cv = Real(name)
            if cv then Put(cv, value) end
        end
        gt.backup, gt.mine = {}, nil
    end
    if type(st) == "table" and st.blizzBackup ~= nil then
        Put("enableFloatingCombatText", st.blizzBackup)
        st.blizzBackup = nil
    end
end

local waiting = false -- game settings are only changed out of combat
function Game.Apply()
    if InCombatLockdown() then waiting = true return end
    waiting = false
    local s, gt, st = CT.s, CT.gt, CT.st
    if s.game ~= "game" then
        gt.mine = true
        Set("WorldTextScale", string.format("%.2f", (gt.scale or 100) / 100))
        -- 0 = numbers rise straight up (the classic look); higher = they fly out in arcs around the mob
        local pct = gt.spreadPct or 0
        Set(SPREAD_SCALE, string.format("%.2f", pct / 100))
        if pct > 0 then Set(SPREAD_OFFSET, "10")
        elseif gt.backup[SPREAD_OFFSET] ~= nil and Real(SPREAD_OFFSET) then
            Put(Real(SPREAD_OFFSET), gt.backup[SPREAD_OFFSET]); gt.backup[SPREAD_OFFSET] = nil
        end
        for key, list in pairs(SHOW) do
            for _, name in ipairs(list) do Set(name, s.game == "pick" and gt[key] and "1" or "0") end
        end
    end
    -- the game's floating text on your own character
    local own = "enableFloatingCombatText"
    if Get(own) == nil then return end
    if st.hideBlizz then
        if st.blizzBackup == nil then st.blizzBackup = Get(own) end
        Put(own, "0")
    elseif st.blizzBackup ~= nil then
        Put(own, st.blizzBackup)
        st.blizzBackup = nil
    end
end
function Game.AfterCombat() if waiting then pcall(Game.Apply) end end

-- The game reads DAMAGE_TEXT_FONT once, when the world first loads, so it is set while the addon loads. Only when the
-- UI font is a real font file ("Game default" leaves the game's damage font alone). _G on purpose: in measuring mode
-- (/cui cpu) module code runs in its own environment.
function Game.Font()
    if CT.s.game == "game" or not CT.gt.font or (CysUIDB.font or "cys") == "game" then return end
    local file = CysUICompat.Font()
    if file ~= STANDARD_TEXT_FONT then _G.DAMAGE_TEXT_FONT = file end
end

-- Combat Text switched off: the game's numbers come back, as the Modules page promises
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        local gt, st = CysUIDB.gameText, CysUIDB.scrollText
        if CysUI:IsModuleEnabled("combattext") or InCombatLockdown() then return end
        if (type(gt) == "table" and gt.mine) or (type(st) == "table" and st.blizzBackup ~= nil) then pcall(Game.Restore) end
    end)
end

-- /cysgametext: what the game calls each setting here and what it is set to
SLASH_CYSGAMETEXT1 = "/cysgametext"
SlashCmdList.CYSGAMETEXT = function()
    local tag = "|cffd9a521Combat Text|r "
    print(tag .. "module on: " .. tostring(CysUI:IsModuleEnabled("combattext")))
    for _, n in ipairs({ "enableFloatingCombatText", "WorldTextScale", "floatingCombatTextCombatDamage", "floatingCombatTextDodgeParryMiss",
        SPREAD_SCALE, "floatingCombatTextPetMeleeDamage", "floatingCombatTextCombatHealing" }) do
        local v1, v2 = Get(n), Get(n .. "_v2")
        print(tag .. n .. ": " .. (v1 ~= nil and tostring(v1) or "-") .. "   _v2: " .. (v2 ~= nil and tostring(v2) or "-"))
    end
end
