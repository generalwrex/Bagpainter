-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Widgets.lua
-- Shared controls: buttons, hold-to-repeat, section headers, toggle rows, icon buttons.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

INNER = 360
COL_W = 178
ROW_H = 18

-- Pop-ups that sit over another window of ours: Escape closes the top one first (the game's own
-- Escape list would close the window underneath). Other keys pass through to the game. In combat
-- the propagation can't change, so Escape falls back to the game's list there.
function CloseOnEscape(frame)
  if not (frame and frame.EnableKeyboard and frame.SetPropagateKeyboardInput) then return end
  frame:EnableKeyboard(true)
  if not InCombatLockdown() then frame:SetPropagateKeyboardInput(true) end
  frame:HookScript("OnShow", function(self)
    if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
  end)
  frame:SetScript("OnKeyDown", function(self, key)
    if InCombatLockdown() then return end
    if key == "ESCAPE" then
      self:SetPropagateKeyboardInput(false)
      self:Hide()
    else
      self:SetPropagateKeyboardInput(true)
    end
  end)
end

function SmallButton(parent, text, width, onClick, tip, height)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, height or 22)
  b:SetText(text)
  if onClick then b:SetScript("OnClick", function(...) Safely("button " .. text, onClick, ...) end) end
  if tip then
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      tip(GameTooltip)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
  end
  return b
end

-- A button with an icon and a label: [icon] Label. Its width fits the label.
function LabelButton(parent, icon, text, onClick, tip, height)
  local b = SmallButton(parent, text, 60, onClick, tip, height or 22)
  local ic = b:CreateTexture(nil, "OVERLAY")
  ic:SetTexture(icon)
  ic:SetSize(16, 16)
  ic:SetPoint("LEFT", 6, 0)
  ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.labelIcon = ic -- not .icon: the theme treats buttons with .icon as icon-only and leaves them Classic
  local fs = b.GetFontString and b:GetFontString()
  if fs and fs.ClearAllPoints then
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", ic, "RIGHT", 5, 0)
  end
  local w = (fs and fs.GetStringWidth and fs:GetStringWidth()) or 0
  if type(w) ~= "number" or w <= 0 then w = #text * 6 end
  b:SetWidth(math.max(60, math.floor(w + 6 + 16 + 5 + 10)))
  return b
end

-- Press: step once. Hold: keep stepping after a short pause, faster the longer you hold.
function HoldRepeat(b, step)
  local ticker, started
  local function Stop()
    if ticker then ticker:Cancel(); ticker = nil end
    started = nil
  end
  b:SetScript("OnMouseDown", function(self, mouse)
    if mouse ~= "LeftButton" or (self.IsEnabled and not self:IsEnabled()) then return end
    Safely("hold step", step)
    Stop()
    started = GetTime()
    local count = 0
    ticker = C_Timer.NewTicker(0.05, function()
      local held = GetTime() - (started or GetTime())
      if held < 0.4 then return end
      count = count + 1
      local every = held > 1.5 and 1 or 2      -- faster after a second and a half
      if count % every == 0 then Safely("hold step", step) end
    end)
  end)
  b:SetScript("OnMouseUp", Stop)
  b:SetScript("OnHide", Stop)
  b:HookScript("OnLeave", Stop)
end

-- Bronze section plate like "General" on the character window (game template when it exists)
function SectionHeader(parent, text)
  local ok, header = pcall(CreateFrame, "Frame", nil, parent, "CharacterStatFrameCategoryTemplate")
  if ok and header and type(rawget(header, "Title")) == "table" then
    header.Title:SetText(text)
  else
    header = CreateFrame("Frame", nil, parent)
    local background = header:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.35, 0.22, 0.08, 0.85)
    header.skPlain = background
    local title = header:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("CENTER", 0, 0)
    title:SetText(text)
    header.Title = title
  end
  header:SetSize(INNER, 22)
  themed.headers[header] = true
  return header
end

-- A toggle as a striped "Label ...... on" row; click it to flip
-- One of our own windows: on the dialog layer, but as its own block, so two of ours never
-- end up mixed together (bits of one showing through the other). Opening or clicking it
-- brings the whole window to the front.
function TopWindow(w, strata)
  w:SetFrameStrata(strata or "DIALOG")
  if w.SetToplevel then w:SetToplevel(true) end
  w:HookScript("OnShow", function(self) if self.Raise then self:Raise() end end)
end

function ToggleRow(parent, key, label, tip, onChange)
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(COL_W, ROW_H)
  local stripe = row:CreateTexture(nil, "BACKGROUND")
  stripe:SetAllPoints()
  themed.stripes[stripe] = true
  row.stripe = stripe
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.08)
  row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  row.label:SetPoint("LEFT", 6, 0)
  row.label:SetText(label)
  row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.value:SetPoint("RIGHT", -6, 0)
  row.value:SetJustifyH("RIGHT")
  function row:Refresh()
    local on
    if self.get then on = self.get() else on = Settings()[key] end
    self.value:SetText(on and "|cff40ff40on|r" or "|cff808080off|r")
  end
  row:SetScript("OnClick", function(self)
    Safely("toggle " .. label, function()
      if self.locked and self.locked() then return end
      if self.set then self.set() else local c = Settings(); c[key] = not c[key] end
      if onChange then onChange() end
      self:Refresh()
    end)
  end)
  if tip then
    row:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(label)
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      if self.perProfNote then GameTooltip:AddLine(self.perProfNote(), 0.25, 1, 0.25, true) end
      if self.locked and self.locked() then
        GameTooltip:AddLine("Just looking: you don't have this profession on this character", 1, 0.5, 0.25, true)
      else
        GameTooltip:AddLine("Click to turn " .. ((self.get and self.get() or (not self.get and Settings()[key])) and "off" or "on"), 0.6, 0.6, 0.6)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end
  return row
end

function IconButton(parent, size, texture, onClick, tipFn, active)
  local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetSize(size, size)
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
  end
  themed.tabs[b] = active
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 3, -3)
  icon:SetPoint("BOTTOMRIGHT", -3, 3)
  icon:SetTexture(texture)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.icon = icon
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(icon)
  hl:SetColorTexture(1, 1, 1, 0.12)
  if onClick then b:SetScript("OnClick", function(...) Safely("icon button", onClick, ...) end) end
  if tipFn then
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      tipFn(GameTooltip)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
  end
  return b
end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Widgets.lua"] = VERSION
