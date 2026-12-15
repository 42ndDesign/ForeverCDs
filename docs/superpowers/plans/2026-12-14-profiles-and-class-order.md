# Profiles, Party/Raid Setups and Per-Class Spell Order Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers-extended-cc:subagent-driven-development (recommended) or superpowers-extended-cc:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Per-character profiles, each holding a Party setup and a Raid setup (spells shown, their order, window, frame mode, alerts), plus an options Spells tab organised by class with up/down priority arrows.

**Architecture:** A new `Profiles.lua` owns the saved-variable schema (v3), the v2→v3 migration, the character→profile map and profile operations, and exposes `ns.Profile()` / `ns.Ctx(kind)`. `Spells.lua` gains `IsShown` / `IsTracked` / `ForClass` / `Ordered` / `Move`. Every settings read in UI, Frames, Tracker, Talents and Config moves to `ns.Ctx()` / `ns.Profile()`. The options panel gets a Party/Raid switch, a per-class Spells tab and a Profiles tab (`OptionsProfiles.lua`).

**Tech Stack:** WoW addon, Lua 5.1, offline tests in `tests/run.lua` (stubbed WoW API), luacheck in CI (`.luacheckrc`).

**Spec:** `docs/superpowers/specs/2026-12-13-profiles-and-class-order-design.md`

## Global Constraints

- Lua 5.1 only (WoW client). No `goto`, no integer division, no `table.unpack` without the existing fallback.
- No new libraries. Profiles are hand-rolled.
- `ForeverCDs.toc` and `ForeverCDs_Camelot.toc` must stay byte-identical (CI runs `diff` on them).
- Every new WoW global read must be added to `read_globals` in `.luacheckrc`; every global written must be in `globals`. CI fails on unknown globals.
- Never touch the combat log. Guard WoW API reads with `ns.safe` / `ns.plain` as existing code does.
- Account-wide: spell catalog (`db.spells`, incl. custom spells and `cdOverride`), `sync`, `talentCheck`, `talents`, `saved`, `debugLog`, `probeLog`. Per profile: `showSolo`, `alerts`, `party`, `raid`. Catalog spells have no `enabled` field after migration.
- "Shown" = enabled in the current setup (window, frame strips, ready alerts). "Tracked" = enabled in either setup of the active profile (cast recording, sync intake, `Spells.Find`, cast alerts, talent inspect).
- Class rail order everywhere: DRUID, PALADIN, PRIEST, SHAMAN, WARLOCK, MAGE, HUNTER, ROGUE, WARRIOR.
- Raid frame mode is out of scope: `F.Active()` keeps returning false in a raid; the raid setup's `mode` stays `"window"`.
- Character key format: `Name - Realm`. Default profile name: `Default`.
- Run tests with `~/.local/lua51/bin/lua tests/run.lua` from the repo root (Task 0 installs it). Expected last line: `<N> passed, 0 failed`.

**User decisions (already made):**
- Profiles are per character, chosen from named profiles (AceDB-style); each profile has a Party and a Raid configuration.
- Everything visible differs per setup: spells on/off, spell order, window layout, frame-mode settings.
- Raid frame mode (strips on raid frames) is a separate follow-up, not in this plan.
- Spell catalog and cooldown overrides stay account-wide.
- Across classes the window uses a fixed class order; only spells within a class are reorderable.
- Reorder with up/down arrows, not drag-and-drop.
- The Spells tab Add row uses the selected class; the class dropdown is removed.
- Hand-rolled profiles, no AceDB.

## Decisions made while planning (deviations from the spec to note in review)

- `setup.order` starts empty; an empty or partial order list falls back to `Spells.ORDER` rank, then name. This gives the spec's "default order = Spells.ORDER" without writing it into every profile.
- The `Default` profile cannot be deleted (characters fall back to it).
- The "Reset options (keeps your spells)" button leaves the Alerts tab; reset lives on the Profiles tab. `/fcds reset` resets the active profile (both setups, including which spells are shown) plus sync, talent check and talent results; the spell catalog and other profiles are kept.
- If the character name or realm can't be read when the DB loads, the session uses `Default` without saving a mapping, and `PLAYER_LOGIN` retries.

---

## File Structure

| File | Responsibility |
|---|---|
| `Profiles.lua` (new) | Profile/setup defaults, v2→v3 migration, character mapping, `ns.Profile()`, `ns.Ctx()`, profile operations, `onChange` hook |
| `Spells.lua` | Catalog presets (no `enabled`), `CLASS_ORDER`, `IsShown`, `IsTracked`, `ForClass`, `Ordered`, `Move` |
| `Tracker.lua`, `Talents.lua` | Use `IsTracked` / `ns.Ctx().self` |
| `UI.lua` | Window reads `ns.Ctx().layout`, alerts read `ns.Profile().alerts`, re-applies layout when group type flips |
| `Frames.lua` | Reads `ns.Ctx("party")` |
| `Config.lua` | DB init calls Profiles, option scopes, slash commands (`ns.AddSpell`, `/fcds profile`, list, reset) |
| `Options.lua` | Party/Raid switch, setup-bound tabs, per-class Spells tab, shared widget table `O.ui` |
| `OptionsProfiles.lua` (new) | Profiles tab |
| `tests/run.lua` | Offline tests |

---

### Task 0: Local Lua 5.1 toolchain

**Goal:** A working `lua` and `luac` 5.1 at `~/.local/lua51/bin` so the offline tests can run locally.

**Files:**
- None in the repo (installs to `~/.local/lua51`, source in `~/.local/src/lua-5.1.5`)

**Acceptance Criteria:**
- [ ] `~/.local/lua51/bin/lua -v` prints `Lua 5.1.5`
- [ ] `~/.local/lua51/bin/lua tests/run.lua` on the current branch prints `60 passed, 0 failed` (the existing suite, before any change)

**Verify:** `~/.local/lua51/bin/lua -v && ~/.local/lua51/bin/lua tests/run.lua | tail -1` → `Lua 5.1.5 ...` then `60 passed, 0 failed`

**Steps:**

- [ ] **Step 1: Build Lua 5.1.5 without readline**

```bash
mkdir -p ~/.local/src && cd ~/.local/src
curl -fsSLO https://www.lua.org/ftp/lua-5.1.5.tar.gz
tar xzf lua-5.1.5.tar.gz && cd lua-5.1.5
make posix
make install INSTALL_TOP=$HOME/.local/lua51
```

- [ ] **Step 2: Run the existing suite**

Run: `cd /home/jwilliams/projects/ForeverCDs && ~/.local/lua51/bin/lua tests/run.lua | tail -1`
Expected: `60 passed, 0 failed`. If the count differs, record the actual number; later tasks say "all pass", not a fixed count.

No commit (nothing in the repo changes).

---

### Task 1: Profiles module: schema, migration, character mapping

**Goal:** `Profiles.lua` with setup/profile defaults, `Migrate`, `Init`, `CharKey`, `GroupKind`, `ns.Profile()`, `ns.Ctx()`, loaded by both TOCs and the tests, with tests. Nothing calls it at runtime yet.

**Files:**
- Create: `Profiles.lua`
- Modify: `ForeverCDs.toc`, `ForeverCDs_Camelot.toc` (add `Profiles.lua` after `Spells.lua`)
- Modify: `.luacheckrc` (add `GetRealmName` to `read_globals`)
- Test: `tests/run.lua`

**Acceptance Criteria:**
- [ ] Migrating a v2 DB creates `profiles.Default` whose party and raid setups carry the old `layout`, `party` (as `frames`, minus `mode`), `show.party`/`show.raid` (as `show`), `show.self` (as `self`), and the set of `enabled` catalog keys; `showSolo` and `alerts` move to the profile; party `mode` keeps the old `party.mode`, raid `mode` is `"window"`
- [ ] After migration catalog spells have no `enabled`, top-level `layout`, `party`, `show`, `alerts` are gone, `version == 3`, and party/raid tables are independent copies
- [ ] Running `Migrate` on a v3 DB changes nothing
- [ ] `Init(db, "Alt - Realm")` for an unmapped character creates profile `Alt - Realm` as a copy of `Default` and maps it; a mapped character keeps its profile
- [ ] A fresh DB gets a `Default` profile whose setups show Innervate only
- [ ] With no readable player name, `Init` uses `Default` and saves no mapping
- [ ] `ns.Ctx()` returns the raid setup when `IsInRaid()` is true, else the party setup; `ns.Ctx("party")` always the party setup
- [ ] Both TOCs list `Profiles.lua` right after `Spells.lua` and are identical

**Verify:** `~/.local/lua51/bin/lua tests/run.lua | tail -1 && diff ForeverCDs.toc ForeverCDs_Camelot.toc` → `<N> passed, 0 failed`, no diff output

**Steps:**

- [ ] **Step 1: Load Profiles.lua in the test harness and stub GetRealmName**

In `tests/run.lua`, next to the existing `function UnitName(u) ...` stub (line ~41), add:

```lua
function GetRealmName() return "Realm" end
```

Change the load list (line ~71) to:

```lua
for _, f in ipairs({ "Util.lua", "Spells.lua", "Profiles.lua", "Tracker.lua", "Talents.lua", "Sync.lua" }) do
```

Right after `local T, Spells = ns.Tracker, ns.Spells` add:

```lua
local Pr = ns.Profiles

-- A v3 DB with presets and an initialised profile for this character.
local function profileDB(char)
  local db = { version = 3, spells = {}, sync = true }
  Spells.FillPresets(db.spells)
  Pr.Init(db, char or "Me - Realm")
  ns.db = db
  return db
end
```

- [ ] **Step 2: Write the failing tests**

Insert before the final `print(("%d passed, %d failed")...` line:

```lua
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

test("profiles: Ctx picks raid in a raid, party otherwise", function()
  profileDB()
  local p = ns.Profile()
  raid = false; eq(ns.Ctx(), p.party)
  raid = true; eq(ns.Ctx(), p.raid); eq(ns.Ctx("party"), p.party)
  raid = false
end)
```

- [ ] **Step 3: Run tests to verify they fail**

Run: `~/.local/lua51/bin/lua tests/run.lua`
Expected: fails to load with `cannot open Profiles.lua` (assert in loadfile).

- [ ] **Step 4: Write Profiles.lua**

