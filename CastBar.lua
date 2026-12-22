--------------------------------------------------------------------------------
-- Cys's UI - Cast Bar
--
-- A flat cast bar for you and one for your target:
--   * spell icon, spell name, time left; gold for casts, blue for channels
--   * red "Interrupted" / "Failed" flash
--   * yours also shows the whole cast time, your lag at the end, time lost to hits and the ticks of a channel
--   * under the player / target frame, yours also as a thin line in your health bar, or in their own spot
--   * the focus and boss frames get a small one (CB.Attach)
--   * both move and resize in layout mode (/cui layout)
--
-- Classic doesn't report other players' and monsters' casts on every client. The target
-- bar simply shows whatever the game gives it, and stays hidden when there's nothing.
-- On WoW Forever the target's cast is locked, so the bar runs off the game's own cast timer.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format, max, min = string.format, math.max, math.min

local CB = {}
CUI.CastBar = CB
CB.bars = {}

local FLAT = "Interface\\Buttons\\WHITE8X8"
local function DB() return CysUIDB.castbar end


local COLOR_CAST = { T.accent[1], T.accent[2], T.accent[3] }
local COLOR_CHANNEL = { 0.3, 0.6, 1 }
local COLOR_FAIL = { 0.9, 0.2, 0.2 }
local COLOR_DONE = { 0.25, 0.72, 0.42 }

-- the clean look of the frames (FrameLook.lua) counts for the cast bars too
local CLEAN_CAST, CLEAN_CHANNEL = { 0.83, 0.61, 0.19 }, { 0.18, 0.48, 1 }
local function Clean() return CysUIDB.unitframes == nil or CysUIDB.unitframes.frameLook ~= "old" end

local function CastColor(f, channel)
    if f.clean then return channel and CLEAN_CHANNEL or CLEAN_CAST end
    return channel and COLOR_CHANNEL or COLOR_CAST
end

-- Blizzard's cast bars. The player's is an Edit Mode piece that also belongs to the game's managed frames: a plain
-- Hide / SetParent ran its OnHide as CysUI and tainted that layout, so it goes the same secure way as the unit
-- frames (see Compat). Its alpha is held at 0, because the game fades the bar in again when it shows it.
local blizzFaded = {}
local function HideBlizzard(...)
    for _, name in ipairs({ ... }) do
        local fr = _G[name]
        if fr then
            if fr.UnregisterAllEvents then pcall(fr.UnregisterAllEvents, fr) end
            CysUICompat.HideEditModeFrame(fr)
            if not blizzFaded[fr] then
                blizzFaded[fr] = true
                local fixing = false
                hooksecurefunc(fr, "SetAlpha", function(self)
                    if fixing then return end
                    fixing = true
                    self:SetAlpha(0)
                    fixing = false
                end)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Reading a cast
--------------------------------------------------------------------------------
-- name, icon, start, end (seconds), isChannel, spellID
-- WoW Forever: other units' casts are locked (your own and your pet's are not); a locked cast counts as none
local Secret = CysUICompat.Secret
local function Locked(name, startMS, endMS) return Secret(name) or Secret(startMS) or Secret(endMS) end
local function CastInfo(unit)
    if not UnitExists(unit) then return end
    local name, _, texture, startMS, endMS, _, _, _, spellID = UnitCastingInfo(unit)
    if Locked(name, startMS, endMS) then return end
    if name and startMS and endMS then return name, texture, startMS / 1000, endMS / 1000, false, spellID end
    local cid
    name, _, texture, startMS, endMS, _, _, cid = UnitChannelInfo(unit)
    if Locked(name, startMS, endMS) then return end
    if name and startMS and endMS then return name, texture, startMS / 1000, endMS / 1000, true, cid end
end

-- "Rank 7" for the spell being cast, or nil (no ranks, unknown, or a locked cast)
local RANK_HEX = "|cFFA8A196"
local function RankText(spellID)
    if type(spellID) ~= "number" or spellID <= 0 or Secret(spellID) then return end
    local sub = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(spellID)
    if (not sub or sub == "") and GetSpellSubtext then sub = GetSpellSubtext(spellID) end
    if type(sub) ~= "string" or Secret(sub) then return end
    local n = sub:match("(%d+)")
    if not n then return end -- "Racial", "Passive"... nothing worth showing
    return "Rank " .. n
end

