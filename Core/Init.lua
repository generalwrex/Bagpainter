-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Init.lua
-- Settings, saved data, chat output, safe calls, and the hooks other addons fill in
-- (Tradekeeper adds "<Profession> mats" areas and its menu / ledger buttons through them).

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

for key, value in pairs(_G) do
  if type(key) == "string" and key:sub(-5) == "Mixin" and type(value) == "table" then rawset(ns.env, key, value) end
end

-- Call a game function from the normal global namespace (APIs that build mixin objects)
local runGlobal = function(fn, ...)
  local r = { fn(...) }
  return unpack(r, 1, table.maxn(r))
end
setfenv(runGlobal, _G)
function InGlobal(fn, ...)
  local r = { runGlobal(fn, ...) }
  return unpack(r, 1, table.maxn(r))
end

AUTHOR = "generalwrex (Natop in game)"
ICON = "Interface\\AddOns\\Bagpainter\\Media\\Icon"
VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"))
  or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")) or "?"

DEFAULTS = {
  tidyAfterCleanup = true, -- the game's Clean Up Bags is followed by Tidy (painted areas, pins)
  autoTidyLoot = true,     -- new things in your bags (loot, mail, buying) go to their painted spot
  autoTidyBags = true,     -- opening your bags tidies them
  autoTidyBank = true,     -- opening the bank tidies it and your bags
  paintAdvanced = false,   -- the painting panel: Simple (the basics) or Advanced (every brush and switch)
  vendorAsk = true,        -- at a vendor, open the vendor list when your vendor areas have something
  bagCategories = true,    -- BetterBags (and bag addons like it): each area becomes a category
  moduleMarks = true,      -- vendor areas (To vendor / To destroy) and the vendor list
  bagTab = true,           -- a Bag Painter tab off the side of your bag window
  slotTips = true,         -- hovering a bag slot shows its area and pin (empty slots too)
  learnLootJunk = true,    -- Learn my bags makes the slots loot lands in first your junk area
  share = true,            -- shared layouts: send yours, see everyone's (Layouts window)
  minimapButton = true,    -- the minimap button (click paints, Shift-click grid, right-click options)
  theme = "classic",
  showErrors = false,
  bankBags = {},           -- (the bank bags Tradekeeper may put mats in; kept for the shared bag code)
  bankOverflow = true,
  forSale = {}, toDestroy = {}, -- old per-item marks (vendor areas replaced them; still honored)
  charSettings = {},       -- [CharKey] = { layout = { ... } }
}

function IsSimple() return false end

MODULES = {
  { "Marks", "Vendor areas", "To vendor and To destroy areas, and the vendor list that opens at vendors (sell or destroy what's in them, you confirm first)." },
}
function ModuleOn(key) return not (db and Settings()["module" .. key] == false) end
function NeedModule(key)
  if ModuleOn(key) then return true end
  for _, m in ipairs(MODULES) do
    if m[1] == key then Print(m[2] .. " is turned off (Bag Painter settings).") end
  end
  return false
end

function IconTag(size) return "|T" .. ICON .. ":" .. (size or 14) .. "|t" end
PREFIX = IconTag(14) .. " |cffa77fd6Bag Painter:|r "
function Print(msg) print(PREFIX .. msg) end

function Try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
end

