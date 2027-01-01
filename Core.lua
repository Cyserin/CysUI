--------------------------------------------------------------------------------
-- Cys's UI - core
--
-- The small hub the other Cys addons plug into:
--   * a module registry, so every addon shows up in /cui with an on/off switch
--   * saved settings (CysUIDB)
--   * client info (WoW Forever only) and /cui debug for compatibility checks
--   * shared widgets (Widgets.lua), the settings window (Config.lua), Vendor module
--
-- A module addon (bags, armory, rolls...) starts its main file with:
--
--   if CysUI then
--       CysUI:RegisterModule({ key = "bags", name = "Cys's Bags", addon = "CysBags",
--                              desc = "What it does", open = function() ... end })
--       if not CysUI:IsModuleEnabled("bags") then return end   -- switched off in /cui
--   end
--
-- and lists `## OptionalDeps: CysUI` in its .toc (so this addon loads first).
-- Without CysUI installed the module simply runs on its own.
--------------------------------------------------------------------------------
local ADDON = ...

CysUI = CysUI or {}
local CUI = CysUI
CUI.modules = CUI.modules or {}
CUI.order = CUI.order or {}
CUI.pages = CUI.pages or {}

local format = string.format

--------------------------------------------------------------------------------
-- Client detection
--------------------------------------------------------------------------------
local _, buildNumber, _, interface = GetBuildInfo()
interface = tonumber(interface) or 0
CUI.interface, CUI.build = interface, buildNumber
-- CysUI is WoW Forever only. isForever stays (always true) so any older check still reads right.
CUI.flavor, CUI.isForever = "WoW Forever", true

