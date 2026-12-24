--------------------------------------------------------------------------------
-- Cys's UI - Character Cam
--
-- For streaming without a camera: your own character in 3D on the screen, reacting to what happens in the game.
--   Look "stand": no frame, standing on top of the chat window. Look "cam": framed from the chest up, like a webcam.
--   Moments: a boss kill, a rare drop, a killing blow on a player (told by Kill Streak), a new level, your death and
--   getting back up. Your own /cheer, /dance, /wave... are played
--   too. In between: a fighting stance in combat, now and then a small move out of it.
--
-- The model is a DressUpModel with your own unit in it, so it wears what you wear. The moves are the game's animation
-- numbers (MOVE); a race or Druid form without one gets the next in the list. OnAnimFinished ends a move, with a timer
-- behind it for clients or animations that never report an end.
-- Off until you switch it on (Modules page). /cyscam shows and hides it, /cyscam boss | drop | kill | level | death plays an example.
-- Placed in Layout mode (Character Cam); until you move it, it stands on the chat window.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "charcam", name = "Character Cam", defaultOff = true,
    desc = "For streaming without a camera: your character in 3D on the screen. It cheers for a boss kill, applauds a rare drop, flexes for a killing blow on a player, roars for a new level, falls when you die and does your /emotes.",
    open = function() CysUI:OpenConfig("Character Cam") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Compat = CysUICompat
local Plain = Compat.Plain
local floor, max, min, random = math.floor, math.max, math.min, math.random
local MEDIA = "Interface\\AddOns\\CysUI\\Media\\"

CysUIDB.charcam = CysUIDB.charcam or {}
local db = CysUIDB.charcam
local DEFAULTS = { shown = true, look = "stand", text = "always", boss = true, drop = 3, kill = true, level = true, death = true, emotes = true, stance = true, idle = true }
local VIEW = { stand = { size = 90, zoom = 0, side = 40, lift = 6, turn = 0 }, cam = { size = 100, zoom = 65, side = 0, lift = 0, turn = 0 } } -- per look
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
for look, set in pairs(VIEW) do
    db[look] = type(db[look]) == "table" and db[look] or {}
    for k, v in pairs(set) do if type(db[look][k]) ~= "number" then db[look][k] = v end end
end

-- what happened this session; a break of four hours starts a new one
CysUICharDB.charcam = CysUICharDB.charcam or {}
local me = CysUICharDB.charcam
if time() - (me.seen or 0) > 4 * 3600 then me.levels, me.bosses, me.deaths = 0, 0, 0 end
me.levels, me.bosses, me.deaths, me.seen = me.levels or 0, me.bosses or 0, me.deaths or 0, time()

local GOLD, GREY, WHITE = { 1, 0.835, 0.416 }, { 0.72, 0.77, 0.82 }, { 0.93, 0.93, 0.92 }
local STAND, DEAD = 0, 6
local MOVE = {
    boss  = { 68, 74, 82 },  -- cheer, roar, flex
    level = { 74, 68, 82 },  -- roar, cheer, flex
    drop  = { 80, 68 },      -- applaud, cheer
    kill  = { 82, 74, 68 },  -- flex, roar, cheer
    death = { 1 },
    rise  = { 7 },
}
-- /emote word = animation
local EMOTE = {
    CHEER = 68, DANCE = 69, ROAR = 74, WAVE = 67, HELLO = 67, BYE = 67, GREET = 67, LAUGH = 70, GUFFAW = 70, ROFL = 70, BOW = 66,
    SALUTE = 113, FLEX = 82, POINT = 84, CRY = 77, CHICKEN = 78, RUDE = 73, APPLAUD = 80, CLAP = 80, CONGRATULATE = 80, KISS = 76, SHY = 83,
    BEG = 79, KNEEL = 75, TALK = 60, TALKEX = 64, TALKQ = 65, YES = 185, NOD = 185, NO = 186,
}
local IDLES = { 60, 60, 64, 65, 67, 82, 185, 70 } -- mostly talking, like somebody in front of a camera
local MELEE = { WARRIOR = true, PALADIN = true, ROGUE = true, HUNTER = true, SHAMAN = true }

