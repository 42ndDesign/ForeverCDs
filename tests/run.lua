-- Offline tests for Spells.lua and Tracker.lua under Lua 5.1 with a stubbed WoW API.
-- Run from the repo root: lua tests/run.lua
local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function near(a, b, tol, msg)
  if type(a) ~= "number" or math.abs(a - b) > (tol or 0.01) then
    error((msg or "") .. " expected ~" .. tostring(b) .. ", got " .. tostring(a), 2)
  end
end

---------------------------------------------------------------------------
-- WoW API stub
---------------------------------------------------------------------------
-- Any use of a secret other than issecretvalue, tostring or == raises, as in game.
local function boom() error("secret value used", 2) end
local SECRET = setmetatable({}, {
  __tostring = function() return "<secret>" end,
  __index = boom, __newindex = boom, __call = boom, __concat = boom, __len = boom,
  __lt = boom, __le = boom, __add = boom, __sub = boom, __mul = boom, __div = boom,
  __mod = boom, __pow = boom, __unm = boom,
})
local clock, wall = 1000, 1700000000
local units = {}      -- token -> { guid, name, class, level }
local raid = false
local auras = {}      -- token -> list of aura tables

function GetTime() return clock end
function time() return wall end
function issecretvalue(v) return v == SECRET end
function IsInRaid() return raid end
function IsInGroup() return raid or units.party1 ~= nil end
function GetNumGroupMembers() local n = 0; for k in pairs(units) do if k:match("^raid") then n = n + 1 end end; return n end
function GetNumSubgroupMembers() local n = 0; for k in pairs(units) do if k:match("^party") then n = n + 1 end end; return n end
function UnitGUID(u) return units[u] and units[u].guid end
function UnitName(u) return units[u] and units[u].name end
function GetRealmName() return "Realm" end
function UnitClass(u) local x = units[u]; if x then return x.class, x.class end end
function UnitLevel(u) return units[u] and units[u].level or 0 end
function UnitIsConnected(u) return units[u] and not units[u].offline end
function UnitIsDeadOrGhost(u) return units[u] and units[u].dead or false end
function IsPlayerSpell(id) return units.player and units.player.known and units.player.known[id] or false end
local spellNames = { [16190] = "Mana Tide Totem", [29166] = "Innervate", [20484] = "Rebirth", [99999] = "Innervate", [6346] = "Fear Ward" }
C_Spell = {
  GetSpellName = function(id) if id == SECRET then return SECRET end return spellNames[id] end,
  GetSpellCooldown = function() return nil end,
}
C_UnitAuras = { GetAuraDataByIndex = function(u, i) return auras[u] and auras[u][i] end }
local sent, sendResult = {}, 0   -- addon messages; 0 = Success, anything else is refused
C_ChatInfo = { SendAddonMessage = function(prefix, msg, ch) sent[#sent + 1] = { prefix, msg, ch }; return sendResult end }
Enum = { SendAddonMessageResult = { Success = 0, Throttled = 3 },
  DamageMeterType = { DamageDone = 0, HealingDone = 2 }, AddOnRestrictionType = { Combat = 0 } }
local meter = { sessions = { { sessionID = 7 } }, spells = {} }   -- spells[type][guid] = { {spellID, totalAmount} }
local restricted = 0
C_RestrictedActions = { GetAddOnRestrictionState = function() return restricted end }
C_DamageMeter = {
  GetAvailableCombatSessions = function() return meter.sessions end,
  GetCombatSessionSourceFromID = function(_sid, mt, guid)
    if meter.secret then return SECRET end
    local list = {}
    for _, e in ipairs((meter.spells[mt] or {})[guid] or {}) do list[#list + 1] = { spellID = e[1], totalAmount = e[2] } end
    return { combatSpells = list }
  end,
}

local ns = {}
for _, f in ipairs({ "Util.lua", "Spells.lua", "Profiles.lua", "Tracker.lua", "Talents.lua", "Sync.lua" }) do
  local chunk = assert(loadfile(f))
  chunk("ForeverCDs", ns)
end
ns.Print = function() end
local T, Spells = ns.Tracker, ns.Spells
local Pr = ns.Profiles

-- A v3 DB with presets and an initialised profile for this character.
local function profileDB(char)
  local db = { version = 3, spells = {}, sync = true }
  Spells.FillPresets(db.spells)
  Pr.Init(db, char or "Me - Realm")
  ns.db = db
  return db
end

local function freshDB()
  profileDB()
  Spells.ClearCache()
  T.Reset()
  if ns.Sync then ns.Sync.Reset() end
end

-- Turn a spell on (or off with on == false) in both setups, or one kind.
local function enable(key, on, kind)
  local p = ns.Profile()
  for _, k in ipairs(kind and { kind } or { "party", "raid" }) do
    p[k].spells[key] = (on ~= false) or nil
  end
end

local function party(list)
  units = {}
  for token, u in pairs(list) do units[token] = u end
  raid = false
  T.RebuildRoster()
end

local ME = { guid = "Player-1-ME", name = "Me", class = "PRIEST", level = 60 }
local DRU = { guid = "Player-1-DRU", name = "Leaf", class = "DRUID", level = 60 }
local FERAL = { guid = "Player-1-FER", name = "Claw", class = "DRUID", level = 45 }
local LOW = { guid = "Player-1-LOW", name = "Sprout", class = "DRUID", level = 20 }

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
test("default setups show Innervate only", function()
  freshDB()
  for _, kind in ipairs({ "party", "raid" }) do
    local on = {}
    for k in pairs(ns.Profile()[kind].spells) do on[#on + 1] = k end
    eq(#on, 1, kind); eq(on[1], "innervate", kind)
  end
  eq(ns.db.spells.innervate.enabled, nil, "catalog has no enabled flag")
end)

test("rank matching by id and by name", function()
  freshDB()
  local inn = ns.db.spells.innervate
  eq(Spells.Matches(29166, inn), true, "known id")
  eq(Spells.Matches(99999, inn), true, "unknown rank matched by name")
  eq(Spells.Matches(6346, inn), false, "other spell")
  eq(Spells.Matches(nil, inn, "Innervate"), true, "name only")
end)

test("presets never overwrite user edits", function()
  freshDB()
  ns.db.spells.innervate.cdOverride = 300
  Spells.FillPresets(ns.db.spells)
  eq(ns.db.spells.innervate.cdOverride, 300)
  eq(ns.db.spells.fearward.enabled, nil)
end)

test("cooldown length: override > base > preset", function()
  freshDB()
  local inn = ns.db.spells.innervate
  eq(Spells.Cooldown(inn), 360)
  GetSpellBaseCooldown = function() return 180000 end
  eq(Spells.Cooldown(inn), 180)
  inn.cdOverride = 200
  eq(Spells.Cooldown(inn), 200)
  GetSpellBaseCooldown = function() return SECRET end
  inn.cdOverride = nil
  eq(Spells.Cooldown(inn), 360, "secret base falls back to preset")
  GetSpellBaseCooldown = nil
end)

---------------------------------------------------------------------------
-- Roster and eligibility
---------------------------------------------------------------------------
test("every druid at minLevel shows, any spec", function()
  freshDB()
  party({ player = ME, party1 = DRU, party2 = FERAL, party3 = LOW })
  local list = T.Eligible(ns.db.spells.innervate)
  table.sort(list)
  eq(#list, 2)
  eq(list[1], DRU.guid); eq(list[2], FERAL.guid)
end)

test("raid roster uses raid tokens", function()
  freshDB()
  units = { player = ME, raid1 = ME, raid2 = DRU }
  raid = true
  T.RebuildRoster()
  eq(ns.roster[DRU.guid].unit, "raid2")
  eq(T.GUIDForUnit("player"), ME.guid)
end)

---------------------------------------------------------------------------
-- Casts and state transitions
---------------------------------------------------------------------------
test("assumed -> cooldown -> ready", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  eq(T.GetState(DRU.guid, "innervate"), "assumed")
  T.OnCast("party1", "cast-1", 29166)
  local st, rem = T.GetState(DRU.guid, "innervate")
  eq(st, "cooldown"); near(rem, 360)
  clock = clock + 100
  st, rem = T.GetState(DRU.guid, "innervate")
  eq(st, "cooldown"); near(rem, 260)
  clock = clock + 261
  eq(T.GetState(DRU.guid, "innervate"), "ready")
end)

test("non-group tokens are ignored", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  units.target = DRU
  T.OnCast("target", "c", 29166)
  eq(T.GetState(DRU.guid, "innervate"), "assumed")
end)

test("duplicate events within 0.75 s count once", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 29166)
  local start = ns.cds[DRU.guid].innervate.start
  clock = clock + 0.5
  T.OnCast("party1", "c", 29166)
  eq(ns.cds[DRU.guid].innervate.start, start, "dedupe kept first")
  clock = clock + 1
  T.OnCast("party1", "c2", 29166)
  eq(ns.cds[DRU.guid].innervate.start, clock, "later cast replaces")
end)

test("secret spell id with secret name changes nothing", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", SECRET)
  eq(T.GetState(DRU.guid, "innervate"), "assumed")
end)

test("debug log saves every cast event, secrets marked, capped", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  ns.debug = true
  T.OnCast("nameplate1", SECRET, SECRET)
  T.OnCast("party1", "c", 29166)
  local log = ns.db.debugLog
  eq(#log, 3)
  assert(log[1]:find("unit=nameplate1 guid=- id=<secret> name=<secret>", 1, true), log[1])
  assert(log[1]:find("secret: id name castGUID", 1, true), log[1])
  assert(log[2]:find("unit=party1 guid=Player-1-DRU id=29166 name=Innervate", 1, true), log[2])
  assert(log[3]:find("-> tracked innervate, 360 s", 1, true), log[3])
  for _ = 1, ns.DEBUG_LOG_MAX + 5 do ns.Debug("x") end
  eq(#ns.db.debugLog, ns.DEBUG_LOG_MAX)
  ns.debug = false
  ns.Debug("off")
  eq(ns.db.debugLog[#ns.db.debugLog], "x", "nothing logged while off")
end)

test("debug log names hidden buff fields, once per unit per 5 s", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  ns.debug = true
  auras.party1 = { { spellId = SECRET, name = SECRET, sourceUnit = "party1", expirationTime = 5, duration = 10 } }
  T.ScanAuras("party1")
  T.ScanAuras("party1")
  local log = ns.db.debugLog
  eq(#log, 1)
  assert(log[1]:find("aura unit=party1 combat=? hidden 1:spellId,name", 1, true), log[1])
  auras.party1 = { SECRET }
  clock = clock + 6
  T.ScanAuras("party1")
  assert(ns.db.debugLog[2]:find("hidden 1:aura", 1, true), ns.db.debugLog[2])
  auras.party1 = nil
  ns.debug = false
end)

test("secret guid changes nothing", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.unitGUID.party1 = nil
  local saved = UnitGUID
  UnitGUID = function() return SECRET end
  T.OnCast("party1", "c", 29166)
  UnitGUID = saved
  eq(T.GetState(DRU.guid, "innervate"), "assumed")
end)

test("disabled spells are not tracked", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 20484)
  eq(ns.cds[DRU.guid], nil)
end)

test("dead or offline is unavailable, timer keeps running", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 29166)
  DRU.dead = true
  T.RefreshAllStatus()
  local st, _, _, unavailable = T.GetState(DRU.guid, "innervate")
  eq(st, "cooldown"); eq(unavailable, true)
  DRU.dead = nil
end)

---------------------------------------------------------------------------
-- Source priority
---------------------------------------------------------------------------
test("aura only fills an empty slot", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  auras.player = { { spellId = 29166, name = "Innervate", sourceUnit = "party1", expirationTime = clock + 15, duration = 20 } }
  T.ScanAuras("player")
  local rec = ns.cds[DRU.guid].innervate
  eq(rec.source, "aura"); near(rec.start, clock - 5)
  T.OnCast("party1", "c", 29166)
  eq(ns.cds[DRU.guid].innervate.source, "cast")
  T.ScanAuras("player")
  eq(ns.cds[DRU.guid].innervate.source, "cast", "aura did not replace cast")
  auras = {}
end)

test("secret aura fields are skipped", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  auras.player = { { spellId = SECRET, name = SECRET, sourceUnit = "party1", expirationTime = clock + 15, duration = 20 } }
  T.ScanAuras("player")
  eq(ns.cds[DRU.guid], nil)
  auras = {}
end)

test("a member's own report and a seen cast rank the same: newest wins", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  eq(T.OnSync(DRU.guid, "innervate", 100), true)
  eq(ns.cds[DRU.guid].innervate.source, "sync")
  near(select(2, T.GetState(DRU.guid, "innervate")), 100)
  clock = clock + 1
  T.OnCast("party1", "c", 29166)
  eq(ns.cds[DRU.guid].innervate.source, "cast")
  eq(T.OnSync(DRU.guid, "innervate", 0), true, "their client says ready")
  eq(T.GetState(DRU.guid, "innervate"), "ready")
end)

test("sync messages parse and validate", function()
  local key, rem = ns.Sync.Parse("C|innervate|120")
  eq(key, "innervate"); eq(rem, 120)
  eq(ns.Sync.Parse("C|innervate|-5"), nil)
  eq(ns.Sync.Parse("X|innervate|5"), nil)
  eq(ns.Sync.Parse("C|inn ervate|5"), nil)
end)

---------------------------------------------------------------------------
-- Own cooldown
---------------------------------------------------------------------------
test("own cooldown: GCD and secret ignored, real cooldown applied", function()
  freshDB()
  local meDru = { guid = "Player-1-ME", name = "Me", class = "DRUID", level = 60 }
  party({ player = meDru })
  local inn = ns.db.spells.innervate
  T.ApplySelfCooldown(meDru.guid, inn, { startTime = clock, duration = 1.5, isOnGCD = true }, clock)
  eq(ns.cds[meDru.guid], nil, "gcd ignored")
  T.ApplySelfCooldown(meDru.guid, inn, SECRET, clock)
  eq(ns.cds[meDru.guid], nil, "secret ignored")
  T.ApplySelfCooldown(meDru.guid, inn, { startTime = clock - 10, duration = 360, isOnGCD = false }, clock)
  eq(ns.cds[meDru.guid].innervate.source, "self")
  near(select(2, T.GetState(meDru.guid, "innervate")), 350)
  -- client says ready: confirmed ready
  T.ApplySelfCooldown(meDru.guid, inn, { startTime = 0, duration = 0, isOnGCD = false }, clock + 5)
  eq(T.GetState(meDru.guid, "innervate", clock + 5), "ready")
end)

test("own client 'no cooldown' right after a cast is ignored", function()
  freshDB()
  local meDru = { guid = "Player-1-ME", name = "Me", class = "DRUID", level = 60 }
  party({ player = meDru })
  T.OnCast("player", "c", 29166)
  T.ApplySelfCooldown(meDru.guid, ns.db.spells.innervate, { startTime = 0, duration = 0 }, clock + 0.2)
  eq(T.GetState(meDru.guid, "innervate"), "cooldown")
end)

---------------------------------------------------------------------------
-- Persistence and leaving the group
---------------------------------------------------------------------------
test("persistence round trip across sessions", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 29166)
  clock = clock + 60
  local db = {}
  T.Save(db)
  near(db.saved[DRU.guid].innervate.endsAt, wall + 300)
  -- New session: GetTime restarts, wall clock moves 100 s.
  T.Reset()
  clock, wall = 50, wall + 100
  T.Restore(db)
  party({ player = ME, party1 = DRU })
  local st, rem = T.GetState(DRU.guid, "innervate")
  eq(st, "cooldown"); near(rem, 200)
end)

test("expired saved records are dropped", function()
  freshDB()
  local db = { saved = { [DRU.guid] = { innervate = { endsAt = wall - 1, duration = 360, source = "cast" } } } }
  T.Restore(db)
  eq(ns.cds[DRU.guid], nil)
end)

test("a departed player's running cooldown outlives the 30-minute retention", function()
  freshDB()
  enable("layonhands")
  local PAL = { guid = "Player-1-PAL", name = "Holy", class = "PALADIN", level = 60 }
  party({ player = ME, party1 = PAL })
  T.Start(PAL.guid, "layonhands", clock, 3600, "cast")
  party({ player = ME })
  clock = clock + 1801
  T.RebuildRoster()
  eq(ns.cds[PAL.guid] ~= nil, true, "still running, kept")
  party({ player = ME, party1 = PAL })
  local st, rem = T.GetState(PAL.guid, "layonhands")
  eq(st, "cooldown"); near(rem, 1799)
  party({ player = ME })
  clock = clock + 1801
  T.RebuildRoster()
  eq(ns.cds[PAL.guid], nil, "purged once expired and past retention")
end)

test("sync sender: full name wins, an ambiguous short name matches nobody", function()
  freshDB()
  local A = { guid = "Player-1-A", name = "Bob", class = "DRUID", level = 60 }
  local B = { guid = "Player-2-B", name = "Bob", class = "DRUID", level = 60 }
  party({ player = ME, party1 = A, party2 = B })
  ns.roster[B.guid].fullName = "Bob-Other"
  eq(T.GUIDByName("Bob"), A.guid, "same-realm full name")
  eq(T.GUIDByName("Bob-Other"), B.guid, "cross-realm full name")
  eq(T.GUIDByName("Bob-Third"), nil, "short name shared by two")
  eq(T.GUIDByName("Leaf-Elsewhere"), nil, "not grouped")
end)

test("sync rejects oversized numbers before formatting", function()
  eq(ns.Sync.Parse("C|innervate|7200"), "innervate")
  eq(ns.Sync.Parse("C|innervate|7201"), nil)
  eq(ns.Sync.Parse("C|innervate|99999999999999999999"), nil)
  freshDB()
  party({ player = ME, party1 = DRU })
  ns.Sync.OnMessage("FCDS", "C|innervate|99999999999999999999", "PARTY", "Leaf")
  eq(ns.cds[DRU.guid], nil)
  ns.Sync.OnMessage("FCDS", "C|innervate|100", "PARTY", "Leaf")
  near(select(2, T.GetState(DRU.guid, "innervate")), 100)
end)

test("records kept 30 minutes after leaving", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 29166)
  party({ player = ME })
  eq(ns.roster[DRU.guid], nil)
  T.RebuildRoster()
  eq(ns.cds[DRU.guid] ~= nil, true, "kept")
  clock = clock + 1801
  T.RebuildRoster()
  eq(ns.cds[DRU.guid], nil, "purged")
end)

test("spell icon from C_Spell.GetSpellTexture's two return values", function()
  freshDB()
  local saved = C_Spell.GetSpellTexture
  C_Spell.GetSpellTexture = function(_id) return 136048, 136048 end   -- iconID, originalIconID
  eq(Spells.IconOf(ns.db.spells.innervate), 136048)
  C_Spell.GetSpellTexture = saved
  Spells.ClearCache()
end)

test("panel order and cooldown source", function()
  freshDB()
  ns.db.spells.zzcustom = { key = "zzcustom", name = "Aaa Custom", class = "MAGE", ids = { 1 }, cd = 10 }
  local list = Spells.Sorted(ns.db.spells)
  eq(list[1].key, "innervate"); eq(list[#list].key, "zzcustom")
  eq(Spells.CooldownSource(ns.db.spells.innervate), "preset")
  ns.db.spells.innervate.cdOverride = 100
  eq(Spells.CooldownSource(ns.db.spells.innervate), "override")
  eq(ns.db.spells.powerinfusion.talent, true)
end)

test("time text", function()
  eq(ns.TimeText(125), "2:05")
  eq(ns.TimeText(59.2), "60")
  eq(ns.TimeText(9.1), "10")
  eq(ns.TimeText(0), "")
end)

---------------------------------------------------------------------------
-- Talents
---------------------------------------------------------------------------
-- Stub trait API: inspectTalents[guid] = { {spellID, name, ranks}, ... }
local inspectTalents, inspected = {}, nil
local notified = {}
Constants = { TraitConsts = { INSPECT_TRAIT_CONFIG_ID = -1 } }
C_Traits = {
  GetConfigInfo = function(_cid) return { treeIDs = { 1 } } end,
  GetTreeNodes = function() local t = {}; for i = 1, #(inspectTalents[inspected] or {}) do t[i] = i end; t[#t + 1] = 99; return t end,
  GetNodeInfo = function(_cid, node)
    local x = (inspectTalents[inspected] or {})[node]
    if not x then return { ranksPurchased = 0 } end
    return { ranksPurchased = x[3] or 1, activeEntry = { entryID = node } }
  end,
  GetEntryInfo = function(_cid, entry) return { definitionID = entry } end,
  GetDefinitionInfo = function(def) local x = inspectTalents[inspected][def]; return { spellID = x[1], overrideName = x[2] } end,
}
function NotifyInspect(u) notified[#notified + 1] = u end
function CanInspect() return true end
function ClearInspectPlayer() end
function InCombatLockdown() return false end
local TL = ns.Talents

local SHA = { guid = "Player-1-SHA", name = "Tide", class = "SHAMAN", level = 60 }
local SHB = { guid = "Player-1-SHB", name = "Storm", class = "SHAMAN", level = 60 }

local function talentDB()
  freshDB()
  enable("manatidetotem")
  ns.db.talents = {}
  TL.pending, TL.failed, TL.tries, TL.last, TL.paused = nil, {}, {}, -100, nil
  notified = {}
end

test("unchecked talent players stay listed", function()
  talentDB()
  party({ player = ME, party1 = SHA, party2 = SHB })
  eq(#T.Eligible(ns.db.spells.manatidetotem), 2)
  eq(TL.Has(SHA.guid, ns.db.spells.manatidetotem), nil)
end)

test("inspect queue requests, reads, hides players without the talent", function()
  talentDB()
  party({ player = ME, party1 = SHA, party2 = SHB })
  inspectTalents[SHA.guid] = { { 16190, "Mana Tide Totem" }, { 16180, "Healing Grace", 3 } }
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  TL.Tick()
  eq(#notified, 1, "one request")
  local first = TL.pending.guid
  TL.Tick()
  eq(#notified, 1, "waits for the reply")
  inspected = first; TL.OnInspectReady(first)
  eq(TL.pending, nil)
  clock = clock + 2.1
  TL.Tick()
  eq(#notified, 2, "second request after the interval")
  local second = TL.pending.guid
  inspected = second; TL.OnInspectReady(second)
  local mt = ns.db.spells.manatidetotem
  eq(TL.Has(SHA.guid, mt), true)
  eq(TL.Has(SHB.guid, mt), false)
  local list = T.Eligible(mt)
  eq(#list, 1); eq(list[1], SHA.guid)
  clock = clock + 2.1
  TL.Tick()
  eq(#notified, 2, "nothing left to inspect")
end)

test("talent match by name when the ID differs", function()
  talentDB()
  party({ player = ME, party1 = SHA })
  inspectTalents[SHA.guid] = { { 1234567, "Mana Tide Totem" } }
  TL.Tick(); inspected = SHA.guid; TL.OnInspectReady(SHA.guid)
  eq(TL.Has(SHA.guid, ns.db.spells.manatidetotem), true)
end)

test("no inspects in combat; timeouts back off", function()
  talentDB()
  party({ player = ME, party1 = SHA })
  InCombatLockdown = function() return true end
  TL.Tick()
  eq(#notified, 0, "combat")
  InCombatLockdown = function() return false end
  TL.Tick()
  eq(#notified, 1)
  clock = clock + 5
  TL.Tick()   -- times out
  eq(TL.pending, nil); eq(TL.failed[SHA.guid] ~= nil, true)
  clock = clock + 3
  TL.Tick()
  eq(#notified, 1, "backing off")
  clock = clock + 20
  TL.Tick()
  eq(#notified, 2, "retried")
end)

test("a seen cast proves the talent", function()
  talentDB()
  party({ player = ME, party1 = SHB })
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  TL.Tick(); inspected = SHB.guid; TL.OnInspectReady(SHB.guid)
  local mt = ns.db.spells.manatidetotem
  eq(#T.Eligible(mt), 0)
  T.OnCast("party1", "c", 16190)
  eq(TL.Has(SHB.guid, mt), true)
  eq(#T.Eligible(mt), 1)
end)

test("an expired record does not override a negative inspect", function()
  talentDB()
  party({ player = ME, party1 = SHB })
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  local mt = ns.db.spells.manatidetotem
  T.Start(SHB.guid, "manatidetotem", clock, 300, "sync")
  TL.Tick(); inspected = SHB.guid; TL.OnInspectReady(SHB.guid)
  eq(#T.Eligible(mt), 1, "running cooldown still shows")
  clock = clock + 301
  eq(#T.Eligible(mt), 0, "hidden once it has run out")
end)

test("a partial inspect never hides a player", function()
  talentDB()
  party({ player = ME, party1 = SHA })
  local mt = ns.db.spells.manatidetotem
  inspectTalents[SHA.guid] = { { 17364, "Stormstrike" } }
  local saved = C_Traits.GetNodeInfo
  C_Traits.GetNodeInfo = function(cid, node)
    if node == 99 then return { ranksPurchased = SECRET } end
    return saved(cid, node)
  end
  TL.Tick(); inspected = SHA.guid; TL.OnInspectReady(SHA.guid)
  C_Traits.GetNodeInfo = saved
  eq(TL.Has(SHA.guid, mt), nil, "unknown, not false")
  eq(#T.Eligible(mt), 1)
  eq(TL.failed[SHA.guid] ~= nil, true, "retried later")
end)

test("an inspect with no talents found is not a negative", function()
  talentDB()
  party({ player = ME, party1 = SHA })
  inspectTalents[SHA.guid] = {}
  TL.Tick(); inspected = SHA.guid; TL.OnInspectReady(SHA.guid)
  eq(TL.Has(SHA.guid, ns.db.spells.manatidetotem), nil)
end)

test("an unreadable inspect reply backs off instead of looping", function()
  talentDB()
  party({ player = ME, party1 = SHA, party2 = SHB })
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  local saved = C_Traits.GetConfigInfo
  C_Traits.GetConfigInfo = function() if inspected == SHA.guid then return nil end return saved() end
  local seen = {}
  for _ = 1, 4 do
    TL.Tick()
    local g = TL.pending and TL.pending.guid
    if g then seen[g] = (seen[g] or 0) + 1; inspected = g; TL.OnInspectReady(g) end
    clock = clock + 2.1
  end
  C_Traits.GetConfigInfo = saved
  eq(seen[SHA.guid], 1, "unreadable player asked once")
  eq(seen[SHB.guid], 1, "other player got their turn")
  eq(TL.tries[SHA.guid], 1)
end)

test("stale or dirty negatives become unknown", function()
  talentDB()
  party({ player = ME, party1 = SHB })
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  local mt = ns.db.spells.manatidetotem
  TL.Tick(); inspected = SHB.guid; TL.OnInspectReady(SHB.guid)
  eq(TL.Has(SHB.guid, mt), false)
  TL.MarkDirty(SHB.guid)
  eq(TL.Has(SHB.guid, mt), nil, "dirty")
  TL.Cache()[SHB.guid].dirty = nil
  wall = wall + TL.STALE + 1
  eq(TL.Has(SHB.guid, mt), nil, "stale")
end)

local MESHA = { guid = "Player-1-ME", name = "Me", class = "SHAMAN", level = 60, known = {} }

test("own talent: the spellbook answers no, even over an old dirty entry", function()
  talentDB()
  party({ player = MESHA })
  local mt = ns.db.spells.manatidetotem
  -- Saved by an older version, then marked dirty at login.
  TL.Cache()[MESHA.guid] = { t = wall - 10, names = {}, ids = {}, n = 16, dirty = true }
  eq(TL.Has(MESHA.guid, mt), false)
  eq(#T.Eligible(mt), 0)
  wall = wall + TL.STALE + 1
  eq(TL.Has(MESHA.guid, mt), false, "still no after 30 minutes")
end)

test("own talent: the spellbook answers yes, by rank or by name", function()
  talentDB()
  party({ player = MESHA })
  local mt = ns.db.spells.manatidetotem
  MESHA.known = { [17359] = true }
  eq(TL.Has(MESHA.guid, mt), true, "a higher rank")
  MESHA.known = { [1230001] = true }
  C_Spell.GetSpellInfo = function(q) if q == "Mana Tide Totem" then return { spellID = 1230001 } end end
  eq(TL.Has(MESHA.guid, mt), true, "Forever's own ID, found by name")
  C_Spell.GetSpellInfo = nil
  MESHA.known = {}
end)

test("own talent read is retried when it failed at login", function()
  talentDB()
  party({ player = MESHA })
  local saved = IsPlayerSpell
  IsPlayerSpell = nil   -- no spellbook answer: the trait read has to work
  local cid
  C_ClassTalents = { GetActiveConfigID = function() return cid end }
  inspectTalents[MESHA.guid] = { { 17364, "Stormstrike" } }
  inspected = MESHA.guid
  eq(TL.ReadSelf(), false, "not loaded yet")
  cid = 7
  clock = clock + 31
  TL.Tick()
  eq(TL.Has(MESHA.guid, ns.db.spells.manatidetotem), false, "read on a later tick")
  IsPlayerSpell, C_ClassTalents = saved, nil
end)

test("talent check off shows everyone", function()
  talentDB()
  party({ player = ME, party1 = SHB })
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  TL.Tick(); inspected = SHB.guid; TL.OnInspectReady(SHB.guid)
  ns.db.talentCheck = false
  eq(#T.Eligible(ns.db.spells.manatidetotem), 1)
end)


---------------------------------------------------------------------------
-- Sync
---------------------------------------------------------------------------
local Sy = ns.Sync
local PAL = { guid = "Player-1-PAL", name = "Light", class = "PALADIN", level = 60 }

local function syncSetup(me)
  freshDB()
  sent, sendResult = {}, 0
  party({ player = me or ME, party1 = DRU, party2 = PAL })
end
local function sentKinds()
  local out = {}
  for _, m in ipairs(sent) do out[#out + 1] = m[2]:sub(1, 1) end
  return table.concat(out)
end

test("sync messages decode and reject junk", function()
  local m = Sy.Decode("H|2|layonhands=1234,divineintervention=-,blessingofprotection=?,bad=99999,x y=1")
  eq(m.kind, "H"); eq(m.proto, 2); eq(#m.entries, 3)
  eq(m.entries[1][1], "layonhands"); eq(m.entries[1][2], 1234)
  eq(m.entries[2][2], "-"); eq(m.entries[3][2], "?")
  eq(Sy.Decode("R|2").kind, "R")
  eq(Sy.Decode("C|innervate|30").kind, "C")
  eq(#Sy.Decode("H|2|").entries, 0)
  eq(Sy.Decode("Z|2"), nil)
  eq(Sy.Decode(string.rep("x", 300)), nil)
end)

test("hello splits to fit 255 bytes and round-trips", function()
  local entries = {}
  for i = 1, 30 do entries[i] = { "customspellnumber" .. i, i * 10 } end
  local msgs = Sy.Encode(entries)
  assert(#msgs > 1, "split")
  local back = {}
  for _, msg in ipairs(msgs) do
    assert(#msg <= 255, #msg)
    for _, e in ipairs(Sy.Decode(msg).entries) do back[#back + 1] = e end
  end
  eq(#back, 30); eq(back[30][1], "customspellnumber30"); eq(back[30][2], 300)
end)

test("own state covers every spell of our class, switched on or not", function()
  local me = { guid = "Player-1-ME2", name = "Me", class = "PALADIN", level = 60, known = { [633] = true, [1022] = true } }
  syncSetup(me)
  eq(Spells.IsTracked(ns.db.spells.layonhands), false, "default: off")
  T.OnCast("player", "c", 633)
  local entries = Sy.OwnState()
  local got = {}
  for _, e in ipairs(entries) do got[e[1]] = e[2] end
  eq(got.layonhands, 3600, "own cast recorded although switched off")
  eq(got.blessingofprotection, "?", "known, never seen")
  eq(got.divineintervention, "-", "not in the spellbook")
  eq(got.innervate, nil, "other classes' spells left out")
end)

test("joining asks once, sends state on change, heartbeat, not otherwise", function()
  local me = { guid = "Player-1-ME2", name = "Me", class = "PALADIN", level = 60, known = { [633] = true } }
  syncSetup(me)
  Sy.Tick(clock)
  Sy.Tick(clock + 1)
  eq(sentKinds(), "HR", "our state, then a request for theirs")
  Sy.Tick(clock + 2)
  eq(#sent, 2, "nothing new")
  T.OnCast("player", "c", 633)
  Sy.Tick(clock + 3)
  eq(#sent, 3); assert(sent[3][2]:find("layonhands=3597", 1, true), sent[3][2])
  eq(sent[3][3], "PARTY")
  Sy.Tick(clock + 3 + Sy.HEARTBEAT + 1)
  eq(#sent, 4, "heartbeat")
end)

test("a refused send is retried with the time left at retry", function()
  local me = { guid = "Player-1-ME2", name = "Me", class = "PALADIN", level = 60, known = { [633] = true } }
  syncSetup(me)
  Sy.Tick(clock); Sy.Tick(clock + 1)
  T.OnCast("player", "c", 633)
  sendResult = 3
  local n = #sent
  Sy.Tick(clock)
  eq(#sent, n + 1, "tried")
  Sy.Tick(clock + 2)
  eq(#sent, n + 1, "waits before retrying")
  sendResult = 0
  Sy.Tick(clock + 60)
  assert(sent[#sent][2]:find("layonhands=3540", 1, true), sent[#sent][2])
  Sy.Tick(clock + 61)
  eq(#sent, n + 2, "delivered once")
end)

test("a request is answered within a few seconds", function()
  local me = { guid = "Player-1-ME2", name = "Me", class = "PALADIN", level = 60, known = { [633] = true } }
  syncSetup(me)
  Sy.Tick(clock); Sy.Tick(clock + 1)
  local n = #sent
  Sy.OnMessage("FCDS", "R|2", "PARTY", "Leaf")
  Sy.Tick(clock + 0.5)
  eq(#sent, n, "not instantly")
  Sy.Tick(clock + Sy.REPLY_MAX + 0.1)
  eq(#sent, n + 1); eq(sent[n + 1][2]:sub(1, 2), "H|")
end)

test("a member's hello starts timers and hides spells they lack", function()
  syncSetup()
  enable("layonhands")
  enable("divineintervention")
  enable("blessingofprotection")
  eq(#T.Eligible(ns.db.spells.divineintervention), 1, "unknown: listed")
  Sy.OnMessage("FCDS", "H|2|blessingofprotection=0,divineintervention=-,layonhands=1800", "PARTY", "Light")
  eq(#T.Eligible(ns.db.spells.divineintervention), 0, "says they lack it")
  local state, left, rec = T.GetState(PAL.guid, "layonhands")
  eq(state, "cooldown"); near(left, 1800); eq(rec.source, "sync")
  eq(T.GetState(PAL.guid, "blessingofprotection"), "ready", "reported ready, not assumed")
  eq(Sy.Known(PAL.guid, "layonhands"), true)
end)

test("a member who reports a talent spell is listed even if an inspect said no", function()
  talentDB()
  party({ player = ME, party1 = SHB })
  inspectTalents[SHB.guid] = { { 17364, "Stormstrike" } }
  TL.Tick(); inspected = SHB.guid; TL.OnInspectReady(SHB.guid)
  eq(#T.Eligible(ns.db.spells.manatidetotem), 0, "inspect says no")
  Sy.OnMessage("FCDS", "H|2|manatidetotem=0", "PARTY", "Storm")
  eq(#T.Eligible(ns.db.spells.manatidetotem), 1, "their client says yes")
end)

test("sync off sends and reads nothing", function()
  syncSetup()
  ns.db.sync = false
  Sy.Tick(clock); Sy.Tick(clock + 1)
  eq(#sent, 0)
  enable("layonhands")
  Sy.OnMessage("FCDS", "H|2|layonhands=100", "PARTY", "Light")
  eq(ns.cds[PAL.guid], nil)
end)

test("solo sends nothing; an old client's cast message still counts", function()
  freshDB()
  sent = {}
  party({ player = ME })
  Sy.Tick(clock)
  eq(#sent, 0)
  party({ player = ME, party1 = DRU })
  Sy.OnMessage("FCDS", "C|innervate|100", "PARTY", "Leaf")
  near(select(2, T.GetState(DRU.guid, "innervate")), 100)
end)


---------------------------------------------------------------------------
-- After combat
---------------------------------------------------------------------------
local function meterSetup()
  freshDB()
  enable("layonhands")
  enable("soulstoneresurrection")
  meter.sessions, meter.spells, meter.secret, restricted = { { sessionID = 7 } }, {}, nil, 0
  party({ player = ME, party1 = DRU, party2 = PAL })
end

test("after combat: a heal on the meter starts the timer at the fight's end", function()
  meterSetup()
  meter.spells[2] = { [PAL.guid] = { { 25914, 900 }, { 10310, 4000 } } }
  eq(T.AfterCombat(clock), true)
  local state, left, rec = T.GetState(PAL.guid, "layonhands")
  eq(state, "cooldown"); near(left, 3600); eq(rec.source, "meter")
  clock = clock + 10
  T.AfterCombat(clock)
  near(select(2, T.GetState(PAL.guid, "layonhands")), 3590, 0.01, "same total, not restarted")
end)

test("after combat: a bigger total in the same session is a new use", function()
  meterSetup()
  meter.spells[2] = { [PAL.guid] = { { 10310, 4000 } } }
  T.AfterCombat(clock)
  clock = clock + 3700
  T.AfterCombat(clock)
  eq(T.GetState(PAL.guid, "layonhands"), "ready", "same total: no new use")
  meter.spells[2][PAL.guid][1][2] = 8000
  T.AfterCombat(clock)
  eq(T.GetState(PAL.guid, "layonhands"), "cooldown")
end)

test("after combat: the meter never replaces a better record or another class", function()
  meterSetup()
  T.OnSync(PAL.guid, "layonhands", 100)
  meter.spells[2] = { [PAL.guid] = { { 10310, 4000 } }, [DRU.guid] = { { 10310, 4000 } } }
  T.AfterCombat(clock)
  near(select(2, T.GetState(PAL.guid, "layonhands")), 100, 0.01, "their own report stays")
  eq(ns.cds[DRU.guid], nil, "a druid can't have Lay on Hands")
end)

test("after combat: secret meter data waits, restriction is detected", function()
  meterSetup()
  meter.secret = true
  meter.spells[2] = { [PAL.guid] = { { 10310, 4000 } } }
  eq(T.AfterCombat(clock), false)
  eq(ns.cds[PAL.guid], nil)
  restricted = 1
  eq(T.Restricted(), true)
  restricted = 0
  eq(T.Restricted(), false)
  meter.secret = nil
  eq(T.AfterCombat(clock), true)
  eq(T.GetState(PAL.guid, "layonhands"), "cooldown")
end)

test("after combat: buffs still up are read again", function()
  meterSetup()
  local WL = { guid = "Player-1-WL", name = "Lock", class = "WARLOCK", level = 60 }
  party({ player = ME, party1 = WL })
  auras.player = { { spellId = 20765, name = "Soulstone Resurrection", sourceUnit = "party1", expirationTime = clock + 1700, duration = 1800 } }
  T.AfterCombat(clock)
  local state, left, rec = T.GetState(WL.guid, "soulstoneresurrection")
  eq(state, "cooldown"); near(left, 1700); eq(rec.source, "aura")
  auras.player = nil
end)

test("debug: hidden casts are checked again after combat", function()
  meterSetup()
  ns.debug = true
  T.OnCast("party2", SECRET, SECRET)
  eq(#T.hiddenCasts, 1)
  T.AfterCombat(clock)
  eq(#T.hiddenCasts, 0)
  local last = ns.db.debugLog[#ns.db.debugLog]
  assert(last:find("hidden cast by Light", 1, true) and last:find("still secret", 1, true), last)
  ns.debug = false
end)

---------------------------------------------------------------------------
-- Profiles
---------------------------------------------------------------------------
local function v2DB()
  local db = {
    version = 2, sync = true, spells = {},
    layout = { point = "TOPLEFT", x = 100, y = 500, scale = 1.2, width = 200, rowHeight = 22, style = "icons", grow = "up", locked = true, ui = true },
    party = { mode = "frames", point = "BOTTOM", relativePoint = "TOP", x = 0, y = 2, size = 24, spacing = 3, grow = "left", timerText = false, self = false, framePattern = "Foo%d" },
    show = { solo = true, party = true, raid = false, self = false },
    alerts = { ready = true, readySound = false, cast = true, players = { leaf = true } },
  }
  Spells.FillPresets(db.spells)
  for _, s in pairs(db.spells) do s.enabled = false end
  db.spells.innervate.enabled = true
  db.spells.rebirth.enabled = true
  return db
end

test("migration: v2 settings become the Default profile", function()
  local db = v2DB()
  Pr.Migrate(db)
  eq(db.version, 3)
  local d = db.profiles.Default
  eq(d.showSolo, true)
  eq(d.alerts.cast, true); eq(d.alerts.players.leaf, true)
  for _, k in ipairs({ "party", "raid" }) do
    local s = d[k]
    eq(s.spells.innervate, true, k); eq(s.spells.rebirth, true, k); eq(s.spells.fearward, nil, k)
    eq(s.layout.point, "TOPLEFT", k); eq(s.layout.width, 200, k); eq(s.layout.ui, true, k)
    eq(s.frames.point, "BOTTOM", k); eq(s.frames.framePattern, "Foo%d", k); eq(s.frames.mode, nil, k)
    eq(s.self, false, k)
  end
  eq(d.party.show, true); eq(d.raid.show, false)
  eq(d.party.mode, "frames"); eq(d.raid.mode, "window")
  eq(db.spells.innervate.enabled, nil); eq(db.spells.fearward.enabled, nil)
  eq(db.layout, nil); eq(db.party, nil); eq(db.show, nil); eq(db.alerts, nil)
  d.party.layout.x = 1
  eq(d.raid.layout.x, 100, "setups are copies")
end)

test("migration: runs once", function()
  local db = v2DB()
  Pr.Migrate(db)
  db.profiles.Default.party.spells.tranquility = true
  Pr.Migrate(db)
  eq(db.profiles.Default.party.spells.tranquility, true)
end)

test("migration: presets missing from a v2 DB keep their default", function()
  local db = v2DB()
  db.spells.innervate = nil       -- on by default, never stored
  Pr.Migrate(db)
  local d = db.profiles.Default
  eq(d.party.spells.innervate, true); eq(d.raid.spells.innervate, true)
  eq(d.party.spells.rebirth, true, "stored entries still count")
  eq(d.party.spells.fearward, nil, "stored off stays off")

  local db2 = v2DB()
  db2.spells = nil                -- no spells table at all
  Pr.Migrate(db2)
  local d2 = db2.profiles.Default
  eq(d2.party.spells.innervate, true); eq(d2.raid.spells.innervate, true)
  eq(d2.party.spells.rebirth, nil)
end)

test("profiles: Init repairs setups and sub-tables of the wrong type", function()
  local db = { version = 3, spells = {} }
  Spells.FillPresets(db.spells)
  db.profiles = {
    Default = { party = "oops", raid = { spells = 5, order = { DRUID = "x", PALADIN = { "layonhands" } }, layout = "bad" }, alerts = "no" },
    Other = { party = { order = "nope", frames = true }, alerts = { ready = true, players = "leaf" } },
  }
  Pr.Init(db, "Me - Realm")
  local d = db.profiles.Default
  eq(type(d.party), "table"); eq(d.party.spells.innervate, true); eq(d.party.layout.width, 180)
  eq(type(d.raid.spells), "table"); eq(d.raid.spells.innervate, true)
  eq(table.concat(d.raid.order, ","),
    "innervate,rebirth,tranquility,layonhands,blessingofprotection,divineintervention,fearward,powerinfusion,manatidetotem,reincarnation,soulstoneresurrection",
    "per-class order flattened, bad class dropped, good one kept")
  eq(d.raid.layout.width, 180); eq(d.raid.frames.grow, "right")
  eq(type(d.alerts), "table"); eq(d.alerts.ready, false); eq(type(d.alerts.players), "table")
  local o = db.profiles.Other
  eq(type(o.party.order), "table"); eq(o.party.frames.size, 20)
  eq(o.alerts.ready, true); eq(type(o.alerts.players), "table")
  eq(type(o.raid), "table")
  ns.db = db
  Spells.Ordered(db.spells, d.raid)  -- no error on the repaired order
end)

test("profiles: the window shows the previewed setup, else the group type's", function()
  raid = false
  eq(Pr.ShownKind(nil), "party"); eq(Pr.ShownKind("raid"), "raid"); eq(Pr.ShownKind("bogus"), "party")
  raid = true
  eq(Pr.ShownKind(nil), "raid"); eq(Pr.ShownKind("party"), "party")
  raid = false
end)

test("profiles: a new character gets a copy of Default", function()
  local db = v2DB()
  Pr.Migrate(db)
  Pr.Init(db, "Alt - Realm")
  eq(db.profileKeys["Alt - Realm"], "Alt - Realm")
  eq(Pr.name, "Alt - Realm")
  local alt = db.profiles["Alt - Realm"]
  eq(alt.party.spells.rebirth, true)
  alt.party.spells.rebirth = nil
  eq(db.profiles.Default.party.spells.rebirth, true, "copy, not shared")
end)

test("profiles: a known character keeps its profile", function()
  local db = v2DB()
  Pr.Migrate(db)
  db.profileKeys["Main - Realm"] = "Default"
  Pr.Init(db, "Main - Realm")
  eq(Pr.name, "Default")
  eq(db.profiles["Main - Realm"], nil)
end)

test("profiles: a fresh install gets defaults", function()
  local db = { version = 3, spells = {} }
  Spells.FillPresets(db.spells)
  Pr.Init(db, "New - Realm")
  local p = db.profiles["New - Realm"]
  eq(p.party.spells.innervate, true); eq(p.raid.spells.innervate, true); eq(p.party.spells.rebirth, nil)
  eq(p.party.mode, "window"); eq(p.raid.layout.width, 180); eq(p.party.frames.grow, "right")
  eq(type(db.profiles.Default), "table")
end)

test("profiles: unreadable character name uses Default, no mapping", function()
  local saved = units
  units = {}
  local db = { version = 3, spells = {} }
  Pr.Init(db)
  units = saved
  eq(Pr.name, "Default"); eq(Pr.key, nil); eq(next(db.profileKeys), nil)
end)

test("profiles: Resolve adopts the character's profile once the name reads", function()
  local saved = units
  units = {}
  local db = { version = 3, spells = {} }
  ns.db = db
  Pr.Init(db)
  eq(Pr.Resolve(), false, "still unreadable")
  units = { player = { name = "Late", guid = "Player-1" } }
  local changed = 0
  local old = Pr.onChange; Pr.onChange = function() changed = changed + 1 end
  eq(Pr.Resolve(), true)
  eq(Pr.key, "Late - Realm"); eq(Pr.name, "Late - Realm"); eq(db.profileKeys["Late - Realm"], "Late - Realm")
  eq(type(db.profiles["Late - Realm"]), "table"); eq(changed, 1)
  eq(Pr.Resolve(), false, "already resolved")
  Pr.onChange = old
  units = saved
end)

test("profiles: Resolve keeps a profile picked before the name read", function()
  local saved = units
  units = {}
  local db = { version = 3, spells = {} }
  ns.db = db
  Pr.Init(db)
  Pr.New("Healer")
  units = { player = { name = "Late", guid = "Player-1" } }
  eq(Pr.Resolve(), true)
  eq(Pr.name, "Healer"); eq(db.profileKeys["Late - Realm"], "Healer"); eq(db.profiles["Late - Realm"], nil)
  units = saved
end)

test("profiles: Ctx picks raid in a raid, party otherwise", function()
  profileDB()
  local p = ns.Profile()
  raid = false; eq(ns.Ctx(), p.party)
  raid = true; eq(ns.Ctx(), p.raid); eq(ns.Ctx("party"), p.party)
  raid = false
end)

test("profiles: New, Use and List", function()
  local db = profileDB()
  eq(Pr.New("Raid main"), true)
  eq(Pr.name, "Raid main"); eq(db.profileKeys["Me - Realm"], "Raid main")
  eq(Pr.New("Raid main"), false, "duplicate")
  eq(Pr.New(""), false, "empty")
  eq(table.concat(Pr.List(), ","), "Default,Me - Realm,Raid main")
  eq(Pr.Use("Default"), true); eq(Pr.name, "Default")
  eq(Pr.Use("Brand new"), true); eq(type(db.profiles["Brand new"]), "table")
end)

test("profiles: CopyFrom and CopyCtx make copies", function()
  local db = profileDB()
  db.profiles.Default.party.spells.rebirth = true
  eq(Pr.CopyFrom("Default"), true)
  eq(ns.Profile().party.spells.rebirth, true)
  ns.Profile().party.spells.rebirth = nil
  eq(db.profiles.Default.party.spells.rebirth, true, "source untouched")
  eq(Pr.CopyFrom(Pr.name), false, "self")
  eq(Pr.CopyFrom("Nope"), false, "missing")
  local p = ns.Profile()
  p.party.spells.tranquility = true; p.party.mode = "frames"
  eq(Pr.CopyCtx("party", "raid"), true)
  eq(ns.Profile().raid.spells.tranquility, true)
  eq(ns.Profile().raid.mode, "window", "raid stays on the window")
  ns.Profile().raid.spells.tranquility = nil
  eq(ns.Profile().party.spells.tranquility, true, "party untouched")
  eq(Pr.CopyCtx("party", "party"), false)
  eq(Pr.CopyCtx("party", "showSolo"), false, "not a setup")
  eq(Pr.CopyCtx("alerts", "raid"), false, "not a setup")
  eq(Pr.CopyCtx(nil, "raid"), false)
  eq(type(ns.Profile().alerts), "table", "alerts untouched")
end)

test("profiles: Reset", function()
  profileDB()
  ns.Profile().party.spells.rebirth = true
  ns.Profile().showSolo = true
  Pr.Reset()
  eq(ns.Profile().party.spells.rebirth, nil); eq(ns.Profile().showSolo, false)
  eq(ns.Profile().party.spells.innervate, true)
end)

test("profiles: Delete", function()
  local db = profileDB()
  Pr.New("Shared")
  db.profileKeys["Alt - Realm"] = "Shared"
  eq(Pr.Delete("Shared"), false, "active")
  Pr.Use("Default")
  eq(Pr.Delete("Default"), false, "Default stays")
  eq(Pr.Delete("Shared"), true)
  eq(db.profiles.Shared, nil)
  eq(db.profileKeys["Alt - Realm"], "Default")
  eq(Pr.Delete("Nope"), false)
end)

test("profiles: changes call onChange", function()
  profileDB()
  local n = 0
  Pr.onChange = function() n = n + 1 end
  Pr.New("X"); Pr.Use("Default"); Pr.CopyFrom("X"); Pr.CopyCtx("party", "raid"); Pr.Reset()
  Pr.onChange = nil
  eq(n, 5)
end)

local function keysOf(list)
  local out = {}
  for i, s in ipairs(list) do out[i] = s.key end
  return table.concat(out, ",")
end

test("shown vs tracked", function()
  profileDB()
  local p, reb = ns.Profile(), ns.db.spells.rebirth
  p.raid.spells.rebirth = true
  eq(Spells.IsTracked(reb), true)
  eq(Spells.IsShown(reb, p.raid), true)
  eq(Spells.IsShown(reb, p.party), false)
  raid = false; eq(Spells.IsShown(reb), false)
  raid = true; eq(Spells.IsShown(reb), true)
  raid = false
  eq(Spells.IsTracked(ns.db.spells.tranquility), false)
end)

test("order: unlisted spells by class, presets in default order", function()
  local db = profileDB()
  local s = ns.Profile().party
  for _, k in ipairs({ "rebirth", "layonhands", "fearward", "blessingofprotection" }) do s.spells[k] = true end
  db.spells.zzcustom = { key = "zzcustom", name = "Aaa Custom", class = "PALADIN", ids = { 1 }, cd = 10 }
  s.spells.zzcustom = true
  eq(keysOf(Spells.Ordered(db.spells, s)), "innervate,rebirth,blessingofprotection,layonhands,zzcustom,fearward")
end)

test("presets: Reincarnation added by hand gains the preset's IDs", function()
  local spells = { reincarnation = { key = "reincarnation", name = "Reincarnation", class = "SHAMAN", ids = { 21169 } } }
  Spells.FillPresets(spells)
  local r = spells.reincarnation
  eq(table.concat(r.ids, ","), "21169,20608"); eq(r.cd, 3600); eq(r.minLevel, 30)
  eq(Spells.presets.reincarnation.class, "SHAMAN")
end)

test("order: one list across classes; removed keys are skipped", function()
  local db = profileDB()
  local s = ns.Profile().party
  for _, k in ipairs({ "rebirth", "layonhands" }) do s.spells[k] = true end
  s.order = { "gone", "layonhands", "rebirth", "innervate" }
  eq(keysOf(Spells.Ordered(db.spells, s)), "layonhands,rebirth,innervate")
end)

test("order: Move swaps with the next shown spell, any class", function()
  local db = profileDB()
  local s = ns.Profile().party
  for _, k in ipairs({ "rebirth", "layonhands" }) do s.spells[k] = true end
  eq(keysOf(Spells.Ordered(db.spells, s)), "innervate,rebirth,layonhands")
  eq(Spells.Move(db.spells, s, "layonhands", -1), true)
  eq(Spells.Move(db.spells, s, "layonhands", -1), true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "layonhands,innervate,rebirth")
  eq(Spells.Move(db.spells, s, "layonhands", -1), false, "already first")
  eq(Spells.Move(db.spells, s, "rebirth", 1), false, "already last")
  eq(Spells.Move(db.spells, s, "tranquility", -1), false, "not shown")
  eq(#ns.Profile().raid.order, 0, "raid order untouched")
end)

test("order: MoveTo and Place", function()
  local db = profileDB()
  local s = ns.Profile().party
  for _, k in ipairs({ "rebirth", "layonhands", "fearward" }) do s.spells[k] = true end
  eq(Spells.MoveTo(db.spells, s, "fearward", "top"), true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "fearward,innervate,rebirth,layonhands")
  eq(Spells.MoveTo(db.spells, s, "fearward", "top"), false, "already top")
  eq(Spells.MoveTo(db.spells, s, "innervate", "bottom"), true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "fearward,rebirth,layonhands,innervate")
  eq(Spells.Place(db.spells, s, "innervate", 2), true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "fearward,innervate,rebirth,layonhands")
  eq(Spells.Place(db.spells, s, "fearward", 99), true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "innervate,rebirth,layonhands,fearward")
end)

test("order: turning a spell on puts it last among shown spells", function()
  local db = profileDB()
  local s = ns.Profile().party
  s.spells.layonhands = true
  Spells.MoveTo(db.spells, s, "layonhands", "top")
  eq(Spells.Show(db.spells, s, "rebirth", true), true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "layonhands,innervate,rebirth")
  Spells.Show(db.spells, s, "innervate", false)
  eq(keysOf(Spells.Ordered(db.spells, s)), "layonhands,rebirth")
  Spells.Show(db.spells, s, "innervate", true)
  eq(keysOf(Spells.Ordered(db.spells, s)), "layonhands,rebirth,innervate")
  eq(Spells.Show(db.spells, s, "innervate", true), false, "already on: stays put")
end)

test("order: a v0.3 per-class order flattens to the same window", function()
  local db = { version = 3, spells = {} }
  Spells.FillPresets(db.spells)
  db.spells.aacustom = { key = "aacustom", name = "Aaa", class = "DRUID", ids = { 2 }, cd = 5 }
  local setup = { spells = { innervate = true, rebirth = true, aacustom = true, layonhands = true, blessingofprotection = true },
    order = { DRUID = { "rebirth", "innervate" }, PALADIN = { "layonhands" } } }
  ns.db = db
  local before = keysOf(Spells.Ordered(db.spells, setup))
  eq(before, "rebirth,innervate,aacustom,layonhands,blessingofprotection")
  db.profiles = { Default = { party = setup } }
  Pr.Init(db, "Me - Realm")
  local p = db.profiles.Default.party
  eq(p.order[1], "rebirth", "now one list")
  eq(keysOf(Spells.Ordered(db.spells, p)), before)
end)

test("a spell shown only in raid is still recorded from a party cast", function()
  freshDB()
  enable("rebirth", true, "raid")
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 20484)
  eq(T.GetState(DRU.guid, "rebirth"), "cooldown")
end)

test("a spell on in neither setup is not recorded", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  T.OnCast("party1", "c", 20484)
  eq(ns.cds[DRU.guid] and ns.cds[DRU.guid].rebirth, nil)
end)

---------------------------------------------------------------------------
-- v0.4.2 fixes
---------------------------------------------------------------------------
test("CanCast: a member who reports lacking a spell can't cast it (frame mode uses this)", function()
  syncSetup()
  enable("divineintervention")
  local di = ns.db.spells.divineintervention
  eq(T.CanCast(PAL.guid, di), true, "no report yet")
  Sy.OnMessage("FCDS", "H|2|divineintervention=-", "PARTY", "Light")
  eq(T.CanCast(PAL.guid, di), false, "their client says no")
  eq(T.CanCast(DRU.guid, di), false, "wrong class")
  eq(T.CanCast("Player-1-NOBODY", di), false, "not in the group")
end)

test("sync: a report for a spell not shown yet is kept", function()
  syncSetup()
  enable("layonhands", false)
  eq(T.OnSync(PAL.guid, "layonhands", 600), true)
  enable("layonhands")
  local state, left = T.GetState(PAL.guid, "layonhands")
  eq(state, "cooldown"); near(left, 600)
  eq(T.OnSync(PAL.guid, "nosuchspell", 600), false, "unknown key")
end)

test("sync: a report longer than our cooldown is not cut short", function()
  freshDB()
  party({ player = ME, party1 = DRU })
  eq(T.OnSync(DRU.guid, "innervate", 500), true)   -- our Innervate is 360 s
  local state, left, rec = T.GetState(DRU.guid, "innervate")
  eq(state, "cooldown"); near(left, 500); eq(rec.duration, 500)
  T.OnSync(DRU.guid, "innervate", 100)
  eq(ns.cds[DRU.guid].innervate.duration, 360, "a shorter report uses our length")
end)

test("presets: a rewritten class is repaired", function()
  freshDB()
  ns.db.spells.innervate.class = "MAGE"
  Spells.FillPresets(ns.db.spells)
  eq(ns.db.spells.innervate.class, "DRUID")
end)

test("after combat: unreadable buffs mean try again", function()
  meterSetup()
  auras.player = { SECRET }
  eq(T.AfterCombat(clock), false)
  auras.player = nil
  eq(T.AfterCombat(clock), true)
end)

test("after combat: the encounter restriction counts too", function()
  local oldEnum, oldRA = Enum.AddOnRestrictionType, C_RestrictedActions
  Enum.AddOnRestrictionType = { Combat = 0, Encounter = 1 }
  local state = { [0] = 0, [1] = 1 }
  C_RestrictedActions = { GetAddOnRestrictionState = function(t) return state[t] end }
  eq(T.Restricted(), true, "encounter")
  state[1] = 0
  eq(T.Restricted(), false)
  Enum.AddOnRestrictionType, C_RestrictedActions = oldEnum, oldRA
end)

test("after combat: waits past 20 s, one wait at a time, gives up eventually", function()
  meterSetup()
  local queue = {}
  rawset(_G, "C_Timer", { After = function(d, fn) queue[#queue + 1] = { d, fn } end })
  local function run()
    local q = table.remove(queue, 1)
    if not q then return false end
    clock = clock + q[1]; q[2](); return true
  end
  meter.spells[2] = { [PAL.guid] = { { 10310, 4000 } } }
  restricted = 1
  T.OnCombatEnd()
  for _ = 1, 40 do run() end
  eq(ns.cds[PAL.guid], nil, "still restricted")
  eq(#queue, 1, "still waiting after 40 checks")
  T.OnCombatEnd()          -- a second fight ends: the first wait stops
  restricted = 0
  run(); run()
  eq(#queue, 0)
  eq(T.GetState(PAL.guid, "layonhands"), "cooldown")
  -- Never readable: stops after AFTER_GIVE_UP.
  restricted = 1
  T.OnCombatEnd()
  local n = 0
  while run() do n = n + 1; if n > 1000 then error("never gave up") end end
  restricted = 0
  rawset(_G, "C_Timer", nil)
end)

test("prune: old bookkeeping goes, current stays", function()
  syncSetup()
  T.recent["a"] = clock - 5
  T.recent["b"] = clock
  T.pendingCast["a"] = { t = clock - 60 }
  T.pendingCast["b"] = { t = clock }
  Sy.OnMessage("FCDS", "H|2|layonhands=0", "PARTY", "Light")
  party({ player = ME, party1 = DRU })    -- the paladin leaves
  eq(Sy.peers[PAL.guid] ~= nil, true, "kept while recent")
  clock = clock + T.RETAIN + 1
  T.Prune()
  eq(T.recent["a"], nil); eq(T.recent["b"], nil)
  eq(T.pendingCast["a"], nil)
  eq(Sy.peers[PAL.guid], nil, "left long ago")
  T.recent["c"] = clock; T.pendingCast["c"] = { t = clock }
  T.Prune()
  eq(T.recent["c"], clock); eq(T.pendingCast["c"] ~= nil, true)
end)

test("meter: totals from older sessions are dropped", function()
  meterSetup()
  meter.spells[2] = { [PAL.guid] = { { 10310, 4000 } } }
  T.ScanMeter(clock)
  eq(next(T.meterSeen) ~= nil, true)
  meter.sessions = { { sessionID = 7 }, { sessionID = 8 } }
  meter.spells = {}
  T.ScanMeter(clock)
  eq(next(T.meterSeen), nil)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
