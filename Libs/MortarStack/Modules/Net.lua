-- MortarStack by generalwrex. Created 2026-11-29.
-- Read the LICENSE file before using any of this code.
--
-- Net: how copies of an addon on different players' computers talk.
--
-- Messages are short lines sent as hidden addon messages to your guild, your group and
-- (optionally) a hidden public channel:  KIND|field|field|...
-- Nothing is sent in combat: messages wait in a queue. The game's per-addon send budget is
-- respected (a burst of about 10, then about 1 a second, each destination costs one), throttled
-- sends are retried, a burst of updates of the same kind collapses into one message, and several
-- small messages can be packed into one ("M" + \30 + message + \30 + message...).
--
--   local net = MortarStack:Get("Net").New({
--       prefix = "MyAddon",                    -- addon message prefix (max 16 characters)
--       channel = "MyAddonNet",                -- optional hidden public channel
--       enabled = function() return db.share end,           -- sharing on at all
--       channelOn = function() return db.shareChannel end,  -- use the public channel
--       safely = errors.Safely, quietly = errors.Quietly, print = Print,
--       priorities = { H = 1, Q = 1 },         -- lower goes first; anything not listed is 3
--       canPack = function() return true end,  -- only when everyone you hear can unpack
--       versionText = function() return "1.2.3" end,      -- sent as V|version while sharing is off
--       onVersion = function(version) end,                 -- someone's version (V, or versionOf)
--       versionOf = function(kind, fields) end,            -- optional: a version in other messages
--       isSelfEcho = function(kind, fields) end,           -- optional: spot your own echo
--       onSelfEcho = function(sender) end,                 -- optional: learned how your name comes back
--       myNames = function() return { "First Surname" } end, -- optional extra names that are you
--       onReady = function() end,              -- after login settles and the channel is joined
--       onSend = function(text, kind, onlyTo) end,          -- optional: a copy of each message queued
--                                                           -- for everyone (to relay it another way)
--       sendTo = function(target, text, kind) end,          -- optional: return true when it delivered a
--                                                           -- message for one player another way (no whisper)
--       bnet = function() return db.shareBNet end,          -- optional: Battle.net friends relay (below)
--       bnetAnyFaction = true,                              -- optional: relay to/from the other faction too
--   })
--   net.Handle("H", function(sender, fields, source) end)
--   net.Send("H", a, b, c)      net.SendTo(name, "Q", a)      net.Start()   -- at login
--
-- With the same prefix and kinds, the text on the wire is exactly what Scrollkeeper 1.4 sends.
--
-- Battle.net relay (opts.bnet): guild, group and the hidden channel only reach your own realm
-- group. With bnet on, what's sent for everyone (net.Send without onlyTo) also goes to online
-- Battle.net friends playing this same game on your faction, packed up to ~4000 bytes with
-- BNSendGameData under the same prefix; theirs arrives with source "BNET". Messages for one
-- player who reached you that way (net.SendTo, net.Whisper) go back over Battle.net instead of
-- a whisper. net.Direct(source) is true for "WHISPER" and "BNET" (sent to you alone).
-- opts.bnetAnyFaction (true or a function) includes friends on the other faction, both ways;
-- net.bnetFactionOf[sender] says which faction a Battle.net sender is on.

local Net = MortarStack:Define("Net", 4)
if not Net then return end

local SEND_INTERVAL = 0.25
local BUDGET_MAX, BUDGET_PER_SECOND = 8, 0.8
local PACK_SEP = "\30"
local MAX_LENGTH = 250            -- the game allows 255 bytes per message
local LOG_MAX = 100
local THROTTLED = { [3] = true, [8] = true }
local WHISPER_BLOCK = 600         -- seconds an unreachable name gets no addon whispers
local BNET_MAX_BYTES = 4000       -- BNSendGameData takes up to 4078
local BNET_TICK = 0.5             -- one packed send to each friend every half second at most
local BNET_MAX_QUEUE = 300
local BNET_REMEMBER = 600         -- a Battle.net sender is answered that way for 10 minutes

---Sent to you alone: an addon whisper or a Battle.net friend's message.
function Net.Direct(source) return source == "WHISPER" or source == "BNET" end

