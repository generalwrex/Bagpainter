-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Bug.lua
-- /bp bug: a copyable report for CurseForge comments.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

------------------------------------------------------------------------
-- Bug report: copy box for a CurseForge comment
------------------------------------------------------------------------
function BugReportText()
  local lines = {}
  local function Add(t) lines[#lines + 1] = t end
  local build, buildNumber, _, interface = GetBuildInfo()
  Add("What I was doing: ")
  Add("")
  Add(("Bag Painter %s · game %s (%s, interface %s) · %s"):format(VERSION, build or "?", buildNumber or "?",
    tostring(interface or "?"), GetLocale and GetLocale() or "?"))
  local l = Layout and Layout()
  local slots, pins = 0, 0
  for _ in pairs(l and l.slots or {}) do slots = slots + 1 end
  for _ in pairs(l and l.pins or {}) do pins = pins + 1 end
  Add(("Areas %d · painted slots %d · pins %d · layout %s · bag addon %s · bank open %s"):format(
    l and #l.zones or 0, slots, pins, (l and l.on) and "on" or "off", (BagAddonName and BagAddonName()) or "game bags", tostring(bankOpen)))
  Add("Tradekeeper: " .. ((C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Tradekeeper")) and "loaded" or "not loaded"))
  local keys = {}
  for k, v in pairs(db) do if type(v) ~= "table" then keys[#keys + 1] = k .. "=" .. tostring(v) end end
  table.sort(keys)
  Add("Settings: " .. table.concat(keys, ", "))
  local loaded = {}
  if C_AddOns and C_AddOns.GetNumAddOns then
    for i = 1, C_AddOns.GetNumAddOns() do
      local name = C_AddOns.GetAddOnInfo(i)
      if name and name ~= ADDON and C_AddOns.IsAddOnLoaded(i) then loaded[#loaded + 1] = name end
    end
  end
  table.sort(loaded)
  local shown = {}
  for i = 1, math.min(#loaded, 25) do shown[i] = loaded[i] end
  Add(("Other addons (%d): %s%s"):format(#loaded, #shown > 0 and table.concat(shown, ", ") or "none",
    #loaded > 25 and (", +%d more"):format(#loaded - 25) or ""))
  local errors = db.errors or {}
  if #errors == 0 then
    Add("Errors: none caught")
  else
    Add(("Errors (last %d of %d):"):format(math.min(#errors, 5), #errors))
    for i = math.max(1, #errors - 4), #errors do
      local e = errors[i]
      Add(("- %s %s: %s"):format(date("%m-%d %H:%M", e.at or 0), tostring(e.where), tostring(e.error):sub(1, 220)))
    end
  end
  return table.concat(lines, "\n")
end

-- A window with text to copy (bug reports, /bp paintinfo): Ctrl+A, Ctrl+C
function ShowCopyBox(titleText, hintText, text)
  if not bugWindow then
    local w = CreateFrame("Frame", "BagpainterBugWindow", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    w:SetSize(520, 340)
    w:SetPoint("CENTER")
    TopWindow(w)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", w.StartMoving)
    w:SetScript("OnDragStop", w.StopMovingOrSizing)
    if w.SetBackdrop then
      w:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    w.title = w:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    w.title:SetPoint("TOP", 0, -14)
    w.hint = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    w.hint:SetPoint("TOP", w.title, "BOTTOM", 0, -4)
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    local scroll = CreateFrame("ScrollFrame", nil, w, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -62)
    scroll:SetPoint("BOTTOMRIGHT", -36, 18)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetWidth(460)
    box:SetScript("OnEscapePressed", function() w:Hide() end)
    scroll:SetScrollChild(box)
    w.box = box
    tinsert(UISpecialFrames, "BagpainterBugWindow")
    bugWindow = w
    themed.roots[w] = true
    Safely("theme controls", SkinControls, w, Palette().square)
  end
  bugWindow.title:SetText(titleText)
  bugWindow.hint:SetText(hintText)
  bugWindow.box:SetText(text)
  bugWindow:Show()
  bugWindow.box:SetFocus()
  bugWindow.box:HighlightText()
end

function ShowBugReport()
  ShowCopyBox("Bag Painter Bug Report", "Write what you were doing on the first line, then Ctrl+A, Ctrl+C.\nPaste it in #bugs on our Discord (/bp discord) or a GitHub issue.", BugReportText())
end

-- /bp discord (also /bp links): where to get help, ready to copy
DISCORD = "https://discord.gg/FcyJtQF74K"
function ShowLinks()
  ShowCopyBox("Bag Painter Links", "Click in the box, Ctrl+A, Ctrl+C, then paste it in your browser.", table.concat({
    "Discord (help and chat, Bag Painter has its own #help and #bugs):",
    DISCORD,
    "",
    "Bug reports on GitHub:",
    "https://github.com/generalwrex/Bagpainter/issues",
    "",
    "CurseForge:",
    "https://www.curseforge.com/wow/addons/bagpainter",
  }, "\n"))
end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Bug.lua"] = VERSION
