--------------------------------------------------------------------------------
-- Cys's UI - Summon
--
-- One button beside the Curse, Bane and Soulstone buttons. A click only opens a window, it never summons anybody:
--   * at the top who asked for a summon in chat ("123", "summon", "sum me" ...), the first one first
--   * under it, folded away, the rest of the group
--   * click a name: that person becomes your target and Ritual of Summoning is cast. Right-click: off the list
-- Rows stay where they are while the mouse is on the window, so a name never moves away under a click.
-- The rows are secure buttons, so the window is closed in a fight and comes back after it.
-- Settings: /cui -> Summon. On an action bar: /click CysSummonButton (the settings page makes the macro).
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "summon", name = "Summon", class = "WARLOCK",
    desc = "Warlock only: a button that opens a list of who asked for a summon. Click a name to summon that person. It reads the group's chat for requests, tells the group who you are summoning and shows whether the summon was accepted.",
    open = function() CysUI:OpenConfig("Summon") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Secret, Plain, Flag = Compat.Secret, Compat.Plain, Compat.Flag
local floor, max, min = math.floor, math.max, math.min

CysUIDB.summon = CysUIDB.summon or {}
local db = CysUIDB.summon
for k, v in pairs({ dock = true, size = 36, listen = true, announce = true, sound = false, atButton = true, rest = false }) do
    if db[k] == nil then db[k] = v end
end
CysUICharDB = CysUICharDB or {}
CysUICharDB.summon = CysUICharDB.summon or {}
local asked = CysUICharDB.summon -- [guid] = when they asked (kept over a /reload)

local RITUAL = 698
local SHARD = 6265
local HELPERS = 2         -- people who have to click the portal, besides you
local KEEP = 30 * 60      -- a request nobody acted on is forgotten after this
local MACRO = "Cys Summon"
local GOLD, RED, GREEN, GREY = { 0.949, 0.769, 0.227 }, { 1, 0.42, 0.37 }, { 0.42, 0.85, 0.5 }, W.GREY
local STATUS = Enum and Enum.SummonStatus or { None = 0, Pending = 1, Accepted = 2, Declined = 3 }

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------
local function SpellName()
    local f = C_Spell and C_Spell.GetSpellName or GetSpellInfo
    local ok, n = pcall(f, RITUAL)
    n = ok and Plain(n) or nil
    return type(n) == "string" and n ~= "" and n or "Ritual of Summoning"
end
local spell -- its name, once you know it
local function ScanSpells()
    local n = SpellName()
    spell = Compat.KnownSpells()[n] and n or nil
end

local function Clean(v) v = Plain(v); return type(v) == "string" and v ~= "" and v or nil end
local function FullName(u) return Clean(GetUnitName and GetUnitName(u, true) or UnitName(u)) end
local function ShortName(n) return n and (n:match("^([^%-]+)") or n) end
local function Class(u) local _, c = UnitClass(u); return Clean(c) end
local function Guid(u) return Clean(UnitGUID(u)) end

