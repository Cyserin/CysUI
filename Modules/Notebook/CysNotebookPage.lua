--------------------------------------------------------------------------------
-- Cys's UI - Notebook, the page: Notes | Highlights | Achievements | Feedback
--
-- A page of CysUI Home (tab "notebook"), made of Home's own pieces (Home.Kit). With CysUI Home switched off it
-- opens in a plain window of its own. The data and the events are in CysNotebook.lua, sending is in CysFeedback.lua.
--------------------------------------------------------------------------------
local CUI = CysUI
local W = CUI.W
local T = W.T
local NB, Home, F = CUI.Notebook, CUI.Home, CUI.Feedback
local Chars = CUI.Characters
local Compat = CysUICompat
local max, min, format = math.max, math.min, string.format

local PAD, WIDE = 20, 728
local WHITE, SOFT, GREY = { 0.95, 0.95, 0.95 }, { 0.79, 0.81, 0.84 }, W.GREY
local page, own        -- the page, and the window it sits in when Home is off
local search = ""
local noteID, markID   -- what is open: a note, a highlight (0 = a new one)
local Kit, Text, Paint

local function Say(text)
    if page and page.say then page.say:SetText(text) else Home.Say(text) end
end
local function Day(t) return date("%d %b %Y", t) end
local function Color(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end
local function Named(m) -- the character's name in its class color, where the text starts with it
    local r, g, b = Chars.ClassColor(m.class)
    local who = NB.First(m.who) or ""
    if r and who ~= "" and m.text:sub(1, #who) == who then
        return format("|cFF%02x%02x%02x%s|r%s", r * 255, g * 255, b * 255, who, m.text:sub(#who + 1))
    end
    return m.text
end
local function ClassName(m)
    local r, g, b = Chars.ClassColor(m.class)
    local who = NB.First(m.who) or "?"
    return r and format("|cFF%02x%02x%02x%s|r", r * 255, g * 255, b * 255, who) or who
end
local WHOSE = { { "all", "All characters" }, { "me", "This character" } }

--------------------------------------------------------------------------------
-- Text fields. onText runs only for what the player types, :Load(text) fills the field without calling it.
--------------------------------------------------------------------------------
local function Field(box, holder, hint, size)
    box:SetAutoFocus(false)
    box:SetFont(Compat.Font(), Compat.FontSize(size or 15), "")
    box:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
    W.Texture(holder, "BACKGROUND", T.field):SetAllPoints()
    local edges = W.Border(holder, 1, T.line, "BORDER")
    box.hint = Text(box, size or 15, GREY)
    box.hint:SetText(hint or "")
    local function Hint() box.hint:SetShown((box:GetText() or "") == "") end
    box:SetScript("OnEditFocusGained", function() W.SetBorder(edges, T.tint) end)
    box:SetScript("OnEditFocusLost", function() W.SetBorder(edges, T.line) end)
    box:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    box:SetScript("OnTextChanged", function(s, user)
        Hint()
        if s.Fit then s:Fit() end
        if user and s.onText then s.onText(s:GetText() or "") end
    end)
    function box:Load(text)
        self:SetText(text or "")
        self:SetCursorPosition(0)
        Hint()
    end
end
local function Input(parent, w, hint)
    local b = CreateFrame("EditBox", nil, parent)
    b:SetSize(w, 28)
    b:SetTextInsets(9, 9, 0, 0)
    Field(b, b, hint)
    b.hint:SetPoint("LEFT", 9, 0)
    b:SetScript("OnEnterPressed", function(s) if s.onEnter then s.onEnter() else s:ClearFocus() end end)
    return b
end
-- many lines, scrolls by itself: the edit box grows with its text inside a scroll frame
local function Area(parent, hint, onText)
    local h = CreateFrame("Frame", nil, parent)
    h:EnableMouse(true)
    local s = CreateFrame("ScrollFrame", nil, h)
    s:SetPoint("TOPLEFT", 10, -8); s:SetPoint("BOTTOMRIGHT", -12, 8)
    s:EnableMouseWheel(true)
    s:EnableMouse(true)
    local thumb = W.Texture(h, "OVERLAY", { 0.24, 0.27, 0.32 })
    thumb:SetWidth(3)
    thumb:Hide()
    s.off, s.tall = 0, 0
    function s:Go(to)
        local view = max(1, self:GetHeight() or 1)
        local range = max(0, self.tall - view)
        self.off = min(range, max(0, to))
        self:SetVerticalScroll(self.off)
        thumb:SetShown(range > 0)
        if range > 0 then
            local size = max(20, view * view / self.tall)
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPLEFT", self, "TOPRIGHT", 5, -(view - size) * self.off / range)
        end
    end
    local b = CreateFrame("EditBox", nil, s)
    b:SetMultiLine(true)
    Field(b, h, hint)
    b.hint:SetPoint("TOPLEFT", 0, 0)
    b:SetSpacing(3)
    b.onText = onText
    s:SetScrollChild(b)
    function b:Fit()
        local w = max(1, s:GetWidth() or 1)
        if math.abs((self:GetWidth() or 0) - w) > 0.5 then self:SetWidth(w) end
        s.tall = self:GetHeight() or 0
        s:Go(s.off)
    end
    s:SetScript("OnSizeChanged", function() b:Fit() end)
    s:SetScript("OnMouseWheel", function(self, d) self:Go(self.off - d * 44) end)
    b:SetScript("OnSizeChanged", function(self) self:Fit() end)
    b:SetScript("OnCursorChanged", function(self, _, y, _, ch) -- keep the line being typed in sight
        if not self:HasFocus() then return end
        local top, view = -(y or 0), s:GetHeight() or 1
        self:Fit()
        if top < s.off then s:Go(top) elseif top + (ch or 0) > s.off + view then s:Go(top + (ch or 0) - view) end
    end)
    local function Focus() b:SetFocus() end
    h:SetScript("OnMouseDown", Focus)
    s:SetScript("OnMouseDown", Focus)
    h.box, h.scroll = b, s
    return h
end
local function Button(parent, w, label, primary, click)
    local b = W.Button(parent, w, 26, label, primary)
    b:SetScript("OnClick", click)
    return b
end

--------------------------------------------------------------------------------
-- Notes
--------------------------------------------------------------------------------
local function OpenNote(id, focus)
    NB.DropEmpty(id)
    noteID = id
    page.notes.asking = nil
    Paint()
    if focus then
        local box = page.notes.area.box
        C_Timer.After(0.05, function() -- not in the same moment: the key that opened it would be typed into the note
            if box:IsVisible() then box:SetFocus(); box:SetCursorPosition(#(box:GetText() or "")) end
        end)
    end
end
local function BuildNotes(p)
    p.new = Button(p, 256, "New note", true, function() OpenNote(NB.NewNote().id, true) end)
    p.new:SetPoint("TOPLEFT", PAD, 0)
    p.list = Kit.List(p, PAD, -36, 256, 46, 10, function(r)
        r.title = Text(r, 15, WHITE, "LEFT", 238); r.title:SetPoint("TOPLEFT", 9, -6)
        r.sub = Text(r, 13, GREY, "LEFT", 238); r.sub:SetPoint("TOPLEFT", 9, -25)
        r.Click = function(_, n) OpenNote(n.id) end
    end, function(r, n)
        r.on = n.id == noteID
        local first = strtrim(n.text):match("^[^\n]*") or ""
        r.title:SetText(first ~= "" and first or "New note")
        r.sub:SetText(Day(n.at) .. "  " .. ClassName(n))
    end)
    p.none = Text(p, 14, GREY, "LEFT", 240)
    p.none:SetPoint("TOPLEFT", PAD + 4, -46)
    p.none:SetWordWrap(true)

    local e = CreateFrame("Frame", nil, p)
    p.edit = e
    e:SetPoint("TOPLEFT", PAD + 276, 0)
    e:SetSize(WIDE - 276, 500)
    e.info = Text(e, 14, GREY, "LEFT", WIDE - 276)
    e.info:SetPoint("TOPLEFT", 2, -5)
    p.area = Area(e, "Write anything. It saves itself.", function(text)
        local n = NB.Find(NB.db.notes, noteID)
        if not n then return end
        n.text, n.edited = text, time()
        p.list:Paint()
    end)
    p.area:SetPoint("TOPLEFT", 0, -36)
    p.area:SetPoint("BOTTOMRIGHT", 0, 40)
    e.send = Button(e, 150, "Send as feedback", false, function()
        local n = NB.Find(NB.db.notes, noteID)
        if not n or strtrim(n.text) == "" then Say("This note is still empty.") return end
        NB.db.view.tab = "feedback"
        page.feed.fromNote = true
        page.feed.area.box:Load(F.Cut(n.text, F.MAX_TEXT))
        Paint()
        Say(#n.text > F.MAX_TEXT and "The note is longer than feedback can be: check where the copy ends." or "A copy of your note. Nothing is sent until you press Send.")
    end)
    e.send:SetPoint("BOTTOMLEFT", 0, 0)
    e.del = Button(e, 100, "Delete", false, function() p.asking = noteID; Paint() end)
    e.del:SetPoint("BOTTOMRIGHT", 0, 0)
    e.yes = Button(e, 100, "Delete it", true, function()
        NB.Delete(NB.db.notes, noteID)
        noteID, p.asking = nil, nil
        Paint()
        Say("The note is deleted.")
    end)
    e.yes:SetPoint("BOTTOMRIGHT", -108, 0)
    e.no = Button(e, 100, "Keep it", false, function() p.asking = nil; Paint() end)
    e.no:SetPoint("BOTTOMRIGHT", 0, 0)
    e.ask = Text(e, 15, WHITE)
    e.ask:SetPoint("BOTTOMRIGHT", -220, 5)
    e.ask:SetText("Delete this note?")
end
local function PaintNotes(p)
    local list = NB.List(NB.db.notes, NB.db.view.notes, search)
    if noteID and not NB.Find(NB.db.notes, noteID) then noteID = nil end
    if not noteID and list[1] then noteID = list[1].id end
    p.list:Set(list)
    p.none:SetShown(#list == 0)
    p.none:SetText(search ~= "" and "No note with that in it." or #NB.db.notes == 0 and "No notes yet. Type /note and some text in chat, or click New note." or "No notes on this character.")
    local n, e = NB.Find(NB.db.notes, noteID), p.edit
    e:SetShown(n ~= nil)
    if not n then p.loaded = nil return end
    e.info:SetText(date("%d %b %Y, %H:%M", n.at) .. "   " .. ClassName(n) .. (n.level and " " .. n.level or "") .. "   " .. (n.zone or ""))
    if p.loaded ~= n.id then
        p.loaded = n.id
        p.area.box:Load(n.text)
        p.area.scroll:Go(0)
    end
    local ask = p.asking == n.id
    e.send:SetShown(not ask); e.del:SetShown(not ask)
    e.yes:SetShown(ask); e.no:SetShown(ask); e.ask:SetShown(ask)
end

--------------------------------------------------------------------------------
-- Highlights
--------------------------------------------------------------------------------
local MONTHS = {}
for i, n in ipairs({ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }) do MONTHS[i] = { i, n } end
local when = { d = 1, m = 1, y = 2026 }
local whoFor
local function DaysIn() return tonumber(date("%d", time({ year = when.y, month = when.m + 1, day = 0, hour = 12 }))) or 31 end
local function Days() local o = {} for i = 1, DaysIn() do o[i] = { i, tostring(i) } end return o end
local function Years() local o, y = {}, tonumber(date("%Y")) for i = y, y - 8, -1 do o[#o + 1] = { i, tostring(i) } end return o end
local function People() -- every character Cys's UI has seen, you first
    local o, seen, me = {}, {}, NB.Me()
    local function Put(n) if n and not seen[n] then seen[n] = true; o[#o + 1] = { n, n } end end
    Put(me)
    for _, e in ipairs((Chars.All())) do Put(e.c.name) end
    Put(whoFor)
    return o
end
local function ClassOf(who)
    for _, e in ipairs((Chars.All())) do if e.c.name == who then return e.c.class end end
end

local function OpenMark(id)
    markID = id
    local p = page.marks
    local m = NB.Find(NB.db.marks, id)
    local t = date("*t", m and m.at or time())
    when.d, when.m, when.y = t.day, t.month, t.year
    whoFor = m and m.who or NB.Me()
    p.edit.text:Load(m and m.text or "")
    Paint()
    if not m then p.edit.text:SetFocus() end
end
local function SaveMark()
    local text = strtrim(F.Clean(page.marks.edit.text:GetText() or ""))
    if text == "" then Say("Write what happened first.") return end
    local m = NB.Find(NB.db.marks, markID)
    local old = m and date("*t", m.at)
    local at = m and old.day == when.d and old.month == when.m and old.year == when.y and m.at
        or time({ year = when.y, month = when.m, day = min(when.d, DaysIn()), hour = 12 })
    if at > time() then at = time() end
    if m then
        if m.who ~= whoFor then m.who, m.class = whoFor, ClassOf(whoFor) end
        m.text, m.at = text, at
    else
        -- added by hand: level and zone of that day aren't known
        NB.Mark("own", text, { at = at, who = whoFor, class = ClassOf(whoFor), level = false, zone = "" })
    end
    markID = nil
    page.marks.edit.text:ClearFocus()
    Paint()
    Say("Saved.")
end
local function BuildMarks(p)
    for _, c in ipairs({ { 8, "Date" }, { 118, "Highlight" }, { 536, "Level" }, { 590, "Zone" } }) do
        local t = Text(p, 13, GREY); t:SetPoint("TOPLEFT", PAD + c[1], -2); t:SetText(c[2])
    end
    local line = W.Texture(p, "ARTWORK", T.line)
    line:SetPoint("TOPLEFT", PAD, -22); line:SetSize(WIDE, 1)
    p.list = Kit.List(p, PAD, -23, WIDE, 32, 12, function(r)
        r.day = Text(r, 14, GREY); r.day:SetPoint("LEFT", 8, 0)
        r.text = Text(r, 15, WHITE, "LEFT", 410); r.text:SetPoint("LEFT", 118, 0)
        r.level = Text(r, 14, SOFT); r.level:SetPoint("LEFT", 536, 0)
        r.zone = Text(r, 14, SOFT, "LEFT", 134); r.zone:SetPoint("LEFT", 590, 0)
        r.Tip = function(s, m)
            if not s.text:IsTruncated() then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(m.text, 1, 1, 1, true)
            GameTooltip:Show()
        end
        r.Click = function(_, m) OpenMark(m.id) end
    end, function(r, m)
        r.on = m.id == markID
        r.day:SetText(Day(m.at))
        r.text:SetText(Named(m))
        r.level:SetText(m.level and tostring(m.level) or "")
        r.zone:SetText(m.zone or "")
    end)
    p.none = Text(p, 14, GREY, "LEFT", WIDE - 20)
    p.none:SetPoint("TOPLEFT", PAD + 8, -36)
    p.none:SetWordWrap(true)

    p.add = Button(p, 150, "Add one yourself", false, function() OpenMark(0) end)
    p.add:SetPoint("TOPLEFT", PAD, -424)
    p.tip = Text(p, 14, GREY)
    p.tip:SetPoint("LEFT", p.add, "RIGHT", 14, 0)
    p.tip:SetText("Click a highlight to change its text or date, or to delete it.")

    local e = CreateFrame("Frame", nil, p)
    p.edit = e
    e:SetPoint("TOPLEFT", PAD, -420)
    e:SetSize(WIDE, 100)
    e.text = Input(e, WIDE, "What happened? Like: Onyxia down for the first time")
    e.text:SetPoint("TOPLEFT", 0, 0)
    e.text.onEnter = SaveMark
    e.who = W.Dropdown(e, 160, People, function() return whoFor end, function(v) whoFor = v end)
    e.day = W.Dropdown(e, 60, Days, function() return when.d end, function(v) when.d = v end)
    e.month = W.Dropdown(e, 120, MONTHS, function() return when.m end, function(v) when.m = v; when.d = min(when.d, DaysIn()); e.day:Refresh() end)
    e.year = W.Dropdown(e, 76, Years, function() return when.y end, function(v) when.y = v; when.d = min(when.d, DaysIn()); e.day:Refresh() end)
    local x = 0
    for _, d in ipairs({ e.who, e.day, e.month, e.year }) do
        d:SetHeight(26)
        d:SetPoint("TOPLEFT", x, -36)
        x = x + d:GetWidth() + 8
    end
    e.save = Button(e, 90, "Save", true, SaveMark)
    e.save:SetPoint("TOPLEFT", 0, -70)
    e.cancel = Button(e, 90, "Cancel", false, function() markID = nil; e.text:ClearFocus(); Paint() end)
    e.cancel:SetPoint("LEFT", e.save, "RIGHT", 8, 0)
    e.unfirst = Button(e, 120, "Not my first", false, function()
        local m = NB.Find(NB.db.marks, markID)
        if m then NB.Unfirst(m); e.text:Load(m.text); Paint(); Say("Took the word first off it.") end
    end)
    e.unfirst:SetPoint("LEFT", e.cancel, "RIGHT", 8, 0)
    e.del = Button(e, 160, "Delete", false, function(s)
        if not s.armed then
            s.armed = markID
            s:SetLabel("Really delete it?")
            C_Timer.After(4, function() if s.armed then s.armed = nil; s:SetLabel("Delete") end end)
            return
        end
        local id = s.armed
        s.armed = nil
        s:SetLabel("Delete")
        if id ~= markID then return end
        NB.Delete(NB.db.marks, markID)
        markID = nil
        Paint()
    end)
    e.del:SetPoint("TOPRIGHT", 0, -70)
end
local function PaintMarks(p)
    local list = NB.List(NB.db.marks, NB.db.view.marks, search)
    if markID and markID ~= 0 and not NB.Find(NB.db.marks, markID) then markID = nil end
    p.list:Set(list)
    p.none:SetShown(#list == 0)
    p.none:SetText(search ~= "" and "No highlight with that in it."
        or "Nothing here yet. Every 10 levels, professions at 75, 150, 225 and 300, first boss kills, Legacy challenges, achievements, your first epic and mount, and Exalted are written down when they happen. Things from before: add them yourself.")
    local m, e = NB.Find(NB.db.marks, markID), p.edit
    e:SetShown(markID ~= nil)
    p.add:SetShown(markID == nil); p.tip:SetShown(markID == nil)
    if markID == nil then return end
    e.who:Refresh(); e.day:Refresh(); e.month:Refresh(); e.year:Refresh()
    e.unfirst:SetShown(m ~= nil and NB.CanUnfirst(m))
    e.del:SetShown(m ~= nil)
end

--------------------------------------------------------------------------------
-- Feedback
--------------------------------------------------------------------------------
local kind, withError = "bug", true
local function Draft() return F.Make(kind, page.feed.area.box:GetText() or "", withError) end
local function State(m)
    if m.state == "done" then return "|cFF4FD66BDelivered|r" end
    if m.state == "late" then return "Not delivered" end
    local part, n = 1, 1
    if m.mailed then part, n = F.MailNext(m) end
    return m.mailed and part > n and "Mailed" or "Waiting for Cys"
end
local function PaintGoes(p) -- what is sent along with the text
    local d = Draft()
    p.goes:SetText(format("|cFFA0A7B1Sent with it:|r  %s, level %s %s, %s, CysUI %s", d.who, tostring(d.level), d.class, d.zone, d.ver)
        .. (d.err and "\n|cFFA0A7B1Error:|r  " .. d.err or ""))
    p.left:SetText(format("%d of %d letters", #(p.area.box:GetText() or ""), F.MAX_TEXT))
end
local function BuildFeed(p)
    p.pick = W.Dropdown(p, 160, { { "bug", "Bug" }, { "idea", "Idea" } }, function() return kind end, function(v) kind = v; Paint() end)
    p.pick:SetHeight(26)
    p.pick:SetPoint("TOPLEFT", PAD, 0)
    p.left = Text(p, 13, GREY, "RIGHT")
    p.left:SetPoint("TOPRIGHT", p, "TOPLEFT", PAD + WIDE, -7)
    p.area = Area(p, "", function(text)
        if #text > F.MAX_TEXT then p.area.box:SetText(F.Cut(text, F.MAX_TEXT)) end
        PaintGoes(p)
    end)
    p.area:SetPoint("TOPLEFT", PAD, -34)
    p.area:SetSize(WIDE, 140)
    p.err = W.Checkbox(p, "Add the last CysUI error", function() return withError end, function(on) withError = on; Paint() end)
    p.err:SetPoint("TOPLEFT", PAD, -182)
    p.goes = Text(p, 14, SOFT, "LEFT", WIDE - 4)
    p.goes:SetPoint("TOPLEFT", PAD + 2, -212)
    p.goes:SetWordWrap(true)
    p.goes:SetSpacing(3)
    if p.goes.SetMaxLines then p.goes:SetMaxLines(3) end
    p.send = Button(p, 130, "Send to Cys", true, function()
        local ok, why = F.Send(Draft())
        if not ok then Say(why) return end
        p.area.box:Load("")
        p.area.box:ClearFocus()
        p.fromNote = nil
        Paint()
        Say(F.List()[1].state == "done" and "Delivered." or "On its way to Cys. The list below says when he has it.")
    end)
    p.send:SetPoint("TOPLEFT", PAD, -274)
    p.copy = Button(p, 130, "Copy it", false, function()
        local d = Draft()
        if d.text == "" then Say("Write something first.") return end
        CUI:ShowCopyBox(F.CopyText(d))
    end)
    p.copy:SetPoint("LEFT", p.send, "RIGHT", 8, 0)
    p.how = Text(p, 14, GREY, "LEFT", WIDE - 4)
    p.how:SetPoint("TOPLEFT", PAD + 2, -310)
    p.how:SetWordWrap(true)
    p.how:SetSpacing(3)
    p.head = Kit.Heading(p, PAD, -372, WIDE, "Sent")
    p.list = Kit.List(p, PAD, -396, WIDE, 32, 4, function(r)
        r.day = Text(r, 14, GREY); r.day:SetPoint("LEFT", 8, 0)
        r.what = Text(r, 14, SOFT); r.what:SetPoint("LEFT", 118, 0)
        r.text = Text(r, 15, WHITE, "LEFT", 270); r.text:SetPoint("LEFT", 164, 0)
        r.state = Text(r, 14, SOFT, "LEFT", 116); r.state:SetPoint("LEFT", 444, 0)
        r.mail = Button(r, 156, "", false, function()
            local ok, why = F.Mail(r.entry)
            Say(ok and "Mailing it..." or why)
        end)
        r.mail:SetPoint("RIGHT", -4, 0)
        r.Tip = function(s, m)
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(m.text, 1, 1, 1, true)
            GameTooltip:AddLine("Right-click takes it off this list", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end
        r.Click = function(_, m, button) if button == "RightButton" then GameTooltip:Hide(); F.Forget(m.id) end end
    end, function(r, m)
        r.day:SetText(Day(m.at))
        r.what:SetText(m.kind == "idea" and "Idea" or "Bug")
        r.text:SetText((m.text:gsub("\n", " ")))
        r.state:SetText(State(m))
        -- the second way: only while a mailbox is open and it is still waiting
        local part, n = F.MailNext(m)
        local can = m.state ~= "done" and part <= n and F.MailOpen() and F.MailTo() ~= nil
        r.mail:SetShown(can)
        if can then r.mail:SetLabel((n > 1 and format("Mail part %d of %d", part, n) or "Mail it to Cys") .. format(" (%dc)", F.MailPrice())) end
    end)
end
local function PaintFeed(p)
    p.pick:Refresh()
    p.area.box.hint:SetText(kind == "bug" and "What happened, and what should have happened?" or "What would you like CysUI to do?")
    p.err:SetShown(F.LastError() ~= nil)
    p.err:Refresh()
    PaintGoes(p)
    local reach = F.Reachable()
    p.send:SetActive(reach and F.LeftToday() > 0)
    p.send:SetPrimary(reach)
    p.copy:SetPrimary(not reach)
    p.how:SetText((p.fromNote and "This is a copy of your note. The note stays, and deleting it later doesn't take the copy back. " or "")
        .. (reach and "It goes over your guild's hidden addon channel. While Cys is offline, guildmates' CysUI carries it until he is on. It isn't shown to them, but it isn't secret either: write nothing private."
            or "Cys hasn't been seen in " .. (IsInGuild() and "your guild" or "a guild with you") .. ", so it can't be sent from here. Copy it and paste it on his Discord or as a CurseForge comment."))
    local list = F.List()
    p.head:SetShown(#list > 0)
    p.list:Set(list)
end

--------------------------------------------------------------------------------
-- Achievements (CysAchievements.lua)
--------------------------------------------------------------------------------
local function BuildAch(p)
    local line = W.Texture(p, "ARTWORK", T.line)
    line:SetPoint("TOPLEFT", PAD, 0); line:SetSize(WIDE, 1)
    p.list = NB.Ach.List(p, PAD, -1, WIDE, 34, 14)
    p.none = Text(p, 14, GREY, "LEFT", WIDE - 20)
    p.none:SetPoint("TOPLEFT", PAD + 8, -14)
end
local function PaintAch(p)
    local list = NB.Ach.Rows(search)
    p.list:Set(list)
    p.none:SetShown(#list == 0)
    p.none:SetText(search ~= "" and "No achievement with that in its name." or NB.Ach.NONE)
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
local SECTIONS = { { "notes", "Notes", BuildNotes, PaintNotes }, { "marks", "Highlights", BuildMarks, PaintMarks }, { "ach", "Achievements", BuildAch, PaintAch }, { "feed", "Feedback", BuildFeed, PaintFeed } }
local KEY = { notes = "notes", highlights = "marks", achievements = "ach", feedback = "feed" }

function NB.Build(p)
    page = p
    Kit = Home.Kit
    Text = Kit.Text
    p.tabs = {}
    local x = PAD
    for _, s in ipairs(SECTIONS) do
        local b = CreateFrame("Button", nil, p)
        b.label = Text(b, 16, SOFT, "CENTER")
        b.label:SetPoint("CENTER")
        b.label:SetText(s[2])
        b:SetSize(ceil(b.label:GetStringWidth() or 60) + 4, 28)
        b:SetPoint("TOPLEFT", x, -12)
        x = x + b:GetWidth() + 22
        b.under = W.Texture(b, "ARTWORK", T.tint)
        b.under:SetPoint("BOTTOMLEFT"); b.under:SetPoint("BOTTOMRIGHT"); b.under:SetHeight(2)
        function b:Paint()
            local on = KEY[NB.db.view.tab] == s[1]
            Color(self.label, on and T.accent or self.hot and T.desc or SOFT)
            self.under:SetShown(on)
        end
        b:SetScript("OnEnter", function(self) self.hot = true; self:Paint() end)
        b:SetScript("OnLeave", function(self) self.hot = false; self:Paint() end)
        b:SetScript("OnClick", function() NB.db.view.tab = s[2]:lower(); Paint() end)
        p.tabs[#p.tabs + 1] = b
        local f = CreateFrame("Frame", nil, p)
        p[s[1]] = f
        f:SetPoint("TOPLEFT", 0, -56)
        f:SetSize(PAD * 2 + WIDE, 540)
        f:Hide()
        s[3](f)
    end
    p.whose = W.Dropdown(p, 170, WHOSE, function() return NB.db.view[NB.db.view.tab == "highlights" and "marks" or "notes"] end, function(v)
        NB.db.view[NB.db.view.tab == "highlights" and "marks" or "notes"] = v
        noteID = NB.db.view.tab == "notes" and nil or noteID
        Paint()
    end)
    p.whose:SetHeight(26)
    p.whose:SetPoint("TOPLEFT", PAD + WIDE - 170, -13)
    p:HookScript("OnHide", function()
        NB.DropEmpty()
        if noteID and not NB.Find(NB.db.notes, noteID) then noteID = nil end
        p.notes.asking = nil
        for _, box in ipairs({ p.notes.area.box, p.marks.edit.text, p.feed.area.box }) do box:ClearFocus() end
    end)
end

Paint = function()
    if not page then return end
    local now = KEY[NB.db.view.tab] or "notes"
    for _, b in ipairs(page.tabs) do b:Paint() end
    page.whose:SetShown(now ~= "feed" and now ~= "ach")
    page.whose:Refresh()
    for _, s in ipairs(SECTIONS) do
        page[s[1]]:SetShown(s[1] == now)
        if s[1] == now then s[4](page[s[1]]) end
    end
    if now == "feed" then F.Ask() end
end
function NB.Paint(text) search = text or ""; Paint() end -- Home: opened, or something typed in its search box
local leg -- the Highlights tab in the Legacy window (below)
function NB.Changed(what) -- a new highlight or note while the page is open
    if leg and leg:IsShown() then leg:Repaint() end
    if not (page and page:IsVisible()) then return end
    if what == "feedback" and NB.db.view.tab ~= "feedback" then return end
    if what == "ach" and NB.db.view.tab ~= "achievements" then return end
    Paint()
end
F.onChange = function() if NB.on then NB.Changed("feedback") end end

--------------------------------------------------------------------------------
-- Opening it
--------------------------------------------------------------------------------
local function OwnWindow() -- CysUI Home is off
    if not own then
        own = CreateFrame("Frame", "CysUINotebookFrame", UIParent)
        own.cysSettings = true
        own:SetSize(PAD * 2 + WIDE, 650)
        own:SetPoint("CENTER")
        own:SetFrameStrata("HIGH")
        own:SetToplevel(true)
        own:SetClampedToScreen(true)
        own:SetMovable(true)
        own:EnableMouse(true)
        own:RegisterForDrag("LeftButton")
        own:SetScript("OnDragStart", own.StartMoving)
        own:SetScript("OnDragStop", own.StopMovingOrSizing)
        own:Hide()
        W.Texture(own, "BACKGROUND", { T.bg[1], T.bg[2], T.bg[3], 1 }):SetAllPoints()
        W.Border(own, 1, T.border, "BORDER")
        tinsert(UISpecialFrames, "CysUINotebookFrame")
        local close = CreateFrame("Button", nil, own)
        close:SetSize(24, 24)
        close:SetPoint("TOPRIGHT", -6, -4)
        W.CloseGlyph(close, SOFT)
        close:SetScript("OnClick", function() own:Hide() end)
        local p = CreateFrame("Frame", nil, own)
        p:SetPoint("TOPLEFT", 0, -22)
        p:SetSize(PAD * 2 + WIDE, 608)
        NB.Build(p)
        p.say = Text(own, 13, GREY)
        p.say:SetPoint("BOTTOMLEFT", PAD, 10)
    end
    own:Show()
    NB.Paint("")
end
function NB.Open(tab)
    if not NB.on then CUI:Print("The Notebook is off. Switch it on with /cui settings, Modules.") return end
    if tab then NB.db.view.tab = tab end
    if Home.Active() then Home.Open("notebook") else OwnWindow() end
end
function NB.WriteNew()
    if not NB.on then return end
    NB.Open("notes")
    OpenNote(NB.NewNote().id, true)
end
function NB.Key() -- the key opens a new note, and closes the page again
    if not NB.on then return end
    if page and page:IsVisible() then
        if own then own:Hide() else Home.Close() end
    else NB.WriteNew() end
end

--------------------------------------------------------------------------------
-- The Highlights tab in the game's Legacy window. The window itself is left alone: our page lies over Blizzard's
-- pages (hiding those from here could taint the Legacy Tree) and goes away when one of the other tabs is clicked.
--------------------------------------------------------------------------------
local function LegacyFrame() return _G.LegacySystemFrame end
local function PaintLegacyTabs()
    local f = LegacyFrame()
    local on = leg:IsShown()
    for _, t in ipairs(f.Tabs or {}) do
        t.cysMuted = on or nil -- Blizzard's tab still counts as picked, but it isn't what you see
        if t.cysPaintTab then t.cysPaintTab() elseif t.SelectedTexture then t.SelectedTexture:SetAlpha(on and 0 or 1) end
    end
    NB.legacyTab:SetChecked(on)
end
local function PaintLegacy()
    local ach = NB.db.view.legacyShow == "ach"
    leg.show:Refresh()
    leg.whose:SetShown(not ach); leg.list:SetShown(not ach); leg.open:SetShown(not ach)
    leg.ach:SetShown(ach)
    for _, h in ipairs(leg.heads) do h:SetShown(not ach) end
    if ach then
        local rows, done, all = NB.Ach.Rows(), 0, 0
        for _, e in ipairs(rows) do done, all = done + e.done, all + #e.a.steps end
        leg.ach:Set(rows)
        leg.none:SetShown(#rows == 0)
        leg.none:SetText(NB.Ach.NONE)
        leg.count:SetText(#rows == 0 and "" or format("%d of %d steps completed", done, all))
        return
    end
    leg.none:SetText("Nothing here yet. Levels, professions, first boss kills, Legacy challenges, achievements, your first epic and mount, and Exalted are written down when they happen.")
    local list = NB.List(NB.db.marks, NB.db.view.legacy or "all", "")
    leg.list:Set(list)
    leg.none:SetShown(#list == 0)
    leg.whose:Refresh()
    leg.count:SetText(#list == 1 and "1 highlight" or #list .. " highlights")
end
local function BuildLegacy(f)
    Kit = Home.Kit
    Text = Kit.Text
    leg = CreateFrame("Frame", "CysUILegacyHighlights", f)
    leg:Hide()
    leg:SetFrameStrata("HIGH") -- the challenge list is in this strata too
    leg:SetFrameLevel(2000)
    leg:SetPoint("TOPLEFT", 1, -26)
    leg:SetPoint("BOTTOMRIGHT", -1, 1)
    leg:EnableMouse(true)
    leg:EnableMouseWheel(true) -- nothing underneath scrolls
    local ink = { 0.043, 0.047, 0.055, 1 }
    W.Texture(leg, "BACKGROUND", ink):SetAllPoints()
    -- the strip over the window's own title; the close button beside it stays free
    local head = CreateFrame("Frame", nil, leg)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    head:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -34, -26)
    W.Texture(head, "BACKGROUND", ink):SetAllPoints()
    local title = Text(head, 15, T.accent, "CENTER")
    title:SetPoint("CENTER", f, "TOP", 0, -14)
    title:SetText("Highlights")

    local wide = 870
    leg.count = Text(leg, 15, SOFT)
    leg.count:SetPoint("TOPLEFT", 26, -14)
    leg.whose = W.Dropdown(leg, 170, WHOSE, function() return NB.db.view.legacy or "all" end, function(v) NB.db.view.legacy = v; leg.list.off = 0; PaintLegacy() end)
    leg.whose:SetHeight(26)
    leg.whose:SetPoint("TOPLEFT", 24 + wide - 170, -9)
    leg.show = W.Dropdown(leg, 150, { { "marks", "Highlights" }, { "ach", "Achievements" } }, function() return NB.db.view.legacyShow or "marks" end,
        function(v) NB.db.view.legacyShow = v; PaintLegacy() end)
    leg.show:SetHeight(26)
    leg.show:SetPoint("TOPLEFT", 24 + wide - 170 - 158, -9)
    leg.heads = {}
    for _, c in ipairs({ { 8, "Date" }, { 118, "Highlight" }, { 640, "Level" }, { 700, "Zone" } }) do
        local t = Text(leg, 13, GREY); t:SetPoint("TOPLEFT", 24 + c[1], -46); t:SetText(c[2])
        leg.heads[#leg.heads + 1] = t
    end
    local line = W.Texture(leg, "ARTWORK", T.line)
    line:SetPoint("TOPLEFT", 24, -64); line:SetSize(wide, 1)
    leg.list = Kit.List(leg, 24, -65, wide, 32, 13, function(r)
        r.day = Text(r, 14, GREY); r.day:SetPoint("LEFT", 8, 0)
        r.text = Text(r, 15, WHITE, "LEFT", 512); r.text:SetPoint("LEFT", 118, 0)
        r.level = Text(r, 14, SOFT); r.level:SetPoint("LEFT", 640, 0)
        r.zone = Text(r, 14, SOFT, "LEFT", 164); r.zone:SetPoint("LEFT", 700, 0)
        r.Tip = function(s, m)
            if not s.text:IsTruncated() then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(m.text, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end, function(r, m)
        r.day:SetText(Day(m.at))
        r.text:SetText(Named(m))
        r.level:SetText(m.level and tostring(m.level) or "")
        r.zone:SetText(m.zone or "")
    end)
    leg.ach = NB.Ach.List(leg, 24, -65, wide, 32, 13)
    leg.none = Text(leg, 14, GREY, "LEFT", wide - 20)
    leg.none:SetPoint("TOPLEFT", 32, -78)
    leg.none:SetWordWrap(true)
    leg.open = Button(leg, 170, "Edit in the Notebook", false, function() NB.Open("highlights") end)
    leg.open:SetPoint("BOTTOMLEFT", 24, 14)
    leg.Repaint = PaintLegacy
    leg:SetScript("OnShow", PaintLegacy)
end
local function AddLegacyTab()
    local f = LegacyFrame()
    if not f or leg or not NB.on or NB.db.opts.legacyTab == false then return end
    BuildLegacy(f)
    local tab = CreateFrame("Frame", "CysUILegacyHighlightsTab", f, "LargeSideTabButtonTemplate")
    tab.tooltipText = "Highlights"
    tab.Icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
    tab:SetFillToInterior(true)
    local last = f.Tabs and f.Tabs[#f.Tabs]
    if last then tab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2) else tab:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -240) end
    NB.legacyTab = tab
    tab:SetCustomOnMouseUpHandler(function(_, button, inside)
        if button == "LeftButton" and inside then leg:Show(); PaintLegacyTabs() end
    end)
    local function Away() if leg:IsShown() then leg:Hide(); PaintLegacyTabs() end end
    if f.SelectPage then hooksecurefunc(f, "SelectPage", Away) end -- another tab, or a challenge opened from a link
    f:HookScript("OnHide", Away)
    tab:SetChecked(false)
    if CUI.Skins and CUI.Skins.LegacyTabs then CUI.Skins.LegacyTabs() end
end
function NB.StartLegacy() -- the window is made by a Blizzard addon that loads when you first open it
    if LegacyFrame() then AddLegacyTab() return end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_LOADED")
    ev:SetScript("OnEvent", function(s, _, name)
        if name ~= "Blizzard_LegacySystem" then return end
        s:UnregisterAllEvents()
        AddLegacyTab()
    end)
end
