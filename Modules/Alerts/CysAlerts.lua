--------------------------------------------------------------------------------
-- Cys's UI - Warnings
--
-- One spot and one look for everything that warns you. Two sizes:
--   big (orange)  act now: a loose mob, a taunt that failed, your co-tank died, you pulled, broken gear
--   (in and out of combat: a short red or green line)
--   small         yellow = fix it when you can, blue = your co-tank has it, green = good news, grey = a death
-- Raid warnings from your raid leader use the same look in gold. At most three lines show, the most urgent on
-- top, the rest wait. The thin line along the bottom runs down with the time left; a full line stays until the
-- problem is gone. Out of combat the same spot holds the Missing list (Modules\Buffs\CysMissingBuffs.lua).
--
-- For other files:
--   CysUI.Warn(key, spec)   show or update a warning. spec: kind (a row of KINDS), color, icon,
--                           text + a, b (a format string and what goes in it), sub + sa, sb (second line, big only),
--                           right + ra (a number at the right end), hold (seconds; nil = stays until Unwarn),
--                           sig (a plain string: the same sig again only updates the number), raw (text as it is)
--   CysUI.Unwarn(key)       take it away
-- Names and numbers can be locked by WoW Forever: they only ever go through SetFormattedText, never into math,
-- comparisons or sig.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local Secret, Plain, Flag = CysUICompat.Secret, CysUICompat.Plain, CysUICompat.Flag
local max, min, floor = math.max, math.min, math.floor

local WIDTH, GAP, MAX_LINES = 320, 5, 3
local BIG_H, SMALL_H = 50, 30
local INK, EDGE, TRACK, WHITE = { 0.043, 0.051, 0.063, 0.92 }, { 0.235, 0.259, 0.298, 0.6 }, { 0.118, 0.137, 0.169 }, { 0.95, 0.95, 0.95 }
local COLORS = {
    orange = { 1, 0.541, 0.169 }, gold = { 0.910, 0.710, 0.290 }, yellow = { 0.949, 0.769, 0.227 },
    blue = { 0.361, 0.592, 1 }, green = { 0.298, 0.788, 0.478 }, grey = { 0.541, 0.573, 0.616 },
    red = { 0.90, 0.20, 0.16 },
}
local RANK = { orange = 1, gold = 2, yellow = 3, blue = 4, green = 5, grey = 6, red = 7 }

--------------------------------------------------------------------------------
-- Settings: one row per kind of warning
--------------------------------------------------------------------------------
local SIZES = { { "big", "Big" }, { "small", "Small" }, { "off", "Off" } }
local BIG_ONLY = { { "big", "On" }, { "off", "Off" } }
local SMALL_ONLY = { { "small", "On" }, { "off", "Off" } }
local KINDS = {
    { key = "fixate",  label = "Fixated on you",          show = "big",   sound = true, opts = BIG_ONLY },
    { key = "combat",  label = "In and out of combat",    show = "small", sound = false },
    { key = "loose",   label = "Loose mob (tank)",        show = "big",   sound = true },
    { key = "taunt",   label = "Taunt failed",            show = "big",   sound = true },
    { key = "losing",  label = "Losing aggro (tank)",     show = "small", sound = false },
    { key = "cotank",  label = "Co-tank has it",          show = "small", sound = false },
    { key = "tankdied", label = "Your co-tank died",      show = "big",   sound = true },
    { key = "pulled",  label = "You pulled aggro",        show = "big",   sound = true },
    { key = "pulling", label = "Pulling aggro",           show = "small", sound = true },
    { key = "kick",    label = "Kick landed or missed",   show = "small", sound = false },
    { key = "raid",    label = "Raid warnings",           show = "big",   sound = true, opts = BIG_ONLY, group = 2 },
    { key = "shout",   label = "Battle Shout missing",    show = "small", sound = false, group = 2 },
    { key = "mana",    label = "Healer low on mana",      show = "small", sound = false, group = 2 },
    { key = "death",   label = "Deaths in a raid",        show = "some",  sound = false, group = 2,
      opts = { { "some", "Tanks and healers" }, { "all", "Everyone" }, { "off", "Off" } } },
    { key = "pvp",     label = "PvP flagged: group, you",  show = "big",   sound = true, group = 2 },
    { key = "potion",  label = "Potion ready, last potion", show = "small", sound = false, group = 2 },
    { key = "pet",     label = "Pet dead or missing",     show = "big",   sound = true, group = 2 },
    { key = "gear",    label = "Worn or broken gear",     show = "small", sound = false, group = 2, opts = SMALL_ONLY },
    { key = "talents", label = "Unspent talent points",   show = "small", sound = false, group = 2 },
    { key = "legacy",  label = "Unspent Legacy points",   show = "small", sound = false, group = 2 },
}
local KIND = {}
for _, k in ipairs(KINDS) do KIND[k.key] = k end

local DEFAULTS = { hold = 4, pullPct = 90, potionCombat = true, petResting = false, shoutWhen = "combat", shoutAsk = false,
    healerManaPct = 30, healerManaCrit = 15, healerManaInstance = true, healerManaCombat = false,
    healerManaSelf = false, zeroXP = true, zeroXPGap = 13 }

-- 0.58.61: the Alerts switches, the pull warning's and the Battle Shout alert's become rows of one table
local function Migrate(db)
    local show, snd = db.show, db.snd
    for old, kind in pairs({ talents = "talents", potion = "potion", pet = "pet", death = "death", healerMana = "mana" }) do
        if db[old] == false then show[kind] = "off" end
        db[old] = nil
    end
    if db.sound == false then snd.pet, snd.pulling, snd.pulled = false, false, false end
    if db.deathSound == true then snd.death = true end
    db.sound, db.deathSound, db.size = nil, nil, nil
    local t = CysUIDB.threat
    if type(t) == "table" then
        if t.warn == false then show.pulling, show.pulled = "off", "off" end
        if t.warnSound == false then snd.pulling, snd.pulled = false, false end
        if type(t.warnPct) == "number" then db.pullPct = t.warnPct end
        t.warn, t.warnSound, t.warnPct, t.warnTank, t.warnStyle = nil, nil, nil, nil, nil
    end
    local w = CysUIDB.warrior
    if type(w) == "table" then
        if w.shout == false then show.shout = "off" end
        if w.shoutCombatOnly then db.shoutWhen = "combat" elseif w.shoutGroupOnly then db.shoutWhen = "group"
        elseif w.shoutHideResting == false then db.shoutWhen = "always" end
        w.shout, w.shoutCombatOnly, w.shoutGroupOnly, w.shoutHideResting, w.remind = nil, nil, nil, nil, nil
    end
end

local function DB()
    CysUIDB = CysUIDB or {}
    CysUIDB.alerts = CysUIDB.alerts or {}
    local db = CysUIDB.alerts
    if not db.show then
        db.show, db.snd = {}, {}
        Migrate(db)
    end
    db.snd = db.snd or {}
    if not db.shoutV then -- it costs rage, so out of combat the line was only in the way
        db.shoutV = 1
        db.shoutWhen = "combat"
    end
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    return db
end
CUI.WarnDB = DB

local function Show(kind)
    local v, k = DB().show[kind], KIND[kind]
    if v ~= nil then return v end
    return k and k.show or "small"
end
CUI.WarnShow = Show
local function Sound(kind)
    local v, k = DB().snd[kind], KIND[kind]
    if v ~= nil then return v end
    return k and k.sound or false
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------
local holder
local rows, list, byKey, count = {}, {}, {}, 0

local function Font(fs, size) fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "") end

-- text that is too wide gets smaller down to `least`, then ends in dots. A locked text can't be measured: it goes
-- a little smaller right away.
local function FitText(fs, size, least, room)
    Font(fs, size)
    fs:SetWidth(0)
    local w = fs:GetStringWidth()
    if Secret(w) then
        Font(fs, max(least, size - 3))
    elseif w > room then
        Font(fs, max(least, floor(size * room / w)))
    end
    fs:SetWidth(room)
end

local function Put(fs, raw, fmt, a, b)
    -- (a locked value must not even be compared with nil)
    if raw or (not Secret(a) and a == nil) then fs:SetText(fmt) else fs:SetFormattedText(fmt, a, b) end
end

local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, holder)
    r:SetWidth(WIDTH)
    -- a black edge with a soft line outside it, like the unit frames
    local out = W.Texture(r, "BACKGROUND", EDGE, -3)
    out:SetPoint("TOPLEFT", -1, 1); out:SetPoint("BOTTOMRIGHT", 1, -1)
    W.Texture(r, "BACKGROUND", { 0, 0, 0, 1 }, -2):SetAllPoints()
    local ink = W.Texture(r, "BACKGROUND", INK, -1)
    ink:SetPoint("TOPLEFT", 1, -1); ink:SetPoint("BOTTOMRIGHT", -1, 1)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.title = W.Text(r, 16, WHITE, "LEFT")
    r.title:SetShadowColor(0, 0, 0, 0.9); r.title:SetShadowOffset(1, -1)
    r.sub = W.Text(r, 15, WHITE, "LEFT")
    r.sub:SetShadowColor(0, 0, 0, 0.9); r.sub:SetShadowOffset(1, -1)
    r.sub:SetWordWrap(false)
    r.right = W.Text(r, 16, WHITE, "RIGHT")
    r.right:SetShadowColor(0, 0, 0, 0.9); r.right:SetShadowOffset(1, -1)
    local track = W.Texture(r, "ARTWORK", TRACK, 1)
    track:SetPoint("BOTTOMLEFT", 1, 1); track:SetPoint("BOTTOMRIGHT", -1, 1); track:SetHeight(2)
    r.line = W.Texture(r, "ARTWORK", WHITE, 2)
    r.line:SetPoint("BOTTOMLEFT", 1, 1); r.line:SetHeight(2); r.line:SetWidth(WIDTH - 2)
    r:Hide()
    rows[i] = r
    return r
