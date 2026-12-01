--------------------------------------------------------------------------------
-- Cys's UI - Group Loot Skin
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local max, min, floor = math.max, math.min, math.floor

local GL = {}
CUI.GroupLoot = GL

local holder

local function DB()
    if not CysUIDB then CysUIDB = {} end
    if not CysUIDB.grouploot then
        CysUIDB.grouploot = { enable = true, scale = 1.0, customWidth = 270, customHeight = 46 }
    end
    if CysUIDB.grouploot.scale == nil then CysUIDB.grouploot.scale = 1.0 end
    if CysUIDB.grouploot.customWidth == nil then CysUIDB.grouploot.customWidth = 280 end
    if CysUIDB.grouploot.customHeight == nil then CysUIDB.grouploot.customHeight = 46 end
    if CysUIDB.grouploot.roomy ~= 2 then
        CysUIDB.grouploot.roomy = 2
        local g = CysUIDB.grouploot
        if g.customWidth < 250 or (g.customWidth == 300 and g.customHeight == 64) then g.customWidth = 270 end
        if g.customHeight < 40 or g.customHeight >= 56 then g.customHeight = 46 end
    end
    if CysUIDB.grouploot.qualityColors == nil then CysUIDB.grouploot.qualityColors = true end
    if CysUIDB.grouploot.rollCounts == nil then CysUIDB.grouploot.rollCounts = true end
    return CysUIDB.grouploot
end

-- Blizzard places the icon, name, roll buttons and timer for its own box size. Lay them out again for ours:
-- icon on the left, name beside it (one line, cut short rather than wrapped), Need / Greed / Pass on the right,
-- the timer along the bottom.
local function Part(frame, key)
    local n = frame:GetName()
    return frame[key] or (n and _G[n .. key])
end

