-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/BagPaint.lua
-- Paint the layout right on your own bag windows, whatever draws them (the game's bags or a
-- bag addon). We find the item buttons on screen, work out which bag and slot each one is
-- (every addon keeps that a bit differently), check it against what the game says is in that
-- slot, and lay a colored overlay on top that you click to paint. When a bag addon's buttons
-- can't be read, we say so and leave it alone (the Layout grid still works).

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

-- Bag addons we name in messages (folder name, shown name)
local BAG_ADDONS = {
  { "BetterBags", "BetterBags" }, { "Bagnon", "Bagnon" }, { "Baganator", "Baganator" },
  { "ArkInventory", "ArkInventory" }, { "AdiBags", "AdiBags" }, { "Combuctor", "Combuctor" },
  { "ElvUI", "ElvUI" }, { "Inventorian", "Inventorian" }, { "OneBag3", "OneBag" },
  { "Sorted", "Sorted" }, { "cargBags_Nivaya", "cargBags" }, { "LiteBag", "LiteBag" },
}

local function Loaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
  return IsAddOnLoaded and IsAddOnLoaded(name)
end

-- The bag addon in use (nil = the game's own bags)
function BagAddonName()
  for _, a in ipairs(BAG_ADDONS) do
    if Loaded(a[1]) then return a[2] end
  end
end

-- Painting tries any bag window and paints every slot it can read. Only a bag addon where we
-- found no readable slot at all is skipped (remembered in db.bagPaintBroken).
function BagPaintWorks()
  local name = BagAddonName()
  return not (name and db.bagPaintBroken and db.bagPaintBroken[name])
end

-- One line saying how painting on bags works with what draws your bags
function BagPaintNote()
  local name = BagAddonName()
  if not BagPaintWorks() then return "Couldn't read " .. name .. "'s bag slots. Use the grid above." end
  if name == "BetterBags" then return "Works with BetterBags (it groups by category, so painted slots show in their groups)." end
  return name and ("Works with " .. name .. ".") or "Paint right on your bag windows."
end

------------------------------------------------------------------------
-- Which bag and slot an item button is
------------------------------------------------------------------------
local function Num(v) return type(v) == "number" and v or nil end

local function ButtonIcon(b)
  for _, k in ipairs({ "icon", "Icon", "IconTexture" }) do
    local r = rawget(b, k)
    if type(r) == "table" and r.GetTexture then return r end
  end
  local name = b.GetName and b:GetName()
  return name and _G[name .. "IconTexture"]
end

-- bag, slot, or nil when it isn't a bag slot we can trust
function ButtonBagSlot(b)
  local bag, slot
  -- Forever's bank window (BankPanelItemButton): the bank tab's container ID and its slot
  -- (measured 2026-12-01: GetBagID is there but returns nil on these)
  if type(b.GetBankTabID) == "function" and type(b.GetContainerSlotID) == "function" then
    local ok1, t = pcall(b.GetBankTabID, b)
    local ok2, s = pcall(b.GetContainerSlotID, b)
    bag, slot = ok1 and Num(t) or nil, ok2 and Num(s) or nil
  end
  -- the game's template and most addons built on it (BetterBags, Bagnon, Baganator, Combuctor)
  if not bag and type(b.GetBagID) == "function" then
    local ok, v = pcall(b.GetBagID, b)
    bag = ok and Num(v) or nil
  end
  -- fields other addons use (ElvUI bagID/slotID, AdiBags bag/slot)
  bag = bag or Num(rawget(b, "bagID")) or Num(rawget(b, "bagId")) or Num(rawget(b, "bag"))
  slot = slot or Num(rawget(b, "slotID")) or Num(rawget(b, "slotId")) or Num(rawget(b, "slot"))
  if bag and not slot and b.GetID then slot = b:GetID() end
  if not (bag and slot and slot >= 1) then return nil end
  if slot > (GetNumSlots(bag) or 0) then return nil end
  -- check: the picture on the button is what the game says is in that slot
  local icon = ButtonIcon(b)
  local shown = icon and icon:IsShown() and icon:GetTexture()
  local info = C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
  local real = info and info.iconFileID
  if shown and real and type(shown) == "number" and shown ~= real then return nil end
  return bag, slot
end

------------------------------------------------------------------------
-- Overlays
------------------------------------------------------------------------
local painting = false
local overlays, byButton = {}, {}
local held -- "paint" | "erase" while a mouse button is down
local banner, ticker, lastScan = nil, nil, 0
local lastTarget -- painting the guild bank at the last look (follows the guild bank opening/closing)
local userPicked -- you picked My bags / Guild bank with the button: stop following the guild bank

function BagPainting() return painting end
-- the overlay sitting on a bag button (tools and tests)
function BagPaintOverlayFor(button) return byButton[button] end

local heldFrom -- the overlay a right-button press started on (menu on release, clear on drag)

-- Right-click menu for a slot while painting
function SlotMenu(o)
  if not (o and o.place) then return end
  local key = SlotKey(o.place, o.slot)
  local l = EditLayout()
  local z = l.slots[key] and ZoneByID(l.slots[key])
  local id = SlotItem(o.place, o.slot)
  local pinned = PinnedAt(key)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end -- right-click never changes a slot by itself
  local function PaintHere(zone)
    l.slots[key] = zone.id
    LayoutChanged()
  end
  MenuUtil.CreateContextMenu(o, function(_, root)
    root:CreateTitle(PlaceName(o.place) .. ", slot " .. o.slot .. (z and ("  (" .. ZoneLabel(z) .. ")") or ""))
    -- paint it
    local paint = root:CreateButton("Paint as")
    for _, zone in ipairs(l.zones) do
      paint:CreateRadio(ZoneLabel(zone), function() return z and z.id == zone.id end, function()
        Safely("bag paint", PaintHere, zone)
      end)
    end
    if #l.zones > 0 then paint:CreateDivider() end
    paint:CreateButton("New area...", function()
      Safely("new area", NewAreaMenu, o, function(nz) PaintHere(nz) end)
    end)
    if id then
      root:CreateButton("New area just for " .. ItemName(id), function()
        Safely("new area", function()
          local nz = NewZone()
          nz.items[id] = true
          SelectArea(nz.id)
          PaintHere(nz)
        end)
      end)
    end
    -- the area this slot is painted with
    if z then
      local area = root:CreateButton("Area: " .. ZoneLabel(z))
      FillAreaMenu(area, z)
      root:CreateButton("Paint with " .. ZoneLabel(z), function() Safely("bag paint", SetLayoutSelection, z.id, nil) end)
      root:CreateButton("Clear this slot", function() Safely("bag paint", LayoutApplyOnBag, o.place, o.slot, "erase"); ns.RefreshBagPaint() end)
    end
    -- the item in it
    if id then
      root:CreateDivider()
      root:CreateTitle(ItemName(id))
      if #l.zones > 0 then
        local add = root:CreateButton("Put on an area's list")
        for _, zone in ipairs(l.zones) do
          local listed = zone.items and zone.items[id]
          add:CreateCheckbox(ZoneLabel(zone), function() return listed and true or false end, function()
            Safely("area items", function()
              if zone.items[id] then zone.items[id] = nil
              else
                zone.items[id] = true
                if zone.exclude then zone.exclude[id] = nil end
              end
              LayoutChanged()
            end)
          end)
        end
      end
    end
    if pinned then
      root:CreateButton("Unpin " .. ItemName(pinned), function()
        Safely("bag paint", function() UnpinSlot(key); ns.RefreshBagPaint() end)
      end)
    end
    if id and pinned ~= id then
      root:CreateButton("Pin " .. ItemName(id) .. " here", function()
        Safely("bag paint", function() PinItem(id, o.place, o.slot); ns.RefreshBagPaint() end)
      end)
    end
    if id and z then
      local out = z.exclude and z.exclude[id]
      root:CreateButton((out and "Allow " or "Keep ") .. ItemName(id) .. (out and " in " or " out of ") .. ZoneLabel(z), function()
        Safely("bag paint", function()
          z.exclude = z.exclude or {}
          z.exclude[id] = (not out) or nil
          if not out and z.items then z.items[id] = nil end
          LayoutChanged()
        end)
      end)
    end
    -- this bag, and the rest
    root:CreateDivider()
    root:CreateButton("Clear all of " .. PlaceName(o.place), function()
      Safely("bag paint", function()
        local key0 = tostring(o.place) .. ":"
        for k in pairs(l.slots) do if k:sub(1, #key0) == key0 then l.slots[k] = nil end end
        LayoutChanged()
      end)
    end)
    root:CreateButton(PaintingGuild() and "Tidy this guild bank tab" or "Tidy now", function() Safely("tidy", TidyNow) end)
    root:CreateButton("Open the grid", function() Safely("layout", function() if not (LayoutWindow() and LayoutWindow():IsShown()) then ToggleLayout() end end) end)
    if not PaintingGuild() then root:CreateButton("Vendor list", function() Safely("vendor", ToggleMarks) end) end
    root:CreateButton("Options", function() Safely("options", OpenOptions) end)
  end)
end

local function Overlay(i)
  local o = overlays[i]
  if o then return o end
  o = CreateFrame("Button", nil, UIParent)
  o.skOverlay = true -- never mistaken for a bag slot when we scan
  o:EnableMouse(true) -- setting mouse scripts doesn't turn the mouse on here (measured: clicks fell through to Bagnon)
  o:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  o.wash = o:CreateTexture(nil, "ARTWORK"); o.wash:SetAllPoints()
  o.glow = o:CreateTexture(nil, "OVERLAY")
  o.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  o.glow:SetBlendMode("ADD")
  o.glow:SetPoint("CENTER")
  o.pin = o:CreateTexture(nil, "OVERLAY", nil, 2); o.pin:SetSize(8, 8); o.pin:SetPoint("TOPRIGHT", -1, -1)
  o.pin:SetColorTexture(1, 0.82, 0, 1)
  local hl = o:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.2)
  local function Tip(self)
    if not self.place then return end
    local key = SlotKey(self.place, self.slot)
    local z = EditLayout().slots[key] and ZoneByID(EditLayout().slots[key])
    local pinned = PinnedAt(key)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(PlaceName(self.place) .. ", slot " .. self.slot)
    GameTooltip:AddLine(z and ("Area: " .. ZoneLabel(z)) or "Free slot", 1, 1, 1)
    if pinned then GameTooltip:AddLine("Pinned: " .. ItemName(pinned), 1, 0.82, 0) end
    local id = SlotItem(self.place, self.slot)
    if id then GameTooltip:AddLine("Now: " .. ItemName(id), 0.6, 0.6, 0.6) end
    GameTooltip:AddLine("Left: use the brush (drag for more)   Double-click: clear   Right: options", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end
  -- Left: the brush (Eraser clears; drag for more). Right: a menu of options for the slot.
  o:SetScript("OnMouseDown", function(self, mouse)
    Safely("bag paint", function()
      if mouse == "RightButton" then return end
      local double = IsDoubleClick(self.place, self.slot) -- every click counts, Delete mode too
      held = (LayoutMode() == "delete" or double) and "erase" or "paint"
      LayoutApplyOnBag(self.place, self.slot, held)
      Tip(self)
    end)
  end)
  o:SetScript("OnMouseUp", function(self, mouse)
    held = nil
    if mouse == "RightButton" then Safely("bag paint menu", SlotMenu, self) end
  end)
  o:SetScript("OnEnter", function(self)
    if held and IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
      local _, b = LayoutSelection()
      if b ~= "bag" and b ~= "pin" then Safely("bag paint", LayoutApplyOnBag, self.place, self.slot, held) end
    else
      held = nil
    end
    Safely("bag paint tip", Tip, self)
  end)
  o:SetScript("OnLeave", GameTooltip_Hide)
  overlays[i] = o
  return o
end

local function Paint(o)
  local key = SlotKey(o.place, o.slot)
  local l = EditLayout()
  local z = l.slots[key] and ZoneByID(l.slots[key])
  local sel = LayoutSelection()
  local w, h = o:GetSize()
  o.glow:SetSize((w or 30) * 1.8, (h or 30) * 1.8)
  if z then
    local r, g, b = ZoneColor(z)
    local on = z.id == sel
    o.glow:SetVertexColor(r, g, b, on and 1 or 0.7); o.glow:Show()
    o.wash:SetColorTexture(r, g, b, on and 0.4 or 0.25); o.wash:Show()
  else
    o.glow:Hide()
    o.wash:SetColorTexture(0, 0, 0, 0.25); o.wash:Show() -- unpainted slots a little dark, so painted ones stand out
  end
  o.pin:SetShown(PinnedAt(key) ~= nil)
end

-- A shown, square button 16-80 px: the shape of a bag slot. Errors on secret values (callers pcall it).
local function IsSlotCandidate(f)
  if f.IsForbidden and f:IsForbidden() then return false end
  if not (f.IsVisible and f:IsVisible() and f.IsObjectType) then return false end
  if not (f:IsObjectType("Button") or f:IsObjectType("ItemButton")) then return false end
  local w, h = f:GetSize()
  return (w and h and w >= 16 and w <= 80 and math.abs(w - h) <= 4) and true or false
end

-- Every visible bag slot button, read once (the scan is the slow part; overlays follow their buttons)
-- The guild bank's slot buttons (7 columns of 14; each button's ID is its slot)
local function ScanGuild()
  lastScan = GetTime()
  local found, f, tab = {}, _G.GuildBankFrame, CurrentGuildTab()
  if not (f and tab and type(rawget(f, "Columns")) == "table") then return found end
  for c = 1, 7 do
    local col = f.Columns[c]
    local buttons = col and rawget(col, "Buttons")
    for i = 1, GUILD_PER_COLUMN do
      local b = buttons and buttons[i]
      if b and b:IsVisible() then
        local slot = b:GetID()
        if slot and slot >= 1 and slot <= GUILD_SLOTS then
          found[#found + 1] = { button = b, slot = slot, place = "g" .. tab }
        end
      end
    end
  end
  return found
end

local function Scan()
  if PaintingGuild() then return ScanGuild() end
  lastScan = GetTime()
  local found, seen = {}, {}
  local f = EnumerateFrames()
  while f do
    -- Some frames hand back "secret" values (Forever hides protected data that way) and testing one
    -- errors, so each frame is checked inside pcall and any frame that can't be read is skipped.
    local ok, yes = false, false
    if not rawget(f, "skOverlay") then ok, yes = pcall(IsSlotCandidate, f) end
    local bag, slot
    if ok and yes then
      local okBag; okBag, bag, slot = pcall(ButtonBagSlot, f)
      if not okBag then bag, slot = nil, nil end
    end
    if bag then
      do
        local place = bag and PlaceOf(bag)
        if place then
          local key = SlotKey(place, slot)
          -- BetterBags and others stack two buttons on one slot: keep the top one
          local other = seen[key]
          if not other or (f:GetFrameLevel() or 0) > (other.button:GetFrameLevel() or 0) then
            local e = other or {}
            e.button, e.bag, e.slot, e.place = f, bag, slot, place
            if not other then found[#found + 1] = e; seen[key] = e end
          end
        end
      end
    end
    f = EnumerateFrames(f)
  end
  return found
end

local STRATA_ABOVE = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG", DIALOG = "FULLSCREEN",
  FULLSCREEN = "FULLSCREEN_DIALOG", FULLSCREEN_DIALOG = "FULLSCREEN_DIALOG" }

local function Place(list)
  byButton = {}
  for i, e in ipairs(list) do
    local o = Overlay(i)
    o.button, o.bag, o.slot, o.place = e.button, e.bag, e.slot, e.place
    o:ClearAllPoints()
    o:SetAllPoints(e.button)
    -- one strata above the button: in the same strata Bagnon's buttons stayed on top even 20 levels
    -- below us (measured), and painting is a short modal mode anyway
    o:SetFrameStrata(STRATA_ABOVE[e.button:GetFrameStrata()] or "DIALOG")
    o:SetFrameLevel((e.button:GetFrameLevel() or 1) + 20)
    Paint(o)
    o:Show()
    byButton[e.button] = o
  end
  for i = #list + 1, #overlays do overlays[i]:Hide(); overlays[i].button = nil end
  return #list
end

local function Rescan()
  if not painting then return 0 end
  return Place(Scan())
end

-- /bp paintinfo: what the bag scan found and where the overlays sit (for fixing bag addon support)
local infoRuns = {} -- the last few /bp paintinfo runs, so two hovers can be copied at once
function BagPaintInfo()
  local lines = {}
  local function Print(msg) lines[#lines + 1] = msg end
  local list = Scan()
  Print(("Bag paint: painting=%s, bag addon=%s, scan finds %d slot buttons, %d overlays made."):format(
    tostring(painting), BagAddonName() or "none", #list, #overlays))
  -- the button under the mouse: what we read from it, and which scanned entries share its slot
  local foci = GetMouseFoci and GetMouseFoci()
  local m = foci and foci[1]
  if m then
    local ok, bag, slot = pcall(ButtonBagSlot, m)
    local okC, cand = pcall(IsSlotCandidate, m)
    Print(("  under mouse: %s candidate=%s bag %s slot %s overlay=%s"):format(m:GetName() or "?", tostring(okC and cand),
      tostring(ok and bag), tostring(ok and slot), byButton[m] and "yes" or "no"))
    -- the raw values each way of reading a button gives (for buttons we can't read yet, like the bank's)
    local function Try(fn, ...)
      if type(fn) ~= "function" then return "none" end
      local okT, v = pcall(fn, ...)
      return okT and tostring(v) or "error"
    end
    local parent = m.GetParent and m:GetParent()
    Print(("    raw: GetBagID %s, GetID %s, bagID %s, bag %s, slotID %s, slot %s, parent %s (GetID %s, GetBagID %s)"):format(
      Try(m.GetBagID, m), Try(m.GetID, m), tostring(rawget(m, "bagID")), tostring(rawget(m, "bag")),
      tostring(rawget(m, "slotID")), tostring(rawget(m, "slot")),
      parent and (parent:GetName() or "?") or "none", parent and Try(parent.GetID, parent) or "-",
      parent and Try(parent.GetBagID, parent) or "-"))
    local bagGuess = tonumber(Try(m.GetBagID, m)) or (parent and tonumber(Try(parent.GetID, parent)))
    if bagGuess then
      Print(("    bag %d: GetNumSlots %s, bank IDs %s"):format(bagGuess, tostring(GetNumSlots(bagGuess)),
        table.concat(AllBankIDs(), ",")))
    end
    local o = byButton[m]
    if o then
      local p = o:GetParent()
      Print(("    overlay: visible %s, mouse %s, parent %s (shown %s), %s/%d, scale %.2f vs button %.2f"):format(
        tostring(o:IsVisible()), tostring(o:IsMouseEnabled()), p and (p:GetName() or "?") or "none", tostring(p and p:IsShown()),
        o:GetFrameStrata(), o:GetFrameLevel(), o:GetEffectiveScale(), m:GetEffectiveScale()))
      local function R(f)
        local l, btm, w, h = f:GetRect()
        return l and ("%.0f,%.0f %.0fx%.0f"):format(l, btm, w, h) or "no rect"
      end
      Print(("    rects: overlay %s, button %s, overlay points %d"):format(R(o), R(m), o:GetNumPoints()))
    end
    for _, e in ipairs(list) do
      if ok and e.bag == bag and e.slot == slot then
        local b = e.button
        Print(("    scan kept %s (%s, level %d, visible %s)"):format(b:GetName() or "?", b:GetParent() and b:GetParent():GetName() or "?",
          b:GetFrameLevel(), tostring(b:IsVisible())))
      end
    end
  end
  for i = 1, math.min(3, #list) do
    local e = list[i]
    local b, o = e.button, byButton[e.button]
    Print(("  %s bag %s slot %s: button %s/%d %s, overlay %s"):format(b:GetName() or "?", e.bag, e.slot,
      b:GetFrameStrata(), b:GetFrameLevel(), b:IsMouseEnabled() and "mouse" or "no mouse",
      o and (o:GetFrameStrata() .. "/" .. o:GetFrameLevel() .. (o:IsShown() and " shown" or " hidden")) or "none"))
    local function R(f)
      local l, btm, w, h = f:GetRect()
      local s = f:GetEffectiveScale()
      return l and ("%d,%d %dx%d"):format(l * s, btm * s, w * s, h * s) or "no rect"
    end
    Print(("    on screen: button %s, overlay %s, overlay alpha %.2f, wash %s"):format(R(b), o and R(o) or "-",
      o and o:GetEffectiveAlpha() or 0, o and o.wash and (o.wash:IsShown() and "shown" or "hidden") or "-"))
  end
  -- which bags the scan read, and every slot-shaped button it couldn't read (grouped by the
  -- window they're in), so the bank's buttons show up without having to hover one
  local perBag = {}
  for _, e in ipairs(list) do perBag[e.bag] = (perBag[e.bag] or 0) + 1 end
  local read = {}
  for bagID, n in pairs(perBag) do read[#read + 1] = bagID .. ":" .. n end
  table.sort(read)
  Print("  read per bag: " .. (next(read) and table.concat(read, " ") or "none") .. "   bank open: " .. tostring(bankOpen and true or false))
  local unread, order = {}, {}
  local f = EnumerateFrames()
  while f do
    if not rawget(f, "skOverlay") then
      local okC, cand = pcall(IsSlotCandidate, f)
      if okC and cand then
        local okB, bagID = pcall(ButtonBagSlot, f)
        if not (okB and bagID) then
          local p = f.GetParent and f:GetParent()
          local pname = p and (p:GetName() or tostring(p.GetDebugName and p:GetDebugName() or "?")) or "none"
          if not unread[pname] then unread[pname] = {}; order[#order + 1] = pname end
          table.insert(unread[pname], f)
        end
      end
    end
    f = EnumerateFrames(f)
  end
  local function Try(fn, ...)
    if type(fn) ~= "function" then return "none" end
    local okT, v = pcall(fn, ...)
    return okT and tostring(v) or "error"
  end
  Print("  slot-shaped buttons it couldn't read: " .. #order .. " windows")
  for i = 1, math.min(6, #order) do
    local pname, list2 = order[i], unread[order[i]]
    Print(("  in %s: %d buttons"):format(pname, #list2))
    for k = 1, math.min(2, #list2) do
      local b = list2[k]
      local p = b:GetParent()
      Print(("    %s: GetBagID %s, GetID %s, bagID %s, bag %s, slotID %s, slot %s, parent GetID %s, parent GetBagID %s"):format(
        b:GetName() or (b.GetDebugName and b:GetDebugName()) or "?", Try(b.GetBagID, b), Try(b.GetID, b),
        tostring(rawget(b, "bagID")), tostring(rawget(b, "bag")), tostring(rawget(b, "slotID")), tostring(rawget(b, "slot")),
        p and Try(p.GetID, p) or "-", p and Try(p.GetBagID, p) or "-"))
    end
  end
  infoRuns[#infoRuns + 1] = table.concat(lines, "\n")
  while #infoRuns > 4 do table.remove(infoRuns, 1) end
  ShowCopyBox("Bag Painter: paint info", "Hover a slot, run /bp paintinfo again to add it. Then Ctrl+A, Ctrl+C.",
    table.concat(infoRuns, "\n\n"))
end

local RefreshBanner, BannerText -- defined further down

function ns.RefreshBagPaint()
  if not painting then return end
  RefreshBanner()
  for _, o in ipairs(overlays) do
    if o:IsShown() and o.button then Paint(o) end
  end
end

------------------------------------------------------------------------
-- Start / stop
------------------------------------------------------------------------
-- The painting panel: middle of the screen while you paint on your bags. Every option lives
-- here: the areas (make, pick, name, what goes in them), the brushes, how the layout behaves,
-- Tidy, the vendor list, settings. The grid (Use the grid) is only a bag to paint on.
local PANEL_W, PANEL_H = 720, 278
local BRUSH_GLYPHS = {
  { "slot", "Slot", "One slot at a time. Hold the button and drag to paint a lot.", { { 0, 0, 8 } } },
  { "row", "Row", "A whole row.", { { -6, 0, 5 }, { 0, 0, 5 }, { 6, 0, 5 } } },
  { "column", "Column", "A whole column.", { { 0, 6, 5 }, { 0, 0, 5 }, { 0, -6, 5 } } },
  { "bag", "Bag", "The whole bag in one click.", { { -5, 5, 4 }, { 0, 5, 4 }, { 5, 5, 4 }, { -5, 0, 4 }, { 0, 0, 4 },
    { 5, 0, 4 }, { -5, -5, 4 }, { 0, -5, 4 }, { 5, -5, 4 } } },
  { "pin", "Pin", "Click a slot to pin the item that's in it there (click again to unpin).", "pin" },
  { "move", "Move", "Move items around like normal: wherever you drop one, it's pinned there and stays.", "move" },
}
local MAX_CHIPS, CHIPS_PER_ROW = 14, 5
local SIMPLE_H = 158 -- Simple: title, status, help, two rows of areas, the bottom row
-- Simple painting keeps Slot and Bag; the rest are Advanced
SIMPLE_HIDES_BRUSH = { row = true, column = true, pin = true, move = true }
local CHIP_W = 136
-- Advanced: a bigger panel with roomier chips
FULL_W, FULL_CHIP_W = 820, 124

function RefreshBanner()
  local b = banner
  if not (b and b:IsShown()) then return end
  local sel, brush = LayoutSelection()
  local zones = EditLayout().zones
  local z = sel and ZoneByID(sel)
  local guild = PaintingGuild()
  b.text:SetText(BannerText())
  -- under the title: what a click does right now
  local status
  if LayoutMode() == "delete" then status = "|cffff6060Deleting:|r click or drag over slots to clear them"
  elseif brush == "pin" then status = "Pinning: click a slot to keep what's in it there"
  elseif brush == "move" then status = "Moving: move things like normal, they stay where you drop them"
  elseif z then
    local r, g, bl = ZoneColor(z)
    status = ("Painting |cff%02x%02x%02x%s|r"):format(math.floor(r * 255), math.floor(g * 255), math.floor(bl * 255), ZoneLabel(z))
  elseif PaintingGuild() then status = "Make an area first: click |cffffd100+ New area|r"
  else status = "Click |cffffd100Learn my bags|r, or |cffffd100+ New area|r to paint your own" end
  b.status:SetText(status)
  -- the guild bank (GM and officers): switch between it and your own bags
  b.target:SetShown(CanPaintGuild())
  b.target:SetText(guild and "My bags" or "Guild bank")

  -- Simple = the small panel; Advanced (and the guild bank) = the big one, in sections
  local full = not (not Settings().paintAdvanced and not guild)
  local cw, cy, cstep = full and FULL_CHIP_W or CHIP_W, full and -88 or -62, full and 28 or 26
  -- area chips, then "+ New area" (rows of five, each row centered)
  local shown = math.min(#zones, MAX_CHIPS)
  local total = shown + ((#zones < MAX_CHIPS) and 1 or 0)
  local function PlaceChip(chip, i)
    local row = math.floor((i - 1) / CHIPS_PER_ROW)
    local inRow = math.min(CHIPS_PER_ROW, total - row * CHIPS_PER_ROW)
    local x0 = -(inRow * (cw + 4) - 4) / 2
    chip:SetSize(cw, full and 24 or 22)
    chip:ClearAllPoints()
    chip:SetPoint("TOPLEFT", b, "TOP", x0 + ((i - 1) % CHIPS_PER_ROW) * (cw + 4), cy - row * cstep)
  end
  for i, chip in ipairs(b.chips) do
    local zone = zones[i]
    chip:SetShown(i <= shown)
    if zone and i <= shown then
      chip.zoneID = zone.id
      chip.swatch:SetColorTexture(ZoneColor(zone))
      chip.label:SetText(ZoneLabel(zone))
      PlaceChip(chip, i)
      if chip.SetBackdropBorderColor then
        if zone.id == sel then chip:SetBackdropBorderColor(1, 0.82, 0, 1) else chip:SetBackdropBorderColor(0.35, 0.35, 0.4, 1) end
      end
    end
  end
  b.newChip:SetShown(#zones < MAX_CHIPS)
  if #zones < MAX_CHIPS then PlaceChip(b.newChip, total) end
  b.noAreas:SetShown(#zones == 0)

  -- everything under the chips moves down when they need a third row
  local rows = math.max(2, math.ceil(total / CHIPS_PER_ROW))
  local dy = (rows - 2) * 26
  -- Simple: the basics (Slot and Bag brushes, no switches row); Advanced: everything
  local adv = Settings().paintAdvanced and true or false
  -- Simple (your bags): the areas, Learn my bags, Tidy, Done. Click or drag paints, double-click
  -- clears, right-click has the rest. The guild bank always shows the whole panel.
  local simple = not adv and not guild
  b:SetHeight(simple and (SIMPLE_H + dy) or (PANEL_H + dy - ((adv or guild) and 0 or 28))) -- the guild note takes the switches' row
  for _, s in ipairs(b.below) do
    s[1]:ClearAllPoints()
    s[1]:SetPoint(s[2], b, s[3], s[4], s[5] - dy)
  end
  if (simple and brush ~= "slot") or (not adv and SIMPLE_HIDES_BRUSH[brush]) or (guild and brush == "move") then return SetLayoutSelection(nil, "slot") end
  local shownBrushes = {}
  for _, bb in ipairs(b.brushes) do
    bb:SetShown(not simple and (adv or not SIMPLE_HIDES_BRUSH[bb.key]) and not (guild and bb.key == "move"))
    if bb:IsShown() then shownBrushes[#shownBrushes + 1] = bb end
  end
  local bx0 = -(#shownBrushes * 26 - 4) / 2
  for i, bb in ipairs(shownBrushes) do
    bb:ClearAllPoints()
    bb:SetPoint("TOPLEFT", b, "TOP", bx0 + (i - 1) * 26, -150 - dy)
  end
  b.modeBtn:SetText(adv and "Advanced" or "Simple")
  b.az:SetShown(adv)

  -- the picked area
  b.areaRow:SetShown(z ~= nil and not simple)
  if z then
    if not b.nameBox:HasFocus() and (b.nameBox:GetText() or "") ~= (z.name or "") then b.nameBox:SetText(z.name or "") end
    b.nameHint:SetShown((b.nameBox:GetText() or "") == "")
    b.what:SetText(AreaWhat(z))
    b.items:SetText("Items (" .. AreaItemCount(z) .. ")")
    b.colorBtn.tex:SetColorTexture(ZoneColor(z))
    b.az:SetText(z.sortAZ and "|cff40ff40A-Z|r" or "A-Z")
    if z.sortAZ then b.az:LockHighlight() else b.az:UnlockHighlight() end
  end

  -- what the picked brush does, in plain words
  for _, d in ipairs(BRUSH_GLYPHS) do
    if d[1] == brush then
      local del = LayoutMode() == "delete"
      local painting = brush ~= "pin" and brush ~= "move"
      local what = del and ((brush == "pin") and "Delete: click a pinned slot to unpin it." or "Delete: click or drag to clear slots.")
        or (d[2] .. ": " .. d[3] .. ((painting and z) and ("  (" .. ZoneLabel(z) .. ")") or ""))
      b.desc:SetText(what .. "  Right-click a slot for more.")
    end
  end
  -- Paint / Delete mode buttons
  local del = LayoutMode() == "delete"
  if del then b.modeDelete:LockHighlight(); b.modePaint:UnlockHighlight() else b.modePaint:LockHighlight(); b.modeDelete:UnlockHighlight() end
  b.modePaint:SetText((del and "" or "|cffffd100> ") .. "Paint" .. (del and "" or "|r"))
  b.modeDelete:SetText((del and "|cffff6060> " or "") .. "Delete" .. (del and "|r" or ""))
  b.modePaint:SetShown(not simple)
  b.modeDelete:SetShown(not simple)
  b.desc:SetShown(not simple)
  if simple and del then SetLayoutMode("paint") end
  -- Move: the overlays let clicks through so the bags work like normal
  for _, o in ipairs(overlays) do o:EnableMouse(brush ~= "move") end
  for _, bb in ipairs(b.brushes) do
    local on = brush == bb.key
    bb.sel:SetShown(on)
    for _, g in ipairs(bb.glyph) do
      if bb.pin then g:SetDesaturated(not on); g:SetAlpha(on and 1 or 0.7)
      else g:SetColorTexture(on and 1 or 0.75, on and 0.82 or 0.75, on and 0 or 0.75, 1) end
    end
  end

  -- how the layout behaves (Advanced, your bags; the guild bank's is always on and shared instead)
  for _, t in ipairs(b.toggles) do t:SetShown(adv and not guild); t:Refresh() end
  b.vendor:SetShown(not guild and not simple)
  b.copy:SetShown(adv and not guild)
  b.grid:SetShown(not simple)
  b.options:SetShown(not simple)
  b.layoutsBtn:SetShown(not simple and not guild)
  b.learn:SetShown(not guild)
  b.learn:ClearAllPoints()
  if simple then b.learn:SetPoint("BOTTOMLEFT", 12, 10) else b.learn:SetPoint("RIGHT", b.done, "LEFT", -6, 0) end
  b.tidy:ClearAllPoints()
  if simple then b.tidy:SetPoint("LEFT", b.learn, "RIGHT", 6, 0) else b.tidy:SetPoint("LEFT", b.grid, "RIGHT", 6, 0) end
  b.guildNote:SetShown(guild)
  if guild then
    local gl = GuildLayout()
    if gl.locked and not IsGM() then
      b.guildNote:SetText("|cffff8040Locked by the GM:|r you can look and Tidy, not change it.")
    else
      b.guildNote:SetText((gl.locked and "Locked (only you change it). " or "Shared with your guild's officers who have Bag Painter.") ..
        ((gl.by and gl.rev > 0) and ("  Last change: " .. gl.by .. ".") or ""))
    end
  end
  b.tidy:SetText(guild and "Tidy tab" or "Tidy")
  b.tidy:SetEnabled(guild or (LayoutOn() and true or false))
  local lw = LayoutWindow and LayoutWindow()
  if lw and lw:IsShown() then b.grid:LockHighlight() else b.grid:UnlockHighlight() end
  LayoutPanel(b, full, rows, guild)
end

-- Colors for the Advanced panel's own pieces (cards, tiles, switches), Classic or Modern
local function Look()
  local pal = Palette()
  local sq = pal.square
  if sq then
    return { card = sq.button, cardHover = sq.hover, edge = sq.edge, accent = sq.accent, inset = sq.input,
      on = sq.accent, off = { 0.25, 0.27, 0.32, 1 }, text = { 0.95, 0.96, 0.98 } }
  end
  return { card = { 0, 0, 0, 0.45 }, cardHover = { 0.12, 0.1, 0.05, 0.8 }, edge = { 0.42, 0.34, 0.14, 1 },
    accent = { 1, 0.82, 0, 1 }, inset = { 0, 0, 0, 0.35 }, on = { 0.25, 0.75, 0.3, 1 }, off = { 0.28, 0.28, 0.28, 1 },
    text = { 1, 1, 1 } }
end
ns.PanelLook = Look

-- An area as a chip (Simple) or a card (Advanced: color bar, name, what goes in it, slots)
function StyleChip(chip, full, picked, zone)
  local look = Look()
  chip.bar:SetShown(full)
  chip.sub:SetShown(full and zone ~= nil)
  chip.swatch:SetShown(not full)
  chip.label:ClearAllPoints()
  if full then
    chip.label:SetFontObject(GameFontHighlight)
    chip.label:SetPoint("TOPLEFT", chip.bar, "TOPRIGHT", 8, -7)
    chip.label:SetPoint("RIGHT", -6, 0)
    if zone then
      -- the name usually says what it holds already: then just the slot count
      local what = AreaWhat(zone)
      local n = ZoneSize(zone.id)
      local count = n == 0 and "no slots yet" or (n == 1 and "1 slot" or (n .. " slots"))
      if what == ZoneLabel(zone) then
        chip.sub:SetText("|cff9a9a9a" .. count .. "|r")
      else
        chip.sub:SetText(what .. "  |cff808080" .. count .. "|r")
      end
      chip.bar:SetColorTexture(ZoneColor(zone))
    else
      chip.bar:SetColorTexture(look.accent[1], look.accent[2], look.accent[3], 1)
    end
    if chip.SetBackdropColor then
      local c = picked and look.cardHover or look.card
      chip:SetBackdropColor(c[1], c[2], c[3], c[4] or 1)
      local e = picked and look.accent or look.edge
      chip:SetBackdropBorderColor(e[1], e[2], e[3], 1)
    end
  else
    chip.label:SetFontObject(GameFontHighlightSmall)
    chip.label:SetPoint("LEFT", chip.swatch, "RIGHT", 5, 0)
    chip.label:SetPoint("RIGHT", -4, 0)
    if chip.SetBackdropColor then chip:SetBackdropColor(0.1, 0.1, 0.12, 1) end
  end
end

-- Where everything sits: the small Simple panel, or the big Advanced one:
--   header (title, what you're painting, Guild bank / Simple-Advanced / ? / close)
--   Areas as cards on the left, the picked area on the right
--   Brushes: Paint / Delete and a tile per brush, what it does under them
--   How it behaves: three switches
--   the buttons along the bottom
function LayoutPanel(b, full, rows, guild)
  local W = full and FULL_W or PANEL_W
  local look = Look()
  b:SetWidth(W)
  for _, s in ipairs(b.sections) do s.fs:SetShown(full); s.line:SetShown(full) end
  b.clearAll:SetShown(full and #EditLayout().zones > 0)
  b.close:SetShown(full)
  b.icon:SetShown(full)
  b.areaBg:SetShown(full)
  b.areaTitle:SetShown(full)
  for _, t in ipairs(b.toggles) do t:SetFull(full) end
  for _, bb in ipairs(b.brushes) do
    bb:SetSize(full and 40 or 22, full and 40 or 22)
    bb.label:SetShown(full and bb:IsShown())
  end
  for _, btn in ipairs(b.bottomRow) do btn:SetHeight(full and 26 or 22) end
  if not full then
    b.text:ClearAllPoints(); b.text:SetPoint("TOP", 0, -12)
    b.text:SetFontObject(GameFontNormal); b.text:SetJustifyH("CENTER"); b.text:SetWidth(W - 230)
    b.status:ClearAllPoints(); b.status:SetPoint("TOP", b.text, "BOTTOM", 0, -4)
    b.status:SetJustifyH("CENTER"); b.status:SetWidth(W - 30)
    b.help:ClearAllPoints(); b.help:SetPoint("TOP", b.status, "BOTTOM", 0, -3)
    b.help:SetJustifyH("CENTER"); b.help:SetWidth(W - 30)
    b.desc:SetJustifyH("CENTER")
    b.target:ClearAllPoints(); b.target:SetPoint("TOPLEFT", 8, -8)
    b.help2:ClearAllPoints(); b.help2:SetPoint("TOPRIGHT", -8, -8)
    for _, chip in ipairs(b.chips) do StyleChip(chip, false) end
    StyleChip(b.newChip, false)
    return
  end
  local L, R = 16, 16

  -- header: icon, big title, what a click does now; buttons on the right
  b.icon:ClearAllPoints(); b.icon:SetPoint("TOPLEFT", L, -12)
  b.text:ClearAllPoints(); b.text:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 10, -1)
  b.text:SetFontObject(GameFontNormalLarge); b.text:SetJustifyH("LEFT"); b.text:SetWidth(300)
  b.status:ClearAllPoints(); b.status:SetPoint("TOPLEFT", b.text, "BOTTOMLEFT", 0, -4)
  b.status:SetJustifyH("LEFT"); b.status:SetWidth(W - 340)
  b.help:ClearAllPoints(); b.help:SetPoint("TOPLEFT", b.status, "BOTTOMLEFT", 0, -3)
  b.help:SetJustifyH("LEFT"); b.help:SetWidth(W - 340)
  b.close:ClearAllPoints(); b.close:SetPoint("TOPRIGHT", -6, -6)
  b.help2:ClearAllPoints(); b.help2:SetPoint("RIGHT", b.close, "LEFT", -4, 0)
  b.modeBtn:ClearAllPoints(); b.modeBtn:SetPoint("RIGHT", b.help2, "LEFT", -6, 0)
  b.target:ClearAllPoints(); b.target:SetPoint("RIGHT", b.modeBtn, "LEFT", -6, 0)
  local head = b.sections.head
  head.fs:Hide()
  head.line:ClearAllPoints()
  head.line:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -72)
  head.line:SetPoint("TOPRIGHT", b, "TOPRIGHT", -12, -72)
  head.line:SetHeight(1)

  local function Sec(s, x, y, rightEdge)
    s.fs:ClearAllPoints()
    s.fs:SetPoint("TOPLEFT", b, "TOPLEFT", x, y)
    s.line:ClearAllPoints()
    s.line:SetPoint("LEFT", s.fs, "RIGHT", 8, 0)
    s.line:SetPoint("RIGHT", b, "LEFT", rightEdge, 0)
    s.line:SetPoint("TOP", s.fs, "CENTER", 0, 0)
    s.line:SetHeight(1)
  end

  -- the picked area on the right
  local sideW = 270
  local sideX = W - R - sideW
  local leftW = sideX - 14 - L

  -- Areas: cards, three to a row
  local top = -86
  Sec(b.sections.areas, L, top, b.clearAll:IsShown() and (sideX - 14 - 84) or (sideX - 14))
  b.clearAll:ClearAllPoints()
  b.clearAll:SetPoint("TOPRIGHT", b, "TOPLEFT", sideX - 14, top + 4)
  local per, gap = 3, 6
  local cw = math.floor((leftW - gap * (per - 1)) / per)
  local ch = 50
  local zones = EditLayout().zones
  local sel = LayoutSelection()
  local cards = {}
  for _, chip in ipairs(b.chips) do if chip:IsShown() then cards[#cards + 1] = chip end end
  if b.newChip:IsShown() then cards[#cards + 1] = b.newChip end
  for i, chip in ipairs(cards) do
    chip:SetSize(cw, ch)
    chip:ClearAllPoints()
    chip:SetPoint("TOPLEFT", b, "TOPLEFT", L + ((i - 1) % per) * (cw + gap), top - 22 - math.floor((i - 1) / per) * (ch + gap))
    local z = chip ~= b.newChip and ZoneByID(chip.zoneID) or nil
    StyleChip(chip, true, z and z.id == sel, z)
  end
  if b.newChip:IsShown() then b.newChip.sub:SetText("|cff808080Pick what goes in it|r"); b.newChip.sub:Show() end
  local cardRows = math.max(2, math.ceil(#cards / per))
  b.noAreas:ClearAllPoints()
  b.noAreas:SetPoint("TOPLEFT", b, "TOPLEFT", L + cw + gap, top - 40)
  local areasH = 22 + cardRows * (ch + gap)

  -- the picked area (right): color + name, what goes here, its list, A-Z, delete
  local sideH = math.max(areasH, 196)
  b.areaRow:Show()
  b.areaRow:ClearAllPoints()
  b.areaRow:SetPoint("TOPLEFT", b, "TOPLEFT", sideX, top + 2)
  b.areaRow:SetSize(sideW, sideH)
  b.areaBg:SetColorTexture(look.inset[1], look.inset[2], look.inset[3], look.inset[4] or 1)
  local z = SelectedArea()
  b.areaTitle:SetText(z and "Picked area" or "Picked area\n\n|cff9d9d9dClick an area on the left to name it, choose what goes in it, give it a color or a list.|r")
  for _, c in ipairs({ b.colorBtn, b.nameBox, b.what, b.items, b.az, b.del }) do c:SetShown(z ~= nil) end
  local inner = sideW - 24
  b.colorBtn:SetSize(36, 36)
  b.colorBtn:ClearAllPoints(); b.colorBtn:SetPoint("TOPLEFT", b.areaRow, "TOPLEFT", 12, -34)
  b.nameBox:SetSize(inner - 50, 26)
  b.nameBox:ClearAllPoints(); b.nameBox:SetPoint("LEFT", b.colorBtn, "RIGHT", 12, 0)
  b.what:SetSize(inner, 28)
  b.what:ClearAllPoints(); b.what:SetPoint("TOPLEFT", b.colorBtn, "BOTTOMLEFT", 0, -12)
  b.items:SetSize(math.floor((inner - 6) * 0.62), 28)
  b.items:ClearAllPoints(); b.items:SetPoint("TOPLEFT", b.what, "BOTTOMLEFT", 0, -8)
  b.az:SetSize(inner - b.items:GetWidth() - 6, 28)
  b.az:ClearAllPoints(); b.az:SetPoint("LEFT", b.items, "RIGHT", 6, 0)
  b.del:SetSize(inner, 26)
  b.del:ClearAllPoints(); b.del:SetPoint("BOTTOMLEFT", b.areaRow, "BOTTOMLEFT", 12, 12)
  if z then b.what:SetText("Holds: " .. AreaWhat(z)) end

  -- Brushes: Paint / Delete, then a tile per brush with its name, then what it does
  local y2 = top - math.max(areasH, sideH) - 14
  Sec(b.sections.brush, L, y2, W - R)
  b.modePaint:SetSize(96, 30)
  b.modeDelete:SetSize(96, 30)
  b.modePaint:ClearAllPoints()
  b.modePaint:SetPoint("TOPLEFT", b, "TOPLEFT", L, y2 - 28)
  local bx = L + 96 * 2 + 4 + 28
  for _, bb in ipairs(b.brushes) do
    if bb:IsShown() then
      bb:ClearAllPoints()
      bb:SetPoint("TOPLEFT", b, "TOPLEFT", bx, y2 - 22)
      bx = bx + 64
    end
  end
  b.desc:ClearAllPoints()
  b.desc:SetPoint("TOPLEFT", b, "TOPLEFT", L, y2 - 88)
  b.desc:SetWidth(W - L - R)
  b.desc:SetJustifyH("LEFT")
  b.desc:SetFontObject(GameFontHighlight)

  -- How it behaves (your bags), or the guild bank's note
  local y3 = y2 - 116
  Sec(b.sections.behave, L, y3, W - R)
  b.sections.behave.fs:SetText(guild and "Guild bank" or "How it behaves")
  local tw = math.floor((W - L - R - 12) / 3)
  for i, t in ipairs(b.toggles) do
    t:SetWidth(tw)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", b, "TOPLEFT", L + (i - 1) * (tw + 6), y3 - 24)
  end
  b.guildNote:ClearAllPoints()
  b.guildNote:SetPoint("TOPLEFT", b, "TOPLEFT", L, y3 - 26)
  b.guildNote:SetWidth(W - L - R)
  b.guildNote:SetJustifyH("LEFT")

  -- the buttons along the bottom, under a line
  local foot = b.sections.foot
  foot.fs:Hide()
  foot.line:ClearAllPoints()
  foot.line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 12, 50)
  foot.line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 50)
  foot.line:SetHeight(1)
  b:SetHeight(-(y3 - 24 - 30) + 66)
end

-- Tidy: the open guild bank tab while you paint the guild bank, else your bags (and bank)
function TidyNow()
  if PaintingGuild() then GuildTidy(true) else TidyBank(true) end
end

-- Your bags <-> the guild bank: other areas, other slots
function RefreshTarget()
  lastTarget = PaintingGuild()
  Rescan()
  LayoutChanged()
  if banner and banner:IsShown() then RefreshBanner() end
end

local function Chip(b)
  local chip = CreateFrame("Button", nil, b, BackdropTemplateMixin and "BackdropTemplate" or nil)
  chip:SetSize(CHIP_W, 22)
  chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  if chip.SetBackdrop then
    chip:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    chip:SetBackdropColor(0.1, 0.1, 0.12, 1)
  end
  local hl = chip:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
  chip.swatch = chip:CreateTexture(nil, "OVERLAY")
  chip.swatch:SetSize(10, 10)
  chip.swatch:SetPoint("LEFT", 6, 0)
  chip.label = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  chip.label:SetPoint("LEFT", chip.swatch, "RIGHT", 5, 0)
  chip.label:SetPoint("RIGHT", -4, 0)
  chip.label:SetJustifyH("LEFT")
  chip.label:SetWordWrap(false)
  -- Advanced cards: a color bar down the left, and what goes in it under the name
  chip.bar = chip:CreateTexture(nil, "ARTWORK")
  chip.bar:SetPoint("TOPLEFT", 1, -1)
  chip.bar:SetPoint("BOTTOMLEFT", 1, 1)
  chip.bar:SetWidth(6)
  chip.bar:Hide()
  chip.sub = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  chip.sub:SetPoint("TOPLEFT", chip.label, "BOTTOMLEFT", 0, -4)
  chip.sub:SetPoint("RIGHT", -6, 0)
  chip.sub:SetJustifyH("LEFT")
  chip.sub:SetWordWrap(false)
  chip.sub:SetTextColor(0.75, 0.75, 0.75)
  chip.sub:Hide()
  return chip
end

-- A "Label ....... on" row that becomes a bigger row with a sliding switch on the Advanced panel
local function AddSwitch(t)
  t.track = t:CreateTexture(nil, "ARTWORK")
  t.track:SetSize(36, 18)
  t.track:SetPoint("RIGHT", -10, 0)
  t.knob = t:CreateTexture(nil, "OVERLAY")
  t.knob:SetSize(14, 14)
  t.track:Hide(); t.knob:Hide()
  local base = t.Refresh
  function t:Refresh()
    base(self)
    if not self.full then return end
    local on
    if self.get then on = self.get() else on = Settings()[self.key] end
    local look = ns.PanelLook()
    local c = on and look.on or look.off
    self.track:SetColorTexture(c[1], c[2], c[3], 1)
    self.knob:SetColorTexture(1, 1, 1, 1)
    self.knob:ClearAllPoints()
    self.knob:SetPoint(on and "RIGHT" or "LEFT", self.track, on and "RIGHT" or "LEFT", on and -2 or 2, 0)
  end
  function t:SetFull(on)
    self.full = on
    self:SetHeight(on and 34 or ROW_H)
    self.track:SetShown(on); self.knob:SetShown(on)
    self.value:SetShown(not on)
    self.label:SetFontObject(on and GameFontHighlight or GameFontNormalSmall)
    self.label:ClearAllPoints()
    self.label:SetPoint("LEFT", on and 12 or 6, 0)
    self.label:SetPoint("RIGHT", on and self.track or self, on and "LEFT" or "RIGHT", -6, 0)
    self.label:SetJustifyH("LEFT")
    self:Refresh()
  end
end

local function Banner()
  if banner then return banner end
  local b = CreateFrame("Frame", "BagpainterBagPaintBanner", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetSize(PANEL_W, PANEL_H)
  b:SetPoint("CENTER", 0, 160)
  -- the dialog layer like the game's pop-ups and our other windows: whichever opened last is on top
  -- (rename / delete / color pop-ups show in front of the panel)
  b:SetFrameStrata("DIALOG")
  b:SetToplevel(true)
  b:EnableMouse(true)
  b:SetMovable(true)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", b.StartMoving)
  b:SetScript("OnDragStop", b.StopMovingOrSizing)
  b:SetClampedToScreen(true)
  -- Classic or Modern like our other windows (the backdrop here, the buttons in ApplyTheme)
  themed.panels[b] = true
  themed.roots[b] = true
  SkinPanel(b)
  -- the color picker belongs to this panel: it goes when the panel goes (old color back)
  b:HookScript("OnHide", function()
    local cp = ColorPickerWindow and ColorPickerWindow()
    if cp and cp:IsShown() then cp:Hide() end
  end)
  b.below = {} -- { frame, point, relPoint, x, y }: moved down when the chips need a third row
  local function Below(f, point, relPoint, x, y)
    b.below[#b.below + 1] = { f, point, relPoint, x, y }
    f:SetPoint(point, b, relPoint, x, y)
  end
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.text:SetPoint("TOP", 0, -12)
  b.text:SetWidth(PANEL_W - 230) -- between the My bags / Guild bank button and Simple / ?
  b.text:SetWordWrap(false)
  -- under the title: what you're painting right now
  b.status = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.status:SetPoint("TOP", b.text, "BOTTOM", 0, -4)
  b.status:SetWidth(PANEL_W - 30)
  b.status:SetWordWrap(false)
  b.help = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.help:SetPoint("TOP", b.status, "BOTTOM", 0, -3)
  b.help:SetWidth(PANEL_W - 30)
  b.help:SetWordWrap(false)
  b.help:SetText("Click or drag to paint, double-click to clear, right-click for more. Esc or Done when you're finished.")

  -- section titles with a line after them (Advanced); themed like our other section lines
  b.sections = {}
  local function Section(key, text)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetText(text)
    local line = b:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    local s = { fs = fs, line = line }
    b.sections[key] = s
    b.sections[#b.sections + 1] = s
    themed.sections[#themed.sections + 1] = s
    fs:Hide(); line:Hide()
  end
  Section("head", "")
  Section("areas", "Your areas")
  Section("brush", "Brushes")
  Section("behave", "How it behaves")
  Section("foot", "")
  -- Advanced header: the icon beside the title, and a close button
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(40, 40)
  b.icon:SetTexture(ICON)
  b.icon:Hide()
  b.close = CreateFrame("Button", nil, b, "UIPanelCloseButton")
  b.close:SetScript("OnClick", function() Safely("paint", StopBagPaint) end)
  b.close:Hide()
  b.clearAll = SmallButton(b, "Clear all", 76, function() AskClearAllAreas() end, function(t)
    t:AddLine("Delete all areas")
    t:AddLine("Every area and its painted slots go. Pins stay. Asks first.", 1, 1, 1, true)
  end, 20)
  b.clearAll:Hide()

  -- area chips: click picks it, right-click = everything about it
  b.chips = {}
  for i = 1, MAX_CHIPS do
    local chip = Chip(b)
    chip:SetScript("OnClick", function(self, mouse)
      if mouse == "RightButton" then
        Safely("area menu", function() AreaMenu(self, ZoneByID(self.zoneID)) end)
      else
        SetLayoutSelection(self.zoneID, nil)
      end
    end)
    chip:SetScript("OnEnter", function(self)
      local z = ZoneByID(self.zoneID)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(z and ZoneLabel(z) or "Area")
      if z then
        GameTooltip:AddLine(AreaWhat(z), 1, 1, 1)
        GameTooltip:AddLine(ZoneSize(z.id) .. " slots painted", 0.6, 0.6, 0.6)
      end
      GameTooltip:AddLine("Click: paint with it. Right-click: what goes here, rename, color, items, delete...", 0.6, 0.6, 0.6, true)
      GameTooltip:Show()
    end)
    chip:SetScript("OnLeave", GameTooltip_Hide)
    b.chips[i] = chip
  end
  b.newChip = Chip(b)
  b.newChip.swatch:SetColorTexture(1, 0.82, 0, 1)
  b.newChip.label:SetText("|cffffd100+ New area|r")
  b.newChip:SetScript("OnClick", function(self) Safely("new area", NewAreaMenu, self) end)
  b.newChip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("New area")
    GameTooltip:AddLine("Pick what goes in it: a profession's mats, cloth, herbs, potions, food, gear, gray junk, your own list, or keep it clear for loot.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b.newChip:SetScript("OnLeave", GameTooltip_Hide)
  b.noAreas = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.noAreas:SetPoint("TOP", 0, -90)
  b.noAreas:SetText("No areas yet: click + New area.")

  -- the picked area: name, what goes in it, its item list, A-Z, delete
  local row = CreateFrame("Frame", nil, b)
  row:SetSize(PANEL_W - 24, 22)
  Below(row, "TOPLEFT", "TOPLEFT", 12, -118)
  b.areaRow = row
  -- Advanced: this row is the "Picked area" box on the right
  b.areaBg = row:CreateTexture(nil, "BACKGROUND")
  b.areaBg:SetAllPoints()
  b.areaBg:Hide()
  b.areaTitle = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.areaTitle:SetPoint("TOPLEFT", 12, -10)
  b.areaTitle:SetPoint("RIGHT", -12, 0)
  b.areaTitle:SetJustifyH("LEFT")
  b.areaTitle:Hide()
  local name = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
  name:SetSize(116, 20)
  b.colorBtn = CreateFrame("Button", nil, row, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b.colorBtn:SetSize(20, 20)
  b.colorBtn:SetPoint("LEFT", 2, 0)
  if b.colorBtn.SetBackdrop then
    b.colorBtn:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    b.colorBtn:SetBackdropBorderColor(0.8, 0.8, 0.8, 1)
  end
  b.colorBtn.tex = b.colorBtn:CreateTexture(nil, "ARTWORK")
  b.colorBtn.tex:SetPoint("TOPLEFT", 2, -2)
  b.colorBtn.tex:SetPoint("BOTTOMRIGHT", -2, 2)
  b.colorBtn:SetScript("OnClick", function() Safely("area color", PickAreaColor) end)
  b.colorBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Area color")
    GameTooltip:AddLine("Pick any color for this area.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b.colorBtn:SetScript("OnLeave", GameTooltip_Hide)
  name:SetPoint("LEFT", b.colorBtn, "RIGHT", 10, 0)
  name:SetAutoFocus(false)
  name:SetMaxLetters(24)
  b.nameHint = name:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.nameHint:SetPoint("LEFT", 4, 0)
  b.nameHint:SetText("name (optional)")
  name:SetScript("OnTextChanged", function(self, user)
    b.nameHint:SetShown((self:GetText() or "") == "")
    if not user then return end
    local z = SelectedArea()
    if z then z.name = self:GetText(); LayoutChanged() end
  end)
  name:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  name:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  name:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Area name")
    GameTooltip:AddLine("Empty: it's named after what goes in it.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  name:SetScript("OnLeave", GameTooltip_Hide)
  b.nameBox = name
  b.what = SmallButton(row, "What goes here", 150, function(self) AreaWhatMenu(self) end, function(t)
    t:AddLine("What goes here")
    t:AddLine("A profession's mats (with Tradekeeper), crafting mats by type (cloth, herbs, metal...), potions, food, scrolls, quest items, gear, gray junk... \"Only its list\" = just the items on its list (or nothing: keeps it clear).", 1, 1, 1, true)
  end, 22)
  b.what:SetPoint("LEFT", name, "RIGHT", 8, 0)
  local arrow = b.what:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -8, -2)
  b.items = SmallButton(row, "Items (0)", 82, function() ToggleAreaItems() end, function(t)
    t:AddLine("Items on its list")
    t:AddLine("Any items you name go to this area first, before anything else. Works for things that aren't mats too.", 1, 1, 1, true)
  end, 22)
  b.items:SetPoint("LEFT", b.what, "RIGHT", 4, 0)
  b.az = SmallButton(row, "A-Z", 44, function() ToggleAreaAZ() end, function(t)
    t:AddLine("Sort A-Z")
    t:AddLine("Keep this area's items in name order (Tidy puts them in order).", 1, 1, 1, true)
  end, 22)
  b.az:SetPoint("LEFT", b.items, "RIGHT", 4, 0)
  b.del = SmallButton(row, "Delete area", 90, function() AskDeleteArea() end, function(t)
    t:AddLine("Delete this area")
    t:AddLine("Its slots go back to being free. Nothing moves.", 1, 1, 1, true)
  end, 22)
  b.del:SetPoint("LEFT", b.az, "RIGHT", 4, 0)

  -- brushes
  b.brushes = {}
  local bx0 = -((#BRUSH_GLYPHS) * 26 - 4) / 2
  for i, d in ipairs(BRUSH_GLYPHS) do
    local btn = IconButton(b, 22, nil, function() SetLayoutSelection(nil, d[1]) end, function(t)
      t:AddLine(d[2] .. " brush")
      t:AddLine(d[3], 1, 1, 1, true)
    end)
    btn.icon:SetColorTexture(0.06, 0.06, 0.08, 1)
    btn.glyph = {}
    local pictures = { pin = { "Interface\\COMMON\\Indicator-Yellow", 14 }, move = { "Interface\\CURSOR\\Point", 16 } }
    if pictures[d[4]] then
      local p = btn:CreateTexture(nil, "OVERLAY")
      p:SetTexture(pictures[d[4]][1])
      p:SetSize(pictures[d[4]][2], pictures[d[4]][2])
      p:SetPoint("CENTER")
      btn.glyph[1] = p
      btn.pin = true -- a picture, not drawn squares (dimmed when not picked)
    else
      for _, s in ipairs(d[4]) do
        local sq = btn:CreateTexture(nil, "OVERLAY")
        sq:SetColorTexture(1, 1, 1, 1)
        sq:SetSize(s[3], s[3])
        sq:SetPoint("CENTER", s[1], s[2])
        btn.glyph[#btn.glyph + 1] = sq
      end
    end
    btn.sel = btn:CreateTexture(nil, "OVERLAY", nil, -1)
    btn.sel:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    btn.sel:SetBlendMode("ADD")
    btn.sel:SetVertexColor(1, 0.82, 0)
    btn.sel:SetPoint("CENTER")
    btn.sel:SetSize(22 * 1.8, 22 * 1.8)
    btn.sel:Hide()
    Below(btn, "TOPLEFT", "TOP", bx0 + (i - 1) * 26, -150)
    btn.key = d[1]
    -- its name under it (Advanced)
    btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.label:SetPoint("TOP", btn, "BOTTOM", 0, -3)
    btn.label:SetText(d[2])
    btn.label:Hide()
    b.brushes[i] = btn
  end
  b.modePaint = SmallButton(b, "Paint", 70, function() SetLayoutMode("paint") end, function(t)
    t:AddLine("Paint mode")
    t:AddLine("Clicking slots paints them with the area you picked (or pins, with the Pin brush).", 1, 1, 1, true)
  end, 22)
  Below(b.modePaint, "TOPLEFT", "TOPLEFT", 16, -150)
  b.modeDelete = SmallButton(b, "Delete", 70, function() SetLayoutMode("delete") end, function(t)
    t:AddLine("Delete mode")
    t:AddLine("Clicking slots clears their paint (or unpins, with the Pin brush). Same brushes: slot, row, column, whole bag.", 1, 1, 1, true)
  end, 22)
  b.modeDelete:SetPoint("LEFT", b.modePaint, "RIGHT", 4, 0)
  b.desc = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.desc:SetWidth(PANEL_W - 40)
  Below(b.desc, "TOP", "TOP", 0, -180)

  -- how the layout behaves (this character's layout)
  local function Switch(label, get, set, tip)
    local t = ToggleRow(b, nil, label, tip, function() LayoutChanged() end)
    t.get, t.set = get, set
    return t
  end
  b.toggles = {
    Switch("Use this layout", function() return Layout().on end, function() local l = Layout(); l.on = not l.on end,
      "Things go where you painted, in the bank and in your bags. Off: the first free slot, like the game does."),
    Switch("Rearrange on sorts", function() return Layout().rearrange end, function() local l = Layout(); l.rearrange = not l.rearrange end,
      "Every sort also moves what's already in your bags and bank into its area or pin, and things that don't belong out of painted areas. Off: only things being moved follow the layout (Tidy still works)."),
    Switch("Full: use free slots", function() return Layout().full ~= "keep" end,
      function() local l = Layout(); l.full = (l.full == "keep") and "free" or "keep" end,
      "When an item's areas are full, put it in a free slot (one no area owns). Off: leave it where it is."),
  }
  for i, t in ipairs(b.toggles) do Below(t, "TOPLEFT", "TOPLEFT", 9 + (i - 1) * (COL_W + 4), -210); AddSwitch(t) end
  b.guildNote = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.guildNote:SetWidth(PANEL_W - 40)
  Below(b.guildNote, "TOP", "TOP", 0, -212)
  b.guildNote:Hide()
  b.target = SmallButton(b, "Guild bank", 90, function()
    userPicked = true
    SetPaintTarget(PaintingGuild() and "bags" or "guild")
    ResetAreaSelection()
    RefreshTarget()
    -- away from the guild bank its grid is the bag you paint on
    if PaintingGuild() and not GuildBankOpen() then
      local lw = LayoutWindow and LayoutWindow()
      if not (lw and lw:IsShown()) then ToggleLayout() end
    end
  end, function(t)
    t:AddLine("Your bags or the guild bank")
    t:AddLine("GM and officers can paint the guild bank too, even away from it (in the grid, as you last saw it). Its layout is shared with the other officers who have Bag Painter. Tidy works on the open tab at the guild bank.", 1, 1, 1, true)
  end, 22)
  b.target:SetPoint("TOPLEFT", 8, -8)
  b.target:Hide()

  -- bottom row
  b.grid = SmallButton(b, "Grid", 60, function() ToggleLayout(); RefreshBanner() end, function(t)
    t:AddLine("Use the grid")
    t:AddLine("Our own bag window to paint on: any of your bags or the bank's, even when they're closed.", 1, 1, 1, true)
  end, 22)
  b.grid:SetPoint("BOTTOMLEFT", 12, 10)
  b.tidy = SmallButton(b, "Tidy", 60, function() TidyNow() end, function(t)
    t:AddLine("Tidy now")
    if PaintingGuild() then
      t:AddLine("Moves things in the open guild bank tab to where the guild's layout says, one at a time. Needs withdraw rights on that tab.", 1, 1, 1, true)
    else
      t:AddLine("Moves things to where you painted: inside your bags anywhere, inside the bank when it's open. Nothing goes between the two.", 1, 1, 1, true)
    end
  end, 22)
  b.tidy:SetPoint("LEFT", b.grid, "RIGHT", 6, 0)
  b.vendor = SmallButton(b, "Vendor", 64, function() ToggleMarks() end, function(t)
    t:AddLine("Vendor list")
    t:AddLine("What's in your To vendor and To destroy areas. Sells at a vendor when you click.", 1, 1, 1, true)
  end, 22)
  b.vendor:SetPoint("LEFT", b.tidy, "RIGHT", 4, 0)
  b.copy = SmallButton(b, "Copy from", 80, function(self) CopyLayoutMenu(self) end, function(t)
    t:AddLine("Copy from another character")
    t:AddLine("Replaces this character's areas and pins with theirs. Each character keeps its own layout.", 1, 1, 1, true)
  end, 22)
  b.copy:SetPoint("LEFT", b.vendor, "RIGHT", 4, 0)
  b.options = SmallButton(b, "Options", 66, function() OpenOptions() end, function(t)
    t:AddLine("Options")
    t:AddLine("Bag Painter's settings (/bp options).", 1, 1, 1, true)
  end, 22)
  b.options:SetPoint("LEFT", b.copy, "RIGHT", 4, 0)
  b.layoutsBtn = SmallButton(b, "Layouts", 80, function() ToggleLayouts() end, function(t)
    t:AddLine("Layouts")
    t:AddLine("Ready-made layouts and the ones other players share, each shown on your own bags first. Thumbs up the good ones, share yours.", 1, 1, 1, true)
  end, 22)
  b.layoutsBtn:SetPoint("LEFT", b.options, "RIGHT", 4, 0)
  b.done = SmallButton(b, "Done", 70, function() StopBagPaint() end, nil, 22)
  -- Learn my bags: paint them the way they're sorted now, or a ready-made layout
  b.learn = SmallButton(b, "Learn my bags", 104, function(self) LearnMenu(self) end, function(t)
    t:AddLine("Learn my bags")
    t:AddLine("Already sorted? Paint your bags (and bank) the way they are now. Nothing moves. Or pick a ready-made layout.", 1, 1, 1, true)
  end, 22)
  b.done:SetPoint("BOTTOMRIGHT", -12, 10)
  -- ? = a short tour of this panel
  b.help2 = SmallButton(b, "?", 24, function() StartPaintTour() end, function(t)
    t:AddLine("How this works")
    t:AddLine("A short tour of this panel.", 1, 1, 1, true)
  end, 22)
  b.help2:SetPoint("TOPRIGHT", -8, -8)
  b.modeBtn = SmallButton(b, "Simple", 84, function()
    Settings().paintAdvanced = not Settings().paintAdvanced
    RefreshBanner()
  end, function(t)
    t:AddLine("Simple or Advanced")
    t:AddLine("Simple: your areas, Learn my bags, Tidy. Advanced: every brush, area names and lists, A-Z, the layout switches, the grid, Vendor, Copy from, Options. Same as the setting in Options.", 1, 1, 1, true)
  end, 22)
  b.modeBtn:SetPoint("RIGHT", b.help2, "LEFT", -4, 0)
  b.bottomRow = { b.grid, b.tidy, b.vendor, b.copy, b.options, b.layoutsBtn, b.learn, b.done }
  b:EnableKeyboard(true)
  if b.SetPropagateKeyboardInput then b:SetPropagateKeyboardInput(true) end
  b:SetScript("OnKeyDown", function(self, key)
    if key == "ESCAPE" then
      if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
      StopBagPaint()
      C_Timer.After(0, function() if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end end)
    end
  end)
  b:Hide()
  banner = b
  if ApplyTheme then Safely("theme", ApplyTheme) end
  return b
end

---Learn my bags / ready-made layouts / undo
function LearnMenu(owner)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return LearnLayout({ how = "type" }) end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("Your bags, the way they are now")
    root:CreateButton("Keep them how they are", function() Safely("learn", LearnLayout, { how = "type" }) end)
    root:CreateButton("Every item stays in its exact slot", function() Safely("learn", LearnLayout, { how = "exact" }) end)
    local again = root:CreateButton("Start over from how they are")
    again:CreateButton("Clear my bags' paint, then learn them", function()
      Safely("learn", LearnLayout, { how = "type", replace = true, where = "bags" })
    end)
    root:CreateDivider()
    root:CreateButton("|cffffd100Ready-made and shared layouts...|r", function() Safely("layouts", ShowLayouts, "ready") end)
    root:CreateButton("Share how I paint my bags...", function() Safely("layouts", ShowLayouts, "mine") end)
    if CanUndoLearn() then
      root:CreateDivider()
      root:CreateButton("Undo (put my layout back)", function() Safely("learn", UndoLearn) end)
    end
  end)
end

function BannerText()
  -- the panel's title: just the name (what you're painting is on the line under the brushes)
  return PaintingGuild() and "Bag Painter: guild bank" or "Bag Painter"
end

-- withGrid: opened together with the grid, so the panel stays up even when the bags
-- themselves can't be painted (the grid is the bag then)
function StartBagPaint(withGrid)
  if InCombatLockdown() then return Print("After combat.") end
  local guild = AtGuildBank()
  userPicked = false
  SetPaintTarget(guild and "guild" or "bags")
  -- other areas when it switches between your bags and the guild bank (keep your pick otherwise)
  if (lastTarget or false) ~= PaintingGuild() then ResetAreaSelection() end
  lastTarget = PaintingGuild()
  local onBags = guild or BagPaintWorks()
  if not onBags and not withGrid then
    return Print(BagPaintNote())
  end
  painting = true
  if onBags and not guild and OpenAllBags then pcall(OpenAllBags) end
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
  local b = Banner()
  b:Show()
  RefreshBanner()
  if not onBags then return end
  -- bag windows can take a moment to draw: scan now and again shortly
  C_Timer.After(0.2, function()
    if not painting then return end
    local n = Rescan()
    C_Timer.After(0.8, function()
      if not painting then return end
      n = Rescan()
      local lw = LayoutWindow and LayoutWindow()
      if n == 0 and lw and lw:IsShown() then return end -- painting in the grid: the panel stays
      if PaintingGuild() then return end -- a guild bank tab you can't see yet: the panel stays
      if n == 0 then
        local name = BagAddonName()
        if name then
          db.bagPaintBroken = db.bagPaintBroken or {}
          db.bagPaintBroken[name] = true
          Print(("Painting on your bags doesn't work with %s: I can't tell which bag slot its buttons are. Use the grid in /bp layout instead."):format(name))
        else
          Print("Open your bags first, then click Paint on my bags again.")
        end
        StopBagPaint()
      end
    end)
  end)
  -- follow the bag windows: overlays track their buttons, a fresh look every second
  if ticker then ticker:Cancel() end
  ticker = C_Timer.NewTicker(0.25, function()
    Safely("bag paint", function()
      if not painting then return end
      local stale = false
      for _, o in ipairs(overlays) do
        if o:IsShown() and not (o.button and o.button:IsVisible()) then o:Hide(); stale = true end
      end
      -- the guild bank opened or closed while painting: follow it (until you pick with the button)
      if not userPicked then
        local want = AtGuildBank() and "guild" or "bags"
        if want ~= PaintTarget() then SetPaintTarget(want) end
      end
      if PaintingGuild() ~= lastTarget then
        if not CanPaintGuild() then SetPaintTarget("bags") end
        ResetAreaSelection()
        return RefreshTarget()
      end
      if stale or GetTime() - lastScan > 1 then Rescan() end
      if banner then banner.text:SetText(BannerText()) end
    end)
  end)
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
end

function StopBagPaint()
  painting = false
  held = nil
  if ticker then ticker:Cancel(); ticker = nil end
  for _, o in ipairs(overlays) do o:Hide(); o.button = nil end
  if banner then banner:Hide() end
  -- the grid and the item list belong to the panel
  local lw = LayoutWindow and LayoutWindow()
  if lw and lw:IsShown() then lw:Hide() end
  local items = AreaItemsWindow and AreaItemsWindow()
  if items and items:IsShown() then items:Hide() end
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
end

function ToggleBagPaint()
  if not BagPainting() and not NeedModule("Layout") then return end
  if painting then StopBagPaint() else StartBagPaint() end
end

-- combat: stop (we sit on top of bag buttons)
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function() if painting then StopBagPaint() end end)

-- Move brush: whatever lands in a slot while it's picked gets pinned there
local moveSnap = {}
local function SnapMove()
  for _, o in ipairs(overlays) do
    if o.button and o.place then moveSnap[SlotKey(o.place, o.slot)] = GetItemIDAt(o.bag, o.slot) or false end
  end
end
local moveEvents = CreateFrame("Frame")
moveEvents:RegisterEvent("BAG_UPDATE_DELAYED")
moveEvents:SetScript("OnEvent", function()
  Safely("bag paint move", function()
    if not painting then return end
    local _, b = LayoutSelection()
    if b ~= "move" then SnapMove(); return end
    local pinned = false
    for _, o in ipairs(overlays) do
      if o.button and o.place then
        local key = SlotKey(o.place, o.slot)
        local id = GetItemIDAt(o.bag, o.slot)
        if id and moveSnap[key] ~= nil and moveSnap[key] ~= id then PinItem(id, o.place, o.slot); pinned = true end
      end
    end
    SnapMove()
    if pinned then ns.RefreshBagPaint() end
  end)
end)
function BagPaintSnapMove() SnapMove() end

ns.stamps = ns.stamps or {}
ns.stamps["UI/BagPaint.lua"] = VERSION
