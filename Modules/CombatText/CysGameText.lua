--------------------------------------------------------------------------------
-- Cys's UI - Game Combat Text (WoW Forever)
--
-- Restyles the game's own floating numbers over enemies (the ones Blizzard draws in the world):
--   * the Cys font instead of the default damage font (read by the game at login: needs a full restart / relog)
--   * a size setting (WorldTextScale)
--   * numbers fan out to the sides instead of stacking on the nameplate (if this client has that setting)
--   * which numbers show: pet damage, damage over time, heals
--
-- On WoW Forever addons can't read the combat log, so these numbers stay the game's: it is the only place that
-- knows which hits were yours, on every mob you hit. Colors and wording ("161 (Block)") come from the game itself.
--------------------------------------------------------------------------------
-- /cysgametext: what the game calls each setting here and what it is set to. Lives outside the module so it
-- answers even when the module didn't start (switched off, not WoW Forever, or a load error).
SLASH_CYSGAMETEXT1 = "/cysgametext"
SlashCmdList.CYSGAMETEXT = function()
    local function Get(name)
        local ok, v
        if C_CVar and C_CVar.GetCVar then ok, v = pcall(C_CVar.GetCVar, name) end
        if (not ok or v == nil) and GetCVar then ok, v = pcall(GetCVar, name) end
        if ok then return v end
    end
    local tag = "|cffd9a521Game Combat Text|r "
    local def = CysUI.modules and CysUI.modules.gametext
    print(tag .. "module running: " .. tostring(def and def.ran or false))
    for _, n in ipairs({ "WorldTextScale", "floatingCombatTextCombatDamage", "floatingCombatTextDodgeParryMiss",
        "floatingCombatTextCombatDamageDirectionalScale", "floatingCombatTextPetMeleeDamage", "floatingCombatTextCombatHealing" }) do
        local v1, v2 = Get(n), Get(n .. "_v2")
        print(tag .. n .. ": " .. (v1 ~= nil and tostring(v1) or "-") .. "   _v2: " .. (v2 ~= nil and tostring(v2) or "-"))
    end
end

