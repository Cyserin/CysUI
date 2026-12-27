--------------------------------------------------------------------------------
-- Cys's UI - Skins
--
-- Gives Blizzard's own windows the gold-and-dark Cys look: the stone art is removed,
-- a flat dark panel with a gold edge goes behind it, and the buttons, tabs and close
-- buttons are restyled. Each window has its own switch on the Skins page. Every skin
-- runs inside pcall, so a window that looks different on another game version is
-- simply skipped instead of breaking anything.
--
-- Windows from load-on-demand Blizzard addons (Talents, Macros) are skinned the
-- moment they load. "/cysskin <FrameName>" lists a frame's art and children, which is
-- how new windows get added.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local Skins = {}
CUI.Skins = Skins

local max = math.max
local min = math.min

local function DB()
    CysUIDB.skins = CysUIDB.skins or {}
    local db = CysUIDB.skins
    for _, f in ipairs(Skins.list or {}) do
        if db[f.key] == nil then db[f.key] = true end
    end
    return db
end

--------------------------------------------------------------------------------
-- Helpers
--
-- Blizzard art is hidden by setting its alpha to 0 (not by Hide / SetTexture(nil)):
-- the game's own scripts re-show and re-texture these pieces whenever a window
-- opens, a tab is picked or a button is pressed, but they never touch the alpha.
--------------------------------------------------------------------------------
local function Get(name) return name and _G[name] end

local function Own(obj) obj.cysOwn = true; return obj end

local firstError
local function Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not firstError then
        firstError = true
        CUI:Print("|cFFFF4040A skin step failed:|r " .. tostring(err) .. "  |cFFAAAAAA(please report it with this line:|r " .. CUI:CopyLink(CUI.ISSUES_URL, "Report on GitHub") .. "|cFFAAAAAA)|r")
    end
end

-- Children of a frame, skipping anything that is not a normal frame (some windows hold odd objects
-- that make GetObjectType / GetChildren error out)
local function Kids(f)
    local out = {}
    local ok, list = pcall(function() return { f:GetChildren() } end)
    if not ok or type(list) ~= "table" then return out end
    for _, c in ipairs(list) do
        local okT = pcall(c.GetObjectType, c)
        if okT then out[#out + 1] = c end
    end
    return out
end

-- Fade out every texture on a frame (portraits included), except ours
local function Blank(f, keep)
    if not f or not f.GetRegions then return end
    for _, r in ipairs({ f:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "Texture" and not r.cysOwn and not (keep and keep(r)) then
            r:SetAlpha(0)
        end
    end
end

-- A button's own state art (normal / pushed / highlight / disabled) plus its background pieces
local function BlankButtonArt(b)
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local t = b[getter] and b[getter](b)
        if t then t:SetAlpha(0) end
    end
    Blank(b)
end

-- Hide the usual art children that newer frame templates use (nine-slices, title bars...)
local ART_KEYS = { "NineSlice", "Border", "Bg", "BG", "TopTileStreaks", "TitleBg", "Inset", "InsetBorderTop",
    "PortraitContainer", "portrait", "Portrait" }
local function StripArtChildren(f)
    for _, k in ipairs(ART_KEYS) do
        local c = f[k]
        if type(c) == "table" and c.SetAlpha then c:SetAlpha(0) end
    end
end

-- Remove a window's own art: its textures, its template art children and its portrait
local function Strip(f, keep)
    if not f then return end
    Blank(f, keep)
    StripArtChildren(f)
    local n = f.GetName and f:GetName()
    local p = n and _G[n .. "Portrait"]
    if p and p.SetAlpha then p:SetAlpha(0) end
end

-- Flat dark panel with a gold edge, sitting behind the frame. l/t/r/b move it in from the frame's edges.
local function Panel(f, l, t, r, b)
    if f.cysPanel then return f.cysPanel end
    local bd = Own(CreateFrame("Frame", nil, f))
    bd:SetPoint("TOPLEFT", f, "TOPLEFT", l or 0, t or 0)
    bd:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", r or 0, b or 0)
    bd:SetFrameLevel(max(f:GetFrameLevel() - 1, 0))
    W.Texture(bd, "BACKGROUND", T.bg):SetAllPoints()
    W.Border(bd, 1, T.border, "BORDER")
    f.cysPanel = bd
    return bd
end

-- Flat box (dark fill, edge in `color`) sitting just under `owner`'s own text
local function Box(owner, color, insetX, insetY)
    local box = Own(CreateFrame("Frame", nil, owner))
    box:SetPoint("TOPLEFT", insetX or 0, -(insetY or 0))
    box:SetPoint("BOTTOMRIGHT", -(insetX or 0), insetY or 0)
    box:SetFrameLevel(max(owner:GetFrameLevel() - 1, 0))
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    box.edges = W.Border(box, 1, color or T.border, "BORDER")
    return box
end

local function HasStoneParts(b)
    local n = b.GetName and b:GetName()
    local function part(k) return b[k] or (n and _G[n .. k]) end
    if part("LeftDisabled") or part("LeftActive") then return false end -- tabs are handled separately
    return part("Left") and part("Right") and (part("Middle") or part("Center")) and true or false
end

-- Blizzard's red stone button -> flat dark button with a gold edge that lights up on hover
local function FlatButton(b, edge)
    if not b or b.cysSkinned then return end
    b.cysSkinned = true
    BlankButtonArt(b)
    local box = Box(b, edge or T.border, 0, 0)
    local hl = W.Texture(box, "ARTWORK", { T.brand[1], T.brand[2], T.brand[3], 0.22 })
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:Hide()
    b:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow); hl:Show() end)
    b:HookScript("OnLeave", function() W.SetBorder(box.edges, edge or T.border); hl:Hide() end)
end

-- Any button at all (even text-only ones like the Esc menu's): flat box, gold edge, lit on hover
local function BoxButton(b, insetX, insetY, edge)
    if not b or b.cysBoxed then return end
    edge = edge or T.border
    b.cysBoxed = true
    if HasStoneParts(b) then b.cysSkinned = true; BlankButtonArt(b) end
    local box = Own(CreateFrame("Frame", nil, b))
    box:SetPoint("TOPLEFT", insetX or 0, -(insetY or 0))
    box:SetPoint("BOTTOMRIGHT", -(insetX or 0), insetY or 0)
    box:SetFrameLevel(b:GetFrameLevel())
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    local edges = W.Border(box, 1, edge, "BORDER")
    local hl = W.Texture(box, "ARTWORK", { T.brand[1], T.brand[2], T.brand[3], 0.22 })
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:Hide()
    b:HookScript("OnEnter", function() W.SetBorder(edges, T.glow); hl:Show() end)
    b:HookScript("OnLeave", function() W.SetBorder(edges, edge); hl:Hide() end)
end

-- The red-X close button becomes a plain "X" in the panel's corner
local function SkinClose(btn, panel)
    if not btn or btn.cysSkinned then return end
    btn.cysSkinned = true
    BlankButtonArt(btn)
    btn:SetSize(22, 22)
    btn:ClearAllPoints()
    btn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -3, -3)
    local label = btn.GetFontString and btn:GetFontString()
    if label then -- some close buttons carry the word "Close"; the X replaces it, and it stays hidden
        label:SetAlpha(0); label:Hide()
        if label.SetText then label:SetText("") end
        hooksecurefunc(label, "Show", function(self) self:Hide() end)
    end
    -- some close buttons draw their red X from a child frame or a texture that gets set again later: hide those too
    local function Clean()
        BlankButtonArt(btn)
        for _, c in ipairs(Kids(btn)) do
            if not c.cysOwn and c.SetAlpha then c:SetAlpha(0) end
        end
        if label then label:SetAlpha(0) end
        -- loose pictures and words on the button itself (a hover "Close" and red X): hide every one that isn't our own X
        for _, r in ipairs({ btn:GetRegions() }) do
            if not r.cysOwn and r.SetAlpha then r:SetAlpha(0) end
        end
    end
    Clean()
    btn:HookScript("OnShow", Clean)
    btn:HookScript("OnEnter", Clean)
    btn:HookScript("OnLeave", Clean)
    -- a drawn x (its own child frame, flagged ours so Clean leaves it alone); no highlight square here,
    -- since Clean hides every texture Blizzard puts on the button
    local x = W.CloseGlyph(btn, T.text, nil, true)
    x.cysOwn = true
    btn:HookScript("OnEnter", function() x:SetTextColor(1, 0.3, 0.3) end)
    btn:HookScript("OnLeave", function() x:SetTextColor(T.text[1], T.text[2], T.text[3]) end)
end

-- Bottom tabs: flat dark tab with a hairline edge; gold text and edge when selected
local function PaintTab(tab, selected)
    if not tab.cysSkinned then return end
    Blank(tab)
    local n = tab:GetName()
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled",
        "LeftActive", "MiddleActive", "RightActive", "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
        local t = tab[k] or (n and _G[n .. k])
        if t and t.SetAlpha and not t.cysOwn then t:SetAlpha(0) end
    end
    local hl = tab.GetHighlightTexture and tab:GetHighlightTexture()
    if hl then hl:SetAlpha(0) end
    local fs = tab.Text or (n and _G[n .. "Text"]) or (tab.GetFontString and tab:GetFontString())
    if fs then
        local c = selected and T.accent or T.text
        fs:SetTextColor(c[1], c[2], c[3])
        fs:ClearAllPoints()
        fs:SetPoint("CENTER", tab.cysBox, "CENTER", 0, 0) -- Blizzard re-offsets it on every select; we re-centre it
    end
    W.SetBorder(tab.cysBox.edges, selected and T.tint or T.line)
    tab.cysFill:SetColorTexture((selected and T.card or T.field)[1], (selected and T.card or T.field)[2], (selected and T.card or T.field)[3], 1)
end

-- Tabs hang off the bottom edge of the panel. Blizzard's tab frame is 32 tall and its top sits 2px above the
-- panel's bottom edge, so a box from 2px under the top down to 8px above the bottom touches the panel.
local BOTTOM_TAB = { 2, -2, -2, 8 }
local function SkinTab(tab, geo)
    if not tab or tab.cysSkinned then return end
    tab.cysSkinned = true
    geo = geo or BOTTOM_TAB
    tab.cysBox = Own(CreateFrame("Frame", nil, tab))
    tab.cysBox:SetPoint("TOPLEFT", geo[1], geo[2])
    tab.cysBox:SetPoint("BOTTOMRIGHT", geo[3], geo[4])
    tab.cysBox:SetFrameLevel(max(tab:GetFrameLevel() - 1, 0))
    tab.cysFill = W.Texture(tab.cysBox, "BACKGROUND", T.field)
    tab.cysFill:SetAllPoints()
    tab.cysBox.edges = W.Border(tab.cysBox, 1, T.line, "BORDER")
    PaintTab(tab, false)
end

-- Lay the row out ourselves so the boxes sit edge to edge under the panel (Blizzard's spacing leaves
-- uneven dark gaps). Hidden tabs (e.g. Pet for non-hunters) are skipped.
local function LayoutRow(row)
    local prev
    for _, tab in ipairs(row.tabs) do
        if tab:IsShown() then
            tab:ClearAllPoints()
            if prev then
                tab:SetPoint("TOPLEFT", prev, "TOPRIGHT", -3, 0)
            else
                tab:SetPoint("TOPLEFT", row.panel, "BOTTOMLEFT", 2, 2)
            end
            prev = tab
        end
    end
end

local function SkinTabs(prefix, count, selected, geo, panel)
    local row = panel and { panel = panel, tabs = {} }
    for i = 1, count do
        local tab = Get(prefix .. i)
        if tab then
            Safe(SkinTab, tab, geo)
            Safe(PaintTab, tab, selected and selected() == i)
            if row then
                row.tabs[#row.tabs + 1] = tab
                tab.cysRow = row
                tab:HookScript("OnShow", function() Safe(LayoutRow, row) end)
            end
        end
    end
    if row then Safe(LayoutRow, row) end
end

-- Blizzard re-shows the stone tab art whenever a tab is selected; repaint after it does
local tabHooked
local function HookTabs()
    if tabHooked or not hooksecurefunc then return end
    tabHooked = true
    if PanelTemplates_TabResize then
        hooksecurefunc("PanelTemplates_TabResize", function(tab)
            if tab and tab.cysRow then Safe(LayoutRow, tab.cysRow) end
        end)
    end
    if PanelTemplates_SelectTab then
        hooksecurefunc("PanelTemplates_SelectTab", function(tab) Safe(PaintTab, tab, true) end)
    end
    if PanelTemplates_DeselectTab then
        hooksecurefunc("PanelTemplates_DeselectTab", function(tab) Safe(PaintTab, tab, false) end)
    end
end

-- Scrollbars: thin dark track, flat gold thumb, plain ^ / v arrows
local function SkinArrow(btn, glyph)
    if not btn or btn.cysSkinned then return end
    btn.cysSkinned = true
    BlankButtonArt(btn)
    local fs = W.Text(btn, 11, T.text, "CENTER")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetText(glyph)
    btn:HookScript("OnEnter", function() fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    btn:HookScript("OnLeave", function() fs:SetTextColor(T.text[1], T.text[2], T.text[3]) end)
end

local SkinMinimalScrollBar -- defined further down
local function SkinScrollBar(sb)
    if sb.cysSkinned then return end
    sb.cysSkinned = true
    local n = sb:GetName() or ""
    Blank(sb)
    SkinArrow(sb.ScrollUpButton or _G[n .. "ScrollUpButton"], "^")
    SkinArrow(sb.ScrollDownButton or _G[n .. "ScrollDownButton"], "v")
    local thumb = sb.GetThumbTexture and sb:GetThumbTexture()
    if thumb then
        thumb:SetAlpha(0)
        local mine = sb:CreateTexture(nil, "OVERLAY")
        mine.cysOwn = true
        mine:SetColorTexture(T.brand[1], T.brand[2], T.brand[3], 0.7)
        mine:SetPoint("TOPLEFT", thumb, "TOPLEFT", 4, -1)
        mine:SetPoint("BOTTOMRIGHT", thumb, "BOTTOMRIGHT", -4, 1)
    end
    local track = W.Texture(sb, "BACKGROUND", T.field)
    track.cysOwn = true
    track:SetPoint("TOPLEFT", 3, 0)
    track:SetPoint("BOTTOMRIGHT", -3, 0)
end

-- Walk a window's children (a few levels deep) and restyle the stone parts found there
local function Walk(f, fn, depth, skip)
    for _, c in ipairs(Kids(f)) do
        if not c.cysOwn and not (skip and skip(c)) then
            Safe(fn, c)
            if depth > 1 then Walk(c, fn, depth - 1, skip) end
        end
    end
end

local function SkinTree(f, depth, skip)
    Walk(f, function(c)
        local okT, t = pcall(c.GetObjectType, c)
        if not okT then return end
        if t == "Slider" then
            local n = c:GetName() or ""
            if c.ScrollUpButton or n:find("ScrollBar") then SkinScrollBar(c) end
        elseif t == "ScrollFrame" then
            Blank(c)
        elseif t == "Button" then
            if not c.cysSkinned and HasStoneParts(c) then FlatButton(c) end
        end
    end, depth or 3, skip)
end

local function TitleText(fs)
    if fs and fs.SetTextColor then fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end
end

--------------------------------------------------------------------------------
-- The windows
--------------------------------------------------------------------------------
local function SkinMenu()
    local f = Get("GameMenuFrame")
    if not f then return end
    Strip(f)
    Panel(f, 0, 0, 0, 0)
    local header = f.Header
    if header then
        Strip(header)
        local txt = header.Text or Get("GameMenuFrameHeaderText")
        if txt then
            txt:ClearAllPoints()
            txt:SetPoint("TOP", f, "TOP", 0, -12)
            TitleText(txt)
        end
    end
    local function BoxAll(self)
        for _, c in ipairs(Kids(self)) do
            if c.GetObjectType and c:GetObjectType() == "Button" and not c.cysOwn then Safe(BoxButton, c, 6, 1) end
        end
    end
    BoxAll(f)
    f:HookScript("OnShow", BoxAll) -- buttons some versions add later
end

-- Equipment slots: flat dark boxes with a thin edge that takes the colour of the item, like the rest of the UI
local SLOT_NAMES = { "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist", "Hands", "Waist", "Legs",
    "Feet", "Finger0", "Finger1", "Trinket0", "Trinket1", "MainHand", "SecondaryHand", "Ranged", "Ammo" }
local SHEET -- the clean character sheet, filled in further down
local function PaintSlot(b)
    local id = b:GetID()
    local q = id and GetInventoryItemQuality and GetInventoryItemQuality("player", id)
    local col = SHEET.On() and SHEET.line or T.line -- plain items and empty slots: a quiet edge; green and better take the item colour
    local c = q and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then col = { c.r, c.g, c.b } end
    b.cysSlotColor = col
    if b.cysSlotBox then W.SetBorder(b.cysSlotBox.edges, col) end
    local nt = b.GetNormalTexture and b:GetNormalTexture()
    if nt then nt:SetAlpha(0) end
    if b.IconBorder and b.IconBorder.SetAlpha then b.IconBorder:SetAlpha(0) end
end
local function SkinSlots(f)
    local slots = {}
    for _, n in ipairs(SLOT_NAMES) do
        local b = Get("Character" .. n .. "Slot")
        if b and not b.cysSlotSkinned then
            b.cysSlotSkinned = true
            local icon = b.icon or b.Icon or Get("Character" .. n .. "SlotIconTexture")
            Blank(b, function(r) return r == icon end)
            if icon and icon.SetTexCoord then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
            b.cysSlotBox = Box(b, T.line, -1, -1) -- the edge sits just outside the icon, which would otherwise cover it
            b:HookScript("OnEnter", function() W.SetBorder(b.cysSlotBox.edges, T.glow) end)
            b:HookScript("OnLeave", function() W.SetBorder(b.cysSlotBox.edges, b.cysSlotColor or T.line) end)
        end
        if b and b.cysSlotSkinned then slots[#slots + 1] = b end
    end
    local function PaintAll() for _, b in ipairs(slots) do PaintSlot(b) end end
    if hooksecurefunc and PaperDollItemSlotButton_Update then
        hooksecurefunc("PaperDollItemSlotButton_Update", function(btn) if btn and btn.cysSlotSkinned then PaintSlot(btn) end end)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    ev:RegisterEvent("UNIT_INVENTORY_CHANGED")
    ev:SetScript("OnEvent", PaintAll)
    f:HookScript("OnShow", PaintAll)
    PaintAll()
end

--------------------------------------------------------------------------------
-- WoW Forever's character window (one window with side tabs for Character, Reputation, Skills, PvP, Currency
-- and Statistics). Its art is atlas based, so every piece of frame art is found by its atlas name and faded;
-- icons, the model, text and scroll bars stay. Lists are built on demand, so this runs again on each update.
-- Only alpha changes and hooksecurefunc are used, so nothing of Blizzard's is tainted.
--------------------------------------------------------------------------------
local FOREVER_ART = { "^UI%-Character%-Info", "^common%-insideframe", "^common%-framedivider", "^common%-sidetab",
    "^_?UI%-Frame", "^_?ui%-frame", "^Options_", "^UI%-HUD%-ExperienceBar", "^common%-button%-list%-collapseExpand",
    "^QuestLog%-main%-background", "^questlog%-frame", "^QuestLog%-frame%-devider", "^questlog%-header%-glow",
    "^minimal%-scrollbar%-track" }
local FOREVER_KEEP = { "Icon%-Add", "Icon%-Tick", "Info%-ItemLevel" }
local function IsForeverArt(r)
    local ok, a = pcall(r.GetAtlas, r)
    if ok and type(a) == "string" and a ~= "" then
        local la = a:lower() -- atlas names come back in either case
        for _, k in ipairs(FOREVER_KEEP) do if la:find(k:lower()) then return false end end
        for _, pat in ipairs(FOREVER_ART) do if la:find(pat:lower()) then return true end end
        return false
    end
    local okT, tex = pcall(r.GetTexture, r)
    if okT and type(tex) == "string" then
        local t = tex:lower()
        return t:find("characterframe\\char%-") and true or false -- (empty-slot pictures live under PaperDoll and stay)
    end
    return false
end

local function ForeverFadeTree(f, depth)
    if not f or depth > 8 or f.cysOwn then return end
    local okR, regions = pcall(function() return { f:GetRegions() } end)
    if okR then
        for _, r in ipairs(regions) do
            if not r.cysOwn and r.GetObjectType and r:GetObjectType() == "Texture" and IsForeverArt(r) then
                local okA, a = pcall(r.GetAtlas, r)
                r:SetAlpha(0)
                -- section headers (General, Primary Attributes...): a flat band with a gold hairline instead
                -- (reputation / skill group headers too, one band per header)
                if okA and type(a) == "string" and (a:find("Info%-Title") or a:find("collapseExpand"))
                    and not r.cysBand and not f.cysBandMade then
                    f.cysBandMade = true
                    local band = Own(f:CreateTexture(nil, "BACKGROUND"))
                    band:SetColorTexture(T.selected[1], T.selected[2], T.selected[3], 1)
                    band:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -4)
                    band:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 4)
                    local line = Own(f:CreateTexture(nil, "BORDER"))
                    line:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
                    line:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT")
                    line:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT")
                    line:SetHeight(1)
                    band.cysLine = line
                    r.cysBand = band
                end
            end
        end
    end
    for _, c in ipairs(Kids(f)) do ForeverFadeTree(c, depth + 1) end
end

local function SkinForeverSideTab(tab)
    if not tab or tab.cysTab then return end
    tab.cysTab = true
    for _, k in ipairs({ "Background", "SelectedTexture", "TabGlow", "HighlightTexture" }) do
        if tab[k] and tab[k].SetAlpha then tab[k]:SetAlpha(0) end
    end
    local icon = tab.Icon
    if icon and tab.Mask and icon.RemoveMaskTexture then pcall(icon.RemoveMaskTexture, icon, tab.Mask) end
    if icon and icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    local box = Own(CreateFrame("Frame", nil, tab))
    box:SetPoint("TOPLEFT", icon or tab, "TOPLEFT", -2, 2)
    box:SetPoint("BOTTOMRIGHT", icon or tab, "BOTTOMRIGHT", 2, -2)
    box:SetFrameLevel(max(tab:GetFrameLevel() - 1, 0))
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    box.edges = W.Border(box, 1, T.line, "BORDER")
    tab.cysBox = box
    local function Paint()
        local on = tab.SelectedTexture and tab.SelectedTexture:IsShown()
        if tab.GetChecked then local okC, c = pcall(tab.GetChecked, tab); if okC and c ~= nil then on = c end end
        W.SetBorder(box.edges, on and T.glow or T.line)
    end
    tab.cysPaint = Paint
    if tab.SetChecked then hooksecurefunc(tab, "SetChecked", Paint) end
    if tab.SelectedTexture then
        hooksecurefunc(tab.SelectedTexture, "Show", Paint)
        hooksecurefunc(tab.SelectedTexture, "Hide", Paint)
        hooksecurefunc(tab.SelectedTexture, "SetShown", Paint)
    end
    tab:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow) end)
    tab:HookScript("OnLeave", Paint)
    Paint()
end

--------------------------------------------------------------------------------
-- Clean character sheet (switch `charsheet`, on by default): near-black window with a thin dark edge, word tabs
-- under the window instead of the big icons on the side, the average item level big above the stats, stat numbers
-- in the color of their group, small grey model buttons in the top corner. Off = the older look.
-- Blizzard's own tabs and buttons stay and keep doing the work: they are only faded, sized and placed.
--------------------------------------------------------------------------------
SHEET = {
    ink = { 0.043, 0.047, 0.055, 0.985 }, line = { 0.17, 0.18, 0.20, 1 },
    tab = { 0.030, 0.033, 0.040, 0.96 }, tabOn = { 0.085, 0.092, 0.108, 0.98 },
    grey = { 0.66, 0.67, 0.70 }, white = { 0.95, 0.95, 0.95 },
    names = { "Character", "Reputation", "Skills", "PvP", "Currency", "Statistics" },
    shift = -10, -- the stats leave room for the scroll bar: tabs and item level sit over their middle
    cat = setmetatable({}, { __mode = "k" }), -- stat row data -> color of its group
}
function SHEET.On()
    if SHEET.state == nil then -- read once: switching the look needs a /reload, like every skin
        local db = CysUIDB and CysUIDB.skins
        local f = Get("CharacterFrame")
        SHEET.state = (f and f.ModeTabs and f.ModeTabs.Tabs and not (db and (db.charsheet == false or db.characterForever == false))) and true or false
    end
    return SHEET.state
end
-- how far down the right side the panes (stats, Equipment, Titles) start
function SHEET.Top()
    local db = CysUIDB and CysUIDB.skins
    if SHEET.On() and not (db and db.slotilvl == false) then return 62 end -- room for the item level
    return 42
end
function SHEET.Panel(f)
    local bd = Own(CreateFrame("Frame", nil, f))
    bd:SetAllPoints(f)
    bd:SetFrameLevel(max(f:GetFrameLevel() - 1, 0))
    W.Texture(bd, "BACKGROUND", SHEET.ink):SetAllPoints()
    W.Border(bd, 1, SHEET.line, "BORDER")
    f.cysPanel = bd
    return bd
end

-- the word tabs under the window
function SHEET.PaintTab(t)
    local on = t.SelectedTexture and t.SelectedTexture:IsShown() and not t.cysMuted
    local c = on and SHEET.white or t.cysHover and T.glow or SHEET.grey
    t.cysLabel:SetTextColor(c[1], c[2], c[3])
    local bg = on and SHEET.tabOn or SHEET.tab
    t.cysFill:SetColorTexture(bg[1], bg[2], bg[3], bg[4])
    t.cysLine:SetShown(on and true or false)
