local ADDON, A = ...
local cache, warned, serial = {}, {}, 0
local pendingDeath, recapID, recapAt = false, nil, nil
A.stats = { restricted = 0, errors = 0, personal = 0, shared = 0, unknownVictims = 0,
    raceReadable = 0, raceUnavailable = 0, partyEvents = 0, sharedEvents = 0,
    deaths = 0, revengeArmed = 0, matchEvents = 0 }

function A.Log(message)
    print("|cffd9ad54Forever PvP Announcer:|r " .. message)
end

function A.WarnOnce(key, message)
    if warned[key] then return end
    warned[key] = true
    A.Log(message)
end

function A.Read(value)
    if (issecretvalue and issecretvalue(value)) or
        (type(value) == "table" and ((issecrettable and issecrettable(value))
            or (canaccesstable and not canaccesstable(value)))) then
        A.stats.restricted = A.stats.restricted + 1
        return nil
    end
    return value
end

local function Pack(...)
    return { n = select("#", ...), ... }
end

function A.Call(name, fn, ...)
    if type(fn) ~= "function" then
        A.WarnOnce(name, name .. " is unavailable in this client.")
        return nil
    end
    local values = Pack(pcall(fn, ...))
    if not values[1] then
        A.stats.errors = A.stats.errors + 1
        A.WarnOnce(name, name .. " failed; use /fpva status for diagnostic counts.")
        return nil
    end
    for i = 2, values.n do values[i] = A.Read(values[i]) end
    return unpack(values, 2, values.n)
end

local function PlayerGUID(value)
    return type(value) == "string" and value:match("^Player%-") and value or nil
end

local function Context()
    local inside, kind = A.Call("IsInInstance", IsInInstance)
    if inside == nil then return "unknown" end
    if inside and kind == "pvp" then return "battleground" end
    return inside and "other" or "world"
end

local function Difficulty(level, unit)
    if level == -1 then return "skull" end
    if type(level) ~= "number" or level <= 0 then return nil end
    local mine = A.Call("UnitLevel", UnitLevel, "player")
    if type(mine) ~= "number" or mine <= 0 then return nil end
    if level >= mine + 5 then return "red" end
    -- Ask the client rather than deriving a quest/XP grey threshold for PvP.
    if unit and A.Call("UnitIsTrivial", UnitIsTrivial, unit) == true then return "grey" end
    return "other"
end

function A.Observe(unit)
    unit = A.Read(unit)
    if type(unit) ~= "string" then return nil end
    if A.Call("UnitIsPlayer", UnitIsPlayer, unit) ~= true
        or A.Call("UnitCanAttack", UnitCanAttack, "player", unit) ~= true then return nil end
    local guid = PlayerGUID(A.Call("UnitGUID", UnitGUID, unit))
    if not guid then return nil end
    local _, _, raceID = A.Call("UnitRace", UnitRace, unit)
    local level = A.Call("UnitLevel", UnitLevel, unit)
    local name, surname = A.Call("UnitName", UnitName, unit)
    local _, class = A.Call("UnitClass", UnitClass, unit)
    local grouped = A.Call("UnitInAnyGroup", UnitInAnyGroup, unit)
    local fullName = type(name) == "string" and name or nil
    if fullName and type(surname) == "string" and surname ~= "" then
        fullName = fullName .. " " .. surname
    end
    local info = { guid = guid, level = level, raceID = raceID,
        name = fullName, shortName = name, class = class, grouped = grouped,
        difficulty = Difficulty(level, unit), seenAt = GetTime() }
    cache[guid] = info
    if type(raceID) == "number" then
        A.stats.raceReadable = A.stats.raceReadable + 1
    else
        A.stats.raceUnavailable = A.stats.raceUnavailable + 1
    end
    return info
end

local function Victim(guid)
    local info = cache[guid]
    if info and GetTime() - info.seenAt <= 120 then return info end
    -- A readable GUID proves identity, but not the missing level or race.
    return { guid = guid }
end

local function Refresh()
    A.Observe("target")
    A.Observe("focus")
    A.Observe("mouseover")
end

local function PruneCache()
    local now = GetTime()
    for guid, info in pairs(cache) do
        if now - info.seenAt > 120 then cache[guid] = nil end
    end
