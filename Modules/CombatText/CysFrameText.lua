--------------------------------------------------------------------------------
-- Cys's Frame Combat Text (WoW Forever) - one still number on the player and target frames
--
-- The last hit on you sits in the middle of your player frame's health bar, the last hit on your target in the
-- middle of the target frame's: a damage number, a heal, or Miss / Dodge / Parry / Block... Nothing floats, scrolls or pops; each
-- new one simply replaces the one before and it clears after a moment.
--
-- WoW Forever hides the combat log from addons, so this uses the per-unit hit event the game still sends
-- (UNIT_COMBAT). The amount can be locked: it goes straight into the text and is never compared or added up.
-- That event does not say who dealt the hit, so the target frame shows every hit your target takes.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "frametext", name = "Frame Combat Text",
    desc = "WoW Forever: the last hit shown as one still number in the middle of your player and target frames - damage, heals, Miss / Dodge / Parry / Block. Nothing floats or scrolls; each new one replaces the last.",
    open = function() CysUI:OpenConfig("Frame Combat Text") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T
local Secret = CysUICompat.Secret

CysUIDB.frameText = CysUIDB.frameText or {}
local db = CysUIDB.frameText
local DEFAULTS = { player = true, target = true, heals = true, misses = true, size = 22, hold = 10, offset = 0, pos = "bar", dupe = "scroll" } -- hold: tenths of a second
-- pos: "bar" = middle of the health bar, "auras" = just above the frame's top aura row (the frame top when none show)
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end

-- what the game calls each result -> the word shown (the game's own translated word when it has one)
local WORDS = { MISS = "Miss", DODGE = "Dodge", PARRY = "Parry", BLOCK = "Block", RESIST = "Resist", IMMUNE = "Immune",
    ABSORB = "Absorb", DEFLECT = "Deflect", REFLECT = "Reflect", EVADE = "Evade" }
local function Word(key)
    if not WORDS[key] then return nil end -- only the results listed above
    local g = _G[key]
    if type(g) == "string" and g ~= "" then return g end
    return WORDS[key]
end

local FADE = 0.2
local texts = {} -- unit -> our text holder on that unit frame

-- the top edge of the highest aura icon showing above the frame, or nil when none show. The target's icons are
-- drawn by the game's aura container (WoW Forever) or by our own icons (fallback); the player frame has none.
local function IconTop(icon, best)
    local ok, shown = pcall(icon.IsVisible, icon)
    if not ok or not shown then return best end
    local okT, top = pcall(icon.GetTop, icon)
    if not okT or type(top) ~= "number" or Secret(top) then return best end
    if not best or top > best then return top end
    return best
end
local function AuraTop(frame)
    local best
    local box = frame.cysAuraBox
    if box then
        local ok, kids = pcall(function() return { box:GetChildren() } end)
        if ok then for _, k in ipairs(kids) do best = IconTop(k, best) end end
    end
    if frame.auras then
        for _, pool in pairs(frame.auras) do for _, a in ipairs(pool) do best = IconTop(a, best) end end
    end
    return best
end

-- "bar": the number sits in the middle of the health bar (not the whole frame, which would pull it down by half
-- the power bar). "auras": just above the frame's top aura row, or on the frame's top edge when no auras show.
-- Either way nudged up or down by the offset setting.
local function Place(h)
    h.text:ClearAllPoints()
    local off = db.offset or 0
    if db.pos == "auras" then
        local frame = h:GetParent()
        local top, ftop = AuraTop(frame), frame:GetTop()
        local lift = (top and ftop and top > ftop) and (top - ftop) or 0
        h.text:SetPoint("BOTTOM", frame, "TOP", 0, lift + 2 + off)
    else
        h.text:SetPoint("CENTER", h.bar or h, "CENTER", 0, off)
    end
end

local function Holder(unit)
    local h = texts[unit]
    if h then return h end
    local UF = CUI.UnitFrames
    local frame = UF and UF.frames and UF.frames[unit]
    if not frame then return nil end
    h = CreateFrame("Frame", nil, frame)
    h:SetAllPoints(frame)
    h:SetFrameLevel(frame:GetFrameLevel() + 20)
    h.text = h:CreateFontString(nil, "OVERLAY")
    h.bar = frame.health
    Place(h)
    h:Hide()
    h:SetScript("OnUpdate", function(self, elapsed)
        -- above the auras: follow the rows as icons come and go while the number shows
        if db.pos == "auras" then
            self.since = (self.since or 0) + elapsed
            if self.since > 0.25 then self.since = 0; Place(self) end
        end
        self.left = self.left - elapsed
        if self.left <= 0 then
            self:Hide()
        elseif self.left < FADE then
            self:SetAlpha(self.left / FADE)
        end
    end)
    texts[unit] = h
    return h
end

-- put one line on a frame; big = a crit / crushing blow
local function Show(unit, r, g, b, big, fmt, value)
    local h = Holder(unit)
    if not h then return end
    h.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(math.floor(db.size * (big and 1.35 or 1) + 0.5)), "OUTLINE")
    h.text:SetTextColor(r, g, b)
    local ok
    if fmt then
        ok = pcall(h.text.SetFormattedText, h.text, fmt, value) -- the amount goes straight in, locked or not
    else
        ok = pcall(h.text.SetText, h.text, value)
    end
    if not ok then h:Hide() return end
    h.left = db.hold / 10 + FADE
    if db.pos == "auras" then Place(h) end
    h:SetAlpha(1)
    h:Show()
end

