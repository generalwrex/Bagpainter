-- Bag Painter by generalwrex. Created 2026-12-02.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: UI/Layouts.lua
-- The Layouts window (/bp layouts): ready-made layouts and the ones other players share, each
-- with a picture of your own bags painted that way before you use it. Thumbs up / down on shared
-- ones (the best are on top), and a Mine tab to share how you paint your bags.

local ADDON, ns = ...
ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G })
setfenv(1, ns.env)

local W, H = 860, 560
local LIST_W = 300
local ROW_H, ROWS = 46, 9
local CELL, CELL_GAP, COLS = 24, 3, 10 -- COLS = the game's combined bag window
local MAX_GRID_H = 8 * (CELL + CELL_GAP) -- bigger bags get smaller squares
local win

local TABS = { { "ready", "Ready-made" }, { "shared", "Shared" }, { "mine", "Mine" } }

-- What the list shows: { key, name, sub, plan, entry, owner, up, down }
local function Items(tab)
  local items = {}
  if tab == "ready" then
    for _, p in ipairs(PRESETS) do
      items[#items + 1] = { key = "preset:" .. p.key, name = p.name, sub = p.text, plan = PlanPreset(p.key) }
    end
  elseif tab == "shared" then
    for _, s in ipairs(SharedLayouts()) do
      items[#items + 1] = { key = "shared:" .. s.entry.id, name = s.entry.name, owner = s.owner, entry = s.entry,
        up = s.up, down = s.down, plan = FitPlan(s.entry.plan), sub = "by " .. (Ambiguate and Ambiguate(s.owner, "short") or s.owner) }
    end
  else
    items[#items + 1] = { key = "now", name = "Your bags right now", sub = "Share this, or keep painting first",
      plan = PlanFromMyBags("Your bags right now") }
    for _, e in ipairs(MySharedLayouts()) do
      local up, down = LayoutScore(e.id)
      items[#items + 1] = { key = "mine:" .. e.id, name = e.name, sub = "Shared", entry = e, mine = true,
        up = up, down = down, plan = FitPlan(e.plan) }
    end
  end
  return items
end

local function Build()
  local w = CreateFrame("Frame", "BagpainterLayouts", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  w:SetSize(W, H)
  w:SetPoint("CENTER")
  TopWindow(w)
  w:EnableMouse(true)
  w:SetMovable(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", w.StopMovingOrSizing)
  w:SetClampedToScreen(true)
  themed.panels[w] = true
  themed.roots[w] = true
  w.solid = true
  SkinPanel(w)
  CloseOnEscape(w)
  tinsert(UISpecialFrames, "BagpainterLayouts")
  w:Hide()
  w.tab, w.offset = "ready", 0

  local icon = w:CreateTexture(nil, "ARTWORK")
  icon:SetSize(36, 36)
  icon:SetPoint("TOPLEFT", 14, -12)
  icon:SetTexture(ICON)
  local title = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
  title:SetText("Bag layouts")
  local sub = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  sub:SetText("See it on your own bags first, then use it. Shared ones come from other players.")
  local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)

  -- tabs
  w.tabs = {}
  for i, t in ipairs(TABS) do
    local b = SmallButton(w, t[2], 96, function()
      w.tab, w.offset, w.picked = t[1], 0, nil
      w.Refresh()
    end, nil, 28)
    b:SetPoint("TOPLEFT", 14 + (i - 1) * 100, -62)
    b.key = t[1]
    w.tabs[i] = b
  end

  -- the list (left)
  local list = CreateFrame("Frame", nil, w)
  list:SetPoint("TOPLEFT", 14, -98)
  list:SetSize(LIST_W, ROWS * ROW_H)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    w.offset = math.max(0, math.min((w.count or 0) - ROWS, w.offset - delta))
    w.Refresh()
  end)
  w.rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Button", nil, list, BackdropTemplateMixin and "BackdropTemplate" or nil)
    r:SetSize(LIST_W, ROW_H - 4)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    if r.SetBackdrop then r:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }) end
    local hl = r:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetPoint("TOPLEFT", 10, -6)
    r.name:SetPoint("RIGHT", -70, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
    r.sub:SetPoint("RIGHT", -10, 0)
    r.sub:SetJustifyH("LEFT")
    r.sub:SetWordWrap(false)
    r.sub:SetTextColor(0.7, 0.7, 0.7)
    r.score = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.score:SetPoint("TOPRIGHT", -10, -6)
    r:SetScript("OnClick", function(self) w.picked = self.item and self.item.key; w.Refresh() end)
    w.rows[i] = r
  end
  w.empty = list:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  w.empty:SetPoint("TOPLEFT", 10, -10)
  w.empty:SetWidth(LIST_W - 20)
  w.empty:SetJustifyH("LEFT")
  w.scrollNote = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  w.scrollNote:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 2, -4)

  -- the picked layout (right): name, who, what it is, your bags painted that way, its areas
  local rx = 14 + LIST_W + 20
  local rw = W - rx - 14
  w.pName = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  w.pName:SetPoint("TOPLEFT", rx, -100)
  w.pName:SetWidth(rw)
  w.pName:SetJustifyH("LEFT")
  w.pText = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  w.pText:SetPoint("TOPLEFT", w.pName, "BOTTOMLEFT", 0, -6)
  w.pText:SetWidth(rw)
  w.pText:SetJustifyH("LEFT")
  w.pText:SetHeight(32)
  w.pText:SetJustifyV("TOP")
  local gridLabel = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gridLabel:SetPoint("TOPLEFT", rx, -162)
  gridLabel:SetText("Your bags with this layout")
  w.gridLabel = gridLabel
  w.grid = CreateFrame("Frame", nil, w)
  w.grid:SetPoint("TOPLEFT", rx, -182)
  w.grid:SetSize(COLS * (CELL + CELL_GAP), MAX_GRID_H)
  w.cells = {}
  w.legend = {}
  for i = 1, 12 do
    local sw = w:CreateTexture(nil, "ARTWORK")
    sw:SetSize(14, 14)
    local fs = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetWidth(rw - COLS * (CELL + CELL_GAP) - 18 - 20)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetPoint("LEFT", sw, "RIGHT", 6, 0)
    w.legend[i] = { sw = sw, fs = fs }
  end

  -- buttons: use it, thumbs, share / stop sharing
  w.use = SmallButton(w, "Use this layout", 150, function()
    if not w.item then return end
    if InCombatLockdown() then return Print("After combat.") end
    ApplyPlan(w.item.plan)
    if ns.RefreshBagPaint then Safely("bag paint", ns.RefreshBagPaint) end
  end, function(t)
    t:AddLine("Use this layout")
    t:AddLine("Your bags' paint and pins are replaced (the bank keeps its own). /bp learn undo puts yours back. Tidy then moves things in.", 1, 1, 1, true)
  end, 30)
  w.use:SetPoint("BOTTOMRIGHT", -14, 14)
  local function Thumb(label, arrow, v)
    local b = SmallButton(w, label, 92, function()
      if w.item and w.item.entry then VoteLayout(w.item.entry.id, v) end
    end, function(t)
      t:AddLine(v > 0 and "Thumbs up" or "Thumbs down")
      t:AddLine("Good layouts go to the top of everyone's Shared list. Click again to take your vote back.", 1, 1, 1, true)
    end, 30)
    local a = b:CreateTexture(nil, "OVERLAY")
    a:SetTexture(arrow)
    a:SetSize(14, 14)
    a:SetPoint("LEFT", 8, v > 0 and 1 or -1)
    b.arrow = a
    return b
  end
  w.up = Thumb("Up", "Interface\\Buttons\\Arrow-Up-Up", 1)
  w.down = Thumb("Down", "Interface\\Buttons\\Arrow-Down-Up", -1)
  w.down:SetPoint("RIGHT", w.use, "LEFT", -12, 0)
  w.up:SetPoint("RIGHT", w.down, "LEFT", -6, 0)
  w.share = SmallButton(w, "Share it...", 120, function() AskShareLayout() end, function(t)
    t:AddLine("Share how you paint your bags")
    t:AddLine("Give it a name and a few words. Other Bag Painter players on your faction see it on their Shared tab (your guild and group too). Your item lists and pins stay yours.", 1, 1, 1, true)
  end, 30)
  w.share:SetPoint("RIGHT", w.use, "LEFT", -12, 0)
  w.stop = SmallButton(w, "Stop sharing", 120, function()
    if w.item and w.item.entry then StopSharing(w.item.entry.id); w.picked = nil end
  end, nil, 30)
  w.stop:SetPoint("RIGHT", w.use, "LEFT", -12, 0)
  w.shareOff = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  w.shareOff:SetPoint("BOTTOMLEFT", 14, 20)

  function w.Refresh()
    local look = ns.PanelLook and ns.PanelLook() or { card = { 0, 0, 0, 0.4 }, cardHover = { 0.1, 0.1, 0.1, 1 }, edge = { 0.4, 0.4, 0.4, 1 }, accent = { 1, 0.82, 0, 1 } }
    for _, b in ipairs(w.tabs) do
      if b.key == w.tab then b:LockHighlight() else b:UnlockHighlight() end
      local label = b.key == "shared" and ("Shared (" .. #SharedLayouts() .. ")") or nil
      for _, t in ipairs(TABS) do if t[1] == b.key then b:SetText((b.key == w.tab and "> " or "") .. (label or t[2])) end end
    end
    local items = Items(w.tab)
    w.count = #items
    w.offset = math.max(0, math.min(w.offset, #items - ROWS))
    if not w.picked and items[1] then w.picked = items[1].key end
    w.item = nil
    for _, it in ipairs(items) do if it.key == w.picked then w.item = it end end
    if not w.item then w.item = items[1]; w.picked = items[1] and items[1].key end
    for i, r in ipairs(w.rows) do
      local it = items[i + w.offset]
      r.item = it
      r:SetShown(it ~= nil)
      if it then
        r.name:SetText(it.name)
        r.sub:SetText(it.sub or "")
        r.score:SetText((it.up or it.down) and ("|cff40ff40+" .. (it.up or 0) .. "|r  |cffff6060-" .. (it.down or 0) .. "|r") or "")
        local on = w.item and it.key == w.item.key
        if r.SetBackdropColor then
          local c, e = on and look.cardHover or look.card, on and look.accent or look.edge
          r:SetBackdropColor(c[1], c[2], c[3], c[4] or 1)
          r:SetBackdropBorderColor(e[1], e[2], e[3], 1)
        end
      end
    end
    if #items == 0 then
      w.empty:SetText(w.tab == "shared" and (ShareOn() and "Nobody has shared a layout yet that reached you. Share yours on the Mine tab!" or "Sharing is off (/bp options).") or "")
    else
      w.empty:SetText("")
    end
    w.scrollNote:SetText(#items > ROWS and ("Scroll for more (" .. #items .. ")") or "")

    -- the picked one
    local it = w.item
    local plan = it and it.plan
    w.pName:SetText(it and it.name or "")
    local text = it and (it.entry and it.entry.text or it.sub) or ""
    if it and it.owner then text = "by " .. it.owner .. (text ~= "" and ("  |cffbbbbbb" .. text .. "|r") or "") end
    w.pText:SetText(text)
    -- your bags, painted that way
    local total = plan and plan.total or 0
    -- drawn like the game's combined bag window: 10 across, filled from the bottom right, so the
    -- leftover slots make a short top row pushed to the right; backpack slot 1 is the first one shown
    local cols = COLS
    local rowsNeeded = math.max(1, math.ceil(total / cols))
    local step = math.min(CELL + CELL_GAP, math.floor(MAX_GRID_H / rowsNeeded))
    local cell = step - CELL_GAP
    local shift = (cols - total % cols) % cols
    for i = 1, math.max(total, #w.cells) do
      local c = w.cells[i]
      if not c and i <= total then
        c = w.grid:CreateTexture(nil, "ARTWORK")
        w.cells[i] = c
      end
      if c then
        c:SetSize(cell, cell)
        c:ClearAllPoints()
        local p = i - 1 + shift
        c:SetPoint("TOPLEFT", w.grid, "TOPLEFT", (p % cols) * step, -math.floor(p / cols) * step)
        c:SetShown(i <= total)
        local zi = plan and plan.at[i]
        if zi then c:SetColorTexture(PlanColor(plan, zi)) else c:SetColorTexture(0.12, 0.12, 0.14, 1) end
      end
    end
    -- the legend: one column to the right of the bags
    local ly = -182
    local rx2 = 14 + LIST_W + 20 + COLS * (CELL + CELL_GAP) + 18
    for i, lg in ipairs(w.legend) do
      local z = plan and plan.zones[i]
      lg.sw:SetShown(z ~= nil); lg.fs:SetShown(z ~= nil)
      if z then
        lg.sw:ClearAllPoints()
        lg.sw:SetPoint("TOPLEFT", w, "TOPLEFT", rx2, ly - (i - 1) * 20)
        lg.sw:SetColorTexture(PlanColor(plan, i))
        local n = 0
        for _, zi in pairs(plan.at) do if zi == i then n = n + 1 end end
        local also = {}
        for g in pairs(z.also or {}) do also[#also + 1] = GroupName(g) end
        lg.fs:SetText(PlanZoneLabel(z) .. (#also > 0 and (" + " .. table.concat(also, ", ")) or "") .. "  |cff999999" .. n .. "|r")
      end
    end
    w.gridLabel:SetShown(plan ~= nil)
    if plan and total == 0 then w.gridLabel:SetText("Open your bags once so Bag Painter knows them") else w.gridLabel:SetText("Your bags with this layout") end

    local shared = it and it.entry and not it.mine
    w.up:SetShown(shared and true or false)
    w.down:SetShown(shared and true or false)
    if shared then
      local mv = MyVote(it.entry.id)
      w.up:SetText("     " .. (it.up or 0)); w.down:SetText("     " .. (it.down or 0))
      if mv > 0 then w.up:LockHighlight() else w.up:UnlockHighlight() end
      if mv < 0 then w.down:LockHighlight() else w.down:UnlockHighlight() end
    end
    w.share:SetShown(w.tab == "mine" and it ~= nil and it.key == "now")
    w.stop:SetShown(it ~= nil and it.mine == true)
    w.use:SetShown(it ~= nil and it.key ~= "now")
    w.shareOff:SetText(ShareOn() and "" or "Sharing is off: turn on Share layouts in /bp options.")
  end
  ns.RefreshLayouts = function() if w:IsShown() then w.Refresh() end end
  w:HookScript("OnShow", function() Safely("theme", ApplyTheme); w.Refresh() end)
  win = w
  return w
end

local SHARE_POPUP = {
  text = "Share how you paint your bags.\nName it (the same name again updates it):",
  button1 = "Share", button2 = CANCEL or "Cancel",
  hasEditBox = true, maxLetters = 40,
  OnAccept = function(self)
    local eb = self.editBox or self.EditBox
    local entry, why = ShareMyLayout(eb and eb:GetText() or "", "")
    if entry then
      Print("Shared " .. entry.name .. ". Other players see it on their Shared tab.")
      if win then win.tab, win.picked = "mine", "mine:" .. entry.id; win.Refresh() end
    elseif why then Print(why) end
  end,
  EditBoxOnEnterPressed = function(eb)
    local p = eb:GetParent()
    if p.button1 then p.button1:Click() end
  end,
  EditBoxOnEscapePressed = function(eb) eb:GetParent():Hide() end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}
function AskShareLayout()
  if not (StaticPopup_Show and StaticPopupDialogs) then return end
  StaticPopupDialogs.BAGPAINTER_SHARE_LAYOUT = SHARE_POPUP
  StaticPopup_Show("BAGPAINTER_SHARE_LAYOUT")
end

function ShowLayouts(tab)
  local w = win or Build()
  if tab then w.tab, w.offset, w.picked = tab, 0, nil end
  w:Show()
  w:Raise()
  w.Refresh()
  return w
end
function ToggleLayouts()
  if win and win:IsShown() then win:Hide() else ShowLayouts() end
end
function LayoutsWindow() return win end

ns.stamps = ns.stamps or {}
ns.stamps["UI/Layouts.lua"] = VERSION
