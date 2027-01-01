--------------------------------------------------------------------------------
-- Cys's UI - interrupt announcer + party kick tracker + taunt announcer
--
-- Tells your group (or just you) when one of YOUR spells interrupts an enemy cast:
--   "Interrupted Defias Pillager's Shadow Bolt! (#4)"
-- and, if you like, when your interrupt went off but the cast kept going ("Missed ...").
-- Works for any class (Earth Shock, Pummel, Kick, Counterspell...). Settings: /cui -> Interrupts.
--
-- Party kick tracker: a small list of whose interrupt is ready in your group. CysUI users tell each other
-- when they kick (addon messages, allowed mid-fight); other players show up when the game lets us see their cast.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

local DEFAULTS = {
    channel = "auto",                          -- auto / say / yell / party / raid / self
    message = "Interrupted %t's %s!",          -- %t = their name, %s = the spell, %m = your spell, %n = count
    count = true,                              -- add " (#4)" when the message has no %n
    instanceOnly = false,                      -- announce only in dungeons and raids
    miss = "self",                             -- off / self / same
    tracker = true,                            -- party kick tracker
    tauntWhere = "off",                        -- off / a channel above: says when you taunt
    tauntMessage = "Taunting %t!",             -- %t = their name, %m = your spell
}

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.interrupt = CysUIDB.interrupt or {}
    local db = CysUIDB.interrupt
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    return db
end

local CHANNELS = { "auto", "say", "yell", "party", "raid", "self" }
local CHANNEL_LABEL = {
    auto  = "Group chat (party or raid)",
    say   = "Say",
    yell  = "Yell",
    party = "Party",
    raid  = "Raid",
    self  = "Only show it to me",
}
local MISS_OPTS = {
    { "off",  "Don't mention them" },
    { "self", "Only show them to me" },
    { "same", "Same place as interrupts" },
}

