-- ForeverCDs: tracked spell presets, resolution and rank matching.
local _, ns = ...
local Spells = {}
ns.Spells = Spells

-- Preset table. Only Innervate is enabled by default. ids lists every known
-- rank; casts of an unknown rank still match by name (see Matches).
-- cd values are base cooldowns in seconds; GetSpellBaseCooldown wins when readable.
Spells.presets = {
  innervate          = { name = "Innervate",              class = "DRUID",   ids = { 29166 },                                   cd = 360,  minLevel = 40, enabled = true },
  rebirth            = { name = "Rebirth",                class = "DRUID",   ids = { 20484, 20739, 20742, 20747, 20748 },       cd = 1800, minLevel = 20 },
  tranquility        = { name = "Tranquility",            class = "DRUID",   ids = { 740, 8918, 9862, 9863 },                   cd = 300,  minLevel = 30 },
  manatidetotem      = { name = "Mana Tide Totem",        class = "SHAMAN",  ids = { 16190, 17354, 17359 },                     cd = 300,  minLevel = 40, talent = true },
  -- 20608 is the spellbook passive that carries the cooldown; 21169 is the resurrection itself.
  reincarnation      = { name = "Reincarnation",          class = "SHAMAN",  ids = { 20608, 21169 },                            cd = 3600, minLevel = 30 },
  blessingofprotection = { name = "Blessing of Protection", class = "PALADIN", ids = { 1022, 5599, 10278 },                   cd = 300,  minLevel = 10 },
  layonhands         = { name = "Lay on Hands",           class = "PALADIN", ids = { 633, 2800, 10310 },                        cd = 3600, minLevel = 10 },
  divineintervention = { name = "Divine Intervention",    class = "PALADIN", ids = { 19752 },                                   cd = 3600, minLevel = 30 },
  fearward           = { name = "Fear Ward",              class = "PRIEST",  ids = { 6346 },                                    cd = 30,   minLevel = 20 },
  powerinfusion      = { name = "Power Infusion",         class = "PRIEST",  ids = { 10060 },                                   cd = 180,  minLevel = 40, talent = true },
  soulstoneresurrection = { name = "Soulstone Resurrection", class = "WARLOCK", ids = { 20707, 20762, 20763, 20764, 20765 },   cd = 1800, minLevel = 18 },
}

-- Display order in the options panel; custom spells follow, by name.
Spells.ORDER = {
  "innervate", "rebirth", "tranquility", "manatidetotem", "reincarnation", "blessingofprotection",
  "layonhands", "divineintervention", "fearward", "powerinfusion", "soulstoneresurrection",
}

Spells.CLASS_NAMES = {
  DRUID = "Druid", PALADIN = "Paladin", PRIEST = "Priest", SHAMAN = "Shaman", WARLOCK = "Warlock",
  MAGE = "Mage", WARRIOR = "Warrior", ROGUE = "Rogue", HUNTER = "Hunter",
}

Spells.CLASSES = {
  DRUID = true, PALADIN = true, PRIEST = true, SHAMAN = true, WARLOCK = true,
  MAGE = true, WARRIOR = true, ROGUE = true, HUNTER = true,
}

local function copy(t)
  if type(t) ~= "table" then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = copy(v) end
  return r
end
Spells.copy = copy

