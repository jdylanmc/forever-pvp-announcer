local _, A = ...

A.RULES = {
    { key = "gank", label = "Grey-level gank", file = "gank.mp3" },
    { key = "multikill", label = "Multikill / four-kill voice", file = "multi.mp3" },
    { key = "giant", label = "Red/skull enemy", file = "giant.mp3" },
    { key = "revenge", label = "Session revenge", file = "revenge.mp3" },
    { key = "undead", label = "Undead kill (race spike)", file = "undead.mp3" },
    { key = "tauren", label = "Tauren kill (race spike)", file = "tauren.mp3" },
    { key = "battleground", label = "Battleground entry", file = "battleground.mp3" },
    { key = "victory", label = "Battleground victory", file = "good-game.mp3" },
}

function A.Defaults()
    local options = { enabled = true, credit = "personal", interval = 2, channel = "Dialog",
        doubleVoice = "double.mp3", tripleVoice = "triple.mp3", rules = {},
        ladder = { ["5"] = "killtacular.mp3", ["6"] = "killtrocity.mp3",
            ["7"] = "killimanjaro.mp3", ["8"] = "killtastrophe.mp3" },
        battlegrounds = { ["489"] = "warsong.mp3", ["529"] = "arathi.mp3" } }
    for _, rule in ipairs(A.RULES) do
        options.rules[rule.key] = { enabled = true, scope = "both", voice = rule.file,
            rotate = false, pool = {} }
    end
    options.rules.giant.rotate = true
    options.rules.giant.pool = { "giant.mp3", "score-one-for-the-big-guy.mp3" }
    return options
end

function A.NewSession()
    return { revenge = {}, chain = 0 }
end

function A.Allowed(options, key, context)
    local rule = options.rules[key]
    return options.enabled and rule and rule.enabled
        and (context == "world" or context == "battleground")
        and (rule.scope == "both" or rule.scope == context)
end

local function HasRaceSound(options, race)
    if not options.assignments then return true end
    for _, eventID in pairs(options.assignments) do
        if eventID == race then return true end
    end
    return false
end

function A.NewEngine(options, session)
    local engine = { options = options, session = session }

    function engine:Death(killerGUID)
        self.session.chain, self.session.lastKill = 0, nil
        if killerGUID then self.session.revenge[killerGUID] = true end
    end

    function engine:Kill(victim, now, context, countChain)
        victim = victim or {}
        local previous = self.session.lastKill
        local chainAllowed = countChain ~= false and A.Allowed(self.options, "multikill", context)
        A.Diagnostic("kill-input", { previous = previous, chain = self.session.chain,
            interval = self.options.interval, context = context, accepted = chainAllowed,
            known = victim.guid ~= nil, raceID = victim.raceID, difficulty = victim.difficulty })
        if chainAllowed then
            self.session.chain = previous and now >= previous
                and now - previous <= self.options.interval and self.session.chain + 1 or 1
            self.session.lastKill = now
        elseif countChain ~= false then
            self.session.chain, self.session.lastKill = 0, nil
        end
        A.Diagnostic("kill-chain", { chain = self.session.chain, lastKill = self.session.lastKill })

        local revenge = victim.guid and self.session.revenge[victim.guid]
        if revenge then self.session.revenge[victim.guid] = nil end
        local race = victim.raceID == 5 and "undead" or victim.raceID == 6 and "tauren"
        if race and A.Allowed(self.options, race, context) and HasRaceSound(self.options, race) then
            return { { key = race } }
        end

        local result = {}
        local function Add(key, matches)
            if matches and A.Allowed(self.options, key, context) then
                result[#result + 1] = { key = key }
            end
        end
        Add("revenge", revenge)
        Add("giant", victim.difficulty == "red" or victim.difficulty == "skull")
        Add("gank", victim.difficulty == "grey")
        if chainAllowed and self.session.chain >= 2 then
            result[#result + 1] = { key = "multikill", count = self.session.chain }
        end
        return result
    end

    function engine:Enter(context, mapID, initial, reload)
        local previous = self.session.battleground
        if not reload and (self.session.context ~= context or self.session.mapID ~= mapID) then
            self.session.chain, self.session.lastKill = 0, nil
        end
        self.session.context, self.session.mapID = context, mapID
        if not reload and (initial or previous ~= mapID or context ~= "battleground") then
            self.session.resultSeen = nil
        end
        self.session.battleground = context == "battleground" and mapID or nil
        if initial or reload or not mapID or previous == mapID then return {} end
        if context == "battleground" and A.Allowed(self.options, "battleground", context) then
            return { { key = "battleground", mapID = mapID } }
        end
        return {}
    end

    function engine:Finish(winner, team, context)
        if context ~= "battleground" or (winner ~= 0 and winner ~= 1 and winner ~= 255)
            or (team ~= 0 and team ~= 1) or self.session.resultSeen then return {} end
        self.session.resultSeen = true
        if winner == team and A.Allowed(self.options, "victory", context) then
            return { { key = "victory" } }
        end
        return {}
    end

    return engine
end