local f, model, name, sub, tally, words, card, ring
local playing            -- { anim, till, id }: the move that runs now
local dead = false
local fresh = false      -- the model has to be read again (gear, form) once the move is over
local moment             -- { head, sub, color, till }: what the words say instead of your name
local moveN = 0

-- Standing, the box it is drawn in is ROOM times as big and the camera that much further back: the same size on screen, with
-- room around it for a raised staff and the glow of a weapon (they were cut off in a straight line).
local ROOM = 1.9
local function View() return db[db.look] or db.stand end
local function Fighting() return InCombatLockdown() or (UnitAffectingCombat and Compat.Flag(UnitAffectingCombat("player"))) end

--------------------------------------------------------------------------------
-- The model
--------------------------------------------------------------------------------
local function Has(id)
    local ok, yes = pcall(model.HasAnimation, model, id)
    return ok and yes == true
end
local function Animate(id) pcall(model.SetAnimation, model, id) end

local function Ready() -- the fighting stance that fits what you hold
    local _, class = UnitClass("player")
    local list = { 51, 25 }
    if MELEE[class] then
        local link = GetInventoryItemLink("player", 16)
        local loc = link and GetItemInfoInstant and select(4, GetItemInfoInstant(link))
        list = loc == "INVTYPE_2HWEAPON" and { 27, 26, 25 } or link and { 26, 25 } or { 25 }
    end
    for _, id in ipairs(list) do if Has(id) then return id end end
    return STAND
end

local Dress
local function Rest() -- what it does when nothing is going on
    playing = nil
    if fresh then fresh = false; Dress() return end
    Animate(dead and DEAD or (db.stance and Fighting() and Ready()) or STAND)
end

-- list = animations, the first one this model has is played; seconds = keep repeating it that long (a dance)
local function Play(list, seconds)
    if not (f and f:IsShown()) then return end
    local id = list[1]
    for _, a in ipairs(list) do if Has(a) then id = a break end end
    moveN = moveN + 1
    local n = moveN
    playing = { anim = id, till = GetTime() + (seconds or 0), n = n }
    Animate(id)
    C_Timer.After((seconds or 0) + 5, function() if playing and playing.n == n then Rest() end end)
end

local function Finished()
    local p = playing
    if not p then return end
    if GetTime() < p.till then Animate(p.anim) else Rest() end
end

-- Lying down it needs more room than standing: the body falls toward you and its arms go wide, over the chat and off the
-- left of the screen. down = 0 standing .. 1 lying: the picture moves up and to the right with it, the words go above.
local down = 0
local function Shift()
    local v = View()
    local s = db.look == "stand" and v.size / 100 or 0
    local up = max(v.lift, 82 * s)
    pcall(model.SetViewTranslation, model, (db.look == "stand" and 0 or v.side) + 48 * s * down, v.lift + (up - v.lift) * down)
    if db.look == "stand" then words:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 4 + v.side, 14 + 90 * s * down) end
end
local function Slide(self, elapsed)
    local to = dead and 1 or 0
    down = to > down and min(to, down + elapsed / 0.7) or max(to, down - elapsed / 0.7)
    Shift()
    if down == to then self:SetScript("OnUpdate", nil) end
end

local function Frame() -- camera
    local v = View()
    pcall(model.SetRotation, model, math.rad(v.turn), false)
    if db.look == "stand" then
        pcall(model.SetPortraitZoom, model, 0)
        pcall(model.SetCamDistanceScale, model, ROOM * (1 - 0.55 * v.zoom / 100))
    else
        pcall(model.SetCamDistanceScale, model, 1)
        pcall(model.SetPortraitZoom, model, v.zoom / 100)
    end
    pcall(model.SetDesaturation, model, dead and 1 or 0)
    Shift()
    if down ~= (dead and 1 or 0) then f:SetScript("OnUpdate", Slide) end
end

function Dress()
    if not (f and f:IsShown()) then return end
    pcall(model.SetUnit, model, "player")
    Frame()
    if not playing then Rest() end
end

local dressSoon = false
local function DressSoon()
    if dressSoon then return end
    dressSoon = true
    C_Timer.After(0.3, function()
        dressSoon = false
        if playing then fresh = true else Dress() end
    end)
end

