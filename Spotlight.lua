--------------------------------------------------------------------------------
-- Cys's UI - New features spotlight
--
-- So new things are easy to find after an update:
--   * a "New" page at the top of the settings: one card per new feature, what it does, where its settings
--     are, and a button that takes you there (or turns the module on);
--   * a gold dot beside those pages in the settings sidebar and tabs until you open them, and beside the new
--     setting lines themselves until the settings window closes (each item's `lines`);
--   * a one-time pop-up after the update (after the What's New window, if that is showing).
-- EVERY round that adds something: put it at the TOP of SPOTLIGHT.items (as well as in What's New, Core.lua), with
-- `since` = the version it comes in. Keep this version and the one before it, take older ones OUT.
-- Everything is remembered by name (account-wide): the pop-up only lists what it hasn't shown yet, and a dot goes
-- away for good once seen. Adding something never brings the others back.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local SPOTLIGHT = {
    version = "0.58.67", -- shown on the page and the pop-up
    also = {}, -- new lines on a page that has no item of its own: ["Page"] = { "line", ... }
    items = { -- class = "DRUID": only listed on that class
        { title = "Soulstone button", since = "0.58.67", page = "Soulstone", module = "soulstone", class = "WARLOCK",
          icon = "Interface\\Icons\\INV_Misc_Orb_04",
          text = "One button makes your Soulstone and puts it on the right person: you when you are alone, the healer in a group. It shows who has it and when the next one is ready.",
          where = "Beside the Curse and Bane buttons, from level 18. Right-click it to pick somebody else. Settings: Class, Warlock.",
          lines = { "Keep it beside the Curse and Bane buttons", "Show the name under the button", "Size on its own spot" }},
        { title = "Planned talents in the level-up pop-up", since = "0.58.67", page = "Talent Planner", module = "talentplan",
          icon = "Interface\\Icons\\Ability_Marksmanship",
          text = "Level up and the pop-up also shows your next planned talent, with Learn and Not now right there. It no longer sits on top of your new level.",
          where = "Talent Planner page: Learn my planned talents as I level. Move the pop-up in Layout mode."},
        { title = "Macro templates", since = "0.58.67", page = "Class Macros", module = "macrotemplates",
          icon = "Interface\\Icons\\INV_Misc_Note_05",
          text = "Ready-made macros: heal at your mouse, two spells on one button, send your pet and more, plus a few for your class. Pick one, pick your spell, and it is made for you.",
          where = "Open your macros (/macro) and press Templates at the bottom."},
        { title = "Level-up pop-up", since = "0.58.67", page = "Level-Up Spells", module = "levelup",
          icon = "Interface\\Icons\\Spell_ChargePositive",
          text = "Level up and one pop-up shows your new level, talent points and the spells new at that level, then it leaves. The Spell Scout box doesn't open by itself anymore.",
          where = "Class: Level-Up Spells. The full list is still in CysUI Home and with /cuilevel.",
          lines = { "Show a pop-up when I level up", "Pop-up stays on screen", "Pop-up size", "Open the Spell Scout box at my trainer" }},
        { title = "Upgrade is gone", since = "0.58.67", page = "Modules", module = "dungeons",
          icon = "Interface\\Icons\\INV_Misc_Map_01",
          text = "Gear scores, upgrade arrows and stat weights are out of Cys's UI. The addon Forever Leveling BiS does all of that for your spec and level. Best Dungeons stays and still uses it.",
          where = "Best Dungeons: /cysbest, or CysUI Home."},
        { title = "Nameplate name and level size", since = "0.58.67", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
          text = "Make the name and the level over a mob bigger or smaller, each with its own slider.",
          where = "Nameplates page, under Look.",
          lines = { "Name size", "Level size" }},
        { title = "Bigger debuffs on nameplates", since = "0.58.67", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\Ability_Warrior_Sunder",
          text = "The debuff icons over a mob are bigger and the time on them is smaller, so you can see what is on it.",
          where = "Nameplates page, under Debuffs.",
          lines = { "Debuff icon size", "Larger time left on the icons" }},
        { title = "Click-casting from the spellbook", since = "0.58.67", page = "Click-Casting", module = "clickcast",
          icon = "Interface\\Icons\\Spell_Holy_FlashHeal",
          text = "Point at a spell in your spellbook and press the click you want for it. The list beside it shows every click and what is still free.",
          where = "Click-casting button beside the spellbook, then Bind from spellbook."},
        { title = "Spell Ranks: what's worth buying", since = "0.58.67", page = "Spell Ranks", module = "ranks",
          icon = "Interface\\Icons\\INV_Misc_Book_09",
          text = "Each spell shows its real tooltip, and the ones your guide calls optional or not worth it yet are tagged, so you know what to spend gold on.",
          where = "Spell ranks button beside the spellbook."},
        { title = "Fill crates for less", since = "0.58.67", page = "Crate Tracker", module = "crates",
          icon = "Interface\\Icons\\INV_Crate_02",
          text = "The Crate Tracker shows what each pack costs, buys the cheapest one at the Auction House, fills the crate with a click, and hands in your sealed crates in one go.",
          where = "/cuicrates, your bags, or CysUI Home. Settings: Loot, Crate Tracker tab.",
          lines = { "Check prices when the Auction House opens", "Button to hand in all sealed crates" }},
        { title = "Talents and spellbook, new look", since = "0.58.67", page = "Skins", module = "skins",
          icon = "Interface\\Icons\\Ability_Marksmanship",
          text = "Both match the character window now, and the talent window takes up less of your screen.",
          where = "Open your talents or your spellbook. The talent window's size is under Look > Skins.",
          lines = { "Talent window size" }},
        { title = "Looking For Group, new look", since = "0.58.67", page = "Skins", module = "skins",
          icon = "Interface\\Icons\\INV_Misc_GroupLooking",
          text = "The Looking For Group window and the guild member card match the character window now.",
          where = "Open Looking For Group. To switch it off: Skins."},
        { title = "Fishing", since = "0.58.67", page = "Fishing", module = "fishing",
          icon = "Interface\\Icons\\Trade_Fishing",
          text = "Press Fishing at the water: your pole goes on, Space casts and reels in, and your weapons come back when you walk away.",
          where = "/cysfish, or CysUI Home. Settings: Handy Extras, Fishing tab.",
          lines = { "Cast and reel in with", "Weapons back after walking", "Lures", "Start when I press Fishing or put a pole on",
              "Take the whole catch by itself", "Show the fishing card while I fish" }},
        { title = "Carrot on a Stick", since = "0.58.67", page = "Trinkets", module = "trinkets",
          icon = "Interface\\Icons\\INV_Misc_Food_54",
          text = "The carrot goes on when you mount up, and your own trinket comes back when you get off.",
          where = "Handy Extras: Trinkets, under Carrot on a Stick. Off until you switch it on.",
          lines = { "Carrot on a Stick", "Put it on while mounted", "Carrot goes in" }},
        { title = "Alterac Valley reputation", since = "0.58.67", page = "AV Reputation", module = "avrep",
          icon = "Interface\\Icons\\INV_Jewelry_StormPikeTrinket_01",
          text = "See what each battle gave you, your average, and about how many are left to Exalted. The card shows by itself in Alterac Valley.",
          where = "/cysav, or CysUI Home. Settings: PvP, AV Reputation tab.",
          lines = { "Show the card in Alterac Valley", "Say in chat what each battle gave" }},
        { title = "CysUI Home", since = "0.58.66", page = "Characters", module = "characters",
          icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
          text = "One window for everything: your character in 3D, your favorite commands with a live line each, every other command, all your characters, and the settings. What you open from it stays inside it, with an arrow back to Home.",
          where = "/cui, the minimap button that used to open Your Characters, or a key of your own (Options > Keybindings > AddOns). /cui settings goes straight to the settings.",
          lines = { "Close CysUI Home for Talent Planner and Spell ranks" }},
        { title = "Thank players who buff you", since = "0.58.66", page = "Automation", module = "automation",
          icon = "Interface\\Icons\\Spell_Holy_WordFortitude",
          text = "Someone outside your group gives you a long buff, and your character thanks them with an emote by itself. Pick which one.",
          where = "Automation, under Group and social. Off until you tick it.",
          lines = { "Thank players outside your group who buff you", "Emote to use" }},
    },
}
for i = #SPOTLIGHT.items, 1, -1 do
    if not CUI:ClassAllowed(SPOTLIGHT.items[i]) then table.remove(SPOTLIGHT.items, i) end
end

-- What was seen, by name: kind = "pages" | "lines" (per settings page) or "popup". Older versions kept one long text
-- ("0.58.64|Fishing|Carrot on a Stick"): everything named in it counts as seen.
local function Seen(kind, page)
    CysUIDB.spotlight = CysUIDB.spotlight or {}
    local at, key = CysUIDB.spotlight, kind
    if page then
        if type(at[kind]) ~= "table" then at[kind] = {} end
        at, key = at[kind], page
    end
    if type(at[key]) ~= "table" then
        local t = {}
        if type(at[key]) == "string" then for name in at[key]:gmatch("|([^|]+)") do t[name] = true end end
        at[key] = t
    end
    return at[key]
end

-- What gets a gold dot: the sidebar entry and tab of a page with new setting lines, and those lines themselves.
-- An item's `lines` = the texts of its setting rows and section titles, exactly as the page's code writes them. An
-- item without `lines` (nothing new on its settings page) only shows on the "New" page.
local newPages = { New = {} } -- [page] = { what is new on it }
-- a label as code writes it and as it is drawn ("Name (note)" loses its brackets, "Name:" its colon) read the same
local function LineKey(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[()]", " "):gsub("%s+", " ")
    return (text:gsub("^ ", ""):gsub("[ :]+$", "")):lower()
end
CUI.SettingLineKey = LineKey
local function AddLines(page, lines)
    newPages[page] = newPages[page] or {}
    for _, l in ipairs(lines) do table.insert(newPages[page], l) end
end
for _, it in ipairs(SPOTLIGHT.items) do
    if it.page and it.lines then AddLines(it.page, it.lines) end
    table.insert(newPages.New, it.title)
end
for page, lines in pairs(SPOTLIGHT.also or {}) do AddLines(page, lines) end

local function MarkSeen(kind, page)
    local seen = Seen(kind, page)
    for _, name in ipairs(newPages[page] or {}) do seen[name] = true end
end

-- for the settings window (Config.lua)
function CUI:IsNewPage(title)
    if not newPages[title] then return false end
    local seen = Seen("pages", title)
    for _, name in ipairs(newPages[title]) do if not seen[name] then return true end end
    return false
end
function CUI:MarkPageSeen(title) if newPages[title] then MarkSeen("pages", title) end end
-- the new lines on a page ({ [LineKey] = true }), or nil. They stay marked until the settings window closes.
local visited = {}
function CUI:NewLines(title)
    if not newPages[title] or title == "New" then return nil end
    local seen, out = Seen("lines", title), nil
    for _, l in ipairs(newPages[title]) do
        if not seen[l] then out = out or {}; out[LineKey(W.RowLabel(l))] = true end
    end
    if out then visited[title] = true end
    return out
end
function CUI:MarkLinesSeen()
    for title in pairs(visited) do MarkSeen("lines", title) end
    wipe(visited)
end

--------------------------------------------------------------------------------
-- The "New" page
--------------------------------------------------------------------------------
CUI:RegisterPage("New", function(page)
    local width = W.SETTINGS_W
    W.Header(page, "New in Cys's UI " .. SPOTLIGHT.version, width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 11, T.desc)
    intro:SetPoint("TOPLEFT", 4, -32)
    intro:SetWidth(width - 8)
    intro:SetText("What the last updates added and where to find it. A gold dot marks the new lines on each settings page until you close the settings. Everything has its own switch; the full list of changes is under Home > View changelog.")
    local y = -32 - intro:GetStringHeight() - 14

    local since = SPOTLIGHT.version
    for _, it in ipairs(SPOTLIGHT.items) do
        if it.since and it.since ~= since then -- the update before this one
            since = it.since
            local cap = W.Text(page, 12, W.GREY)
            cap:SetPoint("TOPLEFT", 0, y - 14)
            cap:SetText("Added in " .. since)
            y = y - 34
        end
        local card = CreateFrame("Frame", nil, page)
        card:SetPoint("TOPLEFT", 0, y)
        card:SetWidth(width)
        local line = W.Texture(card, "ARTWORK", T.line)
        line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)

        local icon = card:CreateTexture(nil, "ARTWORK")
        icon:SetSize(32, 32)
        icon:SetPoint("TOPLEFT", 0, -10)
        icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        if (it.icon or ""):find("Icons\\") then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

        local title = W.Text(card, 13, T.accent)
        title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 1)
        title:SetText(it.title)
        local text = W.Text(card, 12, T.text)
        text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        text:SetWidth(width - 44 - 130)
        text:SetSpacing(2)
        text:SetText(it.text)
        local where = W.Text(card, 11, W.GREY)
        where:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -4)
        where:SetWidth(width - 44 - 130)
        where:SetText(it.where or "")

        local btn = W.Button(card, 110, 24, "Open settings")
        local function Paint()
            if it.module and not CUI:IsModuleEnabled(it.module) then
                btn:SetLabel(btn.turned and "On after /reload" or "Turn it on")
            else
                btn:SetLabel("Open settings")
            end
        end
        btn:SetScript("OnClick", function()
            if it.module and not CUI:IsModuleEnabled(it.module) then
                CUI:SetModuleEnabled(it.module, true)
                btn.turned = true
                Paint()
            elseif it.page then
                CUI:OpenConfig(it.page)
            end
        end)
        Paint()

        btn:SetPoint("TOPRIGHT", 0, -11)
        function card:Reflow() -- (the settings window runs this once the text is on screen)
            self:SetHeight(math.max(10 + title:GetStringHeight() + 4 + text:GetStringHeight() + 4 + where:GetStringHeight() + 11, 54))
        end
        card:Reflow()
        y = y - card:GetHeight() - 4
    end
    page.contentHeight = -y + 20
end)

--------------------------------------------------------------------------------
-- One-time pop-up after an update
--------------------------------------------------------------------------------
local popup
local POPUP_MAX = 8
local function NotShown() -- the headline features the pop-up hasn't listed yet
    local seen, list = Seen("popup"), {}
    for _, it in ipairs(SPOTLIGHT.items) do
        if it.module and not seen[it.title] then list[#list + 1] = it end
    end
    return list
end
local function ShowPopup()
    local list = NotShown()
    if #list == 0 or InCombatLockdown() then return end
    for _, it in ipairs(list) do Seen("popup")[it.title] = true end
    if not popup then
        local f = CreateFrame("Frame", "CysUINewFeaturesFrame", UIParent)
        popup = f
        f:SetSize(340, 80)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        W.Texture(f, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 0.97 }):SetAllPoints()
        W.Border(f, 1, T.border, "BORDER")
        local title = W.Text(f, 14, T.accent)
        title:SetPoint("TOP", 0, -14)
        title:SetText("New in Cys's UI " .. SPOTLIGHT.version)
        local y = -42
        for i, it in ipairs(list) do
            if i <= POPUP_MAX then
                local icon = f:CreateTexture(nil, "ARTWORK")
                icon:SetSize(20, 20)
                icon:SetPoint("TOPLEFT", 24, y)
                icon:SetTexture(it.icon)
                if (it.icon or ""):find("Icons\\") then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
                local t = W.Text(f, 12, T.text)
                t:SetPoint("LEFT", icon, "RIGHT", 8, 0)
                t:SetText(it.title)
                y = y - 26
            end
        end
        local more = W.Text(f, 10, T.dim, "CENTER")
        more:SetPoint("TOP", 0, y - 4)
        more:SetText(#list > POPUP_MAX and format("and %d more: press Show me", #list - POPUP_MAX) or "Show me tells you where to find it")
        y = y - 24
        local show = W.Button(f, 120, 24, "Show me", true)
        show:SetPoint("TOPRIGHT", f, "TOP", -6, y - 6)
        show:SetScript("OnClick", function() f:Hide(); CUI:OpenConfig("New") end)
        local close = W.Button(f, 120, 24, "Close")
        close:SetPoint("TOPLEFT", f, "TOP", 6, y - 6)
        close:SetScript("OnClick", function() f:Hide() end)
        f:SetHeight(-y + 44)
        tinsert(UISpecialFrames, "CysUINewFeaturesFrame")
    end
    popup:Show()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    C_Timer.After(4, function()
        if #NotShown() == 0 then return end
        -- wait for the What's New window to be closed, if it is up
        local cl = _G.CysChangelogFrame
        if cl and cl:IsShown() then
            local hooked = false
            cl:HookScript("OnHide", function()
                if hooked then return end
                hooked = true
                C_Timer.After(0.3, ShowPopup)
            end)
        else
            ShowPopup()
        end
    end)
end)
