-- MortarStack by generalwrex. Created 2026-11-29.
-- Read the LICENSE file before using any of this code.
--
-- MortarStack: shared modules that live inside each addon (never a separate addon to install).
-- Every addon carries its own copy. When several addons carry different versions of a module,
-- the newest one loaded is used from then on; older copies step aside.
--
-- A module file starts with:
--     local Net = MortarStack:Define("Net", 3)   -- name, version (a whole number)
--     if not Net then return end                 -- this version or a newer one is already here
-- and an addon uses it with:
--     local Net = MortarStack:Get("Net")
--     local net = Net.New({ prefix = "MyAddon", ... })   -- its own instance, its own settings
--
-- Modules never know which addon uses them: everything addon-specific is passed in.

local REGISTRY_VERSION = 1

local MS = _G.MortarStack
if type(MS) ~= "table" then
    MS = { modules = {}, versions = {} }
    _G.MortarStack = MS
end

if (MS.registryVersion or 0) >= REGISTRY_VERSION then return end
MS.registryVersion = REGISTRY_VERSION

---Start defining a module. Returns the module's table to fill in, or nil when this version
---(or a newer one) is already loaded, in which case the file should stop.
---@param name string
---@param version integer
---@return table|nil module
---@return integer|nil oldVersion the version being replaced, if any
function MS:Define(name, version)
    assert(type(name) == "string" and type(version) == "number", "MortarStack:Define(name, version)")
    local have = self.versions[name]
    if have and have >= version then return nil end
    local module = self.modules[name] or {}
    self.modules[name], self.versions[name] = module, version
    module.MODULE_NAME, module.MODULE_VERSION = name, version
    return module, have
end

---A loaded module. Errors when it's missing or older than minVersion (an addon forgot to
---include it, or its copy is too old).
---@param name string
---@param minVersion integer|nil
---@return table
function MS:Get(name, minVersion)
    local module = self.modules[name]
    if not module then error(("MortarStack: module %s isn't loaded"):format(tostring(name)), 2) end
    if minVersion and self.versions[name] < minVersion then
        error(("MortarStack: module %s is version %d, %d or newer is needed"):format(name, self.versions[name], minVersion), 2)
    end
    return module
end

---Whether a module is loaded (at least minVersion).
function MS:Has(name, minVersion)
    local version = self.versions[name]
    return version ~= nil and (not minVersion or version >= minVersion)
end

---Loaded modules and their versions, for About windows: { {name, version}, ... } sorted by name.
function MS:List()
    local list = {}
    for name, version in pairs(self.versions) do list[#list + 1] = { name = name, version = version } end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end
