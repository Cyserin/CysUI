--------------------------------------------------------------------------------
-- Cys's Totems - Standalone Shaman Tracker with Combat-Log Range Detection
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "totems", name = "Cys's Totems", class = "SHAMAN",
    desc = "Shaman only: a totem bar. Left-click drops the totem you picked, right-click a slot to pick another (and keep an action-bar macro in step). Timers, Drop All, loadouts, expiry alerts and a weapon-imbue button. Move it in layout mode.",
    body = function(...)
local ADDON_NAME = ...
CysTotemsDB = CysTotemsDB or {}
CysTotemsDB.selectedImbue = CysTotemsDB.selectedImbue or "Rockbiter Weapon"
CysTotemsDB.choice = CysTotemsDB.choice or {}      -- [element key] = totem spell name
CysTotemsDB.dropAll = CysTotemsDB.dropAll or {}    -- [element key] = false when left out of Drop All
CysTotemsDB.loadouts = CysTotemsDB.loadouts or {}  -- [name] = { earth=..., fire=..., water=..., air=... }
if CysTotemsDB.macros == nil then CysTotemsDB.macros = true end -- new setups get the action-bar macros
if CysTotemsDB.alertExpiring == nil then CysTotemsDB.alertExpiring = true end
if CysTotemsDB.alertGone == nil then CysTotemsDB.alertGone = true end
local db = CysTotemsDB

local f = CreateFrame("Frame", "CysTotemsFrame", UIParent)

-- WoW Forever locks totem info like auras. TotemInfo returns plain values, or nils plus
-- locked = true (and the raw start/duration, which the cooldown swipe can still take).
local IsSecret = (CysUICompat and CysUICompat.Secret) or function() return false end
-- WoW Forever, in combat: draw a locked totem straight onto the slot. The game lets a locked icon go onto a
-- texture and a locked "is it down" flag set an alpha, and GetTotemDuration gives a timer the swipe can run from.
-- Its own countdown number shows the time (ours needs math on the time, which the lock forbids).
local function ShowLockedTotem(box, slot)
    local _, _, _, _, icon = GetTotemInfo(slot)
    local have = GetTotemInfo(slot)
    if not box.liveIcon then
        box.liveIcon = box.icon:GetParent():CreateTexture(nil, "ARTWORK", nil, 2)
        box.liveIcon:SetAllPoints(box.icon)
        box.liveIcon:SetTexCoord(box.icon:GetTexCoord())
        local edge = CreateFrame("Frame", nil, box)
        edge:SetAllPoints(box)
        edge:SetFrameLevel(box:GetFrameLevel() + 2)
        local c = box.data and box.data.color or { 1, 1, 1 }
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
            local t = edge:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(c[1], c[2], c[3], 1)
            t:SetPoint(side[1]); t:SetPoint(side[2])
            if side[3] then t:SetHeight(2) else t:SetWidth(2) end
        end
        box.liveEdge = edge
    end
    pcall(box.liveIcon.SetTexture, box.liveIcon, icon)
    pcall(box.liveIcon.SetAlphaFromBoolean, box.liveIcon, have, 1, 0)
    pcall(box.liveEdge.SetAlphaFromBoolean, box.liveEdge, have, 1, 0)
    if GetTotemDuration and box.cd.SetCooldownFromDurationObject then
        local okD, d = pcall(GetTotemDuration, slot)
        if okD and d then
            if box.cd.SetHideCountdownNumbers then box.cd:SetHideCountdownNumbers(false) end
            if CysUICompat and CysUICompat.SmallCooldownText and not box.cysCdText then
                box.cysCdText = true
                CysUICompat.SmallCooldownText(box.cd, 26)
            end
            pcall(box.cd.SetCooldownFromDurationObject, box.cd, d, true)
        end
    end
    box.timer:SetText("")
end
local function HideLockedTotem(box)
    if box.liveIcon then box.liveIcon:SetAlpha(0); box.liveEdge:SetAlpha(0) end
    if box.cysCdText and box.cd.SetHideCountdownNumbers then box.cd:SetHideCountdownNumbers(true) end
end

local function TotemInfo(slot)
    local have, name, start, dur, icon = GetTotemInfo(slot)
    if IsSecret(have) or IsSecret(name) or IsSecret(start) or IsSecret(dur) then
        return nil, nil, nil, nil, nil, true, start, dur
    end
    return have, name, start, dur, icon, false
end
f:SetSize(264, 42)
f:SetPoint("CENTER", UIParent, "CENTER", 0, 65)
-- position comes from layout mode (/cui layout)
CysUI:RegisterMovable(f, "totems", "Totem Tracker", { point = "CENTER", x = 0, y = 65 })

-- Theme plate: black backing and the UI's border sit around each box, behind the colored status ring
local W = CysUI.W
local function AddPlate(box)
    local plate = CreateFrame("Frame", nil, box)
    plate:SetPoint("TOPLEFT", -4, 4)
    plate:SetPoint("BOTTOMRIGHT", 4, -4)
    plate:SetFrameLevel(max(box:GetFrameLevel() - 1, 0))
    local bg = plate:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.03, 0.03, 0.03, 0.95)
    W.Border(plate, 1, W.T.border, "BORDER")
    box.plate = plate
end

