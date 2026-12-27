--------------------------------------------------------------------------------
-- Cys's UI - Missing list
--
-- Between pulls (and on a ready check) a short list of what is missing, in the same spot as the warnings:
--   * group buffs: you can cast it (how many people lack it, hover for names), or someone else can and you lack it
--   * flask (when you carry one) and buff food, in raids
--   * healing and mana potions and your class's reagents running low (once you have carried a few)
--   * worn or broken gear
-- (Battle Shout is not on it: it needs rage, so it has its own line during a fight.)
-- Only what is missing shows, nothing missing = nothing on screen. Never in combat. Works for any class.
-- Settings: /cui -> Warnings. The Buff Helper and the Consumable Bar are the ones you click.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

local ALL = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }
local CASTERS = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "SHAMAN", "WARLOCK" }   -- classes that use mana
local SPIRIT = { "DRUID", "MAGE", "PALADIN", "PRIEST", "SHAMAN", "WARLOCK" }

local function Set(list) local s = {} for _, v in ipairs(list) do s[v] = true end return s end

-- key, label, icon spell id, who can cast it, who needs it (names and ranks: CysUICompat.BUFFS)
local BUFFS = {
    { key = "fort", label = "Fortitude", icon = 1243,
      casters = Set({ "PRIEST" }), needs = Set(ALL) },
    { key = "motw", label = "Mark", icon = 1126,
      casters = Set({ "DRUID" }), needs = Set(ALL) },
    { key = "int", label = "Intellect", icon = 1459,
      casters = Set({ "MAGE" }), needs = Set(CASTERS) },
    { key = "spirit", label = "Spirit", icon = 14752,
      casters = Set({ "PRIEST" }), needs = Set(SPIRIT) },
}

-- reagents by class: item ids, what counts as low
local REAGENTS = {
    SHAMAN = { { id = 17030, low = 3 } },                              -- Ankh
    PRIEST = { { id = 17029, low = 10 }, { id = 17028, low = 10 } },   -- Sacred Candle, Holy Candle
    MAGE = { { id = 17020, low = 10 } },                               -- Arcane Powder
    PALADIN = { { id = 21177, low = 20 }, { id = 17033, low = 3 } },   -- Symbol of Kings, Symbol of Divinity
    DRUID = { { id = 17026, low = 10 }, { id = 17021, low = 10 } },    -- Wild Thornroot, Wild Berries
    ROGUE = { { id = 5140, low = 5 } },                                -- Flash Powder
}
local POTION_LOW = 3

local DEFAULTS = { fort = true, motw = true, int = true, spirit = false, food = true, supplies = true,
    gear = true, where = "instance", ready = "on" }
local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.missingBuffs = CysUIDB.missingBuffs or {}
    local db = CysUIDB.missingBuffs
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    return db
end
CUI.MissingDB = DB

-- true = has it, false = doesn't, nil = the game won't say (treated as "has it", so nobody is flagged by mistake)
local function HasBuff(unit, key)
    local b = CysUICompat.BUFFS[key]
    return CysUICompat.HasBuff(unit, b.names, b.ids)
end

local function GroupUnits()
    local units = { "player" }
    if IsInRaid and IsInRaid() then
        units = {}
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
    end
    return units
end
CUI.GroupBuffs, CUI.GroupUnits = BUFFS, GroupUnits -- the Ready Check Window uses the same lists

--------------------------------------------------------------------------------
-- Supplies: how many healing / mana potions are in your bags. Also used by the "last potion" warning.
-- unsure = there is an item the game hasn't told us about yet, so a low count may be wrong.
--------------------------------------------------------------------------------
local Cn = C_Container
local ItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local ItemIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local supplies = { icon = {} }
function CUI.CountSupplies()
    supplies.hpot, supplies.mpot, supplies.unsure = 0, 0, false
    local CB = CUI.ConsumeBar
    if not (CB and CB.KindOf and Cn and Cn.GetContainerNumSlots) then return supplies end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, Cn.GetContainerNumSlots(bag) or 0 do
            local info = Cn.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id then
                local kind = CB.KindOf(id, info.hyperlink and info.hyperlink:match("%[(.-)%]") or info.itemName)
                if kind == "hpot" or kind == "mpot" then
                    supplies[kind] = supplies[kind] + (tonumber(info.stackCount) or 1)
                    supplies.icon[kind] = info.iconFileID
                elseif kind == nil then
                    supplies.unsure = true
                end
            end
        end
    end
    return supplies
end