--------------------------------------------------------------------------------
-- Roll buttons. WoW Forever's loot box is the old Classic one: the dice pinned top-right, the coin stacked
-- under it and the Pass X jammed beside it. Rather than fight Blizzard over where those sit, CysUI hides them
-- and draws its own row (same RollOnLoot call Blizzard's buttons make), each with a count beside it.
--------------------------------------------------------------------------------
local ROLL_BUTTONS = {   -- left to right
    { key = "need",  roll = 1, art = "Dice", label = NEED or "Need",   color = { 0.35, 1, 0.35 }, can = 6, reason = 9 },
    { key = "greed", roll = 2, art = "Coin", label = GREED or "Greed", color = { 1, 0.82, 0 },    can = 7, reason = 10 },
    { key = "pass",  roll = 0, art = "Pass", label = PASS or "Pass",   color = { 0.8, 0.8, 0.8 } },
}
local BUTTON_GAP = 24          -- room for the count beside each button
local BUTTON_GAP_NOCOUNT = 10

local stash = CreateFrame("Frame")
stash:Hide()

local function RollButtonEnter(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(b.info.label, b.info.color[1], b.info.color[2], b.info.color[3])
    if b.reasonText then GameTooltip:AddLine(b.reasonText, 1, 0.25, 0.25, true) end
    local list = GL.RollersOf and GL.RollersOf(b.owner, b.info.key)
    if list and #list > 0 and DB().rollCounts then
        GameTooltip:AddLine(table.concat(list, ", "), 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function RollButtonClick(b)
    local f = b.owner
    if f.cysPreview then
        CUI:Print("|cff00aaffCysUI Preview:|r " .. b.info.label .. " clicked.")
        return
    end
    if f.rollID and RollOnLoot then RollOnLoot(f.rollID, b.info.roll) end
end

-- Park every Blizzard roll button where nothing can show it. WoW Forever's box doesn't name them all the
-- way Era's does, so besides the known names this sweeps any button on the box that isn't ours or the icon.
local function ParkBlizzardButtons(frame)
    if not frame or frame.cysPreview then return end
    local function Park(b)
        if b and b.SetParent and not b.cysOwn and b:GetParent() ~= stash then
            b:SetParent(stash)
        end
    end
    local n = frame:GetName()
    for _, key in ipairs({ "NeedButton", "RollButton", "GreedButton", "DisenchantButton", "PassButton" }) do
        Park(Part(frame, key))
        if n then Park(_G[n .. key]) end
    end
    local icon = Part(frame, "IconFrame")
    local function Sweep(parent, depth)
        for _, child in ipairs({ parent:GetChildren() }) do
            if not child.cysOwn and child ~= icon then
                if child:IsObjectType("Button") then
                    Park(child)
                elseif depth < 2 and child:IsObjectType("Frame") then
                    Sweep(child, depth + 1)
                end
            end
        end
    end
    Sweep(frame, 1)
end
GL.ParkBlizzardButtons = ParkBlizzardButtons

function GL.MakeRollButtons(frame)
    if frame.cysBtns then return frame.cysBtns end
    ParkBlizzardButtons(frame)
    -- counts sit on a layer above the buttons so a dimmed button never dims its number
    local top = CreateFrame("Frame", nil, frame)
    top:SetAllPoints(frame)
    top:SetFrameLevel(frame:GetFrameLevel() + 10)
    top.cysOwn = true
    frame.cysBtns = {}
    for _, info in ipairs(ROLL_BUTTONS) do
        local b = CreateFrame("Button", nil, frame)
        b:SetFrameLevel(frame:GetFrameLevel() + 4)
        b.cysOwn = true
        local base = "Interface\\Buttons\\UI-GroupLoot-" .. info.art
        b:SetNormalTexture(base .. "-Up")
        b:SetPushedTexture(base .. "-Down")
        b:SetHighlightTexture(base .. "-Highlight", "ADD")
        b:SetMotionScriptsWhileDisabled(true)
        b.info, b.owner = info, frame
        b:SetScript("OnClick", RollButtonClick)
        b:SetScript("OnEnter", RollButtonEnter)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        local fs = top:CreateFontString(nil, "OVERLAY")
        fs:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "OUTLINE")
        fs:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 1, -1)
        fs:SetJustifyH("LEFT")
        b.cysCount = fs
        frame.cysBtns[info.key] = b
    end
    return frame.cysBtns
end

function GL.LayoutRollButtons(frame)
    local btns = GL.MakeRollButtons(frame)
    local h = frame:GetHeight() or 46
    local bsize = max(20, min(floor((h - 12) * 0.62), 28))
    local gap = DB().rollCounts and BUTTON_GAP or BUTTON_GAP_NOCOUNT
    local right = DB().rollCounts and -(8 + 16) or -8   -- leave room for Pass's own count
    local prev
    for i = #ROLL_BUTTONS, 1, -1 do
        local b = btns[ROLL_BUTTONS[i].key]
        b:ClearAllPoints()
        b:SetSize(bsize, bsize)
        if prev then
            b:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
        else
            b:SetPoint("RIGHT", frame, "RIGHT", right, 3)   -- a touch up, clear of the timer bar
        end
        prev = b
    end
end

-- Which buttons this roll allows (Need on a BoP for another class is greyed, with Blizzard's reason on hover)
function GL.RefreshRollButtons(frame)
    if not frame or not frame.cysBtns or frame.cysPreview then return end
    local info = frame.rollID and GetLootRollItemInfo and { pcall(GetLootRollItemInfo, frame.rollID) }
    local ok = info and info[1]
    for _, def in ipairs(ROLL_BUTTONS) do
        local b = frame.cysBtns[def.key]
        local can, reason = true, nil
        if ok and def.can then
            can = info[def.can + 1] and true or false
            local r = info[def.reason + 1]
            reason = (not can and r) and _G["LOOT_ROLL_INELIGIBLE_REASON" .. r] or nil
        end
        b:SetEnabled(can)
        b:SetAlpha(can and 1 or 0.35)
        local nt = b:GetNormalTexture()
        if nt then nt:SetDesaturated(not can) end
        b.reasonText = reason
    end
end

local function LayoutRollFrame(frame)
    if not frame or not frame.cysSkinned then return end
    local w, h = frame:GetWidth(), frame:GetHeight()
    if not w or not h or w < 10 then return end
    local isz = max(24, min(h - 18, 36))

    local iconFrame = Part(frame, "IconFrame")
    local icon = Part(frame, "Icon") or (iconFrame and iconFrame.Icon)
    if iconFrame then
        iconFrame:ClearAllPoints()
        iconFrame:SetPoint("LEFT", frame, "LEFT", 6, 4)
        iconFrame:SetSize(isz, isz)
        local border = Part(iconFrame, "Border") or Part(frame, "IconFrameBorder")
        if border and border.SetAlpha then border:SetAlpha(0) end
        if icon then
            icon:ClearAllPoints()
            icon:SetAllPoints(iconFrame)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
    end

    -- Need / Greed / Pass: our own buttons (Blizzard's are parked out of sight, see GL.MakeRollButtons)
    GL.LayoutRollButtons(frame)
    local leftmost = frame.cysBtns and frame.cysBtns.need

    local name = Part(frame, "Name")
    if name and name.SetPoint then
        name:ClearAllPoints()
        if iconFrame then
            name:SetPoint("LEFT", iconFrame, "RIGHT", 8, 0)
            name:SetPoint("TOP", iconFrame, "TOP", 0, 0)
            name:SetPoint("BOTTOM", iconFrame, "BOTTOM", 0, 0)
            name:SetJustifyV("MIDDLE")
        else
            name:SetPoint("LEFT", frame, "LEFT", isz + 14, 3)
        end
        name:SetPoint("RIGHT", leftmost or frame, leftmost and "LEFT" or "RIGHT", -8, 0)
        name:SetJustifyH("LEFT")
        if name.SetFont then name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE") end
        if name.SetWordWrap then name:SetWordWrap(false) end
        if name.SetMaxLines then name:SetMaxLines(1) end
    end

    local timer = Part(frame, "Timer")
    if timer then
        timer:ClearAllPoints()
        timer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4, 3)
        timer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 3)
        timer:SetHeight(5)
    end
end
GL.LayoutRollFrame = LayoutRollFrame

local function ApplyDimensions()
    if holder then
        holder:SetScale(DB().scale)
        holder:SetSize(DB().customWidth, DB().customHeight)
    end
    -- Keep preview size synced while sliding or pushing adjustments
    if GL.previewFrame and GL.previewActive then
        GL.previewFrame:SetSize(DB().customWidth, DB().customHeight)
        GL.previewFrame:SetScale(DB().scale)
    end
    for i = 1, 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            frame:SetSize(DB().customWidth, DB().customHeight)
            LayoutRollFrame(frame)
        end
    end
end



--------------------------------------------------------------------------------
-- How many people rolled Need / Greed / Pass: counted from the roll lines in chat
--------------------------------------------------------------------------------
local rolls = {}   -- rollID -> { need = {names}, greed = {names}, de = {names}, pass = {names} }

local function PatternOf(global)
    if type(global) ~= "string" then return nil end
    -- WoW Forever's lines start with a clickable [Loot] link carrying a hidden roll number
    -- ("|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s"), so numbers have to match too.
    local p = string.gsub(global, "%%%d%$", "%%")          -- "%1$s" style -> "%s"
    p = string.gsub(p, "([%^%$%(%)%.%[%]%*%+%-%?%%])", "%%%1")
    p = string.gsub(p, "%%%%s", "(.+)")
    p = string.gsub(p, "%%%%d", "%%d+")
    return p .. "$"
end

local ROLL_KINDS
local function BuildKinds()
    if ROLL_KINDS then return end
    ROLL_KINDS = {}
    local function Add(kind, other, self)
        local po, ps = PatternOf(other), PatternOf(self)
        if po then ROLL_KINDS[#ROLL_KINDS + 1] = { kind = kind, pat = po } end
        if ps then ROLL_KINDS[#ROLL_KINDS + 1] = { kind = kind, pat = ps, self = true } end
    end
    Add("need", LOOT_ROLL_NEED, LOOT_ROLL_NEED_SELF)
    Add("greed", LOOT_ROLL_GREED, LOOT_ROLL_GREED_SELF)
    Add("de", LOOT_ROLL_DISENCHANT, LOOT_ROLL_DISENCHANT_SELF)
    Add("pass", LOOT_ROLL_PASSED, LOOT_ROLL_PASSED_SELF)
end

local function RollIDForItem(link)
    local id = link and string.match(link, "item:(%d+)")
    if not id then return nil end
    for i = 1, 4 do
        local f = _G["GroupLootFrame" .. i]
        if f and f.rollID and GetLootRollItemLink then
            local l = GetLootRollItemLink(f.rollID)
            if l and string.match(l, "item:(%d+)") == id then return f.rollID, f end
        end
    end
end

function GL.RollersOf(frame, kind)
    if frame and frame.cysPreview then return frame.cysSample and frame.cysSample[kind] end
    local r = frame and frame.rollID and rolls[frame.rollID]
    return r and r[kind]
end

-- The number beside each button: grey 0 until someone picks it, then the button's colour
local function PaintCounts(frame)
    if not frame or not frame.cysBtns then return end
    local on = DB().rollCounts
    for _, def in ipairs(ROLL_BUTTONS) do
        local b = frame.cysBtns[def.key]
        local list = GL.RollersOf(frame, def.key)
        local n = list and #list or 0
        if on then
            b.cysCount:SetText(n)
            if n > 0 then b.cysCount:SetTextColor(def.color[1], def.color[2], def.color[3])
            else b.cysCount:SetTextColor(0.5, 0.5, 0.5) end
            b.cysCount:Show()
        else
            b.cysCount:Hide()
        end
    end
end
GL.PaintCounts = PaintCounts

local function OnChatLoot(_, event, msg)
    BuildKinds()
    for _, k in ipairs(ROLL_KINDS) do
        local a, b = string.match(msg, k.pat)
        if a then
            local name, link
            if k.self then name, link = UnitName("player"), a else name, link = a, b end
            -- drop any "[Loot]: " style prefix, colour codes and links in front of the name
            name = string.gsub(name, "|c%x%x%x%x%x%x%x%x", "")
            name = string.gsub(name, "|r", "")
            name = string.gsub(name, "|H.-|h(.-)|h", "%1")
            name = string.gsub(name, "^.*%]:%s*", "")
            name = string.match(name, "^%s*(.-)%s*$")
            local rollID, frame = RollIDForItem(link)
            if rollID then
                rolls[rollID] = rolls[rollID] or {}
                local r = rolls[rollID]
                r[k.kind] = r[k.kind] or {}
                table.insert(r[k.kind], name)
                PaintCounts(frame)
            end
            return
        end
    end
end

local rollEvents = CreateFrame("Frame")
rollEvents:RegisterEvent("CHAT_MSG_LOOT")
rollEvents:RegisterEvent("START_LOOT_ROLL")
rollEvents:SetScript("OnEvent", function(self, event, a1)
    if event == "START_LOOT_ROLL" then
        rolls[a1] = nil
        C_Timer.After(0.2, function()
            for i = 1, 4 do
                local f = _G["GroupLootFrame" .. i]
                if f and f.rollID == a1 then GL.RefreshRollButtons(f); PaintCounts(f) end
            end
        end)
    elseif DB().enable then
        OnChatLoot(self, event, a1)
    end
end)

local function SkinGroupLootFrame(frame)
    if not frame or frame.cysSkinned then return end
    frame.cysSkinned = true

    -- Strip default Blizzard textures
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:GetObjectType() == "Texture" then
            region:SetTexture(nil)
        end
    end

    if frame.SetBackdrop then pcall(frame.SetBackdrop, frame, nil) end
    -- Blizzard's own corner ornaments and frame art
    for _, key in ipairs({ "Border", "NineSlice", "BorderFrame" }) do
        local piece = frame[key]
        if piece and piece.SetAlpha then piece:SetAlpha(0) end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child ~= frame.Timer and child ~= frame.IconFrame and child:GetObjectType() == "Frame" and not child:IsObjectType("Button") then
            for _, r in ipairs({ child:GetRegions() }) do
                if r:GetObjectType() == "Texture" and r ~= frame.Icon then r:SetAlpha(0) end
            end
        end
    end

    -- Create CysUI Panel Background & Gold Border
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetAllPoints(frame)
    panel:SetFrameLevel(max(frame:GetFrameLevel() - 1, 0))
    W.Texture(panel, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.95 }):SetAllPoints()
    frame.cysEdges = W.Border(panel, 1, T.border, "BORDER")

    -- Restyle the Timer Bar
    local timer = frame.Timer or _G[frame:GetName() .. "Timer"]
    if timer then
        timer:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        timer:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 0.8)
        if timer.Background then timer.Background:SetAlpha(0) end
        for _, r in ipairs({ timer:GetRegions() }) do
            if r:GetObjectType() == "Texture" and r ~= timer:GetStatusBarTexture() then r:SetAlpha(0) end
        end
        local bgm = timer:CreateTexture(nil, "BACKGROUND")
        bgm:SetAllPoints(); bgm:SetColorTexture(1, 1, 1, 0.08)
        if timer.Spark then timer.Spark:SetAlpha(0) end
    end

    -- Style Item Icon
    local icon = frame.Icon or _G[frame:GetName() .. "Icon"]
    if icon then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end

    GL.MakeRollButtons(frame)

    frame:HookScript("OnShow", function(self)
        if GL.previewActive then GL.TogglePreview(false) end -- a real roll is here: the sample steps aside
        -- Blizzard's OnShow puts its dialog backdrop and corner art back on every roll
        if self.SetBackdrop then pcall(self.SetBackdrop, self, nil) end
        local n = self:GetName()
        for _, suffix in ipairs({ "Corner", "Decoration", "SlotTexture", "NameFrame" }) do
            local t = n and _G[n .. suffix]
            if t and t.SetAlpha then t:SetAlpha(0) end
        end
        GL.ColorByQuality(self)
        LayoutRollFrame(self)
        GL.RefreshRollButtons(self)
        PaintCounts(self)
        ParkBlizzardButtons(self)
        C_Timer.After(0, function() ParkBlizzardButtons(self); LayoutRollFrame(self); GL.RefreshRollButtons(self) end)
    end)
end

-- Border and timer bar take the colour of the item being rolled on (green / blue / purple...)
function GL.ColorByQuality(frame)
    if not frame or not frame.cysEdges then return end
    local c
    if DB().qualityColors and frame.rollID and GetLootRollItemInfo then
        local ok, _, _, _, quality = pcall(GetLootRollItemInfo, frame.rollID)
        c = ok and quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    end
    W.SetBorder(frame.cysEdges, c and { c.r, c.g, c.b } or T.border)
    local timer = frame.Timer or _G[frame:GetName() .. "Timer"]
    if timer then
        if c then timer:SetStatusBarColor(c.r, c.g, c.b, 0.85)
        else timer:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 0.8) end
    end