-- Styling Helper: Create a crisp square icon box with border.
-- `secure` boxes are buttons that can cast a spell (left-click) and open a menu (right-click).
local function CreateIconBox(parent, size, labelText, secure, name)
    local box
    if secure then
        box = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
        box:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        -- act on the mouse release: with "cast on key down" (WoW Forever's default) secure buttons only act on the
        -- press, which these buttons don't listen for, so a left-click did nothing there
        box:SetAttribute("useOnKeyDown", false)
    else
        box = CreateFrame("Frame", nil, parent)
    end
    box:SetSize(size, size)

    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    box.bg:SetColorTexture(0, 0, 0, 1)
    AddPlate(box)

    local border = box:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", 1, -1)
    border:SetColorTexture(0.2, 0.2, 0.2, 1)
    box.border = border

    box.icon = box:CreateTexture(nil, "ARTWORK")
    box.icon:SetPoint("TOPLEFT", 2, -2)
    box.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    box.icon:SetDesaturated(true)
    box.icon:SetVertexColor(0.4, 0.4, 0.4)

    box.cd = CreateFrame("Cooldown", nil, box, "CooldownFrameTemplate")
    if box.cd.SetHideCountdownNumbers then box.cd:SetHideCountdownNumbers(true) end -- our own timer text shows the time
    box.cd:SetAllPoints(box.icon)
    box.cd:SetDrawEdge(false)

    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    box.label:SetPoint("TOP", box, "BOTTOM", 0, -7)
    box.label:SetText(labelText or "")
    box.label:SetTextColor(0.7, 0.7, 0.7)

    -- time left, drawn over the icon
    local top = CreateFrame("Frame", nil, box)
    top:SetAllPoints()
    top:SetFrameLevel(box:GetFrameLevel() + 3)
    box.timer = top:CreateFontString(nil, "OVERLAY")
    box.timer:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
    box.timer:SetPoint("CENTER", 0, 0)
    box.timer:SetTextColor(1, 1, 1)
    return box
end

-- Ordered strictly by unlock level: Earth (4), Fire (10), Water (20), Air (30)
-- Totem element indices: 2=Earth, 1=Fire, 3=Water, 4=Air
local slots = {}
local elementData = {
    { key = "earth", name = "Earth", elementID = 2, levelReq = 4,  defaultIcon = "Interface\\Icons\\Spell_Nature_StoneSkinTotem", color = { 0.2, 0.8, 0.2 },
      isBuff = true, buffNames = { "Stoneskin", "Strength of Earth", "Stoneclaw" },
      totems = { "Stoneclaw Totem", "Stoneskin Totem", "Earthbind Totem", "Strength of Earth Totem", "Tremor Totem" },
      prefer = { "Strength of Earth Totem", "Stoneskin Totem", "Stoneclaw Totem", "Earthbind Totem" } },
    { key = "fire",  name = "Fire",  elementID = 1, levelReq = 10, defaultIcon = "Interface\\Icons\\Spell_Fire_SearingTotem",     color = { 1.0, 0.3, 0.2 },
      totems = { "Searing Totem", "Fire Nova Totem", "Magma Totem", "Flametongue Totem", "Frost Resistance Totem" },
      prefer = { "Searing Totem", "Flametongue Totem", "Magma Totem", "Fire Nova Totem" } },
    { key = "water", name = "Water", elementID = 3, levelReq = 20, defaultIcon = "Interface\\Icons\\Spell_Nature_ManaRegenTotem",  color = { 0.2, 0.6, 1.0 },
      isBuff = true, buffNames = { "Healing Stream", "Mana Spring", "Fire Resistance" },
      totems = { "Healing Stream Totem", "Mana Spring Totem", "Poison Cleansing Totem", "Disease Cleansing Totem", "Fire Resistance Totem", "Mana Tide Totem" },
      prefer = { "Mana Spring Totem", "Healing Stream Totem", "Poison Cleansing Totem", "Disease Cleansing Totem" } },
    { key = "air",   name = "Air",   elementID = 4, levelReq = 30, defaultIcon = "Interface\\Icons\\Spell_Nature_InvisibilityTotem", color = { 0.8, 0.8, 1.0 },
      isBuff = true, buffNames = { "Grace of Air", "Nature Resistance", "Tranq Air" },
      totems = { "Grounding Totem", "Nature Resistance Totem", "Sentry Totem", "Windfury Totem", "Grace of Air Totem", "Tranquil Air Totem", "Windwall Totem" },
      prefer = { "Windfury Totem", "Grace of Air Totem", "Nature Resistance Totem", "Tranquil Air Totem" } },
}

local function IsKnown(spell) return spell and GetSpellInfo(spell) ~= nil end

-- the totem this slot drops: your pick if you still know it, otherwise the first good one you know
local function ResolveChoice(data)
    local pick = db.choice[data.key]
    if IsKnown(pick) then return pick end
    for _, name in ipairs(data.prefer) do
        if IsKnown(name) then return name end
    end
end

for i = 1, 4 do
    local data = elementData[i]
    local iconBox = CreateIconBox(f, 34, data.name, true, "CysTotems" .. data.name .. "Button")
    iconBox.elementID = data.elementID
    iconBox.levelReq = data.levelReq
    iconBox.data = data
    slots[i] = iconBox
end

-- Create Secure Clickable Weapon Imbue Slot with full textures and backgrounds restored
local imbueBox = CreateFrame("Button", "CysTotemsImbueButton", f, "SecureActionButtonTemplate")
imbueBox:SetSize(34, 34)
imbueBox:RegisterForClicks("AnyUp")

imbueBox.bg = imbueBox:CreateTexture(nil, "BACKGROUND")
imbueBox.bg:SetAllPoints()
imbueBox.bg:SetColorTexture(0, 0, 0, 1)
AddPlate(imbueBox)

imbueBox.border = imbueBox:CreateTexture(nil, "BORDER")
imbueBox.border:SetPoint("TOPLEFT", -1, 1)
imbueBox.border:SetPoint("BOTTOMRIGHT", 1, -1)
imbueBox.border:SetColorTexture(0.2, 0.2, 0.2, 1)

imbueBox.icon = imbueBox:CreateTexture(nil, "ARTWORK")
imbueBox.icon:SetPoint("TOPLEFT", 2, -2)
imbueBox.icon:SetPoint("BOTTOMRIGHT", -2, 2)
imbueBox.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

imbueBox.cd = CreateFrame("Cooldown", nil, imbueBox, "CooldownFrameTemplate")
if imbueBox.cd.SetHideCountdownNumbers then imbueBox.cd:SetHideCountdownNumbers(true) end
imbueBox.cd:SetAllPoints(imbueBox.icon)
imbueBox.cd:SetDrawEdge(false)
-- time left on the weapon imbue, drawn over the icon like the totem slots' timers
do
    local top = CreateFrame("Frame", nil, imbueBox)
    top:SetAllPoints()
    top:SetFrameLevel(imbueBox:GetFrameLevel() + 3)
    imbueBox.timer = top:CreateFontString(nil, "OVERLAY")
    imbueBox.timer:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
    imbueBox.timer:SetPoint("CENTER", 0, 0)
    imbueBox.timer:SetTextColor(1, 1, 1)
end

imbueBox.label = imbueBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
imbueBox.label:SetPoint("TOP", imbueBox, "BOTTOM", 0, -7)
imbueBox.label:SetText("Weapon")
imbueBox.label:SetTextColor(0.7, 0.7, 0.7)

--------------------------------------------------------------------------------
-- Secure Weapon Imbue Configuration
--------------------------------------------------------------------------------
-- Register both UP and DOWN states so the secure templates can validate the click action
imbueBox:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp")

local function UpdateImbueMacro()
    if InCombatLockdown() then return end
    
    -- Wipe potential conflicts completely
    imbueBox:SetAttribute("type", nil)
    imbueBox:SetAttribute("macrotext", nil)
    imbueBox:SetAttribute("type1", nil)
    imbueBox:SetAttribute("macrotext1", nil)

    local spellName = CysTotemsDB.selectedImbue or "Rockbiter Weapon"
    
    -- native assignment pattern
    imbueBox:SetAttribute("type", "macro")
    imbueBox:SetAttribute("macrotext", string.format("/cast %s\n/use 16", spellName))
end
UpdateImbueMacro()



-- Right-Click Menu to select known weapon imbues
local dropdownFrame = CreateFrame("Frame", "CysTotemsImbueDropdown", f, "UIDropDownMenuTemplate")
UIDropDownMenu_Initialize(dropdownFrame, function(self, level)
    local imbues = { "Rockbiter Weapon", "Frostbrand Weapon", "Flametongue Weapon", "Windfury Weapon" }
    for _, spellName in ipairs(imbues) do
        if GetSpellInfo(spellName) then
            local info = UIDropDownMenu_CreateInfo()
            info.text = spellName
            info.checked = (CysTotemsDB.selectedImbue == spellName)
            info.func = function()
                CysTotemsDB.selectedImbue = spellName
                UpdateImbueMacro()
                if _G.CysTotemsUpdateImbueVisual then _G.CysTotemsUpdateImbueVisual() end
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end
end, "MENU")

imbueBox:SetScript("PreClick", function(self, button)
    if button == "RightButton" then
        ToggleDropDownMenu(1, nil, dropdownFrame, self, 0, 0)
    end
end)

imbueBox:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(string.format("Left-Click: Cast %s\nRight-Click: Change Imbue", CysTotemsDB.selectedImbue or "Rockbiter Weapon"))
    GameTooltip:Show()
end)
imbueBox:SetScript("OnLeave", function(self)
    GameTooltip:Hide()
end)

