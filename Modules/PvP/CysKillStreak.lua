--------------------------------------------------------------------------------
-- Cys's UI - Kill Streak
--
-- A short pop-up when you land a killing blow on an enemy player, with who it was. Kill again without dying and a
-- multiplier counts up (x2, x3, x4...); kills close together get their own name (Double Kill, Triple Kill...). The
-- thin line under it is the time left for the next one to count as a multi-kill. Dying ends the streak.
--
-- How a killing blow is found (WoW Forever gives addons no combat log):
--   * In the world: PARTY_KILL says who killed whom. Only yours count, never a group member's.
--   * In a battleground the game hides both. The game's own statistic "Battleground Killing Blows" can still be
--     read and goes up the moment the blow is yours, so a hidden PARTY_KILL counts when that number moved. The
--     honorable kill that follows a moment later tells a player from a guard, and your target is who it was.
-- A pet's killing blow is not reported by the game, so it can't count.
-- Placed in Layout mode (Kill Streak). /cuikill test plays a streak.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "killstreak", name = "Kill Streak",
    desc = "A pop-up when you land a killing blow on an enemy player, with a multiplier that climbs until you die and names for quick multi-kills.",
    open = function() CysUI:OpenConfig("Kill Streak") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Secret = Compat.Secret
local floor, max, min = math.floor, math.max, math.min

CysUIDB.killstreak = CysUIDB.killstreak or {}
local db = CysUIDB.killstreak
for k, v in pairs({ what = "players", count = "life", window = 12, hold = 4, sound = "drum", scale = "medium", over = true }) do
    if db[k] == nil then db[k] = v end
end
CysUICharDB.killstreak = CysUICharDB.killstreak or {}
local me = CysUICharDB.killstreak -- streak, best
me.streak, me.best = me.streak or 0, me.best or 0

local KB_STAT = 1491 -- the game's statistic "Battleground Killing Blows"
local AV = 30        -- a battleground full of guards and captains

local NAMES = { "KILLING BLOW", "DOUBLE KILL", "TRIPLE KILL", "QUAD KILL", "RAMPAGE", "MASSACRE", "ANNIHILATION" }
local HEAT = { { 0.910, 0.710, 0.290 }, { 0.949, 0.769, 0.227 }, { 1, 0.64, 0.20 }, { 1, 0.48, 0.16 }, { 0.95, 0.27, 0.20 } }
local GREY = { 0.63, 0.65, 0.69 }
local SCALES = { small = 0.8, medium = 1, large = 1.3 }
local SOUNDS = { -- first kill, multi-kill
    drum  = { "UI_BATTLEGROUND_COUNTDOWN_TIMER", 25477, "UI_BATTLEGROUND_COUNTDOWN_FINISHED", 25478 },
    horn  = { "IG_PVP_UPDATE", 4574, "PVP_THROUGH_QUEUE", 8459 },
    warn  = { "RAID_WARNING", 8959, "RAID_WARNING", 8959 },
}

local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v
end

--------------------------------------------------------------------------------
-- The pop-up
--------------------------------------------------------------------------------
local H, W_MAX, GAP = 58, 420, 14
local p = CreateFrame("Frame", "CysKillStreakFrame", UIParent)
p:SetSize(300, H)
p:SetPoint("CENTER", UIParent, "CENTER", 0, 385)
p:SetFrameStrata("HIGH")
CUI:RegisterMovable(p, "killstreak", "Kill Streak", { point = "CENTER", x = 0, y = 385 })

local box = CreateFrame("Frame", nil, p) -- what is drawn; hidden when nothing shows, so nothing runs
box:SetSize(W_MAX, H)
box:SetPoint("CENTER")
box:Hide()

local function Fade(parent, layer, sub, c, a, rightSide) -- a strip that is solid in the middle and gone at the outer end
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetColorTexture(1, 1, 1, 1)
    local full, none = CreateColor(c[1], c[2], c[3], a), CreateColor(c[1], c[2], c[3], 0)
    t:SetGradient("HORIZONTAL", rightSide and full or none, rightSide and none or full)
    return t
