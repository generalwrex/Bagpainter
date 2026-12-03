-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Theme.lua
-- Classic and Modern looks: colors, square buttons, window art.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

------------------------------------------------------------------------
-- Themes: Classic (the game's own frames, gold) and Modern (flat slate
-- panels, square buttons, blue accent). Everything themed registers here,
-- so switching changes it all at once.
------------------------------------------------------------------------
PALETTES = {
  classic = {
    background = { 0.05, 0.05, 0.06, 1 },
    title      = { 1, 0.82, 0 },
    section    = { 1, 0.82, 0 },
    line       = { 1, 0.82, 0 },
    strip      = { 0, 0, 0, 0.35 },
    edge       = { 1, 0.82, 0 },          -- active tabs
    edgeOff    = { 0.35, 0.35, 0.35 },
    tabBg      = { 0, 0, 0, 0.8 },
    bar        = { 0.25, 0.45, 0.85 },
    stripe     = { 0.45, 0.32, 0.12, 0.18 },
  },
  modern = {
    background = { 0.08, 0.09, 0.11, 1 },
    title      = { 0.95, 0.96, 0.98 },
    section    = { 0.55, 0.75, 1 },
    line       = { 0.3, 0.62, 1 },
    strip      = { 0.11, 0.12, 0.15, 1 },
    edge       = { 0.3, 0.62, 1 },
    edgeOff    = { 0.24, 0.27, 0.33 },
    tabBg      = { 0.11, 0.12, 0.15, 1 },
    bar        = { 0.3, 0.62, 1 },
    stripe     = { 1, 1, 1, 0.035 },
    headerTint = { 0.3, 0.38, 0.52 },
    headerText = { 0.55, 0.75, 1 },
    border     = { 0.24, 0.27, 0.33 },
    flat       = true,
    square     = {
      button = { 0.15, 0.17, 0.21, 1 }, hover = { 0.21, 0.25, 0.32, 1 }, edge = { 0.3, 0.34, 0.41, 1 },
      accent = { 0.3, 0.62, 1, 1 }, input = { 0.05, 0.06, 0.08, 1 },
    },
  },
}

function Palette() return PALETTES[db and Settings().theme] or PALETTES.classic end
ns.Palette = Palette

themed = { windows = {}, sections = {}, strips = {}, tabs = {}, bases = {}, roots = {}, bars = {}, headers = {}, stripes = {} }

function ColorTex(texture, c, alpha)
  if texture and texture.SetColorTexture then texture:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1) end
end

-- Thin 1px border shown in place of the game's frame art (Modern)
function FlatBorder(frame)
  if rawget(frame, "skFlatBorder") then return frame.skFlatBorder end
  local border = CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
  border:SetAllPoints()
  border:SetFrameLevel((frame:GetFrameLevel() or 1) + 1)
  if border.SetBackdrop then border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }) end
  border:EnableMouse(false)
  frame.skFlatBorder = border
  return border
end

-- Square buttons for Modern: the game's art is hidden (alpha), a flat square shows
squared = setmetatable({}, { __mode = "k" })

function SquareParts(control)
  local parts = rawget(control, "skSquare")
  if parts then return parts end
  local art = {}
  for _, region in ipairs({ control:GetRegions() }) do
    if region.GetObjectType and region:GetObjectType() == "Texture" then art[#art + 1] = region end
  end
  local bg = control:CreateTexture(nil, "BACKGROUND", nil, -7)
  bg:SetAllPoints()
  local edge = CreateFrame("Frame", nil, control, BackdropTemplateMixin and "BackdropTemplate" or nil)
  edge:SetAllPoints()
  if edge.SetBackdrop then edge:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }) end
  edge:EnableMouse(false)
  parts = { bg = bg, edge = edge, art = art }
  control.skSquare = parts
  local function Rest()
    local sq = Palette().square
    if not (sq and squared[control]) then return end
    ColorTex(parts.bg, sq.button)
    parts.edge:SetBackdropBorderColor(sq.edge[1], sq.edge[2], sq.edge[3], 1)
  end
  parts.rest = Rest
  control:HookScript("OnEnter", function(self)
    local sq = Palette().square
    if sq and squared[self] and (not self.IsEnabled or self:IsEnabled()) then
      ColorTex(parts.bg, sq.hover)
      parts.edge:SetBackdropBorderColor(sq.accent[1], sq.accent[2], sq.accent[3], 1)
    end
  end)
  control:HookScript("OnLeave", Rest)
  control:HookScript("OnMouseDown", function(self)
    local sq = Palette().square
    if sq and squared[self] then ColorTex(parts.bg, sq.input) end
  end)
  control:HookScript("OnMouseUp", function(self)
    local sq = Palette().square
    if sq and squared[self] then
      if self:IsMouseOver() then ColorTex(parts.bg, sq.hover) else Rest() end
    end
  end)
  return parts
end

-- Text buttons only (the game's panel buttons, whichever form this client
-- draws them in: a normal texture or Left/Middle/Right pieces). Not check
-- boxes, icon buttons, tabs or rows.
function Squarable(control)
  if not (control.GetObjectType and control:GetObjectType() == "Button") then return false end
  if rawget(control, "skNoSquare") then return false end
  if rawget(control, "LeftActive") or rawget(control, "LeftDisabled") or rawget(control, "Icon") or rawget(control, "icon") then
    return false
  end
  local text = control.GetFontString and control:GetFontString()
  return text ~= nil and ((control.GetNormalTexture and control:GetNormalTexture() ~= nil)
    or rawget(control, "Left") ~= nil or rawget(control, "Middle") ~= nil)
end

