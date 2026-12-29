--------------------------------------------------------------------------------
-- Cys's UI - the /cui settings window
--
-- Sidebar of pages on the left, the page on the right. Built-in pages: General and
-- Modules. Addons add their own with CysUI:RegisterPage("Title", function(page) ... end).
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format = string.format
local max = math.max

local WIDTH, HEIGHT = 820, 640
local SIDEBAR_W, HEADER_H, FOOTER_H = 200, 46, 40
local PAD, PAD_R = 24, 28                        -- room left and right of a page
local TITLE_H, TAB_H = 52, 28                    -- the page's name above it, and its tabs
local CONTENT_W = W.SETTINGS_W                   -- WIDTH - SIDEBAR_W - PAD - PAD_R - 2
local VIEW_H = HEIGHT - HEADER_H - FOOTER_H - TITLE_H - 2 -- visible height of a page
local CARD_PAD = 8                               -- a row's light under the mouse reaches this far past the page
local ROW_LINE = { 0.09, 0.106, 0.13 }           -- hairline between rows
local SIDE_TEXT = { 0.79, 0.81, 0.84 }

-- sidebar grouping: { heading (nil = none), { page titles in order } }
local GROUPS = {
    { nil,                { "General", "Profiles", "New", "Modules", "Conflicts" } },
    { "Interface",        { "Automation", "UI Scale", "Skins", "Tooltip", "Minimap", "Data Panels",
                            "Chat", "Friends", "Guild Recruiter", "Cys's UI Users", "Character Cam" } },
    { "Frames & Combat",  { "Unit Frames", "Raid Frames", "Boss & Co-tank", "Cast Bar", "PlayerAuras", "Nameplates", "Raid Debuffs", "Action Bars", "Click-Casting",
                            "Damage Meter",
                            "Warnings", "Swing Timer", "Threat", "Buff Helper", "Mana Tick",
                            "Marker Wheel", "Weapon Swap", "Trinkets", "Fishing", "Flight Timer", "Quest Starter",
                            "Combat Text", "Cooldown Manager", "Resource Bar", "Interrupts", "PvP Timers", "Kill Streak", "AV Reputation" } },
    { "Items & Leveling", { "Vendor", "Bags", "Consumables", "Loot", "Roll Tracker", "Crate Tracker", "Tracked Recipes",
                            "Quest Tracker", "XP Bar", "XP Buffs", "Kill Tracker", "Dungeon Runs", "Characters", "Notebook", "Waypoints" } },
}

-- Related pages share one sidebar entry and show as tabs along the top of the page (first tab = the
-- sidebar entry). A group whose pages aren't all loaded keeps the ones that are; one page left = no tabs.
local MERGED = {
    { "Look",           { "UI Scale", "Skins", "Tooltip" } },
    { "Minimap & Bars", { "Minimap", "Data Panels" } },
    { "Social",         { "Chat", "Friends", "Guild Recruiter", "Cys's UI Users" } },
    { "Unit Frames",    { "Unit Frames", "Raid Frames", "Boss & Co-tank", "Cast Bar", "PlayerAuras" } },
    { "Nameplates",     { "Nameplates", "Raid Debuffs" } },
    { "Combat Helpers", { "Swing Timer", "Threat", "Buff Helper", "Mana Tick" } },
    { "Handy Extras",   { "Marker Wheel", "Weapon Swap", "Trinkets", "Fishing", "Flight Timer", "Quest Starter" } },
    { "PvP",            { "PvP Timers", "Kill Streak", "AV Reputation" } },
    { "Vendor & Bags",  { "Vendor", "Bags", "Consumables" } },
    { "Loot",           { "Loot", "Roll Tracker", "Crate Tracker" } },
    { "Leveling",       { "Quest Tracker", "XP Bar", "XP Buffs", "Kill Tracker", "Dungeon Runs", "Characters", "Notebook" }, "Quests & Characters" },
}
local TAB_NAMES = { ["XP Bar"] = "XP & Reputation", PlayerAuras = "Player Auras", Characters = "CysUI Home", ["Cys's UI Users"] = "Cys's UI Users" }


