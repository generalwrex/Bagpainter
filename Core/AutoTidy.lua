-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/AutoTidy.lua
-- Tidy by itself, quietly: when new things land in your bags (loot, mail, buying), when you open
-- your bags, and at the bank. Settings autoTidyLoot / autoTidyBags / autoTidyBank. Never in
-- combat, while you paint, with something on the cursor, or while a tidy is already going.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local function AnyLocked()
  local lists = { BagIDs() }
  if bankOpen then lists[2] = AllBankIDs() end
  for _, list in ipairs(lists) do
    for _, bag in ipairs(list) do
      for slot = 1, (GetNumSlots(bag) or 0) do
        if IsLocked(bag, slot) then return true end
      end
    end
  end
  return false
end

-- Another addon moving things (Tradekeeper's bank sort) says so with Bagpainter.SetBusy(true/false);
-- auto tidy waits until it's done (or 30 s, in case "done" never comes)
local busyUntil, skipped = 0, false
function SetOtherBusy(on)
  busyUntil = on and (GetTime() + 30) or 0
  -- it's done: do the tidy we skipped for it
  if not on and skipped then
    skipped = false
    C_Timer.After(1, function() Safely("auto tidy", AutoTidy) end)
  end
end
function OtherBusy() return GetTime() < busyUntil end

-- Tidy now if nothing's in the way
function AutoTidy()
  if not (LayoutOn and LayoutOn()) then return end
  if run or InCombatLockdown() then return end
  if OtherBusy() then skipped = true return end            -- another addon is sorting: after it
  if BagPainting and BagPainting() then return end
  if CursorHasItem and CursorHasItem() then return end
  if GetTime() - (lastRunEnd or 0) < 1.5 then return end -- our own moves just finished
  if AnyLocked() then return end                           -- someone else is moving things (or the server is)
  TidyBank(false)
end

-- Wait until the bags have been quiet for a moment, then tidy (one timer, pushed back by every update)
local due
local function Soon(delay)
  due = GetTime() + delay
  C_Timer.After(delay + 0.05, function()
    if not due or GetTime() < due then return end
    due = nil
    Safely("auto tidy", AutoTidy)
  end)
end

local newItems = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("ITEM_PUSH")          -- something new arrived in your bags
ev:RegisterEvent("BAG_UPDATE_DELAYED") -- ...and the bags settled
ev:RegisterEvent("BANKFRAME_OPENED")
ev:SetScript("OnEvent", function(_, event)
  if not db then return end
  if event == "ITEM_PUSH" then
    if Settings().autoTidyLoot then newItems = true end
  elseif event == "BAG_UPDATE_DELAYED" then
    if newItems then
      newItems = false
      Soon(0.8)
    end
  elseif event == "BANKFRAME_OPENED" then
    -- after the bank has drawn (and anything else that sorts at the bank has gone first)
    if Settings().autoTidyBank then Soon(2.5) end
  end
end)

-- Opening your bags (the game's bag functions; bag addons call them too)
local function OnBagsOpened()
  if db and Settings().autoTidyBags then Soon(0.3) end
end
for _, name in ipairs({ "OpenAllBags", "ToggleAllBags", "OpenBackpack", "ToggleBackpack" }) do
  if type(_G[name]) == "function" then hooksecurefunc(name, OnBagsOpened) end
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/AutoTidy.lua"] = VERSION
