-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Options.lua
-- The settings window (/bp options): striped rows, theme, and buttons into the painter.
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

local settingsWindow

local OPTIONS = {
  { "autoTidyLoot", "Tidy after looting", "New things in your bags (loot, mail, things you buy) go to their painted spot a moment later. Never in combat or while you paint." },
  { "autoTidyBags", "Tidy when you open your bags", "Opening your bags puts things where you painted them." },
  { "autoTidyBank", "Tidy at the bank", "Opening the bank puts things where you painted them, in the bank and in your bags." },
  { "paintAdvanced", "Advanced painting", "Off (Simple): the painting panel shows just your areas, Learn my bags and Tidy. On: every brush, area names and lists, A-Z, the layout switches, the grid and Copy from. The panel has the same switch." },
  { "share", "Share layouts", "The Layouts window's Shared tab: see the bag layouts other players share (guild, group and everyone on your faction), vote on them, and share yours. Off: nothing is sent or received." },
  { "learnLootJunk", "Learn: loot lands in junk", "Learn my bags makes the first 8 empty slots, where new loot shows up, your gray junk area. Tidy then takes anything that isn't junk to its own spot." },
  { "tidyAfterCleanup", "Clean Up Bags runs Tidy", "After the game's Clean Up Bags (or the bank's), Tidy puts your painted areas and pinned items back. Only with your layout on." },
  { "moduleMarks", "Vendor areas", "To vendor and To destroy areas, and the vendor list at vendors. Off: those area types and the list go away." },
  { "vendorAsk", "Vendor list at vendors", "At a vendor, when your To vendor / To destroy areas have something in them, the vendor list opens beside it. Nothing happens until you click." },
  { "bagCategories", "Areas as BetterBags categories", "Bag addons that organize themselves (BetterBags) don't have slots to paint, so each of your areas becomes a category there instead." },
  { "bagTab", "Tab beside my bags", "A Bag Painter tab off the side of your bag window (the game's bags, Bagnon...). Click: paint your bags. Right-click: options." },
  { "slotTips", "Area on slot tooltips", "Hovering a bag or bank slot shows its Bag Painter area and pin, empty slots too." },
  { "minimapButton", "Minimap button", "Click: paint your bags. Shift-click: the grid. Right-click: these options. Drag it around the minimap." },
  { "showErrors", "Errors in chat", "Also mention errors in chat. They're always saved for /bp bug." },
}

local function Build()
  local ok, w = pcall(CreateFrame, "Frame", "BagpainterSettings", UIParent, "PortraitFrameTemplate")
  if not (ok and w) then
    w = CreateFrame("Frame", "BagpainterSettings", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if w.SetBackdrop then
      w:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  if w.SetTitle then w:SetTitle("Bag Painter Settings") end
  if w.SetPortraitToAsset then w:SetPortraitToAsset(ICON)
  elseif w.SetPortraitTextureRaw then w:SetPortraitTextureRaw(ICON) end
  w:SetSize(440, 590)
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
  w:HookScript("OnShow", function() Safely("theme", ApplyTheme) end)
  tinsert(UISpecialFrames, "BagpainterSettings")

  -- shared settings, or this character's own (off: every character uses the same ones)
  local rows = {}
  local own = ToggleRow(w, nil, "This character's own settings",
    "On: everything below is just for this character (it starts as a copy of the shared settings). Off: every character shares the same settings. Layouts are always per character.",
    function() for _, r in ipairs(rows) do r:Refresh() end; if w.RefreshTheme then w.RefreshTheme() end end)
  own.get = OwnSettings
  own.set = function() SetOwnSettings(not OwnSettings()) end
  own:SetWidth(392)
  own:SetPoint("TOPLEFT", 24, -70)
  rows[#rows + 1] = own
  local prev = own
  for _, o in ipairs(OPTIONS) do
    local row = ToggleRow(w, o[1], o[2], o[3], function()
      if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
      if ns.UpdateMinimapButton then Safely("minimap button", ns.UpdateMinimapButton) end
      if ns.UpdateBagTab then Safely("bag tab", ns.UpdateBagTab) end
    end)
    row:SetWidth(392)
    row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, prev == own and -8 or -2)
    rows[#rows + 1] = row
    prev = row
  end
  w:HookScript("OnShow", function() for _, r in ipairs(rows) do r:Refresh() end end)

  -- Theme
  local themeLabel = w:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  themeLabel:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 2, -16)
  themeLabel:SetText("Theme")
  local themeButtons = {}
  local function RefreshThemeButtons()
    for key, b in pairs(themeButtons) do
      if Settings().theme == key then b:LockHighlight() else b:UnlockHighlight() end
      b:SetText((Settings().theme == key and "> " or "") .. b.label)
    end
  end
  for i, t in ipairs({ { "classic", "Classic" }, { "modern", "Modern" } }) do
    local b = SmallButton(w, t[2], 100, function()
      Settings().theme = t[1]
      Safely("theme", ApplyTheme)
      RefreshThemeButtons()
    end)
    b.label = t[2]
    b:SetPoint("LEFT", themeLabel, "RIGHT", 12 + (i - 1) * 104, 0)
    themeButtons[t[1]] = b
  end
  w:HookScript("OnShow", function() Safely("settings theme", RefreshThemeButtons) end)
  w.RefreshTheme = RefreshThemeButtons

  -- Into the painter
  local paint = SmallButton(w, "Paint my bags", 120, function() w:Hide(); StartBagPaint() end)
  paint:SetPoint("TOPLEFT", themeLabel, "BOTTOMLEFT", -2, -16)
  local grid = SmallButton(w, "The grid", 120, function() w:Hide(); ToggleLayout() end)
  grid:SetPoint("LEFT", paint, "RIGHT", 4, 0)
  local tour = SmallButton(w, "Show me around", 120, function()
    w:Hide()
    if not BagPainting() then StartBagPaint() end
    C_Timer.After(0.3, function() Safely("tour", StartPaintTour) end)
  end)
  tour:SetPoint("LEFT", grid, "RIGHT", 4, 0)
  local setup = SmallButton(w, "Setup again", 120, function() w:Hide(); ShowSetup() end, function(t)
    t:AddLine("Setup again")
    t:AddLine("The first-open setup: Simple or Advanced painting, auto tidy, the minimap button, the look, then the tour.", 1, 1, 1, true)
  end)
  setup:SetPoint("TOPLEFT", paint, "BOTTOMLEFT", 0, -6)
  local about = SmallButton(w, "About", 120, function() w:Hide(); ToggleAbout() end, function(t)
    t:AddLine("About Bag Painter")
    t:AddLine("Version, the Discord and other links to copy, your setup and what's loaded.", 1, 1, 1, true)
  end)
  about:SetPoint("LEFT", setup, "RIGHT", 4, 0)

  local help = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  help:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", 24, 16)
  help:SetText("Commands: /bp help")
  settingsWindow = w
end

function OpenOptions()
  if not settingsWindow then Build() end
  settingsWindow:SetShown(not settingsWindow:IsShown())
end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Options.lua"] = VERSION
