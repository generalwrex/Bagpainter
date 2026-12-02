-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Guild.lua
-- The guild bank: the GM and officers (C_GuildInfo.IsGuildOfficer) paint one shared layout for
-- the guild's bank and Tidy the open tab with it. Officers with Bag Painter keep each other's
-- copy up to date over the officer addon channel (the game only delivers those to ranks that
-- can read officer chat). Everyone else never sees any of it.
--   db.guildLayouts["Guild-Realm"] = { zones, slots = { ["g<tab>:<slot>"] = zoneID },
--     pins = { ["g<tab>:<slot>"] = itemID }, nextId, rev, by }
--   db.guildSeen["Guild-Realm"][tab][slot] = itemID (what each tab held when you last looked)

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

GUILD_SLOTS, GUILD_PER_COLUMN = 98, 14

------------------------------------------------------------------------
-- Who, which guild, which layout
------------------------------------------------------------------------
function GuildKey()
  local name = GetGuildInfo and GetGuildInfo("player")
  if not name then return end
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or "?"
  return name .. "-" .. realm
end

-- The guild master's name, from the roster (rank 0)
function GuildLeaderName()
  for i = 1, (GetNumGuildMembers and GetNumGuildMembers() or 0) do
    local name, _, rankIndex = GetGuildRosterInfo(i)
    if rankIndex == 0 and name then return Ambiguate and Ambiguate(name, "none") or name end
  end
end
local function SameName(a, b)
  if not (a and b) then return false end
  local function Short(n) return (Ambiguate and Ambiguate(n, "none") or n):lower() end
  return Short(a) == Short(b)
end
-- db.testAsGM (/bp guild testgm): your client acts as the GM, to try the GM's buttons and
-- commands; other officers still only take lock/push/reset from the real GM
function IsGM() return ((IsGuildLeader and IsGuildLeader()) or (db and db.testAsGM)) and true or false end

-- Locked by the GM: officers can look and Tidy, only the GM changes it
function GuildLocked() return GuildLayout().locked and true or false end
function CanEditGuild() return not GuildLocked() or IsGM() end