CysUI:RegisterModule({
    key = "gametext", name = "Game Combat Text",
    desc = "WoW Forever: restyles the game's own floating damage numbers over enemies - the Cys font, a smaller size, and an optional spread. Pick which numbers show (pet, damage over time, heals).",
    open = function() CysUI:OpenConfig("Game Combat Text") end,
    body = function()
local CUI = CysUI
local W = CUI.W

CysUIDB.gameText = CysUIDB.gameText or {}
local db = CysUIDB.gameText
local DEFAULTS = { font = true, scale = 80, spreadPct = 0, damage = false, misses = false, pets = false, dots = false, heals = false }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
-- 4 Dec: numbers live on the player and target frames only (Frame Combat Text), so the game's floating numbers
-- over mobs / nameplates start off. Done once; ticking them back on below still works.
if not db.worldOffV then
    db.damage, db.misses, db.pets, db.dots, db.heals = false, false, false, false, false
    db.worldOffV = 1
end
db.spread = nil -- old on/off switch: full spread threw crits all around the mob, so everyone starts back at 0
db.backup = db.backup or {} -- the game's own values, from before we changed anything

-- Newer game clients (WoW Forever among them) renamed some of these settings with a "_v2" ending and dropped
-- the old names, so every setting is looked up under both and the one the game knows is used.
local function Get(name)
    local ok, v
    if C_CVar and C_CVar.GetCVar then ok, v = pcall(C_CVar.GetCVar, name) end
    if (not ok or v == nil) and GetCVar then ok, v = pcall(GetCVar, name) end
    if ok then return v end
end
local function Put(name, value)
    if C_CVar and C_CVar.SetCVar then
        local ok = pcall(C_CVar.SetCVar, name, value)
        if ok then return end
    end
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
local function Has(name) return Real(name) ~= nil end

-- set a game setting, keeping its old value the first time so it can be put back
local function Set(name, value)
    local cv = Real(name)
    if not cv then return false end
    if db.backup[name] == nil then db.backup[name] = Get(cv) end
    Put(cv, tostring(value))
    return true
end

local function Restore(name)
    local cv = Real(name)
    if db.backup[name] ~= nil and cv then Put(cv, db.backup[name]) end
    db.backup[name] = nil
end

local SPREAD_SCALE, SPREAD_OFFSET = "floatingCombatTextCombatDamageDirectionalScale", "floatingCombatTextCombatDamageDirectionalOffset"
local SHOW = {
    damage = { "floatingCombatTextCombatDamage" },
    misses = { "floatingCombatTextDodgeParryMiss" },
    pets  = { "floatingCombatTextPetMeleeDamage", "floatingCombatTextPetSpellDamage" },
    dots  = { "floatingCombatTextCombatLogPeriodicSpells" },
    heals = { "floatingCombatTextCombatHealing" },
}

local function Apply()
    Set("WorldTextScale", string.format("%.2f", (db.scale or 100) / 100))
    -- 0 = numbers rise straight up (the classic look); higher = they fly out in arcs around the mob
    local pct = db.spreadPct or 0
    Set(SPREAD_SCALE, string.format("%.2f", pct / 100))
    if pct == 0 then Restore(SPREAD_OFFSET) else Set(SPREAD_OFFSET, "10") end
    for key, list in pairs(SHOW) do
        for _, name in ipairs(list) do Set(name, db[key] and "1" or "0") end
    end
end

-- The font: the game reads DAMAGE_TEXT_FONT once, when the world first loads, so it is set right here while the
-- addon loads. Only when the UI font is a real font file ("Game default" leaves the game's damage font alone).
local function FontFile()
    if not db.font then return nil end
    local key = CysUIDB.font or "cys"
    if key == "game" then return nil end
    local file = CysUICompat.Font()
    if file == STANDARD_TEXT_FONT then return nil end -- the Cys font didn't load
    return file
end
local fontFile = FontFile()
-- _G on purpose: in measuring mode (/cui cpu) module code runs in its own environment, and a plain
-- assignment would land there instead of where the game reads it
if fontFile then _G.DAMAGE_TEXT_FONT = fontFile end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function() pcall(Apply) end)

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Game Combat Text", function(page)
    local width = 480
    W.Header(page, "Game Combat Text", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local function Check(label, key, after)
        W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on; if after then after() end end)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function ApplyNow() pcall(Apply) end

    Check("Use the Cys font (takes effect after you restart the game)", "font")
    W.Stepper(page, "Size (% of the game's)", function() return db.scale end,
        function(v) db.scale = v; ApplyNow() end, 50, 150, 5, "%"):SetPoint("TOPLEFT", 4, y)
    y = y - 30
    if Has(SPREAD_SCALE) then
        W.Stepper(page, "Spread (0 = straight up)", function() return db.spreadPct or 0 end,
            function(v) db.spreadPct = v; ApplyNow() end, 0, 100, 10, "%"):SetPoint("TOPLEFT", 4, y)
        y = y - 30
    end
    y = y - 6
    W.Header(page, "Which numbers show", width):SetPoint("TOPLEFT", 0, y); y = y - 26
    Check("My damage", "damage", ApplyNow)
    Check("Miss, Dodge, Parry and the like over the mob", "misses", ApplyNow)
    Check("My pet's damage", "pets", ApplyNow)
    Check("Damage over time ticks", "dots", ApplyNow)
    Check("Heals", "heals", ApplyNow)
    y = y - 10

    local reset = W.Button(page, 190, 24, "Put the game's settings back")
    reset:SetPoint("TOPLEFT", 4, y)
    reset:SetScript("OnClick", function()
        for name in pairs(db.backup) do Restore(name) end
        db.font, db.spreadPct, db.scale, db.pets, db.dots, db.heals = false, 0, 100, true, true, true
        db.damage, db.misses = true, true
        print("|cffd9a521Cys's UI|r: the game's combat text settings are back. Restart the game for the old font.")
    end)
    y = y - 40

    W.Notes(page, 4, y, width, "", {
        { "What this is", "the game's own floating numbers over the mobs you hit. On WoW Forever only the game knows which hits were yours, so these stay the game's and get the Cys look." },
        { "Font", "the game picks up its damage font once at login, so a /reload is not enough: log out fully (or restart the game) after turning it on or off." },
        { "Can't change", "the colors and the wording, like '161 (Block)'. Those are drawn by the game itself." },
        { "Spread", (Has(SPREAD_SCALE) and "0 keeps numbers rising straight up. Above 0 the game throws them out in arcs around the mob (crits furthest), so keep it low if it gets busy."
            or "this game client doesn't have the setting for it, so the option is hidden.") },
    })
    page.contentHeight = -y + 170
end, function() end)

    end,
})
