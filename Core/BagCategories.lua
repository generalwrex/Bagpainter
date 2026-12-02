-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/BagCategories.lua
-- Bag addons that organize themselves (BetterBags) decide where items show up, so there's no slot
-- to paint. There each of your areas becomes a category instead: an item goes in the first area
-- that wants it (its list, its kind, or its profession's mats). Setting bagCategories.
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

local categories, contexts, pending

local function FindBetterBags()
  local ace = _G.LibStub and _G.LibStub("AceAddon-3.0", true)
  local bb = ace and ace:GetAddon("BetterBags", true)
  if not bb then return end
  return bb:GetModule("Categories", true), bb:GetModule("Context", true)
end

-- The category for an item: the name of the first area that wants it, or nil
function AreaCategory(id)
  if not (id and db and Settings().bagCategories) then return nil end
  for _, z in ipairs(Layout().zones) do
    if ZoneWants(z, id) then return ZoneLabel(z) end
  end
end

-- BetterBags asks once per item and keeps the answer: after areas change, ask it to redo them
local tkRefresh = RefreshBagCategories -- Tradekeeper's (through the hooks), if it's there
function RefreshBagCategories()
  if tkRefresh then tkRefresh() end
  if not (categories and contexts) or pending then return end
  pending = true
  C_Timer.After(0.5, function()
    pending = false
    Safely("bag categories", function()
      if categories.ReprocessAllItems then categories:ReprocessAllItems(contexts:New("Bagpainter")) end
    end)
  end)
end

local function Start()
  if categories then return end
  if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("BetterBags")) then return end
  local cats, ctx = FindBetterBags()
  if not (cats and cats.RegisterCategoryFunction) then return end
  categories, contexts = cats, ctx
  cats:RegisterCategoryFunction("Bagpainter", function(data)
    local info = data and data.itemInfo
    local ok, name = pcall(AreaCategory, info and info.itemID)
    if ok then return name end
  end)
end
function BagCategoriesActive() return categories ~= nil end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() Safely("bag categories", Start) end)

ns.stamps = ns.stamps or {}
ns.stamps["Core/BagCategories.lua"] = VERSION
