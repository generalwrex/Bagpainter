-- Bag Painter by generalwrex. Created 2026-12-02.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Share.lua
-- Shared bag layouts: players share the way they paint their bags, everyone can try them, and
-- thumbs up / thumbs down sort the good ones to the top. MortarStack's Net: hidden addon messages
-- to your guild, your group and a hidden channel. Nothing shows in chat. The game keeps those on
-- your own faction, and what arrives is kept per faction. Setting "share" (on by default).
--
-- A shared layout is a plan (Core/Learn.lua): its areas and which of your bag slots they hold,
-- counted over your bags in order; it's stretched onto bags of another size. No item lists, no pins.
--   LH|id|rev|total|areas|runs|name|version     a layout's header
--   LT|id|rev|text                              its description
--   LZ|id:rev#part|area,area,...                its areas: group~rrggbb~name~also+also
--   LR|id:rev#part|run,run,...                  its slots: area.start.length
--   LX|id                                       taken back
--   LV|id|vote                                  a thumbs up (1), down (-1) or neither (0)
--   LW|#part|id:vote,id:vote                    all of someone's votes (answering LQ)
--   LQ|version                                  "send me what you share" (after login)

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local PREFIX = "BPShare"
local MAX_MINE = 10          -- layouts you can share
local MAX_PER_OWNER = 10
local MAX_OWNERS = 500
local KEEP_DAYS = 30
local CATCHUP_GAP = 600      -- seconds between answering "send me what you share"
local CHUNK = 200

shareNet = nil
local partial = {}           -- [sender \t id] = { rev, header, zones = {}, runs = {}, nz, nr }
local lastAnswerAt = -CATCHUP_GAP

local function Faction() return UnitFactionGroup and UnitFactionGroup("player") or "?" end
local function Now() return time and time() or 0 end

local function Clean(text, max)
  text = tostring(text or ""):gsub("[%c|~,#%+]", " ")
  return (strtrim and strtrim(text) or text):sub(1, max or 60)
end

local function NewId() return ("%06x"):format(math.random(0, 0xFFFFFF)) end

local function HexOf(rgb)
  if not rgb then return "" end
  return ("%02x%02x%02x"):format(math.floor((rgb[1] or 0) * 255 + 0.5), math.floor((rgb[2] or 0) * 255 + 0.5),
    math.floor((rgb[3] or 0) * 255 + 0.5))
