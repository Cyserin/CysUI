--------------------------------------------------------------------------------
-- Cys's UI - Fishing
--
-- Fishing mode: your pole goes on, one key casts and reels in, and your weapons come back when you walk away.
--   * It starts by itself when you press Fishing without a pole on, or put a pole on. Also /cysfish, CysUI Home, or a
--     key of your own (Options > Keybindings > AddOns).
--   * The key is only taken while fishing mode is on, you stand still and are out of combat. Line in: a click on a secure button
--     (lure if you want one, then the cast). Line out: the game's own Interact key, with its reach widened until the
--     line is in again.
--   * Attacked: your weapons go back on by themselves if the game allows it. If not, a button shows.
-- Per character, in CysUICharDB.fishing: last = the weapons you wore before the pole, owed = they still have to come
-- back (survives a /reload and a logout), cvars = game settings to put back.
--------------------------------------------------------------------------------
BINDING_NAME_CYSUI_FISHING = "CysUI Fishing mode"

CysUI:RegisterModule({
    key = "fishing", name = "Fishing",
    desc = "Puts your fishing pole on, casts and reels in with one key, and puts your weapons back when you walk away.",
    open = function() CysUI:OpenConfig("Fishing") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret
local floor, max, min, format = math.floor, math.max, math.min, string.format

local F = {}
CUI.Fishing = F

CysUIDB.fishing = CysUIDB.fishing or {}
local db = CysUIDB.fishing
for k, v in pairs({ key = "SPACE", auto = true, away = 4, lure = "off", loot = true, card = true }) do if db[k] == nil then db[k] = v end end
CysUICharDB.fishing = CysUICharDB.fishing or {}
local me = CysUICharDB.fishing

local MH, OH = 16, 17
local DOUBLE = "DOUBLE" -- double right-click. Shift, Ctrl or Alt alone can't be a key: tested on Forever, the game ignores it
local FISHING_IDS = { 131474, 131476, 7620, 7731, 7732, 18248 }
local THEIRS = "ForeverFishing" -- does the same: ours does nothing while it runs
-- lure = { item, fishing skill it adds }, best first
local LURES = { { 34861, 100 }, { 6533, 100 }, { 7307, 75 }, { 6532, 75 }, { 6811, 50 }, { 6530, 50 }, { 6529, 25 } }
local LURE_TIME = 6         -- a lure takes about this long to go on
local DOUBLE_TIME = 0.4

local on, line, fighting    -- fishing mode; the line is in the water; in combat
local lineEnds, lineFrom
local poleSeen              -- the pole was in your hand since fishing mode started
local moving, still = 0, 0
local walking
local changing = 0          -- until then, gear changes are ours
local lureAt, lureTries = 0, 0
local caught = 0
local ready                 -- a moment after the loading screen, when gear and bags are known
local test                  -- the example card
local keyOwner = CreateFrame("Frame")
local button, weapons, card
local Paint, Bind

local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local function Theirs() return IsLoaded and IsLoaded(THEIRS) and true or false end

local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v
end
local function Say(text) CUI:Print("Fishing: " .. text) end

--------------------------------------------------------------------------------
-- The Fishing spell and skill
--------------------------------------------------------------------------------
local function SpellName(id)
    local info = C_Spell and C_Spell.GetSpellName or GetSpellInfo
    return Ask(info, id)
end
local spellName
local function FishingName()
    if not spellName then
        for _, id in ipairs(FISHING_IDS) do
            spellName = SpellName(id)
            if spellName and spellName ~= "" then break end
            spellName = nil
        end
    end
    return spellName or "Fishing"
end
local function IsFishing(id)
    if Secret(id) or not id then return false end
    for _, f in ipairs(FISHING_IDS) do if f == id then return true end end
    return SpellName(id) == FishingName()
end
local function Skill()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
    local ok, _, _, _, fishing = pcall(GetProfessions)
    if not ok or not fishing then return nil end
    local ok2, _, _, have, top, _, _, _, extra = pcall(GetProfessionInfo, fishing)
    if not ok2 or Secret(have) or type(have) ~= "number" then return nil end
    return have, top, type(extra) == "number" and not Secret(extra) and extra or 0
end

--------------------------------------------------------------------------------
-- Pole and weapons
--------------------------------------------------------------------------------
local Instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local ItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local EquipByName = (C_Item and C_Item.EquipItemByName) or EquipItemByName
local isPole = {}
local function IsPole(id)
    if not id then return false end
    if isPole[id] == nil then
        local ok, _, _, _, _, _, class, sub = pcall(Instant, id)
        if not ok or not class then return false end
        isPole[id] = class == 2 and sub == 20
    end
    return isPole[id]
end
local function PoleOn() return IsPole(GetInventoryItemID("player", MH)) end

-- "Equip: Increased Fishing +20" -> 20
local function PoleBonus(bag, slot)
    local data = C_TooltipInfo and C_TooltipInfo.GetBagItem and Ask(C_TooltipInfo.GetBagItem, bag, slot)
    local best = 0
    for _, l in ipairs(data and data.lines or {}) do
        local text = l.leftText
        if not Secret(text) and type(text) == "string" and text:find(FishingName(), 1, true) then
            best = max(best, tonumber(text:match("%+(%d+)")) or 0)
        end
    end
    return best
end
local function BestPole()
    local link, score
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local id = C_Container.GetContainerItemID(bag, slot)
            if IsPole(id) then
                local s = PoleBonus(bag, slot)
                if not score or s > score then link, score = C_Container.GetContainerItemLink(bag, slot) or id, s end
            end
        end
    end
    return link
end

local function Snapshot()
    if PoleOn() or not ready then return end
    me.last = { mh = GetInventoryItemID("player", MH), mhLink = GetInventoryItemLink("player", MH),
        oh = GetInventoryItemID("player", OH), ohLink = GetInventoryItemLink("player", OH) }
end

local function PutPoleOn()
    if PoleOn() or InCombatLockdown() then return PoleOn() end
    local pole = BestPole()
    if not pole then return false end
    if GetTime() >= changing then Snapshot() end
    me.owed = me.last and me.last.mh and true or nil
    changing = GetTime() + 1.5
    pcall(EquipByName, pole, MH)
    return true
end

-- your weapons back on: main hand first, then the off hand once the pole is out of the way
local backRun = 0
local function PutWeaponsBack(after)
    local last = me.last
    if not me.owed or not last or not last.mh then me.owed = nil if after then after() end return end
    backRun = backRun + 1
    local run, tries = backRun, 0
    local function Step()
        if run ~= backRun then return end
        local mh, oh = GetInventoryItemID("player", MH), GetInventoryItemID("player", OH)
        if mh == last.mh and (not last.oh or oh == last.oh) then
            me.owed = nil
            changing = GetTime() + 0.5
            if after then after() end
            Paint()
            return
        end
        tries = tries + 1
        if tries > 8 then
            if after then after() end
            if not fighting then
                Say((Ask(ItemCount, last.mh) or 0) == 0 and "your weapon isn't in your bags any more, so the pole stays on."
                    or "your weapons didn't go back on. Is there a free bag slot?")
                me.owed = nil
            end
            return
        end
        changing = GetTime() + 1.5
        if mh ~= last.mh then pcall(EquipByName, last.mhLink or last.mh, MH)
        else pcall(EquipByName, last.ohLink or last.oh, OH) end
        C_Timer.After(0.5, Step)
    end
    Step()
end

-- for Upgrade: compare with your own weapons while the pole is on
function F.WornLink(slot)
    if me.owed and me.last and PoleOn() then
        if slot == MH then return me.last.mhLink end
        if slot == OH then return me.last.ohLink end
    end
    return GetInventoryItemLink("player", slot)
end

--------------------------------------------------------------------------------
-- The game's Interact reach, wider while the line is out
--------------------------------------------------------------------------------
local GetVar, SetVar = (C_CVar and C_CVar.GetCVar) or GetCVar, (C_CVar and C_CVar.SetCVar) or SetCVar
local function Reach(wide)
    if wide then
        if InCombatLockdown() then return end
        local saved = me.cvars or {}
        local function Need(name, value, atLeast)
            local now = Ask(GetVar, name)
            local n = tonumber(now)
            if not n or (atLeast and n >= value) or n == value then return end
            if pcall(SetVar, name, tostring(value)) and saved[name] == nil then saved[name] = now end
        end
        Need("SoftTargetInteract", 3)
        Need("SoftTargetInteractArc", 2, true)
        Need("SoftTargetInteractRange", 30, true)
        Need("SoftTargetIconGameObject", 1)
        me.cvars = next(saved) and saved or nil
    elseif me.cvars and not InCombatLockdown() then
        for name, value in pairs(me.cvars) do pcall(SetVar, name, value) end
        me.cvars = nil
    end
end

--------------------------------------------------------------------------------
-- The key
--------------------------------------------------------------------------------
local function KeyName() return db.key == DOUBLE and "Double right-click" or (GetBindingText and GetBindingText(db.key)) or db.key end
local function SetKey(k)
    if line then SetOverrideBinding(keyOwner, true, k, "INTERACTTARGET")
    else SetOverrideBindingClick(keyOwner, true, k, "CysFishingButton", "LeftButton") end
end
Bind = function()
    if InCombatLockdown() then return end
    ClearOverrideBindings(keyOwner)
    if not on or fighting or db.key == DOUBLE or (walking and not line) then return end -- on the move it is your normal key
    SetKey(db.key)
    if db.key == "SPACE" then SetOverrideBinding(keyOwner, true, "SHIFT-SPACE", "JUMP") end
end

local function LureOn()
    if type(GetWeaponEnchantInfo) ~= "function" then return true end
    local ok, has, left = pcall(GetWeaponEnchantInfo)
    if not ok or Secret(has) then return true end
    return has and true or false, not Secret(left) and type(left) == "number" and left / 1000 or nil
end
local function PickLure()
    local usable = (C_Item and C_Item.IsUsableItem) or IsUsableItem
    local best
    for _, l in ipairs(LURES) do
        if (Ask(ItemCount, l[1]) or 0) > 0 and Ask(usable, l[1]) ~= false then
            if db.lure == "best" then return l[1] end
            best = l[1] -- "small": the weakest one first
        end
    end
    return best
end

-- what this press does
local function NextStep()
    if Ask(UnitCastingInfo, "player") then return "" end
    if not PoleOn() then
        if PutPoleOn() then return "" end
    elseif db.lure ~= "off" and lureTries < 2 and not LureOn() then
        if GetTime() - lureAt < LURE_TIME then return "" end
        local lure = PickLure()
        if lure then
            lureAt, lureTries = GetTime(), lureTries + 1
            return format("/use item:%d\n/use %d", lure, MH)
        end
    end
    return "/cleartarget\n/cast " .. FishingName() -- with a target, Interact could go to that instead of the bobber
end
local function WeaponMacro()
    local last = me.last
    if not me.owed or not last or not last.mh then return "" end
    return format("/equipslot %d item:%d", MH, last.mh) .. (last.oh and format("\n/equipslot %d item:%d", OH, last.oh) or "")
end

local function BuildButtons()
    button = CreateFrame("Button", "CysFishingButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(1, 1)
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", -50, -50) -- off screen; only the key clicks it
    button:RegisterForClicks("AnyDown")
    button:SetAttribute("useOnKeyDown", true)
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "")
    button:SetScript("PreClick", function(self)
        if InCombatLockdown() then return end
        self:SetAttribute("macrotext", on and not fighting and NextStep() or "")
    end)

    -- in a fight, only while the pole is still in your hand
    weapons = CreateFrame("Button", "CysFishingWeapons", UIParent, "SecureActionButtonTemplate")
    weapons:SetSize(170, 40)
    weapons:SetPoint("CENTER", UIParent, "CENTER", 0, 130)
    weapons:SetFrameStrata("HIGH")
    weapons:RegisterForClicks("AnyDown")
    weapons:SetAttribute("useOnKeyDown", true)
    weapons:SetAttribute("type", "macro")
    weapons:Hide()
    W.Texture(weapons, "BACKGROUND", { 0.043, 0.051, 0.063, 0.95 }):SetAllPoints()
    W.Border(weapons, 1, T.border, "BORDER")
    weapons.icon = weapons:CreateTexture(nil, "ARTWORK")
    weapons.icon:SetSize(30, 30)
    weapons.icon:SetPoint("LEFT", 5, 0)
    weapons.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local text = W.Text(weapons, 14, { 1, 1, 1 })
    text:SetPoint("LEFT", weapons.icon, "RIGHT", 10, 0)
    text:SetText("Weapons back on")
end

-- the button shows by the game's own check, because nothing of ours may show it during a fight
local driven
local function Drive(want)
    if InCombatLockdown() or driven == want then return end
    driven = want
    if want and type(RegisterStateDriver) == "function" then
        local kind = Ask((C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo, 2, 20) or "Fishing Poles"
        weapons:SetAttribute("macrotext", WeaponMacro())
        local _, _, _, _, icon = Instant(me.last.mh)
        weapons.icon:SetTexture(icon or 134400)
        RegisterStateDriver(weapons, "visibility", "[combat,equipped:" .. kind .. "] show; hide")
    else
        if type(UnregisterStateDriver) == "function" then UnregisterStateDriver(weapons, "visibility") end
        weapons:Hide()
    end
end

--------------------------------------------------------------------------------
-- Double right-click: the first click readies the second one, for a moment
--------------------------------------------------------------------------------
local rightAt, rightX, rightY, armed = 0, 0, 0, nil
local function OverWorld()
    if type(GetMouseFoci) == "function" then
        local list = Ask(GetMouseFoci)
        local top = list and list[1]
        return top == nil or top == WorldFrame
    end
    return true
end
local function RightClick(down)
    if not on or fighting or db.key ~= DOUBLE or InCombatLockdown() then return end
    local x, y = GetCursorPosition()
    if down then
        rightAt, rightX, rightY = GetTime(), x, y
        return
    end
    if armed then -- that was the second click
        armed = nil
        ClearOverrideBindings(keyOwner)
        return
    end
    if GetTime() - rightAt > 0.3 or math.abs(x - rightX) + math.abs(y - rightY) > 12 or not OverWorld() then return end
    local mine = {}
    armed = mine
    SetKey("BUTTON2")
    C_Timer.After(DOUBLE_TIME, function()
        if armed ~= mine then return end
        armed = nil
        if not InCombatLockdown() then ClearOverrideBindings(keyOwner) end
    end)
end

--------------------------------------------------------------------------------
-- Fishing mode on / off
--------------------------------------------------------------------------------
local told
local function Start(byHand)
    if on or fighting or not ready then return end
    if Theirs() then return "Forever Fishing is running, so Cys's UI leaves fishing to it." end
    if InCombatLockdown() then return "Fishing mode can't start during a fight." end
    if byHand and not PoleOn() and not BestPole() then return "There is no fishing pole in your bags." end
    on, moving, still, lureTries, lureAt, caught, poleSeen = true, 0, 0, 0, 0, 0, PoleOn()
    if not line then PutPoleOn() end
    if PoleOn() and me.last and me.last.mh then me.owed = true end
    Drive(me.owed and true or nil)
    Bind()
    if not told then
        told = true
        Say((KeyName():gsub("^%l", string.upper)) .. " casts and reels in. " .. (db.away > 0 and "Walk away to stop." or "/cysfish stops it."))
    end
    Paint()
end

-- keep = you changed the weapon yourself: leave it
local function Stop(keep)
    if not on then return end
    on, line, armed = nil, nil, nil
    Bind()
    Reach(false)
    Drive(nil)
    if keep then me.owed = nil; backRun = backRun + 1 else PutWeaponsBack() end
    Paint()
end

function F.Toggle()
    local text
    if on then Stop() else text = Start(true) end
    return text
end
function F.Press()
    local text = F.Toggle()
    if text then CUI:Print(text) end
end
function F.Live()
    if on then return "On: " .. KeyName() .. " casts" end
    local have, top = Skill()
    return have and format("Skill %d of %d", have, top or have) or nil
end
function F.On() return on and true or false end

local function Tick()
    if test or not on then return end
    if fighting then Paint() return end
    if (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return end
    if Ask(IsMounted) or Ask(UnitOnTaxi, "player") then Stop() return end
    if db.away > 0 and not line then
        if Ask(IsPlayerMoving) then moving, still = moving + 0.25, 0 else still = still + 0.25 end
        if still > 2 then moving = 0 end -- a few steps along the water don't count
        if moving >= db.away then Stop() return end
    end
    Paint()
end

--------------------------------------------------------------------------------
-- The card
--------------------------------------------------------------------------------
local CARD_W, CARD_H = 270, 72
local EDGE, INK = { 0.118, 0.137, 0.169, 1 }, { 0.043, 0.051, 0.063, 0.9 }
local WHITE, GREEN, GREY, BLUE = { 0.95, 0.95, 0.95 }, { 0.31, 0.84, 0.42 }, W.GREY, { 0.184, 0.482, 1 }

local function BuildCard()
    card = CreateFrame("Frame", "CysFishingCard", UIParent)
    card:SetSize(CARD_W, CARD_H)
    card:SetPoint("CENTER", UIParent, "CENTER", 0, 190)
    card:SetFrameStrata("MEDIUM")
    card:Hide()
    CUI:RegisterMovable(card, "fishing", "Fishing", { point = "CENTER", x = 0, y = 190 })
    local out = W.Texture(card, "BACKGROUND", EDGE, -3)
    out:SetPoint("TOPLEFT", -1, 1); out:SetPoint("BOTTOMRIGHT", 1, -1)
    W.Texture(card, "BACKGROUND", { 0, 0, 0, 1 }, -2):SetAllPoints()
    local ink = W.Texture(card, "BACKGROUND", INK, -1)
    ink:SetPoint("TOPLEFT", 1, -1); ink:SetPoint("BOTTOMRIGHT", -1, 1)
    local function Line(size, color, justify, y, x)
        local t = W.Text(card, size, color, justify)
        t:SetShadowColor(0, 0, 0, 0.9); t:SetShadowOffset(1, -1)
        t:SetPoint(justify == "RIGHT" and "TOPRIGHT" or "TOPLEFT", justify == "RIGHT" and -(x or 9) or 9, y)
        return t
    end
    card.name = Line(13, GREY, "LEFT", -8)
    card.skill = Line(13, WHITE, "RIGHT", -8, 28)
    local close = CreateFrame("Button", nil, card)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -5, -5)
    close.text = W.CloseGlyph(close, GREY, true)
    close:SetScript("OnClick", function() Stop() end)
    close:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:SetText("Stop fishing: your weapons go back on")
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local track = W.Texture(card, "BORDER", { 0.09, 0.106, 0.13, 1 })
    track:SetPoint("TOPLEFT", 9, -27); track:SetSize(CARD_W - 18, 18)
    card.fill = W.Texture(card, "ARTWORK", { BLUE[1], BLUE[2], BLUE[3], 0.75 })
    card.fill:SetPoint("TOPLEFT", 9, -27); card.fill:SetHeight(18)
    card.text = W.Text(card, 13, WHITE, "CENTER")
    card.text:SetPoint("CENTER", track, "CENTER", 0, 0)
    card.text:SetShadowColor(0, 0, 0, 0.9); card.text:SetShadowOffset(1, -1)
    card.lure = Line(12, GREY, "LEFT", -52)
    card.caught = Line(12, GREY, "RIGHT", -52)
    card:SetScript("OnUpdate", function(self)
        local part = test and 0.6 or line and lineEnds and (lineEnds - GetTime()) / max(1, lineEnds - lineFrom) or 0
        part = max(0, min(1, part))
        self.fill:SetShown(part > 0)
        self.fill:SetWidth(max(1, (CARD_W - 18) * part))
    end)
end

Paint = function()
    if not card then return end
    if not (test or (on and db.card)) then card:Hide() return end
    local have, top, extra = Skill()
    if test then have, top, extra = have or 225, top or 300, 45 end
    local lure, left = LureOn()
    card.name:SetText("Fishing")
    card.skill:SetText(have and format("%d%s |cFFA0A7B1/ %d|r", have, extra > 0 and "|cFF4FD66B+" .. extra .. "|r" or "", top or have) or "")
    card.text:SetText(fighting and not test and (PoleOn() and "Attacked: weapons coming back" or "Attacked")
        or (line or test) and KeyName() .. " to reel in"
        or GetTime() < changing and not PoleOn() and "Putting the pole on"
        or KeyName() .. " to cast")
    if test then lure, left = true, 480 end
    if PoleOn() and lure and left then card.lure:SetText(format("Lure %d:%02d", floor(left / 60), floor(left % 60)))
    elseif test then card.lure:SetText("Lure 8:00")
    else card.lure:SetText("No lure") end
    card.caught:SetText("Caught " .. (test and 12 or caught))
    card.caught:SetTextColor(unpack((test or caught > 0) and GREEN or GREY))
    card:Show()
end

local function Test(want)
    if want == nil then want = not test end
    test = want and true or nil
    Paint()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local function LineOut()
    line = true
    moving = 0
    local ok, _, _, _, from, ends = pcall(UnitChannelInfo, "player")
    if ok and not Secret(from) and not Secret(ends) and type(from) == "number" and type(ends) == "number" then
        lineFrom, lineEnds = from / 1000, ends / 1000
    else lineFrom, lineEnds = nil, nil end
    if on then
        lureTries = min(lureTries, 1)
        Reach(true); Bind(); Paint()
    end
end
local function LineIn()
    if not line then return end
    line = nil
    if not InCombatLockdown() then
        Reach(false); Bind()
        if on and not PoleOn() then PutPoleOn() end
    end
    Paint()
end

local function FightStarts() -- comes just before the game locks buttons and keys
    fighting = true
    armed = nil
    Reach(false)
    line = nil
    if not on then return end
    ClearOverrideBindings(keyOwner)
    if me.owed then
        PutWeaponsBack() -- your key stays your own in a fight: with Space you have to be able to jump
    end
    Paint()
end
local function FightEnds()
    fighting = nil
    Reach(false)
    if driven and not on then Drive(nil) end
    if not on then
        Bind()
        if me.owed and PoleOn() then PutWeaponsBack() end
        return
    end
    -- still fishing: the next press puts the pole back on. Walk away and it's over, like always
    moving, still = 0, 0
    poleSeen = PoleOn()
    if poleSeen then backRun = backRun + 1 elseif me.owed then PutWeaponsBack() end
    Drive(PoleOn() and me.owed and true or nil)
    Bind(); Paint()
end

local gearTimer
local function GearChanged()
    if gearTimer then return end
    gearTimer = true
    C_Timer.After(0.4, function() -- both hands have settled
        gearTimer = nil
        if not ready then return end
        if PoleOn() then
            if on then
                poleSeen = true
                if not driven and me.owed and me.last and me.last.mh then Drive(true) end
            elseif db.auto and GetTime() >= changing then Start() end
        else
            if GetTime() >= changing and not fighting then
                if on and poleSeen then Stop(true) end -- a weapon you put on yourself
                Snapshot()
            end
        end
        Paint()
    end)
end

BuildButtons()
BuildCard()
local wasLayout
hooksecurefunc(CUI, "SetLayoutMode", function(_, open)
    if open then wasLayout = not test; Test(true) elseif wasLayout then wasLayout = nil; Test(false) end
end)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "LOADING_SCREEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING",
    "GLOBAL_MOUSE_DOWN", "GLOBAL_MOUSE_UP", "LOOT_READY", "PLAYER_LOGOUT" }) do pcall(ev.RegisterEvent, ev, e) end
for _, e in ipairs({ "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_FAILED" }) do ev:RegisterUnitEvent(e, "player") end
ev:SetScript("OnEvent", function(_, e, a, b, c)
    if e == "GLOBAL_MOUSE_DOWN" or e == "GLOBAL_MOUSE_UP" then
        if on and a == "RightButton" then RightClick(e == "GLOBAL_MOUSE_DOWN") end
    elseif e == "PLAYER_STARTED_MOVING" or e == "PLAYER_STOPPED_MOVING" then
        walking = e == "PLAYER_STARTED_MOVING" or nil
        if on then Bind() end
    elseif e == "UNIT_SPELLCAST_CHANNEL_START" then
        if IsFishing(c) then
            LineOut()
            if not on and db.auto then Start() end
            if on then Reach(true) end
        end
    elseif e == "UNIT_SPELLCAST_CHANNEL_STOP" then
        LineIn()
    elseif e == "UNIT_SPELLCAST_FAILED" then
        -- Fishing pressed without a pole in your hand
        if not on and db.auto and IsFishing(c) and not PoleOn() and BestPole() then Start() end
    elseif e == "LOOT_READY" then
        if on and Ask(IsFishingLoot) then
            local n = Ask(GetNumLootItems) or 0
            if n > 0 and GetTime() - (F.lootAt or -5) > 1 then
                F.lootAt = GetTime()
                caught = caught + 1
            end
            if db.loot then for i = n, 1, -1 do LootSlot(i) end end -- Shift held turns the game's own auto loot around
            Paint()
        end
    elseif e == "PLAYER_EQUIPMENT_CHANGED" then
        if a == MH or a == OH then GearChanged() end
    elseif e == "PLAYER_REGEN_DISABLED" then FightStarts()
    elseif e == "PLAYER_REGEN_ENABLED" then FightEnds()
    elseif e == "PLAYER_LOGOUT" then
        if me.cvars and not InCombatLockdown() then Reach(false) end
    elseif e == "LOADING_SCREEN_ENABLED" then
        ready = nil
    elseif e == "PLAYER_ENTERING_WORLD" then
        ready = nil
        line = nil
        Reach(false)
        C_Timer.After(1.5, function()
            ready = true
            if on then Bind() return end
            if not PoleOn() then me.owed = nil; Snapshot()
            elseif db.auto and me.owed then Start() end -- logged out or reloaded while fishing
        end)
    end
end)
C_Timer.NewTicker(0.25, Tick)

SLASH_CYSFISH1 = "/cysfish"
SlashCmdList.CYSFISH = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "test" then Test() return end
    if msg == "settings" then CUI:OpenConfig("Fishing") return end
    F.Press()
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Fishing", function(page)
    local width = 480
    W.Header(page, "Fishing", width):SetPoint("TOPLEFT", 0, -4)
    local y = -38
    local own, ownLabel
    local function PaintKey()
        local custom = db.key ~= DOUBLE and db.key ~= "SPACE"
        own:SetShown(custom or own.asking); ownLabel:SetShown(custom or own.asking)
        own:SetLabel(own.asking and "Press a key... (Esc cancels)" or custom and GetBindingText(db.key) or "")
    end
    local function UseKey(k)
        db.key = k
        Bind(); Paint()
    end
    local pick
    pick = W.Dropdown(page, 320, { { "SPACE", "Cast and reel in with: Space" }, { DOUBLE, "Cast and reel in with: Double right-click" }, { "OWN", "Cast and reel in with: A key of my own" } },
        function() return (db.key == DOUBLE or db.key == "SPACE") and db.key or "OWN" end,
        function(v)
            if v ~= "OWN" then own.Cancel(); UseKey(v); PaintKey() else own.Listen() end
        end)
    pick:SetPoint("TOPLEFT", 4, y)
    y = y - 36
    ownLabel = W.Text(page, 12, T.accent)
    ownLabel:SetPoint("TOPLEFT", 4, y - 5)
    ownLabel:SetText("My key:")
    own = W.Button(page, 220, 22, "", true)
    own:SetPoint("TOPLEFT", 70, y)
    local catcher = CreateFrame("Frame", nil, own)
    catcher:SetAllPoints()
    catcher:Hide()
    local function Done(key)
        own.asking = nil
        catcher:Hide()
        catcher:EnableKeyboard(false)
        if key then UseKey(key) end
        PaintKey()
        if pick.Refresh then pick:Refresh() end
    end
    own.Cancel = function() if own.asking then Done(nil) end end
    own.Listen = function()
        if InCombatLockdown() then return end
        own.asking = true
        PaintKey()
        catcher:Show()
        catcher:EnableKeyboard(true)
    end
    own:SetScript("OnClick", function() own.Listen() end)
    catcher:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then Done(nil) return end
        if key:find("SHIFT") or key:find("CTRL") or key:find("ALT") then return end
        Done((IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. key)
    end)
    catcher:EnableMouse(true)
    catcher:SetScript("OnMouseDown", function(_, mouse)
        local k = ({ MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" })[mouse]
        if k then Done(k) end
    end)
    catcher:SetScript("OnHide", function() if own.asking then Done(nil) end end)
    PaintKey()
    y = y - 34

    W.Dropdown(page, 320, { { 2, "Weapons back after walking: 2 seconds" }, { 4, "Weapons back after walking: 4 seconds" }, { 8, "Weapons back after walking: 8 seconds" },
        { 15, "Weapons back after walking: 15 seconds" }, { 0, "Weapons back after walking: Only when I stop it" } },
        function() return db.away end, function(v) db.away = v end):SetPoint("TOPLEFT", 4, y)
    y = y - 36
    W.Dropdown(page, 320, { { "off", "Lures: Don't use them" }, { "best", "Lures: Strongest I can use" }, { "small", "Lures: Weakest first" } },
        function() return db.lure end, function(v) db.lure, lureTries = v, 0 end):SetPoint("TOPLEFT", 4, y)
    y = y - 38
    W.Checkbox(page, "Start when I press Fishing or put a pole on", function() return db.auto end, function(v) db.auto = v end):SetPoint("TOPLEFT", 4, y)
    y = y - 26
    W.Checkbox(page, "Take the whole catch by itself", function() return db.loot end, function(v) db.loot = v end):SetPoint("TOPLEFT", 4, y)
    y = y - 26
    W.Checkbox(page, "Show the fishing card while I fish", function() return db.card end, function(v) db.card = v; Paint() end):SetPoint("TOPLEFT", 4, y)
    y = y - 38
    local tb = W.Button(page, 170, 22, "Show an example")
    tb:SetPoint("TOPLEFT", 4, y)
    tb:SetScript("OnClick", function(self)
        Test()
        self.label:SetText(test and "Hide the example" or "Show an example")
    end)
    y = y - 40
    W.Notes(page, 4, y, width, "", {
        Theirs() and "Forever Fishing is running, so Cys's UI leaves fishing to it. Switch that addon off to use this one."
            or "Stand at the water and press Fishing, or type /cysfish. Your pole goes on, and your key (Space, unless you pick another) casts. Do it again when the bobber splashes.",
        "The key only does this while you fish and stand still. Running, in a fight or after fishing it is your normal key. With Space as the key, Shift-Space jumps while you fish.",
        "Walk away, mount up or type /cysfish again, and your weapons go back on. You need a free bag slot if you carry something in your off hand.",
        "Attacked while fishing: your weapons go back on. If the game doesn't let them, press the button on your screen.",
        "Shift, Ctrl or Alt alone can't be the key: the game ignores them. Together with another key they work, like Shift-F.",
        "Move the card in Layout mode: Fishing.",
    })
end)

    end,
})
