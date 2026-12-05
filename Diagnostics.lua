local ADDON, A = ...
local HISTORY, REPORTS, DESCRIPTION, REPORT_BYTES, PAGE_BYTES = 80, 20, 2000, 48000, 12000
local history, sequence, pending = {}, 0, nil
local reportFrame, description, exportFrame, exportBox, pageLabel
local pages, page, updating = {}, 1, false

local function Read(value)
    if issecretvalue and issecretvalue(value) then return nil end
    if type(value) == "table" and ((issecrettable and issecrettable(value))
        or (canaccesstable and not canaccesstable(value))) then return nil end
    return value
end

local function Scalar(value)
    value = Read(value)
    local kind = type(value)
    if kind == "boolean" then return value end
    if kind == "number" and value == value and math.abs(value) < math.huge then return value end
    if kind == "string" then return value:sub(1, 120) end
end

local function Table(value)
    value = Read(value)
    return type(value) == "table" and value or {}
end

local function Quote(text)
    return '"' .. text:gsub('[%z\1-\31\\"]', function(c)
        if c == '"' then return '\\"' end
        if c == "\\" then return "\\\\" end
        return string.format("\\u%04x", c:byte())
    end) .. '"'
end

local function JSON(value)
    if type(value) == "string" then return Quote(value) end
    if type(value) ~= "table" then return tostring(value) end
    local keys, parts = {}, {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do parts[#parts + 1] = Quote(tostring(key)) .. ":" .. JSON(value[key]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function Fields(source, names)
    local result = {}
    source = Read(source)
    if type(source) ~= "table" then return result end
    for name in names:gmatch("%S+") do result[name] = Scalar(source[name]) end
    return result
end

function A.Diagnostic(kind, values)
    sequence = sequence + 1
    local entry = Fields(values, "chain previous lastKill interval context mapID count accepted reason "
        .. "credit victim known raceID difficulty outcome queued played initial reload voice")
    entry.event, entry.sequence, entry.at = kind, sequence, Scalar(GetTime())
    history[#history + 1] = entry
    if #history > HISTORY then table.remove(history, 1) end
end

function A.DiagnosticVoice(voice)
    voice = Read(voice)
    for _, bundled in ipairs(A.VOICES) do
        if voice == bundled then return bundled end
    end
    return voice and "custom" or nil
end

local function Metadata(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return Scalar(value) end
end

local function Snapshot()
    local options, session = Table(A.db.options), Table(A.db.session)
    local settings = Fields(options, "enabled credit interval channel debug")
    settings.rules, settings.assignments = {}, {}
    for _, definition in ipairs(A.RULES) do
        settings.rules[definition.key] = Fields(Table(options.rules)[definition.key], "enabled scope")
    end
    -- Counts identify quiet/rotating events without exporting custom paths or player identity.
    for _, event in ipairs(A.SOUND_EVENTS) do settings.assignments[event.id] = 0 end
    settings.mapAssignments = 0
    for _, event in pairs(Table(options.assignments)) do
        event = Scalar(event)
        if event and settings.assignments[event] then
            settings.assignments[event] = settings.assignments[event] + 1
        elseif type(event) == "string" and event:match("^battleground:%d+$") then
            settings.mapAssignments = settings.mapAssignments + 1
        end
        settings.bundledAssignments = {}
        for _, voice in ipairs(A.VOICES) do
            local event = Scalar(Table(options.assignments)[voice])
            if type(event) == "string" and (settings.assignments[event] or event:match("^battleground:%d+$")) then
                settings.bundledAssignments[voice] = event
            end
        end
    end
    local state = Fields(session, "chain lastKill context mapID battleground resultSeen")
    state.revengeCount = 0
    for _ in pairs(Table(session.revenge)) do state.revengeCount = state.revengeCount + 1 end
    state.currentMapID = Scalar(A.currentMapID)
    local events = {}
    for index, entry in ipairs(history) do events[string.format("%03d", index)] = entry end
    return JSON({ schema = 1, uptime = Scalar(GetTime()),
        capturedAt = Metadata(GetServerTime) or 0,
        addonVersion = Metadata(C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata,
            ADDON, "Version") or "unavailable",
        clientVersion = Metadata(GetBuildInfo) or "unavailable",
        clientBuild = Metadata(function() local _, build = GetBuildInfo(); return build end) or "unavailable",
        stats = Fields(A.stats, "restricted errors personal shared unknownVictims raceReadable "
            .. "raceUnavailable partyEvents sharedEvents deaths revengeArmed matchEvents"),
        settings = settings, state = state, history = events,
        historyLimit = HISTORY, eventsSeen = sequence })
end

function A.InitDiagnostics()
    local saved = Read(A.db.diagnostics)
    local retained = {}
    if type(saved) == "table" then
        for index = math.max(1, #saved - REPORTS + 1), #saved do
            local text = Read(saved[index])
            if type(text) == "string" and #text <= REPORT_BYTES then retained[#retained + 1] = text end
        end
    end
    A.db.diagnostics = retained
end

function A.CaptureReport()
    if pending then
        reportFrame:Show()
        A.Log("A report is already pending. Save or Cancel it before capturing another.")
        return
    end
    pending = Snapshot()
    description:SetText("")
    reportFrame:Show()
    description:SetFocus()
end

local function Save()
    if not pending then return end
    local text = Read(description:GetText())
    if type(text) ~= "string" then A.Log("Description unavailable; report not saved."); return end
    if #text > DESCRIPTION then A.Log("Description exceeds 2000 bytes; shorten it before saving."); return end
    local report = '{"schema":1,"description":' .. Quote(text) .. ',"capture":' .. pending .. '}'
    if #report > REPORT_BYTES then
        A.Log("Report exceeds the 48000-byte safety limit; not saved. Cancel and capture a shorter history.")
        return
    end
    local saved = A.db.diagnostics
    saved[#saved + 1] = report
    if #saved > REPORTS then table.remove(saved, 1) end
    pending = nil
    reportFrame:Hide()
    A.Log("Report saved (" .. #saved .. "/20). Options > Export diagnostics to copy; saved on logout/reload.")
end

function A.ExportDiagnostics()
    return "Forever PvP Announcer diagnostics JSONL v1\n"
        .. "Each following line is one complete report; oldest first. Times: Unix capturedAt, client uptime at.\n"
        .. "Limits: newest 20 reports; recent 80 events per capture; description 2000 bytes; report 48000 bytes.\n"
        .. "No chat, combat payloads or player identifiers collected. Description is tester-supplied; review before sharing.\n"
        .. "Reports: " .. #A.db.diagnostics .. "\n" .. table.concat(A.db.diagnostics, "\n")
end

local function ShowPage()
    updating = true
    exportBox:SetText(pages[page])
    updating = false
    pageLabel:SetText("Page " .. page .. "/" .. #pages .. " - copy ALL pages in order (Ctrl+A, Ctrl+C).")
    exportBox:SetFocus()
    exportBox:HighlightText()
end

function A.OpenDiagnosticsExport()
    if #A.db.diagnostics == 0 then
        A.Log("No saved reports. Use /fpva report, describe the issue, then Save.")
        return
    end
    local text, offset = A.ExportDiagnostics(), 1
    pages = {}
    while offset <= #text do
        local last = math.min(offset + PAGE_BYTES - 1, #text)
        -- Keep UTF-8 code points intact when splitting the complete export for native EditBoxes.
        while last < #text and text:byte(last + 1) >= 128 and text:byte(last + 1) < 192 do last = last - 1 end
        pages[#pages + 1] = text:sub(offset, last)
        offset = last + 1
    end
    page = 1
    exportFrame:Show()
    ShowPage()
end

function A.BuildDiagnosticsUI()
    local function Window(title)
        local frame = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
        frame:SetSize(610, 430)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame.TitleText:SetText(title)
        frame:Hide()
        return frame
    end
    local function Label(parent, text, y)
        local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 20, y)
        label:SetWidth(560)
        label:SetJustifyH("LEFT")
        label:SetText(text)
        return label
    end
    local function Button(parent, text, x, fn)
        local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        button:SetSize(130, 24)
        button:SetPoint("BOTTOMLEFT", x, 16)
        button:SetText(text)
        button:SetScript("OnClick", fn)
    end
    local function Box(parent, limit)
        local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 20, -90)
        scroll:SetPoint("BOTTOMRIGHT", -40, 55)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetFontObject(ChatFontNormal)
        box:SetWidth(540)
        box:SetAutoFocus(false)
        box:SetMaxLetters(limit)
        box:SetScript("OnCursorChanged", function(_, _, y, _, height)
            local top, current = -y, scroll:GetVerticalScroll()
            if top < current then scroll:SetVerticalScroll(top)
            elseif top + height > current + scroll:GetHeight() then
                scroll:SetVerticalScroll(top + height - scroll:GetHeight())
            end
        end)
        box:SetScript("OnEscapePressed", function() parent:Hide() end)
        scroll:SetScrollChild(box)
        return box
    end
    reportFrame = Window("Capture tester report")
    Label(reportFrame, "Activity frozen when /fpva report was pressed. Describe what went wrong.\n"
        .. "2000-byte limit (Save rejects longer text). Avoid names or private details.", -38)
    description = Box(reportFrame, 0)
    reportFrame:SetScript("OnHide", function() pending = nil; description:ClearFocus() end)
    Button(reportFrame, "Save report", 20, Save)
    Button(reportFrame, "Cancel", 160, function() reportFrame:Hide() end)
    exportFrame = Window("Export diagnostics")
    pageLabel = Label(exportFrame, "", -38)
    Label(exportFrame, "Copy into a plain-text email. Review your descriptions before sharing.", -62)
    exportBox = Box(exportFrame, 0)
    exportBox:SetScript("OnTextChanged", function()
        if not updating and pages[page] then ShowPage() end
    end)
    exportFrame:SetScript("OnHide", function() exportBox:ClearFocus() end)
    Button(exportFrame, "Previous page", 20, function() page = math.max(1, page - 1); ShowPage() end)
    Button(exportFrame, "Next page", 160, function() page = math.min(#pages, page + 1); ShowPage() end)
    Button(exportFrame, "Close export", 440, function() exportFrame:Hide() end)
end
