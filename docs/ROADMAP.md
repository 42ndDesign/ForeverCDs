# ForeverCDs roadmap

Proposed 2026-12-15 and checked against the code at v0.4.1 on 2026-12-16. Releases come in this order. Version numbers are targets and move when other work ships first.

## Shipped since the roadmap was written

None of these were roadmap items:

- **v0.3.0-beta:** profiles, separate Party and Raid setups, spell order per class.
- **v0.4.0-beta:** one spell list across classes with drag to reorder, the Reincarnation preset, a class picker on the Add row, fixes to the options panel layout, and a profile for characters whose name couldn't be read at login.
- **v0.4.1:** LuaLS type checking against the WoW API. Nothing changed in game.

Roadmap items that are done or no longer apply:

- **Dead/offline dimming** (from the competitor list) was already there: dead and offline members are greyed out in the window and on party frames. Sorting them below ready players is still open (see v0.7).
- **Spell-list scroll not reset on class switch** no longer applies, because v0.4.0 removed the per-class view.

## v0.4.2: bug fixes (done, not yet released)

All nine open bugs are fixed on `fix/v0.4.2-bugs`; see `CHANGELOG.md`.

## v0.5: sync reliability

Not started: the protocol is still v2, and nothing listens for `ADDON_RESTRICTION_STATE_CHANGED` or checks chat lockdown.

Goal: every ForeverCDs user's state is correct within a few seconds of a fight ending.

1. **Re-broadcast when restrictions lift.** When `ADDON_RESTRICTION_STATE_CHANGED` shows Combat, Encounter and Chat all clear, every client sends its full state after 0-3 s of random delay, even if it thinks it already sent it.
2. **Check `C_ChatInfo.InChatMessagingLockdown()` before sending.** While locked, hold the message and send it on the event, instead of retrying blind every 5 s.
3. **Classify send results.** Retry on throttle codes (3, 8, 9); stop on hopeless ones (not in group, target offline).
4. **Add a sequence number and state digest to each report.** A receiver that sees a gap or a digest mismatch asks that sender again, so a lost message is detected.
5. **Carry the real duration in the report.** Talent-modified cooldowns then display correctly, and the clamp bug goes away.
6. **Key the protocol by spell ID, with a "want list".** Today a sender reports only spells in its own catalog, so nobody else reports a custom spell you add. A receiver should be able to ask about spell 871, and any client can answer from its own cooldown API.
7. **Show sync health per player:** "synced 4 s ago", "stale" or "no addon" in the tooltip and `/fcds sync status`, plus a version check.
8. **Wait for the damage meter until it is readable**, as Details does, and add the Absorbs, Interrupts and Dispels types.

v2 clients must still be able to read protocol v3 messages. The current parser already accepts a higher protocol number.

### Test in-game first

These checks decide how v0.5 is built. Each takes a few minutes with `/fcds debug`.

1. Does a Forever dungeon or raid lock addon messages for the whole instance, or only during boss fights?
2. Does a locked client still receive `CHAT_MSG_ADDON`?
3. Does a send that returns Success during lockdown ever arrive?
4. What does `C_Secrets.GetSpellCooldownSecrecy` return for each tracked spell? Retail made combat-res cooldowns non-secret. If Rebirth is non-secret here too, each client can read its own cooldown in combat.
5. In what order do `ENCOUNTER_END`, `PLAYER_REGEN_ENABLED` and the restriction event fire, at a kill and at a wipe?

## v0.6: performance

Not started: the window is still rebuilt and re-sorted on a 0.1 s ticker (`UI.lua:469`).

| Change | Why |
|---|---|
| Rebuild the window only when something changes; on each tick, update only rows on cooldown, and only when their text changes | Today the whole window is rebuilt and re-sorted 10 times a second: about 1,000 tables and 6,000 widget calls a second at 60 rows |
| Lay out frame-mode icons only when the roster or setup changes; use a Cooldown widget for the swipe and numbers | Every icon is re-anchored and re-textured 10 times a second |
| Skip buff scans while restricted; after combat, look up tracked buffs by name instead of scanning 40 slots per unit | `UNIT_AURA` is the busiest event in a raid, and its data can't be read in combat anyway |
| Compute our own sync state only when it changes | It is rebuilt and sorted every second |
| Make dead/offline status event-driven | 80 API calls every 0.5 s in a 40-player raid |
| Stop the tickers when solo with nothing shown; return early from ready alerts when they are off | Idle cost that never stops |
| Make `ns.safe` allocation-free on the hot paths | It allocates a table per call |

## v0.7: catch up with competitors

CooldownY and CooldownCollaborator, the two other cooldown trackers on Forever, already have most of these. None of them have shipped here yet.

- Click a ready player to request the spell: an on-screen alert and sound for ForeverCDs users, a whisper for everyone else.
- Sort dead/offline members below ready ones. Show "Ready?" and a "~" on estimated timers, so assumed and estimated states never look confirmed.
- A list of group members without the addon, with a nudge to install it.
- Compact raid view: one icon per spell with a count of who has it ready.
- Localization, profile import/export strings, and an addon-compartment entry.
- Opt-in preset categories (defensives, interrupts). Compare our spell table with the Forever table bundled with Details' LibOpenRaid.

## Needs design before implementation

Don't start any of these without a design discussion first. They add new features with open questions.

- **Battle-res and Soulstone board.** Which player each warlock put their Soulstone on and how long the 30-minute buff has left, next to the warlock's cooldown; who is dead; who has a res ready. A warlock running ForeverCDs can report their own target. For other warlocks we only see the buff out of combat. `INCOMING_RESURRECT_CHANGED` and dead-to-alive changes can hint at an unsynced Rebirth, but should only attribute it when exactly one player could have cast it.
- **Pre-pull readiness.** No second display in raids: it would get out of hand next to the main window. Open question: one chat line on ready check listing only the exceptions, capped and off by default, or drop it and let the compact view do the job.
- **Assignments:** Innervate targets, Lay on Hands and Divine Intervention owners, Fear Ward order. Synced out of combat, controlled by leader and assists.
- **Raid frame mode** for ForeverUnitFrames, Cell and Grid2.
- **Talents without inspect**, from the LibSpecialization broadcasts that ForeverAuras users send.
- **Public callback API**, so other Forever addons can read our data. No such library exists on Forever yet.

## Risks

- Blizzard has said it will close comms workarounds, so avoid custom channels and other side channels even if they work today.
- One source claims the 1.60.1 build has no damage-meter API. That contradicts the wiki and our own shipped after-combat meter check. Confirm with `/dump C_DamageMeter.IsDamageMeterAvailable()`.
