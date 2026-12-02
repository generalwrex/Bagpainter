-- MortarStack by generalwrex. Created 2026-11-30.
-- Read the LICENSE file before using any of this code.
--
-- Version: tells players when a newer copy of an addon is out, by hearing other players' versions.
-- Standalone (no Net): for addons that share nothing else. The only message is
--   V|1.2.3
-- (the same "V" Net uses, so an addon can move to Net later and still hear older copies).
--
-- Where it's heard: a hidden public channel (everyone with the addon, all four rulesets), plus your
-- guild and group. Your version is sent once after login. When someone with an older copy says
-- theirs, one player with a newer copy answers (after a random wait, and nobody answers if
-- someone already did), so the channel stays quiet. Nothing is sent in combat.
--
--   local version = MortarStack:Get("Version").New({
--       prefix = "MyAddon",                       -- addon message prefix (max 16 characters)
--       channel = "MyAddonNet",                   -- the hidden channel's name
--       name = "My Addon", version = "1.2.3",     -- shown in the notice
--       enabled = function() return db.versionCheck end,  -- off: leaves the channel, sends nothing
--       print = Print, safely = Safely,           -- optional
--       onNewer = function(newVersion) end,       -- optional, after the chat notice
--       notice = "A newer %s is out: %s (you have %s).", -- optional, translated text
--   })
--   version.Start()          -- once, after saved variables load
--   version.Update()         -- after the setting changes (joins or leaves the channel)
--   version.Newest()         -- the newest version heard (or nil), version.Heard() = { [sender] = version }
--   version.Stats()          -- { versions = { ["1.2.3"] = players }, players = n, seen = { [sender] = time() } }
--   version.Listen(fn)       -- fn(sender, version) for every version heard (tools keep stats with it)
--   version.AnnounceAs(text) -- tools: tell everyone that version `text` is out (no 30 s gap)

local Version = MortarStack:Define("Version", 1)
if not Version then return end

local SEND_GAP = 30           -- seconds between our own announcements, at least
local REPLY_MIN, REPLY_SPREAD = 2, 13

-- "1.10.2" > "1.9.9"; anything that isn't digits and dots counts as nothing
local function Parts(text)
    if type(text) ~= "string" or not text:match("^%d+[%d%.]*$") or #text > 20 then return nil end
    local parts = {}
    for n in text:gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
    return parts
end

function Version.Compare(a, b)
    local pa, pb = Parts(a), Parts(b)
    if not pa or not pb then return 0 end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y and 1 or -1 end
    end
    return 0
end

