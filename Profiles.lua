-- ForeverCDs: profiles. Each character uses a named profile; each profile holds a
-- Party setup and a Raid setup (spells shown, their order, window layout, frame
-- mode) plus alerts. The spell catalog and sync settings stay account-wide.
local _, ns = ...
local P = {}
ns.Profiles = P

P.DEFAULT = "Default"
P.KINDS = { "party", "raid" }
P.name = P.DEFAULT   -- active profile name
P.key = nil          -- "Name - Realm", nil until readable

local function copy(t) return ns.Spells.copy(t) end

function P.NewSetup()
  local s = {
    show = true, self = true,
    spells = {}, order = {},
    mode = "window",
    layout = { point = "CENTER", x = 0, y = 0, scale = 1, width = 180, rowHeight = 20, style = "bars", grow = "down", locked = false },
    frames = { point = "LEFT", relativePoint = "RIGHT", x = 4, y = 0, size = 20, spacing = 2, grow = "right", timerText = true, self = true },
  }
  for key, p in pairs(ns.Spells.presets) do
    if p.enabled then s.spells[key] = true end
  end
  return s
end

function P.NewProfile()
  return {
    showSolo = false,
    hideBattlegrounds = false,
    alerts = { ready = false, readySound = true, cast = false, players = {} },
    party = P.NewSetup(),
    raid = P.NewSetup(),
  }
end

-- Fill fields a profile is missing (added in a later version). Sets and lists
-- are user data and are never filled into.
local NO_FILL = { spells = true, order = true, players = true }
local function fill(dst, src)
  for k, v in pairs(src) do
    if dst[k] == nil then
      dst[k] = copy(v)
    elseif type(v) == "table" and type(dst[k]) == "table" and not NO_FILL[k] then
      fill(dst[k], v)
    end
  end
end

-- "Name - Realm", or nil when either can't be read yet.
function P.CharKey()
  local name = ns.plain(ns.safe(UnitName, "player"), "string")
  local realm = ns.plain(ns.safe(GetRealmName), "string")
  if not name or name == "" or not realm or realm == "" then return nil end
  return name .. " - " .. realm
end

-- Retry the character key when it couldn't be read at login. Adopts the
-- character's own profile (made from Default if new), or keeps a profile picked
-- meanwhile. Returns true when the key was found now.
function P.Resolve()
  if P.key or not ns.db then return false end
  local key = P.CharKey()
  if not key then return false end
  local picked = P.name
  if type(picked) == "string" and picked ~= P.DEFAULT and ns.db.profiles[picked] then
    if type(ns.db.profileKeys) ~= "table" then ns.db.profileKeys = {} end
    ns.db.profileKeys[key] = picked
  end
  P.Init(ns.db, key)
  P.Changed()
  return true
end

function P.GroupKind()
  return ns.plain(ns.safe(IsInRaid), "boolean") and "raid" or "party"
end

-- The setup the window shows: the one the options panel is editing (override),
-- else the current group type's.
function P.ShownKind(override)
  if override == "party" or override == "raid" then return override end
  return P.GroupKind()
end

-- v2 -> v3: the old account-wide settings become the "Default" profile.
local OLD_KEYS = { "layout", "party", "show", "alerts" }
function P.Migrate(db)
  if (tonumber(db.version) or 1) >= 3 then return end
  if type(db.profiles) ~= "table" then db.profiles = {} end
  if type(db.profileKeys) ~= "table" then db.profileKeys = {} end
  if type(db.profiles[P.DEFAULT]) ~= "table" then
    local prof = P.NewProfile()
    local show = type(db.show) == "table" and db.show or {}
    local party = type(db.party) == "table" and db.party or {}
    local layout = type(db.layout) == "table" and db.layout or {}
    if show.solo ~= nil then prof.showSolo = show.solo and true or false end
    if type(db.alerts) == "table" then
      prof.alerts = copy(db.alerts)
      fill(prof.alerts, P.NewProfile().alerts)
    end
    local on = {}
    local spells = type(db.spells) == "table" and db.spells or {}
    for key, s in pairs(spells) do
      if type(s) == "table" and s.enabled then on[key] = true end
    end
    -- A preset the old DB never stored keeps its default.
    for key, p in pairs(ns.Spells.presets) do
      if type(spells[key]) ~= "table" and p.enabled then on[key] = true end
    end
    for _, kind in ipairs(P.KINDS) do
      local set = prof[kind] ---@type table P.KINDS are all keys of a new profile
      if show[kind] ~= nil then set.show = show[kind] and true or false end
      if show.self ~= nil then set.self = show.self and true or false end
      set.spells = copy(on)
      for k, v in pairs(layout) do set.layout[k] = copy(v) end
      for k, v in pairs(party) do
        if k ~= "mode" then set.frames[k] = copy(v) end
      end
      set.mode = (kind == "party" and party.mode == "frames") and "frames" or "window"
    end
    db.profiles[P.DEFAULT] = prof
  end
  for _, s in pairs(type(db.spells) == "table" and db.spells or {}) do
    if type(s) == "table" then s.enabled = nil end
  end
  for _, k in ipairs(OLD_KEYS) do db[k] = nil end
  db.version = 3