local function NameWithRank(name, spellID)
    if DB().rank == false then return name end
    local r = RankText(spellID)
    if not r then return name end
    return name .. "  " .. RANK_HEX .. r .. "|r"
end

--------------------------------------------------------------------------------
-- One bar
--------------------------------------------------------------------------------
local function FontSizes(f, h)
    local size = max(math.floor(h * (f.clean and 0.62 or 0.55)), 9)
    f.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "OUTLINE")
    f.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "OUTLINE")
end

local function Layout(f)
    local db = DB()
    if f.line then -- the thin line along the bottom of your health bar: just the fill
        f.icon:Hide(); f.iconEdges.frame:Hide(); f.text:Hide(); f.time:Hide()
        for _, t in ipairs(f.ring or {}) do t:Hide() end
        f.bar:ClearAllPoints()
        f.bar:SetAllPoints(f)
        return
    end
    f.text:Show()
    for _, t in ipairs(f.ring or {}) do t:Show() end
    local h = f:GetHeight()
    if Secret(h) or not h then h = 20 end
    if f.clean then FontSizes(f, h) end
    f.icon:SetShown(db.icon and true or false)
    f.iconEdges.frame:SetShown(db.icon and not f.clean and true or false)
    f.icon:SetSize(max(h - 2, 6), max(h - 2, 6))
    f.bar:ClearAllPoints()
    f.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    f.bar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    if db.icon then
        f.bar:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 1, 0)
        f.bar:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMRIGHT", 1, 0)
    else
        f.bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
        f.bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    end
    f.time:SetShown(db.time and true or false)
end

-- the target's bar is colored by your interrupt (Kick.lua): grey on cooldown, a tick where it comes ready, green
-- when it is up. Never on your own cast bar.
local function KickApply(f, info)
    local K = CUI.Kick
    if not K then return end
    if f.unit == "player" or DB().kick == false then K.Clear(f.bar) return end
    K.Apply(f.bar, f.unit, info)
end
local function KickClear(f)
    if CUI.Kick then CUI.Kick.Clear(f.bar) end
end

-- your lag at the end of a cast: the server already has it, so the next spell can be pressed from here
local function PlaceLag(f)
    if not f.lag then return end
    local w = f.bar:GetWidth()
    local total = (f.startT and f.endT) and f.endT - f.startT or 0
    if f.line or f.channel or DB().lag == false or total <= 0 or Secret(w) or not w or w < 20 then f.lag:Hide() return end
    local _, _, _, world = GetNetStats()
    local part = min(0.3, (world or 0) / 1000 / total)
    if part * w < 1 then f.lag:Hide() return end
    f.lag:SetWidth(part * w)
    f.lag:Show()
end

-- channels: one mark per tick. Seconds between ticks by spell (its first rank; every rank has the same name)
local TICKS = { [5143] = 1, [15407] = 1, [689] = 1, [5138] = 1, [1120] = 3, [10] = 1, [5740] = 2, [1949] = 1, [16914] = 1,
                [740] = 2, [1510] = 1, [755] = 1, [746] = 1 }
local tickNames
local function TickStep(name)
    if not tickNames then
        tickNames = {}
        for id, step in pairs(TICKS) do
            local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or (GetSpellInfo and GetSpellInfo(id))
            if type(n) == "string" and not Secret(n) then tickNames[n] = step end
        end
    end
    return tickNames[name]
end
local function PlaceTicks(f, name)
    if not f.ticks then return end
    local n = 0
    local w = f.bar:GetWidth()
    local step = f.channel and not f.line and DB().ticks ~= false and TickStep(name)
    if step and not Secret(w) and w and w > 40 then
        n = min(15, math.floor((f.endT - f.startT) / step + 0.5)) - 1
        for i = 1, n do
            local t = f.ticks[i]
            if not t then
                t = f.bar:CreateTexture(nil, "ARTWORK", nil, 3)
                t:SetColorTexture(0, 0, 0, 0.6)
                t:SetWidth(1)
                f.ticks[i] = t
            end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", f.bar, "TOPLEFT", w * i / (n + 1), 0)
            t:SetPoint("BOTTOMLEFT", f.bar, "BOTTOMLEFT", w * i / (n + 1), 0)
            t:Show()
        end
    end
    for i = max(0, n) + 1, #f.ticks do f.ticks[i]:Hide() end
end
local function ClearExtras(f)
    if f.lag then f.lag:Hide() end
    for _, t in ipairs(f.ticks or {}) do t:Hide() end