end

local function PersonalKill(attacker, target)
    A.stats.partyEvents = A.stats.partyEvents + 1
    A.Diagnostic("personal-ingress", { credit = A.db.options.credit })
    attacker, target = A.Read(attacker), A.Read(target)
    if not PlayerGUID(target) or type(attacker) ~= "string" then
        A.Diagnostic("personal-rejected", { reason = "unreadable-or-nonplayer" })
        return
    end
    local me = A.Call("UnitGUID", UnitGUID, "player")
    local pet = A.Call("UnitGUID", UnitGUID, "pet")
    if attacker ~= me and (not pet or attacker ~= pet) then
        A.Diagnostic("personal-rejected", { reason = "not-player-or-pet" })
        return
    end
    local info = A.Observe("target")
    if not info or info.guid ~= target then info = Victim(target) end
    A.stats.personal = A.stats.personal + 1
    if A.db.options.credit == "personal" then
        A.Announce(A.engine:Kill(info, GetTime(), Context()))
    elseif info.difficulty == "grey" then
        -- No-honor ganks have no honorable-kill event. They never enter the shared-credit chain.
        A.Announce(A.engine:Kill(info, GetTime(), Context(), false))
    else
        A.Diagnostic("personal-rejected", { reason = "shared-mode-nongrey" })
    end
end

local function SharedKill(unit)
    A.stats.sharedEvents = A.stats.sharedEvents + 1
    A.Diagnostic("shared-ingress", { credit = A.db.options.credit, chain = A.db.session.chain,
        lastKill = A.db.session.lastKill })
    if A.db.options.credit ~= "shared" then
        A.Diagnostic("shared-rejected", { reason = "personal-mode" })
        return
    end
    unit = A.Read(unit)
    local info
    if type(unit) == "string" and unit ~= "player" then
        local player = A.Call("UnitGUID", UnitGUID, "player")
        local guid = A.Call("UnitGUID", UnitGUID, unit)
        if guid and guid == player then
            info = nil
        elseif A.Call("UnitIsFriend", UnitIsFriend, "player", unit) == true then
            A.Diagnostic("shared-rejected", { reason = "friendly-unit" })
            return
        elseif A.Call("UnitIsDeadOrGhost", UnitIsDeadOrGhost, unit) == true then
            info = A.Observe(unit)
        end
    end
    -- The documented payload does not promise a victim. Never substitute the current target.
    if not info then
        A.stats.unknownVictims = A.stats.unknownVictims + 1
        A.WarnOnce("victim", "Shared credit has no readable victim; skipping race, level and revenge for it.")
    end
    A.stats.shared = A.stats.shared + 1
    A.Diagnostic("shared-victim", { known = info ~= nil })
    A.Announce(A.engine:Kill(info, GetTime(), Context()))
end

local function RecapPlayer(hit)
    local rawGUID = A.Read(hit.sourceGUID)
    if rawGUID ~= nil then return PlayerGUID(rawGUID) end
    local name = A.Read(hit.sourceName)
    if type(name) ~= "string" or name == "" then return nil end
    local found
    for guid, info in pairs(cache) do
        if GetTime() - info.seenAt <= 120 and (info.name == name or info.shortName == name) then
            if found and found ~= guid then return nil end
            found = guid
        end
    end
    return found
end

local function ResolveDeath(id, deathSerial)
    if deathSerial ~= serial or not pendingDeath then return end
    local events = A.Call("C_DeathRecap.GetRecapEvents",
        C_DeathRecap and C_DeathRecap.GetRecapEvents, id)
    if type(events) ~= "table" then return end
    for _, hit in ipairs(events) do
        hit = A.Read(hit)
        if type(hit) == "table" then
            local overkill = A.Read(hit.overkill)
            local deadly = A.Read(hit.isDeadly)
            if deadly == true or (type(overkill) == "number" and overkill >= 0) then
                local guid = RecapPlayer(hit)
                if guid then
                    A.engine:Death(guid)
                    pendingDeath = false
                    A.stats.revengeArmed = A.stats.revengeArmed + 1
                    if A.db.options.debug then A.Log("Revenge armed from this death's lethal recap hit.") end
                    return
                end
            end
        end
    end
end