function Net.New(opts)
    assert(type(opts) == "table" and type(opts.prefix) == "string", "Net.New needs a prefix")
    local net = {}
    net.PREFIX = opts.prefix
    net.PROTOCOL = opts.protocol or 1
    net.CHANNEL_NAME = opts.channel
    local PRIORITY = opts.priorities or {}
    local function Enabled() return opts.enabled == nil or opts.enabled() and true or false end
    local function ChannelOn() return net.CHANNEL_NAME ~= nil and opts.channelOn ~= nil and opts.channelOn() and true or false end
    local function InCombat()
        if opts.inCombat then return opts.inCombat() end
        return InCombatLockdown and InCombatLockdown() or false
    end
    local function Safely(label, fn, ...)
        if opts.safely then return opts.safely(label, fn, ...) end
        return pcall(fn, ...)
    end
    local function Quietly(label, fn, ...)
        if opts.quietly then return opts.quietly(label, fn, ...) end
        return pcall(fn, ...)
    end
    local function Print(text) if opts.print then opts.print(text) end end
    local function CanPack()
        if not opts.canPack then return false end
        local ok, yes = pcall(opts.canPack)
        return ok and yes and true or false
    end

    net.Direct = Net.Direct
    local budget, budgetAt = BUDGET_MAX, 0
    local nextSendAt = 0
    local queue = {}
    local handlers = {}

    ------------------------------------------------------------------------
    -- Who am I, who sent this
    ------------------------------------------------------------------------

    function net.MyName()
        local name, realm = UnitFullName("player")
        if realm and realm ~= "" then return name .. "-" .. realm end
        return name
    end

    function net.ShortName(sender)
        if Ambiguate then return Ambiguate(sender, "short") end
        return (sender:gsub("%-.*$", ""))
    end

    -- Your own messages echo back through guild and group chat; the sender name isn't reliable
    -- for spotting them (on Forever it can include your title), so the addon can say how to
    -- recognize its own echo (isSelfEcho) and we remember the names it came back under.
    local mySenderNames = {}

    function net.RememberMyself(sender)
        if mySenderNames[sender] then return end
        mySenderNames[sender] = true
        if opts.onSelfEcho then Safely("self echo", opts.onSelfEcho, sender) end
    end

    function net.MySenderNames()
        local list = {}
        for name in pairs(mySenderNames) do list[#list + 1] = name end
        return list
    end

    function net.IsMe(sender)
        if mySenderNames[sender] then return true end
        if sender == UnitName("player") or sender == net.MyName() then return true end
        if opts.myNames then
            for _, name in ipairs(opts.myNames() or {}) do
                if sender == name then return true end
            end
        end
        return false
    end

    ------------------------------------------------------------------------
    -- Receiving
    ------------------------------------------------------------------------

    ---net.Handle("H", function(sender, fields, source) end). source is "GUILD", "PARTY", "RAID",
    ---"INSTANCE_CHAT", "CHANNEL", "WHISPER" or "BNET".
    function net.Handle(kind, fn)
        handlers[kind] = handlers[kind] or {}
        table.insert(handlers[kind], fn)
    end

    local function Split(text)
        local fields = {}
        for field in (text .. "|"):gmatch("(.-)|") do fields[#fields + 1] = field end
        return fields
    end

    local function NewStats()
        return { since = time(), received = 0, senders = {}, kinds = {}, sources = {}, sent = 0, refused = 0, results = {} }
    end
    net.stats = NewStats()
    net.log = {}     -- the last messages in and out: { at, dir, kind, where, who, size, result }
    net.heard = {}   -- per sender: { count, last, kind, source } (before filtering)

    function net.Log(entry)
        entry.at = GetTime()
        table.insert(net.log, entry)
        if #net.log > LOG_MAX then table.remove(net.log, 1) end
    end

    function net.ResetStats()
        net.stats = NewStats()
        net.log, net.heard = {}, {}
    end

    local function IsSelfEcho(kind, fields)
        return opts.isSelfEcho ~= nil and opts.isSelfEcho(kind, fields) and true or false
    end

    local function NoteVersionFrom(kind, fields)
        if not opts.onVersion then return end
        local version
        if kind == "V" then
            version = fields[1]
        elseif opts.versionOf then
            version = opts.versionOf(kind, fields)
        end
        if version then Safely("version", opts.onVersion, version) end
    end

    local function OnMessage(text, source, sender)
        local stats = net.stats
        local fields = Split(text)
        local kind = table.remove(fields, 1)
        if IsSelfEcho(kind, fields) then net.RememberMyself(sender) end
        if net.IsMe(sender) then
            stats.echo, stats.echoLast = (stats.echo or 0) + 1, GetTime()
        else
            stats.received = stats.received + 1
            if type(sender) == "string" then stats.senders[sender] = true end
            if type(source) == "string" then stats.sources[source] = (stats.sources[source] or 0) + 1 end
            if kind then stats.kinds[kind] = (stats.kinds[kind] or 0) + 1 end
            if type(sender) == "string" then
                local who = net.heard[sender] or { count = 0 }
                who.count, who.last, who.kind, who.source = who.count + 1, GetTime(), kind, source
                net.heard[sender] = who
            end
            net.Log({ dir = "in", kind = kind, where = source, who = sender, size = #text })
        end
        if not Enabled() then
            -- Sharing off: nothing else is read, but a newer version is still worth knowing about.
            if not net.IsMe(sender) then NoteVersionFrom(kind, fields) end
            return
        end
        if IsSelfEcho(kind, fields) then
            net.RememberMyself(sender)
            return
        end
        if net.IsMe(sender) then return end
        if net.Tap then Quietly("net tap", net.Tap, kind, fields, sender, source) end
        net.Deliver(kind, sender, fields, source)
    end

    ---Hand a message to its handlers, as if it was just heard (also for tools that get messages
    ---another way).
    function net.Deliver(kind, sender, fields, source)
        for _, fn in ipairs(handlers[kind] or {}) do
            Safely("message " .. tostring(kind), fn, sender, fields, source)
        end
    end

    local function OnAddonMessage(prefix, text, source, sender)
        if prefix ~= net.PREFIX or type(text) ~= "string" then return end
        if text:sub(1, 2) == "M" .. PACK_SEP then
            for part in text:sub(3):gmatch("[^" .. PACK_SEP .. "]+") do OnMessage(part, source, sender) end
            return
        end
        OnMessage(text, source, sender)
    end
    net.OnAddonMessage = OnAddonMessage

    ------------------------------------------------------------------------
    -- Sending
    ------------------------------------------------------------------------

    local function Destinations()
        local list = {}
        if IsInGuild and IsInGuild() then list[#list + 1] = { "GUILD" } end
        if IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            list[#list + 1] = { "INSTANCE_CHAT" }
        elseif IsInRaid and IsInRaid() then
            list[#list + 1] = { "RAID" }
        elseif IsInGroup and IsInGroup() then
            list[#list + 1] = { "PARTY" }
        end
        if ChannelOn() and GetChannelName then
            local id = GetChannelName(net.CHANNEL_NAME)
            if id and id > 0 then list[#list + 1] = { "CHANNEL", id } end
        end
        return list
    end
    net.Destinations = Destinations

    local BNetQueue, BNetSendTo   -- the Battle.net relay, below

    local function Join(kind, ...)
        local parts = { kind }
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)) or ""):gsub("|", "/")
        end
        return table.concat(parts, "|")
    end

    ---Queue a message to every place you're part of. Fields are joined with "|" ("|" inside a
    ---field becomes "/"). A queued message of the same kind and first field is replaced, so a
    ---burst of updates becomes one. Set net.onlyTo = "GUILD" around a call to send to one place.
    function net.Send(kind, ...)
        if not Enabled() then return end
        local text = Join(kind, ...)
        if #text > MAX_LENGTH then
            Print("internal: message too long, not sent (" .. kind .. ")")
            return
        end
        if opts.onSend then Quietly("net onSend", opts.onSend, text, kind, net.onlyTo) end
        if not net.onlyTo then BNetQueue(text) end
        local only = net.onlyTo and { { net.onlyTo } } or nil
        local key = kind .. "|" .. tostring((select(1, ...)) or "") .. (net.onlyTo and ("@" .. net.onlyTo) or "")
        local priority = PRIORITY[kind] or 3
        for i, queued in ipairs(queue) do
            if queued.key == key then queue[i] = { key = key, text = text, priority = priority, only = only } return end
        end
        local at = #queue + 1
        for i, queued in ipairs(queue) do
            if queued.priority > priority then at = i break end
        end
        table.insert(queue, at, { key = key, text = text, priority = priority, only = only })
    end

    -- Addon whispers to someone who isn't there (offline, another ruleset) make the game say
    -- "No player named ... is currently playing." Those lines are hidden, and that name gets no
    -- more addon whispers for 10 minutes.
    local whisperedAt, unreachableAt = {}, {}
    local function Bare(name) return (tostring(name or ""):gsub("%-.*$", "")) end
    local function NoteWhisper(target)
        whisperedAt[target] = GetTime()
        whisperedAt[Bare(target)] = GetTime()
    end
    local function CantReach(target)
        local at = unreachableAt[target] or unreachableAt[Bare(target)]
        return at and GetTime() - at < WHISPER_BLOCK
    end
    net.CantReach = CantReach

    if ChatFrame_AddMessageEventFilter then
        local pattern
        ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, message)
            if type(message) ~= "string" or type(ERR_CHAT_PLAYER_NOT_FOUND_S) ~= "string" then return false end
            pattern = pattern or ("^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$")
            local name = message:match(pattern)
            local at = name and (whisperedAt[name] or whisperedAt[Bare(name)])
            if at and GetTime() - at < 30 then
                unreachableAt[name], unreachableAt[Bare(name)] = GetTime(), GetTime()
                return true
            end
            return false
        end)
    end

    ---opts.sendTo can take a message for one player (another route); true = done, no whisper.
    local function SentAnotherWay(target, text, kind)
        if opts.sendTo then
            local ok, done = pcall(opts.sendTo, target, text, kind)
            if ok and done == true then return true end
        end
        return BNetSendTo(target, text) == true
    end

    ---Queue a message for one player (a whisper), sent with the rest of the queue and its budget.
    function net.SendTo(target, kind, ...)
        if not (Enabled() and target) then return end
        local text = Join(kind, ...)
        if #text > MAX_LENGTH then return end
        if SentAnotherWay(target, text, kind) then return end
        queue[#queue + 1] = { key = kind .. "|" .. text .. "@" .. target, text = text, priority = PRIORITY[kind] or 3,
            only = { { "WHISPER", target } } }
    end

    function net.QueueLength() return #queue end

    ---The queue, the budget and the backoff, for dev tools.
    function net.Inspect()
        local kinds = {}
        for i, message in ipairs(queue) do kinds[i] = message.key:match("^[^|]+") .. (message.tries and ("x" .. message.tries) or "") end
        return { queue = kinds, budget = budget, budgetMax = BUDGET_MAX, perSecond = BUDGET_PER_SECOND,
            backoff = math.max(0, nextSendAt - GetTime()), destinations = Destinations() }
    end

    ---Send one message straight to one player, right away (not through the queue).
    function net.Whisper(target, kind, ...)
        if not (Enabled() and target and C_ChatInfo) or InCombat() then return end
        local text = Join(kind, ...)
        if #text > MAX_LENGTH then return end
        if SentAnotherWay(target, text, kind) then return end
        if CantReach(target) then return end
        budget = budget - 1
        NoteWhisper(target)
        local ok, result = pcall(C_ChatInfo.SendAddonMessage, net.PREFIX, text, "WHISPER", target)
        net.Log({ dir = "out", kind = kind, where = "WHISPER", who = target, size = #text, result = tostring(ok and result) })
    end

    ---Send a list of "a:b" items as several messages that each fit: KIND|head#part|item,item,item
    function net.SendList(kind, head, items)
        local chunk, length = {}, #kind + #tostring(head) + 4
        local part = 0
        local function Flush()
            if #chunk == 0 then return end
            part = part + 1
            net.Send(kind, head .. "#" .. part, table.concat(chunk, ","))
            chunk, length = {}, #kind + #tostring(head) + 8
        end
        for _, item in ipairs(items) do
            if length + #item + 1 > MAX_LENGTH then Flush() end
            chunk[#chunk + 1] = item
            length = length + #item + 1
        end
        Flush()
    end

    local function SendNext()
        if #queue == 0 or InCombat() or GetTime() < nextSendAt then return end
        local now = GetTime()
        budget = math.min(BUDGET_MAX, budget + (now - budgetAt) * BUDGET_PER_SECOND)
        budgetAt = now
        local destinations = queue[1].only or Destinations()
        if budget < #destinations then return end
        budget = budget - #destinations
        local message = table.remove(queue, 1)
        if not message.only and queue[1] and not queue[1].only and CanPack() then
            local parts, length = { message.text }, 2 + #message.text
            while queue[1] and not queue[1].only and length + 1 + #queue[1].text <= MAX_LENGTH do
                local nextOne = table.remove(queue, 1)
                parts[#parts + 1] = nextOne.text
                length = length + 1 + #nextOne.text
            end
            if #parts > 1 then
                message = { key = message.key, text = "M" .. PACK_SEP .. table.concat(parts, PACK_SEP), priority = message.priority }
                net.stats.packed = (net.stats.packed or 0) + #parts
            end
        end
        local retry = {}
        for _, destination in ipairs(destinations) do
            if destination[1] == "WHISPER" then
                if CantReach(destination[2]) then break end
                NoteWhisper(destination[2])
            end
            local ok, result = pcall(C_ChatInfo.SendAddonMessage, net.PREFIX, message.text, destination[1], destination[2])
            local stats = net.stats
            net.Log({ dir = "out", kind = message.key:match("^[^|]+"), where = destination[1], size = #message.text,
                result = tostring(ok and result) })
            local key = destination[1] .. ":" .. tostring(ok and result)
            stats.results[key] = (stats.results[key] or 0) + 1
            if ok and (result == nil or result == true or result == 0) then
                stats.sent = stats.sent + 1
            else
                stats.refused = stats.refused + 1
                if ok and THROTTLED[result] then retry[#retry + 1] = destination end
            end
        end
        if #retry > 0 then
            nextSendAt = GetTime() + 3
            message.tries = (message.tries or 0) + 1
            if message.tries <= 3 then
                message.only = retry
                table.insert(queue, 1, message)
            end
        end
    end
    net.SendNext = SendNext

    ------------------------------------------------------------------------
    -- The hidden public channel
    ------------------------------------------------------------------------

    local function ChannelList()
        local list, raw = {}, GetChannelList and { GetChannelList() } or {}
        for i = 1, #raw, 3 do
            if type(raw[i]) == "number" and type(raw[i + 1]) == "string" then
                list[#list + 1] = { id = raw[i], name = raw[i + 1] }
            end
        end
        return list
    end

    -- Our channel must never take /1 (General) or any number before the game's own channels:
    -- move it to the end, one swap at a time, so the others keep their order.
    local function MoveChannelLast()
        local swap = C_ChatInfo and C_ChatInfo.SwapChatChannelsByChannelIndex
        if not (swap and net.CHANNEL_NAME) then return end
        for _ = 1, 10 do
            local list, mine = ChannelList(), nil
            for i, channel in ipairs(list) do
                if channel.name:lower() == net.CHANNEL_NAME:lower() then mine = i end
            end
            if not mine or mine == #list then return end
            if not pcall(swap, list[mine].id, list[mine + 1].id) then return end
        end
    end
    net.MoveChannelLast = MoveChannelLast

    local function GameChannelsReady()
        for _, channel in ipairs(ChannelList()) do
            if channel.name:lower() ~= net.CHANNEL_NAME:lower() then return true end
        end
        return false
    end

    local waitedForChannels = 0
    function net.UpdateChannel()
        if not (net.CHANNEL_NAME and JoinTemporaryChannel and GetChannelName) then return end
        local joined = GetChannelName(net.CHANNEL_NAME) > 0
        if joined then MoveChannelLast() end
        local want = Enabled() and ChannelOn()
        if want and not joined then
            -- Join after General and the rest, so ours gets the last number (give up waiting
            -- after a minute: some places have no channels).
            if not GameChannelsReady() and waitedForChannels < 60 then
                waitedForChannels = waitedForChannels + 5
                C_Timer.After(5, net.UpdateChannel)
                return
            end
            JoinTemporaryChannel(net.CHANNEL_NAME)
            C_Timer.After(2, MoveChannelLast)
            C_Timer.After(1, function()
                for i = 1, NUM_CHAT_WINDOWS or 10 do
                    local frame = _G["ChatFrame" .. i]
                    if frame and ChatFrame_RemoveChannel then ChatFrame_RemoveChannel(frame, net.CHANNEL_NAME) end
                end
            end)
        elseif joined and not want then
            LeaveChannelByName(net.CHANNEL_NAME)
        end
    end

    ---Sharing off: the only thing sent is your version (V|version) to guild and group, so update
    ---checks still work both ways.
    function net.SendVersionOnly()
        if Enabled() or not (opts.versionText and C_ChatInfo and C_ChatInfo.SendAddonMessage) or InCombat() then return end
        local text = "V|" .. tostring(opts.versionText())
        for _, destination in ipairs(Destinations()) do
            if destination[1] ~= "CHANNEL" then pcall(C_ChatInfo.SendAddonMessage, net.PREFIX, text, destination[1]) end
        end
    end

    if opts.onVersion then
        net.Handle("V", function(_, fields) opts.onVersion(fields[1]) end)
    end

    ------------------------------------------------------------------------
    -- Battle.net friends relay (opts.bnet)
    ------------------------------------------------------------------------

    local bnQueue, bnQueued = {}, {}   -- texts waiting, in order; text -> true (same text sent once)
    local bnAccountOf = {}             -- "Name-Realm" -> { id = gameAccountID, at = time() }
    net.bnetStats = { sent = 0, received = 0, friends = 0 }
    net.bnetFactionOf = {}             -- "Name-Realm" -> "Horde"/"Alliance", for senders heard over Battle.net

    local function Secret(value) return issecretvalue ~= nil and value ~= nil and issecretvalue(value) or false end
    local function BNetOn()
        if not (opts.bnet and BNSendGameData and C_BattleNet and Enabled()) then return false end
        if opts.bnet == true then return true end
        local ok, yes = pcall(opts.bnet)
        return ok and yes and true or false
    end
    net.BNetOn = BNetOn

    ---"Name-Realm" the way the channel names a player (realm without spaces).
    local function BNetName(info)
        local name, realm = info.characterName, info.realmName
        if type(name) ~= "string" or Secret(name) or name == "" then return nil end
        if type(realm) ~= "string" or Secret(realm) or realm == "" then return name end
        return name .. "-" .. realm:gsub("%s", "")
    end

    ---opts.bnetAnyFaction (true or a function): friends on the other faction too. Off by default:
    ---an addon that shares players' own text keeps it on their faction.
    local function AnyFaction()
        local any = opts.bnetAnyFaction
        if type(any) == "function" then
            local ok, yes = pcall(any)
            return ok and yes and true or false
        end
        return any == true
    end

    ---A friend's game account we share with: online, in WoW, this same game, our faction (or any
    ---faction with bnetAnyFaction).
    local function Usable(info)
        if not (type(info) == "table" and info.isOnline and info.gameAccountID) then return false end
        if info.clientProgram ~= (BNET_CLIENT_WOW or "WoW") then return false end
        if info.isInCurrentRegion == false then return false end
        if WOW_PROJECT_ID and type(info.wowProjectID) == "number" and info.wowProjectID ~= WOW_PROJECT_ID then return false end
        local faction = info.factionName
        if type(faction) ~= "string" or Secret(faction) then return false end
        return AnyFaction() or faction == (UnitFactionGroup and UnitFactionGroup("player"))
    end

    ---Online Battle.net friends' game accounts we share with: { { id = gameAccountID, name } }.
    function net.BNetFriends()
        local list = {}
        if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendNumGameAccounts) then return list end
        for i = 1, (BNGetNumFriends()) or 0 do
            for j = 1, (C_BattleNet.GetFriendNumGameAccounts(i) or 0) do
                local info = C_BattleNet.GetFriendGameAccountInfo(i, j)
                if Usable(info) then list[#list + 1] = { id = info.gameAccountID, name = BNetName(info), faction = info.factionName } end
            end
        end
        net.bnetStats.friends = #list
        return list
    end

    local function BNetSend(id, text, kind, who)
        local ok = pcall(BNSendGameData, id, net.PREFIX, text)
        if ok then net.bnetStats.sent = net.bnetStats.sent + 1 end
        net.Log({ dir = "out", kind = kind, where = "BNET", who = who, size = #text, result = tostring(ok) })
    end

    BNetQueue = function(text)
        if bnQueued[text] or #bnQueue >= BNET_MAX_QUEUE or not BNetOn() then return end
        bnQueue[#bnQueue + 1] = text
        bnQueued[text] = true
    end

    BNetSendTo = function(target, text)
        local known = bnAccountOf[target]
        if not (known and time() - known.at < BNET_REMEMBER and BNetOn()) then return false end
        local info = C_BattleNet.GetGameAccountInfoByID and C_BattleNet.GetGameAccountInfoByID(known.id)
        if not Usable(info) then return false end
        BNetSend(known.id, text, text:match("^[^|]+"), target)
        return true
    end

    local function BNetTick()
        if #bnQueue == 0 then return end
        if not BNetOn() then bnQueue, bnQueued = {}, {} return end
        if InCombat() then return end
        local friends = net.BNetFriends()
        if #friends == 0 then bnQueue, bnQueued = {}, {} return end
        local parts, length = {}, 2
        while bnQueue[1] and (#parts == 0 or length + 1 + #bnQueue[1] <= BNET_MAX_BYTES) do
            local text = table.remove(bnQueue, 1)
            bnQueued[text] = nil
            parts[#parts + 1] = text
            length = length + 1 + #text
        end
        local text = #parts == 1 and parts[1] or ("M" .. PACK_SEP .. table.concat(parts, PACK_SEP))
        local kind = #parts == 1 and text:match("^[^|]+") or "M"
        for _, friend in ipairs(friends) do BNetSend(friend.id, text, kind, friend.name) end
    end
    net.BNetTick = BNetTick

    ---A message from a Battle.net friend: handled as if heard on the channel, source "BNET".
    local function OnGameData(prefix, text, _, senderID)
        if prefix ~= net.PREFIX or type(text) ~= "string" or Secret(text) or senderID == nil or Secret(senderID) then return end
        if not BNetOn() then return end
        local info = C_BattleNet.GetGameAccountInfoByID and C_BattleNet.GetGameAccountInfoByID(senderID)
        if not Usable(info) then return end
        local sender = BNetName(info)
        if not sender then return end
        bnAccountOf[sender] = { id = senderID, at = time() }
        net.bnetFactionOf[sender] = info.factionName
        net.bnetStats.received = net.bnetStats.received + 1
        OnAddonMessage(prefix, text, "BNET", sender)
    end
    net.OnGameData = OnGameData

    ------------------------------------------------------------------------
    -- Start up (call once, after the saved variables are loaded)
    ------------------------------------------------------------------------

    local started
    function net.Start()
        if started then return end
        started = true
        local frame = CreateFrame("Frame")
        frame:RegisterEvent("CHAT_MSG_ADDON")
        if opts.bnet then frame:RegisterEvent("BN_CHAT_MSG_ADDON") end
        frame:SetScript("OnEvent", function(_, event, prefix, text, source, sender)
            if event == "BN_CHAT_MSG_ADDON" then
                Safely("bnet message", OnGameData, prefix, text, source, sender)
                return
            end
            Safely("addon message", OnAddonMessage, prefix, text, source, sender)
        end)
        if opts.bnet and C_Timer and C_Timer.NewTicker then
            C_Timer.NewTicker(BNET_TICK, function() Safely("bnet send", BNetTick) end)
        end
        if not (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then return end
        C_ChatInfo.RegisterAddonMessagePrefix(net.PREFIX)
        C_Timer.NewTicker(SEND_INTERVAL, function() Safely("send", SendNext) end)
        -- Wait a little after login: guild and channels aren't ready at once.
        C_Timer.After(8, function()
            net.UpdateChannel()
            if opts.onReady then Safely("net ready", opts.onReady) end
            net.SendVersionOnly()
        end)
    end

    return net
end
