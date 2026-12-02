-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Mover.lua
-- Tidy: up to six moves every 0.05 s until everything sits in its painted spot (your bags anywhere, the
-- bank too when it's open). Stops by itself when nothing is left to move.
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

run, ticker = nil, nil

lastRunEnd = 0
function StopRun(reason)
  lastRunEnd = GetTime()
  if ticker then ticker:Cancel(); ticker = nil end
  local r = run
  run = nil
  if ClearCursor and CursorHasItem and CursorHasItem() then ClearCursor() end
  if r and r.manual then
    if reason then Print(reason)
    elseif (r.moves or 0) > 0 then Print("Tidied: " .. r.moves .. (r.moves == 1 and " move." or " moves."))
    else Print("Everything's already where you painted it.") end
  end
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
end

-- Several moves per tick: each one skips slots that are locked (moves on their way) or already
-- used this tick, so they never collide; "wait" = only locked items are left, try next tick.
local MOVES_PER_TICK, TICK = 6, 0.05
local function Step()
  if not run then return end
  if InCombatLockdown() then return StopRun("Stopped for combat.") end
  run.reserved = nil
  for _ = 1, MOVES_PER_TICK do
    if run.moves >= 400 then return StopRun("Stopped after 400 moves.") end
    local res = RearrangeStep(true)
    if res == "wait" then return end
    if not res then
      -- nothing left to move; done once no move of ours is still on its way
      if next(run.reserved or {}) then return end
      return StopRun()
    end
    run.moves = run.moves + 1
  end
end

-- Swap(manual, all, restore, opts): only the Tidy part ({ layoutOnly = true }) lives here
function Swap(manual, _, _, opts)
  if run then return end
  if InCombatLockdown() then
    if manual then Print("Can't move items in combat.") end
    return
  end
  run = { moves = 0, skip = {}, layoutOnly = true, manual = manual }
  ticker = C_Timer.NewTicker(TICK, function()
    if not Safely("moving items", Step) then StopRun("Stopped after an error.") end
  end)
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Mover.lua"] = VERSION
