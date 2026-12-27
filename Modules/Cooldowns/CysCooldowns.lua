--------------------------------------------------------------------------------
-- Cys's Cooldowns (WoW Forever) - the Cys look for Blizzard's built-in Cooldown Manager
--
-- Stage 1: looks only. The game keeps running its own cooldown, utility and buff icons (and buff bars); this
-- gives each one the Cys look: square icon, trimmed icon art, a thin edge in the Border color, a square
-- cooldown sweep, and timer and stack numbers in the UI font at sizes you choose.
--
-- Safety: nothing here moves, sizes, shows or hides a Blizzard frame, replaces a Blizzard function or reads a
-- locked value. It only changes art on the icons (texture trim, mask, alpha, fonts) and adds our own edge on
-- top. Which spells show, where the rows sit, icon size, spacing, rows and visibility all stay in Blizzard's
-- own settings (Edit Mode and the Cooldown Manager window), so the two never fight.
-- State is kept in our own weak table, never written onto Blizzard's frames.
--------------------------------------------------------------------------------
CysUI:RegisterModule({
    key = "cooldowns", name = "Cys's Cooldowns",
    desc = "WoW Forever: gives Blizzard's Cooldown Manager (cooldown, utility and buff icons, buff bars) the Cys look - square icons with a thin edge in your Border color, and timer and stack numbers at your size.",
    open = function() CysUI:OpenConfig("Cooldown Manager") end,
    body = function()
local CUI = CysUI
local W = CUI.W
local T = W.T

CysUIDB.cooldowns = CysUIDB.cooldowns or {}
local db = CysUIDB.cooldowns
local DEFAULTS = { look = true, bars = true, timerBig = 18, timerSmall = 12, stacks = 12, gap = 2, shade = true,
    own = false, grey = true, gcd = false, tips = false, carry = false, pack = true, range = true,
    stance = false, stanceAll = false, stanceSize = 32, auraTime = true, auraSize = 12, auraStyle = "auto",
    extraAura = true, shoutAny = true, talentCheck = true, buffIdle = "full", follow = false }
for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end

local FLAT = "Interface\\Buttons\\WHITE8X8"
local OVERLAY_ATLAS = "ui-hud-cooldownmanager-iconoverlay"
local TRIM = 0.08 -- cuts the icon art's own baked-in border

-- viewer global name -> kind
local VIEWERS = {
    EssentialCooldownViewer = "big",
    UtilityCooldownViewer = "small",
    BuffIconCooldownViewer = "buff",
    BuffBarCooldownViewer = "bar",
}

-- another addon that rebuilds the Cooldown Manager is in charge when it is loaded
local function OtherManager()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded
    if loaded and loaded("EllesmereUICooldownManager") then return "EllesmereUI Cooldown Manager" end
    return nil
end

--------------------------------------------------------------------------------
-- Fonts: one font object per number kind, so a size change reaches every icon at once
--------------------------------------------------------------------------------
local fontBig = CreateFont("CysCooldownTimerBig")
local fontSmall = CreateFont("CysCooldownTimerSmall")
local fontStack = CreateFont("CysCooldownStacks")
local fontAura = CreateFont("CysCooldownAuraTime") -- buff / debuff time on Cys's own icons (small, at the top)
local fontAuraBig = CreateFont("CysCooldownAuraTimeBig") -- the same in the middle of the icon, at the bar's timer size
local fontAuraSmall = CreateFont("CysCooldownAuraTimeSmall")
local function ApplyFonts()
    fontBig:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.timerBig), "OUTLINE")
    fontSmall:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.timerSmall), "OUTLINE")
    fontStack:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.stacks), "OUTLINE")
    for _, f in ipairs({ fontBig, fontSmall, fontStack }) do
        f:SetTextColor(1, 1, 1)
        f:SetShadowColor(0, 0, 0, 1)
        f:SetShadowOffset(1, -1)
    end
    fontAura:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.auraSize), "OUTLINE")
    fontAuraBig:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.timerBig), "OUTLINE")
    fontAuraSmall:SetFont(CysUICompat.Font(), CysUICompat.FontSize(db.timerSmall), "OUTLINE")
    for _, f in ipairs({ fontAura, fontAuraBig, fontAuraSmall }) do
        f:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
        f:SetShadowColor(0, 0, 0, 1)
        f:SetShadowOffset(1, -1)
    end
end
ApplyFonts()

--------------------------------------------------------------------------------
-- One icon
--------------------------------------------------------------------------------
local done = setmetatable({}, { __mode = "k" })
local icons = setmetatable({}, { __mode = "k" }) -- item -> { holder, tex, cd, oor }: the pieces the gap setting moves

-- Gap between icons. The game packs the icons edge to edge (its own rounded ring used to hide that), and its row
-- layout is not ours to change, so the gap is made inside each icon's slot: the picture, its sweep and our edge
-- are drawn a little smaller than the slot. Half the gap on each side of every icon.
local function ApplyGap(rec)
    local i = (db.gap or 0) / 2
    local tex, holder = rec.tex, rec.holder
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", holder, "TOPLEFT", i, -i)
    tex:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -i, i)
    if rec.cd then rec.cd:ClearAllPoints(); rec.cd:SetAllPoints(tex) end
    if rec.oor then rec.oor:ClearAllPoints(); rec.oor:SetAllPoints(tex) end
end
local function ApplyGaps()
    for _, rec in pairs(icons) do pcall(ApplyGap, rec) end
end

-- The game shades an icon yellow while that ability's effect is running (your Rend on the target, a buff on you)
-- and black while it is on cooldown. It sets the color again on every update, so the yellow one is caught right
-- after and softened, or cleared when the shade is switched off. The colors are the game's fixed ones (plain
-- numbers); anything locked is left alone.
local function WatchShade(cd)
    if not cd.SetSwipeColor then return end
    local busy
    hooksecurefunc(cd, "SetSwipeColor", function(self, r, g, b)
        if busy or type(r) ~= "number" or type(b) ~= "number" then return end
        if CysUICompat.Secret(r) or CysUICompat.Secret(b) then return end
        if r > 0.9 and b > 0.3 then
            busy = true
            self:SetSwipeColor(r, g, b, db.shade and 0.3 or 0)
            busy = false
        end
    end)
end

-- holder: the frame that owns the icon's art; tex: the icon texture; above: a frame our edge must sit over
local function SquareIcon(holder, tex, above)
    for _, r in ipairs({ holder:GetRegions() }) do
        if r ~= tex and r.IsObjectType then
            if r:IsObjectType("MaskTexture") then
                if tex.RemoveMaskTexture then pcall(tex.RemoveMaskTexture, tex, r) end -- the rounded corners
            elseif r:IsObjectType("Texture") and r.GetAtlas then
                local atlas = r:GetAtlas()
                if type(atlas) == "string" and atlas:lower() == OVERLAY_ATLAS then r:SetAlpha(0) end -- the bevel ring
            end
        end
    end
    tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)

    local back = holder:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(tex)
    back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 1)

    local edge = CreateFrame("Frame", nil, holder)
    edge:SetAllPoints(tex)
    edge:SetFrameLevel(((above and above:GetFrameLevel()) or holder:GetFrameLevel()) + 1)
    W.Border(edge, 1, T.tint, "OVERLAY") -- follows the Border color setting
    return edge
end

local function StackFont(fs)
    if fs and fs.SetFontObject then fs:SetFontObject(fontStack) end
end

local function SkinItem(item, kind)
    if done[item] or not item then return end
    done[item] = true
    if kind == "bar" then
        local iconFrame = item.Icon
        local tex = iconFrame and iconFrame.Icon
        if tex then
            SquareIcon(iconFrame, tex)
            StackFont(iconFrame.Applications)
        end
        local bar = item.Bar
        if bar and db.bars then
            bar:SetStatusBarTexture(FLAT)
            local fill = bar:GetStatusBarTexture()
            if fill then
                fill:SetVertexColor(T.brand[1], T.brand[2], T.brand[3], 0.85)
            end
            if bar.BarBG then bar.BarBG:SetAlpha(0) end
            local back = bar:CreateTexture(nil, "BACKGROUND")
            back:SetAllPoints(bar)
            back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 0.85)
            local edge = CreateFrame("Frame", nil, bar)
            edge:SetAllPoints(bar)
            edge:SetFrameLevel(bar:GetFrameLevel() + 1)
            W.Border(edge, 1, T.line, "OVERLAY")
            if bar.Name then bar.Name:SetFontObject(fontSmall) end
            if bar.Duration then bar.Duration:SetFontObject(fontSmall) end
        end
        return
    end

    local tex = item.Icon
    if not (tex and tex.SetTexCoord) then return end
    local cd = item.Cooldown
    SquareIcon(item, tex, cd)
    local rec = { holder = item, tex = tex, cd = cd, oor = item.OutOfRange }
    icons[item] = rec
    pcall(ApplyGap, rec)
    if cd then
        if kind ~= "buff" then pcall(WatchShade, cd) end
        if cd.SetSwipeTexture then cd:SetSwipeTexture(FLAT) end -- a square sweep to match the square icon
        if cd.SetCountdownFont then cd:SetCountdownFont(kind == "big" and "CysCooldownTimerBig" or "CysCooldownTimerSmall") end
    end
    StackFont(item.ChargeCount and item.ChargeCount.Current)
    StackFont(item.Applications and item.Applications.Applications)
end

