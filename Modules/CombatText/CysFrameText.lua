--------------------------------------------------------------------------------
-- Cys's Combat Text (WoW Forever), 1 of 3: what the parts share, and the still number
--
-- One module (key "combattext"), three files:
--   CysFrameText.lua   this file: settings, colors, reading a hit, finding a clear spot; the still number
--   CysGameText.lua    the game's own floating numbers over enemies (game settings only)
--   CysScrollText.lua  the rising numbers, the events, the module itself and its settings page
--
-- Each side (hits on you, hits on your target) has one look: rising numbers, one still number, both or off. So a
-- hit is on screen once unless you ask for both.
--
-- WoW Forever hides the combat log from addons, so this uses the per-unit hit event the game still sends
-- (UNIT_COMBAT). The amount is locked: it goes straight into the text and is never compared or added up.
--------------------------------------------------------------------------------
local CUI = CysUI
local CT = {}
CUI.CombatText = CT
local Compat = CysUICompat
local Secret = Compat.Secret

-- the colors from the 1.0 design: soft red on you, green heals, white weapon hits, warm yellow spells, grey words
CT.COLORS = {
    hurt  = { 1.00, 0.48, 0.42 },
    heal  = { 0.42, 0.90, 0.55 },
    melee = { 0.96, 0.96, 0.96 },
    spell = { 1.00, 0.88, 0.54 },
    word  = { 0.82, 0.84, 0.87 },
}

--------------------------------------------------------------------------------
-- Settings. The two looks keep their old tables (frameText, scrollText, gameText); hitText says which is used where.
--------------------------------------------------------------------------------
local FRAME = { size = 22, hold = 10, offset = 0, pos = "above" } -- hold: tenths of a second
local SCROLL = { size = 20, outSize = 22, speed = "normal", icons = true, merge = true, lines = 5, side = "inner",
    anchor = "player", outAnchor = "target", groupMode = "matched", hideBlizz = false }
local GAME = { font = true, scale = 80, spreadPct = 0, damage = false, misses = false, pets = false, dots = false, heals = false }
CT.GAME_KEYS = { "damage", "misses", "pets", "dots", "heals" }

local function Table(key, defaults)
    if type(CysUIDB[key]) ~= "table" then CysUIDB[key] = {} end
    local t = CysUIDB[key]
    for k, v in pairs(defaults) do if t[k] == nil then t[k] = v end end
    return t
end

-- what the three old modules (Game / Frame / Scrolling Combat Text) showed on this character
local function OldLook(mods)
    local ft, st, gt = CysUIDB.frameText or {}, CysUIDB.scrollText or {}, CysUIDB.gameText or {}
    local frameOn, scrollOn, gameOn = mods.frametext ~= false, mods.scrolltext == true, mods.gametext ~= false
    local function Side(still, rise, ownSpot)
        if rise and still then return (ft.dupe == "both" or ownSpot) and "both" or "rise" end
        return rise and "rise" or still and "still" or "off"
    end
    local old = {
        you = Side(frameOn and ft.player ~= false, scrollOn and st.incoming ~= false, st.anchor == "free"),
        target = Side(frameOn and ft.target ~= false, scrollOn and st.outgoing ~= false, st.outAnchor == "fixed"),
        game = gameOn and "off" or "game",
    }
    local from = scrollOn and st or ft
    old.heals, old.misses = from.heals ~= false, from.misses ~= false
    if gameOn and gt.worldOffV then
        for _, k in ipairs(CT.GAME_KEYS) do if gt[k] then old.game = "pick" end end
    end
    if scrollOn and st.hideGame then
        gt.damage = false
        if old.game == "game" then old.game = "off" end
    end
    -- "don't show in a group" left the target's hits to the still number, if that was on
    old.still = frameOn and ft.target ~= false
    old.on = frameOn or scrollOn or gameOn
    return old
end