```lua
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

function P.GroupKind()
  return ns.plain(ns.safe(IsInRaid), "boolean") and "raid" or "party"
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
    for key, s in pairs(type(db.spells) == "table" and db.spells or {}) do
      if type(s) == "table" and s.enabled then on[key] = true end
    end
    for _, kind in ipairs(P.KINDS) do
      local set = prof[kind]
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

-- Make sure Default exists, fill missing fields, and pick this character's profile.
-- charKey defaults to P.CharKey(); when unreadable, use Default without saving.
function P.Init(db, charKey)
  if type(db.profiles) ~= "table" then db.profiles = {} end
  if type(db.profileKeys) ~= "table" then db.profileKeys = {} end
  for name, prof in pairs(db.profiles) do
    if type(prof) ~= "table" then db.profiles[name] = nil end
  end
  if db.profiles[P.DEFAULT] == nil then db.profiles[P.DEFAULT] = P.NewProfile() end
  local template = P.NewProfile()
  for _, prof in pairs(db.profiles) do fill(prof, template) end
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
```

- [ ] **Step 5: Add Profiles.lua to both TOCs and GetRealmName to luacheck**

In both `ForeverCDs.toc` and `ForeverCDs_Camelot.toc`, insert a line `Profiles.lua` right after `Spells.lua`.

In `.luacheckrc`, in `read_globals`, change `"GetNumSubgroupMembers", "GetNumTalentTabs", "GetNumTalents",` to `"GetNumSubgroupMembers", "GetNumTalentTabs", "GetNumTalents", "GetRealmName",`.

- [ ] **Step 6: Run tests to verify they pass**

Run: `~/.local/lua51/bin/lua tests/run.lua | tail -1 && diff ForeverCDs.toc ForeverCDs_Camelot.toc`
Expected: `<N> passed, 0 failed` (existing count + 7), no diff output.

- [ ] **Step 7: Commit**

```bash
git add Profiles.lua ForeverCDs.toc ForeverCDs_Camelot.toc .luacheckrc tests/run.lua
git commit -m "Profiles: v3 schema, migration from v2, per-character profile mapping"
```

---

### Task 2: Profile operations

**Goal:** `Profiles.Use/New/CopyFrom/CopyCtx/Reset/Delete/List` with an `onChange` hook, with tests.

**Files:**
- Modify: `Profiles.lua` (append)
- Test: `tests/run.lua`

**Acceptance Criteria:**
- [ ] `New(name)` creates from defaults and switches; refuses an empty or existing name
- [ ] `Use(name)` switches and saves the mapping, creating the profile if missing
- [ ] `List()` returns profile names sorted
- [ ] `CopyFrom` deep-copies another profile over the active one; refuses itself or a missing name
- [ ] `CopyCtx(from, to)` deep-copies one setup over the other; a copy into raid keeps `mode = "window"`; refuses `from == to`
- [ ] `Reset()` replaces the active profile with defaults
- [ ] `Delete(name)` refuses the active profile, `Default`, and missing names; remaps characters that used it to `Default`
- [ ] `Use`, `New`, `CopyFrom`, `CopyCtx`, `Reset` call `Profiles.onChange` once each

**Verify:** `~/.local/lua51/bin/lua tests/run.lua | tail -1` → `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: Write the failing tests** (insert before the final `print`)

```lua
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `~/.local/lua51/bin/lua tests/run.lua`
Expected: `FAIL profiles: New, Use and List: ... attempt to call field 'New' (a nil value)` and similar for the other four.

- [ ] **Step 3: Append the operations to Profiles.lua**

```lua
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
function P.CopyCtx(from, to)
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
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `~/.local/lua51/bin/lua tests/run.lua | tail -1`
Expected: `<N> passed, 0 failed`

- [ ] **Step 5: Commit**

```bash
git add Profiles.lua tests/run.lua
git commit -m "Profiles: use, new, copy, copy setup, reset and delete"
```

---

### Task 3: Spells: shown, tracked and per-class order

**Goal:** `Spells.CLASS_ORDER`, `IsShown`, `IsTracked`, `ForClass`, `Ordered`, `Move`, with tests. Additive: existing callers are unchanged until Task 4.

**Files:**
- Modify: `Spells.lua` (add after `Spells.Sorted`)
- Test: `tests/run.lua`

**Acceptance Criteria:**
- [ ] `IsShown(spell, setup)` is true only when `setup.spells[spell.key] == true`; with no setup it uses `ns.Ctx()`
- [ ] `IsTracked(spell)` is true when either setup of the active profile has it on
- [ ] `ForClass(spells, setup, class)` returns every catalog spell of the class: first those in `setup.order[class]` (skipping keys not in the catalog or of another class), then the rest by `Spells.ORDER` rank, then name
- [ ] `Ordered(spells, setup)` returns shown spells grouped by `CLASS_ORDER`, then other classes by name, each class in `ForClass` order
- [ ] `Move(spells, setup, class, key, delta)` swaps within the class, writes the full key list to `setup.order[class]`, returns true; returns false past either end or for a key not in the class; never touches the other setup

**Verify:** `~/.local/lua51/bin/lua tests/run.lua | tail -1` → `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: Write the failing tests** (insert before the final `print`)

```lua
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

test("order: classes in rail order, presets in default order", function()
  local db = profileDB()
  local s = ns.Profile().party
  for _, k in ipairs({ "rebirth", "layonhands", "fearward", "blessingofprotection" }) do s.spells[k] = true end
  db.spells.zzcustom = { key = "zzcustom", name = "Aaa Custom", class = "PALADIN", ids = { 1 }, cd = 10 }
  s.spells.zzcustom = true
  eq(keysOf(Spells.Ordered(db.spells, s)), "innervate,rebirth,blessingofprotection,layonhands,zzcustom,fearward")
end)

test("order: Move reorders within a class", function()
  local db = profileDB()
  local s = ns.Profile().party
  eq(Spells.Move(db.spells, s, "PALADIN", "layonhands", -1), true)
  eq(keysOf(Spells.ForClass(db.spells, s, "PALADIN")), "layonhands,blessingofprotection,divineintervention")
  eq(table.concat(s.order.PALADIN, ","), "layonhands,blessingofprotection,divineintervention")
  eq(Spells.Move(db.spells, s, "PALADIN", "layonhands", -1), false, "already first")
  eq(Spells.Move(db.spells, s, "PALADIN", "divineintervention", 1), false, "already last")
  eq(Spells.Move(db.spells, s, "PALADIN", "innervate", 1), false, "other class")
  eq(ns.Profile().raid.order.PALADIN, nil, "raid order untouched")
end)

test("order: unlisted spells go last, removed keys are skipped", function()
  local db = profileDB()
  local s = ns.Profile().party
  s.order.DRUID = { "gone", "rebirth", "innervate", "layonhands" }
  db.spells.aacustom = { key = "aacustom", name = "Aaa", class = "DRUID", ids = { 2 }, cd = 5 }
  eq(keysOf(Spells.ForClass(db.spells, s, "DRUID")), "rebirth,innervate,tranquility,aacustom")
end)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `~/.local/lua51/bin/lua tests/run.lua`
Expected: four FAIL lines, e.g. `attempt to call field 'IsTracked' (a nil value)`.

- [ ] **Step 3: Implement in Spells.lua** (insert after the `Spells.Sorted` function)

```lua
-- Class order of the options rail and of window sections.
Spells.CLASS_ORDER = { "DRUID", "PALADIN", "PRIEST", "SHAMAN", "WARLOCK", "MAGE", "HUNTER", "ROGUE", "WARRIOR" }

local PRESET_RANK = {}
for i, key in ipairs(Spells.ORDER) do PRESET_RANK[key] = i end

local function byDefault(a, b)
  local ra, rb = PRESET_RANK[a.key] or 1000, PRESET_RANK[b.key] or 1000
  if ra ~= rb then return ra < rb end
  local an, bn = a.name or a.key, b.name or b.key
  if an ~= bn then return an < bn end
  return a.key < b.key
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

