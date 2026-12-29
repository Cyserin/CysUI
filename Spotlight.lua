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
    version = "0.58.97", -- shown on the page and the pop-up
    also = {}, -- new lines on a page that has no item of its own: ["Page"] = { "line", ... }
    items = { -- class = "DRUID": only listed on that class
        { title = "Highlights in guild chat", since = "0.58.97", page = "Notebook", module = "notebook",
          icon = "Interface\\Icons\\INV_Misc_Horn_01",
          lines = { "Tell my guild about new highlights" },
          text = "First boss kills, levels, professions and finished Legacy challenges can be told to your guild when they happen. Off until you switch it on.",
          where = "Notebook page: Tell my guild about new highlights." },
        { title = "All your wish lists in one place", since = "0.58.97", page = "Modules", module = "dungeons",
          icon = "Interface\\Icons\\INV_Misc_Ribbon_01",
          text = "Best Dungeons shows every Forever Leveling BiS wish list at once, sorted by dungeon. Keep one per spec, like Fury and Prot, and see both.",
          where = "/cysbest, first dropdown: My wish lists. Or type /cysbest wish." },
        { title = "Taunt announcer", since = "0.58.97", page = "Interrupts", module = "interrupt",
          icon = "Interface\\Icons\\Spell_Nature_Reincarnation",
          lines = { "Taunt announcer", "Where to say that you taunted", "What to say when you taunt" },
          text = "Tells your group who you taunted, in your own words. Off until you pick where to say it.",
          where = "Interrupts & Taunts page, at the bottom." },
        { title = "Legacy window: new look and Highlights", since = "0.58.95", page = "Notebook", module = "notebook",
          icon = "Interface\\Icons\\Achievement_GuildPerk_HonorableMention",
          lines = { "Finished Legacy challenges", "Highlights tab in the Legacy window (after a /reload)" },
          text = "The Legacy window matches the character window, with a Highlights tab beside its own. Finished Legacy challenges are highlights now too.",
          where = "Open the Legacy window. Switches: Notebook page and Look, Skins." },
        { title = "XP Buffs while leveling", since = "0.58.93", page = "XP Buffs", module = "xpbuffs",
          icon = "Interface\\Icons\\INV_Misc_Food_64",
          text = "An icon when your sleeping bag buff or Well Fed is about to run out. Click it: the bag goes down under you, or you eat. Shift + drag moves it.",
          where = "XP Buffs page, next to XP & Reputation. Or type /cuixp." },
        { title = "New looks for the Totem Bar", since = "0.58.90", page = "Totem Bar", module = "totems", class = "SHAMAN",
          icon = "Interface\\Icons\\Spell_Nature_StoneSkinTotem",
          lines = { "Style", "Line color", "Edges", "Icon height", "Names under the icons", "Show the Drop all button", "Show the weapon button", "Attach to", "Where it sits", "As wide as what it is attached to" },
          text = "Strip, Strip with timers or Named list, attached to your player frame or a cooldown bar. A preview on the page shows each one. The old look is there as Classic.",
          where = "Totem Bar page, Look and Place." },
        { title = "Notebook", since = "0.58.88", page = "Notebook", module = "notebook",
          icon = "Interface\\Icons\\INV_Misc_Note_01",
          text = "Your own notes, your highlights written down for you (first boss kills, levels, professions), and feedback to Cys.",
          where = "CysUI Home, Notebook tab. Or type /note. Settings on the Notebook page." },
        { title = "Cooldown setups for your role", since = "0.58.88", page = "Cooldown Manager", module = "cooldowns", class = "SHAMAN",
          icon = "Interface\\Icons\\Spell_Nature_LightningShield", lines = { "Setup", "Switch setup with my group role" },
          text = "Tank, Enhancement, Elemental or Restoration: pick one and your cooldown bars fill themselves. In a group it can follow your role.",
          where = "Cooldown Manager page, above Your bars. Or type /cuisetup tank, enhancement, elemental or resto." },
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
        local function Missing() return it.module and not CUI.modules[it.module] end -- a new file the game hasn't read yet
        local function Waiting() -- switched on, but it only starts with the next reload
            local def = CUI.modules[it.module]
            return def and def.loadedEnabled == false and CUI:IsModuleEnabled(it.module)
        end
        local function Paint()
            if Missing() then btn:SetLabel("Restart the game")
            elseif Waiting() then btn:SetLabel("On after /reload")
            elseif it.module and not CUI:IsModuleEnabled(it.module) then btn:SetLabel("Turn it on")
            else
                btn:SetLabel("Open settings")
            end
        end
        btn:SetScript("OnClick", function()
            if Missing() then
                CUI:Print(it.title .. " is a new file: close the game completely and start it again. A /reload doesn't find it.")
            elseif Waiting() then
                CUI:Print(it.title .. " is on after a /reload.")
            elseif it.module and not CUI:IsModuleEnabled(it.module) then
                CUI:SetModuleEnabled(it.module, true)
                Paint()
            elseif it.page then
                CUI:OpenConfig(it.page)
            end
        end)
        Paint()
        card:SetScript("OnShow", Paint)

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