function SkinControl(control, sq)
  if not (sq or squared[control]) or not Squarable(control) then return end
  local parts = SquareParts(control)
  for _, piece in ipairs(parts.art) do piece:SetAlpha(sq and 0 or 1) end
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    local t = control[getter] and control[getter](control)
    if t and t.SetAlpha then t:SetAlpha(sq and 0 or 1) end
  end
  parts.bg:SetShown(sq and true or false)
  parts.edge:SetShown(sq and true or false)
  squared[control] = sq and true or nil
  if sq then parts.rest() end
  if control.SetNormalFontObject then
    if sq then
      if not rawget(control, "skFont") then control.skFont = control:GetNormalFontObject() or GameFontNormal end
      control:SetNormalFontObject(GameFontHighlight)
    elseif rawget(control, "skFont") then
      control:SetNormalFontObject(control.skFont)
    end
  end
end

function SkinControls(frame, sq, depth)
  depth = depth or 0
  if depth > 8 or not (frame and frame.GetChildren) then return end
  for _, child in ipairs({ frame:GetChildren() }) do
    if type(child) == "table" then
      SkinControl(child, sq)
      SkinControls(child, sq, depth + 1)
    end
  end
end

-- The game's window art: shown in Classic, hidden (thin border instead) in Modern
function SkinWindow(frame)
  local pal = Palette()
  for _, key in ipairs({ "NineSlice", "TopTileStreaks", "Bg", "Inset" }) do
    local piece = rawget(frame, key)
    if type(piece) == "table" and piece.SetShown then piece:SetShown(not pal.flat) end
  end
  local border = FlatBorder(frame)
  border:SetShown(pal.flat and true or false)
  if pal.border and border.SetBackdropBorderColor then
    border:SetBackdropBorderColor(pal.border[1], pal.border[2], pal.border[3], 1)
  end
  local container = rawget(frame, "TitleContainer")
  local title = (type(container) == "table" and rawget(container, "TitleText")) or rawget(frame, "TitleText") or rawget(frame, "skTitle")
  if type(title) == "table" and title.SetTextColor then title:SetTextColor(pal.title[1], pal.title[2], pal.title[3]) end
end

-- Our own backdrop panels (the painting panel, the item list): Classic = dark with the gold
-- tooltip edge, Modern = flat slate with a thin border
themed.panels = themed.panels or {}
function SkinPanel(frame)
  if not frame.SetBackdrop then return end
  local pal = Palette()
  if pal.flat then
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    frame:SetBackdropColor(pal.background[1], pal.background[2], pal.background[3], frame.solid and 1 or 0.97)
    local c = pal.border or pal.edgeOff
    frame:SetBackdropBorderColor(c[1], c[2], c[3], 1)
  else
    -- the game's own window look: gray stone inside, the gold dialog edge around it
    frame:SetBackdrop({ bgFile = "Interface\\FrameGeneral\\UI-Background-Rock", tile = true, tileSize = 256,
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 24,
      insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    frame:SetBackdropColor(1, 1, 1, 1)
    frame:SetBackdropBorderColor(1, 1, 1, 1)
  end
end

function ApplyTheme()
  local pal = Palette()
  for frame in pairs(themed.panels) do Safely("theme panel", SkinPanel, frame) end
  for frame in pairs(themed.windows) do Safely("theme window", SkinWindow, frame) end
  for base in pairs(themed.bases) do ColorTex(base, pal.background) end
  for _, sec in pairs(themed.sections) do
    sec.fs:SetTextColor(pal.section[1], pal.section[2], pal.section[3])
    local c = pal.line
    sec.line:SetColorTexture(c[1], c[2], c[3], 0.35)
    if sec.line.SetGradient and CreateColor then
      pcall(sec.line.SetGradient, sec.line, "HORIZONTAL", CreateColor(c[1], c[2], c[3], 0.5), CreateColor(c[1], c[2], c[3], 0))
    end
  end
  for strip in pairs(themed.strips) do ColorTex(strip, pal.strip) end
  for bar in pairs(themed.bars) do bar:SetStatusBarColor(pal.bar[1], pal.bar[2], pal.bar[3]) end
  for stripe in pairs(themed.stripes) do ColorTex(stripe, pal.stripe) end
  for header in pairs(themed.headers) do
    -- Classic: the game's bronze art untouched. Modern: tinted slate.
    for _, region in ipairs({ header:GetRegions() }) do
      if region ~= rawget(header, "skPlain") and region.GetObjectType and region:GetObjectType() == "Texture" then
        if region.SetDesaturated then region:SetDesaturated(pal.headerTint and true or false) end
        local t = pal.headerTint
        region:SetVertexColor(t and t[1] or 1, t and t[2] or 1, t and t[3] or 1)
      end
    end
    local title = rawget(header, "Title")
    local c = pal.headerText or { 1, 1, 1 }
    if type(title) == "table" then title:SetTextColor(c[1], c[2], c[3]) end
  end
  for tab, on in pairs(themed.tabs) do
    if tab.SetBackdropColor then tab:SetBackdropColor(pal.tabBg[1], pal.tabBg[2], pal.tabBg[3], pal.tabBg[4]) end
    local active = type(on) == "function" and on() or on == true
    local c = active and pal.edge or pal.edgeOff
    if tab.SetBackdropBorderColor then tab:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
  end
  for root in pairs(themed.roots) do Safely("theme controls", SkinControls, root, pal.square) end
  -- Buttons on the game's own windows (Get Mats on the profession window) always keep the
  -- game's Classic look, whatever theme our windows use
  if ns.ApplyBackground then ns.ApplyBackground() end
  if button and button.skTint then button:skTint(button:GetChecked()) end
end
ns.ApplyTheme = ApplyTheme

ns.stamps = ns.stamps or {}
ns.stamps["UI/Theme.lua"] = VERSION
