-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Layout.lua
-- The Layout window: paint areas on a map of your bags and bank bags, give each one a
-- profession or a list of items, pin items to exact slots.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local W, H = 640, 520
local LEFT_W = 196
local GRID_X, GRID_Y, GRID_W, GRID_H = 228, -132, 392, 222
local ZONE_ROWS = 9
local CELL_MAX = 37 -- a real bag slot
local PLACE_ICON, BRUSH_ICON = 22, 22

-- The picture for a bag in the bag bar: the bag item itself when we can see it, like the game's bag bar
local BACKPACK_ICON = "Interface\\Buttons\\Button-Backpack-Up"
local BANK_ICON = "Interface\\Icons\\INV_Box_01"
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local function PlaceIcon(place)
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
  if not IsBankPlace(place) then return GetNumSlots(BagOfPlace(place)) or 0 end
  local snap = cdb.bankSlots and cdb.bankSlots[place]
  return (db.bankSizes and db.bankSizes[place]) or (snap and snap.n) or (place == 1 and 48 or 8)
end

-- What's in a slot: your bags always live, the bank live when open (else as last seen)
local function SnapItem(place, slot)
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

-- For painting right on your bag windows (UI/BagPaint.lua): the area and brush picked here.
-- Row and Column mean nothing on someone else's bag window, so there they paint one slot.
function LayoutSelection() return selectedZone, brush end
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
  RefreshLayout()
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local function Toggle(parent, label, get, set, tip)
  local row = ToggleRow(parent, nil, label, tip, function() RefreshLayout() end)
  row.get, row.set = get, set
  return row
end

local function BuildItemsPopup(w)
  local p = CreateFrame("Frame", "BagpainterLayoutItems", w, BackdropTemplateMixin and "BackdropTemplate" or nil)
  p:SetPoint("TOPLEFT", w, "TOPLEFT", GRID_X - 6, GRID_Y + 30)
  p:SetSize(GRID_W + 12, 300)
  p:SetFrameLevel((w:GetFrameLevel() or 1) + 20)
  p:EnableMouse(true)
  if p.SetBackdrop then
    p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    p:SetBackdropColor(0.05, 0.05, 0.06, 0.98)
    p:SetBackdropBorderColor(1, 0.82, 0, 1)
  end
  p:Hide()
  p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.title:SetPoint("TOPLEFT", 12, -10)
  p.title:SetWidth(300)
  p.title:SetJustifyH("LEFT")
  local done = SmallButton(p, "Done", 60, function() p:Hide() end, nil, 20)
  done:SetPoint("TOPRIGHT", -8, -6)

  local function AddItem(id)
    local z = selectedZone and ZoneByID(selectedZone)
    if not (z and id) then return end
    z.items[id] = true
    RefreshLayout()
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
    if LedgerTotals then for id in pairs(LedgerTotals()) do ids[id] = true end end
    for _, d in pairs(cdb.prof or {}) do for id in pairs(d.all or {}) do ids[id] = true end end
    for line, c in pairs(db.profCache or {}) do
      if KnowsProfession(line) then for id in pairs(c.all or {}) do ids[id] = true end end
    end
    for _, t in pairs(cdb.bankSlots or {}) do
      for slot = 1, (t.n or 0) do if t[slot] then ids[t[slot]] = true end end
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
  local LIST_ROWS = 12
  for i = 1, LIST_ROWS do
    local row = CreateFrame("Button", nil, p)
    row:SetSize(GRID_W - 10, 18)
    row:SetPoint("TOPLEFT", 12, -64 - (i - 1) * 18)
    local stripe = row:CreateTexture(nil, "BACKGROUND"); stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(300); row.name:SetJustifyH("LEFT")
    row.x = SmallButton(row, "x", 20, function(self)
      local z = selectedZone and ZoneByID(selectedZone)
      local id = self:GetParent().id
      if z and id then z.items[id] = nil; RefreshLayout() end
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
  p.empty:SetWidth(GRID_W - 20); p.empty:SetJustifyH("LEFT")
  p.empty:SetText("Nothing on the list yet. Listed items go here first, even ones no profession of yours uses.")
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, (self.offset or 0) - delta)
    RefreshLayout()
  end)
  function p:Refresh()
    local z = selectedZone and ZoneByID(selectedZone)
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
  return p
