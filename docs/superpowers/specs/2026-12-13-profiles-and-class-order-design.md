# Profiles, party/raid setups, and per-class spell order

Date: 2026-12-13
Status: approved design, awaiting spec review

## Goal

From a user request: show the important spells first, and use a lighter setup in
raids than in parties.

1. **Options by class, with priority order.** The Spells tab is organised by class.
   Within a class the user sets the order of spells. That order is the left-to-right
   order of icons on frame strips and the top-to-bottom order of sections in the
   window.
2. **Profiles with separate Party and Raid setups.** Named profiles, chosen per
   character (as in AceDB-based addons). Each profile has a Party setup and a Raid
   setup. Each setup has its own spells on/off, spell order, window layout and
   frame-mode settings.

## Out of scope

- **Raid frame mode** (icon strips on raid frames). It will be a separate
  follow-up. Until then the Raid setup stores frame fields but always uses the
  window, and `F.Active()` keeps its raid guard.
- Reordering classes. Classes always appear in the fixed class-rail order.
- AceDB or any other library. Profiles are hand-rolled in `ForeverCDsDB`.

## Data model

`ForeverCDsDB`, version 3:

```
{
  version = 3,
  -- account-wide
  spells      = { [key] = { key, name, class, ids, cd, cdOverride, talent, minLevel } },
  sync        = true,
  talentCheck = true,
  talents     = {},  saved = {},  debugLog = {},
  profileKeys = { ["Name - Realm"] = "ProfileName" },
  profiles    = { ["ProfileName"] = <profile> },
}

<profile> = {
  showSolo = false,
  alerts   = { ready = false, readySound = true, cast = false, players = {} },
  party    = <setup>,
  raid     = <setup>,
}

<setup> = {
  show   = true,                 -- show in this group type
  self   = true,                 -- include yourself
  spells = { [key] = true },     -- enabled set
  order  = { [CLASS] = { key, ... } },
  mode   = "window" | "frames",  -- raid: always "window" until the follow-up
  layout = { point, x, y, scale, width, rowHeight, style, grow, locked },
  frames = { point, relativePoint, x, y, size, spacing, grow, timerText, self, framePattern },
}
```

- **Account-wide:** the spell catalog (presets, custom spells, cooldown
  overrides), sync, talent checking, and cached cooldown and talent data. The
  catalog no longer has an `enabled` field.
- **Per profile:** `showSolo`, alerts, and the two setups.
- **Solo** uses the Party setup, and shows only when `showSolo` is on.
- **Character key** is `UnitName("player") .. " - " .. GetRealmName()`.
- **New characters** get a profile named after their character key, copied from
  "Default". If "Default" doesn't exist, it is created from defaults first.
- **Default spell enabled sets:** `{ innervate = true }` in both setups, as today.
- **Default order:** each class's keys in `Spells.ORDER` order.

### Migration (v2 → v3)

Runs once, in `Profiles.Migrate(db)`, gated on `db.version < 3`:

- Create profile "Default":
  - `showSolo` ← `show.solo`
  - `alerts` ← `alerts`
  - both setups get: `show` ← `show.party` / `show.raid` respectively,
    `self` ← `show.self`, `spells` ← every catalog key with `enabled == true`,
    `order` ← default order, `layout` ← `layout`, `frames` ← `party` minus `mode`,
    `mode` ← `party.mode` for party and `"window"` for raid.
- Remove `enabled` from every catalog spell.
- Remove the old top-level `layout`, `party`, `show`, `alerts`.
- Set `version = 3`.

Every character then gets its own copy of Default on its next login (the
new-character rule above), so nobody loses their setup.

## Runtime behaviour

### Active profile and setup

- `ns.Profile()`: the profile mapped to this character.
- `ns.Ctx()`: `ns.Profile().raid` in a raid, otherwise `ns.Profile().party`.
- Every read of `ns.db.layout`, `ns.db.party`, `ns.db.show` and `ns.db.alerts`
  goes through these.

### Shown vs tracked

- `Spells.IsShown(spell, ctx)`: enabled in the given setup (default `ns.Ctx()`).
  Used by the window, frame strips and ready alerts.
- `Spells.IsTracked(spell)`: enabled in either setup of the active profile.
  Used by cast recording (`Tracker.lua`), sync intake (`T.OnSync`), `Spells.Find`,
  cast alerts and the talent inspect (`Talents.lua`).

So a spell shown only in raid keeps its cooldown from a cast seen in a party, and
switching group types loses nothing.

### Order

`Spells.Ordered(spells, ctx)` returns the shown spells:

1. grouped by class in rail order: DRUID, PALADIN, PRIEST, SHAMAN, WARLOCK, MAGE,
   HUNTER, ROGUE, WARRIOR, then any other class by name;
2. within a class, in `ctx.order[class]` order;
3. then spells missing from that list, by name.

Keys in `order` that are no longer in the catalog are skipped and dropped the
next time the list is written. `UI.SortedSpells()` wraps `Spells.Ordered`.

`Spells.Move(ctx, class, key, delta)` moves a key by `delta` within its class,
first writing the full current order into `ctx.order[class]` (so unlisted spells
get a fixed place). Moving past either end does nothing.

### Switching

- **Group type change** (existing GROUP_ROSTER_UPDATE handling, when
  `UI.Context()` flips between raid and not raid): `UI.ApplyLayout()`,
  `F.Update()`, `UI.Refresh()`.
