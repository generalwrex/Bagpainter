-- Bag Painter by generalwrex. Created 2026-12-06.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/About.lua
-- The About window (/bp about): version, who made it, the links to copy, what your
-- bags look like to Bag Painter, and what's loaded (to spot a stale or half-updated copy).
-- Drag it anywhere; the spot is saved (db.aboutSpot), /bp about reset puts it back.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

FILE_COUNT = 29 -- .lua files in Bagpainter.toc (not counting Libs); update when files are added

local aboutWindow
local WIDTH = 400

local LINKS = {
  { "Discord (help and chat, #help and #bugs):", function() return DISCORD end },
  { "Bug reports on GitHub:", function() return "https://github.com/generalwrex/Bagpainter/issues" end },
  { "CurseForge:", function() return "https://www.curseforge.com/wow/addons/bagpainter" end },
}

local function Gold(t) return "|cffffd100" .. t .. "|r" end
local function White(t) return "|cffffffff" .. tostring(t) .. "|r" end

local function Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

-- The top block: name, version, author, and whether a newer copy is out
function AboutHeadText()
  local lines = {
    IconTag(16) .. " " .. Gold("Bag Painter") .. " " .. White(VERSION),
    "by " .. White(AUTHOR),
  }
  local newest = NewestVersionHeard and NewestVersionHeard()
  if newest then
    lines[#lines + 1] = "|cff40ff40A newer version is out: " .. newest .. ". Grab it from CurseForge.|r"
  else
    lines[#lines + 1] = "|cff999999You have the newest version heard so far.|r"
  end
  return table.concat(lines, "\n")
end

-- Your bags as Bag Painter sees them, and what's loaded
function AboutInfoText()
  local lines = {}
  local function Add(t) lines[#lines + 1] = t end
  local l = Layout and Try(Layout)
  Add(Gold("This character"))
  Add(("  Areas %s, painted slots %s, pins %s, layout %s"):format(
    White(l and l.zones and #l.zones or 0), White(Count(l and l.slots)), White(Count(l and l.pins)),
    (l and l.on) and "|cff40ff40on|r" or "|cffff8040off|r"))
  Add("  Settings: " .. White(OwnSettings() and "this character's own" or "shared by all your characters"))
  Add("  Bag addon: " .. White((BagAddonName and Try(BagAddonName)) or "the game's bags"))
  local tk = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Tradekeeper")
  Add("  Tradekeeper: " .. White(tk and "loaded (its mats areas show up here)" or "not loaded"))
  if ShareOn and ShareOn() then
    local others = SharedLayouts and Try(SharedLayouts)
    local mine = MySharedLayouts and Try(MySharedLayouts)
    Add(("  Shared layouts: %s from other players, %s of yours"):format(White(others and #others or 0), White(mine and #mine or 0)))
  else
    Add("  Shared layouts: " .. White("off"))
  end
  if GuildKey and Try(GuildKey) then
    local g = GuildLayout and Try(GuildLayout)
    Add(("  Guild bank layout: %s areas%s%s"):format(White(g and g.zones and #g.zones or 0),
      (CanPaintGuild and Try(CanPaintGuild)) and ", you can paint it" or "",
      (g and g.locked) and ", locked by the GM" or ""))
  end

  Add(" ")
  Add(Gold("Under the hood"))
  local build, buildNumber, _, interface = GetBuildInfo()
  Add(("  Game %s (%s), interface %s, %s"):format(White(build or "?"), buildNumber or "?", tostring(interface or "?"),
    GetLocale and GetLocale() or "?"))
  local stamps, stale = ns.stamps or {}, {}
  for path, v in pairs(stamps) do
    if v ~= VERSION then stale[#stale + 1] = path .. " (" .. tostring(v) .. ")" end
  end
  table.sort(stale)
  local n = Count(stamps)
  local filesOk = n >= FILE_COUNT and #stale == 0
  Add(("  Files loaded: %s%d/%d|r"):format(filesOk and "|cff40ff40" or "|cffff4040", n, FILE_COUNT))
  if #stale > 0 then
    Add("  |cffff4040Old files (reinstall Bag Painter): " .. table.concat(stale, ", ") .. "|r")
  elseif n < FILE_COUNT then
    Add("  |cffff4040Some files didn't load: reinstall Bag Painter, then /reload.|r")
  end
  local MS = _G.MortarStack
  if MS and MS.List then
    local mods = {}
    for _, m in ipairs(MS:List()) do mods[#mods + 1] = m.name .. " " .. tostring(m.version) end
    Add("  MortarStack: " .. White(#mods > 0 and table.concat(mods, ", ") or "none"))
  end
  local errors = db and db.errors or {}
  Add("  Errors caught: " .. (#errors > 0 and ("|cffff8040" .. #errors .. "|r (/bp bug)") or White("none")))
  return table.concat(lines, "\n")
end

-- A box you can copy from (click, Ctrl+C); typing doesn't change it
local function CopyField(parent, getText)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(WIDTH - 60, 20)
  box:SetAutoFocus(false)
  box:SetFontObject("ChatFontNormal")
  local function Reset(self) self:SetText(getText() or ""); self:SetCursorPosition(0) end
  box:SetScript("OnTextChanged", function(self, user) if user then Reset(self); self:HighlightText() end end)
  box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  box:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box.Reset = Reset
  Reset(box)
  return box
end

local function PlaceAbout(w)
  w:ClearAllPoints()
  local s = db and db.aboutSpot
  if type(s) == "table" and s[1] then
    w:SetPoint(s[1], UIParent, s[2] or s[1], s[3] or 0, s[4] or 0)
  else
    w:SetPoint("CENTER")
  end
end

local function BuildAbout()
  local ok, w = pcall(CreateFrame, "Frame", "BagpainterAbout", UIParent, "PortraitFrameTemplate")
  if not (ok and w) then
    w = CreateFrame("Frame", "BagpainterAbout", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if w.SetBackdrop then
      w:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  if w.SetTitle then w:SetTitle("About Bag Painter") end
  if w.SetPortraitToAsset then w:SetPortraitToAsset(ICON)
  elseif w.SetPortraitTextureRaw then w:SetPortraitTextureRaw(ICON) end
  w:SetSize(WIDTH, 520)
  PlaceAbout(w)
  TopWindow(w)
  w:SetMovable(true)
  w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    if db and p then db.aboutSpot = { p, rp, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  w:SetClampedToScreen(true)
  w:Hide()
  local base = w:CreateTexture(nil, "BACKGROUND", nil, -7)
  base:SetPoint("TOPLEFT", 2, -2)
  base:SetPoint("BOTTOMRIGHT", -2, 2)
  themed.bases[base] = true
  themed.windows[w] = true
  themed.roots[w] = true

  local head = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  head:SetPoint("TOPLEFT", 24, -68)
  head:SetWidth(WIDTH - 48)
  head:SetJustifyH("LEFT")
  head:SetSpacing(4)
  w.head = head

  local linksHeader = SectionHeader(w, "Help and links")
  linksHeader:SetPoint("TOPLEFT", head, "BOTTOMLEFT", -4, -12)
  local prev = linksHeader
  w.links = {}
  for _, link in ipairs(LINKS) do
    local label = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", prev == linksHeader and 4 or -6, -6)
    label:SetText(link[1])
    local box = CopyField(w, link[2])
    box:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 6, -2)
    w.links[#w.links + 1] = box
    prev = box
  end
  local copyHint = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  copyHint:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", -6, -4)
  copyHint:SetText("Click a link, Ctrl+C, paste it in your browser.")

  local infoHeader = SectionHeader(w, "Your setup")
  infoHeader:SetPoint("TOPLEFT", copyHint, "BOTTOMLEFT", -4, -12)
  local info = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  info:SetPoint("TOPLEFT", infoHeader, "BOTTOMLEFT", 4, -6)
  info:SetWidth(WIDTH - 48)
  info:SetJustifyH("LEFT")
  info:SetSpacing(3)
  w.info = info

  local bug = SmallButton(w, "Bug report", 110, function() ShowBugReport() end, function(t)
    t:AddLine("Bug report")
    t:AddLine("A report to copy: your version, game, other addons and the last errors. Paste it in #bugs on the Discord or a GitHub issue.", 1, 1, 1, true)
  end)
  bug:SetPoint("BOTTOMLEFT", 20, 16)
  local settings = SmallButton(w, "Settings", 110, function() w:Hide(); OpenOptions() end)
  settings:SetPoint("LEFT", bug, "RIGHT", 4, 0)
  local commands = SmallButton(w, "Commands", 110, function()
    PrintHelp()
  end, function(t)
    t:AddLine("Commands")
    t:AddLine("Lists every /bp command in chat.", 1, 1, 1, true)
  end)
  commands:SetPoint("LEFT", settings, "RIGHT", 4, 0)

  w:SetScript("OnShow", function(self)
    Safely("about", function()
      ApplyTheme()
      self.head:SetText(AboutHeadText())
      self.info:SetText(AboutInfoText())
      for _, box in ipairs(self.links) do box:Reset() end
      -- head + links block (~170) + info + buttons
      local h = 68 + (self.head:GetStringHeight() or 50) + 190 + (self.info:GetStringHeight() or 200) + 60
      self:SetHeight(math.max(420, math.floor(h + 0.5)))
    end)
  end)
  tinsert(UISpecialFrames, "BagpainterAbout")
  aboutWindow = w
end

function ToggleAbout()
  if not aboutWindow then BuildAbout() end
  aboutWindow:SetShown(not aboutWindow:IsShown())
end

function ResetAboutSpot()
  if db then db.aboutSpot = nil end
  if aboutWindow then PlaceAbout(aboutWindow) end
  Print("About window moved back to the middle.")
end
ns.ToggleAbout = ToggleAbout

ns.stamps = ns.stamps or {}
ns.stamps["UI/About.lua"] = VERSION
