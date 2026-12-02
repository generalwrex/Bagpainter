-- Bag Painter by generalwrex. Created 2026-12-01.
-- Read the LICENSE file before using any of this code.
-- Bag Painter: Core/Version.lua
-- "A newer Bag Painter is out": the only thing Bag Painter says to other players is its version
-- number (MortarStack's Version module, on a hidden channel plus guild and group). Always on.
local ADDON, ns = ...; ns.env = ns.env or setmetatable({ ADDON = ADDON, ns = ns }, { __index = _G }); setfenv(1, ns.env)

VERSION_CHANNEL = "BagpainterNet"
versionCheck = nil

function StartVersionCheck()
  local MS = _G.MortarStack
  if versionCheck or not (MS and MS:Has("Version")) then return end
  versionCheck = MS:Get("Version").New({
    prefix = "Bagpainter",
    channel = VERSION_CHANNEL,
    name = "Bag Painter",
    version = VERSION,
    enabled = function() return true end,
    -- A setting to turn it off, ready if players ask for one:
    -- enabled = function() return db and db.versionCheck ~= false end,
    -- (plus versionCheck = true in DEFAULTS and a "Tell me when a newer version is out" row in Settings)
    print = Print,
    safely = Safely,
    notice = "A newer %s is out: |cffffffff%s|r (you have %s). Grab it from CurseForge.",
  })
  versionCheck.Start()
  _G.BagpainterVersionCheck = versionCheck -- for tools: stats and announcing a release
end

function NewestVersionHeard()
  return versionCheck and versionCheck.Newest()
end

ns.stamps = ns.stamps or {}
ns.stamps["Core/Version.lua"] = VERSION
