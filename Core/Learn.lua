-- Bag Painter by generalwrex. Created 2026-12-02.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Learn.lua
-- Learn my bags: your bags are already sorted the way you like, so paint that for you.
--   "type":  areas by what's there (herbs where your herbs are, potions where your potions are...),
--            empty slots between two slots of the same area join it, and anything that fits no
--            kind (hearthstone, odd items) gets pinned where it is.
--   "exact": every item pinned to the slot it's in now.
-- Nothing moves: what's in your bags right now already sits where its new layout says.
-- The bank is learned too when it's open, or the next time you open it.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

-- Which kind an item is learned as: the most specific first, the catch-alls last.
-- (To vendor / To destroy aren't learned: gray junk covers grays.)
local LEARN_KINDS = { "junk", "potions", "food", "bandages", "enhance", "cloth", "leather", "metal", "herbs",
  "cookmats", "enchmats", "elemental", "parts", "deciphered", "undeciphered", "scrolls", "quest", "recipes",
  "keys", "gear" }
local CATCH_ALL = { "tradegoods", "consumables" }
LOOT_JUNK_SLOTS = 8 -- how many of the slots loot lands in first become the junk area

local function KindOK(key)
  local k = AreaKind(key)
  if not k then return false end
  if k.needs and not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(k.needs)) then return false end
  return not k.module or ModuleOn(k.module)
end

-- "kind:<key>", "prof:<line>" or nil (pinned instead)
function LearnGroupOf(id)
  for _, key in ipairs(LEARN_KINDS) do
    if KindOK(key) and KindWants(key, id) then return "kind:" .. key end
  end
  local profs = ProfsFor(id)
  if profs[1] then return "prof:" .. profs[1] end
  for _, key in ipairs(CATCH_ALL) do
    if KindOK(key) and KindWants(key, id) then return "kind:" .. key end
  end
end

-- What's in a place right now (bags always; the bank when open)
local function ReadPlace(place)
  local bag = BagOfPlace(place)
  if not bag then return nil end
  local n = GetNumSlots(bag) or 0
  if n == 0 then return nil end
  local t = { n = n }
  for slot = 1, n do t[slot] = GetItemIDAt(bag, slot) end
  return t
end