--------------------------------------------------------------------------------
-- The totem bar: what each slot drops, Drop All, action-bar macros, loadouts
--------------------------------------------------------------------------------
local TAG = "|cFFFFD100[Totems]|r "
local function Say(msg) print(TAG .. msg) end

-- Drop All: one button that drops the picked totems one after another, a press at a time
local dropAll = CreateIconBox(f, 34, "Drop all", true, "CysTotemsDropAllButton")
dropAll.icon:SetTexture(nil)
dropAll.border:SetColorTexture(0.9, 0.75, 0.1, 1)
-- four little icons, one per element, showing the totems that Drop all will use
dropAll.quad = {}
for i = 1, 4 do
    local t = dropAll:CreateTexture(nil, "ARTWORK")
    t:SetSize(14, 14)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local col, row = (i - 1) % 2, floor((i - 1) / 2)
    t:SetPoint("TOPLEFT", dropAll, "TOPLEFT", 3 + col * 15, -3 - row * 15)
    dropAll.quad[i] = t
end

local pendingApply = false
local MACRO_NAMES = { earth = "CT_Earth", fire = "CT_Fire", water = "CT_Water", air = "CT_Air" }
local MACRO_DROPALL = "CT_DropAll"

-- Call of the Elements drops what the game's own totem bar holds (the one we hide), not what this bar shows. So your
-- picks are written into its first page: action slot = totem slot (Fire 1, Earth 2, Water 3, Air 4) on the game's
-- multi-cast bar. Only out of a fight, and only a slot that differs.
local CALL = { ID = 66842 }
function CALL.Name() -- its name once you know it
    if not (SetMultiCastSpell and IsPlayerSpell and C_Spell and C_Spell.GetSpellName and CALL.synced) then return end
    local ok, known = pcall(IsPlayerSpell, CALL.ID)
    if ok and known == true then return C_Spell.GetSpellName(CALL.ID) end
end
function CALL.Sync()
    if InCombatLockdown() or not (SetMultiCastSpell and GetMultiCastTotemSpells and GetActionInfo
        and C_ActionBar and C_ActionBar.GetMultiCastBarIndex and C_Spell and C_Spell.GetSpellName) then return end
    local bar = C_ActionBar.GetMultiCastBarIndex()
    if type(bar) ~= "number" or IsSecret(bar) or bar < 1 then return end
    for _, data in ipairs(elementData) do
        local spells = { GetMultiCastTotemSpells(data.elementID) } -- every rank you know; none = no totem of this kind yet
        local pick = db.dropAll[data.key] ~= false and ResolveChoice(data)
        local want = 0
        for _, id in ipairs(spells) do
            if pick and id > want and C_Spell.GetSpellName(id) == pick then want = id end
        end
        if #spells > 0 and (want > 0 or not pick) then
            local action = (bar - 1) * 12 + data.elementID
            local kind, now = GetActionInfo(action)
            if ((kind == "spell" and now) or 0) ~= want then SetMultiCastSpell(action, want) end
        end
    end
    CALL.synced = true