end

-- Replace a setup, or a table inside a profile, that has the wrong type (a hand
-- edit or a bad SavedVariables write) with its default. fill() then adds fields.
local SETUP_TABLES = { "spells", "order", "layout", "frames" }
local function repair(prof, spells)
  for _, kind in ipairs(P.KINDS) do
    if type(prof[kind]) ~= "table" then prof[kind] = P.NewSetup() end
    local set, fresh = prof[kind], nil
    for _, k in ipairs(SETUP_TABLES) do
      if type(set[k]) ~= "table" then
        fresh = fresh or P.NewSetup()
        set[k] = fresh[k]
      end
    end
    if ns.Spells.IsClassOrder(set.order) then
      -- v0.3 saved one order per class: turn it into one list, same window.
      local byClass = {}
      for class, keys in pairs(set.order) do
        if type(keys) == "table" then byClass[class] = keys end
      end
      set.order = ns.Spells.Flatten(spells, byClass)
    else
      local keys = {}
      for _, key in ipairs(set.order) do
        if type(key) == "string" then keys[#keys + 1] = key end
      end
      set.order = keys
    end
  end
  if type(prof.alerts) ~= "table" then prof.alerts = P.NewProfile().alerts end
  if type(prof.alerts.players) ~= "table" then prof.alerts.players = {} end
end

-- Make sure Default exists, repair and fill missing fields, and pick this
-- character's profile.
-- charKey defaults to P.CharKey(); when unreadable, use Default without saving.
function P.Init(db, charKey)
  if type(db.profiles) ~= "table" then db.profiles = {} end
  if type(db.profileKeys) ~= "table" then db.profileKeys = {} end
  for name, prof in pairs(db.profiles) do
    if type(prof) ~= "table" then db.profiles[name] = nil end
  end
  if db.profiles[P.DEFAULT] == nil then db.profiles[P.DEFAULT] = P.NewProfile() end
  local template = P.NewProfile()
  local spells = type(db.spells) == "table" and db.spells or {}
  for _, prof in pairs(db.profiles) do repair(prof, spells); fill(prof, template) end
  if charKey == nil then charKey = P.CharKey() end
  P.key = charKey
  if not charKey then P.name = P.DEFAULT; return end
  local name = db.profileKeys[charKey]
  if type(name) ~= "string" or db.profiles[name] == nil then
    name = charKey
    if db.profiles[name] == nil then db.profiles[name] = copy(db.profiles[P.DEFAULT]) end
    db.profileKeys[charKey] = name
  end
  P.name = name
end

-- The active profile, and the setup for a group type (default: the current one).
function ns.Profile()
  local profiles = ns.db.profiles
  return profiles[P.name] or profiles[P.DEFAULT]
end

function ns.Ctx(kind)
  return ns.Profile()[kind or P.GroupKind()]
end

---------------------------------------------------------------------------
-- Operations (options panel and /fcds profile)
---------------------------------------------------------------------------
function P.Changed()
  if P.onChange then P.onChange() end
end

function P.List()
  local names = {}
  for name in pairs(ns.db.profiles) do names[#names + 1] = name end
  table.sort(names)
  return names
end

-- Switch this character to a profile, creating it from defaults if missing.
function P.Use(name)
  if type(name) ~= "string" or name == "" then return false end
  local db = ns.db
  if db.profiles[name] == nil then db.profiles[name] = P.NewProfile() end
  P.name = name
  if P.key then db.profileKeys[P.key] = name end
  P.Changed()
  return true
end

function P.New(name)
  if type(name) ~= "string" or name == "" or ns.db.profiles[name] ~= nil then return false end
  ns.db.profiles[name] = P.NewProfile()
  return P.Use(name)
end

-- Overwrite the active profile with a copy of another.
function P.CopyFrom(name)
  local src = ns.db.profiles[name]
  if type(src) ~= "table" or name == P.name then return false end
  ns.db.profiles[P.name] = copy(src)
  P.Changed()
  return true
end

-- Overwrite one setup of the active profile with a copy of the other.
local IS_KIND = { party = true, raid = true }
function P.CopyCtx(from, to)
  if not IS_KIND[from] or not IS_KIND[to] then return false end
  local prof = ns.Profile()
  if from == to or type(prof[from]) ~= "table" or type(prof[to]) ~= "table" then return false end
  prof[to] = copy(prof[from])
  if to == "raid" then prof.raid.mode = "window" end  -- no raid frame mode yet
  P.Changed()
  return true
end

function P.Reset()
  ns.db.profiles[P.name] = P.NewProfile()
  P.Changed()
end

-- Delete another profile; characters that used it fall back to Default.
function P.Delete(name)
  local db = ns.db
  if name == P.name or name == P.DEFAULT or db.profiles[name] == nil then return false end
  db.profiles[name] = nil
  for char, n in pairs(db.profileKeys) do
    if n == name then db.profileKeys[char] = P.DEFAULT end
  end
  return true
end