-- runs once per character (its old module switches) and once for the shared settings
function CT.Setup()
    CysUICharDB = CysUICharDB or {}
    if type(CysUICharDB.modules) ~= "table" then CysUICharDB.modules = {} end
    local mods = CysUICharDB.modules
    local fresh = not (CysUIDB.hitText or CysUIDB.frameText or CysUIDB.scrollText or CysUIDB.gameText)
    local s = CysUIDB.hitText
    if fresh then
        s = { you = "rise", target = "rise", game = "off", heals = true, misses = true }
        CysUIDB.hitText = s
        mods.combattext = true
    else
        local old = mods.combattext == nil and OldLook(mods)
        if type(s) ~= "table" then
            old = old or OldLook(mods)
            s = { you = old.you, target = old.target, game = old.game, heals = old.heals, misses = old.misses, auto = true }
            CysUIDB.hitText = s
            local st = CysUIDB.scrollText
            if type(st) == "table" and st.groupMode == "off" and old.still then st.groupMode = "still" end
        elseif old and s.auto and mods.scrolltext == true then
            -- another character came first and had no rising numbers; this one does, so its look wins
            for _, k in ipairs({ "you", "target" }) do
                if (old[k] == "rise" or old[k] == "both") and (s[k] == "still" or s[k] == "off") then s[k] = old[k] end
            end
        end
        if mods.combattext == nil then mods.combattext = old.on and true or false end
    end

    -- the 1.0 look: bigger rising numbers, and the still number above the frame instead of over the name. Done once,
    -- and only where the old default was never changed.
    local ft, st = CysUIDB.frameText, CysUIDB.scrollText
    if not s.look then
        s.look = 1
        if type(st) == "table" then
            if st.size == 16 then st.size = 20 end
            if st.outSize == 18 then st.outSize = 22 end
        end
        local uf = CysUIDB.unitframes
        if type(ft) == "table" and ft.pos == "bar" and not (type(uf) == "table" and uf.frameLook == "old") then
            ft.pos, ft.offset = "above", 0
        end
    end
    if type(ft) == "table" and ft.pos == "auras" then ft.pos = "above" end
    if type(st) == "table" and st.outAnchor ~= "fixed" then st.outAnchor = "target" end

    CT.s, CT.ft, CT.st, CT.gt = s, Table("frameText", FRAME), Table("scrollText", SCROLL), Table("gameText", GAME)
    if not CT.gt.worldOffV then -- 4 Dec: the game's numbers over enemies start off
        for _, k in ipairs(CT.GAME_KEYS) do CT.gt[k] = false end
        CT.gt.worldOffV = 1
    end
    if type(CT.gt.backup) ~= "table" then CT.gt.backup = {} end
    return mods.combattext ~= false
end

--------------------------------------------------------------------------------
-- Reading a hit
--------------------------------------------------------------------------------
local WORDS = { MISS = "Miss", DODGE = "Dodge", PARRY = "Parry", BLOCK = "Block", RESIST = "Resist", IMMUNE = "Immune",
    ABSORB = "Absorb", DEFLECT = "Deflect", REFLECT = "Reflect", EVADE = "Evade" }