-- Class pages live under CLASS: a General page (works for every class), then a heading for your own class
-- (in its class color) with that class's pages under it. Only your own class is listed.
local CLASS_GENERAL = { "Level-Up Spells", "Spell Ranks", "Talent Planner", "Heal Advisor", "Class Macros" }
local LABELS = { General = "Overview", New = "What's new", Interrupts = "Interrupts & Taunts" } -- sidebar text when it differs from the page title
local tabGroup = {} -- page index -> { name, pages = { indices } } for pages shown as tabs
-- Pages shown as one: their settings stack on one page (one card per section), in this order. The parts'
-- titles still open it (CysUI:OpenConfig("Micro Menu") lands on Data Panels).
local COMBINED = {
    { "Minimap",     { "Minimap", "Minimap Button" } },
    { "Data Panels", { "Info Bar", "Micro Menu" } },
}
local function CombinePages()
    if CUI.pagesCombined then return end
    CUI.pagesCombined = true
    -- leveling tools that don't load on this character (it is level 60) have no page either
    for key, title in pairs(CUI.LEVELING) do
        local def = CUI.modules[key]
        if def and def.resting then
            for i = #CUI.pages, 1, -1 do if CUI.pages[i].title == title then table.remove(CUI.pages, i) end end
        end
    end
    for _, c in ipairs(COMBINED) do
        local parts, at = {}, nil
        for _, title in ipairs(c[2]) do
            for i, p in ipairs(CUI.pages) do
                if p.title == title then parts[#parts + 1] = p; at = at and math.min(at, i) or i break end
            end
        end
        if #parts >= 2 then
            for _, p in ipairs(parts) do
                for i = #CUI.pages, 1, -1 do if CUI.pages[i] == p then table.remove(CUI.pages, i) end end
            end
            local aliases = {}
            for _, p in ipairs(parts) do aliases[p.title] = true end
            table.insert(CUI.pages, math.min(at, #CUI.pages + 1), {
                title = c[1], aliases = aliases, class = parts[1].class,
                build = function(page)
                    page.cysStack = {}
                    for k, p in ipairs(parts) do
                        local sub = CreateFrame("Frame", nil, page)
                        sub:SetPoint("TOPLEFT", 0, 0)
                        sub:SetPoint("RIGHT", page, "RIGHT", 0, 0)
                        sub:SetHeight(VIEW_H)
                        sub.cysSettingsPage, sub.cysSubPage = true, true
                        local ok, err = pcall(p.build, sub)
                        if not ok then geterrorhandler()(err) end
                        page.cysStack[k] = sub
                    end
                end,
                onShow = function(page)
                    for k, p in ipairs(parts) do
                        if p.onShow and page.cysStack and page.cysStack[k] then pcall(p.onShow, page.cysStack[k]) end
                    end
                end,
            })
        end
    end
end

local function BuildTabGroups()
    wipe(tabGroup)
    local byT = {}
    for i, p in ipairs(CUI.pages) do byT[p.title] = i end
    for _, m in ipairs(MERGED) do
        local list = {}
        for _, t in ipairs(m[2]) do if byT[t] then list[#list + 1] = byT[t] end end
        if #list > 1 then
            local name = m[1]
            if m[3] and not (byT["Kill Tracker"] or byT["Dungeon Runs"]) then name = m[3] end -- level 60
            local g = { name = name, pages = list }
            for _, i in ipairs(list) do tabGroup[i] = g end
            LABELS[CUI.pages[list[1]].title] = name
        end
    end
end
local function TabName(i) local t = CUI.pages[i].title; return TAB_NAMES[t] or t end
-- a sidebar entry is new while its page, or any tab under it, hasn't been opened yet
local function AnyNew(i)
    if not (CUI.IsNewPage) then return false end
    local g = tabGroup[i]
    for _, pi in ipairs(g and g.pages or { i }) do
        if CUI:IsNewPage(CUI.pages[pi].title) then return true end
    end
    return false
end
-- Classic still uses the old pink for Shamans; the game's newer clients use blue, so we do too.
local CLASSES = {
    { "DRUID", "Druid", 1.00, 0.49, 0.04 },     { "HUNTER", "Hunter", 0.67, 0.83, 0.45 },
    { "MAGE", "Mage", 0.41, 0.80, 0.94 },       { "PALADIN", "Paladin", 0.96, 0.55, 0.73 },
    { "PRIEST", "Priest", 1.00, 1.00, 1.00 },   { "ROGUE", "Rogue", 1.00, 0.96, 0.41 },
    { "SHAMAN", "Shaman", 0.00, 0.44, 0.87 },   { "WARLOCK", "Warlock", 0.58, 0.51, 0.79 },
    { "WARRIOR", "Warrior", 0.78, 0.61, 0.43 },
}

-- a small gold dot: something new here (until it has been opened once)
local function NewDot(parent)
    local d = parent:CreateTexture(nil, "OVERLAY")
    d:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    d:SetSize(6, 6)
    d:SetVertexColor(W.SOFT[1], W.SOFT[2], W.SOFT[3], 1)
    return d
end

local window
local pageButtons, pageFrames = {}, {}
local current

--------------------------------------------------------------------------------
-- Footer: Reload button lights up gold when a change needs a reload
--------------------------------------------------------------------------------
local function UpdateFooter()
    if not window then return end
    local prof = CUI.ProfilePending and CUI:ProfilePending()
    local pending = CUI:HasPendingReload() or prof ~= nil
    window.reload:SetPrimary(pending)
    window.hint:SetText(prof and ("Reload to load " .. prof) or (pending and "Changes need a reload" or ""))
    if window.profileDD then window.profileDD:Refresh() end
end
CUI.UpdateSettingsFooter = UpdateFooter

--------------------------------------------------------------------------------
-- General page
--------------------------------------------------------------------------------
local function AddonList()
    local list, seen = { "CysUI" }, { CysUI = true }
    for _, key in ipairs(CUI.order) do
        local addon = CUI.modules[key].addon
        if addon and not seen[addon] and CUI:IsAddonLoaded(addon) then
            seen[addon] = true
            list[#list + 1] = addon
        end
    end
    return list
end

-- memory sizes: KB below 1 MB, then MB with one decimal
local function FmtMem(kb)
    if kb >= 1024 then return format("%.1f MB", kb / 1024) end
    return format("%.0f KB", kb)
end
-- green = light, yellow = getting heavy, red = a lot for a weaker PC (total addon memory, in MB)
local MEM_YELLOW, MEM_RED = 50, 100
local function MemColor(kb)
    local mb = kb / 1024
    if mb >= MEM_RED then return T.danger, "Heavy" end
    if mb >= MEM_YELLOW then return T.accent, "Getting heavy" end
    return T.green, "Light"
end
local function Hex(c) return format("|cFF%02X%02X%02X", c[1] * 255, c[2] * 255, c[3] * 255) end

local function RefreshMemory(page)
    if not (page and page.memTile) then return end
    CUI:UpdateMemory()
    local lines, total = {}, 0
    for _, addon in ipairs(AddonList()) do
        local kb = CUI:GetMemoryKB(addon)
        lines[#lines + 1] = { addon, kb and FmtMem(kb) or "-" }
        total = total + (kb or 0)
    end
    page.memLines = lines
    local col, word = MemColor(total)
    local t = page.memTile
    t.value:SetText(FmtMem(total))
    t.sub:SetText(Hex(col) .. word .. "|r")
    if page.RefreshTiles then page:RefreshTiles() end
end

local function ModuleCounts()
    local on, all = 0, 0
    for _, key in ipairs(CUI.order) do
        local def = CUI.modules[key]
        if CUI:ClassAllowed(def) then
            all = all + 1
            if CUI:IsModuleEnabled(key) then on = on + 1 end
        end
    end
    return on, all
end

-- a one-line box with text you can select and copy
local function CopyField(parent, width, text)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    W.Texture(f, "BACKGROUND", T.field):SetAllPoints()
    W.Border(f, 1, T.line, "BORDER")
    local eb = CreateFrame("EditBox", nil, f)
    eb:SetPoint("TOPLEFT", 6, 0)
    eb:SetPoint("BOTTOMRIGHT", -6, 0)
    eb:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    eb:SetTextColor(T.text[1], T.text[2], T.text[3])
    eb:SetAutoFocus(false)
    eb:SetText(text)
    eb:SetCursorPosition(0)
    eb:SetScript("OnTextChanged", function(s, user) if user then s:SetText(text); s:HighlightText() end end)
    eb:SetScript("OnEditFocusGained", function(s) s:HighlightText() end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    return f
end

CUI:RegisterPage("General", function(page)
    local W2 = CONTENT_W
    local desc = W.Text(page, 13, W.GREY)
    desc:SetPoint("TOPLEFT", 0, 0)
    desc:SetText("Type |cFFFFD100/cui|r any time to come back here.")

    -- a strip of four: memory, modules, profile, version
    local strip = CreateFrame("Frame", nil, page)
    strip:SetPoint("TOPLEFT", 0, -30)
    strip:SetSize(W2, 74)
    local l1, l2 = W.Texture(strip, "ARTWORK", T.line), W.Texture(strip, "ARTWORK", T.line)
    l1:SetPoint("TOPLEFT"); l1:SetPoint("TOPRIGHT"); l1:SetHeight(1)
    l2:SetPoint("BOTTOMLEFT"); l2:SetPoint("BOTTOMRIGHT"); l2:SetHeight(1)
    local tileW = math.floor(W2 / 4)
    local function Tile(i, label, onClick)
        local t = CreateFrame("Button", nil, strip)
        t:SetSize(tileW, 72)
        t:SetPoint("TOPLEFT", (i - 1) * tileW, -1)
        local inset = i == 1 and 0 or 12
        if i > 1 then
            local ln = W.Texture(t, "ARTWORK", T.line)
            ln:SetPoint("TOPLEFT"); ln:SetPoint("BOTTOMLEFT"); ln:SetWidth(1)
        end
        t.hl = t:CreateTexture(nil, "BACKGROUND")
        t.hl:SetColorTexture(1, 1, 1, 0.035)
        t.hl:SetAllPoints()
        t.hl:Hide()
        local function Line(size, color, y)
            local fs = W.Text(t, size, color)
            fs:SetPoint("TOPLEFT", inset, y)
            fs:SetPoint("RIGHT", -6, 0)
            fs:SetWordWrap(false)
            return fs
        end
        t.label = Line(12, W.GREY, -9)
        t.label:SetText(label)
        t.value = Line(17, T.text, -26)
        t.sub = Line(12, T.accent, -50)
        t:SetScript("OnClick", onClick)
        t:SetScript("OnEnter", function(s) s.hl:Show(); if s.tip then s.tip(s) end end)
        t:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
        return t
    end
    local mem = Tile(1, "Memory", function() RefreshMemory(page) end)
    mem.tip = function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Addon memory", 1, 0.82, 0)
        for _, l in ipairs(page.memLines or {}) do GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 0.82, 0) end
        GameTooltip:AddLine(format("Green under %d MB, yellow %d-%d MB, red over %d MB. Other addons are not counted. Click to measure again.", MEM_YELLOW, MEM_YELLOW, MEM_RED, MEM_RED), 0.75, 0.75, 0.75, true)
        GameTooltip:Show()
    end
    page.memTile = mem
    local mods = Tile(2, "Modules", function() CUI:OpenConfig("Modules") end)
    local prof = Tile(3, "Profile", function() CUI:OpenConfig("Profiles") end)
    local news = Tile(4, "Version", function()
        if CysChangelog and CysChangelog.order[1] then CysChangelog:Show(CysChangelog.order[1]) end
    end)
    function page:RefreshTiles()
        local on, all = ModuleCounts()
        mods.value:SetText(on .. " of " .. all)
        mods.sub:SetText("Manage")
        prof.value:SetText(CUI.ActiveProfile and CUI:ActiveProfile() or "Default")
        local pend = CUI.ProfilePending and CUI:ProfilePending()
        prof.sub:SetText(pend and (pend .. " after reload") or "Swap or share")
        news.value:SetText(CUI:GetVersion("CysUI"))
        news.sub:SetText("Changelog")
    end

    -- (the window places the rows: the numbers here only give the order, see Arrange)
    local y = -120
    local function Header(text) W.Header(page, text, W2):SetPoint("TOPLEFT", 0, y); y = y - 30 end
    local function Check(label, get, set)
        W.Checkbox(page, label, get, set):SetPoint("TOPLEFT", 0, y)
        y = y - 30
    end
    Header("Windows and input")
    Check("Open windows side by side, like Blizzard's (reload)",
        function() return CysUIDB.stackWindows ~= false end,
        function(v) CysUIDB.stackWindows = v and true or false end)
    Check("Cys's UI button in the Esc menu (reload)",
        function() return CysUIDB.menuButton ~= false end,
        function(v) CysUIDB.menuButton = v and true or false end)
    Check("Mouse wheel changes sliders (off: it only scrolls)",
        function() return CysUIDB.wheelSliders == true end,
        function(v) CysUIDB.wheelSliders = v and true or false end)
    Check("Tell me when a newer version is out (via guild and group)",
        function() return CysUIDB.update and CysUIDB.update.enabled ~= false end,
        function(v) CysUIDB.update = CysUIDB.update or {}; CysUIDB.update.enabled = v and true or false end)

    Header("Tools")
    local bw = math.floor((W2 - 16) / 3)
    local tools = {
        { "Layout mode", function() CUI:ToggleLayout() end, true },
        { "Reset all positions", function() CUI:ResetAllMovers() end },
        { "Profiles and sharing", function() CUI:OpenConfig("Profiles") end },
        { "Copy debug info", function() CUI:ShowDebugBox() end },
        { "View changelog", function() if CysChangelog and CysChangelog.order[1] then CysChangelog:Show(CysChangelog.order[1]) end end },
        { "Reset everything", function() CUI:ResetEverything() end },
    }
    if CysChangelog then
        for i = 2, #CysChangelog.order do
            local name = CysChangelog.order[i]
            tools[#tools + 1] = { "Changelog: " .. name, function() CysChangelog:Show(name) end }
        end
    end
    for i, t in ipairs(tools) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local b = W.Button(page, bw, 26, t[1], t[3])
        b:SetPoint("TOPLEFT", col * (bw + 8), y - row * 34)
        b:SetScript("OnClick", t[2])
        if t[1] == "Reset everything" then b.danger = true; b:SetPrimary(false) end
    end
    y = y - math.ceil(#tools / 3) * 34 - 12

    Header("Found a bug?")
    CopyField(page, 230, "https://github.com/Cyserin/CysUI"):SetPoint("TOPLEFT", 0, y)
    local note = W.Text(page, 12, W.GREY)
    note:SetPoint("TOPLEFT", 0, y - 32)
    note:SetWidth(W2)
    note:SetText("Press |cFFFFD100Copy debug info|r and post it there under Issues, with a screenshot.")
    RefreshMemory(page)
    if CUI.OnProfilesChanged then CUI:OnProfilesChanged(function() if page.RefreshTiles then page:RefreshTiles() end end) end
end, RefreshMemory)

--------------------------------------------------------------------------------
-- Modules page
--------------------------------------------------------------------------------
local STATUS = {
    active  = "", -- on and running: the switch says it
    enable  = "|cFFFFD100Reload to turn on|r",
    disable = "|cFFFFD100Reload to turn off|r",
    off     = "",
    rests   = "|cFFA0A7B1Not loaded at 60|r",
    wake    = "|cFFFFD100Reload to load it|r",
    rest    = "|cFFFFD100Reload to put it away|r",
}

local function RefreshModules(page)
    if not (page and page.rows) then return end
    for _, row in ipairs(page.rows) do
        local def, key = row.def, row.def.key
        local on = CUI:IsModuleEnabled(key)
        local blocked = def.requires and not CUI:IsModuleEnabled(def.requires)
        row.cb:Refresh()
        row.cb:SetActive(not blocked)

        if blocked then
            local req = CUI.modules[def.requires]
            row.status:SetText("|cFFFF9F43Needs " .. (req and req.name or def.requires) .. "|r")
        elseif on and def.loadedEnabled and (def.resting or CUI:Rests(key)) then -- a leveling tool on a level 60
            row.status:SetText(not def.resting and STATUS.rest or CUI:Rests(key) and STATUS.rests or STATUS.wake)
        elseif on and def.loadedEnabled then
            row.status:SetText(STATUS.active)
        elseif on then
            row.status:SetText(STATUS.enable)
        elseif def.loadedEnabled then
            row.status:SetText(STATUS.disable)
        else
            row.status:SetText(STATUS.off)
        end
        local hasNote = (row.status:GetText() or "") ~= ""
        row.open:SetShown(not hasNote and def.open ~= nil and on and def.loadedEnabled and not blocked and not def.resting)
        if row.keep then
            row.keep:Refresh()
            row.keep:SetActive(on)
        end
    end
    for _, h in ipairs(page.moduleHeads) do
        local n = 0
        for _, key in ipairs(h.keys) do if CUI:IsModuleEnabled(key) then n = n + 1 end end
        h.count:SetText(n .. " of " .. #h.keys .. " on")
    end
    UpdateFooter()
end

-- Modules page groups, most-used first. Modules not listed land in "Other".
local MODULE_GROUPS = {
    { "Frames & Combat",  { "unitframes", "raidframes", "bossframes", "actionbars", "castbar", "nameplates", "raiddebuffs", "playerAuras", "meter", "swing", "threat", "markwheel", "weaponswap", "trinkets", "clickcast", "alerts", "missingbuffs", "buffhelper", "druidbuffs", "manatick", "combattext", "cooldowns", "resource", "interrupt", "pvptimers", "killstreak", "avrep" } },
    { "Interface",        { "chat", "minimap", "mmbuttons", "infobar", "xpbar", "characters", "notebook", "micromenu", "tooltip", "skins", "friends", "recruit", "hello", "scale", "durability", "automation", "questlist", "flight", "fishing", "waypoints", "charcam" } },
    { "Bags & Loot",      { "bags", "vendor", "consumables", "grouploot", "rolls", "dungeons", "crates", "recipes" } },
    { "Character & Class", { "skills", "totems", "healadvisor", "warrior", "warlock", "soulstone", "summon", "classmacros", "macrotemplates" } },
    { "Leveling tools",   { "killtracker", "xpbuffs", "runs", "levelup", "ranks", "talentplan", "queststart" } },
}

-- One line per module. (The full description shows as a tooltip; a module without a line here shows the start of it.)
local SHORT = {
    interrupt = "Says when you interrupt a cast, and whose kick is ready",
    notebook = "Your own notes, and your highlights written down for you",
    automation = "Small time-savers: fast loot, auto quests, declining duels",
    waypoints = "An arrow to any spot: Alt+click the world map, or /way",
    scale = "A pixel-perfect size for your screen",
    vendor = "Sell junk and repair at vendors",
    durability = "A line when your gear needs repairing",
    infobar = "Slim bars with gold, durability, FPS, clock and more",
    chat = "Flat chat windows, tabs in one strip, a Copy button",
    tooltip = "Flat tooltips with rarity borders and sell prices",
    minimap = "Square minimap with zone name and coordinates",
    mmbuttons = "One button that gathers every addon's minimap button",
    unitframes = "Player, target, target of target, pet and party",
    raidframes = "10, 20 and 40 players: dispels, heals, cooldowns, aggro",
    castbar = "Yours and your target's, with the time left",
    nameplates = "Threat as the bar color, debuffs, interrupt colors",
    bossframes = "Every boss of the fight, and the other tank",
    raiddebuffs = "Raid debuffs on your target, from anyone",
    killtracker = "How many more kills to the next level",
    xpbuffs = "Sleeping bag and Well Fed, before they run out",
    xpbar = "A slim XP bar, a reputation bar at level 60",
    characters = "Rested XP, gold and items of all your characters",
    hello = "Marks other players who run Cys's UI",
    markwheel = "Hold a key and pick a raid marker from a ring",
    weaponswap = "Two weapon sets on one key, in combat too",
    trinkets = "Use and swap your trinkets, carrot on while you ride",
    grouploot = "Flat Need / Greed boxes",
    micromenu = "Character, spellbook and menus as a small panel",
    playerAuras = "Your own buffs and debuffs, movable",
    actionbars = "Movable flat bars 1-8, pet and stance bars",
    skins = "The Cys look on the game's own windows",
    friends = "A light friends window, with ignore list",
    bags = "All your bags in one window, sorted into categories",
    dungeons = "Which dungeon has the most upgrades for you",
    skills = "A short line when a weapon skill or profession goes up",
    mail = "Tick mails, then open or return them together",
    totems = "A totem bar with timers and loadouts",
    levelup = "A pop-up with your new spells when you level up",
    ranks = "What you can train now, what it costs, what comes later",
    talentplan = "Plan your talents and have them learned as you level",
    healadvisor = "Which heal rank to use with your gear",
    warrior = "Battle Shout and Overpower alerts",
    warlock = "Curse and Bane buttons, and a Soul Shard limit",
    soulstone = "Makes your Soulstone and puts it on the healer, or on you",
    summon = "A list of who asked for a summon, click a name to summon them",
    meter = "Damage, healing and more from the game's own meter",
    rolls = "Tracks /roll for loot and announces the winner",
    missingbuffs = "What you are missing between pulls and on ready checks",
    buffhelper = "One click per group member missing your buff",
    druidbuffs = "Mark, Gift and Thorns, only when someone needs them",
    combattext = "Damage, heals and misses as numbers by your frames",
    threat = "Group threat list, and your threat by the target frame",
    consumables = "Food and potion macros, a consumable bar, a restock list",
    cooldowns = "Your cooldowns, buffs and timers in the Cys look",
    resource = "Your rage, energy or mana as its own bar",
    swing = "Your auto attack as a thin bar",
    alerts = "One spot for everything that warns you",
    manatick = "The five-second rule and regen ticks on your mana bar",
    queststart = "A pop-up for items that start a quest",
    crates = "The cheapest way to fill the crates in your bags",
    recipes = "Materials for the recipes you track",
    flight = "Time left and landing time on a flight",
    clickcast = "Cast by clicking unit frames",
    clickres = "Left-click a dead group member to resurrect them",
    recruit = "Finds players without a guild and whispers them",
    questlist = "Your tracked quests, grouped by zone",
    runs = "Times dungeon runs and counts their XP",
    pvptimers = "Countdown bars and the final score in battlegrounds",
    killstreak = "A pop-up and a multiplier for your killing blows",
    fishing = "Pole on, one key to cast and reel in, weapons back after",
    charcam = "Your character in 3D for your stream, reacting to the game",
    avrep = "Reputation per Alterac Valley, and battles left to Exalted",
    classmacros = "Shares macros between characters of one class",
    macrotemplates = "Ready-made macros beside the macro window",
}

CUI:RegisterPage("Modules", function(page)
    page.cysOwnLayout = true -- placed by Relayout below, not by the window
    local intro = W.Text(page, 13, W.GREY)
    intro:SetPoint("TOPLEFT", 0, 0)
    intro:SetWidth(CONTENT_W)
    intro:SetText("Off means the game's own version takes over after a reload. Saved per character.")

    -- "only the modules that are off" filter. The list is worked out when you tick it (or reopen the page),
    -- so a module you switch back on stays in view instead of jumping away under the mouse.
    local onlyOff, offAtFilter = false, {}
    local Relayout
    local filter = W.Checkbox(page, "Only show modules that are off",
        function() return onlyOff end,
        function(v)
            onlyOff = v and true or false
            wipe(offAtFilter)
            for _, row in ipairs(page.rows) do
                if not CUI:IsModuleEnabled(row.def.key) then offAtFilter[row.def.key] = true end
            end
            if Relayout then Relayout() end
        end)
    filter:SetRow(CONTENT_W)
    local allOn = W.Text(page, 13, T.text)
    allOn:SetText("Every module is on.")
    allOn:Hide()

    page.rows, page.moduleHeads = {}, {}
    local stack = {} -- headers and rows in display order (placed by Relayout below)
    local allowed, placed = {}, {}
    for _, key in ipairs(CUI.order) do
        if CUI:ClassAllowed(CUI.modules[key]) then allowed[key] = true end -- other classes' modules stay hidden
    end
    local groups = {}
    for _, g in ipairs(MODULE_GROUPS) do
        local keys = {}
        for _, key in ipairs(g[2]) do
            if allowed[key] and not placed[key] then keys[#keys + 1] = key; placed[key] = true end
        end
        if #keys > 0 then groups[#groups + 1] = { g[1], keys } end
    end
    local others = {}
    for _, key in ipairs(CUI.order) do
        if allowed[key] and not placed[key] then others[#others + 1] = key end
    end
    if #others > 0 then groups[#groups + 1] = { "Other", others } end

    local function MakeRow(key)
        local def = CUI.modules[key]
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(CONTENT_W, 46)
        row.def = def
        row.line = W.Texture(row, "ARTWORK", ROW_LINE)
        row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT"); row.line:SetHeight(1)

        local cb = W.Checkbox(row, def.name,
            function() return CUI:IsModuleEnabled(key) end,
            function(on) CUI:SetModuleEnabled(key, on) end)
        row.cb = cb
        cb:SetRow(CONTENT_W)
        cb:SetHeight(42)
        cb:SetPoint("TOPLEFT", 0, -2)
        cb.label:ClearAllPoints()
        cb.label:SetPoint("TOPLEFT", 0, -4)
        cb.onChange = function() RefreshModules(page) end

        row.desc = W.Text(cb, 12, W.GREY)
        row.desc:SetPoint("BOTTOMLEFT", 0, 4)
        row.desc:SetWidth(CONTENT_W - 96)
        row.desc:SetWordWrap(false)
        row.desc:SetText(SHORT[key] or def.desc or "")
        cb:HookScript("OnEnter", function(s)
            if not def.desc then return end
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOMRIGHT", -200, 0)
            GameTooltip:AddLine(def.name, 1, 0.82, 0)
            GameTooltip:AddLine(def.desc, 1, 1, 1, true)
            GameTooltip:AddLine("v" .. (def.addon and CUI:GetVersion(def.addon) or CUI:GetVersion("CysUI")), 0.63, 0.65, 0.69)
            GameTooltip:Show()
        end)
        cb:HookScript("OnLeave", function() GameTooltip:Hide() end)

        row.status = W.Text(cb, 12, T.accent, "RIGHT")
        row.status:SetPoint("TOPRIGHT", -44, -5)

        row.open = CreateFrame("Button", nil, cb)
        row.open:SetSize(44, 24)
        row.open:SetPoint("RIGHT", -36, 0)
        row.open.label = W.Text(row.open, 12, T.text, "CENTER")
        row.open.label:SetPoint("CENTER")
        row.open.label:SetText("Open")
        row.open:SetScript("OnEnter", function(s) s.label:SetTextColor(W.SOFT[1], W.SOFT[2], W.SOFT[3]) end)
        row.open:SetScript("OnLeave", function(s) s.label:SetTextColor(T.text[1], T.text[2], T.text[3]) end)
        row.open:SetScript("OnClick", function() if def.open then def.open() end end)

        if CUI.LEVELING[key] then -- they put themselves away on a level 60 character
            row.keep = W.Checkbox(row, "Keep it at level 60" .. ((CUI.startLevel or 0) >= CUI.LEVEL_CAP and " (reload)" or ""),
                function() return not CUI:HidesAtMax(key) end,
                function(on) CUI:SetHidesAtMax(key, not on) end)
            row.keep:SetRow(CONTENT_W - 16)
            row.keep:SetPoint("TOPLEFT", 16, -46)
            row.keep.onChange = function() RefreshModules(page) end
            row:SetHeight(74)
        end
        page.rows[#page.rows + 1] = row
        return row
    end
    for _, g in ipairs(groups) do
        local h = W.Header(page, g[1], CONTENT_W)
        h.count = W.Text(h, 12, W.GREY, "RIGHT")
        h.count:SetPoint("RIGHT", 0, 0)
        h.keys = g[2]
        page.moduleHeads[#page.moduleHeads + 1] = h
        stack[#stack + 1] = { header = h }
        for _, key in ipairs(g[2]) do stack[#stack + 1] = { row = MakeRow(key) } end
    end

    -- Stack headers and rows top to bottom
    Relayout = function()
        local y = -(math.ceil(intro:GetStringHeight() or 14) + 8)
        filter:ClearAllPoints()
        filter:SetPoint("TOPLEFT", 0, y)
        y = y - 26
        -- which rows show, and which headers still have a row under them
        local visible, any = {}, false
        local currentHeader
        for i, it in ipairs(stack) do
            if it.header then
                currentHeader = i
            else
                local show = not onlyOff or offAtFilter[it.row.def.key] == true
                visible[i] = show
                if show then
                    any = true
                    if currentHeader then visible[currentHeader] = true end
                end
            end
        end
        allOn:ClearAllPoints()
        allOn:SetPoint("TOPLEFT", 0, y - 8)
        allOn:SetShown(onlyOff and not any)
        if onlyOff and not any then y = y - 30 end
        local first = true
        for i, it in ipairs(stack) do
            local f = it.header or it.row
            f:SetShown(visible[i] and true or false)
            if visible[i] then
                if it.header then y = y - (first and 8 or 18); first = false end
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", 0, y)
                y = y - f:GetHeight()
            end
        end
        page.contentHeight = -y + 8
        if page:IsShown() and window and window.content then
            window.content:SetHeight(math.max(window.scroll:GetHeight(), page.contentHeight))
        end
    end
    Relayout()
    page:HookScript("OnShow", function()
        if onlyOff then
            -- reopening the page: modules switched back on since last time drop out of the list
            wipe(offAtFilter)
            for _, row in ipairs(page.rows) do
                if not CUI:IsModuleEnabled(row.def.key) then offAtFilter[row.def.key] = true end
            end
        end
        Relayout()
        C_Timer.After(0, Relayout) -- once more after the text has been drawn
    end)
    RefreshModules(page)
end, RefreshModules)

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local function EnsurePage(index)
    local page = pageFrames[index]
    if page then return page end
    local def = CUI.pages[index]
    page = CreateFrame("Frame", nil, window.content)
    -- the page starts CARD_PAD in from the scroll area, so a row's light under the mouse isn't cut off
    page:SetPoint("TOPLEFT", CARD_PAD, 0)
    page:SetPoint("BOTTOMRIGHT", -CARD_PAD, 0)
    page.cysSettingsPage = true -- W.Header draws section titles here
    page:Hide()
    pageFrames[index] = page
    local ok, err = pcall(def.build, page)
    if not ok then
        geterrorhandler()(err) -- one broken page shouldn't take the whole window down
    end
    return page
end

-- gold dots on sidebar headings: shown while any page under the heading is still new (Spotlight.lua)
local headTags = {}
local function RefreshHeadTags()
    for _, h in ipairs(headTags) do
        local any = false
        for _, i in ipairs(h.pages) do
            if AnyNew(i) then any = true break end
        end
        h.tag:SetShown(any)
    end
end

--------------------------------------------------------------------------------
-- Arrange: every page gets the same shape, whatever its own code does. Pages keep placing their widgets one under
-- the other with rough numbers; once a page is on screen this reads where things are and sets them out again:
--   * a switch, a slider, or a name with a dropdown / key button beside (or under) it = one row: the name on the
--     left, the control at the right edge, a hairline between rows
--   * anything else (text, buttons, lists, editors) keeps its own shape and moves as one block
--   * section titles get the same room around them everywhere
-- Widgets are nudged by changing their own anchors' offsets. A page that moves a widget itself later is noticed
-- (WatchPage) and set out again from the new spot. page.cysOwnLayout = leave the page alone.
--------------------------------------------------------------------------------
local ROW_H, SECTION_GAP = 32, 18

local function ReadPoints(it)
    local t = {}
    for i = 1, it:GetNumPoints() do t[i] = { it:GetPoint(i) } end
    return t
end
local function SetPoints(it, pts)
    it:ClearAllPoints()
    for _, p in ipairs(pts) do it:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
end
local function SamePoints(a, b)
    if #a ~= #b then return false end
    for i, p in ipairs(a) do
        local q = b[i]
        if p[1] ~= q[1] or p[2] ~= q[2] or p[3] ~= q[3] or math.abs((p[4] or 0) - (q[4] or 0)) > 0.1
            or math.abs((p[5] or 0) - (q[5] or 0)) > 0.1 then return false end
    end
    return true
end

-- what sits on a page: its frames, texts and pictures (not our own lines, not the titles)
local function EachItem(page, fn)
    for _, c in ipairs({ page:GetChildren() }) do
        if c:IsShown() and not c.isCardTitle and not c.cysSubPage and not c.isCard then fn(c, true) end
    end
    for _, r in ipairs({ page:GetRegions() }) do
        if r:IsShown() and not r.isCard then fn(r, false) end
    end
end

-- a number that changes when anything on the page moves, resizes, shows or hides. Read every frame while the window
-- is open, so the list of things to look at is kept instead of asked for again.
local function PageSign(page)
    local kids, regions = page:GetNumChildren(), page:GetNumRegions()
    local w = page.cysWatch
    if not w or w.kids ~= kids or w.regions ~= regions then
        w = { kids = kids, regions = regions }
        for _, c in ipairs({ page:GetChildren() }) do if not c.cysSubPage and not c.isCard then w[#w + 1] = c end end
        for _, r in ipairs({ page:GetRegions() }) do if not r.isCard then w[#w + 1] = r end end
        page.cysWatch = w
    end
    local sign = kids * 7 + regions
    for i = 1, #w do
        local it = w[i]
        if it:IsShown() then
            local _, _, _, x, y = it:GetPoint(1)
            sign = (sign * 31 + (x or 0) * 7 + (y or 0) * 3 + (it:GetHeight() or 0)) % 1000003
        else
            sign = (sign * 31 + 5) % 1000003
        end
    end
    return sign
end

local function Arrange(page, title)
    if page.cysOwnLayout then return page.contentHeight or 0 end
    -- put everything we moved last time back where the page had it (unless the page has moved it since)
    for it, m in pairs(page.cysMoved or {}) do
        if SamePoints(ReadPoints(it), m.set) then SetPoints(it, m.own) end
    end
    page.cysMoved = {}
    local pTop, pLeft, pBottom = page:GetTop(), page:GetLeft(), page:GetBottom()
    if not (pTop and pLeft) then return page.contentHeight or 0 end

    -- 1. collect
    local items = {}
    EachItem(page, function(it, isFrame)
        if it.Reflow then it:Reflow() end
        if not isFrame and it:GetObjectType() == "FontString" then
            if (it:GetText() or "") == "" then return end
            -- long text uses the whole width of the page
            local l = it:GetLeft()
            if not it.cysText then -- loose text: one size and one calm color everywhere
                it.cysText = true
                local _, size = it:GetFont()
                local cr, cg, cb = it:GetTextColor()
                if size and size <= CysUICompat.FontSize(12) then it:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "") end
                if cr and cr == cg and cg == cb and cr > 0.8 or (cr and math.abs(cr - T.desc[1]) < 0.01 and math.abs(cb - T.desc[3]) < 0.01) then
                    it:SetTextColor(SIDE_TEXT[1], SIDE_TEXT[2], SIDE_TEXT[3])
                end
            end
            if l and not it.cysWide and (it:GetWidth() or 0) >= 380 and l - pLeft < 60 then
                it.cysWide = true
                it:SetWidth(CONTENT_W - max(0, l - pLeft - 4))
            end
        end
        local l, t, w, h = it:GetLeft(), it:GetTop(), it:GetWidth() or 0, it:GetHeight() or 0
        if not (l and t) or w < 1 or h < 0.5 then return end
        if isFrame and math.abs(t - h - (pBottom or 0)) < 1 and math.abs(t - pTop) < 1 then return end -- stretched over the page
        items[#items + 1] = { it = it, frame = isFrame, l = l - pLeft, t = pTop - t, w = w, h = h, n = #items,
            text = not isFrame and it:GetObjectType() == "FontString" or nil }
    end)
    table.sort(items, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.n < b.n end)
    local heads = {}
    for i, h in ipairs(page.cysHeaders or {}) do
        if h:IsShown() and h:GetTop() then heads[#heads + 1] = { it = h, t = pTop - h:GetTop(), n = i, frame = true } end
    end
    table.sort(heads, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.n < b.n end)

    -- 2. sections (a title and what is under it), each cut into bands: things that stand beside each other
    local sections = { { bands = {} } }
    for i, h in ipairs(heads) do sections[i + 1] = { head = h, bands = {} } end
    for _, it in ipairs(items) do
        local s = sections[1]
        for i, h in ipairs(heads) do if h.t <= it.t + 4 then s = sections[i + 1] end end
        local h = s.head
        if h and it.frame and it.l > 120 and it.t < h.t + 14 then
            s.side = it -- a button in the title's own line
        else
            local b = s.bands[#s.bands]
            local over = b and (math.min(b.b, it.t + it.h) - it.t) or 0
            if b and over >= 0.5 * math.min(it.h, b.b - b.t) then
                b[#b + 1] = it
                b.b = max(b.b, it.t + it.h)
            else
                s.bands[#s.bands + 1] = { it, t = it.t, b = it.t + it.h }
            end
        end
    end

    -- 3. what kind of band is it?
    local function Indent(l) return l >= 14 and 16 or 0 end
    local function Kind(b, after)
        table.sort(b, function(x, y) return x.l < y.l end)
        local switches, texts, frames, tall = 0, 0, 0, false
        for _, it in ipairs(b) do
            if it.it.isSwitch then switches = switches + 1 elseif it.text then texts = texts + 1 elseif it.frame then frames = frames + 1 end
            if it.h > 30 then tall = true end
        end
        local first = b[1]
        if #b == 1 then
            if first.it.isSwitch or first.it.isStepper then b.kind, b.x = "row", Indent(first.l) return end
            if first.it.isDropdown and (first.it.prefix or first.it.rowLabel) then b.kind, b.x = "row", 0 return end
            -- a short name right above a dropdown: one row
            local nb = after
            if first.text and nb and #nb == 1 and nb[1].it.isDropdown and not nb[1].it.prefix and not nb[1].it.rowLabel
                and nb.t - b.b < 10 and math.abs(nb[1].l - first.l) < 30 and first.h < 22 and #(first.it:GetText() or "") < 70 then
                b.kind, b.x, b.join = "row", 0, true
                return
            end
            if first.text and first.l > 150 then b.kind = "caption" return end
        elseif not tall and switches == 1 and first.it.isSwitch then
            b.kind, b.x = "row", Indent(first.l)
            return
        elseif not tall and switches == 0 and texts == 1 and first.text and frames == #b - 1 then
            b.kind, b.x = "row", 0
            -- "Target markers key:" needs no colon once the key stands in its own column
            local name = first.it:GetText() or ""
            if name:find(":%s*$") then first.it:SetText((name:gsub(":%s*$", ""))) end
            return
        elseif texts == #b and first.l > 150 then
            b.kind = "caption"
            return
        end
        b.kind = "block"
    end
    -- two settings beside each other (two switches, or name + dropdown twice) become two rows
    local function Split(bands)
        local out = {}
        for _, b in ipairs(bands) do
            table.sort(b, function(x, y) return x.l < y.l end)
            local switches, pairs_ = #b > 1, #b > 2 and #b % 2 == 0
            for k, it in ipairs(b) do
                if not it.it.isSwitch then switches = false end
                if k % 2 == 1 and not it.text or k % 2 == 0 and not it.it.isDropdown then pairs_ = false end
            end
            if switches then for _, it in ipairs(b) do it.l = b[1].l; out[#out + 1] = { it, t = b.t, b = b.b } end
            elseif pairs_ then for k = 1, #b, 2 do out[#out + 1] = { b[k], b[k + 1], t = b.t, b = b.b } end
            else out[#out + 1] = b end
        end
        return out
    end
    for _, s in ipairs(sections) do
        s.bands = Split(s.bands)
        local bands, i = s.bands, 1
        while i <= #bands do
            local b = bands[i]
            Kind(b, bands[i + 1])
            if b.join then
                b[2] = bands[i + 1][1]
                table.remove(bands, i + 1)
            end
            i = i + 1
        end
    end

    -- 4. set out
    local lines = page.cysLines or {}
    page.cysLines = lines
    local used, y = 0, 0
    local function Want(it, x, top) it.wx, it.wy = x, top end
    local lastShift = 0
    for _, s in ipairs(sections) do
        local prev = "top"
        if s.head then
            local h = s.head.it
            local name = type(h.title) == "string" and h.title:lower() or ""
            local skip = not h.cysCombined and title and (name == title:lower()) and #s.bands > 0 and y < 30
            h:SetAlpha(skip and 0 or 1)
            if not skip then
                if y > 0 then y = y + SECTION_GAP end
                h:SetWidth(CONTENT_W)
                Want(s.head, 0, y)
                if s.side then Want(s.side, CONTENT_W - s.side.w, y + (22 - s.side.h) / 2 - 2) end
                y = y + 24
                prev = "head"
            elseif s.side then
                Want(s.side, CONTENT_W - s.side.w, y)
            end
        end
        for i, b in ipairs(s.bands) do
            if b.kind == "row" then
                if prev == "block" then y = y + 6 elseif prev == "row" then
                    used = used + 1
                    local ln = lines[used]
                    if not ln then
                        ln = page:CreateTexture(nil, "BACKGROUND", nil, -5)
                        ln:SetColorTexture(ROW_LINE[1], ROW_LINE[2], ROW_LINE[3], 1)
                        ln:SetHeight(1)
                        ln.isCard = true
                        lines[used] = ln
                    end
                    ln:ClearAllPoints()
                    ln:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
                    ln:SetPoint("TOPRIGHT", page, "TOPLEFT", CONTENT_W, -y)
                    ln:Show()
                end
                local name, rightEdge, high = b[1], CONTENT_W, 0
                local w = name.it
                if w.isSwitch or w.isStepper then
                    w:SetRow(CONTENT_W - b.x)
                    if w.isSwitch then rightEdge = CONTENT_W - 44 end
                elseif name.text then
                    name.it:SetTextColor(T.text[1], T.text[2], T.text[3])
                    local left = CONTENT_W
                    for k = 2, #b do left = math.min(left, b[k].it.isDropdown and #b == 2 and CONTENT_W - 300 or CONTENT_W - (b[#b].l + b[#b].w) + b[k].l) end
                    name.h = W.FitRowLabel(name.it, left - 14)
                    high = name.h
                elseif w.isDropdown then
                    w:TakeLabel()
                    high = w:SetRow(CONTENT_W, b.x)
                    name.w = w:GetWidth()
                end
                if name.text and #b == 2 and b[2].it.isDropdown then b[2].it:SetRow(CONTENT_W); b[2].w = b[2].it:GetWidth() end
                if not name.text then name.h = w:GetHeight() end
                for _, it in ipairs(b) do high = max(high, it.h) end
                local rowH = max(ROW_H, high + 8)
                if w.isDropdown then Want(name, CONTENT_W - name.w, y + (rowH - name.h) / 2)
                else Want(name, b.x, y + (rowH - name.h) / 2) end
                if #b > 1 then
                    local right = 0
                    for k = 2, #b do right = max(right, (b.join and 0 or b[k].l) + b[k].w) end
                    lastShift = rightEdge - right
                    for k = 2, #b do Want(b[k], (b.join and 0 or b[k].l) + lastShift, y + (rowH - b[k].h) / 2) end
                end
                y = y + rowH
                prev = "row"
            else
                local gap = 6
                if prev == "row" then gap = 10 elseif prev == "top" then gap = 0 elseif prev == "head" then gap = 9
                elseif prev == "block" and s.bands[i - 1] then gap = max(4, math.min(12, b.t - s.bands[i - 1].b)) end
                y = y + gap
                local left = math.huge
                for _, it in ipairs(b) do left = math.min(left, it.l) end
                b.dy = y - b.t
                b.dx = left < 14 and -left or -4
                if #b == 1 and b[1].it.SetPrimary and not b[1].it.isDropdown then b.dx = -left end -- a button on its own
                for _, it in ipairs(b) do Want(it, it.l + b.dx, it.t + b.dy) end
                y = y + (b.b - b.t)
                prev = b.kind == "caption" and "head" or "block"
            end
        end
        -- column captions follow the controls under them
        for i, b in ipairs(s.bands) do
            local nb = s.bands[i + 1]
            if b.kind == "caption" and nb and nb.kind == "row" and nb[2] and nb[2].wx then
                local dx = nb[2].wx - nb[2].l
                for _, it in ipairs(b) do it.wx = it.l + dx end
            end
        end
    end
    for i = used + 1, #lines do lines[i]:Hide() end

    -- 5. nudge everything to its spot. Some widgets hang off others, so it takes a few rounds to settle.
    local all = {}
    for _, h in ipairs(heads) do if h.wx then all[#all + 1] = h end end
    for _, it in ipairs(items) do if it.wx then all[#all + 1] = it end end
    for _, it in ipairs(all) do page.cysMoved[it.it] = { own = ReadPoints(it.it) } end
    for _ = 1, 6 do
        local moved = false
        for _, e in ipairs(all) do
            local it = e.it
            local l, t = it:GetLeft(), it:GetTop()
            if l and t then
                local dx, dy = e.wx - (l - pLeft), (pTop - t) - e.wy
                if math.abs(dx) > 0.3 or math.abs(dy) > 0.3 then
                    local pts = ReadPoints(it)
                    for _, p in ipairs(pts) do p[4], p[5] = (p[4] or 0) + dx, (p[5] or 0) + dy end
                    SetPoints(it, pts)
                    moved = true
                end
            end
        end
        if not moved then break end
    end
    for it, m in pairs(page.cysMoved) do m.set = ReadPoints(it) end
    page.contentHeight = y + 10
    return page.contentHeight
end

local function FitContent(page)
    if window and window.content and pageFrames[current] == page then
        window.content:SetHeight(max(window.scroll:GetHeight() or VIEW_H, page.contentHeight or 0))
    end
end
local function PageTitle(index) return TabName(index) end
local function ArrangePage(page)
    if not (page and page:IsShown()) then return end
    local title = current and pageFrames[current] == page and PageTitle(current) or nil
    if page.cysStack then -- combined pages: the parts one under the other
        local y = 0
        for k, sub in ipairs(page.cysStack) do
            sub:ClearAllPoints()
            sub:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
            sub:SetPoint("RIGHT", page, "RIGHT", 0, 0)
            sub:SetHeight(4000) -- (nothing on it may count as stretched to its bottom)
            local h = Arrange(sub, k == 1 and title or nil)
            sub:SetHeight(max(h, 10))
            sub.cysSign = PageSign(sub)
            y = y + h + 8
        end
        page.contentHeight = y
    else
        local y = Arrange(page, title)
        page.cysSign = PageSign(page)
        local body = page.cysBody -- a page with a second part that slides under the first (the Cooldown Manager's editor)
        if body then
            body:ClearAllPoints()
            body:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(y + 8))
            body:SetPoint("RIGHT", page, "RIGHT", 0, 0)
            body:SetHeight(4000)
            local h = Arrange(body)
            body:SetHeight(max(h, 10))
            body.cysSign = PageSign(body)
            page.contentHeight = y + 8 + h
        end
    end
    page.cysHeight = page.contentHeight
    FitContent(page)
end
-- a gold dot in the margin beside every setting line (or section title) that is new in this version (Spotlight.lua)
local function MarkNewLines(page)
    local def = page and current and pageFrames[current] == page and CUI.pages[current]
    if not (def and CUI.NewLines) then return end
    local set = CUI:NewLines(def.title)
    if not set and not page.cysDotted then return end
    page.cysDotted = true
    local function Look(fs)
        if not fs then return end
        local new = set and set[CUI.SettingLineKey(fs:GetText())] or false
        if new and not fs.cysDot then
            local d = NewDot(fs:GetParent())
            d:SetSize(5, 5)
            d:SetPoint("RIGHT", fs, "LEFT", -2, 0)
            d.isCard = true -- not a part of the page to be set out
            fs.cysDot = d
        end
        if fs.cysDot then fs.cysDot:SetShown(new and fs:IsShown()) end
    end
    local parts = {}
    for _, p in ipairs(page.cysStack or { page }) do
        parts[#parts + 1] = p
        if p.cysBody then parts[#parts + 1] = p.cysBody end
    end
    for _, p in ipairs(parts) do
        for _, c in ipairs({ p:GetChildren() }) do
            if c.isDropdown then Look(c.rowLabel)
            elseif c.isSwitch or c.isStepper or c.isCardTitle then Look(c.label) end
        end
        for _, r in ipairs({ p:GetRegions() }) do
            if r:GetObjectType() == "FontString" then Look(r) end
        end
    end
end
local function TryArrange(page)
    local ok, err = pcall(ArrangePage, page)
    if ok then ok, err = pcall(MarkNewLines, page) end
    if not ok then
        if page then page.cysFailed = true end -- say it once, then leave this page the way its own code set it out
        geterrorhandler()(err)
    end
end
CUI.RelayoutSettingsPage = function(page)
    if C_Timer then C_Timer.After(0, function() TryArrange(page) end) end
end
-- the open page: set it out again when its own code moved, added or hid something. Runs before the frame is drawn,
-- so a page that rebuilds its list (or an icon being dragged in an editor) never shows the rough version.
local function WatchPage()
    local page = current and pageFrames[current]
    if not page or page.cysOwnLayout or page.cysFailed then return end
    for _, p in ipairs(page.cysStack or { page }) do
        if p.cysSign and p.cysSign ~= PageSign(p) then TryArrange(page) return end
        if p.cysBody and p.cysBody.cysSign ~= PageSign(p.cysBody) then TryArrange(page) return end
    end
    -- a page that worked out its own height: ours counts
    if page.cysHeight and math.abs(window.content:GetHeight() - max(window.scroll:GetHeight(), page.cysHeight)) > 1 then
        page.contentHeight = page.cysHeight
        FitContent(page)
    end
end

local CreateTab -- defined after SelectPage (its click selects a page)
local function SelectPage(index)
    current = index
    for i, f in pairs(pageFrames) do f:Hide() end
    local page = EnsurePage(index)
    local def = CUI.pages[index]
    local g = tabGroup[index]
    for i, b in pairs(pageButtons) do
        local selected = (i == index) or (g ~= nil and g.pages[1] == i)
        b.accent:SetShown(selected)
        if selected then b.bg:Show(); if b.hover then b.hover:Hide() end else b.bg:Hide() end
        local c = selected and T.desc or (b.baseColor or SIDE_TEXT)
        b.label:SetTextColor(c[1], c[2], c[3])
        if selected and b.newTag then
            if CUI.MarkPageSeen then CUI:MarkPageSeen(def.title) end
            b.newTag:SetShown(AnyNew(i))
            RefreshHeadTags()
        end
    end
    for _, r in ipairs(window.results or {}) do r:Paint() end
    window.mark:Hide()
    -- the page's name, then its tabs (merged pages), then the page
    window.title:SetText(def.title == "General" and ("Welcome back, |cFFFFD100" .. (UnitName("player") or "friend") .. "|r")
        or g and g.name or LABELS[def.title] or def.title)
    local bar = window.tabBar
    local n = 0
    if g then
        local size, gap, total = 13, 22, 0
        for k, pi in ipairs(g.pages) do
            n = k
            local tb = bar.btns[k]
            if not tb then tb = CreateTab(bar); bar.btns[k] = tb end
            tb.index = pi
            tb.sel = (pi == index)
            tb:Paint()
            tb.newTag:SetShown(not tb.sel and CUI.IsNewPage and CUI:IsNewPage(CUI.pages[pi].title) or false)
            tb:Show()
        end
        for pass = 1, 2 do -- smaller and closer together when the names don't fit
            total = 0
            for k, pi in ipairs(g.pages) do
                local tb = bar.btns[k]
                tb.label:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "")
                tb.label:SetText(TabName(pi))
                tb:SetWidth(math.ceil(tb.label:GetStringWidth()) + 1)
                total = total + tb:GetWidth() + gap
            end
            if total - gap <= CONTENT_W then break end
            size, gap = 12, 14
        end
        for k = 1, n do
            bar.btns[k]:ClearAllPoints()
            if k == 1 then bar.btns[k]:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
            else bar.btns[k]:SetPoint("BOTTOMLEFT", bar.btns[k - 1], "BOTTOMRIGHT", gap, 0) end
        end
    end
    for k = n + 1, #bar.btns do bar.btns[k]:Hide() end
    bar:SetShown(g ~= nil)
    window.scroll:ClearAllPoints()
    window.scroll:SetPoint("TOPLEFT", window.sidebar, "TOPRIGHT", PAD - CARD_PAD, g and -(TITLE_H + TAB_H + 8) or -TITLE_H)
    window.scroll:SetPoint("BOTTOMRIGHT", window.footer, "TOPRIGHT", -(PAD_R - CARD_PAD), 0)
    page:Show()
    FitContent(page)
    window.scroll:SetVerticalScroll(0)
    if def.onShow then def.onShow(page) end
    UpdateFooter()
    TryArrange(page)
    CUI.RelayoutSettingsPage(page) -- once more after the text has been drawn
end

CreateTab = function(bar)
    local tb = CreateFrame("Button", nil, bar)
    tb:SetHeight(TAB_H)
    tb.under = W.Texture(tb, "ARTWORK", T.glow)
    tb.under:SetPoint("BOTTOMLEFT"); tb.under:SetPoint("BOTTOMRIGHT"); tb.under:SetHeight(2)
    tb.label = W.Text(tb, 13, SIDE_TEXT, "LEFT")
    tb.label:SetPoint("LEFT", 0, 1)
    tb.newTag = NewDot(tb)
    tb.newTag:SetPoint("LEFT", tb.label, "TOPRIGHT", 1, -2)
    function tb:Paint()
        local c = self.sel and T.accent or self.hot and T.desc or SIDE_TEXT
        self.label:SetTextColor(c[1], c[2], c[3])
        self.under:SetShown(self.sel)
    end
    tb:SetScript("OnEnter", function(s) s.hot = true; s:Paint() end)
    tb:SetScript("OnLeave", function(s) s.hot = false; s:Paint() end)
    tb:SetScript("OnClick", function(s)
        SelectPage(s.index)
        if window.searchText and window.ShowHit then window.ShowHit(s.index) end
    end)
    return tb
end

local function CreateWindow()
    CombinePages()
    BuildTabGroups()
    local f = CreateFrame("Frame", "CysUIConfigFrame", UIParent)
    window = f
    f.cysSettings = true -- text and buttons in here use the softer gold (W.InSettings)
    f:HookScript("OnHide", function() if CUI.MarkLinesSeen then CUI:MarkLinesSeen() end end)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints() -- solid: zone names showed through it
    W.Border(f, 1, T.border, "BORDER")

    -- header: crest, name, version, search, Layout mode, close
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    local hline = W.Texture(header, "BORDER", T.line)
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)

    local crest = header:CreateTexture(nil, "ARTWORK")
    crest:SetTexture("Interface\\AddOns\\CysUI\\Media\\CysLogo")
    crest:SetSize(36, 36)
    crest:SetPoint("LEFT", 11, 0)
    local title = W.Text(header, 18, T.accent)
    title:SetPoint("LEFT", crest, "RIGHT", 10, 0)
    title:SetText("Cys's UI")
    local sub = W.Text(header, 12, W.GREY)
    sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    sub:SetText(CUI:GetVersion("CysUI") .. (CUI.newerVersion and ("  |cFF6CB6FF" .. CUI.newerVersion .. " is out|r") or ""))

    local close = CreateFrame("Button", nil, header)
    close:SetSize(24, 24)
    close:SetPoint("RIGHT", -8, 0)
    close.hl = close:CreateTexture(nil, "BACKGROUND")
    close.hl:SetAllPoints()
    close.hl:SetColorTexture(1, 0.3, 0.3, 0.14)
    close.hl:Hide()
    close.text = W.Glyph(close, "close", 9, SIDE_TEXT, 1.5)
    close.text:SetPoint("CENTER", 0, 0)
    close:SetScript("OnEnter", function(s) s.hl:Show(); s.text:SetColor(1, 0.35, 0.35) end)
    close:SetScript("OnLeave", function(s) s.hl:Hide(); s.text:SetColor(SIDE_TEXT) end)
    close:SetScript("OnClick", function() CUI:HideWindow(f) end)

    -- always-visible way into layout mode; the settings come back when you press Done
    local layoutBtn = W.Button(header, 100, 26, "Layout mode")
    layoutBtn:SetPoint("RIGHT", close, "LEFT", -8, 0)
    layoutBtn:SetScript("OnClick", function() CUI:ToggleLayout() end)
    layoutBtn:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Layout mode", 1, 0.82, 0)
        GameTooltip:AddLine("Move and resize any Cys's UI frame. Press Done to come back here.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    layoutBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- footer: profile on the left, reload on the right
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    footer:SetHeight(FOOTER_H)
    local fline = W.Texture(footer, "BORDER", T.line)
    fline:SetPoint("TOPLEFT"); fline:SetPoint("TOPRIGHT"); fline:SetHeight(1)
    -- (the swap happens on the next reload, Profile.lua)
    if CUI.ProfileOptions then
        local plabel = W.Text(footer, 12, W.GREY)
        plabel:SetPoint("LEFT", 16, 0)
        plabel:SetText("Profile")
        local pdd = W.Dropdown(footer, 170, CUI.ProfileOptions, function() return CUI:NextProfile() end,
            function(v) CUI:SwitchProfile(v) end)
        pdd:SetHeight(26)
        pdd:SetPoint("LEFT", plabel, "RIGHT", 10, 0)
        pdd:HookScript("OnEnter", function(s)
            if s.label.IsTruncated and s.label:IsTruncated() then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine("Profile", 1, 0.82, 0)
            GameTooltip:AddLine("Pick a saved setup; it loads when you press Reload UI. Manage them on the Profiles page.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        pdd:HookScript("OnLeave", function() GameTooltip:Hide() end)
        f.profileDD = pdd
    end
    f.reload = W.Button(footer, 90, 26, "Reload UI")
    f.reload:SetPoint("RIGHT", -12, 0)
    f.reload:SetScript("OnClick", function() CysUICompat.Reload() end)
    CysUICompat.SecureReload(f.reload, f) -- WoW Forever: the click itself runs /reload
    f.hint = W.Text(footer, 12, T.accent, "RIGHT")
    f.hint:SetPoint("RIGHT", -114, 0)

    -- sidebar
    local sidebar = CreateFrame("Frame", nil, f)
    sidebar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    sidebar:SetPoint("BOTTOMLEFT", footer, "TOPLEFT", 0, 0)
    sidebar:SetWidth(SIDEBAR_W)
    W.Texture(sidebar, "BACKGROUND", T.sidebar):SetAllPoints()
    local sline = W.Texture(sidebar, "BORDER", T.line)
    sline:SetPoint("TOPRIGHT"); sline:SetPoint("BOTTOMRIGHT"); sline:SetWidth(1)

    -- The sidebar scrolls and groups pages under small headings. Pages not listed in GROUPS
    -- (new modules, other addons) land under "Other" automatically.
    local sideScroll = CreateFrame("ScrollFrame", nil, sidebar)
    sideScroll:SetPoint("TOPLEFT", 0, 0)
    sideScroll:SetPoint("BOTTOMRIGHT", -1, 28)
    sideScroll:EnableMouseWheel(true)
    local side = CreateFrame("Frame", nil, sideScroll)
    side:SetSize(SIDEBAR_W - 1, 100)
    sideScroll:SetScrollChild(side)
    sideScroll:SetScript("OnMouseWheel", function(s2, delta)
        s2:SetVerticalScroll(max(0, math.min(s2:GetVerticalScroll() - delta * 40, s2:GetVerticalScrollRange())))
    end)
    local sideThumb = W.Texture(sidebar, "ARTWORK", { 0.18, 0.2, 0.24 })
    sideThumb:SetWidth(3)
    local function PaintSideThumb()
        local range, h = sideScroll:GetVerticalScrollRange() or 0, sideScroll:GetHeight() or 0
        sideThumb:SetShown(range > 1 and h > 1)
        if range <= 1 or h <= 1 then return end
        local th = max(30, h * h / (h + range))
        sideThumb:SetHeight(th)
        sideThumb:ClearAllPoints()
        sideThumb:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -2, -(sideScroll:GetVerticalScroll() / range) * (h - th))
    end
    sideScroll:SetScript("OnVerticalScroll", PaintSideThumb)
    sideScroll:SetScript("OnScrollRangeChanged", PaintSideThumb)

    local byTitle, placed = {}, {}
    for i, page in ipairs(CUI.pages) do byTitle[page.title] = i end
    local function Collect(titles)
        local list = {}
        for _, title in ipairs(titles) do
            local i = byTitle[title]
            if i then
                placed[i] = true
                local g = tabGroup[i]
                if not g or g.pages[1] == i then list[#list + 1] = i end
            end
        end
        return list
    end
    -- pages under a heading are listed A to Z by the name shown in the sidebar
    local function SideName(i) local t = CUI.pages[i].title; return (LABELS[t] or t):lower() end
    local function AtoZ(list) table.sort(list, function(a, b) return SideName(a) < SideName(b) end); return list end
    local sections = {}
    for _, g in ipairs(GROUPS) do
        local list = Collect(g[2])
        if g[1] then AtoZ(list) end -- the top three (General, Modules, Conflicts) keep their order
        if #list > 0 then sections[#sections + 1] = { name = g[1], key = g[1], level = 1, pages = list } end
    end
    -- class section: General (tools that work for every class), then every class in its class color (yours first)
    -- with the pages tagged for it. Classes with nothing yet say so, so the section doubles as an overview.
    local _, myClass = UnitClass("player")
    local general = AtoZ(Collect(CLASS_GENERAL))
    local byClass = {}
    for i, page in ipairs(CUI.pages) do
        if page.class then
            byClass[page.class] = byClass[page.class] or {}
            table.insert(byClass[page.class], i)
            placed[i] = true
        end
    end
    sections[#sections + 1] = { name = "Class", key = "Class", level = 1, pages = {} }
    if #general > 0 then
        sections[#sections + 1] = { name = "General", key = "Class/General", level = 2, pages = general,
            color = { r = 0.92, g = 0.92, b = 0.92 } }
    end
    local ordered = {}
    for _, c in ipairs(CLASSES) do if c[1] == myClass then ordered[#ordered + 1] = c end end
    for _, c in ipairs(CLASSES) do if c[1] ~= myClass then ordered[#ordered + 1] = c end end
    for _, c in ipairs(ordered) do
        local list = byClass[c[1]] or {}
        AtoZ(list)
        sections[#sections + 1] = { name = c[2], key = "Class/" .. c[2], level = 2, pages = list,
            color = { r = c[3], g = c[4], b = c[5] }, empty = #list == 0 }
    end
    local other = {}
    for i in ipairs(CUI.pages) do if not placed[i] and not tabGroup[i] then other[#other + 1] = i end end
    AtoZ(other)
    if #other > 0 then sections[#sections + 1] = { name = "Other", key = "Other", level = 1, pages = other } end

    -- headings are buttons: click one to fold or unfold its pages (remembered in the saved settings)
    local function Folded()
        CysUIDB.sideFolded = CysUIDB.sideFolded or {}
        return CysUIDB.sideFolded
    end
    local entries = {}
    local Layout
    for _, section in ipairs(sections) do
        if section.name then
            local h = CreateFrame("Button", nil, side)
            h:SetHeight(24)
            h.level = section.level
            local c = section.color and { section.color.r, section.color.g, section.color.b } or (section.level == 1 and T.accent or T.text)
            h.label = W.Text(h, 12, c)
            h.label:SetPoint("LEFT", section.level == 1 and 16 or 24, 0)
            h.label:SetText(section.name .. (section.empty and "  |cFF6E7681soon|r" or ""))
            local tag = NewDot(h) -- in its own column, clear of the arrow
            tag:SetPoint("CENTER", h, "RIGHT", -33, 0)
            headTags[#headTags + 1] = { tag = tag, pages = section.pages }
            h.sign = W.Glyph(h, "down", 8, W.GREY, 1.5)
            h.sign:SetPoint("RIGHT", -14, 0)
            h.empty = section.empty
            h:SetScript("OnClick", function()
                if section.empty then return end
                local fold = Folded()
                fold[section.key] = not fold[section.key] or nil
                Layout()
            end)
            entries[#entries + 1] = { head = h, key = section.key, level = section.level }
        end
        for _, i in ipairs(section.pages) do
            local b = CreateFrame("Button", nil, side)
            b:SetHeight(24)
            b.bg = W.Texture(b, "BACKGROUND", T.selected)
            b.bg:SetAllPoints()
            b.bg:Hide()
            b.accent = W.Texture(b, "ARTWORK", T.glow)
            b.accent:SetPoint("TOPLEFT"); b.accent:SetPoint("BOTTOMLEFT"); b.accent:SetWidth(2)
            b.accent:Hide()
            b.baseColor = SIDE_TEXT
            if section.level == 2 and section.color then
                -- a page under a class: indented, with a bullet in the class color
                b.bullet = W.Text(b, 12, { section.color.r, section.color.g, section.color.b })
                b.bullet:SetPoint("LEFT", 24, 0)
                b.bullet:SetText("\226\128\162")
            end
            b.label = W.Text(b, 13, b.baseColor)
            b.label:SetPoint("LEFT", section.level == 2 and 36 or 16, 0)
            b.label:SetPoint("RIGHT", -38, 0)
            b.label:SetWordWrap(false)
            b.label:SetText(LABELS[CUI.pages[i].title] or CUI.pages[i].title)
            if AnyNew(i) then -- until the page is opened once (Spotlight.lua)
                b.newTag = NewDot(b)
                b.newTag:SetPoint("CENTER", b, "RIGHT", -33, 0)
            end
            b.hover = W.Texture(b, "BACKGROUND", T.hover, 1)
            b.hover:SetAllPoints()
            b.hover:Hide()
            b:SetScript("OnEnter", function(s) if current ~= i then s.hover:Show() end end)
            b:SetScript("OnLeave", function(s) s.hover:Hide() end)
            b:SetScript("OnClick", function() SelectPage(i) end)
            pageButtons[i] = b
            entries[#entries + 1] = { page = b, index = i, level = section.level, hasHead = section.name ~= nil }
        end
    end
    function Layout()
        local fold = Folded()
        local y = -8
        if f.searchHits then -- while searching: the result list takes the place of the page list
            for _, e in ipairs(entries) do (e.head or e.page):Hide() end
            return
        end
        local topFolded, subFolded = false, false
        for _, e in ipairs(entries) do
            if e.head then
                local h = e.head
                if e.level == 1 then
                    topFolded, subFolded = fold[e.key] and true or false, false
                    y = y - 6
                    h:ClearAllPoints()
                    h:SetPoint("TOPLEFT", 0, y); h:SetPoint("TOPRIGHT", 0, y)
                    h:Show()
                    y = y - 24
                else
                    subFolded = fold[e.key] and true or false
                    if topFolded then
                        h:Hide()
                    else
                        h:ClearAllPoints()
                        h:SetPoint("TOPLEFT", 0, y); h:SetPoint("TOPRIGHT", 0, y)
                        h:Show()
                        y = y - 24
                    end
                end
                h.sign:SetKind(h.empty and "none" or (fold[e.key] and "right" or "down"))
            else
                local hide = (e.level == 1 and e.hasHead and topFolded) or (e.level == 2 and (topFolded or subFolded))
                local b = e.page
                if hide then
                    b:Hide()
                else
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", 0, y); b:SetPoint("TOPRIGHT", 0, y)
                    b:Show()
                    y = y - 24
                end
            end
        end
        side:SetHeight(max(-y + 8, 100))
    end
    Layout()
    f.Layout = Layout

    -- Search: finds settings by their own text (and pages by name), so you don't need to know where one lives. The
    -- sidebar lists every page with a match and the first matching line on it; click one to jump to that line.
    -- Every page is built the first time you search.
    local index
    local function BuildIndex()
        index = {}
        for i, def in ipairs(CUI.pages) do
            local page = EnsurePage(i)
            local alias = ""
            for a in pairs(def.aliases or {}) do alias = alias .. " " .. a end
            local list = { { text = ((LABELS[def.title] or def.title) .. " " .. def.title .. " " .. (tabGroup[i] and tabGroup[i].name or "") .. alias):lower() } }
            local function Walk(fr, depth)
                if depth > 8 then return end
                local okR, regions = pcall(function() return { fr:GetRegions() } end)
                if okR then
                    for _, r in ipairs(regions) do
                        if r.GetObjectType and r:GetObjectType() == "FontString" then
                            local okT, t = pcall(r.GetText, r)
                            if okT and type(t) == "string" and t ~= "" then
                                local plain = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " ")
                                list[#list + 1] = { text = plain:lower(), show = plain, fs = r }
                            end
                        end
                    end
                end
                local okC, kids = pcall(function() return { fr:GetChildren() } end)
                if okC then for _, c in ipairs(kids) do Walk(c, depth + 1) end end
            end
            Walk(page, 0)
            index[i] = list
        end
    end

    -- does page i match, and the best line on it: a setting's own name before long explanations
    local function Matches(i, q)
        local name, best = false, nil
        for _, item in ipairs(index[i] or {}) do
            if item.text:find(q, 1, true) then
                if not item.fs then name = true
                elseif not best or (#item.text < 70 and #best.text >= 70) then best = item end
            end
        end
        return name or best ~= nil, best
    end

    -- jump to the matching line and put a frame around its row until you search or go somewhere else
    local function ShowHit(i)
        local q = f.searchText
        if not q then return end
        local _, item = Matches(i, q)
        local page = pageFrames[i]
        if not (item and page) then return end
        C_Timer.After(0, function()
            if current ~= i or f.searchText ~= q then return end
            TryArrange(page)
            local row, up = item.fs, item.fs:GetParent()
            while up and up ~= page and not up.cysSubPage and up ~= f do row, up = up, up:GetParent() end
            if not row:IsVisible() then return end
            local pt, rt, rb = page:GetTop(), row:GetTop(), row:GetBottom()
            if not (pt and rt and rb) then return end
            local block = rt - rb > 60 -- a whole block of text: to the line itself, with no frame around it
            local top = block and item.fs:GetTop() or rt
            f.scroll:SetVerticalScroll(max(0, math.min(f.scroll:GetVerticalScrollRange() or 0, pt - top - 60)))
            if block then return end
            local mid = pt - (rt + rb) / 2
            local h = max(ROW_H, rt - rb + 8)
            f.mark:Place(page, mid - h / 2, mid + h / 2)
        end)
    end
    f.ShowHit = ShowHit

    local box = CreateFrame("EditBox", nil, header)
    box:SetSize(200, 26)
    box:SetPoint("RIGHT", layoutBtn, "LEFT", -10, 0)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    box:SetTextColor(T.text[1], T.text[2], T.text[3])
    box:SetTextInsets(9, 22, 0, 0)
    box:SetMaxLetters(40)
    W.Texture(box, "BACKGROUND", T.field or T.bg):SetAllPoints()
    box.edges = W.Border(box, 1, T.line, "BORDER")
    local hint = W.Text(box, 12, W.GREY)
    hint:SetPoint("LEFT", 9, 0)
    hint:SetText("Search settings")
    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(18, 18)
    clear:SetPoint("RIGHT", -3, 0)
    clear.text = W.Glyph(clear, "close", 7, W.GREY, 1.5)
    clear.text:SetPoint("CENTER")
    clear:SetScript("OnEnter", function(s) s.text:SetColor(T.desc) end)
    clear:SetScript("OnLeave", function(s) s.text:SetColor(W.GREY) end)
    clear:Hide()

    -- the result list (in place of the page list)
    f.results = {}
    local found = W.Text(side, 12, W.GREY)
    found:SetPoint("TOPLEFT", 16, -14)
    found:Hide()
    local function ResultRow(k)
        local b = f.results[k]
        if b then return b end
        b = CreateFrame("Button", nil, side)
        b:SetSize(SIDEBAR_W - 1, 42)
        b:SetPoint("TOPLEFT", 0, -36 - (k - 1) * 42)
        b.bg = W.Texture(b, "BACKGROUND", T.selected)
        b.bg:SetAllPoints()
        b.accent = W.Texture(b, "ARTWORK", T.glow)
        b.accent:SetPoint("TOPLEFT"); b.accent:SetPoint("BOTTOMLEFT"); b.accent:SetWidth(2)
        b.hover = W.Texture(b, "BACKGROUND", T.hover, 1)
        b.hover:SetAllPoints()
        b.hover:Hide()
        local function Line(size, color, y)
            local fs = W.Text(b, size, color)
            fs:SetPoint("TOPLEFT", 16, y)
            fs:SetPoint("RIGHT", -10, 0)
            fs:SetWordWrap(false)
            return fs
        end
        b.label, b.hit = Line(13, SIDE_TEXT, -5), Line(11, W.GREY, -23)
        function b:Paint()
            local sel = self.index == current
            self.bg:SetShown(sel)
            self.accent:SetShown(sel)
            local c = sel and T.desc or SIDE_TEXT
            self.label:SetTextColor(c[1], c[2], c[3])
        end
        b:SetScript("OnEnter", function(s) if s.index ~= current then s.hover:Show() end end)
        b:SetScript("OnLeave", function(s) s.hover:Hide() end)
        b:SetScript("OnClick", function(s) s.hover:Hide(); SelectPage(s.index); ShowHit(s.index) end)
        f.results[k] = b
        return b
    end

    local function Run()
        local q = strtrim(box:GetText() or ""):lower()
        hint:SetShown(q == "" and not box:HasFocus())
        clear:SetShown(q ~= "")
        if #q < 2 then
            f.searchHits, f.searchText = nil, nil
            found:Hide()
            f.mark:Hide()
            for _, r in ipairs(f.results) do r:Hide() end
            Layout()
            PaintSideThumb()
            return
        end
        if f.searchText == q then return end
        if not index then BuildIndex() end
        local hits, list = {}, {}
        local function Scan(term)
            for i in ipairs(CUI.pages) do
                if pageButtons[i] or tabGroup[i] then
                    local ok, item = Matches(i, term)
                    if ok then
                        hits[i] = true
                        list[#list + 1] = { i = i, item = item, name = index[i][1].text:find(term, 1, true) and 1 or 2, title = TabName(i) }
                    end
                end
            end
        end
        Scan(q)
        -- nothing found: forgive a longer word ("percentage" finds "percent") by trimming up to 4 letters
        local cut = 0
        while #list == 0 and cut < 4 and #q - cut - 1 >= 4 do
            cut = cut + 1
            Scan(q:sub(1, #q - cut))
        end
        local term = q:sub(1, #q - cut)
        if #list == 0 then term = q end
        -- pages with that name first, then A to Z
        table.sort(list, function(a, b)
            if a.name ~= b.name then return a.name < b.name end
            if a.title ~= b.title then return a.title < b.title end
            return a.i < b.i
        end)
        f.searchHits, f.searchText = hits, term
        Layout() -- hides the page list
        found:SetText(#list == 0 and "Nothing matches." or (#list == 1 and "1 page" or (#list .. " pages")))
        found:Show()
        for k, e in ipairs(list) do
            local r = ResultRow(k)
            r.index = e.i
            r.label:SetText(LABELS[e.title] and not tabGroup[e.i] and LABELS[e.title] or e.title)
            local line = e.item and e.item.show or ""
            local a, b = line:lower():find(term, 1, true)
            if a then
                local from = a > 22 and (line:find(" ", a - 16, true) or a - 1) + 1 or 1 -- long line: start near the match
                if from > a then from = a end
                line = (from > 1 and "..." or "") .. line:sub(from, a - 1) .. "|cFFE8B54A" .. line:sub(a, b) .. "|r" .. line:sub(b + 1)
            end
            r.hit:SetText(line)
            r:Show()
        end
        for k = #list + 1, #f.results do f.results[k]:Hide() end
        side:SetHeight(max(36 + #list * 42 + 8, 100))
        sideScroll:SetVerticalScroll(0)
        PaintSideThumb()
        -- open the first hit unless the page you're on already matches
        f.mark:Hide()
        if #list > 0 then
            if not (current and hits[current]) then SelectPage(list[1].i) end
            for _, r in ipairs(f.results) do r:Paint() end
            f.mark:Hide()
            ShowHit(current)
        end
    end
    box:SetScript("OnTextChanged", Run)
    box:SetScript("OnEditFocusGained", function() hint:Hide(); W.SetBorder(box.edges, T.glow) end)
    box:SetScript("OnEditFocusLost", function() W.SetBorder(box.edges, T.line); Run() end)
    box:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    clear:SetScript("OnClick", function() box:SetText(""); box:ClearFocus() end)
    f.searchBox = box

    -- Collapse all / Expand all, under the list
    local foldBar = CreateFrame("Frame", nil, sidebar)
    foldBar:SetPoint("BOTTOMLEFT", 0, 0)
    foldBar:SetPoint("BOTTOMRIGHT", -1, 0)
    foldBar:SetHeight(28)
    W.Texture(foldBar, "BACKGROUND", T.sidebar):SetAllPoints()
    local foldLine = W.Texture(foldBar, "BORDER", T.line)
    foldLine:SetPoint("TOPLEFT"); foldLine:SetPoint("TOPRIGHT"); foldLine:SetHeight(1)
    local function FoldLink(text, fn)
        local b = CreateFrame("Button", nil, foldBar)
        b:SetHeight(26)
        b.label = W.Text(b, 11, W.GREY)
        b.label:SetPoint("LEFT", 0, 0)
        b.label:SetText(text)
        b:SetWidth(math.ceil(b.label:GetStringWidth()) + 2)
        b:SetScript("OnEnter", function(s) s.label:SetTextColor(T.desc[1], T.desc[2], T.desc[3]) end)
        b:SetScript("OnLeave", function(s) s.label:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3]) end)
        b:SetScript("OnClick", fn)
        return b
    end
    local collapseAll = FoldLink("Collapse all", function()
        local fold = Folded()
        for _, e in ipairs(entries) do
            if e.head and not e.head.empty then fold[e.key] = true end
        end
        Layout()
        sideScroll:SetVerticalScroll(0) -- the list is short now: back to the top, or it stays scrolled past its end
        PaintSideThumb()
    end)
    collapseAll:SetPoint("LEFT", 16, 0)
    local expandAll = FoldLink("Expand all", function()
        wipe(Folded())
        Layout()
        PaintSideThumb()
    end)
    expandAll:SetPoint("LEFT", collapseAll, "RIGHT", 14, 0)

    -- content
    -- pages scroll (mouse wheel) when they're taller than the window, so adding modules never overflows it
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", PAD - CARD_PAD, -TITLE_H)
    scroll:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -(PAD_R - CARD_PAD), 0)
    scroll:EnableMouseWheel(true)
    f.scroll = scroll
    f.sidebar, f.footer = sidebar, footer
    f.title = W.Text(f, 20, T.desc) -- the page's name (set by SelectPage)
    f.title:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", PAD, -15)
    f.title:SetWidth(CONTENT_W)
    f.title:SetWordWrap(false)
    local tabBar = CreateFrame("Frame", nil, f)
    tabBar:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", PAD, -TITLE_H + 6)
    tabBar:SetSize(CONTENT_W, TAB_H)
    local tline = W.Texture(tabBar, "BORDER", T.line)
    tline:SetPoint("BOTTOMLEFT"); tline:SetPoint("BOTTOMRIGHT"); tline:SetHeight(1)
    tabBar.btns = {}
    tabBar:Hide()
    f.tabBar = tabBar
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(CONTENT_W + CARD_PAD * 2, VIEW_H)
    scroll:SetScrollChild(f.content)

    local thumb = W.Texture(f, "ARTWORK", { 0.42, 0.45, 0.5 })
    thumb:Hide()
    local function UpdateThumb()
        local range = scroll:GetVerticalScrollRange()
        if not range or range <= 0 then
            thumb:Hide()
            if f.scrollGrab and not f.scrollGrab.dragging then f.scrollGrab:Hide() end
            return
        end
        local viewH = scroll:GetHeight()
        local thumbH = max(24, viewH * viewH / (viewH + range))
        local y = (scroll:GetVerticalScroll() / range) * (viewH - thumbH)
        thumb:ClearAllPoints()
        thumb:SetSize(f.scrollGrab and (f.scrollGrab.hot and 5 or 3) or 3, thumbH)
        thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 14, -y)
        thumb:Show()
        if f.scrollGrab then f.scrollGrab:Show() end
    end

    -- the scroll bar can be dragged: grab the thumb, or click anywhere along its track to jump there
    local grab = CreateFrame("Frame", nil, f)
    grab:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 1, 0)
    grab:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 1, 0)
    grab:SetWidth(PAD_R - CARD_PAD - 2)
    grab:SetFrameLevel(scroll:GetFrameLevel() + 5)
    grab:EnableMouse(true)
    grab:Hide()
    f.scrollGrab = grab
    local function ThumbHeight(range)
        local viewH = scroll:GetHeight()
        return max(24, viewH * viewH / (viewH + range)), viewH
    end
    local function DragTo()
        local range = scroll:GetVerticalScrollRange()
        local top = scroll:GetTop()
        if not (range and range > 0 and top) then return end
        local thumbH, viewH = ThumbHeight(range)
        local _, cy = GetCursorPosition()
        cy = cy / scroll:GetEffectiveScale()
        local frac = (top - cy - (grab.offset or thumbH / 2)) / max(1, viewH - thumbH)
        scroll:SetVerticalScroll(max(0, math.min(1, frac)) * range)
    end
    local function Paint()
        thumb:SetAlpha((grab.hot or grab.dragging) and 0.95 or 0.5)
        UpdateThumb()
    end
    grab:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local range = scroll:GetVerticalScrollRange()
        local top = scroll:GetTop()
        if not (range and range > 0 and top) then return end
        local thumbH, viewH = ThumbHeight(range)
        local _, cy = GetCursorPosition()
        cy = cy / scroll:GetEffectiveScale()
        local off = top - (scroll:GetVerticalScroll() / range) * (viewH - thumbH) - cy
        self.offset = (off >= 0 and off <= thumbH) and off or thumbH / 2 -- on the thumb: keep the grip point
        self.dragging = true
        self:SetScript("OnUpdate", DragTo)
        DragTo()
        Paint()
    end)
    local function Drop(self)
        self.dragging = nil
        self:SetScript("OnUpdate", nil)
        Paint()
    end
    grab:SetScript("OnMouseUp", Drop)
    grab:SetScript("OnHide", function(self) self.hot = nil; Drop(self) end)
    grab:SetScript("OnEnter", function(self) self.hot = true; Paint() end)
    grab:SetScript("OnLeave", function(self) self.hot = nil; Paint() end)
    grab:SetScript("OnMouseWheel", function(_, delta)
        scroll:SetVerticalScroll(max(0, math.min(scroll:GetVerticalScroll() - delta * 40, scroll:GetVerticalScrollRange())))
    end)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        s:SetVerticalScroll(max(0, math.min(s:GetVerticalScroll() - delta * 40, s:GetVerticalScrollRange())))
    end)
    scroll:SetScript("OnVerticalScroll", UpdateThumb)
    scroll:SetScript("OnScrollRangeChanged", UpdateThumb)

    -- the frame around a setting found by the search (drawn on its page, behind the row)
    do
        local m = { tex = {} }
        for k = 1, 5 do
            local t = f:CreateTexture(nil, "BACKGROUND", nil, k == 1 and -4 or -3)
            local c = k == 1 and T.selected or T.tint
            t:SetColorTexture(c[1], c[2], c[3], 1)
            t.isCard = true
            m.tex[k] = t
            if k > 1 then W.TrackTint(t) end
        end
        function m:Hide() for _, t in ipairs(self.tex) do t:Hide() end end
        function m:Place(page, top, bottom)
            local bg, a, b, c, d = unpack(self.tex)
            for _, t in ipairs(self.tex) do t:SetParent(page); t:ClearAllPoints(); t:Show() end
            bg:SetPoint("TOPLEFT", page, "TOPLEFT", -7, -top)
            bg:SetPoint("BOTTOMRIGHT", page, "TOPLEFT", CONTENT_W + 7, -bottom)
            a:SetPoint("TOPLEFT", bg); a:SetPoint("TOPRIGHT", bg); a:SetHeight(1)
            b:SetPoint("BOTTOMLEFT", bg); b:SetPoint("BOTTOMRIGHT", bg); b:SetHeight(1)
            c:SetPoint("TOPLEFT", bg); c:SetPoint("BOTTOMLEFT", bg); c:SetWidth(1)
            d:SetPoint("TOPRIGHT", bg); d:SetPoint("BOTTOMRIGHT", bg); d:SetWidth(1)
        end
        m:Hide()
        f.mark = m
    end

    -- CysUI Home shows this window as its Settings tab: it hides the header, and its own search box types in ours
    f.cysHide = { header }
    function f.Search(text) box:SetText(text); Run() end

    f:SetScript("OnShow", function()
        UpdateFooter()
        local page = current and pageFrames[current]
        if page then CUI.RelayoutSettingsPage(page) end
    end)
    f:SetScript("OnUpdate", WatchPage)
    tinsert(UISpecialFrames, "CysUIConfigFrame")
    CUI:ManageWindow(f, "center", 0) -- opens beside Blizzard's windows instead of on top of them

    RefreshHeadTags()
    SelectPage(1)
end

-- /cui: CysUI Home, or this window on its own while the CysUI Home module is off
function CUI:ToggleConfig()
    if CUI.Home and CUI.Home.Active() then CUI.Home.Toggle() return end
    if not window then CreateWindow() end
    CUI:ToggleWindow(window)
end

function CUI:SettingsWindow()
    if not window then CreateWindow() end
    return window
end
function CUI:SearchSettings(text) if window then window.Search(text) end end

-- Open straight to a page by title, e.g. CysUI:OpenConfig("Vendor"). No title: CysUI Home itself.
function CUI:OpenConfig(pageTitle)
    if CUI.Home and CUI.Home.Active() then
        if pageTitle then CUI.Home.Settings(pageTitle) else CUI.Home.Open() end
        return
    end
    CUI:ShowWindow(CUI:SettingsWindow())
    CUI:ShowSettingsPage(pageTitle)
end

function CUI:ShowSettingsPage(pageTitle)
    if not window then CreateWindow() end
    for i, page in ipairs(CUI.pages) do
        if page.title == pageTitle or (page.aliases and page.aliases[pageTitle]) then SelectPage(i) return end
    end
    for key, title in pairs(CUI.LEVELING) do -- put away on this level 60 character: the Modules page says so
        if title == pageTitle and CUI.modules[key] and CUI.modules[key].resting then CUI:ShowSettingsPage("Modules") return end
    end
end

--------------------------------------------------------------------------------
-- An entry under Options > AddOns with a button that opens the /cui window. (WoW Forever only shows the
-- Game / AddOns tabs once some addon has a page there, so without this they were missing.)
--------------------------------------------------------------------------------
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
        local panel = CreateFrame("Frame")
        panel:Hide()
        local title = W.Text(panel, 16, T.accent)
        title:SetPoint("TOPLEFT", 16, -16)
        title:SetText("Cys's UI")
        local desc = W.Text(panel, 12, T.text)
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
        desc:SetWidth(520)
        desc:SetJustifyH("LEFT")
        desc:SetText("All of Cys's UI's settings live in its own window. Type /cui settings any time, or press the button below.")
        local open = W.Button(panel, 220, 26, "Open Cys's UI settings")
        open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -16)
        open:SetScript("OnClick", function()
            CUI:OpenConfig("General")
            if window and not window.cysInHome then window:Raise() end
        end)
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Cys's UI")
        if ok and category then pcall(Settings.RegisterAddOnCategory, category) end
    end)
end

--------------------------------------------------------------------------------
-- A "Cys's UI" button in the Esc menu (like ElvUI / EllesmereUI), between Shop and AddOns in its own section.
-- WoW Forever (new-style menu): added through the menu's own AddButton each time it builds its buttons, slotted in
-- by layout order. (Fallback for an old-style menu: our button takes the AddOns button's spot.)
-- The Esc menu skin restyles it with the other buttons. Switch: General page.
--------------------------------------------------------------------------------
do
    local function MenuLabel()
        local c = (CUI.W and CUI.W.T and CUI.W.T.brand) or { 0.85, 0.64, 0.13 }
        return string.format("|cff%02x%02x%02xCys's|r UI", c[1] * 255, c[2] * 255, c[3] * 255)
    end
    local function OpenFromMenu()
        -- a plain Hide: HideUIPanel from addon code taints Blizzard's window manager (on WoW Forever the map's
        -- quest pins then get blocked the next time it opens)
        -- (only reached in combat, or with no Menu micro button: the secure button above handles the rest)
        if not _G.MainMenuMicroButton and GameMenuFrame and GameMenuFrame:IsShown() then GameMenuFrame:Hide() end
        CUI:OpenConfig()
    end
    local done
    local function Setup()
        local gm = GameMenuFrame
        if done or not gm or (CysUIDB and CysUIDB.menuButton == false) then return end
        done = true
        if gm.InitButtons and gm.buttonPool then
            -- WoW Forever: our button sits just under the menu, outside it. It used to be slotted into the menu's own
            -- buttons (AddButton + layout order) from a hook on InitButtons, which ran addon code inside the menu's
            -- build every time Esc opened it and changed Blizzard's buttons. That tainted the game's window manager,
            -- and the world map's quest pins were then blocked (SetPassThroughButtons) the next time M opened it.
            -- Now nothing of the menu's is touched: hooks only read it and move our own button.
            local btn = W.Button(UIParent, 180, 28, MenuLabel())
            btn.cysOwn = true
            btn:SetFrameStrata("DIALOG")
            btn:Hide()
            btn:SetScript("OnClick", OpenFromMenu)
            -- Closing the menu from our code (even a plain Hide) still ran its OnHide as CysUI and tainted the
            -- window manager (the map's quest pins then got blocked). Out of combat a secure button lies over
            -- ours and clicks Blizzard's own (hidden) Menu micro button, which closes the menu the game's way;
            -- then our settings open. In combat it can't be placed: ours opens the settings, the menu stays.
            local sec
            local micro = _G.MainMenuMicroButton
            if micro then
                sec = CreateFrame("Button", "CysUIGameMenuSecure", UIParent, "SecureActionButtonTemplate")
                sec:RegisterForClicks("AnyUp")
                sec:SetAttribute("useOnKeyDown", false)
                sec:SetAttribute("type", "click")
                sec:SetAttribute("clickbutton", micro)
                sec:SetFrameStrata("DIALOG")
                sec:Hide()
                sec:SetScript("PostClick", function() CUI:OpenConfig() end)
                sec:SetScript("OnEnter", function() local f = btn:GetScript("OnEnter"); if f then f(btn) end end)
                sec:SetScript("OnLeave", function() local f = btn:GetScript("OnLeave"); if f then f(btn) end end)
            end
            -- The secure button is placed on UIParent by numbers, never anchored to ours: anchoring it made our
            -- own button protected in combat (Show, Hide and SetWidth blocked when Esc was pressed in a fight).
            local secX, secY, secW, secH
            local function PlaceSecure()
                if not sec or InCombatLockdown() then return end
                local x, y, w, h = btn:GetLeft(), btn:GetBottom(), btn:GetWidth(), btn:GetHeight()
                if not btn:IsShown() or not (x and y and w and h) then
                    sec:Hide()
                    return
                end
                if sec:IsShown() and x == secX and y == secY and w == secW and h == secH then return end
                secX, secY, secW, secH = x, y, w, h
                sec:ClearAllPoints()
                sec:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
                sec:SetSize(w, h)
                sec:SetFrameLevel(btn:GetFrameLevel() + 2)
                sec:Show()
            end
            local function Place()
                local w, h
                for b in gm.buttonPool:EnumerateActive() do
                    if b:IsShown() then w, h = b:GetWidth(), b:GetHeight(); break end
                end
                if w and w > 0 then btn:SetWidth(w) end
                if h and h > 0 then btn:SetHeight(h) end
                btn:SetFrameLevel(gm:GetFrameLevel() + 10)
                btn:ClearAllPoints()
                btn:SetPoint("TOP", gm, "BOTTOM", 0, -6)
                btn:SetLabel(MenuLabel())
                btn:Show()
                PlaceSecure()
            end
            if sec then
                -- the menu can settle a frame later: follow it (only runs while the menu is open)
                btn:HookScript("OnUpdate", PlaceSecure)
                -- a fight starting with the menu open: step away while that is still allowed, or an invisible
                -- button would stay on the screen until the fight ends
                local ev = CreateFrame("Frame")
                ev:RegisterEvent("PLAYER_REGEN_DISABLED")
                ev:RegisterEvent("PLAYER_REGEN_ENABLED")
                ev:SetScript("OnEvent", function(_, event)
                    if event == "PLAYER_REGEN_ENABLED" then PlaceSecure() elseif not InCombatLockdown() then sec:Hide() end
                end)
            end
            gm:HookScript("OnShow", function() pcall(Place) end)
            gm:HookScript("OnHide", function()
                btn:Hide()
                if sec and not InCombatLockdown() then sec:Hide() end
            end)
            if gm:IsShown() then pcall(Place) end
        elseif _G.GameMenuButtonAddons then
            local addons = GameMenuButtonAddons
            local btn = CreateFrame("Button", "CysUIGameMenuButton", gm, "GameMenuButtonTemplate")
            btn:SetText(MenuLabel())
            btn:SetScript("OnClick", OpenFromMenu)
            local p, rel, rp, x, y = addons:GetPoint(1)
            if p then btn:SetPoint(p, rel, rp, x, y) end
            addons:ClearAllPoints()
            addons:SetPoint("TOP", btn, "BOTTOM", 0, -16)
            local extra = (btn:GetHeight() or 21) + 16
            if GameMenuFrame_UpdateVisibleButtons then
                -- Blizzard sets the menu height here every time it opens: add our row on top of it
                hooksecurefunc("GameMenuFrame_UpdateVisibleButtons", function() gm:SetHeight(gm:GetHeight() + extra) end)
            else
                local base
                gm:HookScript("OnShow", function(self)
                    base = base or self:GetHeight()
                    self:SetHeight(base + extra)
                end)
            end
        end
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:SetScript("OnEvent", function() pcall(Setup) end)
end