local function Units() -- everybody but you
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            if not Flag(UnitIsUnit("raid" .. i, "player")) then units[#units + 1] = "raid" .. i end
        end
    elseif IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
    end
    return units
end

local function Here(u) return Flag(UnitIsVisible(u)) end
local function Online(u) return Flag(UnitIsConnected(u)) end

local function Zone(u)
    local i = u:match("^raid(%d+)$")
    if i and GetRaidRosterInfo then
        local ok, _, _, _, _, _, _, zone = pcall(GetRaidRosterInfo, tonumber(i))
        zone = ok and Clean(zone)
        if zone then return zone end
    end
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, map = pcall(C_Map.GetBestMapForUnit, u)
        map = ok and Plain(map) or nil
        local info = map and C_Map.GetMapInfo(map)
        return info and Clean(info.name) or ""
    end
    return ""
end

local function Status(u) -- what the game says about a summon this person has on the screen
    if not (C_IncomingSummon and C_IncomingSummon.IncomingSummonStatus) then return end
    local ok, s = pcall(C_IncomingSummon.IncomingSummonStatus, u)
    s = ok and Plain(s) or nil
    if s == STATUS.Pending then return "sent" elseif s == STATUS.Accepted then return "accepted" elseif s == STATUS.Declined then return "declined" end
end

local function Shards()
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    local ok, n = pcall(f, SHARD)
    return ok and not Secret(n) and type(n) == "number" and n or 0
end

local function Cooldown() -- the seconds until the ritual can be cast again
    if not (spell and C_Spell and C_Spell.GetSpellCooldown) then return 0 end
    local ok, c = pcall(C_Spell.GetSpellCooldown, spell)
    if not ok or type(c) ~= "table" then return 0 end
    local start, dur = Plain(c.startTime), Plain(c.duration)
    if type(start) ~= "number" or type(dur) ~= "number" or dur <= 2 then return 0 end
    return max(0, start + dur - GetTime())
end

local function Clock(s)
    if s >= 60 then return floor(s / 60) .. "m" end
    return max(1, floor(s)) .. "s"
end

--------------------------------------------------------------------------------
-- The group: one entry per person, made anew every time
--------------------------------------------------------------------------------
local ritual -- { guid } while you are casting and holding the ritual
local people, byGuid = {}, {}
local waiting, helpers = 0, 0
local function ReadGroup()
    wipe(people)
    wipe(byGuid)
    waiting, helpers = 0, 0
    for i, u in ipairs(Units()) do
        local guid, name = Guid(u), FullName(u)
        if guid and name then
            local p = { unit = u, guid = guid, name = ShortName(name), class = Class(u), i = i, here = Here(u), online = Online(u) }
            p.dead = Flag(UnitIsDeadOrGhost(u))
            p.status = Status(u)
            if p.here then
                if p.online and not p.dead then helpers = helpers + 1 end
                if not (ritual and ritual.guid == guid) then asked[guid] = nil end -- arrived
            end
            if asked[guid] and (time() - asked[guid] > KEEP or asked[guid] > time() + 5) then asked[guid] = nil end
            p.asked = asked[guid]
            if p.asked and p.online and p.status ~= "sent" and p.status ~= "accepted" then waiting = waiting + 1 end
            people[#people + 1] = p
            byGuid[guid] = p
        end
    end
end

--------------------------------------------------------------------------------
-- Requests in chat
--------------------------------------------------------------------------------
-- A short line with one of these words in it, unless another word says that it is no request ("anyone need a summon?")
local ASKS = { ["123"] = true, sum = true, summ = true, summs = true, sums = true, summon = true, summons = true, summoned = true }
local NOT = {}
for w in ("anyone anybody who everyone everybody all no not dont cant got thanks thank thx ty type for after when if can't don't stop summoning"):gmatch("%S+") do NOT[w] = true end
local function IsRequest(text)
    if #text > 45 then return false end
    local yes
    for w in text:lower():gmatch("[%w']+") do
        if NOT[w] then
            return false
        elseif ASKS[w] then yes = true end
    end
    return yes or false
end

local Update
local function Heard(text, sender, guid)
    if not db.listen or not spell then return end
    if Secret(text) or type(text) ~= "string" or not IsInGroup() or not IsRequest(text) then return end
    guid, sender = Clean(guid), Clean(sender)
    ReadGroup()
    local p = guid and byGuid[guid]
    if not p and not guid and sender then
        for _, q in ipairs(people) do if q.name == ShortName(sender) then p = q break end end
    end
    if not p or p.here then return end -- not in the group, yourself, or standing next to you
    if not asked[p.guid] then
        asked[p.guid] = time()
        if db.sound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081) end
    end
    Update()
end

--------------------------------------------------------------------------------
-- The button (not a secure one: it only opens the window)
--------------------------------------------------------------------------------
local anchor = CreateFrame("Frame", "CysSummonAnchor", UIParent)
anchor:SetSize(db.size, db.size)
anchor:SetPoint("CENTER", UIParent, "CENTER", -98, 40)
local mover = CUI:RegisterMovable(anchor, "summon", "Summon", { point = "CENTER", x = -98, y = 40, pinOutOfCombat = true })

local b = CreateFrame("Button", "CysSummonButton", UIParent)
b:RegisterForClicks("AnyUp")
W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
b.icon = b:CreateTexture(nil, "ARTWORK")
b.icon:SetPoint("TOPLEFT", 1, -1)
b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
b.hl = b:CreateTexture(nil, "HIGHLIGHT")
b.hl:SetAllPoints(b.icon)
b.hl:SetColorTexture(1, 1, 1, 0.12)
W.Border(b, 1, T.tint, "OVERLAY")
b.count = W.Text(b, 15, GOLD, "RIGHT")
b.count:SetFont(Compat.Font(), Compat.FontSize(15), "OUTLINE")
b.count:SetPoint("BOTTOMRIGHT", -3, 2)
b:Hide()

local function Icon()
    local f = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
    local ok, tex = pcall(f, RITUAL)
    return ok and tex or "Interface\\Icons\\Spell_Shadow_Twilight"
end

local function Place()
    local at
    if db.dock then
        for _, name in ipairs({ "CysSoulstoneButton", "CysBaneButton", "CysCurseButton" }) do
            local f = _G[name]
            -- the Soulstone button on a spot of its own is not part of the row
            if f and f:IsShown() and not (name == "CysSoulstoneButton" and CysUIDB.soulstone and not CysUIDB.soulstone.dock) then at = f break end
        end
    end
    local s = db.dock and _G.CysWarlockAnchor and CysUIDB.warlock and CysUIDB.warlock.size or db.size
    b:SetSize(s, s)
    b:ClearAllPoints()
    if at then b:SetPoint("LEFT", at, "RIGHT", 4, 0)
    elseif db.dock and _G.CysWarlockAnchor then b:SetPoint("LEFT", _G.CysWarlockAnchor, "LEFT", 0, 0)
    else b:SetPoint("CENTER", anchor, "CENTER", 0, 0) end
    if not InCombatLockdown() then anchor:SetSize(db.size, db.size) end
    if mover then mover.disabled = db.dock and _G.CysWarlockAnchor and true or false end
end

local function PaintButton()
    b.icon:SetTexture(Icon())
    local ready = Shards() > 0 and helpers >= HELPERS
    b.icon:SetDesaturated(not ready)
    b.icon:SetAlpha(ready and 1 or 0.6)
    b.count:SetText(waiting > 0 and waiting or "")
end

local win
local function Tip()
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:AddLine("Summon", 1, 0.82, 0)
    if waiting > 0 then GameTooltip:AddLine(waiting == 1 and "1 person is waiting" or waiting .. " people are waiting", 0.95, 0.95, 0.95)
    else GameTooltip:AddLine("Nobody is waiting", 0.63, 0.65, 0.69) end
    if Shards() == 0 then GameTooltip:AddLine("No Soul Shard", RED[1], RED[2], RED[3]) end
    if helpers < HELPERS then GameTooltip:AddLine("Helpers here for the portal: " .. helpers .. " of " .. HELPERS, RED[1], RED[2], RED[3]) end
    GameTooltip:AddLine(win and win:IsShown() and "Click: close the list" or "Click: open the list", 0.63, 0.65, 0.69)
    GameTooltip:AddLine("Right-click: settings", 0.63, 0.65, 0.69)
    GameTooltip:Show()
end
b:SetScript("OnEnter", Tip)
b:SetScript("OnLeave", function() GameTooltip:Hide() end)

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local WIN_W, ROW_H, HEAD_H, FOOT_H, MAX_ROWS = 336, 25, 27, 24, 12
local lines = {}   -- what is listed: { guid = } | { fold = true } | { empty = true }
local top = 0      -- how far the list is scrolled
local clicked      -- the last name you clicked: { guid, at }

local function NameColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.95, 0.95, 0.95
end

local function Note(p) -- text, color, and whether a click summons
    if ritual and ritual.guid == p.guid then return "Summoning", GOLD, false end
    if not p.online then return "Offline", GREY, false end
    if p.here then return "Here", GREY, false end
    if p.status == "accepted" then return "Accepted", GREEN, false end
    if p.status == "sent" then return "Summon sent", GREEN, false end
    if p.status == "declined" then return "Declined", RED, true end
    if p.dead then return "Dead", RED, true end
    if p.asked then return "Asked " .. Clock(time() - p.asked), GREY, true end
    return "", GREY, true
end

-- Only this person can be summoned by it: without a target nothing is cast, and a ritual that is running is left alone
local function Arm(r, unit)
    if InCombatLockdown() then return end
    local text = unit and spell and "/stopmacro [channeling]\n/cleartarget\n/target [@" .. unit .. "]\n/cast [@target,exists] " .. spell or nil
    if r:GetAttribute("macrotext1") ~= text then r:SetAttribute("macrotext1", text) end
end

local function PaintRow(r)
    local p = r.guid and byGuid[r.guid]
    if not p then -- left the group while the mouse was on the window
        r.note:SetText(r.guid and "Left" or "")
        r.zone:SetText("")
        r:SetAlpha(0.5)
        Arm(r, nil)
        return
    end
    local text, c, can = Note(p)
    if ritual then can = false end
    local over = can and r:IsMouseOver()
    r.name:SetText(p.name)
    r.name:SetTextColor(NameColor(p.class))
    r.zone:SetText(Zone(p.unit))
    r.note:SetText(over and "Summon" or text)
    c = over and T.accent or c
    r.note:SetTextColor(c[1], c[2], c[3])
    r.mark:SetShown(p.asked and true or false)
    r:SetAlpha((can or (ritual and ritual.guid == p.guid)) and 1 or 0.6)
    Arm(r, can and p.unit or nil)
end

local function Row(i)
    local r = win.rows[i]
    if r then return r end
    r = CreateFrame("Button", "CysSummonRow" .. i, win, "SecureActionButtonTemplate")
    r:SetSize(WIN_W - 2, ROW_H)
    r:SetPoint("TOPLEFT", 1, -HEAD_H - (i - 1) * ROW_H)
    r:RegisterForClicks("AnyUp")
    r:SetAttribute("useOnKeyDown", false)
    r:SetAttribute("type1", "macro")
    r.mark = W.Texture(r, "ARTWORK", T.accent)
    r.mark:SetPoint("TOPLEFT", 0, -1)
    r.mark:SetPoint("BOTTOMLEFT", 0, 1)
    r.mark:SetWidth(2)
    r.note = W.Text(r, 11, GREY, "RIGHT")
    r.note:SetPoint("RIGHT", -9, 0)
    r.note:SetWidth(76)
    r.note:SetWordWrap(false)
    r.name = W.Text(r, 12, T.text)
    r.name:SetPoint("LEFT", 10, 0)
    r.name:SetWidth(112)
    r.name:SetWordWrap(false)
    r.zone = W.Text(r, 11, GREY)
    r.zone:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.zone:SetPoint("RIGHT", r.note, "LEFT", -6, 0)
    r.zone:SetWordWrap(false)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r:HookScript("OnEnter", PaintRow)
    r:HookScript("OnLeave", PaintRow)
    r:HookScript("OnClick", function(_, mouse)
        if not r.guid then return end
        if mouse == "RightButton" then
            asked[r.guid] = nil
            Update(true)
        else
            clicked = { guid = r.guid, at = GetTime() }
        end
    end)
    win.rows[i] = r
    return r
end

-- fresh = put everybody in the right order again. While the mouse is on the window the names stay where they are;
-- somebody who asks then still comes in at the end of the requests, as long as that moves no other name.
local function BuildLines(fresh)
    if not fresh and #lines > 0 and win:IsMouseOver() then
        local listed, fold = {}, nil
        for i, l in ipairs(lines) do
            if l.guid then listed[l.guid] = true end
            if l.fold then fold = i end
        end
        if not db.rest then
            for _, p in ipairs(people) do
                if p.asked and not listed[p.guid] then
                    if lines[1].empty then table.remove(lines, 1); fold = fold and fold - 1 end
                    table.insert(lines, fold or #lines + 1, { guid = p.guid })
                    fold = fold and fold + 1
                end
            end
        end
        return
    end
    wipe(lines)
    local ask, rest = {}, {}
    for _, p in ipairs(people) do table.insert(p.asked and ask or rest, p) end
    table.sort(ask, function(x, y) if x.asked ~= y.asked then return x.asked < y.asked end return x.i < y.i end)
    local function Far(p) return p.online and not p.here and 0 or p.online and 1 or 2 end -- far away first
    table.sort(rest, function(x, y) local a, c = Far(x), Far(y); if a ~= c then return a < c end return x.i < y.i end)
    for _, p in ipairs(ask) do lines[#lines + 1] = { guid = p.guid } end
    if #ask == 0 then lines[1] = { empty = true } end
    if #rest > 0 then
        lines[#lines + 1] = { fold = true, n = #rest }
        if db.rest then for _, p in ipairs(rest) do lines[#lines + 1] = { guid = p.guid } end end
    end
end

local function PaintWindow(fresh)
    if not win or not win:IsShown() or InCombatLockdown() then return end
    BuildLines(fresh)
    local n = min(#lines, MAX_ROWS)
    top = max(0, min(top, #lines - n))
    win.fold:Hide()
    win.empty:Hide()
    for i = 1, n do
        local l, r = lines[i + top], Row(i)
        r.guid = l.guid
        if l.guid then
            r:Show()
            PaintRow(r)
        else
            Arm(r, nil)
            r:Hide()
            local f = l.fold and win.fold or win.empty
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", 1, -HEAD_H - (i - 1) * ROW_H)
            f:Show()
            if l.fold then win.fold.text:SetText((db.rest and "-  " or "+  ") .. "Rest of the group (" .. l.n .. ")") end
        end
    end
    for i = n + 1, #win.rows do win.rows[i].guid = nil; Arm(win.rows[i], nil); win.rows[i]:Hide() end
    win:SetHeight(HEAD_H + n * ROW_H + FOOT_H)
    win.more:SetText(#lines > n and (top + 1) .. "-" .. (top + n) .. " of " .. #lines or "")

    local s, cd = Shards(), Cooldown()
    win.shards:SetText(cd > 0 and "Ready in " .. Clock(cd) or s == 1 and "1 Soul Shard" or s .. " Soul Shards")
    local c = (s == 0 or cd > 0) and RED or GREY
    win.shards:SetTextColor(c[1], c[2], c[3])
    win.helpers:SetText("Helpers here: " .. helpers .. " of " .. HELPERS)
    c = helpers < HELPERS and RED or GREY
    win.helpers:SetTextColor(c[1], c[2], c[3])
end

local function PlaceWindow()
    win:ClearAllPoints()
    if not db.atButton and db.x and db.y then
        win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x, db.y)
        return
    end
    -- by numbers, not hung on the button: a frame that holds secure buttons would lock the button in a fight
    local x, y = b:GetLeft(), b:GetBottom()
    if not x then win:SetPoint("CENTER") return end
    local k = b:GetEffectiveScale() / win:GetEffectiveScale()
    if y * k > UIParent:GetHeight() / 2 then win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x * k, y * k - 6)
    else win:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x * k, b:GetTop() * k + 6) end
end

local function MakeWindow()
    win = CreateFrame("Frame", "CysSummonWindow", UIParent)
    win.rows = {}
    win:SetSize(WIN_W, 120)
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    W.Texture(win, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.96 }):SetAllPoints()
    W.Border(win, 1, T.tint, "BORDER")

    local head = CreateFrame("Frame", nil, win)
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(HEAD_H - 1)
    head:EnableMouse(true)
    head:RegisterForDrag("LeftButton")
    head:SetScript("OnDragStart", function() if not InCombatLockdown() then win:StartMoving() end end)
    head:SetScript("OnDragStop", function()
        if InCombatLockdown() then return end
        win:StopMovingOrSizing()
        db.x, db.y, db.atButton = win:GetLeft(), win:GetTop(), false
        PlaceWindow()
    end)
    local title = W.Text(head, 13, T.accent)
    title:SetPoint("LEFT", 9, 0)
    title:SetText("Who needs a summon")
    local x = CreateFrame("Button", nil, head)
    x:SetSize(24, 24)
    x:SetPoint("RIGHT", -2, 0)
    W.CloseGlyph(x)
    x:SetScript("OnClick", function() if not InCombatLockdown() then win:Hide() end end)
    win.more = W.Text(head, 10, GREY, "RIGHT")
    win.more:SetPoint("RIGHT", x, "LEFT", -4, 0)

    win.fold = CreateFrame("Button", nil, win)
    win.fold:SetSize(WIN_W - 2, ROW_H)
    local rule = W.Texture(win.fold, "ARTWORK", T.line)
    rule:SetPoint("TOPLEFT", 8, 0)
    rule:SetPoint("TOPRIGHT", -8, 0)
    rule:SetHeight(1)
    win.fold.text = W.Text(win.fold, 11, GREY)
    win.fold.text:SetPoint("LEFT", 10, 0)
    local hl = win.fold:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    win.fold:SetScript("OnClick", function()
        if InCombatLockdown() then return end
        db.rest = not db.rest
        top = 0
        PaintWindow(true)
    end)

    win.empty = CreateFrame("Frame", nil, win)
    win.empty:SetSize(WIN_W - 2, ROW_H)
    local t = W.Text(win.empty, 11, GREY)
    t:SetPoint("LEFT", 10, 0)
    t:SetText("Nobody asked yet. They can type 123 or summon.")

    win.shards = W.Text(win, 11, GREY)
    win.shards:SetPoint("BOTTOMLEFT", 10, 6)
    win.helpers = W.Text(win, 11, GREY, "RIGHT")
    win.helpers:SetPoint("BOTTOMRIGHT", -9, 6)

    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, d)
        if InCombatLockdown() then return end
        top = top - d
        PaintWindow()
    end)
    win:SetScript("OnLeave", function() if not win:IsMouseOver() then PaintWindow() end end)
    win:Hide()
    win:HookScript("OnHide", function() wipe(lines); top = 0 end)
    table.insert(UISpecialFrames, "CysSummonWindow") -- Esc closes it
end

local function OpenWindow()
    if not win then MakeWindow() end
    ReadGroup()
    PlaceWindow()
    win:Show()
    PaintWindow(true)
end

local LEARN = "Summon: you haven't learned Ritual of Summoning yet. A Warlock gets it at level 20."
b:SetScript("OnClick", function(_, mouse)
    if mouse == "RightButton" then CUI:OpenConfig("Summon") return end
    if not spell then CUI:Print(LEARN) return end
    if InCombatLockdown() then CUI:Print("Summon: the list opens when the fight is over.") return end
    if win and win:IsShown() then win:Hide() return end
    if not IsInGroup() then CUI:Print("Summon: you are not in a group.") return end
    GameTooltip:Hide()
    OpenWindow()
end)

--------------------------------------------------------------------------------
-- Update
--------------------------------------------------------------------------------
Update = function(fresh)
    local on = spell and IsInGroup() and true or false
    b:SetShown(on)
    if not on then
        if win and win:IsShown() and not InCombatLockdown() then win:Hide() end
        return
    end
    Place()
    ReadGroup()
    PaintButton()
    PaintWindow(fresh)
end

local soon
local function Soon()
    if soon then return end
    soon = true
    C_Timer.After(0.2, function() soon = nil; Update() end)
end

--------------------------------------------------------------------------------
-- The ritual: who it is for, and the line in chat
--------------------------------------------------------------------------------
local function Say(text)
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and Flag(locked) then return end
    end
    local to = IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) and "INSTANCE_CHAT" or IsInRaid() and "RAID" or "PARTY"
    pcall(C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage, text, to)
end

local lastSaid = {}
local function RitualStarts()
    if ritual then return end
    ReadGroup()
    local p
    for _, q in ipairs(people) do if Flag(UnitIsUnit(q.unit, "target")) then p = q break end end
    if not p and clicked and GetTime() - clicked.at < 3 then p = byGuid[clicked.guid] end
    ritual = { guid = p and p.guid }
    if p and db.announce and GetTime() - (lastSaid[p.guid] or -99) > 20 then
        lastSaid[p.guid] = GetTime()
        local where = Clean(GetSubZoneText()) or Clean(GetRealZoneText())
        Say("Summoning " .. p.name .. (where and " to " .. where or "") .. ". Two clicks on the portal, please.")
    end
    Update()
end

local function Busy()
    for _, f in ipairs({ UnitCastingInfo or false, UnitChannelInfo or false }) do
        if f then
            local ok, v = pcall(f, "player")
            if ok and type(v) ~= "nil" then return true end
        end
    end
    return false
end
local function RitualOver() -- the cast is followed by holding the portal open: over only when neither goes on
    if ritual and not Busy() then ritual = nil; Update() end
end

local function IsRitual(id)
    if Secret(id) or type(id) ~= "number" then return false end
    if id == RITUAL then return true end
    local f = C_Spell and C_Spell.GetSpellName or GetSpellInfo
    local ok, n = pcall(f, id)
    return ok and spell ~= nil and Plain(n) == spell
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local CHAT = { CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true, CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true,
               CHAT_MSG_INSTANCE_CHAT = true, CHAT_MSG_INSTANCE_CHAT_LEADER = true, CHAT_MSG_WHISPER = true }
local STARTS = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true }
local ENDS = { UNIT_SPELLCAST_STOP = true, UNIT_SPELLCAST_FAILED = true, UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_CHANNEL_STOP = true }
local ev = CreateFrame("Frame")
for e in pairs(CHAT) do pcall(ev.RegisterEvent, ev, e) end
for e in pairs(STARTS) do pcall(ev.RegisterUnitEvent, ev, e, "player") end
for e in pairs(ENDS) do pcall(ev.RegisterUnitEvent, ev, e, "player") end
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "GROUP_ROSTER_UPDATE", "GROUP_LEFT",
                     "INCOMING_SUMMON_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local reopen
ev:SetScript("OnEvent", function(_, e, ...)
    if CHAT[e] then
        local text, sender = ...
        Heard(text, sender, (select(12, ...)))
        return
    elseif STARTS[e] then
        if IsRitual((select(3, ...))) then RitualStarts() end
        return
    elseif ENDS[e] then
        if ritual then C_Timer.After(0.5, RitualOver) end
        return
    elseif e == "SPELLS_CHANGED" or e == "PLAYER_ENTERING_WORLD" then
        ScanSpells()
    elseif e == "GROUP_LEFT" then
        if not IsInGroup() then wipe(asked) end
    elseif e == "PLAYER_REGEN_DISABLED" then -- the last moment the window can still close
        reopen = win and win:IsShown() or false
        if reopen then win:Hide() end
        return
    elseif e == "PLAYER_REGEN_ENABLED" then
        if reopen and spell and IsInGroup() then OpenWindow() end
        reopen = false
    end
    Soon()
end)
local beat = 0
C_Timer.NewTicker(1, function() -- people who arrive or log off, the time since they asked
    if not spell or not IsInGroup() then return end
    beat = beat + 1
    if (win and win:IsShown()) or beat % 3 == 0 then
        RitualOver()
        Update()
    end
end)
ScanSpells()
Update()

--------------------------------------------------------------------------------
-- Macro
--------------------------------------------------------------------------------
local function MakeMacro()
    if InCombatLockdown() then CUI:Print("Macros can't be made in combat.") return end
    if not spell then CUI:Print(LEARN) return end
    local i = GetMacroIndexByName(MACRO)
    if not i or i == 0 then
        local ok, made = pcall(CreateMacro, MACRO, "INV_Misc_QuestionMark", "#showtooltip " .. spell .. "\n/click CysSummonButton", true)
        if not (ok and made) then CUI:Print("Your character macros are full.") return end
        i = GetMacroIndexByName(MACRO)
    end
    if i and i > 0 and not (CursorHasItem and CursorHasItem()) then PickupMacro(i) end
    CUI:Print("Drop the \"" .. MACRO .. "\" macro on your bar. It opens and closes the summon list.")
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Summon", function(page)
    local width = 480
    local y = -4
    local function Head(text) W.Header(page, text, width):SetPoint("TOPLEFT", 0, y) y = y - 32 end
    local function Check(text, key, after)
        W.Checkbox(page, text, function() return db[key] end, function(v) db[key] = v and true or false; Update(); if after then after() end end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Head("Summon button")
    Check("Keep it in the row with the Curse, Bane and Soulstone buttons", "dock")
    Check("Open the list at the button (off: where you dragged it)", "atButton", function()
        if win and win:IsShown() and not InCombatLockdown() then PlaceWindow() end
    end)
    y = y - 4
    W.Stepper(page, "Size on its own spot", function() return db.size end, function(v) db.size = v; Update() end, 24, 56, 2, ""):SetPoint("TOPLEFT", 4, y)
    y = y - 36
    local m = W.Button(page, 150, 24, "Summon macro")
    m:SetPoint("TOPLEFT", 4, y)
    m:SetScript("OnClick", MakeMacro)
    y = y - 42

    Head("Chat")
    Check("List people who ask for a summon in chat", "listen")
    Check("Play a sound when somebody asks", "sound")
    Check("Tell the group who I am summoning", "announce")
    y = y - 10

    W.Notes(page, 4, y, width, "", {
        { "Click the button", "opens the list. Nobody is summoned until you click a name in it." },
        { "Who is on it", "group members who type 123, summon, sum me or something like it in party, raid or a whisper. The first to ask is on top. The rest of the group is folded under it." },
        { "Click a name", "that person becomes your target and Ritual of Summoning starts. Right-click takes a request off the list." },
        { "What it needs", "one Soul Shard, and two others with you to click the portal. The bottom of the list shows both." },
        { "In a fight", "the list closes and comes back when the fight is over." },
        { "Level 20", "the button shows once you have learned Ritual of Summoning and are in a group." },
    })
end, nil, "WARLOCK")

    end,
})
