-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Setup.lua
-- First open: Simple or Advanced painting, then a few everyday choices, then the tour of the
-- painting panel (opens your bags and the panel, so you learn it on your real bags).
-- /bp setup runs it again. Settings().setupDone once you've been through it (closing it counts).

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local W, H = 460, 420
local setupWindow

local function BigChoice(parent, title, text, onClick)
  local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  b:SetSize(196, 140)
  if b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    b:SetBackdropColor(0.1, 0.1, 0.12, 0.9)
    b:SetBackdropBorderColor(1, 0.82, 0, 0.9)
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
  hl:SetColorTexture(1, 0.82, 0, 0.12)
  b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  b.title:SetPoint("TOP", 0, -12)
  b.title:SetText(title)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("TOPLEFT", 12, -40)
  b.text:SetWidth(172)
  b.text:SetJustifyH("LEFT")
  b.text:SetText(text)
  b:SetScript("OnClick", function() Safely("setup", onClick) end)
  return b
end

local function Finish(tour)
  Settings().setupDone = true
  if setupWindow then setupWindow:Hide() end
  if not tour then return end
  -- the tour runs on your real bags: open them, start painting, then walk the panel
  if not BagPainting() then StartBagPaint() end
  C_Timer.After(0.6, function() Safely("tour", StartPaintTour) end)
end

