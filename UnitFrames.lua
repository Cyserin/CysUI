--------------------------------------------------------------------------------
-- Cys's UI - Unit Frames
--
-- Our own flat frames for player, target, target of target, pet and party, built on the
-- game's secure unit-button template so clicking, targeting and showing / hiding all keep
-- working in combat. Blizzard's versions are tucked away at login (before combat can start).
--
--   * class / reaction colored health bar, power bar, level + name, health text
--   * target: buffs and debuffs with tooltips, combo points
--   * party: shown for a party, hidden in a raid (raid frames are the Raid Frames module)
--   * every frame moves / resizes / scales in layout mode (/cui layout)
--
-- Frames can only be moved or resized out of combat; layout mode refuses to open in combat.
-- If anything misbehaves: untick Unit Frames under /cui > Modules and reload.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format, floor, max, min = string.format, math.floor, math.max, math.min
local Secret, Guard = CysUICompat.Secret, CysUICompat.Guard -- WoW Forever locked values

local UF = {}
CUI.UnitFrames = UF
UF.frames = {}

local FLAT = "Interface\\Buttons\\WHITE8X8"
local function DB() return CysUIDB.unitframes end

local hidden = CreateFrame("Frame")
hidden:Hide()

--------------------------------------------------------------------------------
-- Colors and text
--------------------------------------------------------------------------------
local FALLBACK_POWER = { [0] = { 0.3, 0.5, 1 }, [1] = { 0.9, 0.2, 0.2 }, [2] = { 1, 0.5, 0.25 }, [3] = { 1, 0.9, 0.2 } }

local function PowerColor(unit)
    local t = UnitPowerType(unit)
    if t == 0 then return 0.24, 0.52, 1 end -- mana: a softer, brighter blue than the game's pure blue
    local c = PowerBarColor and PowerBarColor[t]
    if c and c.r then return c.r, c.g, c.b end
    local d = FALLBACK_POWER[t] or { 0.6, 0.6, 0.6 }
    return d[1], d[2], d[3]
end

local Flag = CysUICompat.Flag -- a locked true/false counts as false (WoW Forever)

local function UnitColor(unit)
    if UnitIsDeadOrGhost and Flag(UnitIsDeadOrGhost(unit)) then return 0.5, 0.5, 0.5 end -- dead beats class color
    if Flag(UnitIsPlayer(unit)) then
        local _, class = UnitClass(unit)
        class = CysUICompat.Plain(class)
        local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        if c then return c.r, c.g, c.b end
    end
    if UnitIsTapDenied and Flag(UnitIsTapDenied(unit)) and not Flag(UnitPlayerControlled(unit)) then return 0.5, 0.5, 0.5 end
    local reaction = UnitReaction(unit, "player")
    if Secret(reaction) then
        -- WoW Forever: the reaction is locked for this unit; fall back to attackable / friendly
        if UnitCanAttack and Flag(UnitCanAttack("player", unit)) then return 0.9, 0.2, 0.2 end
        if UnitIsFriend and Flag(UnitIsFriend("player", unit)) then return 0.3, 0.85, 0.4 end
        return 1, 0.82, 0
    end
    if not reaction then return 0.8, 0.8, 0.8 end
    if reaction <= 2 then return 0.9, 0.2, 0.2 end
    if reaction <= 4 then return 1, 0.82, 0 end
    return 0.3, 0.85, 0.4
end
UF.UnitColor = UnitColor

local function Short(n)
    if n >= 1000000 then return format("%.1fm", n / 1000000) end
    if n >= 10000 then return format("%.1fk", n / 1000) end
    return tostring(n)
end

local function HealthString(cur, mx)
    local mode = DB().healthText
    -- enemies report health as a percentage out of 100 in Classic
    if mx <= 100 then return format("%d%%", cur) end
    if mode == "value" then return Short(cur) end
    if mode == "percent" then return format("%d%%", mx > 0 and floor(cur / mx * 100 + 0.5) or 0) end
    return format("%s  |cFFFFD100%d%%|r", Short(cur), mx > 0 and floor(cur / mx * 100 + 0.5) or 0)
end

--------------------------------------------------------------------------------
-- Aura icons (target)
--------------------------------------------------------------------------------
local function GetAura(unit, index, filter)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local a = CysUICompat.AuraData(unit, index, filter)
        if a then return a.name, a.icon, a.applications, a.dispelName, a.duration, a.expirationTime end
        return
    end
    local name, icon, count, debuffType, duration, expirationTime = UnitAura(unit, index, filter)
    return name, icon, count, debuffType, duration, expirationTime
end

local AURA_SIZE, AURA_COLUMNS, AURA_ROWS = 24, 8, 2 -- size follows the "icon size" setting (UpdateAuras)

local function MakeAura(parent)
    local a = CreateFrame("Frame", nil, parent)
    a:SetSize(AURA_SIZE, AURA_SIZE)
    a.icon = a:CreateTexture(nil, "ARTWORK")
    a.icon:SetPoint("TOPLEFT", 1, -1)
    a.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    a.edges = W.Border(a, 1, T.line, "OVERLAY")
    a.count = a:CreateFontString(nil, "OVERLAY")
    a.count:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    a.count:SetPoint("BOTTOMRIGHT", 1, 0)
    a.cd = CreateFrame("Cooldown", nil, a, "CooldownFrameTemplate")
    a.cd:SetAllPoints(a.icon)
    CysUICompat.SmallCooldownText(a.cd, AURA_SIZE)
    if a.cd.SetDrawEdge then a.cd:SetDrawEdge(false) end
    a:EnableMouse(true)
    a:SetScript("OnEnter", function(self)
        if self.auraInstanceID then return CysUICompat.AuraTooltip(self, self.unit, self.auraInstanceID, self.filter) end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        pcall(GameTooltip.SetUnitAura, GameTooltip, self.unit, self.index, self.filter)
        GameTooltip:Show()
    end)
    a:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return a
end

-- Debuffs under the target frame (WoW Forever): yours big, in a set order, then everyone else's raid debuffs small.
-- Each entry is one icon spot, every rank of the spell. Spells any Warrior shares with the raid (one Sunder Armor
-- stack per mob) count from anyone; the rest only when they are yours. Debuffs of yours that are not listed follow
-- after these in the game's order, so a class without a list simply shows all of its own.
local MY_DEBUFFS = {
    WARRIOR = {
        { any = true, ids = { 7386, 7405, 8380, 11596, 11597 } },        -- Sunder Armor
        { any = true, ids = { 6343, 8198, 8204, 8205, 11580, 11581 } },  -- Thunder Clap
        { ids = { 772, 6546, 6547, 6548, 11572, 11573, 11574 } },        -- Rend
        { any = true, ids = { 1160, 6190, 11554, 11555, 11556 } },       -- Demoralizing Shout
    },
    DRUID = {
        { ids = { 1822, 1823, 1824, 9904 } },                            -- Rake
        { ids = { 1079, 9492, 9493, 9752, 9894, 9896 } },                -- Rip
        { ids = { 9007, 9824, 9826 } },                                  -- Pounce (its bleed)
        { ids = { 1328617, 1328616, 414644, 1235826, 1235827 } },        -- Lacerate (bear, new on Forever)
        { any = true, ids = { 770, 778, 9749, 9907, 16857, 17390, 17391, 17392 } }, -- Faerie Fire
        { any = true, ids = { 99, 1735, 9490, 9747, 9898 } },            -- Demoralizing Roar
        { ids = { 8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835 } },   -- Moonfire
        { ids = { 5570, 24974, 24975, 24976, 24977 } },                  -- Insect Swarm
    },
}