--------------------------------------------------------------------------------
-- The words
--------------------------------------------------------------------------------
local function Count(n, one, many) return n > 0 and (n .. " " .. (n == 1 and one or many)) or nil end
local function Words()
    if not f then return end
    local class, token = UnitClass("player")
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    local head, under, col = UnitName("player") or "", "Level " .. (Plain(UnitLevel("player")) or "?") .. " " .. (class or ""), c and { c.r, c.g, c.b } or GOLD
    if moment then head, under, col = moment.head, moment.sub, moment.color end
    name:SetText(head); name:SetTextColor(col[1], col[2], col[3])
    sub:SetText(under)
    local parts = {}
    for _, s in ipairs({ Count(me.levels, "level", "levels") or false, Count(me.bosses, "boss", "bosses") or false, Count(me.deaths, "death", "deaths") or false }) do
        if s then parts[#parts + 1] = s end
    end
    tally:SetText(#parts > 0 and "Today: " .. table.concat(parts, ", ") or "")
    tally:SetShown(db.look == "stand")
    words:SetShown(db.text == "always" or (db.text == "moments" and moment ~= nil))
end

local function Glow(c) -- the ring under its feet, or the edge of the frame
    ring:SetShown(c ~= nil and db.look == "stand")
    if c then ring:SetVertexColor(c[1], c[2], c[3], 0.9) end
    W.SetBorder(card.edges, c or T.border)
end

local sayN = 0
local function Say(head, under, color, seconds)
    sayN = sayN + 1
    local n = sayN
    moment = { head = head, sub = under or "", color = color }
    Words()
    Glow(color ~= GREY and color or nil)
    if not seconds then return end -- stays until Hush
    C_Timer.After(seconds, function() if n == sayN then moment = nil; Glow(nil); Words() end end)
end
local function Hush() sayN = sayN + 1; moment = nil; Glow(nil); Words() end

--------------------------------------------------------------------------------
-- Building and placing it
--------------------------------------------------------------------------------
-- Measured on the model in CysUI Home: of the height of a model, your character takes 71 % and its feet are 16 % up.
local BODY, FEET, WIDE = 0.713, 0.16, 0.734
local function Look()
    if not f then return end
    local v, stand = View(), db.look == "stand"
    local s = v.size / 100
    local w, h = floor((stand and 210 or 300) * s + 0.5), floor((stand and 390 or 236) * s + 0.5)
    f:SetSize(w, h)
    model:ClearAllPoints()
    words:ClearAllPoints(); name:ClearAllPoints(); sub:ClearAllPoints(); tally:ClearAllPoints()
    local font = Compat.Font()
    if stand then
        local mh = h / BODY
        model:SetSize(mh * WIDE * ROOM, mh * ROOM)
        model:SetPoint("CENTER", f, "BOTTOM", v.side, mh * (0.5 - FEET))
        ring:SetPoint("CENTER", f, "BOTTOM", v.side, 6)
        ring:SetSize(w * 1.05, w * 0.27)
        words:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 4 + v.side, 14)
        words:SetSize(260, 74)
        tally:SetPoint("BOTTOMLEFT", 0, 0); sub:SetPoint("BOTTOMLEFT", 0, 20); name:SetPoint("BOTTOMLEFT", 0, 40)
        name:SetFont(font, Compat.FontSize(27), "")
        name:SetWidth(260); sub:SetWidth(260)
        sub:SetJustifyH("LEFT")
    else
        model:SetPoint("TOPLEFT", 1, -1); model:SetPoint("BOTTOMRIGHT", -1, 1)
        words:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1); words:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
        words:SetHeight(32)
        name:SetPoint("LEFT", 10, 0); sub:SetPoint("RIGHT", -10, -1)
        name:SetFont(font, Compat.FontSize(18), "")
        name:SetWidth((w - 30) * 0.5); sub:SetWidth((w - 30) * 0.5)
        sub:SetJustifyH("RIGHT")
    end
    card:SetShown(not stand)
    words.bg:SetShown(not stand)
    Words()
    Frame()
    if CUI.movers and CUI.movers.charcam then CUI:ApplyLayout("charcam") end
end