-- Every catalog spell of one class, in this setup's priority order.
function Spells.ForClass(spells, setup, class)
  local list, seen = {}, {}
  local order = type(setup.order) == "table" and setup.order[class] or nil
  for _, key in ipairs(order or {}) do
    local s = spells[key]
    if type(s) == "table" and s.class == class and not seen[key] then
      list[#list + 1] = s; seen[key] = true
    end
  end
  local rest = {}
  for key, s in pairs(spells) do
    if type(s) == "table" and s.class == class and not seen[key] then rest[#rest + 1] = s end
  end
  table.sort(rest, byDefault)
  for _, s in ipairs(rest) do list[#list + 1] = s end
  return list
end

-- Shown spells of a setup: classes in rail order, each in its priority order.
function Spells.Ordered(spells, setup)
  local classes, seen = {}, {}
  for _, c in ipairs(Spells.CLASS_ORDER) do classes[#classes + 1] = c; seen[c] = true end
  local extra = {}
  for _, s in pairs(spells) do
    if type(s) == "table" and s.class and not seen[s.class] then extra[#extra + 1] = s.class; seen[s.class] = true end
  end
  table.sort(extra)
  for _, c in ipairs(extra) do classes[#classes + 1] = c end
  local out = {}
  for _, c in ipairs(classes) do
    for _, s in ipairs(Spells.ForClass(spells, setup, c)) do
      if Spells.IsShown(s, setup) then out[#out + 1] = s end
    end
  end
  return out
end

-- Move a spell up (delta -1) or down (+1) within its class. Saves the full order.
function Spells.Move(spells, setup, class, key, delta)
  local list = Spells.ForClass(spells, setup, class)
  local i
  for n, s in ipairs(list) do if s.key == key then i = n end end
  local j = i and i + delta
  if not j or j < 1 or j > #list then return false end
  list[i], list[j] = list[j], list[i]
  local keys = {}
  for n, s in ipairs(list) do keys[n] = s.key end
  if type(setup.order) ~= "table" then setup.order = {} end
  setup.order[class] = keys
  return true
end
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `~/.local/lua51/bin/lua tests/run.lua | tail -1`
Expected: `<N> passed, 0 failed`

- [ ] **Step 5: Commit**

```bash
git add Spells.lua tests/run.lua
git commit -m "Spells: shown vs tracked, per-class priority order and Move"
```

---

### Task 4: Runtime cutover to profiles

**Goal:** The addon runs on the v3 schema: DB init migrates and picks the profile; every settings read uses `ns.Ctx()` / `ns.Profile()`; `enabled` is gone from the catalog; the window switches layout when the group type flips; slash commands write to the current setup. The test suite runs on the new shape.

**Files:**
- Modify: `Spells.lua` (`FillPresets`, `Find`)
- Modify: `Tracker.lua:162,266,479`
- Modify: `Talents.lua:47`
- Modify: `UI.lua` (`SortedSpells`, layout reads, `ContextShown`, alerts, `UpdateMode`)
- Modify: `Frames.lua` (`Active`, `Skipped`, `ns.db.party` reads)
- Modify: `Config.lua` (defaults, `InitDB`, options table, `getOpt`/`setOpt`/`setFromText`, `cmdList`, `cmdAdd` → `ns.AddSpell`, `cmdRemove`, `cmdAnchor`, `cmdReset`, `cmdAlert`, `cmdTalents`, `frames` command, HELP)
- Modify: `Options.lua` (minimal: lines that read `ns.db.layout`, `ns.db.party`, `ns.db.show`, `ns.db.alerts`, `spell.enabled`)
- Test: `tests/run.lua`

**Acceptance Criteria:**
- [ ] `grep -n "\.enabled" *.lua` matches only `Spells.lua` preset definitions (`enabled = true` on Innervate, read in `Profiles.NewSetup`) and `Profiles.lua` migration
- [ ] `grep -n "ns\.db\.\(layout\|party\|show\|alerts\)" *.lua` matches nothing
- [ ] Offline: a spell on only in the raid setup is recorded from a party cast; a spell on in neither setup is not recorded for another player
- [ ] Offline: default setups show Innervate only; `FillPresets` adds no `enabled` field
- [ ] Offline: all pre-existing tests pass after their `enabled` edits
- [ ] `~/.local/lua51/bin/luac -p *.lua` reports no syntax errors

**Verify:** `~/.local/lua51/bin/luac -p *.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1` → `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: Move the test harness to the new shape**

In `tests/run.lua` replace `freshDB` with:

```lua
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
```

Replace the test `"default list tracks Innervate only"` with:

```lua
test("default setups show Innervate only", function()
  freshDB()
  for _, kind in ipairs({ "party", "raid" }) do
    local on = {}
    for k in pairs(ns.Profile()[kind].spells) do on[#on + 1] = k end
    eq(#on, 1, kind); eq(on[1], "innervate", kind)
  end
  eq(ns.db.spells.innervate.enabled, nil, "catalog has no enabled flag")
end)
```

Replace the body of `"presets never overwrite user edits"` with:

```lua
  freshDB()
  ns.db.spells.innervate.cdOverride = 300
  Spells.FillPresets(ns.db.spells)
  eq(ns.db.spells.innervate.cdOverride, 300)
  eq(ns.db.spells.fearward.enabled, nil)
```

In `"own state covers every spell of our class, switched on or not"` replace `eq(ns.db.spells.layonhands.enabled, false, "default: off")` with `eq(Spells.IsTracked(ns.db.spells.layonhands), false, "default: off")`.

Then convert the remaining assignments:

```bash
sed -i -E 's/ns\.db\.spells\.([a-z]+)\.enabled = true/enable("\1")/; s/ns\.db\.spells\.([a-z]+)\.enabled = false/enable("\1", false)/' tests/run.lua
grep -n "enabled" tests/run.lua
```

Expected grep output: only the `enable` helper, `enable("...")` calls, `s.enabled = false`/`.enabled = true` lines inside `v2DB()`, and the two `enabled, nil` assertions.

Add the new tests (before the final `print`):

```lua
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
```

Run: `~/.local/lua51/bin/lua tests/run.lua`
Expected: failures (e.g. `default setups show Innervate only: catalog has no enabled flag expected nil, got true`, and "a spell shown only in raid..." since `Spells.Find` still checks `s.enabled`).

- [ ] **Step 2: Spells.lua — no `enabled` in the catalog; Find uses IsTracked**

Replace `Spells.FillPresets` with:

```lua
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
    end
  end
  for key, s in pairs(spells) do
    if type(s) == "table" then s.key = key end
  end
end
```

In `Spells.Find`, change the condition to:

```lua
    if type(s) == "table" and (Spells.IsTracked(s) or (class and s.class == class)) and Spells.Matches(id, s, name) then
```

and its comment to `-- First tracked spell matching the cast, or nil. With class, a spell of`.

- [ ] **Step 3: Tracker.lua and Talents.lua**

`Tracker.lua:162`:

```lua
  local showSelf = not ns.db or type(ns.db.profiles) ~= "table" or ns.Ctx().self ~= false
```

`Tracker.lua:266`: `if spell.enabled then` → `if ns.Spells.IsTracked(spell) then`

`Tracker.lua:479`: `if type(spell) ~= "table" or not spell.enabled then return false end` → `if type(spell) ~= "table" or not ns.Spells.IsTracked(spell) then return false end`

`Talents.lua:47`: `s.enabled and s.talent` → `ns.Spells.IsTracked(s) and s.talent`; and its comment `-- Classes that have a tracked talent spell, as a set.`

- [ ] **Step 4: UI.lua**

Replace `UI.SortedSpells`:

```lua
-- Spells shown in the current setup: classes in rail order, each in priority order.
function UI.SortedSpells()
  return ns.Spells.Ordered(ns.db.spells, ns.Ctx())
end
```

Replace `UI.ContextShown`:

```lua
-- Should the window be visible at all in this context?
function UI.ContextShown()
  local ctx = UI.Context()
  if ctx == "solo" then return ns.Profile().showSolo and true or false end
  return ns.Ctx(ctx).show and true or false
end
```

Replace `UI.UpdateMode`:

```lua
-- Group type changed: switch to that setup's window layout, re-pick window or frame mode.
function UI.UpdateMode()
  local kind = ns.Profiles.GroupKind()
  if UI.kind ~= kind then
    UI.kind = kind
    UI.ApplyLayout()
  end
  if ns.Frames then ns.Frames.Update() end
  UI.Refresh()
end
```

Then:

```bash
sed -i 's/ns\.db\.layout/ns.Ctx().layout/g; s/ns\.db\.alerts/ns.Profile().alerts/g' UI.lua
grep -n "ns\.db\.\(layout\|alerts\|show\)" UI.lua
```

Expected: no output.

- [ ] **Step 5: Frames.lua**

Replace `F.Active` and `F.Skipped`:

```lua
-- Frame mode applies in a party (never in a raid) when the Party setup picks it.
function F.Active()
  if not ns.db then return false end
  local setup = ns.Ctx("party")
  if setup.mode ~= "frames" then return false end
  local ctx = ns.UI.Context()
  if ctx == "raid" then return false end
  if ctx == "solo" then return ns.UI.test end
  return setup.show and true or false
end
```

```lua
function F.Skipped(guid)
  local setup = ns.Ctx("party")
  return guid == T.playerGUID and (not setup.frames.self or setup.self == false)
end
```

Then:

```bash
sed -i 's/ns\.db\.party/ns.Ctx("party").frames/g' Frames.lua
grep -n "ns\.db\.\(party\|show\)" Frames.lua
```

Expected: no output.

- [ ] **Step 6: Config.lua — defaults and InitDB**

Replace `DB_VERSION`, `ns.defaults` and `ns.InitDB`:

```lua
local DB_VERSION = 3

-- Account-wide settings. Everything you see (window, frames, spells shown,
-- alerts) lives in profiles: see Profiles.lua.
ns.defaults = {
  version = DB_VERSION,
  spells = {},
  sync = true,
  talentCheck = true,
  talents = {},
  saved = {},
}
```

```lua
function ns.InitDB()
  if type(ForeverCDsDB) ~= "table" then ForeverCDsDB = {} end
  local db = ForeverCDsDB
  local v = next(db) == nil and DB_VERSION or (tonumber(db.version) or 1)
  fill(db, ns.defaults)
  if type(db.spells) ~= "table" then db.spells = {} end
  -- v2: sync became the main way to see other players' cooldowns; on for everyone.
  if v < 2 then db.sync = true end
  -- v3: settings moved into per-character profiles.
  db.version = v
  ns.Profiles.Migrate(db)
  Spells.FillPresets(db.spells)
  ns.Profiles.Init(db)
  db.version = DB_VERSION
  ns.db = db
end
```

- [ ] **Step 7: Config.lua — option scopes**

Replace `ns.options`, `getOpt`, `setOpt` and `setFromText` (keep `findOpt`):

```lua
-- kind: bool | number | choice
-- scope: "ctx" (a setup: the current group type's, or o.ctx when fixed),
--        "profile" (the active profile) or "global" (account-wide).
ns.options = {
  { name = "lock",       scope = "ctx", path = { "layout", "locked" },  kind = "bool",   label = "Lock the window", apply = applyUI },
  { name = "scale",      scope = "ctx", path = { "layout", "scale" },   kind = "number", min = 0.5, max = 2, step = 0.1, label = "Window scale", apply = applyUI },
  { name = "width",      scope = "ctx", path = { "layout", "width" },   kind = "number", min = 100, max = 400, step = 10, label = "Row width (px)", apply = applyUI },
  { name = "rowheight",  scope = "ctx", path = { "layout", "rowHeight" }, kind = "number", min = 12, max = 40, step = 1, label = "Row height (px)", apply = applyUI },
  { name = "style",      scope = "ctx", path = { "layout", "style" },   kind = "choice", choices = { "bars", "icons" }, label = "Layout", apply = applyUI },
  { name = "grow",       scope = "ctx", path = { "layout", "grow" },    kind = "choice", choices = { "down", "up" }, label = "Window grows", apply = applyUI },
  { name = "solo",       scope = "profile", path = { "showSolo" },      kind = "bool",   label = "Show when solo", apply = applyFrames },
  { name = "partyshow",  scope = "ctx", ctx = "party", path = { "show" }, kind = "bool", label = "Show in a party", apply = applyFrames },
  { name = "raid",       scope = "ctx", ctx = "raid", path = { "show" },  kind = "bool", label = "Show in a raid", apply = applyFrames },
  { name = "self",       scope = "ctx", path = { "self" },              kind = "bool",   label = "Include yourself", apply = applyFrames },
  { name = "partymode",  scope = "ctx", ctx = "party", path = { "mode" }, kind = "choice", choices = { "window", "frames" }, label = "Party display (raids always use the window)", apply = applyFrames },
  { name = "point",      scope = "ctx", path = { "frames", "point" },   kind = "choice", choices = POINT_LIST, label = "Strip anchor point", apply = applyFrames },
  { name = "relpoint",   scope = "ctx", path = { "frames", "relativePoint" }, kind = "choice", choices = POINT_LIST, label = "Unit frame point", apply = applyFrames },
  { name = "x",          scope = "ctx", path = { "frames", "x" },       kind = "number", min = -200, max = 200, step = 1, label = "X offset (px)", apply = applyFrames },
  { name = "y",          scope = "ctx", path = { "frames", "y" },       kind = "number", min = -200, max = 200, step = 1, label = "Y offset (px)", apply = applyFrames },
  { name = "size",       scope = "ctx", path = { "frames", "size" },    kind = "number", min = 12, max = 48, step = 1, label = "Icon size (px)", apply = applyFrames },
  { name = "spacing",    scope = "ctx", path = { "frames", "spacing" }, kind = "number", min = 0, max = 16, step = 1, label = "Icon spacing (px)", apply = applyFrames },
  { name = "stripgrow",  scope = "ctx", path = { "frames", "grow" },    kind = "choice", choices = { "right", "left", "up", "down" }, label = "Icons grow", apply = applyFrames },
  { name = "timertext",  scope = "ctx", path = { "frames", "timerText" }, kind = "bool", label = "Timer text on icons", apply = applyFrames },
  { name = "selfstrip",  scope = "ctx", path = { "frames", "self" },    kind = "bool",   label = "Strip on your own frame", apply = applyFrames },
  { name = "readyalert", scope = "profile", path = { "alerts", "ready" }, kind = "bool", label = "Alert when a cooldown is ready" },
  { name = "readysound", scope = "profile", path = { "alerts", "readySound" }, kind = "bool", label = "Play a sound with the ready alert" },
  { name = "castalert",  scope = "profile", path = { "alerts", "cast" }, kind = "bool",  label = "Print tracked casts" },
  { name = "sync",       scope = "global", path = { "sync" },           kind = "bool",   label = "Share cooldowns with other ForeverCDs users" },
  { name = "talents",    scope = "global", path = { "talentCheck" },    kind = "bool",   label = "Check talents by inspecting (out of combat)", apply = function() T.RebuildRoster() end },
}

-- kind: "party" | "raid" | nil (the current group type). Fixed o.ctx wins.
local function optRoot(o, kind)
  if o.scope == "ctx" then return ns.Ctx(o.ctx or kind) end
  if o.scope == "profile" then return ns.Profile() end
  return ns.db
end

local function getOpt(o, kind)
  local t = optRoot(o, kind)
  for i = 1, #o.path - 1 do t = t[o.path[i]] end
  return t[o.path[#o.path]]
end

local function setOpt(o, v, kind)
  local t = optRoot(o, kind)
  for i = 1, #o.path - 1 do t = t[o.path[i]] end
  t[o.path[#o.path]] = v
  if o.apply then o.apply() end
  if ns.RefreshPanel then ns.RefreshPanel() end
end
```

In `setFromText`, add a `kind` parameter and pass it through: signature `local function setFromText(o, text, kind)`, `getOpt(o)` → `getOpt(o, kind)`, each `setOpt(o, v)` / `setOpt(o, n)` / `setOpt(o, c)` → `setOpt(o, v, kind)` / `setOpt(o, n, kind)` / `setOpt(o, c, kind)`.

- [ ] **Step 8: Config.lua — slash commands**

Replace `cmdList`:

```lua
local function onOff(on) return on and "|cff33ff33on|r" or "|cff999999off|r" end

local function cmdList()
  local prof = ns.Profile()
  local keys = {}
  for k in pairs(ns.db.spells) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local s = ns.db.spells[k]
    local ids = {}
    for _, id in ipairs(s.ids or {}) do ids[#ids + 1] = tostring(id) end
    ns.Print(("%s [%s] %s, ids %s, cd %ss%s - party %s, raid %s"):format(
      s.name or k, k, s.class or "?", table.concat(ids, ","), tostring(Spells.Cooldown(s)),
      s.cdOverride and " (override)" or "", onOff(prof.party.spells[k]), onOff(prof.raid.spells[k])))
  end
end
```

Replace `cmdAdd` with `ns.AddSpell` plus a thin `cmdAdd`:

```lua
-- Track a spell in one setup (kind nil = the current group type's). class sets
-- the spell's class; fallbackClass is used only for a new spell no preset knows.
-- Returns the catalog spell, or nil.
function ns.AddSpell(query, class, kind, fallbackClass)
  local setup = ns.Ctx(kind)
  local existing = Spells.Lookup(ns.db.spells, query)
  if existing then
    setup.spells[existing.key] = true
    if class then existing.class = class end
    ns.Print(("Tracking %s (%s)."):format(existing.name, existing.class or "?"))
    applyFrames()
    return existing
  end
  local id, name = Spells.Resolve(query)
  if not id or not name then
    ns.Print(("Couldn't find a spell called %q. Try its spell ID."):format(query))
    return nil
  end
  local presetKey, preset = Spells.PresetFor(id, name)
  if presetKey and ns.db.spells[presetKey] then
    local s = ns.db.spells[presetKey]
    setup.spells[presetKey] = true
    if class then s.class = class end
    ns.Print(("Tracking %s (%s)."):format(s.name, s.class))
    applyFrames()
    return s
  end
  class = class or (preset and preset.class) or fallbackClass
  if not class then
    ns.Print(("Which class casts %s? e.g. /fcds add %s DRUID"):format(name, query))
    return nil
  end
  local key = ns.KeyFor(name)
  -- Non-Latin names reduce to nothing; never collide with another spell's key.
  if key == "" or ns.db.spells[key] then key = "id" .. id end
  ns.db.spells[key] = { key = key, name = name, class = class, ids = { id } }
  setup.spells[key] = true
  Spells.ClearCache()
  ns.Print(("Tracking %s (%s, ID %d, cd %ss)."):format(name, class, id, tostring(Spells.Cooldown(ns.db.spells[key]))))
  applyFrames()
  return ns.db.spells[key]
end

local function cmdAdd(rest)
  local words = {}
  for w in rest:gmatch("%S+") do words[#words + 1] = w end
  local class
  if #words > 1 and Spells.CLASSES[words[#words]:upper()] then
    class = table.remove(words):upper()
  end
  local query = table.concat(words, " ")
  if query == "" then return ns.Print("Usage: /fcds add <spell name or ID> [CLASS]") end
  ns.AddSpell(query, class)
end
```

Replace `cmdRemove`:

```lua
-- Presets are switched off in both setups of the active profile; custom spells
-- leave the catalog and every profile.
local function cmdRemove(rest)
  local s = Spells.Lookup(ns.db.spells, rest)
  if not s then return ns.Print(("Not tracking %q. /fcds list shows the keys."):format(rest)) end
  if Spells.presets[s.key] then
    local prof = ns.Profile()
    prof.party.spells[s.key], prof.raid.spells[s.key] = nil, nil
  else
    ns.db.spells[s.key] = nil
    for _, prof in pairs(ns.db.profiles) do
      for _, kind in ipairs(ns.Profiles.KINDS) do prof[kind].spells[s.key] = nil end
    end
  end
  ns.Print(("Stopped tracking %s."):format(s.name))
  applyFrames()
end
```

In `cmdAnchor`, `local P = ns.db.party` → `local P = ns.Ctx().frames`.

Replace `cmdReset`:

```lua
local function cmdReset()
  ns.db.sync, ns.db.talentCheck, ns.db.talents = true, true, {}
  ns.Profiles.Reset()
  if UI.frame then UI.ApplyLayout() end
  applyFrames()
  ns.Print(("Profile %s reset. Spell list and other profiles kept."):format(ns.Profiles.name))
end
```

In `cmdAlert`, `ns.db.alerts.players = players` → `ns.Profile().alerts.players = players`.

In `cmdTalents`, `if s.enabled and s.talent then` → `if Spells.IsTracked(s) and s.talent then`.

In `onSlash`, the `frames` branch:

```lua
  elseif cmd == "frames" then
    local P = ns.Ctx().frames
    if rest == "" then return ns.Print("Frame pattern: " .. tostring(P.framePattern or "none")) end
    P.framePattern = (rest:lower() ~= "clear") and rest or nil
    F.noticed, F.scanCache = {}, {}
    applyFrames()
    ns.Print("Frame pattern: " .. tostring(P.framePattern or "none"))
```

In `HELP`, replace the reset line with:

```lua
  "/fcds reset - reset this character's profile, sync and talent results; keep the spell list and other profiles",
```

- [ ] **Step 9: Options.lua — minimal reads so the panel keeps working**

Exact replacements (Task 6 binds these to the Party/Raid switch later):

- Header (two places): `ns.db.layout.locked` → `ns.Ctx().layout.locked`
- Spells row toggle: `r.toggle = Toggle(r, nil, function(on) r.spell.enabled = on; ns.ApplyFrames(); O.Refresh() end)` → `r.toggle = Toggle(r, nil, function(on) ns.Ctx().spells[r.spell.key] = on or nil; ns.ApplyFrames(); O.Refresh() end)`
- Spells refresher: `local on = s.enabled and true or false` → `local on = Spells.IsShown(s)`
- Window refresher: `local L = ns.db.layout` → `local L = ns.Ctx().layout`
- `layoutMockStrip`: `local P = ns.db.party` → `local P = ns.Ctx("party").frames`
- Party refresher: `local P = ns.db.party` → `local S = ns.Ctx("party"); local P = S.frames`, then in that function `mode:Set(P.mode)` → `mode:Set(S.mode)`, `local alpha = P.mode == "frames" and 1 or 0.45` → `local alpha = S.mode == "frames" and 1 or 0.45`, `elseif P.mode ~= "frames" then` → `elseif S.mode ~= "frames" then`, and `(ns.db.show.self == false)` → `(S.self == false)`
- Alerts: `ns.db.alerts.players[n:lower()] = true` → `ns.Profile().alerts.players[n:lower()] = true`; `local A = ns.db.alerts` → `local A = ns.Profile().alerts`

Check: `grep -n "ns\.db\.\(layout\|party\|show\|alerts\)\|\.enabled" Options.lua` → no output.

- [ ] **Step 10: Run checks**

Run: `~/.local/lua51/bin/luac -p *.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -3`
Expected: no luac output; `<N> passed, 0 failed`.

Run: `grep -n "\.enabled" *.lua; grep -n "ns\.db\.\(layout\|party\|show\|alerts\)" *.lua`
Expected: `.enabled` only in `Spells.lua` (preset line for Innervate, the `s.enabled = nil` in `FillPresets`, `CATALOG_SKIP`), `Profiles.lua` (`p.enabled` in `NewSetup`, migration); the second grep prints nothing.

- [ ] **Step 11: Commit**

```bash
git add Spells.lua Tracker.lua Talents.lua UI.lua Frames.lua Config.lua Options.lua tests/run.lua
git commit -m "Run on profiles: party/raid setups drive the window, frames, alerts and tracking"
```

---

### Task 5: Profile switching and `/fcds profile`

**Goal:** Switching or editing a profile re-applies everything immediately; `/fcds profile [name]` lists or switches; the character mapping is retried at login if the name wasn't readable at load.

**Files:**
- Modify: `Config.lua` (`applyProfile`, `Profiles.onChange`, `cmdProfile`, HELP, `PLAYER_LOGIN`)

**Acceptance Criteria:**
- [ ] `ns.Profiles.onChange` is set to a function that rebuilds the roster, re-applies the window layout, updates frames and refreshes the panel
- [ ] `/fcds profile` prints every profile, marking the active one with `*`
- [ ] `/fcds profile <name>` switches (creating if missing) and prints `Profile: <name>`
- [ ] At `PLAYER_LOGIN`, if `ns.Profiles.key` is nil, `ns.Profiles.Init(ns.db)` runs again before the roster is built
- [ ] HELP lists `/fcds profile [name]`
- [ ] luac and the test suite pass

**Verify:** `~/.local/lua51/bin/luac -p Config.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1` → `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: Apply-on-change hook** (Config.lua, right after `applyFrames` is defined)

```lua
-- A different or edited profile: everything you see may have changed.
local function applyProfile()
  T.RebuildRoster()
  if UI.frame then UI.ApplyLayout() end
  applyFrames()
  if ns.RefreshPanel then ns.RefreshPanel() end
end
ns.Profiles.onChange = applyProfile
```

- [ ] **Step 2: `/fcds profile`** (Config.lua, before `onSlash`)

```lua
local function cmdProfile(rest)
  local P = ns.Profiles
  if rest == "" then
    for _, n in ipairs(P.List()) do ns.Print((n == P.name and "* " or "  ") .. n) end
    return ns.Print("/fcds profile <name> switches to a profile, creating it if needed.")
  end
  P.Use(rest)
  ns.Print("Profile: " .. P.name)
end
```

In `onSlash`, add before `elseif cmd == "alert" then cmdAlert(rest)`:

```lua
  elseif cmd == "profile" then cmdProfile(rest)
```

In `HELP`, add after the reset line:

```lua
  "/fcds profile [name] - list profiles, or switch this character to one (created if new)",
```

- [ ] **Step 3: Retry the character mapping at login**

In the `PLAYER_LOGIN` branch, right after `if not ns.db then ns.InitDB() end`, add:

```lua
    if not ns.Profiles.key then ns.Profiles.Init(ns.db) end
```

- [ ] **Step 4: Run checks**

Run: `~/.local/lua51/bin/luac -p Config.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1`
Expected: `<N> passed, 0 failed`

- [ ] **Step 5: Commit**

```bash
git add Config.lua
git commit -m "/fcds profile; re-apply everything when the profile changes"
```

---

### Task 6: Options panel: Party/Raid switch and setup-bound tabs

**Goal:** A `[ Party | Raid ]` switch in the panel header selects which setup the Spells, Window and Frames tabs edit; those tabs read and write that setup; the Frames tab (renamed) shows a raid notice; the Alerts tab reads the profile and labels what is per profile vs account-wide.

**Files:**
- Modify: `Options.lua`

**Acceptance Criteria:**
- [ ] `O.ctx` is set to `ns.Profiles.GroupKind()` each time the panel is shown
- [ ] The header shows "Editing [ Party | Raid ]" only on the Spells, Window and Frames tabs; clicking switches `O.ctx` and refreshes
- [ ] `get`/`set` helpers pass `O.ctx` to `ns.getOpt`/`ns.setOpt`; the Stepper callbacks on the Frames tab pass `O.ctx`
- [ ] The lock button toggles the selected setup's `layout.locked`
- [ ] Spells row toggle and `IsShown` use `ns.Ctx(O.ctx)`; Window tab reads `ns.Ctx(O.ctx).layout` and says which setup it edits; preview spell comes from `Spells.Ordered` for that setup
- [ ] Tab label is "Frames"; with Raid selected it shows only "Raids use the window for now. Attaching to raid frames is coming."
- [ ] Alerts tab shows "Alerts are saved in this character's profile. Sharing and the debug log apply to every character." and no reset button
- [ ] luac and tests pass

**Verify:** `~/.local/lua51/bin/luac -p Options.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1` → `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: Selected setup and helpers**

Near the top, after `ns.Options = O`, add:

```lua
O.ctx = "party"  -- setup the Spells, Window and Frames tabs edit
```

Replace the `get`/`set` helpers:

```lua
local function opt(name) return ns.findOpt(name) end
local function get(name) return ns.getOpt(opt(name), O.ctx) end
local function set(name, v) ns.setOpt(opt(name), v, O.ctx) end
```

- [ ] **Step 2: Header switch and lock button**

In `buildHeader`, replace the lock button creation and add the switch after `O.testBtn` is placed:

```lua
  O.lockBtn = Button(h, "Unlock window", "primary", 120, 30, function()
    set("lock", not ns.Ctx(O.ctx).layout.locked)
  end)
```

```lua
  O.ctxSwitch = Segmented(h, { { "party", "Party" }, { "raid", "Raid" } }, 64, 30, function(v)
    O.ctx = v; O.Refresh()
  end)
  O.ctxSwitch:SetPoint("RIGHT", O.testBtn, "LEFT", -12, 0)
  O.ctxLabel = Muted(h, "Editing", 11)
  O.ctxLabel:SetPoint("RIGHT", O.ctxSwitch, "LEFT", -8, 0)
```

Replace `refreshers.header`:

```lua
  refreshers.header = function()
    local locked = ns.Ctx(O.ctx).layout.locked
    O.lockBtn.text:SetText(locked and "Unlock window" or "Lock window")
    O.lockBtn:SetKind(locked and "primary" or "outline")
    O.testBtn.text:SetText(UI.test and "Stop test" or "Test mode")
    O.testBtn:SetKind(UI.test and "selected" or "secondary")
    local setupTab = current == "spells" or current == "window" or current == "party"
    O.ctxSwitch:SetShown(setupTab); O.ctxLabel:SetShown(setupTab)
    O.ctxSwitch:Set(O.ctx)
  end
```

- [ ] **Step 3: Panel opens on the current group type**

In `ns.RegisterPanel`, replace the OnShow script:

```lua
  panel:SetScript("OnShow", function()
    O.ctx = ns.Profiles.GroupKind()
    build(); O.Refresh()
  end)
```

- [ ] **Step 4: Spells tab reads the selected setup**

In the Spells row toggle: `ns.Ctx().spells[r.spell.key] = on or nil` → `ns.Ctx(O.ctx).spells[r.spell.key] = on or nil`.
In `refreshers.spells`: `local on = Spells.IsShown(s)` → `local on = Spells.IsShown(s, ns.Ctx(O.ctx))`.

(Task 7 replaces this tab; this keeps it correct in between.)

- [ ] **Step 5: Window tab**

In `refreshers.window`:

```lua
    local L = ns.Ctx(O.ctx).layout
    sub:SetText(("Window for the %s setup. Changes show in the preview and on screen as you make them.")
      :format(O.ctx == "raid" and "Raid" or "Party"))
```

and the preview spell line:

```lua
    local spell = Spells.Ordered(ns.db.spells, ns.Ctx(O.ctx))[1] or ns.db.spells.innervate
```

- [ ] **Step 6: Frames tab**

In `TABS`: `{ key = "party",   label = "Party frames" },` → `{ key = "party",   label = "Frames" },`.

In `buildParty`, the stepper callback passes the setup:

```lua
    return Stepper(left, label, function(v) return v .. (unit or " px") end, function(d)
      local v = (ns.getOpt(o, O.ctx) or 0) + d * o.step
      ns.setOpt(o, math.max(o.min, math.min(o.max, v)), O.ctx)
    end), name
```

After `mode:SetPoint("TOPRIGHT")` add:

```lua
  local raidNote = Muted(p, "Raids use the window for now. Attaching to raid frames is coming.")
  raidNote:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -6)
```

At the start of `refreshers.party` add:

```lua
    local raidSel = O.ctx == "raid"
    h:SetText(raidSel and "In a raid" or "In a party, show cooldowns")
    raidNote:SetShown(raidSel)
    sub:SetShown(not raidSel); mode:SetShown(not raidSel); left:SetShown(not raidSel); right:SetShown(not raidSel)
    if raidSel then return end
```

In the same refresher, the preview icons line:

```lua
    for _, s in ipairs(Spells.Ordered(ns.db.spells, ns.Ctx("party"))) do if #icons < 3 then icons[#icons + 1] = s end end
```

- [ ] **Step 7: Alerts tab**

After `local h = Heading(p, "Alerts and sync"); h:SetPoint("TOPLEFT")` add:

```lua
  local scope = Muted(p, "Alerts are saved in this character's profile. Sharing and the debug log apply to every character.", 11)
  scope:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -6)
```

Change `c1:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -12)` to `c1:SetPoint("TOPLEFT", scope, "BOTTOMLEFT", 0, -12)`.

Delete the reset button block:

```lua
  local reset = Button(p, "Reset options (keeps your spells)", "ghost", 230, 28, function()
    ns.ResetOptions(); O.Refresh()
  end)
  reset:SetPoint("BOTTOMRIGHT")
```

Update the file's header comment tab list to `(Spells, Window, Frames, Alerts & sync, Profiles)`.

- [ ] **Step 8: Run checks**

Run: `~/.local/lua51/bin/luac -p Options.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1`
Expected: `<N> passed, 0 failed`

- [ ] **Step 9: Commit**

```bash
git add Options.lua
git commit -m "Options: Party/Raid switch; Window, Frames and Alerts tabs follow it"
```

---

### Task 7: Options panel: Spells tab by class with priority arrows

**Goal:** Replace the Spells tab with a class icon row, a per-class list in priority order with up/down arrows and on/off toggles for the selected setup, and an Add row that adds under the selected class.

**Files:**
- Modify: `Options.lua` (replace the whole "Spells tab" section: `CLASS_LIST` through the end of `buildSpells`)
- Modify: `.luacheckrc` (add `CLASS_ICON_TCOORDS` to `read_globals`)

**Acceptance Criteria:**
- [ ] Nine class buttons in `Spells.CLASS_ORDER` order, each with the class icon (or class colour if `CLASS_ICON_TCOORDS` is missing), a badge with the count of spells shown in the selected setup, a gold border when selected, alpha 0.45 when the class has no catalog spells
- [ ] `O.class` resets to `nil` each time the panel opens and then defaults to the class of the first shown spell in the selected setup, else DRUID
- [ ] The list shows `Spells.ForClass(ns.db.spells, ns.Ctx(O.ctx), O.class)`; each row has ^ / v (dimmed at the ends) calling `Spells.Move`, a toggle writing `ns.Ctx(O.ctx).spells[key]`, icon, name, tags (talent, custom), cooldown click-to-override, in-group count, and remove for custom spells
- [ ] The line above the list reads `<Class> · <shown> of <total> shown in Party|Raid`; an empty class shows "No <Class> spells yet. Add one below."
- [ ] Add row label is "Add a <Class> spell"; Add calls `ns.AddSpell(text, nil, O.ctx, O.class)` and switches `O.class` to the added spell's class
- [ ] Cooldown and remove tooltips say they apply to every profile
- [ ] The old class dropdown and menu are gone
- [ ] luac and tests pass

**Verify:** `~/.local/lua51/bin/luac -p Options.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1` → `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: luacheck global**

In `.luacheckrc` `read_globals`, change `"CheckInteractDistance",` to `"CheckInteractDistance", "CLASS_ICON_TCOORDS",`.

- [ ] **Step 2: Reset the class on open**

In `ns.RegisterPanel`'s OnShow, after `O.ctx = ns.Profiles.GroupKind()` add `O.class = nil`.

- [ ] **Step 3: Replace the Spells tab section**

Replace everything from `local CLASS_LIST = { ... }` through the `end` that closes `buildSpells` with:

```lua
local CLASS_LIST = Spells.CLASS_ORDER
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"

local function classColorHex(class)
  local r, g, b = ns.ClassColor(class)
  return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

local function memberCount(spell)
  local n = #T.Eligible(spell)
  if n == 0 then return "none", false end
  local cname = (Spells.CLASS_NAMES[spell.class] or spell.class or "?"):lower()
  return ("%d %s%s"):format(n, cname, n == 1 and "" or "s"), true
end

local function classHasSpells(class)
  for _, s in pairs(ns.db.spells) do
    if type(s) == "table" and s.class == class then return true end
  end
  return false
end

-- Class of the first spell shown in the selected setup, else the first class.
function O.DefaultClass()
  local first = Spells.Ordered(ns.db.spells, ns.Ctx(O.ctx))[1]
  return first and first.class or CLASS_LIST[1]
end

local function buildSpells(p)
  local h = Heading(p, "Tracked spells"); h:SetPoint("TOPLEFT")
  local talentChk = Check(p, "Check talents (auto inspect)", function(v) set("talents", v); O.Refresh() end)
  talentChk:SetPoint("TOPRIGHT", 0, -2)
  Tip(talentChk, "Out of combat, quietly inspects group members of a class with a talent spell (Mana Tide Totem, Power Infusion), one every 2 seconds, and hides the spell for those without the talent. /fcds talents lists the results.")
  local sub = Muted(p, "Pick a class. Spells show in this order: first is the leftmost icon on party frames and the top of the window.")
  sub:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -6)
  sub:SetPoint("RIGHT", p, "RIGHT")

  -- Class icons
  local classBtns = {}
  for i, c in ipairs(CLASS_LIST) do
    local b = Box(p, COL.input, COL.line2, "Button")
    b:SetSize(40, 40)
    if i == 1 then b:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -12)
    else b:SetPoint("LEFT", classBtns[i - 1], "RIGHT", 6, 0) end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2); b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    local tc = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[c]
    if tc then
      b.icon:SetTexture(CLASS_ICONS)
      b.icon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    else
      b.icon:SetColorTexture(ns.ClassColor(c))
    end
    b.badge = Text(b, 10, COL.text, "RIGHT")
    b.badge:SetPoint("BOTTOMRIGHT", -3, 3)
    b.badge:SetShadowOffset(1, -1)
    b.class = c
    b:SetScript("OnClick", function() O.class = c; O.Refresh() end)
    Tip(b, Spells.CLASS_NAMES[c] or c)
    classBtns[i] = b
  end

  local classLine = Text(p, 13, COL.text)
  classLine:SetPoint("TOPLEFT", classBtns[1], "BOTTOMLEFT", 0, -14)

  -- Add row, pinned to the bottom
  local addRow = CreateFrame("Frame", nil, p)
  addRow:SetPoint("BOTTOMLEFT"); addRow:SetPoint("BOTTOMRIGHT")
  addRow:SetHeight(30)
  local addLabel = SmallLabel(p, "Add a spell")
  addLabel:SetPoint("BOTTOMLEFT", addRow, "TOPLEFT", 0, 4)
  local add = Input(addRow, 100, 30, "Spell name or ID", function(text)
    if text == "" then return end
    local s = ns.AddSpell(text, nil, O.ctx, O.class)
    if s then O.class = s.class end
    p.addBox:SetText("")
    O.Refresh()
  end)
  p.addBox = add
  add:SetPoint("LEFT")
  local addBtn = Button(addRow, "Add", "outline", 64, 30, function() add:GetScript("OnEnterPressed")(add) end)
  addBtn:SetPoint("RIGHT")
  add:SetPoint("RIGHT", addBtn, "LEFT", -8, 0)

  -- List
  local list = Box(p, COL.card, COL.line)
  list:SetPoint("TOPLEFT", classLine, "BOTTOMLEFT", 0, -8)
  list:SetPoint("RIGHT", p, "RIGHT")
  list:SetPoint("BOTTOM", addLabel, "TOP", 0, 10)
  local head = CreateFrame("Frame", nil, list)
  head:SetPoint("TOPLEFT", 1, -1); head:SetPoint("TOPRIGHT", -1, -1); head:SetHeight(26)
  local hl = Tex(head, COL.line, "ARTWORK"); hl:SetHeight(1); hl:SetPoint("BOTTOMLEFT"); hl:SetPoint("BOTTOMRIGHT")
  local COLS = { 8, 40, 84, -212 }  -- order, track, spell, cooldown (from right)
  local function headText(text, x, right)
    local t = Text(head, 10, COL.muted, right and "RIGHT" or "LEFT")
    t:SetText(text:upper())
    if right then t:SetPoint("RIGHT", -10, 0) else t:SetPoint("LEFT", x, 0) end
    return t
  end
  headText("Order", COLS[1]); headText("Show", COLS[2]); headText("Spell", COLS[3])
  local cdHead = headText("Cooldown", 0); cdHead:ClearAllPoints(); cdHead:SetPoint("LEFT", head, "RIGHT", COLS[4], 0)
  headText("In group", 0, true)

  local scroll = CreateFrame("ScrollFrame", nil, list)
  scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
  scroll:SetPoint("BOTTOMRIGHT", -1, 1)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  scroll:SetScript("OnSizeChanged", function(self, w) content:SetWidth(w) end)
  local bar = Tex(list, COL.line2, "OVERLAY"); bar:SetWidth(3); bar:Hide()
  local function updateBar()
    local viewH, fullH = scroll:GetHeight(), content:GetHeight()
    if not viewH or fullH <= viewH + 1 then bar:Hide(); return end
    local frac = viewH / fullH
    local off = scroll:GetVerticalScroll() / (fullH - viewH)
    bar:SetHeight(viewH * frac)
    bar:ClearAllPoints()
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -1, -off * viewH * (1 - frac))
    bar:Show()
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, d)
    local max = math.max(0, content:GetHeight() - self:GetHeight())
    self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * 37)))
    updateBar()
  end)
  local empty = Muted(list, "")
  empty:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 12, -14)

  local function move(r, d)
    if Spells.Move(ns.db.spells, ns.Ctx(O.ctx), O.class, r.spell.key, d) then ns.ApplyFrames() end
    O.Refresh()
  end

  local rows = {}
  local ROW_H = 37
  local function newRow(i)
    local r = CreateFrame("Frame", nil, content)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT", content, "RIGHT")
    r.bg = Tex(r, COL.onRow); r.bg:SetAllPoints()
    local line = Tex(r, COL.rowLine, "BORDER"); line:SetHeight(1); line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    r.up = Button(r, "^", "ghost", 22, 15, function() move(r, -1) end)
    r.up:SetPoint("TOPLEFT", COLS[1], -3)
    Tip(r.up, "Move up: shown earlier")
    r.down = Button(r, "v", "ghost", 22, 15, function() move(r, 1) end)
    r.down:SetPoint("BOTTOMLEFT", COLS[1], 3)
    Tip(r.down, "Move down: shown later")
    r.toggle = Toggle(r, nil, function(on)
      ns.Ctx(O.ctx).spells[r.spell.key] = on or nil
      ns.ApplyFrames(); O.Refresh()
    end)
    r.toggle:SetPoint("LEFT", COLS[2], 0)
    r.iconBorder = Box(r, COL.bg, COL.line2); r.iconBorder:SetSize(28, 28); r.iconBorder:SetPoint("LEFT", COLS[3], 0)
    r.icon = r.iconBorder:CreateTexture(nil, "ARTWORK")
    r.icon:SetPoint("TOPLEFT", 1, -1); r.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = Text(r, 12.5, COL.text); r.name:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 10, -1)
    r.tags = Text(r, 11, COL.muted); r.tags:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
    -- Cooldown cell: click to override.
    r.cd = CreateFrame("Button", nil, r)
    r.cd:SetSize(110, ROW_H - 6)
    r.cd:SetPoint("LEFT", r, "RIGHT", COLS[4], 0)
    r.cdText = Text(r.cd, 12.5, COL.text); r.cdText:SetPoint("LEFT")
    r.cdNote = Text(r.cd, 10, COL.muted); r.cdNote:SetPoint("LEFT", r.cdText, "RIGHT", 6, 0)
    r.cdEdit = Input(r, 64, 24, "sec", function(text)
      ns.Slash(("cd %s %s"):format(r.spell.key, tonumber(text) and text or "0"))
      O.Refresh()
    end)
    r.cdEdit:SetPoint("LEFT", r, "RIGHT", COLS[4], 0)
    r.cdEdit:Hide()
    r.cdEdit:HookScript("OnEditFocusLost", function(self) self:Hide(); r.cd:Show() end)
    r.cd:SetScript("OnClick", function()
      r.cd:Hide(); r.cdEdit:Show()
      r.cdEdit:SetText(r.spell.cdOverride and tostring(r.spell.cdOverride) or "")
      r.cdEdit:SetFocus()
    end)
    Tip(r.cd, "Click to set your own cooldown in seconds. Empty or 0 goes back to the default. Applies to every profile.")
    r.group = Text(r, 12, COL.text, "RIGHT"); r.group:SetPoint("RIGHT", -10, 0)
    r.remove = Button(r, "x", "ghost", 20, 20, function()
      ns.Slash("remove " .. r.spell.key); O.Refresh()
    end)
    r.remove:SetPoint("RIGHT", -8, 0)
    Tip(r.remove, "Remove this spell from every profile")
    return r
  end

  refreshers.spells = function()
    talentChk:Set(ns.db.talentCheck ~= false)
    if not O.class then O.class = O.DefaultClass() end
    local setup = ns.Ctx(O.ctx)
    for _, b in ipairs(classBtns) do
      local n = 0
      for _, s in pairs(ns.db.spells) do
        if type(s) == "table" and s.class == b.class and Spells.IsShown(s, setup) then n = n + 1 end
      end
      b.badge:SetText(n > 0 and tostring(n) or "")
      b:SetAlpha((classHasSpells(b.class) or b.class == O.class) and 1 or 0.45)
      SetBox(b, COL.input, b.class == O.class and COL.gold or COL.line2)
    end

    local spells = Spells.ForClass(ns.db.spells, setup, O.class)
    local shown = 0
    for _, s in ipairs(spells) do if Spells.IsShown(s, setup) then shown = shown + 1 end end
    local cname = Spells.CLASS_NAMES[O.class] or O.class
    classLine:SetText(("|cff%s%s|r|cff%s · %d of %d shown in %s|r"):format(classColorHex(O.class), cname,
      COL.muted, shown, #spells, O.ctx == "raid" and "Raid" or "Party"))
    addLabel:SetText("Add a " .. cname .. " spell")
    empty:SetText(("No %s spells yet. Add one below."):format(cname))
    empty:SetShown(#spells == 0)

    for i, s in ipairs(spells) do
      local r = rows[i] or newRow(i)
      rows[i] = r
      r.spell = s
      local on = Spells.IsShown(s, setup)
      r.bg:SetShown(on)
      r.toggle:Set(on)
      r.up:SetAlpha(i > 1 and 1 or 0.3)
      r.down:SetAlpha(i < #spells and 1 or 0.3)
      r.icon:SetTexture(Spells.IconOf(s))
      r.icon:SetDesaturated(not on)
      r.iconBorder:SetAlpha(on and 1 or 0.55)
      r.name:SetText(s.name or s.key)
      Color(r.name, on and COL.text or COL.offText)
      local tags = {}
      if s.talent then
        local unk = 0
        if ns.Talents and ns.Talents.Enabled() then
          for guid, m in pairs(ns.roster) do
            if m.class == s.class and ns.Talents.Has(guid, s) == nil then unk = unk + 1 end
          end
        end
        tags[#tags + 1] = unk > 0 and ("talent, %d unchecked"):format(unk) or "talent"
      end
      if not Spells.presets[s.key] then tags[#tags + 1] = "custom" end
      r.tags:SetText(table.concat(tags, " · "))
      r.cdText:SetText(fmtCD(Spells.Cooldown(s)))
      Color(r.cdText, on and COL.text or COL.offText)
      r.cdNote:SetText(Spells.CooldownSource(s))
      local count, any = memberCount(s)
      r.group:SetText(count)
      Color(r.group, (on and any) and COL.text or COL.muted)
      local custom = not Spells.presets[s.key]
      r.remove:SetShown(custom)
      r.group:ClearAllPoints()
      r.group:SetPoint("RIGHT", custom and -34 or -10, 0)
      r:Show()
    end
    for i = #spells + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #spells * ROW_H))
    updateBar()
  end
end
```

- [ ] **Step 4: Run checks**

Run: `~/.local/lua51/bin/luac -p Options.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1 && grep -n "classBtn\b\|pick(class)\|Auto-detect" Options.lua`
Expected: `<N> passed, 0 failed`; the grep prints nothing.

- [ ] **Step 5: Commit**

```bash
git add Options.lua .luacheckrc
git commit -m "Options: Spells tab by class, with priority arrows per setup"
```

---

### Task 8: Options panel: Profiles tab

**Goal:** A Profiles tab (new `OptionsProfiles.lua`) to pick this character's profile, create, copy, copy a setup, reset and delete, with confirmations.

**Files:**
- Create: `OptionsProfiles.lua`
- Modify: `Options.lua` (shared `O.ui` table, `TABS`, `build`)
- Modify: `ForeverCDs.toc`, `ForeverCDs_Camelot.toc` (add `OptionsProfiles.lua` after `Options.lua`)
- Modify: `.luacheckrc` (`StaticPopup_Show`, `YES`, `NO` in `read_globals`; `StaticPopupDialogs` in `globals`)

**Acceptance Criteria:**
- [ ] Tabs are Spells, Window, Frames, Alerts & sync, Profiles
- [ ] Card 1: "This character (<Name - Realm>) uses" + a dropdown of all profiles; picking one calls `ns.Profiles.Use`
- [ ] Card 2: New profile name + Create (`Profiles.New`; prints a message on an empty or used name); Copy from dropdown (other profiles) + Copy, confirmed, calling `Profiles.CopyFrom`
- [ ] Card 3: "Party to Raid" and "Raid to Party" buttons, each confirmed, calling `Profiles.CopyCtx`
- [ ] Card 4: "Reset this profile" (confirmed, `Profiles.Reset`); Delete dropdown (other profiles except Default) + Delete, confirmed, `Profiles.Delete`
- [ ] Confirmations use one `StaticPopupDialogs.FOREVERCDS_CONFIRM`; if the client lacks StaticPopup the action runs directly
- [ ] Both TOCs list `OptionsProfiles.lua` right after `Options.lua` and are identical
- [ ] luac and tests pass

**Verify:** `~/.local/lua51/bin/luac -p Options.lua OptionsProfiles.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1 && diff ForeverCDs.toc ForeverCDs_Camelot.toc` → `<N> passed, 0 failed`, no diff

**Steps:**

- [ ] **Step 1: Share widget helpers and add the tab** (Options.lua)

Right after the `ChatLine` function (before `buildAlerts`), add:

```lua
-- Widgets shared with OptionsProfiles.lua.
O.ui = {
  COL = COL, rgb = rgb, Tex = Tex, SetBox = SetBox, Box = Box, Text = Text, Color = Color, Tip = Tip,
  Button = Button, Toggle = Toggle, Check = Check, Segmented = Segmented, Input = Input,
  Heading = Heading, Muted = Muted, SmallLabel = SmallLabel, Card = Card,
}
```

In `TABS` add after the alerts entry:

```lua
  { key = "profiles", label = "Profiles" },
```

In `build()`, after `buildAlerts(newPage(rail, "alerts"))` add:

```lua
  O.BuildProfiles(newPage(rail, "profiles"), refreshers)
```

- [ ] **Step 2: Write OptionsProfiles.lua**

```lua
-- ForeverCDs: options panel, Profiles tab. Uses the widgets Options.lua shares
-- on ns.Options.ui. Each character uses one profile; see Profiles.lua.
local _, ns = ...
local O = ns.Options
local Pr = ns.Profiles

-- Yes/No popup; runs fn on Yes. Without StaticPopup (test clients), runs fn at once.
local function confirm(text, fn)
  if not StaticPopupDialogs or not StaticPopup_Show then fn(); return end
  if not StaticPopupDialogs.FOREVERCDS_CONFIRM then
    StaticPopupDialogs.FOREVERCDS_CONFIRM = {
      text = "%s", button1 = YES, button2 = NO,
      OnAccept = function(_, data) if data then data() end end,
      timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
  end
  StaticPopup_Show("FOREVERCDS_CONFIRM", text, nil, fn)
end

-- A button that opens a list of names. items() returns the names; onPick(name).
local function Dropdown(parent, w, items, onPick)
  local U = O.ui
  local b = U.Button(parent, "", "secondary", w, 28, nil)
  b.text:ClearAllPoints()
  b.text:SetPoint("LEFT", 10, 0); b.text:SetPoint("RIGHT", -22, 0)
  b.text:SetJustifyH("LEFT")
  local chev = U.Text(b, 10, U.COL.muted); chev:SetPoint("RIGHT", -10, 0); chev:SetText("v")
  local menu = U.Box(parent, U.COL.raised, U.COL.line2)
  menu:SetFrameStrata("DIALOG")
  menu:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
  menu:Hide()
  menu.rows = {}
  local function open()
    local names = items()
    for i, name in ipairs(names) do
      local r = menu.rows[i]
      if not r then
        r = CreateFrame("Button", nil, menu)
        r:SetSize(w - 2, 22)
        r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 22)
        r.hl = U.Tex(r, U.COL.segOff); r.hl:SetAllPoints(); r.hl:Hide()
        r.text = U.Text(r, 12, U.COL.text); r.text:SetPoint("LEFT", 10, 0)
        r:SetScript("OnEnter", function(self) self.hl:Show() end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        menu.rows[i] = r
      end
      r.text:SetText(name)
      r:SetScript("OnClick", function() menu:Hide(); onPick(name) end)
      r:Show()
    end
    for i = #names + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(w, math.max(1, #names) * 22 + 2)
    menu:Show()
  end
  b:SetScript("OnClick", function() if menu:IsShown() then menu:Hide() else open() end end)
  parent:HookScript("OnHide", function() menu:Hide() end)
  function b:SetValue(v) self.text:SetText(v or "") end
  return b
end

local function others()
  local out = {}
  for _, n in ipairs(Pr.List()) do
    if n ~= Pr.name then out[#out + 1] = n end
  end
  return out
end

function O.BuildProfiles(p, refreshers)
  local U = O.ui
  local h = U.Heading(p, "Profiles"); h:SetPoint("TOPLEFT")
  local sub = U.Muted(p, "Each character uses one profile. A profile holds a Party setup and a Raid setup "
    .. "(spells shown, their order, the window and frame settings) plus alerts. The spell list and "
    .. "cooldown overrides are shared by every profile.")
  sub:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -6); sub:SetPoint("RIGHT", p, "RIGHT")
  sub:SetSpacing(3)

  local function card(anchor, height)
    local c = U.Card(p)
    c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12); c:SetPoint("RIGHT", p, "RIGHT")
    c:SetHeight(height)
    return c
  end

  -- 1. This character's profile
  local c1 = card(sub, 56)
  local who = U.Text(c1, 13, U.COL.text); who:SetPoint("LEFT", 14, 0)
  local use = Dropdown(c1, 220, Pr.List, function(name) Pr.Use(name) end)
  use:SetPoint("RIGHT", -14, 0)

  -- 2. New profile | copy another over this one
  local c2 = card(c1, 78)
  local nl = U.SmallLabel(c2, "New profile"); nl:SetPoint("TOPLEFT", 14, -12)
  local newName
  newName = U.Input(c2, 170, 28, "Profile name", function(text)
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if Pr.New(text) then newName:SetText("")
    else ns.Print("A new profile needs a name that isn't used yet.") end
  end)
  newName:SetPoint("TOPLEFT", nl, "BOTTOMLEFT", 0, -4)
  local create = U.Button(c2, "Create", "outline", 70, 28, function()
    newName:GetScript("OnEnterPressed")(newName)
  end)
  create:SetPoint("LEFT", newName, "RIGHT", 8, 0)

  local copySel
  local cl = U.SmallLabel(c2, "Copy another profile over this one")
  cl:SetPoint("TOPLEFT", c2, "TOP", 8, -12)
  local copyFrom
  copyFrom = Dropdown(c2, 160, others, function(name) copySel = name; copyFrom:SetValue(name) end)
  copyFrom:SetPoint("TOPLEFT", cl, "BOTTOMLEFT", 0, -4)
  local copyBtn = U.Button(c2, "Copy", "outline", 64, 28, function()
    if not copySel then return end
    local src, dst = copySel, Pr.name
    confirm(("Copy %s over %s? This replaces all of %s's settings."):format(src, dst, dst), function()
      copySel = nil
      Pr.CopyFrom(src)
    end)
  end)
  copyBtn:SetPoint("LEFT", copyFrom, "RIGHT", 8, 0)

  -- 3. Copy one setup over the other
  local c3 = card(c2, 56)
  local sl = U.Text(c3, 13, U.COL.text); sl:SetPoint("LEFT", 14, 0)
  sl:SetText("Copy a setup within this profile")
  local toParty = U.Button(c3, "Raid to Party", "secondary", 120, 28, function()
    confirm("Replace this profile's Party setup with a copy of its Raid setup?", function() Pr.CopyCtx("raid", "party") end)
  end)
  toParty:SetPoint("RIGHT", -14, 0)
  local toRaid = U.Button(c3, "Party to Raid", "secondary", 120, 28, function()
    confirm("Replace this profile's Raid setup with a copy of its Party setup?", function() Pr.CopyCtx("party", "raid") end)
  end)
  toRaid:SetPoint("RIGHT", toParty, "LEFT", -8, 0)

  -- 4. Reset | delete
  local c4 = card(c3, 56)
  local reset = U.Button(c4, "Reset this profile", "ghost", 150, 28, function()
    confirm(("Reset %s? Both setups and its alerts go back to the defaults. The spell list is kept."):format(Pr.name),
      function() Pr.Reset() end)
  end)
  reset:SetPoint("LEFT", 14, 0)
  local delSel
  local delPick
  delPick = Dropdown(c4, 160, function()
    local out = {}
    for _, n in ipairs(others()) do
      if n ~= Pr.DEFAULT then out[#out + 1] = n end
    end
    return out
  end, function(name) delSel = name; delPick:SetValue(name) end)
  local del = U.Button(c4, "Delete", "ghost", 70, 28, function()
    if not delSel then return end
    local name = delSel
    confirm(("Delete profile %s? Characters using it switch to Default."):format(name), function()
      delSel = nil
      Pr.Delete(name)
      O.Refresh()
    end)
  end)
  del:SetPoint("RIGHT", -14, 0)
  delPick:SetPoint("RIGHT", del, "LEFT", -8, 0)

  refreshers.profiles = function()
    if copySel and (copySel == Pr.name or not ns.db.profiles[copySel]) then copySel = nil end
    if delSel and (delSel == Pr.name or not ns.db.profiles[delSel]) then delSel = nil end
    who:SetText(("This character (%s) uses"):format(Pr.key or "name not loaded yet"))
    use:SetValue(Pr.name)
    copyFrom:SetValue(copySel or "Pick a profile")
    delPick:SetValue(delSel or "Pick a profile")
  end
end
```

- [ ] **Step 3: TOCs and luacheck**

In both TOCs, add `OptionsProfiles.lua` on the line after `Options.lua`.

In `.luacheckrc`: add `"StaticPopupDialogs",` to `globals` (after `"SLASH_FOREVERCDS2",`); in `read_globals` change `"SOUNDKIT", "STANDARD_TEXT_FONT",` to `"SOUNDKIT", "STANDARD_TEXT_FONT", "StaticPopup_Show",` and `"date", "issecretvalue",` to `"date", "issecretvalue", "YES", "NO",`.

- [ ] **Step 4: Run checks**

Run: `~/.local/lua51/bin/luac -p Options.lua OptionsProfiles.lua && ~/.local/lua51/bin/lua tests/run.lua | tail -1 && diff ForeverCDs.toc ForeverCDs_Camelot.toc`
Expected: `<N> passed, 0 failed`, no diff.

- [ ] **Step 5: Commit**

```bash
git add Options.lua OptionsProfiles.lua ForeverCDs.toc ForeverCDs_Camelot.toc .luacheckrc
git commit -m "Options: Profiles tab (switch, new, copy, copy setup, reset, delete)"
```

---

### Task 9: Docs, changelog and listing copy

**Goal:** The in-game test checklist, changelog, README, CurseForge description and TOC Notes describe profiles, party/raid setups and per-class priority, consistently.

**Files:**
- Modify: `docs/TESTING.md`, `CHANGELOG.md`, `README.md`, `docs/CURSEFORGE_DESCRIPTION.md`, `ForeverCDs.toc`, `ForeverCDs_Camelot.toc`

**Acceptance Criteria:**
- [ ] `docs/TESTING.md` has a "Profiles and setups" section with the five in-game checks below
- [ ] `CHANGELOG.md` has an `## Unreleased` section at the top with the entries below
- [ ] README feature list, Commands table (`/fcds profile`, `/fcds list`, `/fcds reset` rows) and CurseForge description (summary line, "Two ways to show it", Options paragraph and table) mention profiles, party/raid setups and spell order; "Raids always use the window" stays true and is kept
- [ ] Both TOC `## Notes` lines are identical and mention separate party and raid setups
- [ ] `diff ForeverCDs.toc ForeverCDs_Camelot.toc` prints nothing; tests still pass

**Verify:** `diff ForeverCDs.toc ForeverCDs_Camelot.toc && grep -c "profile" README.md docs/CURSEFORGE_DESCRIPTION.md CHANGELOG.md docs/TESTING.md && ~/.local/lua51/bin/lua tests/run.lua | tail -1` → no diff; each count ≥ 1; `<N> passed, 0 failed`

**Steps:**

- [ ] **Step 1: docs/TESTING.md** — append:

```markdown
## Profiles and setups

1. **Upgrade.** On an install from v0.2.x: after login, `/fcds list` shows the same spells on for party and raid as before, the window is where it was, and frame mode (if used) is unchanged. `/fcds profile` lists `Default` and `<Name> - <Realm>`, with the character's own marked `*`.
2. **Party to raid.** In the options panel, give the Raid setup a different window position (switch to Raid, unlock, drag) and fewer spells. Join a party, then convert to raid: the window moves to the raid position and shows only the raid spells. Back to a party: it moves back.
3. **Order.** On the Spells tab, pick Paladin and move Lay on Hands to the top. In frame mode, each paladin's strip shows Lay on Hands leftmost; in the window, Lay on Hands is the first paladin section.
4. **New alt.** Log in on a character that never ran ForeverCDs: it gets its own profile, a copy of Default. Switching it to another profile on the Profiles tab applies at once.
5. **Profile tools.** Party to Raid, Reset and Delete each ask for confirmation and do what they say. Deleting a profile another character uses moves that character to Default on its next login.
```

- [ ] **Step 2: CHANGELOG.md** — insert after the `# ForeverCDs` title line:

```markdown
## Unreleased

- **Profiles.** Each character has its own profile, and a profile can be shared between characters. Switch, create, copy, reset or delete profiles on the new Profiles tab or with `/fcds profile`. Your current settings become the "Default" profile, and every character starts with a copy of it.
- **Separate Party and Raid setups.** Each profile has one setup for parties and one for raids: which spells are shown, their order, the window's position and look, and frame mode. Use a short list in raids and a detailed one in parties. A spell shown in only one of them is still tracked in both, so nothing is lost when the group changes.
- **Spells by class, in your order.** The Spells tab now shows one class at a time. Use the arrows to put the spells that matter most first: first is the leftmost icon on party frames and the top of the window.
- The Party frames tab is now called Frames. Reset moved to the Profiles tab.
```

- [ ] **Step 3: README.md**

Replace the bullet starting `- **Window mode** (a movable list)` with:

```markdown
- **Window mode** (a movable list), or in a party, **frame mode**: small icons attached to each member's party frame. Works with Blizzard party frames, ForeverUnitFrames, ElvUI, Shadowed UF, Cell, Grid2, and most other unit-frame addons. Raids always use the window.
- **Profiles with party and raid setups.** Each character uses a profile; each profile has a Party setup and a Raid setup with its own spells, spell order, window position and frame settings. Spells are set up one class at a time, in the order you choose.
```

In the Commands table, replace the `/fcds list` and `/fcds reset` rows and add a profile row after reset:

```markdown
| `/fcds list` | Tracked spells with their IDs, cooldowns, and whether each is on for party and raid |
| `/fcds reset` | Reset this character's profile, sharing and talent results; keep the spell list and other profiles |
| `/fcds profile [name]` | List profiles, or switch this character to one (created if new) |
```

- [ ] **Step 4: docs/CURSEFORGE_DESCRIPTION.md**

Summary line becomes:

```markdown
**Summary:** Tracks your party and raid's cooldowns: Innervate, Rebirth, Lay on Hands, Power Infusion or any spell you add, with separate party and raid setups. Group members who also run it share their cooldowns, so you see them even in combat.
```

Under `## Two ways to show it`, append a bullet:

```markdown
- **Party and raid setups.** Each character has a profile with one setup for parties and one for raids: which spells show, in what order, where the window sits and how frame mode looks. Keep raids to the big cooldowns and show more in a 5-man. Spells are set up one class at a time, and the arrows put the ones you care about first.
```

Replace the Options paragraph with:

```markdown
Type `/fcds`, or go to Esc → Options → AddOns → ForeverCDs. The panel has tabs for Spells, Window, Frames, Alerts & sync, and Profiles. A Party / Raid switch picks which setup the Spells, Window and Frames tabs edit. The Window and Frames tabs show a live preview as you change settings.
```

Add a table row after the `/fcds party window` row:

```markdown
| `/fcds profile [name]` | List profiles, or switch this character to one |
```

- [ ] **Step 5: TOC Notes** — in both TOCs:

```
## Notes: Tracks your group's cooldowns, like Innervate, Rebirth and Lay on Hands, plus any spell you add, with separate party and raid setups. Group members who also run it share their cooldowns, so you see them even in combat.
```

- [ ] **Step 6: Run checks**

Run: `diff ForeverCDs.toc ForeverCDs_Camelot.toc && ~/.local/lua51/bin/lua tests/run.lua | tail -1`
Expected: no diff; `<N> passed, 0 failed`

- [ ] **Step 7: Commit**

```bash
git add docs/TESTING.md CHANGELOG.md README.md docs/CURSEFORGE_DESCRIPTION.md ForeverCDs.toc ForeverCDs_Camelot.toc
git commit -m "Docs and listing: profiles, party/raid setups, spell order"
```

---

## In-game verification (after all tasks)

Not automatable here (needs the WoW: Forever client). After the branch is complete, run the `docs/TESTING.md` "Profiles and setups" checklist plus the existing "Layout" section, with `/console scriptErrors 1` on.
