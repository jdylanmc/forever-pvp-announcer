local _, A = ...
local PREFIX = "Interface\\AddOns\\ForeverPvPAnnouncer\\Media\\"
local rotations, byEvent, library = {}, {}, {}

A.SOUND_EVENTS = {
    { id = "gank", label = "Grey-level kill", rule = "gank" },
    { id = "undead", label = "Undead kill", rule = "undead" },
    { id = "tauren", label = "Tauren kill", rule = "tauren" },
    { id = "giant", label = "Red/skull enemy kill", rule = "giant" },
    { id = "revenge", label = "Revenge kill", rule = "revenge" },
    { id = "kill2", label = "2-kill chain", rule = "multikill", count = 2 },
    { id = "kill3", label = "3-kill chain", rule = "multikill", count = 3 },
    { id = "multikill", label = "4-kill chain", rule = "multikill", count = 4 },
    { id = "kill5", label = "5-kill chain", rule = "multikill", count = 5 },
    { id = "kill6", label = "6-kill chain", rule = "multikill", count = 6 },
    { id = "kill7", label = "7-kill chain", rule = "multikill", count = 7 },
    { id = "kill8", label = "8+ kill chain", rule = "multikill", count = 8 },
    { id = "battleground", label = "Battleground entry (fallback)", rule = "battleground" },
    { id = "victory", label = "Battleground victory", rule = "victory" },
}

for _, voice in ipairs(A.VOICES) do library[voice:lower()] = voice end

