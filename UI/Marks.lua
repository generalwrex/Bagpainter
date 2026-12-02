-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Marks.lua
-- The Marked Items window: everything you marked to sell or to destroy, one list each.
-- Unmark, move between lists, add more; at a vendor it opens by itself (setting) with
-- Sell and Destroy buttons.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local W, H = 420, 520
local LIST_W = W - 40
local ROWS = 6
local ROW_H = 20

local marksWindow
local openedByVendor

local function ItemIcon(id)
  return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id))
    or (GetItemIcon and GetItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- One list section: header with a count, a drop button, rows with "move" and "x"
local function Section(w, kind, y)
  local sec = { kind = kind, offset = 0 }
  local other = kind == "sell" and "destroy" or "sell"
  sec.header = SectionHeader(w, kind == "sell" and "To Sell" or "To Destroy")
  sec.header:SetWidth(LIST_W)
  sec.header:SetPoint("TOPLEFT", 20, y)
  sec.info = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sec.info:SetPoint("TOPLEFT", 24, y - 28)
  sec.info:SetWidth(250)
  sec.info:SetJustifyH("LEFT")
  -- add: drop an item, or click for click-to-mark mode
  local function Drop()
    local t, id = GetCursorInfo()
    if t == "item" and id then ClearCursor(); SetMark(id, kind) return end
    SetMarkMode(markMode ~= kind and kind or nil)
  end
  sec.add = SmallButton(w, "Mark items", 100, Drop, function(t)
    t:AddLine("Mark items " .. MARK_KINDS[kind].label)
    t:AddLine("Click, then click items in your bags (works with bag addons). Click again or press Escape to stop. Or drop an item on this button.", 1, 1, 1, true)
  end, 20)
  sec.add:SetPoint("TOPRIGHT", w, "TOPLEFT", 20 + LIST_W, y - 24)
  sec.add:Hide() -- vendor areas replaced marking items one by one
  sec.add:SetScript("OnReceiveDrag", function() Safely("marks", Drop) end)
  sec.rows = {}
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, w)
    row:SetSize(LIST_W, ROW_H)
    row:SetPoint("TOPLEFT", 20, y - 48 - (i - 1) * ROW_H)
    local stripe = row:CreateTexture(nil, "BACKGROUND"); stripe:SetAllPoints()
    themed.stripes[stripe] = true
    local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 3, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.name:SetWidth(220); row.name:SetJustifyH("LEFT")
    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.count:SetPoint("RIGHT", -100, 0)
    row.x = SmallButton(row, "x", 20, function(self) SetMark(self:GetParent().id, nil) end, function(t)
      t:AddLine("Unmark")
    end, 18)
    row.x:SetPoint("RIGHT", -2, 0)
    row.move = SmallButton(row, kind == "sell" and "Destroy" or "Sell", 66, function(self)
      SetMark(self:GetParent().id, other)
    end, function(t)
      t:AddLine("Move to the " .. (other == "sell" and "sell" or "destroy") .. " list")
    end, 18)
    row.move:SetPoint("RIGHT", row.x, "LEFT", -2, 0)
    row:SetScript("OnEnter", function(self)
      if not self.id then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(self.id); GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    sec.rows[i] = row
  end
  sec.empty = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  sec.empty:SetPoint("TOPLEFT", 26, y - 52)
  sec.empty:SetWidth(LIST_W - 12); sec.empty:SetJustifyH("LEFT")
  sec.empty:SetText(kind == "sell" and "Nothing yet. Paint a To vendor area on your bags (Paint my bags) and drop junk in it."
    or "Nothing yet. Paint a To destroy area and drop things in it. Nothing is destroyed until you click Destroy.")
  -- mouse wheel over the list scrolls it
  local wheel = CreateFrame("Frame", nil, w)
  wheel:SetPoint("TOPLEFT", 20, y - 48)
  wheel:SetSize(LIST_W, ROWS * ROW_H)
  wheel:EnableMouseWheel(true)
  wheel:SetScript("OnMouseWheel", function(_, delta)
    sec.offset = math.max(0, sec.offset - delta)
    RefreshMarks()
  end)
  wheel:SetFrameLevel(math.max(1, (w:GetFrameLevel() or 1)))
  return sec
end

local function BuildMarks()
  local ok, w = pcall(CreateFrame, "Frame", "BagpainterMarks", UIParent, "PortraitFrameTemplate")
  if not (ok and w) then
    w = CreateFrame("Frame", "BagpainterMarks", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if w.SetBackdrop then
      w:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  if w.SetTitle then w:SetTitle("Bag Painter Vendor") end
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
  tinsert(UISpecialFrames, "BagpainterMarks")
  w:HookScript("OnShow", function() Safely("theme", ApplyTheme); RefreshMarks() end)
  w:HookScript("OnHide", function() openedByVendor = nil; if w.confirm then w.confirm:Hide() end end)

  -- at a vendor: what it's going to do
  w.vendorLine = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  w.vendorLine:SetPoint("TOPLEFT", 22, -64)
  w.vendorLine:SetWidth(LIST_W - 4)
  w.vendorLine:SetJustifyH("LEFT")

  w.sell = Section(w, "sell", -88)
  w.destroy = Section(w, "destroy", -88 - 48 - ROWS * ROW_H - 12)

  -- the two big buttons
  local by = -88 - 2 * (48 + ROWS * ROW_H) - 24
  w.sellNow = SmallButton(w, "Sell", 120, function() SellMarked() end, function(t)
    t:AddLine("Sell what's in your To vendor area")
    t:AddLine("Sells everything in your To vendor slots (never the bank). Works while you're talking to a vendor.", 1, 1, 1, true)
    t:AddLine("The vendor's Buyback tab keeps the last 12 if you change your mind.", 0.6, 0.6, 0.6, true)
  end, 26)
  w.sellNow:SetPoint("TOPLEFT", 20, by)
  w.destroyNow = SmallButton(w, "Destroy", 120, function()
    if #MarkedInBags("destroy") == 0 then return Print("Your To destroy area is empty.") end
    w.confirm:Show()
    RefreshMarks()
  end, function(t)
    t:AddLine("Destroy what's in your To destroy area")
    t:AddLine("Destroys everything in your To destroy slots (never the bank). It asks first. This can't be undone.", 1, 1, 1, true)
  end, 26)
  w.destroyNow:SetPoint("LEFT", w.sellNow, "RIGHT", 8, 0)
  w.askRow = ToggleRow(w, "vendorAsk", "Open at vendors",
    "When you talk to a vendor and your vendor areas have something in them, this window opens next to it. Nothing is sold or destroyed until you click.")
  w.askRow:SetWidth(120)
  w.askRow:SetPoint("LEFT", w.destroyNow, "RIGHT", 8, 0)

  -- "are you sure" for destroying (lists what goes)
  local c = CreateFrame("Frame", nil, w, BackdropTemplateMixin and "BackdropTemplate" or nil)
  c:SetPoint("TOPLEFT", 16, -60)
  c:SetSize(W - 32, 300)
  c:SetFrameLevel((w:GetFrameLevel() or 1) + 30)
  c:EnableMouse(true)
  if c.SetBackdrop then
    c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    c:SetBackdropColor(0.08, 0.02, 0.02, 0.98)
    c:SetBackdropBorderColor(1, 0.3, 0.3, 1)
  end
  c:Hide()
  c.text = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  c.text:SetPoint("TOPLEFT", 14, -14)
  c.text:SetWidth(W - 60)
  c.text:SetJustifyH("LEFT")
  c.list = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.list:SetPoint("TOPLEFT", c.text, "BOTTOMLEFT", 0, -8)
  c.list:SetWidth(W - 60)
  c.list:SetJustifyH("LEFT")
  c.yes = SmallButton(c, "Destroy them", 120, function()
    local done, left = DestroyMarked()
    if left == 0 then c:Hide() end
    RefreshMarks()
  end, nil, 24)
  c.yes:SetPoint("BOTTOMLEFT", 14, 14)
  c.no = SmallButton(c, "Cancel", 90, function() c:Hide() end, nil, 24)
  c.no:SetPoint("LEFT", c.yes, "RIGHT", 8, 0)
  w.confirm = c

  local help = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  help:SetPoint("BOTTOMLEFT", 20, 16)
  help:SetWidth(LIST_W)
  help:SetJustifyH("LEFT")
  help:SetText("Ctrl + Alt + right-click any item to mark it. /bp sell and /bp destroy work too.")
  marksWindow = w
  return w
end

function RefreshMarks()
  local w = marksWindow
  if not (w and w:IsShown()) then return end
  local inBags = {}
  for _, kind in ipairs({ "sell", "destroy" }) do
    for _, e in ipairs(MarkedInBags(kind)) do inBags[e.id] = (inBags[e.id] or 0) + e.count end
  end
  for _, sec in ipairs({ w.sell, w.destroy }) do
    -- what's sitting in your To vendor / To destroy areas right now
    local list, seen = {}, {}
    for _, e in ipairs(MarkedInBags(sec.kind)) do
      if not seen[e.id] then seen[e.id] = true; list[#list + 1] = { id = e.id, name = ItemName(e.id) } end
    end
    table.sort(list, function(a, b)
      local ba, bb = inBags[a.id] and 1 or 0, inBags[b.id] and 1 or 0
      if ba ~= bb then return ba > bb end -- the ones in your bags first
      return a.name < b.name
    end)
    sec.offset = math.min(sec.offset, math.max(0, #list - ROWS))
    for i, row in ipairs(sec.rows) do
      local e = list[i + sec.offset]
      row.id = e and e.id
      row:SetShown(e ~= nil)
      if e then
        row.icon:SetTexture(ItemIcon(e.id))
        row.name:SetText(e.name)
        row.count:SetText(inBags[e.id] and ("x" .. inBags[e.id] .. " in bags") or "")
      end
    end
    sec.empty:SetShown(#list == 0)
    local here = 0
    for _, e in ipairs(list) do if inBags[e.id] then here = here + 1 end end
    local more = #list > ROWS and ("  |cff999999(scroll for " .. (#list - ROWS) .. " more)|r") or ""
    sec.info:SetText(#list .. " kinds of items in your " .. (sec.kind == "sell" and "To vendor" or "To destroy") .. " area" .. more)
  end
  local copper, stacks, unsellable = SellValue()
  local toDestroy = #MarkedInBags("destroy")
  if merchantOpen then
    local parts = {}
    if stacks > 0 then parts[#parts + 1] = "sell " .. stacks .. " for " .. MoneyText(copper) end
    if toDestroy > 0 then parts[#parts + 1] = "destroy " .. toDestroy end
    w.vendorLine:SetText(#parts > 0 and ("At a vendor: " .. table.concat(parts, ", ") .. "?") or "At a vendor: your vendor areas are empty.")
  else
    w.vendorLine:SetText(stacks > 0 and ("Your sell list is worth " .. MoneyText(copper) .. " right now.") or "")
  end
  w.sellNow:SetEnabled(merchantOpen and stacks > 0)
  w.sellNow:SetText(stacks > 0 and ("Sell (" .. stacks .. ")") or "Sell")
  w.destroyNow:SetEnabled(toDestroy > 0)
  w.destroyNow:SetText(toDestroy > 0 and ("Destroy (" .. toDestroy .. ")") or "Destroy")
  w.askRow:Refresh()
  if unsellable > 0 then
    w.sell.info:SetText(w.sell.info:GetText() .. "  |cffff8080" .. unsellable .. " can't be sold|r")
  end
  local c = w.confirm
  if c:IsShown() then
    local names = {}
    for _, e in ipairs(MarkedInBags("destroy")) do
      if #names < 12 then names[#names + 1] = ItemName(e.id) .. (e.count > 1 and (" x" .. e.count) or "") end
    end
    if toDestroy > 12 then names[#names + 1] = "...and " .. (toDestroy - 12) .. " more" end
    c.text:SetText("|cffff5555Destroy " .. toDestroy .. " stack" .. (toDestroy == 1 and "" or "s") .. " from your bags?|r This can't be undone.")
    c.list:SetText(table.concat(names, "\n"))
    if toDestroy == 0 then c:Hide() end
  end
end
ns.RefreshMarks = RefreshMarks

function ToggleMarks()
  if not NeedModule("Marks") then return end
  local w = marksWindow or BuildMarks()
  w:SetShown(not w:IsShown())
end
ns.ToggleMarks = ToggleMarks

-- At a vendor: open next to it when something marked is in your bags
function ns.OnMerchantMarks(open)
  local w = marksWindow
  if open then
    if not (Settings().vendorAsk and ModuleOn("Marks") and (#MarkedInBags("sell") > 0 or #MarkedInBags("destroy") > 0)) then
      if w and w:IsShown() then RefreshMarks() end
      return
    end
    w = w or BuildMarks()
    if not w:IsShown() then
      openedByVendor = true
      w:ClearAllPoints()
      if MerchantFrame then w:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 8, 0) else w:SetPoint("CENTER") end
      w:Show()
    end
    RefreshMarks()
  elseif w and w:IsShown() then
    if openedByVendor then w:Hide() else RefreshMarks() end
  end
end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Marks.lua"] = VERSION
