--------------------------------------------------------------------------------
-- Cys's UI - Minimap
--
-- Restyles Blizzard's minimap (it doesn't replace it, so tracking, mail, battlefield and
-- the rest keep working):
--   * a square map with a flat gold edge, the round art and zoom buttons gone
--   * the zone name inside the map's top edge, or in a bar above it (colored by zone type, click for the world map)
--   * coordinates on the map
--   * mouse-wheel zoom
--   * movable and resizable with layout mode (/cui layout); it stays square
--
-- Every step is guarded, and the whole module can be switched off under /cui > Modules.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local format, floor, max, min = string.format, math.floor, math.max, math.min

local MM = {}
CUI.Minimap = MM

local function DB() return CysUIDB.minimap end

local hidden = CreateFrame("Frame")
hidden:Hide()

-- Park a Blizzard frame / texture where it can never be shown again.
local function Kill(obj)
    if not obj then return end
    if obj.UnregisterAllEvents then pcall(obj.UnregisterAllEvents, obj) end
    if obj.SetParent then obj:SetParent(hidden) end
    if obj.Hide then obj:Hide() end
end

-- The round-minimap decorations (names differ a little between client versions)
local DECORATIONS = { "MinimapBorder", "MinimapBorderTop", "MinimapZoomIn", "MinimapZoomOut",
                      "MiniMapWorldMapButton", "MinimapToggleButton", "MinimapZoneTextButton",
                      "MinimapCompassTexture", "GameTimeFrame" }

-- Status icons keep working but move to tidy spots on the square map's edges, all the same
-- size. { frame name, corner, x, y }. Several icons share the left edge, stacked top to bottom.
local ICON_SIZE = 22
local ICONS = {
    { "MiniMapTrackingFrame",      "TOPLEFT",      3,  -3 },
    { "MiniMapTracking",           "TOPLEFT",      3,  -3 },
    { "QueueStatusMinimapButton",  "TOPLEFT",      3, -28 },
    { "MiniMapLFGFrame",           "TOPLEFT",      3, -28 },
    { "MiniMapMeetingStoneFrame",  "TOPLEFT",      3, -28 },
    { "MiniMapBattlefieldFrame",   "BOTTOMRIGHT", -3,   3 },
}

local ZONE_COLORS = {
    sanctuary = { 0.41, 0.8, 0.94 }, friendly = { 0.3, 0.85, 0.4 }, contested = { 1, 0.62, 0.26 },
    hostile = { 0.9, 0.2, 0.2 }, combat = { 0.9, 0.2, 0.2 }, arena = { 0.9, 0.2, 0.2 },
}

local zoneBar, coordsText, zoneShade

--------------------------------------------------------------------------------
-- Right-click tracking menu
--
-- Tracking uses the newer tracking list (C_Minimap tracking types). The fallback, for tracking that is a
-- spell (Find Herbs, Track Beasts...), makes each row one of the game's secure spell buttons: your click casts it.
--------------------------------------------------------------------------------
local TRACKING_SPELLS = {
    2383, 2580, 2481,                       -- Find Herbs, Find Minerals, Find Treasure (Dwarf)
    1494, 19883, 19884, 19885, 19880,       -- Hunter: Beasts, Humanoids, Undead, Hidden, Elementals
    19878, 19882, 19879,                    -- Hunter: Demons, Giants, Dragonkin
    5225, 5502, 5500,                       -- Druid Track Humanoids (cat), Paladin Sense Undead, Warlock Sense Demons
}

local trackMenu
local function CloseTracking() if trackMenu then trackMenu:Hide() end end

local function MenuRow(parent, secure)
    local b = CreateFrame("Button", nil, parent, secure and "SecureActionButtonTemplate" or nil)
    b:SetSize(200, 22)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b.hl = W.Texture(b, "BACKGROUND", { T.brand[1], T.brand[2], T.brand[3], 0.18 })
    b.hl:SetAllPoints()
    b.hl:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", 6, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.text = W.Text(b, 12, T.text)
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    b.check = W.Text(b, 12, T.accent, "RIGHT")
    b.check:SetPoint("RIGHT", -8, 0)
    b:SetScript("OnEnter", function(s) s.hl:Show() end)
    b:SetScript("OnLeave", function(s) s.hl:Hide() end)
    return b
end