end

function GL.RecolorAll()
    for i = 1, 4 do GL.ColorByQuality(_G["GroupLootFrame" .. i]) end
end

-- Toggle function to preview Group Loot frame safely out of group
function GL.TogglePreview(forceState)
    if forceState ~= nil then
        GL.previewActive = forceState
    else
        GL.previewActive = not GL.previewActive
    end

    -- Create a dedicated mock preview frame if it doesn't exist yet
    if not GL.previewFrame then
        GL.previewFrame = CreateFrame("Frame", "CysUI_GroupLootPreviewBox", UIParent)
        
        -- Style background texture matching your UI's configuration
        GL.previewFrame.bg = GL.previewFrame:CreateTexture(nil, "BACKGROUND")
        GL.previewFrame.bg:SetAllPoints()
        GL.previewFrame.bg:SetColorTexture(unpack(T.bg))
        
        -- Sharp gold border
        GL.previewFrame.border = W.Border(GL.previewFrame, 1, T.border, "BORDER")
        
        -- Mock Item Icon
        GL.previewFrame.icon = GL.previewFrame:CreateTexture(nil, "ARTWORK")
        GL.previewFrame.icon:SetPoint("TOPLEFT", GL.previewFrame, "TOPLEFT", 6, -6)
        GL.previewFrame.icon:SetPoint("BOTTOMLEFT", GL.previewFrame, "BOTTOMLEFT", 6, 6)
        GL.previewFrame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        GL.previewFrame.icon:SetTexture("Interface\\Icons\\INV_Weapon_ShortBlade_11") -- Skinned Cavern Dagger texture
        
        -- Dynamic scale setup to maintain square proportions
        GL.previewFrame:SetScript("OnSizeChanged", function(self, width, height)
            if self.icon then
                self.icon:SetWidth(height - 12)
            end
            if self.cysBtns then GL.LayoutRollButtons(self) end
        end)

        -- The same roll buttons and counts a real roll gets, with made-up rollers
        local pf = GL.previewFrame
        pf.cysPreview = true
        pf.cysSample = { need = { "Aelric", "Dagny" }, greed = { "Brenna", "Corvin", "Fenrick" }, pass = {} }
        GL.MakeRollButtons(pf)
        GL.LayoutRollButtons(pf)

        -- Mock Text Label (Set to Blue/Rare item color text)
        pf.text = pf:CreateFontString(nil, "OVERLAY")
        pf.text:SetFont(CysUICompat.Font(), CysUICompat.FontSize(11), "OUTLINE")
        pf.text:SetPoint("LEFT", pf.icon, "RIGHT", 8, 2)
        pf.text:SetPoint("RIGHT", pf.cysBtns.need, "LEFT", -8, 0)
        pf.text:SetJustifyH("LEFT")
        pf.text:SetWordWrap(false)
        pf.text:SetText("Wristguards of Renown")
        pf.text:SetTextColor(0.0, 0.44, 0.87) -- Rare Quality Blue

        -- Mock Timer Bar simulation
        GL.previewFrame.timer = CreateFrame("StatusBar", nil, GL.previewFrame)
        GL.previewFrame.timer:SetPoint("BOTTOMLEFT", GL.previewFrame, "BOTTOMLEFT", 4, 2)
        GL.previewFrame.timer:SetPoint("BOTTOMRIGHT", GL.previewFrame, "BOTTOMRIGHT", -4, 2)
        GL.previewFrame.timer:SetHeight(4)
        GL.previewFrame.timer:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        GL.previewFrame.timer:SetStatusBarColor(unpack(T.accent))
        GL.previewFrame.timer:SetMinMaxValues(0, 100)
        GL.previewFrame.timer:SetValue(65)
    end

    if GL.previewActive then
        -- Match exact real measurements configured in options
        GL.previewFrame:SetSize(DB().customWidth, DB().customHeight)
        GL.previewFrame:SetScale(DB().scale)
        GL.previewFrame:ClearAllPoints()
        
        -- Anchor securely to your movable container link frame
        if holder then
            GL.previewFrame:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
        else
            GL.previewFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        
        GL.previewFrame:Show()
        GL.LayoutRollButtons(GL.previewFrame)
        PaintCounts(GL.previewFrame)
        CUI:Print("|cFF00FF00Group Loot Preview: ENABLED|r")
    else
        if GL.previewFrame then
            GL.previewFrame:Hide()
        end
        CUI:Print("|cFFFF9F43Group Loot Preview: DISABLED|r")
    end
