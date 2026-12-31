# ForeverCDs

## Unreleased

- **Hide in battlegrounds.** A new option on the Window tab hides the window, party-frame icons and alerts while you're in a battleground, so a 40-player Alterac Valley doesn't fill your screen. It is off by default and belongs to the profile, so it covers both setups. Arenas are not affected.

## v0.4.2

- **Party frames respect a member's own report.** A player whose ForeverCDs says they don't have a spell (a shaman without Mana Tide, say) no longer gets an "assumed ready" icon on their party frame. The window already hid them.
- **Cooldown reports for spells you haven't turned on are kept.** Turn a spell on and other players' timers show at once, instead of "assumed" for up to 2 minutes.
- **Longer cooldowns aren't cut short.** When another player reports more time left than our cooldown length (talents, ranks), the timer runs to their number instead of showing ready early.
- **After-combat check waits as long as it needs.** It used to give up after 20 seconds and looked only at the combat restriction. It now also waits out boss-encounter restrictions, retries while buffs are still hidden, and keeps checking for up to 15 minutes.
- **Alerts follow your setup.** Cast alerts only fire for spells shown in your current group's setup. Ready alerts respect "Show when solo" and skip dead or offline players.
- `/fcds reset` now asks first: type `/fcds reset confirm`, since it also clears account-wide sharing and talent data. The panel's Reset is unchanged.
- `/fcds set` changes the setup the window is showing, so with the options panel on Raid it edits Raid, and it says which setup it changed.
- `/fcds add Innervate MAGE` no longer changes a preset's class. A preset class changed this way before is put back.
- Long sessions use less memory: old cast and sync bookkeeping is cleared, and party-frame icons of players who left are reused.

## v0.4.1

- First release without the beta label.
- Internal code-quality pass: the code is now type-checked against the WoW API. Nothing changes in game.

## v0.4.0-beta

- **One spell list, in your order.** The Spells tab lists every spell at once instead of one class at a time. Shown spells sit on top in the order you set: drag one by its grip, or use the arrows (shift-click: top or bottom). The order is no longer grouped by class, so Lay on Hands can come before Innervate in the window. Hidden spells fold away below a "Not shown" line, by class; a spell you turn on joins the end of the list. Party and Raid keep separate orders, and your current order carries over.
- **Reincarnation** is a preset. Your own use is read from your spell cooldown, and other shamans who run ForeverCDs report theirs. If you added it by hand, your entry becomes the preset and keeps its settings.
- The Add row has a class picker. Auto uses the preset's class, else your own.
- Options panel fits Forever's narrower settings window: header subtitle, Window and Alerts text, Profiles tab controls and the sharing card no longer overlap or spill out of their boxes. The header shows `v0.3.0-beta`, not `vv0.3.0-beta`.
- A character whose name couldn't be read at login now gets its own profile once it can be read (on entering the world or opening the panel), instead of staying on Default all session.

## v0.3.0-beta

- **Profiles.** Each character has its own profile, and a profile can be shared between characters. Switch, create, copy, reset or delete profiles on the new Profiles tab or with `/fcds profile`. Your current settings become the "Default" profile, and every character starts with a copy of it.
- **Separate Party and Raid setups.** Each profile has one setup for parties and one for raids: which spells are shown, their order, and the window's position and look. Frame mode belongs to the Party setup, and the Frames tab and frame commands (`/fcds anchor`, `/fcds frames`) always edit it, even in a raid. Use a short list in raids and a detailed one in parties. A spell shown in only one of them is still tracked in both, so nothing is lost when the group changes.
- **Spells by class, in your order.** The Spells tab now shows one class at a time. Use the arrows to put the spells that matter most first: first is the leftmost icon on party frames and the top of the window.
- `/fcds add` shows a spell in the setup for your current group type. `/fcds remove` turns a preset spell off in both setups of the active profile, and deletes a custom spell from the catalog and every profile.
- `/fcds reset` resets the active profile (including which spells are shown), sharing, and talent-check and talent data. The spell catalog and other profiles are kept. The Alerts tab's reset button is gone.
- The Party frames tab is now called Frames. In a raid it shows a notice instead of its controls.
- While the options panel is open, the window on screen shows the setup you're editing. Switch the panel to Raid to unlock and move the raid window without being in a raid.

## v0.2.1-beta

- For group members without ForeverCDs: when a fight ends, their buffs are read again, and Blizzard's damage meter is checked for tracked spells in their healing and damage. Soulstone, Fear Ward and Divine Intervention are caught while the buff is up, and Lay on Hands and Tranquility from the meter. A meter hit starts the timer at the end of the fight, so it may run a little long but never shows ready too early.
- `/fcds debug` also checks whether spells hidden during a fight can be read after it.

