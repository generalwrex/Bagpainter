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
  -- the game's template and most addons built on it (BetterBags, Bagnon, Baganator, Combuctor)
  if type(b.GetBagID) == "function" then
    local ok, v = pcall(b.GetBagID, b)
    bag = ok and Num(v) or nil
  end
  -- fields other addons use (ElvUI bagID/slotID, AdiBags bag/slot)
  bag = bag or Num(rawget(b, "bagID")) or Num(rawget(b, "bagId")) or Num(rawget(b, "bag"))
  slot = Num(rawget(b, "slotID")) or Num(rawget(b, "slotId")) or Num(rawget(b, "slot"))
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

function BagPainting() return painting end
-- the overlay sitting on a bag button (tools and tests)
function BagPaintOverlayFor(button) return byButton[button] end

local heldFrom -- the overlay a right-button press started on (menu on release, clear on drag)

-- Right-click menu for a slot while painting
function SlotMenu(o)
  if not (o and o.place) then return end
  local key = SlotKey(o.place, o.slot)
  local l = Layout()
  local z = l.slots[key] and ZoneByID(l.slots[key])
  local id = GetItemIDAt(o.bag, o.slot)
  local pinned = PinnedAt(key)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end -- right-click never changes a slot by itself
  MenuUtil.CreateContextMenu(o, function(_, root)
    root:CreateTitle(PlaceName(o.place) .. ", slot " .. o.slot)
    if #l.zones > 0 then
      local paint = root:CreateButton("Paint as")
      for _, zone in ipairs(l.zones) do
        paint:CreateRadio(ZoneLabel(zone), function() return z and z.id == zone.id end, function()
          Safely("bag paint", function()
            l.slots[key] = zone.id
            if ns.RefreshLayout then ns.RefreshLayout() end
            ns.RefreshBagPaint()
          end)
        end)
      end
    end
    if z then
      root:CreateCheckbox("Sort " .. ZoneLabel(z) .. " A-Z", function() return z.sortAZ and true or false end, function()
        Safely("bag paint", function() z.sortAZ = (not z.sortAZ) or nil; if ns.RefreshLayout then ns.RefreshLayout() end end)
      end)
      root:CreateButton("Clear this slot", function() Safely("bag paint", LayoutApplyOnBag, o.place, o.slot, "erase"); ns.RefreshBagPaint() end)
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
        end)
      end)
    end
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
    local z = Layout().slots[key] and ZoneByID(Layout().slots[key])
    local pinned = PinnedAt(key)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(PlaceName(self.place) .. ", slot " .. self.slot)
    GameTooltip:AddLine(z and ("Area: " .. ZoneLabel(z)) or "Free slot", 1, 1, 1)
    if pinned then GameTooltip:AddLine("Pinned: " .. ItemName(pinned), 1, 0.82, 0) end
    local id = GetItemIDAt(self.bag, self.slot)
    if id then GameTooltip:AddLine("Now: " .. ItemName(id), 0.6, 0.6, 0.6) end
    GameTooltip:AddLine("Left: use the brush (drag for more)   Right: options   Esc: stop", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end
  -- Left: the brush (Eraser clears; drag for more). Right: a menu of options for the slot.
  o:SetScript("OnMouseDown", function(self, mouse)
    Safely("bag paint", function()
      if mouse == "RightButton" then return end
      held = (LayoutMode() == "delete") and "erase" or "paint"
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
  local l = Layout()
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
local function Scan()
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
function BagPaintInfo()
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
-- The painting panel: middle of the screen while you paint on your bags. Says how it works and
-- holds the controls: which area, which brush, Use the grid, Done.
local PANEL_W = 560
local BRUSH_GLYPHS = {
  { "slot", "Slot", "One slot at a time. Hold the button and drag to paint a lot.", { { 0, 0, 8 } } },
  { "row", "Row", "A whole row.", { { -6, 0, 5 }, { 0, 0, 5 }, { 6, 0, 5 } } },
  { "column", "Column", "A whole column.", { { 0, 6, 5 }, { 0, 0, 5 }, { 0, -6, 5 } } },
  { "bag", "Bag", "The whole bag in one click.", { { -5, 5, 4 }, { 0, 5, 4 }, { 5, 5, 4 }, { -5, 0, 4 }, { 0, 0, 4 },
    { 5, 0, 4 }, { -5, -5, 4 }, { 0, -5, 4 }, { 5, -5, 4 } } },
  { "pin", "Pin", "Click a slot to pin the item that's in it there (click again to unpin).", "pin" },
  { "move", "Move", "Move items around like normal: wherever you drop one, it's pinned there and stays.", "move" },
}
local MAX_CHIPS, CHIPS_PER_ROW = 10, 5

function RefreshBanner()
  local b = banner
  if not (b and b:IsShown()) then return end
  local sel, brush = LayoutSelection()
  local zones = Layout().zones
  b.text:SetText(BannerText())
  -- area chips (centered row)
  local shown = math.min(#zones, MAX_CHIPS)
  local chipW = 104
  for i, chip in ipairs(b.chips) do
    local z = zones[i]
    chip:SetShown(i <= shown)
    if z and i <= shown then
      chip.zoneID = z.id
      chip.swatch:SetColorTexture(ZoneColor(z))
      chip.label:SetText(ZoneLabel(z))
      -- rows of five, each row centered
      local row = math.floor((i - 1) / CHIPS_PER_ROW)
      local inRow = math.min(CHIPS_PER_ROW, shown - row * CHIPS_PER_ROW)
      local x0 = -(inRow * (chipW + 4) - 4) / 2
      chip:ClearAllPoints()
      chip:SetPoint("TOPLEFT", b, "TOP", x0 + ((i - 1) % CHIPS_PER_ROW) * (chipW + 4), -62 - row * 26)
      if chip.SetBackdropBorderColor then
        if z.id == sel then chip:SetBackdropBorderColor(1, 0.82, 0, 1) else chip:SetBackdropBorderColor(0.35, 0.35, 0.4, 1) end
      end
    end
  end
  b.noAreas:SetShown(#zones == 0)
  -- what the picked brush does, in plain words
  for _, d in ipairs(BRUSH_GLYPHS) do
    if d[1] == brush then
      local z = sel and ZoneByID(sel)
      local del = LayoutMode() == "delete"
      local painting = brush ~= "pin" and brush ~= "move"
      local what = del and ((brush == "pin") and "Delete: click a pinned slot to unpin it." or "Delete: click or drag to clear slots.")
        or (d[2] .. ": " .. d[3] .. ((painting and z) and ("  (" .. ZoneLabel(z) .. ")") or ""))
      b.desc:SetText(what .. "  Right-click a slot for options.")
    end
  end
  -- Paint / Delete mode buttons
  local del = LayoutMode() == "delete"
  if del then b.modeDelete:LockHighlight(); b.modePaint:UnlockHighlight() else b.modePaint:LockHighlight(); b.modeDelete:UnlockHighlight() end
  b.modePaint:SetText((del and "" or "|cffffd100> ") .. "Paint" .. (del and "" or "|r"))
  b.modeDelete:SetText((del and "|cffff6060> " or "") .. "Delete" .. (del and "|r" or ""))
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
end

local function Banner()
  if banner then return banner end
  local b = CreateFrame("Frame", "BagpainterBagPaintBanner", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetSize(PANEL_W, 232)
  b:SetPoint("CENTER", 0, 180)
  b:SetFrameStrata("FULLSCREEN_DIALOG")
  b:EnableMouse(true)
  b:SetMovable(true)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", b.StartMoving)
  b:SetScript("OnDragStop", b.StopMovingOrSizing)
  b:SetClampedToScreen(true)
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    b:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
    b:SetBackdropBorderColor(1, 0.82, 0, 1)
  end
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.text:SetPoint("TOP", 0, -12)
  b.help = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.help:SetPoint("TOP", b.text, "BOTTOM", 0, -6)
  b.help:SetWidth(PANEL_W - 30)
  b.help:SetText("Left-click or drag over your bag slots to paint. Right-click clears.\nEsc or Done when you're finished.")
  -- area chips
  b.chips = {}
  for i = 1, MAX_CHIPS do
    local chip = CreateFrame("Button", nil, b, BackdropTemplateMixin and "BackdropTemplate" or nil)
    chip:SetSize(104, 22)
    if chip.SetBackdrop then
      chip:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
      chip:SetBackdropColor(0.1, 0.1, 0.12, 1)
    end
    chip.swatch = chip:CreateTexture(nil, "OVERLAY")
    chip.swatch:SetSize(10, 10)
    chip.swatch:SetPoint("LEFT", 6, 0)
    chip.label = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    chip.label:SetPoint("LEFT", chip.swatch, "RIGHT", 5, 0)
    chip.label:SetPoint("RIGHT", -4, 0)
    chip.label:SetJustifyH("LEFT")
    chip.label:SetWordWrap(false)
    chip:SetScript("OnClick", function(self) SetLayoutSelection(self.zoneID, nil) end)
    chip:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Paint with this area")
      GameTooltip:Show()
    end)
    chip:SetScript("OnLeave", GameTooltip_Hide)
    b.chips[i] = chip
  end
  b.noAreas = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.noAreas:SetPoint("TOP", 0, -66)
  b.noAreas:SetText("No areas yet: make one in the Layout window (New area).")
  -- brushes
  b.brushes = {}
  local prev
  local bx0 = -((#BRUSH_GLYPHS) * 26 - 4) / 2
  for i, d in ipairs(BRUSH_GLYPHS) do
    local btn = IconButton(b, 22, nil, function() SetLayoutSelection(nil, d[1]) end, function(t)
      t:AddLine(d[2] .. " brush")
      t:AddLine(d[3], 1, 1, 1, true)
    end)
    btn.icon:SetColorTexture(0.06, 0.06, 0.08, 1)
    btn.glyph = {}
    local pictures = { pin = { "Interface\\COMMON\\Indicator-Yellow", 14 }, move = { "Interface\\CURSOR\\Point", 16 },
      erase = { "Interface\\Buttons\\UI-GroupLoot-Pass-Up", 16 } }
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
    btn:SetPoint("TOPLEFT", b, "TOP", bx0 + (i - 1) * 26, -124)
    btn.key = d[1]
    b.brushes[i] = btn
    prev = btn
  end
  b.modePaint = SmallButton(b, "Paint", 70, function() SetLayoutMode("paint") end, function(t)
    t:AddLine("Paint mode")
    t:AddLine("Clicking slots paints them with the area you picked (or pins, with the Pin brush).", 1, 1, 1, true)
  end, 22)
  b.modePaint:SetPoint("TOPLEFT", 16, -124)
  b.modeDelete = SmallButton(b, "Delete", 70, function() SetLayoutMode("delete") end, function(t)
    t:AddLine("Delete mode")
    t:AddLine("Clicking slots clears their paint (or unpins, with the Pin brush). Same brushes: slot, row, column, whole bag.", 1, 1, 1, true)
  end, 22)
  b.modeDelete:SetPoint("LEFT", b.modePaint, "RIGHT", 4, 0)
  b.desc = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.desc:SetPoint("TOP", 0, -154)
  b.desc:SetWidth(PANEL_W - 40)
  -- Use the grid / Done
  b.grid = SmallButton(b, "Use the grid", 110, function()
    StopBagPaint()
    if ToggleLayout and not (LayoutWindow and LayoutWindow() and LayoutWindow():IsShown()) then ToggleLayout() end
  end, function(t)
    t:AddLine("Use the grid")
    t:AddLine("Stop painting on your bags and paint in the Layout window's grid instead.", 1, 1, 1, true)
  end, 22)
  b.grid:SetPoint("BOTTOMLEFT", 12, 10)
  b.done = SmallButton(b, "Done", 90, function() StopBagPaint() end, nil, 22)
  -- ? = a short tour of this panel
  b.help2 = SmallButton(b, "?", 24, function() StartPaintTour() end, function(t)
    t:AddLine("How this works")
    t:AddLine("A short tour of this panel.", 1, 1, 1, true)
  end, 22)
  b.help2:SetPoint("TOPRIGHT", -8, -8)
  b.done:SetPoint("BOTTOMRIGHT", -12, 10)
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
  return b
end

function BannerText()
  local sel, brush = LayoutSelection()
  local z = sel and ZoneByID(sel)
  local what = (brush == "pin") and "pinning items" or (z and ("painting " .. ZoneLabel(z)) or "pick an area in Layout first")
  return "Bag Painter: " .. what .. " on your bags"
end

function StartBagPaint()
  if InCombatLockdown() then return Print("After combat.") end
  if not BagPaintWorks() then
    return Print(BagPaintNote())
  end
  painting = true
  if OpenAllBags then pcall(OpenAllBags) end
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
  local b = Banner()
  b:Show()
  RefreshBanner()
  -- bag windows can take a moment to draw: scan now and again shortly
  C_Timer.After(0.2, function()
    if not painting then return end
    local n = Rescan()
    C_Timer.After(0.8, function()
      if not painting then return end
      n = Rescan()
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
