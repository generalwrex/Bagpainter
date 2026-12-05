-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Commands.lua
-- /bp (also /bagpainter) and the key bindings.
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

local HELP = {
  "/bp  paint on your bags (start or stop)",
  "/bp layout  the grid: our own bag to paint on (any bag, even closed)",
  "/bp tidy  put things in their painted spots",
  "/bp learn  paint your bags the way they're sorted now (exact = pin every item, replace, undo)",
  "/bp layouts  ready-made and shared layouts, with a picture of your bags (share yours: /bp share)",
  "/bp preset <name>  use a ready-made layout (/bp preset lists them)",
  "/bp vendor  what's in your To vendor / To destroy areas",
  "/bp tour  a short tour of the painting panel",
  "/bp setup  the first-open setup again",
  "/bp guild  the guild bank layout (GM: lock, unlock, push, reset)",
  "/bp options  settings",
  "/bp bug  copy-paste info for a bug report",
  "/bp discord  our Discord (help and chat), ready to copy",
}

_G.SLASH_BAGPAINTER1 = "/bp"
_G.SLASH_BAGPAINTER2 = "/bagpainter"
_G.SlashCmdList.BAGPAINTER = function(msg)
  Safely("command", function()
    local cmd = (msg or ""):match("^%s*(%S*)"):lower()
    if cmd == "" or cmd == "paint" then ToggleBagPaint()
    elseif cmd == "layout" or cmd == "grid" then ToggleLayout()
    elseif cmd == "tidy" then TidyBank(true)
    elseif cmd == "vendor" or cmd == "marks" then ToggleMarks()
    elseif cmd == "tour" then
      if not BagPainting() then StartBagPaint() end
      C_Timer.After(0.3, function() Safely("tour", StartPaintTour) end)
    elseif cmd == "setup" then ShowSetup()
    elseif cmd == "learn" then LearnCommand((msg or ""):match("^%s*%S+%s*(.-)%s*$"))
    elseif cmd == "layouts" or cmd == "presets" then ShowLayouts()
    elseif cmd == "share" then ShowLayouts("mine")
    elseif cmd == "preset" then
      local key = ((msg or ""):match("^%s*%S+%s*(%S*)") or ""):lower()
      if key == "" then
        for _, p in ipairs(PRESETS) do Print("|cffffd100" .. p.key .. "|r  " .. p.name .. ": " .. p.text) end
      else ApplyPreset(key) end
    elseif cmd == "guild" then GuildCommand((msg or ""):match("^%s*%S+%s*(.-)%s*$"))
    elseif cmd == "options" or cmd == "settings" or cmd == "config" then OpenOptions()
    elseif cmd == "bug" then ShowBugReport()
    elseif cmd == "discord" or cmd == "links" then ShowLinks()
    elseif cmd == "paintinfo" then BagPaintInfo()
    elseif cmd == "about" then
      Print("Bag Painter " .. VERSION .. " by " .. AUTHOR)
      Print("Help and chat: " .. DISCORD .. " (/bp discord to copy it)")
      local newest = NewestVersionHeard and NewestVersionHeard()
      if newest then Print("|cff40ff40A newer version is out: " .. newest .. "|r") end
    else
      Print("Commands:")
      for _, line in ipairs(HELP) do print("  " .. line) end
    end
  end)
end

-- Key bindings (Key Bindings > AddOns > Bag Painter)
_G.BINDING_HEADER_BAGPAINTER = "Bag Painter"
_G.BINDING_NAME_BAGPAINTER_PAINT = "Paint my bags (start or stop)"
_G.BINDING_NAME_BAGPAINTER_LAYOUT = "Open the Layout window"
_G.BINDING_NAME_BAGPAINTER_TIDY = "Tidy (put things in their painted spots)"
_G.BINDING_NAME_BAGPAINTER_VENDOR = "Open the vendor list"
_G.BagpainterTogglePaint = function() Safely("bag paint", ToggleBagPaint) end
_G.BagpainterToggleLayout = function() Safely("layout", ToggleLayout) end
_G.BagpainterTidy = function() Safely("tidy", TidyBank, true) end
_G.BagpainterToggleVendor = function() Safely("vendor", ToggleMarks) end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Commands.lua"] = VERSION