shownErrors = {}
function RecordError(label, err)
  err = tostring(err)
  if BagpainterDB then
    BagpainterDB.errors = BagpainterDB.errors or {}
    local list = BagpainterDB.errors
    list[#list + 1] = { at = time(), where = tostring(label), error = err }
    while #list > 30 do table.remove(list, 1) end
  end
  if db and Settings().showErrors and not shownErrors[err] then
    shownErrors[err] = true
    Print("|cffff5555error in " .. tostring(label) .. ":|r " .. err .. " |cff999999(/bp bug to report)|r")
  end
end

local depth = 0
function Safely(label, fn, ...)
  local prev
  if depth == 0 and geterrorhandler and seterrorhandler then
    prev = geterrorhandler()
    pcall(seterrorhandler, function(msg) RecordError(label, msg) end)
  end
  depth = depth + 1
  local ok, err = pcall(fn, ...)
  depth = depth - 1
  if prev then pcall(seterrorhandler, prev) end
  if ok then return true end
  RecordError(label, err)
  return false
end
ns.Safely = Safely

-- Characters: Forever gives them a surname (UnitName returns first, surname)
function PlayerFullName()
  local first, last = UnitName("player")
  first = first or "?"
  if type(last) == "string" and last ~= "" then return first .. " " .. last end
  return first
end
function CharKey()
  return PlayerFullName() .. "-" .. (GetRealmName and GetRealmName() or "?")
end
function MySettings(key)
  db.charSettings = db.charSettings or {}
  key = key or CharKey()
  local s = db.charSettings[key]
  if not s then s = {}; db.charSettings[key] = s end
  return s
end
-- Settings: shared by every character (in db), or this character's own copy when "This
-- character's own settings" is ticked (MySettings().ownSettings; its copy starts from the shared
-- ones). Layouts are always per character; account data (guild layouts, marks, errors) stays shared.
SETTING_KEYS = { "tidyAfterCleanup", "autoTidyLoot", "autoTidyBags", "autoTidyBank", "paintAdvanced", "vendorAsk", "bagCategories", "moduleMarks", "minimapButton", "minimapAngle", "bagTab", "slotTips", "learnLootJunk", "share", "theme", "showErrors", "setupDone", "tourSeen" }
function Settings()
  if not db then return DEFAULTS end
  local s = MySettings()
  if not s.ownSettings then return db end
  s.cfg = s.cfg or {}
  -- settings added in later versions start from the shared value
  if s.cfg.__keys ~= #SETTING_KEYS then
    for _, k in ipairs(SETTING_KEYS) do
      if s.cfg[k] == nil then s.cfg[k] = CopyDeep(db[k]) end
    end
    s.cfg.__keys = #SETTING_KEYS
  end
  return s.cfg
end
function OwnSettings() return db and MySettings().ownSettings and true or false end
function SetOwnSettings(on)
  MySettings().ownSettings = on and true or nil
  -- the look and the minimap button follow the settings you switched to
  if ApplyTheme then Safely("theme", ApplyTheme) end
  if ns.UpdateMinimapButton then Safely("minimap button", ns.UpdateMinimapButton) end
  if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
end

function CopyDeep(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = CopyDeep(v) end
  return out
end

-- Item class / subclass (from the item's static info)
function ItemClass(id)
  if not id then return nil end
  if C_Item and C_Item.GetItemInfoInstant then return select(6, C_Item.GetItemInfoInstant(id)) end
  if GetItemInfoInstant then return select(6, GetItemInfoInstant(id)) end
end

------------------------------------------------------------------------
-- Hooks: another addon (Tradekeeper) fills these in through Bagpainter.SetHooks.
-- Without it, areas just don't offer professions.
------------------------------------------------------------------------
HOOKS = {}
PROF_ORDER = {}
function ProfsFor(id) return HOOKS.ProfsFor and HOOKS.ProfsFor(id) or {} end
function MyProfessions() return HOOKS.MyProfessions and HOOKS.MyProfessions() or {} end
function KnowsProfession(line) return MyProfessions()[line] ~= nil end
function ProfName(line) return HOOKS.ProfName and HOOKS.ProfName(line) or tostring(line) end
function ProfOn(line) if HOOKS.ProfOn then return HOOKS.ProfOn(line) end return true end
function LedgerTotals(id) if HOOKS.LedgerTotals then return HOOKS.LedgerTotals(id) end end
function RefreshBagCategories() if HOOKS.RefreshBagCategories then HOOKS.RefreshBagCategories() end end
function Scan() end
function SetMarkMode() end
function ToggleLedger() if HOOKS.ToggleLedger then HOOKS.ToggleLedger() end end
function SelectedProf() return HOOKS.SelectedProf and HOOKS.SelectedProf() or nil end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Init.lua"] = VERSION
