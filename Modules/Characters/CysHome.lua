--------------------------------------------------------------------------------
-- Cys's UI - CysUI Home
--
-- One window for everything: a 3D view of your character, your favorite commands with a live line each, every
-- other command under them, and all your characters. Opened with the minimap button, /cyshome or a key.
--   Home         favorites, commands, your other characters
--   Characters   every character: level, rested XP, gold, last played; click one for gear, currencies, professions
--   Items        search the gear, bags and bank of all characters
--   Currencies   who holds how much of each currency
--   Legacy       unfinished Legacy challenges, closest to done first (CysLegacy.lua)
--   Notebook     notes, highlights and feedback (Modules\Notebook)
--   Settings     the settings window (Config.lua)
-- What a command opens stays in here too: its window is moved inside while it is open ("Windows inside Home" below).
-- The character data comes from CysCharacters.lua.
--
-- Commands only call Cys's UI's own functions and the slash commands of Cys's other addons (looked up when the
-- window opens, so nothing here depends on them). Nothing opens Blizzard's own windows: that would taint them.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local Chars = CUI.Characters

local Home = {}
CUI.Home = Home

local floor, max, min, format = math.floor, math.max, math.min, string.format
local WIDTH, HEIGHT, HEAD_H, FOOT_H, LEFT_W, STRIP_H = 1120, 700, 46, 44, 350, 65
local BODY_H = HEIGHT - 2 - HEAD_H - FOOT_H
local PAD, RIGHT_W = 20, 728
local MEDIA = "Interface\\AddOns\\CysUI\\Media\\"
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local WHITE, SOFT, GREY = { 0.95, 0.95, 0.95 }, { 0.79, 0.81, 0.84 }, W.GREY
local BLUE, GREEN = { 0.29, 0.53, 0.86 }, { 0.31, 0.84, 0.42 }
local FAVS = { "best", "items", "legacy", "guildhall" } -- to start with
local MAX_FAVS = 4

BINDING_NAME_CYSUI_HOME = "CysUI Home"
BINDING_NAME_CYSUI_NOTE = "CysUI Notebook: new note"

function Home.DB()
    CysUIDB.home = CysUIDB.home or {}
    local db = CysUIDB.home
    if not db.favs then db.favs = { unpack(FAVS) } end
    for i = #db.favs, 1, -1 do if db.favs[i] == "upgrade" then table.remove(db.favs, i) end end -- that module is gone (0.58.67)
    return db
end
local DB = Home.DB

local frame, model
local tab, picked = "home", nil -- picked = the character (its key) the Characters page and the left side show
local search = ""
local pages, tabs, tiles, cmdRows = {}, {}, {}, {}
local everyone, total = {}, 0
local live = {} -- [command id] = its line, worked out after the window opens

--------------------------------------------------------------------------------
-- Commands
--------------------------------------------------------------------------------
local function Slash(key) return type(SlashCmdList[key]) == "function" and SlashCmdList[key] or nil end
local function Key(action, fallback)
    local k = GetBindingKey and GetBindingKey(action)
    return k and (GetBindingText and GetBindingText(k) or k) or fallback
end
local function Plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

