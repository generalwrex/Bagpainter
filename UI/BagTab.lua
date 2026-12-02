-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/BagTab.lua
-- A tab off the side of your bag window (whatever draws it: the game's combined bag or single
-- bags, Bagnon...). Click it to paint your bags. The window is found the way painting finds bag
-- slots: the one holding your backpack's slot buttons. Setting bagTab. Also the slot hover
-- info (setting slotTips).

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local tab, window

-- the outermost frame under UIParent: the bag window itself
local function Outer(f)
  local p = f
  for _ = 1, 20 do
    local parent = p:GetParent()
    if not parent or parent == UIParent then break end
    p = parent
  end
  return p
end

-- the window holding a shown backpack slot (bag 0)
local function FindBagWindow()
  local combined = _G.ContainerFrameCombinedBags
  if combined and combined:IsShown() then return combined end
  local f = EnumerateFrames()
  while f do
    if not rawget(f, "skOverlay") then
      local ok, vis = pcall(function() return f:IsVisible() and f:IsObjectType("Button") end)
      if ok and vis then
        local okB, bag = pcall(ButtonBagSlot, f)
        if okB and bag == 0 then return Outer(f) end
      end
    end
    f = EnumerateFrames(f)
  end
end

local function MakeTab()
  local b = CreateFrame("Button", "BagpainterBagTab", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetSize(36, 36)
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    b:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
    b:SetBackdropBorderColor(1, 0.82, 0, 1)
  end
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 5, -5)
  icon:SetPoint("BOTTOMRIGHT", -5, 5)
  icon:SetTexture(ICON)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(icon)
  hl:SetColorTexture(1, 1, 1, 0.15)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(_, mouse)
    Safely("bag tab", function()
      if mouse == "RightButton" then OpenOptions() else ToggleBagPaint() end
    end)
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Bag Painter")
    GameTooltip:AddLine("Click: paint my bags", 1, 1, 1)
    GameTooltip:AddLine("Right-click: options", 1, 1, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", GameTooltip_Hide)
  b:Hide()
  return b
end

---Put the tab beside your open bag window (or hide it).
function UpdateBagTab()
  if not (db and Settings().bagTab) then
    if tab then tab:Hide() end
    return
  end
  if not (window and window:IsVisible()) then window = FindBagWindow() end
  if not window then
    if tab then tab:Hide() end
    return
  end
  tab = tab or MakeTab()
  -- a child of the window: it hides and moves with it
  tab:SetParent(window)
  tab:SetFrameStrata(window:GetFrameStrata())
  tab:SetFrameLevel((window:GetFrameLevel() or 1) + 10)
  tab:ClearAllPoints()
  tab:SetPoint("TOPLEFT", window, "TOPRIGHT", -2, -48)
  tab:Show()
end
ns.UpdateBagTab = UpdateBagTab

------------------------------------------------------------------------
-- Hovering a bag slot (setting slotTips): its area and pin, also on empty slots (which have no
-- tooltip of their own). Not while painting: the paint overlay has its own tooltip.
------------------------------------------------------------------------
local hooked = setmetatable({}, { __mode = "k" })
local function SlotTip(self)
  if not (db and Settings().slotTips) or (BagPainting and BagPainting()) then return end
  local ok, bag, slot = pcall(ButtonBagSlot, self)
  if not (ok and bag) then return end
  local place = PlaceOf(bag)
  if not place then return end
  local l = Layout()
  local key = SlotKey(place, slot)
  local z = l.slots[key] and ZoneByID(l.slots[key], l)
  local pin = l.pins[key]
  if not (z or pin) then return end
  local own = GameTooltip:IsShown() and GameTooltip:GetOwner() == self
  if not own then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Bag Painter")
  end
  if z then
    local r, g, b = ZoneColor(z)
    GameTooltip:AddLine((own and "Bag Painter area: " or "Area: ") .. ZoneLabel(z), r, g, b)
  end
  if pin then GameTooltip:AddLine("Saved for " .. ItemName(pin), 1, 0.82, 0) end
  GameTooltip:Show()
end
local function SlotTipGone(self)
  if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
end

-- every bag and bank slot button on screen gets the hover hook once
local lastHook = 0
local function HookSlots()
  if GetTime() - lastHook < 1 then return end
  lastHook = GetTime()
  local f = EnumerateFrames()
  while f do
    if not hooked[f] and not rawget(f, "skOverlay") then
      local ok, bag = pcall(function() return f:IsObjectType("Button") and ButtonBagSlot(f) end)
      if ok and bag then
        hooked[f] = true
        f:HookScript("OnEnter", function(self) Safely("slot tip", SlotTip, self) end)
        f:HookScript("OnLeave", SlotTipGone)
      end
    end
    f = EnumerateFrames(f)
  end
end

-- when your bags open (the game's bag functions; bag addons call them too)
local function Soon()
  C_Timer.After(0.3, function()
    Safely("bag tab", UpdateBagTab)
    Safely("slot tips", HookSlots)
  end)
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("BANKFRAME_OPENED")
ev:SetScript("OnEvent", function() C_Timer.After(0.5, function() Safely("slot tips", HookSlots) end) end)
for _, name in ipairs({ "OpenAllBags", "ToggleAllBags", "OpenBackpack", "ToggleBackpack", "OpenBag", "ToggleBag" }) do
  if type(_G[name]) == "function" then hooksecurefunc(name, Soon) end
end

ns.stamps = ns.stamps or {}
ns.stamps["UI/BagTab.lua"] = VERSION
