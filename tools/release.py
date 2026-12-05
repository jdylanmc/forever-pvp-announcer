"""Validate release tags/notes and upload an already tested archive to CurseForge."""

import argparse
import json
import os
from pathlib import Path
import re
import urllib.request
import uuid

ROOT = Path(__file__).resolve().parents[1]


def release_info(tag, changelog):
    match = re.fullmatch(r"v(\d+\.\d+\.\d+(?:-(alpha|beta|rc)\.\d+)?)", tag)
    if not match:
        raise ValueError("Expected vMAJOR.MINOR.PATCH[-alpha.N|-beta.N|-rc.N]")
    version, qualifier = match.groups()
    heading = re.search(
        rf"^## \[{re.escape(version)}\] - \d{{4}}-\d{{2}}-\d{{2}}\s*$",
        changelog, re.MULTILINE,
    )
    if not heading:
        raise ValueError(f"CHANGELOG.md needs a dated ## [{version}] release section")
    notes = re.split(r"^## ", changelog[heading.end():], maxsplit=1, flags=re.MULTILINE)[0].strip()
    if not notes:
        raise ValueError("Release notes must not be empty")
    return version, ("alpha" if qualifier == "alpha" else "beta" if qualifier else "release"), notes


def upload_config(environ):
    project = environ.get("CF_PROJECT_ID", "")
    token = environ.get("CF_API_TOKEN", "")
    raw_versions = environ.get("CF_GAME_VERSION_IDS", "")
    if not re.fullmatch(r"[1-9]\d*", project):
        raise ValueError("Set the CF_PROJECT_ID repository variable to the CurseForge project ID")
    if not token:
        raise ValueError("Set the CF_API_TOKEN repository secret")
    if raw_versions and not re.fullmatch(r"[1-9]\d*(?:,[1-9]\d*)*", raw_versions):
        raise ValueError("CF_GAME_VERSION_IDS must contain comma-separated Forever game-version IDs")
    return project, token, [int(value) for value in raw_versions.split(",")] if raw_versions else []


def resolve_game_versions(token, toc):
    match = re.search(r"^## Interface:\s*(\d+)\s*$", toc, re.MULTILINE)
    if not match:
        raise ValueError("Expected one numeric Interface in the TOC")
    interface = int(match.group(1))
    name = f"{interface // 10000}.{interface // 100 % 100}.{interface % 100}"
    request = urllib.request.Request(
        "https://wow.curseforge.com/api/game/versions", headers={"X-Api-Token": token},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        versions = json.load(response)
    if not isinstance(versions, list):
        raise ValueError("CurseForge returned an invalid game-version list")
    matches = [item for item in versions if isinstance(item, dict) and item.get("name") == name]
    if len(matches) != 1 or type(matches[0].get("id")) is not int or matches[0]["id"] <= 0:
        raise ValueError(
            f"Cannot uniquely resolve CurseForge version {name}; "
            "verify Forever support and configure CF_GAME_VERSION_IDS explicitly"
        )
    return [matches[0]["id"]]


def upload(tag, archive, changelog, environ):
    version, kind, notes = release_info(tag, changelog)
    project, token, game_versions = upload_config(environ)
    if not game_versions:
        game_versions = resolve_game_versions(token, (ROOT / "ForeverPvPAnnouncer.toc").read_text())
    metadata = json.dumps({
        "changelog": notes, "changelogType": "markdown",
        "displayName": f"Forever PvP Announcer {version}",
        "gameVersions": game_versions, "releaseType": kind,
    }).encode()
    boundary = uuid.uuid4().hex
    body = (
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"metadata\"\r\n"
        "Content-Type: application/json\r\n\r\n"
    ).encode() + metadata + (
        f"\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; "
        f"filename=\"{archive.name}\"\r\nContent-Type: application/zip\r\n\r\n"
    ).encode() + archive.read_bytes() + f"\r\n--{boundary}--\r\n".encode()
    request = urllib.request.Request(
        f"https://wow.curseforge.com/api/projects/{project}/upload-file",
        data=body, method="POST",
        headers={"X-Api-Token": token, "Content-Type": f"multipart/form-data; boundary={boundary}"},
    )
    with urllib.request.urlopen(request, timeout=120) as response:
        result = json.load(response)
    if not isinstance(result.get("id"), int) or result["id"] <= 0:
        raise ValueError("CurseForge did not return a valid uploaded file ID")
    print(f"CurseForge accepted file {result['id']}; moderation/publication status is not verified.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("prepare", "upload", "check"))
    parser.add_argument("tag", nargs="?")
    args = parser.parse_args()
    if args.command == "check":
        project, token, versions = upload_config(os.environ)
        if not versions:
            versions = resolve_game_versions(token, (ROOT / "ForeverPvPAnnouncer.toc").read_text())
        print(f"Configured project: {project}; game-version IDs: {versions}. No file uploaded.")
        return
    if not args.tag:
        parser.error("prepare and upload require a release tag")
    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    version, kind, notes = release_info(args.tag, changelog)
    if args.command == "prepare":
        (ROOT / "dist").mkdir(exist_ok=True)
        (ROOT / "dist" / "release-notes.md").write_text(notes + "\n", encoding="utf-8")
        if os.environ.get("GITHUB_OUTPUT"):
            with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
                output.write(f"version={version}\nprerelease={'false' if kind == 'release' else 'true'}\n")
        print(f"Prepared {version} ({kind})")
    else:
        upload(args.tag, ROOT / "dist" / f"ForeverPvPAnnouncer-{version}.zip", changelog, os.environ)


if __name__ == "__main__":
    main()
