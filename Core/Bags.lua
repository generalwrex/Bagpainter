-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Bags.lua
-- Bags and bank: containers, free space, moving items.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

------------------------------------------------------------------------
-- API wrappers (retail C_Container with old-style fallbacks)
------------------------------------------------------------------------
CC = C_Container or {}
GetNumSlots = CC.GetContainerNumSlots or GetContainerNumSlots
GetItemIDAt = CC.GetContainerItemID or GetContainerItemID
GetFreeSlots = CC.GetContainerNumFreeSlots or GetContainerNumFreeSlots
PickupItem = CC.PickupContainerItem or PickupContainerItem
SplitItem = CC.SplitContainerItem or SplitContainerItem

function SlotCount(bag, slot)
  if CC.GetContainerItemInfo then
    local info = CC.GetContainerItemInfo(bag, slot)
    return info and info.stackCount or 0
  elseif GetContainerItemInfo then
    local _, count = GetContainerItemInfo(bag, slot)
    return count or 0
  end
  return 0
end

function ItemInfo(id)
  if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(id) end
  if GetItemInfo then return GetItemInfo(id) end
end

function MaxStack(id)
  return select(8, ItemInfo(id)) or 1
end

function IsReagentItem(id)
  return select(17, ItemInfo(id)) and true or false
end

function ItemFamily(id)
  local fn = (C_Item and C_Item.GetItemFamily) or GetItemFamily
  return fn and fn(id) or 0
end

function IsLocked(bag, slot)
  if CC.GetContainerItemInfo then
    local info = CC.GetContainerItemInfo(bag, slot)
    return info and info.isLocked
  elseif GetContainerItemInfo then
    local _, _, locked = GetContainerItemInfo(bag, slot)
    return locked
  end
end

-- Items the game hadn't loaded yet when we wanted their name: asked for, and our open windows
-- redraw once the names arrive (otherwise a list shows "item:20744" until something else refreshes it)
local waitingNames, redrawSoon = {}, false
local function RedrawNamed()
  redrawSoon = false
  for _, f in ipairs({ "RefreshBlacklist", "RefreshLedger", "RefreshMarks", "RefreshLayout", "RefreshPopout" }) do
    if ns[f] then Safely("item names", ns[f]) end
  end
end
local nameEvents = CreateFrame("Frame")
nameEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
nameEvents:SetScript("OnEvent", function(_, _, id)
  if id and waitingNames[id] then
    waitingNames[id] = nil
    if not redrawSoon then redrawSoon = true; C_Timer.After(0.3, RedrawNamed) end
  end
end)