-- The big debuffs in order: Sunder and Expose Armor, the list of your class, then whatever else is set to show big from
-- anyone (Nameplates page). Also returns the ids that are switched off for other players. Boss frames use the same list.
function UF.MyDebuffs()
    local _, class = UnitClass("player")
    local R = CUI.RaidDebuffs
    if not (R and R.Sets) then return MY_DEBUFFS[class] or {}, {} end
    local big, _, off = R.Sets()
    local out, done = {}, {}
    local function Add(first)
        for _, b in ipairs(big) do
            if (b.key == "armor") == first and not done[b.ids[1]] then
                out[#out + 1] = { any = true, ids = b.ids, max = b.max }
                for _, id in ipairs(b.ids) do done[id] = true end
            end
        end
    end
    Add(true)
    for _, d in ipairs(MY_DEBUFFS[class] or {}) do
        if not done[d.ids[1]] then
            out[#out + 1] = { any = d.any and not off[d.ids[1]], ids = d.ids }
            for _, id in ipairs(d.ids) do done[id] = true end
        end
    end
    Add(false)
    return out, off
end

function UF.DebuffsUnder()
    return DB().targetDebuffs ~= "above" and UF.frames.target ~= nil and CysUICompat.HasAuraContainers()
end

local function BuildDebuffBox(f)
    local size = DB().debuffSize or 36
    local small = floor(size * 2 / 3 + 0.5)
    local groups, listed, shared = {}, {}, {}
    local list, off = UF.MyDebuffs()
    f.cysSetMax = {}
    for i, d in ipairs(list) do
        local ids = {}
        for _, id in ipairs(d.ids) do ids[id] = true; listed[id] = true; if d.any then shared[id] = true end end
        groups[#groups + 1] = { key = "set" .. i, filter = d.any and "HARMFUL" or "HARMFUL|PLAYER", max = d.max or 1,
                                cand = { includeSpellIDs = ids }, sameLine = true }
        f.cysSetMax[i] = d.max or 1
    end
    f.cysSetCount = #groups
    groups[#groups + 1] = { key = "mine", filter = "HARMFUL|PLAYER", max = 10, cand = { excludeSpellIDs = listed }, sameLine = true }
    local raid, known = {}, {}
    for id in pairs(CUI.RaidDebuffs and CUI.RaidDebuffs.AllIDs() or {}) do
        known[id] = true
        if not shared[id] and not off[id] then raid[id] = true end
    end
    for id in pairs(shared) do known[id] = true end
    groups[#groups + 1] = { key = "raid", filter = "HARMFUL|!PLAYER", max = 10, size = small, cand = { includeSpellIDs = raid } }
    groups[#groups + 1] = { key = "others", filter = "HARMFUL|!PLAYER", max = 8, size = small, cand = { excludeSpellIDs = known }, sameLine = true }
    -- a friendly target: every debuff on them (the game does not let addons pick debuffs by spell on friends)
    groups[#groups + 1] = { key = "friend", filter = "HARMFUL", max = 10 }
    local w = f:GetWidth()
    if Secret(w) or not w or w < 100 then w = 230 end
    return CysUICompat.AuraContainer(f, f.unit, {
        point = { "TOPLEFT", f, "BOTTOMLEFT", 0, -(f.cysDebuffGap or 4) }, anchor = "TOPLEFT",
        size = size, gap = 3, lineGap = 3, lineWidth = w + 3,
        timerText = "bottom", lowTime = true, countInside = true, groups = groups,
    })
end

-- which rows count for this target: friend or enemy, and how much of other players' debuffs is wanted
local function DebuffRows(f)
    local box = f.cysDebuffBox
    if not box then return end
    local ok, friend = pcall(UnitCanAssist, "player", f.unit)
    friend = ok and not Secret(friend) and friend and true or false
    local others = DB().otherDebuffs or "auto"
    if others == "auto" then others = IsInRaid() and "raid" or "all" end
    local state = (friend and "friend" or "enemy") .. others
    if f.cysDebuffState == state then return end
    f.cysDebuffState = state
    local Cap = CysUICompat.AuraContainerCap
    for i = 1, f.cysSetCount or 0 do Cap(box, "set" .. i, friend and 0 or f.cysSetMax[i] or 1) end
    Cap(box, "mine", friend and 0 or 10)
    Cap(box, "raid", (friend or others == "none") and 0 or 10)
    Cap(box, "others", (not friend and others == "all") and 8 or 0)
    Cap(box, "friend", friend and 10 or 0)
end

local function UpdateAuras(f)
    if not f.auras then return end
    AURA_SIZE = DB().auraSize or 24
    local unit = f.unit
    local pools = f.auras
    local rowShift = 0
    -- WoW Forever: addons can't read the target's auras in combat, so the game draws them into our icons
    -- through aura containers (buffs above the frame, debuffs under it or above as well). The code further down is for the
    -- player frame and the fallback when the game's containers are missing.
    if unit ~= "player" then
        local under = UF.DebuffsUnder()
        if under and f.cysDebuffBox == nil then
            f.cysDebuffState = nil
            f.cysDebuffBox = BuildDebuffBox(f) or false
        end
        DebuffRows(f)
        if f.cysAuraBox == nil then
            local groups = { { key = "buffs", filter = "HELPFUL", max = AURA_COLUMNS * AURA_ROWS } }
            if not (under and f.cysDebuffBox) then
                table.insert(groups, 1, { key = "debuffs", filter = "HARMFUL", max = AURA_COLUMNS * AURA_ROWS })
            end
            f.cysAuraBox = CysUICompat.AuraContainer(f, unit, {
                -- above the frame: the target cast bar sits right under it
                point = { "BOTTOMLEFT", f, "TOPLEFT", 0, 4 }, anchor = "BOTTOMLEFT", growV = "UP",
                size = AURA_SIZE, gap = 2, lineWidth = AURA_COLUMNS * (AURA_SIZE + 2),
                groups = groups,
            }) or false
        end
        if f.cysAuraBox then
            for _, pool in pairs(pools) do for i = 1, #pool do pool[i]:Hide() end end
            return
        end
    end
    for _, kind in ipairs({ "HARMFUL", "HELPFUL" }) do
        local pool = pools[kind]
        local shown = 0
        -- WoW Forever: other units' auras are locked in combat; draw them from aura instance IDs instead
        local list = (unit ~= "player" and UnitExists(unit)) and CysUICompat.AuraIcons(unit, kind, AURA_COLUMNS * AURA_ROWS)
        if list then
            for _, e in ipairs(list) do
                if shown >= AURA_COLUMNS * AURA_ROWS then break end
                shown = shown + 1
                local a = pool[shown]
                if not a then a = MakeAura(f); pool[shown] = a end
                a.unit, a.index, a.filter = unit, nil, kind
                CysUICompat.ShowAuraIcon(a, e)
                local color = (kind == "HARMFUL" and e.dispelName and DebuffTypeColor and DebuffTypeColor[e.dispelName])
                if color or kind ~= "HARMFUL" then
                    color = color or { r = T.line[1], g = T.line[2], b = T.line[3] }
                    W.SetBorder(a.edges, { color.r, color.g, color.b })
                else
                    -- locked: the game colors the border by debuff type itself
                    CysUICompat.AuraBorder(a.edges, e, { 0.8, 0.2, 0.2 })
                end
                local col, row = (shown - 1) % AURA_COLUMNS, floor((shown - 1) / AURA_COLUMNS)
                a:ClearAllPoints()
                if f.unit == "targettarget" then
                    a:SetPoint("TOPLEFT", f, "BOTTOMLEFT", col * (AURA_SIZE + 1), -(2 + (rowShift + row) * (AURA_SIZE + 1)))
                else
                    a:SetPoint("BOTTOMLEFT", f, "TOPLEFT", col * (AURA_SIZE + 2), 4 + (rowShift + row) * (AURA_SIZE + 2))
                end
                a:Show()
            end
        elseif UnitExists(unit) then
            for i = 1, 40 do
                if shown >= AURA_COLUMNS * AURA_ROWS then break end
                local name, icon, count, debuffType, duration, expiration = GetAura(unit, i, kind)
                if not name then break end
                shown = shown + 1
                local a = pool[shown]
                if not a then a = MakeAura(f); pool[shown] = a end
                a:SetSize(AURA_SIZE, AURA_SIZE)
                a.unit, a.index, a.filter, a.auraInstanceID = unit, i, kind, nil
                a.icon:SetTexture(icon)
                a.count:SetText((count and count > 1) and count or "")
                if duration and duration > 0 and expiration then
                    a.cd:SetCooldown(expiration - duration, duration)
                    a.cd:Show()
                else
                    a.cd:Hide()
                end
                local color = (kind == "HARMFUL" and debuffType and DebuffTypeColor and DebuffTypeColor[debuffType])
                    or (kind == "HARMFUL" and { r = 0.8, g = 0.2, b = 0.2 }) or { r = T.line[1], g = T.line[2], b = T.line[3] }
                W.SetBorder(a.edges, { color.r, color.g, color.b })
                local col, row = (shown - 1) % AURA_COLUMNS, floor((shown - 1) / AURA_COLUMNS)
                a:ClearAllPoints()
                if f.unit == "targettarget" then
                    a:SetPoint("TOPLEFT", f, "BOTTOMLEFT", col * (AURA_SIZE + 1), -(2 + (rowShift + row) * (AURA_SIZE + 1)))
                else
                    a:SetPoint("BOTTOMLEFT", f, "TOPLEFT", col * (AURA_SIZE + 2), 4 + (rowShift + row) * (AURA_SIZE + 2))
                end
                a:Show()
            end
        end
        for i = shown + 1, #pool do pool[i]:Hide() end
        rowShift = rowShift + max(1, math.ceil(shown / AURA_COLUMNS))
    end
end

--------------------------------------------------------------------------------
-- Combo points (target): small marks above the frame. The Resource Bar draws them bigger on its own edge, so these
-- show only when that module is off or its setting says "small, above the target frame".
--------------------------------------------------------------------------------
local function ComboPoints()
    if GetComboPoints then return GetComboPoints("player", "target") end
    return UnitPower("player", 4)
end

local function UpdateCombo(f)
    if not f.pips then return end
    local here = not CUI.ComboOnTarget or CUI.ComboOnTarget()
    local has = here and UnitExists(f.unit)
    local n = 0
    if has then n = ComboPoints() end
    for _, pip in ipairs(f.pips) do
        pip:SetShown(here)
        pip:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 1)
        pcall(pip.SetValue, pip, n) -- straight in: the game may lock the number
    end
end
function UF.RefreshCombo()
    local f = UF.frames.target
    if f then UpdateCombo(f) end
end

--------------------------------------------------------------------------------
-- Updating a frame
--------------------------------------------------------------------------------
local function UpdateHealth(f)
    local unit = f.unit
    if f.cysBig then return CUI.BigLook.Health(f) end -- the clean look (FrameLook.lua)
    if f.cysCell then return CUI.GroupLook.Health(f, unit) end -- party frames: same look as the raid frames
    if not UnitExists(unit) then return end
    local cur, mx = UnitHealth(unit), UnitHealthMax(unit)
    if Secret(cur) or Secret(mx) then
        -- WoW Forever: this unit's health is locked. The bar can still show it; the math and text can't run.
        pcall(f.health.SetMinMaxValues, f.health, 0, mx)
        pcall(f.health.SetValue, f.health, cur)
        CysUICompat.ForeverHealBar(f, f.health, unit)
        -- the text is made by the game instead (Compat.LockedUnitText)
        local dead = CysUICompat.Plain(UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit))
        local online = CysUICompat.Plain(UnitIsConnected and UnitIsConnected(unit))
        if dead then
            f.healthText:SetText("|cFF999999Dead|r")
        elseif online == false then
            f.healthText:SetText("|cFF999999Offline|r")
        elseif f.noHealthText then
            f.healthText:SetText("")
        else
            CysUICompat.LockedUnitText(f.healthText, unit, "health", DB().healthText or "both")
        end
        return
    end
    f.health:SetMinMaxValues(0, max(mx, 1))
    f.health:SetValue(cur)

    -- Incoming heals: the amount is locked on WoW Forever, so it is drawn with a status bar (see Compat)
    CysUICompat.ForeverHealBar(f, f.health, unit)

    if UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit) then
        f.healthText:SetText("|cFF999999Dead|r")
    elseif UnitIsConnected and not UnitIsConnected(unit) then
        f.healthText:SetText("|cFF999999Offline|r")
    else
        f.healthText:SetText(f.noHealthText and "" or HealthString(cur, mx))
    end
end

-- the mana / rage / energy the spell you're casting will cost (0 when nothing is being cast)
local function CastCostNow(unit)
    local cost = 0
    if unit == "player" and UnitCastingInfo then
        local ok, name, _, _, _, _, _, _, _, spellID = pcall(UnitCastingInfo, "player")
        if ok and name and not Secret(name) then
            if not spellID and GetSpellInfo then
                local _, _, _, _, _, _, id = GetSpellInfo(name)
                spellID = id
            end
            if spellID and GetSpellPowerCost then
                local okc, costs = pcall(GetSpellPowerCost, spellID)
                if okc and type(costs) == "table" then
                    local pt = UnitPowerType(unit)
                    for _, c in ipairs(costs) do
                        local cc = CysUICompat.Plain(c.cost)
                        if c.type == pt and cc and cc > 0 then cost = cc break end
                    end
                end
            end
        end
    end
    return cost
end

-- Party: only mana matters to a healer, so a rage / energy bar is folded away and the health bar takes its room
-- (Unit Frames > Party). Only the bar's height changes, so it is safe in combat (druid forms switch it mid-fight).
local function PartyPowerShown(f, ptype)
    local show = ptype == nil or ptype == 0 or DB().partyManaOnly == false
    if f.cysPowerShown ~= show then
        f.cysPowerShown = show
        f.power:SetHeight(show and (f.cysPowerH or 7) or 0.001)
        f.power:SetShown(show)
    end
    return show
end

local function UpdatePower(f)
    if not f.power or f.powerHidden then return end
    local unit = f.unit
    if not UnitExists(unit) then return end
    local ptype = CysUICompat.Plain(UnitPowerType(unit))
    -- a Druid in a form still has their mana, and that is what the group looks for (nil = the power in use)
    local kind
    if f.isParty and ptype ~= 0 and DB().partyManaOnly ~= false and CUI.Roles.Class(unit) == "DRUID" then kind, ptype = 0, 0 end
    if f.isParty and not PartyPowerShown(f, ptype) then return end
    local mx = UnitPowerMax(unit, kind)
    local r, g, b = PowerColor(unit)
    r, g, b = r * 0.8, g * 0.8, b * 0.8 -- a touch calmer than health, so health stays the focus
    if kind or ((f.cysCell or f.cysBig) and ptype == 0) then
        local m = CUI.GroupLook.MANA
        r, g, b = m[1], m[2], m[3]
    end
    UF.Paint(f.power, f.powerBg, r, g, b, UF.HealthStyle() == "gradient" and "gradient" or "bright")
    local pcur = UnitPower(unit, kind)
    if Secret(mx) or Secret(pcur) then
        -- WoW Forever: this unit's power is locked. The bar can still show it; the math and text can't run.
        pcall(f.power.SetMinMaxValues, f.power, 0, mx)
        pcall(f.power.SetValue, f.power, pcur)
        if f.powerText then
            local mode = DB().manaText or "current"
            if UnitPowerType(unit) == 1 and (mode == "percent" or mode == "valuepct") then mode = "current" end -- rage: no "%"
            if mode == "off" then
                f.powerText:SetText("")
            else
                CysUICompat.LockedUnitText(f.powerText, unit, "power", mode == "both" and "max" or mode)
            end
        end
        if f.costTex then
            f.costTex:Hide()
            CysUICompat.LockedCostBar(f, CastCostNow(unit))
        end
        return
    end
    f.power:SetMinMaxValues(0, max(mx, 1))
    f.power:SetValue(pcur)

    -- number on the mana bar (player only; Settings > Unit Frames)
    if f.powerText then
        local mode = DB().manaText or "current"
        if UnitPowerType(unit) == 1 and (mode == "percent" or mode == "valuepct") then mode = "current" end -- rage: no "%"
        local cur = UnitPower(unit)
        if mode == "off" or mx <= 0 then
            f.powerText:SetText("")
        elseif mode == "both" then
            f.powerText:SetText(cur .. " / " .. mx)
        elseif mode == "percent" then
            f.powerText:SetText(format("%d%%", floor(cur / mx * 100 + 0.5)))
        elseif mode == "valuepct" then
            f.powerText:SetText(format("%d  |cFFFFD100%d%%|r", cur, floor(cur / mx * 100 + 0.5)))
        else
            f.powerText:SetText(tostring(cur))
        end
    end

    -- Cast cost preview (player only): a white segment at the end of the bar covering the mana the spell being cast will use
    if f.costTex then
        if f.cysCostBar then f.cysCostBar:Hide() end
        local cost = CastCostNow(unit)
        local cur = UnitPower(unit)
        local width = f.power:GetWidth()
        if cost > 0 and mx > 0 and cur > 0 and width and width > 0 then
            f.costTex:SetWidth(max(1, width * min(cost, cur) / mx))
            f.costTex:Show()
        else
            f.costTex:Hide()
        end
    end
end

local function UpdateName(f)
    local unit = f.unit
    if not UnitExists(unit) then return end
    local level = UnitLevel(unit)
    local unitName = UnitName(unit)
    if Secret(level) or Secret(unitName) then
        -- WoW Forever: a locked name / level can go on the font string as it is, but not into format()
        pcall(f.name.SetText, f.name, unitName)
        return
    end
    local levelText = (level and level > 0) and tostring(level) or "??"
    local class = UnitClassification and CysUICompat.Plain(UnitClassification(unit))
    if class == "elite" or class == "worldboss" or class == "rareelite" then levelText = levelText .. "+" end
    f.name:SetText(format("|cFFFFD100%s|r %s", levelText, UnitName(unit) or ""))
end

-- Elite / rare tag between the level and the name: Elite in bright gold, Rare in silver, a skull for a boss.
-- Small frames (target of target, pet, party) get the short form. The classification is plain text from the game;
-- should it ever be locked it simply counts as none.
local TAG_GOLD, TAG_SILVER = "|cFFFFE680", "|cFFC9CED6"
local TAG_SKULL = "|TInterface\\TargetingFrame\\UI-TargetingFrame-Skull:0|t"
local function ClassTag(unit, small)
    local class = UnitClassification and CysUICompat.Plain(UnitClassification(unit))
    if class == "worldboss" then
        return small and TAG_SKULL or (TAG_SKULL .. " " .. TAG_GOLD .. "Boss|r"), true
    elseif class == "rareelite" then
        return TAG_SILVER .. "Rare|r " .. TAG_GOLD .. (small and "+" or "Elite") .. "|r"
    elseif class == "elite" then
        return TAG_GOLD .. (small and "+" or "Elite") .. "|r"
    elseif class == "rare" then
        return TAG_SILVER .. "Rare|r"
    end
end

local UpdateNamePlain = UpdateName -- the older look: a + after the level
UpdateName = function(f)
    if DB().eliteTag == false then return UpdateNamePlain(f) end
    local unit = f.unit
    if not UnitExists(unit) then return end
    local level = UnitLevel(unit)
    local unitName = UnitName(unit)
    local tag, boss = ClassTag(unit, f.small)
    local lockedLevel = Secret(level)
    local prefix = ""
    -- a boss has no level to show (the game gives -1); its skull says enough
    if not lockedLevel and not (boss and not (level and level > 0)) then
        prefix = "|cFFFFD100" .. ((level and level > 0) and tostring(level) or "??") .. "|r "
    end
    if tag then prefix = prefix .. tag .. "  " end -- two spaces: the tag should not read as part of the name
    if lockedLevel or Secret(unitName) then
        -- WoW Forever: a locked name goes on the font string as it is; only our own plain text is put in front
        if not pcall(f.name.SetFormattedText, f.name, prefix .. "%s", unitName) then
            pcall(f.name.SetText, f.name, unitName)
        end
        return
    end
    f.name:SetText(prefix .. (unitName or ""))
end
UF.UpdateName = function(f) return UpdateName(f) end
UF.UpdatePower = UpdatePower

-- WoW Forever: run each part on its own so one locked value can't blank the whole frame
local stepErrors = {}
local function Step(label, fn, f)
    local ok, err = pcall(fn, f)
    if not ok then
        err = tostring(err)
        if not stepErrors[label .. err] then
            stepErrors[label .. err] = true
            local list = CysUICompat.errors
            if list and #list < 50 then list[#list + 1] = "Unit frames " .. label .. ": " .. err end
            print("|cFFFFD100Cys's UI|r |cFFFF8040(Forever)|r Unit frames " .. label .. ": " .. err)
        end
    end
end
UF.Step = Step
-- Health bar look (Unit Frames > Health bar look):
--   gradient (default) - the full class / reaction color, a touch brighter at the top and deeper at the bottom
--   dark   - the older look: the color pulled toward black (flat)
--   bright - the plain class color (flat)
-- The empty part of the bar is a very dark shade of the same color, so missing health reads at a glance.
-- Colors are only re-applied when they change (this runs on every health update).
local DARK = 0.6
local function HealthStyle()
    local db = DB()
    return db.healthStyle or (db.darkFill == false and "bright" or "gradient")
end
UF.HealthStyle = HealthStyle

-- paints a bar's fill + backdrop: vertical gradient or flat, with a tinted dark backdrop
local function Paint(bar, bg, r, g, b, style)
    if bar.cysPaint == style and bar.cysR == r and bar.cysG == g and bar.cysB == b then return end
    bar.cysPaint, bar.cysR, bar.cysG, bar.cysB = style, r, g, b
    if style == "dark" then r, g, b = r * DARK, g * DARK, b * DARK
    elseif style == "gradient" then
        -- pale colors (Priest white, Rogue yellow) are toned down so the white text on top keeps reading
        local lum = 0.299 * r + 0.587 * g + 0.114 * b
        -- yellows (Rogue) keep more of their pop: they read fine a bit brighter than white does
        local cap = (b < 0.6 * min(r, g)) and 0.74 or 0.6
        if lum > cap then local k = cap / lum; r, g, b = r * k, g * k, b * k end
    end
    bar:SetStatusBarColor(r, g, b)
    local tex = bar:GetStatusBarTexture()
    if style == "gradient" and tex and tex.SetGradient and CreateColor then
        pcall(tex.SetGradient, tex, "VERTICAL",
            CreateColor(r * 0.62, g * 0.62, b * 0.62, 1),                                  -- bottom
            CreateColor(min(1, r * 1.08 + 0.03), min(1, g * 1.08 + 0.03), min(1, b * 1.08 + 0.03), 1)) -- top
    end
    if bg then bg:SetColorTexture(r * 0.16 + 0.02, g * 0.16 + 0.02, b * 0.16 + 0.02, 1) end
end
UF.Paint = Paint

local function ApplyColor(f)
    local r, g, b = UnitColor(f.unit)
    if not DB().classColors then r, g, b = T.accent[1], T.accent[2], T.accent[3] end
    Paint(f.health, f.healthBg, r, g, b, HealthStyle())
end

--------------------------------------------------------------------------------
-- Party frames: the same look as the raid frames (CUI.GroupLook in RaidFrames.lua), with room for a percent and for
-- the debuffs you can't remove, which sit beside the frame.
--------------------------------------------------------------------------------
local PARTY_MAX = 4
local function PartyWanted()
    local db = DB()
    return { outline = db.partyDispel ~= false, icon = db.partyDispel ~= false, onlyMine = db.partyDispelOnly ~= false,
             side = db.partyDebuffs ~= false and PARTY_MAX or 0 }
end
local function UpdateCell(f)
    local GL, unit = CUI.GroupLook, f.unit
    Step("party color", function() GL.Color(f, unit) end)
    Step("party name", function() f.name:SetText((UnitName(unit))); GL.FitName(f) end)
    Step("party health", UpdateHealth, f)
    Step("party power", UpdatePower, f)
    Step("party target", function() GL.Target(f, unit) end)
    Step("party aggro", function() GL.Aggro(f, unit) end)
    Step("party res", function() GL.Res(f, unit) end)
    Step("party pvp", function() GL.PvP(f, unit) end)
    Step("party auras", function() GL.Auras(f, unit, PartyWanted()) end)
end
local PARTY_EVENT = {
    UNIT_HEALTH = UpdateHealth, UNIT_MAXHEALTH = UpdateHealth, UNIT_HEAL_PREDICTION = UpdateHealth,
    UNIT_POWER_UPDATE = UpdatePower, UNIT_MAXPOWER = UpdatePower, UNIT_DISPLAYPOWER = UpdatePower,
    PLAYER_TARGET_CHANGED = function(f) CUI.GroupLook.Target(f, f.unit) end,
    UNIT_THREAT_SITUATION_UPDATE = function(f) CUI.GroupLook.Aggro(f, f.unit) end,
    INCOMING_RESURRECT_CHANGED = function(f) CUI.GroupLook.Res(f, f.unit) end,
    UNIT_FLAGS = function(f) UpdateHealth(f); CUI.GroupLook.Aggro(f, f.unit) end,
}
local function PartyOnEvent(f, event)
    if UF.partyPreview or not UnitExists(f.unit) then return end
    local fn = PARTY_EVENT[event]
    if fn then return Step("party " .. event, fn, f) end
    if event == "GROUP_ROSTER_UPDATE" then CUI.GroupLook.Resync(f) end -- someone else may be in this spot now
    UF:Update(f)
end

function UF:Update(f)
    local unit = f.unit
    if f.cysFake or not UnitExists(unit) then return end
    if f.cysBig then
        CUI.BigLook.Update(f)
    elseif f.cysCell then
        UpdateCell(f)
    else
        Step("color", ApplyColor, f)
        Step("name", UpdateName, f)
        Step("health", UpdateHealth, f)
        Step("power", UpdatePower, f)
    end
    if f.raidIcon then
        local index = GetRaidTargetIndex and GetRaidTargetIndex(unit)
        if index and SetRaidTargetIconTexture then
            f.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
            SetRaidTargetIconTexture(f.raidIcon, index)
            f.raidIcon:Show()
        else
            f.raidIcon:Hide()
        end
        if f.cysBig == "boss" or f.cysBig == "focus" then Step("mark", CUI.BigLook.PlaceName, f) end -- the mark sits before the name
    end
    Step("auras", UpdateAuras, f)
    Step("combo", UpdateCombo, f)
end
UF.Update = Guard("Unit frames", UF.Update) -- WoW Forever: a locked value skips one update instead of erroring

-- the icon size setting changed: WoW Forever's aura containers are built at one size, so they are rebuilt
function UF.RebuildAuras()
    for _, f in pairs(UF.frames) do
        if f.auras then -- party icons have their own fixed size
            for _, k in ipairs({ "cysAuraBox", "cysDebuffBox" }) do
                if f[k] then pcall(f[k].SetEnabled, f[k], false); f[k]:Hide() end
                f[k] = nil
            end
        end
        if f.auras and f.unit and UnitExists(f.unit) then UF:Update(f) end
    end
end

--------------------------------------------------------------------------------
-- Building a frame & Click-Casting / Clique Registration
--------------------------------------------------------------------------------
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
                      "UNIT_MANA", "UNIT_RAGE", "UNIT_ENERGY", "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_FACTION",
                      "UNIT_CONNECTION", "UNIT_AURA", "UNIT_TARGET", "UNIT_HEAL_PREDICTION" }

local function RegisterWithClique(f)
    if not f then return end
    
    -- 1. Register with the global ClickCastFrames table used by Clique and standard click-casting systems
    _G.ClickCastFrames = _G.ClickCastFrames or {}
    _G.ClickCastFrames[f] = true

    -- 2. Safely register with Clique addon APIs if present
    if Clique then
        if Clique.RegisterFrame then
            pcall(function() Clique:RegisterFrame(f) end)
        end
        if Clique.AddUnitFrame then
            pcall(function() Clique:AddUnitFrame(f) end)
        end
        if Clique.settings and Clique.settings.blacklist then
            Clique.settings.blacklist[f:GetName()] = nil
        end
    end
end

--------------------------------------------------------------------------------
-- Pings: the game's ping key works with the mouse on a frame (pings the unit it shows), and a ping on that unit
-- shows its icon in the middle of the frame for as long as it lasts. The game's own icon template is closed to
-- addons, so this one is ours. Raid cells call UF.Pingable too (RaidFrames.lua; their attribute is in RaidTemplates.xml).
--------------------------------------------------------------------------------
local pingFrames, pings = {}, {} -- pings[guid] = the game's name for the icon

local function PingAtlas(tex, name, scale)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
    if not info then tex:Hide() return end
    tex:SetAtlas(name)
    tex:SetSize(info.width * scale, info.height * scale)
    tex:Show()
end

local function ShowPing(f, kit)
    local p = f.cysPing
    if not kit then if p then p:Hide() end return end
    if not p then
        p = CreateFrame("Frame", nil, f)
        p:SetPoint("CENTER", f, "CENTER", 0, 0)
        p:SetSize(1, 1)
        p:SetFrameLevel(f:GetFrameLevel() + 12)
        p.bg = p:CreateTexture(nil, "BACKGROUND"); p.bg:SetPoint("CENTER")
        p.icon = p:CreateTexture(nil, "ARTWORK"); p.icon:SetPoint("CENTER")
        f.cysPing = p
    end
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Ping_Frame_" .. kit)
    if not info or not info.height or info.height <= 0 then p:Hide() return end
    local scale = min(30, max(18, f:GetHeight() - 6)) / info.height
    PingAtlas(p.bg, "Ping_Frame_BG_" .. kit, scale)
    PingAtlas(p.icon, "Ping_Frame_" .. kit, scale)
    p:Show()
end

local function PingFor(f)
    if not next(pings) or not f.unit or f.cysFake then return end
    if f.cysCell == "raid" and GetCVarBool and GetCVarBool("showPingsOnRaidFrames") == false then return end -- the game's own option
    local guid = UnitGUID(f.unit)
    if guid == nil or Secret(guid) then return end -- the game keeps some names to itself in a fight
    return pings[guid]
end
local function RefreshPings()
    for _, f in ipairs(pingFrames) do
        local ok, kit = pcall(PingFor, f)
        ShowPing(f, ok and kit or nil)
    end
end

local pingEv
function UF.Pingable(f)
    if not (PingableType_UnitFrameMixin and Mixin) then return end
    Mixin(f, PingableType_UnitFrameMixin)
    pingFrames[#pingFrames + 1] = f
    if pingEv then return end
    pingEv = CreateFrame("Frame")
    for _, e in ipairs({ "UNIT_PING_PIN_ADDED", "UNIT_PING_PIN_REMOVED", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
                         "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do pcall(pingEv.RegisterEvent, pingEv, e) end
    pingEv:SetScript("OnEvent", function(_, event, guid, kit)
        if event == "UNIT_PING_PIN_ADDED" or event == "UNIT_PING_PIN_REMOVED" then
            if guid == nil or Secret(guid) or Secret(kit) then return end
            pings[guid] = event == "UNIT_PING_PIN_ADDED" and kit or nil
        elseif event == "PLAYER_ENTERING_WORLD" then
            wipe(pings)
        elseif not next(pings) then
            return
        end
        RefreshPings()
    end)
end

local function CreateUnitFrame(def)
    local f = CreateFrame("Button", def.name, UIParent,
        PingableType_UnitFrameMixin and "SecureUnitButtonTemplate, PingableUnitFrameTemplate" or "SecureUnitButtonTemplate")
    f.unit = def.unit
    f:SetSize(def.w, def.h)
    f:SetAttribute("unit", def.unit)
    f:SetAttribute("*type1", "target")
    -- right-click menu: WoW Forever's "menu" action needs a menu function we don't have; its "togglemenu" opens
    -- Blizzard's own unit menu (Self / Party / Target...)
    f:SetAttribute("*type2", "togglemenu")
    f:RegisterForClicks("AnyUp", "AnyDown")
    UF.Pingable(f)
    f.noHealthText = def.noHealthText
    f.isParty = def.party
    f.small = def.fontSize ~= nil -- target of target, pet, party

    -- body
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.9 }):SetAllPoints()
    f.edges = W.Border(f, 1, T.tint, "BORDER")
    -- soft drop shadow just outside the frame, so it lifts off busy ground
    f.shadow = {}
    for i, a in ipairs({ 0.45, 0.22, 0.1 }) do
        local sh = f:CreateTexture(nil, "BACKGROUND", nil, -8 + i)
        sh:SetColorTexture(0, 0, 0, a)
        sh:SetPoint("TOPLEFT", f, "TOPLEFT", -i, i)
        sh:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", i, -i)
        f.shadow[i] = sh
    end

    if def.power then
        f.power = CreateFrame("StatusBar", nil, f)
        f.power:SetStatusBarTexture(FLAT)
        f.power:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
        f.power:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
        f.power:SetHeight(def.powerH or 7)
        f.cysPowerH = def.powerH or 7
        f.powerBg = W.Texture(f.power, "BACKGROUND", { T.field[1], T.field[2], T.field[3], 1 })
        f.powerBg:SetAllPoints()
        f.costTex = f.power:CreateTexture(nil, "ARTWORK", nil, 2)
        f.costTex:SetTexture(FLAT)
        f.costTex:SetVertexColor(1, 1, 1, 0.85)
        f.costTex:SetPoint("TOPRIGHT", f.power:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
        f.costTex:SetPoint("BOTTOMRIGHT", f.power:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
        f.costTex:Hide()
    end
    f.health = CreateFrame("StatusBar", nil, f)
    f.health:SetStatusBarTexture(FLAT)
    f.health:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.health:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    if def.power then
        f.health:SetPoint("BOTTOMLEFT", f.power, "TOPLEFT", 0, 1)
        f.health:SetPoint("BOTTOMRIGHT", f.power, "TOPRIGHT", 0, 1)
    else
        f.health:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
        f.health:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    end
    f.healthBg = W.Texture(f.health, "BACKGROUND", { T.field[1], T.field[2], T.field[3], 1 })
    f.healthBg:SetAllPoints()

    -- heal prediction is drawn by CysUICompat.ForeverHealBar (see UpdateHealth)
    f.health:SetScript("OnSizeChanged", function() if f.unit and UnitExists(f.unit) then UpdateHealth(f) end end)
    -- a faint top highlight on the health bar: a modern glassy edge without a texture
    local hl = f.health:CreateTexture(nil, "ARTWORK", nil, 3)
    hl:SetColorTexture(1, 1, 1, 0.08)
    hl:SetPoint("TOPLEFT"); hl:SetPoint("TOPRIGHT"); hl:SetHeight(1)

    -- text lives on a frame above the bars
    local overlay = CreateFrame("Frame", nil, f)
    overlay:SetAllPoints(f)
    overlay:SetFrameLevel(f:GetFrameLevel() + 5)
    f.overlay = overlay
    f.healthText = overlay:CreateFontString(nil, "OVERLAY")
    f.healthText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(def.fontSize or 11), "OUTLINE")
    f.cysHPSize = def.fontSize or 11
    f.healthText:SetPoint("RIGHT", f.health, "RIGHT", -5, 0)
    if def.powerH and f.power then
        f.powerText = overlay:CreateFontString(nil, "OVERLAY")
        f.powerText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(9), "OUTLINE")
        f.powerText:SetPoint("RIGHT", f.power, "RIGHT", -4, 0)
    end
    f.name = overlay:CreateFontString(nil, "OVERLAY")
    f.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(def.fontSize or 11), "OUTLINE")
    -- white text with a soft drop shadow on every frame
    for _, fs in ipairs({ f.healthText, f.powerText, f.name }) do
        fs:SetTextColor(1, 1, 1)
        fs:SetShadowColor(0, 0, 0, 0.9)
        fs:SetShadowOffset(1, -1)
    end
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)
    f.name:SetPoint("LEFT", f.health, "LEFT", 5, 0)
    f.name:SetPoint("RIGHT", f.healthText, "LEFT", -4, 0)

    f.raidIcon = overlay:CreateTexture(nil, "OVERLAY")
    f.raidIcon:SetSize(16, 16)
    f.raidIcon:SetPoint("CENTER", f, "TOP", 0, 0)
    f.raidIcon:Hide()

    if def.auras then
        f.auras = { HARMFUL = {}, HELPFUL = {} }
    end
    if def.combo then
        f.pips = {}
        for i = 1, 5 do
            local pip = CreateFrame("StatusBar", nil, f) -- fills between i - 1 and i points; empty = nothing to see
            pip:SetSize(10, 6)
            pip:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -((5 - i) * 12), 3)
            pip:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
            pip:SetMinMaxValues(i - 1, i)
            pip:SetValue(0)
            pip:Hide()
            f.pips[i] = pip
        end
        local _, class = UnitClass("player")
        if class == "ROGUE" or class == "DRUID" then
            local pev = CreateFrame("Frame")
            pcall(pev.RegisterUnitEvent, pev, "UNIT_POWER_UPDATE", "player")
            pcall(pev.RegisterEvent, pev, "COMBO_TARGET_CHANGED")
            pev:SetScript("OnEvent", function() UpdateCombo(f) end)
        end
    end

    -- mouse-over tooltip
    f:SetScript("OnEnter", function(self)
        GameTooltip_SetDefaultAnchor(GameTooltip, self)
        GameTooltip:SetUnit(self.unit)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- events
    for _, ev in ipairs(UNIT_EVENTS) do
        if not (ev == "UNIT_AURA" and not def.auras) and not (ev == "UNIT_TARGET" and def.unit ~= "targettarget") then
            local unit = (ev == "UNIT_TARGET") and "target" or def.unit
            pcall(f.RegisterUnitEvent, f, ev, unit)
        end
    end
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "RAID_TARGET_UPDATE" }) do pcall(f.RegisterEvent, f, ev) end
    if def.unit == "target" or def.unit == "targettarget" then pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED") end
    if def.unit == "pet" then pcall(f.RegisterEvent, f, "UNIT_PET") end
    if def.unit == "focus" then pcall(f.RegisterEvent, f, "PLAYER_FOCUS_CHANGED") end
    if def.unit == "player" and def.power then
        for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
                              "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_DELAYED" }) do
            pcall(f.RegisterUnitEvent, f, ev, "player")
        end
    end
    if def.party or def.auras then pcall(f.RegisterEvent, f, "GROUP_ROSTER_UPDATE") end
    f:SetScript("OnEvent", function(self, event)
        -- a new target: the game's aura icons need telling (WoW Forever)
        if self.cysAuraBox and (event == "PLAYER_TARGET_CHANGED" or event == "GROUP_ROSTER_UPDATE") then
            CysUICompat.AuraContainerUnit(self.cysAuraBox)
            if self.cysDebuffBox then
                DebuffRows(self)
                CysUICompat.AuraContainerUnit(self.cysDebuffBox)
            end
        end
        UF:Update(self)
    end)

    -- Register safely with Clique and ClickCastFrames
    RegisterWithClique(f)

    return f
