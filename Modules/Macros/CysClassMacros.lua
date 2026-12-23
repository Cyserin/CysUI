--------------------------------------------------------------------------------
-- Cys's UI - Class Macros
--
-- Your character-specific macros, shared with every character of the same class on your account. Make a macro
-- on one Paladin and your other Paladins get it too. (The game's General macros are already shared by every
-- character; this is for the Character tab.)
--
-- Saved in CysUIDB.macros.classes[CLASS][name] = { icon, body, from, t }. A macro is matched by its name.
-- Only macros you change on a character are saved from it, so an older copy on an alt never overwrites the
-- newer one in the class list. Delete or rename a macro here and the old one leaves the class list, so it is
-- not offered again; your other characters keep theirs. General macros whose name starts with a class ("War Charge", "Pally Heal")
-- join that class's list too. Macros are never deleted from a character by this file.
--
-- Macros that Cys's UI writes itself (Consumables, Totems) are never shared: their text follows the bags and
-- the totem picks of each character, so every character makes its own and two copies never match.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "classmacros", name = "Class Macros",
    desc = "Shares your character macros with every character of the same class: make a macro on one and your other characters of that class get it too.",
    open = function() CysUI:OpenConfig("Class Macros") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local min = math.min

CysUIDB.macros = CysUIDB.macros or {}
local db = CysUIDB.macros
db.classes = db.classes or {}
if db.mode == nil then db.mode = "ask" end -- "sync", "ask" or "manual"

-- names from CysConsumables.lua (KINDS) and CysTotems.lua (MACRO_NAMES, MACRO_DROPALL): keep in step
local OWN = {
    ["Cys Food"] = true, ["Cys Drink"] = true, ["Cys HP Potion"] = true, ["Cys MP Potion"] = true,
    ["Cys Bandage"] = true, ["Cys Healthstone"] = true,
    ["CT_Earth"] = true, ["CT_Fire"] = true, ["CT_Water"] = true, ["CT_Air"] = true, ["CT_DropAll"] = true,
}
-- they used to be shared: take them off every class list (the macros on your characters stay)
for _, set in pairs(db.classes) do
    for name in pairs(OWN) do set[name] = nil end
end

local _, CLASS = UnitClass("player")
local className = UnitClass("player")
db.classes[CLASS] = db.classes[CLASS] or {}
local function Set() return db.classes[CLASS] end

local ACCOUNT = MAX_ACCOUNT_MACROS or 120
local PERCHAR = MAX_CHARACTER_MACROS or 18
local QUESTION = 134400 -- INV_Misc_QuestionMark
local MAX_NAME, MAX_BODY = 16, 255
if db.removeGeneral == nil then db.removeGeneral = false end
db.generalSeen = db.generalSeen or {} -- [General macro name] = Sig, so an edit to a General class macro is picked up

local function CharDB()
    CysUICharDB = CysUICharDB or {}
    CysUICharDB.macroSeen = CysUICharDB.macroSeen or {}
    CysUICharDB.macroSkip = CysUICharDB.macroSkip or {} -- [name] = Sig of the version you said "Not now" to
    CysUICharDB.macroWhy = CysUICharDB.macroWhy or {}   -- [name] = why the last add / update didn't take
    return CysUICharDB
end
local function Seen() return CharDB().macroSeen end

