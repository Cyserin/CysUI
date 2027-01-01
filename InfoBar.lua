--------------------------------------------------------------------------------
-- Cys's UI - Info Bar
--
-- A slim bar of small readouts ("datatexts"): combat timer, guild and friends online,
-- durability, bag slots, gold, FPS / latency and a clock. Hover for details, click to
-- open the matching window. Pick which ones show (and their order) under /cui > Info Bar;
-- move and resize the bar with /cui layout.
--
-- The look: near-black strip, thin dark edge, grey labels, white numbers, a soft gold clock and no dividers. Any
-- other color means something needs a look (low durability, full bags, high latency).
--
-- Add a new readout by adding an entry to DT below: name, update() -> text, and
-- optionally events, timed (refresh every second), tooltip(tip) and click().
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format, floor, max, min, abs = string.format, math.floor, math.max, math.min, math.abs

local IB = {}
CUI.InfoBar = IB

local GREY, WHITE, CLOCK = "|cFFA0A7B1", "|cFFF2F2F2", "|cFFE8B54A"
local GREEN, YELLOW, ORANGE, RED = "|cFF3FB86A", "|cFFFFD84A", "|cFFFF9F43", "|cFFFF4040"

local function Label(name, value, color) return GREY .. name .. "|r " .. (color or WHITE) .. value .. "|r" end