end
UF.CreateUnitFrame = CreateUnitFrame
UF.UNIT_EVENTS = UNIT_EVENTS

local DEFS = {
    player       = { unit = "player", name = "CysUIPlayerFrame", w = 230, h = 48, power = true, powerH = 11,
                     label = "Player Frame", point = "CENTER", x = -200, y = -170 },
    target       = { unit = "target", name = "CysUITargetFrame", w = 230, h = 48, power = true, auras = true, combo = true,
                     watch = true, label = "Target Frame", point = "CENTER", x = 200, y = -170 },
    targettarget = { unit = "targettarget", name = "CysUITargetTargetFrame", w = 120, h = 26, watch = true, fontSize = 10,
                     noHealthText = true, label = "Target of Target", point = "CENTER", x = 262, y = -246 },
    pet          = { unit = "pet", name = "CysUIPetFrame", w = 130, h = 32, power = true, watch = true, fontSize = 10,
                     noHealthText = true, label = "Pet Frame", point = "CENTER", x = -250, y = -246 },
    -- on unless switched off
    focus        = { unit = "focus", name = "CysUIFocusFrame", w = 150, h = 32, power = true, watch = true, fontSize = 10,
                     noHealthText = true, label = "Focus Frame", point = "CENTER", x = -420, y = -60 },
}

