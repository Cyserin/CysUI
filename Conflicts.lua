--------------------------------------------------------------------------------
-- Cys's UI - Addon conflicts
--
-- Some addons do the same job as one of Cys's UI's modules (ElvUI, Plater, Postal, Bagnon...).
-- Running both doubles things up, so when one is loaded this asks, once: use Cys's version
-- (the other addon is switched off, not deleted) or keep theirs (the matching Cys's module is
-- switched off). Either way it takes one reload. Change the answer later in /cui > Settings > Conflicts.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local AddOns = C_AddOns
local IsLoaded = (AddOns and AddOns.IsAddOnLoaded) or IsAddOnLoaded
local DisableAddOn = (AddOns and AddOns.DisableAddOn) or DisableAddOn
local EnableAddOn = (AddOns and AddOns.EnableAddOn) or EnableAddOn
local NumAddOns = (AddOns and AddOns.GetNumAddOns) or GetNumAddOns
local AddOnInfo = (AddOns and AddOns.GetAddOnInfo) or GetAddOnInfo

local ALL_ELVUI = { "unitframes", "castbar", "nameplates", "actionbars", "chat", "minimap", "infobar", "bags", "bank",
    "tooltip", "skins", "micromenu", "xpbar", "playerAuras", "grouploot", "scale", "raidframes" }

-- addon = the folder to look for; match = also switch off every folder starting like this (plugins, options);
-- modules = the Cys's UI modules it overlaps
local LIST = {
    { addon = "ElvUI",              label = "ElvUI",              match = "^ElvUI", modules = ALL_ELVUI },
    -- made of one folder per part: only the parts that are switched on count, and only those are switched off
    { addon = "EllesmereUI",        label = "EllesmereUI",        modules = {}, parts = {
        EllesmereUIActionBars = { "actionbars" }, EllesmereUIBags = { "bags" }, EllesmereUIBlizzardSkin = { "skins" },
        EllesmereUIAuraBuffReminders = { "missingbuffs" }, EllesmereUIChat = { "chat" }, EllesmereUICooldownManager = { "cooldowns" },
        EllesmereUIDamageMeters = { "meter" }, EllesmereUIDataBars = { "infobar", "xpbar" }, EllesmereUIFriends = { "friends" },
        EllesmereUIMinimap = { "minimap", "mmbuttons" }, EllesmereUINameplates = { "nameplates" },
        EllesmereUIQuestTracker = { "questlist" }, EllesmereUIRaidFrames = { "raidframes" },
        EllesmereUIResourceBars = { "resource", "castbar" }, EllesmereUIUnitFrames = { "unitframes" } } },
    { addon = "Plater",             label = "Plater",             modules = { "nameplates" } },
    { addon = "Platynator",         label = "Platynator",         modules = { "nameplates" } },
    { addon = "TidyPlates",         label = "TidyPlates",         match = "^TidyPlates", modules = { "nameplates" } },
    { addon = "Postal",             label = "Postal",             modules = { "mail" } },
    { addon = "Bagnon",             label = "Bagnon",             match = "^Bagnon", modules = { "bags", "bank" } },
    { addon = "ArkInventory",       label = "ArkInventory",       match = "^ArkInventory", modules = { "bags", "bank" } },
    { addon = "AdiBags",            label = "AdiBags",            match = "^AdiBags", modules = { "bags", "bank" } },
    { addon = "Baganator",          label = "Baganator",          match = "^Baganator", modules = { "bags", "bank" } },
    { addon = "ShadowedUnitFrames", label = "Shadowed Unit Frames", match = "^ShadowedUnitFrames", modules = { "unitframes" } },
    { addon = "ZPerl",              label = "Z-Perl",             match = "^ZPerl", modules = { "unitframes" } },
    { addon = "PitBull4",           label = "PitBull Unit Frames", match = "^PitBull4", modules = { "unitframes" } },
    { addon = "Grid2",              label = "Grid2",              match = "^Grid2", modules = { "raidframes" } },
    { addon = "VuhDo",              label = "VuhDo",              modules = { "raidframes" } },
    { addon = "Healbot",            label = "HealBot",            match = "^HealBot", modules = { "raidframes" } },
    { addon = "Bartender4",         label = "Bartender4",         modules = { "actionbars" } },
    { addon = "Dominos",            label = "Dominos",            match = "^Dominos", modules = { "actionbars" } },
    { addon = "Chatter",            label = "Chatter",            modules = { "chat" } },
    { addon = "Prat-3.0",           label = "Prat",               match = "^Prat", modules = { "chat" } },
    { addon = "Quartz",             label = "Quartz",             modules = { "castbar" } },
    { addon = "Details",            label = "Details! Damage Meter", match = "^Details", modules = { "meter" } },
    { addon = "MinimapButtonButton", label = "MinimapButtonButton", match = "^MinimapButtonButton", modules = { "mmbuttons" } },
    { addon = "MBB",                label = "Minimap Button Bag", modules = { "mmbuttons" } },
    { addon = "SexyMap",            label = "SexyMap",            modules = { "minimap" } },
    { addon = "TipTac",             label = "TipTac",             match = "^TipTac", modules = { "tooltip" } },
    { addon = "TitanClassic",       label = "Titan Panel",        match = "^Titan", modules = { "infobar" } },
    { addon = "Capping",            label = "Capping",            match = "^Capping", modules = { "pvptimers" } },
    { addon = "ForeverCombatText",  label = "Forever Combat Text", modules = { "combattext" } },
    { addon = "Consumable-Connoisseur", label = "Connoisseur & Restocker", modules = { "consumables" } },
    { addon = "ForeverFishing",     label = "Forever Fishing",    modules = { "fishing" } },
    { addon = "WaylaidCrateFiller", label = "Cheapest Waylaid Crate Filler", modules = { "crates" } },
    { addon = "AVRepTracker",       label = "AV Rep Tracker",     modules = { "avrep" } },
    -- overlaps one setting, not a whole module: the answer switches that setting (picked)
    { addon = "AutoCarrotForever",  label = "AutoCarrot Forever", modules = {}, feature = "the Carrot on a Stick setting on the Trinkets page",
      picked = function(cys)
          CysUIDB.trinkets = CysUIDB.trinkets or {}
          local db = CysUIDB.trinkets
          if not cys then db.carrot = "off" elseif (db.carrot or "off") == "off" then db.carrot = "world" end
      end },
    -- Questie's own quest tracker overlaps Cys's Quest Tracker; "Cys's" switches off Questie, QuestieDB and QuestieTrace
    { addon = "Questie",            label = "Questie",            match = "^Questie", modules = { "questlist" } },
    -- overlaps one button, not a whole module: "theirs" just hides the bag's Junk button
    { addon = "DropTheCheapestThing", label = "Drop The Cheapest Thing", modules = {},
      feature = "the Junk button in Cys's Bags (destroys the cheapest grey item)" },
}

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.conflicts = CysUIDB.conflicts or {}
    return CysUIDB.conflicts
