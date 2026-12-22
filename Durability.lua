--------------------------------------------------------------------------------
-- Cys's UI - Durability
--
-- Replaces Blizzard's little armor figure (the yellow / red man that pops up and gets in the way) with a line in
-- the Warnings spot, only when gear needs attention:
--   "Repair soon: Chest  18%"   (the worst piece at or under your warning level; not during a fight)
--   "Main hand broken"          (big for a moment when it happens, then a small line until it is repaired)
-- In a dungeon or raid the Missing list says it between pulls. Settings: /cui -> Warnings.
--------------------------------------------------------------------------------
local CUI = CysUI

local DEFAULTS = { warnAt = 20, hideBlizzard = true }

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.durability = CysUIDB.durability or {}
    local db = CysUIDB.durability
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    return db
end

local SLOT_NAMES = {
    [1] = "Head", [3] = "Shoulders", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
    [9] = "Wrists", [10] = "Hands", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged",
}
local SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }

local started = false

local function HideBlizzard()
    local f = _G.DurabilityFrame
    if not f or f.cysHidden then return end
    if not DB().hideBlizzard then return end
    f.cysHidden = true
    -- An Edit Mode piece in the game's right-side managed frames, next to the quest tracker: a plain Hide / SetParent
    -- ran its OnHide as CysUI, which tainted that layout and the tracker with it ("Auras cannot be accessed").
    if f.UnregisterAllEvents then pcall(f.UnregisterAllEvents, f) end
    CysUICompat.HideEditModeFrame(f)
end

-- the worst piece at or under the warning level: { slot, name, pct, all = { "Chest 18%", ... } }, or nil
local function Worst()
    local at, worst, all = DB().warnAt, nil, {}
    for _, slot in ipairs(SLOTS) do
        local cur, maxDur = GetInventoryItemDurability(slot)
        if cur and maxDur and maxDur > 0 then
            local pct = cur == 0 and 0 or math.max(1, math.floor(cur / maxDur * 100 + 0.5))
            if pct <= at then
                all[#all + 1] = { name = SLOT_NAMES[slot], pct = pct }
                if not worst or pct < worst.pct then worst = { slot = slot, name = SLOT_NAMES[slot], pct = pct } end
            end
        end
    end
    if not worst then return nil end
    table.sort(all, function(a, b) if a.pct ~= b.pct then return a.pct < b.pct end return a.name < b.name end)
    worst.all, worst.broken = {}, 0
    for i, a in ipairs(all) do
        worst.all[i] = a.pct == 0 and (a.name .. " broken") or (a.name .. " " .. a.pct .. "%")
        if a.pct == 0 then worst.broken = worst.broken + 1 end
    end
    return worst
end

local fighting, lastBroken, brokeAt = false, nil, -99
local function Update()
    if not started then return end
    HideBlizzard()
    local g = Worst()
    local broken = g and g.broken or 0
    if not g or CUI.WarnShow("gear") == "off" then
        CUI.Unwarn("gear")
    elseif g.pct == 0 then
        local icon = GetInventoryItemTexture("player", g.slot) or "Interface\\Icons\\Trade_BlackSmithing"
        if lastBroken and broken > lastBroken then
            brokeAt = GetTime()
            CUI.Warn("broke", { size = "big", kind = "gear", color = "orange", icon = icon, hold = 5,
                text = g.name .. " broken", sub = "Repair to get its stats back" })
        end
        if CUI.MissingShows and CUI.MissingShows("gear") then CUI.Unwarn("gear")
        elseif GetTime() - brokeAt < 5 then -- the big one is up: the small line takes over after it
            CUI.Unwarn("gear")
            C_Timer.After(brokeAt + 5.1 - GetTime(), function() CUI.Durability.Update() end)
        else
            CUI.Warn("gear", { kind = "gear", color = "yellow", icon = icon, sig = "b" .. g.name .. broken,
                text = broken > 1 and "Broken: " .. g.name .. " and " .. (broken - 1) .. " more" or "Broken: " .. g.name })
        end
    elseif fighting or (CUI.MissingShows and CUI.MissingShows("gear")) then
        CUI.Unwarn("gear")
    else
        CUI.Warn("gear", { kind = "gear", color = "yellow", sig = g.name .. g.pct, right = "%d%%", ra = g.pct,
            icon = GetInventoryItemTexture("player", g.slot) or "Interface\\Icons\\Trade_BlackSmithing", text = "Repair soon: " .. g.name })
    end
    lastBroken = broken
end

local function Enable()
    if started then return end
    started = true
    DB()
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_INVENTORY_DURABILITY", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_DISABLED",
                         "PLAYER_REGEN_ENABLED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then fighting = true elseif event == "PLAYER_REGEN_ENABLED" then fighting = false end
        Update()
    end)
    Update()
end

CUI.Durability = { Update = Update, DB = DB, Worst = function() return started and Worst() or nil end }

CUI:RegisterModule({
    key = "durability",
    name = "Durability",
    addon = "CysUI",
    desc = "Replaces Blizzard's armor figure with a line in the Warnings spot that only shows when gear needs repairing or is broken.",
    onEnable = Enable,
    open = function() CUI:OpenConfig("Warnings") end,
})