function ItemName(id)
  local name = (C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)) or (GetItemInfo and GetItemInfo(id))
  if not name and id and not waitingNames[id] then
    waitingNames[id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  return name or ("item:" .. id)
end

-- Backpack, bags 1-4 and the reagent bag. Never the keyring (-1 on Forever).
function BagIDs()
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0))
  local t, seen = {}, {}
  for b = 0, last do t[#t + 1] = b; seen[b] = true end
  local rb = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if rb and not seen[rb] then t[#t + 1] = rb end
  return t
end

-- The bank's containers. On Forever (newer client):
-- the character bank tabs, CharacterBankTab_1 and up; there -1 is the KEYRING, never the bank.
-- Older clients: the bank (-1) and the bank bags after your bags.
function AllBankIDs()
  local index = Enum and Enum.BagIndex
  local list = {}
  if index and index.CharacterBankTab_1 then
    for i = 1, 12 do
      local bag = index["CharacterBankTab_" .. i]
      if bag then list[#list + 1] = bag end
    end
  else
    list[1] = BANK_CONTAINER or -1
    local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0))) + 1
    for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do list[#list + 1] = bag end
  end
  return list
end

function BankIDs() return AllBankIDs() end

-- Bank containers mats may be deposited into: your picks first, then (optionally) the rest.
function DepositBankIDs()
  local all, picked, rest = AllBankIDs(), {}, {}
  local any = next(db.bankBags) ~= nil
  for i, bag in ipairs(all) do
    if not any or db.bankBags[i] then picked[#picked + 1] = bag else rest[#rest + 1] = bag end
  end
  if any and db.bankOverflow then
    for _, bag in ipairs(rest) do picked[#picked + 1] = bag end
  end
  return picked, any
end

REAGENT_BAG = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag

-- "reagent" (the reagent bag slot), "special" (enchanting/profession bag) or "normal"
function BagKind(bag)
  if REAGENT_BAG and bag == REAGENT_BAG then return "reagent" end
  local _, family = GetFreeSlots(bag)
  if family and family ~= 0 then return "special" end
  return "normal"
end

function Fits(id, bag, kind)
  if kind == "reagent" then return IsReagentItem(id) end
  if kind == "special" then
    local _, family = GetFreeSlots(bag)
    return bit.band(ItemFamily(id), family or 0) ~= 0
  end
  return true
end

function NormalFree(list)
  local free = 0
  for _, bag in ipairs(list) do
    if BagKind(bag) == "normal" then free = free + (GetFreeSlots(bag) or 0) end
  end
  return free
end

-- Picks a destination slot for `id` in `list`.
-- opts.special: may use reagent/enchanting bags; opts.normal: may use normal bags;
-- opts.reserve: keep at least this many normal slots free. Returns bag, slot, room (room set = partial stack)
function FindDest(id, list, opts, srcBag, srcSlot)
  -- moves follow your layout when you have one
  if opts.layout and LayoutOn and LayoutOn() then return LayoutDest(id, list, opts, srcBag, srcSlot) end
  return FindDestPlain(id, list, opts, srcBag, srcSlot)
end

-- The usual pick. skip(bag, slot): slots it may not use (the layout's areas and pins).
function FindDestPlain(id, list, opts, srcBag, srcSlot, skip)
  local maxStack = MaxStack(id)
  local order = { reagent = 1, special = 2, normal = 3 }
  local bags = {}
  for _, bag in ipairs(list) do
    local kind = BagKind(bag)
    local allowed = (kind == "normal" and opts.normal) or (kind ~= "normal" and opts.special)
    if allowed and Fits(id, bag, kind) then bags[#bags + 1] = { bag = bag, kind = kind } end
  end
  for i, b in ipairs(bags) do b.pos = i end
  table.sort(bags, function(a, b)
    if not opts.keepOrder and order[a.kind] ~= order[b.kind] then return order[a.kind] < order[b.kind] end
    return a.pos < b.pos
  end)
  -- 1) top up a partial stack (uses no new slot)
  for _, b in ipairs(bags) do
    for slot = 1, (GetNumSlots(b.bag) or 0) do
      if not (b.bag == srcBag and slot == srcSlot) and GetItemIDAt(b.bag, slot) == id and not IsLocked(b.bag, slot)
        and not (skip and skip(b.bag, slot)) then
        local room = maxStack - SlotCount(b.bag, slot)
        if room > 0 then return b.bag, slot, room end
      end
    end
  end
  -- 2) empty slot
  local normalFree = NormalFree(list)
  for _, b in ipairs(bags) do
    if b.kind ~= "normal" or normalFree > (opts.reserve or 0) then
      for slot = 1, (GetNumSlots(b.bag) or 0) do
        if not GetItemIDAt(b.bag, slot) and not IsLocked(b.bag, slot) and not (skip and skip(b.bag, slot)) then return b.bag, slot end
      end
    end
  end
end

function MoveItem(srcBag, srcSlot, dstBag, dstSlot, room)
  if CursorHasItem() then ClearCursor() return false end
  local count = SlotCount(srcBag, srcSlot)
  if room and room < count then
    SplitItem(srcBag, srcSlot, room)
  else
    PickupItem(srcBag, srcSlot)
  end
  PickupItem(dstBag, dstSlot)
  if CursorHasItem() then ClearCursor() end
  return true
end

-- Free slots that can hold enchanting mats (normal bags or enchanting bags)
function FreeIn(list)
  local free = 0
  for _, bag in ipairs(list) do
    local n, family = GetFreeSlots(bag)
    n, family = n or 0, family or 0
    if family == 0 or bit.band(family, 0x40) ~= 0 then free = free + n end
  end
  return free
end

-- How many of an item are in your bags
function CountInBags(id)
  local n = 0
  for _, bag in ipairs(BagIDs()) do
    for slot = 1, (GetNumSlots(bag) or 0) do
      if GetItemIDAt(bag, slot) == id then n = n + SlotCount(bag, slot) end
    end
  end
  return n
end

function AnyBagLocked()
  for _, bag in ipairs(BagIDs()) do
    for slot = 1, (GetNumSlots(bag) or 0) do
      if GetItemIDAt(bag, slot) and IsLocked(bag, slot) then return true end
    end
  end
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Bags.lua"] = VERSION