local function OpenTracking(anchor)
    if InCombatLockdown() then CUI:Print("Tracking can be changed once combat ends.") return end
    if not trackMenu then
        trackMenu = CreateFrame("Frame", "CysUITrackingMenu", UIParent)
        trackMenu:SetFrameStrata("DIALOG")
        trackMenu:SetClampedToScreen(true)
        trackMenu:EnableMouse(true)
        W.Texture(trackMenu, "BACKGROUND", T.bg):SetAllPoints()
        W.Border(trackMenu, 1, T.border, "BORDER")
        trackMenu.title = W.Text(trackMenu, 12, T.accent)
        trackMenu.title:SetPoint("TOPLEFT", 10, -8)
        trackMenu.title:SetText("Tracking")
        trackMenu.rows = {}
        trackMenu:Hide()
        tinsert(UISpecialFrames, "CysUITrackingMenu") -- Escape closes it
        -- a click anywhere else closes it
        local watch = CreateFrame("Frame")
        pcall(watch.RegisterEvent, watch, "GLOBAL_MOUSE_DOWN")
        watch:SetScript("OnEvent", function()
            if trackMenu:IsShown() and not trackMenu:IsMouseOver() and not Minimap:IsMouseOver() then
                C_Timer.After(0.05, CloseTracking)
            end
        end)
    end
    for _, r in pairs(trackMenu.rows) do r:Hide() end

    local entries = {}
    local CM = C_Minimap
    local current = GetTrackingTexture and GetTrackingTexture()
    -- spell tracking (Find Herbs, Track Beasts...): cast through secure rows
    if CancelTrackingBuff then
        entries[#entries + 1] = { name = "None", icon = "Interface\\Minimap\\Tracking\\None", active = current == nil,
            click = function() CancelTrackingBuff() end }
        for _, id in ipairs(TRACKING_SPELLS) do
            if (IsPlayerSpell and IsPlayerSpell(id)) or (IsSpellKnown and IsSpellKnown(id)) then
                local name, _, icon = GetSpellInfo(id)
                if name then
                    entries[#entries + 1] = { name = name, icon = icon, spell = name, active = current == icon }
                end
            end
        end
    end
    -- the game's own tracking list, on clients that have one (mailbox, trainers, flight masters,
    -- innkeepers, auctioneers, banks...): every type it offers, switched on and off like Blizzard's menu
    if CM and CM.GetNumTrackingTypes then
        local ok, count = pcall(CM.GetNumTrackingTypes)
        local town = {}
        for i = 1, (ok and count or 0) do
            local info = CM.GetTrackingInfo(i)
            -- spell types are already listed above when the client tracks with spells
            if info and not (CancelTrackingBuff and info.type == "spell") then
                town[#town + 1] = { name = info.name, icon = info.texture, active = info.active,
                    click = function() CM.SetTracking(i, not info.active) end }
            end
        end
        table.sort(town, function(a, b) return (a.name or "") < (b.name or "") end)
        if #town > 0 and not CancelTrackingBuff then
            table.insert(entries, 1, { name = "Uncheck all", icon = "Interface\\Minimap\\Tracking\\None", active = false,
                click = function() if CM.ClearAllTracking then CM.ClearAllTracking() end end })
        end
        for _, e in ipairs(town) do entries[#entries + 1] = e end
    end

    local y = -28
    local width = 200
    for i, e in ipairs(entries) do
        -- secure rows and plain rows are kept apart (a button can't switch between the two)
        local key = e.spell and ("s" .. i) or ("p" .. i)
        trackMenu.rows[key] = trackMenu.rows[key] or MenuRow(trackMenu, e.spell ~= nil)
        local r = trackMenu.rows[key]
        r.icon:SetTexture(e.icon)
        r.text:SetText(e.name)
        r.check:SetText(e.active and "on" or "")
        if e.spell then
            r:SetAttribute("type", "spell")
            r:SetAttribute("spell", e.spell)
            if not r.cysHooked then
                r.cysHooked = true
                r:HookScript("PostClick", function() C_Timer.After(0.05, CloseTracking) end)
            end
        else
            r:SetScript("OnClick", function() e.click(); CloseTracking() end)
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 4, y)
        width = math.max(width, r.text:GetStringWidth() + 70)
        r:Show()
        y = y - 22
    end
    if #entries <= 1 then
        local r = trackMenu.rows.none or MenuRow(trackMenu, false)
        trackMenu.rows.none = r
        r.icon:SetTexture(nil)
        r.text:SetText("You don't know any tracking yet")
        r.check:SetText("")
        r:SetScript("OnClick", CloseTracking)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 4, y)
        r:Show()
        y = y - 22
    end
    for _, r in pairs(trackMenu.rows) do if r:IsShown() then r:SetWidth(width - 8) end end
    trackMenu:SetSize(width, -y + 6)
    trackMenu:ClearAllPoints()
    local cx, cy = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    trackMenu:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", cx / s, cy / s)
    trackMenu:Show()