end

local function Paint(r, e)
    local c = COLORS[e.color] or WHITE
    r.icon:SetTexture(e.icon)
    r.line:SetColorTexture(c[1], c[2], c[3], 1)
    r.icon:ClearAllPoints(); r.title:ClearAllPoints(); r.sub:ClearAllPoints(); r.right:ClearAllPoints()
    if e.right then
        r.right:SetPoint("RIGHT", -10, 1)
        r.right:SetTextColor(c[1], c[2], c[3])
        Put(r.right, false, e.right, e.ra)
        r.right:Show()
    else r.right:Hide() end
    local room
    if e.big then
        r.icon:SetSize(38, 38)
        room = WIDTH - 54 - 12 - (e.right and 46 or 0)
        Put(r.title, e.raw, e.text, e.a, e.b)
        local h = BIG_H
        if e.raw then -- a raid warning: white, as long as it needs, the name in gold under it
            r.title:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
            r.title:SetWordWrap(true)
            if r.title.SetMaxLines then r.title:SetMaxLines(3) end
            Font(r.title, 17)
            r.title:SetWidth(room)
            local th = r.title:GetStringHeight()
            if Secret(th) then th = 40 end
            th = max(19, min(62, th))
            h = max(BIG_H, floor(5 + th + 19 + 8 + 0.5))
            r.title:SetPoint("TOPLEFT", 54, -5)
            r.sub:SetTextColor(c[1], c[2], c[3])
            r.sub:SetPoint("BOTTOMLEFT", 54, 7)
        else
            r.title:SetTextColor(c[1], c[2], c[3])
            r.title:SetWordWrap(false)
            if r.title.SetMaxLines then r.title:SetMaxLines(1) end
            FitText(r.title, 20, 14, room)
            r.title:SetPoint("LEFT", 54, e.sub and 10 or 1)
            r.sub:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
            r.sub:SetPoint("LEFT", 54, -10)
        end
        r.icon:SetPoint("LEFT", 5, 1)
        if e.sub then
            Put(r.sub, false, e.sub, e.sa, e.sb)
            FitText(r.sub, e.raw and 14 or 15, 12, room)
            r.sub:Show()
        else r.sub:Hide() end
        r:SetHeight(h)
        e.h = h
    else
        r.icon:SetSize(23, 23)
        r.icon:SetPoint("LEFT", 3, 1)
        room = WIDTH - 35 - 10 - (e.right and 46 or 0)
        Put(r.title, e.raw, e.text, e.a, e.b)
        r.title:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
        r.title:SetWordWrap(false)
        if r.title.SetMaxLines then r.title:SetMaxLines(1) end
        FitText(r.title, 16, 12, room)
        r.title:SetPoint("LEFT", 35, 1)
        r.sub:Hide()
        r:SetHeight(SMALL_H)
        e.h = SMALL_H
    end
end

local function Order(a, b)
    local ra, rb = RANK[a.color] or 9, RANK[b.color] or 9
    if ra ~= rb then return ra < rb end
    if a.raw and b.raw then return a.n < b.n end -- a leader's lines read top to bottom
    return a.n > b.n -- newer first
end