end

local function DropAllText()
    local list = {}
    local level = UnitLevel("player") or 1
    for _, data in ipairs(elementData) do
        if level >= data.levelReq and db.dropAll[data.key] ~= false then
            local name = ResolveChoice(data)
            if name then list[#list + 1] = name end
        end
    end
    if #list == 0 then return nil end
    if #list == 1 then return "/cast " .. list[1] end
    local seq = table.concat(list, ", ")
    -- out of a fight: Call of the Elements, all of them in one cast. In a fight it takes too long, so one per press
    local call = CALL.Name()
    if call then
        local text = "/cast [nocombat] " .. call .. "\n/castsequence [combat] reset=6 " .. seq
        if #text <= 240 then return text end -- (a macro holds 255 letters)
    end
    return "/castsequence reset=6 " .. seq
end

local function MacroBody(text)
    return "#showtooltip\n" .. text
end

-- The icon stays the plain "?" so #showtooltip can show the spell. (Editing a macro with the icon the
-- bar is currently showing would freeze that icon in place, which is what the first version did.)
local BLANK_ICON = "INV_Misc_QuestionMark"
local function SetMacro(name, body, create)
    local idx = GetMacroIndexByName(name)
    if idx and idx > 0 then
        local okInfo, mName, mIcon, mBody = pcall(GetMacroInfo, idx)
        if okInfo and mBody == body and db.macroIconFix then return true end
        local ok = pcall(EditMacro, idx, mName or name, BLANK_ICON, body)
        return ok
    elseif create then
        local ok = pcall(CreateMacro, name, BLANK_ICON, body, true)
        return ok
    end
    return true
end

-- keeps the macros in step with your picks (created the first time you switch the option on)
local SyncMacrosWarned
-- The game loads your macros a moment after login; until then every macro looks missing, and creating them
-- then would make duplicates. So new macros are only made once the macro list is known to be loaded.
local macrosReady = false
local SyncMacros
do
    local mev = CreateFrame("Frame")
    mev:RegisterEvent("UPDATE_MACROS")
    mev:RegisterEvent("PLAYER_ENTERING_WORLD")
    mev:SetScript("OnEvent", function(self, event)
        if macrosReady then return end
        C_Timer.After(event == "UPDATE_MACROS" and 0.5 or 3, function()
            if macrosReady then return end
            macrosReady = true -- the list has arrived (or, 3 s after loading in, surely has)
            self:UnregisterAllEvents()
            if not InCombatLockdown() and SyncMacros then SyncMacros(true) end
        end)
    end)
end
function SyncMacros(create) -- (the local declared above)
    if not db.macros or InCombatLockdown() then return end
    if not macrosReady then create = false end
    local level = UnitLevel("player") or 1
    local failed = false
    for _, data in ipairs(elementData) do
        local name = ResolveChoice(data)
        if level >= data.levelReq and name then
            if not SetMacro(MACRO_NAMES[data.key], MacroBody("/cast " .. name), create) then failed = true end
        end
    end
    local text = DropAllText()
    if text and not SetMacro(MACRO_DROPALL, MacroBody(text), create) then failed = true end
    if not failed then db.macroIconFix = true end
    if failed and create and not SyncMacrosWarned then
        SyncMacrosWarned = true -- once per session
        Say("|cFFFF4040Couldn't make every macro (you may be out of character macro slots).|r")
    end
end

local function UpdateDropAllIcon()
    local level = UnitLevel("player") or 1
    for i, data in ipairs(elementData) do
        local t = dropAll.quad[i]
        local name = ResolveChoice(data)
        local _, _, icon = name and GetSpellInfo(name)
        t:SetTexture(icon or data.defaultIcon)
        local used = level >= data.levelReq and name and db.dropAll[data.key] ~= false
        t:SetDesaturated(not used)
        t:SetAlpha(used and 1 or 0.35)
    end
end

-- point every button at the right spell; the game only lets us do this out of combat
local function ApplyChoices()
    if InCombatLockdown() then pendingApply = true; return end
    pendingApply = false
    for _, box in ipairs(slots) do
        local name = ResolveChoice(box.data)
        if name then
            box:SetAttribute("type1", "spell")
            box:SetAttribute("spell1", name)
        else
            box:SetAttribute("type1", nil)
            box:SetAttribute("spell1", nil)
        end
        box.chosen = name
    end
    pcall(CALL.Sync)
    local text = DropAllText()
    if text then
        dropAll:SetAttribute("type1", "macro")
        dropAll:SetAttribute("macrotext1", text)
    else
        dropAll:SetAttribute("type1", nil)
        dropAll:SetAttribute("macrotext1", nil)
    end
    SyncMacros(true) -- also puts back a missing one (a fresh client like WoW Forever, or one deleted by mistake)
    UpdateDropAllIcon()
end

local function SetChoice(data, name)
    db.choice[data.key] = name
    UpdateDropAllIcon()
    if InCombatLockdown() then
        pendingApply = true
        Say(data.name .. ": " .. name .. " will be ready as soon as combat ends.")
    else
        ApplyChoices()
    end
end

local function CurrentLoadout()
    local t = {}
    for _, data in ipairs(elementData) do t[data.key] = ResolveChoice(data) end
    return t
end

