local _, A = ...

local function Label(parent, text, x, y, width, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", x, y)
    label:SetWidth(width or 770)
    label:SetJustifyH("LEFT")
    label:SetText(text)
    return label
end

local function Button(parent, text, x, y, width, click)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetPoint("TOPLEFT", x, y)
    button:SetText(text)
    button:SetScript("OnClick", click)
    return button
end

local function Check(parent, text, x, y, read, write)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetPoint("TOPLEFT", x, y)
    check:SetSize(26, 26)
    Label(check, text, 30, -7, 170)
    check:SetScript("OnShow", function(self) self:SetChecked(read()) end)
    check:SetScript("OnClick", function(self) write(self:GetChecked() == true) end)
    return check
end

local function Edit(parent, x, y, width, read, save)
    local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    edit:SetSize(width, 24)
    edit:SetPoint("TOPLEFT", x, y)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(260)
    edit:SetScript("OnShow", function(self) self:SetText(tostring(read())) end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(read()))
        self:ClearFocus()
    end)
    edit:SetScript("OnEditFocusLost", function(self)
        if not save(self:GetText()) then self:SetText(tostring(read())) end
    end)
    return edit
end

function A.BuildSettings()
    local frame = CreateFrame("Frame")
    frame.name = "Forever PvP Announcer"
    frame:Hide()
    A.settings = frame
    local options = A.db.options
    local rows, searchText, markedOnly, expanded = {}, "", false, false
    local Refresh

    local header = CreateFrame("Frame", nil, frame)
    header:SetSize(800, 125)
    header:SetPoint("TOPLEFT", 0, 0)
    local function FitHeader()
        local width = frame:GetWidth()
        if width > 0 then header:SetScale(math.min(1, width / 800)) end
    end
    frame:SetScript("OnSizeChanged", FitHeader)
    Label(header, "PvP Soundboard", 16, -16, 480, "GameFontNormalLarge")
    Label(header, "One event per sound. Multiple sounds on an event rotate. Remove later only flags a clip.", 16, -42)
    local summary = Label(header, "", 16, -63)
    Button(header, "Stop audio", 510, -12, 120, A.StopAudio)
    Label(header, "Search", 16, -96, 55)
    local search = Edit(header, 80, -89, 280, function() return searchText end, function() return true end)
    search:SetScript("OnTextChanged", function(self)
        searchText = self:GetText():lower()
        if Refresh then Refresh() end
    end)
    local advancedButton = Button(header, "Advanced", 380, -89, 145, function()
        expanded = not expanded
        Refresh()
    end)
    Check(header, "Marked only", 545, -89, function() return markedOnly end, function(value)
        markedOnly = value
        Refresh()
    end)

    local changes = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    changes:SetPoint("TOPLEFT", 16, -125)
    changes:SetPoint("BOTTOMRIGHT", -30, 16)
    local changesContent = CreateFrame("Frame", nil, changes)
    changesContent:SetSize(740, 500)
    changes:SetScrollChild(changesContent)
    local changeText = Label(changesContent, A.CHANGELOG, 0, 0, 720)
    changeText:SetJustifyV("TOP")
    local function FitChanges()
        local width = math.max(100, changes:GetWidth() - 20)
        changeText:SetWidth(width)
        changesContent:SetSize(width, changeText:GetStringHeight() + 24)
    end
    changes:SetScript("OnSizeChanged", FitChanges)
    changes:SetScript("OnShow", FitChanges)
    changes:Hide()
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -125)
    scroll:SetPoint("BOTTOMRIGHT", -30, 16)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(780, 500)
    scroll:SetScrollChild(content)
    local function FitContent()
        local width = scroll:GetWidth()
        if width > 0 then content:SetScale(math.min(1, width / 780)) end
    end
    scroll:SetScript("OnSizeChanged", FitContent)
    scroll:SetScript("OnShow", FitContent)
    local changesButton
    changesButton = Button(header, "Changes", 640, -12, 120, function()
        if changes:IsShown() then
            changes:Hide()
            scroll:Show()
            changesButton:SetText("Changes")
        else
            scroll:Hide()
            changes:Show()
            changesButton:SetText("Soundboard")
        end
    end)

    local assignedHeader = Label(content, "", 0, 0, 770, "GameFontNormal")
    local emptyAssigned = Label(content, "No assigned sounds match this view.", 8, 0)
    local unusedHeader = Label(content, "", 0, 0, 770, "GameFontNormal")
    local emptyUnused = Label(content, "No unused sounds match this view.", 8, 0)
    local advanced = CreateFrame("Frame", nil, content)
    advanced:SetSize(770, 500)

    Check(advanced, "Enable announcements", 0, 0, function() return options.enabled end, function(on)
        options.enabled = on; A.StopAudio(); Refresh()
    end)
    Check(advanced, "Debug announcement log", 330, 0, function() return options.debug end,
        function(on) options.debug = on end)
    Label(advanced, "Kill credit", 8, -43, 170)
    local credit
    local function CreditLabel()
        credit:SetText(options.credit == "shared" and "Shared honorable credit" or "My / pet killing blows")
    end
    credit = Button(advanced, "", 225, -36, 250, function()
        options.credit = options.credit == "shared" and "personal" or "shared"
        A.db.session.chain, A.db.session.lastKill = 0, nil
        A.StopAudio()
        CreditLabel()
    end)
    credit:SetScript("OnShow", CreditLabel)
    Label(advanced, "Multikill window (seconds)", 8, -80, 200)
    Edit(advanced, 225, -73, 80, function() return options.interval end, function(text)
        local value = tonumber(text)
        if not value or value < 0.1 or value > 300 then
            A.Log("Multikill window must be between 0.1 and 300 seconds.")
            return false
        end
        options.interval = value
        A.db.session.chain, A.db.session.lastKill = 0, nil
        return true
    end)
    local channel
    channel = Button(advanced, "", 480, -73, 280, function()
        options.channel = options.channel == "Dialog" and "Master" or "Dialog"
        channel:SetText("Audio channel: " .. options.channel)
    end)
    channel:SetScript("OnShow", function() channel:SetText("Audio channel: " .. options.channel) end)
    Label(advanced, "Event enabled / scope. Chain lengths share the Multikill controls.", 8, -115)
    local scopes = { both = "world", world = "battleground", battleground = "both" }
    for index, definition in ipairs(A.RULES) do
        local key, rule = definition.key, options.rules[definition.key]
        local y = -140 - (index - 1) * 32
        Check(advanced, key == "multikill" and "Multikill" or definition.label, 0, y,
            function() return rule.enabled end, function(on)
                rule.enabled = on; A.StopAudio(); Refresh()
            end)
        local scope
        scope = Button(advanced, "", 330, y, 150, function()
            rule.scope = scopes[rule.scope]
            scope:SetText(rule.scope)
        end)
        scope:SetScript("OnShow", function() scope:SetText(rule.scope) end)
    end
    Label(advanced, "Add a battleground-specific entry event (map ID from /fpva status):", 8, -411)
    local mapBox = Edit(advanced, 15, -439, 100, function() return A.currentMapID or "" end,
        function() return true end)
    Button(advanced, "Add map event", 140, -439, 170, function()
        if A.AddMapEvent(mapBox:GetText()) then
            A.Log("Battleground entry event added to the sound assignment menu.")
            Refresh()
        end
    end)
    Label(advanced, "Race overrides still take priority. Empty events are quiet; empty map events use the fallback entry.", 8, -477)

    local function EventLabel(eventID)
        local event = A.EventDefinition(eventID)
        if not event then return "Unassigned" end
        local enabled = options.enabled and options.rules[event.rule].enabled
        return event.label .. (enabled and "" or " [off]")
    end

    local function CreateRow(voice)
        local row = CreateFrame("Frame", nil, content)
        row:SetSize(770, 32)
        Label(row, A.SoundLabel(voice), 8, -7, 270)
        Button(row, "Preview", 285, 0, 80, function() A.PreviewSound(voice) end)
        row.assignment = Button(row, "", 380, 0, 250, function(self)
            if not MenuUtil or type(MenuUtil.CreateContextMenu) ~= "function" then
                A.Log("Sound assignment menus are unavailable in this client.")
                return
            end
            MenuUtil.CreateContextMenu(self, function(_, menu)
                menu:CreateRadio("Unassigned", function() return options.assignments[voice] == nil end, function()
                    A.AssignSound(voice, nil); Refresh()
                end)
                for _, definition in ipairs(A.SoundEvents()) do
                    local eventID = definition.id
                    menu:CreateRadio(definition.label, function() return options.assignments[voice] == eventID end,
                        function() A.AssignSound(voice, eventID); Refresh() end)
                end
            end)
        end)
        row.mark = Check(row, "Remove later", 640, 0, function() return options.removalMarks[voice] == true end,
            function(on) A.MarkSound(voice, on); Refresh() end)
        rows[voice] = row
        return row
    end

    Refresh = function()
        local assigned, unused, marked = {}, {}, 0
        local ranks = {}
        for index, event in ipairs(A.SoundEvents()) do ranks[event.id] = index end
        for _, row in pairs(rows) do row:Hide() end
        for _, voice in ipairs(A.AllSounds()) do
            local eventID = options.assignments[voice]
            local isMarked = options.removalMarks[voice] == true
            if isMarked then marked = marked + 1 end
            local searchIn = (A.SoundLabel(voice) .. " " .. EventLabel(eventID)):lower()
            if (not markedOnly or isMarked) and searchIn:find(searchText, 1, true) then
                local list = eventID and assigned or unused
                list[#list + 1] = voice
            end
        end
        table.sort(assigned, function(a, b)
            local first, second = ranks[options.assignments[a]], ranks[options.assignments[b]]
            if first ~= second then return first < second end
            return a < b
        end)
        local count = 0
        for _ in pairs(options.assignments) do count = count + 1 end
        summary:SetText(count .. " assigned / " .. (#A.AllSounds() - count) .. " unused / " .. marked
            .. " marked for later removal")
        advancedButton:SetText(expanded and "Hide advanced" or "Advanced")
        local y = 0
        assignedHeader:ClearAllPoints()
        assignedHeader:SetPoint("TOPLEFT", 0, y)
        assignedHeader:SetText("Assigned sounds - grouped by event (" .. #assigned .. ")")
        y = y - 30
        local function Place(voice)
            local row = rows[voice] or CreateRow(voice)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, y)
            row.assignment:SetText(EventLabel(options.assignments[voice]))
            row.mark:SetChecked(options.removalMarks[voice] == true)
            row:Show()
            y = y - 34
        end
        emptyAssigned:Hide()
        if #assigned == 0 then
            emptyAssigned:ClearAllPoints(); emptyAssigned:SetPoint("TOPLEFT", 8, y)
            emptyAssigned:Show(); y = y - 30
        end
        for _, voice in ipairs(assigned) do Place(voice) end
        advanced:Hide()
        if expanded then
            y = y - 15
            advanced:ClearAllPoints(); advanced:SetPoint("TOPLEFT", 0, y)
            advanced:Show(); y = y - 515
        end
        y = y - 20
        unusedHeader:ClearAllPoints()
        unusedHeader:SetPoint("TOPLEFT", 0, y)
        unusedHeader:SetText("Unused sounds - preview, then assign an event (" .. #unused .. ")")
        y = y - 30
        emptyUnused:Hide()
        if #unused == 0 then
            emptyUnused:ClearAllPoints(); emptyUnused:SetPoint("TOPLEFT", 8, y)
            emptyUnused:Show(); y = y - 30
        end
        for _, voice in ipairs(unused) do Place(voice) end
        content:SetSize(780, -y + 20)
    end
    frame:SetScript("OnShow", function() FitHeader(); Refresh() end)
    Refresh()
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local category = Settings.RegisterCanvasLayoutCategory(frame, frame.name)
        Settings.RegisterAddOnCategory(category)
        A.settingsCategory = category
    else A.Log("Native addon settings API unavailable; announcer options could not be registered.") end
end

function A.OpenSettings()
    if not A.settingsCategory or not Settings or type(Settings.OpenToCategory) ~= "function" then
        A.Log("Native addon settings are unavailable in this client.")
        return
    end
    A.Call("Settings.OpenToCategory", Settings.OpenToCategory, A.settingsCategory:GetID())
end
