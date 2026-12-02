-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Events.lua
-- Loading, the bank (open / closed, what's in it), vendors, and taking over the layout you had
-- painted in Tradekeeper (before Bag Painter was its own addon).
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

bankOpen = false
local f = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do
  pcall(f.RegisterEvent, f, e)
end
local BANKER = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Banker

local function OnBankOpen()
  if bankOpen then return end
  bankOpen = true
  db.bankSizes = {}
  for i, bag in ipairs(AllBankIDs()) do db.bankSizes[i] = GetNumSlots(bag) or 0 end
  Safely("bank slots", SnapshotBankSlots)
  if LearnPendingBank then Safely("learn bank", LearnPendingBank) end
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
end

local function OnBankClose()
  bankOpen = false
  if run then StopRun() end
  if ns.RefreshLayout then Safely("layout", ns.RefreshLayout) end
end

-- Once: what you painted while the painter was part of Tradekeeper becomes Bag Painter's
local function TakeOverFromTradekeeper()
  if db.tookOverTK then return end
  local tk = _G.TradekeeperDB
  if type(tk) ~= "table" then return end
  db.tookOverTK = true
  for key, s in pairs(tk.charSettings or {}) do
    if type(s) == "table" and type(s.layout) == "table" then
      local mine = MySettings(key)
      if not mine.layout then mine.layout = CopyDeep(s.layout) end
    end
  end
  for _, k in ipairs({ "tidyAfterCleanup", "vendorAsk", "theme" }) do
    if tk[k] ~= nil then db[k] = tk[k] end
  end
  for _, k in ipairs({ "forSale", "toDestroy", "bagPaintBroken", "bankSizes" }) do
    if type(tk[k]) == "table" and not next(db[k] or {}) then db[k] = CopyDeep(tk[k]) end
  end
  local tc = _G.TradekeeperCharDB
  if type(tc) == "table" and type(tc.bankSlots) == "table" and not cdb.bankSlots then cdb.bankSlots = CopyDeep(tc.bankSlots) end
end

f:SetScript("OnEvent", function(_, event, arg1)
  Safely(event, function()
    if event == "ADDON_LOADED" then
      if arg1 ~= ADDON then return end
      _G.BagpainterDB = _G.BagpainterDB or {}
      db = BagpainterDB
      for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = type(v) == "table" and {} or v end
      end
      if db.version ~= VERSION then db.errors = {}; db.version = VERSION end
      _G.BagpainterCharDB = _G.BagpainterCharDB or {}
      cdb = BagpainterCharDB
      Safely("version check", StartVersionCheck)
      if StartSharing then Safely("sharing", StartSharing) end
    elseif event == "PLAYER_LOGIN" then
      TakeOverFromTradekeeper()
      if ApplyTheme then Safely("theme", ApplyTheme) end
    elseif event == "BANKFRAME_OPENED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and arg1 == BANKER) then
      OnBankOpen()
    elseif event == "BANKFRAME_CLOSED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and arg1 == BANKER) then
      OnBankClose()
    elseif event == "MERCHANT_SHOW" then
      OnMerchant(true)
    elseif event == "MERCHANT_CLOSED" then
      OnMerchant(false)
    end
  end)
end)

ns.stamps = ns.stamps or {}
ns.stamps["Core/Events.lua"] = VERSION
