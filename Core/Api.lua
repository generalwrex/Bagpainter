-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Api.lua
-- _G.Bagpainter: what other addons (Tradekeeper) use. They ask where an item should go, whether
-- a slot is its home, run one rearranging step inside their own mover, open the painter, and
-- hand us hooks for professions (so areas can hold "<Profession> mats").
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

local api = {}
_G.Bagpainter = api
api.version = VERSION

-- hooks = { ProfsFor, MyProfessions, ProfName, ProfOn, PROF_ORDER, LedgerTotals, RefreshBagCategories,
--           ToggleLedger, SelectedProf }
function api.SetHooks(hooks)
  for k, v in pairs(hooks or {}) do HOOKS[k] = v end
  if type(hooks and hooks.PROF_ORDER) == "table" then
    wipe(PROF_ORDER)
    for i, line in ipairs(hooks.PROF_ORDER) do PROF_ORDER[i] = line end
  end
end

-- Placement (called from inside another addon's mover)
function api.LayoutOn() return LayoutOn() end
function api.LayoutDest(...) return LayoutDest(...) end
function api.AtHome(...) return AtHome(...) end
function api.HasHome(...) return HasHome(...) end
-- One rearranging move inside the caller's own run (ctx keeps its tries between calls)
function api.RearrangeStep(force, ctx, bankIsOpen)
  local mine, open = run, bankOpen
  run = ctx or run or {}
  run.reserved = nil -- one call = one tick for the caller; locks cover moves still on their way
  if bankIsOpen ~= nil then bankOpen = bankIsOpen end
  local ok, res = pcall(RearrangeStep, force)
  run, bankOpen = mine, open
  if not ok then RecordError("rearrange", res); return nil end
  return res
end
function api.SnapshotBankSlots() return SnapshotBankSlots() end
function api.Tidy(manual) return TidyBank(manual) end
---Another addon is moving things (true) or done (false): Bag Painter's auto tidy waits meanwhile.
function api.SetBusy(on) return SetOtherBusy(on and true or false) end

-- Areas
function api.Layout() return Layout() end
function api.ZoneLabel(z) return ZoneLabel(z) end

-- Windows and painting
function api.TogglePaint() return ToggleBagPaint() end
function api.StartPaint() return StartBagPaint() end
function api.StopPaint() return StopBagPaint() end
function api.Painting() return BagPainting() end
function api.PaintWorks() return BagPaintWorks() end
function api.PaintNote() return BagPaintNote() end
function api.ToggleLayout() return ToggleLayout() end
function api.LayoutWindow() return LayoutWindow() end
function api.ToggleVendor() return ToggleMarks() end
function api.OnMerchant(open) if ns.OnMerchantMarks then return ns.OnMerchantMarks(open) end end
function api.OpenSettings() return OpenOptions() end
function api.StartTour() return StartPaintTour() end
-- The layout sharing network (nil until sharing starts), for tools that watch or test it
function api.Net() return shareNet end

-- Something changed outside (another addon edited an area): redraw what's open
function api.Refresh()
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
  if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
  if ns.RefreshMarks then Safely("marks", ns.RefreshMarks) end
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Api.lua"] = VERSION