-- Forever names are "First Last" (or "First-Last" in some events): match on the first name only
local function ShortName(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    return name:match("^([^%- ]+)") or name
end

local function PlainName(unit)
    local ok, name = pcall(UnitName, unit)
    if ok and type(name) == "string" and not Secret(name) then return name end
    return nil
end

local function SpellName(id)
    if id == nil or Secret(id) or type(id) ~= "number" then return nil end
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and type(n) == "string" and not Secret(n) then return n end
    return nil
end

--------------------------------------------------------------------------------
-- The line
--------------------------------------------------------------------------------
-- Template -> string.format pattern + the values in order. Values may be secret (only shown to you then).
-- v, or the default when v is nil (a hidden value is kept: never test it with 'or')
local function Pick(v, default)
    if Secret(v) then return v end
    if v == nil then return default end
    return v
end

local function Build(db, template, target, spell, mine, n)
    local out = template
    if not Secret(spell) and spell == nil then -- the game kept the enemy's spell to itself: leave it out of the line
        out = out:gsub("%%t's %%s", "%%t"):gsub("%%s", "their cast")
    end
    if db.count and n and not out:find("%%n") then out = out .. " (#%n)" end
    local args = {}
    local fmt = out:gsub("%%%%", "\1"):gsub("%%([tsmn])", function(c)
        if c == "t" then args[#args + 1] = Pick(target, "the target")
        elseif c == "s" then args[#args + 1] = Pick(spell, "?")
        elseif c == "m" then args[#args + 1] = Pick(mine, "?")
        else args[#args + 1] = n and tostring(n) or "?" end
        return "\2"
    end)
    fmt = fmt:gsub("%%", "%%%%"):gsub("\1", "%%%%"):gsub("\2", "%%s")
    local ok, text = pcall(string.format, fmt, unpack(args))
    if not ok then return nil end
    local hidden = false
    for _, a in ipairs(args) do if Secret(a) then hidden = true end end
    return text, hidden
end

-- Kept for the settings example and older callers: plain values only
local function Format(db, target, spell, mine, n)
    return (Build(db, db.message or DEFAULTS.message, target, spell, mine, n))
end

local function ChatBlocked(ch)
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if f then
        local ok, locked = pcall(f)
        if ok and locked == true then return true end
    end
    if ch == "SAY" or ch == "YELL" then
        local inInst = IsInInstance()
        if not inInst then return true end
    end
    return false
end

-- Shown only to you. A line holding names the game keeps hidden still prints (the chat frame can show them).
local function ShowSelf(text)
    if not text then return end
    local ok = pcall(function() DEFAULT_CHAT_FRAME:AddMessage("|cFFFFD100[Cys's UI]|r " .. text) end)
    if not ok then pcall(CUI.Print, CUI, "Interrupted your target's cast.") end
end

local function GroupChannel(ch)
    if ch == "auto" then
        if IsInRaid and IsInRaid() then return "RAID" end
        if IsInGroup and IsInGroup() then return "PARTY" end
        return nil
    elseif ch == "party" then
        return (IsInGroup and IsInGroup()) and "PARTY" or nil
    elseif ch == "raid" then
        if IsInRaid and IsInRaid() then return "RAID" end
        return (IsInGroup and IsInGroup()) and "PARTY" or nil
    elseif ch == "say" then return "SAY"
    elseif ch == "yell" then return "YELL" end
    return nil
end

-- The game blocks addon chat at times: Say and Yell need a key press outside instances, and while it locks
-- addon chat (C_ChatInfo.InChatMessagingLockdown, mid-fight in instances) every channel is refused with a
-- "protected function" error that pcall can't catch. Hidden (secret) names can't go to chat at all.
-- In those cases the line is shown only to you.
local function Deliver(db, text, hidden, plainText, toSelf)
    local ch = (not toSelf) and GroupChannel(db.channel) or nil
    if ch and ChatBlocked(ch) then ch = nil end
    if ch and hidden then -- hidden names can't go to chat: the group gets the line without them
        if plainText then pcall(SendChatMessage, plainText, ch) else ShowSelf(text) end
        return
    end
    if ch then
        pcall(SendChatMessage, text, ch)
    else
        ShowSelf(text)
    end
end

-- The game keeps a mob's name from addons in fights, but turns %t (target) and %f (focus) in a chat line into the name
-- itself when the line is sent. If our own line comes back with the token still in it, the game doesn't do that here:
-- remembered, and not used again.
local TOKENS = { target = { "%t", "noTargetToken" }, focus = { "%f", "noFocusToken" } }
local tokenSent -- { at, token, flag } of the last line that went out with one
local function NameToken(unit)
    local t = TOKENS[unit]
    if not t or DB()[t[2]] then return nil end
    tokenSent = { at = GetTime(), token = t[1], flag = t[2] }
    return t[1]
end

local function OnOwnLine(text)
    local t = tokenSent
    if not t or GetTime() - t.at > 3 or Secret(text) or type(text) ~= "string" then return end
    if text:find(t.token, 1, true) then DB()[t.flag] = true; tokenSent = nil end
end

--------------------------------------------------------------------------------
-- Interrupt spells (every rank is matched by name) and base cooldowns for the tracker
--------------------------------------------------------------------------------
-- Kick, Pummel, Shield Bash, Earth Shock, Counterspell, Silence, Spell Lock (pet), Feral Charge (bear),
-- Hammer of Justice, Bash
local INTERRUPTS = { [1766] = 10, [6552] = 10, [72] = 12, [8042] = 6, [2139] = 24, [15487] = 45, [19244] = 24,
                     [16979] = 15, [853] = 60, [5211] = 60 }
local byName -- [spell name] = base cooldown
local function InterruptName(spellID)
    if not byName then
        byName = {}
        for id, cd in pairs(INTERRUPTS) do
            local n = SpellName(id)
            if n then byName[n] = cd end
        end
    end
    local n = SpellName(spellID)
    if n and byName[n] then return n, byName[n] end
    return nil
end

--------------------------------------------------------------------------------
-- Casting state of target / focus (WoW Forever: a hidden name still means "casting")
--------------------------------------------------------------------------------
local function CastingNow(unit)
    local ok, n = pcall(UnitCastingInfo, unit)
    if ok then
        if Secret(n) then return true, nil end
        if n ~= nil then return true, n end
    end
    if UnitChannelInfo then
        ok, n = pcall(UnitChannelInfo, unit)
        if ok then
            if Secret(n) then return true, nil end
            if n ~= nil then return true, n end
        end
    end
    return false
end

local UNITS = { "target", "focus" }
local seen = { target = {}, focus = {} } -- name / spell read while the game still showed them

local recentStop = {} -- [unit] = { at, spellID } - a cut-short cast seen just before your kick event
local function Remember(unit)
    local s = seen[unit]
    recentStop[unit] = nil -- that was somebody else's cast
    s.name = PlainName(unit)
    local _, spell = CastingNow(unit)
    s.spell = spell
end

--------------------------------------------------------------------------------
-- Counting (per dungeon / raid visit; out in the world it runs until you log out)
--------------------------------------------------------------------------------
local runCount, lastInstance = 0, nil
local function CheckInstance()
    local id
    if GetInstanceInfo then
        local ok, _, kind, _, _, _, _, _, instID = pcall(GetInstanceInfo)
        if ok and kind ~= "none" then id = instID end
    end
    if id ~= lastInstance then runCount = 0 end
    lastInstance = id
end

local function Allowed(db)
    if not db.instanceOnly then return true end
    local inInst = IsInInstance()
    return inInst and true or false
end

--------------------------------------------------------------------------------
-- Party kick tracker
--------------------------------------------------------------------------------
local PREFIX = "CysUIKick"
local kicks = {}      -- [shortName] = { spell = id, cd = s, ready = GetTime() when ready, class = "ROGUE" }
local classOf = {}    -- [shortName] = class file name
local tracker, Paint  -- frame / repaint
local lastHello, helloFrom = 0, {}

local function MyName() return ShortName(PlainName("player")) end
local function MySpell() return CUI.Kick and CUI.Kick.Spell and CUI.Kick.Spell() or nil end

local function GroupUnits()
    local units = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then
        for i = 1, n do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, math.max(n - 1, 0) do units[#units + 1] = "party" .. i end
    end
    return units
end

-- best guess at a groupmate's interrupt from their class and level, so they're listed before they've kicked
-- (players without Cys's UI never tell us). Priests (Silence) and Warlocks (Felhunter) depend on talents / pet,
-- so they only show up once they've used it. A Hello from Cys's UI or a seen cast replaces the guess.
local function GuessKick(cls, level)
    level = type(level) == "number" and not Secret(level) and level or 60
    if cls == "ROGUE" and level >= 12 then return 1766 end
    if cls == "WARRIOR" then
        if level >= 38 then return 6552 end -- Pummel
        if level >= 12 then return 72 end   -- Shield Bash
    end
    if cls == "MAGE" and level >= 24 then return 2139 end
    if cls == "SHAMAN" and level >= 4 then return 8042 end
    if cls == "PALADIN" and level >= 8 then return 853 end
    if cls == "DRUID" and level >= 14 then return 5211 end
end

local function ScanRoster()
    local present = {}
    local me = MyName()
    for _, u in ipairs(GroupUnits()) do
        local nm = ShortName(PlainName(u))
        if nm then
            present[nm] = true
            local _, cls = UnitClass(u)
            if type(cls) == "string" and not Secret(cls) then classOf[nm] = cls end
            if nm ~= me and not kicks[nm] and classOf[nm] then
                local okL, lvl = pcall(UnitLevel, u)
                local id = GuessKick(classOf[nm], okL and lvl or nil)
                if id then kicks[nm] = { spell = id, cd = INTERRUPTS[id] or 15, ready = 0, guessed = true } end
            end
        end
    end
    -- someone left: drop them (only when the roster could be read)
    if next(present) then
        for nm in pairs(kicks) do if not present[nm] then kicks[nm] = nil end end
    end
    local id = MySpell()
    if me and id and not kicks[me] then kicks[me] = { spell = id, cd = INTERRUPTS[id] or 0, ready = 0 } end
end

local function AddonChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

local function SendKick(msg)
    local ch = AddonChannel()
    if not (ch and C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, ch)
end

local function Hello(force)
    local id = MySpell()
    if not id then return end
    local now = GetTime()
    if not force and now - lastHello < 5 then return end
    lastHello = now
    SendKick("H:" .. id)
end

-- your own interrupt's real cooldown (talents), when the game shows it
local function MyCooldown(id, fallback)
    local cd
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, t = pcall(C_Spell.GetSpellCooldown, id)
        if ok and type(t) == "table" and not Secret(t.duration) and type(t.duration) == "number" and t.duration > 1.5 then
            cd = t.duration
        end
    end
    return cd or fallback
end

local function MarkUsed(name, id, cd)
    if not name then return end
    local base = cd or INTERRUPTS[id] or (select(2, InterruptName(id))) or 15
    kicks[name] = { spell = id, cd = base, ready = GetTime() + base }
    if Paint then Paint() end
end

local function OnAddonMessage(prefix, text, _, sender)
    if prefix ~= PREFIX or Secret(text) or type(text) ~= "string" then return end
    local who = ShortName(sender)
    if not who or who == MyName() then return end
    local kind, id, cd = text:match("^(%a):(%d+):?([%d%.]*)")
    id = tonumber(id)
    if not id then return end
    if kind == "U" then
        MarkUsed(who, id, tonumber(cd))
    elseif kind == "H" then
        if not kicks[who] then kicks[who] = { spell = id, cd = INTERRUPTS[id] or 15, ready = 0 } end
        kicks[who].spell = id
        kicks[who].guessed = nil
        -- answer a newcomer once so they see us too
        local now = GetTime()
        if not helloFrom[who] or now - helloFrom[who] > 30 then
            helloFrom[who] = now
            Hello(true)
        end
        if Paint then Paint() end
    end
end

local ROW_H, TRK_W = 18, 168
local function TrackerRow(i)
    local r = CreateFrame("Frame", nil, tracker)
    r:SetSize(TRK_W - 12, ROW_H)
    r:SetPoint("TOPLEFT", 6, -22 - (i - 1) * (ROW_H + 2))
    W.Texture(r, "BACKGROUND", { 0.067, 0.067, 0.067 }):SetAllPoints()
    r.bar = r:CreateTexture(nil, "BORDER")
    r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW_H - 2, ROW_H - 2)
    r.icon:SetPoint("LEFT", 1, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = W.Text(r, 11, T.text)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
    r.time = W.Text(r, 11, T.text, "RIGHT")
    r.time:SetPoint("RIGHT", -5, 0)
    tracker.rows[i] = r
    return r
end

local function BuildTracker()
    local f = CreateFrame("Frame", "CysUIKickTracker", UIParent)
    tracker = f
    f.rows = {}
    f:SetSize(TRK_W, 40)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetPoint("CENTER", UIParent, "CENTER", -250, 60)
    f:Hide()
    W.Texture(f, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")
    local title = W.Text(f, 11, T.accent)
    title:SetPoint("TOPLEFT", 7, -6)
    title:SetText("KICKS")
    if CUI.RegisterMovable then
        CUI:RegisterMovable(f, "kicks", "Party Kicks", { point = "CENTER", x = -250, y = 60 })
    end
    local acc = 0
    f:SetScript("OnUpdate", function(_, e)
        acc = acc + e
        if acc >= 0.2 then acc = 0; Paint() end
    end)
end

Paint = function()
    if not tracker then return end
    local db = DB()
    local inGroup = IsInGroup and IsInGroup()
    local list = {}
    for name, k in pairs(kicks) do list[#list + 1] = { name = name, k = k } end
    -- needs a group, and someone besides you (or you alone when nobody else is known yet: shows it works)
    if not (db.tracker and inGroup and #list > 0) then tracker:Hide() return end
    table.sort(list, function(a, b) return a.name < b.name end)
    local now = GetTime()
    for i, e in ipairs(list) do
        local r = tracker.rows[i] or TrackerRow(i)
        local k = e.k
        local cls = classOf[e.name]
        local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
        r.name:SetText(e.name)
        if c then r.name:SetTextColor(c.r, c.g, c.b) else r.name:SetTextColor(T.text[1], T.text[2], T.text[3]) end
        local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(k.spell)
        r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        local left = (k.ready or 0) - now
        local w = TRK_W - 12 -- fixed: frame sizes can be hidden on Forever
        if left > 0 then
            r.time:SetText(string.format("%d", math.ceil(left)))
            r.time:SetTextColor(0.6, 0.6, 0.62)
            r.bar:SetColorTexture(0.58, 0.58, 0.62, 0.25)
            r.bar:SetWidth(math.max(1, w * (1 - left / math.max(k.cd or 1, 1))))
            r.icon:SetDesaturated(true)
        else
            r.time:SetText("Ready")
            r.time:SetTextColor(0.25, 0.80, 0.35)
            r.bar:SetColorTexture(0.25, 0.80, 0.35, 0.18)
            r.bar:SetWidth(w)
            r.icon:SetDesaturated(false)
        end
        r:Show()
    end
    for i = #list + 1, #tracker.rows do tracker.rows[i]:Hide() end
    tracker:SetHeight(22 + #list * (ROW_H + 2) + 4)
    tracker:Show()
end

--------------------------------------------------------------------------------
-- Watching your own interrupts
--------------------------------------------------------------------------------
-- WoW Forever: no combat log for addons. When one of your interrupt spells goes off and, a moment before or
-- after, your target's (or focus's) cast is cut short, that was you. A kick with no cut-short cast while the
-- enemy keeps casting is a miss (immune, or too late).
local lastSent = 0
local pending       -- your kick waiting for a cut-short cast: { at, mine, casting = { target =, focus = } }

local function KickIcon()
    local id = MySpell()
    local icon = id and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return icon or "Interface\\Icons\\Ability_Kick"
end

local function Report(unit, spellID, mine)
    local db = DB()
    local now = GetTime()
    if now - lastSent < 0.5 then return end
    lastSent = now
    runCount = runCount + 1
    -- names: read now, or what we saw before the game hid them; hidden values still reach your own chat
    local who = PlainName(unit) or seen[unit].name
    if not who then
        local ok, raw = pcall(UnitName, unit)
        if ok and (Secret(raw) or raw ~= nil) then who = raw end -- may be secret: only shown to you
    end
    local spell = SpellName(spellID) or seen[unit].spell
    if spell == nil and Secret(spellID) then
        local ok, raw = pcall(C_Spell.GetSpellName, spellID)
        if ok and (Secret(raw) or raw ~= nil) then spell = raw end
    end
    -- a short line on screen, wherever you are (its own switch: /cui -> Warnings)
    if CUI.Warn then
        local named = Secret(spell) or spell ~= nil
        CUI.Warn("kick", { kind = "kick", color = "green", icon = KickIcon(), hold = 2.5,
            text = named and "Interrupted %s" or "Interrupted", a = spell })
    end
    if not Allowed(db) then return end
    local text, hidden = Build(db, db.message or DEFAULTS.message, who, spell, mine, runCount)
    local plain
    if hidden then -- a version without the hidden parts for group chat
        local name
        if Secret(who) then name = NameToken(unit) else name = who end -- the game fills in the name
        local cast
        if not Secret(spell) then cast = spell end
        plain = Build(db, db.message or DEFAULTS.message, name, cast, mine, runCount)
    end
    Deliver(db, text, hidden, plain)
    -- the group's line can't hold a hidden spell: you still get the full one (when chat is blocked, Deliver showed it)
    local ch = GroupChannel(db.channel)
    if hidden and Secret(spell) and ch and not ChatBlocked(ch) then ShowSelf(text) end
end

local function ReportMiss(unit, mine)
    local db = DB()
    if CUI.Warn then
        CUI.Warn("kick", { kind = "kick", color = "yellow", icon = KickIcon(), hold = 3, text = (mine or "Kick") .. " missed, still casting" })
    end
    if db.miss == "off" or not Allowed(db) then return end
    local who = PlainName(unit) or seen[unit].name
    local text = string.format("%s missed%s!", mine or "Interrupt", who and (" on " .. who) or "")
    Deliver(db, text, false, nil, db.miss ~= "same")
end

local function OnMyCast(unitTag, spellID)
    local name, base = InterruptName(spellID)
    if not name then return end
    local now = GetTime()
    -- tracker: you just used it
    local me = MyName()
    if me then
        local cd = unitTag == "player" and MyCooldown(spellID, base) or base
        MarkUsed(me, spellID, cd)
        SendKick(string.format("U:%d:%d", spellID, math.floor(cd + 0.5)))
    end
    -- the cut-short cast came first
    for _, unit in ipairs(UNITS) do
        local s = recentStop[unit]
        if s and now - s.at < 0.4 then
            recentStop[unit] = nil
            Report(unit, s.spellID, name)
            return
        end
    end
    local p = { at = now, mine = name, casting = {} }
    for _, unit in ipairs(UNITS) do p.casting[unit] = (CastingNow(unit)) end
    pending = p
    C_Timer.After(0.6, function()
        if pending ~= p then return end
        pending = nil
        -- still casting after your kick: it didn't land
        for _, unit in ipairs(UNITS) do
            if p.casting[unit] and CastingNow(unit) then ReportMiss(unit, name) return end
        end
    end)
end

local function OnCutShort(unit, spellID)
    local p = pending
    if p and GetTime() - p.at <= 0.6 then
        pending = nil
        Report(unit, spellID, p.mine)
        return
    end
    recentStop[unit] = { at = GetTime(), spellID = spellID }
end

-- other players' interrupts, when the game shows them (out of combat or where it isn't hidden)
local function OnGroupCast(unit, spellID)
    if unit == "player" or unit == "pet" then return end
    if not InterruptName(spellID) then return end
    local who = ShortName(PlainName(unit))
    if who then MarkUsed(who, spellID) end
end

local function EnableForever()
    local mine = CreateFrame("Frame")
    pcall(mine.RegisterUnitEvent, mine, "UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
    mine:SetScript("OnEvent", function(_, _, unitTag, _, spellID) OnMyCast(unitTag, spellID) end)

    for _, unit in ipairs(UNITS) do
        local f = CreateFrame("Frame")
        pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_INTERRUPTED", unit)
        pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_CHANNEL_STOP", unit)
        pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_START", unit)
        pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_CHANNEL_START", unit)
        f:SetScript("OnEvent", function(_, event, _, _, spellID)
            if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
                local n = SpellName(spellID)
                seen[unit].spell = n -- nil when hidden: never the name of an older cast
                local nm = PlainName(unit)
                if nm then seen[unit].name = nm end
                return
            end
            -- a channel ending on its own also fires CHANNEL_STOP: only counts right around your kick
            OnCutShort(unit, spellID)
        end)
    end

    local group = CreateFrame("Frame")
    for i = 1, 4 do pcall(group.RegisterUnitEvent, group, "UNIT_SPELLCAST_SUCCEEDED", "party" .. i) end
    group:SetScript("OnEvent", function(_, _, unit, _, spellID) OnGroupCast(unit, spellID) end)

    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE",
                         "CHAT_MSG_ADDON", "UPDATE_SHAPESHIFT_FORM", "SPELLS_CHANGED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event, a, b, c, d)
        if event == "PLAYER_TARGET_CHANGED" then
            Remember("target")
        elseif event == "PLAYER_FOCUS_CHANGED" then
            Remember("focus")
        elseif event == "CHAT_MSG_ADDON" then
            OnAddonMessage(a, b, c, d)
        else
            if event == "PLAYER_ENTERING_WORLD" then CheckInstance() end
            if event == "UPDATE_SHAPESHIFT_FORM" or event == "SPELLS_CHANGED" then
                local me = MyName()
                if me and kicks[me] and MySpell() and kicks[me].spell ~= MySpell() then kicks[me].spell = MySpell() end
            end
            if not tracker then BuildTracker() end
            ScanRoster()
            if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
                C_Timer.After(2, function() Hello() end)
            end
            Paint()
        end
    end)
end

--------------------------------------------------------------------------------
-- Taunt announcer: says when you taunt (off until you pick where, on the Interrupts page)
--------------------------------------------------------------------------------
-- Matched by name, so every rank and Forever's own spell ids count. A Paladin's taunt is Judgement with Seal of Fury
-- up: that is also a normal attack, so it only counts on a mob that isn't on you yet.
local TAUNT_IDS = { [355] = "Taunt", [694] = "Mocking Blow", [6795] = "Growl" }
local AOE_IDS = { [1161] = "Challenging Shout", [5209] = "Challenging Roar" }
local TAUNT_MSG = "Taunting %t!"
local AOE_MSG = "%m: taunting everything around me!"
local TAUNT_WHERE = { { "off", "Off" } }
for _, c in ipairs({ "auto", "party", "raid", "say", "yell", "self" }) do TAUNT_WHERE[#TAUNT_WHERE + 1] = { c, CHANNEL_LABEL[c] } end

local tauntNames
local function TauntKind(spell)
    if not tauntNames then
        tauntNames = {}
        for id, n in pairs(TAUNT_IDS) do tauntNames[n] = "one"; tauntNames[SpellName(id) or n] = "one" end
        for id, n in pairs(AOE_IDS) do tauntNames[n] = "all"; tauntNames[SpellName(id) or n] = "all" end
    end
    if spell:find("^Judge?ment") then return "judge" end
    return tauntNames[spell]
end

local lastSeal -- the seal you cast last, for when the game won't show your buffs
local function FurySeal()
    local has = CysUICompat.HasBuff("player", { "Seal of Fury" })
    if has == nil then return lastSeal == "Seal of Fury" end
    return has
end

local function OnMe()
    local ok, s = pcall(UnitThreatSituation, "player", "target")
    if not ok or Secret(s) then return true end -- can't tell: rather quiet than a line for every Judgement
    return type(s) == "number" and s >= 2
end

local toldLocked = false

local function SayTaunt(db, template, target, spell)
    local where = db.tauntWhere
    if where ~= "self" and not (IsInGroup and IsInGroup()) then return end
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    local ok, locked = pcall(f or function() end)
    local text, hidden = Build({}, template, target, spell, spell)
    local plain
    if hidden then
        -- the game keeps the mob's name from addons in fights: what we read when you targeted it, else %t, which the
        -- game itself turns into your target's name when the line is sent
        local name = seen.target.name
        if not name then name = NameToken("target") end
        plain = Build({}, template, name, spell, spell)
    end
    Deliver({ channel = where }, text, hidden, plain)
    if where ~= "self" and ok and locked == true and not toldLocked then
        toldLocked = true -- once per login
        CUI:Print("The game blocks addon chat in this fight, so only you saw that taunt line. A macro can still say it: macro window, Templates.")
    end
end

local sent = {} -- your last cast on its way: { at, target, onMe }
local function OnTauntSent(target)
    if DB().tauntWhere == "off" then return end
    sent.at, sent.target, sent.onMe = GetTime(), target, OnMe()
end

local function OnTauntCast(spellID)
    local spell = SpellName(spellID)
    if not spell then return end
    if spell:find("^Seal of ") then lastSeal = spell return end
    local db = DB()
    if db.tauntWhere == "off" then return end
    local kind = TauntKind(spell)
    if not kind then return end
    local fresh = sent.at and GetTime() - sent.at < 1.5
    if kind == "all" then SayTaunt(db, AOE_MSG, nil, spell) return end
    if kind == "judge" and not (fresh and not sent.onMe and FurySeal()) then return end
    -- who it was cast at (a mouse-over macro isn't your target), else your target
    local who = fresh and sent.target
    if not Secret(who) and (type(who) ~= "string" or who == "") then
        local ok, raw = pcall(UnitName, "target")
        who = nil
        if ok and (Secret(raw) or raw ~= nil) then who = raw end
    end
    sent.at = nil
    SayTaunt(db, db.tauntMessage or TAUNT_MSG, who, spell)
end

local function EnableTaunts()
    local f = CreateFrame("Frame")
    pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SENT", "player")
    pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
    for _, e in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_SAY", "CHAT_MSG_YELL" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", CysUICompat.Guard("Taunt announcer", function(_, event, first, a, b)
        if event:find("^CHAT_") then OnOwnLine(first)
        elseif event == "UNIT_SPELLCAST_SENT" then OnTauntSent(a) else OnTauntCast(b) end
    end))
end

local started
local function Enable()
    if started then return end
    started = true
    EnableForever()
    EnableTaunts()
end

CUI:RegisterModule({
    key = "interrupt",
    name = "Interrupt Announcer",
    addon = "CysUI",
    -- WoW Forever has no combat log for addons: it watches your own interrupt spells instead (see above)
    desc = "Says when you interrupt an enemy cast (to your party or raid, or just to you), counts them per run, and shows whose interrupt is ready in your group. Can say when you taunt too. Works for every class.",
    onEnable = Enable,
    open = function() CUI:OpenConfig("Interrupts") end,
})

-- the "What to say" box: Enter saves, Escape puts the old text back, empty = the default
local function MessageBox(page, y, width, db, key, default)
    local box = CreateFrame("EditBox", nil, page)
    box:SetSize(width, 22)
    box:SetPoint("TOPLEFT", 4, y)
    box:SetAutoFocus(false)
    box:SetMaxLetters(120)
    box:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    box:SetTextColor(1, 1, 1)
    box:SetTextInsets(8, 8, 0, 0)
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    W.Border(box, 1, T.border, "BORDER")
    box:SetText(db[key] or default)
    box:SetScript("OnEnterPressed", function(self)
        local t = strtrim(self:GetText() or "")
        if t == "" then t = default; self:SetText(t) end
        db[key] = t
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self) self:SetText(db[key] or default); self:ClearFocus() end)
    box:SetScript("OnEditFocusLost", function(self)
        local t = strtrim(self:GetText() or "")
        if t ~= "" then db[key] = t end
    end)
end

CUI:RegisterPage("Interrupts", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Interrupt announcer", width):SetPoint("TOPLEFT", 0, -4)

    local intro = W.Text(page, 12, T.text)
    intro:SetPoint("TOPLEFT", 4, -34)
    intro:SetWidth(width - 8)
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    intro:SetText("When a spell of yours interrupts an enemy cast, a line is sent to the place you choose below.")

    local chLabel = W.Text(page, 12, T.accent)
    chLabel:SetPoint("TOPLEFT", 4, -78)
    chLabel:SetText("Where to say it")
    local chOpts = {}
    for _, c in ipairs(CHANNELS) do chOpts[#chOpts + 1] = { c, CHANNEL_LABEL[c] } end
    local chBtn = W.Dropdown(page, 260, chOpts, function() return db.channel end, function(v) db.channel = v end)
    chBtn:SetPoint("TOPLEFT", 4, -98)

    local msgLabel = W.Text(page, 12, T.accent)
    msgLabel:SetPoint("TOPLEFT", 4, -138)
    msgLabel:SetText("What to say")
    MessageBox(page, -158, width - 8, db, "message", DEFAULTS.message)

    local keys = W.Text(page, 11, T.desc)
    keys:SetPoint("TOPLEFT", 4, -188)
    keys:SetWidth(width - 8)
    keys:SetJustifyV("TOP")
    keys:SetSpacing(3)
    keys:SetText("|cFFFFD100%t|r = who   |cFFFFD100%s|r = the spell you stopped   |cFFFFD100%m|r = your spell   |cFFFFD100%n|r = count   (Enter saves)")

    W.Checkbox(page, "Add the count for this dungeon or raid (#4)",
        function() return db.count end, function(on) db.count = on end):SetPoint("TOPLEFT", 4, -214)
    W.Checkbox(page, "Only announce in dungeons and raids",
        function() return db.instanceOnly end, function(on) db.instanceOnly = on end):SetPoint("TOPLEFT", 4, -246)

    local missLabel = W.Text(page, 12, T.accent)
    missLabel:SetPoint("TOPLEFT", 4, -286)
    missLabel:SetText("Missed interrupts (the cast kept going)")
    W.Dropdown(page, 260, MISS_OPTS, function() return db.miss end, function(v) db.miss = v end):SetPoint("TOPLEFT", 4, -306)

    W.Checkbox(page, "Party kick tracker: whose interrupt is ready",
        function() return db.tracker end, function(on) db.tracker = on; Paint() end):SetPoint("TOPLEFT", 4, -346)

    local test = W.Button(page, 150, 22, "Show an example")
    test:SetPoint("TOPLEFT", 4, -384)
    test:SetScript("OnClick", function()
        CUI:Print("Example: " .. (Format(db, "Defias Pillager", "Shadow Bolt", "Earth Shock", 4) or "?"))
    end)

    W.Notes(page, 4, -424, width, "", {
        "It only reports your own interrupts, not other players'.",
        "WoW Forever: it works from your target or focus. When the game hides a mob in a fight, your group still gets its name, but the spell can't be sent: the line with the spell shows only to you. When addon chat is blocked too, everything shows only to you.",
        "The count starts over each time you enter a dungeon or raid.",
        "Kick tracker: players running Cys's UI share their interrupts (also mid-fight). Others show up only when the game lets us see their cast. Move it in /cui layout.",
        "Turn the whole thing off under Modules (needs a /reload).",
    })

    -- the settings window sets the rows out by itself, in this order
    W.Header(page, "Taunt announcer", width):SetPoint("TOPLEFT", 0, -600)
    local tl = W.Text(page, 12, T.accent)
    tl:SetPoint("TOPLEFT", 4, -634)
    tl:SetText("Where to say that you taunted")
    W.Dropdown(page, 260, TAUNT_WHERE, function() return db.tauntWhere end, function(v) db.tauntWhere = v end):SetPoint("TOPLEFT", 4, -654)
    local tm = W.Text(page, 12, T.accent)
    tm:SetPoint("TOPLEFT", 4, -694)
    tm:SetText("What to say when you taunt")
    MessageBox(page, -714, width - 8, db, "tauntMessage", TAUNT_MSG)
    local tk = W.Text(page, 11, T.desc)
    tk:SetPoint("TOPLEFT", 4, -744)
    tk:SetWidth(width - 8)
    tk:SetText("|cFFFFD100%t|r = who   |cFFFFD100%m|r = your spell   (Enter saves)")
    local tt = W.Button(page, 150, 22, "Show a taunt example")
    tt:SetPoint("TOPLEFT", 4, -770)
    tt:SetScript("OnClick", function()
        CUI:Print("Example: " .. (Build({}, db.tauntMessage or TAUNT_MSG, "Defias Pillager", "Taunt", "Taunt") or "?"))
    end)
    W.Notes(page, 4, -806, width, "", {
        "Warrior: Taunt, Mocking Blow, Challenging Shout. Druid: Growl, Challenging Roar. Paladin: Judgement with Seal of Fury, on a mob that isn't on you yet.",
        "Only in a group, unless you picked Only show it to me. It says so when you cast it: a resisted taunt is announced too.",
        "In dungeon and raid fights the game can block addon chat. Then the line shows only to you. A macro can still say it: macro window, Templates (Warrior and Druid). Use the macro or this, not both.",
    })
end)
