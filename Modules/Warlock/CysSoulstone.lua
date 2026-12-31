--------------------------------------------------------------------------------
-- Cys's UI - Soulstone
--
-- One button for the whole job, next to the Curse and Bane buttons:
--   * no stone in your bags: a click makes one
--   * a stone is ready: a click puts it on the name under the button (alone: you, in a group: the healer)
--   * the stone is out: the button is dimmed and shows who has it and the time until the next one
--   * the number in the corner: the Soul Shards you carry, red when you have none
-- Right-click picks somebody else; that lasts until you leave the group.
-- The game only lets an addon change what a button does between fights. So the button gets the first pick AND a few
-- to fall back on, and the game itself skips whoever is dead when you click.
-- Settings: /cui -> Soulstone. On an action bar: /click CysSoulstoneButton (the settings page makes the macro).
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "soulstone", name = "Soulstone", class = "WARLOCK",
    desc = "Warlock only: one button that makes your Soulstone and puts it on the right person. Alone that is you, in a group the healer. It shows who gets it, who has it and when the next one is ready.",
    open = function() CysUI:OpenConfig("Soulstone") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Secret, Plain, Flag = Compat.Secret, Compat.Plain, Compat.Flag
local floor, max, min = math.floor, math.max, math.min

CysUIDB.soulstone = CysUIDB.soulstone or {}
local db = CysUIDB.soulstone
for k, v in pairs({ dock = true, size = 36, label = true, count = true }) do
    if db[k] == nil then db[k] = v end
end
CysUICharDB = CysUICharDB or {}
CysUICharDB.soulstone = CysUICharDB.soulstone or {}
local mine = CysUICharDB.soulstone -- { pick = your own choice for this group, name / class / at = the last one you put on }

local STONES  = { 5232, 16892, 16893, 16895, 16896 }      -- Minor, Lesser, Soulstone, Greater, Major
local CREATE  = { [693] = 1, [20752] = 2, [20755] = 3, [20756] = 4, [20757] = 5 }
local BUFF    = { names = { "Soulstone Resurrection" }, ids = { 20707, 20762, 20763, 20764, 20765 } }
local IS_USE  = {}
for _, id in ipairs(BUFF.ids) do IS_USE[id] = true end
local SHARD, COOLDOWN = 6265, 1800
local ICON = "Interface\\Icons\\INV_Misc_Orb_04"
local MACRO = "Cys Soulstone"
local GOLD, RED, GREY = { 0.949, 0.769, 0.227 }, { 1, 0.42, 0.37 }, W.GREY
-- who can bring the others back (on Forever Druids can too, out of combat). Shamans can already get up by themselves.
local REZZER = { PRIEST = true, PALADIN = true, DRUID = true }

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------
local createSpell, rank -- the spell's name, and the highest rank you know when the game tells
local function ScanSpells()
    createSpell, rank = nil, nil
    for name in pairs(Compat.KnownSpells()) do
        if type(name) == "string" and name:find("^Create Soulstone") then createSpell = name break end
    end
    if not createSpell then return end
    local known = C_SpellBook and C_SpellBook.IsSpellKnown or IsSpellKnown
    for id, r in pairs(CREATE) do
        local ok, has = pcall(known, id)
        if ok and Flag(has) and r > (rank or 0) then rank = r end
    end
end

local function Count(id)
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    local ok, n = pcall(f, id)
    return ok and type(n) == "number" and not Secret(n) and n or 0
end

local function Shards() -- nil when the game won't say: then no number, never a wrong 0
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    local ok, n = pcall(f, SHARD)
    if ok and not Secret(n) and type(n) == "number" then return n end
end

local function StoneInBags()
    for i = #STONES, 1, -1 do if Count(STONES[i]) > 0 then return STONES[i] end end
end

local function Clean(v) v = Plain(v); return type(v) == "string" and v ~= "" and v or nil end
local function FullName(u) return Clean(GetUnitName and GetUnitName(u, true) or UnitName(u)) end
local function ShortName(n) return n and (n:match("^([^%-]+)") or n) end
local function Class(u) local _, c = UnitClass(u); return Clean(c) end
local function Me(u) return Flag(UnitIsUnit(u, "player")) end

local function Units()
    local units = { "player" }
    if IsInRaid() then
        units = {}
        for i = 1, GetNumGroupMembers() do units[i] = "raid" .. i end
    elseif IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
    end
    return units
end

