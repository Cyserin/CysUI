--------------------------------------------------------------------------------
-- Cys's UI - XP Buffs
--
-- While leveling: an icon for each XP buff that is about to run out, or is gone, so you can renew it in time.
--   * Cozy Sleeping Bag: when you carry one. A click puts it down under your character.
--   * Well Fed: only when the Consumable Bar finds food with a Well Fed buff in your bags. A click eats it.
-- Lying in the bag only hides the bag's own icon: you can eat in there.
-- Hidden in combat, in towns and inns, in battlegrounds, on a flight and while dead.
-- Doesn't load at level 60. Settings: /cui -> XP Buffs. Move: Shift + drag, the settings page, or /cuixp move.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "xpbuffs", name = "XP Buffs",
    desc = "While leveling: shows an icon when your Cozy Sleeping Bag buff or Well Fed is about to run out or gone. Click it to put the bag down under you or to eat. Well Fed only shows when you carry buff food. Never in combat or in towns.",
    open = function() CysUI:OpenConfig("XP Buffs") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Plain = Compat.Plain
local floor, max = math.floor, math.max

CysUIDB.xpBuffs = CysUIDB.xpBuffs or {}
local db = CysUIDB.xpBuffs
for k, v in pairs({ bag = true, food = true, early = 5, gone = "keep", place = "feet", drag = "shift", size = 38 }) do
    if db[k] == nil then db[k] = v end
end

local MOVER = "xpbuffs"
local BAG_ITEM, BAG_NAME = 211527, "Cozy Sleeping Bag"
local BAG_BUFF = 429959
local BAG_BUFF_NAMES = { ["Well-Rested"] = true, ["Boosted Rest"] = true } -- in case the buff has another ID
local FOOD_ICON = "Interface\\Icons\\INV_Misc_Food_64"
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_10"
local SETTLE = 3 -- a buff has to be gone this long: buffs read empty for a moment after loading
local GAP = 6
local GOLD, RED = { 0.949, 0.769, 0.227 }, { 1, 0.42, 0.37 }

local Cn = C_Container or {}
local NumSlots = Cn.GetContainerNumSlots or GetContainerNumSlots
local BagItemID = Cn.GetContainerItemID or GetContainerItemID
local BagLink = Cn.GetContainerItemLink or GetContainerItemLink
local ItemCD = Cn.GetItemCooldown or (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
local ItemIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------
local bagID -- the sleeping bag you carry
local function FindBag()
    bagID = nil
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for s = 1, NumSlots(bag) or 0 do
            local id = BagItemID(bag, s)
            if id == BAG_ITEM then bagID = id return end
            local link = id and BagLink(bag, s)
            if link and link:find("[" .. BAG_NAME .. "]", 1, true) then bagID = id return end
        end
    end
end

-- true + when it ends (nil = no end) + how long it lasts in all, false, or nil when the game won't say
local function BagBuff()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if get then
        local ok, a = pcall(get, BAG_BUFF)
        if ok and Compat.Secret(a) then return nil end
        if ok and type(a) == "table" then
            local ends = Plain(a.expirationTime)
            return true, type(ends) == "number" and ends > 0 and ends or nil, Plain(a.duration)
        end
    end
    for i = 1, 40 do
        local a, refused = Compat.AuraEntry("player", i, "HELPFUL")
        if not a then
            if refused then return nil end
            break
        end
        if a.locked then return nil end
        if a.spellId == BAG_BUFF or BAG_BUFF_NAMES[a.name] then
            return true, a.expirationTime > 0 and a.expirationTime or nil, a.duration
        end
    end
    return false
end

-- start, length and seconds left of the bag's own cooldown (nothing when it is ready)
local function BagCooldown()
    if not (bagID and ItemCD) then return end
    local ok, start, dur = pcall(ItemCD, bagID)
    start, dur = ok and Plain(start), ok and Plain(dur)
    if type(start) == "number" and type(dur) == "number" and start > 0 and dur > 2 then
        local left = start + dur - GetTime()
        if left > 0 then return start, dur, left end
    end
end

local function Leveling()
    local lvl = Plain(UnitLevel("player"))
    return type(lvl) == "number" and lvl > 0 and lvl < (CUI.LEVEL_CAP or 60)
end

local function Quiet()
    if not Leveling() or UnitIsDeadOrGhost("player") or (UnitOnTaxi and UnitOnTaxi("player")) then return true end
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end

-- The game says "resting" in towns and inns, and in a sleeping bag too. It is the bag when yours was put down just
-- before, or when the bag's buff was renewed while resting (somebody else's bag). Stays true until you get up.
local restSince, inBag
local function Resting()
    if not (IsResting and IsResting()) then restSince, inBag = nil, nil return false end
    local now = GetTime()
    restSince = restSince or now
    if not inBag then
        local start = BagCooldown()
        if start and now - start < 300 and restSince >= start - 1 then inBag = true end
    end
    if not inBag then
        local up, ends, full = BagBuff()
        if up and ends and type(full) == "number" and full > 0 and ends - full > restSince + 1 then inBag = true end
    end
    return true
