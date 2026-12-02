-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Util.lua
-- Small helpers used everywhere: fuzzy search, item links, counting.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

-- Fuzzy match: the letters of q in order in name. Lower is better, nil = no match.
-- A plain piece of the name ranks first, then letters close together and early.
function FuzzyScore(name, q)
  local lname = name:lower()
  q = q:lower()
  local start = lname:find(q, 1, true)
  if start then return start end
  local pos, score, last = 0, 100, 0
  for c in q:gsub("%s+", ""):gmatch(".") do
    local at = lname:find(c, pos + 1, true)
    if not at then return nil end
    score = score + (at - last)
    last, pos = at, at
  end
  return score
end

-- Item ID from an item link
function LinkID(link)
  return link and tonumber(link:match("item:(%d+)"))
end

function CountKeys(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Util.lua"] = VERSION
