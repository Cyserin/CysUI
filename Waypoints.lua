--------------------------------------------------------------------------------
-- Cys's UI - Waypoints (a TomTom-style arrow)
--
--   * Alt + left-click anywhere on the world map to drop a waypoint.
--   * A small gold arrow shows which way to walk, how far it is and roughly how long it takes.
--   * /way 45.2 62.1 Some name     sets one in the zone you are in.
--   * /way Elwynn Forest 45 62     sets one in another zone; /way #1429 45 62 goes by the map's number.
--   * /way clear                   removes them all.   Right-click the arrow to clear the current one.
--   * Drag the arrow with the left mouse button to move it.
--   * Every waypoint is marked on the world map, the one you follow on the minimap too.
--   * The game's own map pin (and so every addon that sets it) and addons that talk to TomTom can use the arrow.
--
-- Settings: /cui -> Waypoints.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local WP = {}
local ARROW = "Interface\\AddOns\\CysUI\\Media\\Arrow"

local function AddonLoaded(name)
    local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return f and f(name) and true or false
end
CUI.Waypoints = WP

local floor, abs, sqrt, atan2, pi = math.floor, math.abs, math.sqrt, math.atan2 or function(y, x) return math.atan(y, x) end, math.pi

local function DB()
    CysUIDB.waypoints = CysUIDB.waypoints or {}
    local db = CysUIDB.waypoints
    if db.arrow == nil then db.arrow = true end
    if db.mapPin == nil then db.mapPin = true end
    if db.autoClear == nil then db.autoClear = true end
    if not db.clearAtV2 then db.clearAt = 5; db.clearAtV2 = true end
    if db.eta == nil then db.eta = true end
    if db.keep == nil then db.keep = true end
    if db.questie == nil then db.questie = false end
    if db.miniPin == nil then db.miniPin = true end
    if db.gamePin == nil then db.gamePin = true end
    if db.drag == nil then db.drag = true end
    -- Saved waypoints are per character (CysUICharDB); the old shared list is dropped so
    -- one toon's arrow no longer shows up on every other toon.
    db.points = nil
    return db
end

local function CharPoints()
    CysUICharDB = CysUICharDB or {}
    CysUICharDB.waypoints = CysUICharDB.waypoints or {}
    return CysUICharDB.waypoints
end

local frame, arrowTex, titleText, distText, etaText
local pins               -- the marks on the world map (HookWorldMap)
local points = {}        -- the waypoints, newest last
local follow             -- the one the arrow shows: the newest, and when that is gone the nearest one left

--------------------------------------------------------------------------------
-- Positions
--------------------------------------------------------------------------------
local function MapName(mapID)
    local info = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    return info and info.name or "?"
end

local function PlayerMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return nil end
    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    if not x or (x == 0 and y == 0) then return nil end
    return mapID, x, y
end