-- General macros named after a class ("War Charge", "pally heal") belong to that class's list
local PREFIX = {
    WARRIOR = { "warrior", "warr", "war" }, PALADIN = { "paladin", "pala", "pally" }, HUNTER = { "hunter", "hunt" },
    ROGUE = { "rogue" }, PRIEST = { "priest" }, SHAMAN = { "shaman", "sham" }, MAGE = { "mage" },
    WARLOCK = { "warlock", "lock" }, DRUID = { "druid" },
}
for token, list in pairs(PREFIX) do
    local loc = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]
    if loc then list[#list + 1] = loc:lower() end
end
local function ClassOfName(name)
    local lower = (name or ""):lower()
    for token, list in pairs(PREFIX) do
        for _, p in ipairs(list) do
            if lower:sub(1, #p + 1) == p .. " " then return token end
        end
    end
end

-- How two copies of a macro are compared. The text is tidied first (line endings, trailing spaces and blank
-- lines) so tiny differences the game adds don't count. The icon only counts when it is a fixed icon: a macro
-- with #show, or with the question-mark icon, shows the spell's icon instead (and that changes with stance,
-- modifiers...), so the game reports a different icon than the saved one. Those used to nag on every login.
local function Tidy(body)
    body = (body or ""):gsub("\r\n?", "\n"):gsub("[ \t]+\n", "\n"):gsub("%s+$", "")
    return body
end
local function HasShow(body)
    local lower = (body or ""):lower()
    return lower:find("^#show") or lower:find("\n#show")
end
local SpellTex = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
local ItemInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local function IsQuestion(icon)
    return icon == QUESTION or (type(icon) == "string" and icon:lower():find("questionmark") ~= nil)
end
-- does this macro show the icon of what it casts (question-mark icon) rather than a fixed one?
local function Dynamic(index, icon)
    if IsQuestion(icon) then return true end
    local ok, dyn = pcall(function()
        local sid = GetMacroSpell and GetMacroSpell(index)
        if sid and SpellTex and SpellTex(sid) == icon then return true end
        local _, link = GetMacroItem and GetMacroItem(index)
        if link and ItemInstant and select(5, ItemInstant(link)) == icon then return true end
        return false
    end)
    return ok and dyn
end
local function NoIcon(m) return m.dyn or HasShow(m.body) end
local function Sig(m) return Tidy(m.body) .. (NoIcon(m) and "" or ("\1" .. tostring(m.icon or ""))) end
local function Same(m, s)
    if Tidy(m.body) ~= Tidy(s.body) then return false end
    if NoIcon(m) or NoIcon(s) then return true end
    return tostring(m.icon or "") == tostring(s.icon or "")
end
local function Entry(m, from)
    -- a macro that shows its spell's icon is saved with the question mark, so it does the same on your alts
    return { icon = m.dyn and QUESTION or m.icon, shown = m.icon, dyn = m.dyn or nil, body = m.body, from = from, t = time() }
end

-- macros: name -> { index, icon, body, dyn }. Character tab (default) or General tab.
local function Read(general)
    local out, count = {}, 0
    local numAcc, numChar = GetNumMacros()
    local first, n = general and 0 or ACCOUNT, general and numAcc or numChar
    for i = 1, n or 0 do
        local idx = first + i
        local name, icon, body = GetMacroInfo(idx)
        if name and not OWN[name] and not out[name] then out[name] = { index = idx, icon = icon, body = body or "", dyn = Dynamic(idx, icon) } end
        count = count + 1
    end
    return out, count
end
local function Mine() return Read(false) end
local function General() return (Read(true)) end

local listeners = {}
local function Changed() for _, fn in ipairs(listeners) do pcall(fn) end end

-- remember what this character has now, so the next change can tell what you edited here
local function Remember()
    local seen = Seen()
    wipe(seen)
    for name, m in pairs(Mine()) do seen[name] = Sig(m) end
end

-- General macros named after a class join that class's list (marked "from General")
local function ImportGeneral()
    local n = 0
    for name, g in pairs(General()) do
        local token = ClassOfName(name)
        if token then
            db.classes[token] = db.classes[token] or {}
            local set, s, sig = db.classes[token], db.classes[token][name], Sig(g)
            local edited = db.generalSeen[name] ~= nil and db.generalSeen[name] ~= sig
            if not s or (edited and not Same(g, s)) then
                set[name] = Entry(g, "General")
                set[name].general = true
                n = n + 1
            end
            db.generalSeen[name] = sig
        end
    end
    return n
end

-- save into the class list: all = every macro here, otherwise only the ones you changed since last seen
local function Save(all)
    local set, seen, n = Set(), Seen(), 0
    local me = UnitName("player")
    for name, m in pairs(Mine()) do
        local s = set[name]
        if (all or seen[name] ~= Sig(m)) and not (s and Same(m, s)) then
            set[name] = Entry(m, me)
            n = n + 1
        end
    end
    n = n + ImportGeneral()
    Remember()
    if n > 0 then Changed() end
    return n
end

-- a class macro is "here" when this character has it, or the same one sits in General (unless General copies
-- are being moved out)
local function Here(name, s, mine, general)
    local m = mine[name]
    if m and Same(m, s) then return true end
    if not m and not db.removeGeneral and general[name] and Same(general[name], s) then return true end
    return false
end

-- class macros that are missing here or different
local function Pending()
    local mine, general, out = Mine(), General(), {}
    for name, s in pairs(Set()) do
        if not Here(name, s, mine, general) then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

local busy, waiting = false, false
local ready = false -- set after the login check, so saving never runs before the class list is applied

-- with the switch on: delete General copies of this class's macros once this character has the same one
local function CleanGeneral()
    if not db.removeGeneral or InCombatLockdown() then return 0 end
    local mine, del = Mine(), {}
    for name, g in pairs(General()) do
        local s = Set()[name]
        if s and ClassOfName(name) == CLASS and mine[name] and Same(mine[name], g) then del[#del + 1] = g.index end
    end
    table.sort(del, function(a, b) return a > b end) -- from the back, so the other indexes don't move
    local n = 0
    busy = true
    for _, idx in ipairs(del) do if pcall(DeleteMacro, idx) then n = n + 1 end end
    busy = false
    if n > 0 then CUI:Print(format("Class Macros: moved %d macro%s out of General into your %s macros.", n, n == 1 and "" or "s", className)) end
    return n
end

local function Load(quiet)
    if InCombatLockdown() then
        waiting = true
        if not quiet then CUI:Print("Class Macros: in combat, adding them when the fight ends.") end
        return
    end
    ImportGeneral()
    local names = Pending()
    if #names == 0 then
        if not quiet then CUI:Print("Class Macros: this character already has all your " .. className .. " macros.") end
        ready = true Remember() CleanGeneral()
        return
    end
    busy = true
    local cdb = CharDB()
    local why = {}
    local added, updated, full = 0, 0, {}
    local mine, count = Mine()
    local function Check(name, s)
        if #name > MAX_NAME then return format("name is longer than %d letters", MAX_NAME) end
        if #(s.body or "") > MAX_BODY then return format("macro text is longer than %d characters", MAX_BODY) end
    end
    -- edits first: a new macro can shift the indexes of the ones after it
    for _, name in ipairs(names) do
        local s, m = Set()[name], mine[name]
        if m then
            local bad = Check(name, s)
            local ok, err = pcall(EditMacro, m.index, name, s.dyn and QUESTION or (s.icon or QUESTION), s.body or "")
            if ok then updated = updated + 1 else why[name] = bad or ("the game refused it: " .. tostring(err)) end
        end
    end
    for _, name in ipairs(names) do
        local s = Set()[name]
        if mine[name] then
            -- done above
        elseif count < PERCHAR then
            local bad = Check(name, s)
            local ok, err = pcall(CreateMacro, name, s.dyn and QUESTION or (s.icon or QUESTION), s.body or "", true)
            if ok then added, count = added + 1, count + 1
            else why[name] = bad or ("the game refused it: " .. tostring(err)) end
        else
            full[#full + 1] = name
            why[name] = format("character macros are full (%d max)", PERCHAR)
        end
    end
    busy = false
    -- check what the game really kept: it cuts long names and text without saying so
    local now, general = Mine(), General()
    for _, name in ipairs(names) do
        local s = Set()[name]
        if s and not Here(name, s, now, general) then
            why[name] = why[name] or "the game changed it while saving (name or text too long?)"
        end
    end
    for _, name in ipairs(names) do
        local s = Set()[name]
        cdb.macroWhy[name] = why[name]
        -- one that couldn't be added isn't asked about again until it changes (the buttons still try)
        cdb.macroSkip[name] = (why[name] and s) and Sig(s) or nil
    end
    ready = true
    Remember()
    if not quiet or added + updated > 0 or #full > 0 then
        CUI:Print(format("Class Macros: %d added, %d updated from your other %s characters.", added, updated, className))
    end
    if #full > 0 then
        CUI:Print(format("    No room for %d (character macros are full, %d max): %s", #full, PERCHAR, table.concat(full, ", ")))
    end
    for _, name in ipairs(names) do
        if why[name] and not tContains(full, name) then
            CUI:Print(format("    %s: %s", name, why[name]))
        end
    end
    CleanGeneral()
    Changed()
end

-- You deleted a macro (or gave it another name): the old one leaves the class list, or the next login would bring it
-- back. Only right after the game's own delete / rename, never because macros are missing: they can load late.
local function Dropped(renamed)
    if busy or not ready or db.mode == "manual" then return end
    local mine, seen, set = Mine(), Seen(), Set()
    local gone, new = {}, 0
    for name in pairs(seen) do if not mine[name] then gone[#gone + 1] = name end end
    if renamed then
        for name in pairs(mine) do if not seen[name] then new = new + 1 end end
        if #gone ~= 1 or new ~= 1 then gone = {} end
    end
    local out = {}
    for _, name in ipairs(gone) do
        seen[name] = nil
        if set[name] then set[name] = nil; out[#out + 1] = name end
    end
    local general = General()
    for name in pairs(db.generalSeen) do
        if not general[name] then
            local token = ClassOfName(name)
            local s = token and db.classes[token] and db.classes[token][name]
            if s and s.general and not (token == CLASS and mine[name]) then db.classes[token][name] = nil; out[#out + 1] = name end
            db.generalSeen[name] = nil
        end
    end
    if #out > 0 then
        table.sort(out)
        if not renamed then
            CUI:Print(format("Class Macros: %s is off your class list too. Other characters that have it keep it.", table.concat(out, ", ")))
        end
        Changed()
    end
end
if DeleteMacro then hooksecurefunc("DeleteMacro", function() if not busy then C_Timer.After(0, function() Dropped(false) end) end end) end
if EditMacro then hooksecurefunc("EditMacro", function(_, name) if name and not busy then C_Timer.After(0, function() Dropped(true) end) end end) end

local asked = {}
StaticPopupDialogs["CYSUI_CLASSMACROS"] = {
    text = "Cys's UI: %s",
    button1 = "Add them", button2 = "Not now", button3 = "Take off the list",
    OnAccept = function() Load() end,
    OnAlt = function() -- old macros you don't want anymore
        for _, name in ipairs(asked) do Set()[name] = nil end
        CUI:Print(format("Class Macros: %s %s off your class list.", table.concat(asked, ", "), #asked == 1 and "is" or "are"))
        ready = true Remember() CleanGeneral() Changed()
    end,
    OnCancel = function()
        -- remember "Not now" for these versions: you're asked again only when one of them changes
        local skip = CharDB().macroSkip
        for _, name in ipairs(asked) do
            local s = Set()[name]
            if s then skip[name] = Sig(s) end
        end
        ready = true Remember()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- pending macros you haven't said "Not now" to (in this version)
local function ToAsk()
    local skip, out = CharDB().macroSkip, {}
    for _, name in ipairs(Pending()) do
        local s = Set()[name]
        if not (s and skip[name] == Sig(s)) then out[#out + 1] = name end
    end
    return out
end

local function LoginCheck()
    ImportGeneral()
    if db.mode == "manual" then ready = true Remember() return end
    local names = ToAsk()
    if #names == 0 then ready = true Remember() CleanGeneral() return end
    if db.mode == "sync" then
        Load(true)
    else
        wipe(asked)
        for i, n in ipairs(names) do asked[i] = n end
        local shown = {}
        for i = 1, min(#names, 6) do shown[i] = names[i] end
        local more = #names > 6 and format(" and %d more", #names - 6) or ""
        StaticPopup_Show("CYSUI_CLASSMACROS", format("%d %s macro%s from your other characters %s new or changed here:\n%s%s",
            #names, className, #names == 1 and "" or "s", #names == 1 and "is" or "are", table.concat(shown, ", "), more))
    end
end

-- /cui macros debug: why each class macro still counts as pending here
local function Debug()
    ImportGeneral()
    local names = Pending()
    if #names == 0 then CUI:Print("Class Macros: nothing pending, this character has all your " .. className .. " macros.") return end
    local mine, general, cdb = Mine(), General(), CharDB()
    CUI:Print(format("Class Macros: %d pending (mode: %s)", #names, db.mode))
    for _, name in ipairs(names) do
        local s, m = Set()[name], mine[name]
        local reason
        if not m then
            reason = general[name] and db.removeGeneral and "only in General (waiting for a character copy)" or "not on this character"
        elseif Tidy(m.body) ~= Tidy(s.body) then
            reason = format("text differs (%d characters here, %d saved)", #Tidy(m.body), #Tidy(s.body))
        else
            reason = format("icon differs (here %s, saved %s)", tostring(m.icon), tostring(s.icon))
        end
        if cdb.macroWhy[name] then reason = reason .. "; last try: " .. cdb.macroWhy[name] end
        if cdb.macroSkip[name] == Sig(s) then reason = reason .. "; you said Not now to this version" end
        CUI:Print(format("    |cffffd100%s|r (from %s): %s", name, s.from or "?", reason))
    end
end
CUI.ClassMacrosDebug = Debug

local pendingSave
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_MACROS")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(self, e, isLogin, isReload)
    if e == "PLAYER_ENTERING_WORLD" then
        if isLogin or isReload then C_Timer.After(3, LoginCheck) end
    elseif e == "PLAYER_REGEN_ENABLED" then
        if waiting then waiting = false Load() end
    elseif e == "UPDATE_MACROS" then
        if busy or not ready or db.mode == "manual" or pendingSave then return end
        pendingSave = true
        C_Timer.After(1, function() pendingSave = nil if ready and not busy and db.mode ~= "manual" then Save() end end)
    end
end)

SLASH_CYSUICLASSMACROS1 = "/cuimacros"
SlashCmdList.CYSUICLASSMACROS = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "save" then
        CUI:Print(format("Class Macros: %d saved to your %s macros.", Save(true), className))
    elseif msg == "load" then
        Load()
    elseif msg == "debug" then
        Debug()
    elseif msg == "list" then
        local names = {}
        for name in pairs(Set()) do names[#names + 1] = name end
        table.sort(names)
        CUI:Print(format("Your %s macros (%d): %s", className, #names, #names > 0 and table.concat(names, ", ") or "none yet"))
    else
        CUI:Print("/cuimacros save - save all this character's macros, load - add the class macros here, list - show them, debug - why some are still pending.")
    end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
local rows, emptyText, moreText = {}, nil, nil
local ROWS = 14
local function PaintList()
    local names = {}
    for name in pairs(Set()) do names[#names + 1] = name end
    table.sort(names)
    local mine, general = Mine(), General()
    for i = 1, ROWS do
        local row, name = rows[i], names[i]
        if not row then break end
        if name then
            local s = Set()[name]
            row.macro = name
            row.name:SetText(name)
            row.icon:SetTexture(s.shown or s.icon or QUESTION)
            row.from:SetText(s.general and "from General" or (s.from and ("from " .. s.from)) or "")
            local m = mine[name]
            local here
            if Here(name, s, mine, general) then here = (not m) and "|cff4fd66bin General|r" or "|cff4fd66bhere|r"
            elseif not m then here = "|cffff9f43not here|r"
            else here = "|cffff9f43different here|r" end
            row.state:SetText(here)
            row:Show()
        else
            row:Hide()
        end
    end
    if emptyText then emptyText:SetShown(#names == 0) end
    if moreText then
        moreText:SetShown(#names > ROWS)
        moreText:SetText(format("and %d more (/cuimacros list)", #names - ROWS))
    end
end
listeners[#listeners + 1] = function() if rows[1] and rows[1]:GetParent():IsVisible() then PaintList() end end

CUI:RegisterPage("Class Macros", function(page)
    local width = 480
    W.Header(page, "Class Macros", width):SetPoint("TOPLEFT", 0, -4)

    local lbl = W.Text(page, 12, T.text)
    lbl:SetPoint("TOPLEFT", 4, -38)
    lbl:SetText("Share macros")
    local dd = W.Dropdown(page, 300, {
        { "sync",   "Automatically" },
        { "ask",    "Automatically, but ask before adding" },
        { "manual", "Only when I click the buttons below" },
    }, function() return db.mode end, function(v) db.mode = v end)
    dd:SetPoint("TOPLEFT", 110, -34)

    local rm = W.Checkbox(page, "Move class macros out of General (delete the General copy once this character has it)",
        function() return db.removeGeneral end, function(on) db.removeGeneral = on PaintList() end)
    rm:SetPoint("TOPLEFT", 4, -66)

    local save = W.Button(page, 170, 22, "Save my macros now")
    save:SetPoint("TOPLEFT", 4, -100)
    save:SetScript("OnClick", function()
        CUI:Print(format("Class Macros: %d saved to your %s macros.", Save(true), className))
        PaintList()
    end)
    local load = W.Button(page, 170, 22, "Add class macros here")
    load:SetPoint("LEFT", save, "RIGHT", 8, 0)
    load:SetScript("OnClick", function() Load() PaintList() end)

    local head = W.Text(page, 12, T.brand)
    head:SetPoint("TOPLEFT", 4, -138)
    head:SetText("Your " .. className .. " macros")
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(width, 20)
        row:SetPoint("TOPLEFT", 4, -158 - (i - 1) * 20)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", 0, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = W.Text(row, 11, T.text)
        row.name:SetPoint("LEFT", 22, 0)
        row.name:SetWidth(150)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.from = W.Text(row, 11, T.desc)
        row.from:SetPoint("LEFT", 176, 0)
        row.from:SetWidth(130)
        row.from:SetJustifyH("LEFT")
        row.from:SetWordWrap(false)
        row.state = W.Text(row, 11, T.desc)
        row.state:SetPoint("LEFT", 310, 0)
        local x = W.Button(row, 20, 18, "x")
        x:SetPoint("RIGHT", -4, 0)
        x:SetScript("OnClick", function()
            if row.macro then Set()[row.macro] = nil PaintList() end
        end)
        x:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Take off the class list")
            GameTooltip:AddLine("Characters that have it keep it.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        x:SetScript("OnLeave", GameTooltip_Hide)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            local s = self.macro and Set()[self.macro]
            if not s then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.macro)
            GameTooltip:AddLine(s.body or "", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        rows[i] = row
    end
    emptyText = W.Text(page, 11, T.desc)
    emptyText:SetPoint("TOPLEFT", 4, -158)
    emptyText:SetText("None yet. Make or change a macro on the Character tab, or click Save my macros now.")
    moreText = W.Text(page, 11, T.desc)
    moreText:SetPoint("TOPLEFT", 4, -158 - ROWS * 20)

    W.Notes(page, 4, -158 - ROWS * 20 - 24, width, "", {
        "The Character tab of the macro window is shared, per class. General macros whose name starts with a class (War, Warr, Pally, Sham, Lock...) plus a space join that class's list too, marked from General.",
        "Not now is remembered per macro: you're only asked again when that macro changes. /cui macros debug shows why one is still waiting.",
        "The macros Cys's UI writes itself (Cys Food, Cys Drink, potions, bandage, healthstone, and the CT_ totem macros) aren't shared. Every character makes its own from what is in its bags.",
        "Macros are matched by name. Rename one and it counts as a new macro.",
        "Delete a macro in the macro window and it leaves this list too, so it doesn't come back. Characters that already have it keep it. With Only when I click the buttons, use the x here.",
        "Put the macros on your action bars yourself on each character. /cuimacros save, load and list do the same from chat.",
    })
    PaintList()
end, function() PaintList() end)

    end,
})