local function BuildSetup()
  local ok, w = pcall(CreateFrame, "Frame", "BagpainterSetup", UIParent, "PortraitFrameTemplate")
  if not (ok and w) then
    w = CreateFrame("Frame", "BagpainterSetup", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if w.SetBackdrop then
      w:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  if w.SetTitle then w:SetTitle("Welcome to Bag Painter") end
  if w.SetPortraitToAsset then w:SetPortraitToAsset(ICON)
  elseif w.SetPortraitTextureRaw then w:SetPortraitTextureRaw(ICON) end
  w:SetSize(W, H)
  w:SetPoint("CENTER", 0, 60)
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
  w:HookScript("OnShow", function() Safely("theme", ApplyTheme) end)
  -- closing it any way counts as done (the defaults stay)
  w:HookScript("OnHide", function() Settings().setupDone = true end)

  -- Page 1: Simple or Advanced painting
  local p1 = CreateFrame("Frame", nil, w)
  p1:SetPoint("TOPLEFT", 0, -56)
  p1:SetPoint("BOTTOMRIGHT", 0, 0)
  local hello = p1:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  hello:SetPoint("TOPLEFT", 24, -8)
  hello:SetWidth(W - 48)
  hello:SetJustifyH("LEFT")
  hello:SetText("Bag Painter lets you paint where things go, right on your bags and bank, and keeps them there.\n\nHow much do you want to see while you paint?")
  local simple = BigChoice(p1, "Simple", "The basics: make an area, pick it, click or drag over your slots. A brush for one slot and one for a whole bag.\n\nSwitch any time on the panel.", function()
    Settings().paintAdvanced = false; w.ShowPage(2)
  end)
  simple:SetPoint("TOPLEFT", 24, -100)
  local adv = BigChoice(p1, "Advanced", "Everything: row, column, pin and move brushes, A-Z areas, how the layout behaves at the bank, copying a layout from another character.", function()
    Settings().paintAdvanced = true; w.ShowPage(2)
  end)
  adv:SetPoint("TOPRIGHT", -24, -100)
  w.simpleChoice, w.advancedChoice = simple, adv

  -- Page 2: a few choices
  local p2 = CreateFrame("Frame", nil, w)
  p2:SetPoint("TOPLEFT", 0, -56)
  p2:SetPoint("BOTTOMRIGHT", 0, 0)
  local head = p2:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  head:SetPoint("TOPLEFT", 24, -8)
  head:SetWidth(W - 48)
  head:SetJustifyH("LEFT")
  head:SetText("A few choices (all of them are in /bp options later):")
  local rows = {}
  local function Row(key, label, tip)
    local r = ToggleRow(p2, key, label, tip)
    r:SetWidth(W - 48)
    r:SetPoint("TOPLEFT", 24, -36 - #rows * (ROW_H + 4))
    rows[#rows + 1] = r
    return r
  end
  local own = Row(nil, "Just for this character", "On: these settings are only for this character. Off: every character shares them (you can change this in /bp options).")
  own.get = OwnSettings
  own.set = function() SetOwnSettings(not OwnSettings()); w.RefreshPage2() end
  Row("autoTidyLoot", "Tidy after looting", "New things in your bags (loot, mail, things you buy) go to their painted spot a moment later.")
  Row("autoTidyBags", "Tidy when I open my bags", "Opening your bags puts things where you painted them.")
  Row("autoTidyBank", "Tidy at the bank", "Opening the bank puts things where you painted them, in the bank and in your bags.")
  Row("tidyAfterCleanup", "Clean Up Bags runs Tidy", "After the game's Clean Up Bags, your painted areas and pinned items go back.")
  Row("vendorAsk", "Vendor list at vendors", "What's in your To vendor and To destroy areas gets offered at any vendor. Nothing happens until you click.")
  local mm = Row("minimapButton", "Minimap button", "Click: paint your bags. Shift-click: the grid. Right-click: options.")
  mm.set = function() Settings().minimapButton = not Settings().minimapButton; if ns.UpdateMinimapButton then Safely("minimap button", ns.UpdateMinimapButton) end end
  local themeLabel = p2:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  themeLabel:SetPoint("TOPLEFT", 24, -36 - #rows * (ROW_H + 4) - 10)
  themeLabel:SetText("Look")
  w.themeButtons = {}
  for i, t in ipairs({ { "classic", "Classic" }, { "modern", "Modern" } }) do
    local b = SmallButton(p2, t[2], 100, function()
      Settings().theme = t[1]
      Safely("theme", ApplyTheme)
      w.RefreshPage2()
    end)
    b:SetPoint("LEFT", themeLabel, "RIGHT", 16 + (i - 1) * 104, 0)
    b.key, b.label = t[1], t[2]
    w.themeButtons[i] = b
  end
  local back = SmallButton(p2, "Back", 80, function() w.ShowPage(1) end, nil, 24)
  back:SetPoint("BOTTOMLEFT", 24, 20)
  local start = SmallButton(p2, "Show me how", 130, function() Finish(true) end, function(t)
    t:AddLine("Show me how")
    t:AddLine("Opens your bags and the painting panel and walks you through it (a minute). The ? on the panel runs it again.", 1, 1, 1, true)
  end, 24)
  start:SetPoint("BOTTOMRIGHT", -24, 20)
  local skip = SmallButton(p2, "Skip the tour", 110, function() Finish(false) end, nil, 24)
  skip:SetPoint("RIGHT", start, "LEFT", -6, 0)
  w.tourButton, w.skipButton = start, skip

  function w.RefreshPage2()
    for _, r in ipairs(rows) do r:Refresh() end
    for _, b in ipairs(w.themeButtons) do
      local on = (Settings().theme or "classic") == b.key
      if on then b:LockHighlight() else b:UnlockHighlight() end
      b:SetText((on and "> " or "") .. b.label)
    end
  end
  function w.ShowPage(n)
    p1:SetShown(n == 1)
    p2:SetShown(n == 2)
    if n == 2 then w.RefreshPage2() end
  end
  w.page1, w.page2 = p1, p2
  w.ShowPage(1)
  tinsert(UISpecialFrames, "BagpainterSetup")
  setupWindow = w
  return w
end

function ShowSetup()
  if InCombatLockdown() then return Print("After combat.") end
  local w = setupWindow or BuildSetup()
  w.ShowPage(1)
  w:Show()
end
function SetupWindow() return setupWindow end

-- First time on this account: after login settles, and after Tradekeeper's own setup if it's up
function MaybeShowSetup()
  if Settings().setupDone then return end
  local function Try()
    Safely("setup", function()
      if Settings().setupDone then return end
      local tk = _G.TradekeeperSetup
      if InCombatLockdown() or (tk and tk:IsShown()) then return C_Timer.After(2, Try) end
      ShowSetup()
    end)
  end
  C_Timer.After(4, Try)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() if db then Safely("setup", MaybeShowSetup) end end)

ns.stamps = ns.stamps or {}
ns.stamps["UI/Setup.lua"] = VERSION