-- sizes of the clean look (a size saved in layout mode always wins)
local CLEAN = {
    player = { w = 268, x = -219 }, target = { w = 268, x = 219 }, targettarget = { w = 130, h = 30 },
    focus = { w = 206, h = 40 },
}

local BLIZZARD = {
    player = { "PlayerFrame" },
    target = { "TargetFrame", "ComboFrame" },
    targettarget = { "TargetFrameToT" },
    pet = { "PetFrame" },
    focus = { "FocusFrame" },
    boss = { "BossTargetFrameContainer", "Boss1TargetFrame", "Boss2TargetFrame", "Boss3TargetFrame", "Boss4TargetFrame", "Boss5TargetFrame" },
    party = { "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3", "PartyMemberFrame4", "PartyFrame" },
}

-- Blizzard's own health/power bars inside a unit frame. They register their own events, so muting the
-- frame alone leaves them updating in the background (on WoW Forever that runs into locked "secret" health
-- values and throws taint errors blamed on CysUI, e.g. when the Character window opens).
local function BlizzardBars(fr)
    local bars = {}
    local function add(b) if b and b.UnregisterAllEvents then bars[#bars + 1] = b end end
    add(fr.healthbar); add(fr.healthBar); add(fr.HealthBar)
    add(fr.manabar); add(fr.manaBar); add(fr.ManaBar)
    add(fr.spellbar)
    local hbc = fr.HealthBarsContainer
    if hbc then add(hbc.healthBar); add(hbc.HealthBar) end
    return bars
end

local function Quiet(obj)
    if obj.UnregisterAllEvents then pcall(obj.UnregisterAllEvents, obj) end
    if obj.SetScript and obj.HasScript then
        if obj:HasScript("OnUpdate") then pcall(obj.SetScript, obj, "OnUpdate", nil) end
    end
end

-- Park Blizzard's frame somewhere it can never come back (we're out of combat at login).
local function HideBlizzard(key)
    for _, name in ipairs(BLIZZARD[key] or {}) do
        local fr = _G[name]
        if fr then
            Quiet(fr)
            for _, bar in ipairs(BlizzardBars(fr)) do Quiet(bar) end
            -- Forever: these are Edit Mode frames; hiding them from addon code taints Edit Mode (see Compat)
            if not CysUICompat.HideEditModeFrame(fr) then
                pcall(fr.SetParent, fr, hidden)
                pcall(fr.Hide, fr)
            end
        end
    end
end

UF.HideBlizzard = HideBlizzard

