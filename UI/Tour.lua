-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Tour.lua
-- The tour: opens the menu and points at its parts one by one (a gold frame around the
-- part, a note beside it, Back / Next). Advanced steps only show in Advanced mode.
-- /bp tour, Settings > Show me around, or the end of the setup.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local callout, glow
local step, steps = 0, nil

local function FirstShownTab()
  for _, t in ipairs(popout and popout.profTabs or {}) do if t:IsShown() then return t end end
end

-- The Layout window, opened for the steps that point inside it (closed again after them).
local function LayoutPart(key)
  return function()
    local w = LayoutWindow and LayoutWindow()
    if not w then return nil end
    if key then return w[key] end
    return w
  end
end
local function OpenLayout()
  local w = LayoutWindow and LayoutWindow()
  if not (w and w:IsShown()) and ToggleLayout then ToggleLayout() end
end

-- Every step: title, text, target (what the gold frame goes around), advanced (only in
-- Advanced mode), layout (opens the Layout window first). Anything unusual Bag Painter does
-- belongs here, so nobody has to find it by accident.
TOUR_STEPS = {} -- (Bag Painter only has the painting panel's tour)

-- The painting panel's own tour (the ? on the panel)
local function PanelPart(key, index)
  return function()
    local b = _G.BagpainterBagPaintBanner
    if not b then return nil end
    if not key then return b end
    local part = b[key]
    if index and type(part) == "table" then part = part[index] end
    return part
  end
end
PAINT_TOUR_STEPS = {
  { title = "Paint my bags", paint = true, target = PanelPart(),
    text = "This panel paints where things go, right on your open bags (and the bank's when it's open). Your bags work as usual underneath." },
  { title = "Areas", paint = true, target = PanelPart("chips", 1),
    text = "Click an area to paint with it. Right-click one for everything about it: what goes here, rename, color, its item list, delete." },
  { title = "New area", paint = true, target = PanelPart("newChip"),
    text = "Make an area and pick what goes in it: a profession's mats, cloth, herbs, metal, potions, food, scrolls, gear, gray junk, your own list, or keep it clear for loot." },
  { title = "This area", advanced = true, paint = true, target = PanelPart("areaRow"),
    text = "The picked area: its name, what goes in it, the items on its list (those go here first), A-Z order, and Delete." },
  { title = "Area color", advanced = true, paint = true, target = PanelPart("colorBtn"),
    text = "The swatch picks any color for the area you're painting with." },
  { title = "Learn my bags", paint = true, target = PanelPart("learn"),
    text = "Already sorted? Learn my bags paints them the way they are now (nothing moves), or pick a ready-made layout. Undo is in there too." },
  { title = "Painting", simple = true, paint = true, target = PanelPart("help"),
    text = "Pick an area, then click or drag over slots. Double-click a slot to clear it. Right-click a slot or an area for everything else." },
  { title = "Simple or Advanced", paint = true, target = PanelPart("modeBtn"),
    text = "Simple: your areas, Learn my bags, Tidy, nothing else. Advanced adds the brushes, area names and lists, A-Z, the layout switches, the grid and Copy from." },
  { title = "Paint or Delete", advanced = true, paint = true, target = PanelPart("modePaint"),
    text = "Paint mode paints the slots you click or drag over. Delete mode clears them (or unpins, with the Pin brush)." },
  { title = "Brushes", advanced = true, paint = true, target = PanelPart("brushes", 1),
    text = "The shape you paint with: one slot, a row, a column, or a whole bag. Pin keeps one item in one exact slot." },
  { title = "Move", advanced = true, paint = true, target = PanelPart("brushes", 6),
    text = "Move lets you move items like normal. Wherever you drop one, it's pinned there and stays." },
  { title = "Right-click", advanced = true, paint = true, target = PanelPart("desc"),
    text = "Right-click any slot for more: paint it as an area (or a new one), a new area just for that item, put the item on a list or keep it out, pin it, clear the slot or the whole bag." },
  { title = "How it behaves", advanced = true, paint = true, target = PanelPart("toggles", 1),
    text = "Use this layout turns it all on or off. Rearrange on sorts also moves what's already in your bags. Full: use free slots says what happens when an area fills up." },
  { title = "Use the grid", advanced = true, paint = true, target = PanelPart("grid"),
    text = "Our own bag to paint on: pick any of your bags or the bank's along its top, even when they're closed." },
  { title = "Tidy", paint = true, target = PanelPart("tidy"),
    text = "Tidy puts things where you painted them now. It also happens by itself when you loot, open your bags or visit the bank (Options)." },
  { title = "Done", paint = true, target = PanelPart("done"),
    text = "Done (or Esc) stops painting. Tidy, Clean Up Bags and every sort at the bank put things where you painted them." },
}

local function ActiveSteps()
  local list = {}
  for _, s in ipairs(TOUR_STEPS) do
    if not (s.advanced and IsSimple()) then list[#list + 1] = s end
  end
  return list
end

local function Build()
  -- plain gold lines + a faint fill, pulsing (a backdrop border didn't show in game)
  glow = CreateFrame("Frame", "BagpainterTourGlow", UIParent)
  glow:SetFrameStrata("FULLSCREEN_DIALOG")
  glow:EnableMouse(false)
  local fill = glow:CreateTexture(nil, "BACKGROUND")
  fill:SetAllPoints()
  fill:SetColorTexture(1, 0.82, 0, 0.12)
  local function Edge(p1, p2, w, h)
    local t = glow:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(1, 0.82, 0, 1)
    t:SetPoint(p1); t:SetPoint(p2)
    if w then t:SetWidth(w) else t:SetHeight(h) end
  end
  Edge("TOPLEFT", "TOPRIGHT", nil, 2)
  Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
  Edge("TOPLEFT", "BOTTOMLEFT", 2)
  Edge("TOPRIGHT", "BOTTOMRIGHT", 2)
  local ag = glow.CreateAnimationGroup and glow:CreateAnimationGroup()
  local a = type(ag) == "table" and ag.CreateAnimation and ag:CreateAnimation("Alpha")
  if type(a) == "table" then
    ag:SetLooping("BOUNCE")
    a:SetFromAlpha(1); a:SetToAlpha(0.35); a:SetDuration(0.7)
    glow:SetScript("OnShow", function() ag:Play() end)
    glow:SetScript("OnHide", function() ag:Stop() end)
  end
  glow:Hide()

  local c = CreateFrame("Frame", "BagpainterTour", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  c:SetSize(280, 150)
  c:SetFrameStrata("FULLSCREEN_DIALOG")
  c:SetClampedToScreen(true)
  c:EnableMouse(true)
  if c.SetBackdrop then
    c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    c:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
    c:SetBackdropBorderColor(1, 0.82, 0, 1)
  end
  c:Hide()
  c.count = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  c.count:SetPoint("TOPRIGHT", -12, -10)
  c.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  c.title:SetPoint("TOPLEFT", 12, -10)
  c.title:SetWidth(200)
  c.title:SetJustifyH("LEFT")
  c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.text:SetPoint("TOPLEFT", 12, -30)
  c.text:SetWidth(256)
  c.text:SetJustifyH("LEFT")
  c.back = SmallButton(c, "Back", 64, function() ShowStep(step - 1) end, nil, 20)
  c.back:SetPoint("BOTTOMLEFT", 10, 10)
  c.next = SmallButton(c, "Next", 64, function() ShowStep(step + 1) end, nil, 20)
  c.next:SetPoint("BOTTOMRIGHT", -10, 10)
  c.close = SmallButton(c, "Close", 64, function() EndTour() end, nil, 20)
  c.close:SetPoint("RIGHT", c.next, "LEFT", -4, 0)
  c:EnableKeyboard(true)
  if c.SetPropagateKeyboardInput then c:SetPropagateKeyboardInput(true) end
  c:SetScript("OnKeyDown", function(self, key)
    if key == "ESCAPE" then
      if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
      EndTour()
      C_Timer.After(0, function() if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end end)
    end
  end)
  callout = c
end

function ShowStep(n)
  steps = steps or ActiveSteps()
  if n < 1 then n = 1 end
  if n > #steps then return EndTour() end
  step = n
  local s = steps[n]
  -- Layout steps open its window; leaving them closes it again (if the tour opened it).
  if s.layout then
    local lw = LayoutWindow and LayoutWindow()
    if not (lw and lw:IsShown()) then
      OpenLayout()
      callout.openedLayout = true
    end
  elseif callout.openedLayout then
    callout.openedLayout = nil
    local lw = LayoutWindow and LayoutWindow()
    if lw and lw:IsShown() then lw:Hide() end
  end
  local target = s.target and s.target()
  if target and not (target.IsShown and target:IsShown()) then target = nil end
  callout.title:SetText(s.title)
  callout.text:SetText(s.text)
  callout.count:SetText(n .. " / " .. #steps)
  callout.back:SetEnabled(n > 1)
  callout.next:SetText(n == #steps and "Done" or "Next")
  callout:ClearAllPoints()
  glow:ClearAllPoints()
  if target then
    glow:SetPoint("TOPLEFT", target, "TOPLEFT", -6, 6)
    glow:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 6, -6)
    glow:Show()
    -- beside the menu (its right side), level with the part
    if s.paint and _G.BagpainterBagPaintBanner then
      -- under the painting panel, drawn above it
      local b = _G.BagpainterBagPaintBanner
      callout:SetPoint("TOP", b, "BOTTOM", 0, -12)
      callout:SetFrameLevel((b:GetFrameLevel() or 1) + 40)
      glow:SetFrameLevel((b:GetFrameLevel() or 1) + 40)
    elseif target == popout then
      callout:SetPoint("TOPLEFT", popout, "TOPRIGHT", 12, 0)
    elseif s.layout and LayoutWindow and LayoutWindow() then
      -- beside the Layout window, level with the part
      local lw = LayoutWindow()
      local top, wtop = target:GetTop(), lw:GetTop()
      callout:SetPoint("TOPLEFT", lw, "TOPRIGHT", 12, (top and wtop) and (top - wtop + 10) or 0)
    else
      local top, ptop = target:GetTop(), popout:GetTop()
      callout:SetPoint("TOPLEFT", popout, "TOPRIGHT", 12, (top and ptop) and (top - ptop + 10) or 0)
    end
  else
    glow:Hide()
    if popout and popout:IsShown() then callout:SetPoint("TOPLEFT", popout, "TOPRIGHT", 12, 0)
    else callout:SetPoint("CENTER") end
  end
  callout:Show()
end

function StartTour() return StartPaintTour() end

function StartPaintTour()
  if InCombatLockdown() then return Print("After combat.") end
  if not callout then Build() end
  -- Simple painting only tours what Simple shows
  local adv = Settings().paintAdvanced and true or false
  steps = {}
  for _, s in ipairs(PAINT_TOUR_STEPS) do
    if not ((s.advanced and not adv) or (s.simple and adv)) then steps[#steps + 1] = s end
  end
  ShowStep(1)
end

function EndTour()
  Settings().tourSeen = true
  if callout and callout.openedLayout then
    callout.openedLayout = nil
    local lw = LayoutWindow and LayoutWindow()
    if lw and lw:IsShown() then lw:Hide() end
  end
  if callout then callout:Hide() end
  if glow then glow:Hide() end
  steps, step = nil, 0
end

function TourStep() return step, steps and #steps or 0 end

---Is there a step with this title (in any mode)?
function TourHas(title)
  for _, s in ipairs(TOUR_STEPS) do if s.title == title then return true end end
  return false
end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Tour.lua"] = VERSION