end

local function Stop(f)
    KickClear(f)
    f.casting, f.failedUntil, f.stopAt = false, nil, GetTime()
    f:SetScript("OnUpdate", nil)
    f:Hide()
end

local function OnUpdate(f)
    local now = GetTime()
    if f.failedUntil then
        if now >= f.failedUntil then Stop(f) end
        return
    end
    local total = f.endT - f.startT
    if total <= 0 then return end
    local progress = f.channel and (f.endT - now) or (now - f.startT)
    f.bar:SetMinMaxValues(0, total)
    f.bar:SetValue(max(0, min(total, progress)))
    if f.clean and f.unit == "player" and DB().total ~= false then
        -- time lost to hits (a channel loses its end instead), time left, whole cast
        local late = f.late and f.late > 0.05 and format("|cFFFF9A8C%s%.1f|r  ", f.channel and "-" or "+", f.late) or ""
        f.time:SetText(format("%s%.1f|cFFC9CED6 / %.1f|r", late, max(0, f.endT - now), total))
    else
        f.time:SetText(format("%.1f", max(0, f.endT - now)))
    end
end

-- WoW Forever: a locked cast runs off the game's duration object instead of start/end times
local function LockedOnUpdate(f)
    if f.failedUntil then
        if GetTime() >= f.failedUntil then Stop(f) end
        return
    end
    if DB().time then CysUICompat.LockedCastTime(f.time, f.lockedDur) end
end

local function Refresh(f, event)
    local name, texture, startT, endT, channel, spellID = CastInfo(f.unit)
    if not name then
        local kind, lname, ltex, dur = CysUICompat.LockedCast(f.unit)
        if kind then
            f.casting, f.channel, f.failedUntil, f.lockedDur = true, kind == "channel", nil, dur
            f.startT, f.endT = nil, nil
            ClearExtras(f)
            local c = CastColor(f, f.channel)
            f.bar:SetStatusBarColor(c[1], c[2], c[3])
            f.icon:SetTexture(ltex)
            f.text:SetText(lname)
            f.time:SetText("")
            CysUICompat.RunLockedCastBar(f.bar, kind, dur)
            KickApply(f, { dur = dur, channel = f.channel })
            f:Show()
            f:SetScript("OnUpdate", LockedOnUpdate)
            LockedOnUpdate(f)
            return
        end
        if not f.failedUntil then Stop(f) end
        return
    end
    f.lockedDur = nil
    -- hit while casting: the same cast now ends later (a channel: sooner)
    if (event == "UNIT_SPELLCAST_DELAYED" or event == "UNIT_SPELLCAST_CHANNEL_UPDATE") and f.casting and f.endT then
        f.late = (f.late or 0) + (channel and f.endT - endT or endT - f.endT)
    elseif event ~= "UNIT_SPELLCAST_FAILED" then f.late = nil end
    f.casting, f.channel, f.startT, f.endT, f.failedUntil = true, channel, startT, endT, nil
    if f.unit == "player" then f.castID = CysUICompat.Plain(select(7, UnitCastingInfo("player"))) end
    local c = CastColor(f, channel)
    f.bar:SetStatusBarColor(c[1], c[2], c[3])
    f.icon:SetTexture(texture)
    f.text:SetText(NameWithRank(name, spellID))
    f:Show()
    f:SetScript("OnUpdate", OnUpdate)
    OnUpdate(f)
    PlaceLag(f)
    PlaceTicks(f, name)
    KickApply(f, { startT = startT, endT = endT, channel = channel })
end

-- a full bar in one color for a moment: interrupted / failed (red), or your cast went off (green, its name stays)
local function Fail(f, label, color, secs)
    local COLOR_FAIL = color or COLOR_FAIL
    KickClear(f)
    ClearExtras(f)
    f.casting, f.lockedDur, f.late = false, nil, nil
    f.failedUntil = GetTime() + (secs or 0.6)
    f.bar:SetMinMaxValues(0, 1)
    f.bar:SetValue(1)
    f.bar:SetStatusBarColor(COLOR_FAIL[1], COLOR_FAIL[2], COLOR_FAIL[3])
    if label then f.text:SetText(label) end
    f.time:SetText("")
    f:Show()
    f:SetScript("OnUpdate", OnUpdate)
end

local CAST_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
                      "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
                      "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP",
                      "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" }