end
-- lays a window's word tabs edge to edge under it; `room` = the width they may take
function SHEET.PlaceTabs(f, room, tabs)
    local shown, text = {}, 0
    for _, t in ipairs(tabs or f.ModeTabs.Tabs) do
        if t.cysLabel and t:IsShown() then
            t.cysW = floor(t.cysLabel:GetStringWidth() + 0.5)
            text = text + t.cysW
            shown[#shown + 1] = t
        end
    end
    if #shown == 0 then return end
    local pad = max(6, min(32, floor((room - text) / #shown)))
    local x = 0
    for _, t in ipairs(shown) do
        local w = t.cysW + pad
        t:ClearAllPoints()
        t:SetSize(w, 25)
        t:SetPoint("TOPLEFT", f, "BOTTOMLEFT", x, 1)
        x = x + w - 1 -- neighbors share an edge
    end
end
function SHEET.LayoutTabs()
    local f = Get("CharacterFrame")
    if not (f and f.ModeTabs) then return end
    local room = f:GetWidth()
    if CysUICompat.Secret(room) or not room or room < 100 then room = 631 end
    -- the WowSims exporter hangs its button under the right corner: leave it its spot
    local sims = Get("WSECharacterFrameButton")
    if sims and sims:IsShown() then room = room - (sims:GetWidth() or 70) - 6 end
    SHEET.PlaceTabs(f, room)
end
-- one of Blizzard's side tabs, turned into a word tab
function SHEET.TabLook(t, word)
    if not t.cysLabel then
        for _, k in ipairs({ "Background", "SelectedTexture", "TabGlow", "HighlightTexture", "Icon" }) do
            if t[k] and t[k].SetAlpha then t[k]:SetAlpha(0) end
        end
        t.cysFill = Own(t:CreateTexture(nil, "BACKGROUND", nil, -6))
        t.cysFill:SetAllPoints()
        for _, e in ipairs(W.Border(t, 1, SHEET.line, "BORDER")) do Own(e) end
        t.cysLabel = Own(W.Text(t, 11, SHEET.grey, "CENTER"))
        t.cysLabel:SetPoint("CENTER", 0, 0)
        t.cysLabel:SetText(word or t.tooltipText or "")
        t.cysLine = Own(W.Texture(t, "OVERLAY", T.glow))
        t.cysLine:SetHeight(2)
        t.cysLine:SetPoint("BOTTOMLEFT", 1, 1)
        t.cysLine:SetPoint("BOTTOMRIGHT", -1, 1)
        local function Paint() SHEET.PaintTab(t) end
        t.cysPaintTab = Paint
        if t.SetChecked then hooksecurefunc(t, "SetChecked", Paint) end
        t:HookScript("OnEnter", function()
            t.cysHover = true; Paint()
            if GameTooltip:GetOwner() == t and not t.cysKeepTip then GameTooltip:Hide() end -- it would only repeat the word
        end)
        t:HookScript("OnLeave", function() t.cysHover = false; Paint() end)
    end
    SHEET.PaintTab(t)
end
function SHEET.Tabs(f)
    for i, t in ipairs(f.ModeTabs.Tabs) do SHEET.TabLook(t, SHEET.names[i]) end
    if not SHEET.tabHook then
        SHEET.tabHook = true
        if f.UpdateTabLayout then hooksecurefunc(f, "UpdateTabLayout", function() Safe(SHEET.LayoutTabs) end) end
        W.OnBorderStyle(function() for _, t in ipairs(f.ModeTabs.Tabs) do if t.cysLabel then SHEET.PaintTab(t) end end end)
    end
    SHEET.LayoutTabs()
end

-- zoom / turn / reset: small grey icons in the top left corner, clear of the model
function SHEET.Controls(f)
    local ms = Get("CharacterModelScene")
    local c = ms and ms.ControlFrame
    if not c then return end
    if not c.cysPlaced then
        c.cysPlaced = true
        c:SetScale(0.72)
        c:SetFrameLevel(max(c:GetFrameLevel(), 512)) -- above the title strip
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", f, "TOPLEFT", 2, 1)
    end
    for _, k in ipairs({ "zoomInButton", "zoomOutButton", "rotateLeftButton", "rotateRightButton", "resetButton" }) do
        local b = c[k]
        if b then
            for _, art in ipairs({ "NormalTexture", "PushedTexture" }) do if b[art] then b[art]:SetAlpha(0) end end
            if b.Icon then b.Icon:SetDesaturated(true); b.Icon:SetVertexColor(0.9, 0.9, 0.9) end
        end
    end
end

-- the arrow that hides the stats: a thin chevron in the bottom corner of the model side. The other tabs have
-- lists there, so on those it keeps Blizzard's spot at the top.
function SHEET.Toggle(f)
    local b, left = f.RightPaneToggleButton, f.LeftPaneHost
    if not (b and left) then return end
    if not b.cysGlyph then
        for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
            local t = b[g] and b[g](b)
            if t then t:SetAlpha(0) end
        end
        b.cysGlyph = Own(W.Glyph(b, "left", 9, SHEET.grey, 1.5))
        b.cysGlyph:SetPoint("CENTER")
        b:HookScript("OnEnter", function() b.cysGlyph:SetColor(T.glow) end)
        b:HookScript("OnLeave", function() b.cysGlyph:SetColor(SHEET.grey) end)
    end
    b.cysGlyph:SetKind(f.rightPaneCollapsed and "right" or "left")
    if SHEET.divider then SHEET.divider:SetShown(not f.rightPaneCollapsed) end
    local pd = Get("PaperDollFrame")
    b:ClearAllPoints()
    if pd and pd:IsShown() then
        b:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -2, 2)
    else
        b:SetPoint("TOPRIGHT", left, "TOPRIGHT", -6, -6)
    end
end

-- "Level 60 Warrior": white, the number gold, the class in its own color (Blizzard colors that part)
function SHEET.LevelText(fs)
    fs = fs or Get("CharacterLevelText")
    if not fs then return end
    fs:SetTextColor(SHEET.white[1], SHEET.white[2], SHEET.white[3])
    local ok, text = pcall(fs.GetText, fs)
    if not ok or CysUICompat.Secret(text) or type(text) ~= "string" then return end
    local before, level, after = text:match("^([^|%d]-)(%d+)(.*)$") -- only when the level comes before the class color
    if level then fs:SetText(before .. "|cFFFFD100" .. level .. "|r" .. after) end
end

-- thin grey scroll bar, no arrows
function SHEET.ScrollBar(sb)
    if not sb or sb.cysSkinned or not sb.Track then return end
    sb.cysSkinned = true
    Blank(sb)
    Blank(sb.Track)
    for _, k in ipairs({ "Back", "Forward" }) do if sb[k] then sb[k]:SetAlpha(0) end end
    local th = sb.Track.Thumb
    if not th then return end
    Blank(th)
    local bar = Own(th:CreateTexture(nil, "OVERLAY"))
    bar:SetColorTexture(0.42, 0.43, 0.47, 0.9)
    bar:SetWidth(3)
    bar:SetPoint("TOP"); bar:SetPoint("BOTTOM")
end

-- enchant names in the colors of the stat groups beside them: stats green, defense blue, hit / crit / haste /
-- power lavender, speed / health / mana teal; enchants with a name of their own (Crusader, Fiery Weapon) amber
SHEET.enchColor = { stat = "6FDB68", def = "76A8FF", power = "B294FF", life = "5FD8CE", named = "FFC04D" }
SHEET.enchWord = {}
for group, words in pairs({
    stat = "agi str stam int spi stats agility strength stamina intellect spirit",
    def = "def defense armor res resistance block dodge parry shield absorption",
    power = "haste crit hit ap rap sp healing dmg damage attack threat",
    life = "hp mp mana health speed run",
}) do
    for w in words:gmatch("%a+") do SHEET.enchWord[w] = group end
end
function SHEET.EnchantPaint(text)
    return (text:gsub("[^/]+", function(part)
        local group = "named"
        for w in part:lower():gmatch("%a+") do
            if SHEET.enchWord[w] then group = SHEET.enchWord[w]; break end
        end
        return "|cFF" .. SHEET.enchColor[group] .. part .. "|r"
    end))
end

-- the color of a stat row's group (General, Weapons...), lightened a little so the number reads well
function SHEET.RowColor(fr)
    local ok, data = pcall(function() return fr.GetElementData and fr:GetElementData() end)
    if not ok or type(data) ~= "table" then return nil end
    if not SHEET.cat[data] then
        for _, name in ipairs({ "CharacterStatsPaneScrollBox", "CharacterStatsPanePetScrollBox" }) do
            local pane, cur = Get(name), nil
            for _, e in ipairs(pane and type(pane.elementData) == "table" and pane.elementData or {}) do
                if e.isHeader then
                    local c = SHEET.CatColor(e.name)
                    cur = { c[1] * 0.7 + 0.3, c[2] * 0.7 + 0.3, c[3] * 0.7 + 0.3 }
                elseif cur then
                    SHEET.cat[e] = cur
                end
            end
        end
    end
    return SHEET.cat[data]
end

function SHEET.Refresh(f)
    SHEET.Tabs(f)
    SHEET.Controls(f)
    SHEET.Toggle(f)
    TitleText(Get("CharacterFrameTitleText"))
    local pd = Get("PaperDollFrame")
    for _, pane in ipairs({ Get("CharacterStatsPaneScrollBox") or false, Get("CharacterStatsPanePetScrollBox") or false,
        pd and pd.TitleManagerPane or false, pd and pd.EquipmentManagerPane or false }) do
        if pane then Safe(SHEET.ScrollBar, pane.ScrollBar) end
    end
    if not SHEET.levelHook and PaperDollFrame_SetLevel then
        SHEET.levelHook = true
        hooksecurefunc("PaperDollFrame_SetLevel", function() Safe(SHEET.LevelText) end)
        Safe(SHEET.LevelText)
    end
end

-- The tabs above the stats (Character / Equipment / Titles, plus Pet for pet classes): gold text tabs with an
-- underline on the selected one. Blizzard's own buttons stay (their art is only faded); after Blizzard lays
-- them out, they are sized to their text and set in one centered row.
local STAT_TAB_NAMES = { "Character", "Equipment", "Titles", "Pet" }
local statTabs, statTabsHooked = {}, false
local function PaintStatTabs()
    for _, t in ipairs(statTabs) do
        local okC, on = pcall(t.GetChecked, t)
        on = (okC and on) and true or false
        local c = (on or t.cysHover) and T.glow or T.text
        t.cysLabel:SetTextColor(c[1], c[2], c[3])
        t.cysLine:SetShown(on)
    end
end
local function LayoutStatTabs()
    local host = Get("PaperDollSidebarTabs")
    if not host then return end
    local sheet = SHEET.On()
    local shown, total, gap = {}, 0, sheet and 4 or 6
    for _, t in ipairs(statTabs) do
        if t:IsShown() then
            local w = floor(t.cysLabel:GetStringWidth() + 0.5) + (sheet and 10 or 14)
            t:SetSize(w, 22)
            shown[#shown + 1] = t
            total = total + w
        end
    end
    total = total + gap * max(#shown - 1, 0)
    local x = -total / 2
    if sheet then x = max(floor(x + SHEET.shift), -108) end -- wide fonts: stay clear of the line between the two sides
    for _, t in ipairs(shown) do
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", host, "TOP", x, -15)
        x = x + t:GetWidth() + gap
    end
    PaintStatTabs()
end
local function SkinForeverStatTabs()
    for i = 1, #STAT_TAB_NAMES do
        local t = Get("PaperDollSidebarTab" .. i)
        if t and not t.cysLabel then
            Blank(t) -- the icon and the round ring go; the text takes their place
            -- the ring art also sits on unnamed child frames of the tab: fade their textures too
            local function FadeKids(fr, depth)
                if depth > 3 then return end
                for _, c in ipairs(Kids(fr)) do
                    if not c.cysOwn then
                        for _, r in ipairs({ c:GetRegions() }) do
                            if r.GetObjectType and r:GetObjectType() == "Texture" then r:SetAlpha(0) end
                        end
                        FadeKids(c, depth + 1)
                    end
                end
            end
            FadeKids(t, 0)
            local hl = t.GetHighlightTexture and t:GetHighlightTexture()
            if hl then hl:SetAlpha(0) end
            local ch = t.GetCheckedTexture and t:GetCheckedTexture()
            if ch then ch:SetAlpha(0) end
            local lbl = Own(t:CreateFontString(nil, "OVERLAY"))
            lbl:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
            lbl:SetPoint("CENTER", t, "CENTER", 0, 1)
            lbl:SetText(STAT_TAB_NAMES[i])
            t.cysLabel = lbl
            local line = Own(t:CreateTexture(nil, "OVERLAY"))
            line:SetColorTexture(T.glow[1], T.glow[2], T.glow[3], 1)
            line:SetHeight(2)
            line:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 5, 0)
            line:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -5, 0)
            t.cysLine = line
            statTabs[#statTabs + 1] = t
            if t.SetChecked then hooksecurefunc(t, "SetChecked", PaintStatTabs) end
            t:HookScript("OnClick", PaintStatTabs)
            t:HookScript("OnEnter", function() t.cysHover = true; PaintStatTabs() end)
            t:HookScript("OnLeave", function() t.cysHover = false; PaintStatTabs() end)
        end
    end
    -- Stats, Equipment Manager and Titles all hang from the bottom of Blizzard's stone strip at the top of the
    -- right side; with text tabs it only needs to clear the tab row, so the panes start right under the tabs
    local stone = Get("CharacterFrameRightPaneHostStoneBg")
    if stone and stone.SetHeight then stone:SetHeight(SHEET.Top()) end
    if not statTabsHooked and hooksecurefunc and PaperDollFrame_UpdateSidebarTabLayout then
        statTabsHooked = true
        hooksecurefunc("PaperDollFrame_UpdateSidebarTabLayout", function() Safe(LayoutStatTabs) end)
    end
    LayoutStatTabs()
end

-- Colored stats (switch `statcolors`): each stat header gets its own calm color with thin lines of that color
-- on both sides (no box), labels a soft white, values white (Blizzard's own green / red for buffs and debuffs
-- stays, it comes as color codes in the text). The rows are recycled ScrollBox frames: styled after each update.
local STAT_CAT_COLORS = {
    { STAT_CATEGORY_GENERAL,            { 0.36, 0.78, 0.74 } }, -- teal
    { STAT_CATEGORY_PRIMARY_ATTRIBUTES, { 0.48, 0.80, 0.42 } }, -- green
    { STAT_CATEGORY_ATTRIBUTES,         { 0.48, 0.80, 0.42 } },
    { STAT_CATEGORY_WEAPONS,            { 0.92, 0.50, 0.32 } }, -- orange-red
    { STAT_CATEGORY_MELEE,              { 0.92, 0.50, 0.32 } },
    { STAT_CATEGORY_RANGED,             { 0.85, 0.62, 0.36 } },
    { STAT_CATEGORY_MODIFIERS,          { 0.66, 0.56, 0.94 } }, -- lavender
    { STAT_CATEGORY_SPELL,              { 0.66, 0.56, 0.94 } },
    { STAT_CATEGORY_DEFENSE,            { 0.45, 0.66, 0.95 } }, -- steel blue
    { STAT_CATEGORY_COMBAT,             { 0.90, 0.46, 0.56 } }, -- rose
    { STAT_CATEGORY_RESISTANCE,         { 0.56, 0.84, 0.92 } }, -- ice
}
local function StatCatColor(name)
    for _, e in ipairs(STAT_CAT_COLORS) do
        if e[1] and e[1] == name then return e[2] end
    end
    return T.glow
end
SHEET.CatColor = StatCatColor
local function StyleStatRow(fr)
    if not fr or fr.cysOwn then return end
    if fr.Title and not fr.Value then
        local bg = fr.Background
        if bg then
            bg:SetAlpha(0)
            if bg.cysBand then bg.cysBand:Hide(); if bg.cysBand.cysLine then bg.cysBand.cysLine:Hide() end end
        end
        if not fr.cysCatL then
            fr.cysCatL = Own(fr:CreateTexture(nil, "ARTWORK"))
            fr.cysCatR = Own(fr:CreateTexture(nil, "ARTWORK"))
            -- the rows scroll to half-pixel spots, where a snapped 1 px line rounds to nothing: no snapping here
            for _, l in ipairs({ fr.cysCatL, fr.cysCatR }) do
                l:SetHeight(1)
                if l.SetSnapToPixelGrid then l:SetSnapToPixelGrid(false) end
                if l.SetTexelSnappingBias then l:SetTexelSnappingBias(0) end
            end
            fr.cysCatL:SetPoint("LEFT", fr, "LEFT", 8, 0)
            fr.cysCatL:SetPoint("RIGHT", fr.Title, "LEFT", -6, 0)
            fr.cysCatR:SetPoint("LEFT", fr.Title, "RIGHT", 6, 0)
            fr.cysCatR:SetPoint("RIGHT", fr, "RIGHT", -8, 0)
        end
        local okT, txt = pcall(fr.Title.GetText, fr.Title)
        local c = StatCatColor(okT and txt or nil)
        fr.Title:SetTextColor(c[1], c[2], c[3])
        fr.cysCatL:SetColorTexture(c[1], c[2], c[3], 0.6)
        fr.cysCatR:SetColorTexture(c[1], c[2], c[3], 0.6)
    elseif fr.Value then
        if fr.Label then fr.Label:SetTextColor(0.82, 0.82, 0.82) end
        local c = SHEET.On() and SHEET.RowColor(fr)
        if c then fr.Value:SetTextColor(c[1], c[2], c[3]) else fr.Value:SetTextColor(1, 1, 1) end
    end
end
local function StyleStatRows(box)
    if not box or not box.ForEachFrame then return end
    local p = box:GetParent()
    if not p or (p ~= Get("CharacterStatsPaneScrollBox") and p ~= Get("CharacterStatsPanePetScrollBox")) then return end
    local db = CysUIDB and CysUIDB.skins
    if db and db.statcolors == false then return end
    box:ForEachFrame(function(fr) Safe(StyleStatRow, fr) end)
end

local function SkinCharacterForever()
    local f = Get("CharacterFrame")
    if not f or f.cysForeverSkin then return end
    f.cysForeverSkin = true
    Strip(f)
    local sheet = SHEET.On()
    local panel = sheet and SHEET.Panel(f) or Panel(f, 0, 0, 0, 0)
    SkinClose(f.CloseButton or Get("CharacterFrameCloseButton"), panel)
    TitleText(Get("CharacterFrameTitleText"))
    if f.TitleContainer then
        Blank(f.TitleContainer)
        -- Blizzard leaves room for the portrait on the left; without it the name sits in the true middle
        if sheet then f.TitleContainer:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -1) end
    end
    -- a hairline between the model side and the stats side, in place of Blizzard's stone divider
    local left = f.LeftPaneHost
    if left then
        local line = Own(f:CreateTexture(nil, "ARTWORK"))
        local c, inset = sheet and SHEET.line or T.line, sheet and 8 or 0
        line:SetColorTexture(c[1], c[2], c[3], 1)
        line:SetWidth(1)
        line:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, -inset)
        line:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 0, inset)
        if sheet then SHEET.divider = line end
    end
    -- left side: the rock strip behind "Level 5 Shaman" becomes a flat band with a gold line, and the race
    -- picture behind the model goes, so the model stands on the dark panel
    local pd = Get("PaperDollFrame")
    local strip = pd and pd.TopBackgroundStripHost
    if strip and not strip.cysBand then
        for _, k in ipairs({ "TopBackgroundStrip", "TopBackgroundStripBottomEdge" }) do
            if strip[k] then strip[k]:SetAlpha(0) end
        end
    end
    if strip and not strip.cysBand and not sheet then -- the clean sheet has no band, only the words
        -- same look as the stat headers on the right: a flat band set in from the edges, gold line under it
        local src = strip.TopBackgroundStrip or strip
        local band = Own(strip:CreateTexture(nil, "ARTWORK"))
        band:SetColorTexture(T.selected[1], T.selected[2], T.selected[3], 1)
        band:SetPoint("TOPLEFT", src, "TOPLEFT", 6, -3)
        band:SetPoint("BOTTOMRIGHT", src, "BOTTOMRIGHT", -6, 3)
        local line = Own(strip:CreateTexture(nil, "OVERLAY"))
        line:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT")
        strip.cysBand = band
    end
    local function FadeModelBg()
        local ms = Get("CharacterModelScene") or (pd and pd.CharacterModelScene)
        if not ms then return end
        for _, k in ipairs({ "BackgroundTopLeft", "BackgroundTopRight", "BackgroundBotLeft", "BackgroundBotRight",
            "BackgroundOverlay" }) do
            if ms[k] and ms[k].SetAlpha then ms[k]:SetAlpha(0) end
        end
    end
    FadeModelBg()

    local hooked = {}
    local function HookLists(root, depth)
        if depth > 6 then return end
        for _, c in ipairs(Kids(root)) do
            if not c.cysOwn then
                if c.GetScrollTarget and not hooked[c] then
                    hooked[c] = true
                    local function Again() Safe(ForeverFadeTree, c, 0); Safe(StyleStatRows, c) end
                    for _, m in ipairs({ "FullUpdate", "Update" }) do
                        if type(c[m]) == "function" then pcall(hooksecurefunc, c, m, Again) end
                    end
                    if c.RegisterCallback and ScrollBoxListMixin and ScrollBoxListMixin.Event
                        and ScrollBoxListMixin.Event.OnDataRangeChanged then
                        pcall(c.RegisterCallback, c, ScrollBoxListMixin.Event.OnDataRangeChanged, Again, panel)
                    end
                    -- recycled stat rows: recolor each one right after Blizzard fills it
                    local okV, view = pcall(function() return c.GetView and c:GetView() end)
                    if okV and view and view.RegisterCallback and ScrollBoxListViewMixin and ScrollBoxListViewMixin.Event
                        and ScrollBoxListViewMixin.Event.OnInitializedFrame then
                        pcall(view.RegisterCallback, view, ScrollBoxListViewMixin.Event.OnInitializedFrame,
                            function(_, fr) if StyleStatRows ~= nil then Safe(function()
                                local p = c:GetParent()
                                local db = CysUIDB and CysUIDB.skins
                                if (p == Get("CharacterStatsPaneScrollBox") or p == Get("CharacterStatsPanePetScrollBox"))
                                    and not (db and db.statcolors == false) then StyleStatRow(fr) end
                            end) end end, panel)
                    end
                end
                HookLists(c, depth + 1)
            end
        end
    end
    local function Refresh()
        Safe(FadeModelBg)
        Safe(SkinForeverStatTabs)
        -- Equipment Manager (Forever's built-in sets pane): the red Equip / Save buttons and New Set get the flat Cys look
        local function SkinSetButtons()
            for _, name in ipairs({ "PaperDollFrameEquipSet", "PaperDollFrameSaveSet" }) do Safe(FlatButton, Get(name)) end
            local pane = Get("PaperDollFrame") and PaperDollFrame.EquipmentManagerPane
            if pane then
                for _, k in ipairs({ "EquipSet", "SaveSet" }) do if pane[k] then Safe(FlatButton, pane[k]) end end
                local function Walk(fr, depth)
                    if depth > 6 then return end
                    for _, c in ipairs(Kids(fr)) do
                        if not c.cysOwn and c.GetObjectType and c:GetObjectType() == "Button" and not c.cysSkinned then
                            local fs = c.GetFontString and c:GetFontString()
                            local okT, txt = pcall(function() return (fs and fs:GetText()) or (c.text and c.text:GetText()) end)
                            if okT and type(txt) == "string" and txt == (NEW_SET or "New Set") then Safe(FlatButton, c) end
                        end
                        Walk(c, depth + 1)
                    end
                end
                Safe(Walk, pane, 0)
            end
        end
        Safe(SkinSetButtons)
        if not CUI.cysSetBtnHooks then
            CUI.cysSetBtnHooks = true
            if PaperDollFrame then PaperDollFrame:HookScript("OnShow", function() Safe(SkinSetButtons) end) end
            if PaperDollEquipmentManagerPane_Update then hooksecurefunc("PaperDollEquipmentManagerPane_Update", function() Safe(SkinSetButtons) end) end
        end
        Safe(ForeverFadeTree, f, 0)
        Safe(HookLists, f, 0)
        local tabs = f.ModeTabs and f.ModeTabs.Tabs
        if sheet then Safe(SHEET.Refresh, f)
        elseif tabs then for _, t in ipairs(tabs) do Safe(SkinForeverSideTab, t); if t.cysPaint then Safe(t.cysPaint) end end end
    end
    local function Later()
        Refresh()
        if C_Timer and C_Timer.After then C_Timer.After(0.05, Refresh) end
    end
    f:HookScript("OnShow", Later)
    for _, m in ipairs({ "ShowSubFrame", "RefreshDisplay", "RefreshRightPane", "OnModeTabClicked" }) do
        if type(f[m]) == "function" then pcall(hooksecurefunc, f, m, Later) end
    end
    Safe(SkinSlots, f)
    Refresh()
end

--------------------------------------------------------------------------------
-- WoW Forever's built-in damage meter (Blizzard_DamageMeter): flat dark windows with a hairline edge, a flat
-- header band, flat bars on a dark track. Only looks are changed (textures, alpha); the numbers are the game's.
--------------------------------------------------------------------------------
local FLAT_TEX = "Interface\\Buttons\\WHITE8X8"

local function SkinMeterEntry(e)
    if not e or e.cysOwn or not e.GetStatusBar then return end
    local okB, bar = pcall(e.GetStatusBar, e)
    if not okB or not bar then return end
    if not e.cysMeter then
        e.cysMeter = true
        -- keep Blizzard's colour (class / ally / enemy); only the glossy texture becomes flat
        local tex = bar:GetStatusBarTexture()
        local r, g, b = 1, 1, 1
        if tex and tex.GetVertexColor then r, g, b = tex:GetVertexColor() end
        bar:SetStatusBarTexture(FLAT_TEX)
        tex = bar:GetStatusBarTexture()
        if tex and r then tex:SetVertexColor(r, g, b) end
        local track = Own(bar:CreateTexture(nil, "BACKGROUND", nil, -8))
        track:SetAllPoints(bar)
        track:SetColorTexture(T.field[1], T.field[2], T.field[3], 0.85)
        e.cysTrack = track
        local function Restyle()
            for _, k in ipairs({ "Background", "BackgroundEdge" }) do
                if bar[k] and bar[k].SetAlpha then bar[k]:SetAlpha(0) end
            end
            local t = bar:GetStatusBarTexture()
            if t and t.GetTexture then
                local okT, cur = pcall(t.GetTexture, t)
                if okT and cur ~= nil and cur ~= FLAT_TEX and not (type(cur) == "string" and cur:find("WHITE8X8")) then
                    local cr, cg, cb = t:GetVertexColor()
                    bar:SetStatusBarTexture(FLAT_TEX)
                    t = bar:GetStatusBarTexture()
                    if t and cr then t:SetVertexColor(cr, cg, cb) end
                end
            end
        end
        e.cysRestyle = Restyle
        for _, m in ipairs({ "UpdateStyle", "SetupSharedStyleBackground" }) do
            if type(e[m]) == "function" then pcall(hooksecurefunc, e, m, function() Safe(Restyle) end) end
        end
        local okI, holder = pcall(e.GetIcon, e)
        local iconFrame = e.Icon
        if iconFrame and iconFrame.GetObjectType and iconFrame:GetObjectType() == "Frame" and not iconFrame.cysEdge then
            iconFrame.cysEdge = W.Border(iconFrame, 1, T.line, "OVERLAY")
        end
    end
    if e.cysRestyle then Safe(e.cysRestyle) end
end

local function SkinMeterWindow(w)
    if not w or w.cysMeterWin then
        return
    end
    w.cysMeterWin = true
    if w.Header then w.Header:SetAlpha(0) end
    -- dark panel behind the whole window, with the usual edge
    local bd = Own(CreateFrame("Frame", nil, w))
    bd:SetAllPoints(w)
    bd:SetFrameLevel(max(w:GetFrameLevel() - 1, 0))
    W.Texture(bd, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.8 }):SetAllPoints()
    W.Border(bd, 1, T.border, "BORDER")
    w.cysPanel = bd
    -- the header becomes a flat band with a gold line under it
    if w.Header then
        local band = Own(w:CreateTexture(nil, "BACKGROUND", nil, 1))
        band:SetColorTexture(T.selected[1], T.selected[2], T.selected[3], 1)
        band:SetPoint("TOPLEFT", w.Header, "TOPLEFT", 1, -1)
        band:SetPoint("BOTTOMRIGHT", w.Header, "BOTTOMRIGHT", -1, 2)
        local line = Own(w:CreateTexture(nil, "BORDER"))
        line:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT")
    end
    -- the bars are made on demand in a scrolling list: restyle whenever the list updates
    local mc = w.MinimizeContainer or w
    local box = mc.ScrollBox or w.ScrollBox
    local function Each()
        if box and box.GetScrollTarget then
            local okT, target = pcall(box.GetScrollTarget, box)
            if okT and target then for _, c in ipairs(Kids(target)) do SkinMeterEntry(c) end end
        end
        if mc.LocalPlayerEntry then SkinMeterEntry(mc.LocalPlayerEntry) end
    end
    if box then
        for _, m in ipairs({ "FullUpdate", "Update" }) do
            if type(box[m]) == "function" then pcall(hooksecurefunc, box, m, function() Safe(Each) end) end
        end
        if box.RegisterCallback and ScrollBoxListMixin and ScrollBoxListMixin.Event
            and ScrollBoxListMixin.Event.OnDataRangeChanged then
            pcall(box.RegisterCallback, box, ScrollBoxListMixin.Event.OnDataRangeChanged, function() Safe(Each) end, bd)
        end
    end
    w:HookScript("OnShow", function() Safe(Each) end)
    Safe(Each)
end

local function SkinDamageMeter()
    local dm = Get("DamageMeter")
    if not dm then return end
    local function All()
        for i = 1, 5 do
            local okW, w = pcall(dm.GetSessionWindow, dm, i)
            if okW and w then SkinMeterWindow(w) end
        end
    end
    All()
    -- extra windows are made later (the + in the meter's settings)
    for _, m in ipairs({ "SetupSessionWindow", "CreateWindowData", "RefreshLayout" }) do
        if type(dm[m]) == "function" then pcall(hooksecurefunc, dm, m, function() Safe(All) end) end
    end
end

-- Blizzard's own class art for the open talent tree, drawn dim behind the talent buttons
local TALENT_ART = { -- fallback file names per class and tab, in tab order
    DRUID = { "DruidBalance", "DruidFeralCombat", "DruidRestoration" },
    HUNTER = { "HunterBeastMastery", "HunterMarksmanship", "HunterSurvival" },
    MAGE = { "MageArcane", "MageFire", "MageFrost" },
    PALADIN = { "PaladinHoly", "PaladinProtection", "PaladinCombat" },
    PRIEST = { "PriestDiscipline", "PriestHoly", "PriestShadow" },
    ROGUE = { "RogueAssassination", "RogueCombat", "RogueSubtlety" },
    SHAMAN = { "ShamanElementalCombat", "ShamanEnhancement", "ShamanRestoration" },
    WARLOCK = { "WarlockCurses", "WarlockSummoning", "WarlockDestruction" },
    WARRIOR = { "WarriorArms", "WarriorFury", "WarriorProtection" },
}
local function TalentArt(f, panel)
    if f.cysArt then return end
    local art = Own(CreateFrame("Frame", nil, panel))
    art:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -2) -- the whole window, behind the title, header and bottom row
    art:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -2, 2)
    art:SetFrameLevel(panel:GetFrameLevel() + 1)
    f.cysArt = art
    local pieces = {
        -- the pictures hold 256 + 128 rows but only about 76 of the lower 128 are drawn on; crop the empty rest
        -- so the art fills the whole window
        TopLeft = { "TOPLEFT", 0.8, 256 / 332 }, TopRight = { "TOPRIGHT", 0.2, 256 / 332 },
        BottomLeft = { "BOTTOMLEFT", 0.8, 76 / 332, 76 / 128 }, BottomRight = { "BOTTOMRIGHT", 0.2, 76 / 332, 76 / 128 },
    }
    local tex = {}
    for name, d in pairs(pieces) do
        local t = art:CreateTexture(nil, "ARTWORK")
        t:SetPoint(d[1])
        t:SetVertexColor(0.62, 0.62, 0.62)
        t:SetAlpha(0.8)
        if d[4] then t:SetTexCoord(0, 1, 0, d[4]) end
        tex[name] = t
    end
    local lastTab, lastW, lastH
    local function Selected()
        local tab = f.selectedTab
        if not tab and PanelTemplates_GetSelectedTab then tab = PanelTemplates_GetSelectedTab(f) end
        return tonumber(tab) or 1
    end
    local function FileFor(tab)
        local _, class = UnitClass("player")
        if GetTalentTabInfo then
            local ok, a, b, c, d, e, g = pcall(GetTalentTabInfo, tab)
            if ok then
                for _, v in ipairs({ a, b, c, d, e, g }) do
                    if type(v) == "string" and class and string.find(string.lower(v), string.lower(class), 1, true) == 1 then return v end
                end
            end
        end
        local list = class and TALENT_ART[class]
        return list and list[tab]
    end
    local function Refresh()
        local tab = Selected()
        local w, h = art:GetWidth(), art:GetHeight()
        if tab ~= lastTab then
            lastTab = tab
            local file = FileFor(tab)
            for name, t in pairs(tex) do
                if file then t:SetTexture("Interface\\TalentFrame\\" .. file .. "-" .. name); t:Show() else t:Hide() end
            end
            lastW = nil
        end
        if w ~= lastW or h ~= lastH then
            lastW, lastH = w, h
            for name, d in pairs(pieces) do tex[name]:SetSize(max(w * d[2], 1), max(h * d[3], 1)) end
        end
    end
    art:SetScript("OnUpdate", Refresh) -- every frame: only compares a few numbers, and the art swaps with the tab at once
    art:HookScript("OnShow", Refresh)
    Refresh()
end

local function SkinTalents()
    local f = Get("TalentFrame") or Get("PlayerTalentFrame")
    if not f then return end
    Strip(f, function(r) -- keep the talent-tree background art, only the window frame goes
        local n = r:GetName()
        return n and n:find("Background") ~= nil
    end)
    local panel = Panel(f, 11, -12, -32, 76)
    SkinClose(Get("TalentFrameCloseButton") or Get("PlayerTalentFrameCloseButton"), panel)
    HookTabs()
    SkinTabs("TalentFrameTab", 4, nil, nil, panel)
    SkinTabs("PlayerTalentFrameTab", 4, nil, nil, panel)
    SkinTree(f, 3)
    TalentArt(f, panel)
end

local function SkinMacros()
    local f = Get("MacroFrame")
    if not f then return end
    Strip(f)
    local panel = Panel(f, 0, 3, 26, -8) -- reaches down past the Delete / New / Exit row
    SkinClose(Get("MacroFrameCloseButton"), panel)
    -- the macro list's scroll bar, and the box around the macro text
    local sel = f.MacroSelector
    if sel and sel.ScrollBar then Safe(SkinMinimalScrollBar, sel.ScrollBar) end
    local tb = Get("MacroFrameTextBackground")
    if tb and not tb.cysBox then
        tb.cysBox = true
        if tb.NineSlice then tb.NineSlice:SetAlpha(0) end
        Blank(tb)
        Box(tb, T.line, 0, 0)
    end
    if sel and sel.ScrollBar then
        for _, k in ipairs({ "Background", "Backplate" }) do
            local part = sel.ScrollBar[k]
            if part and part.SetAlpha then part:SetAlpha(0) end
        end
    end
    HookTabs()
    SkinTabs("MacroFrameTab", 2, nil, { 4, -3, -4, 3 })
    SkinTree(f, 4)
    local pop = Get("MacroPopupFrame")
    if pop then
        Strip(pop)
        Panel(pop, 6, -6, -6, 6)
        SkinTree(pop, 3)
    end

    -- The icon slots (the macro list, the selected macro and the icon picker) keep the stone slot art.
    -- The list is recycled by its scroll box, so look again now and then while the window is open.
    local function SkinSlot(btn)
        if not btn or btn.cysSlot or btn.cysOwn then return end
        local okT, typ = pcall(btn.GetObjectType, btn)
        if not okT or (typ ~= "Button" and typ ~= "CheckButton") then return end
        local name = btn.GetName and btn:GetName()
        local icon = btn.Icon or btn.icon or (name and _G[name .. "Icon"])
        if not (icon and icon.SetTexCoord) then return end
        btn.cysSlot = true
        local hl = btn.GetHighlightTexture and btn:GetHighlightTexture()
        local ck = btn.GetCheckedTexture and btn:GetCheckedTexture()
        Blank(btn, function(r)
            return r == icon or r == hl or r == ck or r == btn.SelectedTexture or r == btn.Selected
        end)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        Box(btn, T.line, 0, 0)
    end
    local function Each(root, depth)
        if not root then return end
        for _, c in ipairs(Kids(root)) do
            Safe(SkinSlot, c)
            if depth > 1 then Each(c, depth - 1) end
        end
    end
    local function SlotPass()
        Each(f.MacroSelector, 5)
        Safe(SkinSlot, Get("MacroFrameSelectedMacroButton"))
        Each(Get("MacroPopupFrame"), 6)
    end
    SlotPass()
    if not f.cysSlotHook then
        f.cysSlotHook = true
        local ticker
        f:HookScript("OnShow", function()
            SlotPass()
            if ticker then ticker:Cancel() end
            ticker = C_Timer.NewTicker(0.4, SlotPass)
        end)
        f:HookScript("OnHide", function()
            if ticker then ticker:Cancel(); ticker = nil end
        end)
        if f:IsShown() then
            ticker = C_Timer.NewTicker(0.4, SlotPass)
        end
    end
end

-- Loot window (the "Items" box): flat panel that shrinks to fit the items, plain X, full-width flat rows
-- Where the loot window opens: Blizzard's own spot, under the mouse (the game's own "loot at mouse" option),
-- or a fixed spot you move in /cui layout.
local function ApplyLootCursorSetting()
    local mode = DB().lootPos or "fixed"
    pcall(SetCVar, "lootUnderMouse", mode == "cursor" and "1" or "0")
end

-- the loot window position buttons live on the Loot page (GroupLoot.lua)
Skins.DB = DB
Skins.ApplyLootCursorSetting = ApplyLootCursorSetting

local function SetupLootPosition(f)
    ApplyLootCursorSetting()
    local holder = CreateFrame("Frame", "CysUILootAnchor", UIParent)
    holder:SetSize(190, 80)
    CUI:RegisterMovable(holder, "lootwindow", "Loot Window\n(when set to Fixed spot)", { point = "CENTER", x = 0, y = 120 })
    local busy = false
    -- Blizzard's panel system moves the window to the left edge when it opens, so we move it back
    -- right after, and again one frame later.
    local function Place()
        local mode = DB().lootPos or "fixed"
        if mode == "default" or busy then return end
        busy = true
        f:ClearAllPoints()
        if mode == "cursor" then
            local x, y = GetCursorPosition()
            local s = UIParent:GetEffectiveScale()
            local fw, fh = f:GetWidth() or 190, f:GetHeight() or 120
            x, y = x / s - 40, y / s + 30
            x = max(0, min(x, UIParent:GetWidth() - fw))
            y = max(fh, min(y, UIParent:GetHeight()))
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
        else
            f:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
        end
        busy = false
    end
    f:HookScript("OnShow", function()
        Place()
        C_Timer.After(0, Place)
    end)
    hooksecurefunc(f, "SetPoint", function(_, _, relativeTo)
        if (DB().lootPos or "fixed") == "fixed" and relativeTo ~= holder then Place() end
    end)
end

local function SkinLoot()
    local f = Get("LootFrame")
    if not f then return end
    Safe(SetupLootPosition, f)
    Strip(f)
    local panel = Panel(f, 0, 0, 0, 0)
    SkinClose(f.CloseButton or Get("LootFrameCloseButton"), panel)
    TitleText(f.TitleContainer and f.TitleContainer.TitleText)

    local rows = {}
    for i = 1, 4 do
        local b = Get("LootButton" .. i)
        if b then
            local nf = Get("LootButton" .. i .. "NameFrame")
            if nf then nf:SetAlpha(0) end
            -- Blizzard parks the first row 68px down to clear its stone title; with that gone, pull the rows up
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 9, -(36 + (i - 1) * 41))
            local box = Own(CreateFrame("Frame", nil, b))
            box:SetFrameLevel(max(b:GetFrameLevel() - 1, 0))
            W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
            W.Border(box, 1, T.line, "BORDER")
            rows[i] = { b = b, box = box }
        end
    end

    -- Blizzard's own title is inset off-center and re-laid-out by the game, so hide it and draw our own
    local ownTitle = W.Text(panel, 12, T.accent, "CENTER")
    ownTitle:SetPoint("TOP", panel, "TOP", -4, -10)
    ownTitle:SetText(ITEMS or "Items")
    local function HideOrigTitle()
        local c = f.TitleContainer
        if c and c.TitleText then c.TitleText:SetAlpha(0) end
        if f.TitleText then f.TitleText:SetAlpha(0) end
        local t = Get("LootFrameTitleText"); if t then t:SetAlpha(0) end
        for _, host in ipairs({ f, c }) do
            if host and host.GetRegions then
                for _, rg in ipairs({ host:GetRegions() }) do
                    if rg.GetObjectType and rg:GetObjectType() == "FontString" and rg ~= ownTitle and rg:GetText() == (ITEMS or "Items") then
                        rg:SetAlpha(0)
                    end
                end
            end
        end
    end
    -- rows run from the icon to the panel's right edge; the panel ends just under the last item
    local function Refit()
        HideOrigTitle()
        -- the game re-parks the first row 68px down every time the window updates; pull the rows back up
        for i, r in ipairs(rows) do
            r.b:ClearAllPoints()
            r.b:SetPoint("TOPLEFT", f, "TOPLEFT", 9, -(36 + (i - 1) * 41))
        end
        local top, lastBottom = panel:GetTop(), nil
        if not top then return end
        for _, r in ipairs(rows) do
            if r.b:IsShown() and r.b:GetTop() then
                r.box:ClearAllPoints()
                r.box:SetPoint("TOPLEFT", r.b, "TOPLEFT", -2, 2)
                r.box:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, r.b:GetTop() - top + 2)
                r.box:SetHeight(r.b:GetHeight() + 4)
                lastBottom = r.b:GetBottom()
            end
        end
        local paged = (LootFrameDownButton and LootFrameDownButton:IsShown()) or (LootFrameUpButton and LootFrameUpButton:IsShown())
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        if lastBottom and not paged and f:GetBottom() then
            panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, max(lastBottom - f:GetBottom() - 14, 0))
        else
            panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        end
    end
    f:HookScript("OnShow", function()
        Safe(Refit)
        if C_Timer and C_Timer.After then C_Timer.After(0.05, function() Safe(Refit) end) end
    end)
    if hooksecurefunc and LootFrame_Update then hooksecurefunc("LootFrame_Update", function() Safe(Refit) end) end
    SkinTree(f, 2)
end

-- Quest dialog (accept / progress / turn in) and the shared QuestInfo text: dark ink -> light text
local function SetColor(fs, c)
    if fs and fs.SetTextColor then fs:SetTextColor(c[1], c[2], c[3]) end
end
local LIGHT = { 0.88, 0.88, 0.88 }

-- WoW Forever: quest titles carry a black colour code inside the text itself (|cff000000...), so a text colour
-- can't brighten them. Swap that code for white. (Classic Era's titles have no such code, so nothing changes there.)
local function LightenInlineBlack(fs)
    if not (fs and fs.GetText and fs.SetText) then return end
    local ok, t = pcall(fs.GetText, fs)
    if not ok or type(t) ~= "string" or CysUICompat.Secret(t) or not t:find("|c[fF][fF]000000") then return end -- locked text can't be read
    fs:SetText((t:gsub("|c[fF][fF]000000", "|cffeeeeee")))
end

-- WoW Forever: windows built on the newer button-frame template put their bottom buttons and scroll bar on the
-- themed border, outside the frame's own edges. Stretch our panel each time the window shows so they sit inside.
local function FitPanelToButtons(f, panel, l, t)
    if not (f and panel) then return end
    local function Fit()
        local fb, fr = f:GetBottom(), f:GetRight()
        if not (fb and fr) then return end
        local minB, maxR = fb, fr
        local function Look(frame, depth)
            if depth > 4 then return end
            for _, c in ipairs(Kids(frame)) do
                -- one odd child (a protected frame, say) must not stop the whole fit
                pcall(function()
                    if c == panel or c.cysOwn or not c:IsShown() then return end
                    local kind = c:GetObjectType()
                    local name = c.GetName and c:GetName() or ""
                    local isTab = type(name) == "string" and name:find("Tab")
                    local isBar = c.Track or c.Thumb or c.GetScrollPercentage
                    -- a scroll area's contents (quest reward items, say) run past the window and are clipped:
                    -- they must not stretch the panel, so don't look inside one
                    if kind == "ScrollFrame" or c.GetScrollTarget then return end
                    if (kind == "Button" and not isTab) or isBar then
                        local b, r = c:GetBottom(), c:GetRight()
                        if b and b < minB then minB = b end
                        if r and r > maxR then maxR = r end
                    end
                    if not isBar then Look(c, depth + 1) end
                end)
            end
        end
        Look(f, 0)
        local dy = (minB < fb) and max(minB - fb - 6, -60) or 0 -- bottom buttons hang ~30px out; never stretch further
        local dx = (maxR > fr) and (maxR - fr + 6) or 0
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", f, "TOPLEFT", l or 0, t or 0)
        panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", dx, dy)
    end
    f:HookScript("OnShow", function()
        Safe(Fit)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.05, function() Safe(Fit) end)
            C_Timer.After(0.3, function() Safe(Fit) end)
        end
    end)
    if f:IsShown() then Safe(Fit) end
end