local function FindUnit(name)
    if not name then return end
    for _, u in ipairs(Units()) do if FullName(u) == name then return u end end
end

local function Alive(u) return Flag(UnitExists(u)) and Flag(UnitIsConnected(u)) and not Flag(UnitIsDeadOrGhost(u)) end

local function Near(u) -- true, false, or nil when the game won't say
    if Me(u) then return true end
    if not UnitInRange then return nil end
    local ok, r, checked = pcall(UnitInRange, u)
    if not ok or Secret(r) or Secret(checked) or not checked then return nil end
    return r and true or false
end

local function Healer(u)
    if not UnitGroupRolesAssigned then return false end
    local ok, r = pcall(UnitGroupRolesAssigned, u)
    return ok and Plain(r) == "HEALER"
end

-- the seconds until the next stone can be used, 0 when it can now
local function TimeLeft()
    local f = C_Item and C_Item.GetItemCooldown or GetItemCooldown
    local id = StoneInBags() or STONES[rank or 1]
    local said -- the game gave a plain answer: no cooldown
    if f then
        local ok, start, dur = pcall(f, id)
        if ok and type(start) == "number" and type(dur) == "number" and not Secret(start) and not Secret(dur) then
            if start > 0 and dur > 2 then return max(0, start + dur - GetTime()) end -- (2 or less is the global cooldown)
            said = true
        end
    end
    -- without a stone in the bags the game may not answer: then your own last one counts
    local left = mine.at and mine.at + COOLDOWN - time() or 0
    if left > COOLDOWN then left = 0 end
    -- a stone in the bags that isn't on cooldown is the game's own word for ready
    if left > 0 and said and StoneInBags() and time() - mine.at > 5 then return 0 end
    return max(0, left)
end

--------------------------------------------------------------------------------
-- Who gets it
--------------------------------------------------------------------------------
local plan = {}  -- the units in order: the first one that lives gets the stone
local why        -- why the first one: "alone" | "pick" | "healer" | "rezzer" | "self"

-- 1 = healers who can bring others back, 2 = other healers (Shaman), 3 / 4 = the same without a healer role, near you
local function Score(u)
    local class, near = Class(u), Near(u)
    if Healer(u) then return REZZER[class] and 1 or 2 end
    if near == false then return nil end -- somebody far away only counts when he is your healer
    if REZZER[class] then return 3 end
    if class == "SHAMAN" then return 4 end
end