-- Target of target: alone without a pet, an enemy's target is always you, so the frame stays hidden then
-- (totSolo = true shows it anyway). The game runs the rule itself, so it works in combat.
-- The game often says nothing when a mob turns to somebody outside your group, or says it before it knows who that
-- is, so the frame is filled again when it comes up and four times a second while it is there (the game's own does so too).
local AfterCombat
function UF.WatchToT()
    local f = UF.frames.targettarget
    if not f then return end
    if not f.cysWatched then
        f.cysWatched = true
        local Fill = Guard("Target of target", function() if f:IsVisible() then UF:Update(f) end end)
        f:HookScript("OnShow", Fill)
        C_Timer.NewTicker(0.25, Fill)
    end
    if InCombatLockdown() then AfterCombat(UF.WatchToT) return end
    if RegisterStateDriver and UnregisterStateDriver then
        local rule = "[@targettarget,exists] show; hide"
        if not DB().totSolo then rule = "[nogroup,nopet,harm] hide; " .. rule end
        RegisterStateDriver(f, "visibility", rule)
    elseif RegisterUnitWatch then
        RegisterUnitWatch(f)
    end
end

local function Build(key)
    local def = DEFS[key]
    local clean = CUI.BigLook and CUI.BigLook.On()
    if clean and CLEAN[key] then for k, v in pairs(CLEAN[key]) do def[k] = v end end
    local f = CreateUnitFrame(def)
    if clean then CUI.BigLook.Dress(f, key) end
    UF.frames[key] = f
    f:ClearAllPoints()
    f:SetPoint(def.point, UIParent, def.point, def.x, def.y)
    CUI:RegisterMovable(f, key, def.label, { point = def.point, x = def.x, y = def.y, resizable = true,
        minW = 80, maxW = 500, minH = 18, maxH = 120 })
    if key == "targettarget" then UF.WatchToT() elseif def.watch then RegisterUnitWatch(f) end
    HideBlizzard(key)
    UF:Update(f)
end

function UF.SetPartyRole(f, role)
    if f and f.cysCell then CUI.GroupLook.SetRole(f, role or "DAMAGER") end
end

local PARTY_W, PARTY_H, PARTY_GAP = 204, 46, 6
local PARTY_LOOK = { font = 13, icon = 24, role = 14, hot = 14 }

-- shown for a party, hidden in a raid; spot 5 is yourself (off unless switched on)
local function PartyVisibility(f, i, preview)
    pcall(UnregisterStateDriver, f, "visibility")
    pcall(UnregisterUnitWatch, f)
    if i == 5 and not DB().partySelf then f:Hide() return end
    if preview then f:Show() return end
    local rule = i == 5 and "[group:raid] hide; [group:party] show; hide" or format("[group:raid] hide; [@party%d,exists] show; hide", i)
    -- if the state driver is refused (a known WoW Forever beta bug), show it whenever that member exists
    if not pcall(RegisterStateDriver, f, "visibility", rule) then RegisterUnitWatch(f) end
end

local function BuildParty()
    local GL = CUI.GroupLook
    local anchor = CreateFrame("Frame", "CysUIPartyAnchor", UIParent)
    anchor:SetSize(PARTY_W, 4 * (PARTY_H + PARTY_GAP) - PARTY_GAP)
    UF.party = {}
    CUI:RegisterMovable(anchor, "party", "Party Frames", { point = "LEFT", x = 40, y = 120,
        resizable = true, minW = 100, maxW = 400, minH = 100, maxH = 320,
        -- width = frame width; height = the four party members together
        onResize = function(a, w, h)
            if InCombatLockdown() then return end
            local mh = math.max(16, math.floor((h + PARTY_GAP) / 4) - PARTY_GAP)
            UF.partyH = mh
            for _, pf in ipairs(UF.party) do pf:SetSize(w, mh); GL.FitName(pf) end
            if UF.LayoutParty then UF.LayoutParty() end
        end })
    for i = 1, 5 do
        local unit = i == 5 and "player" or "party" .. i
        local f = CreateUnitFrame({ unit = unit, name = i == 5 and "CysUIPartyFrameSelf" or "CysUIPartyFrame" .. i,
            w = anchor:GetWidth(), h = UF.partyH or PARTY_H, power = true, fontSize = 13, party = true })
        f:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -(i - 1) * ((UF.partyH or PARTY_H) + PARTY_GAP))
        for _, list in ipairs({ f.edges, f.shadow }) do for _, t in ipairs(list) do t:Hide() end end
        f.healthText:Hide()
        f.cysPowerH = 4
        f.power:SetHeight(4)
        f.health:SetPoint("BOTTOMLEFT", f.power, "TOPLEFT", 0, 0)
        f.health:SetPoint("BOTTOMRIGHT", f.power, "TOPRIGHT", 0, 0)
        GL.Dress(f, "party")
        GL.Layout(f, PARTY_LOOK)
        for _, e in ipairs({ "UNIT_THREAT_SITUATION_UPDATE", "INCOMING_RESURRECT_CHANGED", "UNIT_FLAGS" }) do pcall(f.RegisterUnitEvent, f, e, unit) end
        pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED")
        f:SetScript("OnEvent", PartyOnEvent)
        PartyVisibility(f, i)
        UF.party[i] = f
        UF.frames[i == 5 and "partyself" or unit] = f
    end
    -- roles: worked out in one place for party and raid (CUI.Roles, RaidFrames.lua).
    -- party order: tank, then healer, then damage, so the tank and healer sit in the top two spots.
    -- The frames are secure, so they are only moved out of combat; a change mid-fight is applied after it.
    local RANKS = { TANK = 1, HEALER = 2 }
    local function Rank(unit)
        if not UnitExists(unit) then return 9 end -- empty slots go to the bottom
        return RANKS[(CUI.Roles.Get(unit))] or 3
    end
    local function UpdateHealers()
        if UF.partyPreview then return end
        for _, f in ipairs(UF.party) do
            local rank = Rank(f.unit)
            UF.SetPartyRole(f, rank == 1 and "TANK" or rank == 2 and "HEALER" or nil)
            GL.Aggro(f, f.unit)
        end
    end
    local sortPending = false
    local function LayoutParty()
        if InCombatLockdown() then sortPending = true; return end
        sortPending = false
        local order = { 1, 2, 3, 4 }
        if DB().partySelf then order[5] = 5 end
        if DB().partySort ~= false and not UF.partyPreview then
            local rank = {}
            for i = 1, 5 do rank[i] = Rank(UF.party[i].unit) end
            table.sort(order, function(x, y)
                if rank[x] ~= rank[y] then return rank[x] < rank[y] end
                return x < y
            end)
        end
        local mh = UF.partyH or PARTY_H
        for slot, i in ipairs(order) do
            local pf = UF.party[i]
            if pf then
                pf:ClearAllPoints()
                pf:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -(slot - 1) * (mh + PARTY_GAP))
            end
        end
    end
    UF.LayoutParty = LayoutParty
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
    pcall(ev.RegisterUnitEvent, ev, "UNIT_PET", "player")
    ev:SetScript("OnEvent", function(_, e)
        if e == "PLAYER_REGEN_ENABLED" then
            if UF.selfPending then pcall(UF.ApplyPartySelf) end
            if sortPending then pcall(LayoutParty) end
            return
        end
        if e == "SPELLS_CHANGED" or e == "UNIT_PET" then -- a cure learned, the Felhunter in or out
            CysUICompat.RebuildDispels()
            return UF.RefreshParty()
        end
        pcall(UpdateHealers)
        pcall(LayoutParty)
    end)
    UF.UpdateHealers = UpdateHealers
    CUI.Roles.OnChange(function() pcall(UpdateHealers); pcall(LayoutParty) end)
    -- a setting changed
    function UF.RefreshParty()
        if UF.partyPreview then return UF.RefreshPartyPreview() end
        for _, f in ipairs(UF.party) do
            if UnitExists(f.unit) and f:IsShown() then UF:Update(f) end
        end
        pcall(UpdateHealers)
    end
    function UF.ApplyPartySelf()
        if InCombatLockdown() then UF.selfPending = true; CUI:Print("Your own party frame changes when combat ends.") return end
        UF.selfPending = nil
        PartyVisibility(UF.party[5], 5, UF.partyPreview)
        LayoutParty()
        UF.RefreshParty()
    end
    pcall(UpdateHealers)
    pcall(LayoutParty)
    HideBlizzard("party")
end

--------------------------------------------------------------------------------
-- Party preview: four made-up members drawn on the real party frames, so the look can be checked while solo.
-- The frames' show / hide rules are paused while it is on and put back when it is turned off (out of combat only).
--------------------------------------------------------------------------------
local PARTY_FAKE = {
    { name = "Bulwark", class = "WARRIOR", pct = 0.72, hp = 7500, heal = 0.14, role = "TANK", hots = 3, big = true },
    { name = "Dawnhoof", class = "DRUID", pct = 1, role = "HEALER", target = true, mana = 0.64 },
    { name = "Emberlyn", class = "MAGE", pct = 0.88, hp = 3600, dispel = "Curse", aggro = true, mana = 0.81 },
    { name = "Wraithe", class = "WARLOCK", pct = 0.28, hp = 4450, heal = 0.3, pvp = true, hots = 2, side = 2, mana = 0.47 },
    { name = "Cyserin", class = "WARRIOR", pct = 0.94, hp = 6900 },
}

function UF.RefreshPartyPreview()
    if not (UF.partyPreview and UF.party) then return end
    for i, f in ipairs(UF.party) do
        local d = PARTY_FAKE[i]
        CUI.GroupLook.Fake(f, d, PartyWanted())
        local on = d.mana ~= nil
        f.cysPowerShown = on
        f.power:SetHeight(on and 4 or 0.001)
        f.power:SetShown(on)
        f.power:SetMinMaxValues(0, 1)
        f.power:SetValue(d.mana or 0)
        local m = CUI.GroupLook.MANA
        Paint(f.power, f.powerBg, m[1], m[2], m[3], "bright")
        if f.costTex then f.costTex:Hide() end
        if f.raidIcon then f.raidIcon:Hide() end
    end
end

function UF.PartyTest(on)
    if not UF.party then CUI:Print("Party frames are off (Unit Frames > Party). Turn them on and /reload to preview.") return end
    if InCombatLockdown() then CUI:Print("The party preview waits until you leave combat.") return end
    if on == nil then on = not UF.partyPreview end
    if on and IsInGroup() then CUI:Print("You're in a group - your real party frames are already showing.") return end
    UF.partyPreview = on and true or false
    for i, f in ipairs(UF.party) do
        PartyVisibility(f, i, on)
        if not on then
            CUI.GroupLook.FakeOff(f)
            f.cysRangeAlpha, f.cysPowerShown = nil, nil
            UF:Update(f)
        end
    end
    if on then UF.RefreshPartyPreview() elseif UF.UpdateHealers then pcall(UF.UpdateHealers) end
    if UF.LayoutParty then pcall(UF.LayoutParty) end
    CUI:Print("Party frame preview " .. (on and "ON - press Preview again to turn it off" or "off"))
end

-- joining a real group ends the preview (as soon as combat allows)
do
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function()
        if UF.partyPreview and IsInGroup() and not InCombatLockdown() then UF.PartyTest(false) end
    end)
end

function UF.Enable()
    if InCombatLockdown() then
        CUI:Print("|cFFFF9F43Unit Frames: can't start in combat. Reload out of combat.|r")
        return
    end
    local db = DB()
    for key in pairs(DEFS) do
        local on = db[key]
        if key == "focus" then on = db.focus ~= false end
        if on then
            local ok, err = pcall(Build, key)
            if not ok then CUI:Print("|cFFFF9F43Unit Frames: " .. key .. " skipped (" .. tostring(err) .. ")|r") end
        end
    end
    if db.party then
        local ok, err = pcall(BuildParty)
        if not ok then CUI:Print("|cFFFF9F43Unit Frames: party skipped (" .. tostring(err) .. ")|r") end
    end
    UF.StartRangeCheck()
    if CUI.BigLook then CUI.BigLook.Start() end
    UF.SetupCombatIcon()
    UF.ApplyNameStyle()
    UF.ApplyTargetAccent()
    UF.SetupLeaderIcons()
    UF.ApplyPlayerPower()
    UF.DockToT()
    UF.ApplyPortraits()
    C_Timer.After(3, function() UF.ApplyPlayerPower(); UF.DockToT() end) -- once more after the modules (Resource Bar, cast bars) are up
end

-- Health and power bar inside the frame, beside the portrait when there is one
function UF.PlaceBars(f)
    local p = f.cysPortW or 0
    local l, r = 1 + (f.cysPortSide == "left" and p or 0), -1 - (f.cysPortSide == "right" and p or 0)
    if f.power then
        f.power:ClearAllPoints()
        f.power:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", l, 1)
        f.power:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", r, 1)
    end
    f.health:ClearAllPoints()
    f.health:SetPoint("TOPLEFT", f, "TOPLEFT", l, -1)
    if f.power and not f.powerHidden then f.health:SetPoint("BOTTOMRIGHT", f.power, "TOPRIGHT", 0, 1)
    else f.health:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", r, 1) end
end

--------------------------------------------------------------------------------
-- Portraits on the player and target frames: 2D, 3D or the class icon, a square inside the frame (off by default).
-- Inside, so the frame keeps its size and everything docked to it stays where it is.
--------------------------------------------------------------------------------
do
    local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
    local KEY = { player = "portraitPlayer", target = "portraitTarget" }

    local function Flat(p, unit)
        if p.model then p.model:Hide() end
        p.tex:SetTexCoord(0.15, 0.85, 0.15, 0.85) -- the game draws a round picture: its square middle
        p.tex:Show()
        if not pcall(SetPortraitTexture, p.tex, unit) then p.tex:Hide() end
    end
    local function Class(p, unit)
        local ok, _, file = pcall(UnitClass, unit)
        file = ok and CysUICompat.Plain(file)
        local c = file and Flag(UnitIsPlayer(unit)) and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[file]
        if not c then return false end
        if p.model then p.model:Hide() end
        p.tex:SetTexture(CLASS_SHEET)
        p.tex:SetTexCoord(c[1] + 0.02, c[2] - 0.02, c[3] + 0.02, c[4] - 0.02)
        p.tex:Show()
        return true
    end
    local function Model(p, unit)
        -- only units the game is drawing have a model
        local ok, seen = pcall(function() return Flag(UnitIsVisible(unit)) end)
        if not (ok and seen) then return false end
        if not p.model then
            local okM, m = pcall(CreateFrame, "PlayerModel", nil, p)
            if not okM then return false end
            m:SetPoint("TOPLEFT", p.tex, "TOPLEFT", 0, 0)
            m:SetPoint("BOTTOMRIGHT", p.tex, "BOTTOMRIGHT", 0, 0)
            m:EnableMouse(false) -- clicks belong to the frame
            p.model = m
        end
        p.model:Show()
        local set, done = pcall(function()
            p.model:ClearModel()
            local r = p.model:SetUnit(unit)
            p.model:SetPortraitZoom(1)
            return r ~= false
        end)
        if not (set and done) then p.model:Hide() return false end
        p.tex:Hide()
        return true
    end

    local function Fill(f)
        local p = f.cysPort
        if not (p and p.mode and p:IsVisible() and UnitExists(f.unit)) then return end
        if p.mode == "class" and Class(p, f.unit) then return end
        if p.mode == "3d" and Model(p, f.unit) then return end
        Flat(p, f.unit) -- 2D, and what the other two fall back to (a monster has no class, a far unit no model)
    end

    local function Make(f)
        local p = CreateFrame("Frame", nil, f)
        p:SetFrameLevel(f:GetFrameLevel() + 1)
        local bg = p:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.055, 0.065, 1)
        p.tex = p:CreateTexture(nil, "ARTWORK")
        p.tex:SetAllPoints()
        p.line = p:CreateTexture(nil, "OVERLAY") -- hairline between picture and bars
        p.line:SetColorTexture(0, 0, 0, 1)
        p.line:SetWidth(1)
        f.cysPort = p
        p:RegisterEvent("PLAYER_ENTERING_WORLD")
        for _, e in ipairs({ "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_CONNECTION" }) do pcall(p.RegisterUnitEvent, p, e, f.unit) end
        if f.unit == "target" then p:RegisterEvent("PLAYER_TARGET_CHANGED") end
        p:SetScript("OnEvent", function() Fill(f) end)
        p:SetScript("OnShow", function() Fill(f) end)
        f:HookScript("OnSizeChanged", function() if p.mode then UF.ApplyPortraits() end end)
        return p
    end

    -- sizes and places; safe to call any time, waits for the end of a fight
    function UF.ApplyPortraits()
        if InCombatLockdown() then AfterCombat(UF.ApplyPortraits) return end
        for key, setting in pairs(KEY) do
            local f = UF.frames[key]
            local mode = DB()[setting]
            if mode ~= "2d" and mode ~= "3d" and mode ~= "class" then mode = nil end
            if f and f.health and (mode or f.cysPort) then
                local p = f.cysPort or Make(f)
                p.mode = mode
                local out = DB().portraitSide ~= "inner"
                local left = (key == "player") == out -- outer = away from the middle of the screen
                f.cysPortSide = left and "left" or "right"
                if mode then
                    local w = floor(max(12, min(f:GetHeight() - 2, f:GetWidth() * 0.35)) + 0.5)
                    f.cysPortW = w + 1
                    p:ClearAllPoints(); p.line:ClearAllPoints()
                    p:SetWidth(w)
                    if left then
                        p:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1); p:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
                        p.line:SetPoint("TOPLEFT", p, "TOPRIGHT", 0, 0); p.line:SetPoint("BOTTOMLEFT", p, "BOTTOMRIGHT", 0, 0)
                    else
                        p:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1); p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
                        p.line:SetPoint("TOPRIGHT", p, "TOPLEFT", 0, 0); p.line:SetPoint("BOTTOMRIGHT", p, "BOTTOMLEFT", 0, 0)
                    end
                else
                    f.cysPortW = nil
                end
                p:SetShown(mode ~= nil)
                UF.PlaceBars(f)
                if f.cysBig then CUI.BigLook.Layout(f) end
                Fill(f)
            end
        end
    end