local function Death()
    A.stats.deaths = A.stats.deaths + 1
    serial, pendingDeath = serial + 1, true
    A.engine:Death()
    local current = serial
    local id = recapAt and GetTime() - recapAt <= 1 and recapID or nil
    if id then ResolveDeath(id, current) end
    C_Timer.After(1.5, function()
        if current == serial and pendingDeath and recapID then ResolveDeath(recapID, current) end
    end)
    C_Timer.After(3, function()
        if current == serial and pendingDeath and recapID then ResolveDeath(recapID, current) end
        if current == serial and pendingDeath then
            A.WarnOnce("death", "Revenge needs a readable lethal player in this death's recap; no killer guessed.")
        end
    end)
    if not id then recapID, recapAt = nil, nil end
end

local function MatchResult()
    if Context() ~= "battleground" then return end
    local winner = A.Call("GetBattlefieldWinner", GetBattlefieldWinner)
    if winner == nil then return end
    local team = A.Call("GetBattlefieldArenaFaction", GetBattlefieldArenaFaction)
    if team ~= 0 and team ~= 1 then
        A.WarnOnce("team", "Battleground team unreadable; skipping victory announcement.")
        return
    end
    A.Announce(A.engine:Finish(winner, team, "battleground"))
end

local function World(initial, reload)
    A.Diagnostic("world", { initial = initial, reload = reload, chain = A.db.session.chain,
        lastKill = A.db.session.lastKill })
    if initial then
        A.db.session = A.NewSession()
        A.engine = A.NewEngine(A.db.options, A.db.session)
    end
    cache = {}
    A.StopAudio()
    local _, _, _, _, _, _, _, mapID = A.Call("GetInstanceInfo", GetInstanceInfo)
    A.currentMapID = mapID
    A.Announce(A.engine:Enter(Context(), mapID, initial, reload))
    if reload or initial then
        local winner = Context() == "battleground" and A.Call("GetBattlefieldWinner", GetBattlefieldWinner)
        if winner == 0 or winner == 1 or winner == 255 then A.db.session.resultSeen = true end
    end
    Refresh()
end

local function Merge(target, defaults)
    for key, value in pairs(defaults) do
        local existing = type(target[key]) == type(value)
        if type(target[key]) ~= type(value) then
            if target[key] ~= nil then A.Log("Reset invalid setting: " .. key) end
            target[key] = type(value) == "table" and {} or value
        end
        if type(value) == "table" and (not existing or (key ~= "pool" and key ~= "battlegrounds")) then
            Merge(target[key], value)
        end
    end
end

local function Status()
    A.Log("EXPERIMENTAL; credit=" .. A.db.options.credit .. "; context=" .. Context()
        .. "; map=" .. tostring(A.currentMapID) .. "; window=" .. A.db.options.interval .. "s")
    for key, value in pairs(A.stats) do A.Log(key .. "=" .. value) end
    A.Log("Race probe: " .. (A.lastProbe or "not run; target an enemy and use /fpva probe"))
end

local function Probe()
    local info = A.Observe("target")
    A.lastProbe = info and ("raceID=" .. tostring(info.raceID) .. "; level=" .. tostring(info.level)
        .. "; difficulty=" .. tostring(info.difficulty) .. "; class=" .. tostring(info.class)
        .. "; grouped=" .. tostring(info.grouped)) or "enemy identity unavailable/restricted"
    A.Log(A.lastProbe)
end