-- Fill missing preset fields into the saved spell table without touching user edits.
-- Which spells are shown lives in each profile's setups, not here.
local CATALOG_SKIP = { enabled = true }
function Spells.FillPresets(spells)
  for key, p in pairs(Spells.presets) do
    local s = spells[key]
    if s == nil then
      s = copy(p)
      s.enabled = nil
      spells[key] = s
    elseif type(s) == "table" then
      for k, v in pairs(p) do
        if s[k] == nil and not CATALOG_SKIP[k] then s[k] = copy(v) end
      end
      -- A preset's class is fixed: repairs one rewritten by "/fcds add <spell> <CLASS>" before v0.4.2.
      if p.class then s.class = p.class end
      -- A spell added by hand before it became a preset keeps its IDs and gains the preset's.
      if type(s.ids) == "table" then
        for _, id in ipairs(p.ids) do
          local has = false
          for _, v in ipairs(s.ids) do if v == id then has = true end end
          if not has then s.ids[#s.ids + 1] = id end
        end
      end
    end
  end
  for key, s in pairs(spells) do
    if type(s) == "table" then s.key = key end
  end
end

-- Localized spell name for an ID, or nil.
function Spells.NameOf(id)
  if type(id) ~= "number" then return nil end
  local name
  if C_Spell and C_Spell.GetSpellName then
    name = ns.plain(ns.safe(C_Spell.GetSpellName, id), "string")
  end
  if not name and GetSpellInfo then
    name = ns.plain(ns.safe(GetSpellInfo, id), "string")
  end
  return name
end

local iconCache = {}
function Spells.IconOf(spell)
  local id = spell and spell.ids and spell.ids[1]
  if not id then return 134400 end
  if iconCache[id] then return iconCache[id] end
  local tex
  if C_Spell and C_Spell.GetSpellTexture then
    -- Parentheses keep only the first return: it also returns originalIconID.
    tex = ns.plain((ns.safe(C_Spell.GetSpellTexture, id)))
  end
  if not tex and GetSpellTexture then tex = ns.plain((ns.safe(GetSpellTexture, id))) end
  if tex then iconCache[id] = tex end
  return tex or 134400
end

-- Name used for rank matching: the localized name of the first ID, else the saved name.
local nameCache = {}
function Spells.MatchName(spell)
  local id = spell.ids and spell.ids[1]
  if id and nameCache[id] then return nameCache[id] end
  local n = id and Spells.NameOf(id)
  if n then nameCache[id] = n; return n end
  return spell.name
end
function Spells.ClearCache() nameCache = {}; iconCache = {} end

-- Does a cast (spellID and/or name, either may be nil) match this spell?
function Spells.Matches(id, spell, name)
  if type(id) == "number" and spell.ids then
    for _, v in ipairs(spell.ids) do
      if v == id then return true end
    end
  end
  if name == nil and type(id) == "number" then name = Spells.NameOf(id) end
  if type(name) == "string" and name ~= "" then
    return name == Spells.MatchName(spell)
  end
  return false
end

-- First tracked spell matching the cast, or nil. With class, a spell of
-- that class matches even when switched off (the player's own, for sync).
function Spells.Find(spells, id, name, class)
  for _, s in pairs(spells) do
    if type(s) == "table" and (Spells.IsTracked(s) or (class and s.class == class)) and Spells.Matches(id, s, name) then
      return s
    end
  end
  return nil
end

-- Find a tracked spell by key, name or ID typed by the user.
function Spells.Lookup(spells, text)
  if not text or text == "" then return nil end
  local key = ns.KeyFor(text)
  if spells[key] then return spells[key] end
  local num = tonumber(text)
  for _, s in pairs(spells) do
    if type(s) == "table" then
      if ns.KeyFor(s.name or "") == key then return s end
      if num then
        for _, v in ipairs(s.ids or {}) do if v == num then return s end end
      end
    end
  end
  return nil
end

-- Resolve a spell name or ID typed by the user into (id, name).
function Spells.Resolve(nameOrID)
  local num = tonumber(nameOrID)
  local query = num or nameOrID
  local info = C_Spell and C_Spell.GetSpellInfo and ns.safe(C_Spell.GetSpellInfo, query)
  if type(info) == "table" and not ns.isSecret(info) then
    local id = ns.field(info, "spellID", "number")
    local name = ns.field(info, "name", "string")
    if id and name then return id, name end
  end
  if GetSpellInfo then
    local name, _, _, _, _, _, id = ns.safe(GetSpellInfo, query)
    name, id = ns.plain(name, "string"), ns.plain(id, "number")
    if id and name then return id, name end
  end
  if num then return num, Spells.NameOf(num) end
  -- Not resolvable from the client: fall back to a preset with that name.
  local key = ns.KeyFor(nameOrID)
  for _, p in pairs(Spells.presets) do
    if ns.KeyFor(p.name) == key then return p.ids[1], p.name end
  end
  return nil
end

-- Class that can cast a spell, if a preset knows it.
function Spells.PresetFor(id, name)
  for key, p in pairs(Spells.presets) do
    for _, v in ipairs(p.ids) do if v == id then return key, p end end
    if name and ns.KeyFor(name) == key then return key, p end
  end
  return nil
end

-- Where Cooldown(spell) gets its value: "override" | "base" | "preset" | "unknown".
function Spells.CooldownSource(spell)
  if type(spell.cdOverride) == "number" and spell.cdOverride > 0 then return "override" end
  if GetSpellBaseCooldown and spell.ids then
    for _, id in ipairs(spell.ids) do
      local ms = ns.plain(ns.safe(GetSpellBaseCooldown, id), "number")
      if ms and ms > 0 then return "base" end
    end
  end
  if type(spell.cd) == "number" and spell.cd > 0 then return "preset" end
  return "unknown"
end

-- Spells in panel order.
function Spells.Sorted(spells)
  local list, seen = {}, {}
  for _, key in ipairs(Spells.ORDER) do
    if type(spells[key]) == "table" then list[#list + 1] = spells[key]; seen[key] = true end
  end
  local rest = {}
  for key, s in pairs(spells) do
    if type(s) == "table" and not seen[key] then rest[#rest + 1] = s end
  end
  table.sort(rest, function(a, b) return (a.name or a.key) < (b.name or b.key) end)
  for _, s in ipairs(rest) do list[#list + 1] = s end
  return list
end

-- Class order for spells the saved order doesn't list, and for the panel's
-- "Not shown" list.
Spells.CLASS_ORDER = { "DRUID", "PALADIN", "PRIEST", "SHAMAN", "WARLOCK", "MAGE", "HUNTER", "ROGUE", "WARRIOR" }

local PRESET_RANK = {}
for i, key in ipairs(Spells.ORDER) do PRESET_RANK[key] = i end
local CLASS_RANK = {}
for i, c in ipairs(Spells.CLASS_ORDER) do CLASS_RANK[c] = i end

local function byDefault(a, b)
  local ra, rb = PRESET_RANK[a.key] or 1000, PRESET_RANK[b.key] or 1000
  if ra ~= rb then return ra < rb end
  local an, bn = a.name or a.key, b.name or b.key
  if an ~= bn then return an < bn end
  return a.key < b.key
end

-- By class (CLASS_ORDER, then other classes by name), then preset order, then name.
function Spells.ByClass(a, b)
  local ca, cb = CLASS_RANK[a.class] or 100, CLASS_RANK[b.class] or 100
  if ca ~= cb then return ca < cb end
  if a.class ~= b.class then return tostring(a.class) < tostring(b.class) end
  return byDefault(a, b)
end

-- Shown: on in this setup (default: the current group type's).
function Spells.IsShown(spell, setup)
  setup = setup or ns.Ctx()
  return type(setup) == "table" and type(setup.spells) == "table" and setup.spells[spell.key] == true
end

-- Tracked: on in either setup of the active profile.
function Spells.IsTracked(spell)
  if not ns.db or type(ns.db.profiles) ~= "table" then return false end
  local p = ns.Profile()
  return (p.party.spells[spell.key] or p.raid.spells[spell.key]) == true
end

-- True for a v0.3 order saved per class ({ DRUID = { keys } }) instead of one list.
function Spells.IsClassOrder(order)
  return type(order) == "table" and order[1] == nil and next(order) ~= nil
end

-- One list of keys from a v0.3 per-class order that gives the same window:
-- classes in CLASS_ORDER, each in its saved order, then its unlisted spells.
function Spells.Flatten(spells, byClass)
  local all = {}
  for _, s in pairs(spells) do if type(s) == "table" then all[#all + 1] = s end end
  table.sort(all, Spells.ByClass)
  local keys, seen, done = {}, {}, {}
  for _, first in ipairs(all) do
    local c = first.class
    if not done[c or false] then
      done[c or false] = true
      local listed = type(byClass) == "table" and c and byClass[c]
      for _, key in ipairs(type(listed) == "table" and listed or {}) do
        local s = spells[key]
        if type(s) == "table" and s.class == c and not seen[key] then keys[#keys + 1] = key; seen[key] = true end
      end
      for _, s in ipairs(all) do
        if s.class == c and not seen[s.key] then keys[#keys + 1] = s.key; seen[s.key] = true end
      end
    end
  end
  return keys
end

-- Every catalog spell in this setup's order: the saved list first, then any
-- spell it doesn't list, by class.
function Spells.All(spells, setup)
  local order = type(setup) == "table" and setup.order or nil
  if Spells.IsClassOrder(order) then order = Spells.Flatten(spells, order) end
  local list, seen = {}, {}
  for _, key in ipairs(type(order) == "table" and order or {}) do
    local s = spells[key]
    if type(s) == "table" and not seen[key] then list[#list + 1] = s; seen[key] = true end
  end
  local rest = {}
  for key, s in pairs(spells) do
    if type(s) == "table" and not seen[key] then rest[#rest + 1] = s end
  end
  table.sort(rest, Spells.ByClass)
  for _, s in ipairs(rest) do list[#list + 1] = s end
  return list
end

-- Shown spells of a setup, in its order: the window top to bottom, and party
-- strips left to right (each strip keeps only its member's class).
function Spells.Ordered(spells, setup)
  local out = {}
  for _, s in ipairs(Spells.All(spells, setup)) do
    if Spells.IsShown(s, setup) then out[#out + 1] = s end
  end
  return out
end

-- Every catalog spell of one class, in this setup's order.
function Spells.ForClass(spells, setup, class)
  local out = {}
  for _, s in ipairs(Spells.All(spells, setup)) do
    if s.class == class then out[#out + 1] = s end
  end
  return out
end

local function save(setup, list)
  local keys = {}
  for i, s in ipairs(list) do keys[i] = s.key end
  setup.order = keys
end

local function indexOf(list, key)
  for i, s in ipairs(list) do if s.key == key then return i end end
end

-- Move a shown spell up (delta -1) or down (+1) past the next shown spell.
function Spells.Move(spells, setup, key, delta)
  local list = Spells.All(spells, setup)
  local shown, at = {}, nil
  for i, s in ipairs(list) do
    if Spells.IsShown(s, setup) then
      shown[#shown + 1] = i
      if s.key == key then at = #shown end
    end
  end
  local to = at and at + delta
  if not to or to < 1 or to > #shown then return false end
  local i, j = shown[at], shown[to]
  list[i], list[j] = list[j], list[i]
  save(setup, list)
  return true
end

-- Put a shown spell at position pos (1 = top) among the shown spells; a pos
-- past the end puts it last. Used by dragging.
function Spells.Place(spells, setup, key, pos)
  local list = Spells.All(spells, setup)
  local from = indexOf(list, key)
  if not from or not Spells.IsShown(list[from], setup) then return false end
  local s = table.remove(list, from)
  local shown = {}
  for i, x in ipairs(list) do if Spells.IsShown(x, setup) then shown[#shown + 1] = i end end
  local to
  if pos < 1 then pos = 1 end
  if pos > #shown then to = (shown[#shown] or 0) + 1 else to = shown[pos] end
  if to == from then return false end
  table.insert(list, to, s)
  save(setup, list)
  return true
end

-- Move a shown spell to the top or bottom ("top" | "bottom") of the shown spells.
function Spells.MoveTo(spells, setup, key, where)
  return Spells.Place(spells, setup, key, where == "top" and 1 or math.huge)
end

-- Turn a spell on or off in a setup. Turning one on puts it after the last shown spell.
function Spells.Show(spells, setup, key, on)
  if type(setup) ~= "table" then return false end
  if type(setup.spells) ~= "table" then setup.spells = {} end
  if not on then setup.spells[key] = nil; return true end
  if setup.spells[key] then return false end
  local list = Spells.All(spells, setup)
  local from = indexOf(list, key)
  if from then
    local s = table.remove(list, from)
    local last = 0
    for i, x in ipairs(list) do if Spells.IsShown(x, setup) then last = i end end
    table.insert(list, last + 1, s)
    save(setup, list)
  end
  setup.spells[key] = true
  return true
end

-- Cooldown length in seconds: user override, else client base cooldown, else preset, else 0.
local warned = {}
function Spells.Cooldown(spell)
  if type(spell.cdOverride) == "number" and spell.cdOverride > 0 then return spell.cdOverride end
  if GetSpellBaseCooldown and spell.ids then
    for _, id in ipairs(spell.ids) do
      local ms = ns.plain(ns.safe(GetSpellBaseCooldown, id), "number")
      if ms and ms > 0 then return ms / 1000 end
    end
  end
  if type(spell.cd) == "number" and spell.cd > 0 then return spell.cd end
  if not warned[spell.key or spell.name] then
    warned[spell.key or spell.name] = true
    ns.Print(("No cooldown length known for %s. Set one with /fcds cd %s <seconds>."):format(
      tostring(spell.name), tostring(spell.key or spell.name)))
  end
  return 0
end
