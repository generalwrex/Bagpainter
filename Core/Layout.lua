-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Layout.lua
-- Layout: you paint areas of your bank and your own bags (any bags, as many areas as you
-- like) and say what goes in each (a profession's mats, a list of items, or nothing: keep it
-- clear). Pins put an item in one exact slot. Deposits and withdrawals follow the layout;
-- "Rearrange" also moves what's already there to where it belongs.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

-- Per character (each bank is different), kept with the character's other settings:
--   layout = { on, rearrange, full = "free" | "keep",
--              zones = { { id, name, line, items = { [itemID] = true }, color } },
--              slots = { ["place:slot"] = zoneID },
--              pins  = { ["place:slot"] = itemID },
--              cols  = { [place] = columns shown in the painter } }
-- A place is a bank bag (1 = the bank itself, 2 = its first bag...) or one of your own bags
-- ("b0" = backpack, "b1".."b4", "b5" = reagent bag on Forever).
-- How good a slot is for an item (higher wins; a move only ever goes to a better slot):
RANK_PIN, RANK_LISTED, RANK_PROF, RANK_FREE, RANK_WRONG = 4, 3, 2, 1, 0

JUNK_COLOR = { 0.62, 0.62, 0.62 } -- gray, like gray-quality items
ZONE_COLORS = {
  { 0.62, 0.42, 1.00 }, { 0.30, 0.75, 1.00 }, { 0.35, 0.90, 0.40 }, { 1.00, 0.80, 0.20 },
  { 1.00, 0.45, 0.30 }, { 1.00, 0.45, 0.80 }, { 0.40, 0.95, 0.85 }, { 0.80, 0.65, 0.45 },
  { 0.70, 0.90, 0.30 }, { 0.55, 0.55, 0.60 },
}

function Layout(key)
  local s = MySettings(key)
  local l = s.layout
  if not l then
    l = { on = true, rearrange = false, full = "free", zones = {}, slots = {}, pins = {}, cols = {}, nextId = 1 }
    s.layout = l
  end
  l.zones, l.slots, l.pins, l.cols = l.zones or {}, l.slots or {}, l.pins or {}, l.cols or {}
  l.nextId = l.nextId or 1
  -- the first test copies kept pins the other way round ([itemID] = "place:slot")
  local old = {}
  for k, v in pairs(l.pins) do
    if type(k) == "number" and type(v) == "string" then old[k] = v end
  end
  for k, v in pairs(old) do l.pins[k] = nil; l.pins[v] = k end
  return l
end

-- Is the layout in charge of where things go?
function LayoutOn()
  if not ModuleOn("Layout") then return false end
  local l = Layout()
  return l.on and (next(l.slots) ~= nil or next(l.pins) ~= nil)
end

function SlotKey(place, slot) return place .. ":" .. slot end
function SplitKey(key)
  local place, slot = key:match("^([bg]?%d+):(%d+)$")
  if not place then return end
  return tonumber(place) or place, tonumber(slot)
end

function IsBankPlace(place) return type(place) == "number" end
-- a guild bank tab ("g1".."g8"): painted in the guild's shared layout (Core/Guild.lua)
function IsGuildPlace(place) return type(place) == "string" and place:match("^g%d+$") ~= nil end
function GuildTabOf(place) return IsGuildPlace(place) and tonumber(place:sub(2)) or nil end

-- Container ID <-> place
function PlaceOf(bag)
  for i, b in ipairs(AllBankIDs()) do if b == bag then return i end end
  for _, b in ipairs(BagIDs()) do if b == bag then return "b" .. bag end end
end
TabOf = PlaceOf
function BagOfPlace(place)
  if IsBankPlace(place) then return AllBankIDs()[place] end
  return tonumber(tostring(place):match("^b(%d+)$"))
end
BagOfTab = BagOfPlace

function PlaceName(place)
  if IsGuildPlace(place) then return GuildTabName and GuildTabName(GuildTabOf(place)) or ("Guild tab " .. GuildTabOf(place)) end
  if IsBankPlace(place) then return place == 1 and "Bank" or ("Bank bag " .. (place - 1)) end
  local bag = BagOfPlace(place)
  if bag == 0 then return "Backpack" end
  if REAGENT_BAG and bag == REAGENT_BAG then return "Reagent bag" end
  return "Bag " .. tostring(bag)
end
TabName = PlaceName

