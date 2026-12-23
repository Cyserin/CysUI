--------------------------------------------------------------------------------
-- Cys's UI - New features spotlight
--
-- So new things are easy to find after an update:
--   * a "New" page at the top of the settings: one card per new feature, what it does, where its settings
--     are, and a button that takes you there (or turns the module on);
--   * a gold dot beside those pages in the settings sidebar and tabs until you open them, and beside the new
--     setting lines themselves until the settings window closes (each item's `lines`);
--   * a one-time pop-up after the update (after the What's New window, if that is showing).
-- EVERY round that adds something: put it in SPOTLIGHT below (as well as in What's New, Core.lua).
-- Each release: replace SPOTLIGHT below with that version's new features. Bug-fix releases can leave it alone
-- (the pop-up only shows once per spotlight version).
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T

local SPOTLIGHT = {
    version = "0.58.64", -- a new number brings every dot back; label is what the page and the pop-up show
    label = "0.58.67",
    -- new lines on a page that has no item of its own
    also = { ["Cys's UI Users"] = { "Share my role with my group (tank and healer icons)" } },
    items = { -- class = "DRUID": only listed on that class
        { title = "Fishing", page = "Fishing", module = "fishing",
          icon = "Interface\\Icons\\Trade_Fishing",
          text = "Press Fishing at the water: your pole goes on, Space casts and reels in, and your weapons come back when you walk away.",
          where = "/cysfish, or CysUI Home. Settings: Handy Extras, Fishing tab.",
          lines = { "Cast and reel in with", "Weapons back after walking", "Lures", "Start when I press Fishing or put a pole on",
              "Take the whole catch by itself", "Show the fishing card while I fish" }},
        { title = "Carrot on a Stick", page = "Trinkets", module = "trinkets",
          icon = "Interface\\Icons\\INV_Misc_Food_54",
          text = "The carrot goes on when you mount up, and your own trinket comes back when you get off.",
          where = "Handy Extras: Trinkets, under Carrot on a Stick. Off until you switch it on.",
          lines = { "Carrot on a Stick", "Put it on while mounted", "Carrot goes in" }},
        { title = "Alterac Valley reputation", page = "AV Reputation", module = "avrep",
          icon = "Interface\\Icons\\INV_Jewelry_StormPikeTrinket_01",
          text = "See what each battle gave you, your average, and about how many are left to Exalted. The card shows by itself in Alterac Valley.",
          where = "/cysav, or CysUI Home. Settings: PvP, AV Reputation tab.",
          lines = { "Show the card in Alterac Valley", "Say in chat what each battle gave" }},
        { title = "CysUI Home", page = "Characters", module = "characters",
          icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
          text = "One window for everything: your character in 3D, your favorite commands with a live line each, every other command, all your characters, and the settings. What you open from it stays inside it, with an arrow back to Home.",
          where = "/cui, the minimap button that used to open Your Characters, or a key of your own (Options > Keybindings > AddOns). /cui settings goes straight to the settings.",
          lines = { "Close CysUI Home for Talent Planner and Spell ranks" }},
        { title = "Thank players who buff you", page = "Automation", module = "automation",
          icon = "Interface\\Icons\\Spell_Holy_WordFortitude",
          text = "Someone outside your group gives you a long buff, and your character thanks them with an emote by itself. Pick which one.",
          where = "Automation, under Group and social. Off until you tick it.",
          lines = { "Thank players outside your group who buff you", "Emote to use" }},
        { title = "Best Dungeons", page = "Upgrade", module = "upgrade",
          icon = "Interface\\Icons\\INV_Misc_Map_01",
          text = "See which dungeon at your level has the most upgrades for you, piece by piece, with who drops it, and the sweet spot levels for your roles. Needs the addon Forever Leveling BiS.",
          where = "/cysbest, or the Best Dungeons button at the top of the Upgrade page."},
        { title = "Legacy challenges", page = "Characters", module = "characters",
          icon = "Interface\\Icons\\INV_Misc_Book_11",
          text = "Your unfinished Legacy challenges, closest to done first, and how far the next reward is.",
          where = "The Legacy page of CysUI Home, or /cyslegacy."},
        { title = "My mob colors", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\INV_Misc_Gem_Variety_01",
          text = "Give a mob its own nameplate color, so you spot it in a pack. Target it and press Add my target, or type /cysmob.",
          where = "Frames & Combat: Nameplates, under My mob colors.",
          lines = { "My mob colors", "My color or the threat color" }},
        { title = "New recruiter window", page = "Guild Recruiter", module = "recruit",
          icon = "Interface\\Icons\\INV_Misc_Note_02",
          text = "Replies, Follow up, Left and Levels are tabs now, and the arrow at the top folds the window down to its controls.",
          where = "The recruiter window (/cuirecruit)."},
        { title = "Recruit healers, tanks or DPS", page = "Guild Recruiter", module = "recruit",
          icon = "Interface\\Icons\\Spell_Holy_FlashHeal",
          text = "Pick who you are looking for and only those classes get a whisper, with a message of its own for each choice.",
          where = "The recruiter window (/cuirecruit), or the Guild Recruiter page under Who to find.",
          lines = { "Looking for" }},
        { title = "Answer recruits in one place", page = "Guild Recruiter", module = "recruit",
          icon = "Interface\\Icons\\INV_Letter_15",
          text = "Click a player who answered to read the whole conversation and answer beside the window. Ready answers holds your own texts, and the invite line to copy is right there.",
          where = "The recruiter window (/cuirecruit). Your texts: Guild Recruiter page, under Your answers.",
          lines = { "Your answers", "Reminder for players who said yes (the Remind button)" }},
        { title = "Follow up", page = "Guild Recruiter", module = "recruit",
          icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
          text = "Players who said yes but aren't in the guild yet get their own list, with a Remind button that types your reminder for you to send.",
          where = "The recruiter window (/cuirecruit), Follow up tab.",
          lines = { "Follow up", "List players who said yes but aren't in the guild yet" }},
        { title = "Disenchant values", page = "Bags", module = "bags",
          icon = "Interface\\Icons\\INV_Enchant_DustIllusion",
          text = "For Enchanters: see what each piece turns into and what that is worth. A gold coin marks gear that brings more when you sell it, and the window keeps a tally of your session.",
          where = "The Disenchant button in your bags."},
        { title = "Nearly full bags", page = "Bags", module = "bags",
          icon = "Interface\\Icons\\INV_Misc_Bag_10",
          text = "With two free slots or fewer, partial stacks go together by themselves and the slot worth the least is marked in orange. Nothing is destroyed by itself.",
          where = "Items & Leveling: Vendor & Bags, Bags tab, under Both styles.",
          lines = { "Put stacks together when the bags are nearly full", "Mark the cheapest item when the bags are nearly full" }},
        { title = "Full stack price", page = "Tooltip", module = "tooltip",
          icon = "Interface\\Icons\\INV_Misc_Coin_01",
          text = "Tooltips show what a full stack sells for.",
          where = "Tooltip page.",
          lines = { "Show what a full stack sells for" }},
        { title = "Target marks", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath",
          text = "Your target's nameplate has gold marks on both sides and is only a touch bigger than the rest. A slider sets how much.",
          where = "Frames & Combat: Nameplates, under Target and mouse.",
          lines = { "Target size" }},
        { title = "Removed before", page = "Guild Recruiter", module = "recruit",
          icon = "Interface\\Icons\\INV_Misc_Note_02",
          text = "The Guild Recruiter remembers who was removed from the guild: no whisper for them, and a red note when they answer or join again.",
          where = "The recruiter window (/cuirecruit), in the replies and on the Left tab."},
        { title = "Ready Check Window", page = "Warnings", module = "readycheck",
          icon = "Interface\\Icons\\Spell_Holy_PowerWordShield",
          text = "See at a ready check who is ready and who is missing buffs, flask or food. Opens when you lead or assist. /cysready opens it any time.",
          where = "Warnings page, under Ready Check Window.",
          lines = { "Ready Check Window", "Open on a ready check", "Rows" }},
        { title = "Loot rolls in one list", page = "Loot", module = "grouploot",
          icon = "Interface\\Icons\\INV_Misc_Coin_02",
          text = "Every Need / Greed roll in one window: your buttons, who picked what, and who won. Press Show an example to see it.",
          where = "Items & Leveling: Loot, under Group loot.",
          lines = { "Show rolls as", "Color by item quality", "One list", "List width", "Keep a finished item" }},
        { title = "Settings backups", page = "Profiles",
          icon = "Interface\\Icons\\INV_Misc_Note_01",
          text = "Your settings are saved by themselves before an import, a reset and an update. Put any of the last six back with one button.",
          where = "Profiles page, under Backups.",
          lines = { "Backups" }},
        { title = "Search for boe", page = "Bags", module = "bags",
          icon = "Interface\\Icons\\INV_Misc_Bag_08",
          text = "Type boe in the bag search to light up gear that isn't bound yet. boe sword works too.",
          where = "The search box in your bags."},
        { title = "New mail icon", page = "Minimap", module = "minimap",
          icon = "Interface\\Icons\\INV_Letter_15",
          text = "A letter on the minimap while you have new mail. Pick where it sits, and press Show it to see it.",
          where = "Interface: Minimap & Bars, Minimap tab.",
          lines = { "New mail icon" }},
        { title = "Tank and healer icons", page = "Raid Frames", module = "raidframes",
          icon = "Interface\\Icons\\Ability_Defend",
          text = "Party and raid frames show who tanks and who heals, also when nobody set a role. Pick a size, or start a role check for your group.",
          where = "Frames & Combat: Unit Frames, Raid Frames tab.",
          lines = { "Role icon size", "Work out missing roles from talents (looks at players near you, out of combat)" }},
        { title = "Healer mana in raids", page = "Raid Frames", module = "raidframes",
          icon = "Interface\\Icons\\INV_Potion_76",
          text = "Healers get a mana bar on their raid frame, in every raid size. Everyone else keeps the full height for health. Pick who and where with two dropdowns.",
          where = "Frames & Combat: Unit Frames, Raid Frames tab.",
          lines = { "Mana bars", "Show mana bars in" }},
        { title = "Flight times on the map", page = "Flight Timer", module = "flight",
          icon = "Interface\\Icons\\Ability_Mount_Wyvern_01",
          text = "Point at a stop on the flight map to see how long the flight takes.",
          where = "Frames & Combat: Handy Extras, Flight Timer tab.",
          lines = { "Flight time when you point at a stop on the flight map" }},
        { title = "Swing on Heroic Strike", page = "Action Bars", module = "actionbars", class = "WARRIOR",
          icon = "Interface\\Icons\\Ability_Rogue_Ambush",
          text = "Your main hand swing runs as a light sweep over Heroic Strike and Cleave, on the action bars and Cys's cooldown bars.",
          where = "Frames & Combat: Action Bars.",
          lines = { "Swing timer as a sweep on Heroic Strike, Cleave, Maul, Raptor Strike" }},
        { title = "Swing on Maul", page = "Action Bars", module = "actionbars", class = "DRUID",
          icon = "Interface\\Icons\\Ability_Druid_Maul",
          text = "Your swing runs as a light sweep over Maul, so you see when it lands.",
          where = "Frames & Combat: Action Bars.",
          lines = { "Swing timer as a sweep on Heroic Strike, Cleave, Maul, Raptor Strike" }},
        { title = "Swing on Raptor Strike", page = "Action Bars", module = "actionbars", class = "HUNTER",
          icon = "Interface\\Icons\\Ability_MeleeDamage",
          text = "Your melee swing runs as a light sweep over Raptor Strike, so you see when it lands.",
          where = "Frames & Combat: Action Bars.",
          lines = { "Swing timer as a sweep on Heroic Strike, Cleave, Maul, Raptor Strike" }},
        { title = "Unspent Legacy points", page = "Warnings", module = "alerts",
          icon = "Interface\\Icons\\INV_Misc_Book_11",
          text = "A small line at login and after a new Legacy level when you have points to spend. Can be made big or switched off.",
          where = "Warnings page, under Group and you.",
          lines = { "Unspent Legacy points" }},
        { title = "Nameplates for raids", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\Spell_Nature_Polymorph",
          text = "Crowd control and the mob's own buffs beside the plate, colors for bosses and casters, and who interrupted a cast. Want it simple? Pick Clean under Style.",
          where = "Frames & Combat: Nameplates, under Style.",
          lines = { "Nameplate style", "Color mobs by type (threat colors come first)", "Other players' icons, compared to mine", "Most debuffs of mine at once", "Debuff rows", "Icon shape", "Larger time left on the icons", "Crowd control as its own larger icon", "Buffs on the mob", "Say who interrupted it" }},
        { title = "Plates that show what matters", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath",
          text = "Mobs in combat get a bigger plate. Enemies out of your reach, or not in the fight you are in, fade.",
          where = "Frames & Combat: Nameplates, under Look and Target and mouse.",
          lines = { "Fade enemies out of my reach", "Fade enemies that aren't in the fight while I am", "Bigger plates for mobs in combat" }},
        { title = "Who a boss is after", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\Ability_Hunter_SniperShot",
          text = "A boss that fixates or channels on someone shows the player's name under its cast bar. On you: a red edge and ON YOU.",
          where = "Frames & Combat: Nameplates, under Casts.",
          lines = { "Who it is aimed at, under the cast bar (in a group)" }},
        { title = "Fixated on you", page = "Warnings", module = "alerts",
          icon = "Interface\\Icons\\Ability_Hunter_Pet_Spider",
          text = "A big box above the other warnings while a boss is after you. Press Show examples on the page to see it.",
          where = "Warnings page, first row.",
          lines = { "Fixated on you" }},
        { title = "Raid debuffs, big from anyone", page = "Nameplates", module = "nameplates",
          icon = "Interface\\Icons\\Ability_Warrior_Sunder",
          text = "Choose which debuffs from other players show as big as yours on nameplates, target and boss frames. Warriors start with Sunder and Expose Armor.",
          where = "Frames & Combat: Nameplates, under Debuffs.",
          lines = { "Raid debuffs from anyone (nameplates, target and boss frames)" }},
        { title = "Curse and Bane buttons", page = "Curses & Shards", module = "warlock", class = "WARLOCK",
          icon = "Interface\\Icons\\Spell_Shadow_CurseOfSargeras",
          text = "A button for your Curse and one for your Bane. Hold Alt and point at one to pick another, in combat too. The page makes a macro for each, for your action bars.",
          where = "Class: Warlock, Curses & Shards.",
          lines = { "Curse and Bane buttons", "Curse button", "Bane button (Agony, Doom, Havoc)", "Show", "List opens", "Button size" }},
        { title = "Soul Shard limit", page = "Curses & Shards", class = "WARLOCK",
          icon = "Interface\\Icons\\INV_Misc_Gem_Amethyst_02",
          text = "Switch it on or off and pick how many shards to carry. Over the limit a strip shows at your open bags: each click destroys one, never by itself.",
          where = "Class: Warlock, Curses & Shards, under Soul Shards.",
          lines = { "Soul Shards", "Soul Shard limit on (shows at my bags when I carry too many)", "Most shards to carry" }},
        { title = "Bleed timers", page = "Resource Bar", module = "resource", class = "DRUID",
          icon = "Interface\\Icons\\Ability_Druid_Disembowel",
          text = "A slim bar for each of your bleeds on the target, on top of the Resource Bar. Your own Buffs bar sitting there moves up to make room and comes back down.",
          where = "Frames & Combat: Resource Bar, under Bleed timers.",
          lines = { "Bleed timers (Druid)", "Show them", "Bar height", "Move my buff icons up while bleeds are showing" }},
        { title = "Portraits", page = "Unit Frames", module = "unitframes",
          icon = "Interface\\Icons\\INV_Misc_Head_Human_01",
          text = "2D, 3D or the class icon on your player and target frame, on the side you like. Off until you turn them on.",
          where = "Frames & Combat: Unit Frames.",
          lines = { "Player portrait", "Target portrait", "Portrait side" }},
        { title = "Manage your raid", page = "Friends", module = "friends",
          icon = "Interface\\Icons\\INV_Misc_GroupLooking",
          text = "The new Raids tab in the Friends window: drag players between groups, right-click for roles and loot, ready check, and the raids you are saved to.",
          where = "The Friends window itself: Raids tab."},
        { title = "Roll Tracker, rebuilt", page = "Roll Tracker", module = "rolls",
          icon = "Interface\\Icons\\INV_Misc_Dice_01",
          text = "Late rolls no longer restart an item, raids wait for your Award click, and there is a +1 count and raid attendance.",
          where = "Items & Leveling: Loot, Roll Tracker tab.",
          lines = { "Close the rolls on a timer in raids (the award waits for your click)", "Start a round when a raid leader types roll and an item link" }},
        { title = "Disenchant window", page = "Bags", module = "bags",
          icon = "Interface\\Icons\\INV_Enchant_Disenchant",
          text = "For Enchanters: the Disenchant button in the bags opens a list. Click the gear you want gone, then one button takes the next one, click after click.",
          where = "Items & Leveling: Vendor & Bags, Bags tab."},
        { title = "Consumable Bar folds away", page = "Consumables", module = "consumables",
          icon = "Interface\\Icons\\INV_Potion_54",
          text = "On top of the bags, click the thin strip along their edge to fold the bar down, and again to bring it back.",
          where = "Items & Leveling: Vendor & Bags, Consumables tab."},
        { title = "Talent Planner knows Talented", page = "Talent Planner", module = "talentplan",
          icon = "Interface\\Icons\\INV_Misc_Book_11",
          text = "Levels in a plan start earlier with the Talented legacy perk, and a dropdown plans for a character with another rank.",
          where = "Class: Talent Planner."},
    },
}
for i = #SPOTLIGHT.items, 1, -1 do
    if not CUI:ClassAllowed(SPOTLIGHT.items[i]) then table.remove(SPOTLIGHT.items, i) end
end

local function SeenDB()
    CysUIDB.spotlight = CysUIDB.spotlight or {}
    local s = CysUIDB.spotlight
    if s.version ~= SPOTLIGHT.version then
        s.version, s.pages, s.lines, s.popup = SPOTLIGHT.version, {}, {}, false
    end
    s.pages = s.pages or {}
    s.lines = s.lines or {}
    return s
end

-- What gets a gold dot: the sidebar entry and tab of a page with new setting lines, and those lines themselves.
-- An item's `lines` = the texts of its setting rows and section titles, exactly as the page's code writes them. An
-- item without `lines` (nothing new on its settings page) only shows on the "New" page.
-- The text in newPages is what gets remembered as seen, so a page gets its dots back (and the pop-up comes once more)
-- when something is added to the list later, also within the same version.
local newPages, newLines, all = {}, {}, SPOTLIGHT.version
-- a label as code writes it and as it is drawn ("Name (note)" loses its brackets, "Name:" its colon) read the same
local function LineKey(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[()]", " "):gsub("%s+", " ")
    return (text:gsub("^ ", ""):gsub("[ :]+$", "")):lower()
end
CUI.SettingLineKey = LineKey
local function AddLines(page, lines)
    newLines[page] = newLines[page] or {}
    for _, l in ipairs(lines) do
        newLines[page][LineKey(W.RowLabel(l))] = true
        newPages[page] = (newPages[page] or SPOTLIGHT.version) .. "|" .. l
    end
end
for _, it in ipairs(SPOTLIGHT.items) do
    if it.page and it.lines then AddLines(it.page, it.lines) end
    all = all .. "|" .. it.title
end
for page, lines in pairs(SPOTLIGHT.also or {}) do AddLines(page, lines) end
newPages.New = all

-- for the settings window (Config.lua)
function CUI:IsNewPage(title) return newPages[title] ~= nil and SeenDB().pages[title] ~= newPages[title] end
function CUI:MarkPageSeen(title) if newPages[title] then SeenDB().pages[title] = newPages[title] end end
-- the new lines on a page ({ [LineKey] = true }), or nil. They stay marked until the settings window closes.
local visited = {}
function CUI:NewLines(title)
    if not newLines[title] or SeenDB().lines[title] == newPages[title] then return nil end
    visited[title] = true
    return newLines[title]
end
function CUI:MarkLinesSeen()
    for title in pairs(visited) do SeenDB().lines[title] = newPages[title] end
    wipe(visited)
end

--------------------------------------------------------------------------------
-- The "New" page
--------------------------------------------------------------------------------
CUI:RegisterPage("New", function(page)
    local width = W.SETTINGS_W
    W.Header(page, "New in Cys's UI " .. (SPOTLIGHT.label or SPOTLIGHT.version), width):SetPoint("TOPLEFT", 0, -4)
    local intro = W.Text(page, 11, T.desc)
    intro:SetPoint("TOPLEFT", 4, -32)
    intro:SetWidth(width - 8)
    intro:SetText("What this update adds and where to find it. A gold dot marks the new lines on each settings page until you close the settings. Everything has its own switch; the full list of changes is under Home > View changelog.")
    local y = -32 - intro:GetStringHeight() - 14

    for _, it in ipairs(SPOTLIGHT.items) do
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
local function ShowPopup()
    local s = SeenDB()
    if s.popup == all or InCombatLockdown() then return end
    s.popup = all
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
        title:SetText("New in Cys's UI " .. (SPOTLIGHT.label or SPOTLIGHT.version))
        local y = -42
        for _, it in ipairs(SPOTLIGHT.items) do
            if it.module then -- the headline features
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
        more:SetText("and more: see What's new in /cui")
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
        if SeenDB().popup == all then return end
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