local function Build()
    f = CreateFrame("Frame", "CysCharacterCamFrame", UIParent)
    f:SetFrameStrata("LOW")
    f:SetFrameLevel(20)
    f:SetSize(210, 390)
    f:EnableMouse(false)

    card = CreateFrame("Frame", nil, f) -- the webcam look: dark, with the light and the columns of CysUI Home
    card:SetAllPoints()
    card:SetFrameLevel(20)
    W.Texture(card, "BACKGROUND", { 0.047, 0.051, 0.078 }):SetAllPoints()
    local light = card:CreateTexture(nil, "BORDER")
    light:SetTexture(MEDIA .. "HomeGlow")
    light:SetPoint("TOPLEFT", 1, -1); light:SetPoint("BOTTOMRIGHT", -1, 1)
    local rim = CreateFrame("Frame", nil, card) -- the edge goes over the model
    rim:SetAllPoints()
    rim:SetFrameLevel(26)
    card.edges = W.Border(rim, 1, T.border, "OVERLAY")

    ring = f:CreateTexture(nil, "ARTWORK")
    ring:SetTexture(MEDIA .. "HomeRing")
    ring:SetPoint("CENTER", f, "BOTTOM", 0, 6)
    ring:Hide()

    local ok, m = pcall(CreateFrame, "DressUpModel", nil, f)
    if not ok then m = CreateFrame("PlayerModel", nil, f) end
    model = m
    model:SetFrameLevel(22)
    model:EnableMouse(false)
    if model.EnableMouseWheel then model:EnableMouseWheel(false) end
    pcall(model.SetScript, model, "OnAnimFinished", Finished)
    pcall(model.SetScript, model, "OnModelLoaded", function() Frame(); if not playing then Rest() end end)

    words = CreateFrame("Frame", nil, f)
    words:SetFrameLevel(24)
    words.bg = W.Texture(words, "BACKGROUND", { 0.03, 0.035, 0.05, 0.84 })
    words.bg:SetAllPoints()
    name = W.Text(words, 27, GOLD, "LEFT")
    sub = W.Text(words, 14, WHITE, "LEFT")
    tally = W.Text(words, 14, { 0.910, 0.710, 0.290 }, "LEFT")
    for _, fs in ipairs({ name, sub, tally }) do
        fs:SetWordWrap(false)
        fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
    end

    f:SetScript("OnShow", function() C_Timer.After(0, Dress) end)
    f:SetScript("OnHide", function() playing = nil end)
end

-- its own spot until you move it: standing on the chat window, at the left
local STRIP = 28 -- the tab strip on top of the chat text (Chat.lua: LIFT + STRIP)
local function Place()
    local chat = _G.CysUIMover_chat or _G.ChatFrame1
    local x, y = chat and chat:GetLeft(), chat and chat:GetTop()
    local ok = x and y and y < UIParent:GetHeight() * 0.6
    CUI:RegisterMovable(f, "charcam", "Character Cam", { point = "BOTTOMLEFT", x = ok and floor(x + 19.5) or 24, y = ok and floor(y + STRIP + 0.5) or 240 })
end

local function Toggle(on)
    if on == nil then on = not db.shown end
    db.shown = on
    if f then f:SetShown(on) end
end
CUI.CharacterCam = { Toggle = Toggle }

--------------------------------------------------------------------------------
-- Moments
--------------------------------------------------------------------------------
local lastBoss, lastBossAt = nil, 0
local function Boss(who, sample)
    who = Plain(who)
    who = type(who) == "string" and who or ""
    if not sample then
        if who == lastBoss and GetTime() - lastBossAt < 20 then return end -- the game reports a kill in two ways
        lastBoss, lastBossAt = who, GetTime()
        me.bosses = me.bosses + 1
    end
    if db.boss and not dead then Play(MOVE.boss, 3) end
    if db.boss then Say("Boss down!", who, GOLD, 8) else Words() end
end
local function Level(lv, sample)
    if not sample then me.levels = me.levels + 1 end
    if db.level and not dead then Play(MOVE.level, 3); Say("Level " .. lv .. "!", UnitName("player"), GOLD, 8) else Words() end
