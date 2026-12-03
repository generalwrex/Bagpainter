-- Bag Painter by generalwrex. Created 2026-12-02.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/ColorPicker.lua
-- Our own color picker (Classic or Modern like our other windows, in front of the painting panel):
-- the color wheel and brightness bar, ready-made swatches, a hex box, before / now. The color shows
-- live while you pick; Cancel or Escape puts the old one back.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local W, H = 312, 300
local picker
local EXTRA_SWATCHES = { { 1, 1, 1 }, { 0.85, 0.2, 0.2 }, { 0.15, 0.35, 0.85 }, { 0.15, 0.6, 0.3 } }

local function Hex(r, g, b)
  return ("%02X%02X%02X"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local function Swatch(parent, size)
  local s = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  s:SetSize(size, size)
  if s.SetBackdrop then
    s:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    s:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
  end
  s.tex = s:CreateTexture(nil, "ARTWORK")
  s.tex:SetPoint("TOPLEFT", 2, -2)
  s.tex:SetPoint("BOTTOMRIGHT", -2, 2)
  local hl = s:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.25)
  return s
end

local function Build()
  local w = CreateFrame("Frame", "BagpainterColorPicker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  w:SetSize(W, H)
  w:SetPoint("CENTER", 0, 60)
  TopWindow(w)
  w:EnableMouse(true)
  w:SetMovable(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", w.StopMovingOrSizing)
  w:SetClampedToScreen(true)
  w.solid = true -- sits over the painting panel: nothing may show through
  themed.panels[w] = true
  themed.roots[w] = true
  SkinPanel(w)
  CloseOnEscape(w)
  tinsert(UISpecialFrames, "BagpainterColorPicker")
  w:Hide()

  w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  w.title:SetPoint("TOPLEFT", 14, -12)
  w.title:SetWidth(W - 28)
  w.title:SetJustifyH("LEFT")
  w.title:SetWordWrap(false)

  local function Changed(r, g, b, from)
    w.r, w.g, w.b = r, g, b
    w.now.tex:SetColorTexture(r, g, b)
    if from ~= "hex" and not w.hex:HasFocus() then w.hex:SetText(Hex(r, g, b)) end
    if from ~= "wheel" and w.wheel then
      w.setting = true
      w.wheel:SetColorRGB(r, g, b)
      w.setting = nil
    end
    if w.onChange then Safely("color", w.onChange, r, g, b) end
  end
  w.Changed = Changed

  -- the color wheel and its brightness bar (the game's color select widget, drawn by the client)
  local ok, cs = pcall(CreateFrame, "ColorSelect", nil, w)
  if ok and cs and cs.SetColorWheelTexture then
    cs:SetSize(160, 136)
    cs:SetPoint("TOPLEFT", 14, -36)
    local wheel = cs:CreateTexture(nil, "ARTWORK")
    wheel:SetSize(128, 128)
    wheel:SetPoint("TOPLEFT", 0, -4)
    cs:SetColorWheelTexture(wheel)
    local thumb = cs:CreateTexture(nil, "OVERLAY")
    thumb:SetTexture("Interface\\Buttons\\UI-ColorPicker-Buttons")
    thumb:SetTexCoord(0, 0.15625, 0, 0.625)
    thumb:SetSize(10, 10)
    cs:SetColorWheelThumbTexture(thumb)
    local value = cs:CreateTexture(nil, "ARTWORK")
    value:SetSize(18, 128)
    value:SetPoint("LEFT", wheel, "RIGHT", 12, 0)
    cs:SetColorValueTexture(value)
    local vthumb = cs:CreateTexture(nil, "OVERLAY")
    vthumb:SetTexture("Interface\\Buttons\\UI-ColorPicker-Buttons")
    vthumb:SetTexCoord(0.25, 1, 0.875, 0)
    vthumb:SetSize(32, 10)
    cs:SetColorValueThumbTexture(vthumb)
    cs:SetScript("OnColorSelect", function(self)
      if w.setting then return end
      local r, g, b = self:GetColorRGB()
      Changed(r, g, b, "wheel")
    end)
    w.wheel = cs
  end

  -- before / now, and the hex box (right column)
  local x = 190
  local before = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  before:SetPoint("TOPLEFT", x, -40)
  before:SetText("Before")
  w.old = Swatch(w, 44)
  w.old:SetPoint("TOPLEFT", before, "BOTTOMLEFT", 0, -3)
  w.old:SetScript("OnClick", function() Changed(w.r0, w.g0, w.b0) end)
  w.old:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Click to go back to this one")
    GameTooltip:Show()
  end)
  w.old:SetScript("OnLeave", GameTooltip_Hide)
  local nowLabel = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  nowLabel:SetPoint("TOPLEFT", x + 56, -40)
  nowLabel:SetText("Now")
  w.now = Swatch(w, 44)
  w.now:SetPoint("TOPLEFT", nowLabel, "BOTTOMLEFT", 0, -3)
  w.now:EnableMouse(false)

  local hexLabel = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hexLabel:SetPoint("TOPLEFT", w.old, "BOTTOMLEFT", 0, -14)
  hexLabel:SetText("Hex")
  local hex = CreateFrame("EditBox", nil, w, "InputBoxTemplate")
  hex:SetSize(84, 20)
  hex:SetPoint("TOPLEFT", hexLabel, "BOTTOMLEFT", 6, -2)
  hex:SetAutoFocus(false)
  hex:SetMaxLetters(7)
  hex:SetScript("OnTextChanged", function(self, user)
    if not user then return end
    local t = (self:GetText() or ""):gsub("#", "")
    if #t == 6 and t:match("^%x+$") then
      Changed(tonumber(t:sub(1, 2), 16) / 255, tonumber(t:sub(3, 4), 16) / 255, tonumber(t:sub(5, 6), 16) / 255, "hex")
    end
  end)
  hex:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  hex:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  w.hex = hex

  -- ready-made colors (the area colors first)
  local list = {}
  for _, c in ipairs(ZONE_COLORS) do list[#list + 1] = c end
  for _, c in ipairs(EXTRA_SWATCHES) do list[#list + 1] = c end
  local per = 7
  local swLabel = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  swLabel:SetPoint("TOPLEFT", 14, -184)
  swLabel:SetText("Quick picks")
  for i, c in ipairs(list) do
    local s = Swatch(w, 22)
    s.tex:SetColorTexture(c[1], c[2], c[3])
    s:SetPoint("TOPLEFT", swLabel, "BOTTOMLEFT", ((i - 1) % per) * 26, -4 - math.floor((i - 1) / per) * 26)
    s:SetScript("OnClick", function() Changed(c[1], c[2], c[3]) end)
  end

  -- OK / Cancel
  w.cancel = SmallButton(w, CANCEL or "Cancel", 80, function() w:Hide() end, nil, 22)
  w.cancel:SetPoint("BOTTOMRIGHT", -12, 12)
  w.ok = SmallButton(w, OKAY or "Okay", 80, function()
    w.accepted = true
    w:Hide()
  end, nil, 22)
  w.ok:SetPoint("RIGHT", w.cancel, "LEFT", -6, 0)
  -- closing any way but Okay (Cancel, Escape, opening another one) puts the old color back
  w:SetScript("OnHide", function(self)
    if not self.accepted and self.onCancel then Safely("color", self.onCancel) end
    self.onChange, self.onCancel, self.accepted = nil, nil, nil
  end)
  if ApplyTheme then Safely("theme", ApplyTheme) end
  picker = w
  return w
end

---opts = { title, r, g, b, onChange(r, g, b) (live while picking), onCancel() }
function ShowColorPicker(opts)
  local w = picker or Build()
  if w:IsShown() then w:Hide() end -- the one before it gets its old color back
  w.title:SetText(opts.title or "Pick a color")
  w.r0, w.g0, w.b0 = opts.r or 1, opts.g or 1, opts.b or 1
  w.old.tex:SetColorTexture(w.r0, w.g0, w.b0)
  w.accepted = nil
  w.onChange = nil -- no live update for the starting color
  w.Changed(w.r0, w.g0, w.b0)
  w.onChange, w.onCancel = opts.onChange, opts.onCancel
  w:Show()
  w:Raise()
  return w
end

function ColorPickerWindow() return picker end

ns.stamps = ns.stamps or {}
ns.stamps["UI/ColorPicker.lua"] = VERSION