end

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
  if w.SetTitle then w:SetTitle("Bag Painter Layout") end
  if w.SetPortraitToAsset then w:SetPortraitToAsset(ICON)
  elseif w.SetPortraitTextureRaw then w:SetPortraitTextureRaw(ICON) end
  w:SetSize(W, H)
  w:SetPoint("CENTER")
  TopWindow(w)
  w:SetMovable(true)
  w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", w.StopMovingOrSizing)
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

  -- Left: areas
  local areasTitle = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  areasTitle:SetPoint("TOPLEFT", 18, -66)
  areasTitle:SetText("Areas")
  w.zoneRows = {}
  for i = 1, ZONE_ROWS do
    local row = CreateFrame("Button", nil, w)
    row:SetSize(LEFT_W, 20)
    row:SetPoint("TOPLEFT", 16, -84 - (i - 1) * 21)
    local stripe = row:CreateTexture(nil, "BACKGROUND"); stripe:SetAllPoints()
    themed.stripes[stripe] = true
    row.sel = row:CreateTexture(nil, "BORDER"); row.sel:SetAllPoints(); row.sel:SetColorTexture(1, 0.82, 0, 0.22)
    local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
    row.swatch = row:CreateTexture(nil, "ARTWORK"); row.swatch:SetSize(12, 12); row.swatch:SetPoint("LEFT", 5, 0)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", row.swatch, "RIGHT", 6, 0)
    row.label:SetWidth(130); row.label:SetJustifyH("LEFT")
    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.count:SetPoint("RIGHT", -6, 0)
    row:SetScript("OnClick", function(self)
      selectedZone = self.zoneID
      if brush == "pin" then brush = "slot" end
      RefreshLayout()
    end)
    row:SetScript("OnEnter", function(self)
      local z = self.zoneID and ZoneByID(self.zoneID)
      if not z then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(ZoneLabel(z))
      GameTooltip:AddLine(z.line and ("Mats " .. ProfName(z.line) .. " uses go here.") or "No profession.", 1, 1, 1, true)
      local n = 0
      for _ in pairs(z.items) do n = n + 1 end
      if n > 0 then GameTooltip:AddLine(n .. " listed item" .. (n == 1 and "" or "s") .. " go here first.", 1, 1, 1, true) end
      if not z.line and n == 0 then GameTooltip:AddLine("Nothing is put here: it stays clear for your own things.", 0.6, 0.6, 0.6, true) end
      GameTooltip:AddLine(ZoneSize(z.id) .. " slots painted", 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    w.zoneRows[i] = row
  end
  w.zoneMore = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  w.zoneMore:SetPoint("TOPLEFT", 18, -84 - ZONE_ROWS * 21)
  w.zoneMore:SetWidth(LEFT_W); w.zoneMore:SetJustifyH("LEFT")
  w.zoneMore:SetText("No areas yet. Make one, then paint.")

  local y0 = -84 - ZONE_ROWS * 21 - 20 -- room for the "...and N more" line above the buttons
  local newZone = SmallButton(w, "New area", 96, function()
    local z = NewZone(SelectedProf and SelectedProf() or nil)
    selectedZone = z.id
    if brush == "pin" then brush = "slot" end
    RefreshLayout()
  end, function(t)
    t:AddLine("New area")
    t:AddLine("Starts on the profession picked in the menu. Make as many as you like, in your bags or the bank; a profession can have several.", 1, 1, 1, true)
  end)
  newZone:SetPoint("TOPLEFT", 16, y0)
  w.delete = SmallButton(w, "Delete", 96, function()
    if not selectedZone then return end
    DeleteZone(selectedZone)
    selectedZone = nil
    RefreshLayout()
  end, function(t)
    t:AddLine("Delete this area")
    t:AddLine("Its slots go back to being free. Nothing moves.", 1, 1, 1, true)
  end)
  w.delete:SetPoint("LEFT", newZone, "RIGHT", 4, 0)

  -- The selected area: name, profession, its item list
  local nameBox = CreateFrame("EditBox", nil, w, "InputBoxTemplate")
  nameBox:SetSize(LEFT_W - 8, 20)
  nameBox:SetPoint("TOPLEFT", 22, y0 - 30)
  nameBox:SetAutoFocus(false)
  nameBox:SetMaxLetters(24)
  local nameHint = nameBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  nameHint:SetPoint("LEFT", 4, 0)
  nameHint:SetText("name (optional)")
  nameBox:SetScript("OnTextChanged", function(self, user)
    nameHint:SetShown((self:GetText() or "") == "")
    if not user then return end
    local z = selectedZone and ZoneByID(selectedZone)
    if z then z.name = self:GetText(); RefreshLayout() end
  end)
  nameBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  w.nameBox = nameBox

  -- Profession: click for the next one, right-click for the one before ("none" is one of them)
  -- Profession: a dropdown of the professions this character has (plus "No profession")
  local function ProfChoices(z)
    local mine = MyProfessions()
    local list = { false }
    for _, line in ipairs(PROF_ORDER) do
      if mine[line] or line == z.line then list[#list + 1] = line end
    end
    return list
  end
  local function SetZoneProf(z, line)
    z.line = line or nil
    z.kind = nil
    RefreshLayout()
  end
  local function SetZoneKind(z, key)
    z.kind = key
    z.line = nil
    RefreshLayout()
  end
  w.profButton = SmallButton(w, "What goes here", LEFT_W, nil, function(t)
    t:AddLine("What goes here")
    t:AddLine("A profession's mats (only yours are listed), or other things: potions, food, scrolls, quest items, gear, gray junk... \"Only its list\" = just the items you put on its list (or nothing: keeps it clear).", 1, 1, 1, true)
  end)
  local arrow = w.profButton:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -8, -2)
  w.profButton:SetScript("OnClick", function(self)
    Safely("layout profession", function()
      local z = selectedZone and ZoneByID(selectedZone)
      if not z then return end
      local list = ProfChoices(z)
      if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(self, function(_, root)
          root:CreateTitle("What goes in this area")
          for _, line in ipairs(list) do
            root:CreateRadio(line and (ProfName(line) .. " mats") or "Only its list (or keep clear)",
              function() return line and z.line == line or (not line and not z.line and not z.kind) end,
              function() Safely("layout profession", SetZoneProf, z, line) end)
          end
          root:CreateDivider()
          root:CreateTitle("Other things")
          for _, k in ipairs(AreaKindsAvailable()) do
            root:CreateRadio(k[2], function() return z.kind == k[1] end,
              function() Safely("layout kind", SetZoneKind, z, k[1]) end)
          end
        end)
      else
        -- no menu API: step through the same list
        local at = 1
        for i, v in ipairs(list) do if v == (z.line or false) then at = i end end
        SetZoneProf(z, list[(at % #list) + 1])
      end
    end)
  end)
  w.profButton:SetPoint("TOPLEFT", 16, y0 - 56)

  w.itemsButton = SmallButton(w, "Items on its list", LEFT_W - 60, function()
    if not selectedZone then return end
    w.items:SetShown(not w.items:IsShown())
    RefreshLayout()
  end, function(t)
    t:AddLine("Items on its list")
    t:AddLine("Any items you name go to this area first, before its profession's mats. Works for things that aren't mats too.", 1, 1, 1, true)
  end)
  w.itemsButton:SetPoint("TOPLEFT", 16, y0 - 82)
  -- A-Z: keep this area's items in name order (Tidy / Rearrange)
  w.azButton = SmallButton(w, "A-Z", 56, function()
    local z = selectedZone and ZoneByID(selectedZone)
    if not z then return end
    z.sortAZ = (not z.sortAZ) or nil
    RefreshLayout()
  end, function(t)
    t:AddLine("Sort A-Z")
    t:AddLine("Keep this area's items in name order. Tidy (and Rearrange on every sort) puts them in order.", 1, 1, 1, true)
  end)
  w.azButton:SetPoint("LEFT", w.itemsButton, "RIGHT", 4, 0)

  -- Right: your bags and the bank's, as a bag bar (each bag's own icon, like the game's bag bar)
  w.tabButtons = {}
  local function PlaceButton(place)
    local b = w.tabButtons[tostring(place)]
    if b then return b end
    b = IconButton(w, PLACE_ICON, PlaceIcon(place), function()
      selectedTab = place
      RefreshLayout()
    end, function(t)
      t:AddLine(PlaceName(place))
      t:AddLine(IsBankPlace(place) and "In your bank." or "One of your own bags: withdrawals and Tidy follow what you paint here.", 1, 1, 1, true)
      local n = 0
      for key in pairs(Layout().slots) do if key:match("^(.-):") == tostring(place) then n = n + 1 end end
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

  -- Brushes
  local brushLabel = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  brushLabel:SetPoint("TOPLEFT", GRID_X, -112)
  brushLabel:SetText("Brush:")
  w.brushes = {}
  -- each brush is a little picture of what it paints: squares for slot / row / column / whole bag, a dot for pin
  local brushes = {
    { "slot", "Slot", "Paint one slot at a time. Hold the button and drag to paint a lot.", { { 0, 0, 8 } } },
    { "row", "Row", "Paint a whole row.", { { -6, 0, 5 }, { 0, 0, 5 }, { 6, 0, 5 } } },
    { "column", "Column", "Paint a whole column.", { { 0, 6, 5 }, { 0, 0, 5 }, { 0, -6, 5 } } },
    { "bag", "Bag", "Paint the whole bag in one click.", { { -5, 5, 4 }, { 0, 5, 4 }, { 5, 5, 4 }, { -5, 0, 4 }, { 0, 0, 4 },
      { 5, 0, 4 }, { -5, -5, 4 }, { 0, -5, 4 }, { 5, -5, 4 } } },
    { "pin", "Pin", "Pin an item to a slot: click a slot that has the item in it, or drop an item on a slot. It always goes back there. Click again (or right-click) to unpin.", "pin" },
  }
  local prevB
  for _, b in ipairs(brushes) do
    local btn = IconButton(w, BRUSH_ICON, nil, function()
      brush = b[1]
      RefreshLayout()
    end, function(t)
      t:AddLine(b[2] .. " brush")
      t:AddLine(b[3], 1, 1, 1, true)
    end)
    btn.glyph = {}
    btn.icon:SetColorTexture(0.06, 0.06, 0.08, 1) -- no picture: a dark slot for the glyph (an empty texture draws white)
    if b[4] == "pin" then
      local d = btn:CreateTexture(nil, "OVERLAY")
      d:SetTexture("Interface\\COMMON\\Indicator-Yellow")
      d:SetSize(14, 14)
      d:SetPoint("CENTER")
      btn.glyph[1] = d
      btn.pin = true
    else
      for _, s in ipairs(b[4]) do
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
    btn.sel:SetSize(BRUSH_ICON * 1.8, BRUSH_ICON * 1.8)
    btn.sel:Hide()
    if prevB then btn:SetPoint("LEFT", prevB, "RIGHT", 4, 0) else btn:SetPoint("LEFT", brushLabel, "RIGHT", 6, 0) end
    btn.key, btn.label = b[1], b[2]
    w.brushes[#w.brushes + 1] = btn
    prevB = btn
  end

  -- The grid (cells made as needed)
  local grid = CreateFrame("Frame", nil, w)
  grid:SetPoint("TOPLEFT", GRID_X, GRID_Y)
  grid:SetSize(GRID_W, GRID_H)
  w.grid, w.cells = grid, {}
  w:SetScript("OnUpdate", function()
    if dragging and IsMouseButtonDown and not IsMouseButtonDown() then dragging = nil end
  end)

  -- Columns (match how your bank window or bags show it)
  -- While you paint on your real bags the grid steps aside (it's the backup)
  w.onBagsPanel = CreateFrame("Frame", nil, w)
  w.onBagsPanel:SetPoint("TOPLEFT", GRID_X, GRID_Y)
  w.onBagsPanel:SetSize(GRID_W, GRID_H)
  local obText = w.onBagsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  obText:SetPoint("TOP", 0, -60)
  obText:SetWidth(GRID_W - 20)
  obText:SetText("Painting on your bags.\nPick an area on the left and paint right on your open bags (and the bank's, when it's open).")
  local useGrid = SmallButton(w.onBagsPanel, "Use the grid instead", 150, function()
    w.autoPainted = nil
    StopBagPaint()
    RefreshLayout()
  end, function(t)
    t:AddLine("Use the grid instead")
    t:AddLine("Stop painting on your bags and paint in this window. Handy for bags or the bank when they're not open.", 1, 1, 1, true)
  end, 22)
  useGrid:SetPoint("TOP", obText, "BOTTOM", 0, -14)
  w.onBagsPanel:Hide()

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
    RefreshLayout()
  end, function(t)
    t:AddLine("Clear this bag")
    t:AddLine("Unpaints every slot in this bag (pins stay).", 1, 1, 1, true)
  end, 20)
  w.clearBag:SetPoint("TOPRIGHT", w, "TOPLEFT", GRID_X + GRID_W, GRID_Y - GRID_H - 6)

  -- Paint right on your own bag windows (whatever bag addon draws them)
  w.onBags = SmallButton(w, "Paint on my bags", 130, function() ToggleBagPaint() end, function(t)
    t:AddLine("Paint on my bags")
    t:AddLine("Opens your bags (and the bank's, when it's open) and lets you paint right on them with the area picked here. Works with the game's bags and Bagnon.", 1, 1, 1, true)
    local ok = BagPaintWorks()
    t:AddLine(BagPaintNote(), ok and 0.25 or 1, ok and 1 or 0.4, 0.25, true)
  end, 20)
  w.onBags:SetPoint("TOPLEFT", GRID_X, GRID_Y - GRID_H - 32)
  w.onBagsNote = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  w.onBagsNote:SetPoint("LEFT", w.onBags, "RIGHT", 8, 0)
  w.onBagsNote:SetWidth(GRID_W - 140)
  w.onBagsNote:SetJustifyH("LEFT")

  -- Bottom: how it behaves
  local by = -404
  w.onRow = Toggle(w, "Use this layout",
    function() return Layout().on end, function() local l = Layout(); l.on = not l.on end,
    "Mats go where you painted, in the bank and in your bags. Off: Bag Painter uses the first free slot, like before.")
  w.onRow:SetPoint("TOPLEFT", 16, by)
  w.rearrangeRow = Toggle(w, "Rearrange on every sort",
    function() return Layout().rearrange end, function() local l = Layout(); l.rearrange = not l.rearrange end,
    "Every sort at the bank also moves what's already in your bags and bank into its area or pin, and things that don't belong out of painted areas. Off: only mats being moved follow the layout (Tidy now still works).")
  w.rearrangeRow:SetPoint("TOPLEFT", 16 + COL_W + 4, by)
  w.fullRow = Toggle(w, "Area full: use free slots",
    function() return Layout().full ~= "keep" end,
    function() local l = Layout(); l.full = (l.full == "keep") and "free" or "keep" end,
    "When a mat's areas are full, put it in a free slot (one no area owns). Off: keep it in your bags.")
  w.fullRow:SetPoint("TOPLEFT", 16, by - ROW_H)
  w.tidy = SmallButton(w, "Tidy now", 110, function() TidyBank(true) end, function(t)
    t:AddLine("Tidy now")
    t:AddLine("Moves things to where the layout says: inside your bags anywhere, and inside the bank when it's open. Nothing goes between the two.", 1, 1, 1, true)
  end, 20)
  w.tidy:SetPoint("TOPLEFT", 16 + COL_W + 4, by - ROW_H)
  w.copy = SmallButton(w, "Copy from", 80, function(self)
    local others = OtherCharsWithLayout()
    if #others == 0 then return Print("None of your other characters has a layout yet.") end
    if MenuUtil and MenuUtil.CreateContextMenu then
      MenuUtil.CreateContextMenu(self, function(_, root)
        root:CreateTitle("Copy a layout from")
        for _, o in ipairs(others) do
          root:CreateButton(o.name, function() Safely("copy layout", function() CopyLayout(o.key); selectedZone = nil; RefreshLayout() end) end)
        end
      end)
    else
      CopyLayout(others[1].key); selectedZone = nil; RefreshLayout()
    end
  end, function(t)
    t:AddLine("Copy from another character")
    t:AddLine("Replaces this character's areas and pins with theirs. Each character keeps its own layout.", 1, 1, 1, true)
  end, 20)
  w.copy:SetPoint("LEFT", w.tidy, "RIGHT", 4, 0)

  local help = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  help:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", 18, 16)
  help:SetWidth(W - 36)
  help:SetJustifyH("LEFT")
  help:SetText("Left-click or drag to paint, right-click to clear. A pin beats a listed item, a listed item beats a profession's area. Mats with no area only use free slots.")
  w.help = help

  w.items = BuildItemsPopup(w)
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
    local l = Layout()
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
      dragging = mouse == "RightButton" and "erase" or "paint"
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
  local w = layoutWindow
  if not (w and w:IsShown()) then return end
  local l = Layout()
  if selectedZone and not ZoneByID(selectedZone) then selectedZone = nil end
  if not selectedZone and l.zones[1] then selectedZone = l.zones[1].id end

  -- areas
  for i, row in ipairs(w.zoneRows) do
    local z = l.zones[i]
    row.zoneID = z and z.id
    row:SetShown(z ~= nil)
    if z then
      row.swatch:SetColorTexture(ZoneColor(z))
      row.label:SetText(ZoneLabel(z))
      row.count:SetText(ZoneSize(z.id))
      row.sel:SetShown(z.id == selectedZone)
    end
  end
  w.zoneMore:SetShown(#l.zones == 0 or #l.zones > ZONE_ROWS)
  w.zoneMore:ClearAllPoints()
  if #l.zones > ZONE_ROWS then
    w.zoneMore:SetPoint("TOPLEFT", 18, -84 - ZONE_ROWS * 21)
    w.zoneMore:SetText("+" .. (#l.zones - ZONE_ROWS) .. " more (delete some to see them)")
  else
    -- empty list: say so where the first area would be
    w.zoneMore:SetPoint("TOPLEFT", 18, -88)
    w.zoneMore:SetText("No areas yet. Make one, then paint.")
  end
  local z = selectedZone and ZoneByID(selectedZone)
  w.delete:SetEnabled(z ~= nil)
  w.nameBox:SetShown(z ~= nil)
  w.profButton:SetShown(z ~= nil)
  w.itemsButton:SetShown(z ~= nil)
  w.azButton:SetShown(z ~= nil)
  if z then
    w.azButton:SetText(z.sortAZ and "|cff40ff40A-Z|r" or "A-Z")
    if z.sortAZ then w.azButton:LockHighlight() else w.azButton:UnlockHighlight() end
    if not w.nameBox:HasFocus() and (w.nameBox:GetText() or "") ~= (z.name or "") then w.nameBox:SetText(z.name or "") end
    w.profButton:SetText(z.line and (ProfName(z.line) .. " mats") or (z.kind and AreaKind(z.kind) and AreaKind(z.kind)[2]) or "Only its list")
    local n = 0
    for _ in pairs(z.items) do n = n + 1 end
    w.itemsButton:SetText("Items on list (" .. n .. ")")
  else
    w.items:Hide()
  end
  if w.items:IsShown() then w.items:Refresh() end

  -- your bags and the bank's
  local bags, bank = Places()
  local known = {}
  for _, t in ipairs(bags) do known[t] = true end
  for _, t in ipairs(bank) do known[t] = true end
  if not known[selectedTab] then selectedTab = bags[1] or bank[1] or 1 end
  for _, b in pairs(w.tabButtons) do b:Hide() end
  -- which areas are painted in each bag (for the dots)
  local zonesIn = {}
  for key, zid in pairs(Layout().slots) do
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
  for _, b in ipairs(w.brushes) do
    local on = brush == b.key
    b.sel:SetShown(on)
    for _, g in ipairs(b.glyph) do
      if b.pin then g:SetDesaturated(not on); g:SetAlpha(on and 1 or 0.7)
      else g:SetColorTexture(on and 1 or 0.75, on and 0.82 or 0.75, on and 0 or 0.75, 1) end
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
    local pr = math.ceil(TabSize(p) / pc)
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
      c:SetPoint("TOPLEFT", w.grid, "TOPLEFT", x0 + ((i - 1) % cols) * size + 2, -top - math.floor((i - 1) / cols) * size - 2)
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
  w.tidy:SetEnabled(LayoutOn() and true or false)
  w.onRow:Refresh(); w.rearrangeRow:Refresh(); w.fullRow:Refresh()
  if w.onBagsNote then
    local name, ok = BagAddonName(), BagPaintWorks()
    w.onBags:SetText(BagPainting() and "Stop painting" or "Paint on my bags")
    w.onBags:SetEnabled(ok and true or false)
    w.onBagsNote:SetText(BagPainting() and "|cff40ff40Painting on your bags. Esc stops.|r" or BagPaintNote())
  end
  -- painting on your bags: the grid, bag bar and its buttons step aside
  local onBags = BagPainting()
  w.onBagsPanel:SetShown(onBags)
  w.grid:SetShown(not onBags)
  w.colRow:SetShown(not onBags)
  w.clearBag:SetShown(not onBags)
  w.bagsLabel:SetShown(not onBags)
  w.bankLabel:SetShown(not onBags)
  if onBags then for _, b in pairs(w.tabButtons) do b:Hide() end end
  if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
  -- BetterBags categories follow the areas: redo them only when an area itself changed
  local sig = {}
  for _, z in ipairs(l.zones) do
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
ns.RefreshLayout = RefreshLayout

function ToggleLayout()
  if not NeedModule("Layout") then return end
  local w = layoutWindow or BuildLayout()
  if not w.skAutoPaint then
    w.skAutoPaint = true
    -- painting right on your bags is the main way: it starts when Layout opens (setting), where it works
    w:HookScript("OnShow", function()
      if db.layoutPaintBags and BagPaintWorks() and not BagPainting() and not InCombatLockdown() then
        w.autoPainted = true
        Safely("bag paint", StartBagPaint)
      end
    end)
    w:HookScript("OnHide", function()
      if w.autoPainted and BagPainting() then Safely("bag paint", StopBagPaint) end
      w.autoPainted = nil
    end)
  end
  w:SetShown(not w:IsShown())
end
ns.ToggleLayout = ToggleLayout

---The Layout window (nil until it's first opened); the tour points at its parts.
function LayoutWindow() return layoutWindow end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Layout.lua"] = VERSION
