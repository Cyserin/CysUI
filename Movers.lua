--------------------------------------------------------------------------------
-- Cys's UI - layout mode
--
-- Any Cys UI frame can be made movable / resizable / scalable by the player
-- (add keepSquare = true to resizable elements that must stay square):
--
--   CysUI:RegisterMovable(frame, "infobar", "Info Bar", {
--       point = "BOTTOM", x = 0, y = 4,        -- default spot (relative to the screen)
--       resizable = true, minW = 300, maxW = 1800, minH = 18, maxH = 40,
--       onResize = function(frame, w, h) ... end,   -- re-layout the frame's insides
--   })
--
-- Type /cui layout (or press Unlock on the General page): every registered frame gets a
-- gold box. Drag a box to move it; click one to fine-tune X / Y / size / scale in the
-- panel. Positions save per element, "Reset" puts one (or everything) back to default.
--
-- How it works: each frame is anchored to an invisible "mover" frame that lives directly
-- under UIParent at scale 1, so saved offsets are always simple screen coordinates.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

CUI.movers = CUI.movers or {}
CUI.moverOrder = CUI.moverOrder or {}

local selected -- key of the element being fine-tuned
local panel, guides

local function Layout()
    CysUIDB.layout = CysUIDB.layout or {}
    return CysUIDB.layout
end

local function Entry(key, create)
    local layout = Layout()
    if not layout[key] and create then layout[key] = {} end
    return layout[key]
end

-- where an element is right now: saved position, or the default it registered with
local function Position(m)
    local e = Entry(m.key)
    return (e and e.point) or m.defPoint, (e and e.x) or m.defX, (e and e.y) or m.defY
end

local function Scale(m)
    local e = Entry(m.key)
    return (e and e.scale) or 1
end

--------------------------------------------------------------------------------
-- Attach: pin an element to another one (the player frame, a cooldown bar...). It then moves with that element,
-- and since it is held by one corner or edge, it grows away from it when it gets bigger (a cooldown bar that gains
-- an icon grows right when pinned by its left edge). X / Y become the gap from the spot it is pinned to.
-- Protected frames (unit frames, action bars) can't be pinned to other elements: in a fight that would lock the
-- element they hang from. Other elements can still be pinned to them.
--------------------------------------------------------------------------------
-- { id, label, our point, their point, gap x, gap y }
local SPOTS = {
    { "below_left",  "Under it, left edges lined up (grows right)",   "TOPLEFT",     "BOTTOMLEFT",  0, -2 },
    { "below",       "Under it, centered (grows both ways)",          "TOP",         "BOTTOM",      0, -2 },
    { "below_right", "Under it, right edges lined up (grows left)",   "TOPRIGHT",    "BOTTOMRIGHT", 0, -2 },
    { "above_left",  "Above it, left edges lined up (grows right)",   "BOTTOMLEFT",  "TOPLEFT",     0, 2 },
    { "above",       "Above it, centered (grows both ways)",          "BOTTOM",      "TOP",         0, 2 },
    { "above_right", "Above it, right edges lined up (grows left)",   "BOTTOMRIGHT", "TOPRIGHT",    0, 2 },
    { "left_top",    "Left of it, tops lined up (grows left)",        "TOPRIGHT",    "TOPLEFT",     -2, 0 },
    { "left",        "Left of it, centered (grows left)",             "RIGHT",       "LEFT",        -2, 0 },
    { "left_bottom", "Left of it, bottoms lined up (grows left)",     "BOTTOMRIGHT", "BOTTOMLEFT",  -2, 0 },
    { "right_top",   "Right of it, tops lined up (grows right)",      "TOPLEFT",     "TOPRIGHT",    2, 0 },
    { "right",       "Right of it, centered (grows right)",           "LEFT",        "RIGHT",       2, 0 },
    { "right_bottom","Right of it, bottoms lined up (grows right)",   "BOTTOMLEFT",  "BOTTOMRIGHT", 2, 0 },
}
local SPOT = {}
for _, s in ipairs(SPOTS) do SPOT[s[1]] = s end
local DEFAULT_SPOT = "below"

-- opts.pinOutOfCombat: a protected element (secure buttons inside, like the trinket bar) that may still be pinned.
-- It is never hung on the other element itself (that would lock the other one in a fight): out of combat it is
-- placed on the spot the pin works out, and it catches up after the fight if the other element moved meanwhile.
local function IsLocked(m)
    local f = m and m.frame
    if m and m.opts and m.opts.pinOutOfCombat then return false end
    return f and f.IsProtected and f:IsProtected() and true or false
end

-- the element this one is pinned to (and the spot), or nil: not pinned, the other one is missing or switched off,
-- or the pins go round in a circle
local function AttachTarget(m)
    local e = Entry(m.key)
    if not (e and e.attach) or IsLocked(m) then return nil end
    local seen, key = { [m.key] = true }, e.attach
    for _ = 1, 20 do
        if seen[key] then return nil end
        seen[key] = true
        local t = CUI.movers[key]
        if not t or t.disabled then return nil end
        local te = Entry(key)
        if not (te and te.attach) or IsLocked(t) then break end
        key = te.attach
    end
    local target = CUI.movers[e.attach]
    return target, SPOT[e.spot or DEFAULT_SPOT] or SPOT[DEFAULT_SPOT]
end

-- where one of a frame's points is on screen (both movers live under UIParent at scale 1)
local function PointXY(frame, point)
    local l, r, t, b = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
    if not (l and r and t and b) then return nil end
    local x = point:find("LEFT") and l or (point:find("RIGHT") and r or (l + r) / 2)
    local y = point:find("TOP") and t or (point:find("BOTTOM") and b or (t + b) / 2)
    return x, y
end

-- the gap that keeps a pinned element exactly where its box is now
local function GapFromHere(m)
    local target, spot = AttachTarget(m)
    if not target then return end
    local px, py = PointXY(m.mover, spot[3])
    local tx, ty = PointXY(target.mover, spot[4])
    if not (px and tx) then return end
    local e = Entry(m.key, true)
    e.ax, e.ay = floor(px - tx + 0.5), floor(py - ty + 0.5)
    return true
end

--------------------------------------------------------------------------------
-- Following: an element placed on a spot (pinOutOfCombat) does not hang on the other one, so it has to be moved
-- along whenever that one moves, whatever moved it: a drag, the player frame sliding clear of the cooldown bars,
-- a new size, a new UI scale. Checked a few times a second out of combat, and straight away where we know.
--------------------------------------------------------------------------------
local pinned, pinTicker = {}, nil