- **Profile change:** the same, plus `T.RebuildRoster()` for the talent check,
  and `ns.RefreshPanel()`.
- **Dragging the window** writes the position into the current setup's layout.
- All of this is non-secure and safe in combat.

### Profile operations (`Profiles.lua`)

- `Use(name)`: map this character to `name`, creating it from defaults if missing.
- `New(name)`: create from defaults and `Use` it. Refuses an existing name.
- `CopyFrom(name)`: deep-copy `name` over the active profile.
- `CopyCtx(from, to)`: deep-copy one setup over the other in the active profile.
- `Reset()`: replace the active profile with defaults.
- `Delete(name)`: refuses the active profile. Characters mapped to `name` are
  remapped to "Default" (recreated from defaults if needed).
- `List()`: profile names, sorted.

## Options panel

Tabs: **Spells · Window · Frames · Alerts & sync · Profiles**.

### Party / Raid switch

A segmented `[ Party | Raid ]` control in the panel header, shown on Spells,
Window and Frames. It selects the setup those tabs edit. It starts on the current
group type each time the panel opens. Live previews show the selected setup.

### Spells tab

- A row of nine class icons. Each has a badge with the number of spells enabled
  in the selected setup. Classes with no catalog spells are dimmed but clickable.
  Opens on the first class with an enabled spell (else Druid).
- Below it, the selected class's spells in priority order. Each row has:
  up/down arrows, on/off toggle (selected setup only), icon, name with tags
  (talent, custom), cooldown (click to override), "in group" count, and remove
  for custom spells.
- Cooldown override and remove tooltips say they apply to all profiles.
- An Add row under the list: "Add a <Class> spell: [name or ID] [Add]". The
  spell is added under the selected class, enabled in the selected setup and off
  in the other. The old class dropdown is removed.
  `/fcds add <spell> [class]` keeps its auto-detect.
- The "Check talents" toggle stays in the tab header.

### Window tab

Same controls, bound to the selected setup.

### Frames tab

Renamed from "Party frames". The Party setup gets the current controls. The Raid
setup shows a single line: "Raids use the window for now. Attaching to raid
frames is coming."

### Alerts & sync tab

Alerts are labelled as per profile; sync and talent checking as account-wide.

### Profiles tab (`OptionsProfiles.lua`)

- "This character (<Name - Realm>) uses: [profile ▾]"
- New profile: [name] [Create]
- Copy from: [profile ▾] [Copy] (overwrites the current profile)
- Copy Party setup → Raid, and Copy Raid setup → Party
- Reset profile
- Delete profile: [profile ▾] [Delete] (the active profile is not offered)

Copy, Copy setup, Reset and Delete ask for confirmation with a StaticPopup.

Options.lua exposes its widget helpers (Button, Text, Toggle, dropdown, etc.) on
a shared table so `OptionsProfiles.lua` can use them.

## Slash commands

- `/fcds profile`: list profiles and mark the active one.
- `/fcds profile <name>`: switch to it, creating it if it doesn't exist.
- Existing `/fcds set ...`, `/fcds party ...`, `/fcds anchor ...` and
  `/fcds frames ...` write to the setup for the current group type.
- `/fcds list` shows each spell's state as `party/raid` on or off.

## Files

- New: `Profiles.lua` (after `Spells.lua` in both TOCs), `OptionsProfiles.lua`
  (after `Options.lua`).
- Changed: `Spells.lua`, `Tracker.lua`, `Talents.lua`, `UI.lua`, `Frames.lua`,
  `Config.lua`, `Options.lua`, `ForeverCDs.toc`, `ForeverCDs_Camelot.toc`,
  `tests/run.lua`, `docs/TESTING.md`, `CHANGELOG.md`, `README.md`,
  `docs/CURSEFORGE_DESCRIPTION.md`.

## Testing

### Offline (`lua tests/run.lua`, which also loads `Profiles.lua`)

- Migration: v2 settings become "Default"; party and raid both get the old
  values; `enabled` flags become both enabled sets; catalog spells lose
  `enabled`; old top-level keys are gone; `version == 3`; running it again
  changes nothing.
- New character gets "Name - Realm" copied from Default; a mapped character
  keeps its profile; a missing Default is created.
- `ns.Ctx()` returns raid in a raid, party in a party and solo.
- A spell enabled only in raid: a party cast is recorded (tracked), it is shown
  in raid and not shown in party. A spell enabled in neither is not tracked
  (except the player's own class for sync, as today).
- Order: classes follow rail order; `Move` reorders within a class and does
  nothing past the ends; an unlisted custom spell comes last in its class;
  a removed key is skipped.
- Profile operations: New refuses duplicates; CopyFrom and CopyCtx deep-copy
  (editing the copy leaves the source alone); Reset; Delete refuses the active
  profile and remaps other characters to Default.
- Existing tests updated for the new shape.

### In game (added to `docs/TESTING.md`)

- An existing v0.1.x install upgrades with the same spells, window position and
  frame settings, in both party and raid.
- Party → raid → party: the window moves between the two positions; each shows
  its own spells.
- Reordering with the arrows changes the strip order on party frames and the
  section order in the window.
- A new alt gets its own profile copied from Default; switching that alt to
  another profile applies immediately.
- Copy Party setup → Raid, Reset and Delete behave as described, with
  confirmations.

## Release

A CHANGELOG entry. README, `docs/CURSEFORGE_DESCRIPTION.md` and the TOC Notes
describe profiles and per-class priority as features, all kept in sync.