end
local words = CreateFrame("Frame", nil, box) -- fades out first; the number and the line stay for the next kill
words:SetAllPoints()
local INK = { 0.043, 0.051, 0.063 }
for side = 0, 1 do
    local right = side == 1
    local ink = Fade(words, "BACKGROUND", 0, INK, 0.88, right)
    ink:SetPoint("TOP" .. (right and "LEFT" or "RIGHT"), words, "TOP", 0, 0)
    ink:SetPoint("BOTTOM" .. (right and "LEFT" or "RIGHT"), words, "BOTTOM", 0, 0)
    ink:SetWidth(W_MAX / 2)
end
local function Shadow(fs) fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1.5, -1.5) end
local title = W.Text(words, 24, { 1, 1, 1 }, "LEFT"); Shadow(title); title:SetWordWrap(false)
local sub = W.Text(words, 15, { 0.95, 0.95, 0.95 }, "LEFT"); Shadow(sub); sub:SetWordWrap(false)
local bar = W.Texture(words, "ARTWORK", HEAT[1], 1); bar:SetSize(2, 36)

local spot = CreateFrame("Frame", nil, box); spot:SetSize(2, 2)
local numBox = CreateFrame("Frame", nil, box); numBox:SetSize(60, H); numBox:SetPoint("CENTER", spot, "CENTER")
local num = W.Text(numBox, 42, { 1, 1, 1 }, "CENTER"); Shadow(num); num:SetPoint("CENTER", 0, 0)
local skull = numBox:CreateTexture(nil, "ARTWORK")
skull:SetSize(38, 38); skull:SetPoint("CENTER")
skull:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")

local rail = CreateFrame("Frame", nil, box) -- above the dark strip
rail:SetAllPoints(); rail:SetFrameLevel(words:GetFrameLevel() + 2)
local lines = {}
for side = 0, 1 do
    local right = side == 1
    local l = rail:CreateTexture(nil, "ARTWORK", nil, 2)
    l:SetColorTexture(1, 1, 1, 1)
    l:SetHeight(2)
    l:SetPoint("BOTTOM" .. (right and "LEFT" or "RIGHT"), box, "BOTTOM", 0, 0)
    lines[side + 1] = l
end
local function LineColor(c)
    local full, none = CreateColor(c[1], c[2], c[3], 1), CreateColor(c[1], c[2], c[3], 0)
    lines[1]:SetGradient("HORIZONTAL", none, full)
    lines[2]:SetGradient("HORIZONTAL", full, none)
end

local shown -- { born, hold, window }
local function Tick()
    local s = shown
    if not s then box:Hide() return end
    local t = GetTime() - s.born
    -- the number lands: big, then its own size
    local k = min(1, t / 0.16)
    numBox:SetScale(1 + 0.7 * (1 - k) * (1 - k))
    if s.still then return end
    local left = s.window and s.window - t or 0
    local ends = max(s.hold, s.window or 0)
    words:SetAlpha(t < s.hold and min(1, t / 0.1) or max(0, 1 - (t - s.hold) / 0.4))
    for _, l in ipairs(lines) do
        l:SetShown(left > 0)
        if left > 0 then l:SetWidth(max(1, (W_MAX / 2 - 60) * left / s.window)) end
    end
    if t > s.hold and s.quiet then numBox:SetAlpha(max(0, 1 - (t - s.hold) / 0.4)) else numBox:SetAlpha(1) end
    box:SetAlpha(t < ends and 1 or max(0, 1 - (t - ends) / 0.4))
    if t >= ends + 0.4 then shown = nil; box:Hide() end
end
box:SetScript("OnUpdate", Tick)