end

--------------------------------------------------------------------------------
-- Readouts
--------------------------------------------------------------------------------
function MM:UpdateZone()
    if not (zoneBar and zoneBar:IsShown()) then return end
    local text = (GetMinimapZoneText and GetMinimapZoneText()) or GetZoneText() or ""
    local pvp = GetZonePVPInfo and GetZonePVPInfo()
    local c = ZONE_COLORS[pvp or ""] or T.accent
    zoneBar.text:SetText(text)
    zoneBar.text:SetTextColor(c[1], c[2], c[3])
    -- inside the map a long name gets a little smaller, then takes a second line
    local size = zoneBar.cysInside and 12 or 11
    local room = zoneBar:GetWidth() - 8
    zoneBar.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "")
    while size > 10 and zoneBar.text:GetUnboundedStringWidth() > room do
        size = size - 1
        zoneBar.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(size), "")
    end
end

function MM:UpdateCoords()
    if not (coordsText and coordsText:IsShown()) then return end
    local text = ""
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local mapID = C_Map.GetBestMapForUnit("player")
        local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
        if pos then
            local x, y = pos:GetXY()
            if x and y and (x > 0 or y > 0) then text = format("%.1f, %.1f", x * 100, y * 100) end
        end
    end
    coordsText:SetText(text)
end

function MM:ApplyClock()
    -- Blizzard's own clock under the map (the Info Bar has one)
    local clock = _G.TimeManagerClockButton
    if clock then
        local show = DB().clock and true or false
        clock:SetAlpha(show and 1 or 0)
        clock:EnableMouse(show)
    end
end

-- the zone name sits inside the map (between the corner icons) or in a strip above it. The bar is a secure button, so
-- it only moves out of combat.
function MM:PlaceZone()
    if not zoneBar then return end
    if zoneBar.cysSecure and InCombatLockdown() then self.zonePending = true return end
    local inside = DB().zoneSpot ~= "above"
    zoneBar.cysInside = inside
    zoneBar:ClearAllPoints()
    zoneBar.text:ClearAllPoints()
    if inside then
        zoneBar:SetPoint("TOPLEFT", self.holder, "TOPLEFT", 27, -3)
        zoneBar:SetPoint("TOPRIGHT", self.holder, "TOPRIGHT", -27, -3)
        zoneBar:SetFrameStrata(Minimap:GetFrameStrata())
        zoneBar:SetFrameLevel(Minimap:GetFrameLevel() + 6)
        zoneBar.text:SetPoint("TOPLEFT", 4, -4)
        zoneBar.text:SetPoint("TOPRIGHT", -4, -4)
    else
        zoneBar:SetPoint("BOTTOMLEFT", self.holder, "TOPLEFT", 0, 3)
        zoneBar:SetPoint("BOTTOMRIGHT", self.holder, "TOPRIGHT", 0, 3)
        zoneBar.text:SetPoint("LEFT", 4, 0)
        zoneBar.text:SetPoint("RIGHT", -4, 0)
    end
    zoneBar.text:SetWordWrap(inside)
    if zoneBar.text.SetMaxLines then zoneBar.text:SetMaxLines(inside and 2 or 1) end
    zoneBar.bg:SetShown(not inside)
    zoneBar.line:SetShown(not inside)
    if zoneShade then zoneShade:SetShown(inside and DB().zoneText and true or false) end
end

function MM:Apply()
    local db = DB()
    self:ApplyClock()
    if zoneBar and not (zoneBar.cysSecure and InCombatLockdown()) then zoneBar:SetShown(db.zoneText and true or false) end
    self:PlaceZone()
    if self.UpdateMail then self:UpdateMail() end
    if coordsText then coordsText:SetShown(db.coords and true or false) end
    self:UpdateZone()
    self:UpdateCoords()