end

-- The player frame's own power bar. "auto" (default) hides it while Cys's Resource Bar is on and always shown,
-- so rage / energy / mana isn't on screen twice; "show" / "hide" force it. The health bar takes the freed space.
-- Our own child frames only, but they sit in a secure button, so it waits until out of combat.
local powerWaiter
-- player frame shrunk to match the target (FitPlayer) hangs from the top of its box, otherwise from the center
local function AnchorToMover(f, m)
    f:ClearAllPoints()
    if f.cysTopAnchor then f:SetPoint("TOP", m.mover, "TOP", 0, 0)
    else f:SetPoint("CENTER", m.mover, "CENTER", 0, 0) end
end

function UF.ApplyPlayerPower()
    local f = UF.frames.player
    if not (f and f.power and f.health) then return end
    if InCombatLockdown() then
        if not powerWaiter then
            powerWaiter = CreateFrame("Frame")
            powerWaiter:SetScript("OnEvent", function(self)
                self:UnregisterEvent("PLAYER_REGEN_ENABLED")
                UF.ApplyPlayerPower()
            end)
        end
        powerWaiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    local mode = DB().playerPower or "auto"
    local hide = mode == "hide"
    if mode == "auto" then
        local rdb = CysUIDB.resource
        hide = CUI:IsModuleEnabled("resource") and _G.CysResourceBar ~= nil and not (rdb and rdb.show == "combat")
    end
    local was = f.powerHidden
    f.powerHidden = hide or nil
    f.power:SetShown(not hide)
    if f.powerText then f.powerText:SetShown(not hide) end
    if hide and f.cysCostBar then f.cysCostBar:Hide() end
    UF.PlaceBars(f)
    if was and not hide then UF:Update(f) end
    if f.cysBig then CUI.BigLook.Layout(f) end
    UF.FitPlayer()
    if CUI.ManaTickRefresh then CUI.ManaTickRefresh() end -- the mana line only stays on while this bar is hidden
end

-- secure frames only move out of combat: anything asked for mid-fight runs when it ends
local afterCombat, afterFrame = {}, nil
function AfterCombat(fn)
    afterCombat[fn] = true
    if not afterFrame then
        afterFrame = CreateFrame("Frame")
        afterFrame:SetScript("OnEvent", function(self)
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            local list = afterCombat
            afterCombat = {}
            for f in pairs(list) do pcall(f) end
        end)
    end
    afterFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

-- Matching heights: with the player power bar hidden (Resource Bar on), the player frame drops the power bar's
-- height so its health bar is exactly as tall as the target's and both line up along the top.
function UF.FitPlayer()
    local f, m = UF.frames.player, CUI.movers and CUI.movers.player
    if not (f and m and m.mover) then return end
    if InCombatLockdown() then AfterCombat(UF.FitPlayer) return end
    local e = CysUIDB.layout and CysUIDB.layout.player
    local fullH = (e and e.height) or m.defH or f:GetHeight()
    local cut = 0
    if f.powerHidden and DB().matchHeights ~= false then
        local t = UF.frames.target
        cut = ((t and t.power and t.cysPowerH) or f.cysPowerH or 7) + 1
    end
    if math.abs(f:GetHeight() - (fullH - cut)) > 0.1 then f:SetHeight(fullH - cut) end
    f.cysTopAnchor = cut > 0 or nil
    AnchorToMover(f, m)
end

-- The debuffs under the target frame start below the target cast bar when that sits there (joined to the frame or
-- simply parked under it), so a cast never covers them and they never jump when one starts.
local function PlaceDebuffs()
    local t = UF.frames.target
    if not t then return end
    local gap = 4
    local cb = CUI.CastBar and CUI.CastBar.bars and CUI.CastBar.bars.target
    if cb then
        pcall(function()
            if CUI.CastBar.Spot("target") == "under" then gap = gap + CUI.CastBar.Drop(cb) return end
            local s = t:GetEffectiveScale()
            local tl, tb, tw = t:GetRect()
            local cs = cb:GetEffectiveScale()
            local cl, cbot, cw, ch = cb:GetRect()
            tl, tb, tw, cl, cbot, cw, ch = tl * s, tb * s, tw * s, cl * cs, cbot * cs, cw * cs, ch * cs
            local drop = tb - (cbot + ch) -- space between the frame's bottom edge and the bar's top edge
            if cl < tl + tw and cl + cw > tl and drop > -4 * s and drop < 24 * s then gap = 4 + (tb - cbot) / s end
        end)
    end
    t.cysDebuffGap = gap
    if t.cysDebuffBox then
        t.cysDebuffBox:ClearAllPoints()
        t.cysDebuffBox:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -gap)
    end
end

-- Target of target docked to the target frame, so it moves with it: at its top right corner while the debuffs sit
-- under the frame, else flush under its right edge (under the target cast bar when that is joined to the frame).
-- Off: it goes back to its own layout spot.
function UF.DockToT()
    if InCombatLockdown() then AfterCombat(UF.DockToT) return end
    PlaceDebuffs()
    local f, t, m = UF.frames.targettarget, UF.frames.target, CUI.movers and CUI.movers.targettarget
    if not (f and m and m.mover) then return end
    if InCombatLockdown() then AfterCombat(UF.DockToT) return end
    if DB().dockToT ~= false and t then
        local gap = 3
        local cb = CUI.CastBar and CUI.CastBar.bars and CUI.CastBar.bars.target
        if cb and CUI.CastBar.Spot("target") == "under" then gap = gap + CUI.CastBar.Drop(cb) end
        f:ClearAllPoints()
        if UF.DebuffsUnder() then
            f:SetPoint("TOPLEFT", t, "TOPRIGHT", 6, 0)
        else
            f:SetPoint("TOPRIGHT", t, "BOTTOMRIGHT", 0, -gap)
        end
        m.mover:ClearAllPoints()
        m.mover:SetPoint("CENTER", f, "CENTER", 0, 0) -- its layout-mode box sits on it
        f.cysDocked = true
    elseif f.cysDocked then
        f.cysDocked = nil
        m.mover:ClearAllPoints() -- it sat on the frame: two frames can't hang off each other
        f:ClearAllPoints()
        f:SetPoint("CENTER", m.mover, "CENTER", 0, 0)
        CUI:ApplyLayout("targettarget")
    end
    if CUI.BossFrames and CUI.BossFrames.Dock then CUI.BossFrames.Dock() end -- the co-tank sits under it
end

-- Group leader: a small crown just left of the top-left corner of the leader's frame - on the party frames, and
-- on your own frame when you lead. Only shown while you are in a group.
function UF.UpdateLeaders()
    local on = DB().leaderIcon ~= false
    local grouped = IsInGroup and IsInGroup()
    for _, key in ipairs({ "player", "party1", "party2", "party3", "party4", "partyself" }) do
        local f = UF.frames[key]
        if f and f.overlay then
            if not f.leader then
                -- 18 px, pure gold, with a dark copy 1 px down-right as a shadow so it reads on any background
                f.leaderShadow = f.overlay:CreateTexture(nil, "OVERLAY", nil, 1)
                f.leaderShadow:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
                f.leaderShadow:SetVertexColor(0, 0, 0, 0.9)
                f.leaderShadow:SetSize(18, 18)
                f.leader = f.overlay:CreateTexture(nil, "OVERLAY", nil, 2)
                f.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
                f.leader:SetVertexColor(1, 0.86, 0.25)
                f.leader:SetSize(18, 18)
                f.leader:SetPoint("TOPRIGHT", f, "TOPLEFT", -2, 2)
                f.leaderShadow:SetPoint("TOPLEFT", f.leader, "TOPLEFT", 1, -1)
                if f.cysCell or f.cysBig then -- smaller, sitting on the top edge
                    f.leader:SetSize(14, 14); f.leaderShadow:SetSize(14, 14)
                    f.leader:ClearAllPoints()
                    f.leader:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 3, f.cysBig and -1 or -4)
                end
            end
            local show = false
            if on and grouped and UnitIsGroupLeader then
                local ok, lead = pcall(UnitIsGroupLeader, f.unit)
                show = ok and not Secret(lead) and lead and true or false
            end
            f.leader:SetShown(show)
            f.leaderShadow:SetShown(show)
        end
    end
end
function UF.SetupLeaderIcons()
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function() pcall(UF.UpdateLeaders) end)
    pcall(UF.UpdateLeaders)
end

-- Target accent: a soft gold line along the top edge of the target frame, so the frame you are fighting reads at
-- a glance. A flat line of our own, no glow.
function UF.ApplyTargetAccent()
    local f = UF.frames.target
    if not f or not f.overlay or f.cysBig then return end
    if not f.accentLine then
        -- a crisp 1 px line in the theme color (follows the Border color setting) with a soft glow fading down
        local t = W.Texture(f.overlay, "ARTWORK", T.glow)
        t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        t:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
        t:SetHeight(1)
        f.accentLine = t
        local g = f.overlay:CreateTexture(nil, "ARTWORK", nil, -1)
        g:SetTexture(FLAT)
        g:SetPoint("TOPLEFT", f.health, "TOPLEFT", 0, 0)
        g:SetPoint("TOPRIGHT", f.health, "TOPRIGHT", 0, 0)
        g:SetHeight(9)
        f.accentGlow = g
    end
    local c = T.glow
    if f.accentGlow.SetGradient and CreateColor then
        f.accentGlow:SetVertexColor(1, 1, 1, 1)
        pcall(f.accentGlow.SetGradient, f.accentGlow, "VERTICAL", CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], 0.32))
    else
        f.accentGlow:SetVertexColor(c[1], c[2], c[3], 0.15)
    end
    local on = DB().targetAccent ~= false
    f.accentLine:SetShown(on)
    f.accentGlow:SetShown(on)
end

-- Names on the player and target frames: small in the top-left corner of the health bar (the default), which
-- leaves the middle of the bar free for Frame Combat Text, or the classic larger name on the left.
-- Only font strings of our own are touched, so this is safe to change in combat.
function UF.ApplyNameStyle()
    local db = DB()
    local size = db.nameSize or 10
    local function Style(f, corner, cornerSize, plainSize, right)
        if not (f and f.name and f.health) or f.cysBig then return end
        f.name:ClearAllPoints()
        f.name:SetShadowColor(0, 0, 0, 1) -- a dark drop shadow keeps the name readable on bright class colors
        f.name:SetShadowOffset(1, -1)
        local hpRight = -5
        f.healthText:ClearAllPoints()
        if corner then
            -- one clean top row: name on the left, health on the right; the middle stays free for combat text
            f.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(cornerSize), "OUTLINE")
            f.healthText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(cornerSize + 1), "OUTLINE")
            f.healthText:SetPoint("TOPRIGHT", f.health, "TOPRIGHT", hpRight + 1, -2)
            f.name:SetPoint("TOPLEFT", f.health, "TOPLEFT", 4, -3)
            f.name:SetPoint("RIGHT", f.healthText, "LEFT", -6, 0)
        else
            f.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(plainSize), "OUTLINE")
            f.healthText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(f.cysHPSize or 11), "OUTLINE")
            f.healthText:SetPoint("RIGHT", f.health, "RIGHT", hpRight, 0)
            f.name:SetPoint("LEFT", f.health, "LEFT", 5, 0)
            f.name:SetPoint("RIGHT", f.healthText, "LEFT", -4, 0)
        end
    end
    local corner = db.nameCorner ~= false
    Style(UF.frames.player, corner, size, 11)
    Style(UF.frames.target, corner, size, 11)
    -- the small frames follow with a smaller font (party frames have their own look)
    local small = db.nameCornerSmall ~= false
    Style(UF.frames.targettarget, small, math.min(size, 9), 10)
    Style(UF.frames.pet, small, math.min(size, 9), 10)
    Style(UF.frames.focus, small, math.min(size, 9), 10)