local function Initialize()
    if type(ForeverPvPAnnouncerDB) ~= "table" then ForeverPvPAnnouncerDB = {} end
    A.db = ForeverPvPAnnouncerDB
    Merge(A.db, { options = A.Defaults(), session = A.NewSession() })
    local options = A.db.options
    if not A.db.eventWiringVersion then
        options.credit = "personal"
        for id, voice in pairs(A.Defaults().battlegrounds) do
            if options.battlegrounds[id] == nil then options.battlegrounds[id] = voice end
        end
        A.db.session.chain, A.db.session.lastKill = 0, nil
        A.db.eventWiringVersion = 1
        A.Log("Event test build: using your/pet killing blows for reliable victim attribution. Shared credit remains optional.")
    end
    if options.credit ~= "personal" and options.credit ~= "shared" then
        A.Log("Reset invalid kill-credit mode."); options.credit = "personal"
    end
    if options.interval < 0.1 or options.interval > 300 or options.interval ~= options.interval then
        A.Log("Reset invalid multikill window."); options.interval = 2
    end
    if options.channel ~= "Dialog" and options.channel ~= "Master" then
        A.Log("Reset invalid audio channel."); options.channel = "Dialog"
    end
    local defaults = A.Defaults()
    local function RestoreRemovedVoice(container, key, fallback)
        if A.IsRemovedVoice(container[key]) then
            container[key] = fallback
            A.Log("Removed retired audio selection: " .. tostring(key) .. ". Using its default voice.")
        end
    end
    RestoreRemovedVoice(options, "doubleVoice", defaults.doubleVoice)
    RestoreRemovedVoice(options, "tripleVoice", defaults.tripleVoice)
    for count in pairs(options.ladder) do
        RestoreRemovedVoice(options.ladder, count, defaults.ladder[count])
    end
    for id in pairs(options.battlegrounds) do
        RestoreRemovedVoice(options.battlegrounds, id, defaults.battlegrounds[id])
    end
    for _, definition in ipairs(A.RULES) do
        local rule = options.rules[definition.key]
        RestoreRemovedVoice(rule, "voice", definition.file)
        if rule.scope ~= "both" and rule.scope ~= "world" and rule.scope ~= "battleground" then
            A.Log("Reset invalid announcement scope."); rule.scope = "both"
        end
        for index = #rule.pool, 1, -1 do
            if not A.VoicePath(rule.pool[index]) then
                A.Log("Removed invalid voice from " .. definition.key .. " pool.")
                table.remove(rule.pool, index)
            end
        end
    end
    A.InitSoundboard()
    A.InitDiagnostics()
    A.engine = A.NewEngine(options, A.db.session)
    A.Diagnostic("initialize", { chain = A.db.session.chain, lastKill = A.db.session.lastKill })
    A.BuildSettings()
    A.BuildDiagnosticsUI()
    SLASH_FOREVERPVPANNOUNCER1 = "/fpva"
    SlashCmdList.FOREVERPVPANNOUNCER = function(command)
        command = command:match("^%s*(.-)%s*$")
        if command == "status" then Status()
        elseif command == "probe" then Probe()
        elseif command == "stop" then A.StopAudio()
        elseif command == "report" then A.CaptureReport()
        elseif command == "test" then
            A.Announce({ { key = "multikill", count = 2 } })
        else A.OpenSettings() end
    end
    A.Log("Experimental addon loaded. /fpva settings; /fpva probe for the race spike.")
end

A.frame = CreateFrame("Frame")
A.frame:RegisterEvent("ADDON_LOADED")
A.frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        Initialize()
        for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "PARTY_KILL", "PLAYER_PVP_KILLS_CHANGED",
            "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UPDATE_MOUSEOVER_UNIT",
            "NAME_PLATE_UNIT_ADDED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "CHAT_MSG_SYSTEM",
            "PLAYER_ALIVE", "PLAYER_UNGHOST", "UPDATE_BATTLEFIELD_SCORE", "PVP_MATCH_COMPLETE" }) do
            A.frame:RegisterEvent(name)
        end
        A.frame:UnregisterEvent("ADDON_LOADED")
        return
    end
    if not A.db then return end
    if event == "PLAYER_ENTERING_WORLD" then World(...)
    elseif event == "PARTY_KILL" then PersonalKill(...)
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then SharedKill(...)
    elseif event == "PLAYER_DEAD" then Death()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        serial, pendingDeath, recapID, recapAt = serial + 1, false, nil, nil
    elseif event == "UPDATE_BATTLEFIELD_SCORE" or event == "PVP_MATCH_COMPLETE" then
        A.stats.matchEvents = A.stats.matchEvents + 1
        MatchResult()
    elseif event == "CHAT_MSG_SYSTEM" then
        local message = A.Read(...)
        if type(message) == "string" then
            local id = message:match("|Hdeath:(%d+)|h")
            if id then
                recapID, recapAt = tonumber(id), GetTime()
                if pendingDeath then ResolveDeath(recapID, serial) end
            end
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then A.Observe(...)
    else
        PruneCache()
        Refresh()
    end
end)
