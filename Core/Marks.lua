-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Marks.lua
-- Your marks: items to sell and items to destroy (two lists, any number of items each).
-- At a vendor Bag Painter offers to sell the one list and destroy the other; nothing ever
-- happens without your click, and only items in your bags are touched (never the bank).

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

-- db.forSale   = { [itemID] = true }  to sell
-- db.toDestroy = { [itemID] = true }  to destroy
MARK_KINDS = {
  sell = { key = "forSale", label = "to sell", color = "|cffffd100" },
  destroy = { key = "toDestroy", label = "to destroy", color = "|cffff5555" },
}

function MarkList(kind)
  local k = MARK_KINDS[kind].key
  db[k] = db[k] or {}
  return db[k]
end

-- "sell", "destroy" or nil
function MarkOf(id)
  if not (id and db) then return nil end
  if db.forSale and db.forSale[id] then return "sell" end
  if db.toDestroy and db.toDestroy[id] then return "destroy" end
end

function IsMarkedForSale(id) return MarkOf(id) == "sell" end

-- Mark (or unmark, kind nil) an item. An item is on one list at most.
function SetMark(id, kind, quiet)
  if not id then return end
  local was = MarkOf(id)
  MarkList("sell")[id] = nil
  MarkList("destroy")[id] = nil
  if kind then MarkList(kind)[id] = true end
  if not quiet and was ~= kind then
    if kind then Print(ItemName(id) .. ": marked " .. MARK_KINDS[kind].color .. MARK_KINDS[kind].label .. "|r.")
    else Print(ItemName(id) .. ": mark removed.") end
  end
  if ns.RefreshLedger then Safely("ledger", ns.RefreshLedger) end
  if ns.RefreshMarks then Safely("marks", ns.RefreshMarks) end
  if was ~= kind and RefreshBagCategories then RefreshBagCategories() end
end

-- Click once to mark, again to unmark
function ToggleMark(id, kind)
  if not id then return end
  SetMark(id, MarkOf(id) ~= kind and kind or nil)
end
function ToggleForSale(id) ToggleMark(id, "sell") end
function ToggleDestroy(id) ToggleMark(id, "destroy") end

function SellPrice(id)
  return select(11, ItemInfo(id)) or 0
end

-- A slot painted with a vendor area ("To vendor" -> sell, "Marked to destroy" -> destroy) counts
-- as marked: whatever you put there goes on that list at a vendor (you still confirm first).
local AREA_FOR = { sell = "vendor", destroy = "destroy" }
local function InMarkArea(kind, bag, slot)
  if not (LayoutOn and LayoutOn() and ModuleOn("Marks")) then return false end
  local place = PlaceOf(bag)
  local zid = place and Layout().slots[SlotKey(place, slot)]
  local z = zid and ZoneByID(zid, Layout())
  return z ~= nil and z.kind == AREA_FOR[kind]
end

-- Marked items sitting in your bags: { { id, bag, slot, count } } (marked items, plus anything in
-- a slot painted with that kind of vendor area)
function MarkedInBags(kind)
  local list = {}
  if not db then return list end
  for _, bag in ipairs(BagIDs()) do
    for slot = 1, (GetNumSlots(bag) or 0) do
      local id = GetItemIDAt(bag, slot)
      if id and (MarkOf(id) == kind or InMarkArea(kind, bag, slot)) and not IsLocked(bag, slot) then
        list[#list + 1] = { id = id, bag = bag, slot = slot, count = SlotCount(bag, slot) }
      end
    end
  end
  return list
end

-- What the sell list in your bags is worth (copper), how many stacks sell, how many can't
function SellValue()
  local copper, stacks, unsellable = 0, 0, 0
  for _, e in ipairs(MarkedInBags("sell")) do
    local price = SellPrice(e.id)
    if price > 0 then copper = copper + price * e.count; stacks = stacks + 1
    else unsellable = unsellable + 1 end
  end
  return copper, stacks, unsellable
end

function MoneyText(copper)
  if GetCoinTextureString then return GetCoinTextureString(copper) end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
  return table.concat(parts, " ")
end

------------------------------------------------------------------------
-- Selling (at a vendor, one stack at a time so the server keeps up)
------------------------------------------------------------------------
merchantOpen = false
local selling

function StopSelling(msg)
  if selling and selling.ticker then selling.ticker:Cancel() end
  local s = selling
  selling = nil
  if s and (s.sold > 0 or msg) then
    local text = s.sold > 0 and ("Sold " .. s.sold .. " stack" .. (s.sold == 1 and "" or "s") .. " for " .. MoneyText(s.copper) .. ".") or ""
    if s.sold > 12 then text = text .. " (Only the last 12 can be bought back.)" end
    if msg then text = text .. (text ~= "" and " " or "") .. msg end
    Print(text)
  end
  if ns.RefreshMarks then Safely("marks", ns.RefreshMarks) end
end

function SellMarked()
  if not merchantOpen then return Print("Talk to a vendor first.") end
  if InCombatLockdown() then return Print("Can't sell in combat.") end
  if selling then return end
  local use = (C_Container and C_Container.UseContainerItem) or UseContainerItem
  if not use then return end
  selling = { sold = 0, copper = 0, done = {} }
  selling.ticker = C_Timer.NewTicker(0.2, function()
    Safely("selling", function()
      if not selling then return end
      if not merchantOpen then return StopSelling("Vendor closed early.") end
      for _, e in ipairs(MarkedInBags("sell")) do
        local key = e.bag .. ":" .. e.slot
        local price = SellPrice(e.id)
        if price > 0 and not selling.done[key] then
          selling.done[key] = true
          selling.sold = selling.sold + 1
          selling.copper = selling.copper + price * e.count
          use(e.bag, e.slot)
          return
        end
      end
      StopSelling()
    end)
  end)
end

------------------------------------------------------------------------
-- Destroying (only from a click; the game may allow one item per click)
------------------------------------------------------------------------
-- Returns how many stacks it destroyed and how many are left
function DestroyMarked()
  if InCombatLockdown() then Print("Can't destroy items in combat.") return 0, 0 end
  if CursorHasItem() then ClearCursor() end
  local list = MarkedInBags("destroy")
  local done = 0
  for _, e in ipairs(list) do
    PickupItem(e.bag, e.slot)
    if not CursorHasItem() then break end
    DeleteCursorItem()
    if CursorHasItem() then
      -- the game didn't let us (one per click, or a protected item): put it back
      ClearCursor()
      break
    end
    done = done + 1
  end
  local left = #MarkedInBags("destroy")
  if done > 0 then
    Print("Destroyed " .. done .. " stack" .. (done == 1 and "" or "s") .. (left > 0 and (", " .. left .. " left (click again)") or "") .. ".")
  elseif left > 0 then
    Print("The game didn't let me destroy that. Try again, or destroy it by hand.")
  end
  if ns.RefreshMarks then Safely("marks", ns.RefreshMarks) end
  return done, left
end

function OnMerchant(open)
  merchantOpen = open and true or false
  if not open then
    if selling then StopSelling("Vendor closed early.") end
  end
  if ns.OnMerchantMarks then Safely("vendor marks", ns.OnMerchantMarks, open) end
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Marks.lua"] = VERSION