-- GM and officers (whatever the guild's ranks call them, the game knows)
function IsOfficer()
  if not (IsInGuild and IsInGuild()) then return false end
  if IsGuildLeader and IsGuildLeader() then return true end
  return (C_GuildInfo and C_GuildInfo.IsGuildOfficer and C_GuildInfo.IsGuildOfficer()) and true or false
end

local EMPTY = { zones = {}, slots = {}, pins = {}, cols = {}, nextId = 1, rev = 0 }
function GuildLayout()
  local key = GuildKey()
  if not key then return EMPTY end
  db.guildLayouts = db.guildLayouts or {}
  local l = db.guildLayouts[key]
  if not l then
    l = { zones = {}, slots = {}, pins = {}, cols = {}, nextId = 1, rev = 0 }
    db.guildLayouts[key] = l
  end
  l.zones, l.slots, l.pins, l.cols = l.zones or {}, l.slots or {}, l.pins or {}, l.cols or {}
  l.nextId, l.rev = l.nextId or 1, l.rev or 0
  return l
end

function GuildBankOpen()
  local f = _G.GuildBankFrame
  return (f and f:IsShown()) and true or false
end

-- What the painting panel works on: "bags" (yours) or "guild" (GM and officers). The guild's
-- layout can be painted anywhere (the grid shows its tabs as last seen); Tidy needs the guild bank.
local paintTarget = "bags"
function CanPaintGuild() return IsOfficer() and GuildKey() ~= nil end
function AtGuildBank() return GuildBankOpen() and IsOfficer() end
function PaintingGuild() return paintTarget == "guild" and CanPaintGuild() end
function SetPaintTarget(t)
  paintTarget = (t == "guild") and "guild" or "bags"
end
function PaintTarget() return paintTarget end

---The layout being painted right now (yours, or the guild's while you paint the guild bank).
function EditLayout() return PaintingGuild() and GuildLayout() or Layout() end
---The layout a slot belongs to.
function LayoutOf(place) return IsGuildPlace(place) and GuildLayout() or Layout() end

------------------------------------------------------------------------
-- The guild bank's slots
------------------------------------------------------------------------
-- tab count, names and icons as last seen at the guild bank (for painting it away from the bank)
local function TabsSeen()
  local key = GuildKey()
  if not key then return {} end
  db.guildTabs = db.guildTabs or {}
  db.guildTabs[key] = db.guildTabs[key] or {}
  return db.guildTabs[key]
end
function GuildTabCount()
  local n = GuildBankOpen() and GetNumGuildBankTabs and GetNumGuildBankTabs() or 0
  return (n > 0) and n or (TabsSeen().n or 0)
end
function CurrentGuildTab() return GetCurrentGuildBankTab and GetCurrentGuildBankTab() end

function GuildTabName(tab)
  local name = GetGuildBankTabInfo and GetGuildBankTabInfo(tab)
  if not name or name == "" then name = (TabsSeen()[tab] or {}).name end
  return (name and name ~= "") and ("Guild: " .. name) or ("Guild tab " .. tostring(tab))
end
function GuildTabIcon(tab)
  local _, icon = GetGuildBankTabInfo and GetGuildBankTabInfo(tab)
  return icon or (TabsSeen()[tab] or {}).icon or "Interface\\Icons\\INV_Misc_Bag_10"
end

-- The item in a guild bank slot: live for the open tab, else what you saw there last
function GuildItemID(tab, slot)
  if GuildBankOpen() and tab == CurrentGuildTab() then
    local link = GetGuildBankItemLink and GetGuildBankItemLink(tab, slot)
    return link and LinkID(link) or nil
  end
  local seen = db.guildSeen and db.guildSeen[GuildKey() or ""]
  return seen and seen[tab] and seen[tab][slot]
end

---The item in any painted slot (your bags, the bank, a guild bank tab).
function SlotItem(place, slot)
  if IsGuildPlace(place) then return GuildItemID(GuildTabOf(place), slot) end
  local bag = BagOfPlace(place)
  return bag and GetItemIDAt(bag, slot)
end

local function GuildLocked(tab, slot)
  local _, _, locked = GetGuildBankItemInfo(tab, slot)
  return locked and true or false
end

function SnapshotGuildTab()
  local key, tab = GuildKey(), CurrentGuildTab()
  if not (key and tab and GuildBankOpen()) then return end
  db.guildSeen = db.guildSeen or {}
  db.guildSeen[key] = db.guildSeen[key] or {}
  local t = {}
  for slot = 1, GUILD_SLOTS do
    local link = GetGuildBankItemLink and GetGuildBankItemLink(tab, slot)
    t[slot] = link and LinkID(link) or nil
  end
  db.guildSeen[key][tab] = t
  -- the tabs themselves, for the grid away from the bank
  local seen = TabsSeen()
  seen.n = GetNumGuildBankTabs and GetNumGuildBankTabs() or seen.n
  for i = 1, seen.n or 0 do
    local name, icon = GetGuildBankTabInfo(i)
    if name then seen[i] = { name = name, icon = icon } end
  end
end

------------------------------------------------------------------------
-- Tidy the open guild bank tab
------------------------------------------------------------------------
local function GuildRank(l, id, key)
  local pinned = l.pins[key]
  if pinned then return pinned == id and RANK_PIN or RANK_WRONG end
  local zid = l.slots[key]
  local z = zid and ZoneByID(zid, l)
  if not z then return RANK_FREE end
  return ZoneWants(z, id) or RANK_WRONG
end

-- One move: an item to an empty slot in the same tab that's strictly better for it
local function GuildMove(g)
  local tab, l = g.tab, GuildLayout()
  for slot = 1, GUILD_SLOTS do
    if GuildLocked(tab, slot) then return "wait" end
  end
  for slot = 1, GUILD_SLOTS do
    local id = GuildItemID(tab, slot)
    if id and (g.tries[slot] or 0) < 3 then
      local key = "g" .. tab .. ":" .. slot
      local rank = GuildRank(l, id, key)
      if rank < RANK_PIN then
        -- out of an area it doesn't belong in: anywhere better; otherwise only into a pin or area
        local floor = (rank == RANK_WRONG) and RANK_FREE or math.max(rank + 1, RANK_PROF)
        for want = RANK_PIN, floor, -1 do
          for d = 1, GUILD_SLOTS do
            if d ~= slot and not GuildItemID(tab, d) and GuildRank(l, id, "g" .. tab .. ":" .. d) == want then
              g.tries[slot] = (g.tries[slot] or 0) + 1
              ClearCursor()
              PickupGuildBankItem(tab, slot)
              if not (CursorHasItem and CursorHasItem()) then return "denied" end
              PickupGuildBankItem(tab, d)
              return true
            end
          end
        end
      end
    end
  end
end

local guildRun, guildTicker
local function StopGuildTidy(msg)
  if guildTicker then guildTicker:Cancel(); guildTicker = nil end
  local g = guildRun
  guildRun = nil
  if CursorHasItem and CursorHasItem() then ClearCursor() end
  if not (g and g.manual) then return end
  if msg then Print(msg)
  elseif g.moves > 0 then Print(("Guild bank tab tidied: %d %s."):format(g.moves, g.moves == 1 and "move" or "moves"))
  else Print("This guild bank tab is already where it's painted.") end
end

---Tidy the open guild bank tab by the guild's layout (GM and officers).
function GuildTidy(manual)
  if guildRun then return end
  if not GuildBankOpen() then return manual and Print("Open the guild bank first.") end
  if not IsOfficer() then return manual and Print("Only the GM and officers can tidy the guild bank.") end
  if InCombatLockdown() then return manual and Print("Can't move items in combat.") end
  local tab = CurrentGuildTab()
  if not tab then return end
  guildRun = { tab = tab, moves = 0, tries = {}, manual = manual }
  -- one move at a time: the guild bank waits for the server between moves
  guildTicker = C_Timer.NewTicker(0.25, function()
    Safely("guild tidy", function()
      local g = guildRun
      if not g then return end
      if not GuildBankOpen() or CurrentGuildTab() ~= g.tab then return StopGuildTidy("Stopped: the guild bank tab changed.") end
      if InCombatLockdown() then return StopGuildTidy("Stopped for combat.") end
      if g.moves >= 200 then return StopGuildTidy("Stopped after 200 moves.") end
      local res = GuildMove(g)
      if res == "wait" then return end
      if res == "denied" then return StopGuildTidy("Can't move items in this tab (your rank needs withdraw rights here).") end
      if res then g.moves = g.moves + 1; return end
      StopGuildTidy()
    end)
  end)
end
function GuildTidying() return guildRun ~= nil end

------------------------------------------------------------------------
-- Sharing with the other officers (addon messages on OFFICER)
------------------------------------------------------------------------
local PREFIX, CHUNK = "BPGuild", 230
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end

local function Clean(s) return (tostring(s or ""):gsub("[~,%^|.:]", "")) end
local function Ranges(list)
  table.sort(list)
  local out, i = {}, 1
  while list[i] do
    local a, b = list[i], list[i]
    while list[i + 1] == b + 1 do i = i + 1; b = list[i] end
    out[#out + 1] = (a == b) and tostring(a) or (a .. "-" .. b)
    i = i + 1
  end
  return table.concat(out, ".")
end
local function IdList(t)
  local out = {}
  for id in pairs(t or {}) do out[#out + 1] = tostring(id) end
  table.sort(out)
  return table.concat(out, ".")
end

-- The layout as one line of text: areas, painted slots (as ranges per area and tab), pins
function EncodeGuildLayout(l)
  local recs = { "n," .. (l.nextId or 1) }
  if l.locked then recs[#recs + 1] = "k,1" end
  for _, z in ipairs(l.zones) do
    recs[#recs + 1] = table.concat({ "z", z.id, z.color or 1, z.line or "", z.kind or "", z.sortAZ and 1 or 0,
      Clean(z.name), IdList(z.items), IdList(z.exclude) }, ",")
  end
  local by = {}
  for key, zid in pairs(l.slots) do
    local tab, slot = key:match("^g(%d+):(%d+)$")
    if tab then
      local k = zid .. "," .. tab
      by[k] = by[k] or {}
      table.insert(by[k], tonumber(slot))
    end
  end
  local keys = {}
  for k in pairs(by) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do recs[#recs + 1] = "s," .. k .. "," .. Ranges(by[k]) end
  local pins = {}
  for key, id in pairs(l.pins) do
    local tab, slot = key:match("^g(%d+):(%d+)$")
    if tab then pins[#pins + 1] = "p," .. tab .. "," .. slot .. "," .. id end
  end
  table.sort(pins)
  for _, p in ipairs(pins) do recs[#recs + 1] = p end
  return table.concat(recs, "~")
end

function DecodeGuildLayout(text)
  local l = { zones = {}, slots = {}, pins = {}, cols = {}, nextId = 1 }
  local function Ids(s)
    local t = {}
    for id in tostring(s or ""):gmatch("%d+") do t[tonumber(id)] = true end
    return t
  end
  for rec in (text .. "~"):gmatch("(.-)~") do
    local f = {}
    for v in (rec .. ","):gmatch("(.-),") do f[#f + 1] = v end
    if f[1] == "k" then
      l.locked = (f[2] == "1") or nil
    elseif f[1] == "n" then
      l.nextId = tonumber(f[2]) or 1
    elseif f[1] == "z" and tonumber(f[2]) then
      local z = { id = tonumber(f[2]), color = tonumber(f[3]) or 1, line = tonumber(f[4]),
        kind = (f[5] ~= "" and f[5]) or nil, sortAZ = (f[6] == "1") or nil,
        name = (f[7] ~= "" and f[7]) or nil, items = Ids(f[8]) }
      local ex = Ids(f[9])
      if next(ex) then z.exclude = ex end
      l.zones[#l.zones + 1] = z
    elseif f[1] == "s" and tonumber(f[2]) and tonumber(f[3]) then
      local zid, tab = tonumber(f[2]), tonumber(f[3])
      for part in (tostring(f[4] or "") .. "."):gmatch("(.-)%.") do
        local a, b = part:match("^(%d+)%-(%d+)$")
        a, b = tonumber(a or part), tonumber(b or part)
        if a and b and b - a < GUILD_SLOTS then
          for slot = a, b do l.slots["g" .. tab .. ":" .. slot] = zid end
        end
      end
    elseif f[1] == "p" and tonumber(f[2]) and tonumber(f[3]) and tonumber(f[4]) then
      l.pins["g" .. f[2] .. ":" .. f[3]] = tonumber(f[4])
    end
  end
  return l
end

local queue, sender = {}, nil
local function Send(msg)
  queue[#queue + 1] = msg
  if sender then return end
  sender = C_Timer.NewTicker(0.2, function()
    local m = table.remove(queue, 1)
    if not m then sender:Cancel(); sender = nil return end
    if IsOfficer() and C_ChatInfo and C_ChatInfo.SendAddonMessage then
      pcall(C_ChatInfo.SendAddonMessage, PREFIX, m, "OFFICER")
    end
  end)
end

-- force: the GM's copy replaces everyone's, whatever version they have
local function SendLayout(force)
  local l = GuildLayout()
  if not (IsOfficer() and GuildKey()) then return end
  local text = EncodeGuildLayout(l)
  local n = math.max(1, math.ceil(#text / CHUNK))
  for i = 1, n do
    Send(("L^%d^%d^%d^%s^%s"):format(l.rev, n, i, force and "F" or "-", text:sub((i - 1) * CHUNK + 1, i * CHUNK)))
  end
end

local function Hello()
  if IsOfficer() and GuildKey() then Send("H^" .. GuildLayout().rev) end
end
GuildHello = Hello

local baseline = {}  -- [guild] = the encoded layout as last sent or received (changes = your edits)
local pendingSend, lastHelloReply, heardRev = nil, 0, 0
local function SendSoon(delay)
  if pendingSend then return end
  local rev = GuildLayout().rev
  pendingSend = C_Timer.NewTimer(delay, function()
    pendingSend = nil
    -- someone else already sent this one (or a newer one): no need
    if heardRev >= rev and GuildLayout().rev <= heardRev then return end
    SendLayout()
  end)
end

-- Your edits: noticed by comparing with the last shared copy; the new version goes out after a
-- short pause (so a drag of many slots is one update)
local editTicker = C_Timer.NewTicker(2, function()
  Safely("guild sync", function()
    local key = GuildKey()
    if not (key and IsOfficer()) then return end
    local l = GuildLayout()
    local text = EncodeGuildLayout(l)
    if baseline[key] == nil then baseline[key] = text return end
    if text ~= baseline[key] and not CanEditGuild() then
      -- locked by the GM: put it back the way it was
      local old = DecodeGuildLayout(baseline[key])
      l.zones, l.slots, l.pins, l.nextId, l.locked = old.zones, old.slots, old.pins, old.nextId, old.locked
      Print("The guild bank layout is locked by the GM.")
      if PaintingGuild() and LayoutChanged then LayoutChanged() end
      return
    end
    if text ~= baseline[key] then
      baseline[key] = text
      l.rev = math.max((l.rev or 0) + 1, GetServerTime and GetServerTime() or 0)
      l.by = PlayerFullName and PlayerFullName() or UnitName("player")
      heardRev = 0
      SendSoon(2)
    end
  end)
end)

local function Bump()
  local l, key = GuildLayout(), GuildKey()
  l.rev = math.max((l.rev or 0) + 1, GetServerTime and GetServerTime() or 0)
  l.by = PlayerFullName and PlayerFullName() or UnitName("player")
  baseline[key or ""] = EncodeGuildLayout(l)
end

---/bp guild [lock | unlock | push | reset]: the guild bank layout (lock/unlock/push/reset are the GM's)
function GuildCommand(arg)
  arg = (arg or ""):lower()
  if not GuildKey() then return Print("You're not in a guild.") end
  if not IsOfficer() then return Print("The guild bank layout is for the GM and officers.") end
  local l = GuildLayout()
  if arg == "" or arg == "status" then
    local areas = #l.zones
    local painted = 0
    for _ in pairs(l.slots) do painted = painted + 1 end
    Print(("Guild bank layout: %d areas, %d painted slots, %s%s."):format(areas, painted,
      l.locked and "locked by the GM" or "not locked", l.by and (", last change by " .. l.by) or ""))
    Print("GM: " .. (GuildLeaderName() or "?") .. (db.testAsGM and " (you're testing as the GM)" or "") ..
      ". GM commands: /bp guild lock, unlock, push, reset. Test them: /bp guild testgm.")
    return
  end
  if arg == "testgm" then
    db.testAsGM = not db.testAsGM or nil
    Print(db.testAsGM and "Test: you act as the GM on your screen (other officers still only listen to the real GM). /bp guild testgm again to stop."
      or "Test GM off.")
    if PaintingGuild() and LayoutChanged then LayoutChanged() end
    return
  end
  if not IsGM() then return Print("Only the GM can do that. (/bp guild testgm to try it as the GM)") end
  if arg == "lock" then
    l.locked = true; Bump(); SendLayout(true)
    Print("Guild bank layout locked: officers can look and Tidy, only you change it.")
  elseif arg == "unlock" then
    l.locked = nil; Bump(); SendLayout(true)
    Print("Guild bank layout unlocked: officers can change it again.")
  elseif arg == "push" then
    Bump(); SendLayout(true)
    Print("Sent your guild bank layout to the officers online; it replaces theirs.")
  elseif arg == "reset" then
    l.zones, l.slots, l.pins, l.nextId = {}, {}, {}, 1
    Bump(); SendLayout(true)
    Print("Guild bank layout cleared for everyone.")
  else
    Print("Use /bp guild, or (GM) /bp guild lock, unlock, push, reset.")
  end
  if PaintingGuild() and LayoutChanged then LayoutChanged() end
end

local incoming = {}
local function Receive(msg, from)
  local kind = msg:match("^(%a)%^")
  local l = GuildLayout()
  if kind == "H" then
    local rev = tonumber(msg:match("^H%^(%d+)")) or 0
    if rev < l.rev then
      SendSoon(1 + math.random() * 3)       -- ours is newer: one of us sends it
    elseif rev > l.rev and GetTime() - lastHelloReply > 10 then
      lastHelloReply = GetTime()
      Hello()                                -- theirs is newer: ask for it
    end
  elseif kind == "L" then
    local rev, n, i, flag, part = msg:match("^L%^(%d+)%^(%d+)%^(%d+)%^([F%-])%^(.*)$")
    rev, n, i = tonumber(rev), tonumber(n), tonumber(i)
    if not (rev and n and i and n <= 60) then return end
    local fromGM = SameName(from, GuildLeaderName())
    local force = flag == "F" and fromGM   -- only the GM can replace everyone's copy
    if rev >= l.rev then heardRev = math.max(heardRev, rev) end
    if rev <= l.rev and not force then return end
    local id = from .. "^" .. rev
    local buf = incoming[id] or { n = n, got = 0, parts = {} }
    incoming[id] = buf
    if not buf.parts[i] then buf.parts[i] = part; buf.got = buf.got + 1 end
    if buf.got < buf.n then return end
    incoming[id] = nil
    local new = DecodeGuildLayout(table.concat(buf.parts))
    -- locked: nobody but the GM unlocks it or changes it (a locked copy passed along is fine)
    if l.locked and not fromGM and not new.locked then return end
    l.zones, l.slots, l.pins, l.locked = new.zones, new.slots, new.pins, new.locked
    l.nextId = force and new.nextId or math.max(new.nextId, l.nextId or 1)
    l.rev, l.by = rev, from
    baseline[GuildKey() or ""] = EncodeGuildLayout(l)
    if PaintingGuild() and LayoutChanged then LayoutChanged() end
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("GUILDBANKBAGSLOTS_CHANGED")
ev:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  Safely("guild", function()
    if event == "CHAT_MSG_ADDON" then
      if a1 ~= PREFIX or a3 ~= "OFFICER" or not IsOfficer() then return end
      local me = UnitName("player")
      local from = Ambiguate and Ambiguate(a4 or "", "none") or a4
      if not from or from == me then return end
      Receive(a2 or "", from)
    elseif event == "PLAYER_LOGIN" then
      -- the roster tells the game who's an officer (C_GuildInfo.IsGuildOfficer)
      if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
      C_Timer.After(10, function() Safely("guild sync", Hello) end)
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
      SnapshotGuildTab()
      if PaintingGuild() and ns.RefreshBagPaint then ns.RefreshBagPaint() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
      -- at the guild bank: check you have the newest layout
      if Enum and Enum.PlayerInteractionType and a1 == Enum.PlayerInteractionType.GuildBanker then
        C_Timer.After(1, function() Safely("guild sync", Hello) end)
      end
    end
  end)
end)

ns.stamps = ns.stamps or {}
ns.stamps["Core/Guild.lua"] = VERSION