-- what the game calls each result -> the word shown (the game's own translated word when it has one)
function CT.Word(key)
    if not WORDS[key] then return nil end
    local g = _G[key]
    if type(g) == "string" and g ~= "" then return g end
    return WORDS[key]
end

-- kind ("hit", "heal", "word" or nil = nothing to show), word, crit, school
function CT.Read(action, flag, amount, school)
    if type(action) ~= "string" or Secret(action) then return nil end
    if type(flag) ~= "string" or Secret(flag) then flag = nil end
    if type(school) ~= "number" or Secret(school) then school = nil end
    local big = flag == "CRITICAL" or flag == "CRUSHING"
    if action == "WOUND" then
        local word = flag and CT.Word(flag)
        -- a hit that did nothing arrives as 0 with the reason in the flag
        if not Secret(amount) and amount == 0 then
            if word then return "word", word, false, school end
            return nil
        end
        return "hit", word, big, school
    elseif action == "HEAL" then
        return "heal", nil, big, school
    elseif action ~= "ENERGIZE" then
        local word = CT.Word(action)
        if word then return "word", word, false, school end
    end
end

-- 1284 -> "1,284"; the game does it, so it works on a locked number too
local function Number(v)
    if BreakUpLargeNumbers then
        local ok, txt = pcall(BreakUpLargeNumbers, v)
        if ok then return txt end
    end
    return v
end
CT.Number = Number

-- put a hit into a text: sign is "-", "+" or "". A partly blocked / absorbed hit gets its word after the number; when
-- all of it was, only the word is left (the game leaves a locked 0 out by itself).
function CT.Fill(fs, kind, sign, amount, word)
    if kind == "word" then return pcall(fs.SetText, fs, word) end
    local SU = C_StringUtil
    if word and Secret(amount) and SU and SU.TruncateWhenZero and SU.WrapString then
        local ok = pcall(function()
            fs:SetFormattedText("%s%s", SU.WrapString(SU.TruncateWhenZero(amount), sign, CT.s.misses and " " or ""), CT.s.misses and word or "")
        end)
        if ok then return true end
    end
    if word and CT.s.misses then return pcall(fs.SetFormattedText, fs, "%s%s %s", sign, Number(amount), word) end
    return pcall(fs.SetFormattedText, fs, "%s%s", sign, Number(amount))
end

function CT.Font(fs, size, big)
    fs:SetFont(Compat.Font(), Compat.FontSize(math.floor(size * (big and 1.35 or 1) + 0.5)), "OUTLINE")
    fs:SetShadowColor(0, 0, 0, 0.7)
    fs:SetShadowOffset(1, -1)
end

--------------------------------------------------------------------------------
-- A clear spot above a unit frame
--------------------------------------------------------------------------------
function CT.UnitFrame(unit)
    local UF = CUI.UnitFrames
    return UF and UF.frames and UF.frames[unit]
end

local function Known(v) return type(v) == "number" and not Secret(v) end
local function Rect(f)
    if f.IsForbidden and f:IsForbidden() then return nil end
    local l, r, t, b, s = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom(), f:GetEffectiveScale()
    if Known(l) and Known(r) and Known(t) and Known(b) and Known(s) then return l * s, r * s, t * s, b * s, s end
end
local function Shown(f)
    local v = f:IsVisible()
    if Secret(v) then return nil end
    return v
end

-- how high the buff icons above the target frame reach. They are drawn by the game, so in a fight their spot can be
-- locked: then room for one row is kept.
local function AuraTop(frame, top, s)
    local box, best, locked = frame.cysAuraBox, top, false
    if not (box and box.GetChildren) then return top end
    for _, k in ipairs({ box:GetChildren() }) do
        local on = Shown(k)
        if on == nil then locked = true
        elseif on then
            local _, _, t = Rect(k)
            if t then best = math.max(best, t) else locked = true end
        end
    end
    if locked and best == top then
        local size = CysUIDB.unitframes and CysUIDB.unitframes.auraSize or 24
        best = top + (size + 4) * s
    end
    return best
end

local MAX_LIFT = 110
-- How far above the frame's top edge a block of this width starts, on this side ("LEFT" / "RIGHT" edge lined up),
-- so it clears whatever sits there: trinkets, buff icons, anything placed in layout mode.
function CT.Lift(frame, align, width)
    local lift = 0
    pcall(function()
        local l, r, top, _, s = Rect(frame)
        if not l then return end
        local x1, x2
        if align == "RIGHT" then x1, x2 = r - width * s, r else x1, x2 = l, l + width * s end
        local okA, high = pcall(AuraTop, frame, top, s)
        if not okA then high = top + 28 * s end -- the icons can't be read right now: room for one row
        for _ = 1, 4 do
            local before = high
            for key, m in pairs(CUI.movers or {}) do
                local f = m.frame
                if f and f ~= frame and not m.disabled and not (m.opts and m.opts.freeMove) and not key:find("^scrolltext") and Shown(f) then
                    local fl, fr, ft, fb = Rect(f)
                    -- it starts in the space just above the frame and covers part of our width
                    if fl and fl < x2 - 1 and fr > x1 + 1 and fb >= top - 2 * s and fb <= high + 20 * s and ft > high
                        and ft - top <= MAX_LIFT * s then high = ft end
                end
            end
            if high == before then break end
        end
        lift = (high - top) / s
    end)
    return math.min(lift, MAX_LIFT)
end

-- the side of a frame the numbers line up with: toward the middle of the screen, or away from it
function CT.Align(unit)
    local inner = CT.st.side ~= "outer"
    if unit == "player" then return inner and "RIGHT" or "LEFT" end
    return inner and "LEFT" or "RIGHT"
end
-- the older frame look has the name and level above the frame
function CT.Gap(frame) return frame.cysBig and 9 or 22 end

--------------------------------------------------------------------------------
-- The still number: the last hit, which the next one replaces. Nothing moves.
--------------------------------------------------------------------------------
local Still = {}
CT.Still = Still
local FADE = 0.2
local texts = {} -- unit -> our text holder on that unit frame

local OTHER = { LEFT = "RIGHT", RIGHT = "LEFT" }

local function Place(h)
    h.text:ClearAllPoints()
    if CT.ft.pos == "bar" then
        h.text:SetPoint("CENTER", h.bar or h, "CENTER", 0, CT.ft.offset or 0)
        return
    end
    local frame, align = h:GetParent(), CT.Align(h.unit)
    if CT.s[h.unit == "player" and "you" or "target"] == "both" then align = OTHER[align] end -- the rising ones have this side
    h.text:SetPoint("BOTTOM" .. align, frame, "TOP" .. align, align == "LEFT" and 4 or -4,
        CT.Lift(frame, align, 100) + CT.Gap(frame) - 4 + (CT.ft.offset or 0))
end

local function Holder(unit)
    local h = texts[unit]
    if h then return h end
    local frame = CT.UnitFrame(unit)
    if not frame then return nil end
    h = CreateFrame("Frame", nil, frame)
    h.unit, h.left = unit, 0
    h:SetAllPoints(frame)
    h:SetFrameLevel(frame:GetFrameLevel() + 20)
    h.text = h:CreateFontString(nil, "OVERLAY")
    h.bar = frame.health
    h:Hide()
    h:SetScript("OnUpdate", function(self, elapsed)
        self.left = self.left - elapsed
        if self.left <= 0 then self:Hide()
        elseif self.left < FADE then self:SetAlpha(self.left / FADE) end
    end)
    texts[unit] = h
    return h
end
function Still.Build() Holder("player"); Holder("target") end -- up front, out of combat
function Still.Clear(unit) if texts[unit] then texts[unit]:Hide() end end

function Still.Show(unit, kind, amount, word, big, school)
    local h = Holder(unit)
    if not h then return end
    local C = CT.COLORS
    local c = kind == "word" and C.word or kind == "heal" and C.heal or unit == "player" and C.hurt
        or (school == 1 and C.melee) or C.spell
    CT.Font(h.text, CT.ft.size, big)
    h.text:SetTextColor(c[1], c[2], c[3])
    if not CT.Fill(h.text, kind, kind == "heal" and "+" or (unit == "player" and "-" or ""), amount, word) then h:Hide() return end
    if not h:IsShown() then Place(h) end -- stays put while the numbers keep coming
    h.left = CT.ft.hold / 10 + FADE
    h:SetAlpha(1)
    h:Show()
end
function Still.Moved() for _, h in pairs(texts) do Place(h) end end