end




function GL.Enable()
    if not DB().enable then return end

    -- Register Layout Movable Anchor for Group Loot (Need/Greed)
    holder = CreateFrame("Frame", "CysUI_GroupLootAnchor", UIParent)
    holder:SetSize(DB().customWidth, DB().customHeight)
    CUI:RegisterMovable(holder, "grouploot_box", "Group Loot Boxes", {
        point = "TOPLEFT", x = 16, y = -120,
        scalable = false,
        resizable = true, minW = 200, maxW = 500, minH = 40, maxH = 140,
        onResize = function(_, w, h)
            DB().customWidth, DB().customHeight = math.floor(w + 0.5), math.floor(h + 0.5)
            if GL.ApplyDims then GL.ApplyDims() end
        end,
    })
    GL.ApplyDims = ApplyDimensions
    
    ApplyDimensions()

    -- Skin existing Blizzard GroupLoot frames (1 to 4) and anchor to movable holder
    for i = 1, 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            SkinGroupLootFrame(frame)
            frame:SetSize(DB().customWidth, DB().customHeight)
            LayoutRollFrame(frame)
            
            -- Hook SetPoint directly on each frame so Blizzard can't override it
            hooksecurefunc(frame, "SetPoint", function(self)
                if self.isRepositioning or not holder then return end
                self.isRepositioning = true
                self:ClearAllPoints()
                if i == 1 then
                    self:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
                else
                    local prev = _G["GroupLootFrame" .. (i - 1)]
                    if prev then
                        self:SetPoint("BOTTOMLEFT", prev, "TOPLEFT", 0, 4)
                    end
                end
                self.isRepositioning = nil
            end)
        end
    end

    -- Hook layout updates when roll windows appear
    if hooksecurefunc and GroupLootContainer_Update then
        hooksecurefunc("GroupLootContainer_Update", function()
            if holder and not GL.previewActive then
                for i = 1, 4 do
                    local frame = _G["GroupLootFrame" .. i]
                    if frame and frame:IsShown() then
                        frame:SetSize(DB().customWidth, DB().customHeight)
                        LayoutRollFrame(frame)
                        frame:ClearAllPoints()
                        if i == 1 then
                            frame:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
                        else
                            local prev = _G["GroupLootFrame" .. (i - 1)]
                            if prev then
                                frame:SetPoint("BOTTOMLEFT", prev, "TOPLEFT", 0, 4)
                            end
                        end
                    end
                end
            end
        end)
    end