-- frame: the name of the window that cmd opens; it is shown inside Home. toggle: close it with cmd too (the addon
-- remembers that it was closed). none: said when there is nothing to open.
-- run: opens it. It answers true when Home should stay open, or with a line to show at the bottom.
-- cmd: the slash command's name in SlashCmdList (then no run is needed). type: what the player can type.
-- module: only listed when that module is running. live: the line under it in Favorites.
local COMMANDS = {
    { group = "Gear and notes",
        { id = "best", label = "Best Dungeons", icon = "dungeon", module = "dungeons", cmd = "CYSBEST", frame = "CysBestDungeonsFrame", type = "/cysbest",
          text = "Which dungeon at your level has the most upgrades for you, and who drops them.", sub = "Upgrades by dungeon",
          live = function()
              local bd = CUI.BestDungeons
              if not bd then return end
              if not bd.API() then return "Needs Forever Leveling BiS" end
              local name, n = bd.Top()
              if name then return Plural(n, "upgrade", "upgrades") .. " in " .. name end
              if name == false then return "No upgrades right now" end
          end },
        { id = "items", label = "Search my items", icon = "search", run = function() Home.Open("items") return true end,
          text = "Find an item in the gear, bags and bank of all your characters.", sub = "All your characters" },
        { id = "crates", label = "Crates", icon = "crate", module = "crates", cmd = "CYSCRATES", frame = "CysCratesFrame", type = "/cuicrates",
          text = "What your Waylaid Crates still need.", sub = "What they still need" },
        { id = "audit", label = "Raid audit", icon = "eye", cmd = "CYSAUDIT", frame = "CysAuditFrame", type = "/cysaudit",
          text = "Gear, enchants and consumables of your raid.", sub = "Is the raid ready?" },
        { id = "notebook", label = "Notebook", icon = "list", module = "notebook", type = "/note", run = function() CUI.Notebook.Open() return true end,
          text = "Your own notes, and your highlights: levels, professions, first boss kills and more.", sub = "Notes and highlights",
          live = function()
              local m = CUI.Notebook.db.marks[1]
              return m and m.text or Plural(#CUI.Notebook.db.notes, "note", "notes")
          end },
        { id = "feedback", label = "Feedback", icon = "chat", module = "notebook", run = function() CUI.Notebook.Open("feedback") return true end,
          text = "Tell Cys about a bug in CysUI, or an idea for it.", sub = "Bugs and ideas to Cys" },
    },
    { group = "Character",
        { id = "legacy", label = "Legacy", icon = "star", run = function() Home.Open("legacy") return true end, type = "/cyslegacy",
          text = "Your unfinished Legacy challenges, the ones closest to done first.", sub = "Closest to done first",
          live = function()
              local near, started = 0, 0
              for _, e in ipairs(CUI.Legacy.List("started")) do
                  started = started + 1
                  if (e.share or 0) >= 0.8 then near = near + 1 end
              end
              if near > 0 then return Plural(near, "challenge", "challenges") .. " nearly done" end
              return started > 0 and Plural(started, "challenge", "challenges") .. " started" or "Pick one to start"
          end },
        { id = "talents", label = "Talent Planner", icon = "tree", module = "talentplan", type = "/cuitalents",
          text = "Plan your talents ahead. It shows over your talents window.", sub = "Plan your next points",
          run = function()
              if CUI.TalentPlan.Open() then return end
              return "The planner is ready: press " .. Key("TOGGLETALENTS", "N") .. " to open your talents."
          end },
        { id = "scout", label = "Spell Scout", icon = "book", module = "levelup", cmd = "CYSLEVELUP", frame = "CysLevelUpBox", type = "/cuilevel",
          text = "Which spells to buy at your level and which to skip.", sub = "What to train now" },
        { id = "ranks", label = "Spell ranks", icon = "ranks", module = "ranks", type = "/cuiranks",
          text = "Ranks you are missing and what they cost. It shows beside your spellbook.", sub = "Ranks you are missing",
          run = function()
              if CUI.OpenSpellRanks() then return end
              return "Spell ranks are ready: press " .. Key("TOGGLESPELLBOOK", "P") .. " to open your spellbook."
          end },
        { id = "recipes", label = "Recipes", icon = "flask", module = "recipes", cmd = "CYSRECIPES", type = "/cuirecipes",
          frame = "CysRecipesFrame", toggle = true, none = "No recipe tracked yet: tick Track Recipe in a profession window.",
          text = "The recipes you track, with the materials you have and still need.", sub = "Tracked recipes" },
        { id = "macros", label = "Class macros", icon = "macro", module = "classmacros", page = "Class Macros", type = "/cuimacros",
          text = "A set of macros for each class, saved and loaded for you.", sub = "Saved per class" },
        { id = "click", label = "Click-casting", icon = "mouse", module = "clickcast", page = "Click-Casting", type = "/cuiclick",
          text = "Cast on unit frames with a click.", sub = "Cast on frames" },
        { id = "fishing", label = "Fishing", icon = "hook", module = "fishing", type = "/cysfish",
          text = "Pole on, one key to cast and reel in. Your weapons come back when you walk away. Press it again to stop.", sub = "Start fishing mode",
          run = function() return CUI.Fishing.Toggle() end,
          live = function() return CUI.Fishing and CUI.Fishing.Live() end },
    },
    { group = "Group",
        { id = "ready", label = "Ready window", icon = "check", module = "readycheck", cmd = "CYSREADY", type = "/cysready",
          frame = "CysReadyCheckFrame", none = "The Ready window can't open during a fight.",
          text = "One row per player: ready or not, buffs, flask and food.", sub = "Buffs, flasks and food" },
        { id = "recruit", label = "Recruiter", icon = "horn", module = "recruit", cmd = "CYSRECRUIT", type = "/cuirecruit",
          frame = "CysRecruitFrame", toggle = true, left = true, hold = true, -- left: conversations open beside it
          text = "Find players for your guild and answer them in one place.", sub = "Find guild members" },
        { id = "rolls", label = "Roll Tracker", icon = "dice", module = "rolls", cmd = "CYSROLLTRACKER", frame = "CysRollTrackerFrame", toggle = true, type = "/crt",
          text = "Every roll in one list, with the winner on top.", sub = "Rolls and loot" },
        { id = "meter", label = "Damage meter", icon = "bars", cmd = "CYSMETER", frame = "CysMeterReportFrame", type = "/cysmeter",
          text = "The fight report: damage, healing, deaths and more for each fight.", sub = "Fight report" },
        { id = "runs", label = "Runs", icon = "clock", module = "runs", page = "Dungeon Runs", type = "/cuiruns",
          text = "Your dungeon runs: time, XP and gold.", sub = "Time, XP and gold",
          live = function()
              local r = CUI.Runs and CUI.Runs.Last()
              return r and r.name and "Last: " .. r.name or "No runs saved yet"
          end },
        { id = "avrep", label = "AV reputation", icon = "shield", module = "avrep", cmd = "CYSAVREP", frame = "CysAVRepFrame", type = "/cysav",
          text = "What each Alterac Valley gave you, and about how many are left to Exalted.", sub = "Battles left to Exalted",
          live = function() return CUI.AVRep and CUI.AVRep.Live() end },
        { id = "friends", label = "Friends", icon = "friends", module = "friends", cmd = "CYSFRIENDS", type = "/cfriends",
          frame = "CysFriendsFrame", size = { 600, 552 },
          text = "Friends, guild and raid in one window.", sub = "Friends, guild and raid",
          live = function()
              local n = C_FriendList and C_FriendList.GetNumOnlineFriends and C_FriendList.GetNumOnlineFriends() or 0
              local _, bn = BNGetNumFriends()
              return Plural(n + (bn or 0), "friend", "friends") .. " online"
          end },
    },
    { group = "My addons",
        { id = "pvp", label = "PvP Planner", icon = "flag", cmd = "CYSPVPPLANNER", frame = "CysPvPPlannerFrame", type = "/cyspvp",
          text = "Pick PvP gear and see the honor, marks and reputation you still need.", sub = "Honor, marks and rep" },
        { id = "guildhall", label = "Guild Hall", icon = "hall", cmd = "CYSGUILDHALL", frame = "CysGuildHallFrame", type = "/guildhall",
          text = "Roster, crafters, guild bank and calendar of your guild.", sub = "Your guild",
          live = function()
              if not IsInGuild() then return "Not in a guild" end
              local _, on = GetNumGuildMembers()
              on = max(0, (on or 1) - 1) -- not counting you
              return on == 0 and "No one else online" or Plural(on, "guildmate", "guildmates") .. " online"
          end },
        { id = "farm", label = "Farm Ledger", icon = "coin", cmd = "CYSFARM", frame = "CysFarmFrame", toggle = true, hold = true, type = "/cysfarm",
          text = "Gold per hour and what your farming session brought in.", sub = "Gold per hour" },
        { id = "attune", label = "Attune guide", icon = "key", cmd = "CYSATTUNE", frame = "CysAttuneGuideFrame", reopen = true, type = "/cysattune",
          text = "Attunements, dungeon quests and Tier 0.5, step by step.", sub = "Step by step" },
        { id = "family", label = "Family chat", icon = "chat", cmd = "CYSFAMILY", frame = "CysFamilySettings", type = "/cysfam",
          text = "Chat windows of their own for the friends you pick.", sub = "Pop-out chats" },
        { id = "paladin", label = "Paladin guide", icon = "shield", cmd = "CYSPAL", frame = "CysPalFrame", reopen = true, type = "/cyspal", class = "PALADIN",
          text = "Leveling a Paladin with AoE, step by step.", sub = "AoE leveling" },
    },
}
local BY_ID = {}
for _, g in ipairs(COMMANDS) do for _, c in ipairs(g) do BY_ID[c.id] = c end end
-- not in the list, only opened from its settings page
BY_ID.heal = { id = "heal", label = "Heal Advisor", module = "healadvisor", cmd = "CYSRANK", arg = "open", frame = "CysHealAdvisorFrame",
    text = "Which heal rank to use for what.", none = "The Heal Advisor covers Druids, Paladins, Priests and Shamans." }

local function Available(c)
    if c.class then
        local _, mine = UnitClass("player")
        if mine ~= c.class then return false end
    end
    if c.module then
        local def = CUI.modules[c.module]
        if not def or not def.loadedEnabled or def.resting or not CUI:ClassAllowed(def) then return false end
    end
    return c.cmd == nil or Slash(c.cmd) ~= nil
end

local function Run(c)
    if c.page then Home.Settings(c.page) return end
    if c.frame then Home.OpenTool(c) return end
    local ok, say
    if c.run then ok, say = xpcall(c.run, geterrorhandler())
    else ok = xpcall(function() Slash(c.cmd)("") end, geterrorhandler()) end
    if not ok then return end
    if type(say) == "string" then Home.Say(say)
    elseif not say and not DB().stay then frame:Hide() end
end

local function FavIndex(id)
    for i, f in ipairs(DB().favs) do if f == id then return i end end
end
-- favorites that can be shown here (another class's addon or a switched-off module keeps its place in the list)
local function ShownFavs()
    local out = {}
    for _, id in ipairs(DB().favs) do
        if #out < MAX_FAVS and BY_ID[id] and Available(BY_ID[id]) then out[#out + 1] = BY_ID[id] end
    end
    return out
end
local function ToggleFav(c)
    local i = FavIndex(c.id)
    if i then
        table.remove(DB().favs, i)
        Home.Say(c.label .. " is out of your Favorites.")
    elseif #ShownFavs() >= MAX_FAVS then
        Home.Say("Favorites is full. Right-click one of the four on top to make room.")
        return
    else
        tinsert(DB().favs, c.id)
        Home.Say(c.label .. " is in your Favorites.")
    end
    GameTooltip:Hide()
    Home.Refresh()
    Home.Live()
end

--------------------------------------------------------------------------------
-- Small pieces
--------------------------------------------------------------------------------
local ICON_AT = {}
for i, n in ipairs({ "dungeon", "up", "star", "hall", "list", "eye", "tree", "book", "ranks", "flask", "check", "horn", "dice", "bars",
                     "friends", "flag", "coin", "key", "turn", "search", "macro", "mouse", "crate", "chat", "clock", "shield", "bag", "plus", "hook" }) do
    ICON_AT[n] = i - 1
end
local tinted = {} -- icons and lights in the theme color: they follow the Border color setting
local function Tint(t, a)
    t.cysAlpha = a or 1
    tinted[t] = true
    t:SetVertexColor(T.brand[1], T.brand[2], T.brand[3], t.cysAlpha)
end
W.OnBorderStyle(function() for t in pairs(tinted) do Tint(t, t.cysAlpha) end end)

local function SetIcon(t, name)
    local i = ICON_AT[name] or 0
    local x, y = i % 8, floor(i / 8)
    t:SetTexCoord(x / 8, (x + 1) / 8, y / 4, (y + 1) / 4)
end
local function Icon(parent, size, alpha)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(MEDIA .. "HomeIcons")
    t:SetSize(size, size)
    Tint(t, alpha)
    return t
end

local function Text(parent, size, color, justify, w)
    local t = W.Text(parent, size, color, justify)
    t:SetWordWrap(false)
    if w then t:SetWidth(w) end
    return t
end

-- a gold title with a line behind it, and room for a grey text at the end
local function Heading(parent, x, y, w, text)
    local h = CreateFrame("Frame", nil, parent)
    h:SetPoint("TOPLEFT", x, y)
    h:SetSize(w, 20)
    h.text = Text(h, 15, T.accent)
    h.text:SetPoint("LEFT")
    h.right = Text(h, 14, GREY, "RIGHT")
    h.right:SetPoint("RIGHT")
    local line = W.Texture(h, "ARTWORK", T.line)
    line:SetHeight(1)
    line:SetPoint("LEFT", h.text, "RIGHT", 10, 0)
    function h:Set(t, right)
        self.text:SetText(t); self.right:SetText(right or "")
        if (right or "") == "" then line:SetPoint("RIGHT", self, "RIGHT", 0, 0) else line:SetPoint("RIGHT", self.right, "LEFT", -10, 0) end
    end
    h:Set(text)
    return h
end

-- a scrolling list of rows. make(row) builds one, fill(row, entry) paints it
local function List(parent, x, y, w, rowH, count, make, fill)
    local l = CreateFrame("Frame", nil, parent)
    l:SetPoint("TOPLEFT", x, y)
    l:SetSize(w, rowH * count)
    l:EnableMouseWheel(true)
    l.rows, l.data, l.off = {}, {}, 0
    local thumb = W.Texture(l, "ARTWORK", { 0.24, 0.27, 0.32 })
    thumb:SetWidth(3)
    function l:Paint()
        self.off = max(0, min(self.off, #self.data - count))
        for i = 1, count do
            local e, r = self.data[i + self.off], self.rows[i]
            if e and not r then
                r = CreateFrame("Button", nil, self)
                r:SetSize(w, rowH)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
                r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                r.bg = W.Texture(r, "BACKGROUND", T.selected)
                r.bg:SetAllPoints()
                r.edge = W.Texture(r, "ARTWORK", T.tint)
                r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT"); r.edge:SetWidth(2)
                local rule = W.Texture(r, "BORDER", { T.line[1], T.line[2], T.line[3], 0.6 })
                rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT"); rule:SetHeight(1)
                function r:Light() self.bg:SetShown(self.hot or self.on or false); self.edge:SetShown(self.on or false) end
                r:SetScript("OnEnter", function(s) s.hot = true; s:Light(); if s.Tip and s.entry then s:Tip(s.entry) end end)
                r:SetScript("OnLeave", function(s) s.hot = false; s:Light(); GameTooltip:Hide() end)
                r:SetScript("OnClick", function(s, button) if s.Click and s.entry then s:Click(s.entry, button) end end)
                make(r)
                self.rows[i] = r
            end
            if r then
                r.entry = e
                r:SetShown(e ~= nil)
                if e then fill(r, e); r:Light() end
            end
        end
        local h, n = rowH * count, #self.data
        thumb:SetShown(n > count)
        if n > count then
            local size = max(24, h * count / n)
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPLEFT", self, "TOPRIGHT", 5, -(h - size) * self.off / (n - count))
        end
    end
    function l:Set(data, top) self.data = data; if top then self.off = 0 end; self:Paint() end
    l:SetScript("OnMouseWheel", function(s, delta) s.off = s.off - delta * 2; GameTooltip:Hide(); s:Paint() end)
    return l
end

local function Bar(parent, w, h, color)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(w, h)
    W.Texture(b, "BACKGROUND", T.field):SetAllPoints()
    W.Border(b, 1, T.line, "BORDER")
    b.fill = W.Texture(b, "ARTWORK", color or T.brand)
    b.fill:SetPoint("TOPLEFT", 1, -1); b.fill:SetPoint("BOTTOMLEFT", 1, 1)
    function b:Set(share, c)
        share = max(0, min(1, share or 0))
        self.fill:SetShown(share > 0)
        self.fill:SetWidth(max(1, (w - 2) * share))
        if c then self.fill:SetColorTexture(c[1], c[2], c[3], 1) end
    end
    return b
end

Home.Kit = { Text = Text, Heading = Heading, List = List } -- for pages made in other files (Notebook)

--------------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------------
local Commas = Chars.Commas
local G = "|cFFE8B54Ag|r"
local function Gold(copper)
    copper = floor(copper or 0)
    if copper >= 10000 then return Commas(floor(copper / 10000)) .. G end
    if copper >= 100 then return floor(copper / 100) .. "|cFFB9BDC5s|r" end
    return copper .. "|cFFC98A5Bc|r"
end
local function FullIn(sec)
    if sec <= 0 then return "Full" end
    local h = floor(sec / 3600 + 0.5)
    if h >= 24 then return format("Full in %dd %dh", floor(h / 24), h % 24) end
    if h >= 1 then return format("Full in %dh", h) end
    return format("Full in %dm", max(1, floor(sec / 60 + 0.5)))
end
local function Now() return (GetServerTime and GetServerTime()) or time() end
local function Ago(t)
    if not t then return "?" end
    local days = floor((Now() - t) / 86400)
    if days < 1 then
        local h = floor((Now() - t) / 3600)
        return h < 1 and "Just now" or h .. (h == 1 and " hour ago" or " hours ago")
    end
    return days == 1 and "Yesterday" or days < 14 and days .. " days ago" or date("%b %d", t)
end
local function Everyone(n) return n == 1 and "" or n == 2 and " on both" or " on all " .. n end
local function IconText(icon) return icon and format("|T%s:15:15:0:0:64:64:5:59:5:59|t  ", tostring(icon)) or "" end
local function ItemName(id, name)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, _, _, q = pcall(get, id)
    local c = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return c and format("|cFF%02X%02X%02X%s|r", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5), name) or name
end
local function OwnersText(owners)
    local out = {}
    for _, o in ipairs(owners) do out[#out + 1] = Chars.ClassName(o.c) .. " " .. Commas(o.total) end
    return table.concat(out, "    ")
end
local function Sel()
    for _, e in ipairs(everyone) do if e.key == picked then return e end end
    return everyone[1]
end
local function Durability()
    local have, of = 0, 0
    for slot = 1, 18 do
        local a, b = GetInventoryItemDurability(slot)
        if a and b and b > 0 then have, of = have + a, of + b end
    end
    return of > 0 and floor(have / of * 100 + 0.5) or nil
end

local function TipChar(row, e)
    local r, g, b = Chars.ClassColor(e.c.class)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.c.name or "?", r, g, b)
    GameTooltip:AddDoubleLine("Gold", Chars.MoneyText(e.money), 0.8, 0.8, 0.8, 1, 1, 1)
    if e.pct then GameTooltip:AddDoubleLine("Rested", format("%d%% of a level", floor(e.pct + 0.5)), 0.8, 0.8, 0.8, 0.45, 0.7, 1) end
    local what, at, how
    if e.pct then what, at, how = Chars.PaceText(e.key) end
    if what then
        GameTooltip:AddDoubleLine(what, at, 0.8, 0.8, 0.8, 1, 1, 1)
        if how then GameTooltip:AddDoubleLine(" ", how, 0.8, 0.8, 0.8, 0.6, 0.6, 0.6) end
    end
    if not e.me then
        if e.pct then GameTooltip:AddDoubleLine("Logged out", e.resting and "resting (inn or city)" or "not resting", 0.8, 0.8, 0.8, 1, 1, 1) end
        GameTooltip:AddDoubleLine("Last played", Ago(e.c.time), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Shift + right-click to forget this character", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end
local function ClickChar(_, e, button)
    if button == "RightButton" then
        if e.me or not IsShiftKeyDown() then return end
        Chars.Forget(e.key)
        GameTooltip:Hide()
        if picked == e.key then picked = nil end
        Home.Refresh()
    else
        picked = e.key
        Home.Open("characters")
    end
end

--------------------------------------------------------------------------------
-- Home page
--------------------------------------------------------------------------------
local function CommandTip(b, c)
    GameTooltip:SetOwner(b, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(c.label, T.accent[1], T.accent[2], T.accent[3])
    GameTooltip:AddLine(c.text, 1, 1, 1, true)
    if c.type then GameTooltip:AddLine("Or type " .. c.type, 0.63, 0.65, 0.69) end
    GameTooltip:AddLine(FavIndex(c.id) and "Right-click to take it out of Favorites" or "Right-click to put it in Favorites", 0.63, 0.65, 0.69)
    GameTooltip:Show()
end

local function MakeTile(p, i)
    local w = (RIGHT_W - 30) / 4
    local b = CreateFrame("Button", nil, p)
    b:SetSize(w, 104)
    b:SetPoint("TOPLEFT", PAD + (i - 1) * (w + 10), -45)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.bg = W.Texture(b, "BACKGROUND", T.card)
    b.bg:SetAllPoints()
    b.edges = W.Border(b, 1, T.line, "BORDER")
    b.icon = Icon(b, 28)
    b.icon:SetPoint("TOPLEFT", 14, -10)
    b.name = Text(b, 16, WHITE, "LEFT", w - 28)
    b.name:SetPoint("TOPLEFT", 15, -43)
    b.sub = Text(b, 13, GREY, "LEFT", w - 26)
    b.sub:SetPoint("TOPLEFT", 15, -64)
    b.sub:SetWordWrap(true) -- a long dungeon name goes on a second line
    b.sub:SetMaxLines(2)
    function b:Light()
        local hot = self.hot and self.c
        local bg = hot and T.selected or T.card
        self.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
        W.SetBorder(self.edges, hot and T.tint or T.line)
    end
    b:SetScript("OnEnter", function(s) s.hot = true; s:Light(); if s.c then CommandTip(s, s.c) end end)
    b:SetScript("OnLeave", function(s) s.hot = false; s:Light(); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(s, button)
        if not s.c then return end
        if button == "RightButton" then ToggleFav(s.c) else Run(s.c) end
    end)
    return b
end

local function MakeCommand(p)
    local b = CreateFrame("Button", nil, p)
    b:SetHeight(34)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bg = W.Texture(b, "BACKGROUND", T.selected)
    bg:SetPoint("TOPLEFT", 0, -1); bg:SetPoint("BOTTOMRIGHT", 0, 1)
    bg:Hide()
    b.icon = Icon(b, 19, 0.85)
    b.icon:SetPoint("LEFT", 6, 0)
    b.name = Text(b, 15, SOFT)
    b.name:SetPoint("LEFT", 32, 0)
    b.name:SetPoint("RIGHT", -4, 0)
    b:SetScript("OnEnter", function(s) bg:Show(); s.name:SetTextColor(1, 1, 1); CommandTip(s, s.c) end)
    b:SetScript("OnLeave", function(s) bg:Hide(); s.name:SetTextColor(SOFT[1], SOFT[2], SOFT[3]); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(s, button) if button == "RightButton" then ToggleFav(s.c) else Run(s.c) end end)
    return b
end

local function Matches(c)
    return search == "" or c.label:lower():find(search, 1, true) or (c.type and c.type:find(search, 1, true)) or c.text:lower():find(search, 1, true)
end

local function BuildHome(p)
    Heading(p, PAD, -16, RIGHT_W, "Favorites")
    for i = 1, MAX_FAVS do tiles[i] = MakeTile(p, i) end
    p.heads = {}
    for i = 1, #COMMANDS do p.heads[i] = Heading(p, PAD, -169, 100, "") end
    p.alts = Heading(p, PAD, -452, RIGHT_W, "Your other characters")
    p.list = List(p, PAD, -474, RIGHT_W, 40, 3, function(r)
        r.name = Text(r, 15, WHITE, "LEFT", 158); r.name:SetPoint("LEFT", 6, 0)
        r.level = Text(r, 15, WHITE); r.level:SetPoint("LEFT", 168, 0)
        r.bar = Bar(r, 192, 10, BLUE); r.bar:SetPoint("LEFT", 229, 0)
        r.pct = Text(r, 14, WHITE); r.pct:SetPoint("LEFT", 429, 0)
        r.full = Text(r, 14, GREY); r.full:SetPoint("LEFT", 509, 0)
        r.gold = Text(r, 15, WHITE, "RIGHT"); r.gold:SetPoint("RIGHT", -2, 0)
        r.Tip, r.Click = TipChar, ClickChar
    end, function(r, e)
        r.name:SetText(Chars.ClassName(e.c))
        r.level:SetText(e.c.level or "?")
        r.bar:SetShown(e.pct ~= nil)
        if e.pct then r.bar:Set(e.pct / 150, e.left <= 0 and GREEN or BLUE) end
        r.pct:SetText(e.pct and floor(e.pct + 0.5) .. "%" or "")
        r.full:SetText(e.pct and FullIn(e.left) or "Played " .. Ago(e.c.time):gsub("^Just", "just"):gsub("^Yest", "yest"))
        r.gold:SetText(Gold(e.money))
    end)
    p.none = Text(p, 14, GREY)
    p.none:SetPoint("TOPLEFT", PAD + 6, -486)
    p.none:SetText("Log in on your other characters once and they show here.")
end

local function PaintHome(p)
    local favs = ShownFavs()
    for i, b in ipairs(tiles) do
        local c = favs[i]
        b.c = c
        b:SetAlpha(c and (Matches(c) and 1 or 0.3) or 0.55)
        SetIcon(b.icon, c and c.icon or "plus")
        b.name:SetText(c and c.label or "")
        b.sub:SetText(c and (live[c.id] or c.sub) or "Right-click a command")
        b:Light()
    end
    -- columns: only groups with something in them
    local groups = {}
    for _, g in ipairs(COMMANDS) do
        local list = {}
        for _, c in ipairs(g) do if #list < 7 and Available(c) then list[#list + 1] = c end end
        if #list > 0 then groups[#groups + 1] = { name = g.group, list = list } end
    end
    local w = (RIGHT_W - 20 * (#groups - 1)) / max(1, #groups)
    local n = 0
    p.first = nil
    for i, h in ipairs(p.heads) do
        local g = groups[i]
        h:SetShown(g ~= nil)
        if g then
            local x = PAD + (i - 1) * (w + 20)
            h:ClearAllPoints(); h:SetPoint("TOPLEFT", x, -169); h:SetWidth(w)
            h:Set(g.name)
            for k, c in ipairs(g.list) do
                n = n + 1
                local b = cmdRows[n] or MakeCommand(p)
                cmdRows[n] = b
                b.c = c
                b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, -194 - (k - 1) * 34); b:SetWidth(w)
                SetIcon(b.icon, c.icon)
                b.name:SetText(c.label)
                local hit = Matches(c)
                if hit and search ~= "" then
                    -- Enter opens the best hit: a name that starts with the text beats one that only mentions it
                    local score = c.label:lower():find(search, 1, true) == 1 and 3 or c.label:lower():find(search, 1, true) and 2 or 1
                    if not p.first or score > p.score then p.first, p.score = c, score end
                end
                b:SetAlpha(hit and 1 or 0.25)
                b:Show()
            end
        end
    end
    for i = n + 1, #cmdRows do cmdRows[i]:Hide() end
    local alts = {}
    for _, e in ipairs(everyone) do if not e.me then alts[#alts + 1] = e end end
    p.alts:Set("Your other characters", #alts > 0 and Gold(total) .. Everyone(#everyone) or "")
    p.list:Set(alts)
    p.none:SetShown(#alts == 0)
end

--------------------------------------------------------------------------------
-- Characters page
--------------------------------------------------------------------------------
local SLOTS = {
    { 1, "Head" }, { 2, "Neck" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" }, { 9, "Wrist" }, { 10, "Hands" },
    { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" }, { 11, "Finger" }, { 12, "Finger" }, { 13, "Trinket" }, { 14, "Trinket" },
    { 16, "Main hand" }, { 17, "Off hand" }, { 18, "Ranged" },
}
local WEAR_W, SIDE_W = 388, 312

local function ColumnHeads(p, y, cols)
    for _, c in ipairs(cols) do
        local t = Text(p, 13, GREY, c.right and "RIGHT" or "LEFT")
        if c.right then t:SetPoint("TOPRIGHT", p, "TOPLEFT", PAD + c[1], y) else t:SetPoint("TOPLEFT", PAD + c[1], y) end
        t:SetText(c[2])
    end
    local line = W.Texture(p, "ARTWORK", T.line)
    line:SetPoint("TOPLEFT", PAD, y - 20); line:SetSize(RIGHT_W, 1)
end

local function BuildCharacters(p)
    p.head = Heading(p, PAD, -16, RIGHT_W, "All characters")
    ColumnHeads(p, -42, { { 8, "Character" }, { 170, "Level" }, { 232, "Rested XP" }, { 617, "Gold", right = true }, { 629, "Last played" } })
    p.list = List(p, PAD, -63, RIGHT_W, 36, 5, function(r)
        r.name = Text(r, 16, WHITE, "LEFT", 158); r.name:SetPoint("LEFT", 8, 0)
        r.pace = Text(r, 12, GREY, "LEFT", 158); r.pace:SetPoint("LEFT", 8, -9)
        r.level = Text(r, 15, WHITE); r.level:SetPoint("LEFT", 170, 0)
        r.bar = Bar(r, 122, 10, BLUE); r.bar:SetPoint("LEFT", 232, 0)
        r.pct = Text(r, 14, WHITE); r.pct:SetPoint("LEFT", 361, 0)
        r.full = Text(r, 14, GREY); r.full:SetPoint("LEFT", 415, 0)
        r.cap = Text(r, 14, GREY); r.cap:SetPoint("LEFT", 232, 0)
        r.gold = Text(r, 15, WHITE, "RIGHT"); r.gold:SetPoint("RIGHT", r, "LEFT", 617, 0)
        r.seen = Text(r, 14, SOFT, "LEFT", 98); r.seen:SetPoint("LEFT", 629, 0)
        r.Tip, r.Click = TipChar, ClickChar
    end, function(r, e)
        r.on = e == Sel()
        r.name:SetText(Chars.ClassName(e.c))
        local what, at
        if e.pct then what, at = Chars.PaceText(e.key) end
        r.pace:SetText(what and what:gsub("^Level ", "") .. " " .. at:gsub(" of leveling", "") or "")
        r.name:SetPoint("LEFT", 8, what and 7 or 0)
        r.level:SetText(e.c.level or "?")
        r.bar:SetShown(e.pct ~= nil)
        if e.pct then r.bar:Set(e.pct / 150, e.left <= 0 and GREEN or BLUE) end
        r.pct:SetText(e.pct and floor(e.pct + 0.5) .. "%" or "")
        r.full:SetText(e.pct and FullIn(e.left) or "")
        r.cap:SetText(e.pct and "" or (e.c.level or 0) >= Chars.LEVEL_CAP and "Level " .. Chars.LEVEL_CAP .. ", no rested XP" or "Not saved yet")
        r.gold:SetText(Gold(e.money))
        r.seen:SetText(e.me and "Now" or Ago(e.c.time))
    end)
    p.wear = Heading(p, PAD, -258, WEAR_W, "")
    p.gear = List(p, PAD, -281, WEAR_W, 18, #SLOTS, function(r)
        r.slot = Text(r, 13, GREY); r.slot:SetPoint("LEFT", 0, 0)
        r.item = Text(r, 14, WHITE, "LEFT", WEAR_W - 90); r.item:SetPoint("LEFT", 88, 0)
        r.Tip = function(s, e)
            if not e.link then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(e.link)
            GameTooltip:Show()
        end
        r.Click = function(_, e) if e.link and IsShiftKeyDown() then Home.Link(e.link) end end
    end, function(r, e)
        r.slot:SetText(e.slot)
        r.item:SetText(e.link and (e.link:gsub("[%[%]]", "")) or "|cFF6B7079Empty|r")
    end)
    p.wear.none = Text(p, 14, GREY, "LEFT", WEAR_W)
    p.wear.none:SetPoint("TOPLEFT", PAD, -286)
    p.wear.none:SetWordWrap(true)
    local x = PAD + WEAR_W + 28
    p.cur = Heading(p, x, -258, SIDE_W, "Currencies")
    p.curs, p.profs = {}, {}
    for i = 1, 7 do
        local r = CreateFrame("Frame", nil, p)
        r:SetSize(SIDE_W, 22)
        r:SetPoint("TOPLEFT", x, -281 - (i - 1) * 22)
        r.name = Text(r, 14, SOFT, "LEFT", SIDE_W - 70); r.name:SetPoint("LEFT")
        r.num = Text(r, 14, WHITE, "RIGHT"); r.num:SetPoint("RIGHT")
        p.curs[i] = r
    end
    p.prof = Heading(p, x, -450, SIDE_W, "Professions")
    for i = 1, 5 do
        local r = CreateFrame("Frame", nil, p)
        r:SetSize(SIDE_W, 26)
        r.name = Text(r, 14, SOFT, "LEFT", 140); r.name:SetPoint("LEFT")
        r.bar = Bar(r, 90, 8); r.bar:SetPoint("LEFT", 146, 0)
        r.num = Text(r, 14, WHITE, "RIGHT"); r.num:SetPoint("RIGHT")
        p.profs[i] = r
    end
end

local function PaintCharacters(p)
    local e = Sel()
    p.head:Set("All characters", Gold(total) .. Everyone(#everyone))
    p.list:Set(everyone)
    if not e then return end
    local name = e.c.name or "?"
    p.wear:Set((e.me and "You are" or name .. " is") .. " wearing")
    local gear, any = {}, false
    for i, s in ipairs(SLOTS) do
        local link = e.rec.equip and e.rec.equip[s[1]]
        any = any or link ~= nil
        gear[i] = { slot = s[2], link = link }
    end
    p.gear:Set(any and gear or {})
    p.wear.none:SetText(any and "" or "Log in on " .. name .. " once to save its gear.")
    -- currencies: up to seven, the rest is on the Currencies page
    local list, info = {}, Chars.DB().curInfo
    for id, q in pairs(e.c.cur or {}) do list[#list + 1] = { id = id, q = q, info = info[id] or {} } end
    table.sort(list, function(a, b)
        if (a.info.name or "") ~= (b.info.name or "") then return (a.info.name or "") < (b.info.name or "") end
        return a.id < b.id
    end)
    local more = #list > 7 and #list - 6 or 0
    for i, r in ipairs(p.curs) do
        local c = list[i]
        if more > 0 and i == 7 then
            r.name:SetText("|cFFA0A7B1" .. more .. " more on the Currencies page|r"); r.num:SetText("")
        elseif c then
            r.name:SetText(IconText(c.info.icon) .. (c.info.name or "?")); r.num:SetText(Commas(c.q))
        elseif i == 1 then r.name:SetText("|cFFA0A7B1None|r"); r.num:SetText("") end
        r:SetShown(c ~= nil or i == 1)
    end
    local y = -281 - max(1, min(7, #list)) * 22 - 14
    p.prof:ClearAllPoints()
    p.prof:SetPoint("TOPLEFT", PAD + WEAR_W + 28, y)
    local prof = e.rec.prof or {}
    for i, r in ipairs(p.profs) do
        local s = prof[i]
        r:SetShown(s ~= nil or i == 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", PAD + WEAR_W + 28, y - 22 - (i - 1) * 26)
        r.bar:SetShown(s ~= nil)
        if s then
            r.name:SetText(s.name)
            r.bar:Set(s.max > 0 and s.rank / s.max or 0)
            r.num:SetText(s.rank .. " / " .. s.max)
        elseif i == 1 then
            r.name:SetText("|cFFA0A7B1" .. (e.rec.prof and "None" or "Saved at the next login") .. "|r")
            r.num:SetText("")
        end
    end
end

--------------------------------------------------------------------------------
-- Items page
--------------------------------------------------------------------------------
function Home.Link(link)
    local put = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
    if link and put then put(link) end
end

local function BuildItems(p)
    p.head = Heading(p, PAD, -16, RIGHT_W, "Items")
    local box = CreateFrame("EditBox", nil, p)
    p.box = box
    box:SetSize(RIGHT_W, 34)
    box:SetPoint("TOPLEFT", PAD, -45)
    box:SetAutoFocus(false)
    box:SetFont(CysUICompat.Font(), CysUICompat.FontSize(16), "")
    box:SetTextInsets(40, 12, 0, 0)
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    local edges = W.Border(box, 1, T.line, "BORDER")
    local glass = Icon(box, 18, 0.8)
    glass:SetPoint("LEFT", 12, 0)
    SetIcon(glass, "search")
    local ph = Text(box, 16, GREY)
    ph:SetPoint("LEFT", 40, 0)
    ph:SetText("Search for an item")
    box:SetScript("OnTextChanged", function(s)
        local t = s:GetText() or ""
        ph:SetShown(t == "")
        if tab ~= "items" then return end
        t = t:match("^%s*(.-)%s*$"):lower()
        if t == search then return end
        search = t
        Home.Refresh()
    end)
    box:SetScript("OnEditFocusGained", function() W.SetBorder(edges, T.tint) end)
    box:SetScript("OnEditFocusLost", function() W.SetBorder(edges, T.line) end)
    box:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(s) if s:GetText() ~= "" then s:SetText("") else s:ClearFocus() end end)
    -- before a search: what it looks through, and whose bank is missing
    p.idle = Text(p, 15, SOFT, "LEFT", RIGHT_W - 16)
    p.idle:SetPoint("TOPLEFT", PAD + 8, -98)
    p.bank = Text(p, 14, GREY, "LEFT", RIGHT_W - 16)
    p.bank:SetPoint("TOPLEFT", PAD + 8, -126)
    p.bank:SetWordWrap(true)
    p.bank:SetSpacing(4)
    p.found = CreateFrame("Frame", nil, p)
    p.found:SetAllPoints()
    ColumnHeads(p.found, -92, { { 8, "Item" }, { 330, "Who has it" }, { 720, "Total", right = true } })
    p.hits = List(p.found, PAD, -113, RIGHT_W, 32, 15, function(r)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 8, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 15, WHITE, "LEFT", 280); r.name:SetPoint("LEFT", 38, 0)
        r.who = Text(r, 14, WHITE, "LEFT", 330); r.who:SetPoint("LEFT", 330, 0)
        r.num = Text(r, 15, WHITE, "RIGHT"); r.num:SetPoint("RIGHT", r, "LEFT", 720, 0)
        r.Tip = function(s, e)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. e.id) -- the item's own tooltip, with who has it at the bottom
            GameTooltip:Show()
        end
        r.Click = function(_, e)
            if not IsShiftKeyDown() then return end
            local _, link = ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(e.id)
            Home.Link(link)
        end
    end, function(r, e)
        local ok, icon = pcall((C_Item and C_Item.GetItemIconByID) or GetItemIcon, e.id)
        r.icon:SetTexture(ok and icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.name:SetText(ItemName(e.id, e.name))
        r.who:SetText(OwnersText(e.owners))
        r.num:SetText(Commas(e.total))
    end)
    p.none = Text(p.found, 14, GREY)
    p.none:SetPoint("TOPLEFT", PAD + 8, -126)
    p.none:SetText("None of your characters has an item by that name.")
end

local function PaintItems(p)
    local searching = search ~= ""
    p.idle:SetShown(not searching)
    p.bank:SetShown(not searching)
    p.found:SetShown(searching)
    if searching then
        local top = p.last ~= search
        p.last = search
        local hits = Chars.SearchList(search)
        p.head:Set("Items", Plural(#hits, "item", "items") .. " found")
        p.hits:Set(hits, top)
        p.none:SetShown(#hits == 0)
    else
        p.last = nil
        p.head:Set("Items", "")
        p.idle:SetText("Finds it in the gear, bags and bank of " .. (#everyone == 1 and "your character" or "all " .. #everyone .. " characters") .. ". Try linen or copper bar.")
        local missing = {}
        for _, e in ipairs(everyone) do if not e.rec.bank then missing[#missing + 1] = Chars.ClassName(e.c) end end
        p.bank:SetText(#missing > 0 and "Bank not saved yet: " .. table.concat(missing, ", ") .. ". Open the bank once on each of them." or "")
    end
end

--------------------------------------------------------------------------------
-- Currencies page
--------------------------------------------------------------------------------
local function BuildCurrencies(p)
    Heading(p, PAD, -16, RIGHT_W, "Currencies")
    ColumnHeads(p, -42, { { 8, "Currency" }, { 330, "Who has it" }, { 720, "Total", right = true } })
    p.list = List(p, PAD, -63, RIGHT_W, 34, 15, function(r)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 8, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 15, WHITE, "LEFT", 280); r.name:SetPoint("LEFT", 38, 0)
        r.who = Text(r, 14, WHITE, "LEFT", 320); r.who:SetPoint("LEFT", 330, 0)
        r.num = Text(r, 15, WHITE, "RIGHT"); r.num:SetPoint("RIGHT", r, "LEFT", 720, 0)
        r.Tip = function(s, e)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.info.name or "?", T.accent[1], T.accent[2], T.accent[3])
            for _, o in ipairs(e.owners) do
                local cr, cg, cb = Chars.ClassColor(o.c.class)
                GameTooltip:AddDoubleLine(o.c.name or "?", Commas(o.total), cr, cg, cb, 1, 1, 1)
            end
            GameTooltip:Show()
        end
    end, function(r, e)
        r.icon:SetTexture(e.info.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.name:SetText(e.info.name or "?")
        r.who:SetText(OwnersText(e.owners))
        r.num:SetText(Commas(e.total))
    end)
    p.none = Text(p, 14, GREY)
    p.none:SetPoint("TOPLEFT", PAD + 8, -76)
    p.none:SetText("None of your saved characters holds a currency yet.")
end
local function PaintCurrencies(p)
    local list = Chars.Currencies()
    p.list:Set(list)
    p.none:SetShown(#list == 0)
end

--------------------------------------------------------------------------------
-- Legacy page
--------------------------------------------------------------------------------
local function TipLegacy(row, e)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name, T.accent[1], T.accent[2], T.accent[3])
    if e.text and e.text ~= "" then GameTooltip:AddLine(e.text, 1, 1, 1, true) end
    if type(e.points) == "number" then GameTooltip:AddLine(Plural(e.points, "Legacy point", "Legacy points"), 0.6, 0.6, 0.6) end
    if #e.steps > 1 then
        GameTooltip:AddLine(" ")
        local n = 0 -- what is left first; a long list stops at 20
        for pass = 1, 2 do
            for _, s in ipairs(e.steps) do
                if s.done == (pass == 2) then
                    n = n + 1
                    local c = s.done and 0.5 or 1
                    if n <= 20 then
                        GameTooltip:AddDoubleLine(s.text or "?", s.done and "done" or (s.need > 1 and Commas(s.have) .. "/" .. Commas(s.need)) or " ",
                            c, c, c, s.done and 0.3 or 1, s.done and 0.7 or 1, s.done and 0.35 or 1)
                    end
                end
            end
        end
        if n > 20 then GameTooltip:AddLine("and " .. (n - 20) .. " more", 0.6, 0.6, 0.6) end
    end
    if type(e.reward) == "string" and e.reward ~= "" then GameTooltip:AddLine(e.reward, 0.3, 0.8, 0.35, true) end
    GameTooltip:AddLine("Shift-click to link it in chat", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function Show() return Chars.DB().legacyShow or "started" end
local function BuildLegacy(p)
    p.head = Heading(p, PAD, -16, RIGHT_W - 212, "Legacy challenges")
    p.pick = W.Dropdown(p, 200, function() return CUI.Legacy.Options() end, Show,
        function(v) Chars.DB().legacyShow = v; p.list.off = 0; Home.Refresh() end)
    p.pick:SetHeight(26)
    p.pick:SetPoint("TOPLEFT", PAD + RIGHT_W - 200, -13)
    p.list = List(p, PAD, -50, RIGHT_W, 46, 11, function(r)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(30, 30); r.icon:SetPoint("LEFT", 8, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 15, WHITE, "LEFT", 402); r.name:SetPoint("TOPLEFT", 48, -6)
        r.sub = Text(r, 13, GREY, "LEFT", 402); r.sub:SetPoint("TOPLEFT", 48, -25)
        r.bar = Bar(r, 130, 10); r.bar:SetPoint("LEFT", 462, 0)
        r.num = Text(r, 14, WHITE, "RIGHT"); r.num:SetPoint("RIGHT", r, "LEFT", 720, 0)
        r.Tip = TipLegacy
        r.Click = function(_, e) if IsShiftKeyDown() and GetAchievementLink then Home.Link(GetAchievementLink(e.id)) end end
    end, function(r, e)
        r.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_Book_11")
        r.name:SetText(e.name)
        r.sub:SetText(e.text or "")
        r.bar:SetShown(e.tier ~= 3)
        r.bar:Set(e.share)
        r.num:SetText(e.tier == 3 and "|cFFA0A7B1not shown|r" or Commas(e.have) .. "|cFFA0A7B1 / " .. Commas(e.need) .. "|r")
    end)
    p.none = Text(p, 14, GREY)
    p.none:SetPoint("TOPLEFT", PAD + 8, -64)
end
local function PaintLegacy(p)
    local all = CUI.Legacy.List(Show())
    if #all == 0 and not Chars.DB().legacyShow then Chars.DB().legacyShow = "all"; all = CUI.Legacy.List("all") end -- nothing started yet
    local list = all
    if search ~= "" then
        list = {}
        for _, e in ipairs(all) do
            if e.name:lower():find(search, 1, true) or (e.text or ""):lower():find(search, 1, true) then list[#list + 1] = e end
        end
    end
    p.head:Set("Legacy challenges", CUI.Legacy.Track())
    p.pick:Refresh()
    p.list:Set(list)
    p.none:SetText(search ~= "" and "No challenge by that name here." or "Nothing here. Pick another category at the top.")
    p.none:SetShown(#list == 0)
end

--------------------------------------------------------------------------------
-- Left side: your character in 3D, or an alt's class crest (the game only has a model of who is logged in)
--------------------------------------------------------------------------------
local zoom, turn = 1, 0
local function Dress()
    if not model then return end
    pcall(function()
        model:SetUnit("player")
        model:SetRotation(turn)
        model:SetCamDistanceScale(zoom)
    end)
end

local function BuildLeft(f)
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", 1, -1 - HEAD_H)
    p:SetSize(LEFT_W, BODY_H)
    if p.SetClipsChildren then p:SetClipsChildren(true) end
    W.Texture(p, "BACKGROUND", T.bg):SetAllPoints()
    -- columns in the dark behind the light
    for _, c in ipairs({ { 10, 30 }, { 62, 18 }, { LEFT_W - 80, 18 }, { LEFT_W - 40, 30 } }) do
        local t = W.Texture(p, "BACKGROUND", T.card, 1)
        t:SetPoint("TOPLEFT", c[1], 0); t:SetPoint("BOTTOMLEFT", c[1], STRIP_H + 66); t:SetWidth(c[2])
        local edge = W.Texture(p, "BACKGROUND", T.cardHover, 2)
        edge:SetPoint("TOPLEFT", c[1], 0); edge:SetPoint("BOTTOMLEFT", c[1], STRIP_H + 66); edge:SetWidth(2)
    end
    p.glow = p:CreateTexture(nil, "BORDER")
    p.glow:SetTexture(MEDIA .. "HomeGlow")
    p.glow:SetPoint("TOPLEFT"); p.glow:SetPoint("BOTTOMRIGHT", 0, STRIP_H)
    p.ring = p:CreateTexture(nil, "ARTWORK")
    p.ring:SetTexture(MEDIA .. "HomeRing")
    p.ring:SetSize(320, 80)
    p.ring:SetPoint("CENTER", p, "BOTTOM", 0, STRIP_H + 44)
    Tint(p.ring, 0.75)

    local ok, m = pcall(CreateFrame, "DressUpModel", nil, p)
    if not ok then ok, m = pcall(CreateFrame, "PlayerModel", nil, p) end
    if ok and m then
        model = m
        m:SetPoint("TOPLEFT", 0, -96) -- feet on the ring
        m:SetPoint("BOTTOMRIGHT", 0, STRIP_H - 30)
        m:EnableMouse(true)
        m:EnableMouseWheel(true)
        local from
        m:SetScript("OnMouseDown", function(s, button)
            if button == "RightButton" then zoom, turn = 1, 0; Dress() return end
            from = GetCursorPosition()
            s:SetScript("OnUpdate", function()
                if not IsMouseButtonDown("LeftButton") then s:SetScript("OnUpdate", nil) return end
                local x = GetCursorPosition()
                turn, from = turn + (x - from) * 0.012, x
                s:SetRotation(turn)
            end)
        end)
        m:SetScript("OnMouseUp", function(s) s:SetScript("OnUpdate", nil) end)
        m:SetScript("OnHide", function(s) s:SetScript("OnUpdate", nil) end)
        m:SetScript("OnMouseWheel", function(s, delta)
            zoom = max(0.45, min(1.3, zoom - delta * 0.08))
            pcall(s.SetCamDistanceScale, s, zoom)
        end)
        m:SetScript("OnShow", function() C_Timer.After(0, Dress) end)
    end

    -- an alt: its class icon in a ring of its color
    local crest = CreateFrame("Frame", nil, p)
    p.crest = crest
    crest:SetSize(132, 132)
    crest:SetPoint("CENTER", p, "TOP", 0, -262)
    crest.ring = crest:CreateTexture(nil, "ARTWORK", nil, 1)
    crest.ring:SetTexture(CIRCLE); crest.ring:SetPoint("CENTER"); crest.ring:SetSize(136, 136)
    crest.gap = crest:CreateTexture(nil, "ARTWORK", nil, 2)
    crest.gap:SetTexture(CIRCLE); crest.gap:SetPoint("CENTER"); crest.gap:SetSize(132, 132)
    crest.gap:SetVertexColor(T.field[1], T.field[2], T.field[3])
    crest.icon = crest:CreateTexture(nil, "ARTWORK", nil, 3)
    crest.icon:SetTexture(CLASS_SHEET); crest.icon:SetPoint("CENTER"); crest.icon:SetSize(116, 116)
    pcall(function()
        local mask = crest:CreateMaskTexture()
        mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(crest.icon)
        crest.icon:AddMaskTexture(mask)
    end)

    -- name on top of everything
    local top = CreateFrame("Frame", nil, p)
    top:SetPoint("TOPLEFT"); top:SetSize(LEFT_W, 70)
    top:SetFrameLevel((model and model:GetFrameLevel() or p:GetFrameLevel()) + 5)
    p.name = Text(top, 27, WHITE, "LEFT", LEFT_W - 36)
    p.name:SetPoint("TOPLEFT", 18, -16)
    p.sub = Text(top, 15, SOFT, "LEFT", LEFT_W - 36)
    p.sub:SetPoint("TOPLEFT", 18, -49)

    -- three numbers at the bottom
    local strip = CreateFrame("Frame", nil, p)
    strip:SetPoint("BOTTOMLEFT"); strip:SetSize(LEFT_W, STRIP_H)
    strip:SetFrameLevel(top:GetFrameLevel())
    W.Texture(strip, "BACKGROUND", T.sidebar):SetAllPoints()
    local line = W.Texture(strip, "BORDER", T.line)
    line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT"); line:SetHeight(1)
    p.nums = {}
    for i = 1, 3 do
        local n = { value = Text(strip, 18, WHITE, "LEFT", 104), label = Text(strip, 13, GREY, "LEFT", 104) }
        n.value:SetPoint("TOPLEFT", 18 + (i - 1) * 108, -13)
        n.label:SetPoint("TOPLEFT", 18 + (i - 1) * 108, -36)
        p.nums[i] = n
    end
    local edge = W.Texture(top, "OVERLAY", T.line)
    edge:SetPoint("TOPRIGHT", p, "TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT"); edge:SetWidth(1)
    return p
end

local function PaintLeft(p)
    local e = (tab == "characters" and Sel()) or everyone[1]
    if not e then return end
    local r, g, b = Chars.ClassColor(e.c.class)
    p.name:SetText(Chars.ClassName(e.c))
    local class = e.c.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.c.class] or ""
    p.sub:SetText("Level " .. (e.c.level or "?") .. " " .. (e.rec.race and e.rec.race .. " " or "") .. class .. (e.rec.spec and ", " .. e.rec.spec or ""))
    local me = e.me and model ~= nil
    if model then model:SetShown(me) end
    p.crest:SetShown(not me)
    p.ring:SetShown(me)
    if me then Tint(p.glow, 0.5)
    else
        tinted[p.glow] = nil
        p.glow:SetVertexColor(r, g, b, 0.5)
        p.crest.ring:SetVertexColor(r, g, b, 0.8)
        local c = e.c.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[e.c.class]
        p.crest.icon:SetShown(c ~= nil)
        if c then p.crest.icon:SetTexCoord(c[1] + 0.012, c[2] - 0.012, c[3] + 0.012, c[4] - 0.012) end
    end
    local function Num(i, label, value) p.nums[i].label:SetText(label); p.nums[i].value:SetText(value) end
    Num(2, "Gold", Gold(e.money))
    if e.me then
        local d = Durability()
        Num(1, "Item level", e.rec.ilvl and floor(e.rec.ilvl + 0.5) or "-")
        Num(3, "Durability", d and (d < 30 and "|cFFFF8A2B" or "") .. d .. "%" or "-")
    else
        if e.pct then Num(1, "Rested", floor(e.pct + 0.5) .. "%") else Num(1, "Item level", e.rec.ilvl and floor(e.rec.ilvl + 0.5) or "-") end
        Num(3, "Bag slots free", e.rec.free or "-")
    end
end

--------------------------------------------------------------------------------
-- Windows inside Home
--
-- A command's own window is moved into Home while it is open there and put back when you leave: same frame, so
-- everything in it works as before. While it is inside, its place, scale and layer are only written down
-- (Enter swaps those methods on that one frame), so the addon, layout mode and window stacking can go on placing it
-- without pulling it out, and what they save is its place outside.
-- Secure click buttons (Recipes, Crates, Friends, Reload UI) belong to UIParent and are placed by numbers. They must
-- stay that way: one parented or anchored in here would lock Home in combat.
-- A window can help with: cysHide = { parts to hide in here }, cysTrim = height of the header it hides,
-- cysOnHome(inside) = called after it moved in or out. cysInHome is true while it is in here.
--------------------------------------------------------------------------------
local ABOVE = 200                    -- header, footer and back bar lie this far above the window inside
local BAR_H = 28                     -- the bar with the way back
local SET_W = 820                    -- the settings window; the character gets what is left beside it
local SETTINGS = { id = "settings", label = "Settings", frame = "CysUIConfigFrame", size = { SET_W, HEIGHT } }
local Real = getmetatable(UIParent).__index
local docked                         -- the window that is in here: { c = command, f = frame, was = it was open before, ... }
local watched = {}
local SetTab

local function SyncReload() -- the secure button over Reload UI is placed by numbers: move it along
    for _, s in ipairs(CysUICompat.reloadSpots or {}) do s.sync() end
end

-- how wide the character on the left is; 0 = away
local function Side(w)
    local p = frame.left
    p:SetShown(w > 0)
    if w > 0 then
        p:SetWidth(w)
        p.name:SetWidth(w - 36); p.sub:SetWidth(w - 36)
        local step = w < LEFT_W and 92 or 108 -- the three numbers move closer together
        for i, n in ipairs(p.nums) do
            n.value:SetPoint("TOPLEFT", 18 + (i - 1) * step, -13)
            n.label:SetPoint("TOPLEFT", 18 + (i - 1) * step, -36)
        end
    end
end

local Fit
local function Scroll(_, delta)
    if not docked or (docked.over or 0) <= 0 then return end
    docked.scroll = max(0, min(docked.over, docked.scroll - delta * 50))
    GameTooltip:Hide()
    Fit()
end

local function BuildBar(f)
    local bar = CreateFrame("Frame", nil, f)
    f.bar = bar
    bar:SetHeight(BAR_H)
    bar:SetFrameLevel(f:GetFrameLevel() + ABOVE)
    bar:EnableMouse(true)
    W.Texture(bar, "BACKGROUND", { T.sidebar[1], T.sidebar[2], T.sidebar[3], 1 }):SetAllPoints()
    local line = W.Texture(bar, "BORDER", T.line)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)
    local back = CreateFrame("Button", nil, bar)
    back:SetPoint("TOPLEFT"); back:SetPoint("BOTTOMLEFT")
    local arrow = W.Glyph(back, "left", 9, SOFT, 1.5)
    arrow:SetPoint("LEFT", 16, 0)
    local label = Text(back, 14, SOFT)
    label:SetPoint("LEFT", 32, 0)
    label:SetText("Home")
    back:SetWidth(32 + ceil(label:GetStringWidth() or 36) + 12)
    back:SetScript("OnEnter", function() arrow:SetColor(T.accent); label:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) end)
    back:SetScript("OnLeave", function() arrow:SetColor(SOFT); label:SetTextColor(SOFT[1], SOFT[2], SOFT[3]) end)
    back:SetScript("OnClick", function() SetTab("home") end)
    local slash = Text(bar, 14, GREY)
    slash:SetPoint("LEFT", back, "RIGHT", 0, 0)
    slash:SetText("/")
    bar.name = Text(bar, 14, T.accent)
    bar.name:SetPoint("LEFT", slash, "RIGHT", 12, 0)
    bar:Hide()
    -- the room under it: a window that is too tall for it scrolls
    local host = CreateFrame("Frame", nil, f)
    f.host = host
    host:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
    host:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1 + FOOT_H)
    host:SetFrameLevel(f:GetFrameLevel() + 9)
    host:SetClipsChildren(true)
    host:EnableMouseWheel(true)
    host:SetScript("OnMouseWheel", Scroll)
    host:Hide()
    host.thumb = W.Texture(bar, "ARTWORK", { 0.42, 0.45, 0.5 })
    host.thumb:SetWidth(3)
    host.thumb:Hide()
end

-- the size and place inside Home; again whenever the window changes its size
Fit = function()
    local f, c = docked.f, docked.c
    Real.ClearAllPoints(f)
    if c == SETTINGS then
        Real.SetScale(f, 1)
        Real.SetPoint(f, "TOPLEFT", frame, "TOPLEFT", WIDTH - SET_W, 0)
        return
    end
    local trim = f.cysTrim or 0
    local w, h = max(1, f:GetWidth()), max(1, f:GetHeight() - trim)
    -- beside the character; a wider window leaves it less room, or none
    local left = w <= WIDTH - 22 - LEFT_W and LEFT_W or w <= SET_W and WIDTH - 1 - SET_W or 0
    if left ~= docked.left then
        docked.left = left
        Side(left)
        frame.bar:ClearAllPoints()
        frame.bar:SetPoint("TOPLEFT", 1 + left, -1 - HEAD_H)
        frame.bar:SetPoint("TOPRIGHT", -1, -1 - HEAD_H)
    end
    local room, high = WIDTH - 2 - left, BODY_H - BAR_H
    local s = min(1.35, room / w, high / h)
    if s > 1 then s = min(s, (high - 24) / h) end -- keep some air around it
    if s > 1 and (s < 1.1 or c.left) then s = 1 end -- small windows a bit bigger, but not by a hair
    if s < 0.75 and room / w >= 0.75 then s = min(1, room / w) end -- too small to read: keep it readable and scroll
    local x = (c.left or w * s < room * 0.85) and 14 or floor((room - w * s) / 2) -- a small one starts where a page does
    local y = floor(min(10, (high - h * s) / 2))
    local over = max(0, floor(h * s - high + 0.5))
    docked.over, docked.scroll = over, min(docked.scroll or 0, over)
    if over > 0 then
        y = -docked.scroll
        if not docked.wheel then
            docked.wheel = { f:GetScript("OnMouseWheel") or false, f:IsMouseWheelEnabled() and true or false }
            f:EnableMouseWheel(true)
            f:SetScript("OnMouseWheel", Scroll)
        end
        local size = max(30, high * high / (h * s))
        frame.host.thumb:SetHeight(size)
        frame.host.thumb:SetPoint("TOPRIGHT", frame.host, "TOPRIGHT", -4, -(high - size) * docked.scroll / over)
    end
    frame.host.thumb:SetShown(over > 0)
    Real.SetScale(f, s)
    Real.SetPoint(f, "TOPLEFT", frame.host, "TOPLEFT", x / s, -y / s + trim)
end

local function Place(f, d) -- move it to a parent and layer, keeping parts that have a layer of their own
    Real.SetParent(f, d.parent)
    Real.SetFrameStrata(f, d.strata)
    Real.SetFrameLevel(f, d.level)
    Real.SetToplevel(f, d.top)
    Real.SetClampedToScreen(f, d.clamp)
    for _, l in ipairs(d.layers) do l[1]:SetFrameStrata(l[2]) end -- (parents come before their children)
end

local STRATA = {}
for i, s in ipairs({ "WORLD", "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }) do STRATA[s] = i end

-- The game can leave parts of a window BEHIND the window itself when windows are moved or brought to the front (an old
-- bug: the window's own title shows, the rest of it looks empty). This puts every part back in front of its parent.
-- cysUnder = true on a part that belongs behind (a shadow). depth: how far down to look (nil = everything).
local function InFront(p, depth, strict)
    local ps, pl = STRATA[p:GetFrameStrata()] or 0, p:GetFrameLevel()
    for _, child in ipairs({ p:GetChildren() }) do
        if not (child.IsForbidden and child:IsForbidden()) and not child.cysUnder
            and not (InCombatLockdown() and child.IsProtected and child:IsProtected()) then
            local s = STRATA[child:GetFrameStrata()] or 0
            if s < ps then child:SetFrameStrata(p:GetFrameStrata()); s = ps end
            local l = child:GetFrameLevel()
            if s == ps and (l < pl or strict and l == pl) then child:SetFrameLevel(pl + 1) end
            if depth ~= 1 then InFront(child, depth and depth - 1, strict) end
        end
    end
end
local Tone, Bare
local function Settle(depth)
    if not (frame and frame:IsShown()) then return end
    local base = frame:GetFrameLevel()
    if docked then
        local f, want = docked.f, base + 10
        if docked.c ~= SETTINGS and frame.host:GetFrameLevel() ~= base + 9 then frame.host:SetFrameLevel(base + 9) end
        if Real.GetFrameStrata(f) ~= frame:GetFrameStrata() then Real.SetFrameStrata(f, frame:GetFrameStrata()) end
        if f:GetFrameLevel() ~= want then Real.SetFrameLevel(f, want) end
        InFront(f, depth, docked.c == SETTINGS)
        if not depth and docked.c ~= SETTINGS then Tone(docked); Bare(docked) end -- parts the addon made since
    end
    InFront(frame, 2)
    for _, bar in ipairs({ frame.header, frame.footer, frame.bar }) do -- these stay above whatever is inside
        if bar:GetFrameLevel() < base + ABOVE then bar:SetFrameLevel(base + ABOVE) end
        InFront(bar, depth, true)
    end
end

-- An addon with gold edges of its own gets Home's quiet grey ones while it is in here, and its gold back outside.
-- Backdrops are found by themselves; an addon lists lines it drew by hand in cysEdges = { { texture, r, g, b, a }, ... }
local function Goldish(r, g, b) return r and g and b and r > 0.6 and r > g and g > b and r - b > 0.25 end
Tone = function(d)
    local function Look(o, top)
        if o.IsForbidden and o:IsForbidden() then return end
        if not d.toned[o] and o.SetBackdropBorderColor and o.GetBackdropBorderColor and o.GetBackdropColor and Goldish(o:GetBackdropBorderColor()) then
            local t = { edge = { o:GetBackdropBorderColor() }, fill = { o:GetBackdropColor() },
                rawEdge = rawget(o, "SetBackdropBorderColor") or false, rawFill = rawget(o, "SetBackdropColor") or false }
            local setEdge, setFill = o.SetBackdropBorderColor, o.SetBackdropColor
            d.toned[o] = t
            function o:SetBackdropBorderColor(r, g, b, a) -- what the addon asks for is kept for outside
                t.edge = { r, g, b, a }
                if Goldish(r, g, b) then
                    local c = r > 0.95 and T.tint or T.line -- the brighter gold: under the mouse
                    setEdge(self, c[1], c[2], c[3], 1)
                else setEdge(self, r, g, b, a) end
            end
            function o:SetBackdropColor(r, g, b, a) t.fill = { r, g, b, a }; setFill(self, r, g, b, a) end
            o:SetBackdropBorderColor(unpack(t.edge, 1, 4))
            local c = top and T.bg or o:GetObjectType() == "Button" and T.button or T.field
            setFill(o, c[1], c[2], c[3], 1)
        end
        for _, child in ipairs({ o:GetChildren() }) do Look(child) end
    end
    Look(d.f, true)
    for _, e in ipairs(d.f.cysEdges or {}) do e[1]:SetColorTexture(T.line[1], T.line[2], T.line[3], 1) end
end

-- A window in here reads as a page of Home, not as a box in a box: its own frame, background and the fill of its title
-- strip are put away (and come back outside). Found by where they are, so every addon's window gets it.
Bare = function(d)
    local f = d.f
    local L, B, w, h = f:GetRect()
    if not (L and w and w > 0 and h > 0) then return end
    local R, Top = L + w, B + h
    local function Look(o, strip)
        for _, t in ipairs({ o:GetRegions() }) do
            if t:GetObjectType() == "Texture" and t:IsShown() then
                local l, b, tw, th = t:GetRect()
                if l and tw then
                    local r, top = l + tw, b + th
                    local wide, tall = l <= L + 3 and r >= R - 3, b <= B + 3 and top >= Top - 3
                    local edge = wide and th <= 2.6 and (top >= Top - 3 or b <= B + 3)
                        or tall and tw <= 2.6 and (l <= L + 3 or r >= R - 3)
                    local fill = wide and (tall or top >= Top - 3 and th <= 60 and th > 2.6 and t:GetDrawLayer() ~= "HIGHLIGHT")
                    if edge or fill then t:Hide(); d.hidden[#d.hidden + 1] = t end
                end
            end
        end
        if strip then return end
        for _, child in ipairs({ o:GetChildren() }) do
            if not (child.IsForbidden and child:IsForbidden()) and child:IsShown() and child:GetObjectType() ~= "Button" then
                local l, b, cw, ch = child:GetRect()
                if l and cw and l <= L + 3 and l + cw >= R - 3 and b + ch >= Top - 3 and (b <= B + 3 or ch <= 60) then Look(child, true) end
            end
        end
    end
    Look(f)
end

-- The game doesn't always draw a window that was just moved in here until something moves (a page stayed black until
-- Home was dragged a little). So Home moves by one pixel for one frame, and the settings' big parts blink with it.
local redrawing
local function SettleSoon()
    if redrawing then return end
    redrawing = true
    C_Timer.After(0, function()
        Settle()
        if not (docked and frame:IsShown()) then redrawing = nil return end
        local p, rel, rp, x, y = frame:GetPoint(1)
        local parts = {}
        if docked.c == SETTINGS then
            local f = docked.f
            for _, o in ipairs({ f.sidebar, f.footer, f.scroll, f.tabBar }) do
                if o:IsShown() then parts[#parts + 1] = o; o:Hide() end
            end
        end
        if p then frame:SetPoint(p, rel, rp, x + 1, y) end
        C_Timer.After(0, function()
            redrawing = nil
            for _, o in ipairs(parts) do o:Show() end
            local p2, _, _, x2 = frame:GetPoint(1)
            if p and p2 == p and math.abs((x2 or 0) - x - 1) < 0.01 then frame:SetPoint(p, rel, rp, x, y) end -- (not dragged meanwhile)
            Settle()
            SyncReload()
        end)
    end)
end
local function Untone(d)
    for o, t in pairs(d.toned) do
        o.SetBackdropBorderColor, o.SetBackdropColor = t.rawEdge or nil, t.rawFill or nil
        o:SetBackdropBorderColor(unpack(t.edge, 1, 4))
        o:SetBackdropColor(unpack(t.fill, 1, 4))
    end
    for _, e in ipairs(d.f.cysEdges or {}) do e[1]:SetColorTexture(e[2], e[3], e[4], e[5] or 1) end
end

local function Enter(c, f, was)
    local d = { c = c, f = f, was = was, out = { parent = UIParent, strata = f:GetFrameStrata(), level = f:GetFrameLevel(),
        top = f:IsToplevel() and true or false, clamp = f:IsClampedToScreen() and true or false, layers = {} },
        scale = f:GetScale(), points = {}, raw = {}, hidden = {}, drags = {}, toned = {} }
    for i = 1, f:GetNumPoints() do d.points[i] = { f:GetPoint(i) } end
    local function Look(p)
        for _, child in ipairs({ p:GetChildren() }) do
            local s = child:GetFrameStrata() -- (one that sits lower than its window got there by the game's bug)
            if (STRATA[s] or 0) > (STRATA[p:GetFrameStrata()] or 0) then d.out.layers[#d.out.layers + 1] = { child, s } end
            Look(child)
        end
    end
    Look(f)
    if not watched[f] then
        watched[f] = true
        f:HookScript("OnHide", function(s) -- closed by its own button or by itself: back to the commands
            if not (docked and docked.f == s) or s:IsShown() then return end
            docked.was = false
            if frame:IsShown() then SetTab("home") end
        end)
        f:HookScript("OnSizeChanged", function(s) if docked and docked.f == s then Fit() end end)
    end
    -- its place outside, written down instead of done
    local points = d.points
    local swap = {
        ClearAllPoints = function() wipe(points) end,
        SetPoint = function(_, p, a, b, x, y)
            local rel, rp
            if type(b) == "string" then rel, rp = a, b
            elseif type(a) == "number" or a == nil then rp, x, y = p, a, b
            else rel, rp, x, y = a, p, b, x end
            for i = #points, 1, -1 do if points[i][1] == p then table.remove(points, i) end end
            points[#points + 1] = { p, rel or UIParent, rp, x or 0, y or 0 }
        end,
        GetPoint = function(_, i) local p = points[i or 1]; if p then return p[1], p[2], p[3], p[4], p[5] end end,
        GetNumPoints = function() return #points end,
        SetScale = function(_, v) d.scale = v end,
        GetScale = function() return d.scale end,
        SetFrameStrata = function(_, v) d.out.strata = v end,
        SetClampedToScreen = function(_, v) d.out.clamp = v and true or false end,
        StartMoving = function() end,
        StopMovingOrSizing = function() end,
    }
    if c.hold then swap.GetLeft = function() end end -- it saves its place by its left edge: not while in here
    for name, fn in pairs(swap) do
        d.raw[name] = rawget(f, name) or false
        f[name] = fn
    end
    docked = d
    f.cysInHome = true
    -- no dragging, resizing or own close button in here
    local function Still(o)
        if o:HasScript("OnDragStart") and o:GetScript("OnDragStart") then o:RegisterForDrag(); d.drags[#d.drags + 1] = o end
    end
    local function Hide(o) if o:IsShown() then o:Hide(); d.hidden[#d.hidden + 1] = o end end
    Still(f)
    for _, child in ipairs({ f:GetChildren() }) do
        Still(child)
        if child:GetObjectType() == "Button" and child:GetScript("OnMouseDown") and child:GetWidth() < 20 -- (16 can read as 16.00001)
            and child:GetPoint(1) == "BOTTOMRIGHT" then Hide(child) end
    end
    for _, o in ipairs(f.cysHide or {}) do Hide(o) end
    if c.size then
        d.w, d.h = f:GetWidth(), f:GetHeight()
        f:SetSize(c.size[1], c.size[2])
    end
    if c == SETTINGS then
        Side(WIDTH - 1 - SET_W)
        frame.footer:SetWidth(WIDTH - 1 - SET_W) -- the settings have their own on the right
        frame.hint:Hide()
    else
        frame.bar.name:SetText(c.label)
        frame.bar:Show()
        frame.host:Show()
    end
    Place(f, { parent = c == SETTINGS and frame or frame.host, strata = Real.GetFrameStrata(frame), level = frame:GetFrameLevel() + 10, top = false, clamp = false, layers = d.out.layers })
    Fit()
    if c ~= SETTINGS then Tone(d); Bare(d) end
    if f.cysOnHome then f.cysOnHome(true) end
    Settle()
    SettleSoon() -- once more after the game has shown it
    SyncReload()
end

local function Leave()
    local d = docked
    if not d then return end
    docked = nil
    local f, c = d.f, d.c
    if not d.was then
        if c.toggle and f:IsShown() then xpcall(function() Slash(c.cmd)("") end, geterrorhandler()) end
        f:Hide()
    end
    for name, fn in pairs(d.raw) do f[name] = fn or nil end
    if d.wheel then
        f:SetScript("OnMouseWheel", d.wheel[1] or nil)
        f:EnableMouseWheel(d.wheel[2])
    end
    f.cysInHome = nil
    Untone(d)
    Place(f, d.out)
    InFront(f, nil, c == SETTINGS)
    f:ClearAllPoints()
    for _, p in ipairs(d.points) do f:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
    f:SetScale(d.scale)
    for _, o in ipairs(d.hidden) do o:Show() end
    for _, o in ipairs(d.drags) do o:RegisterForDrag("LeftButton") end
    if d.w then f:SetSize(d.w, d.h) end
    if f.cysOnHome then f.cysOnHome(false) end
    if d.was and c.reopen then -- closing Home counted as closing it, and it remembers that: open it properly again
        C_Timer.After(0, function()
            if not f:IsShown() or f.cysInHome then return end
            f:Hide()
            Slash(c.cmd)("")
        end)
    end
    if c == SETTINGS then
        CUI:SearchSettings("")
        frame.footer:SetWidth(WIDTH - 2)
        frame.hint:Show()
    end
    Side(LEFT_W)
    frame.bar:Hide()
    frame.host:Hide()
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local TABS = {
    { "home", "Home", BuildHome, PaintHome, "Find a command", "Right-click a command to add it to Favorites. Drag your character to turn it." },
    { "characters", "Characters", BuildCharacters, PaintCharacters, "Search for an item", "Click a character to see its gear. Shift + right-click forgets one." },
    { "items", "Items", BuildItems, PaintItems, nil, "Point at an item for its tooltip. Shift-click links it in chat." },
    { "currency", "Currencies", BuildCurrencies, PaintCurrencies, nil, "Each character's own currencies: they can't be shared." },
    { "legacy", "Legacy", BuildLegacy, PaintLegacy, "Find a challenge", "Point at a challenge to see what is left. Shift-click links it." },
    { "notebook", "Notebook", function(p) CUI.Notebook.Build(p) end, function() CUI.Notebook.Paint(search) end, "Find in your notes",
      "The game saves this to your PC at a /reload or logout. A crash loses what came after the last one." },
    { "settings", "Settings", nil, nil, "Search settings", "" },
}
local TAB = { tool = { "tool", "" } } -- "tool" = the window of a command
for _, t in ipairs(TABS) do TAB[t[1]] = t end

local sayToken = 0
function Home.Say(text) -- a line at the bottom for a few seconds
    if not frame then return end
    sayToken = sayToken + 1
    local mine = sayToken
    frame.hint:SetText(text)
    frame.hint:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
    C_Timer.After(8, function() if mine == sayToken then Home.Hint() end end)
end
function Home.Hint()
    sayToken = sayToken + 1
    local text = tab == "tool" and docked and docked.c.text or TAB[tab][6] or ""
    if tab == "characters" then
        local e = Sel()
        if e and e.rec.bankTime then text = "Bank last seen " .. date("%b %d", e.rec.bankTime) .. ". Open the bank on a character to update it." end
    end
    frame.hint:SetText(text)
    frame.hint:SetTextColor(GREY[1], GREY[2], GREY[3])
end

function Home.Refresh(what)
    if not (frame and frame:IsShown()) then return end
    if what == "items" and tab == "currency" then return end
    if what and (tab == "legacy" or tab == "notebook") then return end
    everyone, total = Chars.All()
    PaintLeft(frame.left)
    for key, p in pairs(pages) do p:SetShown(key == tab) end
    for _, b in ipairs(tabs) do b:Paint() end
    if not TAB[tab][3] then return end -- a window inside Home, or the settings
    if not pages[tab] then
        local p = CreateFrame("Frame", nil, frame)
        p:SetPoint("TOPLEFT", 1 + LEFT_W, -1 - HEAD_H)
        p:SetSize(WIDTH - 2 - LEFT_W, BODY_H)
        pages[tab] = p
        TAB[tab][3](p)
    end
    TAB[tab][4](pages[tab])
end

function Home.OnLegacy() return frame ~= nil and frame:IsShown() and tab == "legacy" end

-- the live lines of the favorites, one a frame so opening the window stays smooth
local working
function Home.Live()
    if working then return end
    local todo = {}
    for _, c in ipairs(ShownFavs()) do if c.live then todo[#todo + 1] = c end end
    local i = 0
    working = true
    local function Next()
        i = i + 1
        local c = todo[i]
        if not c or not frame:IsShown() then
            working = nil
            if tab == "home" then Home.Refresh() end
            return
        end
        local ok, text = pcall(c.live)
        if ok and type(text) == "string" and not (CysUICompat.Secret and CysUICompat.Secret(text)) then live[c.id] = text end
        C_Timer.After(0, Next)
    end
    C_Timer.After(0, Next)
end

SetTab = function(key)
    if key == "settings" and docked and docked.c == SETTINGS then return end
    Leave()
    tab = key
    frame.box.ph:SetText(TAB[key][5] or "")
    frame.box:SetShown(TAB[key][5] ~= nil)
    if frame.box:GetText() ~= "" then frame.box:SetText("") end
    search = ""
    frame.box:ClearFocus()
    if pages.items and pages.items.box:GetText() ~= "" then pages.items.box:SetText("") end
    if key == "settings" then
        local f = CUI:SettingsWindow()
        Enter(SETTINGS, f, false)
        f:Show()
        Settle()
    end
    Home.Refresh()
    Home.Hint()
end

-- the window of a command, inside Home
function Home.OpenTool(c)
    if docked and docked.c == c then return end
    local f = _G[c.frame]
    local was = f ~= nil and f:IsShown() -- open on its own already: it goes back to that place afterwards
    if not was then
        local function Press() return xpcall(function() Slash(c.cmd)(c.arg or "") end, geterrorhandler()) end
        Press()
        local new = f == nil
        f = _G[c.frame]
        -- some addons build their window shown, so their first toggle closes it again: once more
        if new and f and not f:IsShown() then Press() end
    end
    if not (f and f:IsShown()) then Home.Say(c.none or (c.label .. " has nothing to show right now.")) return end
    SetTab("tool")
    Enter(c, f, was)
    Home.Refresh()
    Home.Hint()
end

-- for buttons elsewhere (settings pages): open a command by its id. False = it can't, open it the old way.
function Home.Tool(id)
    local c = BY_ID[id]
    if not (Home.Active() and c and Available(c)) then return false end
    if not (frame and frame:IsShown()) then Home.Open() end
    Run(c)
    return true
end

local function Build()
    local f = CreateFrame("Frame", "CysUIHomeFrame", UIParent)
    frame = f
    f.cysSettings = true -- the softer gold and quiet buttons of the settings window
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    local pos = DB().pos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER") end
    tinsert(UISpecialFrames, "CysUIHomeFrame")
    W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
    W.Border(f, 1, T.border, "BORDER")

    local header = CreateFrame("Frame", nil, f)
    f.header = header
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1); header:SetHeight(HEAD_H)
    header:SetFrameLevel(f:GetFrameLevel() + ABOVE)
    W.Texture(header, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
    local line = W.Texture(header, "BORDER", T.line)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, rel, x, y = f:GetPoint(1)
        if point then DB().pos = { point, rel, x, y } end
        SyncReload()
    end)
    local crest = header:CreateTexture(nil, "ARTWORK")
    crest:SetTexture(MEDIA .. "CysLogo")
    crest:SetSize(36, 36)
    crest:SetPoint("LEFT", 11, 0)
    local title = Text(header, 18, T.accent)
    title:SetPoint("LEFT", crest, "RIGHT", 10, 0)
    title:SetText("CysUI Home")
    local x = 57 + ceil(title:GetStringWidth() or 90) + 16
    for _, t in ipairs(TABS) do if t[1] ~= "notebook" or CUI.Notebook.on then
        local b = CreateFrame("Button", nil, header)
        b.label = Text(b, 15, SOFT, "CENTER")
        b.label:SetPoint("CENTER")
        b.label:SetText(t[2])
        b:SetSize(ceil(b.label:GetStringWidth() or 60) + 26, HEAD_H)
        b:SetPoint("LEFT", x, 0)
        x = x + b:GetWidth()
        b.under = W.Texture(b, "ARTWORK", T.tint)
        b.under:SetPoint("BOTTOMLEFT"); b.under:SetPoint("BOTTOMRIGHT"); b.under:SetHeight(2)
        function b:Paint()
            local on = tab == t[1] or (tab == "tool" and t[1] == "home")
            local c = on and T.accent or self.hot and T.desc or SOFT
            self.label:SetTextColor(c[1], c[2], c[3])
            self.under:SetShown(on)
        end
        b:SetScript("OnEnter", function(s) s.hot = true; s:Paint() end)
        b:SetScript("OnLeave", function(s) s.hot = false; s:Paint() end)
        b:SetScript("OnClick", function() SetTab(t[1]) end)
        tabs[#tabs + 1] = b
    end end
    local close = CreateFrame("Button", nil, header)
    close:SetSize(24, 24)
    close:SetPoint("RIGHT", -8, 0)
    W.CloseGlyph(close, SOFT)
    close:SetScript("OnClick", function() f:Hide() end)

    local box = CreateFrame("EditBox", nil, header)
    f.box = box
    box:SetSize(190, 26)
    box:SetPoint("RIGHT", close, "LEFT", -8, 0)
    box:SetAutoFocus(false)
    box:SetFont(CysUICompat.Font(), CysUICompat.FontSize(13), "")
    box:SetTextInsets(9, 24, 0, 0)
    W.Texture(box, "BACKGROUND", T.field):SetAllPoints()
    W.Border(box, 1, T.line, "BORDER")
    box.ph = Text(box, 13, GREY)
    box.ph:SetPoint("LEFT", 9, 0)
    local glass = Icon(box, 16, 0.6)
    glass:SetPoint("RIGHT", -5, 0)
    SetIcon(glass, "search")
    box:SetScript("OnTextChanged", function(s)
        local t = s:GetText() or ""
        s.ph:SetShown(t == "")
        if tab == "items" then return end -- that page has its own box
        if tab == "characters" and t ~= "" then -- searching looks through the items: go on typing there
            SetTab("items")
            local box = pages.items.box
            box:SetText(t); box:SetFocus(); box:SetCursorPosition(#t)
            return
        end
        t = t:match("^%s*(.-)%s*$"):lower()
        if t == search then return end
        search = t
        if tab == "settings" then CUI:SearchSettings(t) return end
        Home.Refresh()
    end)
    box:SetScript("OnEscapePressed", function(s) if s:GetText() ~= "" then s:SetText("") else f:Hide() end; s:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(s)
        local c = tab == "home" and pages.home.first
        s:ClearFocus()
        if c and search ~= "" then s:SetText(""); Run(c) end
    end)

    local footer = CreateFrame("Frame", nil, f)
    f.footer = footer
    footer:SetPoint("BOTTOMLEFT", 1, 1); footer:SetSize(WIDTH - 2, FOOT_H)
    footer:SetFrameLevel(f:GetFrameLevel() + ABOVE)
    W.Texture(footer, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
    local fline = W.Texture(footer, "BORDER", T.line)
    fline:SetPoint("TOPLEFT"); fline:SetPoint("TOPRIGHT"); fline:SetHeight(1)
    f.hint = Text(footer, 13, GREY, "LEFT", 850)
    f.hint:SetPoint("LEFT", 14, 0)
    local layout = W.Button(footer, 100, 26, "Layout mode")
    layout:SetPoint("RIGHT", -14, 0)
    layout:SetScript("OnClick", function()
        if InCombatLockdown() then Home.Say("Layout mode has to wait until the fight is over.") return end
        CUI:SetLayoutMode(true) -- hides Home, and brings it back with Done
    end)
    local keys = W.Button(footer, 100, 26, "Keybinds")
    keys:SetPoint("RIGHT", layout, "LEFT", -8, 0)
    keys:SetScript("OnClick", function()
        if InCombatLockdown() then Home.Say("Keybinds have to wait until the fight is over.") return end
        CUI.KeybindMode.Start() -- hides Home too
    end)

    f.left = BuildLeft(f)
    BuildBar(f)
    f:SetScript("OnHide", function()
        Home.last = tab == "tool" and "home" or tab
        Leave()
    end)

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "UNIT_MODEL_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "UPDATE_INVENTORY_DURABILITY", "GUILD_ROSTER_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
    -- a click brings Home to the front, which is when the game can mix the layers up: a quick look right after it
    pcall(ev.RegisterEvent, ev, "GLOBAL_MOUSE_DOWN")
    local queued, looking
    ev:SetScript("OnEvent", function(_, e, unit)
        if e == "GLOBAL_MOUSE_DOWN" then
            if looking or not docked or not f:IsShown() then return end
            looking = true
            C_Timer.After(0, function() looking = nil; Settle(3) end)
            return
        end
        if not f:IsShown() or (e == "UNIT_MODEL_CHANGED" and (CysUICompat.Secret and CysUICompat.Secret(unit) or unit ~= "player")) or queued then return end
        queued = true
        C_Timer.After(0.3, function()
            queued = nil
            if not f:IsShown() then return end
            if e == "GUILD_ROSTER_UPDATE" then
                if live.guildhall then local ok, t = pcall(BY_ID.guildhall.live); live.guildhall = ok and t or live.guildhall end
                if tab == "home" then PaintHome(pages.home) end
                return
            end
            if e ~= "UPDATE_INVENTORY_DURABILITY" and model and model:IsShown() then Dress() end
            PaintLeft(f.left)
        end)
    end)
    if CUI.BestDungeons then
        CUI.BestDungeons.onNews = function()
            if not (f:IsShown() and tab == "home") then return end
            local ok, t = pcall(BY_ID.best.live)
            if ok and t and t ~= live.best then live.best = t; PaintHome(pages.home) end
        end
    end
    local acc = 0
    f:SetScript("OnUpdate", function(_, dt) -- rested XP and "last played" keep moving
        acc = acc + dt
        if acc >= 60 then acc = 0; Home.Refresh("chars") end
    end)
end

function Home.Open(key)
    if not frame then Build() end
    key = TAB[key or ""] and key ~= "tool" and (key ~= "notebook" or CUI.Notebook.on) and key or "home"
    if not frame:IsShown() then
        -- a small or strongly scaled screen: shrink it to fit
        frame:SetScale(min(1, (UIParent:GetWidth() - 20) / WIDTH, (UIParent:GetHeight() - 20) / HEIGHT))
        if key ~= "characters" then picked = nil end
        zoom, turn = 1, 0
        frame:Show()
        if C_GuildInfo and C_GuildInfo.GuildRoster and IsInGuild() then pcall(C_GuildInfo.GuildRoster) end
        for _, c in ipairs(ShownFavs()) do if c.id == "best" then CUI.BestDungeons.Prepare() end end
        Home.Live()
    end
    SetTab(key)
end

function Home.Close() if frame then frame:Hide() end end
-- is the CysUI Home module on? (off: the settings and every tool open as their own windows)
function Home.Active()
    local def = CUI.modules.characters
    return def ~= nil and def.loadedEnabled == true and not def.resting
end
function Home.Settings(page)
    Home.Open("settings")
    if page then CUI:ShowSettingsPage(page) end
    Settle() -- the page may have just been built
    SettleSoon()
end

function Home.Toggle(key)
    if frame and frame:IsShown() and (not key or key == tab) then frame:Hide() else Home.Open(key) end
end

SLASH_CYSUIHOME1 = "/cyshome"
SLASH_CYSUIHOME2 = "/cuihome"
SlashCmdList.CYSUIHOME = function() Home.Toggle() end