-- Short name for the painter's buttons
function PlaceShort(place)
  if IsGuildPlace(place) then return "Tab" .. GuildTabOf(place) end
  if IsBankPlace(place) then return place == 1 and "Bank" or ("Bag" .. (place - 1)) end
  local bag = BagOfPlace(place)
  if bag == 0 then return "Pack" end
  if REAGENT_BAG and bag == REAGENT_BAG then return "Reag" end
  return "Bag" .. tostring(bag)
end

-- l: which layout (yours by default while you paint your bags, the guild's while you paint the
-- guild bank; the moving code always passes yours)
function ZoneByID(id, l)
  for _, z in ipairs((l or EditLayout()).zones) do if z.id == id then return z end end
end

-- Kinds of things an area can hold besides a profession's mats (z.kind). Tidy and Rearrange put
-- them in their area on the side they're on (bags or bank); only mats ever cross between the two.
-- Deciphered / undeciphered scrolls show up when Scrollkeeper is loaded (it knows which is which).
local function SK() return _G.ScrollkeeperNS end
local readNeeds = {}
local function NeedsComprehension(id)
  if readNeeds[id] ~= nil then return readNeeds[id] end
  local sk = SK()
  if not (sk and sk.RequirementFromLines and C_TooltipInfo and C_TooltipInfo.GetItemByID) then return false end
  local ok, data = pcall(InGlobal, C_TooltipInfo.GetItemByID, id)
  if not (ok and type(data) == "table" and type(data.lines) == "table") then return false end
  local okR, needs = pcall(sk.RequirementFromLines, data.lines)
  readNeeds[id] = (okR and needs ~= nil) and true or false
  return readNeeds[id]
end
local function IsScroll(id)
  local c, s = ItemClass(id)
  return c == 0 and s == 4
end
local function Quality(id)
  local q = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
  return q