end

-- an addon of parts: what the loaded ones overlap. nil when none of them does
local function Parts(c)
    local folders, modules = {}, {}
    for folder in pairs(c.parts) do if IsLoaded(folder) then folders[#folders + 1] = folder end end
    if #folders == 0 then return nil end
    table.sort(folders)
    for _, folder in ipairs(folders) do for _, key in ipairs(c.parts[folder]) do modules[#modules + 1] = key end end
    return { addon = c.addon, label = c.label, modules = modules, folders = folders }
end

local function Found()
    local out = {}
    for _, c in ipairs(LIST) do
        if IsLoaded and IsLoaded(c.addon) then out[#out + 1] = c.parts and Parts(c) or not c.parts and c or nil end
    end
    return out
end

local function ModuleNames(c)
    if c.feature then return c.feature end
    local names = {}
    for _, key in ipairs(c.modules) do
        local def = CUI.modules[key]
        if def and CUI:ClassAllowed(def) then names[#names + 1] = def.name end
    end
    return table.concat(names, ", ")
end

-- every installed folder this entry covers (the addon itself plus its plugins / options)
local function Folders(c)
    if c.folders then return c.folders end
    local out = { c.addon }
    if c.match and NumAddOns and AddOnInfo then
        for i = 1, NumAddOns() do
            local name = AddOnInfo(i)
            if name and name ~= c.addon and name:find(c.match) then out[#out + 1] = name end
        end
    end
    return out
end

--------------------------------------------------------------------------------
-- Applying the answers
--------------------------------------------------------------------------------
local function Apply(found, choice, noReload)
    local covered, off = {}, {}
    for _, c in ipairs(found) do
        local pick = choice[c.addon] or "cys"
        DB()[c.addon] = pick
        if c.picked then c.picked(pick == "cys") end
        for _, key in ipairs(c.modules) do
            covered[key] = true
            if pick == "theirs" then off[key] = true end
        end
        if pick == "cys" then
            -- WoW Forever wants the character's GUID here (a name is silently ignored)
            local me = UnitGUID("player") or UnitName("player")
            for _, folder in ipairs(Folders(c)) do pcall(DisableAddOn, folder, me) end
        end
    end
    -- keep the change through the reload (Blizzard's own AddOns list saves the same way)
    if AddOns and AddOns.SaveAddOns then pcall(AddOns.SaveAddOns) end
    for key in pairs(covered) do CUI:SetModuleEnabled(key, not off[key]) end
    if not noReload then CysUICompat.Reload() end
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local frame

local function Build()
    if frame then return frame end
    frame = CreateFrame("Frame", "CysUIConflicts", UIParent)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetSize(620, 200)
    frame:SetPoint("CENTER", 0, 80)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    W.Texture(frame, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(frame, 1, T.border, "BORDER")
    local band = W.Texture(frame, "BACKGROUND", { T.brand[1], T.brand[2], T.brand[3], 0.10 }, 1)
    band:SetPoint("TOPLEFT", 1, -1); band:SetPoint("TOPRIGHT", -1, -1); band:SetHeight(30)

    frame.title = W.Text(frame, 13, T.accent, "CENTER")
    frame.title:SetPoint("TOP", 0, -9)
    frame.title:SetText("Cys's UI - other addons found")

    frame.intro = W.Text(frame, 11, T.text)
    frame.intro:SetPoint("TOPLEFT", 16, -42)
    frame.intro:SetWidth(588)
    frame.intro:SetJustifyV("TOP")
    frame.intro:SetSpacing(3)
    frame.intro:SetText("These addons do the same job as parts of Cys's UI. Pick one for each so they don't fight. "
        .. "Nothing is deleted - switched-off addons stay installed, and you can change your mind in /cui > Settings > Conflicts.")

    frame.rows = {}
    frame.apply = W.Button(frame, 170, 26, "Apply and reload", true)
    frame.later = W.Button(frame, 130, 26, "Ask me later")
    frame.later:SetScript("OnClick", function() frame:Hide() end)
    frame.never = W.Button(frame, 130, 26, "Don't ask again")
    frame.never:SetScript("OnClick", function()
        CysUIDB.conflictsSnoozed = true
        frame:Hide()
        CUI:Print("Conflict window turned off. Reopen it any time in /cui > Settings > Conflicts.")
    end)
    tinsert(UISpecialFrames, "CysUIConflicts")
    return frame
end

local function Show(found)
    found = found or Found()
    if #found == 0 then
        CUI:Print("No conflicting addons found.")
        return
    end
    if InCombatLockdown() then CUI:Print("Conflict check waits until you leave combat.") return end
    local f = Build()
    local choice = {}
    for _, row in ipairs(f.rows) do row:Hide() end
    local y = -88
    for i, c in ipairs(found) do
        local row = f.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, f)
            row:SetSize(588, 62)
            W.Texture(row, "BACKGROUND", T.field):SetAllPoints()
            row.edges = W.Border(row, 1, T.line, "BORDER")
            row.name = W.Text(row, 13, T.accent)
            row.name:SetPoint("TOPLEFT", 10, -8)
            row.info = W.Text(row, 11, T.desc)
            row.info:SetPoint("TOPLEFT", 10, -26)
            row.info:SetWidth(330)
            row.info:SetJustifyV("TOP")
            row.cys = W.Button(row, 150, 24, "Use Cys's version")
            row.theirs = W.Button(row, 150, 24, "Keep theirs")
            row.theirs:SetPoint("TOPRIGHT", -10, -8)
            f.rows[i] = row
        end
        row.name:SetText(c.label)
        row.info:SetText("Replaces Cys's: " .. ModuleNames(c))
        choice[c.addon] = DB()[c.addon] or "cys"
        local function Paint()
            row.cys:SetPrimary(choice[c.addon] == "cys")
            row.theirs:SetPrimary(choice[c.addon] == "theirs")
        end
        row.cys.label:SetText("Use Cys's version")
        row.theirs.label:SetText("Keep " .. c.label)
        -- buttons fit their text (long addon names), and the description wraps in the space left of them
        -- measured width, or an estimate from the length when the text hasn't been drawn yet
        local function Fit(b)
            local text = b.label:GetText() or ""
            b:SetWidth(math.max(130, math.ceil(b.label:GetStringWidth() or 0) + 24, #text * 6.6 + 24))
        end
        Fit(row.cys); Fit(row.theirs)
        row.cys:ClearAllPoints()
        row.cys:SetPoint("RIGHT", row.theirs, "LEFT", -8, 0)
        local left = 588 - 10 - row.theirs:GetWidth() - 8 - row.cys:GetWidth() - 20
        row.name:SetWidth(left); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
        row.info:SetWidth(left)
        row:SetHeight(math.max(62, row.info:GetStringHeight() + 40))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 16, y)
        y = y - row:GetHeight() - 6
        row.cys:SetScript("OnClick", function() choice[c.addon] = "cys"; Paint() end)
        row.theirs:SetScript("OnClick", function() choice[c.addon] = "theirs"; Paint() end)
        Paint()
        row:Show()
    end
    f:SetHeight(-y + 56)
    f.apply:ClearAllPoints()
    f.apply:SetPoint("BOTTOMRIGHT", -16, 14)
    f.later:ClearAllPoints()
    f.later:SetPoint("RIGHT", f.apply, "LEFT", -8, 0)
    f.never:ClearAllPoints()
    f.never:SetPoint("RIGHT", f.later, "LEFT", -8, 0)
    f.apply:SetScript("OnClick", function() Apply(found, choice) end)
    f.pending = { found = found, choice = choice }
    f:Show()
    -- WoW Forever: addons may not reload the interface, so the click lands on a secure /reload button laid over
    -- Apply; it saves the answers first (f.pending) and the game then reloads on that same click.
    if not f.reloadSync and CysUICompat.SecureReload then
        f.reloadSync = CysUICompat.SecureReload(f.apply, f, function()
            local p = f.pending
            if p then Apply(p.found, p.choice, true) end
        end)
    end
    if f.reloadSync then f.reloadSync() end
end

CUI.Conflicts = { Show = Show, Found = Found }

--------------------------------------------------------------------------------
-- On login: apply earlier "keep theirs" answers quietly, ask about anything new
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    C_Timer.After(8, function()
        if not CysUIDB then return end
        local ask = {}
        for _, c in ipairs(Found()) do
            local pick = DB()[c.addon]
            if pick == "theirs" then
                -- keep their version: make sure the matching Cys's modules stay off
                for _, key in ipairs(c.modules) do CUI:SetModuleEnabled(key, false) end
            else
                ask[#ask + 1] = c -- undecided, or chose Cys's but it is still switched on for this character
            end
        end
        if #ask > 0 and not CysUIDB.conflictsSnoozed then Show(ask) end
    end)
end)

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Conflicts", function(page)
    local width = 480
    W.Header(page, "Addon conflicts", width):SetPoint("TOPLEFT", 0, -4)
    local info = W.Text(page, 12, T.text)
    info:SetPoint("TOPLEFT", 4, -34)
    info:SetWidth(width)
    info:SetJustifyV("TOP")
    info:SetSpacing(4)
    local btn = W.Button(page, 190, 24, "Review conflicts now", true)
    btn:SetScript("OnClick", function()
        CysUIDB.conflictsSnoozed = nil
        -- close the settings window first: the conflicts window would open underneath it
        if CUI.Home then CUI.Home.Close() end
        local cfg = _G.CysUIConfigFrame
        if cfg and cfg:IsShown() then cfg:Hide() end
        Show(Found())
    end)
    page.refresh = function()
        local found = Found()
        local lines = {}
        for _, c in ipairs(found) do
            local pick = DB()[c.addon]
            lines[#lines + 1] = format("|cFFFFD100%s|r - %s", c.label,
                pick == "theirs" and "you kept theirs (Cys's matching modules are off)"
                or pick == "cys" and "you chose Cys's (this addon should be switched off - reload if it is still running)"
                or "not decided yet")
        end
        info:SetText(#found == 0 and "No addons that overlap with Cys's UI are running right now."
            or ("Running now that overlap with Cys's UI:\n" .. table.concat(lines, "\n")))
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", 4, -(info:GetStringHeight() + 52))
    end
    page.refresh()
end, function(page) if page.refresh then page.refresh() end end)