local function LoadLoadout(name)
    local lo = db.loadouts[name]
    if not lo then Say("|cFFFF4040No loadout called " .. tostring(name) .. ".|r"); return end
    for _, data in ipairs(elementData) do db.choice[data.key] = lo[data.key] end
    if InCombatLockdown() then
        pendingApply = true
        Say("Loadout |cFFFFD100" .. name .. "|r will be ready as soon as combat ends.")
    else
        ApplyChoices()
        Say("Loadout |cFFFFD100" .. name .. "|r loaded.")
    end
end

local function SaveLoadout(name)
    name = strtrim(name or "")
    if name == "" then return end
    db.loadouts[name] = CurrentLoadout()
    Say("Saved loadout |cFFFFD100" .. name .. "|r.")
end

StaticPopupDialogs["CYSTOTEMS_SAVE_LOADOUT"] = {
    text = "Name this totem loadout:",
    button1 = ACCEPT, button2 = CANCEL,
    hasEditBox = 1, maxLetters = 24,
    OnAccept = function(self)
        local eb = self.editBox or self.EditBox
        if eb then SaveLoadout(eb:GetText()) end
    end,
    EditBoxOnEnterPressed = function(self)
        local p = self:GetParent()
        SaveLoadout(self:GetText())
        p:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

-- the right-click menu (one dropdown, filled in for whichever button was clicked)
local menuFrame = CreateFrame("Frame", "CysTotemsMenu", UIParent, "UIDropDownMenuTemplate")
local menuFor

local function SortedLoadouts()
    local names = {}
    for n in pairs(db.loadouts) do names[#names + 1] = n end
    table.sort(names)
    return names
end

local function AddTitle(text, level)
    local info = UIDropDownMenu_CreateInfo()
    info.text = text; info.isTitle = true; info.notCheckable = true
    UIDropDownMenu_AddButton(info, level)
end

local function AddToggle(text, get, set, level, tip)
    local info = UIDropDownMenu_CreateInfo()
    info.text = text
    info.isNotRadio = true
    info.checked = get()
    info.func = function() set(not get()) end
    if tip then info.tooltipTitle = text; info.tooltipText = tip; info.tooltipOnButton = true end
    UIDropDownMenu_AddButton(info, level)
end

local function InitMenu(self, level)
    level = level or 1
    if menuFor == dropAll then
        if level == 1 then
            AddTitle("Totem loadouts", 1)
            local names = SortedLoadouts()
            if #names == 0 then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "(none saved yet)"; info.notCheckable = true; info.disabled = true
                UIDropDownMenu_AddButton(info, 1)
            end
            for _, n in ipairs(names) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = n; info.notCheckable = true
                info.func = function() LoadLoadout(n) end
                UIDropDownMenu_AddButton(info, 1)
            end
            local save = UIDropDownMenu_CreateInfo()
            save.text = "Save current picks as..."; save.notCheckable = true
            save.func = function() StaticPopup_Show("CYSTOTEMS_SAVE_LOADOUT") end
            UIDropDownMenu_AddButton(save, 1)
            if #names > 0 then
                local del = UIDropDownMenu_CreateInfo()
                del.text = "Delete a loadout"; del.notCheckable = true
                del.hasArrow = true; del.value = "DELETE"
                UIDropDownMenu_AddButton(del, 1)
            end
            AddTitle("Options", 1)
            AddToggle("Keep action-bar macros in step", function() return db.macros end, function(v)
                db.macros = v and true or false
                if v then
                    SyncMacros(true)
                    Say("Macros |cFFFFD100CT_Earth, CT_Fire, CT_Water, CT_Air|r and |cFFFFD100CT_DropAll|r are ready. Drag them from /macro onto your bars; they change when you pick a new totem.")
                end
            end, 1, "Makes five character macros and keeps them updated when you pick a different totem. Drag them onto your action bars from the /macro window.")
            AddToggle("Warn before a totem runs out", function() return db.alertExpiring end, function(v) db.alertExpiring = v and true or false end, 1)
            AddToggle("Tell me when a totem is gone", function() return db.alertGone end, function(v) db.alertGone = v and true or false end, 1)
        elseif UIDROPDOWNMENU_MENU_VALUE == "DELETE" then
            for _, n in ipairs(SortedLoadouts()) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = n; info.notCheckable = true
                info.func = function()
                    db.loadouts[n] = nil
                    Say("Deleted loadout |cFFFFD100" .. n .. "|r.")
                    CloseDropDownMenus()
                end
                UIDropDownMenu_AddButton(info, 2)
            end
        end
    elseif menuFor and menuFor.data then
        local data = menuFor.data
        AddTitle(data.name .. " totem", 1)
        local picked = ResolveChoice(data)
        local any = false
        for _, name in ipairs(data.totems) do
            local _, _, icon = GetSpellInfo(name)
            if icon then
                any = true
                local info = UIDropDownMenu_CreateInfo()
                info.text = name; info.icon = icon
                info.checked = (picked == name)
                info.func = function() SetChoice(data, name) end
                UIDropDownMenu_AddButton(info, 1)
            end
        end
        if not any then
            local info = UIDropDownMenu_CreateInfo()
            info.text = "You don't know any yet"; info.notCheckable = true; info.disabled = true
            UIDropDownMenu_AddButton(info, 1)
        end
        AddToggle("Include in Drop All", function() return db.dropAll[data.key] ~= false end, function(v)
            db.dropAll[data.key] = v and true or false
            if InCombatLockdown() then pendingApply = true else ApplyChoices() end
        end, 1)
    end
end

local function OpenMenu(box)
    menuFor = box
    UIDropDownMenu_Initialize(menuFrame, InitMenu, "MENU")
    ToggleDropDownMenu(1, nil, menuFrame, box, 0, 0)
end

for _, box in ipairs(slots) do
    box:SetScript("PostClick", function(self, button)
        if button == "RightButton" then OpenMenu(self) end
    end)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local data = self.data
        GameTooltip:AddLine(data.name .. " totem", 1, 0.82, 0)
        local name = self.chosen or ResolveChoice(data)
        if name then
            GameTooltip:AddLine("Left-click: drop " .. name, 1, 1, 1)
        else
            GameTooltip:AddLine("You don't know a " .. data.name:lower() .. " totem yet", 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine("Right-click: choose a different totem", 0.7, 0.7, 0.7)
        local have, tName, start, dur = TotemInfo(data.elementID)
        if have and tName and tName ~= "" and dur and dur > 0 then
            local rem = start + dur - GetTime()
            if rem > 0 then GameTooltip:AddLine(format("Down now: %s (%d sec left)", tName, rem), 0.4, 1, 0.4) end
        end
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
dropAll:SetScript("PostClick", function(self, button)
    if button == "RightButton" then OpenMenu(self) end
end)
dropAll:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Drop all", 1, 0.82, 0)
    GameTooltip:AddLine(CALL.Name() and "Left-click: drop them all in one cast (in a fight: one per press)" or "Left-click: drop your totems, one per press", 1, 1, 1)
    GameTooltip:AddLine("Right-click: loadouts and options", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
dropAll:SetScript("OnLeave", function() GameTooltip:Hide() end)

--------------------------------------------------------------------------------
-- Timers and alerts
--------------------------------------------------------------------------------
local EXPIRY_WARN = 10 -- seconds left when the slot starts flashing
local alertState = {}  -- per element: last totem name, end time, warned, flash end

local function FormatTime(sec)
    if sec >= 60 then return format("%d:%02d", floor(sec / 60), floor(sec % 60)) end
    return format("%d", ceil(sec))
end

local function Flash(box, r, g, b)
    box.flashColor = { r, g, b }
    box.flashUntil = GetTime() + 1.6
end

local function UpdateTimersAndAlerts()
    local now = GetTime()
    for _, box in ipairs(slots) do
        local data = box.data
        local st = alertState[data.key]
        if not st then st = {}; alertState[data.key] = st end
        local have, name, start, dur, icon, locked, rawStart, rawDur = TotemInfo(data.elementID)
        local active = have and name and name ~= "" and dur and dur > 0
        if locked then
            -- WoW Forever in combat: no alerts while totem info is locked; the slot still shows the totem
            pcall(ShowLockedTotem, box, data.elementID)
        elseif active then
            HideLockedTotem(box)
            local endTime = start + dur
            local rem = endTime - now
            if rem < 0 then rem = 0 end
            box.timer:SetText(FormatTime(rem))
            if rem <= EXPIRY_WARN then box.timer:SetTextColor(1, 0.3, 0.2) else box.timer:SetTextColor(1, 1, 1) end
            box.cd:SetCooldown(start, dur)
            if st.name ~= name or st.endTime ~= endTime then
                st.name, st.endTime, st.warned = name, endTime, false -- a new totem went down
            end
            st.lastRem = rem
            if db.alertExpiring and not st.warned and rem <= EXPIRY_WARN and rem > 0 and dur > EXPIRY_WARN then
                st.warned = true
                Say(format("%s is about to run out (%d sec).", name, ceil(rem)))
                Flash(box, 1, 0.6, 0.1)
                pcall(PlaySound, 8959)
            end
        else
            HideLockedTotem(box)
            box.timer:SetText("")
            box.cd:Clear()
            if st.name then
                if db.alertGone then
                    if (st.lastRem or 0) > 2.5 then
                        Say(format("|cFFFF4040%s is gone|r (destroyed or you moved away).", st.name))
                        Flash(box, 1, 0.1, 0.1)
                    end
                end
                st.name, st.endTime, st.warned = nil, nil, false
            end
        end
        -- flash the frame for a moment
        if box.flashUntil and box.flashUntil > now then
            local a = 0.4 + 0.6 * math.abs(math.sin(now * 8))
            local c = box.flashColor
            box.border:SetColorTexture(c[1], c[2], c[3], a)
            box.flashing = true
        elseif box.flashing then
            box.flashing = false
        end
    end
end
f:SetScript("OnUpdate", function(self, elapsed)
    self.tick = (self.tick or 0) + elapsed
    if self.tick < 0.1 then return end
    self.tick = 0
    local ok, err = pcall(UpdateTimersAndAlerts)
    if not ok and not self.reported then self.reported = true; print("|cFFFFD100[Cys's UI]|r Totems: " .. tostring(err)) end
end)

-- /cystotems for macros and quick use
SLASH_CYSTOTEMS1 = "/cystotems"
SlashCmdList["CYSTOTEMS"] = function(msg)
    local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "load" and arg ~= "" then
        LoadLoadout(arg)
    elseif cmd == "save" and arg ~= "" then
        SaveLoadout(arg)
    elseif cmd == "list" then
        local names = SortedLoadouts()
        Say(#names > 0 and ("Loadouts: " .. table.concat(names, ", ")) or "No loadouts saved yet. Right-click the Drop all button.")
    else
        Say("/cystotems load <name>  |  save <name>  |  list.  Right-click the totem slots and the Drop all button for the rest.")
    end
end

--------------------------------------------------------------------------------
-- Range Evaluation Logic (buff scan for buff totems; everything else counts as in range)
--------------------------------------------------------------------------------
local function EvaluateTotemRange(box, haveTotem)
    local data = box.data
    if not haveTotem then
        return false
    end

    if data.isBuff then
        local hasBuff = false
        if data.buffNames then
            for i = 1, 40 do
                local name = UnitBuff("player", i)
                if not name then break end
                for _, bName in ipairs(data.buffNames) do
                    if string.find(name, bName) then
                        hasBuff = true
                        break
                    end
                end
                if hasBuff then break end
            end
        end
        return hasBuff
    end

    return true
end

--------------------------------------------------------------------------------
-- Dynamic Layout & Refresh UI State
--------------------------------------------------------------------------------
local function UpdateLayoutAndTotems()
    local playerLevel = UnitLevel("player") or 1
    local visibleSlots = {}

    for _, box in ipairs(slots) do
        if playerLevel >= box.levelReq then
            table.insert(visibleSlots, box)
            if not InCombatLockdown() then
                box:Show()
            end
        else
            if not InCombatLockdown() then
                box:Hide()
            end
        end
    end

        -- Loop through visibleSlots here, while it is in scope!
    for i, box in ipairs(visibleSlots) do
    if not InCombatLockdown() then
        box:ClearAllPoints()
        box:SetPoint("LEFT", f, "LEFT", (i - 1) * 44, 0)
    end
        
        local haveTotem, name, startTime, duration, icon, locked = TotemInfo(box.elementID)
        local data = box.data

        if locked then
            -- WoW Forever in combat: the timer loop draws the locked totem over the slot (ShowLockedTotem)
        elseif haveTotem and name ~= "" and duration > 0 then
            box.icon:SetTexture(icon)
            box.icon:SetDesaturated(false)
            box.icon:SetVertexColor(1, 1, 1)

            -- Fine-tune range checking to strictly isolate Searing Totem from generic fire utilities
            local inRange = true
            if box.elementID == 1 then -- Fire Slot
                if string.find(name, "Searing Totem") then
                    inRange = EvaluateTotemRange(box, haveTotem)
                else
                    -- Keep other fire totems (Fire Nova, Magma) normal instead of flashing red
                    inRange = true
                end
            else
                -- Fall back to standard range validation rules for Earth, Water, and Air slots
                inRange = EvaluateTotemRange(box, haveTotem)
            end

            if not (box.flashUntil and box.flashUntil > GetTime()) then
                if inRange then
                    box.border:SetColorTexture(data.color[1], data.color[2], data.color[3], 1)
                    box.icon:SetAlpha(1.0)
                else
                    box.border:SetColorTexture(1.0, 0.1, 0.1, 1) -- Red range warning border
                    box.icon:SetAlpha(0.5)
                end
            end
        else
            local chosen = box.chosen or ResolveChoice(data)
            local _, _, chosenIcon = chosen and GetSpellInfo(chosen)
            box.icon:SetTexture(chosenIcon or data.defaultIcon)
            box.icon:SetDesaturated(not chosen) -- your pick, ready to drop: in color, a bit darker than one that is down
            if chosen then box.icon:SetVertexColor(0.8, 0.8, 0.8) else box.icon:SetVertexColor(0.5, 0.5, 0.5) end
            if not (box.flashUntil and box.flashUntil > GetTime()) then
                box.border:SetColorTexture(0.2, 0.2, 0.2, 1)
            end
            box.cd:Clear()
            box.icon:SetAlpha(chosen and 0.9 or 0.6)
        end
    end

if not InCombatLockdown() then
    dropAll:ClearAllPoints()
    imbueBox:ClearAllPoints()
    if #visibleSlots > 0 then
        dropAll:SetPoint("LEFT", visibleSlots[#visibleSlots], "RIGHT", 10, 0)
        dropAll:Show()
        imbueBox:SetPoint("LEFT", dropAll, "RIGHT", 10, 0)
    else
        dropAll:Hide()
        imbueBox:SetPoint("LEFT", f, "LEFT", 0, 0)
    end
end
end

--------------------------------------------------------------------------------
-- Logic: Weapon Imbue Visuals & 1-Minute Warning Pulsing Glow
--------------------------------------------------------------------------------
local function UpdateImbue()
    if not imbueBox or not imbueBox.icon or not imbueBox.border then return end

    local currentSelectedSpell = CysTotemsDB.selectedImbue or "Rockbiter Weapon"
    local _, _, selectedSpellIcon = GetSpellInfo(currentSelectedSpell)

    local hasMainHandEnchant, mainHandExpiration = GetWeaponEnchantInfo()
    local mainLink = GetInventoryItemLink("player", 16)
    
    local textureToDisplay = selectedSpellIcon or (mainLink and select(10, GetItemInfo(mainLink))) or "Interface\\Icons\\INV_Weapon_ShortBlade_01"
    imbueBox.icon:SetTexture(textureToDisplay)

    if hasMainHandEnchant then
        imbueBox.icon:SetDesaturated(false)
        local durationSec = floor((mainHandExpiration or 0) / 1000)
        local startTime = GetTime() - (1800 - durationSec)
        if imbueBox.timer then
            local t = durationSec >= 60 and string.format("%dm", math.ceil(durationSec / 60)) or tostring(durationSec)
            imbueBox.timer:SetText(durationSec > 0 and t or "")
            if durationSec <= 60 then imbueBox.timer:SetTextColor(1, 0.3, 0.2) else imbueBox.timer:SetTextColor(1, 1, 1) end
        end
        
        if imbueBox.cd then 
            imbueBox.cd:SetCooldown(startTime, 1800)
            imbueBox.cd:SetSwipeColor(0, 0, 0, 0)
        end
        
        -- 1-Minute Remaining: Flash/Pulse Warning State
        if durationSec <= 60 and durationSec > 0 then
            -- Calculate a smooth alpha pulse wave using a sine curve based on game time
            local pulseAlpha = 0.3 + (math.sin(GetTime() * 7) * 0.7)
            
            -- Pulse the border and icon tint red to grab your attention
            imbueBox.border:SetColorTexture(1.0, 0.1, 0.1, pulseAlpha)
            imbueBox.icon:SetVertexColor(1, 0.4, 0.4)

            if not imbueBox.warnedThisCycle then
                print(string.format("|cff00aaffCysTotems Warning: %s has less than 1 minute remaining!|r", currentSelectedSpell))
                imbueBox.warnedThisCycle = true
            end
        else
            -- Normal Active State (More than 1 minute remaining)
            imbueBox.icon:SetVertexColor(1, 1, 1)
            imbueBox.border:SetColorTexture(0.25, 0.85, 0.35, 1) -- green while the imbue is on (blue blends in with Shaman-blue borders)
            
            if durationSec > 60 then
                imbueBox.warnedThisCycle = false
            end
        end
    else
        -- Completely Missing State
        imbueBox.icon:SetDesaturated(false)
        imbueBox.icon:SetVertexColor(1, 0.4, 0.4)
        imbueBox.border:SetColorTexture(1.0, 0.1, 0.1, 1) -- Solid red when completely missing
        if imbueBox.cd then imbueBox.cd:Clear() end
        if imbueBox.timer then imbueBox.timer:SetText("") end
        imbueBox.warnedThisCycle = false
    end
end
_G.CysTotemsUpdateImbueVisual = UpdateImbue
C_Timer.NewTicker(1, function() pcall(UpdateImbue) end) -- keeps the imbue timer counting down

-- WoW Forever has Blizzard's own (Wrath-style) totem bar, MultiCastActionBarFrame, which shows up once you learn
-- a totem. This bar does the same job, so Blizzard's is faded out and stops taking clicks. Only alpha and mouse
-- are touched (no reparenting: it's a secure bar), and never in combat.
do
    local function HideBlizzardTotemBar()
        local bar = _G.MultiCastActionBarFrame
        if not bar or InCombatLockdown() then return end
        pcall(bar.SetAlpha, bar, 0)
        if bar.EnableMouse then pcall(bar.EnableMouse, bar, false) end
        local function Quiet(fr, depth)
            for _, c in ipairs({ fr:GetChildren() }) do
                if c.EnableMouse then pcall(c.EnableMouse, c, false) end
                if depth < 3 then Quiet(c, depth + 1) end
            end
        end
        Quiet(bar, 0)
        if not bar.cysHooked then
            bar.cysHooked = true
            bar:HookScript("OnShow", function() C_Timer.After(0, HideBlizzardTotemBar) end)
            -- Blizzard fades the bar back in on its own after a reload; put it straight back to invisible
            -- (only its transparency is touched, which is allowed even in combat)
            local fixing = false
            pcall(hooksecurefunc, bar, "SetAlpha", function(self, a)
                if fixing or a == 0 then return end
                fixing = true
                pcall(self.SetAlpha, self, 0)
                fixing = false
            end)
        end
    end
    pcall(HideBlizzardTotemBar) -- right away at load, so it never flashes up after a reload
    local hev = CreateFrame("Frame")
    hev:RegisterEvent("PLAYER_ENTERING_WORLD")
    hev:RegisterEvent("SPELLS_CHANGED")
    hev:RegisterEvent("PLAYER_REGEN_ENABLED")
    hev:SetScript("OnEvent", function()
        pcall(HideBlizzardTotemBar)
        C_Timer.After(0.5, HideBlizzardTotemBar)
    end)
end
_G.CysTotemsSyncMacros = function(create) if SyncMacros then SyncMacros(create) end end -- for the settings page




-- Event Handling & Combat Log Listener

f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_TOTEM_UPDATE")
f:RegisterEvent("UNIT_INVENTORY_CHANGED")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:RegisterEvent("SPELLS_CHANGED")
f:RegisterEvent("UNIT_AURA")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
-- (the Searing Totem pulse can't be timed: addons can't see the combat log on WoW Forever)
f:SetScript("OnEvent", function(self, event, unit, _, spellID)
if event == "PLAYER_LOGIN" then C_Timer.After(3, ApplyChoices) end -- the game's totem bar can come a moment later
if event == "PLAYER_LOGIN" or event == "PLAYER_LEVEL_UP" or event == "SPELLS_CHANGED" then
ApplyChoices()
UpdateLayoutAndTotems()
UpdateImbue()
elseif event == "PLAYER_REGEN_ENABLED" then
UpdateImbueMacro()
ApplyChoices()
UpdateLayoutAndTotems()
elseif event == "PLAYER_TOTEM_UPDATE" or event == "UNIT_AURA" then
if event == "UNIT_AURA" and unit ~= "player" then return end
UpdateLayoutAndTotems()
           elseif event == "UNIT_INVENTORY_CHANGED" and unit == "player" then
        -- 1. Grab the current enchantment ID BEFORE updating the visual state
        local hasMainHandEnchant, _, _, oldEnchantID = GetWeaponEnchantInfo()
        
        -- 2. Let the visual update run its course
        UpdateImbue()
        
        -- 3. Grab the new state after the visual code executes
        local currentlyHasEnchant, _, _, newEnchantID = GetWeaponEnchantInfo()
        local currentSelectedSpell = CysTotemsDB.selectedImbue or "Rockbiter Weapon"
        
        -- 4. Check if we just gained an enchant OR if the internal engine ID swapped 
        -- OR if the active selected spell doesn't match what we last logged
        if currentlyHasEnchant then
            local isNewEnchant = not imbueBox.hadEnchant
            local idChanged = (oldEnchantID and newEnchantID and oldEnchantID ~= newEnchantID)
            local spellChanged = (imbueBox.lastPrintedSpell ~= currentSelectedSpell)
            
            if isNewEnchant or idChanged or spellChanged then
                -- Print the vibrant electric blue notification text
                print(string.format("|cff00aaffCysTotems: %s applied!|r", currentSelectedSpell))
                -- Cache the current spell name to prevent duplicates on passive inventory updates
                imbueBox.lastPrintedSpell = currentSelectedSpell
            end
        else
            -- Reset the tracking variables clear if the enchant drops completely
            imbueBox.lastPrintedSpell = nil
        end
        
        -- Save the baseline state for the next event loop check
        imbueBox.hadEnchant = currentlyHasEnchant



end
end)
-- Smart Update Timer (0.3s loop)
C_Timer.NewTicker(0.3, function()
UpdateLayoutAndTotems()
UpdateImbue()
end)
end,
})