local lastFirst -- the name picked last time: with equal choices it stays the same one
local function MakePlan()
    wipe(plan)
    why = "alone"
    if not IsInGroup() then plan[1] = "player"; lastFirst = nil return end
    local pick = FindUnit(mine.pick)
    if pick and not Alive(pick) then pick = nil end
    local list = {}
    for i, u in ipairs(Units()) do
        if u ~= pick and not Me(u) and Alive(u) and Flag(UnitIsVisible(u)) then
            local s = Score(u)
            if s then list[#list + 1] = { unit = u, score = s, name = FullName(u) or "", i = i } end
        end
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        local la, lb = a.name == lastFirst, b.name == lastFirst
        if la ~= lb then return la end
        return a.i < b.i
    end)
    if pick then plan[1] = pick; why = "pick" end
    for _, c in ipairs(list) do
        if #plan >= 4 then break end
        -- somebody else's stone is on them already: the next one (when the game won't say, it isn't there)
        if Compat.HasBuff(c.unit, BUFF.names, BUFF.ids) ~= true then
            if #plan == 0 then why = c.score <= 2 and "healer" or "rezzer"; lastFirst = c.name end
            plan[#plan + 1] = c.unit
        end
    end
    if #plan == 0 then why = "self" end
    if not (pick and Me(pick)) then plan[#plan + 1] = "player" end
end

local function Chosen() -- who a click gives it to right now (somebody can have died since the fight began)
    for _, u in ipairs(plan) do if u == "player" or Alive(u) then return u end end
    return "player"
end

--------------------------------------------------------------------------------
-- The button
--------------------------------------------------------------------------------
local anchor = CreateFrame("Frame", "CysSoulstoneAnchor", UIParent)
anchor:SetSize(db.size, db.size)
anchor:SetPoint("CENTER", UIParent, "CENTER", -138, 40)
local mover = CUI:RegisterMovable(anchor, "soulstone", "Soulstone", { point = "CENTER", x = -138, y = 40, pinOutOfCombat = true })

local b = CreateFrame("Button", "CysSoulstoneButton", anchor, "SecureActionButtonTemplate")
b:RegisterForClicks("AnyUp")
b:SetAttribute("useOnKeyDown", false)
-- Never type "macro" here: the game doesn't let one macro start another, so the macro on your action bar would do
-- nothing. Right before each click the game itself goes down the list and takes the first one that lives.
local head = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
SecureHandlerWrapScript(b, "OnClick", head, [=[
    local list = self:GetAttribute("cys-who")
    if list then self:SetAttribute("*unit1", (SecureCmdOptionParse(list))) end
]=]) -- (before anything is hooked onto its clicks)
W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
b.icon = b:CreateTexture(nil, "ARTWORK")
b.icon:SetPoint("TOPLEFT", 1, -1)
b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
b.icon:SetTexture(ICON)
b.hl = b:CreateTexture(nil, "HIGHLIGHT")
b.hl:SetAllPoints(b.icon)
b.hl:SetColorTexture(1, 1, 1, 0.12)
W.Border(b, 1, T.tint, "OVERLAY")
b.time = W.Text(b, 13, T.text, "CENTER")
b.time:SetFont(Compat.Font(), Compat.FontSize(13), "OUTLINE")
b.time:SetPoint("CENTER", 0, 0)
b.name = W.Text(b, 11, T.text, "CENTER")
b.name:SetFont(Compat.Font(), Compat.FontSize(11), "OUTLINE")
b.name:SetPoint("TOP", b, "BOTTOM", 0, -3)
b.name:SetWidth(100)
b.name:SetWordWrap(false)
b.count = W.Text(b, 12, T.text, "RIGHT")
b.count:SetFont(Compat.Font(), Compat.FontSize(12), "OUTLINE")
b.count:SetPoint("BOTTOMRIGHT", -2, 2)
b:Hide()

local function Docked()
    local at = _G.CysWarlockAnchor
    return db.dock and at or nil
end

local function Place()
    if InCombatLockdown() then return end
    local at = Docked()
    local s = at and CysUIDB.warlock and CysUIDB.warlock.size or db.size
    anchor:SetSize(db.size, db.size)
    b:SetSize(s, s)
    b:ClearAllPoints()
    if at then
        local curse, bane = _G.CysCurseButton, _G.CysBaneButton
        local any = (curse and curse:IsShown()) or (bane and bane:IsShown())
        b:SetPoint("LEFT", at, any and "RIGHT" or "LEFT", any and 4 or 0, 0)
    else
        b:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    end
    if mover then mover.disabled = at and true or false end -- beside the Curse buttons it has no box of its own
end

local function Clock(s)
    if s >= 60 then return math.ceil(s / 60) .. "m" end
    return tostring(max(1, math.ceil(s)))
end

local function NameColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.95, 0.95, 0.95
end

-- "ready" | "wait" | "make" | "noshard" | "out", and the seconds left when it is out
local function Stage()
    local left = TimeLeft()
    if left > 0 then return "out", left end
    if StoneInBags() then
        -- made in this fight: the button can only learn that when it ends
        return InCombatLockdown() and b:GetAttribute("*type1") ~= "item" and "wait" or "ready"
    end
    return Count(SHARD) > 0 and "make" or "noshard"
end

-- the game names people in more than one way: "Anna", "Anna-Realm", or first and last name
local function Same(a, c)
    a, c = ShortName(a), ShortName(c)
    if not a or not c then return false end
    return a == c or a:sub(1, #c + 1) == c .. " " or c:sub(1, #a + 1) == a .. " "
end

local function Holder() -- the one you put it on, as long as the game doesn't say it is gone
    if not mine.name or not mine.at or time() - mine.at >= COOLDOWN then return end
    local u = mine.me and "player" or FindUnit(mine.name)
    if u and time() - mine.at > 5 and Flag(UnitIsVisible(u)) and Compat.HasBuff(u, BUFF.names, BUFF.ids) == false then return nil, true end
    return mine.name
end

local function PaintLook() -- only pictures and text: allowed in combat too
    local stage, left = Stage()
    b.icon:SetDesaturated(stage == "out" or stage == "noshard")
    b.icon:SetAlpha((stage == "ready" and 1) or ((stage == "make" or stage == "wait") and 0.75) or 0.45)
    b.time:SetText(stage == "out" and Clock(left) or "")
    local far = stage == "ready" and not InCombatLockdown() and Near(Chosen()) == false
    b.icon:SetVertexColor(1, far and 0.35 or 1, far and 0.35 or 1)
    local shards = db.count and Shards()
    b.count:SetText(shards or "")
    if shards == 0 then b.count:SetTextColor(RED[1], RED[2], RED[3]) else b.count:SetTextColor(1, 1, 1) end
    b.name:SetShown(db.label and true or false)
    if stage == "ready" then
        local u = Chosen()
        b.name:SetText(Me(u) and "You" or ShortName(FullName(u)) or "?")
        b.name:SetTextColor(NameColor(Class(u)))
    elseif stage == "out" then
        local who = Holder()
        b.name:SetText(who and (mine.me and "You" or ShortName(who)) or "Used")
        if who then b.name:SetTextColor(NameColor(mine.class)) else b.name:SetTextColor(GREY[1], GREY[2], GREY[3]) end
    elseif stage == "wait" then
        b.name:SetText("After fight")
        b.name:SetTextColor(GREY[1], GREY[2], GREY[3])
    elseif stage == "make" then
        b.name:SetText("Make one")
        b.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
        b.name:SetText("No shard")
        b.name:SetTextColor(RED[1], RED[2], RED[3])
    end
end

local function WhoList() -- "[@party2,help,nodead]party2;[@party1,help,nodead]party1;player"
    local s = ""
    for _, u in ipairs(plan) do
        if u ~= "player" then s = s .. "[@" .. u .. ",help,nodead]" .. u .. ";" end
    end
    return s .. "player"
end

local function Set(k, v) if b:GetAttribute(k) ~= v then b:SetAttribute(k, v) end end
local function Write() -- what a click does: only between fights
    if InCombatLockdown() then return end
    local stone = StoneInBags()
    Set("*type1", stone and "item" or "spell")
    Set("*item1", stone and "item:" .. stone or nil)
    Set("*spell1", not stone and createSpell or nil)
    Set("cys-who", stone and WhoList() or nil)
    Set("*unit1", stone and plan[1] or nil)
end

local Tip
local function Update()
    if InCombatLockdown() then
        if b:IsShown() then PaintLook() end
        return
    end
    b:SetShown(createSpell and true or false)
    if not createSpell then return end
    Place()
    MakePlan()
    Write()
    PaintLook()
    if GameTooltip:IsShown() and GameTooltip:GetOwner() == b then Tip() end
end

local soon
local function Soon()
    if soon then return end
    soon = true
    C_Timer.After(0.2, function() soon = nil; Update() end)
end

--------------------------------------------------------------------------------
-- Tooltip
--------------------------------------------------------------------------------
local WHY = { alone = "You are on your own", pick = "Your own pick for this group", healer = "Healer of the group",
              rezzer = "Can bring the others back", self = "Nobody near who can bring you back" }
Tip = function()
    local stage, left = Stage()
    local grey = function(t) GameTooltip:AddLine(t, 0.63, 0.65, 0.69) end
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:AddLine("Soulstone", 1, 0.82, 0)
    if stage == "out" then
        local who, gone = Holder()
        if who then GameTooltip:AddLine("On " .. (mine.me and "you" or ShortName(who)), NameColor(mine.class))
        elseif gone then grey("It was used, or it is no longer on " .. (mine.me and "you" or ShortName(mine.name))) end
        GameTooltip:AddLine("Next one in " .. Clock(left), 0.95, 0.95, 0.95)
        if not StoneInBags() and Count(SHARD) > 0 then grey("Click: make the next one now") end
    elseif stage == "ready" then
        local u = Chosen()
        GameTooltip:AddLine("Click: put it on " .. (Me(u) and "you" or ShortName(FullName(u)) or "?"), NameColor(Class(u)))
        if u == plan[1] and WHY[why] then grey(WHY[why]) end
        if not InCombatLockdown() and Near(u) == false then GameTooltip:AddLine("Out of range", RED[1], RED[2], RED[3]) end
    elseif stage == "wait" then
        grey("You made this one in the fight: the button can use it when the fight ends")
    elseif stage == "make" then
        GameTooltip:AddLine("Click: make a Soulstone", 0.95, 0.95, 0.95)
        grey("Costs one Soul Shard")
    else
        GameTooltip:AddLine("You need a Soul Shard to make one", RED[1], RED[2], RED[3])
    end
    local shards = Shards()
    if shards then GameTooltip:AddLine("Soul Shards: " .. shards, 0.95, 0.95, 0.95) end
    if IsInGroup() then grey("Right-click: pick somebody else") end
    GameTooltip:Show()
end
b:HookScript("OnEnter", function() Tip() end)
b:HookScript("OnLeave", function() GameTooltip:Hide() end)

--------------------------------------------------------------------------------
-- Right-click: pick somebody
--------------------------------------------------------------------------------
local ROW_W, ROW_H, MAX_ROWS = 170, 22, 16
local menu
local function MenuRow(i)
    local r = menu.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, menu)
    r:SetSize(ROW_W - 2, ROW_H)
    r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * ROW_H)
    r.mark = W.Texture(r, "ARTWORK", T.accent)
    r.mark:SetPoint("TOPLEFT")
    r.mark:SetPoint("BOTTOMLEFT")
    r.mark:SetWidth(2)
    r.note = W.Text(r, 10, GREY, "RIGHT")
    r.note:SetPoint("RIGHT", -7, 0)
    r.name = W.Text(r, 12, T.text)
    r.name:SetPoint("LEFT", 9, 0)
    r.name:SetPoint("RIGHT", r.note, "LEFT", -6, 0)
    r.name:SetWordWrap(false)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r:SetScript("OnClick", function()
        mine.pick = r.who
        menu:Hide()
        Update()
        if InCombatLockdown() then CUI:Print("Soulstone: the button changes when the fight ends.") end
    end)
    menu.rows[i] = r
    return r
end

local function OpenMenu()
    if menu and menu:IsShown() then menu:Hide() return end
    if not IsInGroup() then return end
    if not menu then
        menu = CreateFrame("Frame", "CysSoulstoneMenu", UIParent)
        menu.rows = {}
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.96 }):SetAllPoints()
        W.Border(menu, 1, T.tint, "BORDER")
        menu:Hide()
        menu:SetScript("OnUpdate", function(s, e) -- leaves by itself once the mouse has been away for a moment
            s.away = (s:IsMouseOver() or b:IsMouseOver()) and 0 or (s.away or 0) + e
            if s.away > 1 then s:Hide() end
        end)
    end
    local list = {}
    for i, u in ipairs(Units()) do
        local n = FullName(u)
        if n then
            local class = Class(u)
            local s = Healer(u) and 1 or REZZER[class] and 2 or class == "SHAMAN" and 3 or Me(u) and 0 or 4
            list[#list + 1] = { who = n, me = Me(u), class = class, i = i, sort = s,
                                note = s == 1 and "Healer" or (s == 2 or s == 3) and "Can resurrect" or "" }
        end
    end
    table.sort(list, function(x, y) if x.sort ~= y.sort then return x.sort < y.sort end return x.i < y.i end)
    table.insert(list, 1, { auto = true })
    local n = min(#list, MAX_ROWS)
    for i = 1, n do
        local d, r = list[i], MenuRow(i)
        r.who = d.who
        r.name:SetText(d.auto and "Automatic" or d.me and "You" or ShortName(d.who))
        if d.auto then r.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) else r.name:SetTextColor(NameColor(d.class)) end
        r.note:SetText(d.auto and "healer first" or d.note)
        r.mark:SetShown(mine.pick == d.who)
        r:Show()
    end
    for i = n + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(ROW_W, n * ROW_H + 2)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 0, 4)
    menu.away = 0
    GameTooltip:Hide()
    menu:Show()