-- World position (in yards) of a map point. Returns instanceID, wx, wy, or nil.
local function World(mapID, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, instance, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if not ok or not pos then return nil end
    local wx, wy = pos:GetXY()
    return instance, wx, wy
end

-- How the map's east and south directions point in world coordinates (so any axis order works)
local axisCache = {}
local function Axes(mapID)
    local a = axisCache[mapID]
    if a ~= nil then return a or nil end
    local i0, x0, y0 = World(mapID, 0, 0)
    local i1, x1, y1 = World(mapID, 1, 0)
    local i2, x2, y2 = World(mapID, 0, 1)
    if i0 and i1 and i2 then
        a = { ex = x1 - x0, ey = y1 - y0, sx = x2 - x0, sy = y2 - y0, instance = i0 }
        a.el = a.ex * a.ex + a.ey * a.ey
        a.sl = a.sx * a.sx + a.sy * a.sy
        if a.el == 0 or a.sl == 0 then a = nil end
    end
    axisCache[mapID] = a or false
    return a
end

-- yards east, yards south and whether it is exact, from you to the point
local function Offset(wp)
    local pm, px, py = PlayerMap()
    if not pm then return nil end
    local axes = Axes(pm)
    if axes then
        local pi_, pwx, pwy = World(pm, px, py)
        local ti, twx, twy = World(wp.map, wp.x, wp.y)
        if pi_ and ti and pi_ == ti then
            local dx, dy = twx - pwx, twy - pwy
            local east = (dx * axes.ex + dy * axes.ey) / axes.el * sqrt(axes.el)
            local south = (dx * axes.sx + dy * axes.sy) / axes.sl * sqrt(axes.sl)
            return east, south, true
        end
        if pi_ and ti and pi_ ~= ti then return nil end
    end
    if pm == wp.map then -- no yard data: guess a typical zone size so the arrow still works
        return (wp.x - px) * 1000, (wp.y - py) * 700, false
    end
    return nil
end

--------------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------------
-- wp = { map, x, y, title, temp = not saved, quiet = the arrow leaves it alone, noPin = not on the world map,
--        clear = its own distance to clear at (0 = never), game = it is the game's own map pin }
local function Save()
    local db = DB()
    CysUICharDB = CysUICharDB or {}
    local out = {}
    if db.keep then
        for _, p in ipairs(points) do
            if not p.temp and not p.auto then out[#out + 1] = { map = p.map, x = p.x, y = p.y, title = p.title } end
        end
    end
    CysUICharDB.waypoints = out
end

local Refresh

local function Has(wp)
    for _, p in ipairs(points) do if p == wp then return true end end
    return false
end
-- the waypoint to show
local function Current()
    if follow and Has(follow) then return follow end
    follow = nil
    local best
    for _, p in ipairs(points) do
        if not p.quiet then
            local e, s = Offset(p)
            local d = e and e * e + s * s
            if d and (not best or d < best) then best, follow = d, p end
        end
    end
    if not follow then -- none in this area: the newest
        for i = #points, 1, -1 do if not points[i].quiet then follow = points[i] break end end
    end
    return follow
end
WP.Current = function() return Current() end

local function SameSpot(p, mapID, x, y) return p.map == mapID and abs(p.x - x) < 0.0005 and abs(p.y - y) < 0.0005 end

function WP:Add(mapID, x, y, title, silent, opts)
    if not (mapID and x and y) then return end
    if x > 1 or y > 1 then x, y = x / 100, y / 100 end
    if x < 0 or y < 0 or x > 1 or y > 1 then return end
    opts = opts or {}
    local game
    for i = #points, 1, -1 do -- same spot again: replace it
        if SameSpot(points[i], mapID, x, y) then game = game or points[i].game; table.remove(points, i) end
    end
    local wp = { map = mapID, x = x, y = y, title = (title and title ~= "") and title or nil,
        temp = opts.temp, quiet = opts.quiet, noPin = opts.noPin, clear = opts.clear, auto = opts.auto, game = opts.game or game }
    wp[1], wp[2], wp[3] = mapID, x, y -- how TomTom keeps them, for addons that look inside
    points[#points + 1] = wp
    if not wp.quiet then follow = wp end
    Save()
    Refresh()
    if not silent then
        CUI:Print(format("Waypoint set: %s (%.1f, %.1f)%s", MapName(mapID), x * 100, y * 100,
            wp.title and (" - " .. wp.title) or ""))
    end
    return wp
end

-- The game's own pin goes with its waypoint. Never in a fight or with the map open: the map would redraw its pins from
-- our code, and the game blocks that ("SetPassThroughButtons").
local function DropGamePin()
    if not (C_Map and C_Map.ClearUserWaypoint) or InCombatLockdown() then return end
    if WorldMapFrame and WorldMapFrame:IsShown() then return end
    pcall(C_Map.ClearUserWaypoint)
end

function WP:Remove(wp)
    local gone
    for i = #points, 1, -1 do
        if points[i] == wp then table.remove(points, i); gone = true end
    end
    if not gone then return end
    Save()
    Refresh()
    if wp.game then wp.game = nil; DropGamePin() end
end

function WP:Clear()
    local game
    for _, p in ipairs(points) do game = game or p.game end
    wipe(points)
    Save()
    Refresh()
    if game then DropGamePin() end
end

function WP:Follow(wp)
    if not Has(wp) then return end
    wp.quiet = nil
    follow = wp
    Refresh()
end

function WP:List() return points end

-- The game's own map pin: whoever sets it (you on the map, or an addon), the arrow follows it. There is only one, so a
-- new one takes the old one's place. A waypoint an addon also sent through TomTom at the same spot is the same one.
function WP.SyncGamePin()
    if not (C_Map and C_Map.GetUserWaypoint) then return end
    if not DB().gamePin then -- switched off: let go of it, the game keeps its pin
        for i = #points, 1, -1 do
            points[i].game = nil
            if points[i].auto then WP:Remove(points[i]) end
        end
        return
    end
    local old
    for _, p in ipairs(points) do if p.game then old = p end end
    local at = (not C_Map.HasUserWaypoint or C_Map.HasUserWaypoint()) and C_Map.GetUserWaypoint()
    local mapID, x, y
    if at and at.uiMapID and at.position then mapID = at.uiMapID; x, y = at.position:GetXY() end
    if old and not (x and SameSpot(old, mapID, x, y)) then
        old.game = nil -- it is gone or moved already, nothing to clear
        WP:Remove(old)
        old = nil
    end
    if old or not x then return end
    for _, p in ipairs(points) do
        if SameSpot(p, mapID, x, y) then p.game = true; WP:Follow(p) return end
    end
    WP:Add(mapID, x, y, nil, true, { auto = true, game = true })
end

--------------------------------------------------------------------------------
-- The arrow
--------------------------------------------------------------------------------
local function Distance(yards)
    return format("%d yd", yards + 0.5)
end

local function Time(sec)
    if sec >= 3600 then return format("%dh %dm", sec / 3600, (sec % 3600) / 60) end
    if sec >= 60 then return format("%d:%02d", sec / 60, sec % 60) end
    return format("%ds", sec)
end

local lastDist, lastTime, speed
local current

local function UpdateArrow()
    local wp = Current()
    if not wp then
        if WP.demo then
            arrowTex:SetVertexColor(1, 0.82, 0); arrowTex:SetRotation(0)
            titleText:SetText("Drag me"); distText:SetText("120 yd"); etaText:SetText("0:20")
        end
        return
    end
    if wp ~= current then current = wp; lastDist, lastTime, speed = nil, nil, nil end
    local east, south, exact = Offset(wp)
    WP.PlaceMini(wp, east, south)
    if not east then
        arrowTex:SetVertexColor(0.5, 0.5, 0.5)
        titleText:SetText(wp.title or MapName(wp.map))
        distText:SetText("not in this area")
        etaText:SetText("")
        return
    end
    local dist = sqrt(east * east + south * south)
    local db = DB()
    local clearAt = wp.clear or db.clearAt
    if db.autoClear and exact and clearAt > 0 and dist <= clearAt then
        CUI:Print("You have arrived" .. (wp.title and (": " .. wp.title) or "."))
        WP:Remove(wp)
        return
    end
    local bearing = atan2(east, -south)          -- clockwise from north
    local facing = GetPlayerFacing and GetPlayerFacing() or 0
    arrowTex:SetRotation(-(bearing + facing))
    -- close = green, far = gold
    if dist < 40 then arrowTex:SetVertexColor(0.3, 1, 0.3)
    elseif dist < 120 then arrowTex:SetVertexColor(1, 0.9, 0.2)
    else arrowTex:SetVertexColor(1, 0.82, 0) end
    titleText:SetText(wp.title or MapName(wp.map))
    distText:SetText((exact and "" or "~") .. Distance(dist))

    -- ETA from how fast you have actually been closing in
    local now = GetTime()
    if lastDist and now - lastTime >= 1 then
        local s = (lastDist - dist) / (now - lastTime)
        speed = speed and (speed * 0.7 + s * 0.3) or s
        lastDist, lastTime = dist, now
    elseif not lastDist then
        lastDist, lastTime = dist, now
    end
    if db.eta and speed and speed > 0.5 then
        etaText:SetText(Time(dist / speed))
    else
        etaText:SetText("")
    end
end

-- The waypoint on the minimap: on its spot, or at the edge pointing the way when it is further off.
local mini
function WP.PlaceMini(wp, east, south)
    local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
    if not (wp and east and radius and radius > 0 and Minimap and DB().miniPin) then
        if mini then mini:Hide() end
        return
    end
    if not mini then
        mini = CreateFrame("Frame", nil, Minimap)
        mini:SetSize(14, 14)
        mini:SetFrameLevel(Minimap:GetFrameLevel() + 8)
        mini.shadow = mini:CreateTexture(nil, "ARTWORK")
        mini.shadow:SetPoint("CENTER"); mini.shadow:SetSize(19, 19)
        mini.shadow:SetTexture(ARROW); mini.shadow:SetVertexColor(0, 0, 0, 0.9)
        mini.tex = mini:CreateTexture(nil, "OVERLAY")
        mini.tex:SetAllPoints(); mini.tex:SetTexture(ARROW); mini.tex:SetVertexColor(1, 0.82, 0)
    end
    local x, y = east / radius, -south / radius -- 1 = the edge
    if GetCVar and GetCVar("rotateMinimap") == "1" then
        local f = GetPlayerFacing and GetPlayerFacing() or 0
        local c, s = math.cos(-f), math.sin(-f)
        x, y = x * c - y * s, x * s + y * c
    end
    local far = GetMinimapShape and GetMinimapShape() == "SQUARE" or CUI:IsModuleEnabled("minimap")
    far = far and math.max(abs(x), abs(y)) or sqrt(x * x + y * y)
    local turn, lift = pi, 7 -- the tip stands on the spot
    if far > 0.92 then turn, lift = -atan2(x, y), 0; x, y = x / far * 0.92, y / far * 0.92 end
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", x * Minimap:GetWidth() / 2, y * Minimap:GetHeight() / 2 + lift)
    mini.tex:SetRotation(turn); mini.shadow:SetRotation(turn)
    mini:Show()
end

function Refresh()
    if not frame then return end
    local wp = Current()
    frame:SetShown((wp and DB().arrow or WP.demo) and true or false)
    if not wp or not DB().miniPin then WP.PlaceMini() end
    if pins then pins:Refresh() end
    if WP.OnChange then WP.OnChange() end
end

local function BuildArrow()
    frame = CreateFrame("Frame", "CysWaypointArrow", UIParent)
    frame:SetSize(120, 84)
    frame:SetFrameStrata("MEDIUM")
    frame:EnableMouse(true)
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            local wp = Current()
            if wp then WP:Remove(wp) end
        end
    end)
    frame:SetScript("OnEnter", function(s)
        local wp = Current()
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(wp and (wp.title or MapName(wp.map)) or "Waypoint arrow", 1, 0.82, 0)
        if wp then
            GameTooltip:AddLine(format("%s %.1f, %.1f", MapName(wp.map), wp.x * 100, wp.y * 100), 1, 1, 1)
            if #points > 1 then GameTooltip:AddLine((#points - 1) .. " more after this one", 0.7, 0.7, 0.7) end
        end
        GameTooltip:AddLine((DB().drag and "Drag to move. " or "") .. "Right-click to clear.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    arrowTex = frame:CreateTexture(nil, "ARTWORK")
    arrowTex:SetSize(34, 34)
    arrowTex:SetPoint("TOP", 0, -2)
    arrowTex:SetTexture(ARROW)
    arrowTex:SetVertexColor(1, 0.82, 0)

    titleText = W.Text(frame, 11, T.text, "CENTER")
    titleText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
    titleText:SetPoint("TOP", arrowTex, "BOTTOM", 0, -2)
    titleText:SetWidth(116)
    distText = W.Text(frame, 13, T.accent, "CENTER")
    distText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(13), "OUTLINE")
    distText:SetPoint("TOP", titleText, "BOTTOM", 0, -2)
    etaText = W.Text(frame, 10, T.desc, "CENTER")
    etaText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    etaText:SetPoint("TOP", distText, "BOTTOM", 0, -1)

    -- on a frame of its own: arriving and the minimap mark work with the arrow switched off too
    local acc, driver = 0, CreateFrame("Frame")
    driver:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.04 then return end
        acc = 0
        if #points > 0 or WP.demo then UpdateArrow() end
    end)

    CUI:RegisterMovable(frame, "waypoint", "Waypoint arrow", { point = "TOP", x = 0, y = -180, scalable = true })
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function() if DB().drag then GameTooltip:Hide(); CUI:StartWindowDrag("waypoint") end end)
    frame:SetScript("OnDragStop", function() CUI:StopWindowDrag("waypoint") end)
    frame:Hide()
end

--------------------------------------------------------------------------------
-- Pin on the world map + Alt+click
--------------------------------------------------------------------------------

local function MapID(map)
    if map.GetMapID then
        local ok, id = pcall(map.GetMapID, map)
        if ok and id then return id end
    end
    return map.mapID or (C_Map and C_Map.GetBestMapForUnit and nil)
end

local function FindCanvas(map)
    local scroll = map.ScrollContainer
    return (scroll and scroll.Child) or (map.GetCanvas and map:GetCanvas()) or WorldMapDetailFrame or WorldMapButton
end

local function HookWorldMap()
    local map = WorldMapFrame
    if not map or WP.hooked then return end
    local canvas = FindCanvas(map)
    if not canvas then WP.err = "no map canvas found"; return end
    WP.hooked = true
    WP.canvasName = canvas:GetName() or "Child"

    local function Cursor()
        local cx, cy = GetCursorPosition()
        local es = canvas:GetEffectiveScale()
        local l, t, w, h = canvas:GetLeft(), canvas:GetTop(), canvas:GetWidth(), canvas:GetHeight()
        if not (cx and l and t and w and h) or w == 0 or h == 0 or not es or es == 0 then return nil end
        return (cx / es - l) / w, (t - cy / es) / h
    end

    -- Alt + left-click is detected by watching the mouse while the map is open, so it does not depend
    -- on which frame the map puts on top.
    local wasDown = false
    local function Poll()
        local down = IsMouseButtonDown("LeftButton") and IsAltKeyDown()
        if down and not wasDown then
            local area = map.ScrollContainer or canvas
            -- (the old MouseIsOver() helper is gone on WoW Forever: ask the frame itself)
            local okOver, over = pcall(area.IsMouseOver, area)
            if okOver and over == true then
                local x, y = Cursor()
                local mapID = MapID(map)
                if x and y and mapID and x >= 0 and y >= 0 and x <= 1 and y <= 1 then
                    local ok, err = pcall(WP.Add, WP, mapID, x, y)
                    if not ok then CUI:Print("Waypoint failed: " .. tostring(err)) end
                end
            end
        end
        wasDown = down and true or false
    end
    WP.poll = Poll
    WP.Cursor, WP.canvas, WP.map = Cursor, canvas, map

    -- One mark per waypoint: big and white for the one you follow, small and gold for the others.
    pins = { list = {} }
    local function Mark(i)
        local p = CreateFrame("Frame", nil, map)
        p:SetFrameStrata("FULLSCREEN_DIALOG")
        p.shadow = p:CreateTexture(nil, "ARTWORK")
        p.shadow:SetPoint("CENTER", 0, 0)
        p.shadow:SetTexture(ARROW)
        p.shadow:SetVertexColor(0, 0, 0, 0.95)
        p.shadow:SetRotation(pi)
        p.tex = p:CreateTexture(nil, "OVERLAY")
        p.tex:SetAllPoints()
        p.tex:SetTexture(ARROW)
        p.tex:SetRotation(pi) -- point down at the spot
        p.label = p:CreateFontString(nil, "OVERLAY")
        p.label:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        p.label:SetPoint("LEFT", p, "RIGHT", 2, 0)
        p:Hide()
        pins.list[i] = p
        return p
    end
    -- where a waypoint is on the map that is open: also on the continent and on the map of a city inside the zone
    local function Spot(wp, mapID)
        if wp.map == mapID then return wp.x, wp.y end
        wp.spots = wp.spots or {}
        local s = wp.spots[mapID]
        if s == nil then
            s = false
            local instance, wx, wy = World(wp.map, wp.x, wp.y)
            if instance and C_Map.GetMapPosFromWorldPos then
                local ok, at, pos = pcall(C_Map.GetMapPosFromWorldPos, instance, CreateVector2D(wx, wy), mapID)
                if ok and at == mapID and pos then
                    local x, y = pos:GetXY()
                    if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then s = { x, y } end
                end
            end
            wp.spots[mapID] = s
        end
        if s then return s[1], s[2] end
    end
    local seen -- where the map's picture was last time: it moves when you zoom or drag it
    function pins:Refresh()
        local n = 0
        local mapID = map:IsShown() and DB().mapPin and #points > 0 and MapID(map)
        local cES = canvas:GetEffectiveScale()
        local l, t, w, h = canvas:GetLeft(), canvas:GetTop(), canvas:GetWidth(), canvas:GetHeight()
        if mapID and l and t and w and h and cES then
            local area = map.ScrollContainer or canvas
            local aES = area:GetEffectiveScale()
            local al, at, ar, ab = area:GetLeft(), area:GetTop(), area:GetRight(), area:GetBottom()
            local cur = Current()
            for _, wp in ipairs(points) do
                -- the game draws its own pin already
                local x, y
                if not wp.noPin and not wp.game and n < 40 then x, y = Spot(wp, mapID) end
                if x then
                    local sx, sy = (l + x * w) * cES, (t - y * h) * cES
                    -- zoomed in, it can be outside the part you see
                    if not al or (sx >= al * aES and sx <= ar * aES and sy >= ab * aES and sy <= at * aES) then
                        n = n + 1
                        local p, big = self.list[n] or Mark(n), wp == cur
                        local own = p:GetEffectiveScale()
                        p:SetFrameLevel(big and 210 or 200)
                        p:SetSize(big and 26 or 17, big and 26 or 17)
                        p.shadow:SetSize(big and 34 or 23, big and 34 or 23)
                        if big then p.tex:SetVertexColor(1, 1, 1); p.label:SetTextColor(1, 1, 1)
                        else p.tex:SetVertexColor(1, 0.82, 0); p.label:SetTextColor(0.85, 0.8, 0.65) end
                        p:ClearAllPoints()
                        p:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", sx / own, sy / own)
                        p.label:SetText(wp.title or "")
                        p:Show()
                    end
                end
            end
        end
        for i = n + 1, #self.list do self.list[i]:Hide() end
        self.shown = n
    end
    map:HookScript("OnShow", function() pins:Refresh() end)
    local acc = 0
    map:HookScript("OnUpdate", function(_, e)
        acc = acc + e
        Poll()
        if #points == 0 and pins.shown == 0 then return end
        local now = (canvas:GetLeft() or 0) + (canvas:GetTop() or 0) * 7 + (canvas:GetEffectiveScale() or 0) * 1013
        if acc > 0.2 or now ~= seen then acc, seen = 0, now; pins:Refresh() end
    end)
    pins:Refresh()
end

--------------------------------------------------------------------------------
-- /way
--------------------------------------------------------------------------------
-- a zone by its name: the whole name, else the only one that starts that way
local zones
local function ZoneID(name)
    if not zones then
        zones = {}
        local top = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local info = top and C_Map.GetMapInfo(top)
        while info and info.parentMapID and info.parentMapID > 0 do top = info.parentMapID; info = C_Map.GetMapInfo(top) end
        for _, m in ipairs(top and C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(top, 3, true) or {}) do -- 3 = zones and cities
            if m.name then zones[m.name:lower()] = zones[m.name:lower()] or m.mapID end
        end
        if not next(zones) then zones = nil return end
    end
    name = name:lower()
    if zones[name] then return zones[name] end
    local hit
    for n, id in pairs(zones) do
        if n:sub(1, #name) == name then if hit then return end hit = id end
    end
    return hit
end

local function Way(msg)
    msg = strtrim(msg or "")
    local lower = msg:lower()
    if lower == "clear" or lower == "reset" or lower == "off" then
        WP:Clear()
        CUI:Print("Waypoints cleared.")
        return
    end
    if lower == "debug" then
        CUI:Print(format("map frame: %s, hooked: %s, canvas: %s, points: %d, error: %s",
            tostring(WorldMapFrame ~= nil), tostring(WP.hooked), tostring(WP.canvasName), #points, tostring(WP.err)))
        if WP.map then
            local wp = Current()
            local l, t, w, h = WP.canvas:GetLeft(), WP.canvas:GetTop(), WP.canvas:GetWidth(), WP.canvas:GetHeight()
            CUI:Print(format("map shown: %s, map id: %s, waypoint map: %s, pins shown: %s, canvas: %s %s %s %s, cursor: %s",
                tostring(WP.map:IsShown()), tostring(WP.map.GetMapID and WP.map:GetMapID()), tostring(wp and wp.map),
                tostring(pins and pins.shown), tostring(l), tostring(t), tostring(w), tostring(h),
                tostring(select(1, WP.Cursor()))))
        end
        return
    end
    if msg == "" or lower == "help" then
        CUI:Print("/way 45.2 62.1 [name]  sets a waypoint in this zone.  /way Elwynn Forest 45 62  in another zone.  /way clear  removes them.  Alt+click the world map to drop one.")
        return
    end
    local mapID
    local id, rest = msg:match("^#(%d+)%s+(.+)$") -- /way #1429 45 62 Name, as guides write it
    if id then
        mapID, msg = tonumber(id), rest
        if not (C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)) then CUI:Print("There is no map with the number " .. id .. "."); return end
    else
        local zone, more = msg:match("^(%a[^%d]-)%s+(%d+%.?%d*[%s,]+%d+.*)$")
        if zone then
            mapID, msg = ZoneID(zone), more
            if not mapID then CUI:Print("I don't know a zone called " .. zone .. "."); return end
        end
    end
    local x, y, name = msg:match("^(%d+%.?%d*)[%s,]+(%d+%.?%d*)%s*(.*)$")
    x, y = tonumber(x), tonumber(y)
    if not (x and y) then
        CUI:Print("Try: /way 45.2 62.1 Name   (or /way clear)")
        return
    end
    mapID = mapID or C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapID then CUI:Print("I can't tell which zone you're in."); return end
    if x > 100 or y > 100 then CUI:Print("Coordinates go from 0 to 100."); return end
    WP:Add(mapID, x / 100, y / 100, name)
end

--------------------------------------------------------------------------------
-- Optional: answer other addons that talk to TomTom (Questie). Off by default.
--------------------------------------------------------------------------------
local function InstallTomTom()
    if _G.TomTom or AddonLoaded("TomTom") then return end
    local TT = {}
    local function Parse(...)
        local a = { ... }
        if a[1] == TT then table.remove(a, 1) end
        local mapID, x, y, opts = a[1], a[2], a[3], a[4]
        if type(mapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
        if x > 1 or y > 1 then x, y = x / 100, y / 100 end
        return mapID, x, y, type(opts) == "table" and opts or {}
    end
    function TT:AddWaypoint(...)
        local mapID, x, y, opts = Parse(TT, ...)
        if not mapID then return nil end
        return WP:Add(mapID, x, y, opts.title, true, {
            temp = opts.persistent == false or nil, quiet = opts.crazy == false or nil, noPin = opts.world == false or nil,
            clear = type(opts.cleardistance) == "number" and opts.cleardistance or nil,
        })
    end
    function TT:AddWaypointToCurrentZone(x, y, title)
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        if mapID then return TT:AddWaypoint(mapID, x / 100, y / 100, { title = title }) end
    end
    function TT:RemoveWaypoint(uid) if type(uid) == "table" then WP:Remove(uid) end end
    function TT:ClearWaypoint(uid) TT:RemoveWaypoint(uid) end
    function TT:IsValidWaypoint(uid) return type(uid) == "table" and Has(uid) end
    function TT:WaypointExists(mapID, x, y, title)
        for _, p in ipairs(points) do
            if type(x) == "number" and type(y) == "number" and SameSpot(p, mapID, x, y) and (title == nil or p.title == title) then return true end
        end
        return false
    end
    function TT:SetCrazyArrow(uid, _, title)
        if type(uid) ~= "table" or not Has(uid) then return end
        if type(title) == "string" and title ~= "" then uid.title = title end
        WP:Follow(uid)
    end
    function TT:IsCrazyArrowEmpty() return Current() == nil end
    function TT:ClearCrazyArrowPoint(remove)
        local wp = Current()
        if not wp then return end
        if remove then WP:Remove(wp) else wp.quiet = true; follow = nil; Refresh() end
    end
    function TT:SetClosestWaypoint() follow = nil; Refresh() end
    function TT:GetDistanceToWaypoint(uid)
        if type(uid) ~= "table" or not uid.map then return nil end
        local east, south = Offset(uid)
        return east and sqrt(east * east + south * south) or nil
    end
    _G.TomTom = TT
end

--------------------------------------------------------------------------------
-- Enable
--------------------------------------------------------------------------------
function WP.Enable()
    local db = DB()
    if db.keep then
        for _, p in ipairs(CharPoints()) do
            if p.map and p.x and p.y then points[#points + 1] = { map = p.map, x = p.x, y = p.y, title = p.title } end
        end
    end
    follow = points[#points]
    BuildArrow()
    Refresh()

    if not AddonLoaded("TomTom") then
        SLASH_CYSWAY1 = "/way"
        SLASH_CYSWAY2 = "/cway"
        SlashCmdList["CYSWAY"] = Way
    else
        SLASH_CYSWAY1 = "/cway"
        SlashCmdList["CYSWAY"] = Way
    end

    if db.questie then InstallTomTom() end

    local function TryHook()
        if WP.hooked or not WorldMapFrame then return end
        local ok, err = pcall(HookWorldMap)
        if not ok then WP.hooked = false; WP.err = err; CUI:Print("Waypoints: world map hookup failed: " .. tostring(err)) end
    end
    TryHook()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_LOADED")
    ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    pcall(ev.RegisterEvent, ev, "USER_WAYPOINT_UPDATED")
    C_Timer.After(2, WP.SyncGamePin) -- the pin that was there before a /reload
    ev:SetScript("OnEvent", function(_, e)
        if e == "USER_WAYPOINT_UPDATED" then WP.SyncGamePin(); return end
        if e == "ZONE_CHANGED_NEW_AREA" then wipe(axisCache); return end
        TryHook()
    end)
end

CUI:RegisterModule({
    key = "waypoints",
    name = "Waypoints",
    addon = "CysUI",
    desc = "A TomTom-style arrow: Alt+click the world map (or type /way 45 62) and an arrow shows the way, the distance and the time left. Drag it where you want it.",
    onEnable = WP.Enable,
    open = function() CUI:OpenConfig("Waypoints") end,
})

CUI:RegisterPage("Waypoints", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Waypoints", width):SetPoint("TOPLEFT", 0, -4)

    local how = W.Text(page, 12, T.text)
    how:SetPoint("TOPLEFT", 4, -34)
    how:SetWidth(width - 8)
    how:SetJustifyV("TOP")
    how:SetSpacing(3)
    how:SetText("|cFFFFD100Alt + left-click|r the world map to set a waypoint, or type |cFFFFD100/way 45.2 62.1 Name|r. "
        .. "Drag the arrow to move it, right-click to clear it. |cFFFFD100/way clear|r clears everything.")

    local y = -84
    local function Check(label, key, after)
        local c = W.Checkbox(page, label, function() return db[key] end, function(on) db[key] = on; if after then after() end end)
        c:SetPoint("TOPLEFT", 4, y)
        y = y - 26
        return c
    end
    Check("Show the arrow", "arrow", Refresh)
    Check("Drag the arrow with the mouse", "drag")
    local show = W.Button(page, 200, 22, "Show the arrow to move it")
    show:SetPoint("TOPLEFT", 4, y)
    y = y - 30
    local function Demo(on)
        WP.demo = on or nil
        show:SetLabel(on and "Done moving" or "Show the arrow to move it")
        Refresh()
    end
    show:SetScript("OnClick", function() Demo(not WP.demo) end)
    page:HookScript("OnHide", function() if WP.demo then Demo(false) end end)
    Check("Mark waypoints on the world map", "mapPin", Refresh)
    Check("Mark the waypoint on the minimap", "miniPin", Refresh)
    Check("Follow the game's own map pin", "gamePin", function() WP.SyncGamePin() end)
    Check("Show the time left", "eta")
    Check("Clear a waypoint when I get there", "autoClear")
    Check("Remember waypoints after I log out", "keep", Save)
    local stepOpts = {}
    for _, v in ipairs({ 3, 5, 10, 20, 40 }) do stepOpts[#stepOpts + 1] = { v, v .. " yd" } end
    local arrive = W.Dropdown(page, 300, stepOpts, function() return db.clearAt end,
        function(v) db.clearAt = v end, "Clear it when I'm within: ")
    arrive:SetPoint("TOPLEFT", 4, y)
    y = y - 30
    local q = Check("Answer other addons' TomTom requests, like Questie's (reload)", "questie")

    local list = W.Text(page, 12, T.accent)
    list:SetPoint("TOPLEFT", 4, y - 8)
    list:SetText("Your waypoints")
    local rows = {}
    local rowTop = y - 32
    local function Rebuild()
        for _, r in ipairs(rows) do r:Hide() end
        local pts = WP:List()
        if #pts == 0 then
            rows.empty = rows.empty or W.Text(page, 11, T.desc)
            rows.empty:ClearAllPoints()
            rows.empty:SetPoint("TOPLEFT", 4, rowTop)
            rows.empty:SetText("None yet.")
            rows.empty:Show()
        elseif rows.empty then
            rows.empty:Hide()
        end
        for i = #pts, math.max(1, #pts - 7), -1 do
            local wp = pts[i]
            local n = #pts - i + 1
            local row = rows[n]
            if not row then
                row = CreateFrame("Frame", nil, page)
                row:SetSize(width - 8, 22)
                row.text = W.Text(row, 12, T.text)
                row.text:SetPoint("LEFT", 0, 0)
                row.btn = W.Button(row, 70, 20, "Remove")
                row.btn:SetPoint("RIGHT", 0, 0)
                row.go = W.Button(row, 70, 20, "Follow")
                row.go:SetPoint("RIGHT", row.btn, "LEFT", -6, 0)
                rows[n] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 4, rowTop - (n - 1) * 24)
            row.text:SetText(format("%s %.1f, %.1f%s", MapName(wp.map), wp.x * 100, wp.y * 100,
                wp.title and (" - " .. wp.title) or ""))
            row.text:SetTextColor(unpack(wp == Current() and T.accent or T.text))
            row.go:SetShown(wp ~= Current())
            row.go:SetScript("OnClick", function() WP:Follow(wp) end)
            row.btn:SetScript("OnClick", function() WP:Remove(wp); Rebuild() end)
            row:Show()
        end
    end
    Rebuild()

    local clear = W.Button(page, 130, 22, "Clear all")
    clear:SetPoint("TOPLEFT", 4, rowTop - 8 * 24 - 8)
    clear:SetScript("OnClick", function() WP:Clear(); Rebuild() end)
    page:HookScript("OnShow", Rebuild)
    WP.OnChange = function() if page:IsVisible() then Rebuild() end end
    page.contentHeight = 740
end)