end

--------------------------------------------------------------------------------
-- What to show
--------------------------------------------------------------------------------
local rows = {}
local goneAt = {}  -- [kind] = when the buff was first seen missing
local snooze = {}  -- [kind] = true: right-clicked away, until the buff has been renewed
local moving = false
local Later

-- up = true / false / nil (the game won't say: never called missing)
local function Row(kind, up, ends, more)
    if up == nil then return end
    local now = GetTime()
    if up then
        goneAt[kind] = nil
        if not ends or ends - now > db.early * 60 then snooze[kind] = nil return end
    else
        goneAt[kind] = goneAt[kind] or now
        if now - goneAt[kind] < SETTLE then Later(SETTLE) return end
        if db.gone ~= "keep" then return end
        if more.cdLeft then return end -- nothing you can do about it yet
    end
    if snooze[kind] then return end
    more.kind, more.ends = kind, up and ends or nil
    rows[#rows + 1] = more
end

local function Collect(rescan)
    wipe(rows)
    if rescan then FindBag() end
    if moving then
        rows[1] = { kind = "bag", icon = ItemIcon and ItemIcon(bagID or BAG_ITEM) or BAG_ICON, example = "4:32" }
        rows[2] = { kind = "food", icon = FOOD_ICON, example = "Gone" }
        return
    end
    local resting = Resting()
    if Quiet() or (resting and not inBag) then return end
    if db.bag and bagID and not resting then
        local up, ends = BagBuff()
        local start, dur, left = BagCooldown()
        Row("bag", up, ends, { id = bagID, icon = ItemIcon and ItemIcon(bagID) or BAG_ICON, start = start, dur = dur, cdLeft = left })
    end
    local bar = CUI.ConsumeBar
    if db.food and bar and bar.Food then
        local id, up, ends = bar.Food(rescan)
        if id then Row("food", up, ends, { id = id, icon = ItemIcon and ItemIcon(id) or FOOD_ICON }) end
    end
end

--------------------------------------------------------------------------------
-- The icons
--------------------------------------------------------------------------------
local anchor = CreateFrame("Frame", "CysXPBuffsAnchor", UIParent)
anchor:SetSize(db.size * 2 + GAP, db.size)
anchor:SetPoint("CENTER", UIParent, "CENTER", 150, 110)
CUI:RegisterMovable(anchor, MOVER, "XP Buffs", { point = "CENTER", x = 150, y = 110, pinOutOfCombat = true })

local holder = CreateFrame("Frame", "CysXPBuffsHolder", anchor, "SecureHandlerStateTemplate")
holder:SetAllPoints()
RegisterStateDriver(holder, "visibility", "[combat] hide; show") -- the game hides it the moment a fight starts

local function Clock(s)
    s = max(0, floor(s))
    return format("%d:%02d", floor(s / 60), s % 60)
end

local dragging
local function StopDrag()
    if not dragging then return end
    dragging = nil
    CUI:StopWindowDrag(MOVER)
end
local function StartDrag()
    if InCombatLockdown() or CUI.layoutMode then return end
    if not moving and (db.drag == "layout" or (db.drag == "shift" and not IsShiftKeyDown())) then return end
    if CUI:GetAttach(MOVER) ~= "none" then CUI:SetAttach(MOVER, "none") end -- dragged away from what it was pinned to
    GameTooltip:Hide()
    dragging = true
    CUI:StartWindowDrag(MOVER)
end

local TITLE = { bag = "Cozy Sleeping Bag", food = "Well Fed" }
local function Tip(b)
    local d = b.info
    if not d or dragging then return end
    local function Grey(t) GameTooltip:AddLine(t, 0.63, 0.65, 0.69) end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:AddLine(TITLE[d.kind], 1, 0.82, 0)
    if moving then
        Grey("Drag to move both icons")
        Grey("Right-click: done")
    else
        if d.ends then GameTooltip:AddLine("Your XP buff runs out in " .. Clock(d.ends - GetTime()), 0.95, 0.95, 0.95)
        else GameTooltip:AddLine("You don't have this XP buff", RED[1], RED[2], RED[3]) end
        if d.cdLeft then Grey("The bag is on cooldown for " .. Clock(d.start + d.dur - GetTime())) end
        if d.kind == "bag" then
            Grey(db.place == "feet" and "Click: put it down under you, then stand still" or "Click, then click the ground")
        else
            local name = GetItemInfo and GetItemInfo(d.id)
            Grey("Click: eat " .. (name or "your buff food"))
        end
        Grey("Right-click: hide until you have renewed it")
        if db.drag == "shift" then Grey("Shift + drag: move") elseif db.drag == "any" then Grey("Drag: move") end
    end
    GameTooltip:Show()
end

local function PaintTime(b)
    local d = b.info
    if not d then return end
    local text, c = d.example or "Gone", d.example == "4:32" and GOLD or RED
    if d.ends then
        local left = d.ends - GetTime()
        text, c = Clock(left), left > 60 and GOLD or RED
    end
    b.time:SetText(text)
    b.time:SetTextColor(c[1], c[2], c[3])
end

local Update
local btns = {}
local function Make(kind, name)
    local b = CreateFrame("Button", name, holder, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b:RegisterForDrag("LeftButton")
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetPoint("TOPLEFT", 1, -1)
    b.cd:SetPoint("BOTTOMRIGHT", -1, 1)
    if b.cd.SetDrawEdge then b.cd:SetDrawEdge(false) end
    if b.cd.SetHideCountdownNumbers then b.cd:SetHideCountdownNumbers(true) end
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b.icon)
    b.hl:SetColorTexture(1, 1, 1, 0.12)
    W.Border(b, 1, T.tint, "OVERLAY")
    b.time = W.Text(b, 12, T.text, "CENTER")
    b.time:SetFont(Compat.Font(), Compat.FontSize(12), "OUTLINE")
    b.time:SetPoint("TOP", b, "BOTTOM", 0, -3)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnDragStart", StartDrag)
    b:SetScript("OnDragStop", StopDrag)
    b:HookScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            if moving then moving = false else snooze[kind] = true end
            GameTooltip:Hide()
            Update()
        elseif kind == "bag" and not moving and db.place == "feet" then
            -- did the game take "under me", or does it still ask for a spot?
            C_Timer.After(0.2, function()
                local ok, asks = pcall(SpellIsTargeting)
                asks = ok and Plain(asks) and true or false
                if asks and db.feetWorks ~= false then
                    CUI:Print("XP Buffs: the game still asks where the bag goes. Click the ground under you.")
                    db.feetWorks = false
                elseif not asks and UnitCastingInfo and Plain((UnitCastingInfo("player"))) then
                    db.feetWorks = true
                end
            end)
        end
    end)
    b:Hide()
    btns[kind] = b
end
Make("bag", "CysSleepingBagButton")
Make("food", "CysWellFedButton")

local function Set(b, k, v) if b:GetAttribute(k) ~= v then b:SetAttribute(k, v) end end

function Update(rescan)
    if InCombatLockdown() then return end
    if CUI.layoutMode then moving = false end
    Collect(rescan)
    local S = db.size
    if not dragging then anchor:SetSize(S * 2 + GAP, S) end
    local on = {}
    local x = (S * 2 + GAP - (#rows * S + (#rows - 1) * GAP)) / 2 -- one icon sits in the middle
    for i, d in ipairs(rows) do
        local b = btns[d.kind]
        on[d.kind] = true
        b.info = d
        -- "item" with your own character as the unit = the ground under you; without a unit the game asks for a spot
        Set(b, "*type1", d.id and "item" or nil)
        Set(b, "*item1", d.id and "item:" .. d.id or nil)
        Set(b, "*unit1", d.id and (d.kind == "food" or db.place == "feet") and "player" or nil)
        b:SetSize(S, S)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", holder, "TOPLEFT", x + (i - 1) * (S + GAP), 0)
        b.icon:SetTexture(d.icon)
        b.icon:SetDesaturated(d.cdLeft and true or false)
        if d.start then b.cd:SetCooldown(d.start, d.dur) else b.cd:SetCooldown(0, 0) end
        PaintTime(b)
        b:Show()
        if GameTooltip:IsShown() and GameTooltip:GetOwner() == b then Tip(b) end
    end
    for kind, b in pairs(btns) do
        if not on[kind] then b.info = nil; b:Hide() end
    end
end

local pending = {}
local scan = true -- the bags have to be read again
function Later(s)
    if pending[s] then return end
    pending[s] = true
    C_Timer.After(s, function()
        pending[s] = nil
        if InCombatLockdown() then return end
        local again = scan
        scan = false
        Update(again)
    end)
end
local function Soon() Later(0.5) end -- after the Consumable Bar has read the bags

local function SetMoving(on)
    if InCombatLockdown() then CUI:Print("XP Buffs: not in a fight.") return end
    if on and CUI.layoutMode then CUI:Print("XP Buffs: Layout mode is open, drag its box there.") return end
    moving = on and true or false
    Update()
    if moving then CUI:Print("XP Buffs: drag the two icons where you want them. Right-click one when you are done.") end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "PLAYER_REGEN_DISABLED",
                     "PLAYER_REGEN_ENABLED", "PLAYER_UPDATE_RESTING", "PLAYER_LEVEL_UP", "PLAYER_ALIVE", "PLAYER_UNGHOST",
                     "PLAYER_CONTROL_GAINED", "PLAYER_CONTROL_LOST" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
ev:SetScript("OnEvent", function(_, e)
    if e == "PLAYER_REGEN_DISABLED" then -- the last moment anything can move
        StopDrag()
        if moving then moving = false; Update() end
        return
    end
    if e == "PLAYER_ENTERING_WORLD" then wipe(goneAt) end
    if e == "PLAYER_ENTERING_WORLD" or e == "BAG_UPDATE_DELAYED" or e == "PLAYER_LEVEL_UP" then scan = true end
    if not InCombatLockdown() then Soon() end
end)
local beat = 0
C_Timer.NewTicker(1, function()
    if InCombatLockdown() or dragging then return end
    beat = beat + 1
    if beat % 5 == 0 then Update() return end
    for _, d in ipairs(rows) do PaintTime(btns[d.kind]) end
end)

SLASH_CYSUIXPBUFFS1 = "/cuixp"
SlashCmdList.CYSUIXPBUFFS = function(msg)
    if (msg or ""):lower():find("move") then SetMoving(not moving) else CUI:OpenConfig("XP Buffs") end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("XP Buffs", function(page)
    local width = 480
    local y = -4
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y) y = y - 32 end
    local function Check(text, key)
        W.Checkbox(page, text, function() return db[key] end, function(v) db[key] = v and true or false; Update(true) end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Drop(options, key)
        W.Dropdown(page, 320, options, function() return db[key] end, function(v) db[key] = v; Update() end):SetPoint("TOPLEFT", 4, y)
        y = y - 32
    end
    Head("XP buffs while leveling")
    Check("Cozy Sleeping Bag", "bag")
    Check("Well Fed, when you carry buff food", "food")
    y = y - 4
    W.Stepper(page, "Show with less left than", function() return db.early end, function(v) db.early = v; Update() end, 1, 30, 1, " min"):SetPoint("TOPLEFT", 4, y)
    y = y - 32
    Drop({
        { "keep", "When a buff is gone: Keep showing it" },
        { "hide", "When a buff is gone: Hide the icon" },
    }, "gone")
    Drop({
        { "feet", "Sleeping bag goes: Under my character" },
        { "ask", "Sleeping bag goes: Where I click" },
    }, "place")
    y = y - 10

    Head("Place and size")
    W.Stepper(page, "Icon size", function() return db.size end, function(v) db.size = v; Update() end, 24, 64, 2, ""):SetPoint("TOPLEFT", 4, y)
    y = y - 32
    Drop({
        { "shift", "Move the icons: Shift + drag" },
        { "any", "Move the icons: Drag, no key needed" },
        { "layout", "Move the icons: Only in Layout mode" },
    }, "drag")
    local b = W.Button(page, 190, 24, "Show them to move")
    b:SetPoint("TOPLEFT", 4, y)
    b:SetScript("OnClick", function() SetMoving(not moving) end)
    local r = W.Button(page, 120, 24, "Reset the spot")
    r:SetPoint("TOPLEFT", 204, y)
    r:SetScript("OnClick", function()
        if InCombatLockdown() then CUI:Print("XP Buffs: not in a fight.") return end
        CUI:ResetMover(MOVER)
    end)
    y = y - 42

    W.Notes(page, 4, y, width, "", {
        { "When they show", "when a buff has less time left than you set here, or is gone. Never in combat, in towns and inns, in battlegrounds or on a flight. The food icon stays while you lie in a sleeping bag. Nothing loads on a level 60 character." },
        { "Sleeping bag", "click it, wait for the cast and stand still on the bag: 1% more XP per minute, up to 3%. A bag that is gone and still on cooldown stays hidden until you can use it." },
        { "Well Fed", "uses the food on the Consumable Bar's Food button, also when that bar is switched off. Pick another food with a right-click on that button. No buff food in your bags: no icon." },
        { "Right-click", "hides an icon until you have renewed that buff." },
        { "Move them", "Shift + drag an icon, press Show them to move, type /cuixp move, or use Layout mode." },
    })
end)

    end,
})
