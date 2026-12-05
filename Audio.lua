local _, A = ...
local PREFIX = "Interface\\AddOns\\ForeverPvPAnnouncer\\Media\\"
local queue, active, timer, generation = {}, nil, nil, 0

A.REMOVED_VOICES = {
    ["alright-lets-go.mp3"] = true,
    ["alterac.mp3"] = true,
    ["another-clone-bites-the-dust.mp3"] = true,
    ["back-already.mp3"] = true,
    ["destination_moved.mp3"] = true,
    ["hail-to-the-king-baby.mp3"] = true,
    ["here-we-go-again.mp3"] = true,
    ["hey-bug-eyes.mp3"] = true,
    ["hey-watch-it.mp3"] = true,
    ["hey-where-do-you-think-youre-goin.mp3"] = true,
    ["i-aint-got-time-to-bleed.mp3"] = true,
    ["im-all-out.mp3"] = true,
    ["im-ready-for-some-action-now.mp3"] = true,
    ["ive-got-balls-of-fail.mp3"] = true,
    ["let-the-games-begin.mp3"] = true,
    ["maybe-i-spoke-too-soon.mp3"] = true,
    ["new_juggernaut.mp3"] = true,
    ["new_zombie.mp3"] = true,
    ["no-time-to-waste.mp3"] = true,
    ["oh-come-on.mp3"] = true,
    ["okay-now-theyve-gone-too-far.mp3"] = true,
    ["ooh-this-is-heavy-even-for-me.mp3"] = true,
    ["oops-this-sucks.mp3"] = true,
    ["put-that-thing-away.mp3"] = true,
    ["slice_n_dice.mp3"] = true,
    ["stop-eyeballin-me.mp3"] = true,
    ["super-combo.mp3"] = true,
    ["takin-care-of-business-duke-style.mp3"] = true,
    ["theres-no-time.mp3"] = true,
    ["time-to-crash-this-party.mp3"] = true,
    ["uh-oh-i-better-hurry-up.mp3"] = true,
    ["uh-oh-this-is-not-good.mp3"] = true,
    ["whoa-this-is-getting-close.mp3"] = true,
    ["annoying-little-bastards.mp3"] = true,
    ["bitchin.mp3"] = true,
    ["damn-im-good.mp3"] = true,
    ["damn-im-lookin-good.mp3"] = true,
    ["damn-it-to-hell.mp3"] = true,
    ["damn-its-hotter-than-hell-in-here.mp3"] = true,
    ["damn-that-was-annoying.mp3"] = true,
    ["damn-what-a-waste.mp3"] = true,
    ["god-damn-it.mp3"] = true,
    ["great-shit-on-my-boots.mp3"] = true,
    ["hey-asshole.mp3"] = true,
    ["hey-do-the-letters-f-o-mean-anything-to-you.mp3"] = true,
    ["i-came-i-saw-i-kicked-ass.mp3"] = true,
    ["its-ass-kickin-time.mp3"] = true,
    ["looks-like-im-in-a-world-of-shit.mp3"] = true,
    ["looks-like-youre-fucked.mp3"] = true,
    ["now-im-really-pissed-off.mp3"] = true,
    ["ohhh-crap.mp3"] = true,
    ["piece-of-shit.mp3"] = true,
    ["quit-bleedin-pussy.mp3"] = true,
    ["shits-going-south-fast.mp3"] = true,
    ["shut-the-fuck-up.mp3"] = true,
    ["son-of-a-bitch.mp3"] = true,
    ["this-really-pisses-me-off.mp3"] = true,
    ["time-for-the-shit-to-hit-the-fan.mp3"] = true,
    ["welcome-to-earth-bitch.mp3"] = true,
    ["well-it-looks-like-the-crap-has-hit-the-fan.mp3"] = true,
    ["what-a-pussy.mp3"] = true,
    ["what-the-fuck.mp3"] = true,
    ["what-the-hell-was-that.mp3"] = true,
    ["whats-new-pussycat.mp3"] = true,
    ["youre-pissin-me-off.mp3"] = true,
}

function A.IsRemovedVoice(voice)
    if type(voice) ~= "string" then return false end
    local filename = voice:match("([^/\\]+)$")
    return filename and A.REMOVED_VOICES[filename:lower()] == true or false
end

function A.VoicePath(voice)
    if type(voice) ~= "string" or voice == "" then return nil end
    if A.IsRemovedVoice(voice) then return nil end
    local extension = voice:lower():match("%.([%a%d]+)$")
    if extension ~= "mp3" and extension ~= "ogg" then return nil end
    if voice:find("[%c]") or voice:find("..", 1, true) then return nil end
    if voice:find("^Interface\\AddOns\\") then return voice end
    if voice:find("[/\\:]") then return nil end
    return PREFIX .. voice
end

function A.SelectVoice(item)
    if item.voice then return item.voice end
    return A.ResolveBoardVoice(item)
end

function A.StopAudio()
    generation = generation + 1
    queue = {}
    if timer then timer:Cancel(); timer = nil end
    if active and StopSound then StopSound(active, 100) end
    active = nil
end

local function Drain()
    if timer or #queue == 0 then return end
    local item = table.remove(queue, 1)
    local voice = A.SelectVoice(item)
    A.Diagnostic("voice-selection", { outcome = item.key, count = item.count, accepted = voice ~= nil,
        voice = A.DiagnosticVoice(voice) })
    if not voice then Drain(); return end
    local path = A.VoicePath(voice)
    if not path then
        A.Log("Invalid voice path for " .. item.key .. ". Use an MP3/OGG filename or Interface\\AddOns\\... path.")
        Drain()
        return
    end
    local played, handle = A.Call("PlaySoundFile", PlaySoundFile, path, A.db.options.channel)
    A.Diagnostic("playback", { outcome = item.key, count = item.count, played = played == true })
    if not played then
        A.Log("Could not play " .. path .. ". Check the file, channel volume, and /reload.")
        Drain()
        return
    end
    active = handle
    local duration = A.Call("GetSoundFileDuration", GetSoundFileDuration, path)
    if type(duration) ~= "number" or duration <= 0 then
        duration = 3
        A.WarnOnce("duration", "Audio duration unavailable; using a 3-second queue slot.")
    end
    local current = generation
    timer = C_Timer.NewTimer(duration + 0.05, function()
        if current ~= generation then return end
        timer, active = nil, nil
        Drain()
    end)
end

function A.Announce(items)
    if #items == 0 then A.Diagnostic("decision", { reason = "no-announcement" }) end
    for _, item in ipairs(items) do
        A.Diagnostic("decision", { outcome = item.key, count = item.count, queued = #queue,
            accepted = #queue < 20 })
        if #queue >= 20 then
            A.WarnOnce("queue", "Voice queue full; dropping new announcements until it drains.")
            break
        end
        queue[#queue + 1] = item
        if A.db.options.debug then
            A.Log("Announcement: " .. item.key .. (item.count and (" x" .. item.count) or ""))
        end
    end
    Drain()
end