-- parent: a small bar that belongs to another frame (focus, bosses): no layout box of its own
local function Create(key, unit, label, w, h, point, x, y, parent)
    local f = CreateFrame("Frame", "CysUICastBar_" .. key, parent or UIParent)
    f.unit = unit
    f.clean = parent ~= nil or Clean()
    f:SetSize(w, h)
    f:SetFrameStrata("MEDIUM")
    -- sits well above the cooldown bars (also MEDIUM, their icons climb a few levels for timers and borders), so a
    -- cooldown bar parked under or over the cast bar never weaves through it; set before the child frames are made
    f:SetFrameLevel(100)
    f:Hide()
    W.Texture(f, "BACKGROUND", f.clean and { 0, 0, 0, 1 } or { T.bg[1], T.bg[2], T.bg[3], 0.9 }):SetAllPoints()
    if f.clean then f.ring = CUI.GroupLook.Ring(f, f, 1, 1, CUI.GroupLook.RIM, "BACKGROUND", -7)
    else W.Border(f, 1, T.tint, "BORDER") end

    -- spell icon with its own thin edge
    local iconFrame = CreateFrame("Frame", nil, f)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("LEFT", f, "LEFT", 1, 0)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.iconEdges = { frame = iconFrame }
    iconFrame:SetAllPoints(f.icon)
    W.Border(iconFrame, 1, T.line, "OVERLAY")

    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetStatusBarTexture(FLAT)
    local empty = f.clean and CUI.GroupLook.EMPTY or T.field
    W.Texture(f.bar, "BACKGROUND", { empty[1], empty[2], empty[3], 1 }):SetAllPoints()
    if f.clean then
        -- the same shading as the frames, over whatever color the bar has (the interrupt color can be a locked one)
        local s = f.bar:CreateTexture(nil, "ARTWORK", nil, 2)
        s:SetTexture(FLAT)
        s:SetAllPoints(f.bar:GetStatusBarTexture())
        if not (CreateColor and s.SetGradient and pcall(s.SetGradient, s, "VERTICAL", CreateColor(0, 0, 0, 0.40), CreateColor(0, 0, 0, 0.05))) then s:SetAlpha(0) end
        if unit == "player" then
            f.ticks = {}
            f.lag = f.bar:CreateTexture(nil, "ARTWORK", nil, 1)
            f.lag:SetColorTexture(0.88, 0.23, 0.18, 0.55)
            f.lag:SetPoint("TOPRIGHT"); f.lag:SetPoint("BOTTOMRIGHT")
            f.lag:Hide()
        end
    end

    local overlay = CreateFrame("Frame", nil, f)
    overlay:SetAllPoints(f.bar)
    overlay:SetFrameLevel(f:GetFrameLevel() + 5)
    f.text = overlay:CreateFontString(nil, "OVERLAY")
    f.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(math.floor(h * 0.55), 9)), "OUTLINE")
    f.text:SetPoint("LEFT", overlay, "LEFT", 5, 0)
    f.text:SetJustifyH("LEFT")
    f.time = overlay:CreateFontString(nil, "OVERLAY")
    f.time:SetFont(CysUICompat.Font(), CysUICompat.FontSize(max(math.floor(h * 0.55), 9)), "OUTLINE")
    f.time:SetPoint("RIGHT", overlay, "RIGHT", -5, 0)
    f.text:SetPoint("RIGHT", f.time, "LEFT", -4, 0)

    for _, fs in ipairs(f.clean and { f.text, f.time } or {}) do fs:SetShadowColor(0, 0, 0, 0.9); fs:SetShadowOffset(1, -1) end
    f.text:SetWordWrap(false)

    Layout(f)
    if not parent then CUI:RegisterMovable(f, "castbar_" .. key, label, { point = point, x = x, y = y, resizable = true,
        minW = 100, maxW = 600, minH = 10, maxH = 40, onResize = function(frame) Layout(frame) end }) end

    for _, ev in ipairs(CAST_EVENTS) do pcall(f.RegisterUnitEvent, f, ev, unit) end
    if unit == "player" then pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
    elseif unit == "focus" then pcall(f.RegisterEvent, f, "PLAYER_FOCUS_CHANGED")
    elseif unit:find("^boss") then pcall(f.RegisterEvent, f, "INSTANCE_ENCOUNTER_ENGAGE_UNIT")
    else pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED") end
    pcall(f.RegisterEvent, f, "PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(self, event, _, castID)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            -- only the cast on the bar: instant spells and procs go off during a cast too
            -- (the game sends "stopped" just before or just after this one)
            if self.clean and DB().done ~= false and self.castID and not Secret(castID) and castID == self.castID
                and (self.casting and not self.channel or not self.casting and GetTime() - (self.stopAt or 0) < 0.3) then
                self.castID = nil
                Fail(self, nil, COLOR_DONE, 0.25)
            end
        elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" or event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
            self.failedUntil = nil -- somebody else now: the red flash was not theirs
            Refresh(self)
        elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
            if self:IsShown() then Fail(self, "Interrupted") end
        elseif event == "UNIT_SPELLCAST_FAILED" then
            -- a failed second attempt shouldn't hide the cast that's still going
            if self:IsShown() and not CastInfo(self.unit) and not CysUICompat.LockedCast(self.unit) then Fail(self, "Failed") end
        elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
            if not self.failedUntil then Refresh(self) end
        else
            Refresh(self, event)
        end
    end)
    CB.bars[key] = f
    return f
