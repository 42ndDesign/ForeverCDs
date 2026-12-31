# In-game testing

Turn on Lua errors (`/console scriptErrors 1`) or use BugSack. Every test below runs with `/fcds debug` on.

## Day one: settle the open questions

1. **Persistence.** `/fcds cd innervate 300`, `/reload`, `/fcds list`: Innervate should show `cd 300s (override)`. Then log out fully and back in and check again. If the override is gone, SavedVariables are not being written on this client: report it before anything else.
2. **Cast events in combat.** With a druid in the party:
   - Out of combat, in range, the druid casts Innervate. Expect a debug line like
     `cast unit=party1 guid=Player-... id=29166 name=Innervate secret:` and the timer starts within 0.5 s.
   - Same in combat. If the line shows `id=<secret>` the in-combat spell ID is secret: note whether `name=` is readable.
3. **Feral druid** casts Innervate: their row appears and starts, proving there is no spec filter.
4. **60+ yards away**: note whether a debug line appears at all.
5. **Raid of 6+**: repeat 2.
6. `/reload` and a full relog while Innervate is on cooldown: the timer comes back with the right time.

## Layout

- `/fcds test`: 3 simulated druids (ready, assumed with `?`, counting down). Check sorting, `/fcds unlock`, drag, `/fcds set scale 1.5`, `/fcds set style icons`, `/fcds set grow up`.
- Frame mode: `/fcds party frames`, then `/fcds test` solo: test icons attach to your player frame. In a party they attach to each frame. Try `/fcds anchor LEFT RIGHT 4 0` and `/fcds anchor BOTTOM TOP 0 2`.
- With ForeverUnitFrames, Blizzard frames, and any other unit-frame addon: icons sit on the right frames and follow them when moved. If one isn't found, you get one chat notice and that member shows in the window instead.
- Join a raid: the window takes over. Back to a party: frame mode returns.
- Battlegrounds: tick **Hide in battlegrounds** on the Window tab and queue for one. Inside, the window, frame icons and alerts are gone; leave and they come back. Untick it mid-match and the window appears at once. An arena still shows everything.

## Profiles and setups

1. **Upgrade.** On an install from v0.2.x: after login, `/fcds list` shows the same spells on for party and raid as before, the window is where it was, and frame mode (if used) is unchanged. `/fcds profile` lists `Default` and `<Name> - <Realm>`, with the character's own marked `*`.
2. **Party to raid.** Solo or in a party, open the options panel and switch Editing to Raid: the window on screen jumps to the Raid setup's position and look, and the header button locks and unlocks it. Unlock, drag it somewhere new, and give the Raid setup fewer spells. Switch back to Party: the window returns to the party position. Close the panel: the window follows your real group type again. Join a party, then convert to raid: the window moves to the raid position you set and shows only the raid spells. Back to a party: it moves back. While in a party with ready alerts on, alerts keep following the Party setup's spells even while the panel shows Raid.
3. **Order.** On the Spells tab, drag Lay on Hands above Innervate by its grip, and shift-click an arrow to send a spell to the top or bottom. In the window, Lay on Hands is now the first section. In frame mode, each paladin's strip shows Lay on Hands leftmost. Turn a hidden spell on: it joins the bottom of the shown list. The Party and Raid setups keep separate orders.
4. **Upgrade from v0.3.** Right after updating, the window shows spells in the same order as before.
5. **New alt.** Log in on a character that never ran ForeverCDs: it gets its own profile, a copy of Default. Switching it to another profile on the Profiles tab applies at once.
6. **Profile tools.** Party to Raid, Reset and Delete each ask for confirmation and do what they say. Deleting a profile another character uses moves that character to Default on its next login.
