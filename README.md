# Forever PvP Announcer - experimental

Standalone World of Warcraft: Forever addon prototype. Source is on
[GitHub](https://github.com/jdylanmc/forever-pvp-announcer); beta downloads are under
[Releases](https://github.com/jdylanmc/forever-pvp-announcer/releases).
Target interface: `16001`. The operator confirmed
supplied-voice playback and an Undead personal-kill announcement in game. Broader
kill/death and victory coverage still needs testing.

## Rules

| Rule | Behavior |
| --- | --- |
| Gank | Your/pet's killing blow on an enemy the client marks trivial/grey. Not proof of a zero honor award. |
| Multikill | Second credited kill announces double; every later kill within the configured window of the previous kill escalates. Default 2 seconds; configurable 0.1-300 seconds (5 minutes for testing). |
| Giant slayer | Kill an enemy at least 5 levels above you, or shown as skull (`UnitLevel == -1`). |
| Revenge | First credited kill of a player who killed you this session. Re-arms when they kill you again. Logout resets; UI reload preserves. |
| Battleground entry | Actual transition into a battleground. Optional voice per map ID. No repeat on UI reload or initial login inside a battleground. |
| Battleground victory | Good Game once when the reported winner matches your battleground team. Defeats/draws are quiet; no replay on UI reload. |
| Race spike | Undead (`raceID=5`) and Tauren (`raceID=6`) replace all other announcements for that kill. The multikill count still advances, and revenge is consumed. |

Other simultaneous matches queue together: for example, revenge, giant slayer,
then triple kill. Death resets the multikill chain. Arena/dungeon/raid kills are
excluded. Event enable switches and world/battleground/both scopes remain under
Advanced. Race overrides apply only when that race event has an assigned sound.

## Soundboard

Open `/fpva` or Options > AddOns > Forever PvP Announcer.

- Assigned sounds appear at the top, grouped by event. Unused sounds appear below.
- Preview any row without changing its assignment or advancing event rotation.
- Use a row's event menu to assign exactly one event, or choose Unassigned.
  Reassigning moves the sound; it cannot belong to two events.
- Multiple sounds assigned to an event rotate. Empty events are quiet.
- Search matches sound/event names. Duplicate legacy filenames are shown as
  one recording, not multiple choices.
- Advanced retains enable/scope, kill credit, multikill timing, channel, and
  adding map-specific battleground-entry events.
- Changes displays the project changelog inside the same Options page.

Existing active selections migrate on first load. Redundant aliases collapse
into one sound. A map override identical to the general entry sound uses the
fallback instead. If another legacy sound was used for two distinct events, a
chat warning identifies the retained and omitted assignments; resolve it on the board.

## Default voice mappings

The original default filenames now contain operator-supplied recordings, not
synthetic speech. Existing saved settings referencing those filenames still work.

| Trigger | Supplied clip |
| --- | --- |
| Grey-level gank | Assault |
| Tauren | Ball Taken |
| Undead | Zombie Killing Spree |
| Revenge | Owned |
| Giant slayer | Looks Like the Best Man Won / Score One for the Big Guy |
| 2 / 3 / 4 kills | Double Kill / Triple Kill / Overkill |
| 5 / 6 / 7 / 8+ kills | Killtacular / Killtrocity / Killimanjaro / Killtastrophe |
| Generic battleground entry | Let's Rock |
| Warsong / Arathi entry | Capture the Flag / Territories |
| Battleground victory | Good Game |

The board replaces the old filename editors and pool controls. No filename
typing is required. Each multikill chain length has a separate event; race
overrides still take priority over the multikill ladder.

## Kill-credit modes and detection boundaries

This test build selects **My / pet killing blows** once on its first load,
including upgrades from the earlier prototype. It uses `PARTY_KILL` for all rules;
shared honorable-kill events are ignored, avoiding double counting. Later mode
changes are preserved. This favors readable victim identity for the first live
tests; battleground GUID visibility is not guaranteed.

The optional **shared honorable-kill credit** mode retains the earlier behavior:

- `PLAYER_PVP_KILLS_CHANGED` is the canonical multikill signal.
- Its documented `unitTarget` payload does not promise a victim identity. The
  addon never guesses that your current target was the victim. Without a readable
  dead-enemy token in that event, race, level and revenge announcements are skipped.
- No-honor ganks instead use your/pet's `PARTY_KILL` and a readable grey victim.
  They do not add to or reset the shared-honor multikill chain.
- Ordinary personal killing-blow events are not also counted, preventing the
  two event streams from double-counting an honorable kill.

Revenge requires a current death-recap link and a lethal hit. A readable player
`sourceGUID` is accepted; when absent, an exact source-name match to one uniquely
identified, recently observed enemy is accepted. Ambiguous names, explicit creature
GUIDs, and nonlethal hits are rejected. Recaps are retried briefly for delayed data;
revival cancels pending attribution. No nearby attacker is guessed as the killer.

The installed Grudgekeeper 1.15.0 was consulted for event choices, not copied.
Its immediate personal-kill signal is `PARTY_KILL`; death handling uses
`PLAYER_DEAD`, `CHAT_MSG_SYSTEM`, and `C_DeathRecap.GetRecapEvents`. Its meter-based
assists require delayed out-of-combat attribution and are not implemented here.
We neither hook Grudgekeeper internals nor modify its files.

## Try it manually

The generated ZIP contains `ForeverPvPAnnouncer`, matching its TOC filename.
To test, manually extract that folder into:

```text
<WoW install>\_forever_\Interface\AddOns\ForeverPvPAnnouncer
```

Then `/reload`. This project does not install itself or alter other addons.

| Command | Action |
| --- | --- |
| `/fpva` | Open the native Options > AddOns > Forever PvP Announcer page. All controls are embedded there; no separate window. |
| `/fpva test` | Play the double-kill voice through the configured audio channel. |
| `/fpva probe` | Report readable target race ID, level, difficulty, class, and group membership. No names/GUIDs are printed. Group membership does not identify a shared enemy roster or prove a wipe. |
| `/fpva status` | Show credit mode, context, map ID and diagnostic counters. |
| `/fpva stop` | Stop current and queued voices. |
| `/fpva report` | Freeze recent addon activity/state immediately; describe the issue in a separate window, then Save report or Cancel. Macro-compatible. |

### Tester diagnostics (planned v0.1.1 increment)

Put `/fpva report` in a macro and press it immediately after an unexpected line.
The capture is frozen **before** you type. Repeating the command keeps the pending
capture; Save report stores it, Cancel/Escape/closing discards it. Empty
descriptions are allowed. The newest 20 saved reports survive `/reload` and logout;
the oldest is automatically evicted. As with other addon settings, the client
writes saved variables on normal logout/reload, not immediately to disk.

Open Options and press **Export diagnostics**. No saved reports produces a clear
chat message. For long exports, copy **every page in order** with Ctrl+A/Ctrl+C
into a plain-text email; Previous/Next page never discard report text. Pages are
at most 12,000 bytes, split only between UTF-8 characters. Review descriptions
before sharing. The addon sends nothing and creates no external files.

The self-contained export has a five-line header followed by JSON Lines schema
version 1: one report per line, oldest first, with `schema`, `description` and
`capture`. Capture includes addon/client version/build, Unix `capturedAt` (0 if
unavailable), client `uptime`, settings and per-event assignment counts, session
chain/last-kill timing, bundled sound assignments, diagnostic counters, and the most recent 80 addon
ingress/decision/playback records. History keys `001` onward preserve event order;
`sequence`, `at` (client uptime) and `eventsSeen` expose overwritten history.
Map-specific assignments are counted together. No player names/GUIDs, chat,
arbitrary combat payloads, custom sound paths, or secret/restricted values are
collected. Selected bundled voices are identified; custom voices say `custom`.
Rule inputs and outcomes help distinguish duplicate ingress,
persisted chain state and audio decisions; no kill-rule fix is included.

Descriptions over 2,000 bytes and reports over 48,000 bytes are rejected with
feedback, never silently truncated. Bounds are internal, with no new settings.
Rolling history is memory-only and starts fresh each load; saved reports are
separate immutable text. Export contains at most 20 reports. Offline UI tests
cover simulated combat invocation; live client layout, combat/taint behavior and
real first-credit reproduction still need tester validation.

101 MP3 files provide 90 unique sounds. Legacy aliases remain for compatibility
but are hidden from the board. The build tool hashes recordings to generate the
unique catalog and alias map. Rebuild the catalog/package after adding files;
then reload. Existing custom addon paths are retained during migration.
Dialog respects the game's dialog-volume setting; Master uses master volume.
Playback failures are reported in chat.

Default map events: Warsong `489`, Arathi `529`. Add other map IDs
under Advanced, then select that event from a sound's menu. A map event with no
sounds falls back to general battleground entry.

## Reproduce the local experiment

Windows, Python 3.10+, with dependencies confined to `.venv`:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
.\tools\Build-MediaCatalog.ps1
.\tools\Package.ps1
```

The tests execute the actual addon under Lua 5.1 using Lupa, including its
event adapter, settings controls and audio queue, with simulated game APIs.
They prove local logic, not the live client's API visibility or visual layout.
Build scripts write only this prototype's `Media` and `dist` folders.
The catalog generator also writes `MediaCatalog.lua`. The legacy
`Build-Voices.ps1` generates robot placeholders and would overwrite default audio;
do not run it when retaining the supplied recordings.

Code is MIT licensed; audio is excluded from that license. The maintainer
confirmed redistribution permission for the supplied remaining recordings.
See [audio notices](MEDIA-NOTICE.md), [changelog](CHANGELOG.md), and
[distribution setup](RELEASING.md). The project icon is [icon.png](icon.png).

Profanity clips have been removed from the media/catalog/package, including
mild swears and the prior default giant-slayer recording. On load, retired voice
selections are replaced with clean defaults and removed from rotation pools;
other saved preferences are preserved. The operator's original Desktop files
are not modified.

## Race-detection spike

**Question:** Can readable enemy race reliably drive Undead/Tauren announcements
in both open-world PvP and battlegrounds?

**Observed from primary source, 2026-12-04:** Forever's `UnitRace` returns a race
ID, but is marked `SecretWhenUnitIdentityRestricted`. `PARTY_KILL` and `UnitGUID`
have the same conditional restriction. Honorable-kill credit only documents
`unitTarget`, not a victim GUID. Source-level feasibility is conditional, not a
successful in-game proof.

**Approach:** Observe enemy target/focus/mouseover/nameplate tokens. Keep
readable metadata for at most 120 seconds, keyed only by a readable player GUID.
Never branch on secret values or derive race from a localized name. The cache
is memory-only; revenge GUIDs persist per character only across UI reloads in
the current login session.

**Acceptance observations still needed in game:**

1. Target Undead and Tauren: `/fpva probe` reports 5 and 6 respectively.
2. Repeat outside and during combat in both the world and a battleground;
   record which contexts hide race or identity.
3. In personal-credit mode, kill each race and confirm just its race line plays.
4. In shared mode, earn shared credit and inspect `unknownVictims` with
   `/fpva status`. Do not infer identity support merely because the counter moves.
5. Confirm a known player's lethal recap arms revenge, it plays once, survives
   `/reload`, and disappears after logout/login.
6. Confirm double/triple kills at the two-second boundary; enter two different
   battlegrounds and verify their configured entry lines without reload repeats.
7. Win a battleground: Good Game plays once. Defeat/draw and reload after the result
   should not play it. Check `/fpva status` for event counts if a line is missing.

**Operator observation:** an Orc Hunter returned race ID `2` and level `53`
outside and during combat. This does not establish Undead/Tauren or battleground coverage.

**Verdict:** live race and attribution coverage remain **inconclusive** until
these observations are made. No combat-log access or secret-value workaround
is attempted.

Primary references:

- [Forever API baseline](https://warcraft.wiki.gg/wiki/Patch_1.60.1/API_changes)
- [Forever API/security notes](https://warcraft.wiki.gg/wiki/Patch_1.60.1/API_changes/notes)
- [Unit API and event contracts](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/UnitDocumentation.lua)
- [Death recap contract](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/DeathRecapDocumentation.lua)
- [Sound playback](https://warcraft.wiki.gg/wiki/API:PlaySoundFile)
- [Shared kill credit](https://warcraft.wiki.gg/wiki/PLAYER_PVP_KILLS_CHANGED)
- [Client-provided grey classification](https://warcraft.wiki.gg/wiki/API:UnitIsTrivial)
- [Difficulty-color thresholds](https://warcraft.wiki.gg/wiki/Mob_difficulty_colors)
- [Secret values](https://warcraft.wiki.gg/wiki/Secret_Values)
- [Battleground winner](https://warcraft.wiki.gg/wiki/API_GetBattlefieldWinner)
- [Actual battleground team](https://warcraft.wiki.gg/wiki/API_GetBattlefieldArenaFaction)

GitHub Actions tests and packages main-branch changes. Version tags trigger
CurseForge upload after tests, release-note validation, and configuration checks.
CurseForge files require moderation approval before App availability.
Grudgekeeper remains unchanged.
Enemy-party wipes remain unimplemented: readable group membership alone cannot
establish that all members of one enemy party were eliminated.

Critical killing blows are also deferred. In the verified Forever contracts,
`PARTY_KILL` supplies attacker/victim GUIDs but no critical-hit flag. `UNIT_COMBAT`
supplies a target and flag text, but no attacker identity or lethal-hit indicator;
its damage amount is secret. A nearby critical-hit notification is not proof of
a critical killing blow. The current Forever combat-log API does not expose
`GetCurrentEventInfo`, and damage-meter spell rows do not supply a per-hit crit
flag. No timing-based approximation is enabled.

- [Forever unit/event contracts](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/UnitDocumentation.lua)
- [Forever combat-log API](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/CombatLogDocumentation.lua)
- [Forever damage-meter API](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/DamageMeterDocumentation.lua)
