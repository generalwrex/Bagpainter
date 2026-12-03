-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Layout.lua
-- Areas (make, name, what goes in them, their item lists) for the painting panel and the
-- right-click menus, and the grid: our own bag window to paint on when the real bags are closed.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

-- a bag window: the bag bar on top, the slots, then Columns / Clear bag
local GRID_X, GRID_Y, GRID_W, GRID_H = 20, -116, 392, 222
local W, H = GRID_W + 40, 404
local CELL_MAX = 37 -- a real bag slot
local PLACE_ICON = 22

-- The picture for a bag in the bag bar: the bag item itself when we can see it, like the game's bag bar
local BACKPACK_ICON = "Interface\\Buttons\\Button-Backpack-Up"
local BANK_ICON = "Interface\\Icons\\INV_Box_01"
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local function PlaceIcon(place)
  if IsGuildPlace(place) then return GuildTabIcon(GuildTabOf(place)) end
  if place == 1 then return BANK_ICON end
  local bag = BagOfPlace(place)
  if bag == 0 then return BACKPACK_ICON end
  local tex
  if bag and C_Container and C_Container.ContainerIDToInventoryID and GetInventoryItemTexture then
    local ok, inv = pcall(C_Container.ContainerIDToInventoryID, bag)
    if ok and inv then
      local ok2, t = pcall(GetInventoryItemTexture, "player", inv)
      if ok2 then tex = t end
    end
  end
  return tex or BAG_ICON
end

local layoutWindow
local selectedTab, selectedZone, brush = "b0", nil, "slot"
local dragging -- "paint" | "erase" while a mouse button is held over the grid

