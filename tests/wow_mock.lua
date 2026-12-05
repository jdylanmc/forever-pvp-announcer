mock = { now = 0, frames = {}, timers = {}, logs = {}, played = {}, stopped = {},
    units = { player = { guid = "Player-Me", level = 60, player = true },
        pet = { guid = "Pet-Mine" } },
    recaps = {}, context = "world", mapID = 0 }

function print(message) table.insert(mock.logs, message) end
function GetTime() return mock.now end
function issecretvalue(value) return type(value) == "table" and rawget(value, "_secret") == true end
function issecrettable(value) return type(value) == "table" and rawget(value, "_secretTable") == true end
function mock.secret()
    return setmetatable({ _secret = true }, {
        __tostring = function() error("secret stringification") end,
        __eq = function() error("secret comparison") end,
        __lt = function() error("secret ordering") end,
        __concat = function() error("secret concatenation") end,
    })
end
function mock.unit(token) return mock.units[token] or {} end
function UnitGUID(token) return mock.unit(token).guid end
function UnitLevel(token) return mock.unit(token).level end
function UnitIsPlayer(token) return mock.unit(token).player == true end
function UnitCanAttack(_, token) return mock.unit(token).enemy == true end
function UnitIsFriend(_, token) return mock.unit(token).friend == true end
function UnitIsDeadOrGhost(token) return mock.unit(token).dead == true end
function UnitIsTrivial(token) return mock.unit(token).trivial == true end
function UnitRace(token) return "localized race", "race token", mock.unit(token).raceID end
function UnitName(token) return mock.unit(token).name, mock.unit(token).surname end
function UnitClass(token) return "localized class", mock.unit(token).class end
function UnitInAnyGroup(token) return mock.unit(token).grouped end
function GetBattlefieldWinner() return mock.winner end
function GetBattlefieldArenaFaction() return mock.team end
function IsInInstance()
    if mock.context == "battleground" then return true, "pvp" end
    if mock.context == "arena" then return true, "arena" end
    if mock.context == "dungeon" then return true, "party" end
    return false, "none"
end
function GetInstanceInfo() return "Map", "pvp", 0, "", 0, false, false, mock.mapID end
C_DeathRecap = { GetRecapEvents = function(id) return mock.recaps[id] or {} end }
C_Timer = {}
function C_Timer.NewTimer(delay, fn)
    local timer = { at = mock.now + delay, fn = fn }
    function timer:Cancel() self.cancelled = true end
    table.insert(mock.timers, timer)
    return timer
end
function C_Timer.After(delay, fn) C_Timer.NewTimer(delay, fn) end
function mock.advance(seconds)
    local target = mock.now + seconds
    while true do
        local first, index
        for i, timer in ipairs(mock.timers) do
            if not timer.cancelled and timer.at <= target and (not first or timer.at < first.at) then
                first, index = timer, i
            end
        end
        if not first then break end
        table.remove(mock.timers, index)
        mock.now = first.at
        first.fn()
    end
    mock.now = target
end
function PlaySoundFile(path, channel)
    if mock.playError then error("audio API error") end
    if mock.muted then return false end
    table.insert(mock.played, { path = path, channel = channel })
    return true, #mock.played
end
function GetSoundFileDuration() return 0.1 end
function StopSound(handle) table.insert(mock.stopped, handle) end

local Frame = {}
Frame.__index = Frame
local function NewFrame(kind, parent)
    local frame = setmetatable({ kind = kind, parent = parent, children = {}, scripts = {},
        text = "", checked = false }, Frame)
    table.insert(mock.frames, frame)
    if parent then table.insert(parent.children, frame) end
    return frame