-- WoW Forever: text drawn dark for the old parchment (headers, gossip options, charter lines) becomes light;
-- big fancy headers turn gold. Inline black colour codes are swapped too.
local function BrightenDarkText(fr, depth)
    depth = depth or 0
    if not fr or depth > 7 or fr.cysOwn then return end
    for _, r in ipairs({ fr:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "FontString" and not r.cysOwn then
            local ok, cr, cg, cb = pcall(r.GetTextColor, r)
            if ok and cr and (cr + cg + cb) < 0.9 then
                local _, size = r:GetFont()
                SetColor(r, (size or 0) >= 15 and T.accent or LIGHT)
            end
            LightenInlineBlack(r)
        end
    end
    for _, c in ipairs(Kids(fr)) do BrightenDarkText(c, depth + 1) end
end
local function BrightenOnShow(f)
    if not f or f.cysBright then return end
    f.cysBright = true
    local function Go() Safe(BrightenDarkText, f, 0) end
    f:HookScript("OnShow", function()
        Go()
        if C_Timer and C_Timer.After then C_Timer.After(0.05, Go); C_Timer.After(0.3, Go) end
    end)
    if f:IsShown() then Go() end
end


-- WoW Forever shows the same quest text (QuestInfo) in two places: the NPC quest window, which Cys's UI makes dark,
-- and the Map & Quest Log, which keeps Blizzard's light parchment. Light text only belongs in the dark one.
local function QuestTextOnParchment()
    local qf = Get("QuestFrame")
    return not (qf and qf:IsShown())
end

local PARCHMENT_TEXT, PARCHMENT_TITLE = { 0.18, 0.12, 0.06 }, { 0, 0, 0 }
if GetMaterialTextColors then
    local ok, text, title = pcall(GetMaterialTextColors, "Parchment")
    if ok and type(text) == "table" and text[1] then PARCHMENT_TEXT = { text[1], text[2], text[3] } end
    if ok and type(title) == "table" and title[1] then PARCHMENT_TITLE = { title[1], title[2], title[3] } end
end

-- The NPC greeting (its text, the Current / Available Quests headings and the quest list) only ever shows in the
-- dark NPC window, never on the map's parchment, so it is always painted light - also when the window swaps panels
-- without closing (turn in a quest and the NPC has another one), when the parchment check can't tell.
local SKIN_LIGHT = LIGHT

-- WoW Forever re-inks the greeting text and headings with the parchment colour after we paint them, and can also
-- tint them through the vertex colour (a multiply on top of the text colour), which turns white into brown.
-- Lock these few strings: whenever anything paints them dark, put our colour straight back.
local function LockLight(fs, c)
    if not (fs and fs.SetTextColor) then return end
    fs.cysLockColor = c
    if not fs.cysLocked and hooksecurefunc then
        fs.cysLocked = true
        hooksecurefunc(fs, "SetTextColor", function(self, r, g, b)
            if self.cysLockBusy or not self.cysLockColor then return end
            if type(r) == "number" and (r + (g or 0) + (b or 0)) < 1.2 then
                self.cysLockBusy = true
                local lc = self.cysLockColor
                self:SetTextColor(lc[1], lc[2], lc[3])
                self.cysLockBusy = nil
            end
        end)
        if fs.SetVertexColor then
            hooksecurefunc(fs, "SetVertexColor", function(self, r, g, b)
                if self.cysLockBusy then return end
                if type(r) == "number" and (r < 0.99 or (g or 1) < 0.99 or (b or 1) < 0.99) then
                    self.cysLockBusy = true
                    self:SetVertexColor(1, 1, 1)
                    self.cysLockBusy = nil
                end
            end)
        end
    end
    fs.cysLockBusy = true
    fs:SetTextColor(c[1], c[2], c[3])
    if fs.SetVertexColor then pcall(fs.SetVertexColor, fs, 1, 1, 1) end
    if fs.GetAlpha and fs:GetAlpha() < 1 then fs:SetAlpha(1) end
    fs.cysLockBusy = nil
end

local function PaintGreeting()
    for _, fs in ipairs({ Get("CurrentQuestsText"), Get("AvailableQuestsText"), Get("QuestFrameNpcNameText") }) do
        LockLight(fs, T.accent)
    end
    LockLight(Get("GreetingText"), SKIN_LIGHT)
    for i = 1, 32 do -- the list of quests an NPC offers / wants back
        local b = Get("QuestTitleButton" .. i)
        local fs = b and b.GetFontString and b:GetFontString()
        if fs then SetColor(fs, SKIN_LIGHT); LightenInlineBlack(fs) end
    end
    -- WoW Forever builds that list from a pool of unnamed buttons, written in parchment ink
    local gp = Get("QuestFrameGreetingPanel")
    local pool = gp and gp.titleButtonPool
    if pool and pool.EnumerateActive then
        for b in pool:EnumerateActive() do
            local fs = b.GetFontString and b:GetFontString()
            if fs then SetColor(fs, SKIN_LIGHT); LightenInlineBlack(fs) end
        end
    end
end

local function PaintQuestDialog()
    PaintGreeting()
    local parchment = QuestTextOnParchment()
    local gold = parchment and PARCHMENT_TITLE or T.accent
    local LIGHT = parchment and PARCHMENT_TEXT or LIGHT
    local rf = Get("QuestInfoRewardsFrame")
    for _, fs in ipairs({ Get("QuestInfoTitleHeader"), Get("QuestInfoDescriptionHeader"), Get("QuestInfoObjectivesHeader"),
        rf and rf.Header, Get("QuestProgressTitleText"), Get("QuestProgressRequiredItemsText") }) do
        SetColor(fs, gold)
    end
    for _, fs in ipairs({ Get("QuestInfoDescriptionText"), Get("QuestInfoObjectivesText"), Get("QuestInfoGroupSize"),
        Get("QuestInfoRewardText"), Get("QuestInfoSpellObjectiveLearnLabel"), Get("QuestInfoRequiredMoneyText"),
        rf and rf.ItemChooseText, rf and rf.ItemReceiveText, rf and rf.PlayerTitleText,
        rf and rf.XPFrame and rf.XPFrame.ReceiveText, Get("QuestProgressText"), Get("QuestProgressRequiredMoneyText") }) do
        SetColor(fs, LIGHT)
    end
    -- "You will learn" headings: paint the lines themselves. Writing the pool's textR / G / B (the game reads those back)
    -- tainted the quest windows.
    if rf and rf.spellHeaderPool and rf.spellHeaderPool.EnumerateActive then
        for h in rf.spellHeaderPool:EnumerateActive() do
            if h.SetVertexColor then h:SetVertexColor(LIGHT[1], LIGHT[2], LIGHT[3]) end
        end
    end
    if parchment then return end -- on parchment Blizzard's own objective and title colours are the right ones
    for i = 1, 10 do -- objectives: Blizzard paints finished ones 0.2 grey and open ones black
        local fs = Get("QuestInfoObjective" .. i)
        if fs then
            local r = fs:GetTextColor()
            if type(r) == "number" and r > 0.1 and r < 0.5 then SetColor(fs, { 0.40, 0.85, 0.40 }) else SetColor(fs, { 0.95, 0.95, 0.95 }) end
        end
    end
end

-- The quest names in gossip / quest lists carry a built-in black colour (made for the old parchment), which vanishes on
-- a dark panel. LightenInlineBlack turns it light on each line after the game wrote it. Never by replacing the game's
-- texts (NORMAL_QUEST_DISPLAY...): Blizzard's quest windows read those and then run on as CysUI (taint).
local function SkinQuestDialog()
    local f = Get("QuestFrame")
    if not f then return end
    Strip(f)
    for _, n in ipairs({ "QuestFrameRewardPanel", "QuestFrameProgressPanel", "QuestFrameDetailPanel", "QuestFrameGreetingPanel" }) do
        local p = Get(n)
        if p then
            Strip(p)
            p:HookScript("OnShow", function()
                Safe(PaintQuestDialog)
                -- Blizzard sets some colours after the panel shows: paint again next frame
                if C_Timer and C_Timer.After then C_Timer.After(0, function() Safe(PaintQuestDialog) end) end
            end)
        end
    end
    -- The game shows the greeting / detail panel BEFORE the window itself, so on first open the panel's paint thinks
    -- the text sits on the map's parchment and uses dark ink. Paint again once the window is really open.
    f:HookScript("OnShow", function()
        Safe(PaintQuestDialog)
        if C_Timer and C_Timer.After then C_Timer.After(0, function() Safe(PaintQuestDialog) end) end
    end)
    local panel = Panel(f, 11, -12, -30, 60)
    FitPanelToButtons(f, panel, 0, 0) -- Forever: new window shape
    SkinClose(Get("QuestFrameCloseButton"), panel)
    SkinTree(f, 3)
    PaintQuestDialog()
    if hooksecurefunc then
        if QuestInfo_Display then hooksecurefunc("QuestInfo_Display", function() Safe(PaintQuestDialog) end) end
        if QuestInfo_ShowObjectives then hooksecurefunc("QuestInfo_ShowObjectives", function() Safe(PaintQuestDialog) end) end
    end
end

-- NPC gossip window. Its text lives in a scrolling list built on demand, so repaint after each update.
local function SkinGossip()
    local f = Get("GossipFrame")
    if not f then return end
    Strip(f)
    Blank(f.GreetingPanel)
    local panel = Panel(f, 0, 0, 0, 0)
    FitPanelToButtons(f, panel, 0, 0)
    SkinClose(f.CloseButton or Get("GossipFrameCloseButton"), panel)
    local sb = f.GreetingPanel and f.GreetingPanel.ScrollBar
    if sb then sb:SetAlpha(0.35) end
    SkinTree(f, 3)
    local function Paint()
        local box = f.GreetingPanel and f.GreetingPanel.ScrollBox
        local target = box and box.GetScrollTarget and box:GetScrollTarget()
        if not target then return end
        for _, c in ipairs(Kids(target)) do
            SetColor(c.GreetingText, LIGHT)
            local fs = c.GetFontString and c:GetFontString()
            SetColor(fs, LIGHT)
            LightenInlineBlack(fs)
        end
    end
    local function Later() Safe(Paint); if C_Timer and C_Timer.After then C_Timer.After(0.05, function() Safe(Paint) end) end end
    f:HookScript("OnShow", Later)
    BrightenOnShow(f)
    do
        local box = f.GreetingPanel and f.GreetingPanel.ScrollBox
        if box and box.RegisterCallback and ScrollBoxListMixin and ScrollBoxListMixin.Event then
            pcall(box.RegisterCallback, box, ScrollBoxListMixin.Event.OnDataRangeChanged, function()
                Safe(BrightenDarkText, f, 0)
            end, panel)
        end
    end
    if hooksecurefunc then
        if f.Update then hooksecurefunc(f, "Update", Later) end
        if f.UpdateScrollBox then hooksecurefunc(f, "UpdateScrollBox", Later) end
    end
end

-- Friends / Who / Guild (the social window). Its tabs and sub-tabs are named FriendsFrameTabN / FriendsTabHeaderTabN.
local function SkinFriends()
    local f = Get("FriendsFrame")
    if not f then return end
    for _, name in ipairs({ "FriendsFrame", "FriendsListFrame", "IgnoreListFrame", "WhoFrame", "GuildFrame",
        "GuildPlayerStatusFrame", "GuildStatusFrame", "FriendsTabHeader", "WhoFrameListInset", "RaidFrame", "QuickJoinFrame" }) do
        Strip(Get(name))
    end
    local icon = Get("FriendsFrameIcon")
    if icon then icon:SetAlpha(0) end
    local panel = Panel(f, 0, 0, 0, 0)
    SkinClose(Get("FriendsFrameCloseButton") or f.CloseButton, panel)
    TitleText(Get("FriendsFrameTitleText"))
    HookTabs()
    SkinTabs("FriendsFrameTab", 5, function() return PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(f) end, nil, panel)
    SkinTabs("FriendsTabHeaderTab", 3, function()
        local h = Get("FriendsTabHeader")
        return h and PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(h)
    end, { 2, -2, -2, 4 })
    SkinTree(f, 4)
    -- column headers (Who / Guild) and the action buttons that are not stone-styled
    for _, prefix in ipairs({ "WhoFrameColumnHeader", "GuildFrameColumnHeader", "GuildFrameGuildStatusColumnHeader" }) do
        for i = 1, 6 do
            local b = Get(prefix .. i)
            if b then Safe(FlatButton, b) end
        end
    end
    for _, name in ipairs({ "FriendsFrameAddFriendButton", "FriendsFrameSendMessageButton", "FriendsFrameIgnorePlayerButton",
        "FriendsFrameUnsquelchButton", "WhoFrameGroupInviteButton", "WhoFrameAddFriendButton", "WhoFrameWhoButton",
        "GuildFrameControlButton", "GuildFrameAddMemberButton", "GuildFrameGuildInformationButton" }) do
        local b = Get(name)
        if b then Safe(FlatButton, b) end
    end
    for _, name in ipairs({ "FriendsFrameFriendsScrollFrame", "FriendsFrameIgnoreScrollFrame", "WhoListScrollFrame", "GuildListScrollFrame" }) do
        local sf = Get(name)
        if sf then
            Blank(sf)
            local sb = sf.ScrollBar or Get(name .. "ScrollBar")
            if sb then Safe(SkinScrollBar, sb) end
        end
    end
    -- rows keep their text; hide the stone highlight bars
    local function Rows(self)
        for _, c in ipairs(Kids(self)) do
            if c.GetObjectType and c:GetObjectType() == "Button" and not c.cysOwn then
                local n = c:GetName() or ""
                if n:find("^FriendsFrameFriendsScrollFrameButton") or n:find("^WhoFrameButton") or n:find("^GuildFrame") then
                    local bg = c.background or Get(n .. "Background")
                    if bg and bg.SetAlpha and not bg.cysOwn then bg:SetAlpha(0) end
                end
            end
        end
    end
    f:HookScript("OnShow", function() Safe(Rows, Get("FriendsListFrame") or f) end)
end

-- BetterFriendlist ships its own dark theme (already gold-edged), so we leave its tabs, buttons and lists alone
-- and only match the window's close button. Skinning them a second time doubled every border.
local function SkinBetterFriends()
    local f = Get("BetterFriendsFrame")
    if not f then return end
    SkinClose(f.CloseButton or Get("BetterFriendsFrameCloseButton"), f)
    local ig = f.IgnoreListWindow
    if ig then SkinClose(ig.CloseButton, ig) end
    local si = Get("BetterSavedInstancesFrame")
    if si then SkinClose(si.CloseButton, si) end
end

-- Guild & Communities (the big Blizzard guild panel). Its art is spread over many keyed children, so besides the usual
-- strip we fade anything on a frame whose key names it as an inset / background / border / filigree.
local ART_PATTERNS = { "Inset", "Bg", "Background", "Border", "Streak", "Marble", "Shadow", "Filigree", "Filligree" }
local function FadeKeyedArt(w)
    if type(w) ~= "table" then return end
    for k, v in pairs(w) do
        if type(k) == "string" and type(v) == "table" and v.SetAlpha and not v.cysOwn and v ~= w then
            for _, p in ipairs(ART_PATTERNS) do
                if k:find(p) then v:SetAlpha(0) break end
            end
        end
    end
end

-- Blizzard's slim scrollbars (Back / Track / Thumb / Forward): flat gold thumb on a dark track, ^ and v arrows
function SkinMinimalScrollBar(sb)
    if not sb or sb.cysSkinned or not sb.Track then return end
    sb.cysSkinned = true
    local tr = sb.Track
    Blank(tr)
    local track = W.Texture(tr, "BACKGROUND", T.field)
    track.cysOwn = true
    track:SetAllPoints()
    local th = tr.Thumb
    if th then
        Blank(th)
        local mine = W.Texture(th, "OVERLAY", { T.brand[1], T.brand[2], T.brand[3], 1 })
        mine.cysOwn = true
        mine:SetAllPoints()
    end
    if sb.Back then SkinArrow(sb.Back, "^") end
    if sb.Forward then SkinArrow(sb.Forward, "v") end
    -- the ornate end caps and backplate of the "trim" style bar (macro list and others)
    for _, k in ipairs({ "Background", "Backplate" }) do
        local part = sb[k]
        if part and part.SetAlpha then part:SetAlpha(0) end
    end
end

-- edge: border color (default gold). A softer edge also lights up gold on hover.
local function SkinDropdown(dd, edge)
    if not dd or dd.cysSkinned then return end
    dd.cysSkinned = true
    Blank(dd, function(r) return r == dd.Arrow end)
    local box = Box(dd, edge or T.border, 0, 0)
    if edge and box and box.edges then
        dd:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow) end)
        dd:HookScript("OnLeave", function() W.SetBorder(box.edges, edge) end)
    end
end

-- the card beside the member list when you click somebody: name, zone, rank, notes
function SHEET.GuildMember(d)
    if not d or d.cysPanel then return end
    Strip(d)
    if d.Border then d.Border:SetAlpha(0) end
    local panel = Panel(d, 10, 0, 6, 1) -- 2 px beside the guild window
    SkinClose(d.CloseButton, panel)
    TitleText(d.Name)
    FlatButton(d.RemoveButton)
    FlatButton(d.GroupInviteButton)
    SkinDropdown(d.RankDropdown, T.line)
    for _, k in ipairs({ "NoteBackground", "OfficerNoteBackground" }) do
        local n = d[k]
        if n then
            StripArtChildren(n)
            Blank(n)
            local box = Box(n, T.line, 0, 0)
            n:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow) end)
            n:HookScript("OnLeave", function() W.SetBorder(box.edges, T.line) end)
        end
    end
end

local function SkinCommunities()
    local f = Get("CommunitiesFrame")
    if not f then return end
    Strip(f)
    FadeKeyedArt(f)
    if f.PortraitOverlay then f.PortraitOverlay:SetAlpha(0) end
    local panel = Panel(f, 0, 0, 0, 0)
    SkinClose(f.CloseButton or Get("CommunitiesFrameCloseButton"), panel)
    Safe(SHEET.GuildMember, f.GuildMemberDetailFrame)
    local tc = f.TitleContainer
    TitleText(tc and tc.TitleText or Get("CommunitiesFrameTitleText"))
    local mm = f.MaximizeMinimizeFrame
    if mm then
        SkinArrow(mm.MaximizeButton, "+")
        SkinArrow(mm.MinimizeButton, "-")
    end

    local tabs = {}
    for _, k in ipairs({ "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab" }) do
        if f[k] then tabs[#tabs + 1] = f[k] end
    end

    local function Pass()
        for _, k in ipairs({ "Chat", "MemberList", "CommunitiesList", "ApplicantList", "InvitationFrame", "ClubFinderInvitationFrame",
            "GuildBenefitsFrame", "GuildDetailsFrame", "GuildFinderFrame", "CommunityFinderFrame", "TicketFrame" }) do
            local w = f[k]
            if w then
                Safe(Strip, w)
                Safe(FadeKeyedArt, w)
                if w.ScrollBar then Safe(SkinMinimalScrollBar, w.ScrollBar) end
            end
        end
        -- keep the community rows inside the new border instead of running under it. Never the MemberList:
        -- its rows are sized from the ScrollBox in the same pass that builds them, so moving it taints the
        -- rows and Blizzard then blocks clicking a member (no member detail popup, no right-click menu).
        for _, k in ipairs({ "CommunitiesList" }) do
            local w = f[k]
            local sbx = w and w.ScrollBox
            if sbx and not sbx.cysInset then
                sbx.cysInset = true
                sbx:ClearAllPoints()
                sbx:SetPoint("TOPLEFT", w, "TOPLEFT", 2, -3)
                sbx:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -2, 4)
            end
        end
        for _, k in ipairs({ "Chat", "MemberList" }) do
            local w = f[k]
            if w and not w.cysFieldBox then
                w.cysFieldBox = true
                Safe(Box, w, T.border, 0, 0)
            end
        end
        local cl = f.CommunitiesList
        if cl and not cl.cysFieldBox then
            cl.cysFieldBox = true
            local ok, b = pcall(Box, cl, T.border, 0, 0)
            if ok then cl.cysListBox = b end
        end
        local eb = f.ChatEditBox
        if eb then
            Safe(Strip, eb)
            if not eb.cysFieldBox then eb.cysFieldBox = true; Safe(Box, eb, T.border, 0, 0) end
        end
        for _, k in ipairs({ "StreamDropdown", "GuildMemberListDropdown", "CommunityMemberListDropdown", "CommunitiesListDropdown" }) do
            Safe(SkinDropdown, f[k])
        end
        -- Roster tab: column headers and the "Show Offline Members" box
        local ml = f.MemberList
        if ml then
            local cd = ml.ColumnDisplay
            if cd then
                Safe(Strip, cd)
                Safe(FadeKeyedArt, cd)
                for _, b in ipairs(Kids(cd)) do
                    if b.GetObjectType and b:GetObjectType() == "Button" then Safe(FlatButton, b) end
                end
            end
            local so = ml.ShowOfflineButton
            if so and not so.cysCheck then
                so.cysCheck = true
                local checked = so.GetCheckedTexture and so:GetCheckedTexture()
                for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture", "GetDisabledCheckedTexture" }) do
                    local t = so[getter] and so[getter](so)
                    if t and t ~= checked then t:SetAlpha(0) end
                end
                local box = Own(CreateFrame("Frame", nil, so))
                box:SetSize(16, 16)
                box:SetPoint("CENTER", so, "CENTER", 0, 0)
                box:SetFrameLevel(max(so:GetFrameLevel() - 1, 0))
                W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
                W.Border(box, 1, T.border, "BORDER")
            end
        end
        -- Info tab: message of the day, guild information and news (the brown parchment lives on these children)
        local d = f.GuildDetailsFrame
        if d then
            for _, k in ipairs({ "Info", "News" }) do
                local w = d[k]
                if w then Safe(Strip, w); Safe(FadeKeyedArt, w) end
            end
            Walk(d, function(c)
                if c.Track then
                    SkinMinimalScrollBar(c)
                elseif c.GetObjectType and (c:GetObjectType() == "Frame" or c:GetObjectType() == "ScrollFrame") then
                    Strip(c)
                    FadeKeyedArt(c)
                end
            end, 4)
            -- the stock layout is built around fixed pixel sizes for the old parchment art, so lay it out to fill the panel
            local info = d.Info
            if info then
                local function FieldBox(w, r)
                    if w.cysFieldBox then return end
                    local box = Own(CreateFrame("Frame", nil, w))
                    box:SetPoint("TOPLEFT", -4, 4)
                    box:SetPoint("BOTTOMRIGHT", r or 4, -4)
                    box:SetFrameLevel(max(w:GetFrameLevel() - 1, 0))
                    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
                    W.Border(box, 1, T.border, "BORDER")
                    w.cysFieldBox = box
                end
                local m, det = info.MOTDScrollFrame, info.DetailsFrame
                if m then FieldBox(m, 26) end
                if det then FieldBox(det, 26) end
                info.cysLayout = function()
                    if not (m and det and info:GetHeight() > 100) then return end
                    local h3 = _G[(info:GetName() or "") .. "Header3"]
                    local mh = max(60, floor((info:GetHeight() - 90) * 0.4))
                    m:ClearAllPoints()
                    m:SetPoint("TOPLEFT", info.Header1, "BOTTOMLEFT", 14, -10)
                    m:SetSize(222, mh)
                    if m.MOTD then m.MOTD:SetWidth(218) end
                    if h3 then
                        h3:ClearAllPoints()
                        h3:SetPoint("TOPLEFT", m, "BOTTOMLEFT", -14, -16)
                    end
                    det:ClearAllPoints()
                    det:SetPoint("TOPLEFT", h3 or m, "BOTTOMLEFT", h3 and 14 or 0, -10)
                    det:SetPoint("BOTTOMRIGHT", info, "BOTTOMLEFT", 240, 14)
                    local c = det:GetScrollChild()
                    if c then
                        c:SetWidth(218)
                        if c.Details then c.Details:SetWidth(218) end
                    end
                end
                info.cysLayout()
            end
            if d.News and not d.News.cysFieldBox then
                d.News.cysFieldBox = true
                local box = Own(CreateFrame("Frame", nil, d.News))
                box:SetPoint("TOPLEFT", 4, 0)
                box:SetPoint("BOTTOMRIGHT", -2, 0)
                box:SetFrameLevel(max(d.News:GetFrameLevel() - 1, 0))
                W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
                W.Border(box, 1, T.border, "BORDER")
            end
        end
        if f.InviteButton then f.InviteButton:SetSize(96, 20) end -- the stock one is wider than it needs to be
        for _, t in ipairs(tabs) do
            if not t.cysBox then
                local glow = t.GetHighlightTexture and t:GetHighlightTexture()
                Blank(t, function(r) return r == t.Icon or r == t.IconOverlay or r == glow end)
                local ch = t.GetCheckedTexture and t:GetCheckedTexture()
                if ch then ch:SetAlpha(0) end
                t.cysBox = Box(t, T.border, -2, -2)
                t.cysBox:SetFrameLevel(max(t:GetFrameLevel() - 1, 0))
            end
        end
        SkinTree(f, 5)
    end

    -- the community list and its rows are rebuilt by Blizzard as you click around, so poll while the window is open
    local function PaintLive()
        local list = f.CommunitiesList
        local box = list and list.ScrollBox
        local target = box and box.GetScrollTarget and box:GetScrollTarget()
        if target then
            for _, c in ipairs(Kids(target)) do
                if not c.cysOwn then
                    if not c.cysEntry then
                        c.cysEntry = true
                        if c.Background then c.Background:SetAlpha(0) end
                        if c.Selection then c.Selection:SetAlpha(0) end
                        c.cysEntryBox = Box(c, T.line, 7, 1)
                        c.cysEntryBox:SetFrameLevel(max(c:GetFrameLevel() - 1, 0))
                    end
                    local sel = c.Selection and c.Selection:IsShown()
                    W.SetBorder(c.cysEntryBox.edges, sel and T.glow or T.line)
                end
            end
        end
        -- one gold rule from the community list's top edge across the whole window, so the left list and the panel beside it read as one frame
        local list2 = f.CommunitiesList
        if list2 and list2:GetLeft() and f:GetRight() then
            if not f.cysTopRule then
                f.cysTopRule = Own(CreateFrame("Frame", nil, f))
                f.cysTopRule:SetHeight(1)
                W.Texture(f.cysTopRule, "BORDER", T.border):SetAllPoints()
            end
            -- the list's edge and the rule share the window border's line instead of sitting a couple of pixels inside it
            local dx = min(0, f:GetLeft() - list2:GetLeft())
            f.cysTopRule:ClearAllPoints()
            f.cysTopRule:SetPoint("TOPLEFT", list2, "TOPLEFT", dx, 0)
            f.cysTopRule:SetWidth(max(1, f:GetRight() - f:GetLeft() - 1))
            local lb = list2.cysListBox
            if lb then
                lb:ClearAllPoints()
                lb:SetPoint("TOPLEFT", list2, "TOPLEFT", dx, 0)
                lb:SetPoint("BOTTOMRIGHT", list2, "BOTTOMRIGHT", 0, 0)
            end
        end
        local d = f.GuildDetailsFrame
        if d and d:IsVisible() then
            if d.Info and d.Info.cysLayout then d.Info.cysLayout() end
            local nb = d.News and d.News.ScrollBox
            if nb and nb.ForEachFrame then
                nb:ForEachFrame(function(b) if b.header then b.header:SetAlpha(0) end end) -- the brown date bars
            end
        end
        for _, t in ipairs(tabs) do
            if t.cysBox then
                local on = t.GetChecked and t:GetChecked()
                W.SetBorder(t.cysBox.edges, on and T.glow or T.border)
            end
        end
    end

    Pass()
    local acc = 0
    local poll = CreateFrame("Frame", nil, f)
    poll:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc > 0.25 then acc = 0; Safe(PaintLive) end
    end)
    f:HookScript("OnShow", function() Safe(Pass) end)
end