-- is Scrolling Combat Text already showing this frame's hits? Then the frame stays quiet: one number per hit
-- (dupe = "both" shows both). Your hits in a group only scroll when it matches them to you.
local function Covered(unit)
    if db.dupe == "both" or not CUI:IsModuleEnabled("scrolltext") then return false end
    local st = CysUIDB.scrollText
    if not st then return false end
    if unit == "player" then return st.incoming and st.anchor == "player" end
    return st.outgoing and st.outAnchor == "target" and (st.groupMode == "matched" or not IsInGroup())
end

local function OnHit(unit, action, flag, amount, school)
    if unit ~= "player" and unit ~= "target" then return end
    if not db[unit] or Covered(unit) then return end
    if type(action) ~= "string" or Secret(action) then return end
    if Secret(flag) then flag = nil end
    local big = flag == "CRITICAL" or flag == "CRUSHING"
    if action == "WOUND" then
        -- a hit that did nothing (fully absorbed, blocked or resisted) arrives as 0 with the reason in the flag
        if not Secret(amount) and amount == 0 then
            local word = flag and Word(flag)
            if word and db.misses then Show(unit, 0.9, 0.9, 0.9, false, nil, word) end
            return
        end
        if unit == "player" then
            Show(unit, 1, 0.25, 0.25, big, "%d", amount)
        elseif not Secret(school) and school == 1 then
            Show(unit, 1, 1, 1, big, "%d", amount)       -- physical
        else
            Show(unit, 1, 0.9, 0.3, big, "%d", amount)   -- spells
        end
    elseif action == "HEAL" then
        if db.heals then Show(unit, 0.3, 1, 0.3, big, "+%d", amount) end
    elseif action ~= "ENERGIZE" then
        local word = Word(action)
        if word and db.misses then Show(unit, 0.9, 0.9, 0.9, false, nil, word) end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("UNIT_COMBAT")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        Holder("player"); Holder("target") -- built up front, out of combat
        return
    end
    if event == "PLAYER_TARGET_CHANGED" then
        if texts.target then texts.target:Hide() end -- the old target's number has no place on the new one
        return
    end
    pcall(OnHit, ...)
end)

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Frame Combat Text", function(page)
    local width = 480
    W.Header(page, "Frame Combat Text", width):SetPoint("TOPLEFT", 0, -4)
    local y = -34
    local function Check(label, key)
        W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Check("On your player frame (hits on you)", "player")
    Check("On the target frame (hits on your target)", "target")
    Check("Show heals", "heals")
    Check("Show Miss, Dodge, Parry, Block and the like on the frames", "misses")
    y = y - 4
    local posLabel = W.Text(page, 12, T.accent, "LEFT")
    posLabel:SetText("Position")
    posLabel:SetPoint("TOPLEFT", 4, y - 4)
    local posBtn = W.Dropdown(page, 230, { { "bar", "On the health bar" }, { "auras", "Above the auras" } },
        function() return db.pos end,
        function(v) db.pos = v; for _, h in pairs(texts) do Place(h) end end)
    posBtn:SetPoint("TOPLEFT", 160, y)
    y = y - 32
    local dupeLabel = W.Text(page, 12, T.accent, "LEFT")
    dupeLabel:SetText("Same hit scrolling")
    dupeLabel:SetPoint("TOPLEFT", 4, y - 4)
    W.Dropdown(page, 230, { { "scroll", "Only the scrolling number" }, { "both", "Show both numbers" } },
        function() return db.dupe end, function(v) db.dupe = v end):SetPoint("TOPLEFT", 160, y)
    y = y - 32
    W.Stepper(page, "Text size", function() return db.size end, function(v) db.size = v end, 10, 48, 1):SetPoint("TOPLEFT", 4, y)
    y = y - 28
    W.Stepper(page, "Move up (+) or down (-)", function() return db.offset or 0 end,
        function(v) db.offset = v; for _, h in pairs(texts) do Place(h) end end, -20, 20, 1):SetPoint("TOPLEFT", 4, y)
    y = y - 28
    W.Stepper(page, "How long it stays (tenths of a second)", function() return db.hold end, function(v) db.hold = v end, 3, 40, 1)
        :SetPoint("TOPLEFT", 4, y)
    y = y - 36
    local test = W.Button(page, 160, 24, "Show a test number")
    test:SetPoint("TOPLEFT", 4, y)
    test:SetScript("OnClick", function()
        Show("player", 1, 0.25, 0.25, false, "%d", 123)
        Show("target", 1, 1, 1, true, "%d", 456)
    end)
    y = y - 40
    W.Notes(page, 4, y, width, "", {
        { "Position", "On the health bar puts it in the middle of the bar. Above the auras puts it over the target's top buff / debuff row (it moves as icons come and go) and on top of the player frame, whose buffs live in Player Auras instead." },
        { "Same hit scrolling", "when Scrolling Combat Text already shows the hits above that frame, the number on the frame is left out, so each hit is on screen once." },
        { "How it looks", "one number in the middle of the health bar. A new hit replaces it; nothing floats, scrolls or pops. Crits are a little bigger." },
        { "Colors", "red = damage you take, white = physical damage on your target, yellow = spell damage, green = heals." },
        { "On the target frame", "WoW Forever does not tell addons who dealt a hit, so you see every hit your target takes - yours, your pet's and other players'." },
        { "Needs", "Cys's unit frames (the Unit Frames module) for the frame it is shown on." },
    })
    page.contentHeight = -y + 150
end, function() end)

    end,
})