--------------------------------------------------------------------------------
-- API compatibility
--------------------------------------------------------------------------------
local CC = C_Container
local GetNumSlots = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
local GetNumFreeSlots = (CC and CC.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
local FL = C_FriendList

local function ShortName(name)
    return (Ambiguate and Ambiguate(name, "short")) or name
end

local function ClassColored(name, classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then
        return format("|cFF%02x%02x%02x%s|r", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5), name)
    end
    return name
end

local function HeaderLine(tip, text)
    tip:AddLine(text, T.accent[1], T.accent[2], T.accent[3])
end

--------------------------------------------------------------------------------
-- Readouts
--------------------------------------------------------------------------------
local DT = {}
IB.readouts = DT

-- Combat timer ---------------------------------------------------------------
DT.combat = {
    name = "Combat timer",
    events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" },
    timed = true,
    update = function()
        local d = IB.inCombat and (GetTime() - (IB.combatStart or GetTime())) or (IB.lastCombat or 0)
        local text = d >= 3600 and format("%d:%02d:%02d", floor(d / 3600), floor(d / 60) % 60, floor(d) % 60)
            or format("%d:%02d", floor(d / 60), floor(d) % 60)
        return Label("Combat", text, not IB.inCombat and GREY or nil) -- white while the fight runs, grey after it
    end,
}

-- Guild ----------------------------------------------------------------------
DT.guild = {
    name = "Guild online",
    events = { "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE" },
    update = function()
        if not IsInGuild() then return GREY .. "No guild|r" end
        local _, online = GetNumGuildMembers()
        return Label("Guild", tostring(online or 0))
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Guild")
        if not IsInGuild() then tip:AddLine("You're not in a guild.", 0.7, 0.7, 0.7) return end
        local total = GetNumGuildMembers() or 0
        local shown = 0
        for i = 1, total do
            local name, _, _, level, _, zone, _, _, online, _, classFile = GetGuildRosterInfo(i)
            if online and name then
                shown = shown + 1
                if shown > 40 then tip:AddLine("...", 0.7, 0.7, 0.7) break end
                tip:AddDoubleLine(format("%s |cFF999999%s|r", ClassColored(ShortName(name), classFile), tostring(level or "")),
                    zone or "", 1, 1, 1, 0.7, 0.7, 0.7)
            end
        end
        if shown == 0 then tip:AddLine("Nobody else is online.", 0.7, 0.7, 0.7) end
        if CysUI.Recruit then
            tip:AddLine(" ")
            tip:AddLine("Right-click: Guild Recruiter", 0.6, 0.6, 0.6)
        end
    end,
    click = function(button)
        if button == "RightButton" then
            if CysUI.Recruit then CysUI.Recruit.Toggle() end
            return
        end
        if ToggleGuildFrame then ToggleGuildFrame() elseif ToggleFriendsFrame then ToggleFriendsFrame(3) end
    end,
    secure = "GuildMicroButton",
}

-- Friends --------------------------------------------------------------------
local function FriendCounts()
    if FL and FL.GetNumOnlineFriends then
        return FL.GetNumOnlineFriends() or 0, (FL.GetNumFriends and FL.GetNumFriends()) or 0
    end
    local total, online = (GetNumFriends and GetNumFriends()) or 0, 0
    for i = 1, total do
        local _, _, _, _, connected = GetFriendInfo(i)
        if connected then online = online + 1 end
    end
    return online, total
end

DT.friends = {
    name = "Friends online",
    events = { "FRIENDLIST_UPDATE" },
    update = function()
        local online = FriendCounts()
        return Label("Friends", tostring(online))
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Friends")
        local _, total = FriendCounts()
        local shown = 0
        for i = 1, total do
            local name, level, class, area, connected
            if FL and FL.GetFriendInfoByIndex then
                local info = FL.GetFriendInfoByIndex(i)
                if info then name, level, class, area, connected = info.name, info.level, info.className, info.area, info.connected end
            elseif GetFriendInfo then
                name, level, class, area, connected = GetFriendInfo(i)
            end
            if connected and name then
                shown = shown + 1
                tip:AddDoubleLine(format("%s |cFF999999%s %s|r", name, tostring(level or ""), class or ""), area or "",
                    1, 1, 1, 0.7, 0.7, 0.7)
            end
        end
        if shown == 0 then tip:AddLine("Nobody is online.", 0.7, 0.7, 0.7) end
    end,
    click = function()
        -- Cys's Friends window when that module is on, else the game's
        if _G.CysFriendsFrame and CUI.Friends and CUI.Friends.Toggle then
            CUI.Friends:Toggle()
        elseif ToggleFriendsFrame then
            ToggleFriendsFrame(1)
        end
    end,
    secure = "QuickJoinToastButton",
    unlessOurs = function() return _G.CysFriendsFrame and CUI.Friends and CUI.Friends.Toggle and true end,
}

-- Durability -----------------------------------------------------------------
local DURA_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
local SLOT_NAMES = { [1] = "Head", [3] = "Shoulders", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
                     [9] = "Wrists", [10] = "Hands", [16] = "Main Hand", [17] = "Off Hand", [18] = "Ranged" }

local function PercentColor(p)
    if p >= 75 then return GREEN elseif p >= 40 then return YELLOW elseif p >= 20 then return ORANGE end
    return RED
end

local function ReadDurability()
    local sum, n, list = 0, 0, {}
    for _, slot in ipairs(DURA_SLOTS) do
        local cur, mx = GetInventoryItemDurability(slot)
        if cur and mx and mx > 0 then
            local pct = cur / mx * 100
            sum, n = sum + pct, n + 1
            list[#list + 1] = { slot = slot, pct = pct }
        end
    end
    return n > 0 and (sum / n) or nil, list
end

DT.durability = {
    name = "Durability",
    events = { "UPDATE_INVENTORY_DURABILITY", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD" },
    update = function()
        local avg = ReadDurability()
        if not avg then return Label("Durability", "-", GREY) end
        return Label("Durability", floor(avg + 0.5) .. "%", PercentColor(avg))
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Durability")
        local avg, list = ReadDurability()
        if not avg then tip:AddLine("Nothing you wear can break.", 0.7, 0.7, 0.7) return end
        for _, e in ipairs(list) do
            tip:AddDoubleLine(SLOT_NAMES[e.slot] or ("Slot " .. e.slot), PercentColor(e.pct) .. floor(e.pct + 0.5) .. "%|r", 1, 1, 1)
        end
    end,
    click = function() if ToggleCharacter then ToggleCharacter("PaperDollFrame") end end,
    secure = "CharacterMicroButton",
}

-- Bag slots ------------------------------------------------------------------
local function BagCounts()
    local free, total = 0, 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        total = total + (GetNumSlots(bag) or 0)
        free = free + ((GetNumFreeSlots(bag)) or 0)
    end
    return free, total
end

DT.bags = {
    name = "Bag slots",
    events = { "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" },
    update = function()
        local free, total = BagCounts()
        return Label("Bags", tostring(free), free <= 3 and RED or WHITE) .. GREY .. "/" .. total .. "|r"
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Bag slots")
        local free, total = BagCounts()
        tip:AddDoubleLine("Free", tostring(free), 1, 1, 1, 1, 1, 1)
        tip:AddDoubleLine("Total", tostring(total), 1, 1, 1, 1, 1, 1)
    end,
    click = function()
        if _G.CysBagsFrame and CysBags and CysBags.Toggle then CysBags:Toggle()
        elseif ToggleAllBags then ToggleAllBags() end
    end,
}

-- Gold -----------------------------------------------------------------------
DT.gold = {
    name = "Gold",
    events = { "PLAYER_MONEY", "PLAYER_ENTERING_WORLD" },
    update = function()
        local m = GetMoney()
        if m >= 10000 then m = m - m % 100 end -- with gold in the pocket, copper is just noise on the bar
        return WHITE .. GetCoinTextureString(m) .. "|r"
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Gold")
        local diff = GetMoney() - (IB.startMoney or GetMoney())
        local color = diff >= 0 and GREEN or RED
        tip:AddDoubleLine("This session", color .. (diff >= 0 and "+" or "-") .. GetCoinTextureString(math.abs(diff)) .. "|r", 1, 1, 1)
        -- every character on the account, the richest first (kept by the CysUI Home module, CysCharacters.lua)
        local Chars = CUI.Characters
        if not (Chars and Chars.All and CUI:IsModuleEnabled("characters")) then return end
        local list, total = Chars.All()
        table.sort(list, function(a, b)
            if a.money ~= b.money then return a.money > b.money end
            return (a.c.name or "") < (b.c.name or "")
        end)
        if #list < 2 then return end
        tip:AddLine(" ")
        local rest, n = 0, 0
        for i, e in ipairs(list) do
            if i <= 15 then
                local cc = e.c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.c.class]
                tip:AddDoubleLine((e.c.name or "?") .. (e.me and GREY .. "  you|r" or ""), Chars.MoneyText(e.money),
                    cc and cc.r or 1, cc and cc.g or 1, cc and cc.b or 1, 1, 1, 1)
            else
                rest, n = rest + e.money, n + 1
            end
        end
        if n > 0 then tip:AddDoubleLine(n .. " more", Chars.MoneyText(rest), 0.7, 0.7, 0.7, 1, 1, 1) end
        tip:AddLine(" ")
        tip:AddDoubleLine("All characters", Chars.MoneyText(total), 1, 0.82, 0, 1, 1, 1)
    end,
}

-- FPS and latency ------------------------------------------------------------
DT.fps = {
    name = "FPS and latency",
    timed = true,
    update = function()
        local _, _, home, world = GetNetStats()
        local ms = max(home or 0, world or 0)
        local color = ms < 100 and WHITE or (ms < 250 and YELLOW or RED)
        return Label("FPS", tostring(floor(GetFramerate() + 0.5))) .. "   " .. color .. ms .. "|r " .. GREY .. "ms|r"
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Performance")
        local _, _, home, world = GetNetStats()
        tip:AddDoubleLine("Home latency", (home or 0) .. " ms", 1, 1, 1, 1, 1, 1)
        tip:AddDoubleLine("World latency", (world or 0) .. " ms", 1, 1, 1, 1, 1, 1)
        tip:AddDoubleLine("Frame rate", floor(GetFramerate() + 0.5) .. " fps", 1, 1, 1, 1, 1, 1)
    end,
}

-- Clock ----------------------------------------------------------------------
DT.clock = {
    name = "Clock",
    timed = true,
    big = true, -- a point larger than the rest
    update = function()
        local use24h = CysUIDB.infobar.use24h
        local text = date(use24h and "%H:%M" or "%I:%M %p")
        if not use24h then text = text:gsub("^0", "") end -- 8:46 AM, but keep 08:46 in 24-hour time
        return CLOCK .. text .. "|r"
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Time")
        tip:AddDoubleLine("Local", date("%A %H:%M"), 1, 1, 1, 1, 1, 1)
        if GetGameTime then
            local h, m = GetGameTime()
            tip:AddDoubleLine("Server", format("%02d:%02d", h or 0, m or 0), 1, 1, 1, 1, 1, 1)
        end
    end,
}

-- Micro menu: opens Cys's micro menu panel just above this button (Micro Menu > open it from the data panel).
-- Off until switched on. The panel holds secure buttons on WoW Forever, so the button shows / hides it with a
-- secure snippet, which also works in a fight.
DT.menu = {
    name = "Micro menu button",
    defaultOff = true,
    update = function()
        local mm = CUI.MicroMenu
        local open = mm and mm.holder and mm.holder:IsShown()
        return (open and WHITE or GREY) .. "Menu|r"
    end,
    tooltip = function(tip)
        HeaderLine(tip, "Micro menu")
        tip:AddLine("Click: show or hide the micro menu (Character, Spells, Talents, Quests...).", 1, 1, 1, true)
        local mm = CUI.MicroMenu
        if not (mm and mm.holder) then
            tip:AddLine("Switch on the Micro Menu module to use this.", 0.7, 0.7, 0.7, true)
        end
    end,
    menuToggle = true,
}

--------------------------------------------------------------------------------
-- The bars
--------------------------------------------------------------------------------
-- [1] the main bar, [2] the bar under the minimap, [3] / [4] the thin data panels at the bottom (ElvUI style:
-- left under the chat, right under the damage meter)
local bars = {}
local buttons = {}
local readoutEvents = {} -- event -> list of readout keys
local NUM_SLOTS = 4
local SLOT_NAMES = { "Main bar", "Minimap bar", "Left panel", "Right panel" }
local SLOT_OPTIONS = { { 1, "Main bar" }, { 3, "Left panel" }, { 4, "Right panel" }, { 2, "Minimap bar" } }
IB.SLOT_NAMES = SLOT_NAMES

-- where readouts start: the minimap bar for guild / friends / clock, the right panel for the menu button
local DEFAULT_SLOT = { guild = 2, friends = 2, clock = 2, menu = 4 }

local function DB() return CysUIDB.infobar end

-- which bar a readout sits on (1-4)
local function SlotOf(key)
    local db = DB()
    db.slot = db.slot or {}
    if db.slot[key] == nil then db.slot[key] = DEFAULT_SLOT[key] or 1 end
    return db.slot[key]
end

local function VisibleKeys(slot)
    local keys = {}
    for _, key in ipairs(DB().order) do
        if DT[key] and DB().enabled[key] and SlotOf(key) == slot then keys[#keys + 1] = key end
    end
    return keys
end

local function AnyShown()
    for slot = 1, NUM_SLOTS do
        if bars[slot] and bars[slot]:IsShown() then return true end
    end
    return false
end

local function GetButton(key)
    local b = buttons[key]
    if b then return b end
    -- WoW Forever: a readout that opens a Blizzard window is a secure click on Blizzard's own micro button
    -- (left click). Opening Blizzard windows from addon code taints the game's window manager, and the
    -- world map's quest pins then get blocked (SetPassThroughButtons).
    local dt0 = DT[key]
    local blizz = dt0.secure and _G[dt0.secure]
    if dt0.menuToggle then
        -- shows / hides the micro menu panel; the frame ref is set once that panel exists (IB:HookMenu)
        b = CreateFrame("Button", nil, bars[SlotOf(key)] or bars[1], "SecureHandlerClickTemplate")
        b:SetAttribute("_onclick", [=[
            local m = self:GetFrameRef("menu")
            if m then if m:IsShown() then m:Hide() else m:Show() end end
        ]=])
        b.cysMenu = true
    elseif blizz then
        b = CreateFrame("Button", nil, bars[SlotOf(key)] or bars[1], "SecureActionButtonTemplate")
        b:SetAttribute("useOnKeyDown", false)
        b:SetAttribute("type1", "click")
        b:SetAttribute("clickbutton1", blizz)
        b.cysSecure = true
    else
        b = CreateFrame("Button", nil, bars[SlotOf(key)] or bars[1])
    end
    b.text = W.Text(b, 11, T.text, "CENTER")
    b.text:SetPoint("CENTER", 0, 0)
    b.text:SetWordWrap(false)
    b.text:SetShadowOffset(1, -1)
    b.text:SetShadowColor(0, 0, 0, 0.85)
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "BLEND") -- a faint light under the mouse
    local hl = b:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
    b:SetScript("OnEnter", function(self)
        local dt = DT[key]
        if dt.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            dt.tooltip(GameTooltip)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local function Click(self, button)
        local dt = DT[key]
        if self.cysMenu then
            -- a menu panel the game doesn't guard: our own code toggles it
            local mm = CUI.MicroMenu
            if mm and mm.holder and not self.cysMenuRef and not (InCombatLockdown() and mm.holder:IsProtected()) then
                mm.holder:SetShown(not mm.holder:IsShown())
            end
            C_Timer.After(0, function() IB:UpdateItem(key) end)
            return
        end
        if self.cysSecure and button == "LeftButton" and self:GetAttribute("type1") == "click" then return end
        if dt.click then pcall(dt.click, button) end
    end
    if b.cysSecure or b.cysMenu then b:HookScript("OnClick", Click) else b:SetScript("OnClick", Click) end
    buttons[key] = b
    return b
end

-- text size: the Text size setting, or (Auto) it follows the bar's height. All readouts on a bar share one size:
-- Layout makes it smaller (down to 8) when they don't all fit.
local MIN_SIZE = 8
local function TextSize(barH)
    local want = DB().textSize
    if type(want) == "number" and want > 0 then return want end
    return max(10, min(13, floor(barH * 0.6 + 0.5)))
end
local function SetSize(b, key, size)
    if b.cysSize == size then return end
    b.cysSize = size
    b.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size) + (DT[key].big and 1 or 0), "")
end
local function TextWidth(b)
    local fs = b.text
    return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end
local function Read(key)
    local ok, text = pcall(DT[key].update)
    return ok and text or (RED .. "error|r")
end
-- keep a text inside its own room: smaller first, then cut off
local function Squeeze(b, key, size)
    while size > MIN_SIZE and TextWidth(b) > b.cysRoom + 1 do
        size = size - 1
        SetSize(b, key, size)
    end
    if TextWidth(b) > b.cysRoom + 1 then b.text:SetWidth(b.cysRoom) end
end

local layoutQueued
local function QueueLayout()
    if layoutQueued then return end
    layoutQueued = true
    C_Timer.After(0, function() layoutQueued = nil; IB:Layout() end)
end

function IB:UpdateItem(key)
    local b = buttons[key]
    if not (b and b:IsShown()) then return end
    local bar = b:GetParent()
    b.text:SetText(Read(key))
    b.text:SetWidth(0)
    if not b.cysRoom then return end
    SetSize(b, key, bar.cysSize or TextSize(bar:GetHeight()))
    local w = TextWidth(b)
    -- clearly longer or shorter than when the bar was laid out (gold, guild members coming online): share the room anew
    if not InCombatLockdown() and (abs(w - b.cysWas) > 12 or (w > b.cysRoom + 1 and not bar.cysTight)) then
        QueueLayout()
    elseif w > b.cysRoom + 1 then
        Squeeze(b, key, b.cysSize)
    end
end

-- secure readouts with a window of our own (Friends with Cys's Friends on) drop the secure click then
function IB:SyncSecure()
    if InCombatLockdown() then return end
    for key, b in pairs(buttons) do
        if b.cysSecure then
            local ours = DT[key].unlessOurs and DT[key].unlessOurs()
            b:SetAttribute("type1", (not ours) and "click" or nil)
        end
    end
end

-- the menu button and the micro menu panel: give the button the panel (secure ref when the game guards the panel)
-- and keep the panel just above the button
function IB:HookMenu()
    local b = buttons.menu
    local mm = CUI.MicroMenu
    if not (b and mm and mm.holder) or InCombatLockdown() then return end
    if not b.cysMenuRef and mm.holder:IsProtected() then
        b:SetFrameRef("menu", mm.holder)
        b.cysMenuRef = true
    end
    if mm.PlaceAbove then mm.PlaceAbove(b) end
end

function IB:Layout()
    -- the bars hold secure buttons on Forever, so they can't be laid out in combat: catch up afterwards
    if InCombatLockdown() then IB.pendingLayout = true return end
    IB.pendingLayout = nil
    for _, b in pairs(buttons) do b:Hide() end
    for slot = 1, NUM_SLOTS do
        local bar = bars[slot]
        local keys = VisibleKeys(slot)
        local n = #keys
        if bar and n > 0 then
            -- the first readout starts at the left edge, the last one ends at the right edge, and the space between
            -- them is the same everywhere. It stands in for dividers, so it never gets smaller than GAP.
            local PAD, GAP = 8, 10
            local barW, h = bar:GetWidth(), bar:GetHeight()
            local room = barW - 2 * PAD
            for _, key in ipairs(keys) do
                local b = GetButton(key)
                b.text:SetWidth(0)
                b.text:SetText(Read(key))
            end
            local size, need, total = TextSize(h), {}, 0
            while true do
                total = 0
                for i, key in ipairs(keys) do
                    local b = GetButton(key)
                    SetSize(b, key, size)
                    b.cysWas = TextWidth(b)
                    need[i] = b.cysWas + (DT[key].timed and 6 or 2) -- a little slack for numbers that grow
                    total = total + need[i]
                end
                if size <= MIN_SIZE or total + GAP * (n - 1) <= room then break end
                size = size - 1
            end
            bar.cysSize = size
            bar.cysTight = total + GAP * (n - 1) > room
            local gap = n > 1 and (room - total) / (n - 1) or 0
            if bar.cysTight then -- too much for this bar even in small text: everyone gives up the same share
                gap = 6
                local k = max(room - gap * (n - 1), 20) / total
                for i = 1, n do need[i] = need[i] * k end
            end
            local x, left = PAD, 0
            for i, key in ipairs(keys) do
                local b = GetButton(key)
                x = x + need[i]
                local right = i == n and barW or floor(x + gap / 2 + 0.5) -- whole pixels, so the text stays sharp
                b:SetParent(bar)
                b:ClearAllPoints()
                b:SetSize(max(right - left, 4), max(h - 2, 4))
                b:SetPoint("LEFT", bar, "LEFT", left, 0)
                b.cysRoom = need[i]
                b.text:ClearAllPoints()
                if n > 1 and i == 1 then b.text:SetPoint("LEFT", PAD, 0)
                elseif n > 1 and i == n then b.text:SetPoint("RIGHT", -PAD, 0)
                else b.text:SetPoint("CENTER", 0, 0) end
                b:Show()
                if bar.cysTight then Squeeze(b, key, size) end
                left, x = right, x + gap
            end
        end
    end
    self:SyncSecure()
    if buttons.menu and buttons.menu:IsShown() then self:HookMenu() end
end

function IB:Apply()
    if not bars[1] then return end
    if InCombatLockdown() then IB.pendingLayout = true return end
    for slot = 1, NUM_SLOTS do
        if bars[slot] then bars[slot]:SetShown(DB().shown and #VisibleKeys(slot) > 0) end
    end
    self:Layout()
end

-- Line a data panel up under another element (the chat, the damage meter): same width, just below it.
-- Writes the panel's layout entry, so it stays a normal Layout mode box you can move afterwards.
local PANEL_KEYS = { [3] = "datapanel_left", [4] = "datapanel_right" }
local function PlaceUnder(slot, targetKey, alignRight)
    local m, t = CUI.movers[PANEL_KEYS[slot]], CUI.movers[targetKey]
    if not (m and t and t.mover) then return false end
    local l, r, b = t.mover:GetLeft(), t.mover:GetRight(), t.mover:GetBottom()
    if not (l and r and b) then return false end
    -- the chat's dark panel reaches 5 past its text on every side: line up with the panel
    if targetKey == "chat" and _G.ChatFrame1 and ChatFrame1.cysPanel then l, r, b = max(l - 5, 0), r + 5, b - 5 end
    local h = bars[slot]:GetHeight()
    local y = b - h - 3
    if y < 0 and y >= -8 then y = 0 end
    if y < 0 then return false end -- no room under it: leave the panel at its own spot
    CysUIDB.layout = CysUIDB.layout or {}
    local e = CysUIDB.layout[PANEL_KEYS[slot]] or {}
    CysUIDB.layout[PANEL_KEYS[slot]] = e
    e.attach, e.spot, e.ax, e.ay = nil, nil, nil, nil
    e.width = math.floor(r - l + 0.5)
    if alignRight then
        e.point, e.x, e.y = "BOTTOMRIGHT", math.floor(r - UIParent:GetWidth() + 0.5), math.floor(y + 0.5)
    else
        e.point, e.x, e.y = "BOTTOMLEFT", math.floor(l + 0.5), math.floor(y + 0.5)
    end
    CUI:ApplyLayout(PANEL_KEYS[slot])
    return true
end
-- the left panel keeps the chat's width and sits just under it (Data Panels page switch, on by default)
function IB:FollowChat()
    local db = DB()
    if not db.panels or db.followChat == false or InCombatLockdown() then return end
    if PlaceUnder(3, "chat") then self:Layout() end
end
local followQueued
local function QueueFollow()
    if followQueued then return end
    followQueued = true
    C_Timer.After(0.3, function() followQueued = nil; IB:FollowChat() end)
end
function IB:HookChatFollow()
    if self.chatHooked then return end
    local m = CUI.movers and CUI.movers.chat
    if not (m and m.frame) then return end
    self.chatHooked = true
    m.frame:HookScript("OnSizeChanged", QueueFollow)
    hooksecurefunc(CUI, "ApplyLayout", function(_, key) if key == "chat" then QueueFollow() end end)
end

function IB:LineUpPanels()
    if InCombatLockdown() then CUI:Print("Out of combat, please.") return end
    PlaceUnder(3, "chat")
    if not PlaceUnder(4, "meter", true) then PlaceUnder(4, "minimap", true) end
    self:Layout()
end

-- The ElvUI-style bottom: one switch for the whole look. On: the main bar's readouts move to the two data
-- panels, the micro menu hides behind a Menu button on the right panel, and the XP bar goes on top of the
-- action bars. Off: everything goes back. Each piece keeps its own switch on its own page.
local LEFT_SIDE = { durability = true, bags = true, combat = true }
function IB:SetBottomPanels(on)
    if InCombatLockdown() then CUI:Print("Out of combat, please.") return end
    local db = DB()
    db.panels = on and true or false
    for _, key in ipairs(db.order) do
        if on and SlotOf(key) == 1 then
            db.slot[key] = LEFT_SIDE[key] and 3 or 4
        elseif not on and (SlotOf(key) == 3 or SlotOf(key) == 4) then
            db.slot[key] = 1
        end
    end
    db.enabled.menu = on
    db.slot.menu = 4
    db.shown = true
    if CUI.MicroMenu and CUI.MicroMenu.SetPopup then CUI.MicroMenu.SetPopup(on) end
    if CUI.XPBar and CUI.XPBar.SetOnBars then CUI.XPBar.SetOnBars(on) end
    self:Apply()
    if on and not db.panelsPlaced then
        db.panelsPlaced = true
        self:LineUpPanels()
    end
end

local function RequestRosters()
    if IsInGuild and IsInGuild() then
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
    end
    if FL and FL.ShowFriends then FL.ShowFriends() elseif ShowFriends then ShowFriends() end
end

function IB.Enable()
    local db = DB()
    -- readouts added in a later update appear in the list automatically
    local have = {}
    for _, k in ipairs(db.order) do have[k] = true end
    for k in pairs(DT) do
        if not have[k] then
            db.order[#db.order + 1] = k
            if db.enabled[k] == nil then db.enabled[k] = not DT[k].defaultOff end
        end
    end
    IB.startMoney = GetMoney()

    local function MakeBar(slot, name, key, label, width, opts)
        local bar = CreateFrame("Frame", name, UIParent)
        bar:SetSize(width, opts.h or 24)
        opts.h = nil
        bar:SetFrameStrata("LOW")
        W.Texture(bar, "BACKGROUND", T.bg):SetAllPoints()
        W.Border(bar, 1, T.border, "BORDER")
        opts.resizable = true
        opts.onResize = function() IB:Layout() end
        CUI:RegisterMovable(bar, key, label, opts)
        bars[slot] = bar
    end
    -- the main bar, and a second one that starts just under the minimap
    MakeBar(1, "CysUIInfoBar", "infobar", "Info Bar", 560,
        { point = "BOTTOM", x = 0, y = 6, minW = 200, maxW = 2000, minH = 18, maxH = 40 })
    MakeBar(2, "CysUIInfoBar2", "infobar2", "Info Bar (minimap)", 180,
        { point = "TOPRIGHT", x = -24, y = -211, minW = 100, maxW = 2000, minH = 18, maxH = 40 })
    -- the two thin data panels along the bottom edge (shown only when a readout sits on them)
    MakeBar(3, "CysUIDataPanelLeft", "datapanel_left", "Data Panel (left)", 430,
        { point = "BOTTOMLEFT", x = 4, y = 4, minW = 120, maxW = 2000, minH = 14, maxH = 40, h = 20,
          -- moved or sized by hand: your spot wins, it stops following the chat (else the next login undid it)
          onUserMove = function()
              local d = DB()
              if d.panels and d.followChat ~= false then
                  d.followChat = false
                  CUI:Print("The left data panel keeps your spot now and no longer follows the chat. Info Bar settings turn that back on.")
              end
          end })
    MakeBar(4, "CysUIDataPanelRight", "datapanel_right", "Data Panel (right)", 360,
        { point = "BOTTOMRIGHT", x = -4, y = 4, minW = 120, maxW = 2000, minH = 14, maxH = 40, h = 20 })
    IB:Apply()
    C_Timer.After(2, function() IB:Layout() end) -- the micro menu panel may come up after us
    C_Timer.After(3, function() IB:HookChatFollow(); IB:FollowChat() end) -- the chat has its size by now

    local f = CreateFrame("Frame")
    for key, dt in pairs(DT) do
        for _, ev in ipairs(dt.events or {}) do
            if not readoutEvents[ev] then
                readoutEvents[ev] = {}
                pcall(f.RegisterEvent, f, ev) -- skip events a client doesn't have
            end
            table.insert(readoutEvents[ev], key)
        end
    end
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            IB.inCombat, IB.combatStart = true, GetTime()
        elseif event == "PLAYER_REGEN_ENABLED" then
            IB.inCombat = false
            IB.lastCombat = GetTime() - (IB.combatStart or GetTime())
            if IB.pendingLayout then IB:Apply() else IB:SyncSecure() end
        elseif event == "PLAYER_ENTERING_WORLD" then
            C_Timer.After(1, function() IB:SyncSecure() end)
        end
        if not AnyShown() then return end
        for _, key in ipairs(readoutEvents[event] or {}) do IB:UpdateItem(key) end
    end)

    -- once a second: the clock, the combat timer and FPS (only while the bar is visible)
    C_Timer.NewTicker(1, function()
        if not AnyShown() then return end
        for key, b in pairs(buttons) do
            if b:IsShown() and DT[key].timed then IB:UpdateItem(key) end
        end
    end)
    -- guild and friend lists only update when asked
    RequestRosters()
    C_Timer.NewTicker(60, RequestRosters)
end

CUI:RegisterModule({
    key = "infobar",
    name = "Info Bar",
    addon = "CysUI",
    desc = "Slim bars with combat timer, guild and friends online, durability, bag slots, gold, FPS / latency and a clock. Split them over a main bar and a bar under the minimap.",
    onEnable = IB.Enable,
    open = function() CUI:OpenConfig("Info Bar") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Info Bar", function(page)
    local db = DB()
    local width = 480

    W.Header(page, "Info Bar", width):SetPoint("TOPLEFT", 0, -4)

    local show = W.Checkbox(page, "Show the info bars", function() return db.shown end,
        function(on) db.shown = on; IB:Apply() end)
    show:SetPoint("TOPLEFT", 4, -34)
    local h24 = W.Checkbox(page, "24-hour clock", function() return db.use24h end,
        function(on) db.use24h = on; IB:UpdateItem("clock") end)
    h24:SetPoint("TOPLEFT", 4, -60)
    local panels = W.Checkbox(page, "Bottom data panels (ElvUI style)",
        function() return db.panels end, function(on) IB:SetBottomPanels(on) end)
    panels:SetPoint("TOPLEFT", 4, -86)
    panels:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Bottom data panels", T.accent[1], T.accent[2], T.accent[3])
        GameTooltip:AddLine("The main bar's readouts move to two thin panels at the bottom (under the chat and the damage meter), the micro menu hides behind a Menu button on the right panel, and the XP bar sits on top of your action bars. Untick to put it all back.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    panels:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local lineUp = W.Button(page, 120, 20, "Line up panels")
    lineUp:SetPoint("TOPRIGHT", page, "TOPLEFT", width, -86)
    lineUp:SetScript("OnClick", function() IB:LineUpPanels() end)
    lineUp:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Put the left panel under the chat and the right one under the damage meter, same widths.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    lineUp:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local follow = W.Checkbox(page, "Keep the left panel as wide as the chat, just under it",
        function() return db.followChat ~= false end,
        function(on) db.followChat = on and true or false; IB:HookChatFollow(); IB:FollowChat() end)
    follow:SetPoint("TOPLEFT", 4, -112)
    local sizeLabel = W.Text(page, 12, T.text)
    sizeLabel:SetPoint("TOPLEFT", 4, -142)
    sizeLabel:SetText("Text size")
    local SIZES = { { 0, "Auto (follows the bar height)" }, { 10, "10" }, { 11, "11" }, { 12, "12" }, { 13, "13" }, { 14, "14" }, { 15, "15" }, { 16, "16" } }
    local sizeDD = W.Dropdown(page, 200, SIZES, function() return db.textSize or 0 end,
        function(v) db.textSize = (v ~= 0) and v or nil; IB:Layout() end)
    sizeDD:SetPoint("TOPLEFT", 120, -138)


    W.Header(page, "Items - tick to show, pick a bar, reorder with the arrows", width):SetPoint("TOPLEFT", 0, -180)

    local rows = {}
    local function RefreshRows()
        for i, row in ipairs(rows) do
            local key = db.order[i]
            row.key = key
            row.cb.label:SetText(DT[key] and DT[key].name or key)
            row.cb:SetWidth(24 + max(row.cb.label:GetStringWidth(), 40))
            row.cb:Refresh()
            row.up:SetActive(i > 1)
            row.down:SetActive(i < #rows)
            row.slot:Refresh()
        end
    end
    local function Move(i, delta)
        local order = db.order
        order[i], order[i + delta] = order[i + delta], order[i]
        RefreshRows()
        IB:Layout()
    end
    for i = 1, #db.order do
        local row = {}
        row.cb = W.Checkbox(page, "", function() return db.enabled[row.key] end,
            function(on) db.enabled[row.key] = on; IB:Apply() end)
        row.cb:SetPoint("TOPLEFT", 4, -208 - (i - 1) * 26)
        row.slot = W.Dropdown(page, 110, SLOT_OPTIONS, function() return row.key and SlotOf(row.key) or 1 end, function(v)
            db.slot[row.key] = v
            RefreshRows()
            IB:Apply()
        end)
        row.slot:SetPoint("TOPLEFT", 180, -208 - (i - 1) * 26)
        row.up = W.Button(page, 44, 20, "Up")
        row.up:SetPoint("TOPLEFT", 302, -208 - (i - 1) * 26)
        row.up:SetScript("OnClick", function() Move(i, -1) end)
        row.down = W.Button(page, 44, 20, "Down")
        row.down:SetPoint("LEFT", row.up, "RIGHT", 6, 0)
        row.down:SetScript("OnClick", function() Move(i, 1) end)
        rows[i] = row
    end
    RefreshRows()
end)
