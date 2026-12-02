-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Minimap.lua
-- The minimap button: click paints your bags, Shift-click opens the grid, right-click opens
-- Options, drag moves it around the minimap. Setting minimapButton; where it sits is Settings().minimapAngle.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local button

-- From the minimap's center to just outside its edge, whatever its size
-- (Forever's minimap is the big modern one, not the old 140 px one)
local function Radius()
  local width = Minimap:GetWidth() or 140
  if width <= 0 then width = 140 end
  return width / 2 + 5
end

local function Place()
  local angle = math.rad(Settings().minimapAngle or 200)
  local radius = Radius()
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function Create()
  button = CreateFrame("Button", "BagpainterMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local background = button:CreateTexture(nil, "BACKGROUND")
  background:SetSize(20, 20)
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetPoint("TOPLEFT", 7, -5)
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(17, 17)
  icon:SetTexture(ICON)
  icon:SetPoint("TOPLEFT", 7, -6)
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetPoint("TOPLEFT")

  button:SetScript("OnClick", function(_, mouse)
    Safely("minimap button", function()
      if mouse == "RightButton" then OpenOptions()
      elseif IsShiftKeyDown() then ToggleLayout()
      else ToggleBagPaint() end
    end)
  end)
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local scale = Minimap:GetEffectiveScale()
      local cx, cy = GetCursorPosition()
      Settings().minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
      Place()
    end)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Bag Painter")
    GameTooltip:AddLine("Click: paint my bags", 1, 1, 1)
    GameTooltip:AddLine("Shift-click: the grid", 1, 1, 1)
    GameTooltip:AddLine("Right-click: options", 1, 1, 1)
    GameTooltip:AddLine("Drag: move it", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", GameTooltip_Hide)
  -- stay on the edge when the minimap changes size (other addons, the game's own setting)
  Minimap:HookScript("OnSizeChanged", function() if button then Safely("minimap button", Place) end end)
end

function UpdateMinimapButton()
  if not (Minimap and db) then return end
  if not button then
    if not Settings().minimapButton then return end
    Create()
  end
  Place()
  button:SetShown(Settings().minimapButton and true or false)
end
ns.UpdateMinimapButton = UpdateMinimapButton

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() Safely("minimap button", UpdateMinimapButton) end)

ns.stamps = ns.stamps or {}
ns.stamps["UI/Minimap.lua"] = VERSION