end
b:HookScript("OnClick", function(_, mouse) if mouse == "RightButton" then OpenMenu() end end)

--------------------------------------------------------------------------------
-- Macro
--------------------------------------------------------------------------------
local LEARN = "Soulstone: you haven't learned Create Soulstone yet. Your trainer has it at level 18."
local function MakeMacro()
    if InCombatLockdown() then CUI:Print("Macros can't be made in combat.") return end
    if not createSpell then CUI:Print(LEARN) return end
    local i = GetMacroIndexByName(MACRO)
    if not i or i == 0 then
        local body = "#showtooltip item:" .. STONES[rank or 1] .. "\n/click CysSoulstoneButton"
        local ok, made = pcall(CreateMacro, MACRO, "INV_Misc_Orb_04", body, true)
        if not (ok and made) then CUI:Print("Your character macros are full.") return end
        i = GetMacroIndexByName(MACRO)
    end
    if i and i > 0 and not (CursorHasItem and CursorHasItem()) then PickupMacro(i) end
    CUI:Print("Drop the \"" .. MACRO .. "\" macro on your bar. It does what the Soulstone button does.")
end

-- a click never does nothing without a word (a macro can click the button before you have the spell)
b:HookScript("OnClick", function(_, mouse)
    if mouse == "RightButton" then return end
    if not createSpell then CUI:Print(LEARN) return end
    local stage, left = Stage()
    if InCombatLockdown() and (stage == "wait" or (b:GetAttribute("*type1") == "item" and not StoneInBags())) then
        CUI:Print("Soulstone: the button can do that when the fight ends.")
    elseif stage == "noshard" then CUI:Print("Soulstone: you need a Soul Shard to make one.")
    elseif stage == "out" and StoneInBags() then CUI:Print("Soulstone: the next one is ready in " .. Clock(left) .. ".") end
end)

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local sentTo
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "GROUP_ROSTER_UPDATE", "GROUP_LEFT",
                     "PLAYER_ROLES_ASSIGNED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SENT", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