end
function Frame:SetPoint(...) self.point = { ... } end
function Frame:ClearAllPoints() self.point = nil end
function Frame:SetSize(...) self.size = { ... } end
function Frame:SetWidth(width) self.width = width end
function Frame:GetWidth() return self.width or (self.size and self.size[1]) or 780 end
function Frame:SetScale(scale) self.scale = scale end
function Frame:SetJustifyH() end
function Frame:SetJustifyV() end
function Frame:GetStringHeight() return #self.text end
function Frame:IsShown() return not self.hidden end
function Frame:SetText(text)
    self.text = text
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function Frame:GetText() return self.text end
function Frame:SetChecked(checked) self.checked = checked end
function Frame:GetChecked() return self.checked end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:RegisterEvent(name) self[name] = true end
function Frame:UnregisterEvent(name) self[name] = nil end
function Frame:Hide()
    self.hidden = true
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Frame:Show()
    self.hidden = false
    if self.scripts.OnShow then self.scripts.OnShow(self) end
    for _, child in ipairs(self.children) do
        if not child.hidden then child:Show() end
    end
end
function Frame:CreateFontString() return NewFrame("FontString", self) end
function Frame:SetMovable() end
function Frame:EnableMouse() end
function Frame:RegisterForDrag() end
function Frame:StartMoving() end
function Frame:StopMovingOrSizing() end
function Frame:SetScrollChild(child) self.scrollChild = child end
function Frame:GetVerticalScroll() return self.verticalScroll or 0 end
function Frame:SetVerticalScroll(offset) self.verticalScroll = offset end
function Frame:GetHeight() return self.height or (self.size and self.size[2]) or 240 end
function Frame:SetAutoFocus() end
function Frame:SetFrameStrata() end
function Frame:SetMultiLine() end
function Frame:SetFontObject() end
function Frame:SetFocus() self.focused = true end
function Frame:HighlightText() self.highlighted = true end
function Frame:SetMaxLetters() end
function Frame:ClearFocus()
    if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end
function Frame:Click()
    if self.kind == "CheckButton" then self.checked = not self.checked end
    if self.scripts.OnClick then self.scripts.OnClick(self) end
end
function CreateFrame(kind, _, parent, template)
    local frame = NewFrame(kind, parent)
    if template == "BasicFrameTemplateWithInset" then
        frame.TitleText = NewFrame("FontString", frame)
    end
    return frame
end
UIParent = NewFrame("Frame")
SlashCmdList = {}
Settings = {}
function Settings.RegisterCanvasLayoutCategory(frame, name)
    local category = { frame = frame, name = name }
    function category:GetID() return 1001 end
    mock.category = category
    return category
end
function Settings.RegisterAddOnCategory(category)
    assert(category == mock.category)
    category.registered = true
end
function Settings.OpenToCategory(id)
    assert(id == mock.category:GetID() and mock.category.registered)
    mock.openCategory = id
    mock.category.frame:Show()
end
MenuUtil = {}
function MenuUtil.CreateContextMenu(owner, generator)
    mock.menu = {}
    local menu = {}
    function menu:CreateRadio(label, selected, callback)
        mock.menu[label] = { selected = selected, callback = callback }
    end
    generator(owner, menu)
end
function mock.choose(label)
    assert(mock.menu[label], "Menu option missing: " .. label)
    mock.menu[label].callback()
end
function mock.row(voice)
    return mock.find("Frame", addon.SoundLabel(addon.CanonicalVoice(voice)))
end
function mock.rowButton(voice, text)
    for _, child in ipairs(mock.row(voice).children) do
        if child.kind == "Button" and child.text == text then return child end
    end
    error("Row button missing: " .. voice .. " / " .. text)
end
function mock.event(name, ...)
    if addon.frame[name] then addon.frame.scripts.OnEvent(addon.frame, name, ...) end
end
function mock.find(kind, text)
    for _, frame in ipairs(mock.frames) do
        if frame.kind == kind and frame.text == text then return frame end
        if frame.kind == kind then
            for _, child in ipairs(frame.children) do
                if child.kind == "FontString" and child.text == text then return frame end
            end
        end
    end
    error("Control not found: " .. kind .. " / " .. text)
end