end

CUI:RegisterModule({
    key = "grouploot",
    name = "Group Loot Boxes",
    addon = "CysUI",
    desc = "Skins Blizzard's default Need/Greed roll boxes with flat gold borders.",
    onEnable = GL.Enable,
    open = function() CUI:OpenConfig("Loot") end,
})

CUI:RegisterPage("Loot", function(page)
    local db = DB()
    local width = 480

    -- the loot window (the "Items" box you click to pick up loot)
    W.Header(page, "Loot window", width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 11, T.desc)
    intro:SetPoint("TOPLEFT", 4, -32)
    intro:SetWidth(width)
    intro:SetText("Where the window with the items opens when you loot a mob or chest.")
    local skinsDB = function() return (CUI.Skins and CUI.Skins.DB) and CUI.Skins.DB() or {} end
    local lootButtons = {}
    local function PaintLoot()
        local sdb = skinsDB()
        for key, b in pairs(lootButtons) do b:SetPrimary((sdb.lootPos or "fixed") == key) end
    end
    local bx = 4
    for _, def in ipairs({ { "default", "Blizzard's spot" }, { "cursor", "At the mouse" }, { "fixed", "Fixed spot (move it)" } }) do
        local b = W.Button(page, 150, 24, def[2])
        b:SetPoint("TOPLEFT", bx, -54)
        b:SetScript("OnClick", function()
            skinsDB().lootPos = def[1]
            PaintLoot()
            if CUI.Skins and CUI.Skins.ApplyLootCursorSetting then CUI.Skins.ApplyLootCursorSetting() end
            if def[1] == "fixed" then CUI:Print("Loot window: fixed spot. Move it in /cui layout (Loot Window).") end
        end)
        lootButtons[def[1]] = b
        bx = bx + 158
    end
    PaintLoot()

    -- group loot (Need / Greed / Pass roll boxes)
    W.Header(page, "Group loot boxes", width):SetPoint("TOPLEFT", 0, -130)
    local cb = W.Checkbox(page, "Enable Group Loot Box Skin (requires /reload)", function() return db.enable end, function(on) db.enable = on end)
    cb:SetPoint("TOPLEFT", 4, -160)
    local cq = W.Checkbox(page, "Color the border and timer by item quality", function() return db.qualityColors end,
        function(on) db.qualityColors = on; GL.RecolorAll() end)
    cq:SetPoint("TOPLEFT", 4, -186)


    local previewBtn = W.Button(page, 240, 22, "Toggle group loot preview")
    previewBtn:SetPoint("TOPLEFT", 4, -250)
    previewBtn:SetScript("OnClick", function() GL.TogglePreview() end)

    W.Header(page, "Group loot size", width):SetPoint("TOPLEFT", 0, -286)
    local w = W.Stepper(page, "Box width", function() return db.customWidth end,
        function(v) db.customWidth = v; ApplyDimensions() end, 200, 500, 10, " px")
    w:SetPoint("TOPLEFT", 4, -318)
    local h = W.Stepper(page, "Box height", function() return db.customHeight end,
        function(v) db.customHeight = v; ApplyDimensions() end, 40, 150, 5, " px")
    h:SetPoint("TOPLEFT", 4, -348)
    local sc = W.Stepper(page, "Scale", function() return floor(db.scale * 100 + 0.5) end,
        function(v) db.scale = v / 100; ApplyDimensions() end, 60, 150, 5, "%")
    sc:SetPoint("TOPLEFT", 4, -378)
    local rc = W.Checkbox(page, "Show how many people picked Need, Greed and Pass beside each button", function() return db.rollCounts end,
        function(on)
            db.rollCounts = on
            ApplyDimensions()   -- the buttons spread out to make room for the numbers, or close up without them
            for i = 1, 4 do GL.PaintCounts(_G["GroupLootFrame" .. i]) end
            if GL.previewFrame then GL.LayoutRollButtons(GL.previewFrame); GL.PaintCounts(GL.previewFrame) end
        end)
    rc:SetPoint("TOPLEFT", 4, -412)
    page.contentHeight = 450
end)