function Version.New(opts)
    assert(type(opts) == "table" and type(opts.prefix) == "string" and opts.version, "Version.New needs a prefix and a version")
    local v = {}
    local PREFIX, CHANNEL, MINE = opts.prefix, opts.channel, tostring(opts.version)
    local heard, seen, listeners, newest, told = {}, {}, {}, nil, false
    local lastSent, replyPending, lastSameOrNewer = -SEND_GAP, false, -1000

    local function Enabled() return opts.enabled == nil or opts.enabled() and true or false end
    local function Safely(label, fn, ...)
        if opts.safely then return opts.safely(label, fn, ...) end
        return pcall(fn, ...)
    end
    local function Print(text) if opts.print then opts.print(text) end end
    local function InCombat() return InCombatLockdown and InCombatLockdown() or false end
    local function Now() return GetTime and GetTime() or 0 end
    local function After(seconds, fn) if C_Timer and C_Timer.After then C_Timer.After(seconds, function() Safely("version", fn) end) end end

    local function IsMe(sender)
        if type(sender) ~= "string" then return false end
        local name, realm
        if UnitFullName then name, realm = UnitFullName("player") end
        local short = sender:gsub("%-.*$", "")
        -- (our own echo can still slip through on Forever, where the name can look different:
        -- it says our own version, which changes nothing)
        return sender == name or short == name or (realm and sender == (tostring(name) .. "-" .. realm)) or false
    end

    ------------------------------------------------------------------------
    -- The hidden channel (joined after the game's own, kept last, hidden from chat windows)
    ------------------------------------------------------------------------

    local function ChannelList()
        local list, raw = {}, GetChannelList and { GetChannelList() } or {}
        for i = 1, #raw, 3 do
            if type(raw[i]) == "number" and type(raw[i + 1]) == "string" then list[#list + 1] = { id = raw[i], name = raw[i + 1] } end
        end
        return list
    end

    local function MoveChannelLast()
        local swap = C_ChatInfo and C_ChatInfo.SwapChatChannelsByChannelIndex
        if not (swap and CHANNEL) then return end
        for _ = 1, 10 do
            local list, mine = ChannelList(), nil
            for i, channel in ipairs(list) do if channel.name:lower() == CHANNEL:lower() then mine = i end end
            if not mine or mine == #list then return end
            if not pcall(swap, list[mine].id, list[mine + 1].id) then return end
        end
    end

    local function ChannelID()
        local id = CHANNEL and GetChannelName and GetChannelName(CHANNEL)
        return (type(id) == "number" and id > 0) and id or nil
    end

    local waited = 0
    function v.Update()
        if not (CHANNEL and JoinTemporaryChannel and GetChannelName) then return end
        local joined = ChannelID() ~= nil
        if Enabled() and not joined then
            local others = false
            for _, channel in ipairs(ChannelList()) do if channel.name:lower() ~= CHANNEL:lower() then others = true end end
            if not others and waited < 60 then
                waited = waited + 5
                return After(5, v.Update)
            end
            JoinTemporaryChannel(CHANNEL)
            After(2, MoveChannelLast)
            After(1, function()
                for i = 1, NUM_CHAT_WINDOWS or 10 do
                    local frame = _G["ChatFrame" .. i]
                    if frame and ChatFrame_RemoveChannel then ChatFrame_RemoveChannel(frame, CHANNEL) end
                end
            end)
        elseif joined and not Enabled() and LeaveChannelByName then
            LeaveChannelByName(CHANNEL)
        elseif joined then
            MoveChannelLast()
        end
    end

    ------------------------------------------------------------------------
    -- Sending
    ------------------------------------------------------------------------

    local function Send(text, where, target)
        if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
        pcall(C_ChatInfo.SendAddonMessage, PREFIX, "V|" .. text, where, target)
    end

    local function SendEverywhere(text, channelOnly)
        local id = ChannelID()
        if id then Send(text, "CHANNEL", id) end
        if channelOnly then return end
        if IsInGuild and IsInGuild() then Send(text, "GUILD") end
        if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then Send(text, "INSTANCE_CHAT")
        elseif IsInRaid and IsInRaid() then Send(text, "RAID")
        elseif IsInGroup and IsInGroup() then Send(text, "PARTY") end
    end

    -- Say our version: the channel, plus guild and group unless channelOnly
    function v.Announce(channelOnly)
        if not Enabled() then return end
        if InCombat() then return After(5, function() v.Announce(channelOnly) end) end
        if Now() - lastSent < SEND_GAP then return end
        lastSent = Now()
        SendEverywhere(MINE, channelOnly)
    end

    ---For tools: tell everyone that version `text` is out (a release). Returns true when sent,
    ---or false and why.
    function v.AnnounceAs(text)
        text = tostring(text or ""):match("^%s*(.-)%s*$")
        if not Parts(text) then return false, "not a version number" end
        if not Enabled() then return false, "the version check is turned off" end
        if InCombat() then return false, "in combat" end
        if not ChannelID() then return false, "not in the hidden channel yet" end
        lastSent = Now()
        SendEverywhere(text)
        return true
    end

    -- Someone on an older copy spoke: one of us answers, after a random wait, unless someone
    -- with the same or a newer copy already did
    local function MaybeReply()
        if replyPending or Now() - lastSent < SEND_GAP then return end
        replyPending = true
        local askedAt = Now()
        After(REPLY_MIN + math.random() * REPLY_SPREAD, function()
            replyPending = false
            if lastSameOrNewer >= askedAt then return end
            v.Announce(true)
        end)
    end

    ------------------------------------------------------------------------
    -- Hearing
    ------------------------------------------------------------------------

    local function OnVersion(sender, text)
        if IsMe(sender) or not Parts(text) then return end
        heard[sender] = text
        seen[sender] = time and time() or Now()
        for _, fn in ipairs(listeners) do Safely("version listener", fn, sender, text) end
        local c = Version.Compare(text, MINE)
        if c >= 0 then lastSameOrNewer = Now() end
        if c > 0 then
            if not newest or Version.Compare(text, newest) > 0 then newest = text end
            if not told and Enabled() then
                told = true
                Print((opts.notice or "A newer %s is out: %s (you have %s)."):format(opts.name or PREFIX, text, MINE))
                if opts.onNewer then Safely("newer version", opts.onNewer, text) end
            end
        elseif c < 0 and Enabled() then
            MaybeReply()
        end
    end

    function v.OnAddonMessage(prefix, text, source, sender)
        if prefix ~= PREFIX or type(text) ~= "string" then return end
        local found = text:match("^V|([^|]+)")
        if found then OnVersion(sender, found) end
    end

    function v.Newest() return newest end
    function v.Heard() return heard end
    function v.Mine() return MINE end
    function v.Listen(fn) if type(fn) == "function" then listeners[#listeners + 1] = fn end end

    ---Players heard this session, by version (you included)
    function v.Stats()
        local versions, players = { [MINE] = 1 }, 1
        for _, text in pairs(heard) do
            versions[text] = (versions[text] or 0) + 1
            players = players + 1
        end
        return { versions = versions, players = players, seen = seen }
    end

    local started
    function v.Start()
        if started then return end
        started = true
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
        local frame = CreateFrame("Frame")
        frame:RegisterEvent("CHAT_MSG_ADDON")
        frame:SetScript("OnEvent", function(_, _, prefix, text, source, sender)
            Safely("version message", v.OnAddonMessage, prefix, text, source, sender)
        end)
        v.frame = frame
        -- Wait a little after login (guild and channels aren't ready at once), join, then say hi
        After(8, function()
            v.Update()
            local tries = 0
            local function Hello()
                if CHANNEL and Enabled() and not ChannelID() and tries < 12 then
                    tries = tries + 1
                    return After(5, Hello)
                end
                v.Announce()
            end
            Hello()
        end)
    end

    return v
end