--------------------------------------------------------------------------------
-- AddOn API wrappers (these moved into C_AddOns on newer clients)
--------------------------------------------------------------------------------
local AddOns = C_AddOns
local GetMeta = (AddOns and AddOns.GetAddOnMetadata) or GetAddOnMetadata
local IsLoaded = (AddOns and AddOns.IsAddOnLoaded) or IsAddOnLoaded
local UpdateMemory = (AddOns and AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage
local GetMemory = (AddOns and AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage

function CUI:GetVersion(addon)
    return (GetMeta and GetMeta(addon, "Version")) or "?"
end

function CUI:IsAddonLoaded(addon)
    return IsLoaded and IsLoaded(addon) and true or false
end

function CUI:UpdateMemory()
    if UpdateMemory then UpdateMemory() end
end

function CUI:GetMemoryKB(addon)
    if not GetMemory then return nil end
    return GetMemory(addon)
end

function CUI:Print(msg)
    print("|cFFFFD100[Cys's UI]|r " .. msg)
end

--------------------------------------------------------------------------------
-- Click-to-copy links in chat: CUI:CopyLink(text) gives a chat link; clicking it opens a small box with the text
-- selected, ready for Ctrl+C (the game can't put text on the clipboard for an addon).
--------------------------------------------------------------------------------
CUI.ISSUES_URL = "https://github.com/Cyserin/CysUI/issues"
local copyTexts, copyBox = {}, nil
local function ShowCopyBox(text)
    if not copyBox then
        local f = CreateFrame("Frame", "CysUICopyBox", UIParent)
        f:SetSize(420, 74)
        f:SetPoint("CENTER", 0, 160)
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.06, 0.06, 0.07, 0.95)
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
                                { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
            local t = f:CreateTexture(nil, "BORDER")
            t:SetColorTexture(1, 0.82, 0, 0.6)
            t:SetPoint(side[1]); t:SetPoint(side[2])
            if side[3] then t:SetWidth(side[3]) else t:SetHeight(side[4]) end
        end
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 10, -8)
        title:SetText("Press Ctrl+C to copy, then Escape to close")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        close:SetScale(0.8)
        local eb = CreateFrame("EditBox", nil, f)
        eb:SetPoint("BOTTOMLEFT", 10, 12)
        eb:SetPoint("BOTTOMRIGHT", -10, 12)
        eb:SetHeight(24)
        eb:SetFontObject(ChatFontNormal)
        eb:SetAutoFocus(true)
        local ebg = eb:CreateTexture(nil, "BACKGROUND")
        ebg:SetPoint("TOPLEFT", -4, 0); ebg:SetPoint("BOTTOMRIGHT", 4, 0)
        ebg:SetColorTexture(0, 0, 0, 0.6)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        eb:SetScript("OnEnterPressed", function() f:Hide() end)
        -- typing can't change it: put the text back and select it again
        eb:SetScript("OnTextChanged", function(self, user)
            if user and f.text then self:SetText(f.text); self:HighlightText() end
        end)
        eb:SetScript("OnKeyUp", function(self, key)
            if IsControlKeyDown() and (key == "C" or key == "X") then
                CUI:Print("Copied. Paste it into your browser.")
                f:Hide()
            end
        end)
        f.eb = eb
        f:SetScript("OnShow", function() eb:SetFocus(); eb:HighlightText() end)
        f:SetScript("OnHide", function() eb:ClearFocus() end)
        tinsert(UISpecialFrames, "CysUICopyBox")
        copyBox = f
    end
    copyBox.text = text
    copyBox.eb:SetText(text)
    copyBox:Show()
    copyBox.eb:SetFocus()
    copyBox.eb:HighlightText()
end
CUI.ShowCopyBox = function(_, text) ShowCopyBox(text) end

function CUI:CopyLink(text, label)
    copyTexts[#copyTexts + 1] = text
    return string.format("|cFF4FC3F7|Haddon:CysUI:copy:%d|h[%s]|h|r", #copyTexts, label or text)
end

local function OnLinkClicked(link)
    if type(link) ~= "string" then return end
    local id = string.match(link, "^addon:CysUI:copy:(%d+)")
    if id and copyTexts[tonumber(id)] then ShowCopyBox(copyTexts[tonumber(id)]) end
end
-- newer clients send addon links through the "SetItemRef" event; older ones through SetItemRef itself
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("SetItemRef", function(_, link) OnLinkClicked(link) end, CUI)
end
if not (LinkUtil and LinkUtil.RegisterLinkHandler and LinkTypes and LinkTypes.AddOn) and SetItemRef then
    hooksecurefunc("SetItemRef", function(link) OnLinkClicked(link) end)
end

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------
local DEFAULTS = {
    borderColor = "gold", -- gold / brightgold / class / black / grey
    windowStyle = "clean", -- clean / soft ("Warm") / classic (panel colours; needs a /reload)
    font = "cys", -- cys / game / narrow (see CysUICompat.FONTS; Look > Skins tab; needs a /reload)
    modules = {}, -- [key] = false when switched off; missing = on
    vendor = { autoRepair = true, autoSell = false, showButton = true },
    tooltip = { itemCount = true, skin = true, qualityBorder = true, sellPrice = true, stackPrice = true, classColors = true, healthBar = true,
                targetLine = true, anchorCursor = false, cursorLift = 20, cursorShift = 160, scale = 100,
                showIDs = false, hideUnitInCombat = false },
    minimap = { zoneText = true, zoneSpot = "inside", coords = true, wheelZoom = true, mail = "topright" },
    unitframes = { rangeFade = true, targetRange = true, player = true, target = true, targettarget = true, pet = true, party = true,
                   classColors = true, healthText = "both", auraSize = 24,
                   partyDebuffs = true, partyDispel = true, partyDispelOnly = true },
    castbar = { player = true, target = true, icon = true, time = true },
    update = { enabled = true, notified = "0.0.0" },
    scale = { mode = "off", percent = 100, prompted = false },
    nameplates = { width = 112, height = 10, showLevel = true, healthText = true, classColors = true,
                   targetHighlight = true, myDebuffs = true, castBar = true, threat = "auto", debuffSize = 30 },
    chat = { skin = true, hideButtons = true, tabsSolid = true, classColors = true, timestamps = false, use24h = false, fontSize = 14,
             shortChannels = true, bgAlpha = 75 },
    layout = {},      -- saved positions / sizes / scales from layout mode
    snap = true,      -- snap dragged elements to a grid
    snapSize = 8,
    infobar = {
        shown = true,
        use24h = false,
        order = { "combat", "guild", "friends", "durability", "bags", "gold", "fps", "clock" },
        enabled = { combat = true, guild = true, friends = true, durability = true,
                    bags = true, gold = true, fps = true, clock = true },
    },
}



local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

--------------------------------------------------------------------------------
-- Modules
--------------------------------------------------------------------------------
-- Module switches are saved per character (CysUICharDB.modules). The account-wide table
-- (CysUIDB.modules) is only the starting point a character copies on its first login.
local function ModuleTable()
    local c = CysUICharDB
    if c and type(c.modules) == "table" then return c.modules end
    return CysUIDB and CysUIDB.modules
end

-- A module is on unless switched off. Modules registered with defaultOff = true start off
-- until someone ticks them.
function CUI:IsModuleEnabled(key)
    local m = ModuleTable()
    local v = m and m[key]
    if v == nil then
        local def = self.modules[key]
        return not (def and def.defaultOff)
    end
    return v ~= false
end

function CUI:SetModuleEnabled(key, enabled)
    local m = ModuleTable()
    if not m then return end
    m[key] = enabled and true or false
end

-- This character's switches as a plain copy (used by Export settings)
function CUI:GetModuleSwitches()
    local out = {}
    for k, v in pairs(ModuleTable() or {}) do out[k] = v end
    return out
end

--------------------------------------------------------------------------------
-- Leveling tools: they don't load on a character that logs in at the level cap (no window, no Layout mode box,
-- no settings page). Their switches stay as they are, so alts keep using them. CysUIDB.leveling.keep[key] = true
-- keeps one at 60; the choice is on the Modules page.
--------------------------------------------------------------------------------
CUI.LEVEL_CAP = 60
CUI.LEVELING = { -- module key = its settings page
    killtracker = "Kill Tracker", xpbuffs = "XP Buffs", runs = "Dungeon Runs", levelup = "Level-Up Spells",
    ranks = "Spell Ranks", talentplan = "Talent Planner", queststart = "Quest Starter",
}
function CUI:HidesAtMax(key)
    if not self.LEVELING[key] then return false end
    local l = CysUIDB and CysUIDB.leveling
    return not (l and l.keep and l.keep[key])
end
function CUI:SetHidesAtMax(key, hide)
    CysUIDB.leveling = CysUIDB.leveling or {}
    CysUIDB.leveling.keep = CysUIDB.leveling.keep or {}
    CysUIDB.leveling.keep[key] = (not hide) and true or nil
end
-- should this one be away on this character? Goes by the level this session started at, so nothing
-- disappears in the middle of the session you reach 60 in (that level still has spells to train).
function CUI:Rests(key)
    return (self.startLevel or 0) >= self.LEVEL_CAP and self:HidesAtMax(key)
end
local function StartLevel()
    local ok, n = pcall(UnitLevel, "player")
    n = ok and type(n) == "number" and n or 0
    return math.max(n, tonumber(CysUICharDB.level) or 0) -- this early the game may not know the level yet
end

-- Replace this character's switches (used by Import settings and Reset everything)
function CUI:SetModuleSwitches(tbl)
    CysUICharDB = CysUICharDB or {}
    CysUICharDB.modules = {}
    for k, v in pairs(tbl or {}) do CysUICharDB.modules[k] = v end
end

-- def: key, name, desc, addon (the addon folder), requires (another module key),
--      open (function), onEnable (function, for modules that live inside this addon),
--      body (function: the module's whole file, run once settings are loaded), class (e.g. "SHAMAN")
function CUI:RegisterModule(def)
    if type(def) ~= "table" or not def.key then return end
    if not self.modules[def.key] then self.order[#self.order + 1] = def.key end
    self.modules[def.key] = def
    -- remember what state this session started in, so the menu can tell when a reload is needed
    if CysUIDB then def.loadedEnabled = self:IsModuleEnabled(def.key) end
end

-- A module can be limited to a class: class = "SHAMAN" (or a list of class tokens).
-- Every place that hides other classes' modules uses this, so those modules are hidden and never load there.
function CUI:ClassAllowed(def)
    local want = def and def.class
    if not want then return true end
    local _, mine = UnitClass("player")
    if type(want) == "table" then
        for _, c in ipairs(want) do if c == mine then return true end end
        return false
    end
    return want == mine
end

function CUI:HasPendingReload()
    for _, key in ipairs(self.order) do
        local def = self.modules[key]
        if def.loadedEnabled ~= nil and def.loadedEnabled ~= self:IsModuleEnabled(key) then return true end
        if def.loadedEnabled and (def.resting or false) ~= self:Rests(key) then return true end
    end
    return false
end

-- Settings pages for the /cui window: build(parent) runs the first time the page is shown.
-- class (optional, a class token like "SHAMAN"): the page is listed under Class > that class.
function CUI:RegisterPage(title, build, onShow, class)
    self.pages[#self.pages + 1] = { title = title, build = build, onShow = onShow, class = class }
end

--------------------------------------------------------------------------------
-- /cui debug: handy when checking a new client (Forever) - paste the output to me
--------------------------------------------------------------------------------
local API_CHECKS = {
    "C_Container", "C_AddOns", "C_Timer", "C_EquipmentSet", "TooltipDataProcessor",
    "GetItemInfoInstant", "EquipItemByName", "PutItemInBag", "PickupBagFromSlot",
    "CharacterFrame", "CharacterHeadSlot", "PaperDollFrame", "BankFrame", "MerchantFrame",
    "ContainerFrame1", "ContainerFrameCombinedBags", "GetRepairAllCost", "UnitIsGroupLeader",
    "GetSpellInfo", "GetSpellPowerCost", "GetItemInfo", "UnitAura", "UnitBuff", "UnitGetIncomingHeals",
    "GetNumSkillLines", "GetSkillLineInfo", "GetSpellBonusHealing", "BankButtonIDToInvSlotID", "LootFrame",
    "UIDropDownMenu_Initialize", "SetItemRef", "HandleModifiedItemClick", "GetMouseFoci",
    "C_Item", "C_Spell", "C_UnitAuras", "C_Map", "C_NamePlate", "C_CVar",
}

function CUI:DebugLines()
    local L = {}
    local version, build = GetBuildInfo()
    L[#L + 1] = format("%s - client %s (build %s), interface %d, Cys's UI %s",
        self.flavor, tostring(version), tostring(build), self.interface, self:GetVersion(ADDON))
    for _, key in ipairs(self.order) do
        local def = self.modules[key]
        local on = self:IsModuleEnabled(key)
        local note = (def.loadedEnabled ~= nil and def.loadedEnabled ~= on) and "  (reload pending)"
            or def.resting and "  (leveling tool, not loaded at 60)" or ""
        L[#L + 1] = format("  %-8s %s%s", key, on and "on" or "OFF", note)
    end
    local present, missing = {}, {}
    for _, name in ipairs(API_CHECKS) do
        if _G[name] ~= nil then present[#present + 1] = name else missing[#missing + 1] = name end
    end
    L[#L + 1] = "  present: " .. table.concat(present, ", ")
    L[#L + 1] = "  missing: " .. (#missing > 0 and table.concat(missing, ", ") or "none")
    local sh = CysUICompat and CysUICompat.shimmed or {}
    L[#L + 1] = "  filled in by Compat.lua: " .. (#sh > 0 and table.concat(sh, ", ") or "nothing (all old functions exist)")
    -- anything the safety net caught (each error once)
    do
        local errs = CysUICompat and CysUICompat.errors or {}
        L[#L + 1] = format("  caught on Forever (%d):", #errs)
        for _, e in ipairs(errs) do L[#L + 1] = "    " .. e end
    end
    -- which other addons are loaded (clashes are often visible here)
    local names = {}
    local getNum = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
    local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    if getNum and getInfo then
        for i = 1, getNum() do
            local name = getInfo(i)
            if name and self:IsAddonLoaded(name) then names[#names + 1] = name end
        end
    end
    L[#L + 1] = format("  addons loaded (%d): %s", #names, table.concat(names, ", "))
    return L
end

function CUI:Debug()
    local L = self:DebugLines()
    self:Print(L[1])
    for i = 2, #L do print(L[i]) end
end

--------------------------------------------------------------------------------
-- Events + slash commands
--------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        CysUIDB = CysUIDB or {}
        CysUICharDB = CysUICharDB or {}
        if CUI.BackupOnUpdate then pcall(CUI.BackupOnUpdate, CUI) end -- before anything below changes the settings
        -- a profile picked before the reload swaps in now, before defaults are filled in or anything reads them
        if CUI.ApplyPendingProfile then
            local ok, err = pcall(CUI.ApplyPendingProfile, CUI)
            if not ok then CUI:Print("|cFFFF4040Profile swap failed:|r " .. tostring(err)) end
        end
        -- Era-only modules removed in 0.58.41 (Combat Log, Combat Numbers, Taunt Alert, Tremor Alert,
        -- Raid Debuffs, Armory, Equipment Flyout, Bank): drop what they left in the saved settings,
        -- in the live settings and in every saved profile. Old Armory sets also stop showing as bag categories.
        -- Phase 4 cleanup also drops the Era world-map position (map) and the blue Shamans switch (blueShaman).
        -- vehicleexit: part of the Flight Timer since 0.58.61.
        for _, k in ipairs({ "combatLog", "combatText", "taunt", "tremor", "raidDebuffs", "armory", "map", "blueShaman", "vehicleexit" }) do
            CysUIDB[k] = nil
            local list = type(CysUIDB.profiles) == "table" and CysUIDB.profiles.list
            if type(list) == "table" then
                for _, snap in pairs(list) do if type(snap) == "table" then snap[k] = nil end end
            end
        end
        CysArmoryDB = nil
        -- 0.58.61: the Clean window style is the standard look; whoever was on the old standard moves over once
        if not CysUIDB.cleanLook then
            CysUIDB.cleanLook = true
            if CysUIDB.windowStyle == "soft" then CysUIDB.windowStyle = "clean" end
        end
        CopyDefaults(CysUIDB, DEFAULTS)
        CUI.db = CysUIDB
        -- per-character module switches; a character's first login copies the account-wide ones
        CysUICharDB = CysUICharDB or {}
        if type(CysUICharDB.modules) ~= "table" then CUI:SetModuleSwitches(CysUIDB.modules) end
        if type(CysUIDB.leveling) ~= "table" then -- the Kill Tracker had its own "hide at max level" before
            CysUIDB.leveling = { keep = {} }
            for _, k in ipairs({ "killtracker" }) do
                if type(CysUIDB[k]) == "table" and CysUIDB[k].hideAtMax == false then CysUIDB.leveling.keep[k] = true end
            end
        end
        CUI.startLevel = StartLevel()
        for key in pairs(CUI.LEVELING) do
            if CUI.modules[key] then CUI.modules[key].resting = CUI:Rests(key) end
        end
        if CUI.W and CUI.W.ApplyWindowStyle then CUI.W.ApplyWindowStyle() end -- before any window is built
        if CUI.W and CUI.W.ApplyBorderStyle then CUI.W.ApplyBorderStyle() end
        -- modules registered before the settings existed (the ones living in this addon)
        for _, key in ipairs(CUI.order) do
            local def = CUI.modules[key]
            if def.loadedEnabled == nil then def.loadedEnabled = CUI:IsModuleEnabled(key) end
        end
        -- Modules whose code lives in Modules\... files (def.body) start now that the saved settings
        -- exist. Switched-off modules, other classes' modules and modules missing a requirement are skipped.
        for _, key in ipairs(CUI.order) do
            local def = CUI.modules[key]
            if def.body and def.loadedEnabled and not def.resting and CUI:ClassAllowed(def) then
                local req = def.requires and CUI.modules[def.requires]
                if not def.requires or (req and req.ran) then
                    if CysUIDB.perf and CUI.Perf then pcall(setfenv, def.body, CUI.Perf.Env(key)) end -- measuring mode
                    local ok, err = pcall(def.body, ADDON, CUI)
                    def.ran = ok
                    if not ok then CUI:Print("|cFFFF4040" .. key .. " failed to load:|r " .. tostring(err)) end
                end
            end
        end
    elseif event == "PLAYER_LOGIN" then
        if CUI.W and CUI.W.ApplyBorderStyle then CUI.W.ApplyBorderStyle() end -- the class is known by now
        if CysUIDB.perf and CUI.Perf then
            C_Timer.After(2, function() CUI.Perf.WrapPublic() end)
            C_Timer.After(5, function() CUI:Print("Measuring mode is on (type /cui cpu to see the slow parts, /cui cpu off to end it).") end)
        end
        for _, key in ipairs(CUI.order) do
            local def = CUI.modules[key]
            if def.onEnable and def.loadedEnabled and not def.resting then
                if CysUIDB.perf and CUI.Perf then pcall(setfenv, def.onEnable, CUI.Perf.Env(key)) end -- measuring mode
                local ok, err = pcall(def.onEnable)
                if not ok then CUI:Print("|cFFFF4040" .. key .. " failed to start:|r " .. tostring(err)) end
            end
        end
    end
end)

-- the level this character has, for the next login; and one line in your own chat when you reach the cap
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("PLAYER_LEVEL_UP")
    ev:SetScript("OnEvent", function(_, event, level)
        if event == "PLAYER_LOGIN" then
            CysUICharDB.level = UnitLevel("player")
            return
        end
        level = tonumber(level) or UnitLevel("player")
        CysUICharDB.level = level
        if level ~= CUI.LEVEL_CAP then return end
        local going
        for key in pairs(CUI.LEVELING) do
            local def = CUI.modules[key]
            if def and def.loadedEnabled and CUI:HidesAtMax(key) then going = true end
        end
        if going then
            CUI:Print("Level 60, congratulations! The leveling tools (Kill Tracker, Spell Ranks, Talent Planner and so on) are put away from your next login or /reload. To keep one: /cui > Settings > Modules > Leveling tools. Your XP bar shows a reputation from now on.")
        end
    end)
end

SLASH_CYSUI1 = "/cui"
SLASH_CYSUI2 = "/cysui"
SlashCmdList["CYSUI"] = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "debug" then
        CUI:Debug()
    elseif msg == "reload" then
        CysUICompat.Reload()
    elseif msg == "macros debug" or msg == "macros" then
        if CUI.ClassMacrosDebug then CUI.ClassMacrosDebug() else CUI:Print("Class Macros is switched off.") end
    elseif msg == "ench" then
        if CUI.Skins and CUI.Skins.EnchantProbe then CUI.Skins.EnchantProbe() end
    elseif msg == "buffs" then
        CysUICompat.BuffProbe()
    elseif msg == "shout" then
        if CUI.ShoutProbe then CUI.ShoutProbe() else CUI:Print("The Battle Shout alert is not loaded (Warrior module off, or not a Warrior).") end
    elseif msg == "overpower" or msg == "op" then
        if CUI.OverpowerProbe then CUI.OverpowerProbe() else CUI:Print("The Overpower alert is not loaded (Warrior module off, or not a Warrior).") end
    elseif msg == "hit" then
        -- which frame is under the mouse? Hover the button that won't react, then wait 4 seconds
        CUI:Print("Put the mouse over the thing that won't react. Reading in 4 seconds...")
        C_Timer.After(4, function()
            local foci = (GetMouseFoci and GetMouseFoci()) or { GetMouseFocus and GetMouseFocus() }
            if not foci[1] then CUI:Print("Nothing under the mouse.") return end
            for _, f in ipairs(foci) do
                local chain, p = {}, f
                for _ = 1, 6 do
                    if not p then break end
                    chain[#chain + 1] = (p.GetDebugName and p:GetDebugName()) or (p.GetName and p:GetName()) or tostring(p)
                    p = p.GetParent and p:GetParent()
                end
                CUI:Print("Mouse is on: " .. table.concat(chain, "  <  ") .. "  [" .. tostring(f.GetFrameStrata and f:GetFrameStrata()) .. " " .. tostring(f.GetFrameLevel and f:GetFrameLevel()) .. "]")
            end
        end)
    elseif msg == "cpu on" then
        CysUIDB.perf = true
        CUI:Print("Measuring mode will start after a /reload. Play where the stutter happens, then type /cui cpu.")
    elseif msg == "cpu off" then
        CysUIDB.perf = nil
        CUI:Print("Measuring mode ends after a /reload.")
    elseif msg == "cpu reset" then
        if CUI.Perf then CUI.Perf.Reset() end
        CUI:Print("Measurements cleared.")
    elseif msg == "cpu" then
        -- everything the report prints also goes to a copyable pop-up (next to Stutter Watch when it is open)
        local captured, realPrint = {}, CUI.Print
        CUI.Print = function(self, text, ...) captured[#captured + 1] = tostring(text); return realPrint(self, text, ...) end
        local ok, err = pcall(function()
            if CysUIDB.perf and CUI.Perf then CUI.Perf.Report() end
            -- which add-ons cost the most time per frame (the game's own add-on profiler, WoW Forever)
            local P, M = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
            if not (P and P.GetTopKAddOnsForMetric and M) then
                CUI:Print("This client has no add-on profiler.")
                return
            end
            if P.IsEnabled and not P.IsEnabled() then CUI:Print("The game's add-on profiler is switched off, so there is nothing to show.") return end
            local function Top(metric, label, fmt)
                local ok, list = pcall(P.GetTopKAddOnsForMetric, metric, 6)
                if not ok or type(list) ~= "table" or #list == 0 then return end
                local parts = {}
                for _, r in ipairs(list) do
                    if r.metricValue and r.metricValue > 0 then
                        local name = r.addOnName == "CysUI" and "|cFFFFD100CysUI|r" or r.addOnName
                        parts[#parts + 1] = name .. " " .. string.format(fmt, r.metricValue)
                    end
                end
                if #parts > 0 then CUI:Print("|cFFFFD100" .. label .. ":|r " .. table.concat(parts, ",  ")) end
            end
            local function Mine(metric) local ok, v = pcall(P.GetAddOnMetric, "CysUI", metric); return ok and v or 0 end
            CUI:Print(string.format("CysUI: %.2f ms per frame now, %.2f ms on average this session, %d frames over 10 ms, %d over 50 ms.",
                Mine(M.RecentAverageTime), Mine(M.SessionAverageTime), Mine(M.CountTimeOver10Ms), Mine(M.CountTimeOver50Ms)))
            Top(M.RecentAverageTime, "Busiest right now (ms per frame)", "%.2f")
            Top(M.CountTimeOver10Ms, "Most frames over 10 ms (stutters)", "%d")
            Top(M.PeakTime, "Biggest single spike (ms)", "%.0f")
            if not CysUIDB.perf then CUI:Print("To see which part of CysUI it is: /cui cpu on, then /reload.") end
        end)
        CUI.Print = realPrint
        if not ok then CUI:Print("CPU report error: " .. tostring(err)) end
        if CUI.Dev and CUI.Dev.ShowReport then CUI.Dev.ShowReport(captured) end
    elseif msg == "offers" then
        -- what the game will tell an addon about quest givers on this map (Forever's world map draws quest lines only)
        local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local ok, lines = pcall(C_QuestLine and C_QuestLine.GetAvailableQuestLines, map)
        local okF, forced = pcall(C_QuestLine and C_QuestLine.GetForceVisibleQuests, map)
        CUI:Print(string.format("Map %s: %d quest-line offers, %d always-shown quests.", tostring(map),
            ok and type(lines) == "table" and #lines or -1, okF and type(forced) == "table" and #forced or -1))
        if ok and type(lines) == "table" then
            for i = 1, math.min(5, #lines) do
                local q = lines[i]
                CUI:Print(string.format("  %s (%.1f, %.1f)", tostring(q.questName), (q.x or 0) * 100, (q.y or 0) * 100))
            end
        end
    elseif msg == "welcome" or msg == "tour" then
        if CUI.ShowWelcome then CUI:ShowWelcome() end
    elseif msg == "layout" or msg == "move" or msg == "unlock" then
        if CUI.ToggleLayout then CUI:ToggleLayout() end
    elseif msg == "keys" or msg == "keybinds" or msg == "bind" then
        CUI.KeybindMode.Toggle()
    elseif msg == "" or msg == "home" then
        if CUI.ToggleConfig then CUI:ToggleConfig() end -- CysUI Home
    elseif msg == "settings" or msg == "config" or msg == "options" then
        if CUI.OpenConfig then CUI:OpenConfig("General") end
    else
        CUI:Print("Commands: /cui (CysUI Home)  /cui settings  /cui layout (move and resize)  /ckb (keybinds)  /cui debug  /cui reload")
        CUI:Print("More: /cfriends (friends)  /cysbags  /crt (rolls)  /cystotems  /cysraid  /way (waypoint)  /cuilevel (Spell Scout)  /cuiscan (trainer scan)  /cuirank (Heal Advisor)  /cuibugs (caught errors)")
    end
end

--------------------------------------------------------------------------------
-- What's New
--------------------------------------------------------------------------------
if CysChangelog then
    CysChangelog:Register({
        name = "Cys's UI",
        version = CUI:GetVersion(ADDON) ~= "?" and CUI:GetVersion(ADDON) or "0.59.3",
        db = function() return CysUIDB end,
        entries = {
            { version = "0.59.3", date = "2026-12-31",
              added = {
                  "Info Bar: point at your gold to see how much each of your characters has, and the total.",
              },
            },
            { version = "0.59.2", date = "2026-12-31",
              fixed = {
                  "Interrupt announcer: your group gets the mob's name instead of \"the target\" when the game hides it in a fight.",
                  "Interrupt announcer: when the game hides the spell, you get your own line with the spell in it. The game doesn't let addons send a hidden spell to the group.",
                  "Interrupt announcer: it no longer names an older spell when the one you stopped is hidden.",
              },
            },
            { version = "0.59.1", date = "2026-12-31",
              added = {
                  "Soulstone (Warlock): the button shows how many Soul Shards you carry, in the corner of the icon. Red when you have none. Switch on the Soulstone page.",
              },
            },
            { version = "0.59.0", date = "2026-12-30",
              added = {
                  "Waypoints: drag the arrow with the mouse to put it anywhere, no layout mode needed. The Waypoints page can show it while you have no waypoint, and lock it.",
                  "Waypoints: the arrow follows the game's own map pin too, so addons that set that pin use it as well.",
                  "Waypoints: a mark on the minimap, on the spot or at the edge pointing the way.",
                  "/way takes a zone name or a map number: /way Elwynn Forest 45 62, /way #1429 45 62.",
              },
              improved = {
                  "Waypoints: every waypoint is marked on the world map, not only the newest, and they show on the continent map too. Marks no longer float outside the map when you zoom in.",
                  "Waypoints: when one is done, the arrow goes to the nearest one left. Each has a Follow button on the Waypoints page.",
                  "Waypoints: works with more addons that send waypoints to TomTom, like Mastercraft.",
              },
            },
            { version = "0.58.99", date = "2026-12-29",
              added = {
                  "Crate Tracker: fill crates of the same kind one after another. Keep the mouse on the Fill button and click or scroll: each click or wheel notch fills one, and it stops when none of that kind can be filled. The button says how many are left.",
                  "Crate Tracker: a dropdown over the Fill button picks which kind to fill, when your bags can fill several.",
                  "Crate Tracker: a key that fills the next crate, also with the window closed. Set it in the game's Keybindings under AddOns.",
                  "Best Dungeons: Undermine Reals in the first dropdown (or /cysbest reals). What your class can buy with them, the gain for each of your specs and how many Reals you still need.",
                  "Best Dungeons: how many Reals each dungeon still has for you today, boss by boss. Counting starts with this version.",
              },
              improved = {
                  "Crate Tracker: pressing too fast does nothing instead of giving errors, and filling waits while a vendor, a trade, the bank or the Send Mail page is open, so a crate can't be sold or put away by accident.",
                  "Cooldown bars: Heroic Strike, Cleave, Maul and Raptor Strike show your swing as a thin gold line at the bottom, like the other icons show their time. Before, a sweep over the whole icon made it look highlighted.",
              },
            },
            { version = "0.58.98", date = "2026-12-29",
              added = {
                  "Achievements: 20 of them from the game's own statistics, like creatures killed, quests, honorable kills, most gold owned and dungeon bosses. The Notebook and the Legacy window's Highlights tab show how far you are.",
                  "A pop-up when you reach one. What you reached before counts as completed, without a pop-up. Switches on the Notebook page.",
                  "The big ones go to guild chat too, if you told Highlights to do that.",
              },
              improved = {
                  "Highlights in guild chat: a level or profession that also finishes a Legacy challenge is one line now, not two.",
              },
            },
            { version = "0.58.97", date = "2026-12-27",
              added = {
                  "Taunt announcer: tells your group who you taunted. Off until you pick where to say it, on the Interrupts & Taunts page. Warrior, Druid and Paladin taunts.",
                  "Macro Templates: a taunt that tells your party, for Warriors and Druids.",
                  "Best Dungeons: My wish lists in the first dropdown (or /cysbest wish). All your Forever Leveling BiS wish lists at once, by dungeon, with the gain for the spec each list is named after.",
                  "Highlights in guild chat: a new highlight, like a first boss kill or a finished Legacy challenge, is told to your guild. Off until you switch it on, on the Notebook page.",
              },
              improved = {
                  "Roll Tracker: a /roll in a raid is tracked again when nobody called an item. It says nothing in chat and has no timer.",
                  "Roll Tracker: an Announce Winner button in raids. One press closes the rolls and announces the top one. Click another row first to give it to them.",
                  "Best Dungeons: only weapons for the weapon setup you picked in Forever Leveling BiS. A dual wield Fury no longer gets two-handers, and a two-hander spec no longer gets one-handers.",
              },
            },
            { version = "0.58.96", date = "2026-12-26",
              fixed = {
                  "Missing List: healing and mana potions are no longer called missing while they are in your bags. The same goes for the last potion warning.",
              },
            },
            { version = "0.58.95", date = "2026-12-26",
              added = {
                  "Legacy window: it has the look of the character window now, on all three pages, with Progress, Challenges and Legacy Tree as words under it. Its switch is on the Skins page.",
                  "Legacy window: a Highlights tab with the milestones from your Notebook. Its switch is on the Notebook page.",
                  "Highlights: a finished Legacy challenge is written down with its points. What you finished before is not added.",
              },
            },
            { version = "0.58.94", date = "2026-12-26",
              fixed = {
                  "Bags: dropping an item on one of the bag icons works in a fight too and no longer gives a blocked action error. Putting on or taking off a whole bag still has to wait until the fight is over, and a short message says so.",
              },
            },
            { version = "0.58.93", date = "2026-12-26",
              added = {
                  "XP Buffs, while leveling: an icon shows when your Cozy Sleeping Bag buff or Well Fed has 5 minutes or less left, or is gone. Click the bag to put it down under your character, click the food to eat it. Well Fed only shows when you carry buff food. Never in combat or in towns, and not at level 60. The food icon stays while you lie in the bag, so you can eat in there.",
                  "XP Buffs: move the icons without Layout mode. Shift + drag one, or press Show them to move on the XP Buffs page (/cuixp move).",
              },
            },
            { version = "0.58.92", date = "2026-12-26",
              added = {
                  "Totem Bar page: a live preview under Style. It shows the bar with your own totems running down, and changes right away with every setting: style, line color, edges, icon height, names and buttons.",
              },
              fixed = {
                  "Totem Bar: on small icons the time no longer sticks out over the edge. It is smaller and centered there, and shows 5m instead of 4:56 until the last minute and a half.",
                  "Totem Bar: no more Lua error right after a totem goes down, when the game doesn't give its name yet.",
              },
            },
            { version = "0.58.91", date = "2026-12-26",
              improved = {
                  "Totem Bar, Strip: the time runs down as a thin gold line along the bottom of each icon, the same as on the Cooldown Manager. Totem Bar page, Line color: gold or the totem's element. If you had picked Strip with timers, you start on Strip once and can switch back under Style.",
              },
              fixed = {
                  "Totem Bar: hiding the Drop all or weapon button no longer shrinks the bar. The other buttons fill the width of what it is attached to.",
              },
            },
            { version = "0.58.90", date = "2026-12-26",
              added = {
                  "Totem Bar: three new looks. Strip: joined icons with a line in the element's color that runs down. Strip with timers: the time in a slim bar under each icon. Named list: small icons with the name of the totem that is set. Strip is the new default. The old look is still there: Totem Bar page, Style, Classic.",
                  "Totem Bar: attach it to your player frame, a cooldown bar or another element, above, under or beside it, and it can take over that element's width. If it was already next to your player frame, or never moved, it attaches there by itself.",
                  "Totem Bar: pick dark edges or your Border color like the Cooldown Manager, the icon height, names under the icons, and whether the Drop all and weapon buttons show.",
              },
              fixed = {
                  "Totem Bar: totems that give no buff, like Tremor, Earthbind and Windfury, no longer show red as if you were out of their range.",
              },
            },
            { version = "0.58.89", date = "2026-12-26",
              improved = {
                  "Update available: the pop-up and the chat line now say to close the game fully and start it again after updating. A /reload doesn't load new files.",
              },
            },
            { version = "0.58.88", date = "2026-12-26",
              added = {
                  "Notebook, a new tab in CysUI Home. Notes: your own notepad, saved with date, character and zone. /note opens a new note, /note and some text saves it right away, and it can have its own key (Keybindings, AddOns). Notes stay on your PC and are not part of profiles or Export.",
                  "Notebook, Highlights: your milestones written down for you with the date, level and zone. Every 10 levels, professions at 75, 150, 225 and 300, the first kill of each boss, your first epic, your first mount and Exalted. Add older ones yourself, and change or delete any of them. Pick what counts on the Notebook page of the settings.",
                  "Notebook, Feedback: send a bug or an idea to Cys from inside the game. You see what goes along with it (version, class, level, zone, last error) before you press Send, and it says Delivered once he has it. In his guild it finds its way even while he is offline: guildmates' CysUI carries it. Anywhere else, copy it with one click.",
                  "Cooldown Manager, Shaman: ready-made setups. Pick Tank (Earth Warden), Enhancement, Elemental or Restoration above Your bars and your bars fill with the cooldowns and buffs that matter for it. Each setup keeps your own changes, and My own bars brings back what you had. In a group the setup can follow your role. Also /cuisetup tank, enhancement, elemental, resto or own.",
                  "Totem Bar: Call of the Elements now drops the totems picked on this bar. Drop all uses it too, one cast for all of them out of a fight, and still one per press in a fight.",
              },
              fixed = {
                  "Cooldown Manager: a spell added by its rank 1 ID counts as learned when you know a higher rank.",
                  "Totem Bar: the slots looked empty while no totem was down. Your picks now show in color, and brighter with their border and time once they are down.",
              },
            },
            { version = "0.58.87", date = "2026-12-26",
              added = {
                  "Ready Check Window: your own consumables at the bottom. It shows what you carry whose buff is missing or runs out within 10 minutes: food, flask, elixirs, weapon stones and oils. Click one to use it, right-click to choose another item. If you don't lead the group, a small window with only those opens on a ready check, and only when there is something to use. Settings: Warnings page.",
                  "Spell Ranks and Spell Scout go by your talents: the guide is the one for the tree with the most points and switches when you change talents or spec. Pick another in the box at the top right of Spell Ranks. Feral Druids and Enhancement Shamans choose there between damage and tank.",
                  "Bags, One bag: choose where Sort puts your equipment sets, in the last slots (bottom) or the first ones (top). Bags page, Sort sets to.",
                  "Guild Recruiter: a Joined tab shows who joined the guild, who whispered or invited them, and how many each recruiter brought in.",
                  "Guild Recruiter: recruiters in your guild share who they whispered, so nobody gets a whisper from two of you. Works between Cys's UI and the standalone Cys's Guild Recruiter, and can be switched off on the Guild Recruiter page.",
              },
              improved = {
                  "Bags, One bag: equipment set items now stay in their slots with the color strip under them, so nothing slides around when you put a set on or take it off. The old block below the slots is still there: Bags page, Equipment sets.",
                  "Druid guides: Balance follows Wowhead's new spell list, and Moonfire is out of both Feral guides.",
              },
              fixed = {
                  "Spell Ranks: spells your guide never mentions were marked as worth buying. They now say 'not in guide', with the guides that do have them on hover, and no longer count in Worth it now. Ranks you only need for a later one say which level to wait for.",
                  "Bags: the window closed when you put a new bag on the bag bar.",
              },
            },
            { version = "0.58.86", date = "2026-12-26",
              fixed = {
                  "Minimap Button: with Open the panel set to Above / below, the panel opened behind the quest tracker. It now opens on the other side of the button when the tracker is in the way, and always shows in front of it.",
              },
            },
            { version = "0.58.85", date = "2026-12-26",
              improved = {
                  "Best Dungeons: dungeons you have outleveled are gone from Right for my level. A dungeon leaves the list, and your Favorites in CysUI Home, once most of its enemies are grey for you. Point at a dungeon to see its enemy levels. Any level still shows them all.",
              },
            },
            { version = "0.58.84", date = "2026-12-25",
              added = {
                  "Keybind mode: point at an action bar slot and press the key you want on it. Shift, Ctrl, Alt, mouse buttons and the wheel all work, right-click clears a slot, and slots without a key are darker so you spot them. If the key did something else before, the window tells you what. Open it with /ckb, the Keybinds button at the bottom of CysUI Home, or on the Action Bars page.",
              },
              fixed = {
                  "Action bars: after changing a keybind, the key text on the button kept the game's own size and long form until a /reload.",
                  "Target of target: it was hidden while you were alone without a pet, so you couldn't see who a mob was on when it fought somebody outside your group. It now shows whenever your target has a target. To hide it when alone, untick 'Show target of target when alone too' under Unit Frames.",
              },
            },
            { version = "0.58.83", date = "2026-12-25",
              fixed = {
                  "Login error: 0.58.82 caused a 'CysUI was not allowed to call the protected function' error every time you logged in or reloaded. It came from showing a ping's icon on the unit frames, which the game doesn't let addons do, so the icon is out. Pinging somebody through their frame is still there.",
              },
            },
            { version = "0.58.82", date = "2026-12-25",
              added = {
                  "Pings: the game's ping key now works on the raid frames too, like on the player, target and party frames. A ping on somebody shows its icon in the middle of their frame while it lasts.",
              },
              improved = {
                  "Warnings: 'Ask your Warrior for Battle Shout' is off now for the other classes. Switch it on under Warnings if you want it back. A Warrior's own Battle Shout warning stays.",
              },
              fixed = {
                  "Target of target: it could stay empty or keep the old name when your target turned to somebody outside your group or to a pet.",
              },
            },
            { version = "0.58.81", date = "2026-12-25",
              fixed = {
                  "Heal Advisor: with a lot of bonus healing at a low level it picked tiny ranks for everything, like Healing Touch 1 for general healing, because those heal the most per mana. A rank now also has to heal enough for its job: at least 70% of your biggest heal for Heavy damage, 40% for General healing, 20% for Topping off.",
              },
            },
            { version = "0.58.80", date = "2026-12-25",
              added = {
                  "Party and raid frames: a small red PvP tag on everyone who is PvP flagged, also while they are dead. Healing, buffing or resurrecting a flagged player flags you too. Off or party only on the Raid Frames page. Not shown in dungeons, raids and battlegrounds.",
                  "Heal Advisor: Rejuvenation (Druid) and Renew (Priest) are in. Over time shows your strongest rank, Over time, saving mana the one that heals the most for its mana. The Ranks tab lists every rank with its healing per tick.",
                  "Warnings: a line when someone in your group gets PvP flagged, when you do, and when you target a dead player who is flagged, so you can still stop the resurrection. Big, Small or Off on the Warnings page.",
              },
              fixed = {
                  "Heal Advisor: a talent that only makes Renew or Rejuvenation stronger now counts for that spell alone.",
                  "Quest windows: Cys's UI no longer changes the game's own quest texts and reward colors to make them readable on the dark window. That could get the quest pins on the map blocked when you open it in a fight (the SetPassThroughButtons error).",
              },
            },
            { version = "0.58.79", date = "2026-12-25",
              improved = {
                  "Stance icon: a Druid's Cat Form icon turns into Prowl while you are stealthed, and back to Cat Form when you come out. On a Rogue it shows Stealth.",
              },
            },
            { version = "0.58.78", date = "2026-12-25",
              improved = {
                  "Heal Advisor: healing from world buffs (Rallying Cry of the Dragonslayer, Fengus' Ferocity) is left out of the scan, so your ranks stay the same with and without them. If you last scanned with such a buff on, press Scan once.",
              },
            },
            { version = "0.58.77", date = "2026-12-25",
              improved = {
                  "Turn-in XP on the Quest Tracker and the XP bar counts the Cozy Sleeping Bag buff: 1, 2 or 3% more, by its stacks. It changes the moment the buff does. Well Fed is left out, because it only gives more XP for kills.",
              },
            },
            { version = "0.58.76", date = "2026-12-25",
              improved = {
                  "Kill Tracker: the \"Farm spot done\" line in your chat is gone. It also came up while you were just questing. The XP an hour where you are is still on the XP bar's tooltip, and /cuifarm still lists your last spots.",
              },
            },
            { version = "0.58.75", date = "2026-12-25",
              improved = {
                  "Quest Tracker: the turn-in XP at the bottom no longer gets cut off. How much of a level it is, or the level it gets you to, has its own line now, and both are a bit bigger.",
              },
            },
            { version = "0.58.74", date = "2026-12-25",
              added = {
                  "Experience bar: point at it to see about when you reach level 60 and how much leveling that is. It goes by the XP an hour of the session you are in, after 15 minutes of leveling, and knows that mobs give more XP at higher levels. The date comes once it has seen a day of play, from how long you level on the days you play. Switch it off on the XP Bar page.",
                  "CysUI Home, Characters: the same under the name of each character below 60 it has learned a pace for.",
              },
              improved = {
                  "Action bars: keybind text is bigger, white and no longer see-through, so it reads on bright icons too. It still turns red when your target is out of range. Pick a size from 8 to 18 on the Action Bars page, All bars.",
                  "Dungeon Runs: the summary after a run says how many runs like it are left to level 60.",
              },
            },
            { version = "0.58.73", date = "2026-12-24",
              added = {
                  "Enchanting: say Yes once to replacing an enchant, and it stops asking until you close the profession window. That counts for the item you said it for and for the enchants you are putting on, so you can keep enchanting one staff for skill points. A different enchant on another item still asks, and trades with other players always ask. Switch it off on the Automation page, Handy extras.",
              },
              improved = {
                  "Party and raid frames, every class: what you cast on people now shows bigger, with the time left (orange for the last 5 seconds) and each heal in its own spot, so Rejuvenation, Regrowth and Wild Growth are always in the same place. Same for Renew, Power Word: Shield and Riptide.",
                  "Party and raid frames: Soulstone, Fear Ward, Prayer of Mending and Beacon of Light show too, next to Earth Shield, Innervate and your other short buffs. Your own frame no longer shows short buffs like Clearcasting there. Size and time are on the Raid Frames page, for both.",
              },
            },
            { version = "0.58.72", date = "2026-12-24",
              added = {
                  "Warlock, Summon: a button beside the Curse, Bane and Soulstone buttons that opens a list of who asked for a summon in party, raid or a whisper (123, summon, sum me). The first to ask is on top, the rest of the group is folded under it. Nobody is summoned until you click a name. It tells the group who you are summoning, shows Summon sent, Accepted or Declined, and how many Soul Shards and helpers you have. The number on the button is who still waits. The Summon page (Class > Warlock) makes a macro for your action bars. New file: restart the game once.",
              },
            },
            { version = "0.58.71", date = "2026-12-23",
              added = {
                  "Character Cam, for streaming without a camera: your own character in 3D on the screen, in the gear you wear. It cheers for a boss kill, applauds a rare drop, flexes for a killing blow on a player, roars for a new level, falls when you die, and does your /cheer, /dance, /wave and other emotes. It stands on the chat window without a frame, or in a webcam style frame. Off until you switch it on (Modules > Interface). /cyscam shows and hides it. New file: restart the game once, a /reload isn't enough.",
              },
              improved = {
                  "Cooldown Manager, Warlock: your Curse and Bane icons can follow the Curse and Bane buttons. Pick another one on the button, in a fight too, and the icon on your bar changes with it, with its time left on your target. Several Curses on one bar share one spot. Off until you switch it on, on the Cooldown Manager page.",
              },
              fixed = {
                  "Bags: opening them in a fight no longer causes blocked action errors. The window keeps its size until the fight ends, then fits your items again.",
                  "Moving and sizing: pieces the game locks in a fight now wait for the end of it, instead of trying and causing an error.",
              },
            },
            { version = "0.58.70", date = "2026-12-23",
              improved = {
                  "Level-up pop-up: it leaves by itself after 5 seconds, also when it asks about your next planned talent. No answer counts as Not now, so nothing is learned and it asks again at your next level or login. Pick 3 to 20 seconds on the Level-Up Spells page.",
                  "Level-up pop-up: the game's own level-up banner no longer covers it. Its other banners still show, and the level-up one comes back if you switch our pop-up off.",
              },
              fixed = {
                  "Warnings: the unspent talent points bar no longer sits behind the level-up pop-up, which already shows your new point.",
              },
            },
            { version = "0.58.69", date = "2026-12-23",
              improved = {
                  "Consumables: the HP Potion macro goes on to your Healthstone once you have drunk a potion, so the next press uses the stone while the potion is on cooldown. One press never uses both, and it starts with the potion again after the fight. Without a potion it uses the Healthstone. Switch it off on the Consumables page.",
                  "Experience bar and Quest Tracker: the quest XP now counts the quests you track that are ready to turn in, and nothing else. Track the quests you are about to hand in and you see what they give you together. The bar's tooltip still has the total of everything you track.",
              },
              fixed = {
                  "Consumables: Healthstones are found in your bags again. The Cys Healthstone macro said you had none, because the stone's text says life where the addon looked for health.",
              },
            },
            { version = "0.58.68", date = "2026-12-23",
              improved = {
                  "Disenchant window: Add all gear puts every green, blue and epic in your bags on the list, except gear in a saved equipment set, pinned items and ignored items. With blues or epics it says how many and asks for a second click. Greens go first and epics last, and each piece still needs its own click. Add greens is still there.",
                  "Disenchant window: right-click an item, in your bags or on the list, to ignore it from now on. Ignored items shows all of them, and the x takes one back off. What you kept with a right-click before is on it already.",
              },
            },
            { version = "0.58.67", date = "2026-12-23",
              added = {
                  "Trinkets, Carrot on a Stick: the carrot goes on when you mount up, and your own trinket comes back when you get off. Knocked off in a fight, it comes back when the fight ends. Pick the slot, and whether it also works in dungeons, raids and battlegrounds. Off until you switch it on, on the Trinkets page.",
                  "Macro Templates: a Templates button at the bottom of the macro window opens a list of ready-made macros. Some work for any class (cast at your mouse, two spells on one button, focus, trinkets), some are for your pet and some for your own class. Pick one, pick your spell, read the text, and press Make macro. For two spells on one button you pick when the second one is cast: on a right-click, in a fight, on a friend, or with a key held. It knows when your action bars already use Shift, Ctrl or Alt. Make and pick up puts it on your mouse for a bar slot. New file: restart the game once.",
                  "Warlock, Soulstone: one button beside the Curse and Bane buttons. No stone: a click makes one. A stone ready: a click puts it on the name under the button, which is you when you are alone and the healer in a group. Then it shows who has it and when the next one is ready. Right-click to pick somebody else. The Soulstone page (Class > Warlock) makes a macro for your action bars. New file: restart the game once.",
                  "AV Reputation: a small card in Alterac Valley with what this battle gave you so far, your average, and about how many battles are left to Exalted. New file: restart the game once, a /reload isn't enough.",
                  "AV Reputation window: your standing, the time left and your last battles, won or lost. Open it with /cysav or from CysUI Home. The battles AV Rep Tracker saved come along if that addon is on the first time.",
                  "Fishing: press Fishing at the water and your pole goes on. Space, a double right-click or a key you pick casts and reels in while you stand still, and Shift-Space jumps. Walk away or mount up and your weapons go back on. Also in CysUI Home, with /cysfish, or a key of your own. New file: restart the game once.",
                  "Fishing: a small card shows your skill, how long the line stays out, your lure and what you caught. Lures can go on by themselves; that is off until you pick it.",
                  "Crate Tracker: shows what each pack for a Waylaid crate would cost you, with the cheapest one in gold. What you carry, or bought and still have in the mail, counts first. Without the Auction House open, the prices come from the last scan of Auctionator or TSM and have a ~ in front.",
                  "Crate Tracker: buys the cheapest packs at the Auction House, one after another. The first click asks for the real price, the second one pays. If it costs more than shown, nothing is bought.",
                  "Crate Tracker: a Fill button puts a whole pack from your bags in a crate, one crate per click. Right-click a crate's name to leave it out.",
                  "Sealed crates: at the trade representative, one button beside the window hands in all of them.",
              },
              improved = {
                  "Nameplates: debuffs are bigger (30 instead of 20 or 22, unless you picked your own size) and the time on them is smaller, so you can see which debuff it is. Debuff icon size goes up to 48 now. Larger time left on the icons brings the big numbers back.",
                  "Nameplates: Name size and Level size, under Look, make the name and level above the bar bigger or smaller. The debuffs move up with them.",
                  "Click-Casting: bind straight from the spellbook. Press Bind from spellbook, point at a spell and press the click you want, with Shift, Ctrl or Alt. Press Done when you're finished. It switches itself off in a fight and when the spellbook closes.",
                  "Click-Casting: the list shows every click by mouse button, so you see what is free. Drag a spell or macro onto a line, press the name of a click to move a binding, and Undo takes back the last change. Target and the menu have a box to pick their click.",
                  "Spellbook: the look of the character window, with square icons on a dark page. A spell your trainer has ready for you has a gold edge.",
                  "Curse and Bane buttons: the button and every spell in its Alt list show the spell's real tooltip.",
                  "Spell Ranks: hover a spell for its real tooltip, with what your Spell Scout guide says about it. Spells the guide calls optional or not worth it yet are tagged and listed last, and the top line shows what the ones worth buying cost.",
                  "Talent window: the look of the character window, and smaller. Talent window size, under Look > Skins, sets how big (75% to start with, 100% is the game's own). With the Talent Planner open it is a little bigger, so its text stays readable.",
                  "Looking For Group window: the whole window has the look of the character and professions windows now, with the tabs as words under it, on all three pages. Mastercraft's Crafters tab joins them.",
                  "Guild window: the card with a member's rank and notes has the CysUI look.",
                  "Spell Scout: when you level up, one pop-up in the look of the Kill Streak shows your new level, talent points and the spells new at that level, and then leaves. Point at a spell for its tooltip. In a fight it waits until the fight is over. Pick its size and time on the Level-Up Spells page, and its place in Layout mode.",
                  "Talent Planner: the question to learn your planned talent is part of the level-up pop-up now, with Learn and Not now under your new level, instead of a window on top of it. The pop-up stays until you answer. A fight hides the question and it comes back after. Spend the point yourself and it goes away.",
                  "Spell Scout: the box doesn't open by itself anymore, also not at your trainer (a switch on the Level-Up Spells page brings that back). /cuilevel and CysUI Home still show it, with everything you skipped.",
                  "The Upgrade module is gone, to keep the UI lighter: no score or armor kit lines on tooltips, no upgrade arrows in the bags, no stat weights page, and no /cysup. The addon Forever Leveling BiS does that job with weights for your spec and level, on its own tooltips and bag arrows.",
                  "Best Dungeons stays, and is a module of its own now: switch it on or off on the Modules page. It still needs Forever Leveling BiS. The file moved: restart the game once.",
                  "The Conflicts window knows AutoCarrot Forever, AV Rep Tracker, Forever Fishing and Cheapest Waylaid Crate Filler.",
                  "The pop-up after an update only lists what it hasn't shown you yet, on any of your characters. The What's new page keeps this update and the one before it.",
              },
              fixed = {
                  "The pop-up after an update showed the whole list again when something was added to it, or when you logged in on another class.",
                  "Loot rolls list: it stayed open long after the rolls were done, for good when the mouse happened to rest on it. It now notices sooner that a roll is over, and a finished item leaves after 8 seconds (Loot page: Keep a finished item). The x also clears items you have picked on already.",
                  "CysUI Home: Runs, Click-casting, Class macros and other settings pages could open as an empty window with only a title.",
                  "CysUI Home: what you open in it looks like a page of the window now, without a box around it, and small ones like Spell Scout are bigger. Raid audit, Family chat, Attune guide and PvP Planner drop their gold lines in there. On their own they all look the same as before.",
                  "Nameplates: Long names on Shorten to initials could still end in dots, for a name of one word or in a fight. The words in front become initials now, and what is left shows whole.",
                  "Class Macros: a macro you deleted or renamed came back at the next login. It leaves the class list now. The question at login also has Take off the list, for old macros you don't want anymore.",
                  "Settings: scrolling a page with the mouse wheel could change a slider under the mouse. It only scrolls now, unless you switch on Mouse wheel changes sliders on the General page.",
                  "Crate Tracker: a crate says Ready as soon as you have one whole pack for it, not only when you have all of them.",
              },
            },
            { version = "0.58.66", date = "2026-12-23",
              added = {
                  "CysUI Home: one window for everything. Your character in 3D, four Favorites with a live line each, every other command under them, and your other characters. Open it with the button that used to open Your Characters, with /cyshome, or with a key of your own (Options > Keybindings > AddOns).",
                  "CysUI Home, Favorites: right-click a command to put it in your Favorites or take it out. Type in the search box and press Enter to open a command.",
                  "CysUI Home, Characters: Rested XP and Gold are one page now, with when you last played each character. Click one to see its gear, currencies and professions. Professions, spec and free bag slots are saved the next time you log in on a character.",
                  "CysUI Home, Items and Currencies: search the gear, bags and bank of all your characters, and see who holds how much of each currency.",
                  "CysUI Home, everything in one window: Best Dungeons, the recruiter, recipes, crates, friends, the fight report, Guild Hall and the other commands now open inside CysUI Home. The Home arrow on top takes you back. Typed on their own (/cysbest, /crt and so on) they still open as their own window. Talent Planner and Spell ranks stay on the game's talents window and spellbook.",
                  "/cui opens CysUI Home, with the settings as its last tab. /cui settings goes straight to them. With the CysUI Home module switched off, /cui opens the settings like before.",
                  "Automation: thank players who buff you. When someone outside your group gives you a buff of 5 minutes or longer, your character thanks them with an emote. Pick Thank, Bow, Salute, Cheer or a different one each time. Off until you tick it on the Automation page.",
              },
              fixed = {
                  "The gold of your other characters could show as 0 because it was saved again while logging out. Log in on each character once to get its gold back.",
              },
            },
            { version = "0.58.65", date = "2026-12-23",
              improved = {
                  "Best Dungeons only lists dungeons for your level now, not Stratholme at level 16. Drops you can wear within 3 levels show too, marked in orange, and a quest reward only counts once you can take the quest. Pick Any level in the new dropdown to see every dungeon.",
                  "Best Dungeons shows the sweet spot levels under each dungeon, only for the roles your class can play, and green when you are in one.",
                  "Best Dungeons leaves out Ragefire Chasm for Alliance and The Stockade for Horde.",
              },
            },
            { version = "0.58.64", date = "2026-12-23",
              added = {
                  "Best Dungeons: which dungeon or raid has the most upgrades for you, with every piece that beats what you wear, who drops it and what it gains you. Pick your spec, dungeons or raids, and the order: most upgrades or biggest gain. Quest rewards you haven't earned yet count too. Open it with /cysbest or the button on the Upgrade page. Needs the addon Forever Leveling BiS.",
                  "Your Characters, Legacy tab: your unfinished Legacy challenges, the ones closest to done first. Point at one to see what is left, Shift-click to link it, and pick a category at the bottom. The line below shows how far the next reward is. /cyslegacy opens it.",
                  "Nameplates, My mob colors: give a mob a color of its own. Target it and press Add my target on the Nameplates page, or type /cysmob. Threat warnings still come first, unless you pick otherwise.",
                  "Guild Recruiter: a new window. Replies, Follow up, Left and Levels are tabs with a count, and a gold dot shows where something is new. Class pictures on every row, this session's numbers on top, and an arrow that folds the window down to its controls.",
                  "Settings: a gold dot now also marks each new setting line on a page, until you close the settings. Pages only get a dot when there is a new line on them; everything else new is under What's new.",
                  "Guild Recruiter, Looking for: recruit only healers, tanks or DPS, or only the classes you pick. Each choice has its own classes and its own message, and only those classes get a whisper. Switch in the recruiter window or in the settings.",
                  "Guild Recruiter: {class} in your messages fills in the player's class.",
                  "Guild Recruiter: chat beside the window: click a player who answered to read the whole conversation and answer there. Messages you type in the normal chat show in it too, and a gold line marks players whose last message you haven't read.",
                  "Guild Recruiter: ready answers: pick one of your own texts from the list, change it if you like, and press Enter. Five answers and a reminder, under Your answers in the settings.",
                  "Guild Recruiter: the /ginvite line to copy now sits at the bottom of that chat. Invite takes you to it.",
                  "Guild Recruiter, Follow up: players who said yes but aren't in the guild yet get their own list, once they're invited, turned the invite down, or an hour went by. Remind types your reminder for you to send. They leave the list when they join, or after 14 days (you pick).",
                  "Guild Recruiter: the line under Recruiting now says what a search found, for example 55 Warrior: all 50 have a guild. Before, it only said Nobody new.",
                  "Bags, for Enchanters: point at glowing gear in Disenchant mode to see what it turns into, how likely each material is and what that is worth. The Disenchant window shows the value of every piece and of the whole list, and a gold coin marks gear that brings more when you sell it. Prices come from Auctionator, TSM or Cys's Auction House; the amounts are averages.",
                  "Disenchant window: a line for this session, with how many pieces you disenchanted and what the materials are worth. Point at it for the list.",
                  "Bags: with two free slots or fewer, partial stacks of the same item go together by themselves when that frees a slot. Not in combat, not with a bank, mailbox, trade or shop window open, and not right after you split a stack.",
                  "Bags: with two free slots or fewer, the slot worth the least gets an orange edge and its price. Quest items, set items, tools, reagents, pinned items and your keep list are never marked, and nothing is destroyed by itself. Both have a switch on the Bags page.",
                  "Tooltip: what a full stack sells for, on everything that stacks (switch on the Tooltip page).",
                  "Nameplates: your target now has gold marks on both sides and is only a touch bigger than the rest. A Target size slider sets how much (Nameplates page, Target and mouse).",
                  "Guild Recruiter: the welcome message for new members now goes out by itself a few seconds after they join, also while you're AFK. Before, it waited for your next key press and could show up minutes late.",
                  "Guild Recruiter: remembers who was removed from the guild. They are not whispered again, and a red removed before note shows when they answer, leave again or join. It counts removals seen from now on, plus the ones still on the Left the guild list.",
                  "Guild Recruiter: works with the do not invite list in Cys's Guild Hall: nobody on it gets a whisper, and a red note shows if they answer or you invite them.",
                  "Ready Check Window: on a ready check, one row per player with ready or not, Fortitude, Mark, Intellect, flask (or how many elixirs) and buff food. A red x is missing, a grey ? is a buff the game keeps hidden. It opens when you lead or assist (or always, or never: Warnings page). /cysready opens it at any time.",
                  "Group loot: all Need / Greed rolls in one list. Each item shows your buttons, who picked what so far, and then who won with which roll. Point at an item for everyone's roll. Prefer the boxes? Show rolls as: A box per item (Loot page).",
                  "Profiles: your settings are backed up by themselves before an import, before a reset and before an update. Pick a backup under Profiles, Backups and press Put it back. There is a Back up now button too.",
                  "Bags: type boe in the search to find gear that isn't bound yet, or boe sword to narrow it down.",
                  "Minimap: a dropdown for where the new mail icon sits, and a button that shows it for a few seconds.",
                  "Party and raid frames: tank and healer icons now show up without anyone setting a role. Cys's UI goes by the game's role, Main Tank, what other Cys's UI users share, and the talents of players near you (looked at out of combat). They are bigger too, with a size setting (Raid Frames page).",
                  "Raid frames: mana bars for your healers, in every raid size. Two dropdowns on the Raid Frames page pick who gets one (healers, everyone with mana, nobody) and in which sizes. Until now it was everyone with mana, in 10-man only.",
                  "Friends window, Raids tab: a Role check button for the leader and assistants, and a Role dropdown when you right-click a player. /cysraid roles lists who counts as tank or healer, and why.",
                  "Flight Timer: point at a stop on the flight map to see how long the flight takes.",
                  "Action Bars and Cys's cooldown bars: your main hand swing runs as a light sweep over Heroic Strike, Cleave, Maul and Raptor Strike, so you see when they land. Switch: Action Bars page.",
                  "Warnings: unspent Legacy points, at login and when you gain a Legacy level.",
                  "Conflicts: EllesmereUI is on the list. Only the parts you have switched on are compared, and only those are switched off if you pick Cys's version.",
                  "Nameplates: a Style dropdown at the top of the page. Raid shows more on each plate and is the new standard, Clean is the look from before, and every part has its own setting below.",
                  "Nameplates: crowd control (Polymorph, Sap, stuns and the like) shows as its own larger icon beside the plate, whoever cast it.",
                  "Nameplates: the mob's own buffs show beside the plate. Pick the important ones (enrages, shields, short buffs), every buff, or off.",
                  "Nameplates: colors for bosses, strong mobs and casters in dungeons and raids. Threat colors always come first. Everywhere and off are choices too.",
                  "Nameplates: when someone interrupts a cast, the cast bar says who for a moment, in class color.",
                  "Nameplates: mobs in combat get a slightly bigger plate. Enemies out of your reach fade, and so do enemies that aren't in the fight while you are.",
                  "Nameplates: when a boss fixates or channels on someone in your group, the player's name shows under its cast bar in class color. If it's you, the plate gets a red edge and says ON YOU. A dropdown shows it for every cast, or turns it off (Nameplates page, Casts).",
                  "Warnings: Fixated on you. A big orange box above the other warnings while a boss's fixate is on you, with the time running down. Its sound stays off while BigWigs is on, which plays its own.",
                  "Nameplates, target and boss frames: pick which raid debuffs show big from anyone. Each group (armor, Faerie Fire, curses, Judgements and more) can be big, small or off (Nameplates page, Debuffs).",
                  "Roll Tracker: +1 switch on the roll window, for raids. Main spec winners go behind people who haven't won tonight. Right-click a row to correct someone's count.",
                  "Roll Tracker: raid attendance. Every boss pull in a raid saves who was there. Open it with the people button in the window header or /crt att, and copy it as CSV.",
                  "Friends window: manage your raid on the new Raids tab. The leader and assistants drag players to another group, or onto someone to swap them, out of combat. Right-click a player for whisper, leader, assistant, main tank, main assist, master looter, focus and remove. Loot rules, Ready check and Convert to raid are there too.",
                  "Friends window: the Raids tab also has the raids and dungeons this character is saved to, bosses down and when each one resets. Point at one for its boss list, Shift-click to link it in chat.",
                  "Bags: a Disenchant window for Enchanters. The Disenchant button opens it next to your bags and your gear glows: click the pieces you want gone to put them on the list, then one button disenchants the next one on it, click after click. Only what you put there, never anything else.",
                  "Unit Frames: portraits on the player and target frame. Pick 2D, 3D or the class icon for each, and the side they sit on. Off until you turn them on (Unit Frames page).",
                  "Warlock: a Curse button and a Bane button. Hold Alt and point at one to pick another Curse or Bane, in combat too, and it stays on the button. The list opens below the button, or above it when something is in the way (or pick a side yourself), and the tooltip stays clear of it. The settings page makes a macro for each, so they work from your action bars. Settings: Class > Warlock > Curses & Shards.",
                  "Resource Bar: Druids get a slim timer bar for each bleed they have on the target. Your own Buffs bar sitting on the Resource Bar moves up to make room and drops back down when the bleeds are gone. Show them above, under or not at all (Resource Bar page).",
                  "Warlock: a Soul Shard limit. Switch it on or off and pick how many to carry. Over the limit a strip shows at your open bags, and each click destroys one shard. Nothing is destroyed without a click.",
                  "Consumable Bar: on top of the bags, click the thin strip along the edge of the bags to fold the bar down into it, and again to bring it back. It remembers how you left it.",
                  "Talent Planner: knows the Talented legacy perk. Levels in the plan start one level earlier per rank (5/5 = first point at level 5). A Talented perk dropdown lets you plan for a character with a different rank.",
              },
              improved = {
                  "Nameplates: up to 8 of your debuffs instead of 5, centered over the plate, with larger times. Other players' raid debuffs are bigger too. Counts, sizes, alignment and a wide icon shape are settings (Nameplates page, Debuffs).",
                  "Nameplates: health can show one decimal (Health text on the bar).",
                  "Nameplates: the quest sword is looked up once per kind of mob instead of on every plate, which means less work when a pack comes into view. It sits left of the plate while buffs and crowd control use the right side.",
                  "Warriors: Sunder Armor and Expose Armor now sit big at the front of the debuffs on nameplates, the target frame and boss frames, whoever put them on. If your Sunder won't go on, you can see the Rogue's Expose Armor right there.",
                  "Settings: the New page and the gold dots in the sidebar show this version's new things again, and a dot comes back when a page gets something new. New things for one class only show on that class.",
                  "Quest Tracker: with This zone only on, the XP line at the bottom counts just this zone's quests and says Zone instead of Tracked.",
                  "Talent Planner: a plan stops at 51 points, the most you can have at 60.",
                  "The gear picker is gone (the box at the mouse when you used a sharpening stone, armor kit or enchant), with its switch on the Automation page. Click the item in your character window as usual.",
                  "Roll Tracker: in raids the top roll now waits for your Award click. Click another row first to give it to them. Parties still announce by themselves.",
                  "Roll Tracker: Re-roll takes the last award back and calls the item again.",
                  "Roll Tracker: an item link in raid chat only starts a roll when the line also says roll (or MS / OS). Alt-click works as before.",
                  "XP / Reputation bar: at level 60 a click now opens the Character window, where Reputation is a tab. Opening the Reputation tab directly could cause blocked-action errors on the world map.",
              },
              fixed = {
                  "Guild Recruiter: searches in crowded level ranges no longer spend minutes on level by level and letter by letter when everyone listed already has a guild.",
                  "Nameplates: your target's plate could get far too big. The game enlarges it by itself and shrinks all the others with distance, on top of Cys's own target size. Now all plates are the same size and only the Target size setting counts.",
                  "Settings: value boxes are wide enough for their text. Count members seen in the last (Guild Recruiter) showed only days, without the number.",
                  "Guild Recruiter: whispers failing with \"The game is refusing whispers sent by addons\". The message was over the game's 255 characters once the player's name and your guild were filled in. It now shortens the name to fit, and the settings page shows the length.",
                  "Guild Recruiter: searches in crowded level ranges find more players. The game lists 50 at most and Cys's recruiter didn't notice when a list was full, so it kept seeing the same people. Full ranges are now searched again by class, then by level, then by letters in the name.",
                  "Minimap: the new mail icon didn't show. Cys's UI now draws its own in the map's top right corner, with who the mail is from when you point at it.",
                  "Druids: the mana bar on party and raid frames stays when they shift, and a shifted Druid healer low on mana gets a warning too.",
                  "Nameplates: pets of enemy players no longer turn orange as a loose mob while you are a tank.",
                  "Roll Tracker: a late /roll no longer starts the same item over after it was awarded. It's listed as too late.",
                  "Roll Tracker: a /roll in a raid with no item called no longer opens the window or starts a timer.",
                  "Roll Tracker: two players with the same first name no longer count as one.",
                  "Roll Tracker: long soft res lists no longer make a chat line too long to send.",
                  "Game menu: pressing Esc in combat no longer gives a row of blocked-action errors about the Cys's UI button.",
                  "World map: closed a gap that could get quest pins blocked in combat (SetPassThroughButtons) after clicking the reputation bar.",
                  "Edit Mode: Blizzard's cast bar, durability figure and XP bars are now hidden in a way that doesn't interfere with the game's own layout, a likely cause of the Auras cannot be accessed warning.",
              } },
            { version = "0.58.63", date = "2026-12-17",
              added = {
                  "Fight Report - Timeline: a tank view. Pick Tank in the new Show dropdown: the tank's damage taken on top with a strip for who had aggro, and everyone's threat as a line per player below it.",
                  "Fight Report - Timeline: Threat in the same dropdown, for any player. Bright bars are the moments they had aggro, and a Had aggro number shows how much of the fight that was (kept with saved boss tries).",
                  "Druid Buffs: a small strip for Mark of the Wild, Gift of the Wild and Thorns that only shows when one is needed, and never in combat. Click casts Gift when three or more people need it, else Mark on the next person. Thorns is for people marked as tank, and for you in the open world. On a ready check it shows earlier, so it doesn't drop in the pull. Settings: Class > Druid.",
              },
              improved = {
                  "Fight Report - Timeline: a Show dropdown right on the page for damage, healing, damage taken, threat and tank. The second graph can also show group damage taken, group healing or another player next to the tank.",
                  "Fight Report - Compare: both players' bars show at once, each in their class color. A spell you both have splits the row, yours on top and theirs below. Two players of the same class get two shades.",
                  "Fight Report - Targets: a new column for how much of the group's damage to an enemy was that player's.",
                  "The Details! Skin is gone, with its page and its switch. Cys's Damage Meter does that job now. Details! itself still works next to Cys's UI, in its own look.",
              },
              fixed = {
                  "Fight Report - Targets: all damage was listed as Melee. The game gives one number per player and enemy without the spells, so now the spells only show when there was one enemy.",
                  "Class Macros: no more asking at every login about Cys Bandage, Cys Drink, Cys HP Potion and the other macros Cys's UI writes itself. They follow each character's own bags, so they are no longer shared. The CT_ totem macros are left out too.",
                  "Trinkets: attached to the player frame (or any other element), the buttons now move with it every time: when you drag it, when it slides aside for the cooldown bars, and when its size or the UI scale changes.",
                  "Cys's Bags: closed a gap that could block right-clicking items in your bags after a visit to the bank, with a message about CysUI and a protected function, until you reloaded.",
                  "Missing list: no more flashing Fortitude and Mark of the Wild while you have Prayer of Fortitude or Gift of the Wild. In raids the game can hide buffs between fights too, and a hidden buff was read as a missing one. Now only buffs the game lets the UI read are called missing. The same goes for flask, food and the Buff Helper.",
                  "Buff Helper: it could not see which spells you know on WoW Forever, so it never showed a button. It is now only listed for Priests, Mages and Paladins; Druids have their own strip.",
              } },
            { version = "0.58.62", date = "2026-12-16",
              improved = {
                  "Professions window: the look of the character sheet. Near-black with thin dark edges, and your professions are words under the window instead of big icons on its side. The skill bar is flat with the numbers on it, the recipe list is quieter with the open recipe marked, and icons are square with an edge in the color of the item.",
                  "Professions window: the Overview shows every profession on a card of its own. Buttons that other addons add (Mastercraft, TSM, ProfPlanner) go flat and stay where they are, and the Guild Hall button joins the words under the window. Switch: Skins > Professions window.",
                  "Data bars (main bar, minimap bar and both bottom panels): the new near-black look. Grey labels, white numbers, a gold clock and no dividers. Other colors only show state: durability, full bags, high latency.",
                  "Data bars: the first item starts at the left edge, the last one ends at the right edge, and the space between them is even. All items on a bar share one text size, and an item lights up under your mouse.",
                  "Data bars: the combat timer is shorter (3:12), white during a fight and grey after it.",
                  "Damage Meter: enemy players are left out in battlegrounds, from the rows, the ranks, the group total and the Fight Report. Enemy damage taken still lists them. Ranks and the group total can wait until the fight is over, because the game locks the numbers until then.",
              },
              fixed = {
                  "Chat: replying to a whisper in a battleground, dungeon or raid no longer gives errors.",
              } },
            { version = "0.58.61", date = "2026-12-16",
              added = {
                  "Warnings (Frames & Combat > Warnings): one spot and one look for everything that warns you. Big and orange means act now, everything else is a small line. At most three show, the most urgent on top. The thin line at the bottom runs down with the time left; a full line stays until the problem is gone.",
                  "Warnings for tanks: a mob you lost that no tank has and who it is on, a taunt that failed, your co-tank died, you are losing your target, and your co-tank has it.",
                  "Warnings for everyone else: you are about to pull your target off the tank, and you pulled it.",
                  "Warnings: your kick landed or missed, your last healing or mana potion is used, and your raid leader's raid warnings in the same look.",
                  "Missing list: between pulls in dungeons and raids, and on every ready check, a short list of what you are missing - group buffs, flask, buff food, potions and reagents running low, worn gear. Nothing missing, nothing on screen.",
                  "In combat: a red edge around your player frame for as long as the fight lasts, and a short line when you enter and leave combat. Switches: Unit Frames, and Warnings > In and out of combat.",
                  "Window style: Clean, a cooler near-black look with thin dark edges on every window, bar and panel. Your Border color now colors what matters: what is selected, switched on or under your mouse. Everyone on the standard look moves to it once; the brown look is still there as Warm (Skins > Window style).",
                  "Weapon Swap: drop a weapon or shield straight onto the on-screen box to change a set. The spots light up while you hold one, on the settings page too, and a shield finds the off hand by itself.",
                  "Minimap: the zone name sits inside the top of the map. Put it back above the map, or hide it, under Minimap > Zone name.",
                  "Chat: a Background slider sets how dark the chat window is.",
                  "Warnings page: pick Big, Small or Off and a sound for each warning. Show examples (or /cuiwarn) plays them.",
                  "Cooldown Manager: every bar has a Shows box. Pick the stances or forms the bar is for, your primary or secondary talents, or a talent you need to have (or not have). Make one bar for Cat Form and one for Bear Form, and each comes up by itself.",
                  "Cooldown Manager: a single spell can follow a talent too. Click its icon under Your bars.",
                  "Flight Timer: a Land button on the card asks to land at the next stop. In a vehicle the same spot shows a small card with a Leave button.",
                  "Reputation bar at level 60: the XP bar turns into a reputation bar in the same spot, with the standing as its color. It shows the reputation you watch, or the last one you gained. Point at it for what is left and what you gained this session, click it for the Reputation window. Options: Items & Leveling, the XP & Reputation tab.",
                  "Kill Streak (Frames & Combat > PvP): a pop-up when you land a killing blow on an enemy player, with the name in class color. Kill again without dying and the multiplier climbs: x2, x3, x4. Kills close together get their own name, from Double Kill up, and a thin line shows the time left for the next one. Dying ends the streak, and your best one is kept. Only your own killing blows count, in the world and in battlegrounds. /cuikill test plays an example. New file: restart the game once.",
                  "PvP Timers: who wins the battleground, when, and with what score, worked out from the points, the bases held and the ones being taken right now (Arathi Basin, Darkspear Islands).",
                  "PvP Timers: how many bases you have to hold to win from here.",
                  "PvP Timers: when the flags are back after a capture (Warsong Gulch, Darkspear Islands), and how long the enemy boss keeps his buff in Alterac Valley, with one stack less for every tower you burn.",
                  "PvP Timers: the game's red countdown bar before a battle has the Cys look and its own spot in Layout mode (Battle and pull countdown). A group's pull countdown uses the same bar. Or show the start with the other timers: PvP Timers > Battle start countdown.",
                  "PvP Timers: the taskbar icon flashes when a queue pops, and you hear it even with sound effects off.",
              },
              improved = {
                  "Settings window: rebuilt in the new near-black look, larger and solid, so nothing shows through it. Every page has the same shape now: the name of a setting on the left, its switch, list or slider lined up on the right.",
                  "Settings search: shows the setting it found under each page, jumps to it when you click and puts a frame around it.",
                  "Settings: the Modules page is one short line per module (point at one for the full text), the Profile list moved to the bottom bar, and a small gold dot marks what is new.",
                  "Settings: text fits in every font, the wide game font too.",
                  "Nameplates settings: the threat colors of your role are shown as colors.",
                  "Leveling tools step aside at level 60: Kill Tracker, Dungeon Runs, Level-Up Spells, Spell Ranks, Talent Planner and Quest Starter no longer load on your level 60 characters, so their windows, Layout mode boxes and settings pages are gone there. Alts keep them. Want one back at 60? Turn it on under Modules > Leveling tools.",
                  "Vehicle Exit is part of the Flight Timer now: one card, one box in Layout mode. If you had Vehicle Exit switched off, the button stays off.",
                  "Bags: the Disenchant button no longer disenchants anything by itself. Left-click it and the items that can be disenchanted glow; left-click the ones you want gone, right-click one to keep it for good. Closing your bags or entering a fight turns the mode off, and a click right after items move in the bag is ignored.",
                  "Combat Text (Frames & Combat > Combat Text): Game, Frame and Scrolling Combat Text are one module with one page. For hits on you and for hits on your target, pick rising numbers, one still number, both or off. Your old choices carry over.",
                  "Combat Text: new look. Softer colors, commas in big numbers, crits that stand out, and a partly blocked hit says Block. The numbers line up on the inner edge of your player and target frames and start above trinkets, buffs or anything else you placed there. If you never changed their size, they are a little bigger.",
                  "Combat Text: the still number now sits above the frame instead of over the name. The middle of the health bar is still a choice (Still number > Position).",
                  "Combat Text: with rising numbers on, heals and hits on a friendly target show as one still number above the target frame.",
                  "Combat Text: switching the module off gives the game's own numbers back after a reload. Its spots in Layout mode only show while you use them.",
                  "Alerts, Pull Warning, Battle Shout, Missing Buffs and Durability no longer have five boxes of their own: they all show in the Warnings spot, with one box in Layout mode. Alerts you had switched off stay off.",
                  "Deaths: in a raid only tanks and healers show. Everyone is a choice on the Warnings page.",
                  "Druid mana in Bear and Cat Form is now a thin blue line along the bottom of your health bar, like the cast line, with the number next to your health. It used to be a separate bar that could end up beside the frame instead of under it. Other mana classes can have the line too. Pick it under Mana Tick > Your mana.",
                  "Friendly NPCs no longer get a full nameplate when you walk up to them: just the name. To have the plate back, pick Full plate with health under Nameplates > Friendly NPCs.",
                  "Cooldown Manager: on a Buffs bar the buffs that are up now sit side by side in the middle of the bar, and close up when one runs out. They used to keep a gap for every buff that was not up.",
                  "Settings: dropdowns no longer cover the end of their label when you use a wide font.",
                  "Cooldown Manager: Dire Bear Form counts as Bear Form, so what you set for Bear Form carries on when you learn it.",
                  "Battle Shout for other classes: 'Ask your Warrior for Battle Shout' no longer shows while your group role is Healer.",
                  "Battle Shout missing only shows during a fight now and stays until you shout. Out of combat you have no rage for it, so it was only in the way. Pick another time under Warnings > Battle Shout line shows.",
                  "Weapon Swap box: the set you wear is in color inside a gold frame. The other set is grey with your key on it.",
                  "XP and reputation bar: easier to read. Larger text with a soft shadow instead of an outline, flat colors, and the slim bar on the action bars is a touch taller.",
                  "Chat: the tabs sit in one strip on top of the window instead of floating above it. The open tab is gold with a line under it, the others are grey, and Copy moved to the end of the strip.",
                  "The data panel under the chat is exactly as wide as the chat window.",
                  "Minimap: the new mail icon sits inside the map's top right corner.",
                  "Layout mode: everything moves and sizes by single pixels now. Click a box and use the arrow keys (Shift for 10), press - and + in the panel, or type the exact number. Width, height and scale used to jump in steps of 10, 2 and 5, and rounded what you typed.",
                  "Layout mode: dragging only snaps when you are close to a line or another box. Hold Shift while dragging to turn snapping off.",
                  "Layout mode: the Micro Menu has no box while it opens from the Menu button, and a left data panel you place yourself stays where you put it.",
                  "Nameplates: the whole name shows with the level right after it, in dungeons too, where long names used to end in dots. Shorter choices are under Nameplates > Long names.",
                  "Damage Meter: when a player's full name does not fit beside the numbers, the first name shows instead of a cut-off one.",
                  "Settings: longer notes stay inside their card when you use a wide font.",
                  "PvP Timers: bases, towers and graveyards are read from the map instead of chat lines. They work in every language, include Darkspear Islands, and keep their time through a /reload. If one was already being taken when you joined, the bar shows the longest it can still take.",
                  "PvP Timers: new look to match the Warnings, with an icon on every bar. Their standard spot moved to the right, so they no longer sit behind the Warnings. A spot you picked yourself stays.",
                  "Addon conflicts: Cys's UI asks which timers you want when Capping is also on.",
              },
              fixed = {
                  "Battlegrounds: the chat repeated 'players have joined the battle' without end and errors piled up at the start of a match. The short channel names caused it and work in a different way now.",
                  "Chat: hiding the join and leave lines of a battleground also hides the game's own count of players joining.",
                  "Unit Frames: switching off Dock target of target, or Sit beside the target frame for the co-tank, could stop with an error.",
                  "Weapon Swap: two sets that share a weapon (sword and sword, sword and shield) were mixed up. The key could put on the set you already had on, and the box marked both sets as worn. Both hands count now.",
                  "Weapon Swap: a press that the game ignored in a fight no longer puts the key out of step. It checks what you are wearing on every press, and it acts the moment the key goes down.",
              } },
            { version = "0.58.60", date = "2026-12-16",
              added = {
                  "Boss frames (new, Frames & Combat > Unit Frames, Boss & Co-tank tab): a frame for every boss of the fight with its raid mark, percent, who it is hitting, your own debuffs beside it and its cast under it. The bar takes your nameplate threat colors. Blizzard's boss frames are hidden while these are on.",
                  "Co-tank frame (new, same page): when you are a tank and the group has another one, his health, what he is missing, a blue line while something is on him, and his debuffs big beside him with stacks and time. Click it to target him. It can also show for every role, or never.",
                  "Focus frame: a cast bar under it, colored by your interrupt.",
                  "Your cast bar: the whole cast time beside the time left, your lag in red at the end, time lost when you are hit, a mark for every tick of a channel, and a short green blink when the spell goes off. Each has its own switch.",
                  "Cast Bar page: choose where your cast bar sits - under your frame, as a thin line along the bottom of your health bar, or in its own spot. The target's can sit under the target frame or in its own spot.",
                  "Enemy casts you can't interrupt are dark red (target, focus, bosses and nameplates), when the game says so.",
              },
              improved = {
                  "Player, target, target of target, pet and focus frames: a clean new look that matches the party and raid frames. Name top left, percent top right, missing health on you and on friends, dark red behind the health under 35%. Your sizes and spots stay. The older look is one dropdown away (Unit Frames > Frame look).",
                  "Target frame: your threat sits inside the frame in words, Tagged shows when someone else has the mob, and a short mark shows Execute range.",
                  "Target of target: a line on top shows who has the mob - green you, yellow you are losing it, blue your co-tank, orange loose. Its percent now keeps up during the fight.",
                  "Player frame: crossed swords in combat or a moon while resting, right beside your name.",
                  "Cast bars sit under your frame and the target frame unless you placed them yourself.",
                  "Nameplates: the co-tank color asks the other tanks' own threat, so it also works where the game hides who a mob is looking at.",
              } },
            { version = "0.58.59", date = "2026-12-16",
              added = {
                  "Inspect window: rebuilt to match the character sheet, and wider, so item levels and enchants no longer cover the character. Word tabs under the window, colored enchant names, and tidy PvP and Guild tabs.",
                  "Inspect window: a stats side with their average item level next to yours, points per talent tree (when the game shares them), enchants done and missing, set pieces, and the stats their gear adds up to. The small arrow folds it away.",
                  "Raid and party frames: a new look built for healing. A debuff you can remove gives the frame a thick outline, a wash of color and the debuff's icon; the space behind the health turns dark red below 35%; a red strip on top means they have aggro and are not a tank; your target has a gold outline.",
                  "Raid and party frames: your own heals on each player sit small in the corner, and big cooldowns (Shield Wall, Last Stand, Blessing of Protection, Ice Block...) and resurrections on the way show as one icon.",
                  "Raid and party frames: choose class colored bars or dark bars with class colored names. Raid groups can be rows or columns, and you can show yourself in the party frames (Unit Frames > Party).",
                  "Raid Debuffs (new, Frames & Combat > Nameplates tab): the raid debuffs on your target from anyone in the group - Sunder Armor, Faerie Fire, the Warlock curses, Judgements, the spell vulnerabilities, Demoralizing Shout, Thunder Clap, Hunter's Mark and more - as spell icons with the target frame, with stacks and time left. An icon only shows while that debuff is up, and it keeps working in combat.",
                  "Target frame: debuffs now sit under the frame and its cast bar. Yours are big and always in the same order (Warrior: Sunder Armor, Thunder Clap, Rend, Demoralizing Shout), with stacks in gold and the time left, which turns orange for the last 5 seconds. Other players' debuffs sit small below them: all of them in a party, the raid debuffs in a raid. Size, what shows and the old spot above the frame are under Unit Frames.",
                  "Combo points (Rogue, and Druid in Cat Form): five blocks on top of the Resource Bar, always exactly as wide as the bar. Red as you build, all green at five points. They can stay up the whole time or show only with an enemy targeted. Put them above or under the bar, small above the target frame, or turn them off under Resource Bar.",
                  "Target frame: Druids have their own debuff order now - Rake, Rip, Pounce, Lacerate, Faerie Fire, Demoralizing Roar, Moonfire, Insect Swarm - big, with the time left.",
                  "Bags: a second layout, One bag. Every slot in one compact grid with no sidebar and no scrolling: the window is always exactly as big as your bags. Pick it with the gear in the bag window or under Items & Leveling > Bags. Categories stays the default.",
                  "Bags, One bag: choose the number of columns, keep equipment sets together under the grid or in their slots (a color strip shows the set, click a set name to light it up), show every empty slot or one slot with the number free, split the grid by bag, put a gold dot on new items and fade grey junk. Pinned items come first, and the key next to the bags shows your keyring.",
                  "Nameplates: a small row of raid debuffs from anyone above your own debuffs (same list as Raid Debuffs), or every debuff from everyone. Pick it under Other players' debuffs.",
                  "Nameplates: tanks see a yellow bar when they are losing a mob and a blue bar when another tank in the group holds it (group role Tank or raid main tank). Damage dealers and healers see a yellow bar when they are about to pull.",
                  "Nameplates: a thin white edge on the plate under your mouse, and a spark on the cast bars.",
                  "Damage Meter: the Fight Report, one big window with everything about a fight. Right-click a player in the meter (or a window's title) after the fight, type /cysmeter, or set a key. Pick any fight at the top, and damage, healing, damage taken, absorbs, interrupts or dispels.",
                  "Fight Report - Overview: every player with DPS, damage, HPS, healing, absorbs, damage taken, avoidable damage, interrupts, dispels and deaths. Click a heading to sort.",
                  "Fight Report - Spells and Targets: each spell with amount, per second, share and overkill, and for yourself how often you cast it and the average per cast. Click a spell for the enemies it hit, or a target for the spells.",
                  "Fight Report - Compare: two players side by side, spell by spell, or yourself against your earlier tries on the same boss.",
                  "Fight Report - Timeline: damage, healing or damage taken through the fight for any player and the whole group, with deaths and your long cooldowns marked.",
                  "Fight Report - Group hits, Enemies and Deaths: what hit the group and who stood in it (avoidable damage is tagged), who damaged which enemy, and the last hits before every death.",
                  "Fight Report - Bosses: every boss try is saved for this character and stays after you log out, with kill or wipe, length, group DPS, your DPS or HPS and your personal best. Keep 10, 25 or 50.",
                  "Damage Meter: one line in your own chat after every boss with your DPS or HPS, your rank and your best so far.",
                  "Damage Meter: any table of the Fight Report can be sent to raid, party, guild, officers, say or your target.",
                  "Damage Meter: optional - show Deaths after a wipe until the next pull, and reset the meter in a new instance (never, ask or always).",
              },
              improved = {
                  "Raid frames: names have their own line and shrink a little before they get cut. Every group is one row of five, and the mana bar on 10-man only shows for mana users.",
                  "Party frames: name, missing health and percent on clear lines, with the debuffs you can't remove beside the frame with their time left.",
                  "Raid frames: lighter on your frame rate in big fights, since each change only updates the part it touches.",
                  "Character window: a cleaner sheet. Near-black with a thin dark edge, word tabs under the window instead of the big icons on the side, your average item level big above the stats in the color of your gear, and stat numbers in the color of their group. Enchant names take the color of what they give (stats green, defense blue, hit and haste lavender, named ones like Crusader amber), a missing one is red. The zoom and turn buttons moved to the top corner, so they no longer cover your character. To go back to the older look, untick Character: clean sheet look under Skins and reload.",
                  "Nameplates: mobs keep their normal color while you are alone without a pet. The orange warning (it's on you) only shows when someone else could be holding it.",
                  "Nameplates: easier to read. Mob names are white, health numbers are white and sit on the right, and the bars have the same soft shading as the unit frames.",
                  "Nameplates: your target has one clear gold edge. The side marks are off now and can be ticked back on.",
                  "Nameplates: all your own debuffs sit together in the big row. The small row above is only for other players' raid debuffs.",
                  "Nameplates: debuff stacks are gold on the corner of the icon, so they no longer cover the time.",
                  "Nameplates: the Execute mark is a thin line that no longer runs through the numbers.",
                  "Bags: sorting is much faster and no longer drops your frame rate. Many items move at once and the window is redrawn one time at the end.",
                  "Bags: opening the bags, looting and moving items is lighter on your frame rate too.",
                  "Bags: sorting keeps each equipment set together and follows the category order of your sidebar.",
                  "Bags: in combat, the slots you can see keep up with what you loot and use.",
                  "Battle Shout warning: a new, calmer look with the spell icon on a dark plate instead of big red letters.",
                  "Combat text: each hit shows once. When Scrolling Combat Text already shows the hits above a frame, the number on that frame is left out (Frame Combat Text: Same hit scrolling).",
                  "Target of target: sits at the top right of the target frame, and hides while you are alone without a pet, since an enemy's target is always you then. Both can be changed under Unit Frames.",
                  "Group Threat list: hidden while you are alone (one-time change; you can tick it back on).",
                  "Battle Shout warning: sits higher on the screen, away from the nameplates (only if you never moved it).",
                  "Nameplates: the settings page is sorted into Threat, Debuffs, Casts, Target and mouse, Look and Extras, and every choice is now a dropdown.",
                  "Nameplates: the Warrior row (Sunder Armor, Thunder Clap, Demoralizing Shout from any Warrior) is now part of the raid debuff row, for every class.",
                  "Damage Meter: bars glide to their new length and have a soft shade. New choices for the bar texture (also those shared by other addons), short or full numbers, class or spec icons, and each player's share in % after the fight.",
                  "Damage Meter: your own spell breakdown shows how often you cast each spell.",
                  "Damage Meter: chat reports have 3 to 25 lines, include each player's share, and can go to officers or whispered to your target.",
                  "Damage Meter: during a fight, other players' spell breakdowns open in more cases.",
              },
              fixed = {
                  "Raid frames: the missing health number shows again, also in combat.",
                  "Raid frames: a player who was just resurrected gets their class color back right away. Before, the frame could stay grey.",
                  "Raid and party frames: the dispel outline goes by the cures you know yourself. Before, it could light up for debuffs only someone else in the raid can remove.",
                  "Combo points: the marks above the target frame now change as soon as your points do, also in combat.",
                  "Damage Meter: DPS and fight length are right again when the game's own fight clock has been running for hours. Mid-fight the DPS part is left out until the fight ends; before, it showed a long number like 0.31003967043027.",
                  "Bags: a second copy of an item from one of your equipment sets is no longer shown as part of the set. Only the copy the set uses is; the spare sits with your other gear.",
                  "Bags: the close button on Cys's Bags works in combat.",
                  "Bags: recipes for Bind on Equip items are listed with your trade goods instead of under Bind on Equip.",
                  "Bags: the Disenchant button and DE mode now cast when you click.",
                  "Damage Meter: new windows no longer open on top of each other.",
                  "Damage Meter: hits that landed in the same instant are in the right order in the death recap.",
                  "Cooldown Manager: stances and forms keep their own icon while you are in them, in a spell's options and on the stance icon. Before, the form you were in showed as a blue swirl.",
              },
            },
            { version = "0.58.58", date = "2026-12-09",
              added = {
                  "Trinkets: attach the trinket bar to another element (a cooldown bar, your player frame, an action bar...) from /cui > Trinkets, or with Attach to in Layout mode. It moves with that element; since the trinket buttons are secure, it catches up after a fight if that element moved during one.",
                  "Cooldown Manager: new \"Buffs added by ID while not up\" choice - full color (new default), faded or dim and grey like before.",
              },
              fixed = {
                  "Cooldown Manager: a spell can now go on more than one of your bars (once per bar), so you can track its cooldown on one bar and its buff on another. Before, a spell on any bar of the same type was left out of the + list.",
                  "Bags: the bag key opens and closes Cys's Bags in combat again. Before, the game blocked it (\"CysUI tried to call the protected function CysBagsFrame:Show()\"), and dying in combat or pressing Esc could throw the same error for Hide. In combat, Esc and the bag bar buttons leave the bags as they are; use the bag key.",
                  "World map: another source of the blocked action error (SetPassThroughButtons) when opening the map in combat. The Menu button on the Micro Menu and the Cys's UI button under the game menu (Esc) were opening or closing the game menu from Cys's UI code; they now click the game's own (hidden) Menu button instead. In combat the Cys's UI button opens the settings and leaves the game menu open.",
                  "Guild Recruiter: when the game refuses whispers sent by addons (\"Chat message limits exceeded\"), you send them yourself instead: click \"Click to whisper Name\" in the window and the whisper is typed into your chat, press Enter. Before, those players were dropped and found again on every /who, which is why the same names kept cycling. Every 10 minutes it tries sending by itself again.",
                  "Guild Recruiter: new setups wait 20 seconds between whispers (was 10).",
                  "Guild Recruiter: players it can't whisper for another reason are skipped for the session. The count shows in red in the window, the first one says why in chat, and the recruiter stops after 10 in a row.",
                  "Guild Recruiter: the status line no longer runs under the Stop button.",
                  "Guild Recruiter: your own name no longer shows under Also recruiting.",
                  "Chat: battlegrounds no longer flood chat with \"has joined the battle\" / \"has left the battle\" lines. Switch under /cui > Chat if you want them back.",
                  "Skins: Guild & Communities - clicking a guild member opens their details popup again (and right-click works). The skin was moving the member list, which made the game block those clicks.",
                  "Nameplates: enemy and friendly players are class colored again in PvP. Plates no longer turn into blank white bars with no name when the game locks a player's info in combat, and threat coloring no longer paints players orange.",
              },
              improved = {
                  "Nameplates: new \"Friendly players\" choice under /cui > Nameplates. \"Hide\" makes friendly player plates invisible and click-through, but they stay on, so addons that read nameplates (like Manners) still find those players. Keep friendly plates turned on (Shift+V) for this.",
                  "Nameplates: friendly NPCs you can't attack (quest givers, vendors, guards) now show just their name, no health bar. Pick \"Full plate with health\" under /cui > Nameplates > Friendly NPCs to get the bar back.",
                  "Heal Advisor: runs on WoW Forever's own rank data, the same numbers as the ForeverChanges downrank calculator: base heals, mana, learn levels and each rank's share of bonus healing. Downranking now follows Forever's rule: a rank keeps all its bonus healing for 17 levels after you learn it, then loses 5% a level, down to 10%. The old Classic level-20 penalty is gone, and Regrowth, Prayer of Healing and Healing Touch's top ranks use their correct shares.",
                  "Heal Advisor: the Ranks tab tooltips show the level each rank stops getting full bonus healing, Regrowth's heal over time and Chain Heal's total across all targets.",
              },
            },
            { version = "0.58.57", date = "2026-12-08",
              added = {
                  "Class Macros: General macros named after a class (War, Warr, Pally, Sham, Lock... then a space) join that class's list, marked from General on the Macros page. A switch moves them out of General once your character has its own copy, freeing General slots.",
                  "Class Macros: /cui macros debug shows why a macro still counts as new or changed on this character.",
                  "Consumable Bar: sits on top of Cys's Bags and opens and closes with them, so it's off your screen the rest of the time. Pick Its own spot on the Consumables page to keep it on screen like before.",
                  "Consumable Bar: switch to fade the bar out of combat (full again on mouse-over).",
                  "Cooldown Manager: bars of your own get a Type: Cooldowns (as before) or Buffs. A Buffs bar shows a spell only while its buff is up, with the time left and stacks. A spell can sit on a cooldown bar and a Buffs bar at the same time, so Shield Wall or Shield Block can show both their cooldown and their buff.",
                  "Cooldown Manager: Warriors get a starter Tank buffs bar (Shield Block, Shield Wall, Last Stand, Bloodrage). Place it in Layout mode, or delete it if you don't want it.",
                  "Frame Combat Text: new Position dropdown. Above the auras puts the number over the target's top buff / debuff row (it follows the icons as they come and go) and on top of your player frame.",
                  "Cys's Bags: Disenchant button in the header for Enchanters. Left-click disenchants the next green or better armor or weapon that isn't in an equipment set or on your keep list. Right-click turns on DE mode: those items glow, click one to disenchant it or right-click it to keep it. Epics and Bind on Equip blues need a second click. /cbags dekeep clear empties the keep list.",
              },
              improved = {
                  "Class Macros: Not now is remembered per macro, so you're only asked again when that macro actually changes. Macros that can't be added (full character tab, name or text too long) say why.",
                  "Consumable Bar: the Food button only uses food that gives Well Fed. Smaller buttons, one row and no labels by default; buttons can go down to 20 px.",
                  "Layout: new frames start clear of the Cooldown Manager. Consumable Bar, Totems, Trinkets, Weapon Swap and Kill Tracker now start above the middle of the screen, the CDM buff icons sit above the swing / resource bars, and Combat Timer and Group Threat moved off the CDM and target frame. Frames you already moved stay where they are.",
              },
              fixed = {
                  "Class Macros: no more asking every login about the same macros. Macros that show their spell's icon (question-mark icon or #show) no longer count as changed when the icon follows the spell.",
                  "Raid Frames: no more blocked-action errors when someone joins the raid during a fight. All 40 frames are now made ahead of time (before, they were only made when someone joined), and their target / menu clicks are set up the game's secure way.",
                  "Cooldown Manager: after a dual spec swap, talent spells from your other spec (like Bloodthirst) no longer stay on Cys's bars. Each spell is checked against your spellbook, and comes back in the same spot when you swap back. Switch: Only show spells you know in your current talent spec.",
              },
            },
            { version = "0.58.56", date = "2026-12-05",
              added = {
                  "Cys's UI Users: /cuiusers ping says hello to your group and guild right away, handy for checking who runs Cys's UI.",
              },
              fixed = {
                  "Cys's UI Users: other players running Cys's UI are marked again (tooltip, frames, chat note). WoW Forever stopped reporting realm names the same way, so the saved list no longer matched anyone - players are now remembered by name.",
                  "Cys's UI Users: the update check's version messages now count as a sighting too, so users are spotted even if a hello gets missed.",
              },
            },
            { version = "0.58.55", date = "2026-12-05",
              added = {
                  "Consumable Bar: global cooldown swipe on every button (items with a longer cooldown of their own, like Healthstones or Rage potions, show that instead). Switch it off on the Consumables page.",
                  "Consumable Bar: the Physical damage button now works (Elixir of Minor Force), and potions that raise physical damage or the damage enemies take find their button by themselves.",
              },
              improved = {
                  "Consumable Bar: potions, elixirs and buff food that aren't in the built-in list are now sorted onto the right button by what they do, so WoW Forever's renamed items (like Troll's Blood Elixir) show up. Resistance, speed and other potions go on Util.",
                  "Consumable Bar: the healing and mana potion buttons are gone from the second row. Your HP and MP consumable macros still handle those.",
              },
            },
            { version = "0.58.54", date = "2026-12-04",
              added = {
                  "Consumable Bar: one button per buff - food, main / off-hand stone or oil, flask, one per elixir stat (WoW Forever's new elixirs included; Blasted Lands buffs sit with their stat), stamina and special buffs - plus a second row for potions, runes, healthstones and explosives. Each button uses the best item you carry and shows how many you have; a gold edge means the buff is missing, dimmed with a timer means it's up. Right-click a button to choose the item. Pick how many buttons go on each row, and short labels (Str, Agi, MH...) under or on the buttons. Settings on the Consumables page, move it in /cui layout.",
                  "Roll Tracker, master looter tools: when you loot as master looter, a loot list opens next to the Roll Tracker with a Roll button per item, and after the winner is announced a Give button hands it straight to them (if the game allows it).",
                  "Roll Tracker: main spec / off spec rolls. /roll is MS, /roll 99 is OS, and MS always beats OS. The OS range can be changed.",
                  "Roll Tracker: alt-click an item in the loot window, your bags or a chat link to call a roll for it. In a raid the timer now starts when you call the roll, with a 5, 3, 2, 1 countdown in chat.",
                  "Roll Tracker: items you won for someone else go in the trade window by themselves when you trade that player.",
                  "Roll Tracker: award history with MS / OS and whether the item was given or traded. Click the note button in the window header (or /crt export) to copy it.",
                  "Roll Tracker: Soft Res. Type /crt sr (or use the button on the Roll Tracker page) and paste the CSV export from softres.it. A reserved item rolls only among the players who reserved it, and with one reserver it's simply theirs. Reserved items are marked SR in the loot list.",
                  "Roll Tracker: disenchanter. Set one with /crt de <name> (or target them and click Use my target on the Roll Tracker page). An item you called that nobody rolls on goes to them, and right-click Roll in the loot list sends an item straight to them.",
                  "Interrupts: party kick tracker. A small list of whose interrupt is ready in your group, with a countdown. Players running Cys's UI share their interrupts with each other, also mid-fight. Move it in /cui layout, switch on the Interrupts page.",
                  "Interrupts: missed interrupts. When your interrupt goes off but the enemy keeps casting (immune or too late), you see Kick missed on <target>. Show it only to you, in the same place as interrupts, or not at all.",
                  "Interrupts: a count per dungeon or raid at the end of the line (#4), and an option to announce only inside dungeons and raids.",
                  "Upgrade: with the Forever Leveling BiS addon installed, gear is scored with its stat weights for your spec and level (they change by themselves at 10, 15, 20 and so on). Turn it off on the Upgrade page to go back to your own profiles.",
              },
              fixed = {
                  "Roll Tracker: the master looter is now recognized on WoW Forever, so a master looter who isn't leader or assistant can announce in raids.",
                  "Roll Tracker: when several people in the group run Cys's UI, the winner is announced only once (by whoever called the roll) instead of by everyone.",
              },
              improved = {
                  "Interrupts: the line names the enemy and the spell you stopped more often. Names are remembered from when the cast started, before the game hides them mid-fight. When the game blocks chat, the full line still shows in your own chat.",
                  "Cooldowns: another Warrior's Battle Shout now lights up your Battle Shout icon too.",
                  "Roll Tracker: a bigger, cleaner window. A larger item slot with the responded count / countdown right under it, PLAYER / TYPE / ROLL columns with colored MS, OS and SR tags, and a sharp border that no longer loses its top or right edge at some UI scales.",
              },
            },
            { version = "0.58.53", date = "2026-12-04",
              added = {
                  "Quest Tracker: a line at the bottom adds up the XP of every quest you're tracking and says whether doing them all levels you (\"levels you to 23 (+1,200 over)\") or how much of a level it is. Track just a dungeon's quests to see what the run is worth. Switch on the Quest Tracker page; the XP bar tooltip shows it too.",
              },
              improved = {
                  "Profiles: Import as a new profile now switches to it and reloads right away, instead of making you pick it in the dropdown and reload.",
              },
              fixed = {
                  "Waypoints: saved waypoints are now kept per character. A waypoint set on one character no longer shows up on all your others.",
                  "Guild Recruiter: characters without a guild no longer show another character's guild roster, Guild levels or Left the guild list. Each guild keeps its own.",
              },
            },
            { version = "0.58.52", date = "2026-12-04",
              added = {
                  "Roll Tracker: item rounds. Drop an item on the window (or type /crt start and shift-click it) to call a roll for it; the winner line names the item. In a raid, a leader, assistant or master looter linking an item in raid chat starts a round on its own (own switch).",
                  "Roll Tracker: /crt history lists the last 10 winners, and the window shows the last winner while nobody is rolling.",
                  "Nameplates: Sunder Armor, Thunder Clap and Demoralizing Shout from any Warrior show on their own line above your debuffs, so two Warriors don't overlap. Works in combat. On by default for Warriors (switch on the Nameplates page).",
              },
              improved = {
                  "Roll Tracker: new look. Each roll is its own row with a class-colored name and a bar for the roll, the winner is marked in gold, the item sits in a slot at the top (drop an item there), and a bar at the bottom fills as people answer and drains during the raid countdown.",
                  "Roll Tracker: only your first roll counts (re-rolls show but don't count), only 1-100 rolls count, and a tie re-rolls among the tied players only.",
                  "Roll Tracker: offline group members no longer hold up the everyone-answered announcement.",
                  "Roll Tracker: choose raid chat or raid warning for calling item rolls (dropdown on the Roll Tracker page).",
                  "Scrolling Combat Text: your own hits now rise in a column above the target frame (over nameplates is still an option).",
                  "Click-Casting: bindings are listed in order by mouse button (Left, Right, Middle, 4, 5), then plain, Shift, Ctrl, Alt.",
              },
              fixed = {
                  "Roll Tracker: announcements no longer throw an error when the game locks chat mid-fight; they wait and go out when the fight ends.",
                  "Warrior: the Overpower icon on nameplates now goes on the mob that actually dodged you. It used to jump to your target or to a mob that dodged a teammate, mostly with Cleave / Whirlwind or in groups.",
                  "Click-Casting: you can now pick any rank you know for a spell (a Rank dropdown on each spell row), not just rank 1 or your highest. Older this-exact-rank bindings keep their rank.",
              },
            },
            { version = "0.58.51", date = "2026-12-03",
              added = {
                  "Scrolling Combat Text (WoW Forever, off until switched on): damage and heals you take rise in a short column above your player frame (red damage, green heals, school icons).",
                  "Scrolling Combat Text: your own hits on enemies rise in a column above the target frame (or over their nameplates if you pick that) with your weapon's or spell's icon; crits are bigger. Solo every hit on your target counts; in a group only hits worked out as yours show, so teammates' hits stay hidden. Settings: /cui -> Combat Text -> Scrolling Combat Text. New file: restart the game once.",
              },
              improved = {
                  "Unit Frames: the pinned stance icon now sits just left of the player frame, as tall as the frame, instead of above its top-right corner.",
              },
            },
            { version = "0.58.50", date = "2026-12-03",
              improved = {
                  "Character window: the item level of every piece you wear now shows beside its slot, in the item's quality color, with the enchant check right under it.",
                  "Character window: your average item level now shows as a big gold number at the right end of the level band. Hover it for equipped vs. the best gear in your bags.",
                  "Character window: the empty gap between the stat tabs and your stats is gone. Stats, Equipment and Titles now start right under the tabs.",
                  "Character window: stat headers now each have their own color with thin lines on both sides (General teal, Primary Attributes green, Weapons orange and so on), stat names are soft white and values white. Buffed and debuffed stats keep their green and red. Own switch on the Skins page.",
                  "Character window: the enchant text sits on one line now, so long enchant names no longer run into the next slot. Hover the item for the full name.",
                  "Character window: long enchant names are shortened to fit, for example +8 AP instead of Attack Power +8.",
                  "Character window: the three round icon tabs above your stats are now gold text tabs (Character, Equipment, Titles, and Pet for pet classes), with a gold line under the one you have open.",
                  "Inspect window: item levels, the enchant check and a big gold average item level now show for the player you inspect too.",
              },
            },
            { version = "0.58.49", date = "2026-12-03",
              improved = {
                  "Flight Timer: a new look. A small card with your mount icon, Start > Destination, the time left in big gold numbers and a slim line that fills as you fly. Under the line: the zone you left, the zone you are heading to and the time you land.",
                  "Flight Timer: built-in flight times. Most Classic flight paths now count down from your very first flight instead of being timed first. The Frequent Flier perk is taken into account.",
                  "Flight Timer: every flight you finish is saved by flight path, so it stays right for characters with or without Frequent Flier. Your own times always win over the built-in ones.",
                  "Flight Timer: new switch to hide the zones and landing time, and the settings page shows how many routes you have saved and how many are built in.",
                  "Character window: the enchant check now covers every slot that can be enchanted: head, neck, shoulders, back, chest, wrists, hands, legs, feet and main hand. The off hand only shows it when you hold a shield or a weapon.",
              },
            },
            { version = "0.58.48", date = "2026-12-03",
              improved = {
                  "Spell Scout: Paladin guides for Holy, Retribution and Protection, from Wowhead's WoW Forever leveling guides. Each one says which spells and ranks to buy at every level, what to skip and why, and has a quick reference on its settings page (rotation, seals, talents).",
                  "Spell Scout: Druid guides for Feral, Bear (tank), Balance and Restoration, from Wowhead's WoW Forever leveling guides, with what to buy at each level, what to skip and why, and a quick reference on the settings page (rotation, talents, professions). New file: restart the game once.",
                  "Spell Scout: Hunter guides for Beast Mastery, Marksmanship and Survival, from Wowhead's WoW Forever leveling guides, with what to buy at each level, what to skip and why, and a quick reference on the settings page (rotation, AoE, talents, pets). New file: restart the game once.",
                  "Spell Scout: Mage guides for Arcane, Fire and Frost, from Wowhead's WoW Forever guides, with what to buy at each level (teleports and portals for your own faction), what to skip and why, and a quick reference on the settings page (rotation, talents, consumables). New file: restart the game once.",
                  "Spell Scout: Priest guides for Discipline, Holy and Shadow, from Wowhead's WoW Forever leveling guides, with what to buy at each level, what to skip and why, and a quick reference on the settings page (talents, healing, professions, camp buffs). New file: restart the game once.",
                  "Spell Scout: Rogue guides for Assassination, Combat and Subtlety, from Wowhead's WoW Forever leveling guides, with what to buy at each level, which spells are optional, and a quick reference on the settings page (rotation, talents, poisons, professions). New file: restart the game once.",
                  "Spell Scout: Warlock guides for Affliction, Demonology and Destruction, from Wowhead's WoW Forever leveling guides, with what to buy at each level, what to skip and why, and a quick reference on the settings page (talents, pets and demon spells, legacy points, professions). New file: restart the game once.",
                  "Spell Scout: Warrior guides for Arms, Fury and Protection (tank), from Wowhead's WoW Forever leveling guides, with what to buy at each level, what to skip and why, and a quick reference on the settings page (rotation, talents, stances, legacy points, professions). Every class now has its own guides. New file: restart the game once.",
                  "Spell Scout: the Shaman Enhancement, Elemental and Restoration guides are rebuilt from Wowhead's WoW Forever leveling guides (they used the Classic Era ones), with Forever spells like Riptide, the Call totems and Totemic Call, what to skip and why, and new quick references on the settings page (talents, professions, camp buffs, consumables). Earth Warden is unchanged.",
                  "Spell Scout: the level-up box is much smaller. One line per spell with its tags on the right (optional, from level N); hover a spell for the reason, and hover the Skip line for what to skip and why. The level sits in the title bar; hover the title bar for the guide's name.",
                  "Spell Scout: new switch on its settings page, Write the reasons in the box, for the old look with the reasons under each spell.",
                  "Heal Advisor: updated for WoW Forever. Healing talents are read from Forever's talent tree (they were missed before) and read again after a talent change or a dual-spec swap; cast times come from the game; Greater Heal rank 5 is known; Riptide, Holy Shock and Penance (cooldowns) and Binding Heal (heals your target and you) are listed with their numbers but never picked for a row. If the game's spell text already includes your bonus healing, the advisor notices after two scans with different gear and stops adding it twice.",
                  "Heal Advisor: new look. A compact window in the Spell Scout style: stats as small chips under the title, Advice / Ranks / Talents tabs, one line per row with the spell icon, the rank in gold and heal, mana and cast on the right, and the explanations in hover tooltips. The Ranks tab shows a heal-per-mana bar for every rank. The popup and the report box match it.",
              },
              fixed = {
                  "Spell Scout: ranks you skipped are listed again when you need them. The trainer only teaches a rank once you know the one before it, so the box now shows every missing lower rank, not just the newest one.",
                  "Raid frames: names no longer get cut short in the 20 and 40-player layouts. The name has the top line to itself; the role icon and missing health sit on the bottom line.",
              },
            },
            { version = "0.58.47", date = "2026-12-03",
              improved = {
                  "Flight Timer: a route you haven't flown yet now counts down from an estimate instead of starting at 0. It uses the same trip flown the other way, or two routes you've flown that meet at a stop.",
                  "Flight Timer: estimates show with a ~ (like ~1:41). If the flight runs longer, the extra time counts up (+0:12). The real time is saved when you land, so the next flight on that route is exact.",
              },
            },
            { version = "0.58.41", date = "2026-12-01",
              added = {
                  "Inspect window skin: the new Forever Inspect window gets the Cys look, matching your Character window. Flat panel, square side tabs (Character, PvP, Guild), and gear slot edges colored by item quality.",
                  "Dressing Room skin: flat panel, the model on a dark background with a thin edge, a flat outfit dropdown and buttons, and the appearance list on the right in its own Cys panel.",
              },
              fixed = {
                  "Importing a settings string could freeze the game and disconnect you to the title screen. Exported strings were carrying your Combat Log's saved dungeon runs, which made them huge. They now hold settings only (often hundreds of times shorter), and the Import box takes even a long paste without locking up.",
                  "Import settings, Reset everything and swapping profiles now keep your learned flight times and trainer scans instead of wiping or replacing them.",
              },
              improved = {
                  "Cleanup: Cys's UI is WoW Forever only now. The Classic Era modules that could never run here are gone: Combat Log, Combat Numbers, Taunt Alert, Tremor Alert, Raid Debuffs, Armory, Equipment Flyout and the Bank window (Forever has its own versions or blocks what they read). The data they left behind is cleared from your saved settings and profiles, and old Armory sets no longer show up as bag categories.",
                  "Cleanup: the Skins page no longer carries Classic Era window skins that never ran on Forever (old Character, Spellbook, Quest Log, quest tracker and flight map).",
                  "Cys's Bags: the Armory Sets section is now called Equipment Sets (it shows your Blizzard Equipment Manager sets).",
                  "Cleanup: the Classic Era code paths inside the remaining modules are gone too (unused Who tab, blue Shamans option, Edit Mode switch, Era heal estimates and map mover). Nothing you use on Forever changes. The /cuiheal heal log is removed: it read the combat log, which Forever hides from addons.",
                  "Cleanup: leftover Classic Era bits removed from the totem bar (old Searing Totem timer) and the unit frames (unused heal textures), plus old Era notes in the code. Nothing changes in game.",
                  "Kill Tracker: inside dungeons and raids the kills-to-level line now uses your learned average instead of the open-world formula, since Forever dungeon kills give their own (lower) XP.",
                  "Heal Advisor: a hidden heal rank is only counted when the game confirms the spell name for it, so a changed spell can never be mixed in.",
                  "Upgrade: the best armor kit suggestion now reads each kit's required level from the item itself.",
              },
            },
            { version = "0.58.40", date = "2026-12-01",
              added = {
                  "Nameplates: an execute mark at 20% on enemy health bars for Warriors (Execute) and Paladins (Hammer of Wrath), so you can see at a glance when a mob is about to be in range. Turn it off on the Nameplates page.",
                  "Your Characters: new Items tab. See what each character is wearing (click a character), how much it has in its bags and bank, and search every character's gear, bags and bank by item name. The bank is saved each time you open it.",
                  "Item tooltips now list which of your characters already have that item (bags, bank or worn) - handy when you loot something for an alt. Turn it off on the Your Characters page.",
              },
              fixed = {
                  "Your Characters: a character saved by an older version with the realm in its name (\"Name-CAMWOW...\") now merges into the right character instead of showing twice.",
                  "Import settings and Reset everything no longer wipe your character list (Your Characters), item data, run history or other saved data, and exported settings strings no longer carry your character list to whoever imports them.",
              },
            },
            { version = "0.58.39", date = "2026-11-28",
              improved = {
                  "Nameplates: long names no longer cut off early. The name now uses all the room up to the level, and names that still don't fit are shortened (Wormwing Fledgling -> W. Fledgling). Pick Shorten or Cut off under Long names on the Nameplates page.",
              },
            },
            { version = "0.58.38", date = "2026-11-28",
              improved = {
                  "Bags: Sort now tidies the reagent bag too, putting like reagents together (cloth with cloth, ore with ore, herbs with herbs), full stacks first.",
                  "Bags, All Slots view: the Reagent Bag and Keyring headers show used / total slots (12 / 14), matching the sidebar. The Keyring shows your keys and one row of free slots instead of all 32.",
                  "Bags: one free-space readout. The count moved off the header; Free slots in the footer turns amber at 5 or fewer and red at 2 or fewer.",
                  "Bags: point at a category name cut off with '...' to see the full name. Empty sub-categories (like Buffs) hide with the other empty categories, and come back while you drag an item.",
                  "Crate Tracker: the window fits what it holds (no blank space under a single crate), and the fold-to-strip button sits next to the close button when Expand / Collapse all is hidden (one crate).",
              },
            },
            { version = "0.58.37", date = "2026-11-28",
              added = {
                  "Game Combat Text (WoW Forever): the game's own floating damage numbers over enemies get the Cys font, a smaller size (80% to start) and fan out to the sides instead of stacking on the nameplate. Pick whether pet damage, damage over time and heals show. The font needs a full restart of the game (not just /reload). Settings: /cui -> Game Combat Text. New file: restart the game once.",
              },
            },
            { version = "0.58.36", date = "2026-11-28",
              added = {
                  "Warrior: Overpower alert. When a mob dodges you, the Overpower icon shows with the seconds left. In Berserker or Defensive Stance it reads 'OVERPOWER > Battle Stance', so you know when to swap. Pick the stances, a sound and the icon size on the new Overpower page under Class > Warrior, and move it in Layout mode. /cui overpower shows what it can see.",
              },
            },
            { version = "0.58.35", date = "2026-11-28",
              added = {
                  "Profiles: save whole setups (settings, frame positions and which modules are on) under a name and swap between them, for example a General and a Healer layout. New Profiles page under Home, and a Profile dropdown at the top of the settings window. A swap loads when you press Reload UI. Copy, rename, delete, and share one profile as a text line.",
                  "Swap by spec: tie a profile to your Primary and Secondary spec (Profiles page). When you change spec, a small box asks whether to load that profile.",
                  "Bottom data panels (Info Bar page, ElvUI style): one switch moves the main bar's readouts to two thin panels under the chat and damage meter, hides the micro menu behind a Menu button on the right panel, and lays a slim XP bar along the top of your action bars. Each piece also has its own switch: the bar button per readout now steps Main bar, Left panel, Right panel, Minimap bar; Micro Menu page: open it from the Menu button; XP Bar page: thin line on the action bars.",
                  "Unit frames, new look: health bars fill with a soft gradient of the class color, and the empty part is a deep shade of the same color so missing health reads at a glance. Power bars match, frames get a soft shadow and a faint top highlight, the target frame has a cleaner gold accent with a soft glow, and party health numbers stay clear of the role icon. A Health bar look dropdown on the Unit Frames page picks Gradient, Dark or Bright, and names and numbers stay white with a shadow.",
                  "Layout mode: Attach to. Pin a HUD piece (a cooldown bar, alerts, timers) to the player frame, target frame, resource bar, another cooldown bar and more. It moves with that piece and grows away from the corner you pin it by, so a bar that gains an icon no longer shifts both ways. X and Y become the gap.",
              },
              improved = {
                  "Friends window, new look: your character, status (Online / Away / Busy) and Battle.net broadcast at the top, with Online, In Forever and Guild count tiles under them. Tabs show online counts, and friends sit on group cards: Favorites, In my group, Playing WoW Forever, other games, and Offline (folded until you open it). Point at a friend for Whisper, Invite and more buttons. A row size dropdown next to the search picks Comfortable or Compact rows, and the gold + button adds a friend (the bottom buttons are gone; the Guild tab keeps its Guild & Communities button).",
                  "Settings window, new look: every section sits on its own card, headings are gold capitals, and switch labels show the main words in white with the details in a softer color after them. Settings that need a reload carry a small reload tag.",
                  "Home (was General): tiles for memory (point at it for the per-addon list), modules, your profile and what's new, then Windows and input, a Tools grid and links.",
                  "Minimap & Bars: two tabs instead of four. Minimap holds the map and Minimap Button settings with a small live preview of the map; Data Panels holds the Info Bar and Micro Menu settings.",
                  "Data panels and info bars: bigger text (Auto now follows the bar height), with a Text size dropdown on the Data Panels tab. The left panel stays as wide as the chat, just under it, even after you resize the chat (switch on the Data Panels tab).",
                  "Info Bar readouts: pick each one's bar (Main bar, Left panel, Right panel, Minimap bar) from a dropdown.",
                  "Bags: the Cys's Bags options moved from Automation to their own Bags tab under Vendor and Bags. Automation is now split into Loot and quests, Group and social, Combat and safety, and Handy extras.",
                  "Damage Meter: windows shrink to the rows they use (an empty window is just its title strip and one line), the title strip buttons show only when you point at the window, a slightly lighter title strip, dimmer rank numbers and bracketed figures, and long fights show hours (2:21:34). Both new options are on the Damage Meter page.",
                  "Action bars: keybind text is smaller and a little see-through, so it doesn't crowd the icons.",
                  "Layout mode: Attach to and Where now sit at the bottom of the panel under their own heading, so their lists open below the panel.",
                  "Player frame: its power bar hides while Cys's Resource Bar is on, so rage / energy / mana isn't shown twice (Unit Frames page: Player power bar, auto / always show / always hide). Rage numbers drop the %, since rage tops out at 100.",
                  "Damage Meter: new Grow dropdown (under the shrink option). Up from the bottom keeps the window's bottom edge in place and raises the title strip as players are added, so a 5-row window sits low and grows to fit a dungeon group.",
                  "Micro menu: the data panel's Menu button now opens a short list above the button, on top of nearby bars and icons.",
                  "Waypoints: drop one with Alt + left-click on the world map (was Ctrl, which is the game's own map marker).",
                  "Player and target frames: with the player power bar hidden, the player frame now matches the target's health bar height, so both bars line up (Unit Frames page switch).",
                  "Target of target: docks flush under the target frame's right edge and moves with it (under the target cast bar when that is joined). Switch it off on the Unit Frames page to place it yourself.",
                  "Mana bars: a softer, brighter blue in place of the game's deep pure blue.",
              },
              fixed = {
                  "Dropdown lists (layout panel, settings) no longer open underneath the window they belong to, are wide enough for long choices, and open upward near the bottom of the screen. A choice cut off in its box shows in full when you point at it.",
                  "Settings: the mouse wheel no longer changes a slider you happen to scroll over; it just scrolls the window. Want it back? Home page, Mouse wheel changes sliders. In Layout mode the wheel still nudges values.",
                  "Info Bar and data panels: each readout gets room for its own text, so a short one (Menu) no longer squeezes a long one (gold). Gold drops the copper once you have a gold piece.",
                  "XP bar on the action bars: 12 px tall with the numbers always shown inside it (change it under Numbers on the bar).",
              },
            },
            { version = "0.58.34", date = "2026-11-27",
              added = {
                  "A new UI font: Cys's UI now uses Barlow, a clean modern font, on every window, frame and HUD piece. Pick Game default or Arial Narrow under Look, Skins tab (needs a /reload). Chat keeps the game font.",
              },
              improved = {
                  "Look, Skins tab: Window style is now a dropdown, with the new Font dropdown beside it.",
                  "Settings window: crisp drawn icons instead of letters for the close button, search clear, dropdown arrows (flip up while open), and sidebar fold arrows.",
                  "Every Cys window now uses the same crisp drawn x for its close button (bags, bank, friends, armory, crates, recipes, recruiter, characters, roll tracker, logs, guides, pop-ups and the skinned Blizzard windows), with a soft red square under the mouse. The bag search clear and the log dropdowns match too.",
                  "Settings: number settings (UI scale, sizes, spacing and the rest) are now slim sliders instead of round - / + buttons. Drag the knob or click the track, roll the mouse wheel over the row for one step, or click the number and type a value (Enter to apply). The setting applies when you let go of the knob.",
                  "Cys's BiS is gone, to keep the UI lighter: no BiS window, BiS button, BiS tooltip lines or BiS drop pop-ups. Cys's Upgrade still scores your gear.",
                  "Upgrade: tank profiles set their Survival / Threat mix with the - and + buttons beside the Weights header on the Upgrade page (it used to live in the BiS window).",
                  "Crate Tracker: a crate's heading says Ready when you have everything for it, and 2 of 4 items while you're still gathering (it used to read 0 / 4).",
              },
              fixed = {
                  "Buff Helper: Blessing of Sanctuary is no longer offered (WoW Forever removed it). A saved Sanctuary pick falls back to Kings.",
              },
            },
            { version = "0.58.33", date = "2026-11-25",
              added = {
                  "Trinkets: two buttons for your trinket slots. Click one to use it; point at one (or right-click, your pick) and a list of the trinkets in your bags opens. Left-click puts a trinket in that slot, right-click in the other one, shift-click links it. Swaps made in combat wait and go on when the fight ends (right-click the slot to cancel). Optional keys per trinket. Move it in Layout mode. Settings: /cui -> Trinkets. New file: restart the game once.",
                  "Cys's Alerts: healer low on mana. When a group healer drops under 30% mana (your pick on the Alerts page), a line like 'Healer low mana: Name 25%' shows in the same spot as Potion ready, and 'Healer out of mana' under 15%. Once per drop: it shows again only after they climb back 10% above the line. Healers go by the group's Healer role, or by class when nobody has one. By default only in dungeons and raids.",
                  "Cys's Alerts: zeroes the XP. WoW Forever gives the whole group no kill XP once its highest member is 13+ levels above the mob. Cys's UI now learns each dungeon's mob levels as you see them (saved for all your characters), and when you enter a dungeon or the group changes, a box like the Group level check says 'Name (40) will zero out the XP here'. Close it with the X, move it in Layout mode. /cuialerts xp shows what has been learned.",
              },
              improved = {
                  "Threat: the threat bar is gone (the nameplates already show the same thing). The group threat list, pull warning and your threat % beside the target frame stay. The page is now called Threat (/cui -> Threat).",
              },
              fixed = {
                  "Cast bar: no longer weaves in and out of a Cooldown Manager bar placed on top of it (like a new bar of racials and trinkets). The cast bar now always draws above the cooldown bars.",
                  "Upgrade weights: blockValueBonus from a SixtyUpgrades CSV is now read (it was skipped as not recognised). Block Value is split like on the site: Block Value is the shield's own block, Block Value (Bonus) is the +block value on gear. Profiles with only Block Value keep counting both.",
              },
            },
            { version = "0.58.32", date = "2026-11-24",
              added = {
                  "Cys's BiS: a dropdown at the top of the window swaps your list for Wowhead's level 60 pre-raid BiS list for any spec of your class (WoW Forever guides, all classes). Each slot shows what you have, where to get the rest, and the gain over what you wear with your Cys's Upgrade weights.",
                  "Item tooltips say when an item is on Wowhead's pre-raid BiS list for one of your specs.",
                  "Cys's BiS: where a Wowhead guide offers more than one pre-raid set, each set is its own dropdown entry. First one: Protection Warrior, with Wowhead's four sets: Balanced, Offensive (more threat), Defensive (more armor and stamina) and Budget (cheap to get, no PvP or rare drops).",
                  "Cys's BiS, Wowhead lists: a slot with +n opens Wowhead's other picks for it, ranked BiS, Great, Good, Option like the guide (Warrior so far). Each shows where it drops, whether you have it and the gain. Horde characters see the Horde version of faction items. The dropdown is wider so the full list names fit.",
                  "Cys's BiS drop alerts: when a BiS item shows up in your loot or a roll window, a pop-up slides in at the top with the item and what it's BiS for - your Cys's pick rank and every Wowhead set it's in (for example 'Wowhead Chest: Protection (Balanced, Defensive)'). It also tells you when someone in your group loots one of your BiS items, and who. Click it to open the BiS window on that list, shift-click to link it, right-click to close. Only items you don't have yet. Move it in Layout mode (BiS drop alerts); /cuibis testdrop shows a sample. Optional (off at first): also for Wowhead's other ranked picks, e.g. 'Wowhead Back: Great for Arms, Great for Fury' - clicking opens that slot's list. Settings: /cui -> BiS List.",
                  "Bug Catcher: Lua errors from any addon are caught instead of the game's error popup. Chat tells you once, and /cuibugs shows each error with how often it happened and the full report to copy and send to whoever made the addon (Ctrl+C). /cuibugs clear empties it; /cuibugs off hands errors back to the game. A small icon on the minimap edge is green while all is well and turns red with a count when errors are caught: click it to open, Shift-click to clear, drag to move (/cuibugs icon hides it). Stays off when BugGrabber is installed. New file: restart the game once.",
                  "Cys's Bags: your keyring shows as a Keyring section (and sidebar row) with your keys. The game's keyring button opens the bags on it. Its slots don't count as free space.",
                  "Guild Recruiter: each level bracket shows its share of the guild in %.",
                  "Guild Recruiter: see which guildies are recruiting right now and which levels (Also recruiting, under the replies; their name also shows next to a bracket they recruit). Only guildies running Cys's UI show.",
                  "Kill Tracker: farm spots. Kills in the open world are grouped by where you make them, with XP per hour, kills per hour and time to level for the spot you are at (only the time you are pulling counts). When you leave the zone or move on, a summary prints in your own chat. /cuifarm shows the spot you are at and your last ones.",
                  "Kill Tracker: new Shows option, Kills to level + XP per hour here.",
                  "Experience Bar: the tooltip shows your XP per hour at the farm spot you are at (or over the last 15 minutes).",
                  "PvP Timers: small bars that count down your PvP flag, the time left to enter a battleground once the queue pops (and how long you have waited), the battle start, Arathi Basin bases and Alterac Valley towers and graveyards being taken (colored by the side taking them), and the Spirit Healer's next resurrection. Place them in Layout mode; /cuipvp test shows sample bars. New file: restart the game once.",
                  "Buff Helper: a small bar with one button per group member missing a buff you can cast. Click it to cast that buff on them. Paladins get PallyPower-style blessings: Wisdom for casters, Might for melee, Kings for tanks, with a dropdown per class. Hidden in combat and when nobody needs anything. /cuibuff tank marks your target as a tank.",
                  "Class Macros: your Character tab macros are shared with every character of the same class. Make or change a macro on one Paladin and your other Paladins get it at their next login, automatically or after asking (your pick on its settings page). The settings page lists them, shows which ones a character is missing, and x takes one off the list. /cuimacros save, load and list. New file: restart the game once.",
              },
              improved = {
                  "Spell Scout on WoW Forever: classes without a written guide now get a box too, listing every spell their trainer teaches at your level (Shaman keeps its guides with reasons).",
                  "Spell Scout: once you have visited your class trainer, the levels it showed are used over the guide's, so a rank that moved shows at the right level.",
                  "Shaman guides checked against WoW Forever: Call of the Elements added, Fire Nova (no longer a totem) named right, quest-reward and tome ranks marked as not sold by the trainer, and Riptide and Mana Tide Totem ranks listed for Restoration once you have the talent.",
              },
              fixed = {
                  "Consumables on WoW Forever: food, water, potions, bandages and healthstones from about level 35 on are picked up again (the game writes 1,392 with a comma, which the macros could not read), and a drink is no longer read as restoring a fraction of its mana.",
                  "Missing Buffs on WoW Forever: a buff the game keeps hidden no longer makes the next buffs read as missing, so people stop being flagged for Fortitude or Mark of the Wild they already have.",
                  "Spell Scout on WoW Forever: spells you have not learned yet no longer count as learned (the spellbook lists them), so they show in the box again.",
                  "Spell Scout box: only the highest rank of each spell is listed (you don't need the lower ranks to train it), so the box is no longer filled with old ranks. The note in the header no longer runs over the box's name.",
                  "Dispels: checked against WoW Forever's trainer list (they were right); the learned-spell check now uses the game's newer spellbook call, also for the Felhunter's Devour Magic.",
                  "Talent Planner: with Learn these talents as I level on, a window now asks before any talent is learned and names your Primary or Secondary talents, so a plan made for your other spec is never spent by mistake. Not now waits until your next level.",
                  "Train all asks first: it says how many spells it will learn and what they cost before anything is bought.",
                  "No more invisible \"Professions (K)\" tooltip between the right-hand action bars: Blizzard's hidden micro buttons no longer take the mouse.",
                  "Action bars: the small yellow box that showed when you pressed a button is gone, and an equipped item (like a trinket) now gets a green edge that sits on the button instead of a green frame off to the side.",
                  "Nameplate quest swords in a group: only mobs you still need show a sword, not mobs only a group member needs.",
                  "Quest complete in party chat is sent right away, also in a fight, instead of waiting for the fight to end.",
                  "Vendor window: long item names (two lines) no longer run into the price, such as a token cost.",
              },
            },
            { version = "0.58.31", date = "2026-11-20",
              added = {
                  "Dungeon Runs (WoW Forever): times each dungeon run and counts the XP it gave you. When you leave, a summary prints in your own chat window (nobody else sees it): run time, XP from kills and quests, XP per hour, how many more runs like it take you to your next level, and the gold you picked up. Died and ran back in? It stays the same run. Your recent runs are listed on its settings page. /cuiruns prints the last run again, /cuiruns now the run you are in, /cuiruns history your last 10. New file: restart the game once.",
                  "Dungeon Runs works with Cys's Level Pace: the summary says how many runs your Level Pace goal takes (and how many a day to make your date), and Level Pace shows the run you are in, or how many runs of your last dungeon are left to your goal.",
              },
            },
            { version = "0.58.30", date = "2026-11-20",
              added = {
                  "Guild Recruiter: a Guild levels section in the window shows how many members sit in each level bracket (1-9, 10-14, 15-19 and so on), so you can see which levels to recruit. Thin brackets are gold and marked few; hover one to see who is in it, click it to recruit those levels. Only members seen in the last 14 days count (change it on the settings page). /cuirecruit levels prints it in chat.",
                  "Tracked Recipes: tick Track Recipe in a profession window and a small window lists every material the recipe needs, how many you carry (green when you have enough) and how many you can make now. Set how many to make with - and +. A material you can craft yourself and still need lists its own materials under it (two levels deep; open each profession window once so it learns what you can craft). Click the recipe to open it, Shift-click it to stop tracking, or x (it unticks Track Recipe while the profession window shows that recipe); Shift-click a material to search the Auction House. With Cys's Auction House the cost of what you are missing shows too. /cuirecipes. New file: restart the game once.",
              },
              fixed = {
                  "Quest Tracker: left-click a quest opens it in the quest log again, and Shift-click (left or right) stops tracking it. The game now does both itself, so the map keeps its quest markers. A Shift-click never opens the quest log by mistake anymore. Out of combat only. While Edit Mode is open the game's tracker shows again, so its height can be set (the game only keeps lines for the quests that fit in that height; /cuiquests shows how many fit).",
              },
            },
            { version = "0.58.29", date = "2026-11-20",
              added = {
                  "Crate Tracker: click an item you carry in the list to put it in its crate, no more right-clicking the crate and hunting for the item in your bags. Works out of combat.",
                  "Crate Tracker: when you carry more than one crate of the same kind, its heading shows how many (x3).",
                  "Crate Tracker: Shift-click an item to put its name in the Auction House search box (or link it in chat when the Auction House is closed).",
                  "Crate Tracker: Craftsman's Writs get their own spot. A writ you have not started shows the item it asks for and how many you carry (click its heading to start the quest); a started writ shows the quest's items with exact counts and what the rest costs on the Auction House.",
              },
              fixed = {
                  "Crate Tracker: the (cheapest) tag now compares what each whole bundle costs (price times how many you still need), not the price of one item.",
                  "Crate Tracker: items you have never carried now get their icon, tooltip and price too (from the Auction House scan of Cys's Auction House and a built-in list), so every crate can show its cheapest bundle.",
              },
              improved = {
                  "Crate Tracker: the window now sits on the same layer as Cys's Bags, so action bars and other screen pieces no longer show through it.",
                  "Crate Tracker: the window is never taller than the bags beside it (or the bags height cap when it is not docked). A long list scrolls with the mouse wheel or the thin bar on the right.",
              },
            },
            { version = "0.58.28", date = "2026-11-19",
              added = {
                  "Guild Recruiter: players who leave the guild or are removed now show under the replies in the recruiter window, with their level, class color and who removed them. Players who left while you were offline show after your next login.",
                  "Guild Recruiter: each name clears from the list by itself after the days you pick (3 by default, Guild Recruiter page), x takes it off sooner, and /cuirecruit left lists them in chat.",
              },
            },
            { version = "0.58.27", date = "2026-11-19",
              added = {
                  "Cys's BiS (WoW Forever): a window beside the character panel (BiS button) with your best item for every slot, scored with Cys's Upgrade's weights, and where it comes from: the boss and dungeon, a quest, a vendor, the Auction House or your bags. Shows the gain over what you wear, the level it needs, and how many of your BiS you already have. Click a slot for its other picks; drop an item on a slot to pin it.",
                  "Cys's BiS weighs what you wear and carry, every dungeon drop and quest reward from the DungeonJournal addon (by Exehn) when it is installed, the gear Cys's Auction House has seen on your realm, and gear you meet in loot, roll windows, quest rewards and vendors.",
                  "Cys's BiS marks BiS items on their tooltips (Cys BiS: #1 for Head) and tells you when one shows up in a loot or roll window. Both have switches on the BiS List page.",
              },
              improved = {
                  "Upgrade: tank profiles (Protection Warrior and Paladin, Bear) now blend a Survival side and a Threat side, both from SixtyUpgrades' WoW Forever presets. Set the mix with the - and + buttons in the BiS window (60% survival to start). Your old tank weights are kept as a profile named Protection tank (old).",
              },
            },
            { version = "0.58.26", date = "2026-11-18",
              fixed = {
                  "World map: fixed the blocked action error (SetPassThroughButtons) that could still show up when opening the quest log or map. On WoW Forever the Micro Menu, the Info Bar (Guild, Friends, Durability) and the Guild Window button in Cys's Friends now open Blizzard's windows the game's own way, by clicking its hidden micro buttons.",
                  "Micro Menu: hiding Blizzard's micro buttons on WoW Forever no longer changes Blizzard's micro bar. The buttons stay in place, just invisible and unclickable.",
                  "Micro Menu and Info Bar: the Bags button opens Cys's Bags directly.",
                  "Action bars: cooldown numbers on WoW Forever were far too big on small buttons. They now size to the button.",
                  "Unit frames: swapping stance or form in a fight no longer lets a wider Cooldown Manager bar run into the player and target frames. They now keep clear of the bar's widest stance.",
                  "Tooltips: the Sell price line no longer repeats the game's own sell price. On a stack it now shows the price of one (Sell price each).",
                  "Tooltips: recipes showed the Item ID and Sell price of the item they teach you to make. They now show the recipe's own.",
                  "Consumables: the HP Potion macro (and the others) now picks up a newly looted potion right away. Items the game had not loaded yet were skipped until your bags changed again.",
                  "Quest tracker: fixed another blocked action error (SetPassThroughButtons) from the world map's quest pins. On WoW Forever clicking a quest now selects it in the quest log, and focusing or untracking is done from the quest log or map (doing it from the tracker caused the error).",
              },
            },
            { version = "0.58.25", date = "2026-11-17",
              added = {
                  "Cys's Bags: the item level now shows in the top-left corner of gear (in its rarity color), and Bind on Equip gear gets a small gold BoE tag in the bottom-left corner. Both have a switch on the Automation page.",
                  "Cys's Bags: sorting now also fills the reagent bag. Partial reagent stacks get topped up and empty reagent slots get crafting reagents from your other bags (switch on the Automation page).",
              },
              fixed = {
                  "Talent Planner: View Talents on another player now shows their talents. The planner and its button step aside while the talents window shows someone else.",
                  "Cooldown Manager: trinkets and other items with a Use: effect now show the item's own icon and its cooldown (they showed a cogwheel with no timer). Items can also be added by their item ID.",
                  "World map: fixed a blocked action error (SetPassThroughButtons) when opening the map. Cys's UI no longer opens or closes Blizzard windows from its own code there: the minimap zone bar opens the map the game's own way, and clicking a quest in the Quest Tracker now focuses it (open the map with M to see it).",
              },
            },
            { version = "0.58.24", date = "2026-11-17",
              added = {
                  "Alerts: short on-screen notes for unspent talent points (after a level up and at login), potion ready again (by default only in a fight), no pet out or a dead pet (Hunter, Warlock) and group members dying. Each has its own switch. Alerts page (Combat Helpers), test with /cuialerts.",
                  "Mana Tick: a spark on your mana bar for the five-second rule (gold), then once per regen tick (white) until your mana is full. On the player frame, the Resource Bar or both. Druids get a thin mana bar under the player frame while in Bear or Cat Form, with how many shifts are left. Mana Tick page (Combat Helpers).",
                  "Damage Meter: hide the windows in dungeons, raids, battlegrounds or the open world; a key to show or hide all windows and a key to reset all fights; grey bars out of combat; a small combat timer (move it in Layout mode); spell tooltips in a pinned breakdown. All on the Damage Meter page.",
                  "Group threat: a list of everyone in your group on your target's threat list, highest first in class colors, with your own line always shown. Plus a pull warning (big note and a sound) when your threat passes a percent you pick, skipped for tanks unless you want it. On bosses, where WoW Forever hides threat numbers, the list keeps its bars in group order and the warning uses the game's own over-the-tank signal. The warning shows in the Alerts box when Alerts is on (or as big red text), and your own threat percent sits beside the target frame. Threat Bar page (Combat Helpers).",
              },
              improved = {
                  "Quest Tracker: a softer sound when a single objective is done, a switch to hide grey quests (a focused one stays), optional notes to party chat when an objective finishes or a quest is ready, and Copy Wowhead link in the right-click menu.",
                  "Guild Recruiter: right-click Guild on the info bar to open its window (or type /cuirecruit).",
                  "Settings window: a bigger, cleaner look with the Cys crest and a large title banner, a breadcrumb at the bottom showing where you are, and hover highlights in the page list. Related pages are now grouped as tabs (Social, Look, Minimap & Bars, Unit Frames, Damage Meter, Combat Helpers, Handy Extras, Vendor & Bags, Loot, Leveling), so the list is about half as long. Search still finds every setting.",
                  "Settings: dropdowns are now dark fields with a gold chevron and a cleaner list (your current choice marked in gold), number settings have round gold - and + buttons around a value pill (greyed out at their limit), buttons light up under the mouse, and section headers are card strips with a gold bar.",
                  "Settings: every checkbox is now a toggle switch (gold when on) with a soft row highlight under the mouse; switches that are off have dimmer text so the ones in use stand out.",
              },
              fixed = {
                  "Nameplates: crates, boxes, ore and herb nodes no longer get a health bar (WoW Forever gives clickable objects a plate of their own).",
                  "Nameplates: new Friendly NPC plates choice - Game setting, Always off or Always on. Off or on is set again after zoning and whenever another addon flips it.",
                  "Guild invites: the game lets only you send them, never an addon. Invite in the Guild Recruiter and Guild invite in the right-click menu now open a small box with /ginvite and the name, ready to copy: Ctrl+C, then Enter, Ctrl+V, Enter.",
                  "Guild Recruiter: replies like thanks for the invite but I am not staying, or I am joining another guild sorry, no longer show as wants to join. They are listed as a reply to read instead, and more ways of saying no (im good, maybe later, got a guild) are left off the list.",
                  "Guild Recruiter: key presses take steps again, not only mouse clicks (a key could stay counted as held down).",
                  "Nameplates: Automatic threat colors now see a Protection Warrior or Paladin build on WoW Forever (its talent trees count points differently), and a group role only counts while you are in a group.",
              },
            },
            { version = "0.58.23", date = "2026-11-17",
              added = {
                  "Guild Recruiter: searches /who for players without a guild in your level range and whispers them your message, one step per key press or click while you play. Nobody is whispered twice within the days you pick. Players who answer show in a small window where you can invite them. Optional welcome for new members in guild chat. Guild Recruiter page, or /cuirecruit.",
                  "Click-Casting: click Cys's unit frames (player, target, focus, pet, party, raid) with a mouse button plus Shift, Ctrl or Alt to cast a spell or macro on that unit. Spells cast your highest rank, or the exact rank you pick. Bindings work on friendly units; on an enemy frame clicks target as usual. Target Unit Frame and Open Context Menu are listed too, so you can move them to another click and use plain left or right for a heal. Open it with the Click-casting button beside the spellbook (drag spells straight in), on the Click-Casting page, or with /cuiclick.",
                  "Cooldown Manager: spells you added by ID show the gold time line while your buff or debuff from them runs. Switch on the Cooldown Manager page.",
              },
              improved = {
                  "Spell Ranks: starts closed when you open the spellbook, with just its button. Click it to open the window for that visit, or switch on Open the window by itself on the Spell Ranks page.",
              },
              fixed = {
                  "Cooldown Manager: Demoralizing Shout (and other spells whose effect has a different rank than the one the game lists) now shows its debuff time on the icon.",
              },
            },
            { version = "0.58.22", date = "2026-11-16",
              added = {
                  "Guild invite: right-click a player who has no guild (unit frames, chat names, party and raid) and pick Guild invite. Only shows if your rank can invite. Switch on the Friends page.",
                  "Ping: the game's ping key now works on Cys's unit frames (player, target, party and the rest).",
                  "Settings window: the scroll bar on the right can be dragged with the mouse, or click along it to jump.",
                  "Bags: drag a category in the sidebar up or down to change the order. The sections in the window follow the same order.",
                  "Cooldown Manager: add any spell to your bars by its ID (racials and other spells the game's list leaves out). Click + on a bar and use the Spell ID box at the bottom. Right-click it in that list to forget it.",
                  "Gear picker: using a sharpening stone, weightstone, armor kit or enchant shows a small box at the mouse with the pieces you are wearing that it fits. Click one to use it there. Switch on the Automation page.",
                  "Flight Timer: on a flight path, a bar shows where you left from, where you are going, a line that fills as you get closer and the time left. A route is timed the first time you fly it and counts down from then on. Move it in Layout mode.",
                  "Bags: sub-categories. In the category box (+ New category, or right-click one of yours) use Inside to put it under another category, for example Consumables > Buff Food, then drop items on it.",
              },
              improved = {
                  "Info bar: clicking Friends opens Cys's Friends window (the game's own if that module is off).",
                  "Weapon Swap: sets, key and box are now saved per character. A character keeps the old shared sets only if it carries those weapons.",
              },
              fixed = {
                  "Unit Frames: on a fresh login the player and target frames could sit on top of the cooldown bars until the first fight ended. They now move as soon as the bars appear, and once more just before combat locks them.",
                  "Bags: long category names no longer run over the bag slots; they are cut short with dots.",
              },
            },
            { version = "0.58.21", date = "2026-11-12",
              added = {
                  "Marker Wheel: a second key for world markers (on the ground). Hold it, point at a marker and let go, then click the ground where it goes. Clear all removes every world marker. Set the key on the Marker Wheel page.",
              },
            },
            { version = "0.58.20", date = "2026-11-12",
              added = {
                  "Update pop-up: when a guildmate or group member runs a newer Cys's UI, a pop-up says which version is out and how to update (CurseForge app, Wago app or the download link to copy). Once per new version, never in a fight. Switch on the General page.",
              },
            },
            { version = "0.58.19", date = "2026-11-12",
              added = {
                  "Vendor: recipes, plans and other items you already know are dimmed on the vendor window with a green Known tag, so the ones you can still learn stand out. Switch on the Vendor page.",
              },
            },
            { version = "0.58.18", date = "2026-11-12",
              added = {
                  "Talent Planner (WoW Forever): a Planner button next to Primary / Secondary in your talents switches the talents area to a planner. Click a talent to plan its next point, right-click to take one off. The Level plan lists every pick with the level it comes at, and with Learn these talents as I level switched on each new point is learned for you as you level (after the fight if you are in one). From my talents starts a plan from what you have now; Save, Load, Export and Import keep and share plans. Class > General > Talent Planner, or /cuitalents.",
              },
            },
            { version = "0.58.17", date = "2026-11-12",
              added = {
                  "Swing Timer: while Heroic Strike, Cleave, Maul or Raptor Strike is queued for your next swing, the main hand line turns orange and shows its name, so you can see it will go off with the swing. Switch on the Swing Timer page.",
                  "Vehicle Exit: a Leave button of our own for vehicles and flight paths (on a flight path it asks to land at the next stop). Move it in Layout mode (Vehicle Exit); size on the Vehicle Exit page. The game's own button is faded and click-through while it is on.",
                  "Nameplates: Auto threat colors now count you as a tank when no group role is set (always the case solo) and you are a Warrior or Paladin with most of your talent points in Protection, or a Druid in Bear Form. A group role of Damage or Healer still wins.",
                  "Quest Starter: when an item that starts a quest is in your bags (looted or already there), a small box pops up with it. Click the item to open the quest and accept it, in combat too. The x or a right-click leaves that item alone until you log in again. Move it in Layout mode (Quest Starter); settings on the Quest Starter page.",
                  "Crate Tracker: a small window lists every crate in your bags that asks to be filled (Waylaid crates and the like), the items each one needs, and how many you carry on the right: green when you have enough, yellow when you have some, red when you have none. By default it opens and closes with Cys's Bags, docked to their side, and only when you have a crate (or pick: whenever a crate is in your bags, or only by hand). Click a crate to fold it, or use Collapse all / Expand all; /cuicrates. Settings on the Crate Tracker page.",
                  "Cys's UI Users: players who run Cys's UI now also get a small Cys mark in the top-right corner of your target, focus and party frames (hover it for their version). Switch on the Cys's UI Users page.",
                  "Cys's Bags: with grow to fit on, the bags now stop at a tallest height (650 px by default, set on the Automation page) and scroll after that, instead of growing down the screen.",
              },
              fixed = {
                  "Friends: opening the Guild tab during a fight no longer causes a blocked-action error (the guild message of the day is read out of combat).",
                  "Quest window: the greeting text and the Current Quests / Available Quests headings no longer turn dark when the window reopens right after a turn-in.",
              },
            },
            { version = "0.58.16", date = "2026-11-12",
              added = {
                  "Your Characters: the window now has three tabs. Gold lists the gold on every character, the richest first, with the total of all your characters at the bottom (also shown on the minimap button tooltip). Currencies lists the currencies each character holds (they stay with that character); hover a character to see them by name. Gold and currencies are saved whenever they change, so log in on each character once to fill the list. /cuichars gold and /cuichars currencies open the window on that tab.",
                  "Cys's UI Users: Cys's UI now quietly says hello to your group when it grows and to your guild when you log in, and other players running it answer. Their tooltip then shows a Cys's UI line with their version, and so does their row in the Guild tab of Cys's Friends window (hover a member for their rank, level, zone and note). These are hidden addon messages that nobody sees in chat, only the version is shared, and nothing is sent during a fight. Optional chat note when a Cys's UI user joins your group (off by default). /cuiusers lists who has been seen. Settings on the Cys's UI Users page (Interface).",
                  "Automation: three new switches, all off until you tick them. Accept resurrections (not while the caster is still fighting; then the normal pop-up stays), skip cinematics (hold Shift when one starts to watch it), and hide the red error messages like Not enough rage and Out of range (bags full, quest log full and not enough money still show).",
              },
              fixed = {
                  "Cys's Bags: a height you set with the corner grip now sticks after closing the bags. Dragging the height switches off grow to fit the items (Automation page), with a note in chat.",
              },
            },
            { version = "0.58.15", date = "2026-11-12",
              added = {
                  "Your Characters: a new minimap button (or /cuichars) opens a small window with the rested XP of every character you have logged in on, how rested each one is now and when it will be fully rested, best first. Characters you are not on are worked out from when they logged out (faster for ones that logged out in an inn or city, marked zzz). Shift + right-click a row to forget a character. Settings on the Characters page.",
                  "Marker Wheel: hold a key and a ring of the eight raid markers (and Clear) opens around your mouse. Move toward one and let go to put it on your target, or let go in the middle to cancel. Works in combat and in dungeons. Pick the key on the Marker Wheel page; you can also have it mark the unit under your mouse first.",
                  "Weapon Swap: two weapon sets, for example sword and shield and a two-hander, and one key that swaps between them, in combat too. Fill the sets with Use what I'm wearing or by dropping weapons on the slots, and pick the key on the Weapon Swap page. An optional box on screen shows both sets (the one you wear outlined in gold) so you can fill or empty them without opening the settings; move it in Layout mode.",
                  "Unit Frames: when a Cys Cooldown bar would run into your player or target frame, the frame now slides outward (same size) until there is a small gap, and goes back when the bar gets narrower. Changes wait until a fight ends. Switch on the Unit Frames page.",
                  "Unit Frames: new switch to pin the Cooldown Manager stance icon above the player frame, so it moves with the frame.",
                  "Cast Bar: your own cast bar can now be joined to the bottom of the player frame too (same width, follows the frame). Switch on the Cast Bar page.",
                  "Kill Tracker: kills to level now also shows on the XP bar and in its tooltip, so the separate box can be switched off. New pop-up when you target a mob whose kill will level you (This kill levels you!), solo; move it in Layout mode, switch on the Kill Tracker page.",
                  "New page at the top of the settings: what each update adds, where to find it and a button that takes you there. New pages (and the headings they sit under) get a small NEW tag in the sidebar until you open them, and a short pop-up lists the new features once after an update.",
                  "Battle.net pop-ups (friend online / offline, invites) now have the Cys look: a dark flat plate, the theme edge with a gold stripe, and the friend's name in gold. They also have their own box in Layout mode (Battle.net pop-ups), so you can put them anywhere. Switch on the Chat page.",
              },
              fixed = {
                  "Quest window: the greeting text and the Current Quests / Available Quests headings no longer show in dark ink when you first talk to a quest giver.",
                  "Cys's Bags: the search is cleared when you close your bags.",
                  "Consumables: food and water from the step below (at least half as good) now count toward your stacks to keep, so 2 stacks of it with 4 to keep buys 2, not 4. Switch on the Consumables page, plus a new option to eat and drink the lower ones first so they get used up.",
              },
            },
            { version = "0.58.14", date = "2026-11-12",
              added = {
                  "Interrupt announcer now works on WoW Forever too. Forever has no combat log for addons, so it watches your own interrupt spells (Kick, Pummel, Shield Bash, Earth Shock, Counterspell, Silence, Spell Lock, Feral Charge) and your target or focus having its cast cut short a moment later. When the game keeps the enemy spell hidden, the line leaves it out (Interrupted Defias Pillager!).",
                  "Damage Meter: report the top 5 of a window to raid, party, guild, say or just yourself from the window menu (after the fight; the game locks the numbers during it).",
                  "New command /cui cpu: how much time CysUI and your other add-ons take per frame, which ones cause the most stutters (frames over 10 ms) and the biggest single spikes, from the game's own add-on profiler.",
                  "Measuring mode for stutters: /cui cpu on, then /reload. While it is on, every part of Cys's UI is timed, and /cui cpu lists which parts take the most time and which cause frames over 10 ms. /cui cpu off (and /reload) ends it; /cui cpu reset starts the count again.",
                  "Nameplates: your target gets gold side marks next to its gold frame, and the other plates fade a little while you have a target (amount on the Nameplates page).",
                  "Nameplates: the name sits on the left above the bar and the level on the right in its difficulty color, with a gold + for elites and Rare for rares (or keep both centred).",
                  "Nameplates: the cast bar sits right under the health bar with the spell name on the left and the time left on the right.",
                  "Nameplates: health text can show percent, value, both or nothing.",
                  "Tooltip: the You have line (how many you carry and have in the bank) is light blue so it stands out.",
                  "Minimap button: the button panel opens out to the left by default; pick left, right or above / below on the Minimap Button page.",
              },
              fixed = {
                  "Friends: the window no longer stays where it was moved aside to. It still opens beside Blizzard's windows (character, spellbook, map...), and goes back to its own spot once they close.",
                  "Battle.net pop-ups (friend online / offline) now show above the chat tabs instead of off the left edge of the screen.",
                  "Cys's Bags: gear you take off is no longer listed under New Items.",
                  "Fixed a stutter on mouse clicks: the right-click menu skin looked through every frame in the game after each click; it now only looks at the menu that opened.",
                  "Conflicts: Details! Damage Meter is now noticed, so you can pick it or Cys's Damage Meter instead of running both.",
                  "Conflicts (Forever): picking Cys's version now really switches the other addon off (it kept loading, so the window asked again after every reload). Review conflicts now also closes the settings window so the conflicts window is not hidden behind it.",
              },
            },
            { version = "0.58.13", date = "2026-11-11",
              added = {
                  "Cys's Quest Tracker (Forever): your tracked quests in the Cys look, grouped under a gold header for each zone with the zone you are in at the top. Click a zone header to fold it, or the QUESTS header to fold the list. A Zone button (and a setting) shows only the quests for the zone you are in. Objective counts sit on the right, colored by how far along you are; a finished quest says Ready to turn in and plays a sound. Quest items get a button beside their quest. Click a quest to open it in the quest log, Shift-click to stop tracking, right-click to focus or share it. It can fade in combat or while the mouse is away and hide in raids. It replaces the game's tracker while on. Turn it on under Modules; settings on the Quest Tracker page, move it in Layout mode.",
                  "Party frames: always in the order tank, healer, then damage (from the roles picked in the group finder or set on the Raid Frames page), so the tank and healer sit in the top two spots. Changes during a fight apply when it ends. Switch on the Unit Frames page.",
                  "Unit Frames: the group leader crown is bigger and bright gold with a dark shadow so it stands out.",
                  "Cys's Bags: Pinned - Alt-click an item (or drop it on Pinned) to keep it at the top of your bags; Alt-click again to unpin.",
                  "Cys's Bags: New Items - whatever came into your bags since you last closed them shows at the top of All Items, and empties when you close the bags.",
                  "Cys's Bags: categories of your own. + New category at the bottom of the sidebar asks for a name and an icon; drop items on it to fill it. Right-click one of your categories to rename it, change its icon or delete it (its items sort themselves again).",
                  "Friends: a fresh look - each friend has a round class icon (or the icon of the game they are in) with a small status dot (green online, yellow away, red busy, blue on the app), the level in gold on the right, their zone in green when it is your zone, quiet gold section headings, and tabs with a gold underline. Offline friends are dimmed.",
                  "Cys's Bags: a + slot at the end of each category - drop an item on it to move the item there. While you carry an item, Pinned and your own categories open up as drop spots even when empty.",
                  "Nameplates: a small sword beside mobs you still need for a quest - kill objectives and mobs that drop a quest item. It goes away once that objective is done. Switch and size on the Nameplates page.",
                  "Unit Frames: a small crown beside the group leader - on the party frames, and on your own frame when you lead.",
                  "Automation: tell your party when you finish a quest's objectives (off until you turn it on; party chat only, never in raids).",
                  "Consumables: keep so many stacks of the best food and water a vendor sells for your level, bought when you open the vendor. Set the stacks on the Consumables page (0 = off).",
                  "Tooltip: item tooltips show how many you have in your bags and in your bank.",
                  "Trainers: a Train all button that learns everything you can learn and afford in one click. Point at it for the count and the total cost.",
                  "Spell Ranks (Forever): a window beside the spellbook. To Train lists what you can learn now with the total cost, then what comes at later levels. Max Ranks shows which spells are behind their best rank. Open your class trainer once to fill in levels and prices; point at a spell for every rank.",
                  "Spell Ranks: a Trainers tab, city by city - your class trainers, then each weapon master and the weapons they can still teach you (ticked when learned; a master with nothing left to teach is left out).",
                  "Unit Frames (Forever): a focus frame. Type /focus on a target to set it; move it in Layout mode; switch on the Unit Frames page.",
                  "Consumables: a gold floor - vendor buying (the restock list too) never takes you below it. 1 gold by default.",
                  "Cys's Bags (Forever): items in the reagent bag are shown with the rest, and the reagent bag has its own section, its own block under All Slots, a row in the sidebar and a slot button beside the four bags.",
                  "Cys's Bags: a split box of its own. Shift-click a stack, type how many, then Split - or To free slot to drop them straight into an empty slot.",
              },
              improved = {
                  "Unit Frames: the corner names are one size smaller by default.",
                  "Chat: when the text entry box sits above the chat window it now goes above the tabs, so the tabs can be clicked again.",
                  "Waypoints (Forever): Ctrl + left-click on the world map works again; it was throwing an error.",
                  "Minimap (Forever): the day / night indicator sits in the map's bottom-right corner instead of hiding under the map, and the queue icon (LFG, battlegrounds) is kept above the map. Move the queue icon in Edit Mode if you want it somewhere else.",
                  "Tooltip and quest colours (Forever): no more errors when pointing at players or mobs in combat, when the game keeps their details locked.",
                  "Minimap Button: a button its addon keeps hidden no longer leaves an empty box in the panel.",
                  "Settings: long option labels were shortened so none run past the edge of the window; one that is still too long wraps onto a second line.",
              },
            },
            { version = "0.58.12", date = "2026-11-11",
              added = {
                  "Unit Frames: an Elite, Rare or Boss tag between the level and the name - Elite in bright gold, Rare in silver, a skull for a boss. Small frames show the short form.",
                  "Unit Frames: a soft gold line along the top edge of the target frame.",
                  "Unit Frames: target of target, pet and party get the same small corner names with a dark shadow as the player and target frames.",
                  "Cast Bar: the target's cast bar can be joined to the bottom of the target frame - same width, one shared edge, and it follows the frame when you move it. Off until you turn it on.",
                  "Frame Combat Text (Forever): a setting to move the number up or down.",
              },
              improved = {
                  "Frame Combat Text (Forever): the number sits in the middle of the health bar instead of the whole frame, so it no longer hangs low over the power bar.",
              },
            },
            { version = "0.58.11", date = "2026-11-11",
              added = {
                  "Damage Meter (Forever): more windows, each showing its own thing - damage in one, HPS in another, the overall total in a third (up to 5).",
                  "Damage Meter (Forever): everything is on the window. Buttons on the title strip for what to show, which fight, the window's own options, reset and a new window. DPS, HPS and Avoidable damage taken join the list.",
                  "Damage Meter (Forever): drag a window by its title strip, drag its bottom-right corner to resize it, and lock it in place with the padlock beside the corner.",
                  "Damage Meter (Forever): class icons, your own row kept in sight, and a spell breakdown panel beside the window - point at a row, or click it to keep the panel open while you fight.",
                  "Cooldown Manager (Forever): on small icons the buff or debuff time takes the middle and the cooldown's own number steps aside while the effect runs (its sweep stays). Placement can be chosen on the Cooldown Manager page.",
              },
              improved = {
                  "Experience bar: quest log XP only counts quests whose objectives you have finished. Plain delivery quests no longer count from the moment you accept them.",
                  "Unit Frames: the corner names are a little larger with a dark shadow, so they read on bright class colors.",
                  "The old Damage Meters page is now called Details Skin (it only ever skinned Details!).",
              },
              fixed = {
                  "Damage Meter (Forever): small numbers showed a long string of decimals.",
                  "Damage Meter (Forever): the windows said the game's meter was switched off while it was counting fine.",
                  "Cast bars (Forever): an error on enemy casts with interrupt-ready coloring switched on.",
                  "WoW Forever: the game's hidden bag bar could still take the mouse and show bag tooltips over things placed in the bottom-right corner.",
              },
            },
            { version = "0.58.10", date = "2026-11-10",
              added = {
                  "Cys's Damage Meter (Forever): our own meter window in the Cys look, fed by the game's built-in damage meter. Damage, healing, damage taken, absorbs, interrupts and dispels; the current fight, overall or an earlier fight. Click its title strip for the menu, point at a row out of combat for that player's spells. It reads no combat log, so it stays light. Its own page and switch under Modules.",
                  "Cys's Swing Timer (Forever): your auto attack as a thin bar that fills from swing to swing, with extra lines for an off hand and a ranged weapon. Move it in Layout mode; it can match the main cooldown bar's width so it sits flush on the Resource Bar. Its own page and switch under Modules.",
                  "Cooldown Manager (Forever): bars of your own. New bar under Your bars adds an empty bar - fill it from its + box, name it, set its icon size and row length, and place it in Layout mode.",
                  "Cooldown Manager (Forever): buff and debuff time on Cys's own icons. While an ability's own effect is running (your Rend on the target, a shout on you) the icon shows the time left as a small gold number at the top and a gold line along the bottom; the cooldown keeps the middle. Switch on the Cooldown Manager page.",
              },
              improved = {
                  "Unit Frames: player and target names are now small in the top-left corner of the health bar, so Frame Combat Text no longer sits on top of the name. Switch and size on the Unit Frames page.",
              },
              fixed = {
                  "Cooldown Manager (Forever): with the global cooldown sweep switched on, every icon on Cys's own bars went grey during each global cooldown (and stayed grey while you kept pressing keys). Only a real cooldown greys an icon now.",
              },
            },
            { version = "0.58.9", date = "2026-11-10",
              added = {
                  "Cys's own cooldown bars: an icon turns red while your target is out of range for that ability (Charge too far away, for example). Switch on the Cooldown Manager page.",
                  "Cys's Resource Bar: your rage, energy or mana as its own bar, for every class. Move it in Layout mode; width, height, text and when it shows are on the new Resource Bar page. It can match the width of Cys's main cooldown bar so the two line up.",
                  "Interrupt-ready cast bars: an enemy cast on the target cast bar and on nameplates is grey while your interrupt is on cooldown, shows a white tick where it comes ready, and turns green once you can use it. For every class with an interrupt (a Warrior's follows the stance). Switches on the Cast Bar and Nameplates pages.",
                  "Frame Combat Text (Forever): the last hit as one still number in the middle of your player and target frames - damage, heals, Miss / Dodge / Parry / Block. Nothing floats or scrolls; each new one replaces the last. Its own page and switch under Modules.",
                  "Cooldown Manager (Forever): your stance or form as its own icon you place in Layout mode (Stance), either just the current one or all of them with the current one lit. Switch on the Cooldown Manager page.",
              },
            },
            { version = "0.58.8", date = "2026-11-10",
              improved = {
                  "Cooldown Manager, Your bars: a spell you added before learning it now shows as a greyed box at the end of its bar, so you can see it is waiting and take it off again.",
              },
            },
            { version = "0.58.7", date = "2026-11-10",
              added = {
                  "Cys's own cooldown bars (Forever, off until you tick it on the Cooldown Manager page): the cooldown and utility rows become Cys's UI bars you drag in Layout mode, with icon size and icons per row on the page, icons that grey out on cooldown, and a Your bars editor at the top of the page: drag an icon to move it, click it to take it off or (for classes with stances or forms) pick the stances it shows in, and click + to add any spell the game is tracking. Which spells the game tracks is still chosen in its own Cooldown Manager.",
                  "Cooldown Manager (Forever): a second switch lets you place the game's tracked buffs row and buff bars in Layout mode too.",
              },
            },
            { version = "0.58.6", date = "2026-11-10",
              added = {
                  "Cys's Cooldowns (Forever): the game's Cooldown Manager gets the Cys look - square icons with a thin edge in your Border color, a square cooldown sweep, flat buff bars, timer and stack numbers at sizes you choose, a gap between icons, and a switch for the yellow shade the game puts on an icon while its effect is running. A Choose spells button opens the game's own Cooldown Manager; where the rows sit stays in Edit Mode. New Cooldown Manager page; switch under Modules.",
              },
              fixed = {
                  "Battle Shout alert (Forever): no longer comes up in combat while the shout is still running. The game hides buffs from addons in a fight, and a hidden shout was read as a missing one.",
                  "Conflicts window (Forever): Apply and reload now saves your choices and reloads on the click, instead of only telling you to type /reload.",
              },
            },
            { version = "0.58.5", date = "2026-11-06",
              improved = {
                  "Minimap Button: the Cys's UI crest is a bit smaller, in line with the other minimap icons.",
                  "Character window: chest, wrists, hands, legs and feet show their enchant beside the slot, or No enchant in red (switch on the Skins page).",
                  "Party frames: healers get a small healer cross in the corner (a Priest by default; set other healers on the Raid Frames page).",
                  "Minimap: the zone name bar is flat, a soft dark strip with a thin line under it instead of a gold box.",
                  "Minimap (Forever): Blizzard's tracking and AddOns buttons no longer float beside the map. Right-click the minimap for tracking; the Cys's UI crest holds your addon buttons.",
                  "Spelling: settings and notes use American spelling (color, colored).",
              },
              fixed = {
                  "Nameplates: a raid marker (skull, star...) shows on the nameplate as soon as it is set, without swapping targets.",
                  "Flight map (Forever): shows the map again (the skin covered it and resized the window); Blizzard's own flight map is used there for now.",
                  "Quest tracker (Forever): its background now grows and shrinks with the quest list.",
              },
            },
            { version = "0.58.4", date = "2026-11-06",
              improved = {
                  "Chat: short channel names - [1. General] becomes [Gen], [2. Trade] becomes [T], [Guild] becomes [G] (switch on the Chat page).",
                  "Chat: the tabs are flat Cys plates (Blizzard's tab art is gone) with the gold line under the open one, and the input box only shows its dark panel while you type.",
                  "Cys's Bags: slightly smaller slots, 12 per row, and each section's last row is finished with empty dark slots so every section is a neat block.",
                  "Cys's Bags: the window grows and shrinks to fit your items, so there is nothing to scroll (up to most of the screen height); the top edge stays where you put it. Switch on the Automation page.",
                  "Cys's Bags: a < button at the bottom of the sidebar collapses it to icons only (hover an icon for its name), so the items get more room; > opens it again.",
                  "Character window (Forever): the three small tabs above the stats lose Blizzard's round rings and get an even quiet edge, gold on the open one; the Equipment Manager's Equip, Save and New Set buttons are flat Cys buttons instead of red ones.",
                  "Windows: looting no longer pushes an open Cys's UI window aside and back.",
                  "Skills: the Skill Tracker box is replaced by skill-up text. When a weapon skill, Defense or profession goes up, a line like Axes 13 / 85 floats up above your player frame and fades. It moves in layout mode and now works on WoW Forever too.",
                  "Windows: the Cys's UI settings, Friends and Heal Advisor windows no longer jump to the left a moment after opening; they only move aside when a Blizzard window is open.",
                  "Esc menu: a gold Cys's UI button (between Shop and AddOns) opens the settings, like other big UIs have. Switch on the General page.",
                  "Cys's Bags: Sort and Junk are now small icons beside the search box (Sort turns red while sorting; click again to stop), the old Guide button is gone, and each Armory set has its own row under Armory Sets in the sidebar.",
                  "Cys's Bags: a small icon in front of each sidebar category, a quieter Inventory count in the title, and no more white edge on common items.",
                  "Cys's Bags: categories with nothing in them are hidden from the sidebar (they come back while you hold an item, so you can still drop it there), and the bags open by themselves at a vendor, bank, mailbox or Auction House and close again when you leave. Both have switches on the Automation page.",
                  "Quest tracker (Forever): the Cys dark background with the gold edge, a little roomier around the quests (switch on the Skins page). Map & Quest Log: zone names in the quest list are gold.",
                  "Quest objectives are colored by progress (soft red, amber, yellow; finished ones dim green) in the quest tracker on Forever and in mob tooltips on both clients. Switch on the Skins page.",
                  "Classic Era: clams, sacks and other openable items in your bags open by themselves out of combat (switch on the Automation page).",
                  "Roll Tracker: no longer pops open by itself when people join or leave the group; it opens when someone in the group does a /roll (passes typed in chat are still counted).",
                  "Group invites: optionally accepted straight away when they come from a friend or guildmate (hold Shift to see the popup). Off until you tick it on the Automation page.",
                  "Deleting an item: the DELETE word is typed in for you, so you only confirm (switch on the Automation page).",
                  "Action bars: the gold slot edges are now 1 pixel thin by default, so the bars look lighter. Thin slot borders on the Action Bars page brings back the 2 pixel edge.",
                  "Window style: a new Soft look (the default) with warm charcoal panels that let a touch of the world through and quieter frame edges; hover and selected highlights stay bright. Classic keeps the old flat black. Settings > Skins (needs a /reload).",
                  "Windows: Cys's Bags, Cys's Bank, Roll Tracker, Friends and Skill Tracker (and the Level-up spells box) are dragged by their title bar (the Skill Tracker and Level-up box by their body) to any spot, and Bags, Bank and Friends get a small resize grip in the bottom-right corner. Layout mode no longer shows boxes for them, so it only holds bars, unit frames, chat, minimap, tooltips and alerts.",
                  "World map on Forever: keeps Blizzard's own size, spot and title bar (with its + and X) and only gets the dark look, instead of being shrunk and moved, which squeezed the window.",
                  "Border color: Gold is now a softer, muted gold so frames look calmer. The old bright gold is still there as Bright gold (Settings > Skins) for bright zones like the Barrens.",
                  "Target frame and nameplates: new icon size settings for target buffs and debuffs (bigger by default) and for your debuffs on nameplates.",
                  "Target frame: buffs and debuffs now really show in combat on Forever, with icons, stacks, timers and debuff-type borders. The game draws them into Cys's UI icons, so they work even while it locks aura details.",
                  "Nameplates: your debuffs on enemies now show in combat on Forever.",
              },
            },
            { version = "0.58.3", date = "2026-11-05",
              improved = {
                  "Target frame and nameplates: new icon size settings for target buffs and debuffs (bigger by default) and for your debuffs on nameplates.",
              },
              fixed = {
                  "Target frame: buffs and debuffs now really show in combat on Forever, with icons, stacks, timers and debuff-type borders. The game draws them into Cys's UI icons, so they work even while it locks aura details.",
                  "Nameplates: your debuffs on enemies now show in combat on Forever.",
              },
            },
            { version = "0.58.2", date = "2026-11-05",
              added = {
                  "Window stacking: the Cys's UI settings, Friends and Heal Advisor windows open side by side with Blizzard's windows (character, spellbook, quest log, map) and push or close each other like Blizzard's own, instead of opening on top of them. Turn it off under General (reload).",
              },
              improved = {
                  "Modules page: a new Only show modules that are turned off box at the top, so switched-off modules are easy to find and turn back on.",
                  "Raid Debuffs: turned off on Forever, where the game hides the names of other players' debuffs in combat. It still works on Classic Era.",
              },
              fixed = {
                  "Target frame: buffs and debuffs stay up in combat on Forever, with their icons, stacks, timers and debuff-type borders.",
                  "Nameplates: your debuffs on enemies show in combat on Forever again.",
                  "Settings: the Reload UI button works on Forever (outside combat).",
                  "Player buffs: on Forever a buff whose details are locked in combat (like Lightning Shield) stays on your buff bar.",
              },
            },
            { version = "0.58.1", date = "2026-11-04",
              improved = {
                  "Upgrade: new Expertise and Armor Penetration stats for Forever gear, and Spell Pierce is read as Spell Penetration.",
                  "World map: on Forever the whole Map and Quest Log window gets the dark look, with flat zone headers, a flat zone bar joined to the window and a flat search box.",
                  "Totem Bar: the weapon imbue button shows its time left and a green edge while the imbue is on.",
                  "Upgrade (Forever only): ready-made leveling profiles for every spec, shown only for your own class, that switch by your level: Shaman (Earth Warden tank, Enhancement, Elemental, Restoration), Warrior, Paladin, Hunter, Rogue, Priest, Mage, Warlock and Druid. Follow my talents picks the set for your main talent tree. Add them from the Upgrade page. The weights come from Forever beta advice and will change.",
                  "Nameplates: a Shaman with Rockbiter Weapon on counts as a tank for threat colors, unless you set Damage or Healer for your group.",
                  "Gossip and guild charter windows: on Forever, dark text is easy to read and the panel wraps the buttons and scroll bar.",
                  "Cys's Bank: turned off on Forever, which has the rebuilt bank; Blizzard's bank is used there.",
              },
              fixed = {
                  "Target range text no longer causes a blocked action in combat on Forever.",
                  "Closing the bank no longer throws an error on Forever.",
                  "Totem Bar: dropped totems show in combat on Forever again, with their icon, edge, swipe and time left.",
                  "Kill Tracker: kills in combat on Forever are counted from your XP bar when the game hides the kill message.",
                  "Unit frames: health and mana numbers and percentages show on Forever again, and so does the mana cost of the spell you are casting.",
                  "Settings search: a longer word still finds the setting (percentage finds percent).",
                  "Cast bars: the target cast bar and nameplate cast bars work on Forever again, running off the game's own cast timer.",
              },
            },
            { version = "0.58.0", date = "2026-11-04",
              added = {
                  "WoW Forever: Cys's UI runs on the new WoW Forever client. Anything Forever does not allow (it hides the combat log from addons) turns itself off there: Interrupt Announcer, Taunt Alert, Tremor Alert, Cys's Combat Log, Combat Numbers, Cys's Armory, the Equipment Flyout, the Skill Tracker and the heal test.",
                  "Character window skin: Forever's new character window (Reputation, Skills, PvP, Currency and Statistics tabs) gets the flat dark look, square slots and side tabs.",
                  "Damage meter skin: Blizzard's built-in damage meter on Forever gets flat bars, a dark panel and a flat header.",
                  "Settings search: a search box in the /cui top bar finds settings by page name or by any label on a page, opens the page and lights up the match.",
                  "Options window: Cys's UI has its own page under Options, AddOns, with a button that opens /cui.",
                  "Totem Bar: the Keep action-bar macros option is now on the Totem Bar page too, and missing macros are put back by themselves while it is on.",
              },
              improved = {
                  "Heal prediction: on Forever it shows real incoming heals from every healer, with an overheal sliver past the frame edge.",
                  "Right-click menus: Forever's newer menus get the dark look too.",
                  "Unit frames: on Forever, right-click opens Blizzard's unit menu, and out of range party and raid members still fade.",
                  "Buff icons: right-click still cancels buffs on Forever.",
                  "Aura timers: the game's own countdown on small aura icons is shrunk to fit the icon.",
                  "Vendor: the Sell Junk button hides while auto-sell junk is on.",
                  "Gossip, quest and trainer windows: quest names are easy to read and the panel wraps the buttons on Forever.",
                  "Trade window and pop-ups: the Forever versions get the dark look too.",
                  "Totem Bar: Blizzard's own totem bar is hidden on Forever while Cys's Totem Bar is on, and only one timer shows on each slot.",
                  "Shaman blue options are hidden on Forever, where Shamans are already blue.",
              },
              fixed = {
                  "Totem Bar: left-click drops the totem on clients that cast on key down.",
                  "Forever: fixed errors from locked values in unit, raid and target frames, the totem bar, Upgrade, bags, the bank and Heal Advisor.",
                  "Forever: action bar cooldowns, Edit Mode, party frames and the world map no longer break after Cys's UI loads.",
                  "Forever: Blizzard's gryphons, bar art and bag bar are hidden again, and the pressed button square fits the button.",
              },
            },
            { version = "0.57.0", date = "2026-11-03",
              added = {
                  "Consumables: self-updating macros (Cys Food, Cys Drink, Cys HP Potion, Cys MP Potion, Cys Bandage, Cys Healthstone) that always use the best item you can use right now. Conjured food and water go first, and new items work without an update because each item is read from its own tooltip.",
                  "Consumables restock list: drop items from your bags onto the list, set how many to keep, and vendors that sell them top you up automatically, with the cost in chat.",
                  "Automation page: fast loot, auto accept and turn in quests (hold Shift to pause), and a Ding message when you level. Everything is off until you tick it.",
                  "Auto release in battlegrounds: your spirit releases by itself when you die in a battleground, and it waits if you have a Soulstone or Reincarnation.",
                  "Group level check: lists anyone in your group who is below the dungeon's level range, both while your group is listed in Looking For Group and once you are inside.",
                  "Decline duels and guild charters: duel requests from strangers and charter signing requests close by themselves. Friends and guildmates still get the normal popup.",
                  "Cursor ring: a ring around your mouse cursor while in combat.",
                  "Durability: Blizzard's armor figure is replaced by a small movable box that only shows when gear needs repairing or is broken.",
                  "Minimap tracking menu: right-click the minimap for a Cys-styled tracking list (Find Herbs, Find Minerals, Track Beasts and the rest).",
                  "Quest rewards: a gold coin marks the reward that sells for the most.",
                  "Kill Tracker: tells you when killing your target, or your next kill, will level you up.",
                  "Combat Numbers: two movable, resizable boxes in layout mode, and a Flash in place style that fades one number in and out, dead centre.",
                  "Trainer recording: opening your class trainer saves its whole spell list, used to build level-up guides for every class.",
                  "Layout mode: a minimize button, Scale for every box, and size controls for Raid Frames and Raid Debuffs.",
              },
              improved = {
                  "Module switches are saved per character, so turning something off on one character no longer turns it off on all of them.",
                  "Border color: highlights, hover glows, checkmarks, scroll handles and the cursor ring now follow your Border color setting (Gold, Class color, Black, Grey).",
                  "Settings window: a Layout mode button sits in the top bar, closing layout mode brings the settings back, and the pages under each heading are in A to Z order.",
                  "Buttons all share one flat style. The main choice gets a gold edge instead of a solid gold fill.",
                  "Upgrade: two-handers are compared with your main hand and off-hand together, and a one-hander you could swap in for a two-hander is scored with the best partner in your bags.",
                  "Heal Advisor: finds every rank even when the spellbook's Show all spell ranks box is off, and always counts healing talents.",
                  "Looking For Group window: wider Group Browser, the scroll bar sits inside the window, and lighter borders.",
                  "Raid Debuffs: only shows effects your group can really apply at their level, and that you have learned.",
                  "Welcome window: Skip now asks first and says what you keep.",
                  "Layout mode: every box is sorted into the right Show group.",
                  "Threat Bar is now off by default, since the nameplates already show threat.",
                  "Conflicts: Connoisseur & Restocker and Drop The Cheapest Thing are now detected.",
              },
              fixed = {
                  "Friends window: Whisper on a Battle.net friend now opens a Battle.net whisper to that friend, not /say or your last /r.",
                  "Modules page: long descriptions no longer run into the next card.",
                  "Conflicts window: long addon names fit their buttons.",
                  "Combat Numbers: the game's own pet, totem and damage-over-time numbers are hidden along with the rest.",
              },
            },
            { version = "0.52.0", date = "2026-10-31",
              added = {
                  "Threat Bar: a flat bar showing your threat on your target. Colors flip for tanks (green when you hold it, red when you are about to lose it). Falls back to a Safe / Gaining / Close / Tanking status when the game gives no percent. Move and resize it in layout mode.",
                  "Action bars: icons turn red when your target is out of range and blue when you lack the mana, rage or energy. Both can be switched off on the Action Bars page.",
                  "Skins: the game's own quest tracker gets a dark panel with the border color (it has its own switch on the Skins page).",
              },
              improved = {
                  "Welcome window: says that Cys's UI only skins Questie's tracker and moving it works as before.",
              },
            },
            { version = "0.51.0", date = "2026-10-31",
              added = {
                  "Combat Numbers: floating numbers on your own frames. Damage you take, healing you receive and Miss / Dodge / Parry / Block / Resist show on the player frame; your damage, your pet's damage, your heals and your own misses show on the target frame. Crits pop in bigger.",
                  "Combat Numbers has a test button, a text size setting, a toggle for every kind of number and an option to turn off the game's own floating numbers.",
              },
              improved = {
                  "Welcome window: new Your screen step that shows your resolution (and whether it is ultrawide), recommends pixel perfect or the 1080p layout for it, and lets you pick right there.",
                  "Layout mode: the centre cross and grid lines now use your Border color (gold, class color, black or grey).",
                  "Layout mode grid: only the centre cross is always shown. The smaller grid lines fade in near the box you are dragging and fade out as you move away, so wide and ultrawide screens no longer fill with lines.",
                  "Combat Log Class tab: the player name shows once per player, shield blocks read as a count with the block rate and damage stopped beside it, and the detail text sits next to the numbers instead of far to the right.",
              },
              fixed = {
                  "Combat Log: column headers now line up exactly over their columns.",
              },
            },
            { version = "0.50.2", date = "2026-10-31",
              improved = {
                  "Combat Log Player tab: the damage / healing switch and the player picker are now drop-down lists instead of cycle buttons.",
                  "Combat Log bars are flat solid color strips instead of the rounded Blizzard status bar texture.",
              },
              fixed = {
                  "Combat Log: totems with a rank number in their name (Searing Totem II, Stoneskin Totem III and so on) are now credited to the Shaman who dropped them, with their uptime and damage, instead of showing up as their own player.",
                  "Combat Log: long text on the Class tab and the empty tab messages no longer wrap onto two lines.",
              },
            },
            { version = "0.50.1", date = "2026-10-31",
              improved = {
                  "Combat Log window: the close button is now a flat dark square that turns red when the mouse is over it, and the paging buttons are flat translucent dark with a thin border.",
              },
              fixed = {
                  "Combat Log: the Showing damage / Prev / Next buttons only appear on the Player tab, also when there are no runs yet.",
              },
            },
            { version = "0.50.0", date = "2026-10-31",
              added = {
                  "Combat Log window redesigned: flat charcoal panels with a one-pixel border, a left column for runs and fights, and a right panel with the tabs, a column header strip and a table of status bars.",
                  "The window can be resized with the grip in the bottom right corner, and it remembers its size and position. /cuilog reset puts it back in the middle.",
                  "Every tab now has labelled columns and bars (shares of damage, healing, avoidable damage, uptimes, blocks, utility and deaths).",
              },
              improved = {
                  "Tooltips now open beside the window instead of over the row, and use colors: white spell names, red damage numbers, green healing and dispels, gold interrupts and mechanics.",
                  "The fights list in the left column shows as many fights as fit the window height.",
              },
            },
            { version = "0.49.0", date = "2026-10-31",
              added = {
                  "Combat Log boss list rebuilt for the 15-60 dungeons: Ragefire Chasm to Upper Blackrock Spire, Stratholme, Scholomance and Dire Maul, 190+ bosses matched against a Classic database. The raid bosses are gone.",
                  "Combat Log Mistakes tab now also counts dungeon mechanics that land on a player (Druid's Slumber, Naralex's Nightmare, Arugal's Curse, Earthgrab, Deep Sleep, Hex, Deep Slumber) and tells you when the Deadmines Goblin Engineer got its Remote-Controlled Golem out.",
                  "Combat Log Class tab: attacks blocked and damage blocked, Bloodrage casts, Earth Shock damage and casts, melee damage dealt with Rockbiter on your weapon (your own character), and Searing Totem and Fire Nova Totem casts and damage.",
                  "Combat Log Uptimes now include Strength of Earth, and totems that deal damage are credited to the Shaman who dropped them.",
              },
              improved = {
                  "The avoidable damage list now holds only checked spells (Rain of Fire from Zul'Farrak Firecallers); add more with /cuilog avoid and a spell id.",
              },
            },
            { version = "0.48.0", date = "2026-10-31",
              added = {
                  "Combat Log Mistakes tab: damage taken from avoidable abilities (Rain of Fire, Inferno, Conflagration, Living Bomb) per player, with a breakdown on hover. Add your own with /cuilog avoid and a spell id.",
                  "Combat Log Uptimes tab: Sunder Armor, Faerie Fire, Curse of Recklessness, Demoralizing Shout and Thunder Clap uptime on each boss attempt, plus how long each player had Shield Block, Stoneskin or Windfury Totem, and how long their Tremor, Windfury and other totems stood.",
                  "Combat Log Utility tab: interrupts (and what they stopped), dispels (and what they removed), and taunts landed or resisted for each player.",
                  "Combat Log now also records taunts landed and resisted, and keeps the lists of what each player interrupted and dispelled.",
              },
            },
            { version = "0.47.0", date = "2026-10-31",
              added = {
                  "Combat Log rebuilt as a run viewer: every dungeon or raid you enter is recorded as one run, from walking in to walking out (running back after a death does not split it). Open it with /cuilog.",
                  "Each run keeps bosses (every kill and wipe on its own), trash, and every player's damage, healing, damage taken, casts, crits, interrupts and dispels, with a per-ability table (total, casts, per minute, average, crit %).",
                  "Deaths list with the killing blow, overkill, damage taken and healing received; hover a death to see the last 10 events that hit that player, including buffs lost and debuffs gained.",
                  "The last 3 to 10 runs are saved between sessions (your choice). Commands: /cuilog start, /cuilog end, /cuilog boss (marks your target as a boss), /cuilog clear. Optional checkbox turns on the game's own combat log during a run.",
              },
              improved = {
                  "Boss detection now uses a boss list checked against BigWigs data: every Molten Core to Naxxramas boss, Onyxia, Zul'Gurub, plus Deadmines, Dire Maul, Stratholme and Zul'Farrak bosses. Other dungeon bosses can be added with /cuilog boss.",
                  "The old list of the last 15 fights is gone; the log is now organised by run instead.",
              },
            },
            { version = "0.46.0", date = "2026-10-31",
              added = {
                  "Combat Log (Cys's logs): open it with /cuilog or from /cui. Every fight your group is in is summed up: damage, healing and damage taken per player (hover a bar for the spells), deaths with the last hits before each one, interrupts and dispels. The last 15 fights are kept between sessions, and you get a one-line recap when you die.",
                  "Taunt Alert: a message across the screen when another tank, a Hunter pet or a Druid taunts a mob you were tanking, and when your own taunt is resisted.",
                  "Missing Buffs: icons for Fortitude, Mark of the Wild, Arcane Intellect and Divine Spirit when your group is missing them, only for classes that need them. If you can cast the buff the number is how many people lack it; if someone else can cast it and you lack it you see a !. Out of combat only.",
                  "Group loot boxes: small numbers on the Need, Greed and Pass buttons show how many people chose each, and hovering shows who.",
                  "Unit Frames: party members who are out of range fade, and a player you target shows a rough distance (10 / 28 / 28+ yd).",
              },
              improved = {
                  "Tremor Alert now only shows in combat, and only for mobs that are fighting you or someone in your group, so mobs with a nameplate that you are not fighting no longer trigger it. There is a checkbox if you want the old behavior.",
              },
            },
            { version = "0.45.0", date = "2026-10-31",
              added = {
                  "CysUpgrade: a line under the score says what a swap would take off, for example You would lose: Reinforced Armor +8 (+0.8 EP). Reapply on the new item?",
                  "CysUpgrade: an armor kit suggestion on chest, legs, gloves and boots, the best kit for your level with its EP (Light through Rugged). With Auctionator installed it also shows the kit price and EP per gold; otherwise it says if available.",
                  "CysUpgrade: a Both with the kit line compares the new item and what you wear with the same best kit on each, so a kit cannot make one side look better than it is. On an item you are wearing, a note says how much armor a better kit would add.",
              },
              improved = {
                  "CysUpgrade now scores items without enchants and armor kits (base against base), so your kit no longer hides a real upgrade. The enchant shows on its own line instead. The With the same enchant line is gone.",
              },
            },
            { version = "0.44.1", date = "2026-10-31",
              fixed = {
                  "CysUpgrade now counts enchants and armor kits on the item you are comparing against (for example Reinforced Armor +8 on your gloves), so swapping to a new item shows the real armor you would lose.",
              },
              improved = {
                  "CysUpgrade: a Sidegrade now says which way it leans, Sidegrade (slightly better), (slightly worse) or (about equal), so a small loss does not read like a reason to swap.",
              },
              added = {
                  "CysUpgrade shows a second line, With the same enchant, with the label the new item would get if you put the same enchant or armor kit on it.",
              },
            },
            { version = "0.44.0", date = "2026-10-31",
              improved = {
                  "CysUpgrade labels: the score now reads like +0.3 EP (+7%) Sidegrade. Big upgrade is 25% or more, Upgrade is 10% or more (and at least 1 EP), Downgrade is 10% or more worse (and at least 1 EP), anything else is a Sidegrade, and an empty slot is an Upgrade.",
                  "CysUpgrade now compares against the item in the Armory set linked to your active profile (for example the Tank set's belt) instead of whatever you are wearing, so switching sets no longer changes a label. With no set linked it still compares with what you wear. The bag arrow shows for Upgrade and Big upgrade.",
              },
            },
            { version = "0.43.4", date = "2026-10-31",
              added = {
                  "Tremor Alert: a green message (with a sound) now shows when your Tremor Totem breaks a fear, charm or sleep on someone in your group. It has its own checkbox on the Tremor Alert page.",
              },
              improved = {
                  "Tremor Alert: when another Shaman in your group drops a Tremor Totem, the alert now reads Tremor Totem is down with their name, instead of asking you to drop one.",
                  "Group loot boxes: icon, roll buttons and item name now fit inside the box and line up (Need, Greed and Pass were each sitting a little higher than the last), Blizzard's corner art and button frames are hidden so a real roll looks like the Preview, and the default size is 270 x 46. Boxes saved too small or too tall are reset to that default once; the size sliders now stop at 200 x 40 so they cannot be squeezed unreadably small.",
              },
            },
            { version = "0.43.3", date = "2026-10-31",
              added = {
                  "Blue Shamans: a checkbox on the Unit Frames page draws Shamans blue (the later-expansion color) instead of Classic Era's pink, in Cys's UI frames, chat names and any other addon that uses the game's class colors. Turning it off needs a /reload.",
              },
              fixed = {
                  "Skins: the right-click menu skin no longer puts a dark cover over the menu entries (on unit frame menus the choices could not be read); it now darkens the menu's own background instead.",
              },
            },
            { version = "0.43.2", date = "2026-10-31",
              fixed = {
                  "XP bar: rested XP now shows as a full-height blue segment starting right after your XP and drawn over the quest segment (rested is used up first), instead of a thin line along the bottom edge.",
              },
            },
            { version = "0.43.1", date = "2026-10-31",
              improved = {
                  "Updates: Cys's UI is now also being published on CurseForge and Wago, so their addon apps can update it. These are alpha builds, so the apps only offer them to people who switch the addon to the alpha channel.",
              },
            },
            { version = "0.43.0", date = "2026-10-30",
              added = {
                  "Welcome window: shown once on first load. Step 1 matches the action bars to the game and hides Blizzard's XP bar, step 2 picks the border color, and the last step points to the settings. /cui welcome shows it again.",
              },
              improved = {
                  "Layout mode: if the settings window was open when you started /cui layout (the Move and resize button), pressing Done brings it back.",
              },
            },
            { version = "0.42.0", date = "2026-10-30",
              added = {
                  "Heal Advisor (new, healers): /cuirank opens a window for Druids, Paladins, Priests and Shamans that reads your level, the heal ranks you know, bonus healing, Intellect, Spirit, mana and your healing talents, and names the rank to use for small hits, general healing, heavy damage, an emergency and group healing. It compares your ranks by heal per mana, counting the penalty on bonus healing for low-level and far-below-your-level ranks, so it never needs a health number (made for healing strangers) and only names spells you know. Talents are read from their own in-game tooltips: cast-time and healing-bonus talents change the numbers, mana-cost talents are already in the game's mana costs, and crit or chance talents are listed but not counted. Press Scan to save your stats and talents; the advice keeps using that scan until you scan again, and a popup says when learning a spell or leveling up changes the advice. Priest, Druid and Paladin are new and still to be checked in game. Find it under Class > General.",
                  "Heal Advisor preview and report: the settings page (and /cuirank preview druid) shows the window with a made-up level 40 healer of any of the four classes so you can check the layout, and Copy report (or /cuirank report) builds a plain-text list of your ranks, spell IDs, mana costs and talents to paste into a GitHub issue. Nothing is sent anywhere.",
              },
              improved = {
                  "Settings window: Collapse all and Expand all buttons under the sidebar list fold or unfold every heading at once.",
                  "Heal test (/cuiheal): it now scans you by itself and opens a small Heal Test box with the steps, a list of your heal ranks that ticks off as each one is cast cleanly (critical heals ask for a recast; full health is fine), and a Copy report button that splits the report into parts that fit the Discord /bug command (1500 characters). Closing the box turns the test off. /cuiheal off and /cuiheal clear also work. The chat spam is gone and the test moved from Unit Frames to the Heal Advisor.",
                  "Heal Advisor rank rules: spells sit in families per class (main = the slow efficient ladder, fast = the quick heal; Priest Lesser Heal, Heal and Greater Heal are one ladder). Heavy damage is your biggest main heal within 10 percent of your best heal per mana, General healing is the next size down that is also within 10 percent (faster, less overheal), Small hits is the smallest rank within 20 percent that heals at least a fifth of the heavy heal, and Emergency is your biggest fast heal (Flash Heal, Lesser Healing Wave, Regrowth direct heal, Flash of Light). Paladins use Flash of Light for Small and General and Holy Light for Heavy. Druids and Shamans with Nature s Swiftness get a note on the Emergency row. Heal-over-time parts, absorbs and cooldowns are left out.",
                  "Player frame: the mana bar is a little taller and shows a number on its right side. Pick current, current / max, percent or off in Settings > Unit Frames (player only).",
              },
              fixed = {
                  "New installs: Blizzard's experience and reputation bars are now hidden by default (the option existed but started off, so the game's bar showed next to Cys's XP bar). Only the action bars the game itself has switched on are shown at first, instead of every bar at once, and Action Bars 6 to 8 start off. Existing setups are not changed. The same switch is now also on the XP Bar page, and the Action Bars page has a Match the game's bars button that turns off every bar the game itself has switched off.",
              },
            },
            { version = "0.41.0", date = "2026-10-30",
              added = {
                  "Level-Up Spells, Spell Scout (new): when you level up or open your class trainer, a small box lists the spells worth buying now with the reason for each. It reads your spellbook, so spells you have are left out and anything you skipped stays on the list (marked 'from level N'). Optional picks are tagged. Guides so far, all Shaman: Earth Warden (the community tank build, from level 1), and Enhancement, Elemental and Restoration (from level 1, built from Wowhead's Classic Era leveling guides). At level 10, and again when you get a second talent spec, it asks which guide you are following (once per character); you can change it any time in the settings. The box also lists what to skip at your level and why (for example Lightning Bolt ranks that are pull-only), and the settings page has a which-spell-to-use cheat sheet. Settings: /cui -> Level-Up Spells; drag the box with the left mouse button to move it (or use /cui layout); /cuilevel shows it, /cuilevel 30 previews level 30, and /cuilevel 24 restoration previews another guide without changing yours (/cuilevel list names them).",
                  "Trainer scan: type /cuiscan at your class trainer to save its spells, levels and costs, and to check the guide's levels against the real ones.",
                  "Tremor Alert (new, Shaman): a Tremor Totem icon with 'Mob - ability' lines when a mob that fears, charms or sleeps is in the pack (nameplates, your target, mouseover, party targets, or mobs fighting your group). It ships with a dungeon list (Wailing Caverns to Scholomance, bosses plus a few trash packs; entries marked ? still need checking in game) and learns the rest: when a hostile NPC puts a fear, charm or sleep debuff on you or a party member, the mob and spell are saved and shown next time. NPCs only, never players or pets, and it stays off in battlegrounds and arenas. One line per mob (the same mob twice is still one line, marked x2), up to three mobs. Left-click and drag to move it (or /cui layout); /cuitremor shows a test alert with a random boss or a small pack, /cuitremor list shows what it learned, /cuitremor clear forgets them.",
                  "Battle Shout Reminder (new, every class but Warrior): shows 'BATTLE SHOUT MISSING - ask your Warrior' when a Warrior is in your group and you do not have the buff. On by default for Rogues, Hunters, Paladins, Shamans and Druids (Enhancement and Earth Warden gain the most); casters and healers can switch it on. Options on the Battle Shout page under Class: hide while resting, only in combat; move it with /cui layout.",
                  "Class support list: the README, FEATURES.md and the new settings page show which classes and specs each module covers and what is still to add.",
              },
              improved = {
                  "Settings: every button that cycled through choices when clicked is now a drop-down (Interrupt channel, Kill Tracker format, unit and raid frame health text, role icons, XP bar numbers and colors, waypoint arrival distance, Spell Scout guide).",
                  "Spell Scout settings: the which-spell-to-use cheat sheet now sits at the top of the page and follows the guide you picked, and the page lists every slash command.",
                  "Settings window: the sidebar headings fold and unfold (click one; it is remembered), and the fold marks are [+] and [-], and there is a new Class section: General (Spell Scout) first, then every class in its class color (yours first, Shaman in blue) with that class's pages under it (Shaman: Totem Bar and Tremor Alert; Warrior: Battle Shout), listed A to Z with a bullet in the class color. The Battle Shout page shows its options on every class. Classes with nothing yet say (soon), so it works as an overview of what each class has. Pages can be tagged with a class when they are registered.",
                  "Spell Scout: the which-spell-to-use cheat sheets for all four Shaman guides were rewritten (rotations, imbues, totems, stats, level notes).",
                  "README: a Class support table and a 'Help test: healing numbers' note (/cuiheal works at full health).",
              },
            },
            { version = "0.40.0", date = "2026-10-30",
              added = {
                  "Totem bar (Shaman): each slot is now a button. Left-click drops the totem you picked; right-click a slot to pick a different one (only totems you know are listed).",
                  "Drop all: one button that drops your picked totems in order, one per press (right-click it for options). Right-click a slot to leave that element out of Drop all.",
                  "Timers: each slot shows the time left on the totem that is down.",
                  "Alerts: a slot flashes (with a chat line and a sound) 10 seconds before a totem runs out, and tells you when one is destroyed. Both can be switched off in the Drop all menu.",
                  "Loadouts: save your four picks under a name and switch in one click, or with /cystotems load <name> (works in a macro).",
                  "Action-bar macros: switch on 'Keep action-bar macros in step' in the Drop all menu and CT_Earth, CT_Fire, CT_Water, CT_Air and CT_DropAll are made and kept up to date. Drag them onto your bars once; they follow your picks.",
                  "Interrupt announcer (any class): says 'Interrupted <target>'s <spell>!' when one of your spells interrupts a cast. Pick the channel and the wording under /cui -> Interrupts.",
                  "Waypoints (TomTom-style): Ctrl + left-click the world map, or type /way 45.2 62.1 Name, and an arrow shows the way with the distance and time left. Right-click the arrow to clear it. Settings: /cui -> Waypoints; move it with /cui layout.",
              },
              improved = {
                  "Layout mode: a faint grid, a brighter center cross, and guide lines while you drag. A box lines up with the screen center or another box (green = centered with it, blue = edges lined up) and snaps there when you let go. Edges and centers also snap to the grid lines. Scroll the mouse wheel over a box to nudge it one pixel (Shift = sideways, Ctrl = 10 at a time). Grid lines can be turned off in the layout panel. A Show: button at the top of the layout panel limits the boxes to one group (action bars, solo, party and loot, raid, or windows and info), like ElvUI.",
                  "Upgrade tooltip: a stat change is green when it adds EP and red when it costs EP, so a slower weapon you weight negatively for speed shows green instead of red.",
              },
              fixed = {
                  "Totem action-bar macros now follow the totem you pick (the icon no longer stays on the old one), and the Drop all button shows your four picked totems instead of a blank square.",
              },
            },
            { version = "0.39.5", date = "2026-10-30",
              improved = {
                  "Armory: the Take off button asks for a second click before it strips your gear. The 'All' button is gone from the Alt flyout, so one slot can't turn into everything by accident.",
                  "Item tooltips: the CysUpgrade line has a gold label so it stands apart from the Armory's blue line.",
              },
              fixed = {
                  "Macro window: the panel now wraps the Delete / New / Exit buttons instead of letting them hang off the bottom, the macro list's scroll bar is flat, the macro text box has the Cys edge, and the macro / icon slots are flat boxes instead of Blizzard's stone slots.",
              },
            },
            { version = "0.39.4", date = "2026-10-30",
              added = {
                  "Take off gear: Alt-hover a slot on the character window for 'Take off' (this slot) and 'All' (everything that can lose durability; Shift also takes rings, trinkets and the rest). Handy for death runs. The Armory panel has Take off and Put back buttons, and /armory unequip, /armory putback.",
                  "Armory sets remember the Upgrade profile you were using when you saved them. Wearing the set switches to that profile, so you stop seeing tank upgrades while healing. Change it with /armory profile <set> <profile|none>.",
              },
            },
            { version = "0.39.3", date = "2026-10-30",
              added = {
                  "Update notice: Cys's UI shares its version with your guild, party and raid. If someone has a newer one, you get one line in chat with the download address. Switch it off in /cui -> General.",
              },
              fixed = {
                  "Trade window skin: odd child objects of the window no longer stop the skin (the 'GetObjectType on bad self' error).",
              },
            },
            { version = "0.39.2", date = "2026-10-29",
              fixed = {
                  "Upgrade page: the Guide button and the weight rows no longer sit under the scrollbar.",
              },
            },
            { version = "0.39.1", date = "2026-10-29",
              improved = {
                  "General page: the memory legend wraps onto two lines instead of being cut off.",
              },
            },
            { version = "0.39.0", date = "2026-10-29",
              improved = {
                  "General page reworked: memory shows in MB above 1 MB, with a green / yellow / red light (under 50 MB, 50-100 MB, over 100 MB).",
                  "New Tools: Copy debug info (for bug reports), Export / Import settings as one pasteable line, and Reset everything.",
                  "General page: modules-on count, a GitHub link, one changelog button; the footer now shows the version.",
                  "/cui debug now also lists the other addons you have loaded.",
              },
            },
            { version = "0.38.37", date = "2026-10-29",
              improved = {
                  "Battleground 'ready to enter' pop-up now has the Cys look.",
              },
            },
            { version = "0.38.36", date = "2026-10-29",
              improved = {
                  "Options window: the stock 'Close' word no longer shows over the X on hover.",
              },
            },
            { version = "0.38.35", date = "2026-10-29",
              improved = {
                  "Friends window: each person sits on a soft card with a status stripe, headers have a gold bar, and the title and footer have dividers. Names and details are a touch bigger.",
              },
            },
            { version = "0.38.34", date = "2026-10-29",
              improved = {
                  "Options window: hovering the X no longer shows the stock 'Close' word and red X.",
                  "Options window, AddOns tab: other addons' pages now get flat tick boxes, sliders, dropdown boxes and buttons so they match.",
              },
            },
            { version = "0.38.33", date = "2026-10-29",
              improved = {
                  "Options window: the Game and AddOns tab labels sit centred in their boxes.",
              },
            },
            { version = "0.38.32", date = "2026-10-29",
              improved = {
                  "Key bindings page: the 'Not Bound' buttons are flat like the rest.",
              },
            },
            { version = "0.38.31", date = "2026-10-29",
              improved = {
                  "Fixed the error when right-clicking a chat tab (the menu background no longer draws on the menu itself).",
                  "Fixed the 'Player trade window' skin failing when another addon adds odd frames to it.",
              },
            },
            { version = "0.38.30", date = "2026-10-29",
              improved = {
                  "Options window: choice rows (Chat Style, New Whispers and the like) have flat < > arrows and a flat dropdown button.",
              },
            },
            { version = "0.38.29", date = "2026-10-29",
              improved = {
                  "Options window: sliders are flat now - a thin dark track, a gold handle and flat end arrows.",
                  "Character window: the Honor tab's progress bar is flat in a hairline box, like the Reputation and Skills bars.",
              },
            },
            { version = "0.38.28", date = "2026-10-29",
              fixed = {
                  "Options window: Blizzard's red X close art is now found by its picture name and hidden, so only our X shows.",
              },
            },
            { version = "0.38.27", date = "2026-10-29",
              fixed = {
                  "Options window: the close button no longer shows Blizzard's red X underneath ours.",
              },
            },
            { version = "0.38.26", date = "2026-10-29",
              fixed = {
                  "Mailbox: the tick boxes next to each mail are now inside the window (the rows are moved right and made slightly narrower).",
                  "Breath bar: the text sits slightly lower.",
                  "Options window: near-black boxes drawn by other addons' option pages are brought to the panel color.",
              },
            },
            { version = "0.38.25", date = "2026-10-29",
              fixed = {
                  "Options window: other addons' option pages (the AddOns tab) are left in their own style instead of being flattened half-way.",
                  "Flight map: the empty band between the title and the map is gone; the panel starts just above the map with the title inside it.",
              },
            },
            { version = "0.38.24", date = "2026-10-29",
              improved = {
                  "Options window: the leftover stock lines and boxes around the category list and settings area are removed, and the Gameplay / Accessibility / System headers become gold text over a thin gold line.",
              },
            },
            { version = "0.38.23", date = "2026-10-29",
              fixed = {
                  "Flight map: the map picture is kept again (it was being hidden along with the stock window art).",
                  "Close buttons that carry the word \"Close\" (like the one in the options window) no longer show the word on top of the X.",
              },
            },
            { version = "0.38.22", date = "2026-10-29",
              added = {
                  "Skins: second batch - game options and key bindings, the chat settings window, the flight map, small windows (stack split, ready check, color picker, breath bar), pet stable / tabard / charters, the clock and stopwatch, and the AddOn list. Each has its own switch on the Skins page.",
              },
              fixed = {
                  "Trade window: the Trade and Cancel buttons no longer turn red after Blizzard re-textures them.",
              },
            },
            { version = "0.38.21", date = "2026-10-29",
              improved = {
                  "Trade window: each item row (slot plus name) now sits in one dark box, and the Announce Trade tick box matches the ones in /cui.",
              },
            },
            { version = "0.38.20", date = "2026-10-29",
              fixed = {
                  "Dressing room: the title now sits inside the panel and the panel is wide enough to include the Reset / Close buttons.",
              },
            },
            { version = "0.38.19", date = "2026-10-29",
              fixed = {
                  "Inspect window: the dark panel now fits the whole window (name, gear slots and weapons) instead of stopping short.",
                  "Dressing room: the panel now includes the Reset / Close buttons and the title sits inside it.",
                  "Questie tracker: the skin keeps looking for the tracker until it exists and prints a line in chat when it has been applied.",
              },
            },
            { version = "0.38.18", date = "2026-10-29",
              added = {
                  "Skins: six more windows in the Cys style - the player trade window, the Enchanting window, the Inspect window, the battleground queue and scoreboard, the dressing room, and Questie's quest tracker (dark panel with the gold edge). Each has its own switch on the Skins page.",
              },
            },
            { version = "0.38.17", date = "2026-10-29",
              added = {
                  "Skins: the profession window (Alchemy, Blacksmithing, Cooking, First Aid...) now matches the rest of the UI: flat dark panel with a gold edge, flat skill bar, hairline icon boxes and flat buttons. It has its own switch on the Skins page.",
              },
              improved = {
                  "Layout mode: the Loot Window box name now wraps onto two lines.",
              },
            },
            { version = "0.38.16", date = "2026-10-29",
              improved = {
                  "Layout mode: the names on the gold boxes are white with an outline, so they read on any background.",
                  "Menu bar: buttons get a soft gold highlight when you hover them, like the Esc menu.",
              },
            },
            { version = "0.38.15", date = "2026-10-29",
              improved = {
                  "Experience bar: smaller text (10 at most), and the second line of the bar text now follows the same size as the first.",
              },
            },
            { version = "0.38.14", date = "2026-10-29",
              improved = {
                  "Menu bar (Character, Spells, Talents...): every button now uses the same, slightly smaller text size instead of \"Character\" shrinking on its own.",
              },
            },
            { version = "0.38.13", date = "2026-10-29",
              fixed = {
                  "Damage Meters: the percentage on the right of each bar no longer touches the window edge.",
              },
            },
            { version = "0.38.12", date = "2026-10-29",
              improved = {
                  "Damage Meters: bars now run edge to edge inside the gold border (the edge sits outside the window now, so the extra inset is no longer needed).",
              },
            },
            { version = "0.38.11", date = "2026-10-29",
              fixed = {
                  "Damage Meters: every Details window using the skin now gets the same bar inset and icon position, so the second window (Healing Done) matches the first.",
              },
            },
            { version = "0.38.10", date = "2026-10-29",
              fixed = {
                  "Character window: item slot edges now show. Green and better items glow in their item color; plain items and empty slots get a quiet dark edge.",
                  "Damage Meters: the gold edge now sits fully outside the window, so nothing (like the class icon) can overlap it.",
              },
            },
            { version = "0.38.9", date = "2026-10-29",
              fixed = {
                  "Damage Meters: the spec/class icon on each bar is moved in 3 pixels so it no longer sits on the window edge. Press the skin button again to apply.",
              },
            },
            { version = "0.38.8", date = "2026-10-29",
              fixed = {
                  "Damage Meters: the gold edge around the title strip is now one even line (Details' toolbar no longer covers part of it).",
                  "Damage Meters: the Cys's UI skin is installed as soon as Details loads, so the default Details window should no longer flash for a moment at login or reload.",
              },
            },
            { version = "0.38.7", date = "2026-10-29",
              improved = {
                  "Damage Meters: gold edge around the title strip (\"Damage Done\" / \"Healing Done\"), fainter bar colors, and white names and numbers on the bars. Press the skin button again to apply the bar and text changes.",
              },
            },
            { version = "0.38.6", date = "2026-10-29",
              improved = {
                  "Damage Meters: taller title strip, bars are inset 3 pixels from the window edge so the spec icon no longer touches it, and each bar now has a subtle dark track behind it. Press the skin button again to apply.",
              },
            },
            { version = "0.38.5", date = "2026-10-29",
              fixed = {
                  "Damage Meters: removed the black squares above the Details! windows; the title strip now has a dark background of its own.",
              },
            },
            { version = "0.38.4", date = "2026-10-29",
              improved = {
                  "Border color: Gold is now a brighter gold so it stands out on bright zones.",
                  "Damage Meters: the Details! title strip (\"Damage Done\", \"Healing Done\") now gets the dark Cys's UI background, and the window edge is two pixels thick (which also makes a clear gold line between two side-by-side windows).",
              },
            },
            { version = "0.38.3", date = "2026-10-29",
              improved = {
                  "Action bars: slot borders are now two pixels thick so the gold (or class/blue) edge is easier to see.",
                  "Damage Meters: the Details! title strip now has a dark background with a gold line under it, and the bars are slightly taller with a 1 pixel gap. Pick the skin again (button on the Damage Meters page) to apply the bar changes.",
              },
            },
            { version = "0.38.2", date = "2026-10-29",
              fixed = {
                  "Action bars: slot borders now re-apply whenever the Border color changes, so Gold (and every other choice) always shows on the bars.",
              },
            },
            { version = "0.38.1", date = "2026-10-29",
              improved = {
                  "Damage Meters: the Details! skin now uses the game's normal font (bars and the gold window title) instead of Details' pixel font. Use the skin button again (or reselect the skin) to apply it.",
              },
            },
            { version = "0.38.0", date = "2026-10-29",
              added = {
                  "Damage Meters: a \"Cys's UI\" skin for the Details! damage meter (flat dark window, gold edge, flat class-colored bars). It installs into Details' skin list; the new Damage Meters page has a button to use it on all windows and a switch for the gold edge. Nothing in Details changes until you pick the skin. Blizzard's own meter will follow after Forever.",
              },
            },
            { version = "0.37.5", date = "2026-10-29",
              fixed = {
                  "Skins: fixed an error (\"calling IsShown on bad self\") in the right-click menu search, caused by an odd frame from another addon; every frame is now checked safely, so the menu skin and its gold border should apply reliably.",
              },
            },
            { version = "0.37.4", date = "2026-10-29",
              improved = {
                  "Skins: skinned buttons (Esc menu, pop-ups and others) now light up gold under the mouse, not just brighten their edge; the right-click menu's gold border is drawn on top so nothing covers it.",
              },
            },
            { version = "0.37.3", date = "2026-10-29",
              improved = {
                  "Skins: the right-click menu skin now searches every frame right after any click (the menu's frames do not sit where first guessed) and /cysmenu reports what it found.",
              },
            },
            { version = "0.37.2", date = "2026-10-29",
              fixed = {
                  "Skins: fixed an error when the right-click menu skin started (\"attempt to index upvalue HookNewMenus\"), which stopped the new menu skin from working.",
              },
            },
            { version = "0.37.1", date = "2026-10-29",
              improved = {
                  "Skins: the right-click menu on unit frames uses the game's newer menu system, so it now gets the flat dark look too (its background art is hidden and replaced as the menu and its submenus open).",
              },
            },
            { version = "0.37.0", date = "2026-10-29",
              added = {
                  "Skins: pop-up dialogs (the logout countdown, confirmations) and right-click / dropdown menus now use the flat dark look with gold edges, and each has its own switch on the Skins page.",
              },
              improved = {
                  "Character window: the Reputation bars are flat (the standing colors stay) and the Skills bars are flat gold-brown in a thin box instead of glossy blue.",
                  "Character window, Skills tab: the skill list now spreads down toward the Close button instead of using only the top half of the window.",
              },
            },
            { version = "0.36.4", date = "2026-10-29",
              improved = {
                  "Settings window: the long grey paragraphs on the Action Bars, Unit Frames, Raid Frames, Scale, Cast Bar, Chat, Minimap, Friends, Vendor, Roll Tracker and Skins pages are now short bulleted lists, with the key words in gold.",
              },
            },
            { version = "0.36.3", date = "2026-10-29",
              improved = {
                  "Nameplates: the bulleted Auto threat explanation now indents its bullets and lines up wrapped lines under their own text.",
              },
            },
            { version = "0.36.2", date = "2026-10-29",
              improved = {
                  "Nameplates: the Auto threat coloring description is now a short bulleted list (Tank, Damage, Healer, No role set), and the settings below it move with the text so nothing overlaps.",
              },
            },
            { version = "0.36.1", date = "2026-10-29",
              improved = {
                  "Nameplates: Auto threat coloring now follows only the role you set for your group (Tank = tank colors, Damage or Healer = DPS colors, nothing set = DPS); the Upgrade profile and stance checks are gone. Tank, DPS and Off are still there to force a mode.",
                  "Settings window: descriptions and notes that were dark grey are now white, and a few section labels (like Threat coloring and the Upgrade stat/weight columns) are gold.",
              },
            },
            { version = "0.36.0", date = "2026-10-29",
              added = {
                  "Nameplates: threat coloring can be Auto (the new default). It follows your role: the role you set for your group, then your active Upgrade profile (a name with Tank, Prot or Defense counts as tank), then Defensive Stance, Bear Form or Righteous Fury; DPS otherwise. It switches by itself when that changes. Tank, DPS and Off are still there.",
              },
              improved = {
                  "Nameplates: the threat coloring setting is now a row of four buttons with a line under it saying what the choice means and which role Auto is using right now.",
              },
            },
            { version = "0.35.9", date = "2026-10-29",
              improved = {
                  "Character window: the equipment slots are flat dark boxes with a thin edge in the item's quality color (gold when empty or plain), instead of Blizzard's stone slot art.",
                  "Character window: the name, level/class and guild lines are centred on the window (they sat to the right, which pushed the guild line under the Sets button).",
              },
            },
            { version = "0.35.8", date = "2026-10-29",
              added = {
                  "Talents: the open talent tree now has Blizzard's own class background art, dimmed, behind the talent icons and covering the whole window from top to bottom; it changes the moment you switch tab (part of the Talents window skin).",
              },
            },
            { version = "0.35.7", date = "2026-10-29",
              improved = {
                  "Upgrade: the damage-and-healing stat is listed as Spell Power in the Replaces list, the same name SixtyUpgrades uses.",
              },
            },
            { version = "0.35.6", date = "2026-10-29",
              improved = {
                  "Upgrade: the score and Upgrade/Downgrade number are now whole numbers like SixtyUpgrades (162 EP, +15 Upgrade), and Weapon Speed is listed as a plain change (-1 Weapon Speed) with the site's colors; the per-stat EP stays in grey.",
              },
            },
            { version = "0.35.5", date = "2026-10-29",
              improved = {
                  "Upgrade: the \"Replaces\" list now shows gains first and losses after, each in alphabetical order like SixtyUpgrades, and lists the weapon's Damage (Min) and (Max) change too.",
              },
            },
            { version = "0.35.4", date = "2026-10-29",
              fixed = {
                  "Upgrade: a shield's base Block Value (the \"13 Block\" line) is now counted, so shields score and show the change like SixtyUpgrades does (listed as Block Value (Base)).",
              },
            },
            { version = "0.35.3", date = "2026-10-29",
              fixed = {
                  "Upgrade: Weapon Speed now scores exactly like SixtyUpgrades (speed x weight), so the same weights give the same numbers on the site and in game. A NEGATIVE speed weight now favors fast weapons and a positive one slow weapons; your saved weights were converted automatically, so nothing changes in practice.",
                  "Upgrade: Export now writes SixtyUpgrades' own CSV format (a Stat,Value header, then lines like attackPower,1 and speed,50), so it pastes straight into the site's Point Configuration. Import also accepts that CSV.",
              },
            },
            { version = "0.35.2", date = "2026-10-29",
              added = {
                  "/cuiab prints what the first action buttons hold (stance, bonus bar, action slots, icons) so a bar that stays blank after login can be tracked down.",
              },
              improved = {
                  "Raid Debuffs: shorter category names under the icons (A.P., A.S., Judge) and tighter spacing so a full raid's ten boxes stay compact; the tooltip and settings page keep the full names, with the short form in brackets.",
                  "Raid Debuffs: boxes hide when the target is dead; the settings page says it covers your party or raid and explains what is tracked and how boxes are chosen.",
              },
              fixed = {
                  "Action bar 1 now fills in right after login or /reload in any stance (the redraw was skipping bar 1, and this client has no global redraw function, so each button now redraws itself).",
                  "Raid Debuffs: category names have room (wider spacing) and no longer run into each other; a second cooldown counter behind the timer is switched off.",
              },
            },
            { version = "0.35.1", date = "2026-10-29",
              improved = {
                  "Warrior: the debuff icons were removed; Cys's Raid Debuffs does the same job for every class and only shows effects your group can apply. The Battle Shout alert is now hidden while resting (towns and inns) by default, with an option to show it only in combat.",
              },
              fixed = {
                  "Action bars: buttons now redraw their icons after login and whenever you change stance or bar page, so bars no longer stay blank until you mouse over them.",
              },
            },
            { version = "0.35.0", date = "2026-10-29",
              added = {
                  "New module, Cys's Raid Debuffs (any class): one box per key raid debuff on your target - Armor (Sunder / Expose / Faerie Fire / Recklessness), Fire (Improved Scorch), Frost (Winter's Chill), Shadow (Improved Shadow Bolt), Curses (Elements / Shadow), Attack Power, Attack Speed (Thunder Clap), Miss (Insect Swarm), Hunter's Mark and Judgements. Grey when missing, colored with stacks and timer when up, with tooltips. Only effects someone in your group can apply are shown. Settings: Raid Debuffs page.",
              },
            },
            { version = "0.34.0", date = "2026-10-29",
              fixed = {
                  "Warrior: the Battle Shout missing alert now works with higher ranks of the spell (it only recognised rank 1).",
              },
              improved = {
                  "Warrior debuffs narrowed to the important effects: armor reduction, Thunder Clap and Demoralizing Shout (Rend, Hamstring and Mortal Strike removed).",
                  "Conflicts: MinimapButtonButton and Minimap Button Bag are detected and can be switched off in favor of Cys's Minimap Button.",
                  "Warrior debuffs: when several armor / attack-power debuffs are up, the strongest one is shown (Expose Armor, then Sunder, then Faerie Fire...), not just yours.",
              },
              added = {
                  "New warrior-only module, Cys's Warrior: a \"Battle Shout missing\" alert, and a row of icons on your target for the debuffs you put on it (one icon per effect: armor reduction shows Sunder Armor, or another class's Expose Armor / Faerie Fire / Curse of Recklessness; plus Rend, Thunder Clap, Demoralizing Shout/Roar/Curse of Weakness, Hamstring and Mortal Strike) with countdown timers. Settings are on the new Warrior page; both can be moved in layout mode.",
              },
            },
            { version = "0.33.16", date = "2026-10-29",
              added = {
                  "Forever readiness: new Compat.lua fills in old functions (spell, item and aura lookups) from their new names if the client drops them. It does nothing on today's client.",
                  "/cui debug now checks more game functions and lists anything Compat had to fill in.",
              },
              fixed = {
                  "Upgrade tooltips also work on clients that moved item tooltips to TooltipDataProcessor.",
                  "Skill Tracker and the junk-drop helper no longer error if a game function is missing.",
              },
            },
            { version = "0.33.15", date = "2026-10-29",
              fixed = {
                  "Action bars: the two empty dark boxes next to the bars on classes without stances (Blizzard's stance bar background) are hidden.",
              },
              improved = {
                  "Heal estimate now adds your bonus healing (cast time / 3.5, trimmed for low-level spells and low ranks). With no +healing it changes nothing.",
                  "Heal prediction: Classic Era gives no incoming-heal data, so the unit frames and raid frames now estimate your own heal from the spell's description while you cast it (the green segment, and the overheal sliver when it would be wasted).",
              },
            },
            { version = "0.33.14", date = "2026-10-29",
              added = {
                  "/cuiheal: logs the heal prediction, spell rank and mana cost next to the real heal, for checking the previews.",
                  "Player frame: while you cast, a white segment at the end of the mana bar shows how much mana the spell will use.",
              },
              fixed = {
                  "Bank: items in the bank now show their tooltips.",
              },
            },
            { version = "0.33.13", date = "2026-10-29",
              fixed = {
                  "Loot window: the \"Items\" title is centered on the panel (Blizzard\'s own title is hidden and ours is drawn instead, so the game can\'t move it).",
              },
            },
            { version = "0.33.12", date = "2026-10-29",
              improved = {
                  "Loot: the loot window position (Blizzard's spot / at the mouse / fixed spot) and the group loot roll boxes now share one settings page, \"Loot\", under Loot & Items.",
              },
            },
            { version = "0.33.11", date = "2026-10-29",
              fixed = {
                  "Cys's Bags: the Sort button works again (it called a function that was missing, so nothing happened). Click it again to stop a sort.",
                  "Vendor: Sell Junk is only on the vendor window now; the second one hiding behind the bag's Junk button is gone.",
              },
            },
            { version = "0.33.10", date = "2026-10-29",
              fixed = {
                  "Upgrade: weapon speed is also found by scanning all of the tooltip's text, and the doubled \"Damage Per Second\" line in the comparison is gone.",
              },
            },
            { version = "0.33.9", date = "2026-10-29",
              fixed = {
                  "Upgrade: weapon speed now counts. The game shows it in the tooltip's right-hand column, which was never read, so the Weapon Speed weight did nothing. Positive weight favors fast weapons, negative favors slow ones, and the tooltip shows the speed change with its EP.",
                  "Loot window: the empty space above the first item is gone (the game kept putting the rows back 68px down).",
              },
            },
            { version = "0.33.8", date = "2026-10-29",
              fixed = {
                  "Upgrade: items with a suffix (of the Eagle, Owl, Monkey...) are now scored and compared by the stats they really have. The game's own stat lookup ignores suffix stats, which made the tooltip list stats you already had as gains and hid the ones you lose.",
                  "Upgrade: importing weights works with the exported text (it never could read it), and saving a profile under a new name no longer links it to the old one.",
              },
              added = {
                  "Upgrade: the tooltip shows Side-grade when two items score the same, lists only the stats that differ, biggest effect first, with what each is worth in EP, and says when the stats are identical.",
              },
              improved = {
                  "Upgrade: the settings page, the stat picker, and the import / export and guide windows now use the Cys theme.",
              },
            },
            { version = "0.33.7", date = "2026-10-29",
              fixed = {
                  "Minimap Button: addon icons are centered in their boxes (they sat slightly high).",
              },
            },
            { version = "0.33.6", date = "2026-10-29",
              improved = {
                  "Minimap Button: addon icons a touch smaller, with a little more room inside their boxes.",
              },
            },
            { version = "0.33.5", date = "2026-10-29",
              improved = {
                  "Minimap Button: the addon icons fill their boxes instead of floating small in the middle.",
              },
            },
            { version = "0.33.4", date = "2026-10-29",
              fixed = {
                  "Minimap Button: the panel now sits just under the addon buttons' own layer (MEDIUM, level 8) instead of trying to lift them above it, which some addons undo.",
              },
            },
            { version = "0.33.3", date = "2026-10-29",
              fixed = {
                  "Minimap Button: addon buttons now show in the panel (they were being drawn behind it, because the addons kept putting them back on the minimap's layer).",
              },
            },
            { version = "0.33.2", date = "2026-10-29",
              fixed = {
                  "Totems: the weapon button sits at the same spacing as the totem slots.",
                  "Minimap Button: reports any addon button it cannot take, and /cuimmb lists what the panel holds.",
              },
            },
            { version = "0.33.1", date = "2026-10-29",
              added = {
                  "Tooltip: where the tooltip appears is now set separately for action bars, bags and frames, and for NPCs and players in the world (follow the mouse, lift, shift left / right).",
                  "Minimap Button: a square gold-edged logo (the round one is a checkbox).",
              },
              fixed = {
                  "Minimap Button: the addon buttons were hidden behind the panel.",
              },
            },
            { version = "0.33.0", date = "2026-10-29",
              added = {
                  "Minimap Button: a round Cys logo button on the minimap. Left-click opens a panel with every other addon's minimap button tidied into a grid; right-click opens these settings. Move it in layout mode, set buttons per row and size, and leave any addon's button on the minimap.",
              },
            },
            { version = "0.32.12", date = "2026-10-29",
              improved = {
                  "Totems: each totem and the weapon button now sit on a black plate with the UI's border; the colored status rings (range, imbue, missing) stay inside it.",
              },
            },
            { version = "0.32.11", date = "2026-10-29",
              improved = {
                  "Tooltip: new installs start with the follow-the-mouse tooltip lifted 20 px and shifted 160 px right, so it doesn't cover the icon under the mouse. Existing settings are untouched.",
              },
            },
            { version = "0.32.10", date = "2026-10-29",
              added = {
                  "Tooltip: \"Shift left / right\" next to \"Lift above the mouse\" moves a mouse-following tooltip sideways (negative = left, positive = right).",
              },
            },
            { version = "0.32.9", date = "2026-10-29",
              added = {
                  "Combat log: the \"My actions / What happened to me?\" bar above the Log tab is restyled flat dark with a gold edge to match the chat window, and sits above the window under the tab names instead of on top of the first lines. Toggle it on the Skins page (Combat log button bar).",
              },
              fixed = {
                  "Group Loot Boxes: the real roll boxes are laid out properly for the size you pick. The item name stays on one line beside the icon, the Need / Greed / Pass buttons sit in a row on the right (no longer stacked over each other), and the timer runs along the bottom.",
                  "Nameplates: the game's own nameplate no longer flashes through from underneath ours (a red sliver above the name, a grey bar under the plate on mouse-over). Its transparency, and that of every piece inside it, is held at zero.",
                  "Chat: the combat log's button bar sits above the window under the tab names, and the tab row lifts clear of it while the Log tab is showing.",
              },
            },
            { version = "0.32.4", date = "2026-10-29",
              added = {
                  "Chat: a thin gold line under the name of the active chat tab, so you can see which one is showing.",
              },
            },
            { version = "0.32.3", date = "2026-10-29",
              improved = {
                  "Tooltip: when it follows the mouse it now sits above it instead of covering what is under it (0.32.3: the game ignored the lift on its own mouse anchor, so the tooltip now follows the mouse itself). Change the distance with \"Lift above the mouse\" on the Tooltip page.",
                  "Chat: the tabs are raised by moving the chat dock the tabs hang from, so they really sit above the window's border.",
              },
            },
            { version = "0.32.1", date = "2026-10-29",
              improved = {
                  "Chat: the tabs (General, Log, Loot, Whisper...) no longer fade out, and they sit clear above the window's top border instead of on top of it. Switch it off with \"Chat tabs always visible\" on the Chat page (needs a /reload).",
              },
            },
            { version = "0.31.9", date = "2026-10-29",
              fixed = {
                  "Action Bars: Blizzard's HUD Edit Mode is now turned off by default (it redrew the old bars, the page number and the stance slots over your bars and blocked clicks). Use /cui layout to move things; the Action Bars page has a checkbox to bring Edit Mode back.",
                  "Action Bars: Blizzard's old bar frames now stop taking mouse clicks even though they are secure frames (they were skipped before). New: /cui hit shows which frame is under the mouse after 4 seconds, handy for tracking down a button that will not react.",
                  "Action Bars: the page up/down arrows and page number on the new client's main bar are hidden too.",
              },
            },
            { version = "0.31.6", date = "2026-10-29",
              improved = {
                  "Cys's Armory: a shorter panel (scroll the list if you have many sets), a soft gold glow in the header, a set count, a warm tint on the set you are wearing, and a Spec 1 / Spec 2 tag on bound sets.",
                  "Cys's Armory and the Skill Tracker are a little shorter so the stack clears the action bars at the bottom of the screen. Skill Tracker: new default, Beside Character window. It sits right under the Armory panel (same width) when the Armory is open, and beside the Character window when it is not. The other choices (my own spot, always, hidden) are still under Tracking > Skill Tracker.",
              },
            },
            { version = "0.31.4", date = "2026-10-29",
              improved = {
                  "Skill Tracker: the box is now only as wide as its text, and by default it shows only while the Character window is open. Choose With the Character window, Always or Hidden under Tracking > Skill Tracker. /cysws still shows or hides it by hand.",
              },
            },
            { version = "0.31.3", date = "2026-10-29",
              added = {
                  "Looking For Group window skin (Create Listing and Group Browser tabs) in the CysUI look. Toggle it on the Skins page.",
                  "Loot window position: a fixed spot you can move in /cui layout (the default), at the mouse, or Blizzard's spot. Choose it on the Skins page. (0.31.1: the fixed spot and at-the-mouse choices now hold instead of snapping back to the left edge.)",
              },
              fixed = {
                  "Experience bar: the text sits a little lower so it looks centered in the bar.",
              },
              improved = {
                  "Heal prediction: the overheal bar now reaches out past the player and target frames in proportion to how much of the heal would be wasted, and changes color (teal, yellow, red) the more of it is wasted. It also shows when the unit is at full health.",
              },
            },
            { version = "0.30.0", date = "2026-10-29",
              fixed = {
                  "Heal prediction on the player, target, target-of-target and party frames: the incoming-heal color now starts where your health ends and covers only the missing health, instead of washing over the whole frame. A heal that would overheal shows as a thin sliver just outside the frame.",
                  "Chat: the window can now be moved all the way to the left and bottom edges of the screen (Blizzard kept it 35 and 50 pixels away). The edit box goes above the window when the window sits at the very bottom.",
                  "Info bars, Micro Menu and XP bar: text is centred on whole pixels, sized from the bar's height, and shrinks to fit when a readout is too long for its slot (the XP bar's quest and rested text now counts towards the centring).",
                  "Action Bars: Blizzard's page arrows and bar art stay hidden even when Edit Mode re-shows them.",
              } },
            { version = "0.29.2", date = "2026-10-29",
              fixed = {
                  "Tooltip settings page: it failed to build (a typo in the size slider), so none of the tooltip toggles showed. They all work now, and the move button no longer sits on top of the note.",
              },
              added = {
                  "Tooltip: new options to show item and spell IDs and to hide unit tooltips while you are in combat.",
              } },
            { version = "0.29.1", date = "2026-10-29",
              fixed = {
                  "Player Auras: right-clicking a buff now cancels it (the icons are plain buttons now, like Blizzard's own, and work in combat too). Weapon enchants cancel as well.",
                  "Group Loot Boxes: the sample box no longer pops a blank real roll frame when it is switched on, and it steps aside when a real roll appears.",
              },
              added = {
                  "Player Auras settings page: toggles for right-click cancel, timers on or under the icons, and how many buffs and debuffs to show. Timers show hours, turn red under 10 seconds and update smoothly.",
                  "Group Loot Boxes: the border and timer bar take the color of the item being rolled on (switch off on the settings page). The settings page uses the same +/- steppers as the rest of /cui.",
              } },
            { version = "0.29.0", date = "2026-10-29",
              added = {
                  "Raid Frames: role icons (tank shield, healer cross, damage sword) beside each name. A role set by the game's role check wins, then your Main Tank from the Raid tab, then a guess by class (priests heal, the rest damage). Set anyone by hand with /cysraid role [name] tank|healer|dps|clear (uses your target without a name), which is how to mark a tanking Shaman. A new button in /cui > Raid Frames switches icons between all roles, tank and healer only, or off.",
              } },
            { version = "0.28.4", date = "2026-10-29",
              improved = {
                  "Raid Frames: the \"only debuffs my class can dispel\" borders now check which cleansing spells you have actually learned (Cure Disease, Dispel Magic, Remove Curse, Cleanse and so on), so a low-level character only sees what it can remove. Warlocks get Magic borders while a Felhunter is out.",
              } },
            { version = "0.28.3", date = "2026-10-29",
              added = {
                  "Raid Frames: new option \"Only borders for debuffs my class can dispel\" (on by default). Priests see Magic and Disease, Paladins Magic / Poison / Disease, Druids Curse and Poison, Shamans Poison and Disease, Mages Curse. Debuff icons are unchanged.",
              } },
            { version = "0.28.2", date = "2026-10-29",
              improved = {
                  "Raid Frames: 40-man now wraps into two rows of four groups (groups 1-4 on top, 5-8 below) instead of one very wide row.",
              } },
            { version = "0.28.1", date = "2026-10-29",
              added = {
                  "Raid Frames: the preview now shows a full made-up raid (up to 40 players) in the layout you picked, so you can compare 10, 20 and 40-man while solo. Press Preview again (or /cysraid test) to turn it off.",
              },
              improved = {
                  "Raid Frames moved to the Frames & Combat group in the settings window and the Modules list.",
              } },
            { version = "0.28.0", date = "2026-10-29",
              added = {
                  "New module: Raid Frames. Flat, class-colored raid frames for 10, 20 and 40 player raids (groups sit side by side, 2 / 4 / 8 columns). Auto picks the size from your raid; or choose 10, 20 or 40 yourself in /cui > Raid Frames. Shows missing health, incoming heals, debuff-type borders and icons, range fade, raid markers and the leader star. Click-casting (Clique) works. Move it in /cui layout. Blizzard's raid frames are hidden while it is on. \"Preview\" (or /cysraid test) shows it while solo or in a party.",
                  "The Raid tab of the friends window (groups, class counters, Raid Info) is now skinned.",
              } },
            { version = "0.27.1", date = "2026-10-29",
              added = {
                  "Addon conflicts: a \"Don't ask again\" button on the window. The window can still be reopened from /cui > Conflicts.",
              } },
            { version = "0.27.0", date = "2026-10-29",
              added = {
                  "Addon conflicts: if an addon that does the same job as part of Cys's UI is running (ElvUI, Plater, Platynator, Postal, Bagnon and others), a window asks whether to use Cys's version (the other addon is switched off, not deleted) or keep theirs (the matching Cys's modules are switched off). One reload applies it. Review or change it any time in /cui > Conflicts.",
              } },
            { version = "0.26.0", date = "2026-10-29",
              added = {
                  "New module: Cys's Mail. Tick mails in the inbox (shift-click to tick everything between two mails), then press Open to take the money and items from them, or Return to send them back. Cash-on-delivery mails are skipped, and it stops if your bags fill up. Open All is Blizzard's own button. It stays out of the way while the Postal addon is loaded, so disable Postal to use it.",
              } },
            { version = "0.25.2", date = "2026-10-29",
              fixed = {
                  "Skins: Mailbox - the Inbox / Send Mail / Open Mail titles are centred in the window.",
              } },
            { version = "0.25.1", date = "2026-10-29",
              fixed = {
                  "Skins: Mailbox - gold-tinted title band and divider lines on the send tab, lighter message box and attachment slots (gold edge on hover), and the Postal addon's checkboxes, buttons and menu arrows now match.",
              } },
            { version = "0.25.0", date = "2026-10-29",
              added = {
                  "Skins: Class trainer window and Blizzard's bank window now use the dark and gold style (Cys's Bags' own bank is unchanged and follows the Border color setting). Switch them off in Settings > Skins.",
              } },
            { version = "0.24.0", date = "2026-10-29",
              added = {
                  "Skins: Mailbox - inbox rows, the send tab (name / subject / message / money boxes, attachment slots) and the open-letter window now use the dark and gold style, with readable letter text. Switch it off in Settings > Skins.",
              } },
            { version = "0.23.0", date = "2026-10-29",
              added = {
                  "UI Scale: new \"Match the 1080p layout\" option for 1440p and 4K screens. The UI keeps the same size and positions as on a 1080p screen instead of shrinking; pixel perfect is still there too.",
              } },
            { version = "0.22.2", date = "2026-10-29",
              fixed = {
                  "World map: the full-size map no longer blacks out the rest of the screen.",
              } },
            { version = "0.22.1", date = "2026-10-29",
              fixed = {
                  "World map: the frame now wraps the map itself instead of the whole map window, so it is no longer huge on the full-size map.",
              } },
            { version = "0.22.0", date = "2026-10-29",
              added = {
                  "World map: a strip along the bottom shows your coordinates and the mouse cursor's coordinates.",
              } },
            { version = "0.21.1", date = "2026-10-29",
              fixed = {
                  "Settings > Skins: the border color buttons are a bit narrower so Shaman blue fits inside the window.",
              } },
            { version = "0.21.0", date = "2026-10-28",
              added = {
                  "Border color: new Shaman blue option (only shown on Shaman characters).",
                  "Border color now also recolors Cys's Bags, Bank, Armory, Armory flyout, Roll Tracker, Skill Tracker and Upgrade windows.",
                  "World map: the drag handle, saved position and 75% size from the CysMap addon are now built in. CysMap can be disabled and deleted - your saved position carries over. /cysmap resets it, /cysmap scale 0.8 resizes it.",
              } },
            { version = "0.20.0", date = "2026-10-28",
              added = {
                  "Border color: pick gold (default), class color, black or grey for every frame edge in Cys's UI and the skinned windows - Settings > Skins. Applies right away.",
              } },
            { version = "0.19.2", date = "2026-10-28",
              fixed = {
                  "Skins: vendor window - the empty buyback box above the money strip only shows once you have something to buy back.",
              } },
            { version = "0.19.1", date = "2026-10-28",
              fixed = {
                  "Skins: vendor window - item icons, names and prices now sit inside their boxes instead of pressing into the corner / hanging below.",
              } },
            { version = "0.19.0", date = "2026-10-28",
              added = {
                  "Skins: vendor window - dark panel with a gold edge, framed item cells, gold-edged repair buttons and money strip, simple < > page buttons and flat tabs. Toggle it under Skins.",
              } },
            { version = "0.18.2", date = "2026-10-28",
              fixed = {
                  "Skins: quest names in the NPC gossip window and the quest dialog's quest list are readable again (white; grey for low-level quests) instead of black on dark.",
              } },
            { version = "0.18.1", date = "2026-10-28",
              fixed = {
                  "Skins: world map - the zone highlight (and the cursor coordinates) now follow the mouse when the map is scaled down; before, hovering one zone could light up another.",
              } },
            { version = "0.18.0", date = "2026-10-28",
              added = {
                  "Skins: world map - the brown stone border is gone for a flat dark panel with a gold edge, gold-edged Continent / Zone / Battle Map dropdowns, a flat Zoom Out button and a plain close / maximize pair. Toggle it under Skins.",
              } },
            { version = "0.17.7", date = "2026-10-28",
              fixed = {
                  "Skins: Guild & Communities - the community rows (your guild, Join or Create Group) sit a little in from the window edge instead of touching it.",
              } },
            { version = "0.17.6", date = "2026-10-28",
              fixed = {
                  "Skins: Guild & Communities - the left list and top line now share the window's own border instead of doubling it, the Info tab labels line up with their boxes, and the Guild Information scrollbar no longer overlaps its box edge.",
              } },
            { version = "0.17.5", date = "2026-10-28",
              fixed = {
                  "Skins: Guild & Communities - a gold line now runs from the community list's top edge across the whole window so the left list and the panel beside it connect.",
              } },
            { version = "0.17.4", date = "2026-10-28",
              fixed = {
                  "Skins: Guild & Communities Info tab re-laid out - the message of the day and guild information boxes now fill the panel, their scrollbars sit inside the box, and the news dates lose the brown bar.",
              } },
            { version = "0.17.3", date = "2026-10-28",
              fixed = {
                  "Skins: Guild & Communities - the Roster tab (flat column headers, Show Offline box) and the Info tab (no more brown parchment, gold-edged message / information / news panels, slim scrollbars).",
              } },
            { version = "0.17.2", date = "2026-10-28",
              fixed = {
                  "Skins: in the Guild & Communities window the last roster name (and the last community) no longer runs over the bottom border.",
              } },
            { version = "0.17.1", date = "2026-10-28",
              fixed = {
                  "Skins: Guild & Communities window is sleeker - gold borders on the chat, member list, community list and chat box, flat rows for your communities, the side tabs framed like the spellbook's, slim gold scrollbars, flat dropdowns, no corner ornaments and a smaller Invite Member button.",
              } },
            { version = "0.17.0", date = "2026-10-28",
              added = {
                  "Skins: first pass at the Guild & Communities window (guild chat, roster, benefits and info) in the dark Cys look. It has its own switch on the Skins page.",
              } },
            { version = "0.16.1", date = "2026-10-28",
              added = {
                  "Friends window: the Guild tab has a Guild Window button that opens Blizzard's full Guild & Communities panel for chat, invites and ranks. The tab itself stays a quick roster.",
              } },
            { version = "0.16.0", date = "2026-10-28",
              added = {
                  "Friends window: new Guild tab. Shows the guild message of the day (hover for all of it) and the roster, online members first by rank with class-colored names, level, zone and notes, offline members with how long ago they were on. Search by name, rank, note or zone, hide offline members with the button at the bottom, and whisper, invite or add friends from the right-click menu.",
              } },
            { version = "0.15.1", date = "2026-10-28",
              fixed = {
                  "Friends: searching on the Who tab no longer pops Blizzard's own Who panel open on top, and /who (with or without a search) now opens the Cys Who tab. Both follow the Friends page option, so switching it off gives you Blizzard's behaviour back.",
              } },
            { version = "0.15.0", date = "2026-10-28",
              added = {
                  "Friends window: new Who tab. Type a name, level range, class or zone and press Enter (empty = everyone in your zone). Results are class-colored with level, race, zone and guild; double-click or right-click to whisper, invite or add as a friend.",
              } },
            { version = "0.14.2", date = "2026-10-28",
              fixed = {
                  "Friends: game names now have their own colors (WoW blue, Diablo red, Hearthstone orange...), the grey text is lighter so it reads on the dark panel, and rows have a little more breathing room.",
              } },
            { version = "0.14.1", date = "2026-10-28",
              added = {
                  "Friends: online friends are now grouped by what they are playing (WoW Classic, other WoW versions, other games, Battle.net App and Mobile) and each row names the game, e.g. Hearthstone or Diablo IV. Turn the grouping off on the Friends page for a single Online list.",
              } },
            { version = "0.14.0", date = "2026-10-28",
              added = {
                  "New Friends window (/cfriends, or the Social key and micro menu button): game and Battle.net friends grouped into Favorites / Online / Offline with class-colored names, level and zone, search, whisper, invite and remove, plus an Ignore tab. Move and resize it in /cui layout; switch it off on the Modules page. Blizzard's own friends window is untouched.",
              } },
            { version = "0.13.2", date = "2026-10-28",
              fixed = {
                  "Skins: BetterFriendlist no longer gets its tabs and buttons skinned a second time (that doubled the borders and blanked its menu/settings icons). It already has its own dark theme, so only its close button is matched now.",
              } },
            { version = "0.13.1", date = "2026-10-28",
              added = {
                  "Skins: the BetterFriendlist addon's window (friends list, Who, Guild, Raid, Ignore list and Saved Instances) now gets the dark Cys look too. It has its own switch on the Skins page.",
              } },
            { version = "0.13.0", date = "2026-10-28",
              added = {
                  "Skins: the Friends / Who / Guild window now uses the dark Cys look (panel, tabs, sub-tabs, buttons, scrollbars and column headers).",
              } },
            { version = "0.12.0", date = "2026-10-28",
              added = {
                  "Skins: the quest dialogs (accepting, progress and turn-in windows, plus the quest list an NPC offers) and the NPC gossip window now use the dark Cys look, with the dark ink text recolored (gold headings, light body text, green finished objectives).",
              } },
            { version = "0.11.4", date = "2026-10-28",
              fixed = {
                  "Loot window skin: the item rows moved up under the title instead of sitting low in the panel.",
              } },
            { version = "0.11.3", date = "2026-10-28",
              fixed = {
                  "Loot window skin: the panel now shrinks to fit the items you are looting, and each item row spans the full width instead of just boxing the icon.",
              } },
            { version = "0.11.2", date = "2026-10-28",
              added = {
                  "Skins: the Loot window (the 'Items' box when you loot a corpse) gets the flat dark panel, plain X and flat item rows.",
              },
              fixed = {
                  "Action bars: the red flash on the auto-attack slot is replaced by a gold pulse on the slot's edge.",
                  "Quest Log skin: the leftover bracket next to the 'All' button is gone.",
              } },
            { version = "0.11.1", date = "2026-10-28",
              fixed = {
                  "Quest Log skin: the dark panel no longer runs a long way past the Abandon / Share / Exit buttons.",
              } },
            { version = "0.11.0", date = "2026-10-28",
              added = {
                  "Skins: the Quest Log now has the gold-and-dark look - flat panel, plain X, flat Abandon / Share / Exit buttons, a slim scrollbar, and the quest text is recolored (gold titles, light body text, green finished objectives) so it reads on the dark background instead of the old parchment.",
              } },
            { version = "0.10.4", date = "2026-10-28",
              improved = {
                  "Window tabs now sit edge to edge under the panel with an even 1px seam instead of uneven black gaps.",
                  "Spellbook: the brown empty-slot squares are replaced by plain dark boxes.",
              } },
            { version = "0.10.3", date = "2026-10-28",
              improved = {
                  "Window tabs (Character, Reputation, Skills, Honor...) are re-fitted: flat boxes that sit right under the panel with the label centred.",
                  "Spellbook: the rank / subtext under spell names is now light grey-white instead of dark, and the skill-line tabs down the right edge (including addon tabs like Clique's) are square gold-edged icons.",
              },
              fixed = {
                  "Action Bar 1's page up/down arrows and page number are hidden again (the newer game layout keeps them on MainActionBar).",
              } },
            { version = "0.10.2", date = "2026-10-28",
              improved = {
                  "Skins redone from Blizzard's own frame definitions: the portrait at the top-left of the Character, Talents and Macro windows is gone, close buttons are a plain X, tabs are flat with a gold edge when selected, and the red stone buttons (Close, Save, Delete...) are flat gold-edged buttons.",
                  "Scrollbars (Skills, Talents, Macros) get a thin dark track with a flat gold thumb, and Reputation rows lose their chunky stone frames.",
                  "Blizzard art is now faded out instead of hidden, so the game can no longer bring it back when a window opens or a tab changes.",
              } },
            { version = "0.10.1", date = "2026-10-28",
              improved = {
                  "Esc menu: every option now sits in its own gold-edged box, so they are easy to tell apart.",
                  "Skins: the red stone buttons (Close, Save, Delete, Check Hotbar Ranks...) are now flat gold-edged buttons too, and the Macro window's panel covers its bottom buttons.",
              },
              fixed = {
                  "Fixed a Lua error ('attempt to compare nil with number' in MicroMenuContainer) caused by hiding Blizzard's micro menu.",
              } },
            { version = "0.10.0", date = "2026-10-28",
              added = {
                  "New Skins module: the Main Menu (Esc), Character (with Reputation and Skills), Spellbook, Talents and Macro windows get the gold-and-dark look - flat panel, gold edge, restyled buttons, tabs and close buttons. Each window has its own switch on the new Skins page, and one that looks off on a game version is skipped safely.",
              },
              improved = {
                  "Experience bar: the numbers are now exactly centred, with the Rested / Quests percentages trailing beside them.",
                  "The Modules page is now grouped under gold headings (Frames & Combat, Interface, Bags & Loot, Character & Class), most-used first, with gold module names.",
                  "Experience bar: the text is white with an outline and a little larger, the fills are slightly dimmed, and rested XP is a thin strip along the bottom of the bar so quest XP can no longer hide it.",
              } },
            { version = "0.9.0", date = "2026-10-28",
              added = {
                  "Cys's Bags, Bank, Armory (with the Equipment Flyout), Skills, Totems and Roll Tracker now live inside Cys's UI, so it is one download. Each has its own switch under Modules, and Cys's Totems only appears for Shamans. Your bag categories, armory sets and the other settings carry over.",
                  "Bags and Bank: a new All Slots view that shows every real slot in bag order (empty ones included), width and height resizing in layout mode, Sort and Junk buttons in the footer, and they reopen on the tab you used last.",
                  "The Skill Tracker and Totem Tracker are now moved in layout mode (/cui layout) like everything else.",
                  "Experience bar: your XP is purple, rested XP is a blue segment ahead of it, and XP from quests you have completed is a gold segment. Pick the colors on the XP Bar page.",
              },
              improved = {
                  "Cys's Upgrade: the upgrade arrows now actually show on items in your bags and bank (they were looking for the wrong button names), the module switch works, and the profile save errors and the debug message are gone.",
                  "Modules for other classes are hidden from the Modules list, so a warrior never sees shaman tools. Class modules like this are the way future warrior features will be added.",
              } },
            { version = "0.8.0", date = "2026-10-28",
              added = {
                  "Kill Tracker and XP Bar modules, each with its own settings page: kills and XP per kill, XP bar text, quest XP, hide at max level.",
                  "Micro Menu module: a slim gold button bar that replaces Blizzard's micro buttons. Player Auras module: your buffs and debuffs in movable gold boxes in place of Blizzard's. Group Loot boxes.",
                  "A second Info Bar under the minimap (guild, friends and clock by default) with gold dividers between items on both bars. Each item can go on either bar.",
                  "Width and height in layout mode (/cui layout) for the Kill Tracker, Micro Menu, Group Loot boxes, Party Frames and Cys's Bags and Bank. Buffs and debuffs get icons per row, icon size and spacing.",
                  "Tooltips show a mob's level in its difficulty color and a player's guild.",
              },
              improved = {
                  "The settings window groups its pages under gold headings and scrolls, so nothing runs off the bottom.",
                  "Action Bars hide Blizzard's XP bar, reputation bar, bag buttons and page arrows, and bars 2-8 turn on and off instantly without a reload.",
                  "The minimap defaults to 180x180, matching the info bar under it, tucks tracking, mail and queue icons into its corners and can hide Blizzard's clock.",
                  "The player and target cast bars now match the width of their unit frames by default.",
              },
              fixed = {
                  "A black border that appeared on the minimap after resizing it, and leftover Blizzard frames behind the zone name.",
              } },
            { version = "0.7.0", date = "2026-10-28",
              added = {
                  "Action Bars module: Action Bars 1-8, the pet bar and the stance bar become flat, movable blocks that always show their empty slots. Choose buttons per row, size and spacing for each, fade a bar until mouseover, shorten keybind text and hide macro names. Uses Blizzard's own buttons, so everything the game does with them keeps working. Move them in /cui layout. Turn off ElvUI's Action Bars while using it.",
              } },
            { version = "0.6.0", date = "2026-10-24",
              added = {
                  "UI Scale: Cys's UI is designed for a pixel-perfect screen (at 1920x1080, one UI unit is one pixel), which is what ElvUI sets up for you and why everything looks huge without it. It asks once whether to switch; change it any time in /cui > UI Scale.",
                  "Nameplates module: flat nameplates with class and reaction colors, a gold frame on your target, level and name, health percent, orange coloring when a mob is on you (or Tank mode), your own debuffs on the mob, a small cast bar and raid markers.",
              } },
            { version = "0.5.0", date = "2026-10-22",
              added = {
                  "Unit Frames module: flat player, target, target-of-target, pet and party frames with class and reaction colors, power bars, health text, target buffs and debuffs, and combo points. Built on the game's secure frames so clicking and targeting work in combat. Raid frames are still Blizzard's.",
                  "Cast Bar module: flat cast bars for you and your target with spell icon, name, time left and an interrupt flash.",
                  "Every one of these frames moves, resizes and scales in layout mode (/cui layout).",
              } },
            { version = "0.4.0", date = "2026-10-19",
              added = {
                  "Tooltip module: flat gold-edged tooltips with rarity-colored borders on items, class-colored names, a slim colored health bar, a Targeting line, the vendor sell price, and a movable default position (or follow the mouse).",
                  "Minimap module: a square gold-edged map with a zone bar (click for the world map), coordinates, mouse-wheel zoom, tidy status icons, and layout-mode move and resize.",
              } },
            { version = "0.3.0", date = "2026-10-18",
              added = {
                  "Chat module: flat, gold-edged chat windows with matching edit box and tabs, a Copy button on every window, class-colored names, timestamps and a font size setting. Chat window 1 moves and resizes in layout mode.",
                  "The bags, the bank and the roll tracker now use layout mode too: position and scale them with /cui layout.",
              } },
            { version = "0.2.0", date = "2026-10-18",
              added = {
                  "Layout mode (/cui layout): drag, resize and scale any Cys UI element, with grid snapping, exact X / Y fields and per-element reset. New elements get it automatically.",
                  "Info Bar module: a slim bar with combat timer, guild and friends online, durability, bag slots, gold, FPS / latency and a clock. Choose which show and their order under /cui > Info Bar.",
              } },
            { version = "0.1.1", date = "2026-10-18",
              fixed = {
                  "The settings window is taller and its pages scroll, so nothing runs off the bottom (the Modules list and the What's New buttons were cut off).",
              } },
            { version = "0.1.0", date = "2026-10-17",
              added = {
                  "The /cui settings window: switch each Cys addon on or off, see memory use, and reopen What's New.",
                  "Vendor module: a Sell Junk button at vendors (also in your bags), optional auto-sell of junk, and auto-repair.",
                  "/cui debug prints the client version and which game features exist (handy when checking WoW Forever).",
              } },
        },
    })
end