end

-- Combat: crossed swords on the player frame while you are in combat (switch on the Unit Frames page)
function UF.SetupCombatIcon()
    local f = UF.frames.player
    if not f or f.cysCombat then return end
    if f.cysBig then UF.ApplyCombatIcon = function() CUI.BigLook.State(f) end return end -- right after your name
    local holder = CreateFrame("Frame", nil, f)
    holder:SetSize(20, 20)
    holder:SetPoint("CENTER", f, "TOPRIGHT", -4, -2)
    holder:SetFrameLevel(f:GetFrameLevel() + 8)
    holder:EnableMouse(false)
    local tex = holder:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
    tex:SetTexCoord(0.5, 1, 0, 0.49) -- the combat half of the state icon
    f.cysCombat = holder
    local function Apply()
        holder:SetShown(DB().combatIcon ~= false and (InCombatLockdown() or (UnitAffectingCombat and UnitAffectingCombat("player")) or false))
    end
    UF.ApplyCombatIcon = Apply
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_REGEN_DISABLED")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then holder:SetShown(DB().combatIcon ~= false)
        elseif event == "PLAYER_REGEN_ENABLED" then holder:Hide()
        else Apply() end
    end)
    Apply()
end

-- party members out of range fade; a player you target shows a rough distance
function UF.StartRangeCheck()
    if UF.rangeTicker then return end
    UF.rangeTicker = C_Timer.NewTicker(0.4, Guard("Unit frame range", function()
        local db = DB()
        for unit, f in pairs(UF.frames) do
            if f.IsShown and f:IsShown() then
                local alpha = 1
                local unit = f.unit or unit
                local friend = unit:find("^party") or f.cysBig == "cotank"
                    or (f.cysBig == "focus" and (Flag(UnitInParty(unit)) or Flag(UnitInRaid(unit)))) -- an enemy's range is not known
                local locked
                if f.cysCell and not UF.partyPreview and CUI.GroupLook.Changed(f, f.unit) then UF:Update(f) end -- resurrected, released...
                if f.cysCell and not UF.partyPreview and not f.cysFake and UnitExists(unit) then CUI.GroupLook.PvP(f, unit) end
                if (UF.partyPreview and f.cysCell) or f.cysFake then
                    locked = true -- the preview sets its own
                elseif f.cysCell and f.cysGone == "Offline" then
                    alpha = 0.5
                elseif db.rangeFade ~= false and friend and UnitExists(unit) and UnitInRange then
                    local inRange, checked = UnitInRange(unit)
                    if Secret(inRange) or Secret(checked) then
                        -- WoW Forever: range is a locked true/false; the frame can still apply it as alpha
                        locked = true
                        if f.SetAlphaFromBoolean then pcall(f.SetAlphaFromBoolean, f, inRange, 1, 0.4) end
                        f.cysRangeAlpha = nil
                    elseif checked and not inRange then alpha = 0.4 end
                end
                if not locked and f.cysRangeAlpha ~= alpha then f.cysRangeAlpha = alpha; f:SetAlpha(alpha) end
            end
        end
        local tf = UF.frames.target
        if tf and tf:IsShown() then
            if not tf.rangeText then
                tf.rangeText = tf.healthText:GetParent():CreateFontString(nil, "OVERLAY")
                tf.rangeText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(9), "OUTLINE")
                tf.rangeText:SetPoint("BOTTOMRIGHT", tf, "BOTTOMRIGHT", -5, 3)
                tf.rangeText:SetTextColor(0.75, 0.75, 0.75)
                if tf.cysBig then
                    tf.rangeText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
                    tf.rangeText:ClearAllPoints()
                    tf.rangeText:SetPoint("BOTTOMRIGHT", tf.health, "BOTTOMRIGHT", -6, 2)
                end
            end
            local txt = ""
            if db.targetRange ~= false and UnitExists("target") and UnitIsPlayer("target") and not UnitIsUnit("target", "player")
                and not UnitIsDead("target") and CheckInteractDistance
                and not InCombatLockdown() then -- Forever blocks it in combat
                if CheckInteractDistance("target", 3) then txt = "10 yd"
                elseif CheckInteractDistance("target", 1) then txt = "28 yd"
                else txt = "28+ yd" end
            end
            tf.rangeText:SetText(txt)
        end
    end))
end