end

-- a small cast bar that belongs to another frame: flush under it, as wide as it, gone with it
function CB.Attach(key, unit, owner, height)
    if CB.bars[key] then return CB.bars[key] end
    local f = Create(key, unit, nil, 200, height or 16, nil, nil, nil, owner)
    f:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -3)
    f:SetPoint("TOPRIGHT", owner, "BOTTOMRIGHT", 0, -3)
    Layout(f)
    return f
end

-- Where a bar sits: "under" = right under Cys's player / target frame and as wide as it, "line" (yours only) = a thin
-- line along the bottom of your health bar, "own" = its own spot from layout mode.
-- Under a frame the spot and width from layout mode are not used (the height still is). Only done out of combat;
-- a change made mid-fight waits for the fight to end.
local JOIN_GAP = 4
local OPT = { player = { "playerSpot", "joinPlayer" }, target = { "targetSpot", "joinTarget" } }
function CB.Spot(key)
    local db, o = DB(), OPT[key]
    if not (db and o) then return "own" end
    local UF = CUI.UnitFrames
    if not (UF and UF.frames and UF.frames[key]) then return "own" end
    local v = db[o[1]]
    if v then return v end
    if db[o[2]] then return "under" end -- the older "join" switch
    -- never chosen: under the frame, unless the bar was dragged somewhere by hand
    local e = CysUIDB.layout and CysUIDB.layout["castbar_" .. key]
    if not Clean() or (type(e) == "table" and (e.point or e.attach)) then return "own" end
    return "under"
end
-- how far the bar reaches below its frame
function CB.Drop(f)
    local h = CysUICompat.Plain(f:GetHeight()) or 20
    return f.clean and JOIN_GAP + h or h - 1
end
function CB.ApplyJoin()
    for _, key in ipairs({ "target", "player" }) do
        local f = CB.bars[key]
        local spot = CB.Spot(key)
        if f and (spot ~= "own" or f.joined) then
            if InCombatLockdown() then CB.joinPending = true return end
            local uf = CUI.UnitFrames.frames[key]
            local m = CUI.movers and CUI.movers["castbar_" .. key]
            f.line = spot == "line" or nil
            f.joined = spot ~= "own" or nil
            if m and m.mover then
                f:ClearAllPoints()
                f:SetPoint("CENTER", m.mover, "CENTER", 0, 0)
                CUI:ApplyLayout("castbar_" .. key) -- its own size back
            end
            if spot == "line" then
                f:ClearAllPoints()
                local up, thick = 0, 4
                if uf.cysMana == "stack" then up, thick = 4, 3 end -- right above the mana line (Mana Tick page)
                f:SetPoint("TOPLEFT", uf.health, "BOTTOMLEFT", 0, up + thick)
                f:SetPoint("BOTTOMRIGHT", uf.health, "BOTTOMRIGHT", 0, up)
            elseif spot == "under" then
                local y = f.clean and -JOIN_GAP or 1
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", uf, "BOTTOMLEFT", 0, y)
                f:SetPoint("TOPRIGHT", uf, "BOTTOMRIGHT", 0, y)
            end
            pcall(Layout, f)
            if key == "player" and uf and uf.cysBig and uf.cysLine ~= f.line then
                uf.cysLine = f.line
                CUI.BigLook.Layout(uf)
            end
        end
    end
    CB.joinPending = nil
    if CUI.UnitFrames and CUI.UnitFrames.DockToT then CUI.UnitFrames.DockToT() end -- the debuffs start below this bar