function A.CanonicalVoice(voice)
    if not A.VoicePath(voice) then return nil end
    local name = voice
    if voice:sub(1, #PREFIX):lower() == PREFIX:lower() then name = voice:sub(#PREFIX + 1) end
    return A.VOICE_ALIASES[name:lower()] or library[name:lower()] or voice
end

function A.SoundLabel(voice)
    return (voice:match("([^\\]+)$") or voice):gsub("%.[^.]+$", ""):gsub("[-_]", " ")
end

function A.SoundEvents()
    local events, maps = {}, {}
    for _, event in ipairs(A.SOUND_EVENTS) do events[#events + 1] = event end
    for id in pairs(A.db.options.mapEvents) do maps[#maps + 1] = id end
    table.sort(maps, function(a, b) return tonumber(a) < tonumber(b) end)
    local names = { ["489"] = "Warsong entry", ["529"] = "Arathi entry", ["30"] = "Alterac entry" }
    for _, id in ipairs(maps) do
        events[#events + 1] = { id = "battleground:" .. id,
            label = names[id] or ("Battleground entry: map " .. id), rule = "battleground" }
    end
    return events
end

function A.EventDefinition(id)
    for _, event in ipairs(A.SoundEvents()) do
        if event.id == id then return event end
    end
end

function A.RebuildSoundAssignments()
    byEvent, rotations = {}, {}
    for voice, eventID in pairs(A.db.options.assignments) do
        byEvent[eventID] = byEvent[eventID] or {}
        table.insert(byEvent[eventID], voice)
    end
    for _, sounds in pairs(byEvent) do table.sort(sounds) end
end

function A.InitSoundboard()
    local options = A.db.options
    local migrating = not A.db.soundboardVersion
    for _, key in ipairs({ "assignments", "removalMarks", "mapEvents", "customSounds" }) do
        if type(options[key]) ~= "table" then
            if options[key] ~= nil then A.Log("Reset invalid soundboard setting: " .. key) end
            options[key] = {}
        end
    end
    if migrating then
        local function Import(voice, eventID)
            voice = A.CanonicalVoice(voice)
            if not voice then A.Log("Skipped an invalid legacy voice for " .. eventID); return end
            local previous = options.assignments[voice]
            if not previous then
                options.assignments[voice] = eventID
            -- A map override identical to the entry fallback needs no second assignment.
            elseif previous ~= eventID and not (previous == "battleground" and eventID:match("^battleground:")) then
                A.Log("Soundboard conflict: " .. A.SoundLabel(voice) .. " kept on " .. previous
                    .. "; cannot also assign " .. eventID .. ".")
            end
        end
        for _, event in ipairs(A.SOUND_EVENTS) do
            local rule = options.rules[event.rule]
            if event.count == 2 then Import(options.doubleVoice, event.id)
            elseif event.count == 3 then Import(options.tripleVoice, event.id)
            elseif event.count and event.count >= 5 then Import(options.ladder[tostring(event.count)], event.id)
            elseif rule.rotate and #rule.pool > 0 then
                for _, voice in ipairs(rule.pool) do Import(voice, event.id) end
            else Import(rule.voice, event.id) end
        end
        for id, voice in pairs(options.battlegrounds) do
            options.mapEvents[id] = true
            Import(voice, "battleground:" .. id)
        end
        A.db.soundboardVersion = 1
    end
    for id in pairs(options.mapEvents) do
        if type(id) ~= "string" or not id:match("^%d+$") or tonumber(id) < 1 then
            options.mapEvents[id] = nil
            A.Log("Removed invalid soundboard map ID.")
        end
    end
    local normalized = {}
    for voice, eventID in pairs(options.assignments) do
        local canonical = A.CanonicalVoice(voice)
        if canonical and A.EventDefinition(eventID) then
            if not library[canonical:lower()] then options.customSounds[canonical] = true end
            if normalized[canonical] and normalized[canonical] ~= eventID then
                A.Log("Removed conflicting duplicate sound alias: " .. A.SoundLabel(canonical))
            else normalized[canonical] = eventID end
        else A.Log("Removed invalid or retired soundboard assignment.") end
    end
    options.assignments = normalized
    local marks = {}
    for voice, marked in pairs(options.removalMarks) do
        local canonical = A.CanonicalVoice(voice)
        if canonical and marked == true then marks[canonical] = true end
    end
    options.removalMarks = marks
    local custom = {}
    for voice in pairs(options.customSounds) do
        local canonical = A.CanonicalVoice(voice)
        if canonical and not library[canonical:lower()] then custom[canonical] = true end
    end
    options.customSounds = custom
    A.RebuildSoundAssignments()
end

function A.AllSounds()
    local found, sounds = {}, {}
    local function Add(voice)
        if not found[voice] then found[voice] = true; sounds[#sounds + 1] = voice end
    end
    for _, voice in ipairs(A.VOICES) do Add(voice) end
    for voice in pairs(A.db.options.customSounds) do Add(voice) end
    for voice in pairs(A.db.options.assignments) do Add(voice) end
    for voice in pairs(A.db.options.removalMarks) do Add(voice) end
    table.sort(sounds)
    return sounds
end

function A.AssignSound(voice, eventID)
    voice = A.CanonicalVoice(voice)
    if not voice or (eventID ~= nil and not A.EventDefinition(eventID)) then
        A.Log("Cannot assign that sound or event.")
        return false
    end
    A.db.options.assignments[voice] = eventID
    if not library[voice:lower()] then A.db.options.customSounds[voice] = true end
    A.StopAudio()
    A.RebuildSoundAssignments()
    return true
end

function A.MarkSound(voice, marked)
    voice = A.CanonicalVoice(voice)
    if not voice then A.Log("Cannot mark an invalid or retired sound."); return false end
    A.db.options.removalMarks[voice] = marked and true or nil
    return true
end

function A.AddMapEvent(text)
    local id = tonumber(text)
    if not id or id < 1 or id ~= math.floor(id) or id == math.huge then
        A.Log("Enter a positive integer battleground map ID.")
        return false
    end
    A.db.options.mapEvents[tostring(id)] = true
    return true
end

function A.ResolveBoardVoice(item)
    local eventID = item.key
    if item.key == "multikill" and item.count then
        local count = math.min(item.count, 8)
        eventID = count == 4 and "multikill" or ("kill" .. count)
    elseif item.key == "battleground" then
        local specific = "battleground:" .. tostring(item.mapID)
        if byEvent[specific] then eventID = specific end
    end
    local sounds = byEvent[eventID]
    if not sounds or #sounds == 0 then return nil end
    local index = (rotations[eventID] or 0) % #sounds + 1
    rotations[eventID] = index
    return sounds[index]
end

function A.PreviewSound(voice)
    voice = A.CanonicalVoice(voice)
    if not voice then A.Log("Cannot preview an invalid or retired sound."); return end
    A.StopAudio()
    A.Announce({ { key = "preview", voice = voice } })
end