-- World map: Blizzard's brown stone border becomes a flat dark panel with a gold edge, like the other windows.
-- (CysMap also frames this window; both draw at the same size so they just overlap.)
-- WoW Forever: the map and the quest log are one window. The CysUI panel stretches over the quest log too, the
-- quest log's backgrounds go (its zone headers get the flat band), and the World > zone bar along the top
-- becomes a flat band. Quest text, objectives and map pins are left as Blizzard draws them.
local function ForeverMapExtras(f, panel)
    if f.cysForeverMap then return end
    f.cysForeverMap = true
    local qm = Get("QuestMapFrame")
    -- panel: from the map's top-left to whichever reaches further right / down (the quest log when it's open)
    local function FitPanel()
        -- reach up to the zone bar when it sits above the map frame, so the bar is part of the window
        local top = 4
        local nav = f.NavBar
        local nt, ft = nav and nav:GetTop(), f:GetTop()
        if nt and ft and nt > ft then top = nt - ft + 3 end
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", f, "TOPLEFT", -4, top)
        panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 4, -4)
        local band = nav and nav.cysBand
        local nb = nav and nav:GetBottom()
        if band and nb and ft then
            local pt = ft + top -- the panel's top
            band:SetHeight(max(pt - nb + 2, 10))
        end
    end
    f:HookScript("OnShow", function() if C_Timer and C_Timer.After then C_Timer.After(0.05, function() Safe(FitPanel) end) end end)
    -- the quest log gets its own dark backing that always sits exactly under it (no guessing at sizes)
    if qm and not qm.cysBacking then
        local bk = Own(CreateFrame("Frame", nil, qm))
        bk:SetPoint("TOPLEFT", qm, "TOPLEFT", -2, 4)
        bk:SetPoint("BOTTOMRIGHT", qm, "BOTTOMRIGHT", 4, -4)
        bk:SetFrameLevel(max(qm:GetFrameLevel() - 1, 0))
        W.Texture(bk, "BACKGROUND", T.bg):SetAllPoints() -- no outline: the quest log sits flush in the window
        qm.cysBacking = bk
    end
    -- flat search boxes: the grey input art goes, a dark field with a hairline edge stays
    local function FlatInputs(fr, depth)
        if depth > 6 then return end
        for _, c in ipairs(Kids(fr)) do
            if not c.cysOwn then
                if c.GetObjectType and c:GetObjectType() == "EditBox" and not c.cysField then
                    c.cysField = true
                    Blank(c)
                    local bx = Own(CreateFrame("Frame", nil, c))
                    bx:SetPoint("TOPLEFT", -4, 1)
                    bx:SetPoint("BOTTOMRIGHT", 0, -1)
                    bx:SetFrameLevel(max(c:GetFrameLevel() - 1, 0))
                    W.Texture(bx, "BACKGROUND", T.field):SetAllPoints()
                    bx.edges = W.Border(bx, 1, T.line, "BORDER")
                end
                FlatInputs(c, depth + 1)
            end
        end
    end
    -- the quest list's scroll bar: the thin Cys track and thumb
    local function FlatScrollBars(fr, depth)
        if depth > 6 then return end
        for _, c in ipairs(Kids(fr)) do
            if not c.cysOwn then
                if c.Track and not c.cysSkinned then SkinMinimalScrollBar(c) end
                FlatScrollBars(c, depth + 1)
            end
        end
    end
    -- zone headers in the quest log (Westfall, Dun Morogh...): gold text instead of grey. Blizzard repaints the
    -- text on every mouse-over / mouse-out (white, then its grey "disabled" colour), so the colour is put back
    -- after every repaint instead of once. Zones holding grey quests (too low to give much XP) get a grey
    -- "n grey" tag by the [+], the name itself goes grey when every quest in the zone is grey, and hovering
    -- the header lists those quests.
    local GREY = { 0.55, 0.55, 0.55 }
    local greyZones = {} -- [zone name] = { grey = n, total = n, names = { "[54] Quest name", ... } }
    local function QuestIsGrey(id, level)
        if C_QuestLog.IsQuestTrivial then
            local ok, t = pcall(C_QuestLog.IsQuestTrivial, id)
            if ok and type(t) == "boolean" then return t end
        end
        if not (type(level) == "number" and level > 0) then return false end
        local range = GetQuestGreenRange and GetQuestGreenRange() or 8
        return UnitLevel("player") - level > range
    end
    local function ScanGrey()
        wipe(greyZones)
        -- zone remembered per quest (shared with the CysUI quest list) for quests under collapsed headers
        CysUIDB = CysUIDB or {}
        CysUIDB.questlist = CysUIDB.questlist or {}
        CysUIDB.questlist.zones = CysUIDB.questlist.zones or {}
        local mem = CysUIDB.questlist.zones
        local seen = {}
        local function Add(zone, id, title, level)
            if not zone then return end
            local z = greyZones[zone]
            if not z then z = { grey = 0, total = 0, names = {} }; greyZones[zone] = z end
            z.total = z.total + 1
            if QuestIsGrey(id, level) then
                z.grey = z.grey + 1
                z.names[#z.names + 1] = (type(level) == "number" and level > 0 and ("[" .. level .. "] ") or "") .. (title or ("Quest " .. id))
            end
        end
        local n = C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries() or 0
        local header
        for i = 1, n do
            local info = C_QuestLog.GetInfo(i)
            if info then
                if info.isHeader then
                    header = info.title
                elseif info.questID and info.questID > 0 and not info.isHidden and not seen[info.questID] then
                    seen[info.questID] = true
                    if header then mem[info.questID] = header end
                    Add(header or mem[info.questID], info.questID, info.title, info.level)
                end
            end
        end
        -- quests the log did not list (their header is collapsed): place them by the remembered zone
        for id, zone in pairs(mem) do
            if not seen[id] then
                local okOn, on = pcall(C_QuestLog.IsOnQuest, id)
                if okOn and on == true then
                    seen[id] = true
                    local title, level
                    local okI, idx = pcall(C_QuestLog.GetLogIndexForQuestID, id)
                    if okI and idx then
                        local okG, info = pcall(C_QuestLog.GetInfo, idx)
                        if okG and info then title, level = info.title, info.level end
                    end
                    if not title and C_QuestLog.GetTitleForQuestID then title = C_QuestLog.GetTitleForQuestID(id) end
                    Add(zone, id, title, level)
                end
            end
        end
    end
    local function PaintHeader(c)
        local fs = c.ButtonText
        if not fs then return end
        local zone = fs:GetText()
        local g = zone and greyZones[zone]
        local greyN = g and g.grey or 0
        local col = T.accent
        if c:IsMouseOver() then col = { 1, 1, 1 }
        elseif greyN > 0 and greyN == g.total then col = GREY end
        c.cysPainting = true
        fs:SetTextColor(col[1], col[2], col[3])
        c.cysPainting = false
        local cb = c.CollapseButton or c.collapseButton
        if greyN > 0 and not c.cysGreyTag then
            local tag = Own(c:CreateFontString(nil, "OVERLAY"))
            tag:SetFontObject(fs:GetFontObject() or GameFontNormalSmall)
            local font, size, flags = tag:GetFont()
            if font and size then tag:SetFont(font, max(size - 2, 9), flags) end
            if cb then tag:SetPoint("RIGHT", cb, "LEFT", -6, 0) else tag:SetPoint("RIGHT", c, "RIGHT", -24, 0) end
            c.cysGreyTag = tag
        end
        if c.cysGreyTag then
            c.cysGreyTag:SetText(greyN > 0 and (greyN .. " grey") or "")
            c.cysGreyTag:SetTextColor(GREY[1], GREY[2], GREY[3])
            c.cysGreyTag:SetShown(greyN > 0)
        end
    end
    local function HookHeader(c)
        if c.cysGoldHooked then return end
        c.cysGoldHooked = true
        hooksecurefunc(c.ButtonText, "SetTextColor", function()
            if not c.cysPainting then Safe(PaintHeader, c) end
        end)
        c:HookScript("OnEnter", function()
            Safe(PaintHeader, c)
            local zone = c.ButtonText:GetText()
            local g = zone and greyZones[zone]
            if not (g and g.grey > 0) then return end
            GameTooltip:SetOwner(c, "ANCHOR_RIGHT")
            GameTooltip:AddLine(zone, T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:AddLine(g.grey .. " of " .. g.total .. " quests are grey (little or no XP):", 0.8, 0.8, 0.8, true)
            for _, name in ipairs(g.names) do GameTooltip:AddLine(name, GREY[1], GREY[2], GREY[3]) end
            GameTooltip:Show()
        end)
        c:HookScript("OnLeave", function()
            Safe(PaintHeader, c)
            if GameTooltip:IsOwned(c) then GameTooltip:Hide() end
        end)
    end
    local function GoldHeaders(fr, depth)
        if depth > 8 then return end
        for _, c in ipairs(Kids(fr)) do
            if not c.cysOwn then
                local fs = c.ButtonText
                if fs and fs.SetTextColor and (c.CollapseButton or c.collapseButton) then
                    HookHeader(c)
                    PaintHeader(c)
                end
                GoldHeaders(c, depth + 1)
            end
        end
    end
    local function Quest()
        if not qm then return end
        Safe(ScanGrey)
        Safe(GoldHeaders, qm, 0)
        Safe(ForeverFadeTree, qm, 0)
        Safe(FlatInputs, qm, 0)
        Safe(FlatScrollBars, qm, 0)
        -- the Quests / Events / Map legend tabs down the right edge: square icons like the character window's
        for _, k in ipairs({ "QuestsTab", "EventsTab", "MapLegendTab" }) do
            if qm[k] then Safe(SkinForeverSideTab, qm[k]); if qm[k].cysPaint then Safe(qm[k].cysPaint) end end
        end
    end
    if qm then
        qm:HookScript("OnShow", function() Safe(FitPanel); Safe(Quest) end)
        qm:HookScript("OnHide", function() Safe(FitPanel) end)
        if QuestMapFrame_UpdateAll then hooksecurefunc("QuestMapFrame_UpdateAll", function() Safe(Quest) end) end
        -- quests turn grey when you level: refresh the grey tags if the log is open when it happens
        local lv = CreateFrame("Frame")
        lv:RegisterEvent("PLAYER_LEVEL_UP")
        lv:SetScript("OnEvent", function()
            if C_Timer and C_Timer.After then
                C_Timer.After(0.5, function() if qm:IsVisible() then Safe(Quest) end end)
            end
        end)
        -- a hairline between the map and the quest list
        local sc = f.ScrollContainer
        if sc then
            local div = Own(f:CreateTexture(nil, "ARTWORK"))
            div:SetColorTexture(T.line[1], T.line[2], T.line[3], 1)
            div:SetWidth(1)
            div:SetPoint("TOPLEFT", qm, "TOPLEFT", -2, 0)
            div:SetPoint("BOTTOMLEFT", qm, "BOTTOMLEFT", -2, 0)
            qm:HookScript("OnShow", function() div:Show() end)
            qm:HookScript("OnHide", function() div:Hide() end)
            div:SetShown(qm:IsShown())
        end
    end
    f:HookScript("OnShow", function() Safe(FitPanel); Safe(Quest) end)
    -- the window's own grey backgrounds (WorldMapFrameBg, the strip behind the title / zone bar)
    Blank(f)
    if f.TitleCanvasSpacerFrame then Blank(f.TitleCanvasSpacerFrame); Safe(ForeverFadeTree, f.TitleCanvasSpacerFrame, 0) end
    Safe(ForeverFadeTree, f.BorderFrame or f, 0)
    -- the title bar's own pieces (they live on BorderFrame, which has no global names on Forever):
    -- the "Map & Quest Log" title stays in light text, the X and the + / - get the flat Cys buttons
    local bf = f.BorderFrame
    if bf then
        -- the round portrait (book icon) in the top-left corner: no other Cys window has one
        for _, k in ipairs({ "PortraitContainer", "portrait", "Portrait", "PortraitOverlay" }) do
            local p = bf[k]
            if type(p) == "table" and p.SetAlpha then p:SetAlpha(0) end
        end
        local tc = bf.TitleContainer
        local title = (tc and tc.TitleText) or bf.TitleText
        if tc and tc.SetAlpha then tc:SetAlpha(1) end
        if title and title.SetTextColor then title:SetAlpha(1); title:SetTextColor(T.text[1], T.text[2], T.text[3]) end
        -- the X and the size button stay Blizzard's own, in Blizzard's own spot: moving the X onto the map's
        -- corner put it on top of the size button. The fade above dimmed their art too, so it is shown again.
        local function Unfade(fr, depth)
            if not fr or depth > 3 then return end
            if fr.SetAlpha then fr:SetAlpha(1) end
            local okR, regions = pcall(function() return { fr:GetRegions() } end)
            if okR then for _, r in ipairs(regions) do if not r.cysOwn and r.SetAlpha then r:SetAlpha(1) end end end
            for _, c in ipairs(Kids(fr)) do Unfade(c, depth + 1) end
        end
        Safe(Unfade, bf.CloseButton, 0)
        Safe(Unfade, bf.MaximizeMinimizeFrame, 0)
        -- Blizzard pins both to the top-right of the MAP; on Forever the quest log hangs outside it, so they sat in
        -- the middle of the window on top of each other. They go to the window's own top-right corner, side by side:
        -- the X (flat Cys X) rightmost, the size button (and anything another add-on put in it) just left of it.
        if bf.CloseButton then Safe(SkinClose, bf.CloseButton, panel) end
        local mm = bf.MaximizeMinimizeFrame
        if mm and bf.CloseButton then
            Safe(function()
                mm:ClearAllPoints()
                mm:SetPoint("RIGHT", bf.CloseButton, "LEFT", -2, 0)
            end)
            Safe(SkinArrow, mm.MaximizeButton, "+")
            Safe(SkinArrow, mm.MinimizeButton, "-")
        end
    end

    -- the World > Eastern Kingdoms > zone bar: Blizzard's stone and red crumb art goes, a flat band stays
    local nav = f.NavBar
    if nav and not nav.cysBand then
        local function KeepArrow(r)
            local par = r.GetParent and r:GetParent()
            return par and (par.arrowUp == r or par.arrowDown == r)
        end
        local function FadeNav(fr, depth)
            if depth > 5 then return end
            for _, r in ipairs({ fr:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" and not r.cysOwn and not KeepArrow(r) then
                    r:SetAlpha(0)
                end
            end
            for _, c in ipairs(Kids(fr)) do
                if not c.cysOwn then
                    -- the little menu arrows between the names stay, drawn as a plain gold arrow
                    if c.arrowUp or c.arrowDown then
                        if c.selected then c.selected:SetAlpha(0) end -- the red crumb behind the current zone
                        local art = c.MenuArrowButton and c.MenuArrowButton.Art
                        if art and art.SetDesaturated then art:SetDesaturated(true); art:SetVertexColor(T.accent[1], T.accent[2], T.accent[3]) end
                        -- the big chevron between crumbs goes; a small dim > in its place
                        for _, k in ipairs({ "arrowUp", "arrowDown" }) do
                            local a = c[k]
                            if a and a.SetAlpha then a:SetAlpha(0) end
                        end
                        if not c.cysChevron and c.arrowUp then
                            local g = Own(W.Glyph(c, "right", 8, T.dim, 1.5))
                            g:SetPoint("CENTER", c.arrowUp, "CENTER", -2, 0)
                            c.cysChevron = g
                        end
                        for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
                            local t = c[g] and c[g](c)
                            if t then t:SetAlpha(0) end
                        end
                    else
                        FadeNav(c, depth + 1)
                    end
                end
            end
        end
        -- the band runs the full width of the window (not just under the crumbs), from the top edge down
        local band = Own(panel:CreateTexture(nil, "ARTWORK"))
        band:SetColorTexture(T.selected[1], T.selected[2], T.selected[3], 1)
        band:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -1)
        band:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -1)
        band:SetHeight(max((nav:GetHeight() or 30) + 6, 20)) -- set exactly in FitPanel
        local line = Own(panel:CreateTexture(nil, "OVERLAY"))
        line:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT")
        nav.cysBand = band
        -- crumb names: the zone you are looking at in gold, the ones above it in light text, white on hover
        local WHITE_TXT = { 1, 1, 1 }
        local PaintCrumbs
        PaintCrumbs = function()
            local list = nav.navList
            if not list then return end
            local last
            for i = #list, 1, -1 do if list[i]:IsShown() then last = list[i] break end end
            for _, b in ipairs(list) do
                local fs = b.text or (b.GetFontString and b:GetFontString())
                if fs and fs.SetTextColor then
                    local c = (b.cysHot and WHITE_TXT) or (b == last and T.accent) or T.text
                    fs:SetTextColor(c[1], c[2], c[3])
                end
                if b.selected then b.selected:SetAlpha(0) end
                if b.cysChevron then
                    local au, ad = b.arrowUp, b.arrowDown
                    b.cysChevron:SetShown(b:IsShown() and ((au and au:IsShown()) or (ad and ad:IsShown())) and true or false)
                end
                if not b.cysHotHook and b.HookScript then
                    b.cysHotHook = true
                    b:HookScript("OnEnter", function(s) s.cysHot = true; Safe(PaintCrumbs) end)
                    b:HookScript("OnLeave", function(s) s.cysHot = nil; Safe(PaintCrumbs) end)
                end
            end
        end
        -- the filter button at the end of the bar (yellow square with a down arrow): a flat box with a gold arrow
        local function SkinTracking()
            local b = f.WorldMapTrackingOptionsButton
            if not b or b.cysFlat or not b.Icon then return end
            b.cysFlat = true
            b.Icon:SetAlpha(0)
            local hl = b.GetHighlightTexture and b:GetHighlightTexture()
            if hl then hl:SetAlpha(0) end
            local bx = Own(CreateFrame("Frame", nil, b))
            bx:SetAllPoints(b.Icon)
            bx:SetFrameLevel(b:GetFrameLevel())
            W.Texture(bx, "BACKGROUND", T.field):SetAllPoints()
            bx.edges = W.Border(bx, 1, T.line, "BORDER")
            local g = W.Glyph(bx, "down", 9, T.accent, 2)
            g:SetPoint("CENTER", 0, -1)
            if b.ResetButton then b.ResetButton:SetFrameLevel(bx:GetFrameLevel() + 3) end
            b:HookScript("OnEnter", function() W.SetBorder(bx.edges, T.glow) end)
            b:HookScript("OnLeave", function() W.SetBorder(bx.edges, T.line) end)
        end
        -- the open / close quest log button in the map's corner: its dark corner shadow goes
        local function SkinSideToggle()
            local spt = f.SidePanelToggle
            if not spt or spt.cysFlat then return end
            spt.cysFlat = true
            for _, bt in ipairs({ spt.OpenButton, spt.CloseButton }) do
                if bt then
                    for _, r in ipairs({ bt:GetRegions() }) do
                        if r.GetDrawLayer and r:GetDrawLayer() == "BACKGROUND" then r:SetAlpha(0) end
                    end
                end
            end
        end
        local function Again()
            Safe(FadeNav, nav, 0)
            Safe(PaintCrumbs)
            Safe(SkinTracking)
            Safe(SkinSideToggle)
        end
        Again()
        -- crumbs are added as you zoom in and out
        if type(nav.AddButton) ~= "nil" then pcall(hooksecurefunc, "NavBar_AddButton", Again) end
        if NavBar_Reset then pcall(hooksecurefunc, "NavBar_Reset", Again) end
        f:HookScript("OnShow", Again)
        if f.RefreshOverlayFrames then pcall(hooksecurefunc, f, "RefreshOverlayFrames", Again) end
    end
    FitPanel()
    Quest()
end

-- Quest tracker (WoW Forever): each "x/y" objective is coloured by how far along it is (soft red, amber,
-- then green) and finished lines are dimmed. Colour only, after Blizzard lays the lines out; Blizzard only
-- recolours a line when its own colour style changes, so this holds until the next update repaints it.
local function ProgressColor(have, need)
    if have >= need then return 0.45, 0.62, 0.45 end -- finished: dim green
    local p = have / need
    if p < 0.34 then return 0.92, 0.48, 0.42 end -- just started: soft red
    if p < 0.67 then return 0.95, 0.72, 0.36 end -- halfway: amber
    return 0.86, 0.86, 0.45                     -- nearly there: yellow
end
local function PaintBlock(block)
    if not (block and block.ForEachUsedLine) then return end
    block:ForEachUsedLine(function(line)
        local fs = line and line.Text
        if not (fs and fs.GetText) then return end
        local ok, text = pcall(fs.GetText, fs)
        if not ok or type(text) ~= "string" or CysUICompat.Secret(text) then return end
        local a, n = text:match("(%d+)%s*/%s*(%d+)")
        a, n = tonumber(a), tonumber(n)
        if a and n and n > 0 then
            fs:SetTextColor(ProgressColor(a, n))
            if line.Dash and line.Dash.SetTextColor then line.Dash:SetTextColor(ProgressColor(a, n)) end
        end
    end)
end
local function QuestColors()
    local done = {}
    local function Hook(mod)
        if not mod or done[mod] or type(mod.Update) ~= "function" then return end
        done[mod] = true
        hooksecurefunc(mod, "Update", function(self)
            if not self.usedBlocks then return end
            for _, blocks in pairs(self.usedBlocks) do
                for _, block in pairs(blocks) do Safe(PaintBlock, block) end
            end
        end)
    end
    local function HookAll()
        Hook(_G.QuestObjectiveTracker)
        Hook(_G.CampaignQuestObjectiveTracker)
    end
    HookAll()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_LOADED")
    ev:SetScript("OnEvent", function(_, _, name) if name == "Blizzard_ObjectiveTracker" then HookAll() end end)

    -- unit tooltips: the same colours on their "x/y" quest lines (Blizzard's on Forever, Questie's on Era)
    local function PaintTooltip(tt)
        if not (tt and tt.NumLines) then return end
        local name = tt.GetName and tt:GetName()
        if not name then return end
        for i = 2, tt:NumLines() do
            local fs = _G[name .. "TextLeft" .. i]
            if fs then
                local ok, text = pcall(fs.GetText, fs)
                if ok and type(text) == "string" and not CysUICompat.Secret(text) and not text:find("|c") then
                    local a, n = text:match("(%d+)%s*/%s*(%d+)")
                    a, n = tonumber(a), tonumber(n)
                    if a and n and n > 0 and n < 1000 then fs:SetTextColor(ProgressColor(a, n)) end
                end
            end
        end
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) Safe(PaintTooltip, tt) end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", function(tt) Safe(PaintTooltip, tt) end)
    end
end

-- Character and Inspect windows: item level beside every gear slot (in the item's quality color) with the enchant check
-- under it, and a big average item level at the top of the stats. Two switches: `slotilvl` (item levels)
-- and `enchants` (enchant check on head, neck, shoulders, back, chest, wrists, hands, legs, feet, main hand,
-- and the off hand only when it holds a shield or a weapon). Enchanted: the enchant's name in green;
-- missing: "No enchant" in dim red; empty slot: nothing. Our own font strings only; Blizzard's frames are
-- only faded or given a font, never moved.
-- side: L = left column (text to its right), R = right column and main hand (text to its left),
-- DOWN = off hand and ranged (text under it). shirt, tabard and ammo get nothing.
local INFO_SLOTS = {
    { "CharacterHeadSlot", 1, "L", ench = true }, { "CharacterNeckSlot", 2, "L", ench = true },
    { "CharacterShoulderSlot", 3, "L", ench = true }, { "CharacterBackSlot", 15, "L", ench = true },
    { "CharacterChestSlot", 5, "L", ench = true }, { "CharacterWristSlot", 9, "L", ench = true },
    { "CharacterHandsSlot", 10, "R", ench = true }, { "CharacterWaistSlot", 6, "R" },
    { "CharacterLegsSlot", 7, "R", ench = true }, { "CharacterFeetSlot", 8, "R", ench = true },
    { "CharacterFinger0Slot", 11, "R" }, { "CharacterFinger1Slot", 12, "R" },
    { "CharacterTrinket0Slot", 13, "R" }, { "CharacterTrinket1Slot", 14, "R" },
    { "CharacterMainHandSlot", 16, "R", ench = true }, { "CharacterSecondaryHandSlot", 17, "DOWN", ench = true, offhand = true, split = true },
    { "CharacterRangedSlot", 18, "DOWN" },
}
-- the off hand only counts when it is a shield or a weapon (not a held-in-off-hand item)
local OFFHAND_TAKES = {
    INVTYPE_SHIELD = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_WEAPONMAINHAND = true, INVTYPE_2HWEAPON = true,
}
local function EquipLoc(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, _, _, _, loc = pcall(get, link)
    if ok then return loc end
end
local function EnchantName(slot, unit)
    if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem and Enum and Enum.TooltipDataLineType) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, unit or "player", slot)
    if not ok or not data or not data.lines then return nil end
    local want = Enum.TooltipDataLineType.ItemEnchantmentPermanent
    for _, line in ipairs(data.lines) do
        if want and line.type == want and type(line.leftText) == "string" then
            return (line.leftText:gsub("^Enchanted: ", ""))
        end
    end
end
-- long enchant names made short enough for one line: "Attack Power +8" -> "+8 AP", "+15 Agility" -> "+15 Agi",
-- "Mana Regen 4 per 5 sec." -> "+4 MP5". Two-stat enchants keep both parts ("+6 SP/+40 Armor").
local ENCH_SHORT = {
    { "Healing and Spell Damage", "SP" }, { "Spell Damage and Healing", "SP" }, { "Damage and Healing Spells", "SP" },
    { "Healing Spells", "Healing" }, { "Healing Power", "Healing" }, { "Spell Damage", "SP" }, { "Spell Power", "SP" },
    { "Ranged Attack Power", "RAP" }, { "Attack Power", "AP" }, { "All Resistances", "All Res" }, { "Resistance", "Res" },
    { "All Stats", "Stats" }, { "Agility", "Agi" }, { "Strength", "Str" }, { "Stamina", "Stam" },
    { "Intellect", "Int" }, { "Spirit", "Spi" }, { "Defense Rating", "Def" }, { "Defense", "Def" },
    { "Critical Strike Rating", "Crit" }, { "Critical Strike", "Crit" }, { "Hit Rating", "Hit" },
    { "Weapon Damage", "Dmg" }, { "Damage", "Dmg" }, { "Health", "HP" }, { "Speed Increase", "Speed" },
}
local function ShortEnchant(text)
    if type(text) ~= "string" or text == "" then return nil end
    local parts = {}
    -- Forever's two-stat enchants: "Spell Power +6 and Armor +40" -> two parts
    text = text:gsub("(%+%d+%%?) and ", "%1/")
    text = text:gsub("%s*%b()", "") -- "Thorium Spike (20-30)" -> "Thorium Spike"
    for seg in text:gmatch("[^/,]+") do
        seg = seg:gsub("^%s+", ""):gsub("%s+$", "")
        local low = seg:lower()
        if low:find("per 5") or low:find("every 5") then
            local n = seg:match("(%d+)")
            if n then seg = "+" .. n .. (low:find("health") and " HP5" or " MP5") end
        else
            local name, num = seg:match("^(.-)%s*%+(%d+%%?)$")
            if name and name ~= "" then seg = "+" .. num .. " " .. name end
            for _, r in ipairs(ENCH_SHORT) do
                seg = seg:gsub(r[1]:gsub("%p", "%%%0"), r[2])
            end
        end
        if seg ~= "" then parts[#parts + 1] = seg end
    end
    return #parts > 0 and table.concat(parts, "/") or text
end
local function SlotItemLevel(link)
    local get = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    local ok, lvl = false, nil
    if get then ok, lvl = pcall(get, link) end
    if not (ok and type(lvl) == "number") then
        local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if info then
            local okI, _, _, _, l = pcall(info, link)
            if okI then lvl = l end
        end
    end
    return type(lvl) == "number" and lvl or nil
end

local slotInfo = { ilvl = false, ench = false } -- which switches are on
local slotText = {} -- [slot name] = { il = FontString, en = FontString, mode = "..." }
local function SlotStrings(s, btn, store)
    store = store or slotText
    local t = store[s[1]]
    if t then return t end
    t = {}
    t.il = btn:CreateFontString(nil, "OVERLAY")
    t.il:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
    t.en = btn:CreateFontString(nil, "OVERLAY")
    t.en:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    t.en:SetWordWrap(false) -- one line; long names end in "..." (the full name is on the item's tooltip)
    if s[3] == "DOWN" or s[3] == "UP" then
        t.en:SetWidth(s.width or 110); t.en:SetJustifyH("CENTER"); t.il:SetJustifyH("CENTER")
    else
        t.en:SetWidth(112)
        local j = s[3] == "L" and "LEFT" or "RIGHT"
        t.il:SetJustifyH(j); t.en:SetJustifyH(j)
    end
    if s[3] == "L" or s[3] == "R" then -- second half of a two-stat enchant (clean sheet)
        local side = s[3] == "L" and "LEFT" or "RIGHT"
        t.en2 = btn:CreateFontString(nil, "OVERLAY")
        t.en2:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
        t.en2:SetTextColor(0.88, 0.88, 0.90)
        t.en2:SetJustifyH(side)
        t.en2:SetPoint("TOP" .. side, t.en, "BOTTOM" .. side, 0, 0)
    end
    store[s[1]] = t
    return t
end
-- stacked (item level on top, enchant under it) when both show; one alone sits level with the slot
local function PlaceSlot(s, btn, t, hasIl, hasEn)
    local mode = (hasIl and "i" or "") .. (hasEn and "e" or "") .. (t.two and "2" or "")
    if t.mode == mode then return end
    t.mode = mode
    t.il:ClearAllPoints(); t.en:ClearAllPoints()
    if s[3] == "DOWN" and s.split and SHEET.On() then -- enchant above the slot, item level under it
        t.il:SetPoint("TOP", btn, "BOTTOM", 0, -3)
        t.en:SetPoint("BOTTOM", btn, "TOP", 0, 4)
        return
    end
    if s[3] == "DOWN" then
        t.il:SetPoint("TOP", btn, "BOTTOM", 0, -3)
        if hasIl then t.en:SetPoint("TOP", t.il, "BOTTOM", 0, -1) else t.en:SetPoint("TOP", btn, "BOTTOM", 0, -3) end
        return
    end
    if s[3] == "UP" then -- item level right above the slot, the enchant above that
        t.il:SetPoint("BOTTOM", btn, "TOP", 0, 3)
        if hasIl then t.en:SetPoint("BOTTOM", t.il, "TOP", 0, 1) else t.en:SetPoint("BOTTOM", btn, "TOP", 0, 3) end
        return
    end
    local p, rp, x = "LEFT", "RIGHT", 6
    if s[3] == "R" then p, rp, x = "RIGHT", "LEFT", -6 end
    if hasIl and hasEn then
        t.il:SetPoint("TOP" .. p, btn, "TOP" .. rp, x, t.two and 1 or -3) -- three lines fill the slot's height
        t.en:SetPoint("TOP" .. p, t.il, "BOTTOM" .. p, 0, t.two and -1 or -2)
    else
        t.il:SetPoint(p, btn, rp, x, 0)
        t.en:SetPoint(p, btn, rp, x, 0)
    end
end
-- fills the item level / enchant text of one set of slots; returns whether item data was still loading,
-- plus the item level of each slot (for an average)
local function FillSlots(unit, slots, store)
    local missing, levels = false, {}
    for _, s in ipairs(slots) do
        local btn = _G[s[1]]
        if btn then
            local t = SlotStrings(s, btn, store)
            local link = GetInventoryItemLink(unit, s[2])
            local ilText, enText, enGood
            if link and slotInfo.ilvl then
                local lvl = SlotItemLevel(link)
                if lvl then levels[s[2]] = lvl end
                if lvl and lvl > 1 then
                    ilText = tostring(floor(lvl + 0.5))
                    local q = GetInventoryItemQuality and GetInventoryItemQuality(unit, s[2])
                    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
                    if c then t.il:SetTextColor(c.r, c.g, c.b) else t.il:SetTextColor(T.text[1], T.text[2], T.text[3]) end
                elseif not lvl then
                    missing = true -- item data not cached yet: try again shortly
                end
            end
            if link and slotInfo.ench and s.ench and not (s.offhand and not OFFHAND_TAKES[EquipLoc(link) or ""]) then
                local enchant = tonumber(link:match("item:%d+:(%d*)") or "") or 0
                if enchant > 0 then enText, enGood = ShortEnchant(EnchantName(s[2], unit)) or "Enchanted", true else enText = "No enchant" end
            end
            t.il:SetText(ilText or "")
            local second
            if enGood and t.en2 and SHEET.On() and (slots == INFO_SLOTS or SHEET.InspectOn()) then -- "+4 Def/+10 Stam" would run over the model
                local a, b = enText:match("^([^/]+)/([^/]+)$")
                if a then enText, second = a, b end
            end
            t.two = second ~= nil
            if enGood and SHEET.On() then
                enText = SHEET.EnchantPaint(enText)
                second = second and SHEET.EnchantPaint(second)
            end
            if t.en2 then t.en2:SetText(second or "") end
            t.en:SetText(enText or "")
            if enText then
                if enGood and SHEET.On() then t.en:SetTextColor(0.88, 0.88, 0.90)
                elseif enGood then t.en:SetTextColor(0.45, 0.85, 0.45) else t.en:SetTextColor(0.75, 0.35, 0.32) end
            end
            PlaceSlot(s, btn, t, ilText ~= nil, enText ~= nil)
        end
    end
    return missing, levels
end
local slotRetry = false
local function UpdateSlotInfo()
    local missing = FillSlots("player", INFO_SLOTS, slotText)
    if missing and not slotRetry and C_Timer and C_Timer.After then
        slotRetry = true
        C_Timer.After(0.5, function()
            slotRetry = false
            if CharacterFrame and CharacterFrame:IsShown() then Safe(UpdateSlotInfo) end
        end)
    end
end

-- the average item level, big and gold at the right end of the "Level 60 Warrior" band (Forever's stats are a
-- scrolling list with no item level row, so it gets its own spot). Hover: equipped vs. best in your bags.
local avgText
local function UpdateAvgItemLevel()
    if not avgText or not GetAverageItemLevel then return end
    local ok, overall, equipped = pcall(GetAverageItemLevel)
    if not ok or type(equipped) ~= "number" or equipped < 1 then avgText.num:SetText(""); avgText.lbl:SetText(""); return end
    avgText.overall, avgText.equipped = overall, equipped
    if avgText.sheet then
        avgText.num:SetText(format("%.2f", equipped))
        -- in the color most of your gear has
        local sum, n = 0, 0
        for _, s in ipairs(INFO_SLOTS) do
            local q = GetInventoryItemQuality and GetInventoryItemQuality("player", s[2])
            if type(q) == "number" then sum, n = sum + min(q, 5), n + 1 end
        end
        local c = n > 0 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[floor(sum / n + 0.5)]
        if c then avgText.num:SetTextColor(c.r, c.g, c.b) end
        return
    end
    avgText.num:SetText(tostring(floor(equipped)))
    avgText.lbl:SetText("item level")
end
local function SkinAvgItemLevel()
    local pd = Get("PaperDollFrame")
    -- clean sheet: big above the stats (its parent only shows on the Character tab with the stats open)
    local sheet = SHEET.On() and Get("PaperDollSidebarTabs")
    local host = sheet or (pd and pd.TopBackgroundStripHost)
    if avgText or not host then return end
    local f = Own(CreateFrame("Frame", nil, host))
    f:SetFrameLevel(host:GetFrameLevel() + 5)
    -- just left of Blizzard's arrow button (hides the stats side), which sits at the right end of the band
    local toggle = CharacterFrame and CharacterFrame.RightPaneToggleButton
    if sheet then f:SetPoint("TOP", Get("CharacterFrameRightPaneHost") or host, "TOP", SHEET.shift, -49)
    elseif toggle then f:SetPoint("RIGHT", toggle, "LEFT", -4, 0) else f:SetPoint("RIGHT", host, "RIGHT", -40, -1) end
    f:SetSize(90, 26)
    local num = f:CreateFontString(nil, "OVERLAY")
    num:SetFont(CysUICompat.Font(), CysUICompat.FontSize(20), "OUTLINE")
    if sheet then num:SetPoint("CENTER", f, "CENTER", 0, 0) else num:SetPoint("RIGHT", f, "RIGHT", 0, 0) end
    num:SetTextColor(T.glow[1], T.glow[2], T.glow[3])
    local lbl = f:CreateFontString(nil, "OVERLAY")
    lbl:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    lbl:SetPoint("BOTTOMRIGHT", num, "BOTTOMLEFT", -4, 2)
    lbl:SetTextColor(T.text[1], T.text[2], T.text[3])
    avgText = { frame = f, num = num, lbl = lbl, sheet = sheet and true or false }
    f:SetScript("OnEnter", function(self)
        if not avgText.equipped then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine("Average item level", T.glow[1], T.glow[2], T.glow[3])
        local how = avgText.sheet and "%.2f" or "%d"
        GameTooltip:AddDoubleLine("Equipped", format(how, floor(avgText.equipped * 100 + 0.5) / 100), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Best in your bags", format(how, floor((avgText.overall or 0) * 100 + 0.5) / 100), 1, 1, 1, 1, 1, 1)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_AVG_ITEM_LEVEL_UPDATE")
    ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    ev:SetScript("OnEvent", function() if CharacterFrame and CharacterFrame:IsShown() then Safe(UpdateAvgItemLevel) end end)
    local petPane = sheet and Get("CharacterStatsPanePetScrollBox")
    if petPane then
        petPane:HookScript("OnShow", function() f:Hide() end)
        petPane:HookScript("OnHide", function() f:Show() end)
    end
    -- the pet tab swaps the band to the pet's level: hide ours there
    if PetPaperDollFrame and PetPaperDollFrame.HookScript then
        PetPaperDollFrame:HookScript("OnShow", function() f:Hide() end)
        PetPaperDollFrame:HookScript("OnHide", function() f:Show() end)
    end
end

-- Inspect window: the same item levels, enchant check and average item level for the player you inspect.
-- Off hand and ranged sit on the bottom row there, so their text goes above the slot instead of under it.
local INSPECT_INFO_SLOTS = {}
for _, s in ipairs(INFO_SLOTS) do
    INSPECT_INFO_SLOTS[#INSPECT_INFO_SLOTS + 1] = { (s[1]:gsub("^Character", "Inspect")), s[2],
        s[3] == "DOWN" and "UP" or s[3], ench = s.ench, offhand = s.offhand }
end
local inspectText, inspectAvg, inspectQueued, inspectRetry, inspectHooked = {}, nil, false, false, false
-- their average: every gear slot but shirt and tabard, empty slots count as 0, a two-hander with an
-- empty off hand counts twice
local function InspectAverage(unit, levels)
    local total = 0
    for _, s in ipairs(INSPECT_INFO_SLOTS) do total = total + (levels[s[2]] or 0) end
    local mh = GetInventoryItemLink(unit, 16)
    if mh and not GetInventoryItemLink(unit, 17) and EquipLoc(mh) == "INVTYPE_2HWEAPON" then
        total = total + (levels[16] or 0)
    end
    return total / #INSPECT_INFO_SLOTS
end
local function InspectAvgFrame()
    if inspectAvg then return inspectAvg end
    local pd, m = Get("InspectPaperDollFrame"), Get("InspectModelFrame")
    if not (pd and m) then return nil end
    local f = Own(CreateFrame("Frame", nil, pd))
    f:SetFrameLevel(m:GetFrameLevel() + 10)
    -- centered right under "Level 60 Warlock" (top-left of the model ran into the head slot's text)
    local lt = Get("InspectLevelText")
    if lt then f:SetPoint("TOP", lt, "BOTTOM", 0, -2) else f:SetPoint("TOP", m, "TOP", 0, -2) end
    f:SetSize(90, 20)
    local num = f:CreateFontString(nil, "OVERLAY")
    num:SetFont(CysUICompat.Font(), CysUICompat.FontSize(16), "OUTLINE")
    num:SetPoint("LEFT", f, "LEFT", 0, 0)
    num:SetTextColor(T.glow[1], T.glow[2], T.glow[3])
    local lbl = f:CreateFontString(nil, "OVERLAY")
    lbl:SetFont(CysUICompat.Font(), CysUICompat.FontSize(10), "OUTLINE")
    lbl:SetPoint("BOTTOMLEFT", num, "BOTTOMRIGHT", 4, 2)
    lbl:SetTextColor(T.text[1], T.text[2], T.text[3])
    f:SetScript("OnEnter", function(self)
        if (num:GetText() or "") == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("Average item level", T.glow[1], T.glow[2], T.glow[3])
        GameTooltip:AddLine("Worked out from the gear they have on.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    inspectAvg = { frame = f, num = num, lbl = lbl }
    return inspectAvg
end
local function UpdateInspectInfo()
    inspectQueued = false
    local f = Get("InspectFrame")
    if not (f and f:IsShown() and f.unit) then return end
    local missing, levels = FillSlots(f.unit, INSPECT_INFO_SLOTS, inspectText)
    local sheet = f.cysForeverSkin and SHEET.InspectOn()
    if sheet and SHEET.FillInspect(f, slotInfo.ilvl and not missing and next(levels) ~= nil and levels or nil) then missing = true end
    local a = slotInfo.ilvl and not sheet and InspectAvgFrame()
    if a then
        if next(levels) ~= nil and not missing then
            a.num:SetText(tostring(floor(InspectAverage(f.unit, levels))))
            a.lbl:SetText("item level")
            a.frame:SetWidth(a.num:GetStringWidth() + 4 + a.lbl:GetStringWidth()) -- keeps the pair centered
        else
            a.num:SetText(""); a.lbl:SetText("")
        end
    end
    if missing and not inspectRetry and C_Timer and C_Timer.After then
        inspectRetry = true
        C_Timer.After(0.5, function() inspectRetry = false; Safe(UpdateInspectInfo) end)
    end
end
-- Blizzard updates the slots one by one: run ours once, right after the last one
local function QueueInspectInfo()
    if inspectQueued then return end
    inspectQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function() Safe(UpdateInspectInfo) end)
    else
        Safe(UpdateInspectInfo)
    end
end
local function SetupInspectInfo()
    if inspectHooked or not (hooksecurefunc and InspectPaperDollItemSlotButton_Update) then return end
    inspectHooked = true
    if SHEET.InspectOn() then SHEET.InspectSlots() end
    hooksecurefunc("InspectPaperDollItemSlotButton_Update", QueueInspectInfo)
    local f = Get("InspectFrame")
    if f then f:HookScript("OnShow", QueueInspectInfo) end
    QueueInspectInfo()
end

-- /cui ench: the raw enchant text of every slot (yours, and the inspected player's when Inspect is open),
-- so new enchant wording can be added to the shortener
function Skins.EnchantProbe()
    local function Dump(unit, who)
        CUI:Print(who .. ":")
        for _, s in ipairs(INFO_SLOTS) do
            local raw = EnchantName(s[2], unit)
            if raw then
                CUI:Print("  " .. s[2] .. ": " .. raw:gsub("|", "||"):gsub("\n", "\\n") .. "  ->  " .. (ShortEnchant(raw) or "?"))
            end
        end
    end
    Dump("player", "You")
    local f = Get("InspectFrame")
    if f and f:IsShown() and f.unit then
        Dump(f.unit, "Inspected")
        local ok, trees = pcall(SHEET.InspectTalents, f.unit)
        local out = {}
        for _, t in ipairs(ok and trees or {}) do out[#out + 1] = t[1] .. " " .. t[2] end
        CUI:Print("  Talents: " .. (#out > 0 and table.concat(out, ", ") or ("not shown by the game (" .. tostring(trees) .. ", data "
            .. tostring(C_Traits and C_Traits.HasValidInspectData and C_Traits.HasValidInspectData()) .. ")")))
    end
end

local slotInfoSetup = false
local function SetupSlotInfo()
    if not CharacterFrame then return end
    if not slotInfoSetup then
        slotInfoSetup = true
        local ev = CreateFrame("Frame")
        ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        ev:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
        ev:SetScript("OnEvent", function() if CharacterFrame:IsShown() then Safe(UpdateSlotInfo) end end)
        CharacterFrame:HookScript("OnShow", function()
            Safe(UpdateSlotInfo)
            if slotInfo.ilvl then Safe(SkinAvgItemLevel); Safe(UpdateAvgItemLevel) end
        end)
        -- the Inspect window loads on demand
        if InspectPaperDollItemSlotButton_Update then
            Safe(SetupInspectInfo)
        else
            local la = CreateFrame("Frame")
            la:RegisterEvent("ADDON_LOADED")
            la:SetScript("OnEvent", function(self, _, name)
                if name == "Blizzard_InspectUI" then self:UnregisterAllEvents(); Safe(SetupInspectInfo) end
            end)
        end
    end
    if slotInfo.ilvl then Safe(SkinAvgItemLevel); Safe(UpdateAvgItemLevel) end
    Safe(UpdateSlotInfo)
end
local function SkinEnchants() slotInfo.ench = true; SetupSlotInfo() end
local function SkinSlotItemLevels() slotInfo.ilvl = true; SetupSlotInfo() end

local function SkinWorldMap()
    local f = Get("WorldMapFrame")
    if not f then return end
    local panel = Panel(f, -4, 4, 4, -4)
    Safe(ForeverMapExtras, f, panel)
    -- Blizzard shows/hides these as you switch between the full and small map, so fade them rather than hide them
    -- (on WoW Forever the BorderFrame holds the window's title, + and X: its art is faded above instead)
    for _, k in ipairs({ "BorderFrame", "MiniBorderFrame", "BlackoutFrame" }) do
        if f[k] and k ~= "BorderFrame" then f[k]:SetAlpha(0) end
    end
    SkinDropdown(f.ContinentDropdown)
    SkinDropdown(f.ZoneDropdown)
    SkinDropdown(f.MinimapDropdown)
    FlatButton(Get("WorldMapZoomOutButton"))
    local close = Get("WorldMapFrameCloseButton")
    SkinClose(close, panel)
    local mm = f.MaximizeMinimizeFrame
    if mm then
        SkinArrow(mm.MaximizeButton, "+")
        SkinArrow(mm.MinimizeButton, "-")
    end
end

-- Vendor window: dark panel, framed item cells, flat repair / page buttons and tabs
local function SkinMerchant()
    local f = Get("MerchantFrame")
    if not f then return end
    Strip(f)
    local panel = Panel(f, 0, 0, 0, 0)
    SkinClose(f.CloseButton or Get("MerchantFrameCloseButton"), panel)
    TitleText(Get("MerchantNameText"))
    HookTabs()
    SkinTabs("MerchantFrameTab", 2, function() return PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(f) end, nil, panel)

    local cells = {}
    for i = 1, 12 do cells[#cells + 1] = Get("MerchantItem" .. i) end
    cells[#cells + 1] = Get("MerchantBuyBackItem")
    for _, cell in ipairs(cells) do
        if not cell.cysCell then
            cell.cysCell = true
            Blank(cell) -- the empty-slot picture and the name plate
            -- the stock layout hangs the price below the cell and presses the icon into the corner; pull both inside the box
            local cn = cell:GetName()
            local buyback = cn == "MerchantBuyBackItem"
            if buyback then cell:SetHeight(44) end
            local name = cell.Name or (cn and _G[cn .. "Name"])
            local plate = cn and _G[cn .. "NameFrame"]
            if name then
                -- at most two lines, kept above the price row (long names like "Formula: Enchant Weapon -
                -- Recovery" ran into a token cost)
                name:ClearAllPoints()
                name:SetPoint("TOPLEFT", cell, "TOPLEFT", 46, -3)
                name:SetSize(104, 24)
                name:SetJustifyV("TOP")
                if name.SetMaxLines then name:SetMaxLines(2) end
                if name.SetWordWrap then name:SetWordWrap(true) end
            end
            if plate then -- the (hidden) name plate is what the price is anchored to
                plate:ClearAllPoints()
                plate:SetPoint("BOTTOMLEFT", cell, "BOTTOMLEFT", buyback and 46 or 44, buyback and -21 or -29)
            end
            if cell.ItemButton then
                cell.ItemButton:ClearAllPoints()
                cell.ItemButton:SetPoint("TOPLEFT", cell, "TOPLEFT", 4, -4)
            end
            local b = Box(cell, T.line, 0, 0)
            b:SetFrameLevel(max(cell:GetFrameLevel() - 1, 0))
            cell.cysCellBox = b
        end
    end

    -- the money strips along the bottom
    for _, n in ipairs({ "MerchantMoneyInset", "MerchantExtraCurrencyInset" }) do Strip(Get(n)) end
    for _, n in ipairs({ "MerchantMoneyBg", "MerchantExtraCurrencyBg" }) do
        local w = Get(n)
        if w and not w.cysBoxed then
            w.cysBoxed = true
            Strip(w)
            Box(w, T.border, 0, 0)
        end
    end

    -- repair buttons: keep the icon, add a gold-edged square behind it
    for _, n in ipairs({ "MerchantRepairAllButton", "MerchantRepairItemButton", "MerchantGuildBankRepairButton" }) do
        local b = Get(n)
        if b and not b.cysBox then
            b.cysBox = Box(b, T.border, 0, 0)
            b.cysBox:SetFrameLevel(max(b:GetFrameLevel() - 1, 0))
            b:HookScript("OnEnter", function() W.SetBorder(b.cysBox.edges, T.glow) end)
            b:HookScript("OnLeave", function() W.SetBorder(b.cysBox.edges, T.border) end)
        end
    end

    SkinArrow(Get("MerchantPrevPageButton"), "<")
    SkinArrow(Get("MerchantNextPageButton"), ">")

    -- Blizzard re-textures the item buttons and enables / disables the page buttons on every refresh
    local function Paint()
        for i = 1, 12 do
            local ib = Get("MerchantItem" .. i .. "ItemButton")
            local nt = ib and ib.GetNormalTexture and ib:GetNormalTexture()
            if nt then nt:SetAlpha(0) end
        end
        local bb = Get("MerchantBuyBackItemItemButton")
        local nt = bb and bb.GetNormalTexture and bb:GetNormalTexture()
        if nt then nt:SetAlpha(0) end
        -- with nothing sold yet the buyback cell would be an empty box floating above the money strip
        local have = (GetNumBuybackItems and GetNumBuybackItems() or 0) > 0
        local bcell = Get("MerchantBuyBackItem")
        if bcell and bcell.cysCellBox then bcell.cysCellBox:SetShown(have) end
        if bb then bb:SetAlpha(have and 1 or 0) end
        for _, n in ipairs({ "MerchantPrevPageButton", "MerchantNextPageButton" }) do
            local b = Get(n)
            if b then b:SetAlpha(b:IsEnabled() and 1 or 0.35) end
        end
    end
    if hooksecurefunc and MerchantFrame_Update and not f.cysHooked then
        f.cysHooked = true
        hooksecurefunc("MerchantFrame_Update", function() Safe(Paint) end)
    end
    f:HookScript("OnShow", function() Safe(Paint) end)
    Paint()
end

-- Mailbox: inbox rows, the send tab and the open-letter window
local function SkinMail()
    local f = Get("MailFrame")
    if not f then return end
    local function Edit(eb, ex, ey)
        if not eb or eb.cysBoxed then return end
        eb.cysBoxed = true
        Blank(eb)
        local b = Box(eb, T.line, ex or -3, ey or -2)
        b:SetFrameLevel(max(eb:GetFrameLevel() - 1, 0))
    end
    local function ItemBox(b)
        if not b or b.cysItemBox then return end
        b.cysItemBox = Box(b, T.line, 0, 0)
        b.cysItemBox:SetFrameLevel(max(b:GetFrameLevel() - 1, 0))
        b:HookScript("OnEnter", function() W.SetBorder(b.cysItemBox.edges, T.glow) end)
        b:HookScript("OnLeave", function() W.SetBorder(b.cysItemBox.edges, T.line) end)
    end
    -- a gold-tinted title band with a rule under it, so the window isn't one flat slab
    local function Band(p)
        if p.cysBand then return end
        local band = W.Texture(p, "BACKGROUND", { T.brand[1], T.brand[2], T.brand[3], 0.10 }, 1)
        band:SetPoint("TOPLEFT", 1, -1)
        band:SetPoint("TOPRIGHT", -1, -1)
        band:SetHeight(30)
        local rule = W.Texture(p, "BACKGROUND", T.border, 2)
        rule:SetPoint("TOPLEFT", 1, -31)
        rule:SetPoint("TOPRIGHT", -1, -31)
        rule:SetHeight(1)
        p.cysBand = band
    end
    -- a lighter fill inside a boxed area, so typing / slot areas read as such
    local function Lift(box)
        if not box or box.cysLift then return end
        box.cysLift = W.Texture(box, "BACKGROUND", T.card, 1)
        box.cysLift:SetPoint("TOPLEFT", 1, -1)
        box.cysLift:SetPoint("BOTTOMRIGHT", -1, 1)
    end

    -- the parchment letter text is dark brown: make it readable on the dark panel
    for _, n in ipairs({ "MailTextFontNormal", "InvoiceTextFontNormal", "InvoiceTextFontSmall" }) do
        local fo = Get(n)
        if fo and fo.SetTextColor then fo:SetTextColor(T.text[1], T.text[2], T.text[3]) end
    end

    ---------------------------------------------------------------- main window
    Strip(f)
    local panel = Panel(f, 0, 0, 0, 0)
    Band(panel)
    SkinClose(f.CloseButton or Get("MailFrameCloseButton"), panel)
    -- Blizzard centres these on the whole 384-wide art, which sits right of the visible window; centre them in our title band
    for _, n in ipairs({ "InboxTitleText", "SendMailTitleText" }) do
        local fs = Get(n)
        TitleText(fs)
        if fs then
            fs:ClearAllPoints()
            fs:SetPoint("CENTER", panel, "TOP", 0, -15)
        end
    end
    HookTabs()
    SkinTabs("MailFrameTab", 2, function() return PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(f) end, nil, panel)

    ---------------------------------------------------------------- inbox
    local inbox = Get("InboxFrame")
    if inbox then
        Blank(inbox)
        Strip(Get("InboxTooMuchMail"))
    end
    for i = 1, 7 do
        local row = Get("MailItem" .. i)
        if row and not row.cysRow then
            row.cysRow = true
            Blank(row) -- the parchment row art
            local b = Box(row, T.line, 0, 1)
            b:SetFrameLevel(max(row:GetFrameLevel() - 1, 0))
            local btn = row.Button or Get("MailItem" .. i .. "Button")
            if btn then
                local slot = Get("MailItem" .. i .. "ButtonSlot")
                if slot then slot:SetAlpha(0) end
                ItemBox(btn)
            end
        end
    end
    SkinArrow(Get("InboxPrevPageButton"), "<")
    SkinArrow(Get("InboxNextPageButton"), ">")
    FlatButton(Get("OpenAllMail"))

    ---------------------------------------------------------------- send tab
    local send = Get("SendMailFrame")
    if send then
        local coin = Get("SendMailErrorCoin")
        Blank(send, function(r) return r == coin end)
        Edit(Get("SendMailNameEditBox"))
        Edit(Get("SendMailSubjectEditBox"))
        for _, n in ipairs({ "SendMailMoneyGold", "SendMailMoneySilver", "SendMailMoneyCopper" }) do Edit(Get(n), -2, -1) end
        local body = Get("MailEditBox")
        if body and not body.cysBoxed then
            body.cysBoxed = true
            Blank(body)
            for _, n in ipairs({ "SendStationeryBackgroundLeft", "SendStationeryBackgroundRight" }) do
                local t = Get(n)
                if t then t:SetAlpha(0) end
            end
            local b = Box(body, T.line, -6, -6)
            b:SetFrameLevel(max(body:GetFrameLevel() - 1, 0))
            Lift(b)
            local eb = body.GetEditBox and body:GetEditBox()
            if eb and eb.SetTextColor then eb:SetTextColor(T.text[1], T.text[2], T.text[3]) end
            if body.SetTextColor then pcall(body.SetTextColor, body, T.text[1], T.text[2], T.text[3]) end
        end
        local sb = Get("MailEditBoxScrollBar")
        if sb then
            if sb.Track then SkinMinimalScrollBar(sb) elseif sb.GetObjectType and sb:GetObjectType() == "Slider" then SkinScrollBar(sb) end
        end
        for i = 1, 16 do
            local a = Get("SendMailAttachment" .. i)
            if a and not a.cysItemBox then
                Blank(a, function(r) return r == a.IconBorder or r == a.IconOverlay end)
                ItemBox(a)
                Lift(a.cysItemBox)
            end
        end
        for _, n in ipairs({ "SendMailMoneyInset" }) do Strip(Get(n)) end
        local bg = Get("SendMailMoneyBg")
        if bg and not bg.cysBoxed then bg.cysBoxed = true; Strip(bg); Box(bg, T.border, 0, 0) end
        FlatButton(Get("SendMailMailButton"))
        FlatButton(Get("SendMailCancelButton"))
    end

    -- thin gold rules splitting the send tab into recipient / message / attachments / money
    if send and not send.cysRules then
        send.cysRules = true
        local rules = {}
        for i = 1, 2 do
            local r = W.Texture(send, "ARTWORK", { T.brand[1], T.brand[2], T.brand[3], 0.35 })
            r:SetHeight(1)
            rules[i] = r
        end
        local function Place()
            local a1, mb = Get("SendMailAttachment1"), Get("SendMailMoneyButton")
            local l, w = panel:GetLeft(), panel:GetWidth()
            for i, anchor in ipairs({ a1, mb }) do
                local r = rules[i]
                if anchor and l and anchor:GetLeft() and w then
                    r:ClearAllPoints()
                    r:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", l - anchor:GetLeft() + 10, i == 1 and 8 or 6)
                    r:SetWidth(w - 20)
                    r:Show()
                else
                    r:Hide()
                end
            end
        end
        send:HookScript("OnShow", function() C_Timer.After(0, function() Safe(Place) end) end)
    end

    ---------------------------------------------------------------- Postal (if installed) adds its own checkboxes, buttons and menus
    local function SkinPostal()
        for i = 1, 7 do
            local cb = Get("PostalInboxCB" .. i)
            if cb and not cb.cysSkinned then
                cb.cysSkinned = true
                for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
                    local t = cb[getter] and cb[getter](cb)
                    if t then t:SetAlpha(0) end
                end
                local box = Box(cb, T.line, 4, 4)
                box:SetFrameLevel(max(cb:GetFrameLevel() - 1, 0))
                cb:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow) end)
                cb:HookScript("OnLeave", function() W.SetBorder(box.edges, T.line) end)
                local ck = cb.GetCheckedTexture and cb:GetCheckedTexture()
                if ck then ck:SetVertexColor(T.accent[1], T.accent[2], T.accent[3]) end
            end
        end
        FlatButton(Get("PostalSelectOpenButton"))
        FlatButton(Get("PostalSelectReturnButton"))
        SkinArrow(Get("Postal_ModuleMenuButton"), "v")
        SkinArrow(Get("Postal_OpenAllMenuButton"), "v")
    end
    f:HookScript("OnShow", function() Safe(SkinPostal) end)
    C_Timer.After(2, function() Safe(SkinPostal) end)
    Safe(SkinPostal)

    ---------------------------------------------------------------- open letter
    local om = Get("OpenMailFrame")
    if om then
        Strip(om)
        local op = Panel(om, 0, 0, 0, 0)
        Band(op)
        SkinClose(om.CloseButton or Get("OpenMailFrameCloseButton"), op)
        TitleText(Get("OpenMailTitleText"))
        local ot = Get("OpenMailTitleText")
        if ot then
            ot:ClearAllPoints()
            ot:SetPoint("CENTER", op, "TOP", 0, -15)
        end
        local sf = Get("OpenMailScrollFrame")
        if sf then
            Blank(sf)
            local sbar = Get("OpenMailScrollFrameScrollBar")
            if sbar then SkinScrollBar(sbar) end
            for _, n in ipairs({ "OpenStationeryBackgroundLeft", "OpenStationeryBackgroundRight" }) do
                local t = Get(n)
                if t then t:SetAlpha(0) end
            end
            local b = Box(sf, T.line, -4, -4)
            b:SetFrameLevel(max(sf:GetFrameLevel() - 1, 0))
        end
        for _, n in ipairs({ "OpenMailReplyButton", "OpenMailDeleteButton", "OpenMailCancelButton", "OpenMailReportSpamButton" }) do
            FlatButton(Get(n))
        end
        local items = { Get("OpenMailLetterButton"), Get("OpenMailMoneyButton") }
        for i = 1, 16 do items[#items + 1] = Get("OpenMailAttachmentButton" .. i) end
        for _, b in ipairs(items) do ItemBox(b) end
        -- Blizzard re-textures these when the letter changes; keep the stock frame art off them
        local function Paint()
            for _, b in ipairs(items) do
                local nt = b.GetNormalTexture and b:GetNormalTexture()
                if nt then nt:SetAlpha(0) end
            end
            local body = Get("OpenMailBodyText")
            if body and body.SetTextColor then
                for _, tag in ipairs({ "P", "H1", "H2", "H3" }) do pcall(body.SetTextColor, body, tag, T.text[1], T.text[2], T.text[3]) end
            end
        end
        if hooksecurefunc and OpenMail_Update and not om.cysHooked then
            om.cysHooked = true
            hooksecurefunc("OpenMail_Update", function() Safe(Paint) end)
        end
        om:HookScript("OnShow", function() Safe(Paint) end)
        Paint()
    end
end

-- Class trainer: dark panel, flat buttons and scrollbars, framed skill icon
local function SkinTrainer()
    local f = Get("ClassTrainerFrame")
    if not f then return end
    Strip(f)
    local panel = Panel(f, 11, -12, -32, 76)
    FitPanelToButtons(f, panel, 0, 0) -- Forever: Train button / money sit lower
    SkinClose(Get("ClassTrainerFrameCloseButton"), panel)
    TitleText(Get("ClassTrainerNameText"))
    Strip(Get("ClassTrainerExpandButtonFrame"))
    SkinTree(f, 4)
    SkinDropdown(f.FilterDropdown)
    local icon = Get("ClassTrainerSkillIcon")
    if icon and not icon.cysItemBox then
        Blank(icon) -- the empty-slot picture; the spell icon is the button's own texture
        icon.cysItemBox = Box(icon, T.line, 0, 0)
        icon.cysItemBox:SetFrameLevel(max(icon:GetFrameLevel() - 1, 0))
    end
end

-- Fit a panel to a window's real contents: edges taken from the named frames, plus padding
local function FitPanel(panel, f, left, right, top, bottom, pad)
    local function Fit()
        local L, R, TT, B = left and left:GetLeft(), right and right:GetRight(), top and top:GetTop(), bottom and bottom:GetBottom()
        local fl, fr, ft, fb = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
        if not (L and R and TT and B and fl and fr and ft and fb) then return end
        pad = pad or 12
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", f, "TOPLEFT", L - pad - fl, TT + pad - ft)
        panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", R + pad - fr, B - pad - fb)
    end
    f:HookScript("OnShow", function() Fit(); if C_Timer and C_Timer.After then C_Timer.After(0.05, Fit) end end)
    Fit()
end

-- Hairline box behind an icon (used for item and reagent pictures)
local function IconBoxFor(owner, target, color)
    if not owner or owner.cysIconBox then return end
    owner.cysIconBox = Own(CreateFrame("Frame", nil, owner))
    local box = owner.cysIconBox
    box:SetAllPoints(target or owner)
    box:SetFrameLevel(max(owner:GetFrameLevel() - 1, 0))
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    box.edges = W.Border(box, 1, color or T.line, "BORDER")
end

-- Enchanting (and other "craft" windows): same layout as the old profession window
local function SkinCraft()
    local f = Get("CraftFrame")
    if not f then return end
    Strip(f)
    local panel = Panel(f, 11, -12, -32, 76)
    SkinClose(Get("CraftFrameCloseButton"), panel)
    TitleText(Get("CraftFrameTitleText"))
    for _, n in ipairs({ "CraftRankFrameBorder", "CraftExpandButtonFrame", "CraftListScrollFrame",
        "CraftDetailScrollFrame", "CraftDetailScrollChildFrame" }) do
        local x = Get(n)
        if x then Blank(x) end
    end
    local rank = Get("CraftRankFrame")
    if rank and not rank.cysSkinned then
        rank.cysSkinned = true
        Box(rank, T.line, 0, 0)
        rank:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        rank:SetStatusBarColor(T.brand[1] * 0.55, T.brand[2] * 0.55, T.brand[3] * 0.55)
        if hooksecurefunc then
            hooksecurefunc(rank, "SetStatusBarColor", function(self)
                if self.cysFix then return end
                self.cysFix = true
                self:SetStatusBarColor(T.brand[1] * 0.55, T.brand[2] * 0.55, T.brand[3] * 0.55)
                self.cysFix = false
            end)
        end
    end
    SkinTree(f, 4)
    SkinDropdown(f.Dropdown)
    local icon = Get("CraftIcon")
    if icon then
        local nt = icon.GetNormalTexture and icon:GetNormalTexture()
        if nt then nt:SetAlpha(0) end
        IconBoxFor(icon)
    end
    for i = 1, 8 do
        local r = Get("CraftReagent" .. i)
        if r then
            if r.NameFrame then r.NameFrame:SetAlpha(0) end
            local nf = Get("CraftReagent" .. i .. "NameFrame")
            if nf then nf:SetAlpha(0) end
            local ic = r.Icon or Get("CraftReagent" .. i .. "IconTexture")
            if ic and ic.SetTexCoord then ic:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
            IconBoxFor(r, ic)
        end
    end
    local hl = Get("CraftHighlight")
    if hl and hl.SetColorTexture then hl:SetColorTexture(T.brand[1], T.brand[2], T.brand[3], 0.25) end
    local req = Get("CraftRequirements")
    if req and req.SetTextColor then req:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end
end

-- Player-to-player trade window
local function SkinTrade()
    local f = Get("TradeFrame")
    if not f then return end
    Strip(f)
    for _, n in ipairs({ "TradeFramePlayerPortrait", "TradeFrameRecipientPortrait" }) do
        local p = Get(n)
        if p and p.SetAlpha then p:SetAlpha(0) end
    end
    -- WoW Forever: the other player's round portrait and its metal corner sit in their own overlay frame
    if f.RecipientOverlay then f.RecipientOverlay:SetAlpha(0) end
    local panel = Panel(f, 0, 0, 0, 0)
    SkinClose(Get("TradeFrameCloseButton"), panel)
    TitleText(Get("TradeFramePlayerNameText"))
    TitleText(Get("TradeFrameRecipientNameText"))
    for _, n in ipairs({ "TradeRecipientItemsInset", "TradePlayerItemsInset", "TradePlayerInputMoneyInset",
        "TradePlayerEnchantInset", "TradeRecipientEnchantInset", "TradeRecipientMoneyInset", "TradeRecipientMoneyBg" }) do
        local x = Get(n)
        if x then
            if x.SetAlpha then x:SetAlpha(0) end
            if x.GetRegions then Blank(x); StripArtChildren(x) end
        end
    end
    for _, who in ipairs({ "TradePlayerItem", "TradeRecipientItem" }) do
        for i = 1, 7 do
            local item = Get(who .. i)
            if item then
                Blank(item) -- the name plate art
                local btn = Get(who .. i .. "ItemButton")
                local icon = Get(who .. i .. "ItemButtonIconTexture")
                if btn and not btn.cysItemBox then
                    local nt = btn.GetNormalTexture and btn:GetNormalTexture()
                    if nt then nt:SetAlpha(0) end
                    if icon and icon.SetTexCoord then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
                    btn.cysItemBox = Box(btn, T.line, -1, -1)
                end
                -- one dark row around the slot and the name beside it, so each row reads as a unit
                local plate = Get(who .. i .. "NameFrame")
                if btn and plate and not item.cysRowBox then
                    local row = Own(CreateFrame("Frame", nil, item))
                    item.cysRowBox = row
                    row:SetPoint("TOPLEFT", btn, "TOPLEFT", -3, 3)
                    row:SetPoint("BOTTOMRIGHT", plate, "BOTTOMRIGHT", 2, 14)
                    row:SetFrameLevel(max(btn:GetFrameLevel() - 2, 0))
                    W.Texture(row, "BACKGROUND", T.field):SetAllPoints()
                    row.edges = W.Border(row, 1, T.line, "BORDER")
                end
            end
        end
    end
    -- the "Announce Trade" tick box in the same flat style as the /cui ones
    for _, c in ipairs(Kids(f)) do
        local okT, typ = pcall(function() return c:GetObjectType() end)
        if okT and typ == "CheckButton" and not c.cysCheck then
            c.cysCheck = true
            for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture", "GetDisabledCheckedTexture" }) do
                local t = c[g] and c[g](c)
                if t then t:SetAlpha(0) end
            end
            local box = Box(c, T.line, 4, 4)
            box:SetFrameLevel(max(c:GetFrameLevel() - 1, 0))
            local ct = c.GetCheckedTexture and c:GetCheckedTexture()
            if ct then
                ct:SetTexture("Interface\\Buttons\\WHITE8X8")
                ct:SetVertexColor(T.brand[1], T.brand[2], T.brand[3])
                ct:ClearAllPoints()
                ct:SetPoint("TOPLEFT", c, "TOPLEFT", 7, -7)
                ct:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -7, 7)
            end
            local cn = c:GetName()
            local txt = c.Text or (cn and _G[cn .. "Text"])
            if txt and txt.SetTextColor then txt:SetTextColor(T.desc[1], T.desc[2], T.desc[3]) end
        end
    end
    SkinTree(f, 3)
    FlatButton(Get("TradeFrameTradeButton"))
    FlatButton(Get("TradeFrameCancelButton"))
    local function Reflat()
        for _, n in ipairs({ "TradeFrameTradeButton", "TradeFrameCancelButton" }) do
            local b = Get(n)
            if b then BlankButtonArt(b) end
        end
    end
    f:HookScript("OnShow", Reflat)
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("TRADE_ACCEPT_UPDATE")
    ev:RegisterEvent("TRADE_UPDATE")
    ev:RegisterEvent("TRADE_PLAYER_ITEM_CHANGED")
    ev:RegisterEvent("TRADE_TARGET_ITEM_CHANGED")
    ev:SetScript("OnEvent", function() if f:IsShown() then Reflat() end end)
end

--------------------------------------------------------------------------------
-- Inspect in the clean sheet look: a wider window (the text clears the model), word tabs under it, and a stats
-- side with their item level against yours, talents, a gear check and the stats their gear gives. The thin
-- arrow folds the stats side away. Follows the Character window's clean sheet switch.
--------------------------------------------------------------------------------
SHEET.insp = { w = 430, side = 200, h = 500, text = { 0.82, 0.83, 0.85 }, rule = { 0.118, 0.129, 0.149, 1 } }
SHEET.slotWord = { [1] = "Head", [2] = "Neck", [3] = "Shoulders", [15] = "Back", [5] = "Chest", [9] = "Wrists", [10] = "Hands",
    [7] = "Legs", [8] = "Feet", [16] = "Weapon", [17] = "Off hand" }
-- stat rows: label, the item stats that count for it, color group, "%" when the number is a percent
SHEET.gearStats = {
    { "Strength", "ITEM_MOD_STRENGTH", "stat" }, { "Agility", "ITEM_MOD_AGILITY", "stat" },
    { "Stamina", "ITEM_MOD_STAMINA", "stat" }, { "Intellect", "ITEM_MOD_INTELLECT", "stat" },
    { "Spirit", "ITEM_MOD_SPIRIT", "stat" },
    { "Armor", "RESISTANCE0_NAME", "def", plain = true }, { "Defense", "ITEM_MOD_DEFENSE_SKILL_RATING", "def" },
    { "Dodge", "ITEM_MOD_DODGE_RATING", "def", pct = true }, { "Parry", "ITEM_MOD_PARRY_RATING", "def", pct = true },
    { "Block", "ITEM_MOD_BLOCK_RATING", "def", pct = true },
    { "Block value", "ITEM_MOD_BLOCK_VALUE ITEM_MOD_BLOCK_VALUE_BONUS", "def" },
    { "Attack power", "ITEM_MOD_ATTACK_POWER", "power" }, { "Ranged attack power", "ITEM_MOD_RANGED_ATTACK_POWER", "power" },
    { "Feral attack power", "ITEM_MOD_FERAL_ATTACK_POWER", "power" },
    { "Spell power", "ITEM_MOD_SPELL_POWER", "power" }, { "Spell damage", "ITEM_MOD_SPELL_DAMAGE_DONE", "power" },
    { "Healing", "ITEM_MOD_SPELL_HEALING_DONE", "power" },
    { "Hit", "ITEM_MOD_HIT_RATING", "power", pct = true }, { "Crit", "ITEM_MOD_CRIT_RATING", "power", pct = true },
    { "Spell hit", "ITEM_MOD_SPELL_HIT_RATING", "power", pct = true },
    { "Spell crit", "ITEM_MOD_SPELL_CRIT_RATING", "power", pct = true },
    { "Expertise", "ITEM_MOD_EXPERTISE_RATING", "power", pct = true }, { "Haste", "ITEM_MOD_HASTE_RATING", "power" },
    { "Mana per 5 sec", "ITEM_MOD_POWER_REGEN0", "life" }, { "Health per 5 sec", "ITEM_MOD_HEALTH_REGEN", "life" },
    { "Fire resistance", "RESISTANCE2_NAME", "fire" }, { "Frost resistance", "RESISTANCE4_NAME", "frost" },
    { "Nature resistance", "RESISTANCE3_NAME", "nature" }, { "Shadow resistance", "RESISTANCE5_NAME", "shadow" },
    { "Arcane resistance", "RESISTANCE6_NAME", "arcane" },
}
SHEET.gearColor = { stat = { 0.56, 0.88, 0.54 }, def = { 0.58, 0.73, 1 }, power = { 0.78, 0.68, 1 }, life = { 0.50, 0.89, 0.84 },
    fire = { 1, 0.66, 0.46 }, frost = { 0.55, 0.82, 1 }, nature = { 0.62, 0.90, 0.46 }, shadow = { 0.76, 0.62, 1 }, arcane = { 1, 0.66, 0.95 } }

function SHEET.InspectOn()
    local db = CysUIDB and CysUIDB.skins
    return SHEET.On() and not (db and db.inspect == false)
end
-- weapons: enchant above the slot, item level under it (all three; the Character window's main hand has its text beside it)
function SHEET.InspectSlots()
    for _, s in ipairs(INSPECT_INFO_SLOTS) do
        if s[2] >= 16 then s[3], s.split, s.width = "DOWN", true, 76 end
    end
end

-- points per talent tree of the player being inspected: { { name, points }, ... } in the game's order, or nil when
-- the game has none to show
function SHEET.InspectTalents(unit)
    local tr = C_Traits
    if not (tr and tr.HasValidInspectData and tr.HasValidInspectData() and tr.GetGroupDisplayInfoByTreeID and tr.GetGroupCurrencyInfo) then return nil end
    local config = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1
    local okC, info = pcall(tr.GetConfigInfo, config)
    local tree = okC and info and info.treeIDs and info.treeIDs[1]
    if not tree and C_ClassTalents and C_ClassTalents.GetTraitTreeForSpec and C_SpecializationInfo and C_SpecializationInfo.GetInspectSpecialization then
        local okS, spec = pcall(C_SpecializationInfo.GetInspectSpecialization, unit)
        if okS and spec and spec > 0 then
            local okT, id = pcall(C_ClassTalents.GetTraitTreeForSpec, spec)
            tree = okT and id or nil
        end
    end
    if not tree then return nil end
    local groups = tr.GetGroupDisplayInfoByTreeID(tree)
    if type(groups) ~= "table" or #groups == 0 then return nil end
    table.sort(groups, function(a, b)
        if (a.orderIndex or 0) ~= (b.orderIndex or 0) then return (a.orderIndex or 0) < (b.orderIndex or 0) end
        return a.groupID < b.groupID
    end)
    local ids, spent, out, total = {}, {}, {}, 0
    for i, g in ipairs(groups) do ids[i] = g.groupID end
    for _, g in ipairs(tr.GetGroupCurrencyInfo(config, ids) or {}) do
        local c = g.currencyInfos and g.currencyInfos[1]
        spent[g.traitNodeGroupID] = c and tonumber(c.spent) or 0
    end
    for i, g in ipairs(groups) do
        out[i] = { g.displayName or "", spent[g.groupID] or 0 }
        total = total + out[i][2]
    end
    return total > 0 and out or nil
end

-- what their gear says: enchants done and missing, set pieces, stats added up. nil, true = items still loading
function SHEET.InspectGear(unit)
    local info = { done = 0, need = 0, missing = {}, sets = {}, stats = {} }
    local loading = false
    local byName = {}
    for _, s in ipairs(INSPECT_INFO_SLOTS) do
        local link = GetInventoryItemLink(unit, s[2])
        if link then
            local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
            if get and not get(link) then loading = true end
            if s.ench and not (s.offhand and not OFFHAND_TAKES[EquipLoc(link) or ""]) then
                info.need = info.need + 1
                if (tonumber(link:match("item:%d+:(%d*)") or "") or 0) > 0 then info.done = info.done + 1
                else info.missing[#info.missing + 1] = SHEET.slotWord[s[2]] or "?" end
            end
            -- "Battlegear of Might (3/8)" on the item's tooltip names the set and how many pieces it has
            local okT, data = pcall(function() return C_TooltipInfo.GetInventoryItem(unit, s[2]) end)
            local lines = okT and data and data.lines or {}
            for at, line in ipairs(lines) do
                local text = line.leftText
                if type(text) == "string" and not CysUICompat.Secret(text) then
                    local name, _, all = text:match("^(.-) %((%d+)/(%d+)%)$")
                    if name then
                        name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                        if not byName[name] then
                            byName[name] = { name = name, have = 0, all = tonumber(all) }
                            info.sets[#info.sets + 1] = byName[name]
                        end
                        local set = byName[name]
                        set.have = set.have + 1
                        set.all = max(set.all, tonumber(all))
                        if set.all < 2 then -- the game says "(4/0)" for some sets: count the pieces listed under the name
                            local n = 0
                            for k = at + 1, #lines do
                                local t = lines[k].leftText
                                if type(t) ~= "string" or CysUICompat.Secret(t) or not t:find("%S") or t:find("^%s*%(") or t:find(":") then break end
                                n = n + 1
                            end
                            if n >= 2 and n <= 12 then set.all = n end
                        end
                        break
                    end
                end
            end
            local okS, stats = pcall(CUI.ItemStats or (C_Item and C_Item.GetItemStats) or GetItemStats, link)
            for k, v in pairs(okS and type(stats) == "table" and stats or {}) do
                k = k:gsub("_SHORT$", "")
                if type(v) == "number" then info.stats[k] = (info.stats[k] or 0) + v end
            end
        end
    end
    if loading then return nil, true end
    for i = #info.sets, 1, -1 do if info.sets[i].have < 2 then table.remove(info.sets, i) end end -- one piece is no set
    table.sort(info.sets, function(a, b) if a.have ~= b.have then return a.have > b.have end return a.name < b.name end)
    return info
end

-- a row with a word on the left and a value on the right (line = thin rule under it)
function SHEET.Row(parent, width, size, line)
    local r = CreateFrame("Frame", nil, parent)
    r:SetSize(width, line and 24 or 16)
    r.value = W.Text(r, size, SHEET.white, "RIGHT")
    r.value:SetPoint("RIGHT", 0, line and 2 or 0)
    r.label = W.Text(r, size, SHEET.insp.text, "LEFT")
    r.label:SetPoint("LEFT", 0, line and 2 or 0)
    r.label:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
    r.label:SetWordWrap(false)
    if line then
        r.rule = W.Texture(r, "BORDER", SHEET.insp.rule)
        r.rule:SetHeight(1); r.rule:SetPoint("BOTTOMLEFT"); r.rule:SetPoint("BOTTOMRIGHT")
    end
    function r:Set(label, value, c)
        self.label:SetText(label); self.value:SetText(value)
        c = c or SHEET.white
        self.value:SetTextColor(c[1], c[2], c[3])
        self:Show()
    end
    return r
end

function SHEET.InspectSide(f)
    local I = SHEET.insp
    if I.frame then return I.frame end
    local s = Own(CreateFrame("Frame", nil, Get("InspectPaperDollFrame")))
    s:SetPoint("TOPLEFT", f, "TOPLEFT", I.w, -26)
    s:SetSize(I.side, I.h - 27)
    s:SetFrameLevel(f:GetFrameLevel() + 5)
    local line = W.Texture(s, "BORDER", SHEET.line)
    line:SetWidth(1); line:SetPoint("TOPLEFT"); line:SetPoint("BOTTOMLEFT")
    s.width = I.side - 24
    s.avg = W.Text(s, 24, SHEET.white, "CENTER")
    s.avg:SetPoint("TOP", 0, -7)
    s.vs = W.Text(s, 12, SHEET.grey, "CENTER")
    s.vs:SetPoint("TOP", 0, -37)
    local function Head(text)
        local h = CreateFrame("Frame", nil, s)
        h:SetSize(s.width, 19)
        local t = W.Text(h, 11, T.accent)
        t:SetPoint("LEFT", 0, 1)
        t:SetText(text)
        local r = W.Texture(h, "BORDER", I.rule)
        r:SetHeight(1); r:SetPoint("BOTTOMLEFT"); r:SetPoint("BOTTOMRIGHT")
        return h
    end
    s.hTalents, s.hGear, s.hStats = Head("TALENTS"), Head("GEAR CHECK"), Head("STATS FROM GEAR")
    s.trees = {}
    s.treeName = W.Text(s, 12, SHEET.white, "RIGHT")
    s.rows, s.used = {}, 0
    -- the whole list of missing enchants, when it doesn't fit in the row
    s.tip = CreateFrame("Frame", nil, s)
    s.tip:EnableMouse(true)
    s.tip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Missing enchants", T.accent[1], T.accent[2], T.accent[3])
        for _, n in ipairs(self.list or {}) do GameTooltip:AddLine(n, 1, 1, 1) end
        GameTooltip:Show()
    end)
    s.tip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    s.tip:Hide()
    I.frame = s
    return s
end

function SHEET.FillInspect(f, levels)
    local s = SHEET.InspectSide(f)
    local unit, x, y = f.unit, 12, -5
    local info = SHEET.InspectGear(unit)
    for _, r in ipairs(s.rows) do r:Hide() end
    for _, t in ipairs(s.trees) do t:Hide() end
    for _, k in ipairs({ "treeName", "hTalents", "hGear", "hStats", "tip" }) do s[k]:Hide() end
    s.avg:SetText(""); s.vs:SetText("")
    s.used = 0
    local function Place(fr, h) fr:ClearAllPoints(); fr:SetPoint("TOPLEFT", x, y); fr:Show(); y = y - h end
    local function Row(label, value, color)
        s.used = s.used + 1
        local r = s.rows[s.used] or SHEET.Row(s, s.width, 12)
        s.rows[s.used] = r
        r:Set(label, value, color)
        Place(r, 16)
        return r
    end
    -- item level: theirs big, yours and the difference under it
    if levels then
        local avg = InspectAverage(unit, levels)
        s.avg:SetText(format("%.2f", avg))
        local sum, n = 0, 0
        for _, sl in ipairs(INSPECT_INFO_SLOTS) do
            local q = GetInventoryItemQuality(unit, sl[2])
            if type(q) == "number" then sum, n = sum + min(q, 5), n + 1 end
        end
        local c = n > 0 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[floor(sum / n + 0.5)]
        if c then s.avg:SetTextColor(c.r, c.g, c.b) end
        local ok, _, mine = pcall(GetAverageItemLevel)
        if ok and type(mine) == "number" and not CysUICompat.Secret(mine) and mine > 0 and not UnitIsUnit(unit, "player") then
            local d = floor(avg * 100 + 0.5) / 100 - floor(mine * 100 + 0.5) / 100
            s.vs:SetText(format("You %.2f  |cFF%s%+.2f|r", mine, d >= 0 and "6FDB68" or "E0584C", d))
        end
        y = -59
    end
    -- talents: one bar cut by points, the main tree in their class color
    local okT, trees = pcall(SHEET.InspectTalents, unit)
    if okT and trees then
        Place(s.hTalents, 25)
        local _, class = UnitClass(unit)
        local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] or { r = 0.8, g = 0.8, b = 0.8 }
        local total, best = 0, 1
        for i, t in ipairs(trees) do total = total + t[2]; if t[2] > trees[best][2] then best = i end end
        local minW, left = 22, x
        local room = s.width - (#trees - 1) * 2 - #trees * minW
        for i, t in ipairs(trees) do
            local b = s.trees[i]
            if not b then
                b = CreateFrame("Frame", nil, s)
                b.fill = b:CreateTexture(nil, "BACKGROUND"); b.fill:SetAllPoints()
                b.num = W.Text(b, 12, SHEET.white, "CENTER"); b.num:SetPoint("CENTER")
                s.trees[i] = b
            end
            local w = i == #trees and (x + s.width - left) or floor(minW + room * t[2] / total + 0.5)
            b:SetSize(w, 18)
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", left, y)
            left = left + w + 2
            if i == best then
                b.fill:SetColorTexture(cc.r, cc.g, cc.b, 1)
                b.num:SetTextColor(0.06, 0.05, 0.04); b.num:SetShadowOffset(0, 0)
            else
                b.fill:SetColorTexture(cc.r * 0.28, cc.g * 0.28, cc.b * 0.28, 1)
                b.num:SetTextColor(0.80, 0.78, 0.75)
            end
            b.num:SetText(t[2])
            b:Show()
        end
        y = y - 21
        s.treeName:ClearAllPoints(); s.treeName:SetPoint("TOPRIGHT", s, "TOPLEFT", x + s.width, y)
        s.treeName:SetText(trees[best][1]); s.treeName:Show()
        y = y - 20
    end
    if not info then return true end -- items still loading: this runs again in a moment
    if slotInfo.ench or #info.sets > 0 then
        Place(s.hGear, 24)
        if slotInfo.ench and info.need > 0 then
            Row("Enchants", info.done .. " of " .. info.need, info.done >= info.need and { 0.44, 0.86, 0.41 } or { 1, 0.75, 0.30 })
            if #info.missing > 0 then
                local red = { 0.90, 0.40, 0.35 }
                local r = Row("Missing", table.concat(info.missing, ", "), red)
                if r.value:GetStringWidth() > s.width - 56 then r.value:SetText(#info.missing .. " slots") end
                s.tip.list = info.missing
                s.tip:ClearAllPoints(); s.tip:SetAllPoints(r); s.tip:SetFrameLevel(r:GetFrameLevel() + 2); s.tip:Show()
            end
        end
        for i = 1, min(#info.sets, 3) do
            local set = info.sets[i]
            if set.all >= set.have then
                Row(set.name, set.have .. " / " .. set.all, set.have >= set.all and { 0.44, 0.86, 0.41 } or SHEET.white)
            else
                Row(set.name, set.have .. " pieces", SHEET.white) -- how many there are isn't known
            end
        end
        y = y - 5
    end
    local first = true
    for _, st in ipairs(SHEET.gearStats) do
        local v = 0
        for k in st[2]:gmatch("%S+") do v = v + (info.stats[k] or 0) end
        if v > 0 and y - 17 - (first and 24 or 0) > -s:GetHeight() + 6 then
            if first then Place(s.hStats, 24); first = false end
            local num = floor(v + 0.5)
            local text = tostring(num)
            if st.pct then text = (v % 1 ~= 0 and format("%.1f", v) or text) .. "%"
            elseif not st.plain then text = "+" .. text
            elseif num >= 1000 then text = format("%d,%03d", floor(num / 1000), num % 1000) end
            Row(st[1], text, SHEET.gearColor[st[3]])
            y = y - 1
        end
    end
end

-- window size and the fold arrow: the stats side shows only on the Character tab
function SHEET.InspectSize(f)
    local I = SHEET.insp
    local db = CysUIDB.skins
    local pd = Get("InspectPaperDollFrame")
    local doll = pd and pd:IsShown()
    local open = doll and not db.inspectFold
    f:SetSize(I.w + (open and I.side or 0), I.h)
    SHEET.InspectSide(f):SetShown(open and true or false)
    I.arrow:SetKind(db.inspectFold and "right" or "left")
end

-- the PvP tab: rank and title on one line, Blizzard's ring, progress, kills
function SHEET.InspectPvP()
    local p = Get("InspectPVPFrame")
    local m = p and p.MainInfoFrame
    if not m then return end
    local I = SHEET.insp
    for _, k in ipairs({ "CurrentSeasonField", "CurrentRankField", "CurrentRankProgressField", "HonorableKillsField", "LifetimeHKsField", "TodayHKsField", "Line" }) do
        if m[k] then m[k]:SetAlpha(0) end
    end
    local ring = m.RankProgressBarDisplay
    if ring then
        for _, k in ipairs({ "Bar", "Background", "FactionBadge" }) do if ring[k] then ring[k]:SetAlpha(1) end end
        if ring.NextRewardLevel then ring.NextRewardLevel:SetAlpha(0) end -- the rank is written above the ring
        local sc = ring:GetScale() or 1
        ring:ClearAllPoints()
        ring:SetPoint("CENTER", Get("InspectFrame"), "TOPLEFT", I.w / 2 / sc, -176 / sc)
    end
    local o = I.pvp
    if not o then
        o = Own(CreateFrame("Frame", nil, p))
        o:SetPoint("TOPLEFT", Get("InspectFrame"), "TOPLEFT"); o:SetSize(I.w, I.h)
        o.rank = W.Text(o, 18, SHEET.white, "CENTER"); o.rank:SetPoint("TOP", 0, -46)
        o.prog = W.Text(o, 13, I.text, "CENTER"); o.prog:SetPoint("TOP", 0, -268)
        o.life = SHEET.Row(o, 290, 14, true); o.life:SetPoint("TOP", 0, -312)
        o.today = SHEET.Row(o, 290, 14, true); o.today:SetPoint("TOP", 0, -342)
        I.pvp = o
    end
    local unit = Get("InspectFrame").unit
    if not (unit and GetInspectHonorData) then return end
    local today, _, _, _, life, _, rank, have, need = GetInspectHonorData()
    local function Big(n) n = tonumber(n) or 0; return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end
    rank = rank or 0
    local title = PVP_RANK_0_NAME or "No rank"
    if rank > 0 then
        local okR, t = pcall(function()
            return GetText("PVP_RANK_" .. (Enum.PvPRanks.Rank_1 + rank - 1) .. (UnitFactionGroup(unit) == "Alliance" and "_1" or "_0"), UnitSex(unit))
        end)
        title = okR and t or ""
        o.rank:SetText("|cFFE8B54ARank " .. rank .. "|r  " .. title)
    else
        o.rank:SetText(title)
    end
    if (need or 0) > 0 then
        o.prog:SetText(Big(have) .. " / " .. Big(need) .. (rank < 14 and (" to rank " .. (rank + 1)) or ""))
    else
        o.prog:SetText("")
    end
    o.life:Set("Honorable kills, lifetime", Big(life))
    o.today:Set("Honorable kills, today", Big(today))
end

-- the Guild tab: banner, name, faction and members
function SHEET.InspectGuild()
    local g, f = Get("InspectGuildFrame"), Get("InspectFrame")
    if not g then return end
    local I = SHEET.insp
    for _, k in ipairs({ "guildName", "guildLevel", "guildNumMembers" }) do if g[k] then g[k]:SetAlpha(0) end end
    local banner = Get("InspectGuildFrameBanner")
    if banner then banner:ClearAllPoints(); banner:SetPoint("TOP", f, "TOPLEFT", I.w / 2, -56) end
    local o = I.guild
    if not o then
        o = Own(CreateFrame("Frame", nil, g))
        o:SetPoint("TOPLEFT", f, "TOPLEFT"); o:SetSize(I.w, I.h)
        o.name = W.Text(o, 22, SHEET.white, "CENTER"); o.name:SetPoint("TOP", 0, -216); o.name:SetWidth(I.w - 30)
        o.faction = SHEET.Row(o, 290, 14, true); o.faction:SetPoint("TOP", 0, -272)
        o.members = SHEET.Row(o, 290, 14, true); o.members:SetPoint("TOP", 0, -302)
        I.guild = o
    end
    if not f.unit then return end
    local _, members, name = C_PaperDollInfo.GetInspectGuildInfo(f.unit)
    local _, faction = UnitFactionGroup(f.unit)
    o.name:SetText(name or "")
    o.faction:Set("Faction", faction or "")
    o.members:Set("Members", tostring(members or ""))
end

-- once, when the window is skinned: sizes, places and the small buttons
function SHEET.InspectBuild(f)
    local I = SHEET.insp
    local bar = W.Texture(f.cysPanel, "BORDER", SHEET.line)
    bar:SetHeight(1); bar:SetPoint("TOPLEFT", 1, -26); bar:SetPoint("TOPRIGHT", -1, -26)
    if f.TitleContainer then
        f.TitleContainer:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -3)
        f.TitleContainer:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -3)
    end
    -- slots: two columns of eight, weapons apart at the bottom (room for an enchant name over each)
    local function At(name, x, y)
        local b = Get("Inspect" .. name .. "Slot")
        if b then b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y) end
    end
    for i, n in ipairs({ "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist" }) do At(n, 10, -60 - (i - 1) * 42) end
    for i, n in ipairs({ "Hands", "Waist", "Legs", "Feet", "Finger0", "Finger1", "Trinket0", "Trinket1" }) do At(n, I.w - 47, -60 - (i - 1) * 42) end
    for i, n in ipairs({ "MainHand", "SecondaryHand", "Ranged" }) do At(n, 120 + (i - 1) * 77, -418) end
    local m, pd = Get("InspectModelFrame"), Get("InspectPaperDollFrame")
    if m then
        m:ClearAllPoints()
        m:SetPoint("TOPLEFT", f, "TOPLEFT", 85, -56)
        m:SetSize(260, 340)
    end
    local logo = Get("InspectFaction")
    if logo then logo:ClearAllPoints(); logo:SetPoint("CENTER", f, "TOPLEFT", I.w / 2, -226) end
    if pd and pd.LevelTextWrapper then
        pd.LevelTextWrapper:ClearAllPoints()
        pd.LevelTextWrapper:SetPoint("TOP", f, "TOPLEFT", I.w / 2, -35)
    end
    local lt = Get("InspectLevelText")
    if lt then
        lt:SetFont(CysUICompat.Font(), CysUICompat.FontSize(13), "")
        if pd and pd.SetLevel then hooksecurefunc(pd, "SetLevel", function() Safe(SHEET.LevelText, lt) end) end
    end
    -- zoom in / out / reset: ours, small and grey in the corner; Blizzard's strip over the model's head goes
    if m and pd then
        local strip = m.controlFrame
        if strip then
            strip:SetAlpha(0)
            for _, b in ipairs(Kids(strip)) do if b.EnableMouse then b:EnableMouse(false) end end
        end
        for i, k in ipairs({ "plus", "minus", "reset" }) do
            local b = Own(CreateFrame("Button", nil, pd))
            b:SetSize(18, 18)
            b:SetPoint("TOPLEFT", f, "TOPLEFT", 5 + (i - 1) * 19, -30)
            b:SetFrameLevel(m:GetFrameLevel() + 20)
            local g
            if k == "reset" then
                g = b:CreateTexture(nil, "OVERLAY")
                g:SetTexture("Interface\\Buttons\\UI-RefreshButton"); g:SetDesaturated(true); g:SetSize(12, 12)
                function g:SetColor(c) self:SetVertexColor(c[1], c[2], c[3]) end
                g:SetColor(SHEET.grey)
            else
                g = W.Glyph(b, k, 9, SHEET.grey, 1.5)
            end
            g:SetPoint("CENTER")
            b:SetScript("OnEnter", function() g:SetColor(T.glow) end)
            b:SetScript("OnLeave", function() g:SetColor(SHEET.grey) end)
            b:SetScript("OnClick", function()
                if k == "reset" then if m.ResetModel then m:ResetModel() end
                elseif m.OnMouseWheel then m:OnMouseWheel(k == "plus" and 1 or -1) end
            end)
        end
        local a = Own(CreateFrame("Button", nil, pd))
        a:SetSize(22, 22)
        a:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", I.w - 3, 4)
        a:SetFrameLevel(m:GetFrameLevel() + 20)
        I.arrow = W.Glyph(a, "left", 9, SHEET.grey, 1.5)
        I.arrow:SetPoint("CENTER")
        a:SetScript("OnEnter", function(self)
            I.arrow:SetColor(T.glow)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(CysUIDB.skins.inspectFold and "Show stats" or "Hide stats")
            GameTooltip:Show()
        end)
        a:SetScript("OnLeave", function() I.arrow:SetColor(SHEET.grey); GameTooltip:Hide() end)
        a:SetScript("OnClick", function()
            CysUIDB.skins.inspectFold = not CysUIDB.skins.inspectFold or nil
            GameTooltip:Hide()
            SHEET.InspectSize(f)
        end)
    end
    if f.ModeTabs and f.ModeTabs.Tabs then
        for i, t in ipairs(f.ModeTabs.Tabs) do SHEET.TabLook(t, ({ "Character", "PvP", "Guild" })[i]) end
        local function Place() Safe(SHEET.PlaceTabs, f, I.w) end
        if f.UpdateTabs then hooksecurefunc(f, "UpdateTabs", Place) end -- the Guild tab comes and goes
        W.OnBorderStyle(function() for _, t in ipairs(f.ModeTabs.Tabs) do SHEET.PaintTab(t) end end)
        Place()
    end
    local pvp = Get("InspectPVPFrame")
    if pvp and pvp.Update then hooksecurefunc(pvp, "Update", function() Safe(SHEET.InspectPvP) end) end
    if InspectGuildFrame_Update then hooksecurefunc("InspectGuildFrame_Update", function() Safe(SHEET.InspectGuild) end) end
    SHEET.InspectSize(f)
end

-- WoW Forever's Inspect window. It is built like the Character window (side tabs for Character, PvP and Guild),
-- so it gets the same look: flat panel, atlas art faded, square side tabs, slot edges in the item's colour.
-- Only alpha changes and hooksecurefunc are used, so nothing of Blizzard's is tainted.
local INSPECT_MODEL_ART = { "BackgroundTopLeft", "BackgroundTopRight", "BackgroundBotLeft", "BackgroundBotRight", "BackgroundOverlay" }
local INSPECT_MODEL_EDGES = { "TopLeft", "TopRight", "BottomLeft", "BottomRight", "Left", "Right", "Top", "Bottom", "Bottom2" }

local function SkinInspect()
    local f = Get("InspectFrame")
    if not f or f.cysForeverSkin then return end
    f.cysForeverSkin = true
    Strip(f)
    if f.TitleContainer then Blank(f.TitleContainer) end
    local sheet = SHEET.InspectOn()
    local quiet = sheet and SHEET.line or T.line
    local panel = sheet and SHEET.Panel(f) or Panel(f, 0, 0, 0, 0)
    SkinClose(f.CloseButton or Get("InspectFrameCloseButton"), panel)
    local function Title()
        local fs = (f.TitleContainer and f.TitleContainer.TitleText) or Get("InspectFrameTitleText")
        TitleText(fs)
        if sheet and fs then fs:SetTextColor(SHEET.white[1], SHEET.white[2], SHEET.white[3]) end
    end
    Title()

    -- the model stands on the dark panel: Blizzard's race picture and the stone edge around it go
    local m = Get("InspectModelFrame")
    if m then
        for _, k in ipairs(INSPECT_MODEL_ART) do
            if m[k] and m[k].SetAlpha then m[k]:SetAlpha(0) end
        end
        for _, k in ipairs(INSPECT_MODEL_EDGES) do
            local t = Get("InspectModelFrameBorder" .. k)
            if t and t.SetAlpha then t:SetAlpha(0) end
        end
    end
    local pd = Get("InspectPaperDollFrame")
    if pd and pd.ViewButton then FlatButton(pd.ViewButton) end
    local gbg = Get("InspectGuildFrameBG") -- the guild tab's parchment; the banner and tabard stay
    if gbg and gbg.SetAlpha then gbg:SetAlpha(0) end

    -- equipment slots: flat boxes whose edge takes the item colour (empty and plain items: a quiet edge)
    local slots = {}
    for _, n in ipairs(SLOT_NAMES) do
        local b = Get("Inspect" .. n .. "Slot")
        if b and not b.cysSlotSkinned then
            b.cysSlotSkinned = true
            local icon = b.icon or b.Icon or Get("Inspect" .. n .. "SlotIconTexture")
            Blank(b, function(r) return r == icon end)
            if b.BorderFrame then Blank(b.BorderFrame) end -- the round gear-slot ring
            if icon and icon.SetTexCoord then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
            b.cysSlotBox = Box(b, quiet, -1, -1)
            b:HookScript("OnEnter", function() W.SetBorder(b.cysSlotBox.edges, T.glow) end)
            b:HookScript("OnLeave", function() W.SetBorder(b.cysSlotBox.edges, b.cysSlotColor or quiet) end)
        end
        if b and b.cysSlotSkinned then slots[#slots + 1] = b end
    end
    local function Paint()
        local unit = f.unit or "target"
        for _, b in ipairs(slots) do
            local id = b:GetID()
            local q = id and GetInventoryItemQuality and GetInventoryItemQuality(unit, id)
            local c = q and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
            local col = c and { c.r, c.g, c.b } or quiet
            b.cysSlotColor = col
            if b.cysSlotBox then W.SetBorder(b.cysSlotBox.edges, col) end
            local nt = b.GetNormalTexture and b:GetNormalTexture()
            if nt then nt:SetAlpha(0) end
            if b.IconBorder and b.IconBorder.SetAlpha then b.IconBorder:SetAlpha(0) end
        end
    end

    local function Refresh()
        Safe(Title)
        Safe(ForeverFadeTree, f, 0)
        local tabs = f.ModeTabs and f.ModeTabs.Tabs
        if sheet then Safe(SHEET.InspectSize, f); Safe(SHEET.InspectPvP); Safe(SHEET.InspectGuild)
        elseif tabs then for _, t in ipairs(tabs) do Safe(SkinForeverSideTab, t); if t.cysPaint then Safe(t.cysPaint) end end end
        Safe(Paint)
    end
    if sheet then Safe(SHEET.InspectBuild, f) end
    f:HookScript("OnShow", function()
        Refresh()
        if C_Timer and C_Timer.After then C_Timer.After(0.2, function() Safe(Paint) end) end
    end)
    if hooksecurefunc and InspectPaperDollItemSlotButton_Update then
        hooksecurefunc("InspectPaperDollItemSlotButton_Update", function() Safe(Paint) end)
    end
    if hooksecurefunc and InspectSwitchTabs then
        hooksecurefunc("InspectSwitchTabs", function() -- PvP / Guild tabs fill in on first open
            Safe(ForeverFadeTree, f, 0)
            if sheet then Safe(SHEET.InspectSize, f); Safe(SHEET.InspectPvP); Safe(SHEET.InspectGuild) end
        end)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("INSPECT_READY")
    ev:SetScript("OnEvent", function() if C_Timer and C_Timer.After then C_Timer.After(0.1, function() Safe(Paint) end) end end)
    Refresh()
end

-- Battleground queue window and the end-of-match scoreboard
local function SkinBattleground()
    local f = Get("BattlefieldFrame")
    if f then
        Strip(f)
        local panel = Panel(f, 11, -12, -32, 76)
        SkinClose(Get("BattlefieldFrameCloseButton"), panel)
        TitleText(Get("BattlefieldFrameFrameLabel"))
        local sl = Get("BattlefieldListScrollFrame")
        if sl then Blank(sl) end
        SkinTree(f, 3)
        for _, n in ipairs({ "BattlefieldFrameCancelButton", "BattlefieldFrameJoinButton", "BattlefieldFrameGroupJoinButton" }) do
            FlatButton(Get(n))
        end
        local z = Get("BattlefieldFrameZoneDescription")
        if z and z.SetTextColor then z:SetTextColor(T.desc[1], T.desc[2], T.desc[3]) end
    end
    local s = Get("WorldStateScoreFrame")
    if s then
        Strip(s)
        local panel = Panel(s, 0, -12, -102, 25)
        SkinClose(Get("WorldStateScoreFrameCloseButton"), panel)
        local sf = Get("WorldStateScoreScrollFrame")
        if sf then Blank(sf) end
        SkinTree(s, 3)
        FlatButton(Get("WorldStateScoreFrameLeaveButton"))
        HookTabs()
        SkinTabs("WorldStateScoreFrameTab", 3, function() return PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(s) end, nil, panel)
    end
end

-- WoW Forever's Dressing Room (ctrl-click an item): the outfit dropdown, the model, and the appearance list that
-- slides out on the right. The model stands on the dark panel with a quiet edge; the side list gets its own panel.
local function SkinDressUp()
    local f = Get("DressUpFrame")
    if not f or f.cysForeverSkin then return end
    f.cysForeverSkin = true
    Strip(f) -- (also the class picture behind the model)
    if f.TitleContainer then Blank(f.TitleContainer) end
    local panel = Panel(f, 0, 0, 0, 0)
    SkinClose(f.CloseButton or Get("DressUpFrameCloseButton"), panel)
    local function Title()
        TitleText((f.TitleContainer and f.TitleContainer.TitleText) or Get("DressUpFrameTitleText"))
    end
    Title()
    local mm = f.MaximizeMinimizeFrame
    if mm then
        SkinArrow(mm.MaximizeButton, "+")
        SkinArrow(mm.MinimizeButton, "-")
    end

    -- the race picture behind the model goes (Blizzard shows and re-textures it, but never touches the alpha)
    local ms = f.ModelScene
    if ms then
        for _, k in ipairs({ "BGTopLeft", "BGTopRight", "BGBottomLeft", "BGBottomRight" }) do
            if ms[k] and ms[k].SetAlpha then ms[k]:SetAlpha(0) end
        end
        if not ms.cysEdge then
            local edge = Own(CreateFrame("Frame", nil, f))
            edge:SetPoint("TOPLEFT", ms, "TOPLEFT", -1, 1)
            edge:SetPoint("BOTTOMRIGHT", ms, "BOTTOMRIGHT", 1, -1)
            edge:SetFrameLevel(ms:GetFrameLevel())
            W.Border(edge, 1, T.line, "BORDER")
            ms.cysEdge = edge
        end
    end

    -- outfit dropdown, Reset / Close / Link buttons
    SkinDropdown(f.CustomSetDropdown, T.line)
    for _, b in ipairs({ Get("DressUpFrameResetButton") or f.ResetButton, Get("DressUpFrameCancelButton"), f.LinkButton }) do
        Safe(FlatButton, b)
    end
    SkinTree(f, 3) -- any other stone buttons (the outfit Save button and such)

    -- the appearance list (and the transmog set list): black box, class picture and the ornate side frame go,
    -- a Cys panel goes in their place; the item icons and their quality rings stay
    local function SidePanel(sp, l, t, r, b)
        if not sp or sp.cysPanel then return end
        Blank(sp)
        if sp.Border and sp.Border.SetAlpha then sp.Border:SetAlpha(0) end
        Panel(sp, l, t, r, b)
        if sp.ScrollBar then Safe(SkinMinimalScrollBar, sp.ScrollBar) end
    end
    SidePanel(f.CustomSetDetailsPanel, 6, -19, -6, 9)
    SidePanel(f.SetSelectionPanel, 0, 0, 0, 0)

    f:HookScript("OnShow", function() Safe(Title) end)
end

-- WoW Forever's quest tracker (ObjectiveTrackerFrame): a soft dark background, no edge, fitted to the
-- quests that are showing (the tracker frame itself is as tall as its Edit Mode size). Visual only.
local function SkinObjectiveTracker()
    local ot = _G.ObjectiveTrackerFrame
    if not ot or ot.cysPanel then return end
    local bd = Own(CreateFrame("Frame", nil, ot))
    bd:SetFrameLevel(max(ot:GetFrameLevel() - 1, 0))
    W.Texture(bd, "BACKGROUND", T.bg):SetAllPoints() -- the same dark as the other Cys windows (follows Window style)
    W.Border(bd, 1, T.border, "BORDER")
    ot.cysPanel = bd
    local function Fit()
        local bottom
        for _, m in ipairs(ot.modules or {}) do
            local okS, shown = pcall(m.IsShown, m)
            if okS and shown == true then
                local okB, bt = pcall(m.GetBottom, m)
                local okH, h = pcall(m.GetHeight, m)
                if okB and type(bt) == "number" and okH and type(h) == "number" and h > 1 then
                    if not bottom or bt < bottom then bottom = bt end
                end
            end
        end
        local top = ot:GetTop()
        if not (bottom and top) then bd:Hide(); return end
        bd:ClearAllPoints()
        bd:SetPoint("TOPLEFT", ot, "TOPLEFT", -16, 8) -- a little room on every side so it isn't packed
        bd:SetPoint("TOPRIGHT", ot, "TOPRIGHT", 12, 8)
        bd:SetHeight(max(top - bottom + 18, 20))
        bd:Show()
    end
    -- measure a frame after Blizzard's update (sections are moved into place after it), and hook sections
    -- that join later (Profession, Achievements...) the first time they show up
    local hooked, pending = {}, false
    local Later
    local function HookModules()
        for _, m in ipairs(ot.modules or {}) do
            if not hooked[m] and type(m.Update) == "function" then
                hooked[m] = true
                hooksecurefunc(m, "Update", function() Later() end)
            end
        end
    end
    Later = function()
        if pending then return end
        pending = true
        C_Timer.After(0, function() pending = false; Safe(HookModules); Safe(Fit) end)
    end
    if type(ot.Update) == "function" then hooksecurefunc(ot, "Update", Later) end
    if type(ot.AddModule) == "function" then hooksecurefunc(ot, "AddModule", Later) end
    ot:HookScript("OnShow", Later)
    ot:HookScript("OnSizeChanged", Later)
    HookModules()
    Later()
end

-- Questie's quest tracker: a dark panel with the gold edge
local function SkinQuestie()
    local function Try(ticker)
        local base = _G.Questie_BaseFrame
        if base and not base.cysQuestie then
            base.cysQuestie = true
            local bd = Own(CreateFrame("Frame", nil, base))
            bd:SetPoint("TOPLEFT", base, "TOPLEFT", -4, 4)
            bd:SetPoint("BOTTOMRIGHT", base, "BOTTOMRIGHT", 4, -4)
            bd:SetFrameLevel(max(base:GetFrameLevel() - 1, 0))
            W.Texture(bd, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.8 }):SetAllPoints()
            W.Border(bd, 1, T.border, "BORDER")
            base.cysPanel = bd
            if ticker then ticker:Cancel() end
            CUI:Print("Questie tracker skinned.")
        end
    end
    if _G.Questie_BaseFrame then Try() elseif C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, Try) end
end

-- Flat tick box (Blizzard's check button) in the /cui style
local function SkinCheck(c)
    if not c or c.cysCheck then return end
    c.cysCheck = true
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture", "GetDisabledCheckedTexture" }) do
        local t = c[g] and c[g](c)
        if t then t:SetAlpha(0) end
    end
    local box = Box(c, T.line, 4, 4)
    box:SetFrameLevel(max(c:GetFrameLevel() - 1, 0))
    local ct = c.GetCheckedTexture and c:GetCheckedTexture()
    if ct then
        ct:SetTexture("Interface\\Buttons\\WHITE8X8")
        ct:SetVertexColor(T.brand[1], T.brand[2], T.brand[3])
        ct:ClearAllPoints()
        ct:SetPoint("TOPLEFT", c, "TOPLEFT", 7, -7)
        ct:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -7, 7)
    end
    local cn = c.GetName and c:GetName()
    local txt = c.Text or (cn and _G[cn .. "Text"])
    if txt and txt.SetTextColor then txt:SetTextColor(T.desc[1], T.desc[2], T.desc[3]) end
end

-- Walk a window's children and flatten tick boxes, stone buttons and scroll bars (also the ones made later)
local function SkinWidgets(f, depth, skip)
    SkinTree(f, depth or 4, skip)
    Walk(f, function(c)
        if c.GetObjectType and c:GetObjectType() == "CheckButton" then SkinCheck(c) end
    end, depth or 4, skip)
end

-- One recipe for the simpler windows. o = { panel = {l,t,r,b}, close, title, buttons = {...}, tabs = "Prefix", ntabs, depth, live, dropdowns = {...} }
local function GenericWindow(name, o)
    local f = Get(name)
    if not f then return end
    o = o or {}
    Strip(f, o.keep)
    local p = o.panel or { 0, 0, 0, 0 }
    local panel = Panel(f, p[1], p[2], p[3], p[4])
    SkinClose(o.close and Get(o.close) or f.CloseButton or Get(name .. "CloseButton"), panel)
    if o.title then TitleText(Get(o.title)) end
    for _, n in ipairs(o.buttons or {}) do
        local b = Get(n) or (f[n])
        if b then FlatButton(b) end
    end
    for _, n in ipairs(o.dropdowns or {}) do SkinDropdown(Get(n) or f[n]) end
    if o.tabs then
        HookTabs()
        SkinTabs(o.tabs, o.ntabs or 3, function() return PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(f) end, nil, panel)
    end
    Safe(SkinWidgets, f, o.depth or 4, o.skip)
    if o.live then
        -- windows whose rows are made on demand: look again now and then while shown
        local acc = 0
        f:HookScript("OnUpdate", function(self, dt)
            acc = acc + dt
            if acc < 0.5 then return end
            acc = 0
            Safe(SkinWidgets, self, o.depth or 4, o.skip)
        end)
    end
    return f, panel
end

-- every plain window skinned with GenericWindow (no tabs hanging off it) gets both on Forever
do
    local Base = GenericWindow
    GenericWindow = function(name, o)
        local f, panel = Base(name, o)
        if f and panel and not (o and o.tabs) then
            local pp = o and o.panel or { 0, 0, 0, 0 }
            FitPanelToButtons(f, panel, pp[1], pp[2])
            BrightenOnShow(f)
        end
        return f, panel
    end
end

-- Slider: a thin dark track with a flat gold handle, and flat arrows on its ends
local function FlatSlider(sl)
    if not sl or sl.cysFlat then return end
    sl.cysFlat = true
    local thumb = sl.GetThumbTexture and sl:GetThumbTexture()
    Blank(sl, function(r) return r == thumb end)
    local track = Own(CreateFrame("Frame", nil, sl))
    track:SetPoint("LEFT", sl, "LEFT", 0, 0)
    track:SetPoint("RIGHT", sl, "RIGHT", 0, 0)
    track:SetHeight(6)
    track:SetFrameLevel(max(sl:GetFrameLevel() - 1, 0))
    W.Texture(track, "BACKGROUND", T.field):SetAllPoints()
    track.edges = W.Border(track, 1, T.line, "BORDER")
    if thumb then
        thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
        thumb:SetVertexColor(T.brand[1], T.brand[2], T.brand[3])
        thumb:SetSize(8, 16)
    end
    local parent = sl:GetParent()
    if parent then
        if parent.Back then SkinArrow(parent.Back, "<") end
        if parent.Forward then SkinArrow(parent.Forward, ">") end
    end
end

-- Dropdown buttons with < > steppers beside them (the options window's choice rows)
local function FlatChoice(c)
    if c.cysChoice then return end
    c.cysChoice = true
    if c.DecrementButton then SkinArrow(c.DecrementButton, "<") end
    if c.IncrementButton then SkinArrow(c.IncrementButton, ">") end
    local dd = c.Dropdown
    if dd and not dd.cysFlatDD then
        dd.cysFlatDD = true
        Blank(dd, function(r) return r == dd.Arrow or r == dd.Text end)
        if dd.Arrow then dd.Arrow:SetAlpha(0.9) end
        W.Texture(dd, "BACKGROUND", T.field):SetAllPoints()
        Box(dd, T.border, 0, 0)
    end
end

-- Game options and key bindings (the newer Settings window, or the older Interface Options on older clients)
local function SkinOptions()
    -- other addons put their own option pages inside this window: leave anything with a non-Blizzard name alone
    local function ThirdParty(c)
        local n = c.GetName and c:GetName()
        return n ~= nil and not n:find("^Settings") and not n:find("^Blizzard") and not n:find("^CysUI")
    end
    local f, panel = GenericWindow("SettingsPanel", { depth = 6, live = true, close = "SettingsPanelCloseButton", skip = ThirdParty,
        buttons = { "SettingsPanel.ApplyButton" } })
    if f then
        -- a second stock close button (the red X) can sit under ours: hide it, ours closes the window too
        local second = f.ClosePanelButton or f.CloseX
        if second and second ~= f.CloseButton and not second.cysSkinned and second.SetAlpha then
            second:SetAlpha(0); second:EnableMouse(false)
            if second.Hide then second:Hide(); hooksecurefunc(second, "Show", function(self) self:Hide() end) end
        end
        for _, k in ipairs({ "ApplyButton", "DefaultsButton", "OkayButton", "CancelButton" }) do
            if f[k] and not f[k].cysSkinned then FlatButton(f[k]) end
        end
        -- remove the leftover stock borders and boxes: the category list's side lines, its header bars and the settings list frame
        local function Clear(o, depth)
            if not o or not o.GetChildren then return end
            if o.cysOwn then return end
            Blank(o)
            StripArtChildren(o)
            for _, k in ipairs({ "Background", "Bg", "BG", "Border", "Left", "Right", "Middle", "Highlight" }) do
                local c = o[k]
                if type(c) == "table" and c.SetAlpha and k ~= "Highlight" then c:SetAlpha(0) end
            end
            if depth > 0 then
                for _, c in ipairs(Kids(o)) do
                    if not ThirdParty(c) then Clear(c, depth - 1) end
                end
            end
        end
        local function Tidy()
            local cl = f.CategoryList
            if cl then
                Clear(cl, 4)
                -- header rows ("Gameplay", "Accessibility", "System"): gold text over a thin gold underline
                local sb = cl.ScrollBox
                if sb and sb.ForEachFrame then
                    sb:ForEachFrame(function(row)
                        local bg = row.Background
                        if bg and bg.SetAlpha then bg:SetAlpha(0) end
                        if row.Toggle and row.Toggle.SetAlpha then row.Toggle:SetAlpha(0) end
                        if bg and not row.cysLine then
                            row.cysLine = true
                            local ln = W.Texture(row, "BORDER", T.border)
                            ln:SetHeight(1)
                            ln:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, 2)
                            ln:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 2)
                            ln.cysOwn = true
                        end
                    end)
                end
            end
            Clear(f.Container, 1)
            Clear(f.SettingsList, 1)
            -- Blizzard's red-X close art: find it by its picture name wherever it sits in the window and hide it
            local function KillRedX(o, d)
                if not o or not o.GetRegions then return end
                for _, r in ipairs({ o:GetRegions() }) do
                    if r.GetObjectType and r:GetObjectType() == "Texture" and not r.cysOwn and r.GetAtlas then
                        local ok, at = pcall(r.GetAtlas, r)
                        if ok and type(at) == "string" and (at:find("redx") or at:find("RedX") or at:lower():find("closebutton")) then
                            r:SetAlpha(0)
                        end
                    end
                end
                for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
                    local t = o[g] and o[g](o)
                    if t and t.GetAtlas then
                        local ok, at = pcall(t.GetAtlas, t)
                        if ok and type(at) == "string" and (at:find("redx") or at:lower():find("closebutton")) then t:SetAlpha(0) end
                    end
                end
                if d > 0 then
                    for _, c in ipairs(Kids(o)) do
                        if not ThirdParty(c) and not c.cysOwn then KillRedX(c, d - 1) end
                    end
                end
            end
            KillRedX(f, 3)
            -- the Game / AddOns tabs: label centred in its box, same size as the rest
            for _, k in ipairs({ "GameTab", "AddOnsTab" }) do
                local tab = f[k]
                local fs = tab and (tab.Text or (tab.GetFontString and tab:GetFontString()))
                if fs and fs.ClearAllPoints and not tab.cysTabText then
                    tab.cysTabText = true
                    fs:ClearAllPoints()
                    fs:SetPoint("CENTER", tab, "CENTER", 0, 0)
                    if fs.SetJustifyH then fs:SetJustifyH("CENTER") end
                    local face = fs:GetFont()
                    if face then fs:SetFont(face, 12) end
                end
            end
            -- other addons' pages draw near-black boxes: bring them to the panel colour so they sit in it
            local function Tint(o, d)
                if not o or not o.GetChildren then return end
                if o.GetBackdropColor and not o.cysTinted then
                    local ok, r, g, b, a = pcall(o.GetBackdropColor, o)
                    if ok and r and a and a > 0 and r < 0.12 and g < 0.12 and b < 0.12 then
                        o.cysTinted = true
                        o:SetBackdropColor(T.bg[1], T.bg[2], T.bg[3], a)
                    end
                end
                if d > 0 then for _, c in ipairs(Kids(o)) do Tint(c, d - 1) end end
            end
            Tint(f.Container, 9)
            Walk(f.Container or f, function(c)
                if c.GetObjectType and c:GetObjectType() == "Slider" and not (c.GetName and (c:GetName() or ""):find("ScrollBar")) and not c.ScrollUpButton then
                    FlatSlider(c)
                end
                if c.DecrementButton and c.IncrementButton then FlatChoice(c) end
                if c.Control and c.Control.DecrementButton then FlatChoice(c.Control) end
                -- key binding rows: the "Not Bound" buttons
                for _, k in ipairs({ "Button1", "Button2", "Button3", "Button4" }) do
                    local b = c[k]
                    if type(b) == "table" and b.GetObjectType and not b.cysFlatKey then
                        local okT, typ = pcall(function() return b:GetObjectType() end)
                        if okT and typ == "Button" then b.cysFlatKey = true; FlatButton(b) end
                    end
                end
            end, 9, ThirdParty)
        end
        -- other addons' pages: only the stock-looking widgets get the flat look (tick boxes, sliders, old-style dropdowns, stone buttons)
        local function Uniform(c)
            local okT, typ = pcall(function() return c:GetObjectType() end)
            if not okT then return end
            local n = c.GetName and c:GetName()
            if typ == "CheckButton" then
                SkinCheck(c)
            elseif typ == "Slider" then
                if not (n and n:find("ScrollBar")) and not c.ScrollUpButton then pcall(FlatSlider, c) end
            elseif typ == "Frame" and n and _G[n .. "Button"] and _G[n .. "Middle"] and not c.cysSkinned then
                SkinDropdown(c)
                local ab = _G[n .. "Button"]
                if ab and ab.GetObjectType then pcall(SkinArrow, ab, "v") end
            elseif typ == "Button" and c.Left and c.Middle and c.Right and not c.cysSkinned then
                FlatButton(c)
            end
        end
        local function TidyOthers()
            if f.Container then Walk(f.Container, function(c) pcall(Uniform, c) end, 9, nil) end
        end
        Safe(Tidy)
        Safe(TidyOthers)
        f:HookScript("OnShow", function() Safe(Tidy); Safe(TidyOthers) end)
        local acc, acc2 = 0, 0
        f:HookScript("OnUpdate", function(_, dt)
            acc = acc + dt; acc2 = acc2 + dt
            if acc > 0.7 then acc = 0; Safe(Tidy) end
            if acc2 > 1.5 then acc2 = 0; Safe(TidyOthers) end
        end)
    end
    GenericWindow("InterfaceOptionsFrame", { depth = 5, buttons = { "InterfaceOptionsFrameOkay", "InterfaceOptionsFrameCancel", "InterfaceOptionsFrameDefaults" }, live = true })
    GenericWindow("VideoOptionsFrame", { depth = 5, live = true, buttons = { "VideoOptionsFrameOkay", "VideoOptionsFrameCancel", "VideoOptionsFrameDefaults", "VideoOptionsFrameApply" } })
    GenericWindow("KeyBindingFrame", { depth = 5, live = true })
end

local function SkinChatConfig()
    GenericWindow("ChatConfigFrame", { depth = 6, live = true, buttons = { "ChatConfigFrameOkayButton", "ChatConfigFrameDefaultButton", "ChatConfigFrameRedockButton" } })
    for _, n in ipairs({ "ChatConfigCategoryFrame", "ChatConfigBackgroundFrame", "ChatConfigChatSettingsLeft", "ChatConfigChannelSettingsLeft",
        "ChatConfigOtherSettingsCombat", "ChatConfigOtherSettingsPVP", "ChatConfigOtherSettingsSystem", "ChatConfigOtherSettingsCreature" }) do
        local x = Get(n)
        if x then Blank(x); StripArtChildren(x) end
    end
end

-- Small pop-ups: stack split, ready check, color picker, and the breath / fatigue bars
local function SkinSmallWindows()
    Safe(GenericWindow, "StackSplitFrame", { buttons = { "StackSplitOkayButton", "StackSplitCancelButton" } })
    Safe(GenericWindow, "ReadyCheckListenerFrame", { buttons = { "ReadyCheckFrameYesButton", "ReadyCheckFrameNoButton" } })
    Safe(GenericWindow, "PVPReadyDialog", { buttons = { "PVPReadyDialogEnterBattleButton", "PVPReadyDialogHideButton", "PVPReadyDialogLeaveQueueButton" } })
    Safe(GenericWindow, "ColorPickerFrame", { buttons = { "ColorPickerOkayButton", "ColorPickerCancelButton" } })
    for i = 1, 3 do
        local bar = Get("MirrorTimer" .. i)
        if bar and not bar.cysMirror then
            bar.cysMirror = true
            Blank(bar)
            local sb = Get("MirrorTimer" .. i .. "StatusBar") or bar.StatusBar
            if sb and sb.SetStatusBarTexture then
                sb:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                Box(sb, T.line, 0, 0)
            end
            local txt = Get("MirrorTimer" .. i .. "Text") or bar.Text
            if txt and txt.ClearAllPoints then
                txt:ClearAllPoints()
                txt:SetPoint("CENTER", sb or bar, "CENTER", 0, -2)
            end
            local border = Get("MirrorTimer" .. i .. "Border")
            if border and border.SetAlpha then border:SetAlpha(0) end
        end
    end
end

-- Pet stable, tabard designer, guild and arena charters
local function SkinExtras()
    Safe(GenericWindow, "PetStableFrame", { panel = { 11, -12, -32, 76 } })
    Safe(GenericWindow, "TabardFrame", { panel = { 11, -12, -32, 76 }, buttons = { "TabardFrameCancelButton", "TabardFrameAcceptButton" } })
    Safe(GenericWindow, "GuildRegistrarFrame", { panel = { 11, -12, -32, 76 }, buttons = { "GuildRegistrarFramePurchaseButton", "GuildRegistrarFrameCancelButton", "GuildRegistrarFrameGoodbyeButton" } })
    Safe(GenericWindow, "PetitionFrame", { panel = { 11, -12, -32, 76 }, buttons = { "PetitionFrameSignButton", "PetitionFrameRequestButton", "PetitionFrameRenameButton", "PetitionFrameCancelButton" } })
end

local function SkinTimeManager()
    Safe(GenericWindow, "TimeManagerFrame", { panel = { 0, 0, 0, 0 } })
    local s = Get("StopwatchFrame")
    if s then
        Safe(GenericWindow, "StopwatchFrame", { panel = { 0, -17, 0, 2 }, close = "StopwatchCloseButton" })
        local tab = Get("StopwatchTabFrame")
        if tab then Blank(tab) end
    end
end

local function SkinAddonList()
    GenericWindow("AddonList", { panel = { 0, 0, 0, 0 }, depth = 5, live = true, buttons = { "EnableAllButton", "DisableAllButton", "OkayButton", "CancelButton" } })
end

-- The combat log's "My actions / What happened to me?" bar above the Log chat tab (Blizzard_CombatLog)
local function SkinCombatLogBar()
    for _, name in ipairs({ "CombatLogQuickButtonFrame_Custom", "CombatLogQuickButtonFrame" }) do
        local f = Get(name)
        if f and not f.cysLogSkinned then
            f.cysLogSkinned = true
            Blank(f)
            for _, key in ipairs({ "Background", "Bg", "BG", "Texture" }) do
                local c = f[key]
                if type(c) == "table" and c.SetAlpha then c:SetAlpha(0) end
            end
            local panel = Panel(f, 0, 0, 0, 0)
            panel:SetFrameLevel(max(f:GetFrameLevel() - 1, 0))
            -- its buttons: plain text in the Cys colours
            for _, c in ipairs(Kids(f)) do
                if c.GetObjectType and c:GetObjectType() == "Button" then
                    local fs = c.GetFontString and c:GetFontString()
                    if fs then fs:SetTextColor(T.text[1], T.text[2], T.text[3]) end
                end
            end
        end
    end
end

-- Looking For Group (Blizzard_GroupFinder_VanillaStyle): the eye window with Create Listing / Group Browser tabs
-- WoW Forever's Looking For Group window, in the look of the character sheet: near-black with a thin dark edge, the
-- three side tabs (and Mastercraft's, when that addon is on) as words under the window, flat boxes instead of the stone
-- and the painted role row. The window is one frame with three pages (listing, browser, who list), and each page
-- brings its own complete stone frame. Everything is only faded, sized and placed; the clicks stay Blizzard's.
SHEET.lfg = { card = { 0.060, 0.066, 0.078, 1 } }

-- a quiet flat box whose edge lights up under the mouse; `inset` = how far in from the button's edge
function SHEET.QuietBox(b, inset, fill)
    if not b or b.cysQuiet then return b and b.cysQuiet end
    local box = Box(b, SHEET.line, inset or 0, inset or 0)
    if fill then W.Texture(box, "BACKGROUND", fill, 1):SetAllPoints() end
    b.cysQuiet = box
    b:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow) end)
    b:HookScript("OnLeave", function() W.SetBorder(box.edges, SHEET.line) end)
    return box
end

-- small square button with a picture on it (refresh, search, invite): the stone goes, the picture stays
function SHEET.IconButton(b)
    if not b or b.cysSkinned then return end
    b.cysSkinned = true
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        local t = b[g] and b[g](b)
        if t then t:SetAlpha(0) end
    end
    SHEET.QuietBox(b, 4)
end

-- a big category button: the painted cover and picture go, the name stays
function SHEET.LFGCategory(b)
    if not b or b.cysCard then return end
    b.cysCard = true
    for _, k in ipairs({ "Cover", "Icon", "HighlightTexture", "fade" }) do
        if type(b[k]) == "table" and b[k].SetAlpha then b[k]:SetAlpha(0) end
    end
    for _, g in ipairs({ "GetPushedTexture", "GetHighlightTexture" }) do
        local t = b[g] and b[g](b)
        if t then t:SetAlpha(0) end
    end
    SHEET.QuietBox(b, 1, SHEET.lfg.card).ignoreInLayout = true -- the button sizes itself by what is in it
end

-- one row of the browser or the who list (rows are recycled, so each is dressed once)
function SHEET.LFGRow(row)
    if not row or row.cysRowDone then return end
    row.cysRowDone = true
    for _, k in ipairs({ "ResultBG", "Background" }) do if row[k] then row[k]:SetAlpha(0) end end
    local band = Own(W.Texture(row, "BACKGROUND", SHEET.lfg.card))
    band:SetPoint("TOPLEFT", 3, -2)
    band:SetPoint("BOTTOMRIGHT", -3, 0)
    if row.Selected then row.Selected:SetColorTexture(T.glow[1], T.glow[2], T.glow[3], 0.14) end
    local hl = type(row.Highlight) == "table" and row.Highlight or (row.GetHighlightTexture and row:GetHighlightTexture())
    if hl then hl:SetColorTexture(1, 1, 1, 0.05) end
    SHEET.IconButton(row.InviteButton)
end

function SHEET.LFGRows(box, fn)
    if box and ScrollUtil and ScrollUtil.AddAcquiredFrameCallback then
        pcall(ScrollUtil.AddAcquiredFrameCallback, box, function(_, row) Safe(fn, row) end, nil, true)
    end
end

-- the words under the window. Mastercraft makes its tab a moment after the window
function SHEET.LFGTabs(f)
    local tabs = { f.ListingTab, f.BrowsingTab, f.WhoListingTab }
    local mc = Get("MastercraftLFGSideTab")
    if mc then tabs[#tabs + 1] = mc end
    for _, t in ipairs(tabs) do SHEET.TabLook(t, t == mc and "Crafters" or nil) end
    local room = f:GetWidth()
    if CysUICompat.Secret(room) or not room or room < 100 then room = 458 end
    SHEET.PlaceTabs(f, room, tabs)
end

-- one page's own stone frame; `y` = where its head ends (a thin line goes there)
function SHEET.LFGPage(page, y)
    if not page or page.cysPage then return end
    page.cysPage = true
    Strip(page)
    if page.Inset then page.Inset:SetAlpha(0) end
    local tc = page.TitleContainer
    if tc then
        Blank(tc)
        TitleText(tc.TitleText)
        tc:SetPoint("TOPLEFT", page, "TOPLEFT", 24, -1) -- no portrait: the title sits in the true middle
    end
    local line = Own(W.Texture(page, "BORDER", SHEET.line))
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 12, y)
    line:SetPoint("TOPRIGHT", -12, y)
    for _, key in ipairs({ "BackButton", "PostButton", "SendMessageButton", "GroupInviteButton" }) do
        if page[key] then Safe(FlatButton, page[key], SHEET.line) end
    end
    Safe(SHEET.ScrollBar, page.ScrollBar)
end

function SHEET.LFGListing(page)
    SHEET.LFGPage(page, -120)
    if page.RolesSection then Blank(page.RolesSection) end
    if page.DividerFrame then page.DividerFrame:SetAlpha(0) end
    -- role icons: the colored smoke behind them goes, the tick boxes go flat
    for _, set in ipairs({ page.SoloRoleButtons or false, page.GroupRoleButtons or false }) do
        for _, k in ipairs(set and { "Tank", "Healer", "DPS", "RoleIcon" } or {}) do
            local b = set[k]
            if b then
                if b.Background then b.Background:SetAlpha(0) end
                if b.CheckButton then SkinCheck(b.CheckButton) end
            end
        end
    end
    local np = page.NewPlayerFriendlyButton
    if np and np.CheckButton then SkinCheck(np.CheckButton) end
    local gr = page.GroupRoleButtons
    if gr then
        Safe(FlatButton, gr.RolePollButton, SHEET.line)
        Safe(SkinDropdown, gr.RoleDropdown, SHEET.line)
    end

    local av = page.ActivityView
    if av then
        Blank(av) -- the painted lines across the list
        Safe(SHEET.ScrollBar, av.ScrollBar)
        Safe(SkinDropdown, av.PlayStyleDropdown, SHEET.line)
        Safe(SkinDropdown, av.VoiceChatDropdown, SHEET.line)
        if av.LevelRangesCheckbox then Safe(SkinCheck, av.LevelRangesCheckbox.Checkbox) end
        SHEET.LFGRows(av.ScrollBox, function(row) if row.CheckButton then SkinCheck(row.CheckButton) end end)
        local comment = av.Comment
        if comment and not comment.cysBoxed then
            comment.cysBoxed = true
            Blank(comment)
            for k, v in pairs(comment) do
                if type(k) == "string" and type(v) == "table" and v.SetAlpha and (k:find("Border") or k:find("Tex$")) then v:SetAlpha(0) end
            end
            Box(comment, SHEET.line, -4, -4)
        end
    end

    local cv = page.CategoryView
    local function Categories()
        for _, b in ipairs(cv and cv.CategoryButtons or {}) do SHEET.LFGCategory(b) end
        SHEET.LFGCategory(Get("MastercraftLFGBanner"))
    end
    page.cysCategories = Categories
    Categories()
    if LFGListingCategorySelection_UpdateCategoryButtons then -- it makes more buttons when it needs them
        hooksecurefunc("LFGListingCategorySelection_UpdateCategoryButtons", function() Safe(Categories) end)
    end
end

function SHEET.LFGBrowser(page)
    SHEET.LFGPage(page, -80)
    Safe(SkinDropdown, page.CategoryDropdown, SHEET.line)
    Safe(SkinDropdown, page.ActivityDropdown, SHEET.line)
    Safe(SHEET.IconButton, page.RefreshButton)
    SHEET.LFGRows(page.ScrollBox, SHEET.LFGRow)
end

function SHEET.LFGWho(page)
    SHEET.LFGPage(page, -80)
    local eb = page.EditBox
    if eb and not eb.cysQuiet then
        for _, k in ipairs({ "Left", "Middle", "Right" }) do if eb[k] then eb[k]:SetAlpha(0) end end
        local box = SHEET.QuietBox(eb, 0)
        box:SetPoint("TOPLEFT", -5, -4) -- the game makes this field taller than it looks
        box:SetPoint("BOTTOMRIGHT", -8, 4)
    end
    Safe(SHEET.IconButton, page.WhoSearch)
    Safe(SkinDropdown, page.FilterDropdown, SHEET.line)
    SHEET.LFGRows(page.ScrollBox, SHEET.LFGRow)
end

function SHEET.LFG(f)
    if f.cysForeverSkin then return end
    f.cysForeverSkin = true
    local panel = SHEET.Panel(f)
    Blank(f)
    SkinClose(Get("LFGParentFrameCloseButton"), panel)
    -- the eye says that you are listed, so it stays: small, in the corner of the title
    local eye = Get("LFGParentFramePortrait")
    if eye then
        eye:SetScale(0.40)
        eye:ClearAllPoints()
        eye:SetPoint("CENTER", f, "TOPLEFT", 16 / 0.40, -14 / 0.40)
    end
    for name, fn in pairs({ LFGListingFrame = SHEET.LFGListing, LFGBrowseFrame = SHEET.LFGBrowser, LFGWhoListFrame = SHEET.LFGWho }) do
        if Get(name) then Safe(fn, Get(name)) end
    end
    local function Late()
        Safe(SHEET.LFGTabs, f)
        local lf = Get("LFGListingFrame")
        if lf and lf.cysCategories then Safe(lf.cysCategories) end
    end
    Late()
    f:HookScript("OnShow", function() C_Timer.After(0, Late) end) -- after Mastercraft has shown or hidden its tab
end

--------------------------------------------------------------------------------
-- Legacy window (WoW Forever: Progress Track, Challenges, Legacy Tree): the look of the character sheet.
-- The big icons on the side become words under the window. The Notebook adds a Highlights tab of its own
-- (CysNotebookPage.lua). Only alpha, size, place and hooks: nothing of Blizzard's is replaced or written to.
--------------------------------------------------------------------------------
function SHEET.FlatBar(bar, back)
    if not bar or bar.cysFlat then return end
    bar.cysFlat = true
    if back then back:SetAlpha(0) end
    if bar.ProgressBarFrame then bar.ProgressBarFrame:SetAlpha(0) end
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(T.brand[1], T.brand[2], T.brand[3])
    W.OnBorderStyle(function() bar:SetStatusBarColor(T.brand[1], T.brand[2], T.brand[3]) end)
    Box(bar, SHEET.line, -1, -1)
end

-- a reward card on the Progress Track; its number sits on the top edge
function SHEET.LegacyCard(card)
    if not card.cysCard then
        card.cysCard = Box(card, SHEET.line, 8, 6)
        W.Texture(card.cysCard, "BACKGROUND", SHEET.lfg.card, 1):SetAllPoints()
        for i, c in ipairs({ SHEET.line, SHEET.ink }) do
            local plate = Own(W.Texture(card, "BACKGROUND", c, i))
            plate:SetSize(40 - i * 2, 24 - i * 2)
            plate:SetPoint("CENTER", card.Level, "CENTER", 0, 0)
        end
        if card.Icon then card.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end
    for _, k in ipairs({ "RewardCardBG", "Highlight", "LevelSquare", "IconBorder" }) do
        if card[k] then card[k]:SetAlpha(0) end
    end
    local got = card.EarnedCheckmark and card.EarnedCheckmark:IsShown()
    W.SetBorder(card.cysCard.edges, got and T.tint or SHEET.line)
end

-- a category on the left of Challenges: headers are a quiet band, the picked one gets a light edge
function SHEET.LegacyCategory(row)
    if row.cysRowDone then return end
    row.cysRowDone = true
    for _, g in ipairs({ "GetNormalTexture", "GetHighlightTexture", "GetPushedTexture" }) do
        local t = row[g] and row[g](row)
        if t then t:SetAlpha(0) end
    end
    local band = Own(W.Texture(row, "BACKGROUND", SHEET.lfg.card))
    band:SetPoint("TOPLEFT", 0, -1); band:SetPoint("BOTTOMRIGHT", 0, 1)
    local edge = Own(W.Texture(row, "ARTWORK", T.glow))
    edge:SetPoint("TOPLEFT", band); edge:SetPoint("BOTTOMLEFT", band); edge:SetWidth(2)
    local hl = Own(row:CreateTexture(nil, "HIGHLIGHT"))
    hl:SetAllPoints(band)
    hl:SetColorTexture(1, 1, 1, 0.05)
    if row.CollapseButton and row.CollapseButton.Icon then row.CollapseButton.Icon:SetDesaturated(true) end
    local function Paint()
        local c = row.selected and SHEET.tabOn or SHEET.lfg.card
        band:SetColorTexture(c[1], c[2], c[3], 1)
        band:SetShown((row.collapsable or row.selected) and true or false)
        edge:SetShown(row.selected and true or false)
    end
    if row.SetSelected then hooksecurefunc(row, "SetSelected", Paint) end
    Paint()
end

function SHEET.LegacyChallenge(row)
    if row.cysRowDone then return end
    row.cysRowDone = true
    for _, k in ipairs({ "Background", "BackgroundTop", "BackgroundMiddle", "BackgroundBottom", "SelectedOverlay", "TitleBar" }) do
        if row[k] then row[k]:SetAlpha(0) end
    end
    if row.Icon and row.Icon.frame then row.Icon.frame:SetAlpha(0) end
    if row.Shield and row.Shield.CheckBackground then row.Shield.CheckBackground:SetAlpha(0) end
    if row.PlusMinus then row.PlusMinus:SetDesaturated(true) end
    local fill = Own(W.Texture(row, "BACKGROUND", SHEET.lfg.card, -2))
    fill:SetPoint("TOPLEFT", 2, -2); fill:SetPoint("BOTTOMRIGHT", -2, 2)
    local edges = W.Border(row, 1, SHEET.line, "BORDER")
    for _, e in ipairs(edges) do Own(e) end
    row:HookScript("OnEnter", function() W.SetBorder(edges, T.glow) end)
    row:HookScript("OnLeave", function() W.SetBorder(edges, SHEET.line) end)
    if row.Tracked then Safe(SkinCheck, row.Tracked) end
end

function SHEET.LegacyCriteria(box)
    for _, c in ipairs(Kids(box)) do
        if c.ProgressBar and not c.cysRowDone then
            c.cysRowDone = true
            if c.Background then c.Background:SetAlpha(0) end
            Safe(SHEET.FlatBar, c.ProgressBar, c.ProgressBarBackground)
        end
    end
end

-- the words under the window, with the Notebook's own tab at the end when it is there
SHEET.legacyNames = { "Progress", "Challenges", "Legacy Tree" }
function Skins.LegacyTabs()
    local f = Get("LegacySystemFrame")
    if not (f and f.cysForeverSkin and f.Tabs) then return end
    local tabs = {}
    for i, t in ipairs(f.Tabs) do tabs[i] = t; SHEET.TabLook(t, SHEET.legacyNames[i]) end
    local mine = CUI.Notebook and CUI.Notebook.legacyTab
    if mine then tabs[#tabs + 1] = mine; SHEET.TabLook(mine, "Highlights") end
    SHEET.PlaceTabs(f, 920, tabs)
end

function SHEET.Legacy()
    local f = Get("LegacySystemFrame")
    if not f or f.cysForeverSkin then return end
    f.cysForeverSkin = true
    local panel = SHEET.Panel(f)
    Strip(f)
    Safe(SkinClose, f.CloseButton or Get("LegacySystemFrameCloseButton"), panel)
    if f.TitleContainer then Blank(f.TitleContainer); TitleText(f.TitleContainer.TitleText) end
    local function Line(page, x)
        if page.VerticalDivider then page.VerticalDivider:SetAlpha(0) end
        local l = Own(W.Texture(page, "BORDER", SHEET.line))
        l:SetWidth(1)
        l:SetPoint("TOPLEFT", x, -76); l:SetPoint("BOTTOMLEFT", x, 10)
    end

    local track = f.RewardTrackPage
    if track then
        Safe(function()
            track.Background:SetAlpha(0)
            SHEET.FlatBar(track.LegacyRewardProgressBar, track.ProgressBarBackground)
            local row = track.LegacyRewardProgressFrame
            local function Cards()
                for _, card in ipairs(row and row.GetElements and row:GetElements() or {}) do SHEET.LegacyCard(card) end
            end
            if track.OnTrackUpdate then hooksecurefunc(track, "OnTrackUpdate", function() Safe(Cards) end) end
            Cards()
        end)
    end

    local ch = f.ChallengesPage
    if ch then
        Safe(function()
            ch.Background:SetAlpha(0)
            Line(ch, 334)
            local sum, list, pane = ch.LegacyChallengePointSummary, ch.CategoryList, ch.DetailPane
            if sum then SHEET.FlatBar(sum.PointsBar, sum.ProgressBarBackground) end
            SHEET.SearchRow(list.SearchBox)
            SkinDropdown(list.FilterDropdown, SHEET.line)
            SHEET.ScrollBar(list.ScrollBar)
            SHEET.ScrollBar(pane.ScrollBar)
            SHEET.LFGRows(list.ScrollBox, SHEET.LegacyCategory)
            SHEET.LFGRows(pane.ScrollBox, SHEET.LegacyChallenge)
        end)
        local crit = Get("LegacyChallengeObjectives")
        if crit and crit.Display then hooksecurefunc(crit, "Display", function(s) Safe(SHEET.LegacyCriteria, s) end) end
    end

    local tree = f.TreePage
    if tree then
        Safe(function()
            tree.Background:SetAlpha(0)
            Line(tree, 134)
            local sum, traits = tree.LegacyTreePointSummary, tree.LegacyTreeTraitPanel
            if sum and sum.Border then sum.Border:SetAlpha(0) end
            for _, b in ipairs(tree.LegacyTreeSelectionPanel and tree.LegacyTreeSelectionPanel.treeButtons or {}) do
                if b.Background then b.Background:SetAlpha(0) end
            end
            if traits then
                SHEET.SearchRow(traits.SearchBox)
                FlatButton(traits.ApplyButton, SHEET.line)
            end
        end)
    end

    Safe(Skins.LegacyTabs)
    W.OnBorderStyle(function() for _, t in ipairs(f.Tabs or {}) do if t.cysLabel then SHEET.PaintTab(t) end end end)
end

--------------------------------------------------------------------------------
-- Talent window (WoW Forever): the look of the character sheet, and a size of its own.
--
-- Talents and spellbook share one window (PlayerSpellsFrame): its stone frame is faded for both, only the talents get
-- a size of their own. Nothing of Blizzard's is written to or replaced,
-- so learning talents and opening the window in a fight stay as they are.
--------------------------------------------------------------------------------
SHEET.tal = { base = 1 }

-- how big the window should be right now; `base` = the scale the game itself wants (it shrinks it on small screens)
function SHEET.TalentScale()
    local host = Get("PlayerSpellsFrame")
    local tal = host and host.TalentsFrame
    if not tal then return end
    if host:IsProtected() and InCombatLockdown() then return end
    local S = SHEET.tal
    local want = 1
    if tal:IsShown() then
        want = (tonumber(CysUIDB.talentScale) or 75) / 100
        local planner = Get("CysTalentPlanFrame")
        if planner and planner:IsShown() then want = max(want, 0.9) end -- a lot of small text in there
    end
    want = min(S.base, want)
    local now = host:GetScale()
    if math.abs(now - want) < 0.001 then return end
    S.busy = true
    host:SetScale(want)
    -- its place is counted in its own scale: keep it where it was
    local p, rel, rp, x, y = host:GetPoint(1)
    if p and host:GetNumPoints() == 1 then host:SetPoint(p, rel, rp, (x or 0) * now / want, (y or 0) * now / want) end
    S.busy = false
end

-- Primary / Secondary, over the trees
function SHEET.TopTab(t)
    if not t or t.cysTop then return end
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
        "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
        if t[k] then t[k]:SetAlpha(0) end
    end
    local box = Own(CreateFrame("Frame", nil, t))
    t.cysTop = box
    box:SetPoint("TOPLEFT", 0, -5)
    box:SetPoint("BOTTOMRIGHT", 0, 1)
    box:SetFrameLevel(max(t:GetFrameLevel() - 1, 0))
    local fill = W.Texture(box, "BACKGROUND", SHEET.tab)
    fill:SetAllPoints()
    W.Border(box, 1, SHEET.line, "BORDER")
    local line = W.Texture(box, "OVERLAY", T.glow)
    line:SetHeight(2)
    line:SetPoint("BOTTOMLEFT", 1, 1)
    line:SetPoint("BOTTOMRIGHT", -1, 1)
    local function Paint()
        local c = t.isSelected and SHEET.tabOn or SHEET.tab
        fill:SetColorTexture(c[1], c[2], c[3], c[4])
        line:SetShown(t.isSelected and true or false)
    end
    if t.SetTabSelected then hooksecurefunc(t, "SetTabSelected", Paint) end
    Paint()
end

-- the name, picture and point count over each tree
function SHEET.TreeHeaders(tal)
    for _, h in ipairs(tal.treeHeaders or {}) do
        if not h.cysHead then
            h.cysHead = true
            for _, k in ipairs({ "MainRing", "TextBackground", "Divider" }) do if h[k] then h[k]:SetAlpha(0) end end
            local plate = Own(h:CreateTexture(nil, "ARTWORK"))
            plate:SetColorTexture(SHEET.ink[1], SHEET.ink[2], SHEET.ink[3], 0.92)
            plate:SetSize(24, 16)
            plate:SetPoint("CENTER", h.Text, "CENTER", 0, 0)
            local line = Own(h:CreateTexture(nil, "ARTWORK"))
            line:SetColorTexture(T.brand[1], T.brand[2], T.brand[3], 0.55)
            line:SetSize(320, 1)
            line:SetPoint("BOTTOM", h, "BOTTOM", 60, -18)
        end
    end
end

--------------------------------------------------------------------------------
-- Spellbook (WoW Forever): the other half of the talent window. The parchment goes, spells sit on the dark sheet as
-- square icons with a thin edge. A spell your trainer has ready for you gets a gold edge.
--------------------------------------------------------------------------------
local function PaintSpell(it)
    local b, box = it.Button, it.cysBox
    if not (b and box) then return end
    -- the game puts its own art back on these two every time a spell changes
    if b.IconHighlight then b.IconHighlight:SetColorTexture(1, 1, 1, 1) end
    W.SetBorder(box.edges, it.isTrainable and T.brand or SHEET.line)
    local need = it.RequiredLevel
    local c = it.isTrainable and T.accent or SHEET.grey
    if need then need:SetTextColor(c[1], c[2], c[3]) end
end

function SHEET.SpellItem(it)
    if not it or it.cysBook then return end
    it.cysBook = true
    if it.Text and it.Border and not it.Button then -- a heading
        it.Text:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
        it.Border:SetAlpha(0)
        if it.Backplate then it.Backplate:SetAlpha(0) end
        local line = Own(it:CreateTexture(nil, "ARTWORK"))
        line:SetColorTexture(SHEET.line[1], SHEET.line[2], SHEET.line[3], 1)
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", -8, 6)
        line:SetPoint("BOTTOMRIGHT", -60, 6)
        return
    end
    local b = it.Button
    if not (b and b.Icon) then return end
    for _, k in ipairs({ "Border", "BorderShadow", "BorderSheen", "TrainableShadow", "TrainableBackplate", "FxModelScene" }) do
        if b[k] and b[k].SetAlpha then b[k]:SetAlpha(0) end
    end
    if b.IconMask and b.Icon.RemoveMaskTexture then b.Icon:RemoveMaskTexture(b.IconMask) end
    b.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if b.IconHighlight then
        b.IconHighlight:ClearAllPoints()
        b.IconHighlight:SetAllPoints(b.Icon)
    end
    local box = Own(CreateFrame("Frame", nil, b))
    box:SetPoint("TOPLEFT", b.Icon, "TOPLEFT", -1, 1)
    box:SetPoint("BOTTOMRIGHT", b.Icon, "BOTTOMRIGHT", 1, -1)
    box:SetFrameLevel(b:GetFrameLevel())
    box.edges = W.Border(box, 1, SHEET.line, "BORDER")
    it.cysBox = box
    if it.Backplate then -- the game brightens this one under the mouse
        it.Backplate:ClearAllPoints()
        it.Backplate:SetPoint("TOPLEFT", -6, -5)
        it.Backplate:SetPoint("BOTTOMRIGHT", -8, 5)
        it.Backplate:SetColorTexture(T.glow[1], T.glow[2], T.glow[3], 0.12)
    end
    if it.Name then it.Name:SetTextColor(SHEET.white[1], SHEET.white[2], SHEET.white[3]) end
    if it.SubName then it.SubName:SetTextColor(SHEET.grey[1], SHEET.grey[2], SHEET.grey[3]) end
    if it.UpdateVisuals then hooksecurefunc(it, "UpdateVisuals", function(s) Safe(PaintSpell, s) end) end
    PaintSpell(it)
end

-- the row of pictures on top: one per spell school, the pet and so on
function SHEET.BookTab(t)
    if not t or t.cysTop or not t.Icon then return end
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive", "LeftHighlight",
        "MiddleHighlight", "RightHighlight", "SquareBackground", "SquareBackgroundActive", "SquareBackgroundActiveGlow" }) do
        if t[k] then t[k]:SetAlpha(0) end
    end
    if t.IconMask and t.Icon.RemoveMaskTexture then t.Icon:RemoveMaskTexture(t.IconMask) end
    t.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local box = Own(CreateFrame("Frame", nil, t))
    t.cysTop = box
    box:SetPoint("TOPLEFT", t.Icon, "TOPLEFT", -1, 1)
    box:SetPoint("BOTTOMRIGHT", t.Icon, "BOTTOMRIGHT", 1, -1)
    box.edges = W.Border(box, 1, SHEET.line, "BORDER")
    local line = W.Texture(box, "OVERLAY", T.glow)
    line:SetHeight(2)
    line:SetPoint("BOTTOMLEFT", 1, 1)
    line:SetPoint("BOTTOMRIGHT", -1, 1)
    local function Paint(over)
        local on = t.isSelected and true or false
        t.Icon:SetAlpha((on or over) and 1 or 0.55)
        line:SetShown(on)
        W.SetBorder(box.edges, on and T.glow or SHEET.line)
    end
    if t.SetTabSelected then hooksecurefunc(t, "SetTabSelected", function() Paint() end) end
    t:HookScript("OnEnter", function() Paint(true) end)
    t:HookScript("OnLeave", function() Paint() end)
    Paint()
end

function SHEET.PageButton(b, kind)
    if not b or b.cysSkinned then return end
    SHEET.IconButton(b)
    local g = W.Glyph(b, kind, 9, T.text, 2)
    g:SetPoint("CENTER")
    local function Paint() g:SetAlpha(b:IsEnabled() and 1 or 0.3) end
    b:HookScript("OnEnable", Paint)
    b:HookScript("OnDisable", Paint)
    Paint()
end

-- the search field and the small arrow beside it, the same on both pages
function SHEET.SearchRow(eb, opts)
    if eb then
        for _, k in ipairs({ "Left", "Middle", "Right" }) do if eb[k] then eb[k]:SetAlpha(0) end end
        local ok, box = pcall(SHEET.QuietBox, eb, 0)
        if ok and box then box:SetPoint("TOPLEFT", -5, 0) end
    end
    if opts and opts.GetRegions then
        for _, r in ipairs({ opts:GetRegions() }) do if r.SetDesaturated then r:SetDesaturated(true) end end
    end
end

function SHEET.Spellbook(host)
    local book = host.SpellBookFrame
    if not book or book.cysForeverSkin then return end
    book.cysForeverSkin = true
    for _, k in ipairs({ "TopBar", "BookBGHalved", "BookBGLeft", "BookBGRight", "BookCornerFlipbook", "Bookmark" }) do
        if book[k] then book[k]:SetAlpha(0) end
    end
    local edge = Own(CreateFrame("Frame", nil, book))
    edge:SetPoint("TOPLEFT", 8, -64)
    edge:SetPoint("BOTTOMRIGHT", -8, 8)
    edge:SetFrameLevel(book:GetFrameLevel())
    W.Border(edge, 1, SHEET.line, "BORDER")
    local fold = W.Texture(edge, "BORDER", SHEET.line) -- between the two pages of the wide book
    fold:SetWidth(1)
    fold:SetPoint("TOP", 0, -1)
    fold:SetPoint("BOTTOM", 0, 1)
    local function Fold() fold:SetShown(not book.isMinimized) end
    if book.SetMinimized then hooksecurefunc(book, "SetMinimized", Fold) end
    Fold()

    local tabs = book.CategoryTabSystem
    local function Tabs() for _, t in ipairs(tabs and tabs.tabs or {}) do Safe(SHEET.BookTab, t) end end
    if tabs and tabs.AddTab then hooksecurefunc(tabs, "AddTab", Tabs) end
    Tabs()
    Safe(SHEET.SearchRow, book.SearchBox, book.SettingsDropdown)

    local pages = book.PagedSpellsFrame
    if not pages then return end
    local function Items()
        if not pages.EnumerateFrames then return end
        for a, b in pages:EnumerateFrames() do Safe(SHEET.SpellItem, type(b) == "table" and b or a) end
    end
    if pages.DisplayViewsForCurrentPage then hooksecurefunc(pages, "DisplayViewsForCurrentPage", function() Safe(Items) end) end
    Safe(Items)
    local pc = pages.PagingControls
    if pc then
        if pc.PageText then pc.PageText:SetTextColor(SHEET.grey[1], SHEET.grey[2], SHEET.grey[3]) end
        Safe(SHEET.PageButton, pc.PrevPageButton, "left")
        Safe(SHEET.PageButton, pc.NextPageButton, "right")
    end
end

function SHEET.Talents()
    local host = Get("PlayerSpellsFrame")
    local tal = host and host.TalentsFrame
    if not tal or tal.cysForeverSkin then return end
    tal.cysForeverSkin = true

    -- the shared window
    SHEET.Panel(host)
    local close = host.CloseButton
    local x = close and W.CloseGlyph(close, T.text, nil, true)
    if x then
        x.cysOwn = true
        close:HookScript("OnEnter", function() x:SetTextColor(1, 0.3, 0.3) end)
        close:HookScript("OnLeave", function() x:SetTextColor(T.text[1], T.text[2], T.text[3]) end)
    end
    for _, k in ipairs({ "NineSlice", "PortraitContainer", "Bg", "TopTileStreaks" }) do
        if host[k] and host[k].SetAlpha then host[k]:SetAlpha(0) end
    end
    if x then
        for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
            local t = close[g] and close[g](close)
            if t then t:SetAlpha(0) end
        end
    end
    local mm = host.MaximizeMinimizeButton
    if mm then
        Safe(SkinArrow, mm.MaximizeButton, "+")
        Safe(SkinArrow, mm.MinimizeButton, "-")
    end
    Safe(SHEET.Spellbook, host)

    -- the talents page
    for _, k in ipairs({ "Background", "BackgroundBorder", "DividerHorizontalLeft", "DividerHorizontalRight",
        "DividerVerticalLeft", "DividerVerticalRight" }) do
        if tal[k] then tal[k]:SetAlpha(0) end
    end
    local art = tal.ClassBackground
    if art then
        art:SetAlpha(0.5) -- the painting stays, quieter, so the talents stand out
        local edge = Own(CreateFrame("Frame", nil, tal))
        edge:SetPoint("TOPLEFT", art, "TOPLEFT", 6, 0)
        edge:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", -6, 0)
        edge:SetFrameLevel(tal:GetFrameLevel())
        W.Border(edge, 1, SHEET.line, "BORDER")
        for i = 1, 2 do -- between the trees
            local line = W.Texture(edge, "BORDER", SHEET.line)
            line:SetWidth(1)
            line:SetPoint("TOP", edge, "TOPLEFT", 403 * i - 9, -46)
            line:SetPoint("BOTTOM", edge, "BOTTOMLEFT", 403 * i - 9, 1)
        end
    end
    for _, t in ipairs(tal.TabSystem and tal.TabSystem.tabs or {}) do Safe(SHEET.TopTab, t) end
    local money = tal.ClassCurrencyDisplay
    if money then
        if money.Border then money.Border:SetAlpha(0) end
        if money.CurrentAmountContainer then Safe(Box, money.CurrentAmountContainer, SHEET.line, 0, 0) end
    end
    Safe(SHEET.SearchRow, tal.SearchBox, tal.SearchOptionsDropdown)
    Safe(FlatButton, tal.ApplyButton, SHEET.line)
    Safe(FlatButton, tal.InspectCopyButton, SHEET.line)
    Safe(FlatButton, tal.ActiveSpec and tal.ActiveSpec.ActivateButton, SHEET.line)
    if tal.RefreshTreeHeaders then hooksecurefunc(tal, "RefreshTreeHeaders", function() Safe(SHEET.TreeHeaders, tal) end) end
    Safe(SHEET.TreeHeaders, tal)

    -- the game sets the window's scale each time it opens or places it: ours goes on right after
    hooksecurefunc(host, "SetScale", function(_, s)
        if SHEET.tal.busy then return end
        SHEET.tal.base = tonumber(s) or 1
        Safe(SHEET.TalentScale)
    end)
    CUI.TalentSize = function() Safe(SHEET.TalentScale) end -- the Talent Planner calls it when it opens and closes
    local function Size() Safe(SHEET.TalentScale) end
    tal:HookScript("OnShow", Size)
    tal:HookScript("OnHide", Size)
    host:HookScript("OnShow", Size) -- opened straight on the spellbook: the talents were put away while the window was closed
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function() if host:IsShown() then Safe(SHEET.TalentScale) end end)
    Size()
end

local LFG_EXTRA_WIDTH = 60 -- extra width on the Group Browser tab
local function SkinLFG()
    local f = Get("LFGParentFrame")
    if not f then return end
    if f.ListingTab then SHEET.LFG(f) return end -- WoW Forever; the rest is the older window
    local panel = Panel(f, 0, 0, -30, 74)
    -- the back of the window: a soft gold glow from the top and a faint line under the role row,
    -- so the empty space reads as a designed surface
    if panel and panel.CreateTexture and not panel.cysGlow then
        panel.cysGlow = true
        local g = panel:CreateTexture(nil, "BACKGROUND", nil, 2)
        g:SetPoint("TOPLEFT", 1, -1)
        g:SetPoint("TOPRIGHT", -1, -1)
        g:SetHeight(150)
        g:SetColorTexture(1, 1, 1, 1)
        local c = T.brand or { 1, 0.82, 0 }
        if g.SetGradient then
            pcall(g.SetGradient, g, "VERTICAL", CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], 0.12))
        else
            g:SetGradientAlpha("VERTICAL", c[1], c[2], c[3], 0, c[1], c[2], c[3], 0.12)
        end
        local d = panel:CreateTexture(nil, "ARTWORK")
        d:SetPoint("TOPLEFT", 14, -118)
        d:SetPoint("TOPRIGHT", -14, -118)
        d:SetHeight(1)
        d:SetColorTexture(c[1], c[2], c[3], 0.35)
    end
    -- the window's own close button has no name: find it among the children
    for _, c in ipairs(Kids(f)) do
        if c.GetObjectType and c:GetObjectType() == "Button" and not c:GetName() and c.GetNormalTexture then
            local nt = c:GetNormalTexture()
            local path = nt and nt.GetTexture and nt:GetTexture()
            if type(path) == "string" and path:lower():find("minimize") then Safe(SkinClose, c, panel) end
        end
    end
    HookTabs()
    SkinTabs("LFGParentFrameTab", 2, function() return PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(f) end,
        nil, panel)

    for _, name in ipairs({ "LFGListingFrame", "LFGBrowseFrame" }) do
        local page = Get(name)
        if page then
            Blank(page) -- the stone background, the background art
            TitleText(Get(name .. "FrameTitle"))
            for _, key in ipairs({ "BackButton", "PostButton", "SendMessageButton", "GroupInviteButton" }) do
                if page[key] then Safe(FlatButton, page[key]) end
            end
            SkinTree(page, 4)
        end
    end

    local listing = Get("LFGListingFrame")
    if listing then
        local gr = listing.GroupRoleButtons
        if gr and gr.RolePollButton then Safe(FlatButton, gr.RolePollButton) end
        if gr and gr.RoleDropdown then Safe(SkinDropdown, gr.RoleDropdown) end
        local av = listing.ActivityView
        if av then
            Blank(av) -- the horizontal bars across the list
            if av.ScrollBar then Safe(SkinMinimalScrollBar, av.ScrollBar) end
            local comment = av.Comment
            if comment and not comment.cysBoxed then
                comment.cysBoxed = true
                Blank(comment)
                for _, c in ipairs(Kids(comment)) do Blank(c) end
                for k, v in pairs(comment) do
                    if type(k) == "string" and type(v) == "table" and v.SetAlpha and k:find("Border") then v:SetAlpha(0) end
                end
                local box = Own(CreateFrame("Frame", nil, comment))
                box:SetPoint("TOPLEFT", -4, 4)
                box:SetPoint("BOTTOMRIGHT", 4, -4)
                box:SetFrameLevel(max(comment:GetFrameLevel() - 1, 0))
                W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
                W.Border(box, 1, T.line, "BORDER")
            end
        end
        -- the category buttons (Dungeons, Quests & Zones...): flat boxes without the painted art
        local function Categories()
            local cv = listing.CategoryView
            for _, b in ipairs(cv and cv.CategoryButtons or {}) do
                if not b.cysBoxed then
                    if b.Cover then b.Cover:SetAlpha(0) end
                    if b.Icon then b.Icon:SetAlpha(0.3) end
                    Safe(BoxButton, b, 0, 0, T.line)
                end
            end
        end
        Safe(Categories)
        listing:HookScript("OnShow", function() Safe(Categories) end)
    end

    local browse = Get("LFGBrowseFrame")
    if browse then
        -- thin grey edges that light up gold on hover (the gold boxes looked heavy here)
        Safe(SkinDropdown, browse.CategoryDropdown, T.line)
        Safe(SkinDropdown, browse.ActivityDropdown, T.line)
        local rb = browse.RefreshButton
        if rb then
            for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture" }) do
                local t = rb[get] and rb[get](rb)
                if t then t:SetAlpha(0) end
            end
            Safe(BoxButton, rb, 4, 4, T.line)
        end
        if browse.ScrollBar then Safe(SkinMinimalScrollBar, browse.ScrollBar) end

        -- Group Browser is wider than Blizzard's window so name, level, class and roles fit on
        -- one line. The list ends above the Send Message / Group Invite buttons and the scroll
        -- bar sits inside the border. The Create Listing tab keeps the normal width.
        local box, sb = browse.ScrollBox, browse.ScrollBar
        if box and sb and not browse.cysWide then
            browse.cysWide = true
            f.cysBaseW = f.cysBaseW or f:GetWidth()
            local function Widen(on)
                f:SetWidth(f.cysBaseW + (on and LFG_EXTRA_WIDTH or 0))
            end
            local sbW = (sb.GetWidth and sb:GetWidth() or 0)
            if sbW < 8 then sbW = 12 end
            -- window width - border space on the right (30) - left margin (22) - scroll bar - gaps
            box:SetSize(f.cysBaseW + LFG_EXTRA_WIDTH - 30 - 22 - sbW - 10, 272)
            sb:ClearAllPoints()
            sb:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
            sb:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
            browse:HookScript("OnShow", function() Widen(true) end)
            browse:HookScript("OnHide", function() Widen(false) end)
            Widen(browse:IsShown())
        end
        -- the painted result bars: flatten as rows are created
        if browse.ScrollBox and ScrollUtil and ScrollUtil.AddAcquiredFrameCallback then
            pcall(ScrollUtil.AddAcquiredFrameCallback, browse.ScrollBox, function(_, row)
                if row.ResultBG then row.ResultBG:SetAlpha(0) end
            end, nil, true)
        end
    end
end

-- The Raid tab of the friends window (Blizzard_RaidUI loads when it is first needed): eight group boxes, class counters,
-- Ready Check / Raid Info / Convert buttons and the Raid Info pop-out.
local function SkinRaidTab()
    local rf = Get("RaidFrame")
    if not rf then return end
    Strip(rf)
    Strip(Get("RaidFrameNotInRaid"))
    for g = 1, 8 do
        local grp = Get("RaidGroup" .. g)
        if grp and not grp.cysGroupBox then
            Blank(grp)
            grp.cysGroupBox = Box(grp, T.line, 0, 0)
            grp.cysGroupBox:SetFrameLevel(max(grp:GetFrameLevel() - 1, 0))
            local label = Get("RaidGroup" .. g .. "Label")
            if label then BlankButtonArt(label) end
            for slot = 1, 5 do
                local sb = Get("RaidGroup" .. g .. "Slot" .. slot)
                if sb then Blank(sb, function(r) return r == sb:GetHighlightTexture() end) end
            end
        end
    end
    -- the 40 member buttons: flat dark bar instead of the stone strip
    for i = 1, 40 do
        local b = Get("RaidGroupButton" .. i)
        if b and not b.cysItemBox then
            local nt = b.GetNormalTexture and b:GetNormalTexture()
            if nt then nt:SetAlpha(0) end
            b.cysItemBox = Box(b, T.line, 0, 0)
            b.cysItemBox:SetFrameLevel(max(b:GetFrameLevel() - 1, 0))
        end
    end
    for _, name in ipairs({ "RaidFrameReadyCheckButton", "RaidFrameRaidInfoButton", "RaidFrameConvertToRaidButton" }) do
        Safe(FlatButton, Get(name))
    end
    for i = 1, 15 do
        local b = Get("RaidClassButton" .. i)
        if b and not b.cysItemBox then
            b.cysItemBox = Box(b, T.line, 0, 0)
            b.cysItemBox:SetFrameLevel(max(b:GetFrameLevel() - 1, 0))
        end
    end
    local info = Get("RaidInfoFrame")
    if info and not info.cysPanel then
        Strip(info)
        Blank(info)
        for _, n in ipairs({ "RaidInfoDetailHeader", "RaidInfoDetailCorner" }) do
            local t = Get(n)
            if t then t:SetAlpha(0) end
        end
        local panel = Panel(info, 0, 0, 0, 0)
        SkinClose(Get("RaidInfoCloseButton"), panel)
        if info.ScrollBar then Safe(SkinMinimalScrollBar, info.ScrollBar) end
    end
end

-- Pop-up dialogs (logout countdown, confirmations): flat dark box, gold edge, flat buttons
local popupsHooked
local function SkinPopups()
    for i = 1, 4 do
        local f = Get("StaticPopup" .. i)
        if f and not f.cysPopup then
            f.cysPopup = true
            Strip(f)
            if f.BG then Blank(f.BG) end
            Panel(f, 0, 0, 0, 0)
            for j = 1, 4 do FlatButton(Get("StaticPopup" .. i .. "Button" .. j)) end
            FlatButton(Get("StaticPopup" .. i .. "ExtraButton"))
            -- WoW Forever: the buttons live in a ButtonContainer and have no global names
            local bc = f.ButtonContainer
            if bc then for j = 1, 4 do if bc["Button" .. j] then FlatButton(bc["Button" .. j]) end end end
            if f.ExtraButton then FlatButton(f.ExtraButton) end
            SkinTree(f, 3)
        end
    end
    -- popups that are made later (newer clients build them on first use)
    if not popupsHooked and hooksecurefunc and StaticPopup_Show then
        popupsHooked = true
        hooksecurefunc("StaticPopup_Show", function() Safe(SkinPopups) end)
    end
end

-- Right-click menus and other dropdown lists (unit menus, the Totems dropdown...)
local function SkinDropdowns()
    local function PaintButtons(list)
        local n = list:GetName()
        for i = 1, 32 do
            local b = Get(n .. "Button" .. i)
            if not b then break end
            local hl = b.GetHighlightTexture and b:GetHighlightTexture()
            if hl and not hl.cysFlat then
                hl.cysFlat = true
                hl:SetTexture("Interface\\Buttons\\WHITE8X8")
                hl:SetVertexColor(T.brand[1], T.brand[2], T.brand[3], 0.25)
            end
        end
    end
    local function FlatBackdrop(bd)
        if not (bd and bd.SetBackdrop) or bd.cysFlat then return end
        bd.cysFlat = true
        bd:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        bd:SetBackdropColor(T.bg[1], T.bg[2], T.bg[3], 0.97)
        local function Edge() local c = T.border; bd:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
        Edge()
        W.OnBorderStyle(Edge)
    end
    local function SkinList(L)
        local list = Get("DropDownList" .. L)
        if not list or list.cysDD then return end
        list.cysDD = true
        FlatBackdrop(Get("DropDownList" .. L .. "Backdrop") or list.Backdrop)
        FlatBackdrop(Get("DropDownList" .. L .. "MenuBackdrop") or list.MenuBackdrop)
        StripArtChildren(list)
        list:HookScript("OnShow", function(self) Safe(PaintButtons, self) end)
    end
    -- the newer menu system (Blizzard_Menu): frames are made on the fly, so look for their background art when a menu opens
    local function IsMenuBg(tex)
        local ok, atlas = pcall(tex.GetAtlas, tex)
        if not (ok and type(atlas) == "string") then return false end
        -- Classic Era's menu art, and WoW Forever's (the retail-style menus: common-dropdown-bg / -c-bg)
        return string.find(atlas, "^common%-dropdown%-classic") ~= nil
            or atlas == "common-dropdown-bg" or atlas == "common-dropdown-c-bg"
    end
    local menuHits = 0
    local function SkinMenuFrame(fr, depth)
        if not fr or not fr.GetRegions then return end
        for _, r in ipairs({ fr:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "Texture" and not r.cysOwn and IsMenuBg(r) then
                -- darken Blizzard's own background texture instead of covering it with a frame of ours:
                -- a cover frame can sit above the menu entries and hide their text
                if not r.cysTinted then
                    r.cysTinted = true
                    pcall(r.SetDesaturated, r, true)
                    pcall(r.SetVertexColor, r, 0.10, 0.10, 0.10, 1)
                end
                if not fr.cysMenuBg then
                    fr.cysMenuBg = true
                    menuHits = menuHits + 1
                    local edge = CreateFrame("Frame", nil, fr)
                    edge.cysOwn = true
                    edge:SetAllPoints(fr)
                    edge:SetFrameLevel(fr:GetFrameLevel() + 30)
                    W.Border(edge, 1, T.border, "OVERLAY")
                end
            end
        end
        if depth > 1 then
            for _, c in ipairs(Kids(fr)) do SkinMenuFrame(c, depth - 1) end
        end
    end
    -- some frames other addons make answer to nothing useful ("bad self"), so every look at a frame is guarded
    local function Candidate(fr)
        -- WoW Forever: some frames answer with locked values; those are tested inside the guard and skipped
        local ok, yes = pcall(function()
            local shown, strata = fr:IsShown(), fr:GetFrameStrata()
            if CysUICompat.Secret(shown) or CysUICompat.Secret(strata) then return false end
            return (shown and strata == "FULLSCREEN_DIALOG") and true or false
        end)
        return ok and yes == true
    end
    local function ScanMenus()
        for _, c in ipairs(Kids(UIParent)) do
            if Candidate(c) then pcall(SkinMenuFrame, c, 3) end
        end
    end
    local menusHooked
    -- the menu frames can sit anywhere in the frame tree, so after a menu opens look through every frame once
    local function ScanAll()
        local fr = EnumerateFrames()
        while fr do
            if Candidate(fr) then pcall(SkinMenuFrame, fr, 1) end
            fr = EnumerateFrames(fr)
        end
    end
    -- Only the open menu and the frames right under WorldFrame / UIParent are looked at (the game parents its
    -- menus and submenus to WorldFrame). Walking every frame in the game (EnumerateFrames) on each click took up
    -- to a second and was the stutter when right-clicking; that full walk is left only for /cysmenu.
    local function ScanOpen()
        local manager = Menu and Menu.GetManager and Menu.GetManager()
        local open = manager and manager.GetOpenMenu and manager:GetOpenMenu()
        if open then pcall(SkinMenuFrame, open, 2) end
        if WorldFrame then
            for _, c in ipairs(Kids(WorldFrame)) do
                if not c.cysMenuBg and Candidate(c) then pcall(SkinMenuFrame, c, 2) end
            end
        end
        ScanMenus()
    end
    local function Kick()
        Safe(ScanOpen)
        if C_Timer and C_Timer.After then C_Timer.After(0, function() Safe(ScanOpen) end) end
    end
    SLASH_CYSMENU1 = "/cysmenu"
    SlashCmdList["CYSMENU"] = function()
        CUI:Print("menu skin: Menu=" .. tostring(Menu ~= nil) .. "  manager=" .. tostring(Menu and Menu.GetManager and Menu.GetManager() ~= nil)
            .. "  hooked=" .. tostring(menusHooked) .. "  menus skinned so far=" .. menuHits)
        CUI:Print("Open a right-click menu, then type /cysmenu again.")
        ScanAll()
        CUI:Print("after a full scan: menus skinned=" .. menuHits)
    end
    local function HookNewMenus()
        if menusHooked or not (Menu and Menu.GetManager) then return end
        local manager = Menu.GetManager()
        if not manager then return end
        menusHooked = true
        for _, fn in ipairs({ "OpenMenu", "OpenContextMenu" }) do
            if manager[fn] then hooksecurefunc(manager, fn, Kick) end
        end
        -- submenus open as you hover, so keep looking while a menu is up
        local watcher, acc = CreateFrame("Frame"), 0
        watcher:SetScript("OnUpdate", function(_, dt)
            acc = acc + dt
            if acc < 0.2 then return end
            acc = 0
            if manager.GetOpenMenu and manager:GetOpenMenu() then Safe(ScanOpen) end
        end)
    end
    HookNewMenus()
    if not menusHooked then
        local ev = CreateFrame("Frame")
        ev:RegisterEvent("ADDON_LOADED")
        ev:SetScript("OnEvent", function(self, _, name)
            if name == "Blizzard_Menu" then HookNewMenus(); self:UnregisterEvent("ADDON_LOADED") end
        end)
    end

    for L = 1, 3 do SkinList(L) end
    if hooksecurefunc and UIDropDownMenu_CreateFrames then
        hooksecurefunc("UIDropDownMenu_CreateFrames", function() for L = 1, 3 do Safe(SkinList, L) end end)
    end
end

--------------------------------------------------------------------------------
-- Professions window (WoW Forever), in the look of the character sheet: near-black with a thin dark edge, the side
-- tabs as words under the window, a flat skill bar, a quiet recipe list, square icons with their item's color.
-- Everything of Blizzard's stays and keeps working, it is only faded, sized and placed. Other addons hang their own
-- buttons on this window: their red buttons go flat where they are, and the tab row leaves the ProfPlanner button its
-- corner. The overview page holds secure spell buttons, so nothing of Blizzard's on that page is moved or sized.
--------------------------------------------------------------------------------
SHEET.prof = { bars = {}, text = { 0.80, 0.82, 0.85 }, card = { 0.060, 0.066, 0.078, 1 }, band = { 0.085, 0.092, 0.108, 1 } }

-- A flat box around an icon whose edge takes the item's color (green and better); `at` = the icon
function SHEET.ProfIcon(b, at)
    local box = Box(b, SHEET.line, 0, 0)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", at, "TOPLEFT", -1, 1)
    box:SetPoint("BOTTOMRIGHT", at, "BOTTOMRIGHT", 1, -1)
    b.cysProfBox = box
    return box
end
function SHEET.ProfQuality(b, q)
    local c = type(q) == "number" and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    W.SetBorder(b.cysProfBox.edges, c and { c.r, c.g, c.b } or SHEET.line)
end

-- small thin arrow in place of Blizzard's round ones
function SHEET.ProfArrow(b, kind)
    if not b or b.cysSkinned then return end
    b.cysSkinned = true
    BlankButtonArt(b)
    local g = Own(W.Glyph(b, kind, 8, SHEET.grey, 1.5))
    g:SetPoint("CENTER")
    b:HookScript("OnEnter", function() g:SetColor(T.glow) end)
    b:HookScript("OnLeave", function() g:SetColor(SHEET.grey) end)
end

-- Skill bar: name on the left, "285 / 300" on the right; on the overview cards only the number, in the middle
function SHEET.ProfBar(rb, card)
    if not rb or rb.cysBar or not rb.Update then return end
    Blank(rb)
    -- the game sets the alpha of these again by itself; without an anchor they can't be drawn
    for _, k in ipairs({ "Flare", "Fill" }) do if rb[k] then rb[k]:ClearAllPoints() end end
    if rb.Rank then rb.Rank:SetAlpha(0) end
    local bar = Own(CreateFrame("StatusBar", nil, rb))
    bar:SetPoint("TOPLEFT", 0, -3)
    bar:SetPoint("BOTTOMRIGHT", 0, -3)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    W.Texture(bar, "BACKGROUND", T.field):SetAllPoints()
    W.Border(bar, 1, SHEET.line, "OVERLAY")
    bar.num = W.Text(bar, 12, SHEET.white, card and "CENTER" or "RIGHT")
    bar.num:SetPoint(card and "CENTER" or "RIGHT", card and 0 or -8, 0)
    bar.name = W.Text(bar, 12, SHEET.white, "LEFT")
    bar.name:SetPoint("LEFT", 8, 0)
    for _, fs in ipairs({ bar.num, bar.name }) do fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1) end
    function bar:Paint() self:SetStatusBarColor(T.brand[1] * 0.58, T.brand[2] * 0.58, T.brand[3] * 0.58) end
    bar:Paint()
    rb.cysBar = bar
    SHEET.prof.bars[#SHEET.prof.bars + 1] = bar
    local function Fill(_, info)
        if type(info) ~= "table" then return end
        local have, most, extra = info.skillLevel or 0, info.maxSkillLevel or 0, info.skillModifier or 0
        bar:SetValue(most > 0 and min(have / most, 1) or 0)
        bar.num:SetText(have .. (extra > 0 and " |cFF6FDB68+" .. extra .. "|r" or "") .. " / " .. most)
        bar.name:SetText(not card and info.professionName or "")
    end
    hooksecurefunc(rb, "Update", function(...) Safe(Fill, ...) end)
end

-- One row of the recipe list (the rows are recycled, so each is dressed once)
function SHEET.ProfRow(row)
    if not row or row.cysProfRow then return end
    if row.SetLabelFontColors and row.SelectedOverlay then -- a recipe
        row.cysProfRow = true
        local sel, hover = row.SelectedOverlay, row.HighlightOverlay
        for _, t in ipairs({ sel, hover }) do
            t:SetColorTexture(1, 1, 1, t == sel and 0.07 or 0.035)
            t:SetAlpha(1)
            t:ClearAllPoints()
            t:SetAllPoints(row)
        end
        sel:SetDrawLayer("BACKGROUND")
        local mark = Own(W.Texture(row, "BORDER", T.glow))
        mark:SetWidth(2)
        mark:SetPoint("TOPLEFT"); mark:SetPoint("BOTTOMLEFT")
        mark:SetShown(sel:IsShown())
        hooksecurefunc(row, "SetSelected", function(_, on) mark:SetShown(on and true or false) end)
        local function Color(self, color)
            if self.learned and color ~= HIGHLIGHT_FONT_COLOR then
                local c = SHEET.prof.text
                self.Label:SetVertexColor(c[1], c[2], c[3])
                self.Count:SetVertexColor(SHEET.white[1], SHEET.white[2], SHEET.white[3])
            end
        end
        hooksecurefunc(row, "SetLabelFontColors", Color)
        Color(row)
    elseif row.CollapseButton and row.GetNormalTexture then -- a group
        row.cysProfRow = true
        BlankButtonArt(row)
        local band = Own(W.Texture(row, "BACKGROUND", SHEET.prof.band))
        band:SetPoint("TOPLEFT", 0, -1); band:SetPoint("BOTTOMRIGHT", 0, 1)
        local line = Own(W.Texture(row, "BORDER", SHEET.line))
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", band); line:SetPoint("BOTTOMRIGHT", band)
        local hover = Own(W.Texture(row, "HIGHLIGHT", { 1, 1, 1, 0.035 }))
        hover:SetAllPoints(band)
        local icon = row.CollapseButton.Icon
        if icon then icon:SetDesaturated(true); icon:SetVertexColor(0.75, 0.76, 0.80) end
    end
end

-- The recipe on the right: reagent icons (made as a recipe needs them, so this runs after every recipe)
function SHEET.ProfReagents(form)
    for _, slots in pairs(type(form.reagentSlots) == "table" and form.reagentSlots or {}) do
        for _, slot in ipairs(slots) do
            local b = slot.Button
            if b and b.Icon then
                if not b.cysProfBox then
                    SHEET.ProfIcon(b, b.Icon)
                    b.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                    for _, k in ipairs({ "SlotBackground", "IconBorder", "CropFrame" }) do if b[k] then b[k]:SetAlpha(0) end end
                    if b.SetSlotQuality then hooksecurefunc(b, "SetSlotQuality", function(_, q) Safe(SHEET.ProfQuality, b, q) end) end
                    local okQ, q = pcall(function() return (select(2, b:GetItemInfo())) end)
                    SHEET.ProfQuality(b, okQ and q or nil)
                end
                -- the stone slot comes back with every recipe; on a slot you have to fill it is the green plus
                local nt = b.GetNormalTexture and b:GetNormalTexture()
                if nt then nt:SetAlpha(b.showLargeAddIcon and 1 or 0) end
                if not (b.GetReagent and b:GetReagent()) then W.SetBorder(b.cysProfBox.edges, SHEET.line) end
            end
        end
    end
end

-- Overview page: a quiet card per profession
function SHEET.ProfCard(card)
    if not card or card.cysCard then return end
    card.cysCard = true
    if card.Background then card.Background:SetAlpha(0) end
    local box = Box(card, SHEET.line, 6, 5)
    W.Texture(box, "BACKGROUND", SHEET.prof.card, 1):SetAllPoints()
    for _, k in ipairs({ "ProfessionName", "missingHeader" }) do
        local fs = card[k]
        if fs then fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(15), "") end
    end
    if card.missingText then card.missingText:SetTextColor(SHEET.grey[1], SHEET.grey[2], SHEET.grey[3]) end
    SHEET.ProfBar(card.StatusBar, true)
    for _, b in ipairs(card.spellButtons or {}) do
        local icon = b.IconTexture
        if icon then
            if b.OutlineMask and icon.RemoveMaskTexture then pcall(icon.RemoveMaskTexture, icon, b.OutlineMask) end
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            icon:ClearAllPoints() -- as large as the game's frame let you see; two buttons on top of each other keep a gap
            icon:SetPoint("TOPLEFT", 3, -3); icon:SetPoint("BOTTOMRIGHT", -3, 3)
            for _, k in ipairs({ "IconTextureOverlay", "IconBorder" }) do if b[k] then b[k]:SetAlpha(0) end end
            local edge = SHEET.ProfIcon(b, icon)
            b:HookScript("OnEnter", function() W.SetBorder(edge.edges, T.glow) end)
            b:HookScript("OnLeave", function() W.SetBorder(edge.edges, SHEET.line) end)
        end
    end
    local x = card.UnlearnButton
    if x then
        for _, k in ipairs({ "Icon", "Overlay" }) do if x[k] then x[k]:SetAlpha(0) end end
        local g = Own(W.CloseGlyph(x, SHEET.grey, true, true))
        x:HookScript("OnEnter", function() g:SetColor(1, 0.3, 0.3) end)
        x:HookScript("OnLeave", function() g:SetColor(SHEET.grey) end)
    end
end

-- The words under the window: Overview, your professions, and the Guild Hall when that addon is on
function SHEET.ProfTabs(f)
    local tabs = { f.ProfessionsOverviewTab }
    for _, t in ipairs(f.rightProfessionTabs or {}) do tabs[#tabs + 1] = t end
    for i, t in ipairs(tabs) do
        local word = i == 1 and "Overview" or t.tooltipText or ""
        SHEET.TabLook(t, word)
        t.cysLabel:SetText(word)
    end
    local gh = Get("CysGuildHallProfessionButton")
    if gh and gh.GetParent and gh:GetParent() == f then
        if not gh.cysLabel then
            Blank(gh)
            gh.cysKeepTip = true -- its tooltip says more than its name
            -- Guild Hall docks itself under the last side tab each time the window opens
            hooksecurefunc(gh, "SetPoint", function()
                if not SHEET.prof.placing then Safe(SHEET.ProfTabs, f) end
            end)
        end
        SHEET.TabLook(gh, "Guild Hall")
        tabs[#tabs + 1] = gh
    end
    local room = f:GetWidth()
    if CysUICompat.Secret(room) or not room or room < 100 then room = 673 end
    local pp = Get("ProfPlannerToggleButton")
    if pp and pp:IsShown() and pp:GetParent() == f then room = room - (pp:GetWidth() or 96) - 6 end
    SHEET.prof.placing = true
    local ok, err = pcall(SHEET.PlaceTabs, f, room, tabs)
    SHEET.prof.placing = false
    if not ok then error(err, 0) end
end

-- red stone buttons on the window go flat, other addons' (Mastercraft, TSM, ProfPlanner) included
function SHEET.ProfButtons(f)
    Walk(f, function(c)
        if c:GetObjectType() == "Button" and not c.cysSkinned and HasStoneParts(c) then
            local page = f.CraftingPage
            FlatButton(c, page and c == page.CreateButton and T.tint or SHEET.line)
        end
    end, 3, function(c) return c == f.BookPage end)
end

function SHEET.Professions()
    local f = Get("ProfessionsFrame")
    if not f or f.cysForeverSkin then return end
    f.cysForeverSkin = true
    local P = SHEET.prof
    Strip(f)
    local panel = SHEET.Panel(f)
    SkinClose(f.CloseButton, panel)
    if f.TitleContainer then
        Blank(f.TitleContainer)
        TitleText(f.TitleContainer.TitleText)
        f.TitleContainer:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -1) -- no portrait: the name sits in the true middle
    end

    local page = f.CraftingPage
    local function Page()
        Blank(page)
        local help = page.TutorialButton
        if help then -- the big round "i": a small ? in the corner
            for _, k in ipairs({ "I", "Ring" }) do if help[k] then help[k]:SetAlpha(0) end end
            help:ClearAllPoints()
            help:SetPoint("CENTER", f, "TOPLEFT", 16, -14)
            local q = Own(W.Text(help, 13, SHEET.grey, "CENTER"))
            q:SetPoint("CENTER"); q:SetText("?")
            help:HookScript("OnEnter", function() q:SetTextColor(T.glow[1], T.glow[2], T.glow[3]) end)
            help:HookScript("OnLeave", function() q:SetTextColor(SHEET.grey[1], SHEET.grey[2], SHEET.grey[3]) end)
        end
        local rb = page.RankBar
        if rb then -- starts at the left edge now that the portrait is gone; its right end stays where it was
            SHEET.ProfBar(rb)
            rb:ClearAllPoints()
            rb:SetPoint("TOPLEFT", 12, -40)
            rb:SetWidth(549)
        end
        local link = page.LinkButton
        if link then
            if link.Background then link.Background:SetAlpha(0) end
            if link.Icon then link.Icon:SetDesaturated(true) end
            local box = Box(link, SHEET.line, 1, 1)
            link:HookScript("OnEnter", function() W.SetBorder(box.edges, T.glow) end)
            link:HookScript("OnLeave", function() W.SetBorder(box.edges, SHEET.line) end)
        end
        for _, b in ipairs(page.InventorySlots or {}) do -- profession tools, where the game has them
            local icon = b.icon or b.Icon
            if icon and not b.cysProfBox then
                Blank(b, function(r) return r == icon end)
                SHEET.ProfIcon(b, icon)
            end
        end
        if page.GearSlotDivider then Blank(page.GearSlotDivider) end
        local n = page.CreateMultipleInputBox
        if n then
            for _, k in ipairs({ "Left", "Middle", "Right" }) do if n[k] then n[k]:SetAlpha(0) end end
            Box(n, SHEET.line, 0, 0):SetPoint("TOPLEFT", -5, 0)
            SHEET.ProfArrow(n.IncrementButton, "right")
            SHEET.ProfArrow(n.DecrementButton, "left")
        end
        -- hairlines: under the skill bar, and between the list and the recipe
        local top, mid = Own(W.Texture(page, "ARTWORK", SHEET.line)), Own(W.Texture(page, "ARTWORK", SHEET.line))
        top:SetHeight(1)
        top:SetPoint("TOPLEFT", 12, -70); top:SetPoint("TOPRIGHT", -12, -70)
        mid:SetWidth(1)
        mid:SetPoint("TOPLEFT", 310, -78); mid:SetPoint("BOTTOMLEFT", 310, 44)
    end

    local function List()
        local l = page.RecipeList
        Blank(l)
        if l.BackgroundNineSlice then l.BackgroundNineSlice:SetAlpha(0) end
        local s = l.SearchBox
        if s then
            for _, k in ipairs({ "Left", "Middle", "Right" }) do if s[k] then s[k]:SetAlpha(0) end end
            Box(s, SHEET.line, 0, 0):SetPoint("TOPLEFT", -5, 0)
            if s.Instructions then s.Instructions:SetTextColor(0.50, 0.51, 0.55) end
        end
        local dd = l.FilterDropdown
        if dd then
            SkinDropdown(dd, SHEET.line)
            Own(W.Glyph(dd, "down", 7, SHEET.grey, 1.5)):SetPoint("RIGHT", -8, 0)
        end
        SHEET.ScrollBar(l.ScrollBar)
        local box = l.ScrollBox
        if box and box.ForEachFrame then
            box:ForEachFrame(function(row) Safe(SHEET.ProfRow, row) end)
            if ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
                ScrollUtil.AddInitializedFrameCallback(box, function(_, row) Safe(SHEET.ProfRow, row) end, P)
            end
        end
    end

    local function Form()
        local form = page.SchematicForm
        Blank(form)
        if form.NineSlice then form.NineSlice:SetAlpha(0) end
        if form.Details then Blank(form.Details) end
        local out = form.OutputIcon
        if out and out.Icon then
            if out.CircleMask and out.Icon.RemoveMaskTexture then pcall(out.Icon.RemoveMaskTexture, out.Icon, out.CircleMask) end
            Blank(out, function(r) return r == out.Icon or r == out.IconOverlay or r == out.IconOverlay2 end)
            local hl = out.GetHighlightTexture and out:GetHighlightTexture()
            if hl then hl:SetAlpha(0) end
            SHEET.ProfIcon(out, out.Icon)
            if SetItemButtonQuality then
                hooksecurefunc("SetItemButtonQuality", function(b, q) if b == out then Safe(SHEET.ProfQuality, b, q) end end)
            end
        end
        for _, k in ipairs({ "Reagents", "OptionalReagents", "FinishingReagents" }) do
            if form[k] and form[k].Label then TitleText(form[k].Label) end
        end
        SkinCheck(form.TrackRecipeCheckbox)
        SkinCheck(form.AllocateBestQualityCheckbox)
        if form.Init then hooksecurefunc(form, "Init", function(self) Safe(SHEET.ProfReagents, self) end) end
        SHEET.ProfReagents(form)
    end

    local function Log() -- "Crafting results", beside the window while you make several
        local log = page.CraftingOutputLog
        if not log then return end
        Strip(log)
        local p = SHEET.Panel(log)
        SkinClose(log.ClosePanelButton or log.CloseButton, p)
        if log.TitleContainer then TitleText(log.TitleContainer.TitleText) end
        SHEET.ScrollBar(log.ScrollBar)
    end
    if page then
        Safe(Page)
        if page.RecipeList then Safe(List) end
        if page.SchematicForm then Safe(Form) end
        Safe(Log)
    end

    local book = f.BookPage and f.BookPage.ProfessionsContentFrame
    for _, k in ipairs({ "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1", "SecondaryProfession2", "SecondaryProfession3" }) do
        if book and book[k] then Safe(SHEET.ProfCard, book[k]) end
    end

    local function Refresh()
        Safe(SHEET.ProfButtons, f)
        Safe(SHEET.ProfTabs, f)
    end
    if f.RefreshRightTabs then hooksecurefunc(f, "RefreshRightTabs", function() Safe(SHEET.ProfTabs, f) end) end
    f:HookScript("OnShow", function()
        Refresh()
        -- other addons add their buttons a moment after the window opens
        if C_Timer and C_Timer.After then C_Timer.After(0.05, Refresh); C_Timer.After(0.5, Refresh) end
    end)
    W.OnBorderStyle(function()
        for _, bar in ipairs(P.bars) do bar:Paint() end
        Safe(SHEET.ProfTabs, f)
    end)
    Refresh()
end

Skins.list = {
    { key = "popups",    label = "Pop-up dialogs (logout, confirmations)", apply = SkinPopups },
    { key = "dropdowns", label = "Right-click menus and dropdown lists", apply = SkinDropdowns },
    { key = "menu",      label = "Main Menu (Esc menu)", apply = SkinMenu },
    { key = "damagemeterForever", label = "Damage meter (Blizzard's built-in one)", apply = SkinDamageMeter, addon = "Blizzard_DamageMeter" },
    { key = "characterForever", label = "Character window (Reputation, Skills, PvP, Currency)", apply = SkinCharacterForever },
    { key = "talents",   label = "Talents",   apply = SkinTalents, addon = "Blizzard_TalentUI" },
    { key = "talentsForever", label = "Talent window and spellbook", apply = SHEET.Talents, addon = "Blizzard_PlayerSpells" },
    { key = "macros",    label = "Macros",    apply = SkinMacros,  addon = "Blizzard_MacroUI" },
    { key = "loot",      label = "Loot window", apply = SkinLoot },
    { key = "questnpc",  label = "Quest dialogs (accept / turn in)", apply = SkinQuestDialog },
    { key = "gossip",    label = "NPC gossip window", apply = SkinGossip },
    { key = "friends",   label = "Friends, Who and Guild", apply = SkinFriends },
    { key = "combatlog", label = "Combat log button bar", apply = SkinCombatLogBar, addon = "Blizzard_CombatLog" },
    { key = "lfg",       label = "Looking For Group window", apply = SkinLFG, addon = "Blizzard_GroupFinder_VanillaStyle" },
    { key = "legacy",    label = "Legacy window (progress, challenges, tree)", apply = SHEET.Legacy, addon = "Blizzard_LegacySystem" },
    { key = "raidtab",   label = "Raid tab (groups and Raid Info)", apply = SkinRaidTab, addon = "Blizzard_RaidUI" },
    { key = "betterfriends", label = "BetterFriendlist addon window", apply = SkinBetterFriends, addon = "BetterFriendlist" },
    { key = "communities", label = "Guild & Communities window", apply = SkinCommunities, addon = "Blizzard_Communities" },
    { key = "worldmap",  label = "World map", apply = SkinWorldMap },
    { key = "questcolors", label = "Quest objectives colored by progress (tracker and tooltips)", apply = QuestColors },
    { key = "mail",      label = "Mailbox",   apply = SkinMail },
    { key = "trainer",   label = "Class trainer", apply = SkinTrainer, addon = "Blizzard_TrainerUI" },
    { key = "tradeskill", label = "Professions window (clean sheet look, word tabs below)", apply = SHEET.Professions, addon = "Blizzard_Professions" },
    { key = "trade",     label = "Player trade window", apply = SkinTrade },
    { key = "craft",     label = "Enchanting window", apply = SkinCraft, addon = "Blizzard_CraftUI" },
    { key = "inspect",   label = "Inspect window (stats side with the clean sheet look)", apply = SkinInspect, addon = "Blizzard_InspectUI" },
    { key = "battleground", label = "Battleground queue and scoreboard", apply = SkinBattleground },
    { key = "dressup",   label = "Dressing room (outfits and appearance list)", apply = SkinDressUp },
    { key = "questie",   label = "Questie quest tracker", apply = SkinQuestie, addon = "Questie" },
    { key = "objtracker", label = "Quest tracker: soft dark background", apply = SkinObjectiveTracker },
    { key = "options",   label = "Game options and key bindings", apply = SkinOptions },
    { key = "chatconfig", label = "Chat settings window", apply = SkinChatConfig },
    { key = "charsheet", label = "Character + Inspect: clean sheet look (word tabs below)", apply = function() end },
    { key = "slotilvl",  label = "Character + Inspect: item levels and big average item level", apply = SkinSlotItemLevels },
    { key = "enchants",  label = "Character + Inspect: enchant check on every enchantable slot", apply = SkinEnchants },
    { key = "statcolors", label = "Character: colored stat headers, soft labels, white values", apply = function() end },
    { key = "smallwin",  label = "Small windows (stack split, ready check, color picker, breath bar)", apply = SkinSmallWindows },
    { key = "extras",    label = "Pet stable, tabard and charters", apply = SkinExtras },
    { key = "timemanager", label = "Clock and stopwatch", apply = SkinTimeManager, addon = "Blizzard_TimeManager" },
    { key = "addonlist", label = "AddOn list", apply = SkinAddonList, addon = "Blizzard_AddOnList" },
    { key = "merchant",  label = "Vendor window", apply = SkinMerchant },
}

--------------------------------------------------------------------------------
-- Enable: skin what is already loaded, and skin load-on-demand windows when they arrive
--------------------------------------------------------------------------------
local function IsLoaded(addon)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return fn and fn(addon)
end

local function Allowed(entry) return entry ~= nil end

local function Apply(entry)
    if not Allowed(entry) then return end
    local ok, err = pcall(entry.apply)
    if not ok then CUI:Print("|cFFFF4040Skin '" .. entry.label .. "' failed:|r " .. tostring(err)) end
end

function Skins.Enable()
    local db = DB()
    for _, entry in ipairs(Skins.list) do
        if db[entry.key] and (not entry.addon or IsLoaded(entry.addon)) then Apply(entry) end
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_LOADED")
    ev:SetScript("OnEvent", function(_, _, addon)
        for _, entry in ipairs(Skins.list) do
            if entry.addon == addon and db[entry.key] then Apply(entry) end
        end
    end)
end

CUI:RegisterModule({
    key = "skins",
    name = "Skins",
    addon = "CysUI",
    desc = "Gold-and-dark look for Blizzard windows: Main Menu, Character, Inspect, Dressing Room, Talents, Macros, Loot window, NPC dialogs, Friends, BetterFriendlist and the Guild window.",
    onEnable = Skins.Enable,
    open = function() CUI:OpenConfig("Skins") end,
})

CUI:RegisterPage("Skins", function(page)
    local db = DB()
    local width = 480
    W.Header(page, "Border color", width):SetPoint("TOPLEFT", 0, -4)
    local swatches = {}
    local function RefreshSwatches()
        local cur = CysUIDB.borderColor or "gold"
        for key, b in pairs(swatches) do W.SetBorder(b.edges, key == cur and T.glow or T.line) end
    end
    local styles = W.AvailableBorderStyles()
    for i, st in ipairs(styles) do
        local b = CreateFrame("Button", nil, page)
        b:SetSize(108, 26)
        b:SetPoint("TOPLEFT", ((i - 1) % 5) * 114, -34 - math.floor((i - 1) / 5) * 30)
        W.Texture(b, "BACKGROUND", T.button):SetAllPoints()
        b.edges = W.Border(b, 1, T.line, "BORDER")
        local sw = W.Texture(b, "ARTWORK", W.BorderStyleColor(st.key))
        sw:SetSize(12, 12)
        sw:SetPoint("LEFT", 6, 0)
        local label = W.Text(b, 11, T.text)
        label:SetPoint("LEFT", 24, 0)
        label:SetText(st.label)
        b:SetScript("OnClick", function()
            CysUIDB.borderColor = st.key
            W.ApplyBorderStyle()
            RefreshSwatches()
        end)
        b:SetScript("OnEnter", function() W.SetBorder(b.edges, T.glow) end)
        b:SetScript("OnLeave", RefreshSwatches)
        swatches[st.key] = b
    end
    RefreshSwatches()
    local bnote = W.Text(page, 11, T.desc)
    bnote:SetPoint("TOPLEFT", 4, -70 - math.floor((#styles - 1) / 5) * 30)
    bnote:SetWidth(width)
    bnote:SetText("Applies right away. With the Clean window style it colors what is selected, switched on or under your mouse; with Warm and Classic it colors every frame edge too.")
    local extra = 14 + math.floor((#styles - 1) / 5) * 30 -- a second row of colours pushes the rest down

    -- Window style (Clean: near-black, thin dark edges / Warm: brown, quieter edges / Classic: flat black, full edges)
    -- and the UI font
    W.Header(page, "Window style and font", width):SetPoint("TOPLEFT", 0, -100 - extra)
    local function Picker(row, label, opts, get, set)
        W.Dropdown(page, 240, opts, get, set, label .. " (reload): "):SetPoint("TOPLEFT", 4, -130 - extra - row * 26)
    end
    local wsOpts, fontOpts = {}, {}
    for _, st in ipairs(W.WINDOW_STYLES) do wsOpts[#wsOpts + 1] = { st.key, st.label } end
    for _, ft in ipairs(CysUICompat.FONTS) do fontOpts[#fontOpts + 1] = { ft.key, ft.label } end
    Picker(0, "Window style", wsOpts, function() return CysUIDB.windowStyle or "clean" end, function(v)
        CysUIDB.windowStyle = v
        CUI:Print("Window style changed. Type /reload to apply it.")
    end)
    Picker(1, "Font", fontOpts, function() return CysUIDB.font or "cys" end, function(v)
        CysUIDB.font = v
        CUI:Print("Font changed. Type /reload to apply it.")
    end)
    W.Stepper(page, "Talent window size", function() return tonumber(CysUIDB.talentScale) or 75 end, function(v)
        CysUIDB.talentScale = v
        if CUI.TalentSize then CUI.TalentSize() end
    end, 60, 100, 5, "%"):SetPoint("TOPLEFT", 4, -182 - extra)
    extra = extra + 112

    W.Header(page, "Skins", width):SetPoint("TOPLEFT", 0, -100 - extra)
    local y = -130 - extra
    for _, entry in ipairs(Skins.list) do
        if Allowed(entry) then
            local cb = W.Checkbox(page, entry.label, function() return db[entry.key] end,
                function(on) db[entry.key] = on end)
            cb:SetPoint("TOPLEFT", 4, y)
            y = y - 28
        end
    end

    local note = W.Notes(page, 4, y - 8, width, "", {
            "Changes apply after a UI reload.",
            "A window that is skinned but looks wrong can simply be switched off here.",
            "Where the loot window opens is set on the Loot page.",
            "More windows (Map, vendors...) are added as they are tuned.",
            "Type /cysskin <FrameName> to list a window's art and children - handy when reporting one that needs work.",
        })
    page.contentHeight = -y + 120
end)

--------------------------------------------------------------------------------
-- /cysskin <FrameName>: dump a frame's textures and children (for tuning skins)
--------------------------------------------------------------------------------
SLASH_CYSSKIN1 = "/cysskin"
SlashCmdList["CYSSKIN"] = function(msg)
    local f = Get(strtrim and strtrim(msg or "") or msg)
    if not f or not f.GetRegions then
        CUI:Print("Usage: /cysskin FrameName   (use /fstack to find a window's name)")
        return
    end
    CUI:Print("Textures on " .. (f:GetName() or "?") .. ":")
    for _, r in ipairs({ f:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "Texture" then
            print("  " .. tostring(r:GetName() or "(unnamed)") .. "  " .. tostring(r:GetTexture()))
        end
    end
    CUI:Print("Children:")
    for _, c in ipairs(Kids(f)) do
        print("  " .. tostring(c:GetName() or "(unnamed)") .. "  [" .. tostring(c:GetObjectType()) .. "]")
    end
end