local function ItemIcon(id)
  return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id))
    or (GetItemIcon and GetItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Your bags (the ones you have on) and the bank bags (sizes seen at the bank; the first two until then)
local function Places()
  -- painting the guild bank: its tabs are the bag bar, nothing else
  if PaintingGuild() then
    local tabs = {}
    for t = 1, GuildTabCount() do tabs[#tabs + 1] = "g" .. t end
    return tabs, {}
  end
  local bags, bank, sizes = {}, {}, db.bankSizes or {}
  for _, bag in ipairs(BagIDs()) do
    if (GetNumSlots(bag) or 0) > 0 then bags[#bags + 1] = "b" .. bag end
  end
  if next(sizes) then
    for i = 1, 12 do if (sizes[i] or 0) > 0 then bank[#bank + 1] = i end end
  else
    bank = { 1, 2 }
  end
  return bags, bank
end

local function TabSize(place)
  if IsGuildPlace(place) then return GUILD_SLOTS end
  if not IsBankPlace(place) then return GetNumSlots(BagOfPlace(place)) or 0 end
  local snap = cdb.bankSlots and cdb.bankSlots[place]
  return (db.bankSizes and db.bankSizes[place]) or (snap and snap.n) or (place == 1 and 48 or 8)
end

-- What's in a slot: your bags always live, the bank live when open (else as last seen)
local function SnapItem(place, slot)
  if IsGuildPlace(place) then return GuildItemID(GuildTabOf(place), slot) end
  if not IsBankPlace(place) or bankOpen then
    local bag = BagOfPlace(place)
    if bag then return GetItemIDAt(bag, slot) end
  end
  local snap = cdb.bankSlots and cdb.bankSlots[place]
  return snap and snap[slot]
end

------------------------------------------------------------------------
-- Painting
------------------------------------------------------------------------
-- Every slot the brush covers when it touches this one
local function BrushSlots(tab, slot)
  local n, cols = TabSize(tab), LayoutColumns(tab)
  local out = {}
  -- a guild bank tab fills top to bottom: 7 columns of 14
  if IsGuildPlace(tab) and (brush == "row" or brush == "column") then
    local per = GUILD_PER_COLUMN
    if brush == "column" then
      local first = math.floor((slot - 1) / per) * per + 1
      for s = first, math.min(n, first + per - 1) do out[#out + 1] = s end
    else
      for s = ((slot - 1) % per) + 1, n, per do out[#out + 1] = s end
    end
    return out
  end
  if brush == "bag" then
    for s = 1, n do out[#out + 1] = s end
  elseif brush == "row" then
    local first = math.floor((slot - 1) / cols) * cols + 1
    for s = first, math.min(n, first + cols - 1) do out[#out + 1] = s end
  elseif brush == "column" then
    for s = ((slot - 1) % cols) + 1, n, cols do out[#out + 1] = s end
  else
    out[1] = slot
  end
  return out
end

local Apply

-- Double-click a slot (on your bags or in the grid) clears it: true when this press is the
-- second one on the same slot within 0.35 s
local lastPress = { at = 0 }
function IsDoubleClick(place, slot)
  local now = GetTime()
  local key = tostring(place) .. ":" .. tostring(slot)
  local double = lastPress.key == key and (now - lastPress.at) <= 0.35
  -- a third quick click starts over instead of counting as another double
  if double then lastPress.key, lastPress.at = nil, 0 else lastPress.key, lastPress.at = key, now end
  return double
end

-- For painting right on your bag windows (UI/BagPaint.lua): the area and brush picked here.
-- Row and Column mean nothing on someone else's bag window, so there they paint one slot.
-- Nothing picked yet (the grid window never opened) or the picked area is gone: use the first area,
-- same as the grid window does, so the panel's first chip really is the one you paint with.
function LayoutSelection()
  if selectedZone and not ZoneByID(selectedZone) then selectedZone = nil end
  if not selectedZone then
    local z = EditLayout().zones[1]
    if z then selectedZone = z.id end
  end
  return selectedZone, brush
end
-- Paint or Delete: what clicking a slot does on your bags (the brush is the shape)
local paintMode = "paint"
function LayoutMode() return paintMode end
function SetLayoutMode(m)
  paintMode = m == "delete" and "delete" or "paint"
  if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
end
-- the painting panel on screen picks the area / brush too (nil leaves that one as it is)
function SetLayoutSelection(zoneID, newBrush)
  if zoneID ~= nil then selectedZone = zoneID end
  if newBrush then
    brush = newBrush
    if brush == "move" and BagPaintSnapMove then BagPaintSnapMove() end
  end
  if layoutWindow and layoutWindow:IsShown() then RefreshLayout() end
  if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
end
function LayoutApplyOnBag(place, slot, how)
  local was = brush
  if brush == "row" or brush == "column" then brush = "slot" end
  Apply(place, slot, how)
  brush = was
end

function Apply(tab, slot, how)
  if IsGuildPlace(tab) and not CanEditGuild() then
    return Print("The guild bank layout is locked by the GM.")
  end
  -- Move is for your real bags (in the grid it paints a slot); Eraser clears slot by slot
  if brush == "move" or brush == "erase" then
    local was = brush
    brush = "slot"
    Apply(tab, slot, was == "erase" and "erase" or how)
    brush = was
    return
  end
  if brush == "pin" then
    local key = SlotKey(tab, slot)
    if how == "erase" then
      UnpinSlot(key)
    else
      local cursorType, cursorID = GetCursorInfo()
      local id = (cursorType == "item" and cursorID) or SnapItem(tab, slot)
      if cursorType == "item" then ClearCursor() end
      if not id then
        Print("Pin: drop an item on the slot, or click a slot that has the item in it.")
      elseif PinnedAt(key) == id then
        UnpinSlot(key)
      else
        PinItem(id, tab, slot)
      end
    end
  else
    if how == "paint" and not selectedZone then
      Print("Make an area first (New area), then paint with it.")
      return
    end
    for _, s in ipairs(BrushSlots(tab, slot)) do PaintSlot(tab, s, how == "paint" and selectedZone or nil) end
  end
  LayoutChanged() -- the grid when it's open, else the paint on your bags, right away
end

------------------------------------------------------------------------
-- Areas: everything you do to an area, shared by the painting panel and the right-click menus
------------------------------------------------------------------------
local itemsPopup
local lastAreaSig

-- BetterBags categories follow the areas: redo them only when an area itself changed
local function CheckAreaSig()
  local sig = {}
  for _, z in ipairs(Layout().zones) do
    local n, x = 0, 0
    for _ in pairs(z.items or {}) do n = n + 1 end
    for _ in pairs(z.exclude or {}) do x = x + 1 end
    sig[#sig + 1] = table.concat({ z.id, ZoneLabel(z), tostring(z.line), tostring(z.kind), n, x }, ":")
  end
  sig = table.concat(sig, "|")
  if sig ~= lastAreaSig then
    lastAreaSig = sig
    if RefreshBagCategories then RefreshBagCategories() end
  end
end

---Something about the areas changed: redraw the grid, the panel, the overlays and the item list.
function LayoutChanged()
  Safely("areas", CheckAreaSig)
  if layoutWindow and layoutWindow:IsShown() then RefreshLayout()
  elseif ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
  if itemsPopup and itemsPopup:IsShown() then itemsPopup:Refresh() end
end

---Switching between your bags and the guild bank: their areas are different
function ResetAreaSelection()
  selectedZone = nil
  selectedTab = PaintingGuild() and ("g" .. (CurrentGuildTab() or 1)) or "b0"
  if itemsPopup then itemsPopup:Hide() end
end

function SelectedArea()
  local id = LayoutSelection()
  return id and ZoneByID(id)
end

function SelectArea(id)
  selectedZone = id
  if brush == "pin" or brush == "move" then brush = "slot" end
  LayoutChanged()
end

local function ItemCount(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end
function AreaItemCount(z) return ItemCount(z and z.items) end

---What an area holds, in a few words ("Tailoring mats", "Potions and elixirs", "Only its list").
function AreaWhat(z)
  if not z then return "" end
  local main
  if z.line then main = ProfName(z.line) .. " mats"
  elseif z.kind and AreaKind(z.kind) then main = AreaKind(z.kind)[2] end
  local also = AlsoList(z)
  if #also > 0 then
    if not main then main = GroupName(table.remove(also, 1)) end
    if #also == 0 then return main end
    if #also == 1 then return main .. " + " .. GroupName(also[1]) end
    return main .. " + " .. #also .. " more"
  end
  return main or (ItemCount(z.items) > 0 and "Only its list" or "Keep clear")
end

-- your professions (from Tradekeeper), in its order, plus anything an area already uses
local function ProfLines(z)
  local mine, out, seen = MyProfessions(), {}, {}
  for _, line in ipairs(PROF_ORDER) do
    if mine[line] or (z and z.line == line) then out[#out + 1] = line; seen[line] = true end
  end
  for line in pairs(mine) do if not seen[line] then out[#out + 1] = line end end
  return out
end

-- "What goes here": every choice, as radios on a menu (or a submenu)
local function FillWhatMenu(root, z)
  local profs = ProfLines(z)
  if #profs > 0 then
    root:CreateTitle("Your professions' mats")
    for _, line in ipairs(profs) do
      root:CreateRadio(ProfName(line) .. " mats", function() return z.line == line end, function()
        Safely("area what", function() z.line = line; z.kind = nil; LayoutChanged() end)
      end)
    end
    root:CreateDivider()
  end
  root:CreateTitle("Crafting mats by type")
  for _, k in ipairs(AreaKindsAvailable()) do
    if k.trade then
      root:CreateRadio(k[2], function() return z.kind == k[1] end, function()
        Safely("area what", function() z.kind = k[1]; z.line = nil; LayoutChanged() end)
      end)
    end
  end
  root:CreateDivider()
  root:CreateTitle("Other things")
  for _, k in ipairs(AreaKindsAvailable()) do
    if not k.trade then
      root:CreateRadio(k[2], function() return z.kind == k[1] end, function()
        Safely("area what", function() z.kind = k[1]; z.line = nil; LayoutChanged() end)
      end)
    end
  end
  root:CreateDivider()
  root:CreateRadio("Only its list (or keep clear)", function() return not z.line and not z.kind end, function()
    Safely("area what", function() z.line = nil; z.kind = nil; z.also = nil; LayoutChanged() end)
  end)
  -- one area for several things: tick more kinds or professions
  root:CreateDivider()
  local more = root:CreateButton("Also holds (combine)" .. (#AlsoList(z) > 0 and (" (" .. #AlsoList(z) .. ")") or ""))
  more:CreateTitle("This area also takes")
  local function Toggle(group)
    return function()
      Safely("area what", function()
        z.also = z.also or {}
        z.also[group] = (not z.also[group]) or nil
        if not next(z.also) then z.also = nil end
        LayoutChanged()
      end)
      return MenuResponse and MenuResponse.Refresh
    end
  end
  for _, line in ipairs(profs) do
    if z.line ~= line then
      local g = "prof:" .. line
      more:CreateCheckbox(ProfName(line) .. " mats", function() return z.also and z.also[g] and true or false end, Toggle(g))
    end
  end
  for _, k in ipairs(AreaKindsAvailable()) do
    if z.kind ~= k[1] then
      local g = "kind:" .. k[1]
      more:CreateCheckbox(k[2], function() return z.also and z.also[g] and true or false end, Toggle(g))
    end
  end
end

---Combine another area into this one (its slots and what it holds)
local function FillCombineMenu(root, z)
  local others = {}
  for _, o in ipairs(EditLayout().zones) do if o.id ~= z.id then others[#others + 1] = o end end
  if #others == 0 then return end
  local m = root:CreateButton("Combine with")
  m:CreateTitle("Merge into " .. ZoneLabel(z))
  for _, o in ipairs(others) do
    m:CreateButton(ZoneLabel(o) .. " |cff999999(" .. ZoneSize(o.id) .. " slots)|r", function()
      Safely("combine", function()
        CombineAreas(z, o)
        Print(ZoneLabel(o) .. " is now part of " .. ZoneLabel(z) .. ".")
        LayoutChanged()
      end)
    end)
  end
end

---The "What goes here" menu for the picked area.
function AreaWhatMenu(owner)
  local z = SelectedArea()
  if not (z and MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("What goes in " .. ZoneLabel(z))
    FillWhatMenu(root, z)
  end)
end

---New area: pick what goes in it first (a profession's mats, potions, cloth, your own list, keep clear).
---onMade(z) runs after it's made (the slot menu paints its slot with it).
function NewAreaMenu(owner, onMade)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    local z = NewZone(SelectedProf and SelectedProf() or nil)
    SelectArea(z.id)
    if onMade then onMade(z) end
    return
  end
  local function Make(line, kind, openList)
    Safely("new area", function()
      local z = NewZone(line)
      z.kind = kind
      SelectArea(z.id)
      if onMade then onMade(z) end
      if openList then ToggleAreaItems(true) end
    end)
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("New area: what goes in it?")
    local profs = ProfLines()
    if #profs > 0 then
      local p = root:CreateButton("A profession's mats")
      for _, line in ipairs(profs) do p:CreateButton(ProfName(line), function() Make(line) end) end
    end
    local t = root:CreateButton("Crafting mats by type")
    for _, k in ipairs(AreaKindsAvailable()) do
      if k.trade then t:CreateButton(k[2], function() Make(nil, k[1]) end) end
    end
    local o = root:CreateButton("Other things")
    for _, k in ipairs(AreaKindsAvailable()) do
      if not k.trade then o:CreateButton(k[2], function() Make(nil, k[1]) end) end
    end
    root:CreateButton("My own list (pick the items)", function() Make(nil, nil, true) end)
    root:CreateButton("Keep clear (free slots for loot)", function() Make() end)
  end)
end

-- name / delete ask first, in the game's own pop-ups
local RENAME_POPUP = {
  text = "Name this area (empty = say what goes in it)",
  button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
  hasEditBox = true, maxLetters = 24,
  OnShow = function(self, z)
    local eb = self.editBox or self.EditBox
    if eb and z then eb:SetText(z.name or ""); eb:HighlightText() end
  end,
  OnAccept = function(self, z)
    local eb = self.editBox or self.EditBox
    if eb and z then z.name = eb:GetText(); LayoutChanged() end
  end,
  EditBoxOnEnterPressed = function(eb, z)
    if z then z.name = eb:GetText(); LayoutChanged() end
    eb:GetParent():Hide()
  end,
  EditBoxOnEscapePressed = function(eb) eb:GetParent():Hide() end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}
local DELETE_POPUP = {
  text = "Delete the area %s?\nIts slots go back to free. Nothing moves.",
  button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
  OnAccept = function(self, z)
    if not z then return end
    DeleteZone(z.id)
    if selectedZone == z.id then selectedZone = nil end
    LayoutChanged()
  end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}
---Any color for an area, with our own color picker (it shows live while you pick; Cancel puts
---the old one back).
function PickAreaColor(z)
  z = z or SelectedArea()
  if not z then return end
  local was = z.rgb and { z.rgb[1], z.rgb[2], z.rgb[3] } or nil
  local r, g, b = ZoneColor(z)
  ShowColorPicker({
    title = "Color: " .. ZoneLabel(z),
    r = r, g = g, b = b,
    onChange = function(nr, ng, nb)
      z.rgb = { nr, ng, nb }
      LayoutChanged()
    end,
    onCancel = function()
      z.rgb = was
      LayoutChanged()
    end,
  })
end

-- Delete every area (and its painted slots) in the layout you're painting. Pins stay.
local CLEAR_ALL_POPUP = {
  text = "Delete all %s areas?\nTheir slots go back to free. Pins stay. Nothing moves.",
  button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
  OnAccept = function() ClearAllAreas() end,
  timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true,
}
function ClearAllAreas()
  local l = EditLayout()
  if PaintingGuild and PaintingGuild() and not CanEditGuild() then return Print("The GM locked the guild bank layout.") end
  wipe(l.zones)
  wipe(l.slots)
  selectedZone = nil
  LayoutChanged()
  Print("Deleted all your areas. |cff999999(Learn my bags or + New area to start again)|r")
end
function AskClearAllAreas()
  local n = #EditLayout().zones
  if n == 0 then return Print("You don't have any areas.") end
  if not (StaticPopup_Show and StaticPopupDialogs) then return ClearAllAreas() end
  StaticPopupDialogs.BAGPAINTER_CLEAR_AREAS = CLEAR_ALL_POPUP
  StaticPopup_Show("BAGPAINTER_CLEAR_AREAS", tostring(n))
end

function RenameArea(z)
  z = z or SelectedArea()
  if not (z and StaticPopup_Show and StaticPopupDialogs) then return end
  StaticPopupDialogs.BAGPAINTER_RENAME_AREA = RENAME_POPUP
  StaticPopup_Show("BAGPAINTER_RENAME_AREA", nil, nil, z)
end
function AskDeleteArea(z)
  z = z or SelectedArea()
  if not (z and StaticPopup_Show and StaticPopupDialogs) then return end
  StaticPopupDialogs.BAGPAINTER_DELETE_AREA = DELETE_POPUP
  StaticPopup_Show("BAGPAINTER_DELETE_AREA", ZoneLabel(z), nil, z)
end

function ToggleAreaAZ(z)
  z = z or SelectedArea()
  if not z then return end
  z.sortAZ = (not z.sortAZ) or nil
  LayoutChanged()
end

---Everything about one area, on a menu or a submenu (chips, slots).
function FillAreaMenu(root, z)
  local what = root:CreateButton("What goes here: " .. AreaWhat(z))
  FillWhatMenu(what, z)
  root:CreateButton("Rename...", function() Safely("area", RenameArea, z) end)
  local color = root:CreateButton("Color")
  color:CreateButton("Pick any color...", function() Safely("area color", PickAreaColor, z) end)
  color:CreateDivider()
  for i, c in ipairs(ZONE_COLORS) do
    local hex = ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
    color:CreateRadio(hex .. "Color " .. i .. "|r", function() return not z.rgb and (z.color or 1) == i end, function()
      Safely("area color", function() z.color = i; z.rgb = nil; LayoutChanged() end)
    end)
  end
  root:CreateButton("Items on its list (" .. ItemCount(z.items) .. ")...", function()
    Safely("area items", function() SelectArea(z.id); ToggleAreaItems(true) end)
  end)
  root:CreateCheckbox("Sort A-Z", function() return z.sortAZ and true or false end, function()
    Safely("area", ToggleAreaAZ, z)
  end)
  FillCombineMenu(root, z)
  if next(z.exclude or {}) then
    local out = root:CreateButton("Kept out (" .. ItemCount(z.exclude) .. ")")
    out:CreateTitle("Click to let one back in")
    for id in pairs(z.exclude) do
      out:CreateButton(ItemName(id), function()
        Safely("area", function() z.exclude[id] = nil; LayoutChanged() end)
      end)
    end
  end
  root:CreateButton("Clear its painted slots", function()
    Safely("area", function()
      local l = EditLayout()
      for key, zid in pairs(l.slots) do if zid == z.id then l.slots[key] = nil end end
      LayoutChanged()
    end)
  end)
  root:CreateButton("|cffff6060Delete area...|r", function() Safely("area", AskDeleteArea, z) end)
end

---Right-click on an area chip.
function AreaMenu(owner, z)
  if not (z and MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle(ZoneLabel(z))
    FillAreaMenu(root, z)
    root:CreateDivider()
    root:CreateButton("|cffff6060Delete all areas...|r", function() Safely("area", AskClearAllAreas) end)
  end)
end

---Copy another character's areas and pins (replaces this one's).
function CopyLayoutMenu(owner)
  local others = OtherCharsWithLayout()
  if #others == 0 then return Print("None of your other characters has a layout yet.") end
  local function Copy(key) CopyLayout(key); selectedZone = nil; LayoutChanged() end
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      root:CreateTitle("Copy a layout from")
      for _, o in ipairs(others) do
        root:CreateButton(o.name, function() Safely("copy layout", Copy, o.key) end)
      end
    end)
  else
    Copy(others[1].key)
  end
end

------------------------------------------------------------------------
-- The picked area's item list (a small window under the painting panel)
------------------------------------------------------------------------
local LIST_W = 404
local function BuildItemsPopup()
  local p = CreateFrame("Frame", "BagpainterAreaItems", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  p:SetSize(LIST_W, 300)
  TopWindow(p)
  p:EnableMouse(true)
  p:SetClampedToScreen(true)
  themed.panels[p] = true
  themed.roots[p] = true
  p.solid = true
  SkinPanel(p)
  CloseOnEscape(p)
  p:Hide()
  tinsert(UISpecialFrames, "BagpainterAreaItems")
  p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.title:SetPoint("TOPLEFT", 12, -10)
  p.title:SetWidth(300)
  p.title:SetJustifyH("LEFT")
  local done = SmallButton(p, "Done", 60, function() p:Hide() end, nil, 20)
  done:SetPoint("TOPRIGHT", -8, -6)

  local function AddItem(id)
    local z = SelectedArea()
    if not (z and id) then return end
    z.items[id] = true
    if z.exclude then z.exclude[id] = nil end
    LayoutChanged()
  end

  local drop = SmallButton(p, "Drop an item here", 130, function()
    local t, id = GetCursorInfo()
    if t == "item" then AddItem(id); ClearCursor() end
  end, function(t)
    t:AddLine("Add an item to this area's list")
    t:AddLine("Pick up any item (from your bags or bank) and drop it here. Listed items go to this area before anything else.", 1, 1, 1, true)
  end, 22)
  drop:SetPoint("TOPLEFT", 10, -32)
  drop:SetScript("OnReceiveDrag", function()
    local t, id = GetCursorInfo()
    if t == "item" then AddItem(id); ClearCursor() end
  end)

  -- or type a name (fuzzy, from your mats, recipes and what's in your bank)
  local find = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  find:SetSize(150, 20)
  find:SetPoint("LEFT", drop, "RIGHT", 14, 0)
  find:SetAutoFocus(false)
  local hint = find:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 4, 0)
  hint:SetText("or type a name...")
  local pick = CreateFrame("Frame", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
  pick:SetPoint("TOPLEFT", find, "BOTTOMLEFT", -6, -2)
  pick:SetSize(230, 4)
  pick:SetFrameLevel((p:GetFrameLevel() or 1) + 10)
  if pick.SetBackdrop then
    pick:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    pick:SetBackdropColor(0.05, 0.05, 0.06, 0.98)
    pick:SetBackdropBorderColor(1, 0.82, 0, 1)
  end
  pick:Hide()
  pick.rows = {}
  for i = 1, 8 do
    local row = CreateFrame("Button", nil, pick)
    row:SetSize(222, 18)
    row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 18)
    local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.1)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetWidth(196); row.name:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self)
      Safely("layout items", AddItem, self.id)
      find:SetText(""); find:ClearFocus(); pick:Hide()
    end)
    pick.rows[i] = row
  end
  local function Candidates()
    local ids = {}
    if LedgerTotals then for id in pairs(LedgerTotals() or {}) do ids[id] = true end end
    for _, d in pairs(cdb.prof or {}) do for id in pairs(d.all or {}) do ids[id] = true end end
    for line, c in pairs(db.profCache or {}) do
      if KnowsProfession(line) then for id in pairs(c.all or {}) do ids[id] = true end end
    end
    for _, t in pairs(cdb.bankSlots or {}) do
      for slot = 1, (t.n or 0) do if t[slot] then ids[t[slot]] = true end end
    end
    for _, bag in ipairs(BagIDs()) do
      for slot = 1, (GetNumSlots(bag) or 0) do
        local id = GetItemIDAt(bag, slot)
        if id then ids[id] = true end
      end
    end
    return ids
  end
  local function UpdatePick()
    local q = (find:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    hint:SetShown(q == "")
    if q == "" then pick:Hide() return end
    local found = {}
    for id in pairs(Candidates()) do
      local name = ItemName(id)
      if name and not name:find("^item:") then
        local score = FuzzyScore(name, q)
        if score then found[#found + 1] = { id = id, name = name, score = score } end
      end
    end
    table.sort(found, function(a, b)
      if a.score ~= b.score then return a.score < b.score end
      return a.name < b.name
    end)
    for i, row in ipairs(pick.rows) do
      local e = found[i]
      row.id = e and e.id
      row:SetShown(e ~= nil)
      if e then row.icon:SetTexture(ItemIcon(e.id)); row.name:SetText(e.name) end
    end
    local n = math.min(#found, #pick.rows)
    if n == 0 then pick:Hide() return end
    pick:SetHeight(8 + n * 18)
    pick:Show()
  end
  find:SetScript("OnTextChanged", function() Safely("layout find", UpdatePick) end)
  find:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus(); pick:Hide() end)
  find:SetScript("OnEnterPressed", function(self)
    local first = pick:IsShown() and pick.rows[1].id
    if first then Safely("layout items", AddItem, first) end
    self:SetText(""); self:ClearFocus(); pick:Hide()
  end)
  find:SetScript("OnEditFocusLost", function()
    C_Timer.After(0.25, function() if not find:HasFocus() then pick:Hide() end end)
  end)
  p.find, p.pick = find, pick

  -- the list (click x to take one off; mouse wheel scrolls)
  p.rows, p.offset = {}, 0
  for i = 1, 12 do
    local row = CreateFrame("Button", nil, p)
    row:SetSize(LIST_W - 22, 18)
    row:SetPoint("TOPLEFT", 12, -64 - (i - 1) * 18)
    local stripe = row:CreateTexture(nil, "BACKGROUND"); stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(300); row.name:SetJustifyH("LEFT")
    row.x = SmallButton(row, "x", 20, function(self)
      local z = SelectedArea()
      local id = self:GetParent().id
      if z and id then z.items[id] = nil; LayoutChanged() end
    end, nil, 16)
    row.x:SetPoint("RIGHT", -2, 0)
    row:SetScript("OnEnter", function(self)
      if not self.id then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(self.id); GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    p.rows[i] = row
  end
  p.empty = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  p.empty:SetPoint("TOPLEFT", 14, -68)
  p.empty:SetWidth(LIST_W - 28); p.empty:SetJustifyH("LEFT")
  p.empty:SetText("Nothing on the list yet. Listed items go here first, even ones no profession of yours uses.")
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, (self.offset or 0) - delta)
    self:Refresh()
  end)
  function p:Refresh()
    local z = SelectedArea()
    if not z then self:Hide() return end
    self.title:SetText("Items for |cffffffff" .. ZoneLabel(z) .. "|r")
    local list = {}
    for id in pairs(z.items) do list[#list + 1] = { id = id, name = ItemName(id) } end
    table.sort(list, function(a, b) return a.name < b.name end)
    self.offset = math.min(self.offset or 0, math.max(0, #list - #self.rows))
    for i, row in ipairs(self.rows) do
      local e = list[i + self.offset]
      row.id = e and e.id
      row:SetShown(e ~= nil)
      if e then row.icon:SetTexture(ItemIcon(e.id)); row.name:SetText(e.name) end
    end
    self.empty:SetShown(#list == 0)
  end
  if ApplyTheme then Safely("theme", ApplyTheme) end
  return p
end

---Show / hide the picked area's item list (under the painting panel when it's up).
function ToggleAreaItems(show)
  itemsPopup = itemsPopup or BuildItemsPopup()
  local p = itemsPopup
  if show == nil then show = not p:IsShown() end
  if not show or not SelectedArea() then p:Hide() return end
  p:ClearAllPoints()
  local panel = _G.BagpainterBagPaintBanner
  if panel and panel:IsShown() then p:SetPoint("TOP", panel, "BOTTOM", 0, -4) else p:SetPoint("CENTER") end
  p:Show()
  p:Refresh()
end
function AreaItemsWindow() return itemsPopup end

------------------------------------------------------------------------
-- The grid: our own bag window to paint on (bags or bank, even when they're closed).
-- Only bag things live here (which bag, columns, clear); areas, brushes and options are
-- on the painting panel.
------------------------------------------------------------------------
local function BuildLayout()
  local ok, w = pcall(CreateFrame, "Frame", "BagpainterLayout", UIParent, "PortraitFrameTemplate")
  if not (ok and w) then
    w = CreateFrame("Frame", "BagpainterLayout", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if w.SetBackdrop then
      w:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  if w.SetTitle then w:SetTitle("Bag Painter") end
  if w.SetPortraitToAsset then w:SetPortraitToAsset(ICON)
  elseif w.SetPortraitTextureRaw then w:SetPortraitTextureRaw(ICON) end
  w:SetSize(W, H)
  w:SetPoint("CENTER")
  TopWindow(w)
  w:SetMovable(true)
  w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.moved = true end)
  w:SetClampedToScreen(true)
  w:Hide()
  local base = w:CreateTexture(nil, "BACKGROUND", nil, -7)
  base:SetPoint("TOPLEFT", 2, -2)
  base:SetPoint("BOTTOMRIGHT", -2, 2)
  themed.bases[base] = true
  themed.windows[w] = true
  themed.roots[w] = true
  tinsert(UISpecialFrames, "BagpainterLayout")
  w:HookScript("OnShow", function()
    Safely("theme", ApplyTheme)
    if bankOpen then Safely("bank slots", SnapshotBankSlots) end
    RefreshLayout()
  end)
  w:HookScript("OnHide", function() dragging = nil end)

  -- the bag bar: your bags, then the bank's (each bag's own icon, like the game's bag bar)
  w.tabButtons = {}
  local function PlaceButton(place)
    local b = w.tabButtons[tostring(place)]
    if b then return b end
    b = IconButton(w, PLACE_ICON, PlaceIcon(place), function()
      selectedTab = place
      RefreshLayout()
    end, function(t)
      t:AddLine(PlaceName(place))
      t:AddLine(IsGuildPlace(place) and "A guild bank tab: shared with your guild's officers." or IsBankPlace(place) and "In your bank."
        or "One of your own bags: withdrawals and Tidy follow what you paint here.", 1, 1, 1, true)
      local n = 0
      for key in pairs(EditLayout().slots) do if key:match("^(.-):") == tostring(place) then n = n + 1 end end
      t:AddLine(n > 0 and (n .. " painted slots") or "Nothing painted yet", 0.6, 0.6, 0.6)
    end)
    -- selected: the game's gold action-button glow
    b.sel = b:CreateTexture(nil, "OVERLAY")
    b.sel:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.sel:SetBlendMode("ADD")
    b.sel:SetVertexColor(1, 0.82, 0)
    b.sel:SetPoint("CENTER")
    b.sel:SetSize(PLACE_ICON * 1.8, PLACE_ICON * 1.8)
    b.sel:Hide()
    -- a dot for each area painted in this bag
    b.dots = {}
    for i = 1, 4 do
      local d = b:CreateTexture(nil, "OVERLAY", nil, 2)
      d:SetSize(4, 4)
      d:SetPoint("BOTTOMLEFT", 3 + (i - 1) * 5, 3)
      d:Hide()
      b.dots[i] = d
    end
    w.tabButtons[tostring(place)] = b
    return b
  end
  w.PlaceButton = PlaceButton
  w.bagsLabel = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  w.bagsLabel:SetPoint("TOPLEFT", GRID_X, -64)
  w.bagsLabel:SetText("Bags")
  w.bankLabel = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  w.bankLabel:SetPoint("TOPLEFT", GRID_X, -88)
  w.bankLabel:SetText("Bank")

  -- The grid (cells made as needed)
  local grid = CreateFrame("Frame", nil, w)
  grid:SetPoint("TOPLEFT", GRID_X, GRID_Y)
  grid:SetSize(GRID_W, GRID_H)
  w.grid, w.cells = grid, {}
  w:SetScript("OnUpdate", function()
    if dragging and IsMouseButtonDown and not IsMouseButtonDown() then dragging = nil end
  end)

  -- Columns (match how your bank window or bags show it)
  local colRow = CreateFrame("Frame", nil, w)
  w.colRow = colRow
  colRow:SetSize(180, 22)
  colRow:SetPoint("TOPLEFT", GRID_X, GRID_Y - GRID_H - 6)
  local colLabel = colRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  colLabel:SetPoint("LEFT", 0, 0)
  colLabel:SetText("Columns")
  local minus = SmallButton(colRow, "-", 22, function()
    local l = Layout()
    l.cols[selectedTab] = math.max(1, LayoutColumns(selectedTab) - 1)
    RefreshLayout()
  end, nil, 18)
  minus:SetPoint("LEFT", colLabel, "RIGHT", 8, 0)
  w.colValue = colRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  w.colValue:SetPoint("LEFT", minus, "RIGHT", 6, 0)
  local plus = SmallButton(colRow, "+", 22, function()
    local l = Layout()
    l.cols[selectedTab] = math.min(24, LayoutColumns(selectedTab) + 1)
    RefreshLayout()
  end, nil, 18)
  plus:SetPoint("LEFT", w.colValue, "RIGHT", 6, 0)
  colRow:EnableMouse(true)
  colRow:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Columns")
    GameTooltip:AddLine("Set this to match how the game (or your bag addon) shows this bag, so rows and columns line up.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  colRow:SetScript("OnLeave", GameTooltip_Hide)
  w.clearBag = SmallButton(w, "Clear bag", 80, function()
    for s = 1, TabSize(selectedTab) do PaintSlot(selectedTab, s, nil) end
    LayoutChanged()
  end, function(t)
    t:AddLine("Clear this bag")
    t:AddLine("Unpaints every slot in this bag (pins stay).", 1, 1, 1, true)
  end, 20)
  w.clearBag:SetPoint("TOPRIGHT", w, "TOPLEFT", GRID_X + GRID_W, GRID_Y - GRID_H - 6)

  local help = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  help:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", GRID_X, 12)
  help:SetWidth(GRID_W)
  help:SetJustifyH("LEFT")
  help:SetText("Paints with the area and brush picked on the panel. Right-click or double-click clears.")
  w.help = help

  layoutWindow = w
  return w
end

local function Cell(w, i)
  local c = w.cells[i]
  if c then return c end
  c = CreateFrame("Button", nil, w.grid)
  c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  -- looks like a bag slot: the game's empty-slot art, the item icon filling it, and the
  -- area's color as a glowing border plus a light wash (so painted slots show over icons)
  c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints()
  c.bg:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
  c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetAllPoints()
  c.wash = c:CreateTexture(nil, "ARTWORK", nil, 2); c.wash:SetAllPoints()
  c.glow = c:CreateTexture(nil, "OVERLAY")
  c.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  c.glow:SetBlendMode("ADD")
  c.glow:SetPoint("CENTER")
  c.edge = c:CreateTexture(nil, "BORDER"); c.edge:SetPoint("TOPLEFT", -1, 1); c.edge:SetPoint("BOTTOMRIGHT", 1, -1)
  c.edge:SetColorTexture(0, 0, 0, 0.9)
  c.pin = c:CreateTexture(nil, "OVERLAY"); c.pin:SetSize(8, 8); c.pin:SetPoint("TOPRIGHT", -1, -1)
  c.pin:SetColorTexture(1, 0.82, 0, 1)
  local hl = c:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.18)
  local function ShowTip(self)
    local key = SlotKey(self.place, self.slot)
    local l = EditLayout()
    local z = l.slots[key] and ZoneByID(l.slots[key])
    local pinned = PinnedAt(key)
    local id = SnapItem(self.place, self.slot)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(TabName(self.place) .. ", slot " .. self.slot)
    GameTooltip:AddLine(z and ("Area: " .. ZoneLabel(z)) or "Free slot", 1, 1, 1)
    if pinned then GameTooltip:AddLine("Pinned: " .. ItemName(pinned), 1, 0.82, 0) end
    if id then GameTooltip:AddLine("Now: " .. ItemName(id), 0.6, 0.6, 0.6) end
    GameTooltip:Show()
  end
  c:SetScript("OnMouseDown", function(self, mouse)
    Safely("layout paint", function()
      -- right-click clears, and so do a double-click and any click in the panel's Delete mode
      local double = mouse ~= "RightButton" and IsDoubleClick(self.place, self.slot)
      dragging = (mouse == "RightButton" or double or LayoutMode() == "delete") and "erase" or "paint"
      Apply(self.place, self.slot, dragging)
      ShowTip(self) -- the tooltip says what the slot is now, not before the click
    end)
  end)
  c:SetScript("OnMouseUp", function() dragging = nil end)
  c:SetScript("OnReceiveDrag", function(self)
    Safely("layout pin", function()
      local t, id = GetCursorInfo()
      if t == "item" then ClearCursor(); PinItem(id, self.place, self.slot); RefreshLayout() end
    end)
  end)
  c:SetScript("OnEnter", function(self)
    if dragging and brush ~= "pin" and brush ~= "bag" then Safely("layout paint", Apply, self.place, self.slot, dragging) end
    Safely("layout tip", ShowTip, self)
  end)
  c:SetScript("OnLeave", GameTooltip_Hide)
  w.cells[i] = c
  return c
end

function RefreshLayout()
  Safely("areas", CheckAreaSig)
  local w = layoutWindow
  if not (w and w:IsShown()) then return end
  local l = EditLayout()
  LayoutSelection() -- picks the first area when none is picked

  -- your bags and the bank's
  local bags, bank = Places()
  local known = {}
  for _, t in ipairs(bags) do known[t] = true end
  for _, t in ipairs(bank) do known[t] = true end
  if not known[selectedTab] then selectedTab = bags[1] or bank[1] or 1 end
  for _, b in pairs(w.tabButtons) do b:Hide() end
  local guild = PaintingGuild()
  w.bagsLabel:SetText(guild and "Guild" or "Bags")
  w.bankLabel:SetShown(not guild)
  w.colRow:SetShown(not guild)
  if w.SetTitle then w:SetTitle(guild and "Bag Painter: guild bank" or "Bag Painter") end
  -- which areas are painted in each bag (for the dots)
  local zonesIn = {}
  for key, zid in pairs(l.slots) do
    local p = key:match("^(.-):")
    zonesIn[p] = zonesIn[p] or {}
    zonesIn[p][zid] = true
  end
  for row, list in ipairs({ bags, bank }) do
    for n, t in ipairs(list) do
      local b = w.PlaceButton(t)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", w, "TOPLEFT", GRID_X + 36 + (n - 1) * (PLACE_ICON + 4), -58 - (row - 1) * (PLACE_ICON + 2))
      b:Show()
      b.icon:SetTexture(PlaceIcon(t))
      b.sel:SetShown(t == selectedTab)
      local i = 0
      for zid in pairs(zonesIn[tostring(t)] or {}) do
        local z = ZoneByID(zid)
        if z and i < #b.dots then
          i = i + 1
          b.dots[i]:SetColorTexture(ZoneColor(z)); b.dots[i]:Show()
        end
      end
      for k = i + 1, #b.dots do b.dots[k]:Hide() end
    end
  end

  -- the grid: the bag you picked, and when it's narrow the next one in the bar beside it
  -- (two small bags side by side instead of one bag and a lot of empty space)
  local shownPlaces = { selectedTab }
  local list = IsBankPlace(selectedTab) and bank or bags
  for i, t in ipairs(list) do
    if t == selectedTab and list[i + 1] then
      local half = math.floor((GRID_W - 12) / 2)
      if LayoutColumns(selectedTab) * 24 <= half and LayoutColumns(list[i + 1]) * 24 <= half then
        shownPlaces[2] = list[i + 1]
      end
    end
  end
  local two = shownPlaces[2] ~= nil
  local areaW = two and math.floor((GRID_W - 12) / 2) or GRID_W
  local top = two and 14 or 0
  local size = CELL_MAX
  for _, p in ipairs(shownPlaces) do
    local pc = LayoutColumns(p)
    local pr = IsGuildPlace(p) and GUILD_PER_COLUMN or math.ceil(TabSize(p) / pc)
    size = math.min(size, math.floor(areaW / pc), math.floor((GRID_H - top) / math.max(1, pr)))
  end
  size = math.max(8, size)
  w.colValue:SetText(LayoutColumns(selectedTab))
  w.gridLabels = w.gridLabels or {}
  for k = 1, 2 do
    local lab = w.gridLabels[k]
    if not lab then
      lab = w.grid:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      w.gridLabels[k] = lab
    end
    lab:ClearAllPoints()
    lab:SetPoint("TOPLEFT", w.grid, "TOPLEFT", (k - 1) * (areaW + 12) + 2, 0)
    lab:SetShown(two)
    if two then lab:SetText(TabName(shownPlaces[k])) end
  end
  if w.tabButtons[tostring(shownPlaces[2] or "")] then w.tabButtons[tostring(shownPlaces[2])].sel:Show() end
  local k = 0
  for pi, place in ipairs(shownPlaces) do
    local n, cols = TabSize(place), LayoutColumns(place)
    local x0 = (pi - 1) * (areaW + 12)
    for i = 1, n do
      k = k + 1
      local c = Cell(w, k)
      c.place, c.slot = place, i
      c:ClearAllPoints()
      c:SetSize(size - 4, size - 4) -- a gap between slots, like a bag window
      local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
      if IsGuildPlace(place) then col, row = math.floor((i - 1) / GUILD_PER_COLUMN), (i - 1) % GUILD_PER_COLUMN end
      c:SetPoint("TOPLEFT", w.grid, "TOPLEFT", x0 + col * size + 2, -top - row * size - 2)
      c.glow:SetSize((size - 4) * 1.8, (size - 4) * 1.8)
      local key = SlotKey(place, i)
      local zone = l.slots[key] and ZoneByID(l.slots[key])
      if zone then
        local r, g, b = ZoneColor(zone)
        local on = zone.id == selectedZone
        c.glow:SetVertexColor(r, g, b, on and 1 or 0.7)
        c.glow:Show()
        c.wash:SetColorTexture(r, g, b, on and 0.35 or 0.22)
        c.wash:Show()
      else
        c.glow:Hide()
        c.wash:Hide()
      end
      local pinned = PinnedAt(key)
      local id = SnapItem(place, i)
      local show = pinned or id
      c.icon:SetShown(show and true or false)
      if show then
        c.icon:SetTexture(ItemIcon(show))
        c.icon:SetAlpha(id and 0.85 or 0.35) -- a pin with nothing in it yet: faded
      end
      c.pin:SetShown(pinned ~= nil)
      c:Show()
    end
  end
  for i = k + 1, #w.cells do w.cells[i]:Hide() end
  if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
end
ns.RefreshLayout = RefreshLayout

---The grid window. It always comes with the painting panel (that's where you pick areas and brushes).
function ToggleLayout()
  if not NeedModule("Layout") then return end
  local w = layoutWindow or BuildLayout()
  if w:IsShown() then w:Hide() return end
  if not BagPainting() and StartBagPaint then StartBagPaint(true) end
  -- beside the panel, unless you moved it
  local panel = _G.BagpainterBagPaintBanner
  -- Tradekeeper's tour still asks the grid window for these by name; they live on the panel now
  if panel then w.onBags, w.tidy, w.copy = panel.grid, panel.tidy, panel.copy end
  if not w.moved and panel and panel:IsShown() then
    w:ClearAllPoints()
    w:SetPoint("TOPRIGHT", panel, "TOPLEFT", -8, 0)
  end
  w:Show()
end
ns.ToggleLayout = ToggleLayout

---The grid window (nil until it's first opened).
function LayoutWindow() return layoutWindow end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Layout.lua"] = VERSION