--------------------------------------------------------------------------------
-- Stage 2: Cys's own cooldown bars
--
-- The game's cooldown and utility rows are replaced by two bars of our own. They show the same spells in the
-- same order (still chosen in the game's Cooldown Manager), but the frames are ours: they move in Layout mode,
-- take their size, gap and row length from this page, and each spell can be hidden in stances you pick.
--
-- How it stays safe: we never move or re-parent the game's icons. We only read which cooldown sits in which
-- slot (after the game has laid its rows out), fade the game's two rows to nothing, and draw our own icons.
-- Cooldowns come from the game's own timer objects (C_Spell.GetSpellCooldownDuration), which a Cooldown frame
-- can show in combat without us ever reading a locked number.
--------------------------------------------------------------------------------
local OWN = {
    { key = "main",    name = "Main bar",    label = "Cooldowns: main",    viewer = "EssentialCooldownViewer", font = "CysCooldownTimerBig",   y = -150 },
    { key = "utility", name = "Utility bar", label = "Cooldowns: utility", viewer = "UtilityCooldownViewer",   font = "CysCooldownTimerSmall", y = -196 },
}
db.bar = db.bar or {}
db.bar.main = db.bar.main or { size = 40, perRow = 12 }
db.bar.utility = db.bar.utility or { size = 30, perRow = 12 }
-- Bars you make yourself (Your bars, New bar): db.custom = { { key = "c1", name = "Bar 3" }, ... }. A bar of your own
-- has no row in the game behind it; it only holds the spells you put on it, per class like the two above.
db.custom = db.custom or {}
local function CustomDef(c, i)
    db.bar[c.key] = db.bar[c.key] or { size = 30, perRow = 12 }
    return { key = c.key, name = c.name or ("Bar " .. (i + 2)), label = "Cooldowns: " .. (c.name or ("Bar " .. (i + 2))),
        font = "CysCooldownTimerSmall", y = -196 - 40 * i, custom = c }
end
for i, c in ipairs(db.custom) do OWN[#OWN + 1] = CustomDef(c, i) end
db.stanceHide = db.stanceHide or {} -- [spellID] = { [stance key] = true } : hidden in that stance
db.order = db.order or {} -- (0.58.7 test builds) old drag order; only used once to seed db.layout
-- Your bars, per class: db.layout[CLASS][bar key] = { spellID, ... } in your order, plus .seen = spells already
-- offered to you (so a spell you took off a bar stays off, while a newly tracked one still shows up by itself).
db.layout = db.layout or {}
local CLASS = select(2, UnitClass("player")) or "ALL"
db.layout[CLASS] = db.layout[CLASS] or {}
local mine = db.layout[CLASS]
mine.seen = mine.seen or {}
-- Bar type (bars of your own only): Cooldowns (as always) or Buffs. A Buffs bar shows a spell's icon only while
-- its buff / debuff is up, with the time left and stacks. A spell can sit on one bar of each type at once.
local function IsBuffBar(def)
    return (def and def.custom and def.custom.type == "buff") and true or false
end
-- Warrior starter (once per account, made by the first Warrior that logs in): a "Tank buffs" bar. The bar itself
-- is account-wide like every bar of your own; other classes see it empty and can fill or delete it.
if CLASS == "WARRIOR" and not db.tankStarter then
    db.tankStarter = true
    db.customSeq = (db.customSeq or 0) + 1
    local c = { key = "c" .. db.customSeq, name = "Tank buffs", type = "buff" }
    db.custom[#db.custom + 1] = c
    OWN[#OWN + 1] = CustomDef(c, #db.custom)
    mine[c.key] = { 2565, 871, 12975, 2687 } -- Shield Block, Shield Wall, Last Stand, Bloodrage
    mine.starter = c.key -- spells the game's list leaves out get added by ID on the first Compose
end
local avail = {} -- spellID -> entry: every spell you know that the game can track (these can show on a bar)
local universe = {} -- spellID -> entry: the same plus spells you have not learned yet (entry.known = false)

local Secret = CysUICompat.Secret
local ownBars = {}
local ownActive = false
local SaveOrder, Unplaced
local AddSpell, Waiting, DropWaiting
local AddExtra, DropExtra
local NewBar, DeleteBar, LayoutOwn
local AttachAuras, RefreshTargetAuras
local KnowsNow

-- which stance / form is up: the stance's own spell ID when the game gives one, else its position on the bar.
-- Dire Bear Form takes Bear Form's place when it is learned, so both count as Bear Form: rules carry on.
local SAME_FORM = { [9634] = 5487 }
for _, h in pairs(db.stanceHide) do
    if type(h) == "table" and h[9634] then h[5487] = true; h[9634] = nil end
end
local function StanceKey(i)
    if not i or i == 0 then return 0 end
    local _, _, _, spellID = GetShapeshiftFormInfo(i)
    if type(spellID) == "number" and not Secret(spellID) and spellID > 0 then return SAME_FORM[spellID] or spellID end
    return i
end
-- A stance's / form's own icon. While a form is up the game hands out a generic "active" swirl in place of its
-- art, so the real icon is remembered whenever the form is NOT up. Druid forms have their art listed as well, for
-- the first time you open this while already in a form.
local FORM_ART = {
    [5487] = "Interface\\Icons\\Ability_Racial_BearForm", [9634] = "Interface\\Icons\\Ability_Racial_BearForm",
    [768] = "Interface\\Icons\\Ability_Druid_CatForm", [1066] = "Interface\\Icons\\Ability_Druid_AquaticForm",
    [783] = "Interface\\Icons\\Ability_Druid_TravelForm", [24858] = "Interface\\Icons\\Spell_Nature_ForceOfNature",
}
db.formArt = db.formArt or {} -- [form spell ID] = icon
local function FormIcon(i)
    local icon, active, _, spellID = GetShapeshiftFormInfo(i)
    if type(spellID) ~= "number" or Secret(spellID) or spellID <= 0 then return icon end
    if icon and not Secret(icon) and not Secret(active) and not active and i ~= GetShapeshiftForm() then
        db.formArt[spellID] = icon
    end
    return db.formArt[spellID] or FORM_ART[spellID] or icon
end
local function CurrentStance()
    local i = GetShapeshiftForm and GetShapeshiftForm()
    if type(i) ~= "number" or Secret(i) then return 0 end
    return StanceKey(i)
end

--------------------------------------------------------------------------------
-- When a bar or a spell shows: rules, per class (db.layout[CLASS].rules)
--
-- .bar[bar key] and .spell[spell ID] = { forms = { [stance key] = true }, group = 1 | 2, talent = node ID,
-- name = the talent's name, tree = its talent tree, without = true }. Every part is optional; all that are set have
-- to fit. forms (bars only) lists where the bar DOES show, so a form learned later does not bring it up by itself;
-- a spell's own stance hiding stays in db.stanceHide as always. No rule = always shown.
-- If the game can't tell about a talent yet (just logged in), the icon shows: only a clear no hides it.
--------------------------------------------------------------------------------
mine.rules = mine.rules or {}
mine.rules.bar = mine.rules.bar or {}
mine.rules.spell = mine.rules.spell or {}
local RULES = { have = {}, tries = 0 } -- have[node ID] = true / false, kept until your talents change
function RULES.Config()
    if not (C_Traits and C_Traits.GetNodeInfo and C_ClassTalents and C_ClassTalents.GetActiveConfigID) then return end
    local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
    if ok and type(id) == "number" and not Secret(id) then return id end
end
function RULES.Group()
    return CUI.ActiveTalentGroup and CUI.ActiveTalentGroup() or 1
end
-- look at the talents again. Points set in the talents window but not applied yet don't count.
function RULES.Fresh()
    local cfg = RULES.Config()
    if cfg and cfg == RULES.cfg and C_Traits.ConfigHasStagedChanges then
        local ok, staged = pcall(C_Traits.ConfigHasStagedChanges, cfg)
        if ok and staged == true then return end
    end
    RULES.cfg, RULES.unread = cfg, nil
    wipe(RULES.have)
end
function RULES.Has(node)
    local got = RULES.have[node]
    if got ~= nil then return got end
    local cfg = RULES.Config()
    local ok, info = pcall(function() return cfg and C_Traits.GetNodeInfo(cfg, node) end)
    if not ok or type(info) ~= "table" or info.ID == 0 or type(info.ranksPurchased) ~= "number" or Secret(info.ranksPurchased) then
        RULES.unread = true
        return nil
    end
    got = info.ranksPurchased > 0
    RULES.have[node] = got
    return got
end
-- the talent part of a rule: which of your two talent sets is on, and the chosen talent
function RULES.Talents(rule)
    if not rule then return true end
    if rule.group and rule.group ~= RULES.Group() then return false end
    if rule.talent then
        local has = RULES.Has(rule.talent)
        if has ~= nil and has == (rule.without == true) then return false end
    end
    return true
end
function RULES.Bar(key, stance)
    local rule = mine.rules.bar[key]
    if not rule then return true end
    if rule.forms and not rule.forms[stance] then return false end
    return RULES.Talents(rule)
end
-- your talent trees for the settings page: { { id, name, points, list = { { id, name, icon, has } } } }
function RULES.Trees()
    local cfg = RULES.Config()
    local trees, byID = {}, {}
    pcall(function()
        local tree = cfg and C_Traits.GetConfigInfo(cfg).treeIDs[1]
        if not tree then return end
        for _, d in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(tree) or {}) do
            local t = { id = d.groupID, name = d.displayName or "?", order = d.orderIndex or 0, points = 0, list = {} }
            trees[#trees + 1] = t
            byID[d.groupID] = t
        end
        table.sort(trees, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
        for _, node in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
            local info = C_Traits.GetNodeInfo(cfg, node)
            local t
            for _, g in ipairs(info and info.isVisible and (info.maxRanks or 0) > 0 and info.groupIDs or {}) do t = t or byID[g] end
            local entry = t and info.entryIDs and info.entryIDs[1] and C_Traits.GetEntryInfo(cfg, info.entryIDs[1])
            local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
            if def then
                local spell = def.spellID or def.overriddenSpellID
                local name = def.overrideName or (spell and C_Spell.GetSpellName(spell))
                if name then
                    t.points = t.points + (info.ranksPurchased or 0)
                    t.list[#t.list + 1] = { id = node, name = name, has = (info.ranksPurchased or 0) > 0,
                        icon = def.overrideIcon or (spell and C_Spell.GetSpellTexture(spell)) or 134400 }
                end
            end
        end
        for _, t in ipairs(trees) do
            table.sort(t.list, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.id < b.id end)
        end
    end)
    return trees
end

-- Item use effects (trinkets, other on-use gear, bag items). Their spell carries a stand-in icon (often a
-- cogwheel) and no cooldown of its own: the cooldown sits on the item. So a spell that is the use effect of an
-- item you carry shows that item's icon and the item's cooldown instead. Equipped items win over bag items.
local itemBySpell, itemsDirty = {}, true
local function ItemSpell(itemID)
    if type(itemID) ~= "number" or not (C_Item and C_Item.GetItemSpell) then return end
    local ok, _, spell = pcall(C_Item.GetItemSpell, itemID)
    if ok and type(spell) == "number" and not Secret(spell) then return spell end
end
local function ScanItems()
    itemsDirty = false
    wipe(itemBySpell)
    for slot = 1, 19 do
        local ok, id = pcall(GetInventoryItemID, "player", slot)
        local spell = ok and ItemSpell(id)
        if spell and not itemBySpell[spell] then itemBySpell[spell] = id end
    end
    if C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemID then
        for bag = 0, 4 do
            local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
            for slot = 1, (ok and type(n) == "number" and n) or 0 do
                local ok2, id = pcall(C_Container.GetContainerItemID, bag, slot)
                local spell = ok2 and ItemSpell(id)
                if spell and not itemBySpell[spell] then itemBySpell[spell] = id end
            end
        end
    end
    db.itemOf = db.itemOf or {} -- remembered, so an item you are not carrying still shows its own icon
    for spell, id in pairs(itemBySpell) do db.itemOf[spell] = id end
end
local function ItemOf(e)
    if not e then return end
    if itemsDirty then ScanItems() end
    local mem = db.itemOf or {}
    return itemBySpell[e.spell] or itemBySpell[e.base] or mem[e.spell] or mem[e.base]
end
local function EntryIcon(e)
    local item = ItemOf(e)
    local icon = item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(item)
    return icon or C_Spell.GetSpellTexture(e.spell)
end
local function EntryName(e)
    local item = ItemOf(e)
    local name = item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)
    return name or C_Spell.GetSpellName(e.spell)
end
local function ItemCooldown(item)
    local fn = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
    if not fn then return end
    local ok, start, dur = pcall(fn, item)
    if ok and type(start) == "number" and type(dur) == "number" and not Secret(start) and not Secret(dur) then return start, dur end
end
local function ItemCount(item)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, n = pcall(fn, item)
    if ok and type(n) == "number" and not Secret(n) then return n end
    return 0
end

local function MakeIcon(bar)
    local f = CreateFrame("Frame", nil, bar.holder)
    f.back = f:CreateTexture(nil, "BACKGROUND")
    f.back:SetAllPoints()
    f.back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 1)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints()
    f.tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
    f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.cd:SetAllPoints()
    f.cd:SetDrawEdge(false)
    f.cd:SetSwipeTexture(FLAT)
    f.cd:SetSwipeColor(0, 0, 0, 0.7)
    f.cd:SetHideCountdownNumbers(false)
    if f.cd.SetCountdownFont then f.cd:SetCountdownFont(bar.def.font) end
    -- the same cooldown as numbers only, used when a buff / debuff time takes the middle of the icon (AttachAuras)
    f.num = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.num:SetAllPoints()
    f.num:SetDrawEdge(false)
    f.num:SetDrawSwipe(false)
    if f.num.SetDrawBling then f.num:SetDrawBling(false) end
    f.num:SetHideCountdownNumbers(false)
    if f.num.SetCountdownFont then f.num:SetCountdownFont(bar.def.font) end
    f.num:Hide()
    local top = CreateFrame("Frame", nil, f)
    top:SetAllPoints()
    top:SetFrameLevel(f.cd:GetFrameLevel() + 1)
    W.Border(top, 1, T.tint, "OVERLAY")
    f.top = top
    f.count = top:CreateFontString(nil, "OVERLAY")
    f.count:SetFontObject(fontStack)
    f.count:SetPoint("BOTTOMRIGHT", -2, 2)
    f:SetScript("OnEnter", function(self)
        if not (db.tips and self.entry) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local item = ItemOf(self.entry)
        if item and GameTooltip.SetItemByID then pcall(GameTooltip.SetItemByID, GameTooltip, item)
        elseif GameTooltip.SetSpellByID then pcall(GameTooltip.SetSpellByID, GameTooltip, self.entry.spell) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return f
end

-- Range. The game tells us when a spell goes in or out of range of the current target, once we ask it to watch
-- that spell (the same service its own cooldown rows use). Nothing is polled.
local rangeWatched, outOfRange = {}, {}
local function WatchRange(spell)
    if rangeWatched[spell] or not (C_Spell.EnableSpellRangeCheck and C_Spell.IsSpellInRange) then return end
    rangeWatched[spell] = true
    local ok, has = pcall(C_Spell.SpellHasRange, spell)
    if not ok or Secret(has) or not has then return end
    pcall(C_Spell.EnableSpellRangeCheck, spell, true) -- never switched off again: the game's own rows share it
    local ok2, inRange = pcall(C_Spell.IsSpellInRange, spell)
    outOfRange[spell] = ok2 and not Secret(inRange) and inRange == false or nil
end
local function RecheckRange()
    for spell in pairs(rangeWatched) do
        local ok, inRange = pcall(C_Spell.IsSpellInRange, spell)
        outOfRange[spell] = ok and not Secret(inRange) and inRange == false or nil
    end
end

-- one icon's picture, cooldown, count and usable tint. Every game answer that could be locked goes straight
-- into a widget (or through pcall); none is compared or used in math here.
-- an item's use effect: the item's icon, the item's cooldown (plain numbers, never locked), how many you carry
local function UpdateItemIcon(f, e, item)
    local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(item)
    if icon then f.tex:SetTexture(icon) end
    local start, dur = ItemCooldown(item)
    local running = start and start > 0 and dur > 0
    local real = running and dur > 1.5 -- longer than a global cooldown
    if running and (real or db.gcd) then f.cd:SetCooldown(start, dur) else f.cd:Clear() end
    f.tex:SetDesaturation((db.grey and real) and 1 or 0)
    local n = ItemCount(item)
    f.count:SetText(n > 1 and n or "")
    if n == 0 then f.tex:SetVertexColor(0.45, 0.45, 0.45) else f.tex:SetVertexColor(1, 1, 1) end
    if f.midAura then
        if real then pcall(f.num.SetCooldown, f.num, start, dur) else pcall(f.num.Clear, f.num) end
    end
end

local function UpdateIcon(f)
    local e = f.entry
    if not e then return end
    if e.buff then
        -- a buff or debuff added by ID: no cooldown of its own. While the effect is down the picture shows as set in
        -- "Buffs added by ID while not up" (full color, faded or dim); while it is up the game's aura slot
        -- (AttachAuras) lays a full-color copy over it with the time left.
        local tex = C_Spell.GetSpellTexture(e.spell)
        if tex then f.tex:SetTexture(tex) end
        f.cd:Clear()
        f.count:SetText("")
        local idle = db.buffIdle
        if idle == "dim" then
            f.tex:SetDesaturation(1)
            f.tex:SetVertexColor(0.55, 0.55, 0.55)
            f.tex:SetAlpha(1)
        else
            f.tex:SetDesaturation(0)
            f.tex:SetVertexColor(1, 1, 1)
            f.tex:SetAlpha(idle == "faded" and 0.4 or 1)
        end
        if f.midAura then pcall(f.num.Clear, f.num) end
        return
    end
    f.tex:SetAlpha(1) -- (a buff added by ID may have faded this icon before it was reused)
    local item = ItemOf(e)
    if item then return UpdateItemIcon(f, e, item) end
    local spell = e.spell
    local tex = C_Spell.GetSpellTexture(spell)
    if tex then f.tex:SetTexture(tex) end

    local dur
    if e.charges and C_Spell.GetSpellChargeDuration then dur = C_Spell.GetSpellChargeDuration(spell) end
    if not dur and C_Spell.GetSpellCooldownDuration then dur = C_Spell.GetSpellCooldownDuration(spell, not db.gcd) end
    if dur and f.cd.SetCooldownFromDurationObject then
        pcall(f.cd.SetCooldownFromDurationObject, f.cd, dur, true)
    else
        f.cd:Clear()
    end

    -- grey while it is really on cooldown (the global cooldown is left out of the timer above unless switched on)
    -- The global cooldown never counts as "on cooldown" here, also when its sweep is switched on: that is asked
    -- for separately, so a bar full of ready abilities does not go grey on every global cooldown.
    local real = dur
    if db.gcd and dur and not e.charges then real = C_Spell.GetSpellCooldownDuration(spell, true) end
    local greyed, desat = false, 0
    if db.grey and real and not e.charges and C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean then
        local ok, zero = pcall(real.IsZero, real)
        if ok then
            local ok2, v = pcall(C_CurveUtil.EvaluateColorValueFromBoolean, zero, 0, 1)
            if ok2 and pcall(f.tex.SetDesaturation, f.tex, v) then greyed = true; desat = v end
        end
    end
    if not greyed then f.tex:SetDesaturation(0) end

    if e.charges and C_Spell.GetSpellDisplayCount then
        local ok, text = pcall(C_Spell.GetSpellDisplayCount, spell)
        if ok then pcall(f.count.SetText, f.count, text) else f.count:SetText("") end
    else
        f.count:SetText("")
    end

    local r, g, b = 1, 1, 1
    WatchRange(spell)
    if db.range and (outOfRange[spell] or outOfRange[e.base]) then
        r, g, b = 0.9, 0.2, 0.2 -- target out of range for this spell
    elseif C_Spell.IsSpellUsable then
        local ok, usable, noPower = pcall(C_Spell.IsSpellUsable, spell)
        if ok and not Secret(usable) and not Secret(noPower) then
            if noPower then r, g, b = 0.45, 0.45, 1
            elseif usable == false then r, g, b = 0.45, 0.45, 0.45 end
        end
    end
    f.tex:SetVertexColor(r, g, b)

    -- buff / debuff time in the middle: the cooldown's number lives in its own layer under the effect's slot (see
    -- AttachAuras), so it is fed here alongside the sweep
    if f.midAura then
        if not (dur and f.num.SetCooldownFromDurationObject and pcall(f.num.SetCooldownFromDurationObject, f.num, dur, true)) then
            pcall(f.num.Clear, f.num)
        end
    end
end

local BUFFS = {} -- the row of a Buffs bar (see "A Buffs bar's row" below)
-- Warlock: a Curse or Bane on a bar shows the one picked on the Curse / Bane button (CysWarlock.lua). Several Curses
-- on one bar share the spot of the first. Buffs bars don't need it: they only show what is up.
local FOLLOW = { made = {} }
function FOLLOW.Pick(e) -- "curse" / "bane" and the entry to show instead, or nil
    local p = db.follow and CUI.WarlockPicks
    if not p then return end
    local ok, name = pcall(C_Spell.GetSpellName, e.spell)
    local kind = ok and p.Kind(name)
    local id = kind and p.Now(kind)
    if id then return kind, FOLLOW.Entry(id) end
end

local function LayoutBar(bar)
    local set = db.bar[bar.def.key]
    local size, gap = set.size, db.gap or 0
    local perRow = max(1, set.perRow)
    local stance = CurrentStance()
    local buffBar = IsBuffBar(bar.def)
    local off = not RULES.Bar(bar.def.key, stance) -- the whole bar is off right now (its own rule)
    local rules = mine.rules.spell
    local lit = buffBar and not off and {} or nil -- a Buffs bar: which of its spells may show right now
    local shown = 0
    local spot = {} -- Curse / Bane that already has its spot on this bar
    for _, e in ipairs(bar.list) do
        local hide = db.stanceHide[e.base]
        local kind, picked
        if not buffBar then kind, picked = FOLLOW.Pick(e) end
        if not (hide and hide[stance]) and RULES.Talents(rules[e.base]) and not (kind and spot[kind]) then
            if kind then spot[kind] = true end
            shown = shown + 1
            if lit then
                lit[e.base] = true
            elseif not off then
                local f = bar.icons[shown]
                if not f then f = MakeIcon(bar); bar.icons[shown] = f end
                f.entry, f.follow = picked or e, kind
            end
        end
    end
    -- a bar that is off keeps its size, so whatever lines up with it (resource bar, swing timer) stays put
    local live = (off or buffBar) and 0 or shown -- (a Buffs bar has no icons of ours: the game draws its row)
    for i = live + 1, #bar.icons do bar.icons[i]:Hide(); bar.icons[i].entry = nil end

    local cols = math.min(max(shown, 1), perRow)
    local rows = max(1, math.ceil(shown / perRow))
    local w = cols * size + (cols - 1) * gap
    -- the widest this bar gets in any of your stances / forms: the player and target frames keep clear of that
    -- width, since they can't slide aside in a fight when a stance swap makes the bar wider
    local most = shown
    local nForms = GetNumShapeshiftForms and GetNumShapeshiftForms()
    if type(nForms) == "number" and not Secret(nForms) and nForms > 0 then
        local keys = {}
        if select(2, UnitClass("player")) ~= "WARRIOR" then keys[1] = 0 end -- warriors are always in a stance
        for i = 1, nForms do keys[#keys + 1] = StanceKey(i) end
        for _, k in ipairs(keys) do
            local n = 0
            for _, e in ipairs(bar.list) do
                local hide = db.stanceHide[e.base]
                if not (hide and hide[k]) and RULES.Talents(rules[e.base]) then n = n + 1 end
            end
            if n > most then most = n end
        end
    end
    local mostCols = math.min(max(most, 1), perRow)
    bar.holder.cysMaxW = max(w, mostCols * size + (mostCols - 1) * gap)
    bar.holder:SetSize(w, rows * size + (rows - 1) * gap)
    for i = 1, live do
        local f = bar.icons[i]
        local row = math.floor((i - 1) / perRow)
        local col = (i - 1) % perRow
        local inRow = math.min(perRow, shown - row * perRow)
        local rowW = inRow * size + (inRow - 1) * gap
        f:SetSize(size, size)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", bar.holder, "TOPLEFT", (w - rowW) / 2 + col * (size + gap), -row * (size + gap)) -- short rows sit centered
        f:SetMouseClickEnabled(false)
        f:SetMouseMotionEnabled(db.tips and true or false)
        f:Show()
        UpdateIcon(f)
    end
    AttachAuras(bar, live, size)
    BUFFS.Row(bar, lit, size, gap, perRow)
    CUI:ApplyLayout("cooldowns_" .. bar.def.key) -- the Layout mode box follows the bar's size
end

-- the Buffs bars: { holder = its spot (never moves), inner = the frame its row hangs on }. The Druid's bleed bars hang
-- the inner frame on themselves, so the game pushes the icons up (CysResource.lua). The game's own tracked buff row
-- can't do this: its icons may not be anchored to anything that hangs on an aura container.
function CUI.CooldownBuffRows()
    local rows = {}
    for _, bar in ipairs(ownBars) do
        if bar.row and bar.row.perch then rows[#rows + 1] = { holder = bar.holder, inner = bar.row.perch } end
    end
    return rows
end

function LayoutOwn()
    for _, bar in ipairs(ownBars) do LayoutBar(bar) end
    -- the player / target frames keep clear of these bars: have them look again (they wait out a fight themselves)
    local uf = CUI.UnitFrames
    if uf and uf.QueueKeepClear and uf.frames and next(uf.frames) then uf.QueueKeepClear() end
end

--------------------------------------------------------------------------------
-- Buff / debuff time on Cys's own icons
--
-- While an ability's own effect is running (your Rend on the target, Battle Shout on you) the icon shows how long
-- is left: a small gold number at the top and a thin gold line draining along the bottom. The cooldown keeps the
-- middle of the icon, so the two never fight for the same spot.
--
-- Addons can't read buffs or debuffs in combat, so the game draws these itself: each icon that has an effect gets
-- a tiny one-slot aura container (the game's own widget) limited to that ability's spells. It only shows your own
-- effects: helpful ones on you, harmful ones on your target. We never read a value from it.
--------------------------------------------------------------------------------
local auraHosts = {} -- [bar key .. ":" .. base spell] = { frame, size, bar, containers } (one per icon, also when a spell is on two bars)
-- Classic ranks are separate spells: the effect on a unit carries the rank you cast, which may not be the one the
-- game lists (Demoralizing Shout rank 1 vs the rank you know). Add your highest known rank of the same name.
local function AddRanks(ids, id)
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if not ok or type(name) ~= "string" or Secret(name) then return end
    local ok2, info = pcall(C_Spell.GetSpellInfo, name)
    if ok2 and type(info) == "table" and type(info.spellID) == "number" and not Secret(info.spellID) then ids[info.spellID] = true end
end
-- Group buffs that count from anyone: another Warrior's Battle Shout lights your Battle Shout icon too.
-- Every rank is listed, since the other Warrior's rank may not be yours. Matched by name (any rank, any language).
local ANYONE = {
    { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, -- Battle Shout
}
local anyoneName = {} -- [spell name] = list of rank IDs
for _, ranks in ipairs(ANYONE) do
    local ok, name = pcall(C_Spell.GetSpellName, ranks[1])
    if ok and type(name) == "string" then anyoneName[name] = ranks end
end
local function AnyoneRanks(id)
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if not ok or type(name) ~= "string" or Secret(name) then return nil end
    return anyoneName[name]
end
-- abilities whose buff is a spell of its own (not always in the game's linked list)
local LINK = { [2687] = { 29131 }, [12975] = { 12976 }, -- Bloodrage, Last Stand
    [16280] = { 16257, 16277, 16278, 16279 } } -- a Shaman's Flurry: one buff per talent rank
local function AuraIDs(info, base, spell)
    local ids, n = {}, 0
    for _, x in ipairs(LINK[base] or {}) do ids[x] = true end
    if type(info.linkedSpellIDs) == "table" then
        for _, id in ipairs(info.linkedSpellIDs) do
            if type(id) == "number" and not Secret(id) then ids[id] = true; n = n + 1 end
        end
    end
    -- (the game's "no effect" flag is not trusted: Demoralizing Shout carries it. An empty slot costs nothing.)
    ids[base] = true
    ids[spell] = true
    AddRanks(ids, base)
    local units
    if info.selfAura == true then units = { "player" } elseif info.selfAura == false then units = { "target" } else units = { "player", "target" } end
    local anyone = false
    local ranks = db.shoutAny and info.selfAura ~= false and AnyoneRanks(base)
    if ranks then
        for _, id in ipairs(ranks) do ids[id] = true end
        anyone = true -- a buff on you from anyone (not only your own cast)
    end
    return { ids = ids, units = units, anyone = anyone }
end
function FOLLOW.Entry(id)
    local e = FOLLOW.made[id]
    if not e then
        e = { base = id, spell = id, known = true, key = "follow" .. id, aura = AuraIDs({ selfAura = false }, id, id) }
        FOLLOW.made[id] = e
    end
    return e
end
-- One slot. Everything in it is built here, once: after the game adopts the slot an addon may no longer touch it
-- or anything inside it, so nothing below is ever updated from our side - the game drives it all.
-- mid = the time takes the middle of the icon: the slot then carries an opaque copy of the ability's picture,
-- which hides the cooldown's number underneath while the effect runs (see AttachAuras for the layers).
local function AuraButton(size, mid, host, font, boxed)
    return function(button)
        pcall(button.SetSize, button, size, size) -- the group layout only spaces the slot, it never sizes it
        pcall(button.EnableMouse, button, false)
        local level = button:GetFrameLevel()
        host.delta = host.delta or (level - host.frame:GetFrameLevel()) -- how far below the host the slot sits
        if mid then
            local tex = button:CreateTexture(nil, "ARTWORK")
            tex:SetPoint("TOPLEFT", 1, -1) -- one pixel in, so the icon's own edge stays visible around it
            tex:SetPoint("BOTTOMRIGHT", -1, 1)
            tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
            if not (button.SetIcon and pcall(button.SetIcon, button, tex)) then tex:Hide() end
        end
        local top = CreateFrame("Frame", nil, button) -- two levels up: the icon's cooldown sweep is slipped in between
        top:SetAllPoints()
        top:SetFrameLevel(level + 2)
        if boxed then
            -- a Buffs bar: the slot is the whole icon (ours stays empty), so it carries the backing and the edge too
            local back = button:CreateTexture(nil, "BACKGROUND")
            back:SetAllPoints()
            back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 1)
            W.Border(top, 1, T.tint, "OVERLAY")
        end
        local line = CreateFrame("StatusBar", nil, top)
        line:SetPoint("BOTTOMLEFT", 1, 1)
        line:SetPoint("BOTTOMRIGHT", -1, 1)
        line:SetHeight(max(2, math.floor(size / 12)))
        line:SetStatusBarTexture(FLAT)
        line:SetStatusBarColor(T.accent[1], T.accent[2], T.accent[3], 1)
        local under = line:CreateTexture(nil, "BACKGROUND")
        under:SetAllPoints()
        under:SetColorTexture(0, 0, 0, 0.85)
        local left = top:CreateFontString(nil, "OVERLAY")
        left:SetFontObject(mid and font or fontAura)
        if mid then left:SetPoint("CENTER", 0, 0) else left:SetPoint("TOP", 0, -2) end
        local stacks = top:CreateFontString(nil, "OVERLAY")
        stacks:SetFontObject(fontStack)
        if mid then stacks:SetPoint("BOTTOMRIGHT", -2, 5) else stacks:SetPoint("BOTTOMLEFT", 2, 5) end
        local dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
        if not (button.SetDurationBar and pcall(button.SetDurationBar, button, line, { direction = dir })) then line:Hide() end
        if not (button.SetDurationText and pcall(button.SetDurationText, button, left, {})) then left:Hide() end
        if not (button.SetApplicationCount and pcall(button.SetApplicationCount, button, stacks, {})) then stacks:Hide() end
    end
end
local function AuraContainer(host, unit, ids, size, init, anyone)
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, host, "CustomAuraContainerTemplate")
    if not ok or not c then return nil end
    c:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0) -- placed and sized before any group, so it can draw at once
    c:SetSize(1, 1)
    local dirs = AnchorUtil and AnchorUtil.FlowDirection
    pcall(c.SetFlowLayoutAnchorPoint, c, "TOPLEFT")
    if dirs then pcall(c.SetFlowLayoutGrowthDirection, c, dirs.Right, dirs.Down) end
    local okG, err = pcall(c.AddAuraGroup, c, "cys", unit == "player" and (anyone and "HELPFUL" or "HELPFUL|PLAYER") or "HARMFUL|PLAYER", {
        maxFrameCount = 1,
        initializeFrame = init,
        candidateFilters = { includeSpellIDs = ids },
        layout = { elementWidth = size, elementHeight = size, elementSpacing = 0, lineSpacing = 0 },
    })
    if not okG then
        CysUICompat.errors[#CysUICompat.errors + 1] = "Cooldown aura time: " .. tostring(err)
        c:Hide()
        return nil
    end
    pcall(c.SetEnabled, c, true) -- a new container reads nothing until it is switched on
    pcall(c.SetUnit, c, unit)
    pcall(c.UpdateAllAuras, c)
    c.cysUnit = unit
    return c
end
local function AuraHost(e, aura, size, mid, font, key)
    local h = auraHosts[key]
    local anyone = aura.anyone == true
    if h and h.size == size and h.mid == mid and h.anyone == anyone then return h end
    if h then -- icon size or style changed: the slot is rebuilt
        for _, c in ipairs(h.containers) do pcall(c.SetEnabled, c, false); c:Hide() end
        h.frame:Hide()
    end
    h = { size = size, mid = mid, anyone = anyone, containers = {}, frame = CreateFrame("Frame", nil, UIParent) }
    auraHosts[key] = h
    local init = AuraButton(size, mid, h, font)
    for _, unit in ipairs(aura.units) do
        local c = AuraContainer(h.frame, unit, aura.ids, size, init, anyone and unit == "player")
        if c then h.containers[#h.containers + 1] = c end
    end
    return h
end
function AttachAuras(bar, shown, size)
    local can = CysUICompat.HasAuraContainers and CysUICompat.HasAuraContainers()
    -- where the time goes: in the middle on small icons (no room for two numbers), at the top on big ones
    local mid = db.auraStyle == "middle" or (db.auraStyle ~= "top" and size < 36)
    local font = bar.def.font == "CysCooldownTimerBig" and fontAuraBig or fontAuraSmall
    local used = {}
    for i = 1, shown do
        local f = bar.icons[i]
        local e = f.entry
        local base = f:GetFrameLevel()
        local h
        -- a buff / debuff added by ID is only its effect: always shown, always in the middle (the lit picture)
        local m = mid or (e and e.buff and true)
        if can and e and e.aura and (db.auraTime or e.buff) then
            local ok, host = pcall(AuraHost, e, e.aura, size, m, font, bar.def.key .. ":" .. (e.key or e.base))
            if ok and host then h = host end
        end
        if h then
            used[h] = true
            h.bar = bar
            h.frame:SetParent(f)
            h.frame:ClearAllPoints()
            h.frame:SetAllPoints(f)
        end
        if h and m and h.delta then
            -- Layers, bottom to top: picture, the cooldown's number, the effect's slot (an opaque copy of the
            -- picture, so the number is hidden while the effect runs), the cooldown's sweep, the effect's time
            -- and gold line, the icon's edge. The slot itself is the game's; only our own frames are ordered here.
            local slot = base + 2 + h.delta
            f.num:SetFrameLevel(base + 1)
            f.num:Show()
            h.frame:SetFrameLevel(base + 2)
            f.cd:SetFrameLevel(slot + 1)
            f.cd:SetHideCountdownNumbers(true)
            f.top:SetFrameLevel(slot + 3)
            f.midAura = true
            h.frame:Show()
            UpdateIcon(f)
        else
            f.midAura = nil
            f.num:Hide()
            f.cd:SetFrameLevel(base + 1)
            f.cd:SetHideCountdownNumbers(false)
            f.top:SetFrameLevel(base + 2)
            if h then
                h.frame:SetFrameLevel(base + 8)
                h.frame:Show()
            end
        end
    end
    -- the other Curses / Banes get their slot ready now, so a new pick in a fight only has to show it
    if can and db.auraTime and not InCombatLockdown() then
        for i = 1, shown do
            local f = bar.icons[i]
            for _, id in ipairs(f.follow and CUI.WarlockPicks.All(f.follow) or {}) do
                local e = FOLLOW.Entry(id)
                local ok, h = pcall(AuraHost, e, e.aura, size, mid or nil, font, bar.def.key .. ":" .. e.key) -- (nil, not false: as above)
                if ok and h and not used[h] then
                    h.bar = bar
                    h.frame:SetParent(f)
                    h.frame:ClearAllPoints()
                    h.frame:SetAllPoints(f)
                end
            end
        end
    end
    for _, h in pairs(auraHosts) do
        if h.bar == bar and not used[h] then h.frame:Hide() end
    end
end
function RefreshTargetAuras()
    for _, h in pairs(auraHosts) do
        for _, c in ipairs(h.containers) do
            if c.cysUnit == "target" then pcall(c.UpdateAllAuras, c) end
        end
    end
    for _, bar in ipairs(ownBars) do
        local c = bar.row and bar.row.target
        if c then pcall(c.UpdateAllAuras, c) end
    end
end

--------------------------------------------------------------------------------
-- A Buffs bar's row
--
-- The effects that are up sit side by side, centered on the bar, in your order, and close up when one runs out.
-- Only the game knows what is up in a fight, so it does the placing: one aura container for the whole bar with one
-- group per spell. A group with nothing in it takes no room, and the container is always exactly as wide as what
-- it shows, so hanging it by its top middle keeps the row centered. Effects on your target (if the bar has any)
-- are a second container right after the first: one container can only watch one unit.
--------------------------------------------------------------------------------
function BUFFS.Aura(e)
    if e.aura then return e.aura end
    e.buffAura = e.buffAura or AuraIDs({}, e.base, e.spell) -- added by ID: its effect shows here all the same
    return e.buffAura
end
function BUFFS.Switch(h, on)
    for _, unit in ipairs({ "player", "target" }) do
        local c = h[unit]
        if c then
            pcall(c.SetEnabled, c, on)
            if on then pcall(c.UpdateAllAuras, c) end
        end
    end
    h.frame:SetShown(on)
end
function BUFFS.Build(bar, size, gap, perRow)
    local h = { frame = CreateFrame("Frame", nil, bar.holder), on = {} }
    h.frame:SetAllPoints(bar.holder)
    if CLASS == "DRUID" then
        -- what the bleed bars push up. The game only lets a frame hang on an aura container when it is made from this
        -- template, and only lets a container hang on such a frame once it has a group: so the row moves over to it last.
        local okP, perch = pcall(CreateFrame, "Frame", nil, h.frame, "DisableUntrustedLayoutScriptsTemplate")
        if okP and perch then
            perch:SetAllPoints(bar.holder)
            h.perch = perch
        end
    end
    local init = AuraButton(size, true, h, bar.def.font == "CysCooldownTimerBig" and fontAuraBig or fontAuraSmall, true)
    local dirs = AnchorUtil and AnchorUtil.FlowDirection
    for _, unit in ipairs({ "player", "target" }) do
        local c
        for i, e in ipairs(bar.list) do
            local aura = BUFFS.Aura(e)
            local fits = false
            for _, u in ipairs(aura.units) do fits = fits or u == unit end
            if fits then
                if not c then
                    local ok, made = pcall(CreateFrame, "AuraContainer", nil, h.frame, "CustomAuraContainerTemplate")
                    if not ok or not made then break end
                    c = made
                    -- placed and sized before any group, so it can draw at once
                    if h.player then c:SetPoint("TOPLEFT", h.frame, "TOP", 0, 0) else c:SetPoint("TOP", h.frame, "TOP", 0, 0) end
                    c:SetSize(1, 1)
                    pcall(c.SetFlowLayoutAnchorPoint, c, "TOPLEFT")
                    if dirs then pcall(c.SetFlowLayoutGrowthDirection, c, dirs.Right, dirs.Down) end
                    pcall(c.SetFlowLayoutMaximumLineSize, c, perRow * size + (perRow - 1) * gap)
                end
                local ok, err = pcall(c.AddAuraGroup, c, "s" .. e.base,
                    unit == "player" and (aura.anyone and "HELPFUL" or "HELPFUL|PLAYER") or "HARMFUL|PLAYER", {
                    maxFrameCount = 1,
                    initializeFrame = init,
                    candidateFilters = { includeSpellIDs = aura.ids },
                    layout = { elementWidth = size, elementHeight = size, elementSpacing = 0, lineSpacing = gap, groupSpacing = gap, layoutIndex = i },
                })
                if not ok then CysUICompat.errors[#CysUICompat.errors + 1] = "Cooldown buff row: " .. tostring(err) end
            end
        end
        if c then
            h[unit] = c
            pcall(c.SetEnabled, c, true) -- a new container reads nothing until it is switched on
            pcall(c.SetUnit, c, unit)
            if h.perch and not (unit == "target" and h.player) then
                c:ClearAllPoints()
                if not pcall(c.SetPoint, c, "TOP", h.perch, "TOP", 0, 0) then
                    c:SetPoint("TOP", h.frame, "TOP", 0, 0)
                    h.perch = nil
                end
            end
            -- right after your own buffs (if the game says no, it stays at the middle of the bar)
            if unit == "target" and h.player then pcall(c.SetPoint, c, "TOPLEFT", h.player, "TOPRIGHT", gap, 0) end
            pcall(c.UpdateAllAuras, c)
        end
    end
    return h
end
-- lit = { [spell ID] = true } for the spells that may show now (stance, talents), nil = no row at all.
-- A row is kept per set of spells and size, since the game never lets go of one; changing back reuses it.
function BUFFS.Row(bar, lit, size, gap, perRow)
    local h
    if lit and #bar.list > 0 and CysUICompat.HasAuraContainers and CysUICompat.HasAuraContainers() then
        local sig = { size, gap, perRow }
        for _, e in ipairs(bar.list) do
            local aura, n = BUFFS.Aura(e), 0
            for _ in pairs(aura.ids) do n = n + 1 end
            sig[#sig + 1] = e.base .. ":" .. e.spell .. ":" .. n .. ":" .. table.concat(aura.units, "+") .. (aura.anyone and "*" or "")
        end
        sig = table.concat(sig, "|")
        bar.rows = bar.rows or {}
        h = bar.rows[sig]
        if not h then
            local ok, made = pcall(BUFFS.Build, bar, size, gap, perRow)
            if not ok then
                CysUICompat.errors[#CysUICompat.errors + 1] = "Cooldown buff row: " .. tostring(made)
                made = nil
            end
            h = made
            bar.rows[sig] = h
        end
    end
    if bar.row and bar.row ~= h then BUFFS.Switch(bar.row, false) end
    if h and bar.row ~= h then BUFFS.Switch(h, true) end
    if bar.row ~= h and CUI.BleedRowsChanged then CUI.BleedRowsChanged() end
    bar.row = h
    if not h then return end
    h.frame:SetFrameLevel(bar.holder:GetFrameLevel() + 3)
    for _, e in ipairs(bar.list) do -- a spell hidden in this stance or talent set takes no room either
        local on = lit[e.base] == true
        if h.on[e.base] ~= on and (h.on[e.base] ~= nil or not on) then
            for _, unit in ipairs({ "player", "target" }) do
                local c = h[unit]
                if c and c.SetAuraGroupEnabled then pcall(c.SetAuraGroupEnabled, c, "s" .. e.base, on) end
            end
        end
        h.on[e.base] = on
    end
end

-- read which cooldown the game put in which slot of its row
local function ReadRow(bar)
    if not bar.def.viewer then return end -- a bar of your own: no game row behind it
    local viewer = _G[bar.def.viewer]
    local pool = viewer and viewer.itemFramePool
    if not (pool and pool.EnumerateActive) then return end
    local slots = {}
    for item in pool:EnumerateActive() do
        local id, index = item.cooldownID, item.layoutIndex
        if type(id) == "number" and type(index) == "number" and not Secret(id) and not Secret(index) then
            slots[#slots + 1] = { id = id, index = index }
        end
    end
    if #slots == 0 and (#bar.game > 0) and not viewer:IsShown() then return end -- row not filled right now: keep what we have
    table.sort(slots, function(a, b) return a.index < b.index end)
    local list = {}
    for _, s in ipairs(slots) do
        local ok, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, s.id)
        if ok and type(info) == "table" and type(info.spellID) == "number" and not Secret(info.spellID) then
            local spell = info.overrideSpellID
            if type(spell) ~= "number" or Secret(spell) or spell == 0 then spell = info.spellID end
            list[#list + 1] = { id = s.id, base = info.spellID, spell = spell, charges = info.charges == true,
                aura = AuraIDs(info, info.spellID, spell) }
        end
    end
    bar.game = list
end

-- do you know this spell right now (this talent spec)? Asks the spellbook directly. Only a clear "no" counts:
-- if the game gives no answer we keep the spell, so nothing vanishes by mistake. Items, and buffs / debuffs
-- added by ID (procs you never cast), are always kept.
local function Ask(fn, id)
    if not fn or type(id) ~= "number" then return nil end
    local ok, k = pcall(fn, id)
    if not ok or Secret(k) or k == nil then return nil end
    return k and true or false
end
function KnowsNow(e)
    if e.buff or ItemOf(e) then return true end
    local said = false
    for _, id in ipairs({ e.spell, e.base }) do
        for _, fn in ipairs({ IsPlayerSpell, IsSpellKnownOrOverridesKnown, IsSpellKnown }) do
            local k = Ask(fn, id)
            if k then return true end
            if k == false then said = true end
        end
    end
    -- another rank of the same spell in your spellbook still counts (looked up by name, which only finds spells you know)
    local ok, name = pcall(C_Spell.GetSpellName, e.base)
    if ok and type(name) == "string" and not Secret(name) then
        local ok2, info = pcall(C_Spell.GetSpellInfo, name)
        if ok2 and type(info) == "table" and type(info.spellID) == "number" and not Secret(info.spellID)
            and info.spellID ~= e.base and info.spellID ~= e.spell then
            if Ask(IsPlayerSpell, info.spellID) or Ask(IsSpellKnown, info.spellID) then return true end
        end
    end
    return not said
end

-- put your bars together from the game's rows and your saved layout
local function Compose()
    wipe(avail)
    wipe(universe)
    -- everything the game can track for this class in its cooldown and utility groups, learned or not. Our icons
    -- only need the spell, so a spell does not have to be shown in the game's own rows to sit on one of yours.
    if C_CooldownViewer.GetCooldownViewerCategorySet then
        for cat = 0, 1 do
            local ok, ids = pcall(C_CooldownViewer.GetCooldownViewerCategorySet, cat, true)
            if ok and type(ids) == "table" then
                for _, id in ipairs(ids) do
                    local ok2, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, id)
                    if ok2 and type(info) == "table" and type(info.spellID) == "number" and not Secret(info.spellID) then
                        local spell = info.overrideSpellID
                        if type(spell) ~= "number" or Secret(spell) or spell == 0 then spell = info.spellID end
                        local e = { id = id, base = info.spellID, spell = spell, charges = info.charges == true, known = info.isKnown == true,
                            aura = AuraIDs(info, info.spellID, spell) }
                        universe[e.base] = e
                        if e.known then avail[e.base] = e end
                    end
                end
            end
        end
    end
    -- spells you added yourself by ID (racials, talents and anything else the game's list leaves out)
    mine.kind = mine.kind or {} -- [spellID] = "buff" (on you) or "debuff" (on your target); none = an ability
    if mine.starter then -- Warrior starter bar: its spells the game's list leaves out are added by ID once
        mine.extra = mine.extra or {}
        local have = {}
        for _, x in ipairs(mine.extra) do have[x] = true end
        for _, id in ipairs(mine[mine.starter] or {}) do
            if not universe[id] and not have[id] then mine.extra[#mine.extra + 1] = id end
        end
        mine.starter = nil
    end
    for _, id in ipairs(mine.extra or {}) do
        local kind = type(id) == "number" and mine.kind[id]
        if kind and not universe[id] then
            local e = { base = id, spell = id, known = true, extra = true, buff = kind,
                aura = AuraIDs({ selfAura = kind == "buff" }, id, id) }
            universe[id] = e
            avail[id] = e
        elseif type(id) == "number" and not universe[id] then
            local known = true
            if IsPlayerSpell then
                local ok, k = pcall(IsPlayerSpell, id)
                if ok and not Secret(k) and k == false then known = false end
            end
            if not known and IsSpellKnownOrOverridesKnown then
                local ok, k = pcall(IsSpellKnownOrOverridesKnown, id)
                if ok and not Secret(k) and k then known = true end
            end
            if not known and ItemOf({ spell = id, base = id }) then known = true end -- a trinket's / item's use effect
            if not known and KnowsNow({ spell = id, base = id }) then known = true end -- saved at rank 1, known at a higher one
            local charges = false
            if C_Spell.GetSpellCharges then
                local ok, c = pcall(C_Spell.GetSpellCharges, id)
                if ok and type(c) == "table" and type(c.maxCharges) == "number" and not Secret(c.maxCharges) and c.maxCharges > 1 then charges = true end
            end
            -- the rank you know best of the same spell: its cooldown, usable state and range (the saved ID stays)
            local spell = id
            if known then
                local ok, name = pcall(C_Spell.GetSpellName, id)
                local ok2, info = pcall(C_Spell.GetSpellInfo, ok and not Secret(name) and name or id)
                if ok2 and type(info) == "table" and type(info.spellID) == "number" and not Secret(info.spellID) then spell = info.spellID end
            end
            local e = { base = id, spell = spell, charges = charges, known = known, extra = true,
                aura = db.extraAura and AuraIDs({}, id, spell) or nil } -- your own buff or your debuff on the target
            universe[id] = e
            if known then avail[id] = e end
        end
    end
    for _, bar in ipairs(ownBars) do
        for _, e in ipairs(bar.game) do e.known = true; avail[e.base] = e; universe[e.base] = e end
    end
    -- Talent check: the game's Cooldown Manager list can lag behind a dual spec swap and keep offering a talent
    -- spell you no longer have (Bloodthirst after going Arms). So each spell is checked against your spellbook
    -- itself; one you don't know right now leaves the bars and keeps its saved spot for when you swap back.
    if db.talentCheck then
        for id, e in pairs(avail) do
            if not KnowsNow(e) then avail[id] = nil; e.known = false end
        end
    end
    -- New ranks. Classic ranks are separate spells, so when you learn a new rank the game's entry can switch to
    -- the new rank's ID. Your saved place, "seen" mark and stance hiding move over to the new ID (same name), so
    -- the spell keeps its spot instead of dropping off and coming back at the end of the bar.
    local byName = {}
    for id, e in pairs(avail) do
        if not e.extra then
            local ok, name = pcall(C_Spell.GetSpellName, id)
            if ok and type(name) == "string" and not Secret(name) then
                if byName[name] == nil then byName[name] = id else byName[name] = false end -- two ranks listed: leave it
            end
        end
    end
    local function NewRank(old)
        if type(old) ~= "number" or avail[old] then return end
        local ok, name = pcall(C_Spell.GetSpellName, old)
        if not ok or type(name) ~= "string" or Secret(name) then return end
        local id = byName[name]
        if id and id ~= old then return id end
    end
    local moved = {}
    for old in pairs(mine.seen) do
        local id = NewRank(old)
        if id then moved[id] = true end -- a spell you took off your bars stays off at its new rank too
    end
    for id in pairs(moved) do mine.seen[id] = true end
    for _, def in ipairs(OWN) do
        local ids = mine[def.key]
        for i, old in ipairs(ids or {}) do
            local id = NewRank(old)
            if id then
                ids[i] = id
                mine.seen[id] = true
                if db.stanceHide[old] and not db.stanceHide[id] then db.stanceHide[id] = db.stanceHide[old] end
                if mine.rules.spell[old] and not mine.rules.spell[id] then mine.rules.spell[id] = mine.rules.spell[old] end
            end
        end
    end
    for _, bar in ipairs(ownBars) do
        local key = bar.def.key
        local ids = mine[key]
        if not ids and bar.def.custom then ids = {}; mine[key] = ids end -- a bar of your own starts empty
        if not ids then
            if #bar.game > 0 then -- first time on this class: start from the game's row as it is
                ids = {}
                local rank = db.order[key]
                local start = {}
                for i, e in ipairs(bar.game) do start[i] = e; e.sort = (rank and rank[e.base]) or (1000 + i) end
                table.sort(start, function(a, b) return a.sort < b.sort end)
                for _, e in ipairs(start) do ids[#ids + 1] = e.base; mine.seen[e.base] = true end
                mine[key] = ids
            end
        else
            for _, e in ipairs(bar.game) do -- a spell the game started tracking since: goes on the end by itself
                if not mine.seen[e.base] then mine.seen[e.base] = true; ids[#ids + 1] = e.base end
            end
        end
        local list, on = {}, {}
        for _, id in ipairs(ids or {}) do
            local e = avail[id]
            if e and not on[id] then on[id] = true; list[#list + 1] = e end
        end
        bar.list = list
    end
end

-- after an edit on the settings page: the bar's list is the new truth. Spells saved for this bar that the game
-- is not tracking right now (unlearned, other talent spec) keep their own spot in the order, so Bloodthirst you
-- put first as Fury is still first when you come back from Protection - not pushed to the end of the bar.
function SaveOrder(bar)
    local key = bar.def.key
    local ids, on = {}, {}
    for _, e in ipairs(bar.list) do ids[#ids + 1] = e.base; on[e.base] = true; mine.seen[e.base] = true end
    local hold = {}
    for i, id in ipairs(mine[key] or {}) do
        if not on[id] and not avail[id] then on[id] = true; hold[#hold + 1] = { at = i, id = id } end
    end
    for _, h in ipairs(hold) do table.insert(ids, math.min(h.at, #ids + 1), h.id) end
    mine[key] = ids
end

-- trackable spells that are not on this bar yet: the ones you know first, then the ones not learned yet.
-- A spell can sit on as many bars as you like (its cooldown on one, its buff on another...), once per bar.
function Unplaced(bar)
    local on = {}
    for _, id in ipairs(mine[bar.def.key] or {}) do on[id] = true end
    local free = {}
    for id, e in pairs(universe) do
        if not on[id] then free[#free + 1] = e end
    end
    table.sort(free, function(a, b)
        if a.known ~= b.known then return a.known end
        return (C_Spell.GetSpellName(a.spell) or "") < (C_Spell.GetSpellName(b.spell) or "")
    end)
    return free
end

-- spells saved for a bar that you have not learned yet (they wait at the end of the bar)
function Waiting(bar)
    local out, on = {}, {}
    for _, e in ipairs(bar.list) do on[e.base] = true end
    for _, id in ipairs(mine[bar.def.key] or {}) do
        local e = universe[id]
        if e and not on[id] and not avail[id] then on[id] = true; out[#out + 1] = e end
    end
    return out
end
function DropWaiting(bar, e)
    local ids = mine[bar.def.key] or {}
    for i = #ids, 1, -1 do
        if ids[i] == e.base then table.remove(ids, i) end
    end
end

-- put a spell on a bar. One you have not learned yet is saved for the bar and shows up by itself once you know it.
function AddSpell(bar, e)
    local key = bar.def.key
    mine.seen[e.base] = true
    if avail[e.base] then
        bar.list[#bar.list + 1] = avail[e.base]
        SaveOrder(bar)
    else
        mine[key] = mine[key] or {}
        table.insert(mine[key], e.base)
    end
end

-- a spell of your own choosing, by its ID: remembered per class (layout[CLASS].extra) and from then on offered
-- like the spells the game tracks. Returns the entry, or nil and why not.
function AddExtra(id, kind)
    if type(id) ~= "number" or id <= 0 then return nil, "type a spell or item ID (a number) first." end
    if kind ~= "buff" and kind ~= "debuff" then kind = nil end
    -- a buff or debuff: the ID is the effect's own spell (the buff on you / debuff on the target), which you may
    -- never cast yourself (Flurry, Enrage, a trinket's proc), so it is not checked against your spellbook
    if kind then
        if not C_Spell.GetSpellName(id) then return nil, "there is no spell with ID " .. id .. "." end
        -- already in the game's list: that entry already knows its effect, so it is used as it is (on a Buffs bar
        -- it shows only while up; on a cooldown bar it shows its cooldown with the effect's time)
        if universe[id] and not universe[id].extra then return universe[id] end
        mine.kind = mine.kind or {}
        mine.kind[id] = kind
        mine.extra = mine.extra or {}
        local have = false
        for _, x in ipairs(mine.extra) do if x == id then have = true end end
        if not have then mine.extra[#mine.extra + 1] = id end
        Compose()
        return universe[id]
    end
    if mine.kind and mine.kind[id] then mine.kind[id] = nil; Compose() end -- was a buff, now an ability
    -- an item ID (a trinket, other on-use gear, a potion): its use effect goes on the bar, shown as the item.
    -- When the number is also a spell, the item wins only if you carry it.
    local useSpell = ItemSpell(id)
    if useSpell and (not C_Spell.GetSpellName(id) or ItemCount(id) > 0) then
        db.itemOf = db.itemOf or {}
        db.itemOf[useSpell] = id
        itemsDirty = true
        id = useSpell
    end
    local name = C_Spell.GetSpellName(id)
    if not name then return nil, "there is no spell or usable item with ID " .. id .. " (an item has to be in your bags or worn)." end
    if not universe[id] then
        mine.extra = mine.extra or {}
        mine.extra[#mine.extra + 1] = id
        Compose()
    end
    return universe[id]
end
-- forget a spell added by ID (it also leaves any bar it was on)
function DropExtra(id)
    for i = #(mine.extra or {}), 1, -1 do
        if mine.extra[i] == id then table.remove(mine.extra, i) end
    end
    for _, bar in ipairs(ownBars) do
        local ids = mine[bar.def.key]
        for i = #(ids or {}), 1, -1 do
            if ids[i] == id then table.remove(ids, i) end
        end
    end
    if mine.seen then mine.seen[id] = nil end
    if mine.kind then mine.kind[id] = nil end
    Compose()
end

local syncQueued, updateQueued
local QueueSync
local pageRefresh -- the settings page's redraw, while it is open
local function SyncOwn()
    syncQueued = false
    if not ownActive then return end
    for _, bar in ipairs(ownBars) do pcall(ReadRow, bar) end
    RULES.Fresh()
    Compose()
    LayoutOwn()
    if not RULES.unread then
        RULES.tries = 0
    elseif RULES.tries < 10 then -- a talent rule the game has no answer for yet (logging in): ask again shortly
        RULES.tries = RULES.tries + 1
        C_Timer.After(1, QueueSync)
    end
    if pageRefresh then pcall(pageRefresh) end
end
function QueueSync()
    if syncQueued or not ownActive then return end
    syncQueued = true
    C_Timer.After(0, SyncOwn) -- after the game has finished filling its rows
end
-- a talent swap: the game updates which spells you know (and its own rows) a moment after the swap events,
-- so look again now and twice more shortly after
local function SwapSync()
    QueueSync()
    C_Timer.After(0.5, QueueSync)
    C_Timer.After(2, QueueSync)
end
if CUI.SwingSweep then -- the swing on Heroic Strike and the like (ActionBars.lua)
    CUI.SwingSweep.source = function(fn)
        for _, bar in ipairs(ownBars) do
            for _, f in ipairs(bar.icons) do if f.entry and f.entry.spell and f:IsVisible() then fn(f, f.entry.spell) end end
        end
    end
end
local function QueueUpdate()
    if updateQueued or not ownActive then return end
    updateQueued = true
    C_Timer.After(0, function()
        updateQueued = false
        for _, bar in ipairs(ownBars) do
            for _, f in ipairs(bar.icons) do
                if f.entry then UpdateIcon(f) end
            end
        end
    end)
end

-- another Curse or Bane was picked (in a fight too), or a new one learned
local picksQueued
function CUI.CooldownPicksChanged()
    if picksQueued or not ownActive or not db.follow then return end
    picksQueued = true
    C_Timer.After(0, function()
        picksQueued = nil
        LayoutOwn()
        RefreshTargetAuras()
    end)
end

-- the game's row: faded out and deaf to the mouse, never hidden or moved (it is an Edit Mode piece)
local function QuietRow(viewer)
    local busy
    local function Fade()
        if busy then return end
        busy = true
        viewer:SetAlpha(0)
        busy = false
    end
    local function Mouse()
        local pool = viewer.itemFramePool
        if not (pool and pool.EnumerateActive) then return end
        for item in pool:EnumerateActive() do
            if item.SetMouseMotionEnabled then item:SetMouseMotionEnabled(false) end
        end
    end
    Fade(); Mouse()
    hooksecurefunc(viewer, "SetAlpha", Fade)
    if type(viewer.RefreshLayout) == "function" then
        hooksecurefunc(viewer, "RefreshLayout", function() Mouse(); QueueSync() end)
    end
    if type(viewer.RefreshData) == "function" then hooksecurefunc(viewer, "RefreshData", QueueSync) end
    if type(viewer.SetTooltipsShown) == "function" then hooksecurefunc(viewer, "SetTooltipsShown", Mouse) end
end

local function MakeBar(def)
    local holder = CreateFrame("Frame", "CysCooldownBar_" .. def.key, UIParent)
    holder:SetSize(200, db.bar[def.key].size)
    holder:SetPoint("CENTER", UIParent, "CENTER", 0, def.y)
    holder:SetFrameStrata("MEDIUM")
    local bar = { def = def, holder = holder, icons = {}, list = {}, game = {} }
    ownBars[#ownBars + 1] = bar
    CUI:RegisterMovable(holder, "cooldowns_" .. def.key, def.label, { point = "CENTER", x = 0, y = def.y })
    return bar
end

-- a new bar of your own: empty, placed under the others, ready for spells from the + box
function NewBar()
    if not ownActive then return end
    db.customSeq = (db.customSeq or 0) + 1
    local c = { key = "c" .. db.customSeq, name = "Bar " .. (#db.custom + 3) }
    db.custom[#db.custom + 1] = c
    local def = CustomDef(c, #db.custom)
    OWN[#OWN + 1] = def
    local bar = MakeBar(def)
    Compose()
    LayoutOwn()
    return bar
end
-- remove a bar of your own for good: its spells go back to the unplaced list
function DeleteBar(bar)
    local def = bar and bar.def
    if not (def and def.custom) then return end
    for i = #db.custom, 1, -1 do if db.custom[i] == def.custom then table.remove(db.custom, i) end end
    for i = #OWN, 1, -1 do if OWN[i] == def then table.remove(OWN, i) end end
    for i = #ownBars, 1, -1 do if ownBars[i] == bar then table.remove(ownBars, i) end end
    for _, perClass in pairs(db.layout) do
        perClass[def.key] = nil
        if perClass.rules and perClass.rules.bar then perClass.rules.bar[def.key] = nil end
    end
    db.bar[def.key] = nil
    for _, h in pairs(auraHosts) do if h.bar == bar then h.frame:Hide() end end
    if bar.row then BUFFS.Switch(bar.row, false); bar.row = nil end
    bar.holder:Hide()
    -- its Layout mode box goes too
    local mkey = "cooldowns_" .. def.key
    local m = CUI.movers and CUI.movers[mkey]
    if m then
        if m.mover then m.mover:Hide() end
        CUI.movers[mkey] = nil
        for i = #(CUI.moverOrder or {}), 1, -1 do if CUI.moverOrder[i] == mkey then table.remove(CUI.moverOrder, i) end end
        if CysUIDB.layout then CysUIDB.layout[mkey] = nil end
    end
    LayoutOwn()
end

--------------------------------------------------------------------------------
-- Ready-made setups: fill your bars for a role, and swap between them
--
-- A setup only changes which spells sit on your bars (mine[bar key]); the bars, their size and place stay as they are.
-- mine.sets[key] keeps each setup's own version of the bars, so what you change in Tank stays in Tank, and "own" keeps
-- the bars as they were before the first setup. mine.set = the one in use (nil = own).
-- With mine.setAuto (on unless switched off) a change of your group role swaps it; leaving goes back to mine.setSolo.
-- A new class: add a list here. Spells: { ID, ... } = the first one the game knows, looked up by name in the game's own
-- list, so any rank fits; buff = an effect's own ID that you never cast. A spell not learned yet waits on its bar.
-- aux and racials go on a bar of your own with that in its name, else on the Utility bar; buffs on your Buffs type bar.
--------------------------------------------------------------------------------
local SETS = { ready = {
    SHAMAN = {
        roles = { TANK = "tank", DAMAGER = "enhancement", HEALER = "resto" },
        damage = { enhancement = true, elemental = true }, -- the one of these you picked last is your damage setup
        racials = { { 20594 }, { 20572 }, { 1299026 }, { 20549 }, { 20554 }, { 1260270 }, { 1259686 }, { 1259416 } },
        { key = "tank", name = "Tank (Earth Warden)",
            main = { { 17364 }, { 8042 }, { 8050 }, { 408341, 1535, name = "Fire Nova" } }, -- Stormstrike, Earth / Flame Shock, Fire Nova
            utility = { { 421 }, { 8177 }, { 5730 }, { 2484 } }, -- Chain Lightning, Grounding, Stoneclaw, Earthbind Totem
            aux = { { 425336 }, { 20608 } }, -- Rage of the Farseer, Reincarnation
            -- Lightning Shield, Water Shield, Improved Stormstrike, Maelstrom Weapon, Rage of the Farseer, Stoneform
            buffs = { { 324 }, { 408510 }, { 1238931, buff = true }, { 408505, buff = true }, { 425336 }, { 20594, racial = true } } },
        { key = "enhancement", name = "Enhancement (damage)",
            -- Stormstrike, Earth / Flame Shock, Fire Nova, Lightning Bolt (instant at 5 Maelstrom Weapon)
            main = { { 17364 }, { 8042 }, { 8050 }, { 408341, 1535, name = "Fire Nova" }, { 403 } },
            utility = { { 421 }, { 8056 }, { 370 }, { 8177 }, { 2484 } }, -- Chain Lightning, Frost Shock, Purge, Grounding, Earthbind Totem
            aux = { { 425336 }, { 20608 } },
            -- Maelstrom Weapon, Flurry, Improved Stormstrike, Rage of the Farseer, Lightning / Water Shield
            buffs = { { 408505, buff = true }, { 16280, buff = true }, { 1238931, buff = true }, { 425336 }, { 324 }, { 408510 }, { 20594, racial = true } } },
        { key = "elemental", name = "Elemental (damage)",
            main = { { 421 }, { 8050 }, { 8042 }, { 408341, 1535, name = "Fire Nova" } },
            utility = { { 8056 }, { 8177 }, { 5730 }, { 2484 } }, -- Frost Shock and the totems with a cooldown
            aux = { { 16166 }, { 20608 } }, -- Lightning Mastery, Reincarnation
            buffs = { { 324 }, { 408510 }, { 16246, buff = true }, { 16166 }, { 20594, racial = true } } }, -- (16246 Clearcasting)
        { key = "resto", name = "Restoration (healing)",
            -- Riptide, Healing Wave, Lesser Healing Wave, Chain Heal, Nature's Swiftness, Earth Shock to interrupt
            main = { { 408521, 61295 }, { 331 }, { 8004 }, { 1064 }, { 16188 }, { 8042 } },
            utility = { { 526 }, { 2870 }, { 370 }, { 8177 }, { 5730 }, { 2484 } }, -- Cure Poison, Cure Disease, Purge, the totems
            aux = { { 16190 }, { 20608 } }, -- Mana Tide Totem, Reincarnation
            buffs = { { 408510 }, { 324 }, { 16188 }, { 16246, buff = true }, { 20594, racial = true } } },
    },
} }
SETS.list = SETS.ready[CLASS]
function SETS.Of(key)
    for _, set in ipairs(SETS.list or {}) do if set.key == key then return set end end
end
function SETS.Role()
    if not UnitGroupRolesAssigned then return "NONE" end
    local ok, role = pcall(UnitGroupRolesAssigned, "player")
    return ok and type(role) == "string" and not Secret(role) and role or "NONE"
end
-- a preset line -> the spell ID to put on a bar, or nil when this game doesn't have it
function SETS.Find(line)
    local id, name
    for _, x in ipairs(line) do
        local ok, n = pcall(C_Spell.GetSpellName, x)
        if ok and type(n) == "string" and not Secret(n) then
            if not id or (line.name and n == line.name) then id, name = x, n end
            if not line.name or n == line.name then break end
        end
    end
    if not id then return end
    if line.buff then
        if not universe[id] then
            mine.kind, mine.extra = mine.kind or {}, mine.extra or {}
            mine.kind[id] = "buff"
            tinsert(mine.extra, id)
        end
        return id
    end
    if line.racial and not KnowsNow({ spell = id, base = id }) then return end -- another race's
    -- the game's own entry for it, at whatever rank it lists: the one you know first
    local best
    for base, e in pairs(universe) do
        if not e.buff then
            local ok, n = pcall(C_Spell.GetSpellName, base)
            if ok and not Secret(n) and n == name then
                if not best or (e.known and not best.known) or (e.known == best.known and base < best.base) then best = e end
            end
        end
    end
    if best then return best.base end
    mine.extra = mine.extra or {}
    for _, x in ipairs(mine.extra) do if x == id then return id end end
    tinsert(mine.extra, id)
    return id
end
-- which bar takes which part: { main, utility, aux, racials, buffs } (buffs = nil without a Buffs type bar)
function SETS.Bars()
    local to = { main = "main", utility = "utility", aux = "utility", racials = "utility" }
    for _, bar in ipairs(ownBars) do
        local def = bar.def
        if def.custom then
            local n = (def.name or ""):lower()
            if IsBuffBar(def) then
                if not to.buffs or (n:find("^buff") and not to.named) then to.buffs, to.named = def.key, n:find("^buff") and true end
            elseif n:find("aux") then to.aux = def.key
            elseif n:find("racial") then to.racials = def.key end
        end
    end
    to.named = nil
    return to
end
function SETS.Build(set)
    local out, to = {}, SETS.Bars()
    for _, key in pairs(to) do out[key] = {} end
    for _, part in ipairs({ "main", "utility", "aux", "racials", "buffs" }) do
        local ids = to[part] and out[to[part]]
        for _, line in ipairs(ids and (part == "racials" and SETS.list.racials or set[part]) or {}) do
            if part == "racials" then line.racial = true end
            local id = SETS.Find(line)
            local have = false
            for _, x in ipairs(ids) do have = have or x == id end
            if id and not have then ids[#ids + 1] = id end
        end
    end
    return out
end
function SETS.Keep(key) -- save the bars as they are now under a setup
    local now = {}
    for _, bar in ipairs(ownBars) do
        local ids = mine[bar.def.key]
        if ids then
            now[bar.def.key] = {}
            for i, id in ipairs(ids) do now[bar.def.key][i] = id end
        end
    end
    mine.sets = mine.sets or {}
    mine.sets[key] = now
end
-- key = a setup's key or "own"; fresh = back to how the setup came
function SETS.Use(key, fresh)
    if not (ownActive and SETS.list) or (key ~= "own" and not SETS.Of(key)) then return end
    if InCombatLockdown() then
        SETS.after = { key, fresh }
        CUI:Print("Cooldown Manager: your bars change when the fight is over.")
        return
    end
    SETS.after = nil
    local cur = mine.set or "own"
    if key == cur and not fresh then return end
    if key ~= cur then SETS.Keep(cur) end
    local new = not fresh and mine.sets and mine.sets[key]
    if not new and key ~= "own" then new = SETS.Build(SETS.Of(key)) end
    -- a bar the setup has nothing for (made later, or your other Buffs bars) is left as it is
    for barKey, ids in pairs(new or {}) do
        if db.bar[barKey] then
            mine[barKey] = {}
            for i, id in ipairs(ids) do mine[barKey][i] = id; mine.seen[id] = true end
        end
    end
    -- spells the game tracks don't add themselves to a setup
    if key ~= "own" then for id in pairs(universe) do mine.seen[id] = true end end
    mine.set = key ~= "own" and key or nil
    Compose()
    LayoutOwn()
    RefreshTargetAuras()
    if pageRefresh then pcall(pageRefresh) end
    return true
end
function SETS.Pick(key, fresh) -- your own choice
    if SETS.list.damage and SETS.list.damage[key] then mine.setDamage = key end
    if SETS.Role() == "NONE" then mine.setSolo = key end
    mine.setRole = SETS.Role()
    return SETS.Use(key, fresh)
end
function SETS.Check() -- your group role changed
    if not (ownActive and SETS.list and mine.set) or mine.setAuto == false then return end
    local role = SETS.Role()
    if role == (mine.setRole or "NONE") then return end
    mine.setRole = role
    local key = role == "DAMAGER" and mine.setDamage or SETS.list.roles[role] or mine.setSolo
    if key and key ~= mine.set and SETS.Use(key) then
        CUI:Print("Cooldown Manager: " .. (SETS.Of(key) and SETS.Of(key).name or "my own bars") .. ".")
    end
end
-- the ready-made lists changed (0.58.88 test build): fill the setup in use again, once. "own" is never touched.
function SETS.Renew()
    if not (ownActive and SETS.list) or mine.setRev == 2 then return end
    mine.setRev = 2
    if not mine.sets then return end
    mine.sets = { own = mine.sets.own }
    if mine.setSolo == "elemental" then mine.setSolo = "enhancement" end
    if mine.set then SETS.Use(mine.set == "elemental" and "enhancement" or mine.set, true) end
    mine.sets.elemental = nil
end
if SETS.list then
    C_Timer.After(4, SETS.Renew)
    local se = CreateFrame("Frame")
    for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "ROLE_CHANGED_INFORM", "PLAYER_REGEN_ENABLED" }) do
        pcall(se.RegisterEvent, se, event)
    end
    se:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            local a = SETS.after
            if a then SETS.Use(a[1], a[2]) end
        else
            C_Timer.After(0.5, SETS.Check)
        end
    end)
    SLASH_CYSCDMSETUP1 = "/cuisetup"
    SlashCmdList.CYSCDMSETUP = function(msg)
        local want = strtrim(msg or ""):lower()
        if not ownActive then CUI:Print("Cooldown Manager: turn on Cys's own bars first.") return end
        if want == "own" or SETS.Of(want) then
            SETS.Pick(want)
        else
            local keys = {}
            for i, set in ipairs(SETS.list) do keys[i] = set.key end
            CUI:Print("Cooldown Manager: /cuisetup " .. table.concat(keys, ", ") .. " or own.")
        end
    end
end

local function StartOwn()
    if ownActive or not db.own or OtherManager() then return end
    if not (C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo and C_Spell and C_Spell.GetSpellCooldownDuration) then return end
    for _, def in ipairs(OWN) do
        if def.viewer and not _G[def.viewer] then return end -- the game's Cooldown Manager isn't loaded yet
    end
    ownActive = true
    for _, def in ipairs(OWN) do
        MakeBar(def)
        if def.viewer then pcall(QuietRow, _G[def.viewer]) end
    end
    local oe = CreateFrame("Frame")
    for _, event in ipairs({ "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_CHARGES", "SPELL_UPDATE_USABLE", "PLAYER_REGEN_ENABLED",
        "PLAYER_REGEN_DISABLED", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD",
        "COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED", "COOLDOWN_VIEWER_DATA_LOADED", "SPELL_RANGE_CHECK_UPDATE", "PLAYER_TARGET_CHANGED",
        "BAG_UPDATE_COOLDOWN", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED",
        "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED",
        "PLAYER_SPECIALIZATION_CHANGED", "LEARNED_SPELL_IN_TAB", "ACTIVE_COMBAT_CONFIG_CHANGED" }) do
        pcall(oe.RegisterEvent, oe, event)
    end
    oe:SetScript("OnEvent", function(_, event, spellID, inRange, checksRange)
        if event == "SPELL_RANGE_CHECK_UPDATE" then
            if type(spellID) == "number" and not Secret(spellID) and not Secret(inRange) and not Secret(checksRange) then
                outOfRange[spellID] = (checksRange == true and inRange == false) or nil
                QueueUpdate()
            end
        elseif event == "BAG_UPDATE_COOLDOWN" then
            QueueUpdate()
        elseif event == "BAG_UPDATE_DELAYED" then
            itemsDirty = true
            QueueUpdate()
        elseif event == "PLAYER_EQUIPMENT_CHANGED" then
            itemsDirty = true
            QueueSync() -- a newly worn trinket may make an item on your bars usable
        elseif event == "PLAYER_TARGET_CHANGED" then
            RecheckRange()
            RefreshTargetAuras()
            QueueUpdate()
        elseif event == "SPELL_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_CHARGES" or event == "SPELL_UPDATE_USABLE"
            or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
            QueueUpdate()
        elseif event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "CHARACTER_POINTS_CHANGED"
            or event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_SPECIALIZATION_CHANGED" or event == "LEARNED_SPELL_IN_TAB"
            or event == "ACTIVE_COMBAT_CONFIG_CHANGED" then
            SwapSync()
        elseif event == "UPDATE_SHAPESHIFT_FORM" or event == "UPDATE_SHAPESHIFT_FORMS" then
            LayoutOwn() -- our own frames: free to re-arrange in combat
        else
            QueueSync()
        end
    end)
    QueueSync()
end

--------------------------------------------------------------------------------
-- Tracked buffs and buff bars: moved with Cys's Layout mode
--
-- Buffs can't be rebuilt as our own icons (addons can't read them in combat), so these two rows stay the game's.
-- To still place them in Layout mode, each icon is carried over to a holder of ours right after the game lays its
-- row out: same anchor, same offsets, only measured from our holder instead of the game's row. The game's row
-- frame itself (an Edit Mode piece) is never moved, and how the icons sit next to each other is still the
-- game's own layout - including closing the gaps as buffs come and go.
--------------------------------------------------------------------------------
local CARRY = {
    { key = "buffs",    label = "Cooldowns: buffs",     viewer = "BuffIconCooldownViewer", x = 0,   y = -76, pack = true },
    { key = "buffbars", label = "Cooldowns: buff bars", viewer = "BuffBarCooldownViewer",  x = 260, y = -104 },
}
local carryActive = false
local function CarryRow(def)
    local viewer = _G[def.viewer]
    if not viewer or type(viewer.Layout) ~= "function" then return end
    local key = "cooldowns_" .. def.key
    local holder = CreateFrame("Frame", "CysCooldownBar_" .. def.key, UIParent)
    holder:SetSize(120, 30)
    holder:SetPoint("CENTER", UIParent, "CENTER", def.x, def.y)
    CUI:RegisterMovable(holder, key, def.label, { point = "CENTER", x = def.x, y = def.y })
    local lastW, lastH
    local hookedItems = setmetatable({}, { __mode = "k" })
    local queued
    local Carry
    local function Queue()
        if queued then return end
        queued = true
        C_Timer.After(0, function() queued = false; pcall(Carry) end)
    end
    local function Size(w, h)
        w, h = max(w, 1), max(h, 1)
        if w ~= lastW or h ~= lastH then
            lastW, lastH = w, h
            holder:SetSize(w, h)
            CUI:ApplyLayout(key)
        end
    end
    -- Buff icons, packed: the game keeps an empty slot for a tracked buff that is not up. Here the icons that are
    -- showing are lined up side by side, centered on the Layout mode box, in the game's order, and re-packed
    -- every time one appears or runs out.
    local function Pack(pool)
        local shown = {}
        for item in pool:EnumerateActive() do
            if not hookedItems[item] then
                hookedItems[item] = true
                item:HookScript("OnShow", Queue)
                item:HookScript("OnHide", Queue)
            end
            local ok, vis = pcall(item.IsShown, item)
            if ok and not Secret(vis) and vis and type(item.layoutIndex) == "number" and not Secret(item.layoutIndex) then
                shown[#shown + 1] = item
            end
        end
        if #shown == 0 then return end
        table.sort(shown, function(a, b) return a.layoutIndex < b.layoutIndex end)
        local hs = holder:GetEffectiveScale() or 1
        -- Same spacing as Cys's own bars: Gap between icons. With the Cys look on, that gap is already drawn inside
        -- each icon's slot (half on each side), so the slots sit edge to edge; without the look it goes between them.
        -- (The game's own padding can be negative, which made the square icons overlap.)
        local pad = db.look and 0 or (db.gap or 0)
        local total, tall = 0, 1
        local wide, ratio = {}, {} -- kept here, never written onto the game's frames
        for i, item in ipairs(shown) do
            local r = (item:GetEffectiveScale() or 1) / hs
            wide[i], ratio[i] = item:GetWidth() * r, r
            total = total + wide[i] + (i > 1 and pad or 0)
            tall = max(tall, item:GetHeight() * r)
        end
        Size(total, tall)
        local x = -total / 2
        for i, item in ipairs(shown) do
            item:ClearAllPoints()
            item:SetPoint("LEFT", holder, "CENTER", x / ratio[i], 0)
            x = x + wide[i] + pad
        end
    end
    Carry = function()
        local pool = viewer.itemFramePool
        if not (pool and pool.EnumerateActive) then return end
        if def.pack and db.pack then
            Pack(pool)
            return
        end
        local w, h = viewer:GetSize()
        if type(w) ~= "number" or type(h) ~= "number" or Secret(w) or Secret(h) then return end
        local ratio = (viewer:GetEffectiveScale() or 1) / (holder:GetEffectiveScale() or 1)
        Size(w * ratio, h * ratio) -- same size as the game's row, so the row stays centered on its Layout mode box
        for item in pool:EnumerateActive() do
            local point, rel, relPoint, x, y = item:GetPoint(1)
            -- only icons the game has just placed (still anchored to its own row); ours are left alone
            if rel == viewer and type(x) == "number" and type(y) == "number" and not Secret(x) and not Secret(y) then
                item:ClearAllPoints()
                item:SetPoint(point, holder, relPoint, x, y)
            end
        end
    end
    hooksecurefunc(viewer, "Layout", function() pcall(Carry) end)
    if def.pack then
        local pe = CreateFrame("Frame")
        pe:RegisterUnitEvent("UNIT_AURA", "player")
        pe:SetScript("OnEvent", Queue)
    end
    pcall(Carry)
end
local function StartCarry()
    if carryActive or not db.carry or OtherManager() then return end
    for _, def in ipairs(CARRY) do
        if not _G[def.viewer] then return end
    end
    carryActive = true
    for _, def in ipairs(CARRY) do pcall(CarryRow, def) end
end

--------------------------------------------------------------------------------
-- Stance / form icon: your current stance as its own piece
--
-- For classes with stances or forms (Warrior, Druid, Rogue stealth, Priest Shadowform...). Our own frame, placed
-- in Layout mode, so the stance no longer has to be tracked as a buff in the game's buff row. Either just the
-- stance you are in, or all of them with the current one lit. Which stance is up is a plain value the game lets
-- addons read, in or out of combat.
--------------------------------------------------------------------------------
local stanceBar
-- Prowl's / Stealth's own icon, shown while you are stealthed. Like the forms, the game may swap the art while it is
-- up, so it is remembered from outside stealth; the listed art is for the first time.
local STEALTH = {
    DRUID = { id = 5215, art = "Interface\\Icons\\Ability_Ambush" }, -- Prowl
    ROGUE = { id = 1784, art = "Interface\\Icons\\Ability_Stealth" },
}
STEALTH.mine = STEALTH[select(2, UnitClass("player"))]
function STEALTH.On()
    if not (STEALTH.mine and IsStealthed) then return false end
    local on = IsStealthed()
    return not Secret(on) and on and true or false
end
function STEALTH.Icon(on)
    local s = STEALTH.mine
    local get = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
    if not on and get then
        local ok, icon = pcall(get, s.id)
        if ok and icon and not Secret(icon) then db.formArt[s.id] = icon end
    end
    return db.formArt[s.id] or s.art
end
local function LayoutStance()
    if not stanceBar then return end
    local size, gap = db.stanceSize, db.gap or 0
    local count = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
    local current = GetShapeshiftForm and GetShapeshiftForm() or 0
    if type(current) ~= "number" or Secret(current) then current = 0 end
    local stealthed, stealthIcon = STEALTH.On(), nil
    if STEALTH.mine then stealthIcon = STEALTH.Icon(stealthed) end
    if stealthed then
        if STEALTH.mine == STEALTH.ROGUE then -- also when the game doesn't list Stealth as a stance
            count = max(count, 1)
            if current == 0 then current = 1 end
        elseif StanceKey(current) ~= 768 then
            stealthed = false -- Prowl is Cat Form only
        end
    end
    local shown = 0
    for i = 1, count do
        local icon = FormIcon(i) -- asked for every form, so each one's art is learned while it is not up
        if stealthed and i == current then icon = stealthIcon end
        if db.stanceAll or i == current then
            shown = shown + 1
            local f = stanceBar.icons[shown]
            if not f then
                f = CreateFrame("Frame", nil, stanceBar.holder)
                f.back = f:CreateTexture(nil, "BACKGROUND")
                f.back:SetAllPoints()
                f.back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 1)
                f.tex = f:CreateTexture(nil, "ARTWORK")
                f.tex:SetAllPoints()
                f.tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
                f.edges = W.Border(f, 1, T.tint, "OVERLAY")
                stanceBar.icons[shown] = f
            end
            f.tex:SetTexture(icon)
            local lit = i == current
            f.tex:SetDesaturated(not lit)
            f.tex:SetAlpha(lit and 1 or 0.45)
            W.SetBorder(f.edges, lit and T.tint or T.line)
            f:SetSize(size, size)
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", stanceBar.holder, "TOPLEFT", (shown - 1) * (size + gap), 0)
            f:Show()
        end
    end
    for i = shown + 1, #stanceBar.icons do stanceBar.icons[i]:Hide() end
    -- with only the current stance shown the box keeps one icon's size, even in no stance at all
    local cols = max(shown, 1)
    stanceBar.holder:SetSize(cols * size + (cols - 1) * gap, size)
    CUI:ApplyLayout("cooldowns_stance")
end
local function StartStance()
    if stanceBar or not db.stance or OtherManager() then return end
    if STEALTH.mine ~= STEALTH.ROGUE and not (GetNumShapeshiftForms and GetNumShapeshiftForms() > 0) then return end -- this class has none (checked again later)
    local holder = CreateFrame("Frame", "CysCooldownBar_stance", UIParent)
    holder:SetSize(db.stanceSize, db.stanceSize)
    holder:SetPoint("CENTER", UIParent, "CENTER", -260, -60)
    holder:SetFrameStrata("MEDIUM")
    stanceBar = { holder = holder, icons = {} }
    CUI:RegisterMovable(holder, "cooldowns_stance", "Stance", { point = "CENTER", x = -260, y = -60 })
    local se = CreateFrame("Frame")
    for _, event in ipairs({ "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED" }) do
        pcall(se.RegisterEvent, se, event)
    end
    if STEALTH.mine then pcall(se.RegisterEvent, se, "UPDATE_STEALTH") end
    se:SetScript("OnEvent", function(_, event)
        LayoutStance()
        if event == "UPDATE_STEALTH" then C_Timer.After(0.1, LayoutStance) end -- form and stealth can change a moment apart
    end)
    LayoutStance()
end

--------------------------------------------------------------------------------
-- The viewers: skin what is there, then every icon the game hands out later
--------------------------------------------------------------------------------
local hooked = {}
local function SetupViewer(name, kind)
    local viewer = _G[name]
    if not viewer or hooked[name] then return end
    hooked[name] = true
    local pool = viewer.itemFramePool
    if pool and pool.EnumerateActive then
        for item in pool:EnumerateActive() do pcall(SkinItem, item, kind) end
    end
    if type(viewer.OnAcquireItemFrame) == "function" then
        hooksecurefunc(viewer, "OnAcquireItemFrame", function(_, item) pcall(SkinItem, item, kind) end)
    end
end

local function Setup()
    if OtherManager() then return end
    if db.look then
        for name, kind in pairs(VIEWERS) do pcall(SetupViewer, name, kind) end
    end
    StartOwn()
    StartCarry()
    StartStance()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "Blizzard_CooldownViewer" then return end
    Setup()
end)
Setup()

--------------------------------------------------------------------------------
-- Settings page
--------------------------------------------------------------------------------
CUI:RegisterPage("Cooldown Manager", function(page)
    local width = 480
    W.Header(page, "Cooldown Manager", width):SetPoint("TOPLEFT", 0, -4)

    local y = -34
    local status = W.Text(page, 12, T.text)
    status:SetPoint("TOPLEFT", 4, y)
    status:SetWidth(width - 8)
    status:SetJustifyH("LEFT")
    local other = OtherManager()
    local gameOn = true
    if C_CVar and C_CVar.GetCVarBool then
        local ok, v = pcall(C_CVar.GetCVarBool, "cooldownViewerEnabled")
        if ok and v == false then gameOn = false end
    end
    if other then
        status:SetText("|cFFFF4040" .. other .. " is loaded|r, so it styles the cooldown icons and Cys's UI leaves them alone.")
    elseif not gameOn then
        status:SetText("|cFFFF4040The game's Cooldown Manager is switched off.|r Turn it on in the game's Options, then the Cys look shows here.")
    else
        status:SetText("The Cys look is on the game's own cooldown, utility and buff icons.")
    end
    y = y - 34

    -- the game's own window for choosing which spells sit in which row. The player has to open it (see
    -- CysUICompat.SecureClick), so the click runs the game's slash command instead of addon code.
    local slash = _G.SLASH_COOLDOWNMANAGER1 or "/cdm"
    local open = W.Button(page, 300, 24, "Choose spells (the game's Cooldown Manager)", true)
    open:SetPoint("TOPLEFT", 4, y)
    open:SetScript("OnClick", function()
        CUI:Print("Type " .. slash .. " to open the game's Cooldown Manager (not while in combat).")
    end)
    CysUICompat.SecureClick(open, slash)
    y = y - 36

    ----------------------------------------------------------------------------
    -- Your bars: each bar as a strip of boxes. Drag a box to move the spell, click it for its options (stances,
    -- remove), click + to add a spell the game is tracking. Works for every class; stance options only show for
    -- classes that have stances or forms. Kept at the top of the page and compact however many spells there are.
    ----------------------------------------------------------------------------
    local editorTop = y
    local body = CreateFrame("Frame", nil, page) -- everything under the editor; slides down as the editor grows
    body:SetSize(width, 10)
    body.cysSettingsPage, body.cysSubPage = true, true
    page.cysBody = body -- (the settings window sets it out on its own, under the editor)
    local bodyH = 0
    local BOX, BGAP = 30, 4
    local PER = math.floor((width - 8 + BGAP) / (BOX + BGAP))
    local edHead = W.Header(page, "Your bars", width)
    edHead:SetPoint("TOPLEFT", 0, editorTop)
    local edHint = W.Text(page, 12, T.text)
    edHint:SetPoint("TOPLEFT", 4, editorTop - 28)
    edHint:SetWidth(width - 8)
    edHint:SetJustifyH("LEFT")
    local strips = {}
    local held -- { bar, index, x, y, moved } while a box is pressed
    local setup -- the ready-made setups line (classes that have some)
    local driver = CreateFrame("Frame", nil, page)
    local menu, catcher
    local Refresh

    local function Forms()
        -- stances / forms of this character. Classes that can be in no form at all (a Druid out of form) get a
        -- "no form" entry first; a Warrior is always in a stance.
        local forms = {}
        local count = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
        if count > 0 and select(2, UnitClass("player")) ~= "WARRIOR" then
            forms[1] = { key = 0, icon = "Interface\\Icons\\INV_Misc_QuestionMark", name = "no form" }
        end
        for i = 1, count do
            local _, _, _, spellID = GetShapeshiftFormInfo(i)
            local icon = FormIcon(i)
            local name = type(spellID) == "number" and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
            forms[#forms + 1] = { key = StanceKey(i), icon = icon, name = name or ("Stance " .. i) }
        end
        return forms
    end
    local function HasRule(e)
        local hide = db.stanceHide[e.base]
        return (hide and next(hide) ~= nil) or mine.rules.spell[e.base] ~= nil
    end
    -- a rule in a few words: "Cat Form, with Mangle", or nil for no rule. shows(form key) = shown in that form
    local FORM_WORD = CLASS == "WARRIOR" and "stances" or "forms"
    local function RuleText(rule, shows)
        local parts, names = {}, {}
        local forms = shows and Forms() or {}
        for _, form in ipairs(forms) do
            if shows(form.key) then names[#names + 1] = form.name end
        end
        if #names < #forms then
            if #names == 0 then return "never" end
            parts[1] = #names <= 2 and table.concat(names, ", ") or (#names .. " of " .. #forms .. " " .. FORM_WORD)
        end
        if rule and rule.group then parts[#parts + 1] = rule.group == 2 and "secondary talents" or "primary talents" end
        if rule and rule.talent then parts[#parts + 1] = (rule.without and "without " or "with ") .. (rule.name or "a talent") end
        if #parts > 0 then return table.concat(parts, ", ") end
    end
    local function BarText(key)
        local rule = mine.rules.bar[key]
        local on = rule and rule.forms
        return RuleText(rule, on and function(k) return on[k] end)
    end
    local function SpellText(e)
        local hide = db.stanceHide[e.base]
        return RuleText(mine.rules.spell[e.base], hide and next(hide) and function(k) return not hide[k] end)
    end

    -- the popup: one small window reused for a spell's options and for the add list
    local function CloseMenu()
        if menu then menu:Hide(); menu.pend = nil end
        if catcher then catcher:Hide() end
    end
    local function Menu()
        if menu then return menu end
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN")
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", CloseMenu)
        catcher:Hide()
        menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        W.Texture(menu, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
        W.Border(menu, 1, T.border, "BORDER")
        menu.title = W.Text(menu, 12, T.accent)
        menu.title:SetPoint("TOPLEFT", 8, -8)
        menu.note = W.Text(menu, 12, T.text)
        menu.note:SetJustifyH("LEFT")
        menu.rows, menu.toggles = {}, {}
        menu:Hide()
        return menu
    end
    local function MenuRow(i)
        local r = menu.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, menu)
        r:SetSize(200, 22)
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints()
        r.hl:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.15)
        r.hl:Hide()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
        r.text = W.Text(r, 12, T.text)
        r.text:SetPoint("LEFT", 28, 0)
        r:SetScript("OnEnter", function(self) self.hl:Show() end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        menu.rows[i] = r
        return r
    end
    local function MenuToggle(j)
        local b = menu.toggles[j]
        if b then return b end
        b = CreateFrame("Button", nil, menu)
        b:SetSize(24, 24)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
        b.edges = W.Border(b, 1, T.line, "OVERLAY")
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText((self.shown and "Shown in " or "Hidden in ") .. (self.stanceName or "this stance"), 1, 1, 1)
            GameTooltip:AddLine("Click to change.", T.accent[1], T.accent[2], T.accent[3])
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        menu.toggles[j] = b
        return b
    end
    local function PaintToggle(b)
        b.tex:SetDesaturated(not b.shown)
        b.tex:SetAlpha(b.shown and 1 or 0.35)
        W.SetBorder(b.edges, b.shown and T.tint or T.line)
    end
    local function ShowMenu(anchor, h, right)
        menu:SetSize(216, h)
        menu:ClearAllPoints()
        local side = right and "RIGHT" or "LEFT"
        menu:SetPoint("TOP" .. side, anchor, "BOTTOM" .. side, 0, -4)
        catcher:Show()
        menu:Show()
    end
    local function ClearMenu()
        Menu()
        for _, r in ipairs(menu.rows) do r:Hide() end
        for _, b in ipairs(menu.toggles) do b:Hide() end
        for _, b in ipairs(menu.cells or {}) do b:Hide() end
        if menu.picks then for _, p in pairs(menu.picks) do p:Hide() end end
        if menu.idRow then menu.idRow.box:ClearFocus(); menu.idRow:Hide() end
        menu.note:Hide()
    end

    -- the talent part of the popup, for a bar or a spell: which talent set, and only with / without a chosen talent.
    -- reopen() draws the popup again after a change. Returns the next free y.
    -- menu.pend = { kind, key, mode, tree } holds choices that are not a rule yet (no talent picked so far).
    local function TalentPart(my, kind, key, reopen)
        local rules = mine.rules[kind]
        local rule = rules[key]
        local pend = menu.pend
        if not (pend and pend.kind == kind and pend.key == key) then pend = { kind = kind, key = key }; menu.pend = pend end
        menu.ask = { -- what the dropdowns below work on right now
            rule = rule, pend = pend,
            mode = pend.mode or (rule and rule.talent and (rule.without and "without" or "with")) or "any",
            edit = function(fn)
                local r = rules[key] or {}
                fn(r)
                rules[key] = next(r) ~= nil and r or nil
                LayoutOwn()
                reopen()
                Refresh()
            end,
            reopen = reopen,
        }
        local ask = menu.ask
        if not menu.picks then
            local p = {}
            menu.picks = p
            p.head = W.Text(menu, 12, T.text)
            p.head:SetText("Talents:")
            p.group = W.Dropdown(menu, 200, { { 0, "Either talent set" }, { 1, "Primary talents only" }, { 2, "Secondary talents only" } },
                function() return menu.ask.rule and menu.ask.rule.group or 0 end,
                function(v) menu.ask.edit(function(r) r.group = v > 0 and v or nil end) end)
            p.mode = W.Dropdown(menu, 200, { { "any", "No talent needed" }, { "with", "Only with talent:" }, { "without", "Only without talent:" } },
                function() return menu.ask.mode end,
                function(v)
                    local a = menu.ask
                    a.pend.mode = v ~= "any" and v or nil
                    if a.rule and a.rule.talent then
                        a.edit(function(r)
                            r.without = v == "without" or nil
                            if v == "any" then r.talent, r.name, r.tree = nil, nil, nil end
                        end)
                    else
                        a.reopen()
                    end
                end)
            p.tree = W.Dropdown(menu, 200, function()
                    local o = {}
                    for _, t in ipairs(menu.ask.trees or {}) do o[#o + 1] = { t.id, t.name .. " (" .. t.points .. ")" } end
                    return o
                end,
                function() return menu.ask.tree and menu.ask.tree.id end,
                function(v) menu.ask.pend.tree = v; menu.ask.reopen() end)
            p.talent = W.Dropdown(menu, 200, function()
                    local a, o = menu.ask, {}
                    local picked = a.rule and a.rule.talent
                    local found
                    for _, t in ipairs(a.tree and a.tree.list or {}) do
                        found = found or t.id == picked
                        -- the ones you don't have are softer, so your own stand out
                        o[#o + 1] = { t.id, "|T" .. t.icon .. ":14:14:0:0:64:64:5:59:5:59|t  " .. (t.has and t.name or ("|cFF8C8C8C" .. t.name .. "|r")) }
                    end
                    if not found then
                        table.insert(o, 1, { 0, (not a.tree and "Your talents can't be read yet") or "Pick a talent" })
                    end
                    return o
                end,
                function() return menu.ask.rule and menu.ask.rule.talent or 0 end,
                function(v)
                    if v == 0 then return end
                    local a = menu.ask
                    for _, t in ipairs(a.tree and a.tree.list or {}) do
                        if t.id == v then
                            a.edit(function(r)
                                r.talent, r.name, r.tree = v, t.name, a.tree.id
                                r.without = a.mode == "without" or nil
                            end)
                            return
                        end
                    end
                end)
        end
        local p = menu.picks
        local function Put(w, h)
            w:ClearAllPoints()
            w:SetPoint("TOPLEFT", 8, my)
            if w.Refresh then w:Refresh() end
            w:Show()
            my = my - h
        end
        Put(p.head, 20)
        -- the two talent sets only matter once you have the second one
        local ok, sets = pcall(function() return GetNumSpecGroups and GetNumSpecGroups() or 1 end)
        if (rule and rule.group) or (ok and type(sets) == "number" and sets > 1) then Put(p.group, 26) end
        Put(p.mode, 26)
        if ask.mode ~= "any" then
            ask.trees = RULES.Trees()
            local want = pend.tree or (rule and rule.talent and rule.tree)
            for _, t in ipairs(ask.trees) do -- the rule's own tree, else the one with the most points
                if t.id == want then ask.tree = t; break end
                if not want and (not ask.tree or t.points > ask.tree.points) then ask.tree = t end
            end
            ask.tree = ask.tree or ask.trees[1]
            if #ask.trees > 0 then Put(p.tree, 26) end
            Put(p.talent, 26)
        end
        return my - 4
    end

    -- the form icons of the popup. shown(key) says if one is lit, toggle(key, on) changes it
    local function FormPart(my, forms, shown, toggle)
        menu.note:ClearAllPoints()
        menu.note:SetPoint("TOPLEFT", 8, my)
        menu.note:SetWidth(200)
        menu.note:SetText("Show in (click to change):")
        menu.note:Show()
        my = my - 20
        for j, form in ipairs(forms) do
            local b = MenuToggle(j)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 8 + ((j - 1) % 7) * 28, my - math.floor((j - 1) / 7) * 28)
            b.tex:SetTexture(form.icon)
            b.stanceName = form.name
            b.shown = shown(form.key) and true or false
            PaintToggle(b)
            b:SetScript("OnClick", function(self)
                self.shown = not self.shown
                toggle(form.key, self.shown)
                PaintToggle(self)
                LayoutOwn()
                Refresh()
                if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
            end)
            b:Show()
        end
        return my - math.ceil(#forms / 7) * 28 - 6
    end

    -- a bar's own rule: the forms it shows in and the talents it needs
    local BarMenu
    function BarMenu(bar, anchor)
        local key = bar.def.key
        local rules = mine.rules.bar
        ClearMenu()
        menu.title:SetText((bar.def.name or "Bar") .. ": when it shows")
        local my = -30
        local forms = Forms()
        if #forms > 0 then
            my = FormPart(my, forms, function(k) return not (rules[key] and rules[key].forms) or rules[key].forms[k] end,
                function(k, on)
                    local rule = rules[key] or {}
                    if not rule.forms then
                        rule.forms = {}
                        for _, form in ipairs(forms) do rule.forms[form.key] = true end
                    end
                    rule.forms[k] = on or nil
                    local all = true
                    for _, form in ipairs(forms) do all = all and rule.forms[form.key] end
                    if all then rule.forms = nil end
                    rules[key] = next(rule) ~= nil and rule or nil
                end)
        end
        my = TalentPart(my, "bar", key, function() BarMenu(bar, anchor) end)
        ShowMenu(anchor, -my + 4, true)
    end

    -- a spell's options: which stances it shows in, the talents it needs, and taking it off the bar
    local SpellMenu
    function SpellMenu(bar, index, anchor, waiting)
        local e = waiting or bar.list[index]
        if not e then return end
        ClearMenu()
        menu.title:SetText(EntryName(e) or "Spell")
        local my = -30
        local forms = Forms()
        if #forms > 0 then
            my = FormPart(my, forms, function(k) return not (db.stanceHide[e.base] and db.stanceHide[e.base][k]) end,
                function(k, on)
                    local h = db.stanceHide[e.base] or {}
                    db.stanceHide[e.base] = h
                    h[k] = not on and true or nil
                end)
        end
        my = TalentPart(my, "spell", e.base, function() SpellMenu(bar, index, anchor, waiting) end)
        local r = MenuRow(1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 8, my)
        r.icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
        r.text:SetText("Take off this bar")
        r:SetScript("OnClick", function()
            if waiting then
                DropWaiting(bar, waiting)
            else
                table.remove(bar.list, index)
                SaveOrder(bar)
            end
            CloseMenu()
            LayoutOwn()
            Refresh()
        end)
        r:Show()
        ShowMenu(anchor, -my + 22 + 8)
    end

    -- the add list: every spell the game can track that is on none of your bars, as a grid of icons.
    -- Greyed icons are spells you have not learned yet: they can be added now and appear once you know them.
    local function Cell(i)
        menu.cells = menu.cells or {}
        local b = menu.cells[i]
        if b then return b end
        b = CreateFrame("Button", nil, menu)
        b:SetSize(28, 28)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
        b.edges = W.Border(b, 1, T.line, "OVERLAY")
        b:SetScript("OnEnter", function(self)
            W.SetBorder(self.edges, T.tint)
            local e = self.entry
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(EntryName(e) or "Spell", 1, 1, 1)
            if e.extra then
                local as = (e.buff == "buff" and " as a buff on you") or (e.buff == "debuff" and " as a debuff on your target") or ""
                GameTooltip:AddLine("Added by ID " .. e.base .. as .. ". Right-click to forget it.", 0.8, 0.8, 0.8, true)
            end
            if e.known then
                GameTooltip:AddLine("Click to add it to this bar.", T.accent[1], T.accent[2], T.accent[3])
            else
                GameTooltip:AddLine("Not learned yet. Click to add it now; it shows on the bar once you learn it.", T.accent[1], T.accent[2], T.accent[3], true)
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self) W.SetBorder(self.edges, T.line); GameTooltip:Hide() end)
        menu.cells[i] = b
        return b
    end
    local function AddMenu(bar, anchor)
        ClearMenu()
        menu.title:SetText("Add to: " .. (bar.def.name or "bar"))
        local free = Unplaced(bar)
        local buffBar = IsBuffBar(bar.def)
        local my = -30
        menu.note:ClearAllPoints()
        menu.note:SetPoint("TOPLEFT", 8, my)
        menu.note:SetWidth(200)
        if #free == 0 then
            menu.note:SetText("Every spell the game can track for your class is already on this bar.")
        else
            menu.note:SetText(buffBar and "Shows only while its buff is up. Greyed = not learned yet (it appears once you learn it)."
                or "Greyed = not learned yet. It can be added now and appears once you learn it.")
        end
        menu.note:Show()
        my = my - (menu.note:GetStringHeight() or 28) - 8
        local COLS = 6
        for i, e in ipairs(free) do
            local b = Cell(i)
            b.entry = e
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 8 + ((i - 1) % COLS) * 33, my - math.floor((i - 1) / COLS) * 33)
            b.tex:SetTexture(EntryIcon(e))
            b.tex:SetDesaturated(not e.known)
            b.tex:SetAlpha(e.known and 1 or 0.55)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            b:SetScript("OnClick", function(_, button)
                if button == "RightButton" then
                    if not e.extra then return end
                    DropExtra(e.base) -- a spell you added by ID: forget it again
                else
                    AddSpell(bar, e)
                end
                GameTooltip:Hide()
                CloseMenu()
                LayoutOwn()
                Refresh()
            end)
            b:Show()
        end
        my = my - math.ceil(#free / COLS) * 33 - 6
        -- any other spell, by its ID
        local row = menu.idRow
        if not row then
            row = CreateFrame("Frame", nil, menu)
            row:SetSize(200, 68)
            row.label = W.Text(row, 11, T.accent)
            row.label:SetPoint("TOPLEFT", 0, 0)
            row.label:SetText("Another spell or item, by its ID")
            row.box = CreateFrame("EditBox", nil, row)
            row.box:SetSize(122, 20)
            row.box:SetPoint("TOPLEFT", 0, -18)
            row.box:SetAutoFocus(false)
            row.box:SetNumeric(true)
            row.box:SetMaxLetters(7)
            row.box:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
            row.box:SetTextColor(1, 1, 1)
            row.box:SetTextInsets(5, 5, 0, 0)
            W.Texture(row.box, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
            W.Border(row.box, 1, T.line, "BORDER")
            row.add = W.Button(row, 70, 20, "Add")
            row.add:SetPoint("LEFT", row.box, "RIGHT", 6, 0)
            -- what the ID is: an ability (its cooldown) or an effect (a buff on you / a debuff on your target)
            row.kind = "ability"
            row.kindBox = W.Dropdown(row, 198, { { "ability", "Ability (its cooldown)" }, { "buff", "Buff on me" }, { "debuff", "Debuff on my target" } },
                function() return row.kind end, function(v) row.kind = v end)
            row.kindBox:SetPoint("TOPLEFT", 0, -44)
            if row.kindBox.Refresh then row.kindBox:Refresh() end
            row.box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            row.box:SetScript("OnEnterPressed", function() row.add:Click() end)
            row.box:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText("Add a spell or item by its ID", 1, 1, 1)
                GameTooltip:AddLine("For spells the game's list leaves out, such as racials. The ID is the number at the end of the spell's Wowhead address.", T.accent[1], T.accent[2], T.accent[3], true)
                GameTooltip:AddLine("With spell ranks, each rank has its own ID: use the rank you cast.", 0.8, 0.8, 0.8, true)
                GameTooltip:AddLine("Buffs and procs (Flurry, Enrage, a trinket's proc): pick Buff on me below and type the buff's own ID. Debuff on my target works the same for your debuffs. On a cooldown bar the icon shows the time left while the effect is up (how it looks while down is set on the Cooldowns page); on a Buffs bar it only shows while the effect is up.", 0.8, 0.8, 0.8, true)
                GameTooltip:AddLine("Trinkets and other items with a Use: effect work too - type the item's ID (from its Wowhead address) while you carry it. It shows with the item's icon and cooldown.", 0.8, 0.8, 0.8, true)
                GameTooltip:Show()
            end)
            row.box:SetScript("OnLeave", function() GameTooltip:Hide() end)
            menu.idRow = row
        end
        row.box:SetText("")
        row.kind = buffBar and "buff" or "ability"
        if row.kindBox.Refresh then row.kindBox:Refresh() end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 8, my)
        row.add:SetScript("OnClick", function()
            local e, why = AddExtra(tonumber(row.box:GetText() or ""), row.kind)
            if not e then CUI:Print("Cooldown Manager: " .. why) return end
            local placed = false
            for _, id in ipairs(mine[bar.def.key] or {}) do if id == e.base then placed = true end end -- once per bar
            if placed then
                CUI:Print("Cooldown Manager: " .. (EntryName(e) or "that spell") .. " is already on this bar.")
            else
                AddSpell(bar, e)
            end
            GameTooltip:Hide()
            CloseMenu()
            LayoutOwn()
            Refresh()
        end)
        row:Show()
        my = my - 68
        ShowMenu(anchor, -my + 8)
    end

    local function Release()
        if not held then return end
        local h = held
        held = nil
        driver:SetScript("OnUpdate", nil)
        if not h.moved then
            local strip = strips[h.bar.def.key]
            local box = strip and strip.boxes[h.index]
            if box then SpellMenu(h.bar, h.index, box) end
        end
        Refresh()
    end
    local function Cursor()
        local cx, cy = GetCursorPosition()
        local s = page:GetEffectiveScale() or 1
        return cx / s, cy / s
    end
    local function Box(strip, i)
        local b = strip.boxes[i]
        if b then return b end
        b = CreateFrame("Button", nil, strip.frame)
        b:SetSize(BOX, BOX)
        b.back = b:CreateTexture(nil, "BACKGROUND")
        b.back:SetAllPoints()
        b.back:SetColorTexture(T.bg[1], T.bg[2], T.bg[3], 1)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexCoord(TRIM, 1 - TRIM, TRIM, 1 - TRIM)
        b.edges = W.Border(b, 1, T.line, "OVERLAY")
        b.mark = b:CreateTexture(nil, "OVERLAY") -- small corner mark: this spell has a stance rule
        b.mark:SetSize(7, 7)
        b.mark:SetPoint("TOPRIGHT", -2, -2)
        b.mark:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
        b:SetScript("OnEnter", function(self)
            W.SetBorder(self.edges, T.tint)
            local e = self.waiting or (self.bar and self.bar.list[self.index])
            if not e or held then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(EntryName(e) or "Spell", 1, 1, 1)
            if self.waiting then
                GameTooltip:AddLine("Not learned yet: it shows on the bar once you learn it. Click for options.", T.accent[1], T.accent[2], T.accent[3], true)
            else
                GameTooltip:AddLine("Drag to move. Click for options.", T.accent[1], T.accent[2], T.accent[3])
            end
            local when = SpellText(e)
            if when then GameTooltip:AddLine("Shows: " .. when, 1, 1, 1, true) end
            local kind = not self.waiting and not IsBuffBar(self.bar.def) and FOLLOW.Pick(e)
            if kind then GameTooltip:AddLine("Follows your " .. (kind == "bane" and "Bane" or "Curse") .. " button.", 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self)
            if not (held and held.bar == self.bar and held.index == self.index) then W.SetBorder(self.edges, T.line) end
            GameTooltip:Hide()
        end)
        b:SetScript("OnMouseUp", Release)
        b:SetScript("OnMouseDown", function(self, button)
            if button ~= "LeftButton" or not self.bar then return end
            if self.waiting then -- not on the bar yet, so nothing to drag: just its options
                local open = menu and menu:IsShown()
                CloseMenu()
                GameTooltip:Hide()
                if not open then SpellMenu(self.bar, nil, self, self.waiting) end
                return
            end
            CloseMenu()
            GameTooltip:Hide()
            local cx, cy = Cursor()
            held = { bar = self.bar, index = self.index, x = cx, y = cy }
            driver:SetScript("OnUpdate", function()
                if not held then driver:SetScript("OnUpdate", nil) return end
                if not IsMouseButtonDown("LeftButton") then Release() return end
                local x, yy = Cursor()
                if not held.moved and (math.abs(x - held.x) > 6 or math.abs(yy - held.y) > 6) then held.moved = true end
                if not held.moved then return end
                local frame = strips[held.bar.def.key].frame
                local left, top = frame:GetLeft(), frame:GetTop()
                if not (left and top) then return end
                local list = held.bar.list
                local col = max(0, math.min(PER - 1, math.floor((x - left) / (BOX + BGAP))))
                local row = max(0, math.floor((top - yy) / (BOX + BGAP)))
                local to = max(1, math.min(#list, row * PER + col + 1))
                if to ~= held.index then
                    local e = table.remove(list, held.index)
                    table.insert(list, to, e)
                    held.index = to
                    SaveOrder(held.bar)
                    LayoutOwn()
                    Refresh()
                end
            end)
        end)
        strip.boxes[i] = b
        return b
    end
    local function Strip(bar)
        local key = bar.def.key
        local s = strips[key]
        if s then return s end
        s = { boxes = {} }
        s.label = W.Text(page, 12, T.accent)
        s.frame = CreateFrame("Frame", nil, page)
        s.plus = W.Button(s.frame, BOX, BOX, "+")
        s.plus:SetScript("OnClick", function(self)
            if menu and menu:IsShown() then CloseMenu() return end
            AddMenu(bar, self)
        end)
        -- when this bar shows: a field like the dropdowns, its popup holds the forms and talents
        s.when = CreateFrame("Button", nil, page)
        s.when:SetSize(bar.def.custom and 144 or 240, 22) -- (a bar of your own has its icon size beside it)
        W.Texture(s.when, "BACKGROUND", T.field):SetAllPoints()
        s.when.edges = W.Border(s.when, 1, T.line, "BORDER")
        s.when.label = W.Text(s.when, 12, T.text, "LEFT")
        s.when.label:SetPoint("LEFT", 8, 0)
        s.when.label:SetPoint("RIGHT", -22, 0)
        s.when.label:SetWordWrap(false)
        W.Glyph(s.when, "down", 8, T.dim, 1.5):SetPoint("RIGHT", -9, 0)
        s.when:SetScript("OnClick", function(self)
            local open = menu and menu:IsShown()
            CloseMenu()
            GameTooltip:Hide()
            if not open then BarMenu(bar, self) end
        end)
        s.when:SetScript("OnEnter", function(self)
            W.SetBorder(self.edges, T.glow)
            if menu and menu:IsShown() then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("When this bar shows", 1, 1, 1)
            GameTooltip:AddLine("Shows: " .. (BarText(key) or "always"), 1, 1, 1, true)
            if not RULES.Bar(key, CurrentStance()) then GameTooltip:AddLine("Not showing right now.", 1, 0.54, 0.17) end
            GameTooltip:AddLine("Click to pick stances or forms and talents.", T.accent[1], T.accent[2], T.accent[3], true)
            GameTooltip:Show()
        end)
        s.when:SetScript("OnLeave", function(self) W.SetBorder(self.edges, T.line); GameTooltip:Hide() end)
        if bar.def.custom then -- a bar of your own: name, size, row length and Delete sit with it
            local c = bar.def.custom
            s.name = CreateFrame("EditBox", nil, page)
            s.name:SetSize(150, 20)
            s.name:SetAutoFocus(false)
            s.name:SetMaxLetters(24)
            s.name:SetFont(CysUICompat.Font(), CysUICompat.FontSize(12), "")
            s.name:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
            s.name:SetTextInsets(5, 5, 0, 0)
            W.Texture(s.name, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
            W.Border(s.name, 1, T.line, "BORDER")
            local function SaveName(self)
                local text = strtrim(self:GetText() or "")
                if text == "" then text = c.name or "Bar" end
                c.name = text
                bar.def.name = text
                self:SetText(text)
                self:ClearFocus()
            end
            s.name:SetScript("OnEnterPressed", SaveName)
            s.name:SetScript("OnEscapePressed", function(self) self:SetText(c.name or ""); self:ClearFocus() end)
            s.name:SetScript("OnEditFocusLost", SaveName)
            s.name:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText("Click to rename this bar", 1, 1, 1)
                GameTooltip:AddLine("Its Layout mode box shows the new name after a reload.", T.accent[1], T.accent[2], T.accent[3], true)
                GameTooltip:Show()
            end)
            s.name:SetScript("OnLeave", function() GameTooltip:Hide() end)
            s.del = W.Button(page, 64, 20, "Delete")
            s.del:SetScript("OnClick", function(self)
                if not self.armed then -- second click within a few seconds deletes
                    self.armed = true
                    self.label:SetText("Sure?")
                    C_Timer.After(3, function() self.armed = nil; self.label:SetText("Delete") end)
                    return
                end
                CloseMenu()
                s.label:Hide(); s.frame:Hide(); s.name:Hide(); s.del:Hide(); s.size:Hide(); s.per:Hide(); s.type:Hide(); s.when:Hide()
                strips[key] = nil
                DeleteBar(bar)
                Refresh()
            end)
            -- bar type: a dropdown (never a click-to-cycle button)
            s.type = W.Dropdown(page, 190, { { "cd", "Type: Cooldowns" }, { "buff", "Type: Buffs (only while up)" } },
                function() return c.type == "buff" and "buff" or "cd" end,
                function(v)
                    local want = (v == "buff") and "buff" or nil
                    if c.type == want then return end
                    c.type = want -- its spells stay (a spell may sit on several bars)
                    CloseMenu()
                    Compose()
                    LayoutOwn()
                    Refresh()
                end)
            local set = db.bar[key]
            s.size = W.Stepper(page, "Icon size", function() return set.size end, function(v) set.size = v; LayoutOwn() end, 16, 64, 1, " px")
            s.per = W.Stepper(page, "Icons per row", function() return set.perRow end, function(v) set.perRow = v; LayoutOwn() end, 1, 24, 1)
        end
        strips[key] = s
        return s
    end
    local newBar = W.Button(page, 110, 22, "+ New bar")
    newBar:SetScript("OnClick", function()
        CloseMenu()
        if #db.custom >= 8 then CUI:Print("Cooldown Manager: 8 bars of your own is the limit.") return end
        NewBar()
        Refresh()
    end)
    newBar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("A new bar of your own", 1, 1, 1)
        GameTooltip:AddLine("It starts empty: click its + to put spells on it, then place it in Layout mode.", T.accent[1], T.accent[2], T.accent[3], true)
        GameTooltip:Show()
    end)
    newBar:SetScript("OnLeave", function() GameTooltip:Hide() end)

    if SETS.list then
        setup = { label = W.Text(page, 12, T.text) }
        setup.label:SetText("Setup")
        local options = { { "own", "My own bars" } }
        for _, set in ipairs(SETS.list) do options[#options + 1] = { set.key, set.name } end
        setup.pick = W.Dropdown(page, 220, options, function() return mine.set or "own" end, function(v)
            CloseMenu()
            SETS.Pick(v)
            Refresh()
        end)
        setup.reset = W.Button(page, 110, 22, "Reset setup")
        setup.reset:SetScript("OnClick", function(self)
            if not self.armed then -- second click within a few seconds
                self.armed = true
                self.label:SetText("Sure?")
                C_Timer.After(3, function() self.armed = nil; self.label:SetText("Reset setup") end)
                return
            end
            self.armed = nil
            self.label:SetText("Reset setup")
            CloseMenu()
            if mine.set then SETS.Pick(mine.set, true) end
        end)
        setup.auto = W.Checkbox(page, "Switch setup with my group role", function() return mine.setAuto ~= false end,
            function(on) mine.setAuto = on and true or false; if on then SETS.Check() end end)
    end

    local function Place(h)
        body:ClearAllPoints()
        body:SetPoint("TOPLEFT", page, "TOPLEFT", 0, editorTop - h - 14)
        page.contentHeight = -editorTop + h + 14 + bodyH
    end
    Refresh = function()
        local yy = editorTop - 28
        if not ownActive then
            edHint:SetText("Turn on Cys's own bars below (and reload) to arrange your cooldown icons here: drag to reorder, click to set stances, + to add.")
            for _, s in pairs(strips) do s.label:Hide(); s.frame:Hide() end
            if setup then for _, part in pairs(setup) do part:Hide() end end
            newBar:Hide()
            Place(-(yy - editorTop) + 34)
            return
        end
        edHint:SetText("Drag an icon to move it, click it for its options. Click + to add a spell. Shows: when a bar is up, by stance or form and by talents. Greyed = not learned yet.")
        yy = yy - max(38, math.ceil(edHint:GetStringHeight() or 0) + 10)
        if setup then
            setup.label:ClearAllPoints(); setup.label:SetPoint("TOPLEFT", 4, yy - 4); setup.label:Show()
            setup.pick:ClearAllPoints(); setup.pick:SetPoint("TOPLEFT", 60, yy); setup.pick:Refresh(); setup.pick:Show()
            setup.reset:ClearAllPoints(); setup.reset:SetPoint("LEFT", setup.pick, "RIGHT", 8, 0); setup.reset:SetShown(mine.set ~= nil)
            yy = yy - 28
            setup.auto:ClearAllPoints(); setup.auto:SetPoint("TOPLEFT", 4, yy); setup.auto:SetShown(mine.set ~= nil)
            yy = yy - (mine.set and 34 or 8)
        end
        for _, bar in ipairs(ownBars) do
            local s = Strip(bar)
            s.label:ClearAllPoints()
            s.label:SetPoint("TOPLEFT", 4, yy - 4)
            s.when.label:SetText("Shows: " .. (BarText(bar.def.key) or "always"))
            s.when:ClearAllPoints()
            s.when:SetPoint("TOPRIGHT", page, "TOPLEFT", width - 4, s.name and yy - 24 or yy)
            s.when:Show()
            if s.name then -- a bar of your own: its name can be typed over, with Delete at the far right
                s.label:Hide()
                s.name:ClearAllPoints()
                s.name:SetPoint("TOPLEFT", 4, yy + 3)
                if not s.name:HasFocus() then s.name:SetText(bar.def.name or "") end
                s.name:Show()
                s.del:ClearAllPoints()
                s.del:SetPoint("TOPRIGHT", page, "TOPLEFT", width - 4, yy + 3)
                s.del:Show()
                s.type:ClearAllPoints()
                s.type:SetPoint("LEFT", s.name, "RIGHT", 8, 0)
                if s.type.Refresh then s.type:Refresh() end
                s.type:Show()
                yy = yy - 24
                s.size:ClearAllPoints(); s.size:SetPoint("TOPLEFT", 4, yy); s.size:Refresh(); s.size:Show()
                yy = yy - 26
                s.per:ClearAllPoints(); s.per:SetPoint("TOPLEFT", 4, yy); s.per:Refresh(); s.per:Show()
                yy = yy - 28
            else
                s.label:SetText(bar.def.name or "Bar")
                s.label:Show()
                yy = yy - 26
            end
            local n = #bar.list
            local wait = Waiting(bar)
            local all = n + #wait
            local rowsN = math.floor(all / PER) + 1 -- the + box always has a place
            s.frame:ClearAllPoints()
            s.frame:SetPoint("TOPLEFT", 4, yy)
            s.frame:SetSize(PER * (BOX + BGAP), rowsN * (BOX + BGAP))
            s.frame:Show()
            for i = 1, n do
                local e = bar.list[i]
                local b = Box(s, i)
                b.bar, b.index, b.waiting = bar, i, nil
                b.tex:SetDesaturated(false)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", ((i - 1) % PER) * (BOX + BGAP), -math.floor((i - 1) / PER) * (BOX + BGAP))
                b.tex:SetTexture(EntryIcon(e))
                b.mark:SetShown(HasRule(e) and true or false)
                local isHeld = held and held.bar == bar and held.index == i
                W.SetBorder(b.edges, isHeld and T.glow or T.line)
                b.tex:SetAlpha((held and held.moved and not isHeld) and 0.6 or 1)
                b:Show()
            end
            -- spells you added but have not learned yet: greyed, after the others, so they can be taken off again
            for k, e in ipairs(wait) do
                local i = n + k
                local b = Box(s, i)
                b.bar, b.index, b.waiting = bar, nil, e
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", ((i - 1) % PER) * (BOX + BGAP), -math.floor((i - 1) / PER) * (BOX + BGAP))
                b.tex:SetTexture(EntryIcon(e))
                b.tex:SetDesaturated(true)
                b.tex:SetAlpha(0.5)
                b.mark:SetShown(HasRule(e) and true or false)
                W.SetBorder(b.edges, T.line)
                b:Show()
            end
            for i = all + 1, #s.boxes do s.boxes[i]:Hide(); s.boxes[i].bar = nil; s.boxes[i].waiting = nil end
            s.plus:ClearAllPoints()
            s.plus:SetPoint("TOPLEFT", (all % PER) * (BOX + BGAP), -math.floor(all / PER) * (BOX + BGAP))
            yy = yy - rowsN * (BOX + BGAP) - 8
        end
        newBar:ClearAllPoints()
        newBar:SetPoint("TOPLEFT", 4, yy)
        newBar:Show()
        yy = yy - 30
        Place(-(yy - editorTop))
    end
    page.RefreshStances = Refresh
    -- redraw while the page is open when your spells change (talent swap): no reload needed to see them
    pageRefresh = function() if page:IsVisible() then Refresh() end end
    page:HookScript("OnHide", function() CloseMenu(); held = nil; driver:SetScript("OnUpdate", nil) end)

    y = 0 -- from here on everything sits in the body frame under the editor

    local function Check(label, key)
        W.Checkbox(body, label, function() return db[key] end, function(on) db[key] = on end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    ----------------------------------------------------------------------------
    -- Cys's own bars
    ----------------------------------------------------------------------------
    W.Header(body, "Cys's own bars", width):SetPoint("TOPLEFT", 0, y)
    y = y - 30
    Check("Use Cys's own bars for the cooldown and utility rows (reload)", "own")
    Check("Move the tracked buffs and buff bars in Layout mode too (reload)", "carry")
    W.Checkbox(body, "Close the gap when a tracked buff is not up (reload)", function() return db.pack end,
        function(on) db.pack = on end):SetPoint("TOPLEFT", 24, y)
    y = y - 26
    local function BarStep(label, key, field, lo, hi, suffix)
        W.Stepper(body, label, function() return db.bar[key][field] end, function(v) db.bar[key][field] = v; LayoutOwn() end, lo, hi, 1, suffix)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 28
    end
    BarStep("Main: icon size", "main", "size", 20, 64, " px")
    BarStep("Main: icons per row", "main", "perRow", 1, 24)
    BarStep("Utility: icon size", "utility", "size", 16, 64, " px")
    BarStep("Utility: icons per row", "utility", "perRow", 1, 24)
    local function OwnCheck(label, key)
        W.Checkbox(body, label, function() return db[key] end, function(on) db[key] = on; LayoutOwn() end):SetPoint("TOPLEFT", 4, y)
        y = y - 26
    end
    Check("Show your stance or form as its own icon (reload)", "stance")
    W.Checkbox(body, "Show every stance, with the current one lit", function() return db.stanceAll end,
        function(on) db.stanceAll = on; LayoutStance() end):SetPoint("TOPLEFT", 24, y)
    y = y - 26
    W.Stepper(body, "Stance icon size", function() return db.stanceSize end, function(v) db.stanceSize = v; LayoutStance() end, 16, 64, 1, " px")
        :SetPoint("TOPLEFT", 24, y)
    y = y - 30
    W.Checkbox(body, "Only show spells you know in your current talent spec", function() return db.talentCheck end,
        function(on) db.talentCheck = on; QueueSync() end):SetPoint("TOPLEFT", 4, y)
    y = y - 26
    if CLASS == "WARLOCK" then OwnCheck("Curse and Bane icons follow my Curse and Bane buttons", "follow") end
    OwnCheck("Grey out an icon while it is on cooldown", "grey")
    OwnCheck("Red icon when your target is out of range for it", "range")
    OwnCheck("Show the global cooldown sweep", "gcd")
    OwnCheck("Tooltips on hover", "tips")
    OwnCheck("Buff and debuff time on the icon (gold number and line)", "auraTime")
    W.Checkbox(body, "Also on spells you added by ID", function() return db.extraAura end,
        function(on) db.extraAura = on; Compose(); LayoutOwn() end):SetPoint("TOPLEFT", 24, y)
    y = y - 26
    W.Checkbox(body, "Battle Shout from other Warriors lights your Battle Shout icon", function() return db.shoutAny end,
        function(on) db.shoutAny = on; Compose(); LayoutOwn() end):SetPoint("TOPLEFT", 24, y)
    y = y - 26
    local styleLab = W.Text(body, 12, T.text)
    styleLab:SetPoint("TOPLEFT", 24, y - 4)
    styleLab:SetText("Where the time goes")
    W.Dropdown(body, 250, { { "auto", "middle on small icons, top on big" }, { "middle", "middle (replaces the cooldown number)" }, { "top", "top (small, with the cooldown)" } },
        function() return db.auraStyle end, function(v) db.auraStyle = v; LayoutOwn() end):SetPoint("TOPLEFT", 190, y)
    y = y - 28
    W.Stepper(body, "Number size when at the top", function() return db.auraSize end, function(v) db.auraSize = v; ApplyFonts() end, 8, 24, 1)
        :SetPoint("TOPLEFT", 24, y)
    y = y - 30
    local idleLab = W.Text(body, 12, T.text)
    idleLab:SetPoint("TOPLEFT", 4, y - 4)
    idleLab:SetText("Buffs added by ID while not up")
    W.Dropdown(body, 250, { { "full", "full color" }, { "faded", "faded (see-through)" }, { "dim", "dim and grey" } },
        function() return db.buffIdle end, function(v) db.buffIdle = v; LayoutOwn() end):SetPoint("TOPLEFT", 190, y)
    y = y - 32
    y = y - 6
    local ownNote = W.Notes(body, 4, y, width, "", {
        { "Setup", "Shaman: fills your bars for tanking, damage (Enhancement or Elemental) or healing. The damage role in a group uses the damage setup you picked last. Each one keeps your own changes, and My own bars brings back what you had. With Switch setup with my group role on, tank, damage and healer in a group pick it for you, and leaving goes back to the one you use alone. Racials and long cooldowns go on bars named Racials and Aux when you have them, else on the Utility bar; buffs need a bar of the Buffs type. Also /cuisetup tank, enhancement, elemental, resto or own." },
        { "Moving them", "open Layout mode (top of this window) and drag Cooldowns: main, utility, buffs and buff bars, and Stance." },
        { "Stance icon", "for classes with stances or forms. With it on you can take the stance out of the game's Tracked Buffs (Choose spells) so it is not shown twice. While you are stealthed it shows Prowl (Druid, in Cat Form) or Stealth (Rogue)." },
        { "The game's rows", "the cooldown and utility rows are faded out while Cys's bars are on. The tracked buffs and buff bars stay the game's own icons (addons can't read buffs in combat); the second switch only lets you place them in Layout mode. Their icon size is still in Edit Mode." },
        { "Tracked buffs", "to place them, tick the second switch above and drag Cooldowns: buffs in Layout mode. Which buffs are tracked, and their order, is set in the game's own window (Choose spells, Tracked Buffs) - they are the game's icons, so they can't be edited here." },
        { "Bars of your own", "New bar (under Your bars) adds an empty bar: fill it from its + box, set its size beside it, and drag it in Layout mode like the others. Rename it by typing over its name. A spell can go on several bars (once per bar): its cooldown on one, its buff on another." },
        { "When a bar shows", "the Shows box beside each bar: pick the stances or forms it is for, one of your two talent sets, or a talent you need to have (or not have). The same choices for a single spell are in its options (click its icon). Each class keeps its own choices. A bar that is not showing keeps its place, so nothing lined up with it moves. A form you learn later has to be ticked on a bar that is limited to some forms." },
        { "Buff and debuff time", "while an ability's own effect is running (your Rend on the target, Battle Shout on you) its icon shows the time left in gold with a gold line along the bottom. In the middle: the cooldown's own number steps aside while the effect runs (its sweep stays), so there is one number to read - the default on icons under 36 px. At the top: a small number above the cooldown's. The middle number uses the bar's timer size." },
        { "Battle Shout", "another Warrior's Battle Shout on you counts too (any rank), so your icon lights up with its time and you know not to recast. Other buffs still show only your own cast." },
        { "Buffs by ID", "in a bar's + box, pick Buff on me (or Debuff on my target) under the ID box and type the effect's own spell ID - for procs and buffs the game's list leaves out, like Flurry. While the effect is up it shows the time left; while it is down it shows as set in Buffs added by ID while not up (full color, faded or dim). Addons can't read buffs in a fight, so on a cooldown bar it can't hide itself while the buff is down - use a Buffs bar for that: there the buffs that are up sit side by side." },
        { "Talent specs", "with Only show spells you know on, a talent spell from your other spec (Bloodthirst after swapping to Arms) leaves the bar and comes back in the same spot when you swap back." },
        { "New ranks", "when you learn a new rank, the spell keeps its place on your bar (and its stance hiding)." },
        { "Gap", "uses Gap between icons below." },
    })
    y = y - ((ownNote and ownNote.GetHeight and ownNote:GetHeight() or 96) + 14)

    y = y - 10
    W.Header(body, "Look of the game's rows", width):SetPoint("TOPLEFT", 0, y)
    y = y - 30
    Check("Cys look on the cooldown icons (reload)", "look")
    Check("Flat buff bars in your Border color (reload)", "bars")
    Check("Yellow shade while its buff or debuff is running", "shade")
    y = y - 4
    W.Stepper(body, "Gap between icons", function() return db.gap end, function(v) db.gap = v; ApplyGaps(); LayoutOwn(); LayoutStance() end, 0, 12, 1, " px")
        :SetPoint("TOPLEFT", 4, y)
    y = y - 28

    y = y - 10
    W.Header(body, "Numbers", width):SetPoint("TOPLEFT", 0, y)
    y = y - 30
    local function Step(label, key, lo, hi)
        W.Stepper(body, label, function() return db[key] end, function(v) db[key] = v; ApplyFonts() end, lo, hi, 1)
            :SetPoint("TOPLEFT", 4, y)
        y = y - 28
    end
    Step("Timer: main cooldowns", "timerBig", 10, 32)
    Step("Timer: utility and buffs", "timerSmall", 8, 24)
    Step("Stacks and charges", "stacks", 8, 24)

    y = y - 12
    local topNote = W.Notes(body, 4, y, width, "", {
        { "Which spells show", "the Choose spells button above opens the game's Cooldown Manager - drag spells between Essential, Utility and Tracked Buffs there." },
        { "Yellow shade", "the game tints an icon while that ability's debuff is on your target or its buff is on you (Rend, for example). Off: only the timer shows. It applies to the game's rows, not to Cys's own bars." },
        { "The game's rows", "position, icon size, rows and visibility are in the game's Edit Mode (Esc, then Edit Mode). Cys's own bars replace that." },
    })
    y = y - ((topNote and topNote.GetHeight and topNote:GetHeight() or 84) + 12)

    bodyH = -y + 24
    body:SetHeight(bodyH)
    Refresh()
end, function(page) if page and page.RefreshStances then page.RefreshStances() end end)


    end,
})