end

--------------------------------------------------------------------------------
-- Start-up
--------------------------------------------------------------------------------
local function Step(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then CUI:Print("|cFFFF9F43Minimap: " .. label .. " skipped (" .. tostring(err) .. ")|r") end
end

function MM.Enable()
    if not Minimap then return end
    local size = 180 -- same width as the info bar under it

    -- our own holder so the map can be moved and resized by layout mode
    local holder = CreateFrame("Frame", "CysUIMinimap", UIParent)
    holder:SetSize(size, size)
    MM.holder = holder

    Step("square map", function()
        Minimap:SetParent(holder)
        Minimap:ClearAllPoints()
        Minimap:SetPoint("CENTER", holder, "CENTER", 0, 0)
        Minimap:SetSize(size, size)
        Minimap:SetMaskTexture("Interface\\ChatFrame\\ChatFrameBackground") -- square
    end)
    Step("layout", function()
        CUI:RegisterMovable(holder, "minimap", "Minimap", {
            point = "TOPRIGHT", x = -24, y = -28,
            resizable = true, keepSquare = true, minW = 100, maxW = 320,
            onResize = function(_, w)
                Minimap:SetSize(w, w)
                -- the game keeps drawing the map at the old size until it is nudged (the black edge)
                if C_Timer and Minimap.GetZoom then
                    C_Timer.After(0.05, function()
                        local z = Minimap:GetZoom()
                        Minimap:SetZoom(z > 0 and z - 1 or z + 1)
                        Minimap:SetZoom(z)
                    end)
                end
            end,
        })
    end)

    for _, name in ipairs(DECORATIONS) do Step(name, Kill, _G[name]) end
    -- leftover Blizzard art: the cluster frame behind the old zone bar and the minimap backdrop
    Step("cluster art", function()
        for _, parent in ipairs({ MinimapCluster, MinimapBackdrop }) do
            if parent and parent.GetRegions then
                for _, region in ipairs({ parent:GetRegions() }) do
                    if region.Hide then region:Hide() end
                end
            end
        end
        if MinimapCluster then
            for _, k in ipairs({ "BorderTop", "ZoneTextButton", "Background", "Border" }) do Kill(MinimapCluster[k]) end
        end
        Kill(_G.MinimapZoneText)
    end)
    for _, icon in ipairs(ICONS) do
        local f = _G[icon[1]]
        if f then
            Step(icon[1], function()
                f:ClearAllPoints()
                f:SetPoint(icon[2], Minimap, icon[2], icon[3], icon[4])
                -- one size for every status icon, above the map's own gold edge
                local w = f:GetWidth()
                if w and w > 0 then f:SetScale(max(0.4, min(1.2, ICON_SIZE / w))) end
                f:SetFrameStrata(Minimap:GetFrameStrata())
                f:SetFrameLevel(Minimap:GetFrameLevel() + 8)
            end)
        end
    end

    -- WoW Forever: the tracking button and the Addon Compartment (the numbered AddOns button) sit inside the
    -- map's top corners instead of floating beside it. Blizzard re-anchors them on its own layout, so put them
    -- back whenever that happens. Only position and size change.
    local FOREVER_ICONS = {
        { function() return MinimapCluster and (MinimapCluster.Tracking or MinimapCluster.TrackingFrame) end, "TOPLEFT", 3, -3 },
        { function() return _G.AddonCompartmentFrame end, "TOPRIGHT", -3, -28 },
        -- the day / night indicator: Blizzard puts it on the round map's top-right edge, which is now under
        -- our square map
        { function() return MinimapCluster and MinimapCluster.DielFrame end, "BOTTOMRIGHT", -3, 3 },
    }
    for _, icon in ipairs(FOREVER_ICONS) do
        local okF, f = pcall(icon[1])
        if okF and f and f.SetPoint then
            Step("forever icon", function()
                local placing = false
                local function Place()
                    if placing or InCombatLockdown() then return end
                    placing = true
                    f:ClearAllPoints()
                    f:SetPoint(icon[2], Minimap, icon[2], icon[3], icon[4])
                    f:SetFrameStrata(Minimap:GetFrameStrata())
                    f:SetFrameLevel(Minimap:GetFrameLevel() + 8)
                    placing = false
                end
                local w = f:GetWidth()
                if w and w > 0 then f:SetScale(max(0.4, min(1.2, ICON_SIZE / w))) end
                Place()
                hooksecurefunc(f, "SetPoint", function() if not placing then C_Timer.After(0, Place) end end)
            end)
        end
    end

    -- WoW Forever: the queue icon (the green LFG / battleground eye). Blizzard draws it big and Edit Mode parks it
    -- by the micro menu, where it overlapped the minimap button. It now sits in the map's right column, under
    -- the Addon Compartment, at the same size as the other corner icons. Edit Mode re-anchors it on its own
    -- layout, so put it back whenever that happens (as with the tracking button above).
    if _G.QueueStatusButton then
        Step("queue icon", function()
            local q = _G.QueueStatusButton
            -- The eye is an Edit Mode system: its own SetPoint / ClearAllPoints / SetScale are Blizzard overrides
            -- that flag Edit Mode's layout pass (calling them from here taints it). The frame type's raw methods
            -- move it cleanly, so use those.
            local raw = getmetatable(q).__index
            local placing, pending = false, false
            local function Place()
                if placing then return end
                if InCombatLockdown() then pending = true return end
                placing = true
                raw.ClearAllPoints(q)
                raw.SetPoint(q, "TOPRIGHT", Minimap, "TOPRIGHT", -3, -53)
                local w = q:GetWidth()
                if w and w > 0 then raw.SetScale(q, max(0.3, min(1.2, ICON_SIZE / w))) end
                pcall(q.SetFrameStrata, q, "HIGH")
                pcall(q.SetFrameLevel, q, Minimap:GetFrameLevel() + 10)
                placing = false
            end
            local function Later() if not placing then C_Timer.After(0, Place) end end
            Place()
            -- Blizzard puts it back at its stock spot (the map's bottom-left) through these, not plain SetPoint:
            -- the end of an Edit Mode layout apply, its anchor / size settings, and a minimap resize.
            for _, method in ipairs({ "UpdateDefaultAnchor", "ApplySystemAnchor", "UpdateSystemSettingSize",
                                      "UpdatePosition", "SetPoint", "SetScale" }) do
                if type(q[method]) == "function" then hooksecurefunc(q, method, Later) end
            end
            if MinimapCluster and type(MinimapCluster.SetEditModeScale) == "function" then
                hooksecurefunc(MinimapCluster, "SetEditModeScale", Later)
            end
            Minimap:HookScript("OnSizeChanged", Later)
            q:HookScript("OnShow", Later)
            local ev = CreateFrame("Frame")
            for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "EDIT_MODE_LAYOUTS_UPDATED" }) do
                pcall(ev.RegisterEvent, ev, e)
            end
            ev:SetScript("OnEvent", function(_, event)
                if event == "PLAYER_REGEN_ENABLED" then
                    if pending then pending = false; Place() end
                else
                    -- Edit Mode applies its layout a moment after login / reload
                    C_Timer.After(0.5, Place)
                end
            end)

            -- the queue's hover panel opens toward the bottom-left so it stays on screen at the top-right corner
            local panel = _G.QueueStatusFrame
            if panel then
                pcall(panel.SetClampedToScreen, panel, true)
                local movingPanel = false
                hooksecurefunc(panel, "SetPoint", function()
                    if movingPanel then return end
                    movingPanel = true
                    panel:ClearAllPoints()
                    panel:SetPoint("TOPRIGHT", q, "BOTTOMLEFT", 0, 0)
                    movingPanel = false
                end)
            end
        end)
    end

    -- new mail: an icon of our own. Blizzard's hangs off the old zone button and its layout, and it never showed on our
    -- square map, so it is hidden and this one asks the game itself (HasNewMail).
    -- The game keeps saying "new mail" after the mailbox was emptied until it re-sends the flag, so when you close the
    -- mailbox and nothing unread is left, the icon goes; the next new mail brings it back.
    Step("mail icon", function()
        for _, old in ipairs({ _G.MiniMapMailFrame or false,
                               MinimapCluster and MinimapCluster.IndicatorFrame and MinimapCluster.IndicatorFrame.MailFrame or false }) do
            if old then old:SetAlpha(0); old:EnableMouse(false) end
        end
        local m = CreateFrame("Frame", "CysUIMinimapMail", Minimap)
        m:SetSize(20, 20)
        m:SetFrameLevel(Minimap:GetFrameLevel() + 14) -- above the zone name and the other corner icons
        W.Texture(m, "BACKGROUND", { 0, 0, 0, 1 }):SetAllPoints()
        local icon = m:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", -1, 1)
        icon:SetTexture("Interface\\Icons\\INV_Letter_15")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        W.Border(m, 1, T.tint, "OVERLAY")
        m:EnableMouse(true)
        if m.SetMouseClickEnabled then m:SetMouseClickEnabled(false) end -- a click still pings the map
        m:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            GameTooltip:SetText(HAVE_MAIL or "You have new mail", 1, 0.82, 0)
            local from = GetLatestThreeSenders and { GetLatestThreeSenders() } or {}
            for i = 1, 3 do
                local name = CysUICompat.Plain(from[i])
                if type(name) == "string" and name ~= "" then GameTooltip:AddLine(name, 1, 1, 1) end
            end
            GameTooltip:Show()
        end)
        m:SetScript("OnLeave", function() GameTooltip:Hide() end)
        m:Hide()
        MM.mail = m

        local emptied, example = false, 0
        function MM:UpdateMail()
            local spot = DB().mail or "topright"
            m:ClearAllPoints()
            if spot == "bottomleft" then m:SetPoint("BOTTOMLEFT", Minimap, "BOTTOMLEFT", 4, 34) -- over the Cys button
            elseif spot == "left" then m:SetPoint("LEFT", Minimap, "LEFT", 4, 0)
            elseif spot == "right" then m:SetPoint("RIGHT", Minimap, "RIGHT", -4, 0)
            else m:SetPoint("TOPRIGHT", Minimap, "TOPRIGHT", -4, -4) end
            local new = HasNewMail and CysUICompat.Flag(HasNewMail()) and not emptied
            m:SetShown(spot ~= "off" and (new or GetTime() < example) and true or false)
        end
        function MM:MailExample()
            example = GetTime() + 8
            MM:UpdateMail()
            C_Timer.After(8.2, function() MM:UpdateMail() end)
        end
        local mf = CreateFrame("Frame")
        for _, e in ipairs({ "UPDATE_PENDING_MAIL", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "PLAYER_ENTERING_WORLD" }) do
            pcall(mf.RegisterEvent, mf, e)
        end
        mf:SetScript("OnEvent", function(_, event)
            if event == "UPDATE_PENDING_MAIL" then emptied = false
            elseif event == "MAIL_CLOSED" then
                emptied = true
                for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do
                    if not select(9, GetInboxHeaderInfo(i)) then emptied = false break end -- real unread mail
                end
            elseif event == "PLAYER_ENTERING_WORLD" then
                C_Timer.After(3, function() MM:UpdateMail() end) -- the flag can come a moment after login
            end
            MM:UpdateMail()
        end)
        MM:UpdateMail()
    end)

    -- gold edge + overlay for coordinates (children of the map so they draw above it)
    Step("border", function()
        local overlay = CreateFrame("Frame", nil, Minimap)
        overlay:SetAllPoints(Minimap)
        overlay:SetFrameLevel(Minimap:GetFrameLevel() + 3)
        W.Border(overlay, 1, T.border, "OVERLAY")
        -- a soft shadow along the top so the zone name reads on snow and sand
        zoneShade = overlay:CreateTexture(nil, "ARTWORK")
        zoneShade:SetPoint("TOPLEFT", 1, -1)
        zoneShade:SetPoint("TOPRIGHT", -1, -1)
        zoneShade:SetHeight(34)
        zoneShade:SetTexture("Interface\\Buttons\\WHITE8X8")
        zoneShade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.75))
        coordsText = overlay:CreateFontString(nil, "OVERLAY")
        coordsText:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        coordsText:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
        coordsText:SetPoint("BOTTOM", overlay, "BOTTOM", 0, 4)
    end)

    -- zone bar above the map
    Step("zone bar", function()
        -- WoW Forever: opening the map from addon code taints Blizzard's window manager (the map's quest pins
        -- then get blocked with SetPassThroughButtons). So the bar is a secure button that clicks Blizzard's own
        -- (hidden) zone text button, which opens the map the game's own way.
        local blizz = MinimapCluster and MinimapCluster.ZoneTextButton
        if blizz then
            zoneBar = CreateFrame("Button", "CysUIZoneBar", holder, "SecureActionButtonTemplate")
            zoneBar.cysSecure = true
            zoneBar:RegisterForClicks("AnyUp")
            zoneBar:SetAttribute("useOnKeyDown", false)
            zoneBar:SetAttribute("type", "click")
            zoneBar:SetAttribute("clickbutton", blizz)
        else
            zoneBar = CreateFrame("Button", nil, holder)
        end
        zoneBar:SetHeight(20)
        -- above the map: a soft dark strip with a thin line under it; inside the map: just the name
        zoneBar.bg = W.Texture(zoneBar, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.65 })
        zoneBar.bg:SetAllPoints()
        local underline = zoneBar:CreateTexture(nil, "BORDER")
        underline:SetColorTexture(T.tint[1], T.tint[2], T.tint[3], 0.35)
        zoneBar.line = underline
        underline:SetPoint("BOTTOMLEFT"); underline:SetPoint("BOTTOMRIGHT"); underline:SetHeight(1)
        zoneBar.text = W.Text(zoneBar, 11, T.accent, "CENTER")
        zoneBar.text:SetShadowColor(0, 0, 0, 1)
        zoneBar.text:SetShadowOffset(1, -1)
        MM:PlaceZone()
        if not zoneBar.cysSecure then zoneBar:SetScript("OnClick", function() if ToggleWorldMap then ToggleWorldMap() end end) end
    end)

    -- right-click: tracking menu (left-click still pings)
    Step("tracking menu", function()
        Minimap:HookScript("OnMouseUp", function(self, button)
            if button == "RightButton" then
                if trackMenu and trackMenu:IsShown() then CloseTracking() else OpenTracking(self) end
            end
        end)
    end)

    -- mouse-wheel zoom (the +/- buttons are gone)
    Step("zoom", function()
        Minimap:EnableMouseWheel(true)
        Minimap:SetScript("OnMouseWheel", function(self, delta)
            if not DB().wheelZoom then return end
            self:SetZoom(max(0, min(5, self:GetZoom() + (delta > 0 and 1 or -1))))
        end)
    end)

    local events = CreateFrame("Frame")
    for _, ev in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        pcall(events.RegisterEvent, events, ev)
    end
    pcall(events.RegisterEvent, events, "PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then if MM.zonePending then MM.zonePending = nil; MM:Apply() end return end
        MM:UpdateZone()
    end)
    C_Timer.NewTicker(0.5, function() MM:UpdateCoords() end)

    MM:Apply()
