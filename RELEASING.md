# Distribution

## One-time setup

Create the World of Warcraft addon project in the
[CurseForge author console](https://authors.curseforge.com/#/projects/create/choose-game).
Use `icon.png` for its icon. Uploads require a real project, not just a reserved name.

In the GitHub repository Settings > Secrets and variables > Actions, configure:

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `CF_PROJECT_ID` | Numeric CurseForge project ID |
| Variable (optional) | `CF_GAME_VERSION_IDS` | Explicit comma-separated Forever version IDs, overriding automatic lookup |
| Secret | `CF_API_TOKEN` | Token from the [author token page](https://authors.curseforge.com/#/settings/api-tokens) |

Run the **Check CurseForge configuration** workflow after saving the token.
It makes a read-only authenticated request to
`https://wow.curseforge.com/api/game/versions` and resolves the exact version
corresponding to the TOC interface. Missing or ambiguous matches fail explicitly;
use `CF_GAME_VERSION_IDS` only after verifying the correct Forever IDs.
This check does not upload a file or verify project ownership/upload permission.
Recheck the supported client interface before each release. The current addon
targets interface `16001`.

The [CurseForge upload contract](https://support.curseforge.com/en/support/solutions/articles/9000197321-curseforge-api)
documents the token header, version IDs, multipart upload, and returned file ID.
Never commit or paste the API token.

## Release

1. Test in game. Offline tests do not establish live API availability.
2. Move the relevant `Unreleased` changes to a dated
   `## [0.1.0-beta.1] - YYYY-MM-DD` section in `CHANGELOG.md`, using the actual
   chosen version and date. Leave an `Unreleased` heading for future work.
3. Run `.\tools\Build-Changelog.ps1`, run the tests and package, then commit and
   push the reviewed changes. Confirm the GitHub **Test and package** workflow passes.
4. Create and push an annotated matching tag, for example
   `git tag -a v0.1.0-beta.1 -m "First beta"` then
   `git push origin v0.1.0-beta.1`. These commands publish; do not run them for a dry run.

Tag pushes run tests, stamp the packaged TOC version without modifying source,
build an archive, upload it to CurseForge, then create the GitHub release.
No release tags are created automatically. `alpha.N` tags upload alpha files;
`beta.N` and `rc.N` upload beta files; plain versions upload release files.
Missing configuration, missing dated notes, failed tests, or rejected uploads
fail the workflow explicitly.

CurseForge accepting an upload does not prove moderation approval or App
availability. Approved beta/release files can appear in the App; alpha-only
projects do not. Check the author dashboard after upload.

If CurseForge succeeds but the later GitHub release step fails, create the
GitHub release from the stored workflow artifact. Do not blindly rerun the
CurseForge upload: it could create a second file.

## Local checks

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
.\tools\Package.ps1
```

`dist\ForeverPvPAnnouncer-experimental.zip` is a local preview, not a release.
The clean staging pass removes stale files left behind by earlier builds.
Saved variables, tests, build tools, virtual environments, and Desktop originals
are not included in the distributable archive.