end
-- Your own loot, by its chat line ("You receive loot: [item]."): the game hides that line during a boss fight, but the loot
-- comes after it. Quality is in the link's color code (cnIQ3), else the item is asked for it.
local lootLine
local function Drop(msg, again)
    if db.drop == "off" or dead then return end
    msg = Plain(msg)
    if type(msg) ~= "string" or type(LOOT_ITEM_SELF) ~= "string" then return end
    lootLine = lootLine or LOOT_ITEM_SELF:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)")
    local link = msg:match(lootLine)
    local item = link and link:match("|h%[(.-)%]|h")
    if not item then return end
    local q = tonumber(link:match("|cnIQ(%d)"))
    if not q then
        local id = tonumber(link:match("|Hitem:(%d+)"))
        local info = C_Item and C_Item.GetItemInfo or GetItemInfo
        local ok, _, _, quality = pcall(info, id)
        q = ok and Plain(quality) or nil
        if not q then if not again then C_Timer.After(0.6, function() Drop(msg, true) end) end return end
    end
    if q < db.drop then return end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    Play(MOVE.drop, 2)
    Say(q >= 5 and "Legendary!" or q == 4 and "Epic drop!" or "Rare drop!", item, c and { c.r, c.g, c.b } or GOLD, 8)
end
-- a killing blow on an enemy player: Kill Streak finds them and calls this (streak = how many without dying)
local function KillingBlow(who, streak)
    if not db.kill or dead or not f then return end
    Play(MOVE.kill)
    Say((streak or 1) > 1 and "Kill x" .. streak .. "!" or "Killing blow!", Plain(who) or "", { 1, 0.48, 0.16 }, 6)
end
CUI.CharacterCam.Kill = KillingBlow

local function Fall(sample)
    if dead then return end
    if not sample then me.deaths = me.deaths + 1 end
    if not db.death then Words() return end
    dead = true
    Frame()
    Play(MOVE.death)
    Say((UnitName("player") or "") .. " died", "", GREY)
end
local function Rise()
    if not dead then return end
    dead = false
    Frame()
    Hush()
    Play(MOVE.rise)
end

local function Emote(token)
    token = Plain(token)
    local id = db.emotes and type(token) == "string" and EMOTE[token:upper()]
    if not id or dead then return end
    Play({ id }, id == EMOTE.DANCE and 12 or 0)
end

local function Example(what)
    if not f then return end
    if not (f and f:IsShown()) then Toggle(true) end
    if what == "boss" then Boss("Your last boss", true)
    elseif what == "kill" then KillingBlow("Nightblade", 3)
    elseif what == "drop" then
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[3]
        Play(MOVE.drop, 2)
        Say("Rare drop!", "Your new weapon", c and { c.r, c.g, c.b } or GOLD, 8)
    elseif what == "level" then Level((Plain(UnitLevel("player")) or 1) + 1, true)
    elseif what == "death" and not UnitIsDeadOrGhost("player") then
        Fall(true)
        C_Timer.After(6, function() if not UnitIsDeadOrGhost("player") then Rise() end end)
    end
end