--------------------------------------------------------------------------------
-- What is missing right now: a list of { icon, label, detail, red, names }, and whether a buff couldn't be read
--------------------------------------------------------------------------------
local SETTLE = 2        -- a buff has to be gone this long before it is listed (zoning, a buff being replaced)
local goneSince = {}    -- [buff key] = when it was first seen missing
local Soon
local function Collect(now)
    local unsure = false
    local db = DB()
    local out = {}
    local function Add(icon, label, detail, red, names)
        out[#out + 1] = { icon = icon, label = label, detail = detail, red = red, names = names }
    end
    local _, myClass = UnitClass("player")

    local units = GroupUnits()
    local function Gone(b, ...)
        local t = GetTime()
        goneSince[b.key] = goneSince[b.key] or t
        if now or t - goneSince[b.key] >= SETTLE then Add(...) else Soon(SETTLE) end
    end
    for _, b in ipairs(BUFFS) do
        local gone = false
        -- a Druid's own strip already shows who needs Mark
        local strip = b.key == "motw" and CUI.DruidBuffs and CUI.DruidBuffs.CoversMark()
        if db[b.key] and not strip then
            local anyCaster = false
            for _, u in ipairs(units) do
                local _, c = UnitClass(u)
                if c and b.casters[c] and UnitIsConnected(u) then anyCaster = true; break end
            end
            if anyCaster then
                local icon = (GetSpellTexture and GetSpellTexture(b.icon)) or "Interface\\Icons\\INV_Misc_QuestionMark"
                if b.casters[myClass] then
                    local names, onlyMe = {}, true
                    for _, u in ipairs(units) do
                        local _, c = UnitClass(u)
                        if c and b.needs[c] and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and UnitIsVisible(u) then
                            local has = HasBuff(u, b.key)
                            if has == nil then
                                unsure = true
                            elseif has == false then
                                names[#names + 1] = UnitName(u)
                                if not UnitIsUnit(u, "player") then onlyMe = false end
                            end
                        end
                    end
                    if #names > 0 then
                        gone = true
                        Gone(b, icon, b.label, onlyMe and "you" or #names == 1 and "1 misses it" or #names .. " miss it", nil, names)
                    end
                elseif b.needs[myClass] then
                    local has = HasBuff("player", b.key)
                    if has == nil then
                        unsure = true
                    elseif has == false then
                        gone = true
                        Gone(b, icon, b.label, "you")
                    end
                end
            end
        end
        if not gone then goneSince[b.key] = nil end
    end

    local CB = CUI.ConsumeBar
    if db.food and IsInRaid() and CB and CB.Missing then
        local flask, fIcon, has = CB.Missing("flask")
        if flask and has then Add(fIcon, "Flask", "not on") end -- no flask with you: nobody needs to hear about it
        local food, eIcon = CB.Missing("food")
        if food then Add(eIcon, "Buff food", "not on") end
    end

    if db.supplies then
        CysUICharDB = CysUICharDB or {}
        CysUICharDB.missSeen = CysUICharDB.missSeen or {}
        local seen = CysUICharDB.missSeen
        local function Low(key, n, low, label, icon)
            if n >= low then seen[key] = true
            elseif seen[key] then Add(icon, label, n == 0 and "none left" or n .. " left", n == 0) end
        end
        local s = CUI.CountSupplies()
        local function LowPot(key, ...)
            if s.unsure and s[key] < POTION_LOW then unsure = true return end -- can't tell yet: no false alarm
            Low(key, s[key], POTION_LOW, ...)
        end
        LowPot("hpot", "Healing pot", s.icon.hpot or "Interface\\Icons\\INV_Potion_54")
        local mana = UnitPowerMax and UnitPowerMax("player", 0)
        if type(mana) == "number" and not Secret(mana) and mana > 0 then
            LowPot("mpot", "Mana pot", s.icon.mpot or "Interface\\Icons\\INV_Potion_76")
        end
        for _, r in ipairs(REAGENTS[myClass] or {}) do
            Low("r" .. r.id, ItemCount and ItemCount(r.id) or 0, r.low, "Reagents", ItemIcon and ItemIcon(r.id) or "Interface\\Icons\\INV_Misc_Bag_10")
        end
    end

    if db.gear and CUI.Durability and CUI.Durability.Worst then
        local g = CUI.Durability.Worst()
        if g then
            Add(GetInventoryItemTexture("player", g.slot) or "Interface\\Icons\\Trade_BlackSmithing", g.name,
                g.pct == 0 and "broken" or g.pct .. "% left", true, g.all)
        end
    end
    return out, unsure
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------
local MAX_CHIPS = 8
local GOLD, YELLOW, ORANGE, WHITE = { 0.910, 0.710, 0.290 }, { 0.949, 0.769, 0.227 }, { 1, 0.541, 0.169 }, { 0.95, 0.95, 0.95 }
local frame, chips = nil, {}

local function Shadow(fs) fs:SetShadowColor(0, 0, 0, 0.9); fs:SetShadowOffset(1, -1) return fs end

local function Build()
    if frame then return frame end
    local spot = CUI.WarnSpot()
    frame = CreateFrame("Frame", "CysMissingFrame", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(200, 92)
    frame:SetPoint("TOP", spot, "TOP", 0, 0)
    local out = W.Texture(frame, "BACKGROUND", { 0.235, 0.259, 0.298, 0.6 }, -3)
    out:SetPoint("TOPLEFT", -1, 1); out:SetPoint("BOTTOMRIGHT", 1, -1)
    W.Texture(frame, "BACKGROUND", { 0, 0, 0, 1 }, -2):SetAllPoints()
    local ink = W.Texture(frame, "BACKGROUND", { 0.043, 0.051, 0.063, 0.92 }, -1)
    ink:SetPoint("TOPLEFT", 1, -1); ink:SetPoint("BOTTOMRIGHT", -1, 1)
    frame.title = Shadow(W.Text(frame, 15, GOLD, "LEFT"))
    frame.title:SetPoint("LEFT", frame, "TOPLEFT", 10, -14)
    frame.right = Shadow(W.Text(frame, 14, { 0.725, 0.741, 0.773 }, "RIGHT"))
    frame.right:SetPoint("RIGHT", frame, "TOPRIGHT", -10, -14)
    local rule = W.Texture(frame, "BORDER", { 0.118, 0.137, 0.169 })
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 1, -27); rule:SetPoint("TOPRIGHT", -1, -27)
    frame:Hide()
    return frame
end

local function Chip(i)
    local c = chips[i]
    if c then return c end
    c = CreateFrame("Frame", nil, frame)
    c:SetSize(86, 76)
    local edge = W.Texture(c, "BORDER", { 0, 0, 0, 1 })
    edge:SetSize(40, 40)
    edge:SetPoint("TOP", 0, 0)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(38, 38)
    c.icon:SetPoint("TOP", 0, -1)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.label = Shadow(W.Text(c, 14, WHITE, "CENTER"))
    c.label:SetPoint("TOP", 0, -44)
    c.detail = Shadow(W.Text(c, 13, YELLOW, "CENTER"))
    c.detail:SetPoint("TOP", 0, -60)
    -- names on hover; clicks go through to the game
    c:EnableMouse(true)
    if c.SetMouseClickEnabled then c:SetMouseClickEnabled(false) end
    c:SetScript("OnEnter", function(self)
        if not self.names or #self.names == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self.label:GetText() or "", 1, 0.82, 0)
        GameTooltip:AddLine(table.concat(self.names, ", "), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chips[i] = c
    return c
end

-- the warnings come first; the list sits under whatever lines are up
function CUI.MissingPlace(y)
    if frame then
        frame:ClearAllPoints()
        frame:SetPoint("TOP", CUI.WarnSpot(), "TOP", 0, -(y or 0))
    end
end

local function Draw(list, title, right)
    Build()
    local n = math.min(#list, MAX_CHIPS)
    local w = 86
    for i = 1, n do
        local it, c = list[i], Chip(i)
        c.icon:SetTexture(it.icon)
        c.label:SetText(it.label)
        c.detail:SetText(it.detail)
        local col = it.red and ORANGE or YELLOW
        c.detail:SetTextColor(col[1], col[2], col[3])
        c.names = it.names
        w = math.max(w, math.ceil(math.max(c.label:GetStringWidth(), c.detail:GetStringWidth())) + 14)
    end
    frame.title:SetText(title)
    frame.right:SetText(right)
    -- the title line can be the widest thing when one icon is left
    local need = math.ceil(frame.title:GetStringWidth() + frame.right:GetStringWidth()) + 44
    local width = math.max(n * w + 12, need)
    local left = (width - n * w) / 2
    for i = 1, n do
        chips[i]:SetWidth(w)
        chips[i]:ClearAllPoints()
        chips[i]:SetPoint("TOPLEFT", frame, "TOPLEFT", left + (i - 1) * w, -37)
        chips[i]:Show()
    end
    for i = n + 1, #chips do chips[i]:Hide() end
    frame:SetSize(width, 37 + 76 + 6)
    CUI.MissingPlace(CUI.warnBottom or 0)
    frame:Show()
end

--------------------------------------------------------------------------------
-- When
--------------------------------------------------------------------------------
local started, fighting, testing = false, false, false
local readyUntil, readyAsked = 0, false

local function InPlace()
    local db = DB()
    local where = db.where
    if where == "off" then return false end
    local inInst, kind = IsInInstance()
    if kind == "pvp" or kind == "arena" then return false end
    if where == "raid" then return inInst and kind == "raid" or false end
    if where == "group" then return (IsInGroup() or (inInst and (kind == "party" or kind == "raid"))) and true or false end
    return inInst and (kind == "party" or kind == "raid") or false
end

local function Active()
    if not started or fighting or InCombatLockdown() or UnitIsDeadOrGhost("player") then return false end
    return GetTime() < readyUntil or InPlace()
end
-- the gear line asks this: while the list is up, it says it for them
function CUI.MissingShows(what) return Active() and DB()[what] and true or false end

local wasActive
local function Update()
    if testing then return end
    local on = Active()
    if on ~= wasActive then
        wasActive = on
        if CUI.Durability then CUI.Durability.Update() end
    end
    if not on then wipe(goneSince); if frame then frame:Hide() end return end
    local ready = GetTime() < readyUntil
    local list, unsure = Collect(ready)
    if #list == 0 then
        if frame then frame:Hide() end
        if ready and readyAsked and not unsure then -- buffs it can't read: no "nothing missing" either
            CUI.Warn("ready", { size = "small", kind = "ready", color = "green", icon = "Interface\\Icons\\Spell_Holy_PowerWordShield", hold = 5, text = "Ready check, nothing missing" })
        end
        readyAsked = false
        return
    end
    readyAsked = false
    if ready then Draw(list, "Ready check", "still missing " .. #list) else Draw(list, "Missing", tostring(#list)) end
end
Update = CysUICompat.Guard("Missing list", Update)
CUI.MissingRefresh = function() if started then Update() end end

local pending
function Soon(wait)
    if pending then return end
    pending = true
    C_Timer.After(wait or 1, function() pending = false; Update() end)
end

function CUI.MissingTest()
    if InCombatLockdown() then return end
    testing = true
    Draw({
        { icon = (GetSpellTexture and GetSpellTexture(1243)) or "Interface\\Icons\\Spell_Holy_WordFortitude", label = "Fortitude", detail = "6 miss it" },
        { icon = "Interface\\Icons\\INV_Misc_Food_64", label = "Buff food", detail = "not on" },
        { icon = "Interface\\Icons\\INV_Potion_54", label = "Healing pot", detail = "2 left" },
        { icon = "Interface\\Icons\\INV_Chest_Chain_15", label = "Chest", detail = "18% left", red = true },
    }, "Missing", "4")
    C_Timer.After(6, function()
        testing = false
        if frame then frame:Hide() end
        Update()
    end)
end

local ev
local function Enable()
    if ev then return end
    DB()
    Build()
    started = true
    ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD", "UNIT_AURA",
                         "BAG_UPDATE_DELAYED", "READY_CHECK", "READY_CHECK_FINISHED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event, unit, secs)
        if event == "UNIT_AURA" then
            if not frame or not Active() then return end
            if unit ~= "player" and not (type(unit) == "string" and (unit:find("^party") or unit:find("^raid"))) then return end
        elseif event == "PLAYER_REGEN_DISABLED" then
            fighting = true
            testing = false
            Update() -- gone at once when the fight starts
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            fighting = false
        elseif event == "PLAYER_ENTERING_WORLD" then
            fighting = UnitAffectingCombat("player") and true or false
        elseif event == "READY_CHECK" then
            if DB().ready ~= "off" then
                readyUntil = GetTime() + (tonumber(CysUICompat.Plain(secs)) or 30)
                readyAsked = true
                Update()
            end
            return
        elseif event == "READY_CHECK_FINISHED" then
            readyUntil = 0
        end
        Soon()
    end)
    C_Timer.NewTicker(5, Update)
end

CUI:RegisterModule({
    key = "missingbuffs",
    name = "Missing List",
    addon = "CysUI",
    desc = "Between pulls and on a ready check: the buffs, flask, food, potions and repairs you are missing, in one short list in the Warnings spot. Nothing missing, nothing on screen.",
    onEnable = Enable,
    open = function() CUI:OpenConfig("Warnings") end,
})