-- where a pinned element belongs right now (from the bottom left of the screen)
local function PinSpot(m)
    local target, spot = AttachTarget(m)
    if not target then return nil end
    local tx, ty = PointXY(target.mover, spot[4])
    if not tx then return nil end
    local e = Entry(m.key)
    return tx + ((e and e.ax) or spot[5]), ty + ((e and e.ay) or spot[6])
end

function CUI:FollowPins()
    if InCombatLockdown() then return end -- the next check after the fight catches up
    for key, m in pairs(pinned) do
        local x, y = PinSpot(m)
        if x and not (m.pinX and abs(x - m.pinX) < 0.1 and abs(y - m.pinY) < 0.1) then self:ApplyLayout(key) end
    end
end

local function WatchPin(key, m)
    pinned[key] = m
    if m and not pinTicker then pinTicker = C_Timer.NewTicker(0.2, function() CUI:FollowPins() end) end
end

--------------------------------------------------------------------------------
-- Applying a saved layout
--------------------------------------------------------------------------------
function CUI:ApplyLayout(key)
    local m = self.movers[key]
    if not m then return end
    local e = Entry(key)
    local frame, mover = m.frame, m.mover
    if m.opts.pinOutOfCombat and InCombatLockdown() then -- secure buttons inside: it waits for the fight to end
        self.pinPending = self.pinPending or {}
        self.pinPending[key] = true
        return
    end

    if m.opts.resizable then
        local w = (e and e.width) or m.defW
        -- keepSquare elements (the minimap) have a single size: height always follows width
        frame:SetSize(w, m.opts.keepSquare and w or ((e and e.height) or m.defH))
    end
    local scale = Scale(m)
    frame:SetScale(scale)

    mover:SetSize(max(frame:GetWidth() * scale, 24), max(frame:GetHeight() * scale, 16))
    local target, spot = AttachTarget(m)
    WatchPin(key, target and m.opts.pinOutOfCombat and m or nil)
    if target and m.opts.pinOutOfCombat then
        -- placed on the spot, not hung on the other element (see IsLocked)
        local x, y = PinSpot(m)
        if x then
            m.pinX, m.pinY = x, y
            mover:ClearAllPoints()
            mover:SetPoint(spot[3], UIParent, "BOTTOMLEFT", x, y)
        elseif not m.pinRetry then -- the other element has no place on screen yet (just logged in): try again
            m.pinRetry = true
            C_Timer.After(0.2, function() m.pinRetry = nil; CUI:ApplyLayout(key) end)
        end
    elseif target then
        mover:ClearAllPoints()
        mover:SetPoint(spot[3], target.mover, spot[4], (e and e.ax) or spot[5], (e and e.ay) or spot[6])
    else
        mover:ClearAllPoints()
        local point, x, y = Position(m)
        mover:SetPoint(point, UIParent, point, x, y)
    end

    if m.opts.onResize then m.opts.onResize(frame, frame:GetWidth(), frame:GetHeight()) end

    -- elements placed on a spot of this one (pinOutOfCombat) follow it
    self.pinFollowing = self.pinFollowing or {}
    if self.pinFollowing[key] then return end
    self.pinFollowing[key] = true
    for k, pe in pairs(Layout()) do
        local pm = self.movers[k]
        if type(pe) == "table" and pe.attach == key and k ~= key and pm and pm.opts.pinOutOfCombat then
            if InCombatLockdown() then -- it can't be touched in a fight: it catches up afterwards
                self.pinPending = self.pinPending or {}
                self.pinPending[k] = true
            else
                pcall(self.ApplyLayout, self, k)
            end
        end
    end
    self.pinFollowing[key] = nil
end