## v0.2.0-beta

- **Cooldown sharing is now the main way to see other players' cooldowns, and is on for everyone.** Forever hides other players' spells from addons during combat, so a Lay on Hands or Rebirth used mid-fight was never seen. Group members who run ForeverCDs now report their own cooldowns.
- Each player reports every tracked spell of their class, even ones they don't track themselves: time left, ready, or that they don't have the spell. A player who doesn't have a spell is hidden for it, and one who reports a talent spell is listed even if an inspect said otherwise.
- Reports go out when something changes, every 2 minutes, and when someone joins or reloads. A blocked message is sent once it gets through, with the right time left.
- `/fcds sync status` lists which group members run ForeverCDs.
- `/fcds debug` saves its log to SavedVariables on `/reload` and also logs sync messages; `/fcds debug clear` empties it. `/fcds secrecy` shows how secret the client says each tracked spell is.

## v0.1.4-beta

- Your own talent spells are read from your spellbook, so you're no longer listed for Mana Tide Totem or Power Infusion without the talent. Since v0.1.2 you could stay "not checked yet" forever.
- If your own talents can't be read at login, ForeverCDs tries again every 30 seconds until it gets a full read.

## v0.1.3-beta

- Spell icons show again in the window, on party frames and in the options panel. Every icon had been showing as a question mark.

## v0.1.2-beta

- Talent check only hides a player after a complete, recent inspect. A partial read, one that found no talents, one older than 30 minutes, or one taken before a spec change counts as "not checked yet".
- A player whose inspect can't be read is retried with a growing wait, instead of every 2 seconds ahead of everyone else.
- A finished cooldown no longer keeps a player without the talent on the list. A running one still does.
- Players who leave keep their running cooldowns past 30 minutes until those run out, so Lay on Hands and Divine Intervention survive a long break.
- Frame mode adds icons for a member as soon as they become eligible, without waiting for a roster change.
- The window sort no longer reorders rows whose cooldowns end within 0.05 s of each other.
- Sync ignores messages with more than 7200 seconds and won't match a sender by a short name two group members share.
- Secret values are checked before any other test on them.
- Changing the window scale keeps the window where you put it.
- Frame mode moves icons when a unit-frame addon re-sorts its buttons, and "Include yourself" now applies there too.
- Lighter in raids: the window redraws less, casts from non-group units are skipped early, roster changes are batched, and the frame scan backs off.
- The "couldn't find party frame" notice waits a few seconds, so frames that load late don't trigger it.
- `/fcds add` takes the class in any case, `/fcds cd` rejects a bad number instead of clearing the override, and spells with non-Latin names get their own key.
- `/fcds talents` no longer writes to the probe log.

## v0.1.1-beta

- Talent check for Mana Tide Totem and Power Infusion. Out of combat, ForeverCDs inspects shamans and priests in your group, one every 2 seconds, with no click needed. Players without the talent are hidden. Players it hasn't checked yet still show as assumed ready, and a seen cast counts as proof.
- Results are kept between sessions and refreshed every 30 minutes, after a spec change, or after a cast.
- `/fcds talents` lists who has each talent spell. The Spells tab has a "Check talents" toggle and shows how many players are still unchecked.
- `/fcds inspect [unit | player]` is a diagnostic probe of the talent APIs. It saves its output to SavedVariables so it can be read after a `/reload`.

## v0.1.0-beta

- First release. Tracks Innervate for every druid in your party or raid, whatever their spec. Only you need the addon.
- Window mode, and party frame mode with icons on each member's unit frame (Blizzard frames, ForeverUnitFrames, ElvUI, Shadowed UF, Cell, Grid2, and a generic scan for other addons).
- Presets for Rebirth, Tranquility, Mana Tide Totem, Blessing of Protection, Lay on Hands, Divine Intervention, Fear Ward, Power Infusion and Soulstone Resurrection, off by default. `/fcds add` tracks any other spell.
- "Assumed ready" `?` mark for cooldowns it has not seen start.
- Running cooldowns survive `/reload` and relog.
- Optional ready and cast alerts, and optional addon-message sync.
- Options panel with tabs for Spells, Window, Party frames, and Alerts & sync. The Window and Party frames tabs show a live preview, and the Party frames tab lists the unit frame found for each member.
- `/fcds debug` logs every group cast event for bug reports.