CUI:RegisterModule({
    key = "unitframes",
    name = "Unit Frames",
    addon = "CysUI",
    desc = "Flat player, target, target-of-target, pet and party frames with auras and combo points. Raid frames are in their own Raid Frames module.",
    onEnable = UF.Enable,
    open = function() CUI:OpenConfig("Unit Frames") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- Keep the player and target frames clear of Cys's Cooldown bars: when a bar would run into one of them, the
-- frame slides outward (same size) until there is a small gap, and goes back to its layout spot when the bar
-- gets narrower again. Out of combat only (unit frames are locked during a fight). The frame's layout-mode box
-- slides with it (the shift is added to the box's spot, never saved), so layout mode shows where the frame is.
--------------------------------------------------------------------------------
local CLEAR_GAP = 6
local CLEAR_BARS = { "CysCooldownBar_main", "CysCooldownBar_utility" }
local clearPending, clearQueued = false, false

local function ScreenRect(f)
    local l, b, w, h = f:GetRect()
    if not (l and w) then return end
    local s = f:GetEffectiveScale()
    return l * s, b * s, (l + w) * s, (b + h) * s
end

function UF.KeepClear()
    clearQueued = false
    if InCombatLockdown() then clearPending = true return end
    clearPending = false
    local stance = CUI.movers and CUI.movers["cooldowns_stance"]
    if stance and stance.stanceAttached and not DB().stanceAttach then
        stance.stanceAttached = nil
        CUI:ApplyLayout("cooldowns_stance") -- unpinned: back to its own layout spot
    end
    local on = DB().keepClear ~= false
    for _, key in ipairs({ "player", "target" }) do
        local f, m = UF.frames[key], CUI.movers and CUI.movers[key]
        local p, rel, rp, mx, my
        if f and m and m.mover then p, rel, rp, mx, my = m.mover:GetPoint(1) end
        if p then
            -- back to the saved spot first (take off the shift added last time)
            local bx = mx - (m.cysShift or 0)
            m.mover:ClearAllPoints()
            m.mover:SetPoint(p, rel, rp, bx, my)
            m.cysShift = 0
            AnchorToMover(f, m)
            local fl, fb, fr, ft = ScreenRect(f)
            if on and fl then
                local gap = CLEAR_GAP * UIParent:GetEffectiveScale()
                local fc, shift = (fl + fr) / 2, 0
                for _, name in ipairs(CLEAR_BARS) do
                    local bar = _G[name]
                    if bar and bar:IsVisible() then
                        local bl, bb, br, bt = ScreenRect(bar)
                        -- room for the bar's widest stance (it can't be made in a fight): grow it the way it grows
                        local maxW = bl and type(bar.cysMaxW) == "number" and bar.cysMaxW * bar:GetEffectiveScale()
                        if maxW and maxW > br - bl then
                            local extra = maxW - (br - bl)
                            local pt = bar:GetPoint(1) or "CENTER"
                            if pt:find("LEFT") then br = br + extra
                            elseif pt:find("RIGHT") then bl = bl - extra
                            else bl, br = bl - extra / 2, br + extra / 2 end
                        end
                        if bl and bt > fb and bb < ft then -- the bar is level with the frame
                            if fc < (bl + br) / 2 then
                                shift = math.min(shift, bl - gap - fr) -- frame left of the bar: slide left
                            else
                                shift = math.max(shift, br + gap - fl) -- frame right of the bar: slide right
                            end
                        end
                    end
                end
                if shift ~= 0 then
                    local s = shift / m.mover:GetEffectiveScale()
                    m.mover:ClearAllPoints()
                    m.mover:SetPoint(p, rel, rp, bx + s, my)
                    m.cysShift = s
                end
            end
        end
    end
    if UF.AttachStance then UF.AttachStance() end -- defined just below
    if CUI.FollowPins then CUI:FollowPins() end -- the trinket buttons slide along when they are attached to a frame
end

-- the Cooldown Manager's stance icon pinned just left of the player frame, as tall as it (follows the frame)
local function AttachStance()
    local m, f = CUI.movers and CUI.movers["cooldowns_stance"], UF.frames.player
    if not (m and f and DB().stanceAttach) then return end
    -- the stance icon is a plain frame, so it can be re-pinned in combat too; if it ever is a protected one,
    -- wait for the fight to end instead
    if InCombatLockdown() and m.frame and m.frame.IsProtected and m.frame:IsProtected() then clearPending = true return end
    -- as tall as the player frame: scale the icon to the frame's height (layout mode's own scale returns when unpinned)
    local frame = m.frame
    local fh, sh = f:GetHeight() * f:GetEffectiveScale(), frame and frame:GetHeight()
    if frame and fh and fh > 0 and sh and sh > 0 then
        local s = fh / (sh * UIParent:GetEffectiveScale())
        frame:SetScale(s)
        m.mover:SetSize(frame:GetWidth() * s, frame:GetHeight() * s)
    end
    m.mover:ClearAllPoints()
    m.mover:SetPoint("RIGHT", f, "LEFT", -4, 0)
    m.stanceAttached = true
end
UF.AttachStance = AttachStance

local WatchBars
local function QueueKeepClear()
    if WatchBars then WatchBars() end -- bars built since the last look (the Cooldown Manager can load late)
    if clearQueued then return end
    clearQueued = true
    C_Timer.After(0, UF.KeepClear)
end
UF.QueueKeepClear = QueueKeepClear

local watchedBars = {}
function WatchBars()
    for _, name in ipairs(CLEAR_BARS) do
        local bar = _G[name]
        if bar and not watchedBars[bar] then
            watchedBars[bar] = true
            bar:HookScript("OnSizeChanged", QueueKeepClear)
            bar:HookScript("OnShow", QueueKeepClear)
            bar:HookScript("OnHide", QueueKeepClear)
        end
    end
end

local clearWatch = CreateFrame("Frame")
clearWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
clearWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
clearWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
local clearHooked = false
clearWatch:SetScript("OnEvent", function(_, event)
    if not next(UF.frames) then return end -- unit frames off
    if event == "PLAYER_REGEN_ENABLED" then
        if clearPending then QueueKeepClear() end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- last moment the frames can still be moved: settle them now, not after the fight
        WatchBars()
        if not InCombatLockdown() then pcall(UF.KeepClear) end
        return
    end
    if not clearHooked then
        clearHooked = true
        hooksecurefunc(CUI, "ApplyLayout", function(_, key)
            -- ApplyLayout just put the box back on its saved spot: no shift on it any more
            if (key == "player" or key == "target") and CUI.movers[key] then CUI.movers[key].cysShift = 0 end
            -- the Cooldown Manager re-places its stance icon (also mid-fight): pin it back straight away
            if key == "cooldowns_stance" then AttachStance() end
            if key == "player" then UF.FitPlayer() end
            if key == "targettarget" or key == "target" or key == "castbar_target" then UF.DockToT() end
            if key == "player" or key == "target" or (type(key) == "string" and key:find("^cooldowns_")) then QueueKeepClear() end
        end)
        if CUI.ApplyLayoutFilter then hooksecurefunc(CUI, "ApplyLayoutFilter", QueueKeepClear) end
        for _, key in ipairs({ "player", "target" }) do
            local f = UF.frames[key]
            if f then f:HookScript("OnSizeChanged", QueueKeepClear) end
        end
    end
    -- Cys's Cooldown bars are built a little after login
    for _, t in ipairs({ 0.5, 2, 5, 10, 20 }) do
        C_Timer.After(t, function() WatchBars(); QueueKeepClear() end)
    end
end)

CUI:RegisterPage("Unit Frames", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Look", width):SetPoint("TOPLEFT", 0, -4)

    local colors = W.Checkbox(page, "Class and reaction colored health bars", function() return db.classColors end,
        function(on) db.classColors = on; for _, f in pairs(UF.frames) do if UnitExists(f.unit) then UF:Update(f) end end end)
    colors:SetPoint("TOPLEFT", 4, -34)

    local textBtn = W.Dropdown(page, 230, { { "both", "value and percent" }, { "value", "value" }, { "percent", "percent" } },
        function() return db.healthText end,
        function(v)
            db.healthText = v
            for _, f in pairs(UF.frames) do if UnitExists(f.unit) then UF:Update(f) end end
        end, "Health text: ")
    textBtn:SetPoint("TOPLEFT", 4, -66)

    local manaBtn = W.Dropdown(page, 230, { { "current", "current" }, { "valuepct", "value and percent" }, { "both", "current / max" }, { "percent", "percent" }, { "off", "off" } },
        function() return db.manaText or "current" end,
        function(v)
            db.manaText = v
            for _, f in pairs(UF.frames) do if f.powerText and UnitExists(f.unit) then UF:Update(f) end end
        end, "Mana number (player): ")
    manaBtn:SetPoint("TOPLEFT", 4, -98)

    local clean = CUI.BigLook.On()
    W.Dropdown(page, 340, { { "clean", "clean, like the party and raid frames" }, { "old", "the older look" } },
        function() return db.frameLook == "old" and "old" or "clean" end,
        function(v) db.frameLook = v; CUI:Print("Frame look changed. Type /reload to see it.") end,
        "Frame look (reload): "):SetPoint("TOPLEFT", 4, -126)

    local rfade = W.Checkbox(page, "Fade party members who are out of range", function() return db.rangeFade ~= false end,
        function(on) db.rangeFade = on end)
    rfade:SetPoint("TOPLEFT", 4, -156)
    local rtext = W.Checkbox(page, "Show a rough distance on a player you target (10 / 28 / 28+ yd)", function() return db.targetRange ~= false end,
        function(on) db.targetRange = on end)
    rtext:SetPoint("TOPLEFT", 4, -182)

    W.Header(page, "Which frames (needs a /reload)", width):SetPoint("TOPLEFT", 0, -222)
    local y = -252
    for _, row in ipairs({ { "player", "Player" }, { "target", "Target (with buffs, debuffs, combo points)" },
                           { "targettarget", "Target of target" }, { "pet", "Pet" }, { "focus", "Focus (WoW Forever; /focus sets it)" },
                           { "party", "Party" } }) do
        local cb = W.Checkbox(page, row[2], function()
            if row[1] == "focus" then return db.focus ~= false end
            return db[row[1]]
        end, function(on) db[row[1]] = on and true or false end)
        cb:SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local combat = W.Checkbox(page, "Show a combat icon on the player frame", function() return db.combatIcon ~= false end,
        function(on) db.combatIcon = on and true or false; if UF.ApplyCombatIcon then UF.ApplyCombatIcon() end end)
    combat:SetPoint("TOPLEFT", 4, y - 4)
    y = y - 30
    if CUI.BigLook and CUI.BigLook.On() then
        W.Checkbox(page, "Red edge around the player frame while in combat", function() return db.combatEdge ~= false end,
            function(on) db.combatEdge = on and true or false; CUI.BigLook.CombatEdge() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function RefreshAll() for _, f in pairs(UF.frames) do if UnitExists(f.unit) then UF:Update(f) end end end
    local rows
    if clean then
        W.Stepper(page, "Text size", function() return db.frameText or 14 end,
            function(v) db.frameText = v; CUI.BigLook.LayoutAll() end, 10, 18, 1):SetPoint("TOPLEFT", 4, y - 4)
        y = y - 30
        rows = {
            { "missing", "Missing health on your frame and on friends", RefreshAll },
            { "executeMark", "Execute mark at 20% on the target (Warrior, Paladin)", RefreshAll },
            { "eliteTag", "Elite / Rare / Boss tag beside the name", RefreshAll },
        }
    else
        local corner = W.Checkbox(page, "Name and health on one top row (player and target)", function() return db.nameCorner ~= false end,
            function(on) db.nameCorner = on and true or false; UF.ApplyNameStyle() end)
        corner:SetPoint("TOPLEFT", 4, y - 4)
        y = y - 28
        local nameSize = W.Stepper(page, "Corner name size", function() return db.nameSize or 10 end,
            function(v) db.nameSize = v; UF.ApplyNameStyle() end, 7, 14, 1)
        nameSize:SetPoint("TOPLEFT", 24, y - 4)
        y = y - 30
        rows = {
            { "nameCornerSmall", "Corner names on target of target and pet too", UF.ApplyNameStyle },
            { "eliteTag", "Elite / Rare / Boss tag beside the name", RefreshAll },
            { "targetAccent", "Gold accent and soft glow along the top of the target frame", function() UF.ApplyTargetAccent() end },
        }
    end
    for _, r in ipairs({
        { "matchHeights", "Player health bar as tall as the target's (when the player power bar is hidden)", function() UF.FitPlayer() end },
        { "dockToT", "Dock target of target to the target frame (off: place it yourself)", function() UF.DockToT() end },
        { "leaderIcon", "Crown beside the group leader (player and party frames)", function() UF.UpdateLeaders() end },
    }) do rows[#rows + 1] = r end
    for _, row in ipairs(rows) do
        local cb = W.Checkbox(page, row[2], function() return db[row[1]] ~= false end,
            function(on) db[row[1]] = on and true or false; row[3]() end)
        cb:SetPoint("TOPLEFT", 4, y - 4)
        y = y - 26
    end
    local function Repaint()
        for _, f in pairs(UF.frames) do
            if f.health then f.health.cysPaint = nil end
            if f.power then f.power.cysPaint = nil end
            f.cysBigKey = nil
        end
        RefreshAll(); UF.RefreshPartyPreview()
    end
    local styleBtn = W.Dropdown(page, 340, clean and { { "gradient", "class and reaction color" }, { "dark", "dark, names in color" } } or {
            { "gradient", "Gradient (modern, default)" }, { "dark", "Dark (flat, deep colors)" }, { "bright", "Bright (flat class colors)" } },
        function() local v = HealthStyle(); return (clean and v ~= "dark") and "gradient" or v end,
        function(v) db.healthStyle = v; Repaint() end, "Health bar look: ")
    styleBtn:SetPoint("TOPLEFT", 4, y - 6)
    y = y - 34
    local ppBtn = W.Dropdown(page, 340, {
            { "auto", "hide while Cys's Resource Bar is on" }, { "show", "always show" }, { "hide", "always hide" } },
        function() return db.playerPower or "auto" end,
        function(v) db.playerPower = v; UF.ApplyPlayerPower() end, "Player power bar: ")
    ppBtn:SetPoint("TOPLEFT", 4, y - 6)
    y = y - 34
    local PORTRAITS = { { "off", "off" }, { "2d", "2D picture" }, { "3d", "3D model" }, { "class", "class icon" } }
    for _, row in ipairs({ { "portraitPlayer", "Player portrait: " }, { "portraitTarget", "Target portrait: " } }) do
        W.Dropdown(page, 340, PORTRAITS, function() return db[row[1]] or "off" end,
            function(v) db[row[1]] = v; UF.ApplyPortraits() end, row[2]):SetPoint("TOPLEFT", 4, y - 6)
        y = y - 34
    end
    W.Dropdown(page, 340, { { "outer", "outer edges" }, { "inner", "toward the middle" } },
        function() return db.portraitSide or "outer" end,
        function(v) db.portraitSide = v; UF.ApplyPortraits() end, "Portrait side: "):SetPoint("TOPLEFT", 4, y - 6)
    y = y - 34
    y = y - 4
    local function DebuffsChanged()
        UF.RebuildAuras()
        UF.DockToT()
        if CUI.RaidDebuffs and CUI.RaidDebuffs.Refresh then CUI.RaidDebuffs.Refresh() end
    end
    local tot = W.Checkbox(page, "Show target of target when alone too", function() return db.totSolo end,
        function(on) db.totSolo = on and true or false; UF.WatchToT() end)
    tot:SetPoint("TOPLEFT", 4, y - 4)
    y = y - 32
    W.Dropdown(page, 340, { { "under", "under the frame, big" }, { "above", "above the frame" } },
        function() return db.targetDebuffs or "under" end,
        function(v) db.targetDebuffs = v; DebuffsChanged() end, "Target debuffs: "):SetPoint("TOPLEFT", 4, y - 6)
    y = y - 34
    W.Dropdown(page, 340, { { "auto", "all in a party, raid debuffs in a raid" }, { "raid", "raid debuffs only" },
                            { "all", "every debuff" }, { "none", "none" } },
        function() return db.otherDebuffs or "auto" end,
        function(v) db.otherDebuffs = v; DebuffsChanged() end, "From others: "):SetPoint("TOPLEFT", 4, y - 6)
    y = y - 34
    W.Stepper(page, "Debuff icon size (under)", function() return db.debuffSize or 36 end,
        function(v) db.debuffSize = v; DebuffsChanged() end, 24, 48, 2, " px"):SetPoint("TOPLEFT", 4, y - 10)
    y = y - 30
    local auraSize = W.Stepper(page, "Icon size above the frame", function() return db.auraSize or 24 end,
        function(v) db.auraSize = v; UF.RebuildAuras() end, 16, 40, 2, " px")
    auraSize:SetPoint("TOPLEFT", 4, y - 10)
    y = y - 40

    local clearCb = W.Checkbox(page, "Keep player and target frames clear of the cooldown bars",
        function() return db.keepClear ~= false end,
        function(on) db.keepClear = on and true or false; UF.KeepClear() end)
    clearCb:SetPoint("TOPLEFT", 4, y)
    y = y - 26
    local stanceCb = W.Checkbox(page, "Pin the stance icon to the left of the player frame (same height)",
        function() return db.stanceAttach end,
        function(on) db.stanceAttach = on and true or false; UF.KeepClear() end)
    stanceCb:SetPoint("TOPLEFT", 4, y)
    y = y - 30

    W.Header(page, "Party (for healers)", width):SetPoint("TOPLEFT", 0, y - 8)
    y = y - 38
    local sortCb = W.Checkbox(page, "Order party frames tank, healer, then damage", function() return db.partySort ~= false end,
        function(on) db.partySort = on and true or false; if UF.LayoutParty then UF.LayoutParty() end end)
    sortCb:SetPoint("TOPLEFT", 4, y)
    y = y - 26
    local function PartyRefresh() if UF.RefreshParty then UF.RefreshParty() end end
    local selfL = W.Text(page, 12, T.accent)
    selfL:SetPoint("TOPLEFT", 24, y - 5)
    selfL:SetText("Yourself in the party frames")
    W.Dropdown(page, 230, { { false, "not shown" }, { true, "shown" } }, function() return db.partySelf and true or false end,
        function(v) db.partySelf = v; if UF.ApplyPartySelf then UF.ApplyPartySelf() end end):SetPoint("TOPLEFT", 242, y)
    y = y - 30
    if CUI.GroupDB then
        local barL = W.Text(page, 12, T.accent)
        barL:SetPoint("TOPLEFT", 24, y - 5)
        barL:SetText("Bars (party and raid)")
        W.Dropdown(page, 230, { { "class", "class color" }, { "dark", "dark, names in class color" } },
            function() return CUI.GroupDB().barStyle end, function(v)
                CUI.GroupDB().barStyle = v
                PartyRefresh()
                if CUI.RaidFrames and CUI.RaidFrames.RefreshAll then CUI.RaidFrames.RefreshAll() end
            end):SetPoint("TOPLEFT", 242, y)
        y = y - 30
    end
    for _, row in ipairs({
        { "partyManaOnly", "Power bars for mana users only (no rage / energy)" },
        { "partyDebuffs", "Debuffs I can't remove, beside each party member" },
        { "partyDispel", "Outline and color the frame when there is something to dispel" },
        { "partyDispelOnly", "Only debuffs I can remove right now" },
    }) do
        local cb = W.Checkbox(page, row[2], function() return db[row[1]] ~= false end,
            function(on) db[row[1]] = on and true or false; PartyRefresh() end)
        cb:SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local ptest = W.Button(page, 240, 22, "Preview a full party (on / off)")
    ptest:SetPoint("TOPLEFT", 4, y - 4)
    ptest:SetScript("OnClick", function() UF.PartyTest() end)
    y = y - 32

    local note = W.Notes(page, 4, y - 52, width, "", {
            "Frames can only be moved or resized out of combat.",
            "The line on top of target of target: green = the mob is on you, yellow = you are losing it, blue = on your co-tank, orange = loose. It follows Threat coloring on the Nameplates page.",
            "Clear of the cooldown bars: if a Cys Cooldown bar runs into the player or target frame, the frame (and its layout box) slides outward, same size, until there is a small gap; it goes back when the bar gets narrower.",
            "Debuffs under the target frame: yours are big and keep the same order (Warrior: Sunder Armor, Thunder Clap, Rend, Demoralizing Shout; Sunder, Thunder Clap and Demoralizing Shout count from any Warrior). Other players' sit small under them. The time turns orange for the last 5 seconds.",
            "Portraits sit inside the frame, so it keeps its size. The class icon is for players; monsters show their 2D picture. A 3D model needs the unit close enough to be drawn, else you see the 2D picture.",
            "Raid frames have their own page (Raid Frames). What you cast on them, big cooldowns, aggro, role icons and the PvP tag are set there for both.",
            "Party outline colors: blue Magic, purple Curse, brown Disease, green Poison.",
            "Only debuffs I can remove goes by the cures you have learned (warlocks: Felhunter out).",
            "A frame you untick keeps Blizzard's version.",
            "If anything looks wrong, untick Unit Frames under Modules and reload: the game's own frames come straight back.",
        })
end)