ev:SetScript("OnEvent", function(_, e, _, arg2, arg3, arg4)
    if e == "UNIT_SPELLCAST_SENT" then -- unit, target's name, cast, spell
        if not Secret(arg4) and IS_USE[arg4 or 0] then sentTo = { name = Clean(arg2), unit = Chosen() } end
        return
    elseif e == "UNIT_SPELLCAST_SUCCEEDED" then -- unit, cast, spell
        if Secret(arg3) or not IS_USE[arg3 or 0] then return end
        local to = sentTo or { unit = Chosen() }
        sentTo = nil
        local u = to.unit
        -- the name the game gave wins over the one the button had
        if to.name and not Same(FullName(u), to.name) then
            u = nil
            for _, x in ipairs(Units()) do if Same(FullName(x), to.name) then u = x break end end
        end
        mine.name, mine.class, mine.at = u and FullName(u) or to.name, u and Class(u) or nil, time()
        mine.me = u and Me(u) or nil
    elseif e == "SPELLS_CHANGED" or e == "PLAYER_ENTERING_WORLD" then
        ScanSpells()
    elseif e == "GROUP_LEFT" then
        mine.pick = nil
    elseif e == "PLAYER_REGEN_DISABLED" then
        if menu then menu:Hide() end
        Update() -- the last moment the button can still change
        return
    end
    Soon()
end)
local beat = 0
C_Timer.NewTicker(1, function() -- the time left; people who die, come near or walk off
    if not createSpell then return end
    beat = beat + 1
    if InCombatLockdown() or beat % 2 == 1 then
        if b:IsShown() then PaintLook() end
    else
        Update()
    end
end)
ScanSpells()
Update()

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Soulstone", function(page)
    local width = 480
    local y = -4
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y) y = y - 32 end
    local function Check(text, key)
        W.Checkbox(page, text, function() return db[key] end, function(v) db[key] = v and true or false; Update() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Head("Soulstone button")
    Check("Keep it beside the Curse and Bane buttons", "dock")
    Check("Show the name under the button", "label")
    Check("Show how many Soul Shards I have", "count")
    y = y - 4
    W.Stepper(page, "Size on its own spot", function() return db.size end, function(v) db.size = v; Update() end, 24, 56, 2, ""):SetPoint("TOPLEFT", 4, y)
    y = y - 36
    local m = W.Button(page, 150, 24, "Soulstone macro")
    m:SetPoint("TOPLEFT", 4, y)
    m:SetScript("OnClick", MakeMacro)
    y = y - 42
    W.Notes(page, 4, y, width, "", {
        { "One button", "no stone: a click makes one. A stone in your bags: a click puts it on the name under the button. After that it shows who has it and when the next one is ready." },
        { "Who gets it", "alone: you. In a group: the healer, a Priest, Paladin or Druid before a Shaman. No healer role set: somebody near who can resurrect, else you. Someone with a Soulstone already is skipped." },
        { "Soul Shards", "the number in the corner is how many you carry, soul bag included. Red means none left." },
        { "Your own pick", "right-click the button. It stays until you leave the group." },
        { "In a fight", "the choice is made before the fight starts. If that person is dead when you click, it goes to the next one in line, and to you last." },
        { "Level 18", "the button shows once you have learned Create Soulstone." },
    })
end, nil, "WARLOCK")

    end,
})