function LearnPlaces(where)
  local places = {}
  if where ~= "bank" then
    for _, bag in ipairs(BagIDs()) do places[#places + 1] = "b" .. bag end
  end
  if where ~= "bags" and bankOpen then
    for i = 1, #AllBankIDs() do places[#places + 1] = i end
  end
  return places
end

-- The area for a group: one you already have for it, or a new one
local function ZoneFor(l, group, made)
  if made[group] then return made[group] end
  local what, val = group:match("^(%a+):(.+)$")
  for _, z in ipairs(l.zones) do
    if what == "kind" and z.kind == val and not z.line then made[group] = z; return z end
    if what == "prof" and tostring(z.line) == val and not z.kind then made[group] = z; return z end
  end
  -- (your own layout even while the guild bank is being painted)
  local used = {}
  for _, other in ipairs(l.zones) do used[other.color or 0] = true end
  local color = 1
  while used[color] and color < #ZONE_COLORS do color = color + 1 end
  local z = { id = l.nextId, line = what == "prof" and (tonumber(val) or val) or nil, items = {}, color = color }
  l.nextId = l.nextId + 1
  l.zones[#l.zones + 1] = z
  if what == "kind" then z.kind = val end
  made[group] = z
  return z
end

local undo -- the layout before the last learn (this session)
function CanUndoLearn() return undo ~= nil and undo.key == CharKey() end
function UndoLearn()
  if not CanUndoLearn() then return Print("Nothing to undo.") end
  local l = Layout()
  l.zones, l.slots, l.pins, l.nextId = undo.zones, undo.slots, undo.pins, undo.nextId
  undo = nil
  Print("Put your layout back the way it was.")
  if LayoutChanged then Safely("layout", LayoutChanged) end
end

---Learn your layout from where things are now.
---opts: how = "type" | "exact"; where = "bags" | "bank" | "all" (default all: the bank when open,
---else it's learned the next time you open it); replace = clear the paint there first (default:
---only slots nobody painted); quiet = no chat line. Returns areas made, slots painted, pins.
function LearnLayout(opts)
  opts = opts or {}
  local how, where = opts.how or "type", opts.where or "all"
  local l = Layout()
  if not opts.noUndo then
    undo = { key = CharKey(), zones = CopyDeep(l.zones), slots = CopyDeep(l.slots), pins = CopyDeep(l.pins), nextId = l.nextId }
  end
  local places = LearnPlaces(where)
  if opts.replace then
    local mine = {}
    for _, p in ipairs(places) do mine[tostring(p)] = true end
    for _, t in ipairs({ l.slots, l.pins }) do
      for key in pairs(t) do
        local p = SplitKey(key)
        if p ~= nil and mine[tostring(p)] then t[key] = nil end
      end
    end
  end
  local zonesBefore = #l.zones
  local made, painted, pinned = {}, 0, 0
  local function Free(key) return l.slots[key] == nil and l.pins[key] == nil end
  -- 1) what each item is, everywhere first (so tiny groups can fold into bigger ones)
  local read, groupOf, count = {}, {}, {}
  for _, place in ipairs(places) do
    local items = ReadPlace(place)
    if items then
      read[#read + 1] = { place = place, items = items }
      for slot = 1, items.n do
        local id = items[slot]
        if id and how == "type" and Free(SlotKey(place, slot)) then
          local g = LearnGroupOf(id)
          groupOf[id] = g
          if g then count[g] = (count[g] or 0) + 1 end
        end
      end
    end
  end
  -- too many little areas: crafting kinds become "All trade goods", consumable kinds "All consumables"
  local FOLD = { cloth = "tradegoods", leather = "tradegoods", metal = "tradegoods", herbs = "tradegoods",
    cookmats = "tradegoods", enchmats = "tradegoods", elemental = "tradegoods", parts = "tradegoods",
    potions = "consumables", food = "consumables", bandages = "consumables", enhance = "consumables" }
  local groups = 0
  for _ in pairs(count) do groups = groups + 1 end
  if groups + #l.zones > 12 then
    for id, g in pairs(groupOf) do
      local to = FOLD[g:match("^kind:(.+)$") or ""]
      if to then groupOf[id] = "kind:" .. to end
    end
    count = {}
    for _, r in ipairs(read) do
      for slot = 1, r.items.n do
        local g = r.items[slot] and groupOf[r.items[slot]]
        if g then count[g] = (count[g] or 0) + 1 end
      end
    end
  end
  for _, r in ipairs(read) do
    local place, items = r.place, r.items
    do
      -- 2) each item: its area, or pinned where it is (one lone item isn't worth an area)
      local zoneAt = {}
      for slot = 1, items.n do
        local id, key = items[slot], SlotKey(place, slot)
        if id and Free(key) then
          local group = groupOf[id]
          if group and (count[group] or 0) > 1 then
            local z = ZoneFor(l, group, made)
            l.slots[key] = z.id
            zoneAt[slot] = z.id
            painted = painted + 1
          else
            l.pins[key] = id
            pinned = pinned + 1
          end
        elseif l.slots[key] then
          zoneAt[slot] = l.slots[key]
        end
      end
      -- 3) empty slots between two slots of the same area join it (the gaps in a herb row)
      if how == "type" then
        local last, lastZone
        for slot = 1, items.n do
          local key = SlotKey(place, slot)
          if zoneAt[slot] then
            if lastZone == zoneAt[slot] and last and slot - last > 1 then
              for s = last + 1, slot - 1 do
                local k2 = SlotKey(place, s)
                if not items[s] and Free(k2) then l.slots[k2] = lastZone; painted = painted + 1 end
              end
            end
            last, lastZone = slot, zoneAt[slot]
          elseif items[slot] or not Free(key) then
            last, lastZone = nil, nil -- something else in between: not one area
          end
        end
      end
    end
  end
  -- 4) where loot lands (the first empty slots, backpack first) is your gray junk area: new loot
  -- shows up there and Tidy takes what isn't junk to its own spot. Setting learnLootJunk.
  local lootJunk = 0
  if how == "type" and where ~= "bank" and Settings().learnLootJunk ~= false and KindOK("junk") then
    local full = {}
    for _, r in ipairs(read) do
      for slot = 1, r.items.n do if r.items[slot] then full[SlotKey(r.place, slot)] = true end end
    end
    for _, key in ipairs(BagSlotList()) do
      if lootJunk >= LOOT_JUNK_SLOTS then break end
      if not full[key] and Free(key) then
        l.slots[key] = ZoneFor(l, "kind:junk", made).id
        lootJunk = lootJunk + 1
        painted = painted + 1
      end
    end
  end
  local newAreas = #l.zones - zonesBefore
  -- the bank isn't open: learn it the next time it is
  if where == "all" and not bankOpen then l.learnBank = { how = how, replace = opts.replace } end
  if not opts.quiet then
    local parts = {}
    if how == "type" then parts[#parts + 1] = ("%d slots in %d areas"):format(painted, #l.zones) end
    if pinned > 0 then parts[#parts + 1] = ("%d %s pinned where %s"):format(pinned, pinned == 1 and "item" or "items", pinned == 1 and "it is" or "they are") end
    if lootJunk > 0 then parts[#parts + 1] = ("the %d slots where loot lands are your junk area"):format(lootJunk) end
    Print("Learned your " .. (bankOpen and where ~= "bags" and "bags and bank" or "bags") .. ": " ..
      (#parts > 0 and table.concat(parts, ", ") or "nothing new to learn") .. "." ..
      ((where == "all" and not bankOpen) and " Your bank gets learned the next time you open it." or "") ..
      (CanUndoLearn() and " |cff999999(/bp learn undo)|r" or ""))
  end
  if LayoutChanged then Safely("layout", LayoutChanged) end
  return newAreas, painted, pinned
end

-- The bank opened and is waiting to be learned (set when you learned away from it)
function LearnPendingBank()
  local l = Layout()
  local pending = l.learnBank
  if not (pending and bankOpen) then return end
  l.learnBank = nil
  local _, painted, pinned = LearnLayout({ how = pending.how, where = "bank", replace = pending.replace, quiet = true, noUndo = true })
  Print(("Learned your bank too: %d slots painted, %d pinned."):format(painted or 0, pinned or 0))
end

------------------------------------------------------------------------
-- Ready-made layouts for your bags (not the bank). Blocks are counted over your normal bags in
-- order (backpack first): "front" from the first slot, "back" from the very last one. A number is
-- slots, a string like "30%" is that share of all your bag slots. Your professions' mats
-- (Tradekeeper) take the place of "mats" when you have any; else it's All trade goods.
------------------------------------------------------------------------
PRESETS = {
  { key = "basics", name = "Just the basics",
    text = "Consumables up front, quest items next to them, gray junk at the very end. The rest stays free for loot.",
    front = { { "consumables", 8 }, { "quest", 4 } }, back = { { "junk", 4 } } },
  { key = "crafter", name = "Crafter",
    text = "The basics, plus a big block for crafting mats at the back (one per profession with Tradekeeper).",
    front = { { "consumables", 8 }, { "quest", 4 } }, back = { { "junk", 4 }, { "mats", "35%" } } },
  { key = "gatherer", name = "Gatherer",
    text = "The basics, plus herbs, ore and stone, leather and cloth each in their own block at the back.",
    front = { { "consumables", 6 }, { "quest", 2 } },
    back = { { "junk", 4 }, { "cloth", "10%" }, { "leather", "10%" }, { "metal", "12%" }, { "herbs", "12%" } } },
  { key = "adventurer", name = "Adventurer",
    text = "Potions, food, bandages and oils each up front, a gear block for spare sets, junk at the end.",
    front = { { "potions", 4 }, { "food", 4 }, { "bandages", 2 }, { "enhance", 2 }, { "quest", 4 } },
    back = { { "junk", 4 }, { "gear", 8 } } },
}
function PresetByKey(key)
  for _, p in ipairs(PRESETS) do if p.key == key then return p end end
end

-- your normal bags' slots in order, the order loot fills them (the reagent bag only holds
-- reagents: left out)
function BagSlotList()
  local list = {}
  for _, bag in ipairs(BagIDs()) do
    local isReagent = (REAGENT_BAG and bag == REAGENT_BAG) or (Enum and Enum.BagIndex and bag == Enum.BagIndex.ReagentBag)
    if not isReagent then
      for slot = 1, GetNumSlots(bag) or 0 do list[#list + 1] = SlotKey("b" .. bag, slot) end
    end
  end
  return list
end

---Paint a ready-made layout on your bags (replaces their paint and pins; /bp learn undo puts it back).
function ApplyPreset(key)
  local p = PresetByKey(key)
  if not p then return Print("No layout called " .. tostring(key) .. ".") end
  local l = Layout()
  undo = { key = CharKey(), zones = CopyDeep(l.zones), slots = CopyDeep(l.slots), pins = CopyDeep(l.pins), nextId = l.nextId }
  for _, t in ipairs({ l.slots, l.pins }) do
    for k in pairs(t) do
      local place = SplitKey(k)
      if place ~= nil and not IsBankPlace(place) and not IsGuildPlace(place) then t[k] = nil end
    end
  end
  local slots = BagSlotList()
  local total = #slots
  local function Size(n)
    if type(n) == "string" then n = math.floor(total * (tonumber(n:match("%d+")) or 0) / 100) end
    return math.max(1, n)
  end
  -- "mats": your crafting professions (Tradekeeper), else All trade goods
  local function Expand(list)
    local out = {}
    for _, blk in ipairs(list) do
      if blk[1] == "mats" then
        local profs = {}
        for _, line in ipairs(PROF_ORDER) do
          if KnowsProfession(line) then profs[#profs + 1] = line end
        end
        if #profs > 0 then
          local each = math.max(2, math.floor(Size(blk[2]) / #profs))
          for _, line in ipairs(profs) do out[#out + 1] = { "prof:" .. line, each } end
        else
          out[#out + 1] = { "kind:tradegoods", blk[2] }
        end
      elseif KindOK(blk[1]) then
        out[#out + 1] = { "kind:" .. blk[1], blk[2] }
      end
    end
    return out
  end
  local made, painted = {}, 0
  local used = {}
  local function Fill(blocks, fromBack)
    local i = fromBack and total or 1
    for _, blk in ipairs(blocks) do
      local z = ZoneFor(l, blk[1], made)
      for _ = 1, Size(blk[2]) do
        if i < 1 or i > total or used[i] then break end
        l.slots[slots[i]] = z.id
        used[i] = true
        painted = painted + 1
        i = i + (fromBack and -1 or 1)
      end
    end
  end
  Fill(Expand(p.front or {}), false)
  Fill(Expand(p.back or {}), true)
  l.on = true
  Print(("%s: %d of your %d bag slots painted. Tidy puts your things in (opening your bags does too). |cff999999(/bp learn undo)|r")
    :format(p.name, painted, total))
  if LayoutChanged then Safely("layout", LayoutChanged) end
  return painted
end

-- /bp learn [exact] [replace] [bags] | /bp learn undo
function LearnCommand(arg)
  arg = (arg or ""):lower()
  if arg:find("undo") then return UndoLearn() end
  if InCombatLockdown() then return Print("After combat.") end
  LearnLayout({
    how = arg:find("exact") and "exact" or "type",
    replace = arg:find("replace") and true or nil,
    where = arg:find("bags") and "bags" or "all",
  })
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Learn.lua"] = VERSION