end

CUI:RegisterModule({
    key = "minimap",
    name = "Minimap",
    addon = "CysUI",
    desc = "Square minimap with the zone name, coordinates, mouse-wheel zoom and layout-mode positioning.",
    onEnable = MM.Enable,
    open = function() CUI:OpenConfig("Minimap") end,
})

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Minimap", function(page)
    local db = DB()
    local width = 480

    W.Header(page, "Minimap", width):SetPoint("TOPLEFT", 0, -4)

    -- a small picture of the map, beside the notes, that follows the switches
    local pv = CreateFrame("Frame", nil, page)
    pv:SetSize(140, 182)
    pv:SetPoint("TOPLEFT", 0, -174)
    pv.zone = CreateFrame("Frame", nil, pv)
    pv.zone:SetSize(140, 16)
    pv.zone:SetPoint("TOP", 0, 0)
    pv.zoneBg = W.Texture(pv.zone, "BACKGROUND", T.header)
    pv.zoneBg:SetAllPoints()
    pv.zoneEdges = W.Border(pv.zone, 1, T.line, "BORDER")
    pv.zoneText = W.Text(pv.zone, 10, T.green, "CENTER")
    pv.zoneText:SetPoint("CENTER", 0, 0)
    pv.map = CreateFrame("Frame", nil, pv)
    pv.map:SetSize(140, 140)
    pv.map:SetPoint("TOP", 0, -19)
    W.Texture(pv.map, "BACKGROUND", { 0.13, 0.17, 0.11, 1 }):SetAllPoints()
    W.Border(pv.map, 1, T.border, "BORDER")
    local blob = W.Texture(pv.map, "ARTWORK", { 0.18, 0.24, 0.14, 1 })
    blob:SetSize(70, 44); blob:SetPoint("TOPLEFT", 14, -22)
    local blob2 = W.Texture(pv.map, "ARTWORK", { 0.16, 0.22, 0.13, 1 })
    blob2:SetSize(60, 40); blob2:SetPoint("BOTTOMRIGHT", -10, 16)
    local me = W.Glyph(pv.map, "up", 9, { 1, 1, 1 }, 2)
    me:SetPoint("CENTER", 0, 0)
    pv.coords = W.Text(pv.map, 10, T.text, "RIGHT")
    pv.coords:SetPoint("BOTTOMRIGHT", -5, 4)
    pv.clock = W.Text(pv, 10, T.desc, "CENTER")
    pv.clock:SetPoint("TOP", pv.map, "BOTTOM", 0, -6)
    function pv:Refresh()
        local zone = (GetMinimapZoneText and GetMinimapZoneText()) or ""
        self.zoneText:SetText(zone ~= "" and zone or "Your zone")
        self.zone:SetShown(db.zoneText and true or false)
        local inside = db.zoneSpot ~= "above"
        self.zone:ClearAllPoints()
        if inside then self.zone:SetPoint("TOP", self.map, "TOP", 0, -3) else self.zone:SetPoint("TOP", 0, 0) end
        self.zone:SetFrameLevel(self.map:GetFrameLevel() + 2)
        self.zoneBg:SetShown(not inside)
        W.ShowBorder(self.zoneEdges, not inside)
        local x, y
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        if mapID and C_Map.GetPlayerMapPosition then
            local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if ok and pos and pos.GetXY then x, y = pos:GetXY() end
        end
        self.coords:SetText(x and string.format("%.1f, %.1f", x * 100, y * 100) or "42.1, 65.8")
        self.coords:SetShown(db.coords and true or false)
        self.clock:SetText(date("%H:%M"))
        self.clock:SetShown(db.clock and true or false)
    end
    page.preview = pv

    local function Check(label, key, y)
        local cb = W.Checkbox(page, label, function() return db[key] end,
            function(on) db[key] = on; MM:Apply(); pv:Refresh() end)
        cb:SetPoint("TOPLEFT", 4, y)
    end
    local zl = W.Text(page, 12, T.text)
    zl:SetPoint("TOPLEFT", 4, -38)
    zl:SetText("Zone name")
    W.Dropdown(page, 170, { { "inside", "Inside the map" }, { "above", "Above the map" }, { "off", "Hidden" } },
        function() return not db.zoneText and "off" or db.zoneSpot == "above" and "above" or "inside" end,
        function(v)
            db.zoneText = v ~= "off"
            if v ~= "off" then db.zoneSpot = v end
            MM:Apply(); pv:Refresh()
        end):SetPoint("TOPLEFT", 90, -34)
    local ml = W.Text(page, 12, T.text)
    ml:SetPoint("TOPLEFT", 4, -66)
    ml:SetText("New mail icon")
    W.Dropdown(page, 170, { { "topright", "Top right corner" }, { "right", "Right side" }, { "left", "Left side" },
            { "bottomleft", "Bottom left" }, { "off", "Hidden" } },
        function() return db.mail or "topright" end,
        function(v) db.mail = v; if MM.MailExample then MM:MailExample() end end):SetPoint("TOPLEFT", 90, -62)
    local mt = W.Button(page, 90, 22, "Show it")
    mt:SetPoint("TOPLEFT", 268, -62)
    mt:SetScript("OnClick", function() if MM.MailExample then MM:MailExample() end end)
    Check("Coordinates on the map", "coords", -88)
    Check("Zoom with the mouse wheel", "wheelZoom", -114)
    Check("Blizzard's clock under the map", "clock", -140)

    W.Notes(page, 160, -193, 300, "", {
        { "Right-click", "the map for tracking (herbs, minerals, beasts)." },
        { "Status icons", "(mail, tracking, the queue eye, battlegrounds) sit on the map's edges. The mail icon only shows while you have new mail: Show it brings it up for a few seconds." },
        { "Looks wrong?", "untick Minimap under Modules and reload for the round Blizzard map." },
    })
    page.contentHeight = 368
    pv:Refresh()
end, function(page) if page.preview then page.preview:Refresh() end end)