end
local function RGBOf(hex)
  if not (hex and #hex == 6 and hex:match("^%x+$")) then return nil end
  return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end

function ShareOn() return db ~= nil and Settings().share ~= false end

-- Saved: what you share (account-wide), what others share (per faction), votes
local function Mine()
  db.myLayouts = db.myLayouts or {}
  return db.myLayouts
end
local function Store()
  db.sharedLayouts = db.sharedLayouts or {}
  local f = Faction()
  db.sharedLayouts[f] = db.sharedLayouts[f] or {}
  return db.sharedLayouts[f]
end
local function Votes()
  db.layoutVotes = db.layoutVotes or {}
  return db.layoutVotes
end
function MyVote(id) return db and db.myVotes and db.myVotes[id] or 0 end

---Thumbs up and down for a layout (from everyone, you included)
function LayoutScore(id)
  local up, down = 0, 0
  for _, v in pairs(Votes()[id] or {}) do
    if v > 0 then up = up + 1 elseif v < 0 then down = down + 1 end
  end
  local me = MyVote(id)
  if me > 0 then up = up + 1 elseif me < 0 then down = down + 1 end
  return up, down
end

------------------------------------------------------------------------
-- Encoding: a layout as messages, and back
------------------------------------------------------------------------
local function Runs(plan)
  local runs, i = {}, 1
  local n = plan.total or 0
  while i <= n do
    local zi = plan.at[i]
    if zi then
      local j = i
      while j + 1 <= n and plan.at[j + 1] == zi do j = j + 1 end
      runs[#runs + 1] = zi .. "." .. i .. "." .. (j - i + 1)
      i = j + 1
    else
      i = i + 1
    end
  end
  return runs
end

local function Parts(list)
  local parts, cur, len = {}, {}, 0
  for _, item in ipairs(list) do
    if len + #item + 1 > CHUNK and #cur > 0 then
      parts[#parts + 1] = table.concat(cur, ",")
      cur, len = {}, 0
    end
    cur[#cur + 1] = item
    len = len + #item + 1
  end
  if #cur > 0 then parts[#parts + 1] = table.concat(cur, ",") end
  return parts
end

---A shared layout (entry = { id, rev, name, text, plan }) as messages: { { kind, field, ... }, ... }
function EncodeLayout(entry)
  local plan = entry.plan
  local zones = {}
  for _, z in ipairs(plan.zones) do
    local also = {}
    for group in pairs(z.also or {}) do also[#also + 1] = group end
    table.sort(also)
    zones[#zones + 1] = table.concat({ z.group or "", HexOf(z.rgb), Clean(z.name, 24), table.concat(also, "+") }, "~")
  end
  local zparts, rparts = Parts(zones), Parts(Runs(plan))
  local key = entry.id .. ":" .. entry.rev
  local out = { { "LH", entry.id, entry.rev, plan.total, #zparts, #rparts, Clean(entry.name, 40), VERSION } }
  if entry.text and entry.text ~= "" then out[#out + 1] = { "LT", entry.id, entry.rev, Clean(entry.text, 180) } end
  for i, p in ipairs(zparts) do out[#out + 1] = { "LZ", key .. "#" .. i, p } end
  for i, p in ipairs(rparts) do out[#out + 1] = { "LR", key .. "#" .. i, p } end
  return out
end

local function Owners()
  local n = 0
  for _ in pairs(Store()) do n = n + 1 end
  return n
end

local function Finish(sender, id, p)
  local plan = { name = p.name, text = p.text, total = p.total, zones = {}, at = {} }
  for i = 1, p.nz do
    for entry in (p.zones[i] or ""):gmatch("[^,]+") do
      local group, hex, name, also = entry:match("^([^~]*)~([^~]*)~([^~]*)~?(.*)$")
      if group then
        local z = { group = group ~= "" and group or nil, rgb = RGBOf(hex), name = name ~= "" and name or nil }
        if also and also ~= "" then
          z.also = {}
          for g in also:gmatch("[^+]+") do z.also[g] = true end
        end
        plan.zones[#plan.zones + 1] = z
      end
    end
  end
  for i = 1, p.nr do
    for run in (p.runs[i] or ""):gmatch("[^,]+") do
      local zi, s, len = run:match("^(%d+)%.(%d+)%.(%d+)$")
      zi, s, len = tonumber(zi), tonumber(s), tonumber(len)
      if zi and s and len and plan.zones[zi] and len <= 400 then
        for k = s, math.min(s + len - 1, plan.total or 0) do plan.at[k] = zi end
      end
    end
  end
  local store = Store()
  if not store[sender] and Owners() >= MAX_OWNERS then return end
  store[sender] = store[sender] or {}
  local count = 0
  for _ in pairs(store[sender]) do count = count + 1 end
  if not store[sender][id] and count >= MAX_PER_OWNER then return end
  store[sender][id] = { id = id, rev = p.rev, name = p.name, text = p.text, version = p.version, at = Now(), plan = plan }
  if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
end

local function Partial(sender, id, rev)
  local k = sender .. "\t" .. id
  local p = partial[k]
  if not p or p.rev ~= rev then
    -- an older copy we already have at this rev: nothing to collect
    local have = Store()[sender] and Store()[sender][id]
    if have and have.rev == rev then return nil end
    p = { rev = rev, zones = {}, runs = {} }
    partial[k] = p
  end
  return p, k
end

local function TryFinish(sender, id, p, k)
  if not (p.header and p.nz and p.nr) then return end
  for i = 1, p.nz do if not p.zones[i] then return end end
  for i = 1, p.nr do if not p.runs[i] then return end end
  partial[k] = nil
  Finish(sender, id, p)
end

---One message from another player (also used by the tests)
function HandleShare(sender, kind, f)
  if not (db and ShareOn()) then return end
  if kind == "LH" then
    local id, rev = f[1], tonumber(f[2])
    local p, k = Partial(sender, id or "", rev)
    if not (p and id and rev) then return end
    p.header, p.total, p.nz, p.nr = true, tonumber(f[3]) or 0, tonumber(f[4]) or 0, tonumber(f[5]) or 0
    p.name, p.version = Clean(f[6], 40), f[7]
    if p.total <= 0 or p.total > 400 or p.nz > 10 or p.nr > 20 then partial[k] = nil; return end
    TryFinish(sender, id, p, k)
  elseif kind == "LT" then
    local id, rev = f[1], tonumber(f[2])
    local have = Store()[sender] and Store()[sender][id or ""]
    if have and have.rev == rev then have.text = Clean(f[3], 180); return end
    local p = Partial(sender, id or "", rev)
    if p then p.text = Clean(f[3], 180) end
  elseif kind == "LZ" or kind == "LR" then
    local id, rev, part = (f[1] or ""):match("^(%x+):(%d+)#(%d+)$")
    rev, part = tonumber(rev), tonumber(part)
    if not (id and rev and part) then return end
    local p, k = Partial(sender, id, rev)
    if not p then return end
    if kind == "LZ" then p.zones[part] = f[2] else p.runs[part] = f[2] end
    TryFinish(sender, id, p, k)
  elseif kind == "LX" then
    local store = Store()
    if store[sender] then store[sender][f[1] or ""] = nil end
    if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
  elseif kind == "LV" then
    local id, v = f[1], tonumber(f[2])
    if not (id and v) then return end
    local votes = Votes()
    votes[id] = votes[id] or {}
    votes[id][sender] = (v > 0 and 1) or (v < 0 and -1) or nil
    if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
  elseif kind == "LW" then
    local votes = Votes()
    for id, v in (f[2] or ""):gmatch("(%x+):(%-?%d)") do
      v = tonumber(v)
      votes[id] = votes[id] or {}
      votes[id][sender] = (v > 0 and 1) or (v < 0 and -1) or nil
    end
    if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
  elseif kind == "LQ" then
    -- someone logged in: everyone sends what they share, at most every 10 minutes
    if Now() - lastAnswerAt < CATCHUP_GAP then return end
    lastAnswerAt = Now()
    C_Timer.After(2 + math.random() * 8, function() Safely("share", SendAllShared) end)
  end
end

------------------------------------------------------------------------
-- Sending
------------------------------------------------------------------------
local function Send(msg)
  if shareNet and ShareOn() then shareNet.Send(unpack(msg)) end
end

function SendAllShared()
  for _, entry in pairs(Mine()) do
    for _, msg in ipairs(EncodeLayout(entry)) do Send(msg) end
  end
  local list = {}
  for id, v in pairs(db.myVotes or {}) do if v ~= 0 then list[#list + 1] = id .. ":" .. v end end
  for i, p in ipairs(Parts(list)) do Send({ "LW", "#" .. i, p }) end
end

---Share your bags' current paint as a layout (name, description). Returns the entry or nil, why.
function ShareMyLayout(name, text)
  name = Clean(name, 40)
  if name == "" then return nil, "Give it a name." end
  local plan = PlanFromMyBags(name, text)
  if #plan.zones == 0 then return nil, "Your bags have no painted areas to share yet." end
  local mine = Mine()
  local count = 0
  for _ in pairs(mine) do count = count + 1 end
  -- the same name again updates that one
  local entry
  for _, e in pairs(mine) do if e.name == name then entry = e end end
  if not entry then
    if count >= MAX_MINE then return nil, "You share " .. MAX_MINE .. " layouts already: stop sharing one first." end
    entry = { id = NewId(), rev = 0 }
    mine[entry.id] = entry
  end
  entry.rev = entry.rev + 1
  entry.name, entry.text, entry.plan, entry.at = name, Clean(text, 180), plan, Now()
  entry.owner = PlayerFullName and PlayerFullName() or UnitName("player")
  for _, msg in ipairs(EncodeLayout(entry)) do Send(msg) end
  if not ShareOn() then Print("Saved. Sharing is off in /bp options, so nobody sees it until you turn it on.") end
  if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
  return entry
end

function StopSharing(id)
  local mine = Mine()
  if not mine[id] then return end
  mine[id] = nil
  Send({ "LX", id })
  if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
end

function MySharedLayouts()
  local list = {}
  for _, e in pairs(Mine()) do list[#list + 1] = e end
  table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
  return list
end

---Everyone else's layouts, best first: { owner, entry, up, down }
function SharedLayouts()
  local list = {}
  local cutoff = Now() - KEEP_DAYS * 86400
  for owner, layouts in pairs(Store()) do
    for id, e in pairs(layouts) do
      if (e.at or 0) < cutoff then
        layouts[id] = nil
      else
        local up, down = LayoutScore(id)
        list[#list + 1] = { owner = owner, entry = e, up = up, down = down }
      end
    end
    if not next(layouts) then Store()[owner] = nil end
  end
  table.sort(list, function(a, b)
    local sa, sb = a.up - a.down, b.up - b.down
    if sa ~= sb then return sa > sb end
    return (a.entry.at or 0) > (b.entry.at or 0)
  end)
  return list
end

---Thumbs up (1), down (-1) or take your vote back (0)
function VoteLayout(id, v)
  db.myVotes = db.myVotes or {}
  if db.myVotes[id] == v then v = 0 end -- clicking the same thumb again takes it back
  db.myVotes[id] = v ~= 0 and v or nil
  Send({ "LV", id, v })
  if ns.RefreshLayouts then Safely("layouts", ns.RefreshLayouts) end
end

------------------------------------------------------------------------
-- Start (after login)
------------------------------------------------------------------------
function StartSharing()
  local MS = _G.MortarStack
  if shareNet or not (MS and MS:Has("Net")) then return end
  local ok, net = pcall(MS:Get("Net").New, {
    prefix = PREFIX,
    channel = VERSION_CHANNEL,
    enabled = ShareOn,
    channelOn = ShareOn,
    priorities = { LQ = 1, LV = 2, LX = 2 },
    print = Print,
    safely = Safely,
    quietly = Safely,
    onReady = function()
      -- ask once what others share
      C_Timer.After(3, function() Send({ "LQ", VERSION }) end)
    end,
  })
  if not (ok and net) then return end
  shareNet = net
  for _, kind in ipairs({ "LH", "LT", "LZ", "LR", "LX", "LV", "LW", "LQ" }) do
    net.Handle(kind, function(sender, fields)
      if net.IsMe and net.IsMe(sender) then return end
      HandleShare(sender, kind, fields)
    end)
  end
  pcall(net.Start)
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Share.lua"] = VERSION