-- o: n (number, nil = the skull), color, title, fmt + name (who: the name can be locked, it only goes into the text), window
local function Pop(o)
    local c = o.color
    p:SetScale(1)
    box:SetScale(SCALES[db.scale] or 1)
    num:SetFont(Compat.Font(), Compat.FontSize(42), "")
    title:SetFont(Compat.Font(), Compat.FontSize(24), "")
    sub:SetFont(Compat.Font(), Compat.FontSize(15), "")
    num:SetShown(o.n ~= nil); skull:SetShown(o.n == nil)
    if o.n then num:SetText("x" .. o.n); num:SetTextColor(c[1], c[2], c[3]) end
    title:SetText(o.title); title:SetTextColor(c[1], c[2], c[3])
    bar:SetColorTexture(c[1], c[2], c[3], 0.9)
    if o.fmt then sub:SetFormattedText(o.fmt, o.name) else sub:SetText("") end
    sub:SetShown(o.fmt ~= nil)
    LineColor(c)

    local nw = o.n and max(40, num:GetStringWidth()) or 38
    local tw = min(W_MAX - nw - 60, max(title:GetStringWidth(), 120))
    local x = -(nw + 2 * GAP + 2 + tw) / 2
    spot:ClearAllPoints(); spot:SetPoint("CENTER", box, "CENTER", x + nw / 2, 1)
    bar:ClearAllPoints(); bar:SetPoint("CENTER", box, "CENTER", x + nw + GAP, 1)
    title:ClearAllPoints(); title:SetPoint("LEFT", box, "CENTER", x + nw + 2 * GAP, o.fmt and 10 or 1)
    sub:ClearAllPoints(); sub:SetPoint("LEFT", box, "CENTER", x + nw + 2 * GAP, -12)
    sub:SetWidth(W_MAX / 2 - (x + nw + 2 * GAP))

    shown = { born = GetTime(), hold = db.hold, window = o.window, quiet = not o.window or not o.n, still = o.still }
    words:SetAlpha(1); box:SetAlpha(1); numBox:SetAlpha(1)
    for _, l in ipairs(lines) do l:SetShown(o.window ~= nil); l:SetWidth(W_MAX / 2 - 60) end
    box:Show()
end

local function Play(multi)
    local s = SOUNDS[db.sound]
    if not s or not PlaySound then return end
    local i = multi and 3 or 1
    pcall(PlaySound, SOUNDKIT and SOUNDKIT[s[i]] or s[i + 1])
end

--------------------------------------------------------------------------------
-- Counting
--------------------------------------------------------------------------------
local quick, lastKill = 0, -999