end
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_ENTERING_WORLD" or CB.joinPending then CB.ApplyJoin() end
    end)
end

function CB:ApplyOptions()
    for _, f in pairs(self.bars) do Layout(f) end
end

function CB.Enable()
    local db = DB()
    if db.player then
        Create("player", "player", "Cast Bar", 230, Clean() and 22 or 20, "CENTER", -200, -207)
        HideBlizzard("CastingBarFrame", "PlayerCastingBarFrame", "PetCastingBarFrame")
    end
    if db.target then
        Create("target", "target", "Target Cast Bar", 230, Clean() and 22 or 20, "CENTER", 200, -207)
        HideBlizzard("TargetFrameSpellBar")
    end
    local focus = CUI.UnitFrames and CUI.UnitFrames.frames.focus
    if focus and focus.cysBig and db.focus ~= false then CB.Attach("focus", "focus", focus, 18) end
end

CUI:RegisterModule({
    key = "castbar",
    name = "Cast Bar",
    addon = "CysUI",
    desc = "Flat cast bars for you and your target with icon, spell name, time left and an interrupt flash.",
    onEnable = CB.Enable,
    open = function() CUI:OpenConfig("Cast Bar") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Cast Bar", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Cast Bar", width):SetPoint("TOPLEFT", 0, -4)

    local function Check(label, key, y, live)
        local cb = W.Checkbox(page, label, function() return db[key] end,
            function(on) db[key] = on; if live then CB:ApplyOptions() end end)
        cb:SetPoint("TOPLEFT", 4, y)
    end
    Check("Show the spell icon", "icon", -34, true)
    Check("Show the time left", "time", -60, true)
    if db.rank == nil then db.rank = true end
    Check("Show the spell rank (Flash Heal  Rank 7)", "rank", -86, true)
    if db.kick == nil then db.kick = true end
    Check("Color the target's cast by your interrupt", "kick", -112, true)
    local y = -138
    if Clean() then
        for _, r in ipairs({ { "total", "Yours: time left and the whole cast time" }, { "lag", "Yours: your lag, in red at the end" },
                             { "ticks", "Yours: a mark for every tick of a channel" }, { "done", "Yours: a short green blink when the spell goes off" } }) do
            if db[r[1]] == nil then db[r[1]] = true end
            Check(r[2], r[1], y)
            y = y - 26
        end
    end
    local function Spot(label, key, opts)
        local o = OPT[key]
        W.Dropdown(page, 340, opts, function() return CB.Spot(key) end,
            function(v) db[o[1]] = v; db[o[2]] = nil; CB.ApplyJoin() end, label):SetPoint("TOPLEFT", 4, y - 4)
        y = y - 32
    end
    Spot("Your cast bar: ", "player", { { "under", "under your frame" }, { "line", "a thin line in your health bar" }, { "own", "its own spot" } })
    Spot("Target's cast bar: ", "target", { { "under", "under the target frame" }, { "own", "its own spot" } })

    W.Header(page, "Which bars (needs a /reload)", width):SetPoint("TOPLEFT", 0, y - 16)
    y = y - 46
    if db.focus == nil then db.focus = true end
    Check("Your cast bar", "player", y)
    Check("Target cast bar", "target", y - 26)
    Check("Focus cast bar, under the focus frame", "focus", y - 52)

    local note = W.Notes(page, 4, y - 132, width, "", {
            { "Spell rank", "shown after the spell name on your own casts. The target's rank only shows when the game tells addons which spell it is; on WoW Forever other players' casts are locked, so their bar shows the name alone." },
            { "Under the frame", "the bar sits under Cys's player or target frame at the same width and follows it wherever you move it. Its own box in layout mode then only sets the height. Changed in combat, it applies when the fight ends." },
            { "Its own spot", "drag it anywhere in layout mode (/cui layout)." },
            { "Your interrupt", "the target's cast is grey while your interrupt is on cooldown, with a white tick where it comes ready, and green once you can use it. Dark red: the game says it can't be interrupted. Works for every class with an interrupt; nameplates have the same switch on their page." },
            "Blizzard's cast bar is hidden for any bar you turn on.",
            "The target bar only shows casts the game reports to addons, which varies by Classic version.",
            "Untick Cast Bar under Modules and reload to go back to Blizzard's.",
        })
end)
