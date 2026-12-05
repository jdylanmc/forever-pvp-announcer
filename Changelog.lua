local _, A = ...
A.CHANGELOG = [==[
# Changelog

Notable changes follow Keep a Changelog 1.1.0. No public release has been made.
Release tags use `vMAJOR.MINOR.PATCH`, optionally followed by `-alpha.N`,
`-beta.N`, or `-rc.N`.

## Unreleased

### Added

- PvP voice announcements for personal or shared kill credit, rolling multikills,
  higher-level enemies, session revenge, Undead/Tauren kills, and battleground entry/victory.
- Native Options soundboard with previews, one event per sound, rotating event
  selections, assigned/unused groups, search, and temporary removal marks.
- Changelog inside Options and automated tests, packaging, and tag-triggered
  CurseForge release preparation with a read-only configuration check.
- Fantasy announcer microphone project icon.

### Removed

- Profanity recordings and operator-marked recordings, including duplicate aliases.

### Fixed

- Preserve unmarked sound assignments and other preferences when retired sounds
  are removed.
- Unassigned race events no longer suppress other matching kill announcements.
]==]