end
AREA_KINDS = {
  { "potions", "Potions and elixirs", function(id) local c, s = ItemClass(id); return c == 0 and (s == 1 or s == 2 or s == 3) end },
  { "food", "Food and drink", function(id) local c, s = ItemClass(id); return c == 0 and s == 5 end },
  { "bandages", "Bandages", function(id) local c, s = ItemClass(id); return c == 0 and s == 7 end },
  { "enhance", "Oils and enhancements", function(id) local c, s = ItemClass(id); return c == 0 and s == 6 end },
  { "consumables", "All consumables", function(id) local c = ItemClass(id); return c == 0 and not IsScroll(id) end },
  -- crafting mats by item type (works without Tradekeeper; with it, a profession's own mats are exact)
  { "tradegoods", "All trade goods", function(id) return ItemClass(id) == 7 end, trade = true },
  { "cloth", "Cloth", function(id) local c, s = ItemClass(id); return c == 7 and s == 5 end, trade = true },
  { "leather", "Leather and hides", function(id) local c, s = ItemClass(id); return c == 7 and s == 6 end, trade = true },
  { "metal", "Metal and stone", function(id) local c, s = ItemClass(id); return c == 7 and s == 7 end, trade = true },
  { "herbs", "Herbs", function(id) local c, s = ItemClass(id); return c == 7 and s == 9 end, trade = true },
  { "cookmats", "Cooking ingredients", function(id) local c, s = ItemClass(id); return c == 7 and s == 8 end, trade = true },
  { "enchmats", "Enchanting mats", function(id) local c, s = ItemClass(id); return c == 7 and s == 12 end, trade = true },
  { "elemental", "Elemental", function(id) local c, s = ItemClass(id); return c == 7 and s == 10 end, trade = true },
  { "parts", "Parts and devices", function(id) local c, s = ItemClass(id); return c == 7 and (s == 1 or s == 2 or s == 3) end, trade = true },
  { "scrolls", "Scrolls", IsScroll },
  { "deciphered", "Deciphered scrolls", function(id)
      local sk = SK()
      return IsScroll(id) and sk and sk.IsMageScroll and sk.IsMageScroll(id) and not NeedsComprehension(id) or false
    end, needs = "Scrollkeeper" },
  { "undeciphered", "Undeciphered scrolls", function(id) return IsScroll(id) and NeedsComprehension(id) end, needs = "Scrollkeeper" },
  { "quest", "Quest items", function(id) return ItemClass(id) == 12 end },
  { "gear", "Gear", function(id) local c = ItemClass(id); return c == 2 or c == 4 end },
  { "recipes", "Recipes", function(id) return ItemClass(id) == 9 end },
  { "keys", "Keys", function(id) return ItemClass(id) == 13 end },
  { "junk", "Gray junk", function(id) return Quality(id) == 0 end },
  { "vendor", "To vendor", function(id) return MarkOf(id) == "sell" or Quality(id) == 0 end, module = "Marks" },
  { "destroy", "To destroy", function(id) return MarkOf(id) == "destroy" end, module = "Marks" },
}
local kindByKey = {}
for _, k in ipairs(AREA_KINDS) do kindByKey[k[1]] = k end
function AreaKind(key) return kindByKey[key] end
-- kinds that work right now (Scrollkeeper's only with Scrollkeeper loaded)
function AreaKindsAvailable()
  local out = {}
  for _, k in ipairs(AREA_KINDS) do
    local addonOK = not k.needs or (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(k.needs))
    if addonOK and (not k.module or ModuleOn(k.module)) then out[#out + 1] = k end
  end
  return out
end
function KindWants(key, id)
  local k = kindByKey[key]
  if not (k and id) then return false end
  local ok, yes = pcall(k[3], id)
  return ok and yes and true or false
end

function ZoneLabel(z)
  if not z then return "?" end
  if z.name and z.name ~= "" then return z.name end
  if z.line then return ProfName(z.line) end
  if z.kind and kindByKey[z.kind] then return kindByKey[z.kind][2] end
  if next(z.items or {}) then return "My items" end
  return "Keep clear"
end

function ZoneColor(z)
  -- a color picked with the color picker wins over the preset
  if z and type(z.rgb) == "table" and z.rgb[1] then return z.rgb[1], z.rgb[2], z.rgb[3] end
  -- junk is always gray (until someone picks a color for it)
  if z and z.kind == "junk" and not z.line then return JUNK_COLOR[1], JUNK_COLOR[2], JUNK_COLOR[3] end
  local c = ZONE_COLORS[((z and z.color or 1) - 1) % #ZONE_COLORS + 1]
  return c[1], c[2], c[3]
end

function NewZone(line)
  local l = EditLayout()
  local used = {}
  for _, z in ipairs(l.zones) do used[z.color or 0] = true end
  local color = 1
  while used[color] and color < #ZONE_COLORS do color = color + 1 end
  local z = { id = l.nextId, line = line, items = {}, color = color }
  l.nextId = l.nextId + 1
  l.zones[#l.zones + 1] = z
  return z
end

function DeleteZone(id)
  local l = EditLayout()
  for i, z in ipairs(l.zones) do if z.id == id then table.remove(l.zones, i) break end end
  for key, zid in pairs(l.slots) do if zid == id then l.slots[key] = nil end end
end

function ZoneSize(id)
  local n = 0
  for _, zid in pairs(EditLayout().slots) do if zid == id then n = n + 1 end end
  return n
end

-- Paint (or clear, with zoneID nil) one slot
function PaintSlot(place, slot, zoneID)
  LayoutOf(place).slots[SlotKey(place, slot)] = zoneID
end

-- Pin an item to a slot. An item can have pins in your bags and in the bank (or several).
function PinItem(id, place, slot)
  LayoutOf(place).pins[SlotKey(place, slot)] = id
end
function UnpinSlot(key) LayoutOf(SplitKey(key)).pins[key] = nil end
function PinnedAt(key) return LayoutOf(SplitKey(key)).pins[key] end

-- Does this area want the item? RANK_LISTED (on its list), RANK_PROF (its profession uses it) or nil
-- Items on its keep-out list never go there, even when its profession uses them.
function ZoneWants(z, id)
  if z.exclude and z.exclude[id] then return nil end
  if z.items and z.items[id] then return RANK_LISTED end
  if z.kind and KindWants(z.kind, id) then return RANK_PROF end
  if z.line then
    for _, line in ipairs(ProfsFor(id)) do if line == z.line then return RANK_PROF end end
  end
  -- a combined area also holds more kinds or professions' mats (z.also = { ["kind:herbs"] = true,
  -- ["prof:171"] = true })
  if z.also and next(z.also) then
    local profs
    for group in pairs(z.also) do
      local what, val = group:match("^(%a+):(.+)$")
      if what == "kind" and KindWants(val, id) then return RANK_PROF end
      if what == "prof" then
        profs = profs or ProfsFor(id)
        for _, line in ipairs(profs) do if tostring(line) == val then return RANK_PROF end end
      end
    end
  end
end

---What a group ("kind:herbs", "prof:171") is called
function GroupName(group)
  local what, val = tostring(group or ""):match("^(%a+):(.+)$")
  if what == "kind" then return kindByKey[val] and kindByKey[val][2] or val end
  if what == "prof" then return ProfName(tonumber(val) or val) .. " mats" end
  return tostring(group)
end

---The groups an area holds besides its main one, sorted by name
function AlsoList(z)
  local list = {}
  for group in pairs(z and z.also or {}) do list[#list + 1] = group end
  table.sort(list, function(a, b) return GroupName(a) < GroupName(b) end)
  return list
end

---Merge area `from` into `into`: its slots, what it holds, its list and keep-outs. `from` is deleted.
function CombineAreas(into, from)
  if not (into and from) or into.id == from.id then return end
  into.also = into.also or {}
  local function Add(group)
    if not group then return end
    local mine = (into.kind and "kind:" .. into.kind) or (into.line and "prof:" .. into.line)
    if group ~= mine then into.also[group] = true end
  end
  if not into.kind and not into.line then
    -- a list-only area takes the other one's main kind as its own
    into.kind, into.line = from.kind, from.line
  else
    Add(from.kind and "kind:" .. from.kind)
    Add(from.line and "prof:" .. from.line)
  end
  for group in pairs(from.also or {}) do Add(group) end
  if not next(into.also) then into.also = nil end
  into.items = into.items or {}
  for id in pairs(from.items or {}) do into.items[id] = true end
  if from.exclude then
    into.exclude = into.exclude or {}
    for id in pairs(from.exclude) do into.exclude[id] = true end
  end
  local l = EditLayout()
  for key, zid in pairs(l.slots) do if zid == from.id then l.slots[key] = into.id end end
  DeleteZone(from.id)
end

-- The item has a home (a pin, or an area that wants it). side: "bank" or "bags" for only
-- homes on that side, nil for anywhere.
function HasHome(id, side)
  local l = Layout()
  local function OnSide(key)
    if not side then return true end
    local place = SplitKey(key)
    return place ~= nil and (IsBankPlace(place) == (side == "bank"))
  end
  for key, pid in pairs(l.pins) do if pid == id and OnSide(key) then return true end end
  local wants = {}
  for _, z in ipairs(l.zones) do if ZoneWants(z, id) then wants[z.id] = true end end
  if not next(wants) then return false end
  for key, zid in pairs(l.slots) do if wants[zid] and OnSide(key) then return true end end
  return false
end

-- How good a slot is for an item
function SlotRank(id, key)
  local l = Layout()
  local pinned = l.pins[key]
  if pinned then return pinned == id and RANK_PIN or RANK_WRONG end
  local zid = l.slots[key]
  if not zid then return RANK_FREE end
  local z = ZoneByID(zid, l)
  if not z then return RANK_FREE end -- painted with an area that's gone
  return ZoneWants(z, id) or RANK_WRONG
end

-- Picks a slot for `id` by the layout, in the bank or in your bags (whichever `list` is):
-- pins and areas first (a partial stack before an empty slot at the same rank; areas work in
-- any bag on that side), then a free slot the usual way, only from `list`.
-- minRank: only slots at least this good.
function LayoutDest(id, list, opts, srcBag, srcSlot, minRank)
  local l = Layout()
  local first = list[1] and PlaceOf(list[1])
  local side = (first ~= nil and IsBankPlace(first)) and "bank" or "bags"
  local floor = minRank or RANK_FREE
  if not minRank and l.full == "keep" and HasHome(id, side) then floor = RANK_PROF end
  local maxStack = MaxStack(id)
  local all = side == "bank" and AllBankIDs() or BagIDs()
  local normalFree = opts.reserve and NormalFree(list) or nil
  for rank = RANK_PIN, math.max(floor, RANK_PROF), -1 do
    -- 1) top up a partial stack at this rank, 2) an empty slot at this rank
    for pass = 1, 2 do
      for _, bag in ipairs(all) do
        local kind = BagKind(bag)
        local allowed = (kind == "normal" and opts.normal ~= false) or (kind ~= "normal" and opts.special ~= false)
        if pass == 2 and kind == "normal" and normalFree and normalFree <= opts.reserve then allowed = false end
        local place = PlaceOf(bag)
        if place and allowed and Fits(id, bag, kind) then
          for slot = 1, (GetNumSlots(bag) or 0) do
            if not (bag == srcBag and slot == srcSlot) and not IsLocked(bag, slot) then
              local here = GetItemIDAt(bag, slot)
              local fits
              if pass == 1 then fits = here == id and (maxStack - SlotCount(bag, slot)) > 0
              else fits = not here end
              if fits and SlotRank(id, SlotKey(place, slot)) == rank then
                if pass == 1 then return bag, slot, maxStack - SlotCount(bag, slot) end
                return bag, slot
              end
            end
          end
        end
      end
    end
  end
  if floor > RANK_FREE then return end
  -- a free slot (no area or pin owns it), picked the usual way
  return FindDestPlain(id, list, opts, srcBag, srcSlot, function(bag, slot)
    local place = PlaceOf(bag)
    return place ~= nil and SlotRank(id, SlotKey(place, slot)) ~= RANK_FREE
  end)
end

-- Is this slot already where the layout wants the item? (so other steps leave it alone)
function AtHome(id, bag, slot)
  if not LayoutOn() then return false end
  local place = PlaceOf(bag)
  return place ~= nil and SlotRank(id, SlotKey(place, slot)) >= RANK_PROF
end

-- One rearranging move: something in a worse spot than it could be moves to a better one on
-- the same side (its pin, its area, or out of an area it doesn't belong in). Your bags always,
-- the bank when it's open. Only ever moves an item to a strictly better slot, so it finishes.
-- Returns true if it moved, "wait" if the only moves left touch items still locked.
-- A slot that's locked (a move on its way) or already used this tick (run.reserved, cleared by
-- the mover every tick) is skipped, not waited on, so several moves can go out per tick.
local function Busy(bag, slot)
  local r = run.reserved
  return (r and r[bag .. ":" .. slot]) or IsLocked(bag, slot)
end
local function Reserve(bag, slot)
  run.reserved = run.reserved or {}
  run.reserved[bag .. ":" .. slot] = true
end
function RearrangeStep(force)
  local l = Layout()
  if not (l.on and (l.rearrange or force)) then return end
  run.layoutTries = run.layoutTries or {}
  local sides = { { list = BagIDs(), free = BagIDs(), name = "bags" } }
  if bankOpen then sides[2] = { list = AllBankIDs(), free = DepositBankIDs(), name = "bank" } end
  local waiting = false
  for _, side in ipairs(sides) do
    for _, bag in ipairs(side.list) do
      local place = PlaceOf(bag)
      for slot = 1, (GetNumSlots(bag) or 0) do
        local id = GetItemIDAt(bag, slot)
        local key = place and SlotKey(place, slot)
        if id and key and (run.layoutTries[key] or 0) < 3 then
          local rank = SlotRank(id, key)
          -- items with a home on this side get pulled in; anything sitting in a painted
          -- area it doesn't belong to gets moved out
          if rank < RANK_PIN and (rank == RANK_WRONG or (rank < RANK_LISTED and HasHome(id, side.name))) then
            if Busy(bag, slot) then
              waiting = true
            else
              local dBag, dSlot, room = LayoutDest(id, side.free, { normal = true, special = true }, bag, slot, rank + 1)
              if dBag and Busy(dBag, dSlot) then
                waiting = true
              elseif dBag then
                run.layoutTries[key] = (run.layoutTries[key] or 0) + 1
                Reserve(bag, slot); Reserve(dBag, dSlot)
                MoveItem(bag, slot, dBag, dSlot, room)
                return true
              end
            end
          end
        end
      end
    end
  end
  local res = SortStep(sides)
  if not res and waiting then return "wait" end
  return res
end

-- A-Z: areas with sortAZ on keep their items in name order (slot order: your bags in order,
-- then each bag's slots). One swap per call; empty slots go last. Returns like RearrangeStep.
function SortStep(sides)
  local l = Layout()
  for _, z in ipairs(l.zones) do
    if z.sortAZ then
      for _, side in ipairs(sides) do
        local slots = {}
        for _, bag in ipairs(side.list) do
          local place = PlaceOf(bag)
          for slot = 1, (GetNumSlots(bag) or 0) do
            if place and l.slots[SlotKey(place, slot)] == z.id then slots[#slots + 1] = { bag = bag, slot = slot } end
          end
        end
        local items = {}
        for _, s in ipairs(slots) do
          local id = GetItemIDAt(s.bag, s.slot)
          if id then items[#items + 1] = { id = id, name = ItemName(id) } end
        end
        table.sort(items, function(a, b)
          if a.name ~= b.name then return a.name < b.name end
          return a.id < b.id
        end)
        for i, s in ipairs(slots) do
          local want = items[i] and items[i].id
          local here = GetItemIDAt(s.bag, s.slot)
          if want ~= here then
            if not want then break end -- only empties left: done
            -- bring the wanted item here from a later slot in this area
            for j = i + 1, #slots do
              local t = slots[j]
              if GetItemIDAt(t.bag, t.slot) == want then
                if Busy(t.bag, t.slot) or Busy(s.bag, s.slot) then return "wait" end
                local key = SlotKey(PlaceOf(s.bag), s.slot)
                run.layoutTries = run.layoutTries or {}
                if (run.layoutTries["az" .. key] or 0) >= 3 then break end
                run.layoutTries["az" .. key] = (run.layoutTries["az" .. key] or 0) + 1
                Reserve(t.bag, t.slot); Reserve(s.bag, s.slot)
                MoveItem(t.bag, t.slot, s.bag, s.slot)
                return true
              end
            end
            break
          end
        end
      end
    end
  end
end

-- What's in each bank slot (for the painter's icons, also away from the bank)
function SnapshotBankSlots()
  if not bankOpen then return end
  cdb.bankSlots = {}
  for tab, bag in ipairs(AllBankIDs()) do
    local n = GetNumSlots(bag) or 0
    local t = { n = n }
    for slot = 1, n do t[slot] = GetItemIDAt(bag, slot) end
    cdb.bankSlots[tab] = t
  end
end

-- Columns the painter shows (you can change it to match your bank window or bag addon)
function LayoutColumns(place)
  if IsGuildPlace(place) then return 7 end -- 7 columns of 14, filled top to bottom
  local l = Layout()
  if l.cols[place] then return l.cols[place] end
  if not IsBankPlace(place) then return 4 end
  -- Forever's bank window shows 8 per row (seen in game 2026-11-30), bank bags too
  return 8
end

-- Copy another character's layout (areas, pins and settings) onto this character
function CopyLayout(fromKey)
  local src = db.charSettings and db.charSettings[fromKey] and db.charSettings[fromKey].layout
  if not src then return false end
  MySettings().layout = CopyDeep(src)
  Print(("Copied %s's layout."):format((fromKey:gsub("%-[^%-]*$", ""))))
  return true
end

function OtherCharsWithLayout()
  local list, me = {}, CharKey()
  for key, s in pairs(db.charSettings or {}) do
    if key ~= me and type(s) == "table" and type(s.layout) == "table"
      and (next(s.layout.slots or {}) or next(s.layout.pins or {})) then
      list[#list + 1] = { key = key, name = (key:gsub("%-[^%-]*$", "")) }
    end
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

-- Tidy now: only the rearranging part of a sort. Your bags anywhere, the bank too when open.
function TidyBank(manual)
  if not LayoutOn() then
    if manual then Print("Turn your layout on first (/bp layout).") end
    return
  end
  if InCombatLockdown() then
    if manual then Print("Can't move items in combat.") end
    return
  end
  if run then return end
  Swap(manual, false, false, { layoutOnly = true })
end
Tidy = TidyBank

-- The game's Clean Up Bags (and the bank's) sorts everything its own way; afterwards Tidy puts
-- your painted areas and pins back. Waits until the bags have been quiet for 2 s (the cleanup
-- moves things over a few seconds). Setting tidyAfterCleanup; only with your layout on.
local cleanupPending, lastBagUpdate = false, 0
local cleanupWatch = CreateFrame("Frame")
cleanupWatch:RegisterEvent("BAG_UPDATE_DELAYED")
cleanupWatch:SetScript("OnEvent", function() lastBagUpdate = GetTime() end)
local function AfterCleanup()
  if not (db and Settings().tidyAfterCleanup and LayoutOn and LayoutOn()) or cleanupPending then return end
  cleanupPending = true
  lastBagUpdate = GetTime()
  local function Check()
    if GetTime() - lastBagUpdate < 2 then return C_Timer.After(0.5, Check) end
    cleanupPending = false
    if not InCombatLockdown() then Safely("tidy after cleanup", TidyBank, false) end
  end
  C_Timer.After(1, Check)
end
if C_Container then
  for _, name in ipairs({ "SortBags", "SortBankBags", "SortAccountBankBags" }) do
    if type(C_Container[name]) == "function" then hooksecurefunc(C_Container, name, AfterCleanup) end
  end
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Layout.lua"] = VERSION
