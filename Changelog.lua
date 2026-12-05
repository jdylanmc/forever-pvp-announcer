local _, A = ...
A.CHANGELOG = [==[
# Changelog

Notable changes follow Keep a Changelog 1.1.0.
Release tags use `vMAJOR.MINOR.PATCH`, optionally followed by `-alpha.N`,
`-beta.N`, or `-rc.N`.

## Unreleased

### Added

- Tester reports: `/fpva report` freezes recent activity and state before you
  describe an issue; save the newest 20 across reloads and copy diagnostics from
  Options for manual email.

### Removed

- Temporary sound-removal checkboxes, marked-only filter, and review text.
  Sounds, assignments, saved marks, and playback remain unchanged.

### Fixed

- Keep soundboard header buttons, search, and filters inside narrow native
  Options panels; place Stop audio and Changes together above the sound list.

## [0.1.0-beta.1] - 2026-12-04

### Added

- PvP voice announcements for personal or shared kill credit, rolling multikills,
  higher-level enemies, session revenge, Undead/Tauren kills, and battleground entry/victory.
- Native Options soundboard with previews, one event per sound, rotating event
  selections, assigned/unused groups, search, and temporary removal marks.
- Changelog inside Options and automated tests, packaging, and tag-triggered
  CurseForge release preparation with a read-only configuration check.
- Fantasy announcer microphone project icon.

### Changed

- Multikill windows now support up to 300 seconds (5 minutes) for testing.
  The default remains 2 seconds.

### Removed

- Profanity recordings and operator-marked recordings, including duplicate aliases.

### Fixed

- Preserve unmarked sound assignments and other preferences when retired sounds
  are removed.
- Unassigned race events no longer suppress other matching kill announcements.
]==]