local idleAt = GetTime() + 20
local function Idle() -- a small move now and then
    if not (db.idle and f and f:IsShown()) or playing or dead or moment or Fighting() then return end
    if GetTime() < idleAt then return end
    idleAt = GetTime() + random(18, 40)
    Play({ IDLES[random(#IDLES)] })
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a, b, _, _, e)
    me.seen = time()
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(f and 1 or 2, function() -- first time: the chat has its place by now. Later: a loading screen can lose the model
            if not f then
                Build()
                Place()
                Look()
                f:SetShown(db.shown)
            end
            if UnitIsDeadOrGhost("player") then
                if db.death and not dead then dead = true; Say((UnitName("player") or "") .. " died", "", GREY) end
            else Rise() end
            Dress()
        end)
        return
    end
    if not f then return end
    if event == "ENCOUNTER_END" then if Plain(e) == 1 then Boss(b) end
    elseif event == "BOSS_KILL" then Boss(b)
    elseif event == "CHAT_MSG_LOOT" then Drop(a)
    elseif event == "PLAYER_LEVEL_UP" then Level(Plain(a) or UnitLevel("player"))
    elseif event == "PLAYER_DEAD" then Fall()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then if not UnitIsDeadOrGhost("player") then Rise() end -- releasing makes you a ghost, not alive
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        C_Timer.After(event == "PLAYER_REGEN_ENABLED" and 0.5 or 0, function() if not playing and f:IsShown() then Rest() end end)
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then DressSoon()
    elseif event == "UNIT_MODEL_CHANGED" then
        if not Compat.Secret(a) and a == "player" then DressSoon() end
    end
end)
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ENCOUNTER_END", "BOSS_KILL", "CHAT_MSG_LOOT", "PLAYER_LEVEL_UP", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "UNIT_MODEL_CHANGED", "PLAYER_LOGOUT" }) do
    pcall(ev.RegisterEvent, ev, e)
end
if C_ChatInfo and C_ChatInfo.PerformEmote then hooksecurefunc(C_ChatInfo, "PerformEmote", function(token) if f then Emote(token) end end)
elseif DoEmote then hooksecurefunc("DoEmote", function(token) if f then Emote(token) end end) end
C_Timer.NewTicker(2, Idle)

SLASH_CYSCHARCAM1 = "/cyscam"
SlashCmdList.CYSCHARCAM = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "boss" or msg == "level" or msg == "death" or msg == "drop" or msg == "kill" then Example(msg) else Toggle() end
end

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Character Cam", function(page)
    local width = 480
    W.Header(page, "Character Cam", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local steps = {}
    local function Check(label, key, after)
        W.Checkbox(page, label, function() return db[key] end, function(v) db[key] = v; if after then after() end end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    local function Pick(label, key, opts, after)
        local l = W.Text(page, 12, T.text)
        l:SetPoint("TOPLEFT", 4, y - 4)
        l:SetText(label)
        W.Dropdown(page, 230, opts, function() return db[key] end, function(v) db[key] = v; after() end):SetPoint("TOPLEFT", 206, y)
        y = y - 28
    end
    local function Step(label, key, lo, hi, step, suffix)
        local s = W.Stepper(page, label, function() return View()[key] end, function(v) View()[key] = v; Look() end, lo, hi, step, suffix)
        s:SetPoint("TOPLEFT", 4, y)
        steps[#steps + 1] = s
        y = y - 26
    end
    W.Checkbox(page, "Show it now (also /cyscam)", function() return db.shown end, function(v) Toggle(v) end):SetPoint("TOPLEFT", 4, y)
    y = y - 28
    Pick("Look", "look", { { "stand", "Standing on the chat" }, { "cam", "Webcam frame" } }, function()
        Look(); Dress()
        for _, s in ipairs(steps) do if s.Refresh then s:Refresh() end end
    end)
    Pick("Words", "text", { { "always", "Always" }, { "moments", "Only when something happens" }, { "off", "Off" } }, Words)
    Pick("Applaud my loot", "drop", { { 3, "Rare and better" }, { 4, "Epic and better" }, { "off", "Off" } }, function() end)
    y = y - 4
    Step("Size", "size", 40, 200, 5, " %")
    Step("Zoom in", "zoom", 0, 100, 5, " %")
    Step("Left / right", "side", -200, 400, 2, " px")
    Step("Up / down", "lift", -200, 200, 2, " px")
    Step("Turn", "turn", -180, 180, 5, " deg")
    y = y - 4
    Check("Cheer for a boss kill", "boss")
    Check("Flex for a killing blow on a player", "kill")
    Check("Roar for a new level", "level")
    Check("Fall when I die", "death", function() if not db.death then Rise() end end)
    Check("Do my /emotes (cheer, dance, wave, laugh...)", "emotes")
    Check("Fighting stance in combat", "stance", function() if f and not playing then Rest() end end)
    Check("A small move now and then", "idle")
    local x = 4
    for _, b in ipairs({ { "Boss kill", "boss" }, { "Rare drop", "drop" }, { "Killing blow", "kill" }, { "Level up", "level" }, { "Death", "death" } }) do
        local btn = W.Button(page, 94, 22, b[1])
        btn:SetPoint("TOPLEFT", x, y - 8)
        btn:SetScript("OnClick", function() Example(b[2]) end)
        x = x + 100
    end
    W.Notes(page, 4, y - 48, width, "", {
        "The sliders are kept for each look.",
        "It stands on the chat window until you move it in Layout mode (Character Cam). Clicks go through it.",
        "Killing blows come from the Kill Streak module, so that one has to be on.",
        "Today counts levels, bosses and deaths. It starts over after a break of four hours.",
    })
end)

    end,
})