-- the elements worth pinning to (unit frames, cooldown bars, resource / cast bars, action bars...)
function CUI:AttachTargets()
    local targets = { { "none", "Nothing (its own spot)" } }
    for _, key in ipairs(self.moverOrder) do
        local o = self.movers[key]
        if o and not o.opts.freeMove and (key == "player" or key == "target" or key == "targettarget" or key == "pet"
            or key == "focus" or key == "resource" or key == "minimap" or key == "trinkets" or key == "swing"
            or key:find("^cooldowns_") or key:find("^castbar_") or key:find("^bar_")) then
            targets[#targets + 1] = { key, (o.label or key):gsub("\n", " ") }
        end
    end
    return targets
end
function CUI:AttachSpots()
    local out = {}
    for _, s in ipairs(SPOTS) do out[#out + 1] = { s[1], s[2] } end
    return out
end
function CUI:GetAttach(key)
    local e = Entry(key)
    return (e and e.attach) or "none", (e and e.spot) or DEFAULT_SPOT
end
-- pin an element from its own settings page (the same pin Layout mode makes). spot nil = keep the current one.
-- Returns false (and says why) when it can't be done.
function CUI:SetAttach(key, target, spot)
    local m = self.movers[key]
    if not m then return false end
    local e = Entry(key, true)
    if not e.point then e.point, e.x, e.y = Position(m) end
    if spot then e.spot = spot end
    if target == "none" then
        e.attach, e.ax, e.ay = nil, nil, nil
    elseif target then
        if target == key then self:Print("An element can't be attached to itself.") return false end
        local was = e.attach
        e.attach, e.ax, e.ay = target, nil, nil
        if not AttachTarget(m) then
            e.attach = was
            self:Print("That would attach these elements to each other in a circle.")
            return false
        end
    else
        e.ax, e.ay = nil, nil -- new spot: snaps to it with a small gap
    end
    if InCombatLockdown() and m.opts.pinOutOfCombat then self:Print("Moves there when the fight ends.") end
    self:ApplyLayout(key)
    if panel then panel:RefreshAll() end
    return true
end

--------------------------------------------------------------------------------
-- Layout-mode filter (like ElvUI's): show only one kind of box at a time
--------------------------------------------------------------------------------
local FILTERS = {
    { id = "all",    name = "Everything" },
    { id = "bars",   name = "Action bars" },
    { id = "solo",   name = "Solo (you and your target)" },
    { id = "party",  name = "Party and loot" },
    { id = "raid",   name = "Raid" },
    { id = "ui",     name = "Windows and info" },
}

local function CategoryOf(m)
    local key, label = (m.key or ""):lower(), (m.label or ""):lower()
    if key:find("^bar_") or label:find("action bar") or label:find("stance") or label:find("micro menu")
        or key == "micromenu" or key == "cys_xp_bar" then return "bars" end
    if key == "raiddebuffs" then return "party" end -- boss debuffs matter in any group, not only raids
    if key:find("^raid") or label:find("raid") or key == "boss" or key == "cotank" then return "raid" end
    if key == "party" or key == "rolls" or key:find("^grouploot") or key == "lootwindow" or key == "groupcheck"
        or label:find("party") then return "party" end
    if key == "player" or key == "target" or key == "targettarget" or key == "pet" or key == "focus"
        or key:find("^castbar") or label:find("^player") or label:find("^target") or label:find("^pet")
        or label:find("buff") or key == "killtracker" or key == "totems" or key == "warnings"
        or key == "skills" or key == "waypoint" or key == "threat" then return "solo" end
    return "ui" -- windows and info: bags, chat, minimap, info bars, friends, durability, level-up box...
end

local function FilterName(id)
    for _, f in ipairs(FILTERS) do if f.id == id then return f.name end end
    return FILTERS[1].name
end

local function Filter() return CysUIDB.layoutFilter or "all" end

function CUI:ApplyLayoutFilter()
    local f = Filter()
    local firstVisible
    for _, key in ipairs(self.moverOrder) do
        local m = self.movers[key]
        -- free-move windows (bags, bank, friends...) are dragged by their title bar, so no box for them here
        local show = self.layoutMode and not m.disabled and not m.opts.freeMove and (f == "all" or CategoryOf(m) == f)
        m.mover:SetShown(show and true or false)
        if show and not firstVisible then firstVisible = key end
    end
    if firstVisible and (not selected or not self.movers[selected] or not self.movers[selected].mover:IsShown()) then
        selected = firstVisible
    end
    if panel then
        panel.filter:SetLabel("Show: " .. FilterName(f) .. "   |cFFFFD100v|r")
        panel:RefreshAll()
    end
    if guides then guides:ShowAlign(nil) end
end

--------------------------------------------------------------------------------
-- Selection + editor panel
--------------------------------------------------------------------------------
local function SelectMover(key)
    selected = key
    for k, m in pairs(CUI.movers) do
        local on = (k == key)
        W.SetBorder(m.moverEdges, on and T.glow or T.tint)
        m.moverFill:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], on and 0.38 or 0.2)
    end
    if panel then panel:RefreshAll() end
end

-- Alignment: finds where the dragged box lines up with the screen centre or with another box
-- (left / middle / right, top / middle / bottom). Returns, per direction, how far to nudge and what matched.
local ALIGN_RANGE = 6

-- Snapping while dragging: off with the switch, or for this one drag while Shift is held. Then the box lands on the
-- exact pixel you leave it at.
local function Snapping() return CysUIDB.snap and not IsShiftKeyDown() end

-- The grid cuts the screen into equal cells (like ElvUI), around 64 units wide, with a line through the centre.
local function GridSteps()
    local want = (CysUIDB.snapSize or 8) * 8
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local nx = max(2, 2 * floor(w / (2 * want) + 0.5))
    local ny = max(2, 2 * floor(h / (2 * want) + 0.5))
    return w / nx, h / ny, nx, ny
end

local function Align(m)
    local mover = m.mover
    local l, r, t, b = mover:GetLeft(), mover:GetRight(), mover:GetTop(), mover:GetBottom()
    if not (l and r and t and b) then return nil end
    local mine = {
        x = { { l, "edge" }, { (l + r) / 2, "mid" }, { r, "edge" } },
        y = { { b, "edge" }, { (t + b) / 2, "mid" }, { t, "edge" } },
    }
    local ux, uy = UIParent:GetCenter()
    local targets = { x = { { ux, "mid", "the screen" } }, y = { { uy, "mid", "the screen" } } }
    for key, o in pairs(CUI.movers) do
        if o ~= m and o.mover:IsShown() then
            local ol, or_, ot, ob = o.mover:GetLeft(), o.mover:GetRight(), o.mover:GetTop(), o.mover:GetBottom()
            if ol and or_ and ot and ob then
                local name = (o.label or key):gsub("\n", " ")
                local tx, ty = targets.x, targets.y
                tx[#tx + 1] = { ol, "edge", name }; tx[#tx + 1] = { (ol + or_) / 2, "mid", name }; tx[#tx + 1] = { or_, "edge", name }
                ty[#ty + 1] = { ob, "edge", name }; ty[#ty + 1] = { (ot + ob) / 2, "mid", name }; ty[#ty + 1] = { ot, "edge", name }
            end
        end
    end
    -- the grid lines count too, but a real box or the screen centre wins a close call
    local stepX, stepY = GridSteps()
    local steps = { x = stepX, y = stepY }
    local origin = { x = ux, y = uy }
    local out = {}
    for _, axis in ipairs({ "x", "y" }) do
        local best
        local function Try(mv, tg, penalty)
            local d = tg[1] - mv[1]
            local score = abs(d) + penalty
            if abs(d) <= ALIGN_RANGE and (not best or score < best.score
                or (score == best.score and mv[2] == "mid" and tg[2] == "mid")) then
                best = { d = d, pos = tg[1], score = score, center = (mv[2] == "mid" and tg[2] == "mid"), name = tg[3] }
            end
        end
        for _, mv in ipairs(mine[axis]) do
            for _, tg in ipairs(targets[axis]) do Try(mv, tg, 0) end
            if CysUIDB.snap and CysUIDB.showGrid ~= false then
                local g = origin[axis] + floor((mv[1] - origin[axis]) / steps[axis] + 0.5) * steps[axis]
                Try(mv, { g, "edge", "the grid" }, 3)
            end
        end
        out[axis] = best
    end
    return out
end

-- store where the mover ended up after a drag (always as an offset from the screen centre)
local function CaptureDrag(m)
    if m.opts.onUserMove then m.opts.onUserMove() end
    if AttachTarget(m) then
        GapFromHere(m)
        CUI:ApplyLayout(m.key)
        if panel then panel:RefreshAll() end
        return
    end
    local cx, cy = m.mover:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (cx and ux) then return end
    local al = Snapping() and Align(m) or nil
    local x, y = cx - ux, cy - uy
    if al and al.x then x = x + al.x.d else x = floor(x + 0.5) end
    if al and al.y then y = y + al.y.d else y = floor(y + 0.5) end
    local e = Entry(m.key, true)
    e.point, e.x, e.y = "CENTER", x, y
    CUI:ApplyLayout(m.key)
    if panel then panel:RefreshAll() end
end

-- move an element by whole pixels (arrow keys, mouse wheel). Pinned: the gap changes instead
local function Nudge(key, dx, dy)
    local m = CUI.movers[key]
    if not m then return end
    local e = Entry(key, true)
    if not e.point then e.point, e.x, e.y = Position(m) end
    local fx, fy = "x", "y"
    if AttachTarget(m) then
        fx, fy = "ax", "ay"
        if e.ax == nil then GapFromHere(m) end
    end
    if dx ~= 0 then e[fx] = floor((e[fx] or 0) + 0.5) + dx end
    if dy ~= 0 then e[fy] = floor((e[fy] or 0) + 0.5) + dy end
    if m.opts.onUserMove then m.opts.onUserMove() end
    CUI:ApplyLayout(key)
    if panel then panel:RefreshAll() end
end

-- while dragging: light up the lines the box is lining up with
local function DragTick(m)
    CUI:FollowPins() -- what is attached to this box comes along while it is dragged
    local g = guides
    if not g then return end
    local al = Snapping() and Align(m) or nil
    g:ShowAlign(al)
    g:Reveal(m.mover)
end

function CUI:RegisterMovable(frame, key, label, opts)
    opts = opts or {}
    if self.movers[key] then return self.movers[key] end
    local m = { frame = frame, key = key, label = label or key, opts = opts }
    m.defPoint, m.defX, m.defY = opts.point or "CENTER", opts.x or 0, opts.y or 0
    m.defW, m.defH = frame:GetWidth(), frame:GetHeight()
    self.movers[key] = m
    self.moverOrder[#self.moverOrder + 1] = key

    -- reuse a frame made early under the same name (chat makes one at load for the game's Edit Mode)
    local mover = _G["CysUIMover_" .. key] or CreateFrame("Frame", "CysUIMover_" .. key, UIParent)
    m.mover = mover
    mover:SetFrameStrata("DIALOG")
    mover:SetFrameLevel(50)
    mover:SetMovable(true)
    mover:SetClampedToScreen(true)
    mover:EnableMouse(true)
    mover:RegisterForDrag("LeftButton")
    mover:Hide()
    m.moverFill = W.Texture(mover, "BACKGROUND", { T.accent[1], T.accent[2], T.accent[3], 0.2 })
    m.moverFill:SetAllPoints()
    m.moverEdges = W.Border(mover, 1, T.tint, "BORDER")
    local text = W.Text(mover, 11, { 1, 1, 1 }, "CENTER") -- white with an outline so it reads on any background
    text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
    text:SetPoint("CENTER", 0, 0)
    text:SetText(m.label)

    mover:SetScript("OnMouseDown", function() SelectMover(key) end)
    -- scroll over a box to nudge it: up / down, Shift = sideways, Ctrl = 10 at a time
    mover:EnableMouseWheel(true)
    mover:SetScript("OnMouseWheel", function(_, delta)
        SelectMover(key)
        local amount = (delta > 0 and 1 or -1) * (IsControlKeyDown() and 10 or 1)
        if IsShiftKeyDown() then Nudge(key, amount, 0) else Nudge(key, 0, amount) end
    end)
    mover:SetScript("OnDragStart", function(s)
        SelectMover(key)
        s:StartMoving()
        local acc = 0
        s:SetScript("OnUpdate", function(_, e)
            acc = acc + e
            if acc < 0.03 then return end
            acc = 0
            DragTick(m)
        end)
    end)
    mover:SetScript("OnDragStop", function(s)
        s:SetScript("OnUpdate", nil)
        s:StopMovingOrSizing()
        if guides then guides:ShowAlign(nil); guides:Reveal(nil) end
        CaptureDrag(m)
    end)

    -- the real frame follows its mover
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", mover, "CENTER", 0, 0)
    self:ApplyLayout(key)
    -- anything pinned to this element was placed on its own spot while this one didn't exist yet: pin it now
    for k, e in pairs(Layout()) do
        if type(e) == "table" and e.attach == key and k ~= key and self.movers[k] then self:ApplyLayout(k) end
    end
    return m
end

-- Raise an element above its own spot for a while (0 = back down). Its box, and everything pinned to it, stays put.
function CUI:LiftMovable(key, up)
    local m = self.movers[key]
    if not m or (m.lift or 0) == up or m.freeDrag then return end
    if InCombatLockdown() and m.frame.IsProtected and m.frame:IsProtected() then return end
    m.lift = up
    local s = m.frame:GetScale() or 1
    m.frame:ClearAllPoints()
    m.frame:SetPoint("CENTER", m.mover, "CENTER", 0, up / (s > 0 and s or 1))
end

--------------------------------------------------------------------------------
-- Free drag: windows (bags, bank, friends...) can also be dragged by their own title bar outside
-- layout mode. The drop spot is saved as the layout position, so layout mode and the window agree.
--------------------------------------------------------------------------------
function CUI:StartWindowDrag(key)
    local m = self.movers[key]
    if not m or self.layoutMode then return end
    local f = m.frame
    if InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
    if not f:IsMovable() then f:SetMovable(true) end
    f:SetClampedToScreen(true)
    m.freeDrag = true
    f:StartMoving()
end

-- save where a window was dropped (or resized to) as its layout position, then hang it back on its mover
local function SaveDropSpot(m, key)
    local f = m.frame
    if f.SetUserPlaced then pcall(f.SetUserPlaced, f, false) end -- our layout keeps the spot, not the game
    f.cysDragged = true -- window stacking leaves a dragged window where it was put until it closes
    local cx, cy = f:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if cx and ux then
        local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local e = Entry(key, true)
        e.point, e.x, e.y = "CENTER", floor(cx * s - ux + 0.5), floor(cy * s - uy + 0.5)
    end
    f:ClearAllPoints()
    f:SetPoint("CENTER", m.mover, "CENTER", 0, 0)
    CUI:ApplyLayout(key)
    if panel then panel:RefreshAll() end
end

function CUI:StopWindowDrag(key)
    local m = self.movers[key]
    if not (m and m.freeDrag) then return end
    m.freeDrag = nil
    m.frame:StopMovingOrSizing()
    SaveDropSpot(m, key)
end

-- A small grip in the bottom-right corner to resize a free-move window (they have no layout-mode box)
function CUI:MakeResizeGrip(key)
    local m = self.movers[key]
    if not m or m.grip then return end
    local f, o = m.frame, m.opts
    local g = CreateFrame("Button", nil, f)
    g:SetSize(14, 14)
    g:SetPoint("BOTTOMRIGHT", -1, 1)
    g:SetFrameLevel(f:GetFrameLevel() + 20)
    local t = g:CreateTexture(nil, "OVERLAY")
    t:SetAllPoints()
    t:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    t:SetDesaturated(true)
    local function Paint(c) t:SetVertexColor(c[1], c[2], c[3], 0.9) end
    Paint(T.tint)
    g:SetScript("OnEnter", function() Paint(T.glow) end)
    g:SetScript("OnLeave", function() Paint(T.tint) end)
    g:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or CUI.layoutMode then return end
        if InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
        f:SetResizable(true)
        local minW, minH, maxW, maxH = o.minW or 150, o.minH or 100, o.maxW or 2000, o.maxH or 2000
        if f.SetResizeBounds then f:SetResizeBounds(minW, minH, maxW, maxH)
        elseif f.SetMinResize then f:SetMinResize(minW, minH); f:SetMaxResize(maxW, maxH) end
        m.sizing = true
        f:StartSizing("BOTTOMRIGHT")
    end)
    g:SetScript("OnMouseUp", function()
        if not m.sizing then return end
        m.sizing = nil
        f:StopMovingOrSizing()
        local e = Entry(key, true)
        e.width, e.height = floor(f:GetWidth() + 0.5), floor(f:GetHeight() + 0.5)
        SaveDropSpot(m, key)
    end)
    m.grip = g
    return g
end

-- Turn a title bar (any frame) into a drag handle for a registered window
function CUI:MakeDragHandle(handle, key)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:HookScript("OnDragStart", function() CUI:StartWindowDrag(key) end)
    handle:HookScript("OnDragStop", function() CUI:StopWindowDrag(key) end)
end

function CUI:ResetMover(key)
    local m = self.movers[key]
    if not m then return end
    Layout()[key] = nil
    self:ApplyLayout(key)
    if panel then panel:RefreshAll() end
end

function CUI:ResetAllMovers()
    for _, key in ipairs(self.moverOrder) do
        Layout()[key] = nil
        self:ApplyLayout(key)
    end
    if panel then panel:RefreshAll() end
end

--------------------------------------------------------------------------------
-- The editor panel (built the first time layout mode opens)
--------------------------------------------------------------------------------
local function Current() return selected and CUI.movers[selected] end

-- One line of the panel: "Label        [-] [ 437 ] [+]". - and + change it by 1 (hold to keep going, with Shift by 10),
-- the mouse wheel over the line does the same, and the number takes exactly what you type.
local function NumberRow(parent, label, get, set, lo, hi, suffix)
    suffix = suffix or ""
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(332, 22)
    row:EnableMouse(true)
    row:EnableMouseWheel(true)
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetColorTexture(1, 1, 1, 0.045)
    row.hl:SetPoint("TOPLEFT", -6, 1)
    row.hl:SetPoint("BOTTOMRIGHT", 6, -1)
    row.hl:Hide()
    row.label = W.Text(row, 12, T.text)
    row.label:SetPoint("LEFT", 0, 0)
    row.label:SetText(label)

    local function Commit(v)
        v = min(hi, max(lo, floor(v + 0.5)))
        if v ~= get() then set(v) end
        row:Refresh()
    end
    local function Bump(dir) Commit(get() + dir * ((IsShiftKeyDown() or IsControlKeyDown()) and 10 or 1)) end

    local function Sign(kind, dir)
        local b = W.Button(row, 24, 20, "")
        b.glyph = W.Glyph(b, kind, 8, T.accent, 1.5)
        b.glyph:SetPoint("CENTER", 0, 0)
        local held
        b:HookScript("OnMouseDown", function(s, mouse)
            if mouse ~= "LeftButton" then return end
            row.box:ClearFocus()
            Bump(dir)
            held = 0
            s:SetScript("OnUpdate", function(_, elapsed)
                held = held + elapsed
                if held > 0.4 then held = 0.36; Bump(dir) end -- held down: about 25 a second
            end)
        end)
        local function Stop(s) s:SetScript("OnUpdate", nil) end
        b:HookScript("OnMouseUp", Stop)
        b:HookScript("OnHide", Stop)
        return b
    end

    local box = CreateFrame("EditBox", nil, row)
    row.box = box
    local plus = Sign("plus", 1)
    plus:SetPoint("RIGHT", 0, 0)
    box:SetSize(64, 20)
    box:SetPoint("RIGHT", plus, "LEFT", -4, 0)
    box:SetAutoFocus(false)
    box:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
    box:SetJustifyH("CENTER")
    box:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
    box:SetMaxLetters(8)
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    box.edges = W.Border(box, 1, T.line, "BORDER")
    Sign("minus", -1):SetPoint("RIGHT", box, "LEFT", -4, 0)

    box:SetScript("OnEditFocusGained", function(s) W.SetBorder(s.edges, T.glow); s:SetText(tostring(get())); s:HighlightText() end)
    box:SetScript("OnEditFocusLost", function(s) W.SetBorder(s.edges, T.line); s:HighlightText(0, 0); row:Refresh() end)
    box:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(s)
        local n = tonumber((s:GetText() or ""):match("%-?[%d%.]+") or "")
        s:ClearFocus()
        if n then Commit(n) end
    end)
    row:SetScript("OnMouseWheel", function(_, delta) Bump(delta > 0 and 1 or -1) end)
    row:SetScript("OnEnter", function(s) s.hl:Show() end)
    row:SetScript("OnLeave", function(s) s.hl:Hide() end)
    function row:Refresh() if not box:HasFocus() then box:SetText(tostring(get()) .. suffix) end end
    row:Refresh()
    return row
end

-- arrow keys move the selected box by 1, with Shift by 10 (hold to keep going). Every other key still reaches the game.
local ARROWS = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, 1 }, DOWN = { 0, -1 } }
local function WatchArrows(f)
    f:EnableKeyboard(true)
    f:SetPropagateKeyboardInput(true)
    local keys = CreateFrame("Frame", nil, f)
    local function Go(a)
        local n = IsShiftKeyDown() and 10 or 1
        Nudge(selected, a[1] * n, a[2] * n)
    end
    f:SetScript("OnKeyDown", function(self, key)
        local a = ARROWS[key]
        if not a or not selected or InCombatLockdown() then return end -- the game guards this switch in a fight
        self:SetPropagateKeyboardInput(false) -- the camera stays put
        C_Timer.After(0, function() if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end end)
        Go(a)
        local held = 0
        keys:SetScript("OnUpdate", function(s, elapsed)
            if not (IsKeyDown and IsKeyDown(key)) then s:SetScript("OnUpdate", nil) return end
            held = held + elapsed
            if held > 0.4 then held = 0.36; Go(a) end
        end)
    end)
    f:HookScript("OnHide", function() keys:SetScript("OnUpdate", nil) end)
end

local function BuildPanel()
    local f = CreateFrame("Frame", "CysUILayoutPanel", UIParent)
    f:SetSize(360, 300)
    f:SetPoint("TOP", UIParent, "TOP", 0, -90)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    W.Texture(f, "BACKGROUND", T.bg, 1):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local title = W.Text(f, 13, T.accent)
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Layout mode")
    local help = W.Text(f, 11, T.desc)
    help:SetPoint("TOPLEFT", 14, -32)
    help:SetWidth(332)
    help:SetJustifyV("TOP")
    help:SetText("Click a box, then move it with the arrow keys: 1 pixel, or 10 with Shift. Or drag it; hold Shift while dragging to turn snapping off.")
    WatchArrows(f)
    f.filter = W.Button(f, 200, 20, "")
    f.filter:SetPoint("TOPRIGHT", -14, -10)

    -- a small drop-down list of the groups
    local list = CreateFrame("Frame", nil, f)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    list:SetFrameLevel(f:GetFrameLevel() + 20)
    list:SetSize(200, #FILTERS * 22 + 6)
    list:SetPoint("TOPRIGHT", f.filter, "BOTTOMRIGHT", 0, -2)
    W.Texture(list, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
    W.Border(list, 1, T.border, "BORDER")
    list:Hide()
    list.rows = {}
    for i, fl in ipairs(FILTERS) do
        local row = W.Button(list, 192, 20, fl.name)
        row:SetPoint("TOPLEFT", 4, -3 - (i - 1) * 22)
        row:SetScript("OnClick", function()
            CysUIDB.layoutFilter = fl.id
            list:Hide()
            CUI:ApplyLayoutFilter()
        end)
        list.rows[fl.id] = row
    end
    list:SetScript("OnShow", function(self)
        for id, row in pairs(self.rows) do
            row:SetLabel((id == Filter() and "|cFFFFD100> |r" or "   ") .. FilterName(id))
        end
    end)
    f.filterList = list
    f.filter:SetScript("OnClick", function() list:SetShown(not list:IsShown()) end)
    f:HookScript("OnHide", function() list:Hide() end)
    f.name = W.Text(f, 12, T.text)
    f.name:SetPoint("TOPLEFT", 14, -80)

    -- minimize: shrink to the title bar (with Show and Done) so the screen is easier to see
    f.mini = W.Button(f, 22, 20, "-")
    f.mini:SetPoint("RIGHT", f.filter, "LEFT", -6, 0)
    f.mini:SetScript("OnClick", function()
        CysUIDB.layoutMinimized = not CysUIDB.layoutMinimized
        f:RefreshAll()
    end)
    f.mini:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(CysUIDB.layoutMinimized and "Show the full panel" or "Shrink the panel", 1, 1, 1)
        GameTooltip:Show()
    end)
    f.mini:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local function Edit(fn)
        local m = Current()
        if not m then return end
        local e = Entry(m.key, true)
        if not e.point then e.point, e.x, e.y = Position(m) end
        fn(e, m)
        if m.opts.onUserMove then m.opts.onUserMove() end
        CUI:ApplyLayout(m.key)
    end

    f.rows = {}
    f.pickRows = {}
    local function AddRow(label, get, set, lo, hi, suffix, applies)
        local row = NumberRow(f, label, get, set, lo, hi, suffix)
        row.applies = applies
        f.rows[#f.rows + 1] = row
    end
    -- current value of something for the selected element, rounded
    local function Num(fn)
        local m = Current()
        if not m then return 0 end
        return floor(fn(m) + 0.5)
    end

    -- pinned elements: X / Y are the gap from the spot they hang from
    local function Gap(m, i)
        local e, _, spot = Entry(m.key), AttachTarget(m)
        local field = i == 1 and "ax" or "ay"
        return (e and e[field]) or spot[4 + i]
    end
    AddRow("X position",
        function() return Num(function(m) if AttachTarget(m) then return Gap(m, 1) end local _, x = Position(m); return x end) end,
        function(v) Edit(function(e, m) if AttachTarget(m) then e.ax = v else e.x = v end end) end, -4000, 4000)
    AddRow("Y position",
        function() return Num(function(m) if AttachTarget(m) then return Gap(m, 2) end local _, _, y = Position(m); return y end) end,
        function(v) Edit(function(e, m) if AttachTarget(m) then e.ay = v else e.y = v end end) end, -4000, 4000)

    -- Attach to: the elements worth pinning to (unit frames, cooldown bars, resource / cast bars, action bars...)
    local function PickRow(label, options, get, set, applies)
        local row = CreateFrame("Frame", nil, f)
        row:SetSize(332, 22)
        row.label = W.Text(row, 12, T.text)
        row.label:SetPoint("LEFT", 0, 0)
        row.label:SetText(label)
        row.dd = W.Dropdown(row, 226, options, get, set)
        row.dd:SetPoint("RIGHT", 0, 0)
        function row:Refresh() self.dd:Refresh() end
        row.applies = applies
        f.pickRows[#f.pickRows + 1] = row -- laid out at the bottom, so their lists open below the panel
        return row
    end
    local targets = CUI:AttachTargets()
    local function Pinnable(m) return not IsLocked(m) end
    PickRow("Attach to", targets,
        function() local m = Current(); local e = m and Entry(m.key); return (e and e.attach) or "none" end,
        function(v)
            local m = Current()
            if not m then return end
            local e = Entry(m.key, true)
            if not e.point then e.point, e.x, e.y = Position(m) end
            if v == "none" then
                e.attach, e.ax, e.ay = nil, nil, nil
            elseif v == m.key then
                CUI:Print("An element can't be attached to itself.")
            else
                local was = e.attach
                e.attach = v
                if AttachTarget(m) then
                    GapFromHere(m) -- stays where it is until you pick a spot
                else
                    e.attach = was
                    CUI:Print("That would attach these elements to each other in a circle.")
                end
            end
            CUI:ApplyLayout(m.key)
            f:RefreshAll()
        end, Pinnable)
    local spotOptions = {}
    for _, s in ipairs(SPOTS) do spotOptions[#spotOptions + 1] = { s[1], s[2] } end
    PickRow("Where", spotOptions,
        function() local m = Current(); local e = m and Entry(m.key); return (e and e.spot) or DEFAULT_SPOT end,
        function(v)
            local m = Current()
            if not m then return end
            local e = Entry(m.key, true)
            e.spot, e.ax, e.ay = v, nil, nil -- snaps to the new spot with a small gap
            CUI:ApplyLayout(m.key)
            f:RefreshAll()
        end, function(m) return Pinnable(m) and AttachTarget(m) ~= nil end)
    AddRow("Width",
        function() return Num(function(m) local e = Entry(m.key); return (e and e.width) or m.defW end) end,
        function(v)
            local m = Current()
            if m then Edit(function(e) e.width = min(m.opts.maxW or 3000, max(m.opts.minW or 40, v)) end) end
        end, 0, 99999, "", function(m) return m.opts.resizable end)
    AddRow("Height",
        function() return Num(function(m) local e = Entry(m.key); return (e and e.height) or m.defH end) end,
        function(v)
            local m = Current()
            if m then Edit(function(e) e.height = min(m.opts.maxH or 600, max(m.opts.minH or 10, v)) end) end
        end, 0, 99999, "", function(m) return m.opts.resizable and not m.opts.keepSquare end)
    AddRow("Scale",
        function() local m = Current(); return m and floor(Scale(m) * 100 + 0.5) or 100 end,
        function(v) Edit(function(e) e.scale = v / 100 end) end, 50, 200, "%")

    -- up to 3 extra rows a module can add for its own element:
    --   opts.extras = { { label = "Buttons per row", get = fn, set = fn(v), min = 1, max = 12 }, ... }
    for i = 1, 3 do
        local function Extra() local mm = Current(); return mm and mm.opts.extras and mm.opts.extras[i] end
        local row = NumberRow(f, "", function() local x = Extra(); return x and tonumber(x.get()) or 0 end,
            function(v)
                local x = Extra()
                if x then x.set(max(x.min or -99999, min(x.max or 99999, v))) end
            end, -99999, 99999)
        row.extra = i
        row.applies = function() return Extra() ~= nil end
        f.rows[#f.rows + 1] = row
    end

    f.snap = W.Checkbox(f, "Snap to lines and other boxes when dragging", function() return CysUIDB.snap end,
        function(on) CysUIDB.snap = on end)

    f.showGrid = W.Checkbox(f, "Show grid lines near the box I move", function() return CysUIDB.showGrid ~= false end,
        function(on) CysUIDB.showGrid = on; if guides then guides:DrawGrid() end end)

    -- heading over the Attach to / Where rows: a small gold label and a thin line to the right edge
    f.attachHead = CreateFrame("Frame", nil, f)
    f.attachHead:SetSize(332, 14)
    local ahText = W.Text(f.attachHead, 11, T.accent)
    ahText:SetPoint("LEFT", 0, 0)
    ahText:SetText("Attach")
    local ahLine = W.Texture(f.attachHead, "ARTWORK", T.line)
    ahLine:SetHeight(1)
    ahLine:SetPoint("LEFT", ahText, "RIGHT", 8, 0)
    ahLine:SetPoint("RIGHT", 0, 0)
    f.attachHead:Hide()

    f.resetOne = W.Button(f, 110, 22, "Reset this one")
    f.resetOne:SetScript("OnClick", function() if selected then CUI:ResetMover(selected) end end)
    f.resetAll = W.Button(f, 90, 22, "Reset all")
    f.resetAll:SetScript("OnClick", function() CUI:ResetAllMovers() end)
    f.done = W.Button(f, 100, 24, "Done", true)
    f.done:SetScript("OnClick", function() CUI:SetLayoutMode(false) end)

    function f:RefreshAll()
        local m = Current()
        local small = CysUIDB.layoutMinimized and true or false
        self.mini:SetLabel(small and "+" or "-")
        help:SetShown(not small)
        self.name:SetShown(not small)
        self.snap:SetShown(not small)
        self.showGrid:SetShown(not small)
        self.resetOne:SetShown(not small)
        self.resetAll:SetShown(not small)
        if small then
            for _, row in ipairs(self.rows) do row:Hide() end
            for _, row in ipairs(self.pickRows) do row:Hide() end
            self.attachHead:Hide()
            self.done:ClearAllPoints(); self.done:SetPoint("TOPRIGHT", -14, -36)
            self:SetHeight(68)
            return
        end
        self.name:SetText(m and ("Editing: |cFFFFD100" .. m.label:gsub("\n", " ") .. "|r") or "|cFF777777Click a box to edit it.|r")
        local y = -106
        for _, row in ipairs(self.rows) do
            if m and (not row.applies or row.applies(m)) then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 14, y)
                if row.extra then row.label:SetText(m.opts.extras[row.extra].label) end
                row:Show()
                row:Refresh()
                y = y - 28
            else
                row:Hide()
            end
        end
        self.snap:ClearAllPoints()
        self.snap:SetPoint("TOPLEFT", 14, y - 6)
        self.snap:Refresh()
        self.showGrid:ClearAllPoints()
        self.showGrid:SetPoint("TOPLEFT", 14, y - 32)
        self.showGrid:Refresh()
        y = y - 66
        -- Attach to / Where sit at the bottom under their own heading
        local anyPick = false
        for _, row in ipairs(self.pickRows) do
            if m and (not row.applies or row.applies(m)) then anyPick = true end
        end
        self.attachHead:SetShown(anyPick)
        if anyPick then
            self.attachHead:ClearAllPoints()
            self.attachHead:SetPoint("TOPLEFT", 14, y + 4)
            y = y - 18
        end
        for _, row in ipairs(self.pickRows) do
            if anyPick and (not row.applies or row.applies(m)) then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 14, y)
                row:Show()
                row:Refresh()
                y = y - 28
            else
                row:Hide()
            end
        end
        if anyPick then y = y - 10 end
        self.resetOne:ClearAllPoints(); self.resetOne:SetPoint("TOPLEFT", 14, y)
        self.resetAll:ClearAllPoints(); self.resetAll:SetPoint("LEFT", self.resetOne, "RIGHT", 8, 0)
        self.done:ClearAllPoints(); self.done:SetPoint("TOPRIGHT", -14, y)
        self:SetHeight(-y + 40)
    end
    return f
end

local function BuildGuides()
    local g = CreateFrame("Frame", nil, UIParent)
    g:SetAllPoints(UIParent)
    g:SetFrameStrata("DIALOG")
    g:SetFrameLevel(1)
    g:Hide()

    -- the centre of the screen
    local v = W.Texture(g, "BACKGROUND", T.tint) -- tracks the Border color setting (gold / class / ...)
    v:SetAlpha(0.6)
    v:SetWidth(1)
    v:SetPoint("TOP"); v:SetPoint("BOTTOM")
    local h = W.Texture(g, "BACKGROUND", T.tint)
    h:SetAlpha(0.6)
    h:SetHeight(1)
    h:SetPoint("LEFT"); h:SetPoint("RIGHT")

    -- grid lines (every 8 snap steps), counted out from the centre
    g.grid = {}
    function g:DrawGrid()
        for _, t in ipairs(self.grid) do t:Hide() end
        if CysUIDB.showGrid == false then return end
        local stepX, stepY, nx, ny = GridSteps()
        local n = 0
        -- one screen pixel in UI units, so every line lands on a whole pixel and the spacing looks even
        local px = 1
        if GetPhysicalScreenSize then
            local _, ph = GetPhysicalScreenSize()
            if ph and ph > 0 then px = UIParent:GetHeight() / ph end
        end
        local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
        local function Line(vertical, off)
            n = n + 1
            local t = self.grid[n]
            if not t then
                t = W.Texture(self, "BACKGROUND", T.tint) -- grid lines take the Border color too
                self.grid[n] = t
            end
            t.vertical = vertical
            t:ClearAllPoints()
            -- two screen pixels thick, placed on whole pixels counted from the screen edge, so no line is ever dropped
            if vertical then
                local x = floor((sw / 2 + off) / px + 0.5) * px
                t.pos = x
                t:SetWidth(px * 2)
                t:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, 0)
                t:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, 0)
            else
                local y = floor((sh / 2 + off) / px + 0.5) * px
                t.pos = y
                t:SetHeight(px * 2)
                t:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, y)
                t:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, y)
            end
            t:SetAlpha(0) -- hidden until a box is dragged close to it (see Reveal)
            t:Show()
        end
        for i = 1, nx / 2 do Line(true, i * stepX); Line(true, -i * stepX) end
        for i = 1, ny / 2 do Line(false, i * stepY); Line(false, -i * stepY) end
    end

    -- the grid is hidden; lines fade in as the box being moved gets near them, and fade out again as it leaves
    function g:Reveal(mover)
        local l, r, t, b
        if mover then l, r, t, b = mover:GetLeft(), mover:GetRight(), mover:GetTop(), mover:GetBottom() end
        local stepX, stepY = GridSteps()
        for _, ln in ipairs(self.grid) do
            local a = 0
            if l and r and t and b and ln.pos then
                local lo, hi, reach
                if ln.vertical then lo, hi, reach = l, r, stepX * 1.25 else lo, hi, reach = b, t, stepY * 1.25 end
                local d = 0
                if ln.pos < lo then d = lo - ln.pos elseif ln.pos > hi then d = ln.pos - hi end
                if d < reach then a = 0.34 * (1 - d / reach) end
            end
            ln:SetAlpha(a)
        end
    end

    -- bright lines while a box lines up with something
    local function Mark()
        local t = W.Texture(g, "OVERLAY", { 0.3, 0.8, 1, 0.95 })
        t:Hide()
        return t
    end
    g.markV, g.markH = Mark(), Mark()
    local function Label()
        local fs = g:CreateFontString(nil, "OVERLAY")
        fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        fs:Hide()
        return fs
    end
    g.labelV, g.labelH = Label(), Label()

    function g:ShowAlign(al)
        local ax = al and al.x
        local ay = al and al.y
        if ax then
            local c = ax.center and { 0.3, 1, 0.4 } or { 0.3, 0.8, 1 }
            self.markV:SetColorTexture(c[1], c[2], c[3], 0.95)
            self.markV:SetWidth(1)
            self.markV:ClearAllPoints()
            self.markV:SetPoint("TOP", UIParent, "TOPLEFT", ax.pos, 0)
            self.markV:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", ax.pos, 0)
            self.markV:Show()
            self.labelV:ClearAllPoints()
            self.labelV:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", ax.pos + 4, 40)
            self.labelV:SetTextColor(c[1], c[2], c[3])
            self.labelV:SetText((ax.center and "Centered with " or "Lined up with ") .. ax.name)
            self.labelV:Show()
        else
            self.markV:Hide(); self.labelV:Hide()
        end
        if ay then
            local c = ay.center and { 0.3, 1, 0.4 } or { 0.3, 0.8, 1 }
            self.markH:SetColorTexture(c[1], c[2], c[3], 0.95)
            self.markH:SetHeight(1)
            self.markH:ClearAllPoints()
            self.markH:SetPoint("LEFT", UIParent, "BOTTOMLEFT", 0, ay.pos)
            self.markH:SetPoint("RIGHT", UIParent, "BOTTOMRIGHT", 0, ay.pos)
            self.markH:Show()
            self.labelH:ClearAllPoints()
            self.labelH:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 40, ay.pos + 4)
            self.labelH:SetTextColor(c[1], c[2], c[3])
            self.labelH:SetText((ay.center and "Centered with " or "Lined up with ") .. ay.name)
            self.labelH:Show()
        else
            self.markH:Hide(); self.labelH:Hide()
        end
    end
    g:DrawGrid()
    return g