local function Announce(streak, chain, fmt, name, best)
    local n = db.count == "quick" and chain or streak
    local color = HEAT[min(#HEAT, max(1, n))]
    local text = NAMES[min(#NAMES, chain)]
    if chain == 1 and streak >= 5 and streak % 5 == 0 then text = streak .. " KILL STREAK" end
    if best then fmt = (fmt and fmt .. "   " or "") .. "|cFFE8B54ANew best|r" end
    Pop({ n = n > 1 and n or nil, color = color, title = text, fmt = fmt, name = name, window = db.window })
    Play(chain > 1)
end

local function Kill(fmt, name, mob)
    local now = GetTime()
    quick = now - lastKill <= db.window and quick + 1 or 1
    lastKill = now
    me.streak = me.streak + 1
    local best = me.streak > me.best
    if best then me.best = me.streak end
    Announce(me.streak, quick, fmt, name, best and me.streak >= 3)
    if not mob and CUI.CharacterCam and CUI.CharacterCam.Kill then CUI.CharacterCam.Kill(name, me.streak) end
end

local function Died()
    local n = me.streak
    me.streak, quick, lastKill = 0, 0, -999
    if n >= 3 and db.over then
        Pop({ n = n, color = GREY, title = "STREAK OVER", fmt = "Your best is %d", name = me.best })
    elseif shown and not shown.still then
        shown.window = nil -- the chain is broken: no line running on
    end
end

--------------------------------------------------------------------------------
-- Who it was: the enemy you have (or had, a moment ago) as your target
--------------------------------------------------------------------------------
local seen -- { player, fmt, name, left }
local function Look()
    local now = GetTime()
    if not Ask(UnitExists, "target") or not Ask(UnitCanAttack, "player", "target") then
        if seen and not seen.left then seen.left = now end -- a target that dies is cleared by the game
        return
    end
    local fmt, name = CUI.WarnWho("target")
    local old = seen
    seen = { player = Ask(UnitIsPlayer, "target"), fmt = fmt, name = name }
    if old then seen.old, old.old, old.left = old, nil, old.left or now end
end
local function Victim()
    if not seen then return nil end
    local now = GetTime()
    local s = seen
    if not s.left and Ask(UnitIsDeadOrGhost, "target") == false then s = s.old end -- still fighting this one: it was the one before
    if s and (not s.left or now - s.left < 1.2) then return s end
end

-- in the world the kill comes with the player's ID
local function FromGUID(guid)
    local ok, _, class, _, _, _, name = pcall(GetPlayerInfoByGUID, guid)
    if not ok or Secret(name) or type(name) ~= "string" or name == "" then
        local v = Victim()
        if v then return v.fmt, v.name end
        return nil
    end
    local c = not Secret(class) and class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
    name = name:match("^([^%- ]+)") or name
    if c then return format("|cFF%02x%02x%02x%%s|r", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5)), name end
    return "%s", name
end

--------------------------------------------------------------------------------
-- Battlegrounds: the two numbers that stay readable
--------------------------------------------------------------------------------
local blows, honor, honorAt = nil, nil, -999
local log = { events = 0, hidden = 0, mine = 0 } -- for /cuikill check

local function ReadBlows()
    local v = Ask(GetStatistic, KB_STAT) -- text: "--" before the first one
    if type(v) == "string" then v = tonumber((v:gsub("%D", ""))) or 0 end
    return type(v) == "number" and v or nil
end
-- how many killing blows were added since the last look
local function NewBlows()
    local v = ReadBlows()
    if not v then return 0 end
    local n = blows and v - blows or 0
    blows = v
    return n > 0 and n <= 5 and n or 0
end
local function ReadHonor()
    local v = Ask(GetPVPSessionStats)
    if type(v) ~= "number" then return end
    if honor and v > honor then honorAt = GetTime() end
    honor = v
end
local function Battleground()
    local ok, _, kind = pcall(IsInInstance)
    return ok and not Secret(kind) and kind == "pvp"
end
local function InAV()
    local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
    return ok and not Secret(id) and id == AV
end

-- a player, or a guard? The honorable kill follows within a fraction of a second.
local function Settle(at, tries)
    ReadHonor()
    local v = Victim()
    local yes = db.what == "all" or honorAt >= at - 0.3 or (v and v.player)
    if not yes and tries > 0 then C_Timer.After(0.1, function() Settle(at, tries - 1) end) return end
    if not yes and (InAV() or (v and v.player == false)) then return end
    if v and v.player == false and db.what ~= "all" then v = nil end
    Kill(v and v.fmt, v and v.name, v ~= nil and v.player == false)
end
local again = false
local function Hidden(retry)
    local n = NewBlows()
    if n == 0 then
        if retry and not again then -- the number can be a moment late
            again = true
            C_Timer.After(0.4, function() again = false; Hidden(false) end)
        end
        return
    end
    log.mine = log.mine + n
    local at = GetTime()
    for _ = 1, n do C_Timer.After(0.1, function() Settle(at, 4) end) end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local function OnKill(killer, victim)
    log.events = log.events + 1
    if Secret(killer) then
        log.hidden = log.hidden + 1
        if Battleground() then Hidden(true) end -- elsewhere a locked killer is never you
        return
    end
    local pet = Ask(UnitGUID, "pet")
    if killer ~= UnitGUID("player") and (not pet or killer ~= pet) then return end
    log.mine = log.mine + 1
    blows = ReadBlows() or blows
    local isPlayer = not Secret(victim) and type(victim) == "string" and victim:match("^Player%-") ~= nil
    if isPlayer then
        Kill(FromGUID(victim))
    elseif db.what == "all" then
        local v = Victim()
        Kill(v and v.fmt, v and v.name, true)
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PARTY_KILL", "PLAYER_DEAD", "PLAYER_TARGET_CHANGED", "PLAYER_PVP_KILLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, a, b)
    if e == "PARTY_KILL" then
        OnKill(a, b)
    elseif e == "PLAYER_TARGET_CHANGED" then
        Look()
    elseif e == "PLAYER_PVP_KILLS_CHANGED" then
        ReadHonor()
    elseif e == "PLAYER_DEAD" then
        Died()
    elseif e == "PLAYER_ENTERING_WORLD" then
        if a == true then me.streak = 0 end -- a fresh login; a /reload keeps the streak
        quick, lastKill, seen = 0, -999, nil
        blows = ReadBlows()
        ReadHonor()
    end
end)

--------------------------------------------------------------------------------
-- Examples, Layout mode, commands
--------------------------------------------------------------------------------
local demo = 0
local function Demo()
    demo = demo + 1
    local run = demo
    for i, who in ipairs({ { "ROGUE", "Nightblade" }, { "PRIEST", "Solenne" }, { "MAGE", "Frostwick" }, { "HUNTER", "Tarnock" }, { "WARRIOR", "Grimjaw" } }) do
        C_Timer.After((i - 1) * 1.8, function()
            if run ~= demo then return end
            local c = (RAID_CLASS_COLORS or {})[who[1]] or { r = 1, g = 1, b = 1 }
            Announce(i, i, format("|cFF%02x%02x%02x%%s|r", floor(c.r * 255), floor(c.g * 255), floor(c.b * 255)), who[2], i == 5)
        end)
    end
end
local function Sample()
    Pop({ n = 3, color = HEAT[3], title = NAMES[3], fmt = "Enemy name", window = db.window, still = true })
end
hooksecurefunc(CUI, "SetLayoutMode", function(_, on)
    demo = demo + 1
    if on then Sample() elseif shown and shown.still then shown = nil; box:Hide() end
end)

SLASH_CYSUIKILL1 = "/cuikill"
SlashCmdList.CYSUIKILL = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)") or ""
    if msg == "test" then
        Demo()
    elseif msg == "check" then
        ReadHonor()
        CUI:Print(format("Kill Streak: streak %d, best %d. Kill events %d (%d hidden), yours %d.", me.streak, me.best, log.events, log.hidden, log.mine))
        CUI:Print(format("Battleground killing blows %s, honorable kills today %s.", tostring(ReadBlows() or "not readable"), tostring(honor or "not readable")))
    else
        CUI:Print("/cuikill test - play an example streak.  /cuikill check - your streak, and what the game reports (for bug reports).")
    end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Kill Streak", function(page)
    local width = 480
    W.Header(page, "Kill Streak", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local function Pick(label, key, opts, after)
        local l = W.Text(page, 12, T.text)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText(label)
        W.Dropdown(page, 230, opts, function() return db[key] end, function(v) db[key] = v; if after then after() end end):SetPoint("TOPLEFT", 206, y)
        y = y - 28
    end
    Pick("Kills that count", "what", { { "players", "Enemy players" }, { "all", "Players and monsters" } })
    Pick("The multiplier counts", "count", { { "life", "Every kill until you die" }, { "quick", "Quick kills in a row" } })
    Pick("Time for a multi-kill", "window", { { 8, "8 seconds" }, { 12, "12 seconds" }, { 20, "20 seconds" }, { 30, "30 seconds" } })
    Pick("Stays on screen", "hold", { { 2, "2 seconds" }, { 3, "3 seconds" }, { 4, "4 seconds" }, { 6, "6 seconds" } })
    Pick("Size", "scale", { { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" } })
    Pick("Sound", "sound", { { "drum", "Drum, gong on a multi-kill" }, { "horn", "PvP horns" }, { "warn", "Raid warning" }, { "off", "Off" } },
        function() Play(true) end)
    W.Checkbox(page, "Show when a streak of 3 or more ends", function() return db.over end, function(v) db.over = v end):SetPoint("TOPLEFT", 4, y)
    local b = W.Button(page, 150, 22, "Show examples")
    b:SetPoint("TOPLEFT", 4, y - 36)
    b:SetScript("OnClick", Demo)
    W.Notes(page, 4, y - 78, width, "", {
        "Only your own killing blows count, not your group's. A pet's killing blow can't count: the game does not tell addons about it.",
        "In battlegrounds the game hides who died, so the name is the enemy you had as your target. If you had none, no name shows.",
        "Move it in Layout mode (Kill Streak).",
    })
end)

    end,
})