local function Render()
    if not holder then return end
    table.sort(list, Order)
    local y = 0
    for i = 1, MAX_LINES do
        local e, r = list[i], Row(i)
        if e then
            if r.entry ~= e or e.dirty then
                r.entry, e.dirty = e, nil
                Paint(r, e)
            end
            r:ClearAllPoints()
            r:SetPoint("TOP", holder, "TOP", 0, -y)
            r:Show()
            y = y + e.h + GAP
        else
            r.entry = nil
            r:Hide()
        end
    end
    CUI.warnBottom = y
    holder:SetScript("OnUpdate", #list > 0 and holder.Tick or nil)
    if CUI.MissingPlace then CUI.MissingPlace(y) end
end

local function Drop(key)
    local e = byKey[key]
    if not e then return false end
    byKey[key] = nil
    for i = #list, 1, -1 do if list[i] == e then table.remove(list, i) end end
    return true
end

local function Spot()
    if holder then return holder end
    holder = CreateFrame("Frame", "CysWarningsFrame", UIParent)
    holder:SetSize(WIDTH, BIG_H + 2 * (GAP + SMALL_H))
    holder:SetPoint("CENTER", UIParent, "CENTER", 0, 260)
    holder:SetFrameStrata("HIGH")
    holder.Tick = function()
        local now, gone = GetTime(), false
        for i = #list, 1, -1 do
            local e = list[i]
            if e.ends and now >= e.ends then Drop(e.key); gone = true end
        end
        if gone then Render() end
        for i = 1, MAX_LINES do
            local r = rows[i]
            local e = r and r.entry
            if e then
                local a = min(1, (now - e.born) / 0.15)
                if e.ends then
                    local left = e.ends - now
                    r.line:SetWidth(max(1, (WIDTH - 2) * min(1, left / e.hold)))
                    if left < 0.3 then a = min(a, max(0, left / 0.3)) end
                else
                    r.line:SetWidth(WIDTH - 2)
                end
                r:SetAlpha(a)
            end
        end
    end
    CUI:RegisterMovable(holder, "warnings", "Warnings", { point = "CENTER", x = 0, y = 260 })
    return holder
end
CUI.WarnSpot = Spot

local lastSound = 0
local lastShown = {} -- key -> when it last went away: something flickering on and off only sounds once
local function Play(kind, key)
    if not Sound(kind) or not PlaySound then return end
    local now = GetTime()
    if now - lastSound < 1 or now - (lastShown[key] or -99) < 4 then return end
    lastSound = now
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
end

function CUI.Warn(key, s)
    local show = s.size or Show(s.kind)
    if show == "off" then CUI.Unwarn(key) return end
    Spot()
    local e = byKey[key]
    if e and s.sig and e.sig == s.sig and not s.hold then
        -- still the same problem: only the number at the end moves
        if s.right then
            e.ra = s.ra
            for i = 1, MAX_LINES do if rows[i] and rows[i].entry == e then Put(rows[i].right, false, e.right, e.ra) end end
        end
        return
    end
    local fresh = not e
    if fresh then
        e = { key = key, born = GetTime() }
        byKey[key] = e
        list[#list + 1] = e
    end
    count = count + 1
    if fresh or s.raw then e.n = count end
    e.kind, e.color, e.icon, e.sig, e.raw = s.kind, s.color or "yellow", s.icon, s.sig, s.raw
    e.text, e.a, e.b, e.sub, e.sa, e.sb, e.right, e.ra = s.text, s.a, s.b, s.sub, s.sa, s.sb, s.right, s.ra
    e.big = show == "big" or ((show == "some" or show == "all") and s.big) or false
    e.hold = s.hold
    e.ends = s.hold and GetTime() + s.hold or nil
    e.dirty = true
    if fresh then Play(s.kind, key) end
    Render()
end

function CUI.Unwarn(key)
    if Drop(key) then
        lastShown[key] = GetTime()
        Render()
    end
end

-- older callers (and other addons of mine): a plain line
function CUI.Alert(msg, icon)
    CUI.Warn("note", { size = "small", kind = "note", color = "yellow", icon = icon or "Interface\\Icons\\INV_Misc_Bell_01", text = tostring(msg), raw = true, hold = DB().hold })
end

--------------------------------------------------------------------------------
-- Names
--------------------------------------------------------------------------------
-- a player's name for a warning: the first name when it can be read (Forever names are "First Last"), in class color.
-- Returns the piece for the format string and the value that goes in it.
local function Who(unit)
    local ok, name = pcall(UnitName, unit)
    if not ok or (not Secret(name) and name == nil) then return nil end
    if not Secret(name) then name = name:match("^([^%- ]+)") or name end
    local okC, _, class = pcall(UnitClass, unit)
    class = okC and Plain(class) or nil
    local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
    if c then return string.format("|cFF%02x%02x%02x%%s|r", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5)), name end
    return "%s", name
end
CUI.WarnWho = Who

--------------------------------------------------------------------------------
-- Fixates: a mob that picks one player and chases them. In a raid WoW Forever locks which spell it is, who it is on and
-- even whether that is you. A locked yes / no can still drive a frame's transparency, so the "on you" banner is drawn
-- for every such channel and the game itself makes it visible only for the player it is on. No code here can tell
-- which of the two happened, so the banner has its own spot above the warnings instead of a line in their list.
--   Fix.IDS       fixate spells (add new raids' here)
--   Fix.Now(unit)     "cast" / "channel", spell id, name, icon (the last three may be locked)
--   Fix.Listed(id)    true / false, nil when the id is locked
--   Fix.Target(unit)  got, name, class, me, weak (weak = only who the mob is looking at, me not known)
--------------------------------------------------------------------------------
local Fix = { IDS = {
    [1308207] = true, -- Khalith (The Barrow Deeps): Fixate
    [1308908] = true, -- Sonya Darkhallow (The Barrow Deeps): Mark of the Raven
    [1327369] = true, -- The Wild King (Hyjal Summit): Fixate
} }
CUI.Fixate = Fix

function Fix.Now(unit)
    local name, _, tex, id
    name, _, tex, _, _, _, _, _, id = UnitCastingInfo(unit)
    if Secret(name) or name ~= nil then return "cast", id, name, tex end
    if not UnitChannelInfo then return end
    name, _, tex, _, _, _, _, id = UnitChannelInfo(unit)
    if Secret(name) or name ~= nil then return "channel", id, name, tex end
end

function Fix.Listed(id)
    if Secret(id) or id == nil then return nil end
    return Fix.IDS[id] == true
end

local aimed = {} -- unit -> the target of the cast it just started: a channel right after it goes to the same player
function Fix.Target(unit)
    local ok, name
    if UnitSpellTargetName then ok, name = pcall(UnitSpellTargetName, unit) end
    if ok and (Secret(name) or name ~= nil) then
        local okC, class = pcall(UnitSpellTargetClass, unit)
        local okM, me = pcall(PlayerIsSpellTarget, unit)
        if not okC then class = nil end
        if not okM then me = nil end
        aimed[unit] = { t = GetTime(), name = name, class = class, me = me }
        return true, name, class, me, false
    end
    local a = aimed[unit]
    if a and GetTime() - a.t <= 2 then return true, a.name, a.class, a.me, false end
    ok, name = pcall(UnitName, unit .. "target")
    if ok and (Secret(name) or name ~= nil) then
        local okC, _, class = pcall(UnitClass, unit .. "target")
        if not okC then class = nil end
        return true, name, class, nil, true
    end
    return false
end

-- transparency from a yes / no the game may have locked; not known = no
function Fix.Alpha(frame, v, yes, no)
    if Secret(v) then
        if not (frame.SetAlphaFromBoolean and pcall(frame.SetAlphaFromBoolean, frame, v, yes, no)) then frame:SetAlpha(no) end
    else
        frame:SetAlpha(v and yes or no)
    end
end

-- the look of a big warning
local function DressBanner(f, solid)
    f:SetSize(WIDTH, BIG_H)
    local c = COLORS.orange
    local out = W.Texture(f, "BACKGROUND", c, -3)
    out:SetPoint("TOPLEFT", -1, 1); out:SetPoint("BOTTOMRIGHT", 1, -1)
    W.Texture(f, "BACKGROUND", { 0, 0, 0, 1 }, -2):SetAllPoints()
    local ink = W.Texture(f, "BACKGROUND", { INK[1], INK[2], INK[3], solid and 1 or INK[4] }, -1)
    ink:SetPoint("TOPLEFT", 1, -1); ink:SetPoint("BOTTOMRIGHT", -1, 1)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.icon:SetSize(38, 38)
    f.icon:SetPoint("LEFT", 5, 1)
    f.title = W.Text(f, 20, c, "LEFT")
    f.title:SetPoint("LEFT", 54, 10)
    f.title:SetWidth(WIDTH - 66)
    f.title:SetWordWrap(false)
    f.sub = W.Text(f, 15, WHITE, "LEFT")
    f.sub:SetPoint("LEFT", 54, -10)
    f.sub:SetWidth(WIDTH - 66)
    f.sub:SetWordWrap(false)
    for _, fs in ipairs({ f.title, f.sub }) do fs:SetShadowColor(0, 0, 0, 0.9); fs:SetShadowOffset(1, -1) end
end

local banners, starts = {}, 0
local function HideBanner(unit) if banners[unit] then banners[unit]:Hide() end end
local function HideBanners() for _, b in pairs(banners) do b:Hide() end end
local function Banner(unit)
    local b = banners[unit]
    if not b then
        b = CreateFrame("Frame", nil, Spot())
        DressBanner(b)
        b:SetPoint("BOTTOM", holder, "TOP", 0, GAP + 2)
        b:SetClampedToScreen(true)
        b.bar = CreateFrame("StatusBar", nil, b)
        b.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        b.bar:SetStatusBarColor(COLORS.orange[1], COLORS.orange[2], COLORS.orange[3])
        b.bar:SetPoint("BOTTOMLEFT", 1, 1); b.bar:SetPoint("BOTTOMRIGHT", -1, 1)
        b.bar:SetHeight(2)
        b:Hide()
        banners[unit] = b
    end
    return b
end

local function OnChannel(unit)
    HideBanner(unit)
    if Show("fixate") == "off" or not IsInGroup() then return end
    local okA, attack = pcall(UnitCanAttack, "player", unit)
    if not okA or (not Secret(attack) and not attack) then return end
    local kind, id, name, tex = Fix.Now(unit)
    if kind ~= "channel" then return end
    local listed = Fix.Listed(id)
    if listed == false then return end
    -- a locked spell could be anything: only a boss's channel counts then
    if listed == nil and not unit:find("^boss") and Plain(UnitLevel(unit)) ~= -1 then return end
    local got, _, _, me, weak = Fix.Target(unit)
    if not got or weak then return end
    if not Secret(me) and not me then return end
    local b = Banner(unit)
    b.icon:SetTexture(tex)
    b.title:SetFormattedText("%s on you", name)
    b.sub:SetFormattedText("%s is after you", UnitName(unit))
    local okD, dur
    if UnitChannelDuration then okD, dur = pcall(UnitChannelDuration, unit) end
    CysUICompat.RunLockedCastBar(b.bar, "channel", okD and dur or nil)
    Fix.Alpha(b, me, 1, 0)
    b:Show()
    starts = starts + 1
    local n = starts
    b.n = n
    C_Timer.After(30, function() if b.n == n then b:Hide() end end) -- in case the end never reaches us
end
OnChannel = CysUICompat.Guard("Fixate warning", OnChannel)

-- called by the nameplates and by the warnings, whichever is on
function Fix.Start()
    if Fix.started then return end
    Fix.started = true
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_CHANNEL_START",
        "UNIT_SPELLCAST_CHANNEL_STOP", "NAME_PLATE_UNIT_REMOVED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
            wipe(aimed)
            HideBanners()
            if Fix.warn then Fix.Sounds() end
            return
        end
        if type(unit) ~= "string" or not (unit:find("^nameplate%d") or unit:find("^boss%d")) then return end
        if event == "UNIT_SPELLCAST_START" then
            aimed[unit] = nil
            if IsInGroup() then Fix.Target(unit) end
        elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
            if Fix.warn then OnChannel(unit) end
        elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
            aimed[unit] = nil
            HideBanner(unit)
        else -- cast stopped early, or the plate is gone
            aimed[unit] = nil
            if event == "NAME_PLATE_UNIT_REMOVED" then HideBanner(unit) end
        end
    end)
end

-- The sound comes from the game itself, when one of the listed debuffs lands on you. BigWigs sets up the same thing for
-- its bosses, so ours stays quiet when BigWigs is on. The game takes no new ones during a boss fight: tried again after.
local sounds
function Fix.Sounds()
    local want = Fix.warn and Show("fixate") ~= "off" and Sound("fixate")
        and not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("BigWigs"))
    if not (C_UnitAuras and C_UnitAuras.AddAuraSound and C_UnitAuras.RemoveAuraSound) then return end
    if want and not sounds then
        for id in pairs(Fix.IDS) do
            local ok, handle = pcall(C_UnitAuras.AddAuraSound, 0, -- 0 = when it lands
                { spellID = id, unitToken = "player", outputChannel = "master", throttleSeconds = 2, soundFileName = "Interface\\AddOns\\CysUI\\Media\\Fixate.ogg" })
            if ok and handle ~= nil then sounds = sounds or {}; sounds[#sounds + 1] = handle end
        end
    elseif not want and sounds then
        for _, handle in ipairs(sounds) do pcall(C_UnitAuras.RemoveAuraSound, handle) end
        sounds = nil
    end
end

-- Second way in, for fixates that are only a debuff: the game shows this banner while a listed debuff is on you. It only
-- does so for debuffs it doesn't lock; for the others it draws nothing.
local debuffBox
function Fix.Debuff()
    local on = Fix.warn and Show("fixate") ~= "off"
    if debuffBox == nil and on and not InCombatLockdown() then
        debuffBox = CysUICompat.AuraContainer(Spot(), "player", { point = { "BOTTOM", holder, "TOP", 0, GAP + 2 }, groups = {} }) or false
        if debuffBox then
            local ok, f = pcall(debuffBox.AddAuraSlot, debuffBox, "fixate", "HARMFUL", { candidateFilters = { includeSpellIDs = Fix.IDS },
                initializeFrame = function(button)
                    pcall(button.SetMouseClickEnabled, button, false)
                    pcall(button.SetMouseMotionEnabled, button, false)
                    pcall(button.SetFrameLevel, button, holder:GetFrameLevel() + 20)
                    DressBanner(button, true)
                    button.title:SetText("Fixated on you")
                    button.sub:SetText("Move away from it")
                    pcall(button.SetIcon, button, button.icon)
                end })
            if ok and f then
                pcall(f.ClearAllPoints, f)
                pcall(f.SetPoint, f, "BOTTOM", holder, "TOP", 0, GAP + 2)
                pcall(debuffBox.UpdateAllAuras, debuffBox)
            end
        end
    end
    if debuffBox then pcall(debuffBox.SetEnabled, debuffBox, on and true or false); debuffBox:SetShown(on and true or false) end
end

function Fix.Refresh()
    if not Fix.warn then return end
    if Show("fixate") == "off" then HideBanners() end
    Fix.Sounds()
    Fix.Debuff()
end

function Fix.Test()
    if Show("fixate") == "off" then return end
    local b = Banner("test")
    b.icon:SetTexture("Interface\\Icons\\Ability_Hunter_SniperShot")
    b.title:SetText("Fixate on you")
    b.sub:SetText("Khalith is after you")
    b.bar:SetMinMaxValues(0, 1); b.bar:SetValue(0.7)
    b:SetAlpha(1)
    b:Show()
    C_Timer.After(7, function() b:Hide() end)
end

--------------------------------------------------------------------------------
-- What to watch
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "alerts", name = "Warnings",
    desc = "One spot for everything that warns you: loose mobs, failed taunts, pulling aggro, raid warnings, a healer low on mana, deaths, potions, your pet and unspent talents. Battle Shout, kicks and worn gear show there too. Pick Big, Small or Off for each.",
    open = function() CysUI:OpenConfig("Warnings") end,
    body = function()
local db = DB()
Spot()
Fix.warn = true
Fix.Start()
C_Timer.After(1, Fix.Refresh)

local function Ask(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v
end

local function GroupUnit(unit)
    return type(unit) == "string" and (unit:match("^party%d$") or unit:match("^raid%d+$")) and true or false
end
local function GroupUnits()
    local out = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do out[#out + 1] = "raid" .. i end
    elseif IsInGroup() then
        out[1] = "player"
        for i = 1, 4 do out[#out + 1] = "party" .. i end
    end
    return out
end

-- the role the nameplates work with: your pick there, else what they read from your group role, talents or form
local function IAmTank()
    local n = CysUIDB.nameplates
    if n and (n.threat == "tank" or n.threat == "dps") then return n.threat == "tank" end
    return CUI.Nameplates ~= nil and CUI.Nameplates.autoRole == "tank"
end

--------------------------------------------------------------------------------
-- Threat. Other players' taunts are hidden on WoW Forever, but who has a mob can still be read from each player's
-- own threat step on it (3 and 2 = has it, 1 = over the tank, 0 = nothing), so everything here goes by that.
--------------------------------------------------------------------------------
local function Status(unit, mob)
    local s = Ask(UnitThreatSituation, unit, mob)
    return type(s) == "number" and s or nil
end
local function TankOn(mob)
    local NP = CUI.Nameplates
    for _, u in ipairs(NP and NP.Tanks and NP.Tanks() or {}) do
        local s = Status(u, mob)
        if s and s >= 2 and not Ask(UnitIsDeadOrGhost, u) then return u end
    end
end
local function VictimOf(mob)
    for _, u in ipairs(GroupUnits()) do
        if not Ask(UnitIsUnit, u, "player") then
            local s = Status(u, mob)
            if s and s >= 2 then return u end
        end
    end
    local t = mob .. "target"
    if Ask(UnitExists, t) and not Ask(UnitIsUnit, t, "player") then return t end
end
local function Fighting(mob)
    return Flag(UnitExists(mob)) and Flag(UnitCanAttack("player", mob)) and not Flag(UnitIsDead(mob))
        and Ask(UnitAffectingCombat, mob) ~= false
end

local plates = {}    -- nameplate unit -> what was seen on it
local targetMob = {} -- the same for a target without a nameplate
local heldBy         -- the co-tank who had my target last, and its name: { unit, mob name }
local lostTo         -- my target was on a tank before it came to me (damage, healer)
local onMe, losingAt

local function Important(unit)
    if unit == "target" or Ask(UnitIsUnit, unit, "target") then return true end
    if Ask(UnitClassification, unit) == "worldboss" then return true end
    return Ask(UnitLevel, unit) == -1
end

local function WatchTank(unit, st, now)
    if not Fighting(unit) then wipe(st) return end
    local s = Status("player", unit)
    if s and s >= 2 then
        st.had = st.had or now
        st.lost, st.loose = nil, nil
        return
    end
    if s == nil or not st.had then return end
    if not st.lost then
        if now - st.had < 1 then st.had = nil return end -- only brushed past me
        st.lost = now
    end
    local tank = TankOn(unit)
    if tank then
        if Important(unit) then
            local f, n = Who(tank)
            if not f then f, n = "%s", "Your co-tank" end
            CUI.Warn("cotank", { kind = "cotank", color = "blue", icon = "Interface\\Icons\\Ability_Defend", hold = 3,
                text = f .. " has %s", a = n, b = UnitName(unit) })
        end
        wipe(st)
    elseif now - st.lost >= 0.6 then
        st.loose = true
    end
end

local looseList = {}
local function ShowLoose()
    wipe(looseList)
    for unit, st in pairs(plates) do if st.loose then looseList[#looseList + 1] = unit end end
    if targetMob.loose then looseList[#looseList + 1] = "target" end
    local n = #looseList
    if n == 0 then CUI.Unwarn("loose") return end
    table.sort(looseList)
    local icon = "Interface\\Icons\\Spell_Nature_Reincarnation"
    local v1 = VictimOf(looseList[1])
    local v2 = n > 1 and VictimOf(looseList[2]) or nil
    if v1 and v2 and (v1 == v2 or Ask(UnitIsUnit, v1, v2)) then v2 = nil end
    local sig = table.concat(looseList, ",") .. ":" .. tostring(v1) .. ":" .. tostring(v2)
    local f1, n1 = nil, nil
    if v1 then f1, n1 = Who(v1) end
    local f2, n2 = nil, nil
    if v2 then f2, n2 = Who(v2) end
    local sub = f1 and (f2 and "On " .. f1 .. " and " .. f2 or "On " .. f1) or "No tank has it"
    if n == 1 then
        CUI.Warn("loose", { kind = "loose", color = "orange", icon = icon, sig = sig, text = "%s is loose", a = UnitName(looseList[1]), sub = sub, sa = n1, sb = n2 })
    else
        CUI.Warn("loose", { kind = "loose", color = "orange", icon = icon, sig = sig, text = "%d mobs are loose", a = n, sub = sub, sa = n1, sb = n2 })
    end
end

local armed = true
local function WatchPull(now)
    local s = Fighting("target") and Status("player", "target") or nil
    local tank = s and TankOn("target")
    if tank then lostTo = true end
    -- it came to me while a tank had it
    if s and s >= 2 and lostTo and not tank then
        onMe = onMe or now
        if now - onMe >= 0.3 then
            CUI.Warn("pulled", { kind = "pulled", color = "orange", icon = "Interface\\Icons\\Ability_Rogue_Feint", sig = "on",
                text = "You pulled %s", a = UnitName("target"), sub = "Stop, or drop your threat" })
        end
        CUI.Unwarn("pulling")
        return
    end
    onMe = nil
    CUI.Unwarn("pulled")
    if not s or s >= 2 then CUI.Unwarn("pulling") armed = true return end
    local ok, _, _, pct = pcall(UnitDetailedThreatSituation, "player", "target")
    if not ok then pct = nil end
    local over
    if Secret(pct) or pct == nil then over = s == 1 -- a boss: the number is locked, the step isn't
    else over = pct >= db.pullPct or (not armed and pct >= db.pullPct - 10) end
    armed = not over
    if over then
        CUI.Warn("pulling", { kind = "pulling", color = "yellow", icon = "Interface\\Icons\\Ability_Rogue_Feint", sig = "on",
            text = "Pulling aggro", right = (Secret(pct) or pct ~= nil) and "%.0f%%" or nil, ra = pct })
    else
        CUI.Unwarn("pulling")
    end
end

local function ClearThreat()
    for _, st in pairs(plates) do wipe(st) end
    wipe(targetMob)
    lostTo, onMe, losingAt, heldBy, armed = nil, nil, nil, nil, true
    for _, k in ipairs({ "loose", "losing", "pulled", "pulling" }) do CUI.Unwarn(k) end
end

local fighting, wasTank = false, nil
local function Scan()
    if not fighting then return end
    if not IsInGroup() or Ask(UnitIsDeadOrGhost, "player") then ClearThreat() return end
    local now, tank = GetTime(), IAmTank()
    if tank ~= wasTank then ClearThreat(); wasTank = tank end
    if not tank then WatchPull(now) return end
    for unit, st in pairs(plates) do WatchTank(unit, st, now) end
    local hasTarget = Fighting("target")
    if hasTarget and not (C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit("target")) then
        WatchTank("target", targetMob, now)
    else
        wipe(targetMob)
    end
    ShowLoose()
    -- somebody is over me, I still have it
    if hasTarget and Status("player", "target") == 2 then
        losingAt = losingAt or now
        if now - losingAt >= 1 then
            CUI.Warn("losing", { kind = "losing", color = "yellow", icon = "Interface\\Icons\\Ability_Defend", sig = "on", text = "Losing %s", a = UnitName("target") })
        end
    else
        losingAt = nil
        CUI.Unwarn("losing")
    end
    if hasTarget then
        local t = TankOn("target")
        if t then heldBy = { t, UnitName("target") } end
    end
end
Scan = CysUICompat.Guard("Warnings", Scan)

-- my taunt: did the mob come?
local TAUNTS = {}
for _, id in ipairs({ 355, 694, 6795 }) do -- Taunt, Mocking Blow, Growl
    local n = GetSpellInfo and GetSpellInfo(id)
    if n then TAUNTS[n] = id end
end
local targetN, sentTo = 0, nil
local function OnMyCast(spellID)
    spellID = Plain(spellID)
    local name = spellID and GetSpellInfo and GetSpellInfo(spellID)
    if not (name and TAUNTS[name]) or not IsInGroup() or not Fighting("target") then return end
    local there = Ask(UnitName, "target")
    if sentTo and there and sentTo ~= there then return end -- cast at something else (mouse-over macro)
    local at = targetN
    C_Timer.After(0.8, function()
        if at ~= targetN or not Fighting("target") then return end
        local s = Status("player", "target")
        if not s or s >= 2 then return end
        local v = TankOn("target") or VictimOf("target")
        local f, n
        if v then f, n = Who(v) end
        CUI.Warn("taunt", { kind = "taunt", color = "orange", icon = (GetSpellTexture and GetSpellTexture(spellID)) or "Interface\\Icons\\Spell_Nature_Reincarnation",
            hold = 3, text = "Taunt failed", sub = f and ("%s is still on " .. f) or "%s is not on you", sa = UnitName("target"), sb = n })
    end)
end

--------------------------------------------------------------------------------
-- Raid warnings: shown here instead of the game's big text in the middle (boss emotes stay where they are)
--------------------------------------------------------------------------------
local rwN = 0
function CUI.WarnRaidSwitch()
    local f = _G.RaidWarningFrame
    if not f then return end
    local mine = Show("raid") ~= "off"
    if mine then CUI.warnTookRaid = true; pcall(f.UnregisterEvent, f, "CHAT_MSG_RAID_WARNING")
    elseif not mine and CUI.warnTookRaid then CUI.warnTookRaid = nil; pcall(f.RegisterEvent, f, "CHAT_MSG_RAID_WARNING") end
end
local function OnRaidWarning(text, sender)
    if Show("raid") == "off" or (not Secret(text) and text == nil) then return end
    if C_ChatInfo and C_ChatInfo.ReplaceIconAndGroupExpressions then
        local ok, t = pcall(C_ChatInfo.ReplaceIconAndGroupExpressions, text)
        if ok and (Secret(t) or t ~= nil) then text = t end
    end
    local sub, name = "Raid warning", nil
    local plain = Plain(sender)
    if type(plain) == "string" and plain ~= "" then
        name = plain:match("^([^%- ]+)") or plain
        sub = "%s"
        for _, u in ipairs(GroupUnits()) do
            local n = Ask(UnitName, u)
            if n and (n:match("^([^%- ]+)") or n) == name and Ask(UnitIsGroupLeader, u) then sub = "%s, raid leader" break end
        end
    end
    -- two spots, so a leader's second line doesn't wipe out the first
    rwN = (rwN + 1) % 2
    CUI.Warn("raid" .. rwN, { kind = "raid", color = "gold", icon = "Interface\\Icons\\INV_Misc_Note_01", hold = 7, text = text, raw = true, sub = sub, sa = name })
end

--------------------------------------------------------------------------------
-- Unspent talent points
--------------------------------------------------------------------------------
local function UnspentTalents()
    if UnitCharacterPoints then
        local ok, n = pcall(UnitCharacterPoints, "player")
        if ok and type(n) == "number" then return n end
    end
    if C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeCurrencyInfo then
        local okC, configID = pcall(C_ClassTalents.GetActiveConfigID)
        if not (okC and configID) then return 0 end
        local okI, info = pcall(C_Traits.GetConfigInfo, configID)
        local treeID = okI and type(info) == "table" and info.treeIDs and info.treeIDs[1]
        if not treeID then return 0 end
        local okT, cur = pcall(C_Traits.GetTreeCurrencyInfo, configID, treeID, false)
        local c = okT and type(cur) == "table" and cur[1]
        if c and type(c.quantity) == "number" then return c.quantity end
    end
    return 0
end
local function CheckTalents(leveled)
    if CUI.LevelPop and CUI.LevelPop.Tells and CUI.LevelPop.Tells(leveled) then return end -- the level-up pop-up says it
    if Show("talents") == "off" or (UnitLevel("player") or 0) < 10 then return end
    local n = UnspentTalents()
    if n > 0 then
        CUI.Warn("talents", { kind = "talents", color = "yellow", icon = "Interface\\Icons\\Ability_Marksmanship", hold = db.hold + 2,
            text = n == 1 and "1 unspent talent point" or "%d unspent talent points", a = n > 1 and n or nil })
    end
end

-- Legacy points: one currency for all three trees, read the way the game's own Legacy window does. Not there yet
-- (the system unlocks later on a new account) = no config = nothing.
local function CheckLegacy()
    if Show("legacy") == "off" or InCombatLockdown() then return end
    local L = Constants and Constants.LegacyConsts
    local tree = L and L.LEGACY_TREE_PROFESSIONS_ID
    if not (tree and C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetTreeCurrencyInfo) then return end
    local okC, config = pcall(C_Traits.GetConfigIDByTreeID, tree)
    if not (okC and config) then return end
    local okT, cur = pcall(C_Traits.GetTreeCurrencyInfo, config, tree, false)
    local c = okT and type(cur) == "table" and cur[1]
    local n = c and Plain(c.quantity)
    if type(n) == "number" and n > 0 then
        CUI.Warn("legacy", { kind = "legacy", color = "yellow", icon = "Interface\\Icons\\INV_Misc_Book_11", hold = db.hold + 2,
            text = n == 1 and "1 unspent Legacy point" or "%d unspent Legacy points", a = n > 1 and n or nil })
    end
end

--------------------------------------------------------------------------------
-- Potions: ready again (when one in your bags goes on its long cooldown, we wait for it to end), and the last one gone
--------------------------------------------------------------------------------
local ItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local ItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local potionUntil, potionItem = 0, nil

local function IsPotion(itemID)
    if not ItemInfoInstant then return false end
    local ok, _, _, _, _, _, classID, subClassID = pcall(ItemInfoInstant, itemID)
    return ok and classID == 0 and subClassID == 1
end
local function PotionReady()
    if GetTime() < potionUntil - 0.2 then return end
    potionUntil = 0
    if db.potionCombat and not InCombatLockdown() then return end
    if potionItem and ItemCount and (ItemCount(potionItem) or 0) == 0 then return end
    local icon = potionItem and ItemInfoInstant and select(5, ItemInfoInstant(potionItem))
    CUI.Warn("potion", { kind = "potion", color = "green", icon = icon or "Interface\\Icons\\INV_Potion_54", hold = 3, text = "Potion ready" })
end
local function ScanPotions()
    if Show("potion") == "off" or not (C_Container and C_Container.GetContainerNumSlots) then return end
    if potionUntil > GetTime() then return end
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and IsPotion(id) then
                local start, duration = C_Container.GetContainerItemCooldown(bag, slot)
                if type(start) == "number" and type(duration) == "number" and not Secret(start) and not Secret(duration)
                    and start > 0 and duration > 30 then
                    potionUntil, potionItem = start + duration, id
                    C_Timer.After(potionUntil - GetTime() + 0.1, PotionReady)
                    return
                end
            end
        end
    end
end
local had = {}
local function CountPotions()
    if not CUI.CountSupplies then return end
    local now = CUI.CountSupplies()
    if now.unsure then return end -- an item isn't loaded yet: the count may be too low
    if fighting and Show("potion") ~= "off" then
        for key, label in pairs({ hpot = "healing", mpot = "mana" }) do
            if (had[key] or 0) > 0 and (now[key] or 0) == 0 then
                CUI.Warn("lastpot", { kind = "potion", color = "yellow", icon = now.icon and now.icon[key] or "Interface\\Icons\\INV_Potion_54", hold = db.hold,
                    text = "Last " .. label .. " potion used" })
            end
        end
    end
    had.hpot, had.mpot = now.hpot, now.mpot
end

--------------------------------------------------------------------------------
-- Pet: Hunters and Warlocks who know how to call one
--------------------------------------------------------------------------------
local _, CLASS = UnitClass("player")
local PET_SPELL = { HUNTER = 883, WARLOCK = 688 } -- Call Pet, Summon Imp
local lastPet = 0

local function KnowsPet()
    local id = PET_SPELL[CLASS]
    if not id then return false end
    if IsPlayerSpell then local ok, v = pcall(IsPlayerSpell, id); if ok and v then return true end end
    if IsSpellKnown then local ok, v = pcall(IsSpellKnown, id); if ok and v then return true end end
    return false
end
local function CheckPet(force)
    if Show("pet") == "off" or not KnowsPet() then return end
    if UnitIsDeadOrGhost("player") or IsMounted() or (UnitOnTaxi and UnitOnTaxi("player")) then return end
    if UnitInVehicle and UnitInVehicle("player") then return end
    if not db.petResting and IsResting() and not InCombatLockdown() then return end
    if not force and GetTime() - lastPet < 60 then return end
    local text, sub
    if not UnitExists("pet") then
        text, sub = "No pet out", CLASS == "HUNTER" and "Call your pet" or "Summon a demon"
    elseif UnitIsDead("pet") then
        text, sub = "Your pet is dead", CLASS == "HUNTER" and "Revive it" or "Summon a new one"
    end
    if text then
        lastPet = GetTime()
        CUI.Warn("pet", { kind = "pet", color = "orange", hold = db.hold, text = text, sub = sub,
            icon = CLASS == "HUNTER" and "Interface\\Icons\\Ability_Hunter_BeastCall" or "Interface\\Icons\\Spell_Shadow_SummonImp" })
    end
end

--------------------------------------------------------------------------------
-- Healers: marked Healer in the group; if nobody is marked, the classes that can heal
--------------------------------------------------------------------------------
local HEAL_CLASS = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }
local REARM = 10
local manaStage = {}   -- guid -> 0 armed, 1 low shown, 2 nearly out shown
local jobs, anyRole = {}, false -- guid -> role, for everyone whose role is more than a guess by class
local function FindHealers()
    for _, u in ipairs(GroupUnits()) do if UnitExists(u) and Secret(UnitGUID(u)) then return end end -- locked mid-fight: keep what we know
    wipe(jobs)
    anyRole = false
    for _, u in ipairs(GroupUnits()) do
        if UnitExists(u) then
            local role, how = CUI.Roles.Get(u)
            local g = UnitGUID(u)
            if how ~= "class" and g and not Secret(g) then jobs[g] = role end
            if role == "HEALER" and (how == "game" or how == "hand") then anyRole = true end
        end
    end
end
CUI.Roles.OnChange(FindHealers)
local function IsHealer(unit)
    local g = UnitGUID(unit)
    local job = g and not Secret(g) and jobs[g]
    if job then return job == "HEALER" end
    if anyRole then return false end
    local _, class = UnitClass(unit)
    return class and not Secret(class) and HEAL_CLASS[class] or false
end

-- low on mana: one line per drop under the line (and one more under the critical line); it re-arms once they are
-- back 10% above the line. Another player's mana may be locked in a fight: then nothing shows for them.
local function CheckMana(unit)
    if Show("mana") == "off" or not IsInGroup() then return end
    if unit ~= "player" and not GroupUnit(unit) then return end
    if IsInRaid() and unit:match("^party") then return end
    local isMe = Flag(UnitIsUnit(unit, "player"))
    if isMe and not db.healerManaSelf then return end
    if db.healerManaInstance then
        local inInst, kind = IsInInstance()
        if not inInst or (kind ~= "party" and kind ~= "raid") then return end
    end
    if db.healerManaCombat and not InCombatLockdown() then return end
    if not UnitExists(unit) or not IsHealer(unit) then return end
    if UnitIsDeadOrGhost(unit) or not UnitIsConnected(unit) then return end
    local okT, ptype = pcall(UnitPowerType, unit)
    if not okT or Secret(ptype) then return end
    if ptype ~= 0 and CUI.Roles.Class(unit) ~= "DRUID" then return end -- (a Druid in a form still has their mana)
    local ok1, cur = pcall(UnitPower, unit, 0)
    local ok2, top = pcall(UnitPowerMax, unit, 0)
    if not (ok1 and ok2) or Secret(cur) or Secret(top) or type(cur) ~= "number" or type(top) ~= "number" or top <= 0 then return end
    local guid = UnitGUID(unit)
    if not guid or Secret(guid) then return end
    local pct = cur / top * 100
    local stage = manaStage[guid] or 0
    local low, crit = db.healerManaPct, db.healerManaCrit
    if pct >= low + REARM then manaStage[guid] = 0 return end
    local f, name = Who(unit)
    if not f then return end
    local spec = { kind = "mana", color = "yellow", icon = "Interface\\Icons\\INV_Potion_76", hold = db.hold, a = name, right = "%d%%", ra = floor(pct) }
    if crit > 0 and crit < low and pct < crit and stage < 2 then
        manaStage[guid] = 2
        spec.text = f .. " is nearly out of mana"
        CUI.Warn("mana" .. unit, spec)
    elseif pct < low and stage < 1 then
        manaStage[guid] = 1
        spec.text = f .. " is low on mana"
        CUI.Warn("mana" .. unit, spec)
    end
end

--------------------------------------------------------------------------------
-- Deaths (read from the game's dead flag; if the game locks it, that player is skipped).
-- In a raid: tanks and healers, or everyone. In a party: everyone.
--------------------------------------------------------------------------------
local dead = {}
local function IsDeadNow(unit)
    local ok, v = pcall(UnitIsDead, unit)
    if not ok or Secret(v) then return nil end
    if v and UnitIsFeignDeath then
        local okF, f = pcall(UnitIsFeignDeath, unit)
        if okF and not Secret(f) and f then return false end
    end
    return v and true or false
end
local function SnapshotGroup()
    wipe(dead)
    local prefix, n = "party", 4
    if IsInRaid() then prefix, n = "raid", 40 end
    for i = 1, n do
        local unit = prefix .. i
        local guid = UnitExists(unit) and UnitGUID(unit)
        if guid and not Secret(guid) then dead[guid] = IsDeadNow(unit) end
    end
end
local function OnDeath(unit)
    local tank = CUI.Roles.Get(unit) == "TANK" or Ask(GetPartyAssignment, "MAINTANK", unit) and true or false
    local f, name = Who(unit)
    if not f then return end
    local skull = "Interface\\Icons\\Ability_Creature_Cursed_02"
    if tank and IAmTank() and Show("tankdied") ~= "off" then
        local free = heldBy and Ask(UnitIsUnit, heldBy[1], unit) and fighting and Flag(UnitExists("target"))
        CUI.Warn("tankdied", { kind = "tankdied", color = "orange", icon = skull, hold = db.hold, text = "Your co-tank died",
            sub = free and (f .. ", %s is free") or f, sa = name, sb = free and heldBy[2] })
        return
    end
    local show = Show("death")
    if show == "off" or (show == "some" and IsInRaid() and not tank and not IsHealer(unit)) then return end
    CUI.Warn("dead" .. unit, { kind = "death", size = "small", color = "grey", icon = skull, hold = db.hold, text = f .. " died", a = name })
end
local function OnHealth(unit)
    if not GroupUnit(unit) or Flag(UnitIsUnit(unit, "player")) then return end
    if IsInRaid() and unit:match("^party") then return end
    local guid = UnitGUID(unit)
    if not guid or Secret(guid) then return end
    local now = IsDeadNow(unit)
    if now == nil then return end
    if now and dead[guid] == false then OnDeath(unit) end
    dead[guid] = now
end

--------------------------------------------------------------------------------
-- PvP flags: helping a flagged player flags you too. One line when someone in the group gets flagged, one when you do,
-- and one when you target a dead flagged player (the resurrection can still be stopped). Once you are flagged yourself
-- there is nothing left to warn about; the red tags on the party and raid frames stay.
--------------------------------------------------------------------------------
local PvP = { was = {}, icon = "Interface\\Icons\\" .. (UnitFactionGroup("player") == "Horde" and "INV_BannerPVP_01" or "INV_BannerPVP_02") }
function PvP.Check()
    local GL = CUI.GroupLook
    if Show("pvp") == "off" or not GL or not GL.Flagged then return end
    if not GL.FlagsMatter() then PvP.me = nil; wipe(PvP.was) return end -- everyone is told again outside
    local me = GL.Flagged("player")
    if me ~= nil then
        if me and PvP.me == false then
            CUI.Unwarn("pvpgroup"); CUI.Unwarn("pvpres")
            CUI.Warn("pvpme", { kind = "pvp", color = "orange", icon = PvP.icon, hold = 6, text = "You are PvP flagged", sub = "Enemy players can attack you" })
        elseif not me then CUI.Unwarn("pvpme") end
        PvP.me = me
    end
    if not IsInGroup() then wipe(PvP.was) return end
    local n, who, here = 0, nil, {}
    for _, u in ipairs(GroupUnits()) do
        local guid = UnitExists(u) and UnitGUID(u)
        if guid and not Secret(guid) and not Flag(UnitIsUnit(u, "player")) then
            here[guid] = true
            local on = GL.Flagged(u)
            if on and not PvP.was[guid] then n, who = n + 1, u end
            if on ~= nil then PvP.was[guid] = on end
        end
    end
    for guid in pairs(PvP.was) do if not here[guid] then PvP.was[guid] = nil end end
    if n == 0 or PvP.me then return end
    local s = { kind = "pvp", color = "orange", icon = PvP.icon, hold = 6, sub = "Healing or resurrecting them flags you" }
    if n == 1 then
        local f, name = Who(who)
        if not f then return end
        s.text, s.a = f .. " is PvP flagged", name
    else s.text, s.a = "%d in your group are PvP flagged", n end
    CUI.Warn("pvpgroup", s)
end
function PvP.Target()
    CUI.Unwarn("pvpres")
    local GL = CUI.GroupLook
    if Show("pvp") == "off" or not GL or not GL.Flagged or not GL.FlagsMatter() or not Flag(UnitExists("target")) then return end
    if not Flag(UnitIsPlayer("target")) or not Flag(UnitIsFriend("player", "target")) or Flag(UnitIsUnit("target", "player")) then return end
    if not Flag(UnitIsDeadOrGhost("target")) or not GL.Flagged("target") or GL.Flagged("player") then return end
    local f, name = Who("target")
    if not f then return end
    CUI.Unwarn("pvpgroup")
    CUI.Warn("pvpres", { kind = "pvp", color = "orange", icon = PvP.icon, hold = 8, text = f .. " is PvP flagged", a = name, sub = "Resurrecting them flags you" })
end
do
    local pv = CreateFrame("Frame")
    pcall(pv.RegisterEvent, pv, "PLAYER_TARGET_CHANGED")
    pv:SetScript("OnEvent", function() PvP.Target() end)
    C_Timer.NewTicker(1, function() PvP.Check() end)
end

--------------------------------------------------------------------------------
-- Zeroes the XP: on WoW Forever kill XP in an instance is zero for the whole group once its highest member is 13+
-- levels over the mob. Each dungeon's mob levels are learned as you see them (nameplates, target, mouse-over;
-- bosses and critters left out), saved for the account, so a dungeon you have not been in yet shows nothing.
-- The box looks like the Group level check (Automation); close it with the X, move it in Layout mode.
--------------------------------------------------------------------------------
local T = W.T
local function ClassHex(unit)
    local _, class = UnitClass(unit)
    local cc = class and not Secret(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return cc and string.format("|cFF%02x%02x%02x", cc.r * 255, cc.g * 255, cc.b * 255) or "|cFFFFFFFF"
end
CysUIDB.dungeonMobs = CysUIDB.dungeonMobs or {}
local mobs = CysUIDB.dungeonMobs
local SKIP_TYPE = { Critter = true, ["Non-combat Pet"] = true, Totem = true, ["Wild Pet"] = true }

local function CurrentInstance()
    local name, kind, _, _, _, _, _, id = GetInstanceInfo()
    if (kind == "party" or kind == "raid") and id then return id, name end
end

local CheckZeroXP -- below
local function LearnMob(unit)
    if not unit or not UnitExists(unit) then return end
    local id, zone = CurrentInstance()
    if not id then return end
    if UnitIsPlayer(unit) or UnitPlayerControlled(unit) then return end
    local okA, attack = pcall(UnitCanAttack, "player", unit)
    if not okA or Secret(attack) or not attack then return end
    local okL, lvl = pcall(UnitLevel, unit)
    if not okL or Secret(lvl) or type(lvl) ~= "number" or lvl <= 1 then return end -- -1 = boss / skull
    local okC, cls = pcall(UnitClassification, unit)
    if okC and not Secret(cls) and (cls == "worldboss" or cls == "trivial" or cls == "minus") then return end
    local okT, ctype = pcall(UnitCreatureType, unit)
    if okT and not Secret(ctype) and ctype and SKIP_TYPE[ctype] then return end
    local m = mobs[id]
    if not m then m = { min = lvl, max = lvl }; mobs[id] = m end
    m.name = zone or m.name
    local lowered = lvl < m.min
    if lowered then m.min = lvl end
    if lvl > m.max then m.max = lvl end
    if lowered and CheckZeroXP then C_Timer.After(0.5, CheckZeroXP) end
end

local zx, zxText
local function BuildZeroXP()
    if zx then return end
    zx = CreateFrame("Frame", "CysUIZeroXP", UIParent)
    zx:SetSize(300, 60)
    zx:SetFrameStrata("MEDIUM")
    W.Texture(zx, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.92 }):SetAllPoints()
    W.Border(zx, 1, T.border, "BORDER")
    zx.title = W.Text(zx, 12, T.accent)
    zx.title:SetPoint("TOPLEFT", 10, -8)
    zxText = W.Text(zx, 12, T.text)
    zxText:SetPoint("TOPLEFT", 10, -28)
    zxText:SetJustifyV("TOP")
    zxText:SetSpacing(2)
    local x = CreateFrame("Button", nil, zx)
    x:SetSize(18, 18)
    x:SetPoint("TOPRIGHT", -4, -4)
    x.t = CysUI.W.CloseGlyph(x, { 1, 1, 1 }, true)
    x:SetScript("OnClick", function() zx:Hide(); zx.dismissed = zx.shownFor end)
    zx:Hide()
    CUI:RegisterMovable(zx, "zeroxp", "Zero XP warning", { point = "TOP", x = 0, y = -300 })
end

CheckZeroXP = function()
    local id, zone = CurrentInstance()
    local m = id and mobs[id]
    if not db.zeroXP or not m then if zx then zx:Hide() end return end
    local limit = m.min + (db.zeroXPGap or 13)
    local over, keys = {}, {}
    local units = IsInGroup() and GroupUnits() or { "player" }
    for _, u in ipairs(units) do
        if UnitExists(u) then
            local lvl = UnitLevel(u)
            local name = UnitName(u)
            if type(lvl) == "number" and not Secret(lvl) and lvl >= limit and name and not Secret(name) then
                over[#over + 1] = ClassHex(u) .. name .. "|r |cFFFF9F43(" .. lvl .. ")|r will zero out the XP here"
                keys[#keys + 1] = name .. lvl
            end
        end
    end
    if #over == 0 then if zx then zx:Hide() end return end
    BuildZeroXP()
    local key = id .. ":" .. table.concat(keys, ",")
    zx.shownFor = key
    if zx.dismissed == key then return end -- closed with the X; shows again if the group or the dungeon changes
    zx.title:SetText(string.format("No kill XP in %s (mobs from level %d)", zone or m.name or "this dungeon", m.min))
    zxText:SetText(table.concat(over, "\n"))
    zx:SetWidth(math.max(260, zx.title:GetStringWidth() + 46, zxText:GetStringWidth() + 24))
    zx:SetHeight(36 + zxText:GetStringHeight() + 8)
    zx:Show()
end
CUI.ZeroXPCheck = CheckZeroXP

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "BAG_UPDATE_COOLDOWN", "BAG_UPDATE_DELAYED", "UNIT_PET", "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED", "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "UNIT_HEALTH", "UNIT_FLAGS",
    "GROUP_ROSTER_UPDATE", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_LEVEL", "CHAT_MSG_RAID_WARNING",
    "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local casts = CreateFrame("Frame")
pcall(casts.RegisterUnitEvent, casts, "UNIT_SPELLCAST_SENT", "player")
pcall(casts.RegisterUnitEvent, casts, "UNIT_SPELLCAST_SUCCEEDED", "player")
casts:SetScript("OnEvent", function(_, event, _, a, b)
    if event == "UNIT_SPELLCAST_SENT" then a = Plain(a); sentTo = type(a) == "string" and a ~= "" and a or nil else OnMyCast(b) end
end)

local countSoon = false
local function CountSoon()
    if countSoon then return end
    countSoon = true
    C_Timer.After(0.5, function() countSoon = false; CountPotions() end)
end

local loggedIn = false
ev:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
        if ... == nil or ... == "MANA" then CheckMana(unit) end
        return
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        plates[unit] = {}
        if db.zeroXP then LearnMob(unit) end
        return
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        plates[unit] = nil
        return
    elseif event == "PLAYER_TARGET_CHANGED" then
        targetN = targetN + 1
        wipe(targetMob)
        lostTo, onMe, losingAt, heldBy, armed = nil, nil, nil, nil, true
        CUI.Unwarn("losing"); CUI.Unwarn("pulled"); CUI.Unwarn("pulling")
        if db.zeroXP then LearnMob("target") end
        return
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        if db.zeroXP then LearnMob("mouseover") end
        return
    elseif event == "UNIT_LEVEL" then
        C_Timer.After(1, CheckZeroXP)
        return
    elseif event == "CHAT_MSG_RAID_WARNING" then
        OnRaidWarning(unit, ...)
        return
    elseif event == "BAG_UPDATE_DELAYED" then
        CountSoon()
        return
    elseif event == "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" then -- a new Legacy level brings points
        local L = Constants and Constants.LegacyConsts
        if L and unit == L.LEGACY_REWARD_TRACK_FACTION_ID then C_Timer.After(3, CheckLegacy) end
        return
    end
    if event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        if unit == "pet" then if not InCombatLockdown() then C_Timer.After(1, function() CheckPet(false) end) end return end
        OnHealth(unit)
    elseif event == "PLAYER_ENTERING_WORLD" then
        fighting = Flag(UnitAffectingCombat("player"))
        ClearThreat()
        SnapshotGroup()
        FindHealers()
        wipe(manaStage)
        CUI.WarnRaidSwitch()
        if zx then zx.dismissed = nil end
        C_Timer.After(2, CheckZeroXP)
        if not loggedIn then
            loggedIn = true
            C_Timer.After(6, function() CheckTalents(false) end)
            C_Timer.After(8, CheckLegacy)
        end
        C_Timer.After(5, function() CheckPet(false) end)
        ScanPotions()
        CountSoon()
    elseif event == "PLAYER_LEVEL_UP" then
        C_Timer.After(3, function() CheckTalents(true) end)
        C_Timer.After(1, CheckZeroXP)
    elseif event == "BAG_UPDATE_COOLDOWN" then
        ScanPotions()
    elseif event == "GROUP_ROSTER_UPDATE" then
        SnapshotGroup()
        FindHealers()
        C_Timer.After(1, CheckZeroXP)
    elseif event == "PLAYER_REGEN_DISABLED" then
        fighting = true
        CUI.Warn("combat", { kind = "combat", color = "red", icon = "Interface\\Icons\\Ability_DualWield", hold = 2, text = "In combat" })
        CheckPet(true)
    elseif event == "UNIT_PET" then
        if unit == "player" and not InCombatLockdown() then C_Timer.After(3, function() CheckPet(false) end) end
    else -- dismounted, alive again, combat over
        if event == "PLAYER_REGEN_ENABLED" then
            fighting = false
            ClearThreat()
            if UnitIsDeadOrGhost("player") then CUI.Unwarn("combat")
            else CUI.Warn("combat", { kind = "combat", color = "green", icon = "Interface\\Icons\\Spell_Nature_Sleep", hold = 2, text = "Out of combat" }) end
        end
        C_Timer.After(3, function() if not InCombatLockdown() then CheckPet(false) end end)
    end
end)
C_Timer.NewTicker(0.25, Scan)

CUI.WarnLearned = function()
    local id, zone = CurrentInstance()
    local n = 0
    for _ in pairs(mobs) do n = n + 1 end
    print("|cFFE6B85C[Cys's UI]|r Dungeons learned: " .. n .. ".")
    if id then
        local m = mobs[id]
        print(m and string.format("  %s: mobs %d-%d seen, XP zeroed from level %d.", zone or "?", m.min, m.max,
            m.min + (db.zeroXPGap or 13)) or ("  " .. (zone or "This dungeon") .. ": no mobs seen yet."))
    end
end
    end,
})

--------------------------------------------------------------------------------
-- Examples: what a bad moment looks like, then the Missing list
--------------------------------------------------------------------------------
function CUI.WarnTest()
    local function One(key, s) s.hold = s.hold or 7; CUI.Warn("test" .. key, s) end
    One("1", { size = "small", kind = "shout", color = "yellow", icon = "Interface\\Icons\\Ability_Warrior_BattleShout", text = "Battle Shout missing" })
    C_Timer.After(1, function()
        One("2", { size = "big", kind = "loose", color = "orange", icon = "Interface\\Icons\\Spell_Nature_Reincarnation", text = "Core Rager is loose",
            sub = "On |cFF3FC7EB%s|r", sa = "Emberlyn" })
    end)
    C_Timer.After(2, function()
        One("3", { size = "small", kind = "cotank", color = "blue", icon = "Interface\\Icons\\Ability_Defend", text = "|cFFC69B6D%s|r has Core Rager", a = "Bulwark", hold = 4 })
    end)
    C_Timer.After(8.5, function()
        One("4", { size = "big", kind = "raid", color = "gold", icon = "Interface\\Icons\\INV_Misc_Note_01", raw = true, hold = 5,
            text = "Emberlyn is the bomb, ranged spread out now", sub = "%s, raid leader", sa = "Bulwark" })
    end)
    Fix.Test()
    if CUI.MissingTest then C_Timer.After(14, CUI.MissingTest) end
end

SLASH_CYSUIALERTS1 = "/cuialerts"
SLASH_CYSUIALERTS2 = "/cuiwarn"
SlashCmdList.CYSUIALERTS = function(msg)
    if type(msg) == "string" and strtrim(msg):lower() == "xp" then
        if CUI.WarnLearned then CUI.WarnLearned() end
        return
    end
    CUI.WarnTest()
end

--------------------------------------------------------------------------------
-- Settings page: every warning, the Missing list and gear on one page
--------------------------------------------------------------------------------
CUI:RegisterPage("Warnings", function(page)
    local T = W.T
    local db = DB()
    local width = 480
    local y = -4
    local X1, X2 = 206, 366
    local function Changed()
        if CUI.ShoutRefresh then CUI.ShoutRefresh() end
        if CUI.Durability then CUI.Durability.Update() end
        if CUI.MissingRefresh then CUI.MissingRefresh() end
        if CUI.WarnRaidSwitch then CUI.WarnRaidSwitch() end
        Fix.Refresh()
    end
    local function Head(text)
        W.Header(page, text, width):SetPoint("TOPLEFT", 0, y)
        y = y - 32
    end
    local function Rows(group)
        local a = W.Text(page, 11, T.desc); a:SetPoint("TOPLEFT", X1 + 2, y); a:SetText("Show")
        local b = W.Text(page, 11, T.desc); b:SetPoint("TOPLEFT", X2 + 2, y); b:SetText("Sound")
        y = y - 18
        for _, k in ipairs(KINDS) do
            if (k.group or 1) == group then
                local l = W.Text(page, 12, T.text)
                l:SetPoint("TOPLEFT", 4, y - 4)
                l:SetText(k.label)
                W.Dropdown(page, 150, k.opts or SIZES, function() return Show(k.key) end,
                    function(v) db.show[k.key] = v; Changed() end):SetPoint("TOPLEFT", X1, y)
                W.Dropdown(page, 100, { { true, "On" }, { false, "Off" } }, function() return Sound(k.key) end,
                    function(v) db.snd[k.key] = v; Fix.Refresh() end):SetPoint("TOPLEFT", X2, y)
                y = y - 28
            end
        end
    end
    local function Pick(label, w, opts, get, set)
        local l = W.Text(page, 12, T.text)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText(label)
        W.Dropdown(page, w, opts, get, function(v) set(v); Changed() end):SetPoint("TOPLEFT", X1, y)
        y = y - 28
    end
    local function Check(text, t, key)
        W.Checkbox(page, text, function() return t[key] end, function(v) t[key] = v; Changed() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Step(label, key, lo, hi, step, suffix)
        W.Stepper(page, label, function() return db[key] end, function(v) db[key] = v end, lo, hi, step, suffix):SetPoint("TOPLEFT", 4, y)
        y = y - 28
    end

    Head("Threat and kicks")
    Rows(1)
    Step("Pulling aggro at", "pullPct", 50, 100, 5, "%")

    y = y - 8
    Head("Group and you")
    Rows(2)
    Pick("Battle Shout line shows", 260, { { "combat", "Only in combat" }, { "world", "Anywhere but towns" },
        { "group", "Only in a group" }, { "always", "Always, towns too" } },
        function() return db.shoutWhen end, function(v) db.shoutWhen = v end)
    Check("Ask your Warrior for Battle Shout (other classes)", db, "shoutAsk")
    Pick("Gear counts as worn at", 260, { { 10, "10%" }, { 20, "20%" }, { 30, "30%" }, { 50, "50%" } },
        function() return CUI.Durability and CUI.Durability.DB().warnAt end, function(v) if CUI.Durability then CUI.Durability.DB().warnAt = v end end)
    Step("Healer low on mana at", "healerManaPct", 10, 60, 5, "%")
    Step("Nearly out of mana at (0 = off)", "healerManaCrit", 0, 40, 5, "%")
    Check("Healer mana only in dungeons and raids", db, "healerManaInstance")
    Check("Healer mana only during a fight", db, "healerManaCombat")
    Check("Healer mana for yourself too", db, "healerManaSelf")
    Check("Potion ready only during a fight", db, "potionCombat")
    Check("Pet warning in cities and inns too", db, "petResting")

    y = y - 8
    Head("Missing list")
    if CUI.MissingDB then
        local m = CUI.MissingDB()
        Pick("Between pulls in", 260, { { "instance", "Dungeons and raids" }, { "raid", "Raids" }, { "group", "Any group" }, { "off", "Off" } },
            function() return m.where end, function(v) m.where = v end)
        Pick("On a ready check", 260, { { "on", "Everywhere" }, { "off", "Off" } }, function() return m.ready end, function(v) m.ready = v end)
        Check("Fortitude", m, "fort")
        Check("Mark of the Wild", m, "motw")
        Check("Arcane Intellect", m, "int")
        Check("Divine Spirit", m, "spirit")
        Check("Flask and buff food (raids)", m, "food")
        Check("Potions and reagents running low", m, "supplies")
        Check("Worn or broken gear", m, "gear")
    end

    if CUI.ReadyCheck then
        y = y - 8
        Head("Ready Check Window")
        local rc = CUI.ReadyCheck.DB()
        Pick("Open on a ready check", 260, { { "lead", "When I lead or assist" }, { "all", "Always" }, { "off", "Off" } },
            function() return rc.who end, function(v) rc.who = v end)
        Pick("Rows", 260, { { "all", "Everyone" }, { "problems", "Only problems" } }, function() return rc.show end,
            function(v) rc.show = v; CUI.ReadyCheck.Paint() end)
        Pick("Your consumables", 260, { { "check", "On every ready check" }, { "window", "Only when the window opens" }, { "off", "Off" } },
            function() return rc.mine end, function(v) rc.mine = v; CUI.ReadyCheck.Paint() end)
        Pick("Running out", 260, { { 5, "Under 5 minutes" }, { 10, "Under 10 minutes" }, { 15, "Under 15 minutes" },
            { 20, "Under 20 minutes" }, { 30, "Under 30 minutes" } }, function() return rc.soon end,
            function(v) rc.soon = v; CUI.ReadyCheck.Paint() end)
        local open = W.Button(page, 150, 24, "Open it now")
        open:SetPoint("TOPLEFT", 4, y)
        open:SetScript("OnClick", function() if not CysUI.Home.Tool("ready") then SlashCmdList.CYSREADY() end end)
        y = y - 34
    end

    y = y - 8
    Head("Also here")
    Step("Seconds a short warning stays", "hold", 2, 10, 1, " s")
    Check("A box when someone's level zeroes the XP in a dungeon", db, "zeroXP")
    if CUI.Durability then
        W.Checkbox(page, "Hide Blizzard's armor figure (back on needs a /reload)", function() return CUI.Durability.DB().hideBlizzard end,
            function(v) CUI.Durability.DB().hideBlizzard = v; CUI.Durability.Update() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    y = y - 8
    local test = W.Button(page, 150, 24, "Show examples", true)
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", function() CUI.WarnTest() end)
    local move = W.Button(page, 210, 24, "Move it (Layout mode)")
    move:SetPoint("TOPLEFT", 164, y)
    move:SetScript("OnClick", function() CUI:ToggleLayout() end)
    y = y - 40
    local note = W.Notes(page, 4, y, width, "", {
        { "One spot", "everything shows in the same place, at most three lines, the most urgent on top. The box in Layout mode is called Warnings." },
        { "Colors", "orange = act now, yellow = fix it when you can, blue = your co-tank has it, green = good news, gold = your raid leader." },
        { "The thin line", "runs down with the time left. A full line stays until the problem is gone." },
        { "Fixated on you", "sits just above the other warnings while a boss is after you. Its sound stays off when BigWigs is on, which plays its own." },
        { "Tank or not", "goes by your group role, else by your talents or form, the same as the nameplates. You can set it under Nameplates > Threat coloring." },
        { "Loose mobs", "are mobs you had that went to someone who is not a tank. Your co-tank needs the Tank role (or main tank) in the group." },
        { "Missing list", "shows only what is missing. Flask: when you carry one and it isn't on. Potions and reagents: once you have carried a few, when they run low." },
        { "Ready Check Window", "one row per player with their buffs, flask or elixirs and food. It counts the buffs ticked under the Missing list. A grey ? is a buff the game keeps hidden. /cysready opens it any time." },
        { "Healer mana", "shows once per drop and again only after they get back 10% above the line. If WoW Forever locks other players' mana in a fight, nothing shows until it unlocks." },
        { "Boss emotes", "stay where the game puts them; only raid warnings move here." },
    })
    y = y - ((note and note.GetHeight and note:GetHeight() or 100) + 12)
    page.contentHeight = -y + 20
end, function() end)