end

--------------------------------------------------------------------------------
-- Layout mode on / off
--------------------------------------------------------------------------------
function CUI:SetLayoutMode(on)
    on = on and true or false
    if on == (self.layoutMode or false) then return end
    if on then
        if InCombatLockdown() then self:Print("You can't change the layout during combat."); return end
        if #self.moverOrder == 0 then self:Print("Nothing to move yet."); return end
    end
    self.layoutMode = on
    panel = panel or BuildPanel()
    guides = guides or BuildGuides()
        for _, key in ipairs(self.moverOrder) do self.movers[key].mover:SetShown(false) end
    guides:SetShown(on)
    panel:SetShown(on)
    self:ApplyLayoutFilter()
    if on then
        if CysUIConfigFrame then CysUIConfigFrame:Hide() end
        SelectMover(selected or self.moverOrder[1])
    elseif not InCombatLockdown() and not self.layoutClosedByCombat then
        -- back to the settings window every time layout mode is closed with Done
        if CysUIConfigFrame then CysUIConfigFrame:Show()
        elseif self.OpenConfig then self:OpenConfig() end
    end
    self.layoutClosedByCombat = nil
end

function CUI:ToggleLayout() self:SetLayoutMode(not self.layoutMode) end

-- leaving the layout editor open when combat starts would be asking for trouble
local combatWatcher = CreateFrame("Frame")
combatWatcher:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
combatWatcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then -- pinned elements that had to wait for the fight to end
        local wait = CUI.pinPending
        CUI.pinPending = nil
        for key in pairs(wait or {}) do CUI:ApplyLayout(key) end
        return
    end
    if CUI.layoutMode then
        CUI.layoutClosedByCombat = true
        CUI:SetLayoutMode(false)
        CUI:Print("Layout mode closed because combat started.")
    end
end)
