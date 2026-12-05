import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import uuid
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("release", ROOT / "tools" / "release.py")
release = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(release)


class ReleaseTest(unittest.TestCase):
    def test_package_prunes_stale_audio_and_stamps_only_staged_toc(self):
        stage = ROOT / "dist" / "ForeverPvPAnnouncer"
        (stage / "Media").mkdir(parents=True, exist_ok=True)
        stale = stage / "Media" / f"stale-{uuid.uuid4().hex}.mp3"
        stale.write_bytes(b"removed recording")
        original_toc = (ROOT / "ForeverPvPAnnouncer.toc").read_bytes()
        try:
            result = subprocess.run(
                ["pwsh", "-NoProfile", "-File", str(ROOT / "tools" / "Package.ps1"),
                 "-Version", "0.0.0-alpha.0"],
                capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertFalse(stale.exists())
            self.assertEqual((ROOT / "ForeverPvPAnnouncer.toc").read_bytes(), original_toc)
            with zipfile.ZipFile(ROOT / "dist" / "ForeverPvPAnnouncer-0.0.0-alpha.0.zip") as archive:
                self.assertIn("ForeverPvPAnnouncer/Diagnostics.lua", archive.namelist())
                self.assertIn(b"Diagnostics.lua", archive.read("ForeverPvPAnnouncer/ForeverPvPAnnouncer.toc"))
                self.assertNotIn(f"ForeverPvPAnnouncer/Media/{stale.name}", archive.namelist())
                for name in archive.namelist():
                    if name.endswith("/"):
                        continue
                    relative = Path(name).relative_to("ForeverPvPAnnouncer")
                    data = archive.read(name)
                    if relative.name == "ForeverPvPAnnouncer.toc":
                        self.assertIn(b"## Version: 0.0.0-alpha.0", data)
                    else:
                        self.assertEqual(data, (ROOT / relative).read_bytes(), name)
        finally:
            stale.unlink(missing_ok=True)
            (ROOT / "dist" / "ForeverPvPAnnouncer-0.0.0-alpha.0.zip").unlink(missing_ok=True)

    def test_selects_only_tagged_notes_and_classifies_prereleases(self):
        for suffix, kind in (("", "release"), ("-alpha.1", "alpha"),
                             ("-beta.2", "beta"), ("-rc.1", "beta")):
            version = "1.2.3" + suffix
            text = f"## Unreleased\n\nFuture\n\n## [{version}] - 2026-12-04\n\n### Added\n\n- Voice board.\n\n## [0.1.0] - 2026-11-01\n\nOld"
            self.assertEqual(release.release_info("v" + version, text),
                             (version, kind, "### Added\n\n- Voice board."))

    def test_rejects_bad_tags_missing_notes_and_missing_configuration(self):
        for tag in ("main", "v1.2", "v1.2.3-bogus", "v1.2.3"):
            with self.assertRaises(ValueError):
                release.release_info(tag, "## Unreleased\n\nNot released.")
        with self.assertRaises(ValueError):
            release.release_info("v1.2.3", "## [1.2.3] - 2026-12-04\n\n")
        valid = {"CF_PROJECT_ID": "123", "CF_API_TOKEN": "test-token",
                 "CF_GAME_VERSION_IDS": "456,789"}
        for key in ("CF_PROJECT_ID", "CF_API_TOKEN"):
            with self.assertRaises(ValueError):
                release.upload_config({name: value for name, value in valid.items() if name != key})
        with self.assertRaises(ValueError):
            release.upload_config(dict(valid, CF_GAME_VERSION_IDS="456,invalid"))
        self.assertEqual(release.upload_config(dict(valid, CF_GAME_VERSION_IDS=""))[2], [])

    def test_resolves_exact_client_version_and_rejects_missing_or_ambiguous_matches(self):
        for versions, expected in (
            ([{"name": "1.60.1", "id": 123}, {"name": "1.15.9", "id": 456}], [123]),
            ([{"name": "1.15.9", "id": 456}], None),
            ([{"name": "1.60.1", "id": 123}, {"name": "1.60.1", "id": 789}], None),
            ([{"name": "1.60.1", "id": "invalid"}], None),
        ):
            with self.subTest(versions=versions):
                with patch.object(release.urllib.request, "urlopen") as opener:
                    opener.return_value.__enter__.return_value.read.return_value = json.dumps(versions).encode()
                    if expected:
                        self.assertEqual(release.resolve_game_versions("test-token", "## Interface: 16001\n"),
                                         expected)
                    else:
                        with self.assertRaises(ValueError):
                            release.resolve_game_versions("test-token", "## Interface: 16001\n")

    def test_upload_sends_archive_and_explicit_version_metadata(self):
        config = {"CF_PROJECT_ID": "123", "CF_API_TOKEN": "test-token",
                  "CF_GAME_VERSION_IDS": "456,789"}
        notes = "## [1.2.3-beta.1] - 2026-12-04\n\n### Added\n\n- Board.\n"
        with tempfile.TemporaryDirectory() as directory:
            archive = Path(directory) / "addon.zip"
            archive.write_bytes(b"test archive")
            with patch.object(release.urllib.request, "urlopen") as opener:
                opener.return_value.__enter__.return_value.read.return_value = b'{"id": 42}'
                with patch("builtins.print"):
                    release.upload("v1.2.3-beta.1", archive, notes, config)
                request = opener.call_args.args[0]
                self.assertEqual(request.full_url, "https://wow.curseforge.com/api/projects/123/upload-file")
                metadata = json.loads(request.data.split(b"\r\n\r\n", 1)[1].split(b"\r\n--", 1)[0])
                self.assertEqual(metadata["gameVersions"], [456, 789])
                self.assertEqual(metadata["releaseType"], "beta")
                self.assertIn(b"test archive", request.data)
            with patch.object(release.urllib.request, "urlopen") as opener:
                opener.return_value.__enter__.return_value.read.return_value = b'{}'
                with self.assertRaises(ValueError):
                    release.upload("v1.2.3-beta.1", archive, notes, config)
