#!/usr/bin/env python3
"""Attaches the desktop installers to the GitHub release.

    publish.py <folder>             with RELEASE_TAG, GITHUB_SHA, GITHUB_REPOSITORY and GH_TOKEN set
    publish.py --rehearse <folder>  reads what publishing reads, about the newest release, changes nothing

A file on a published release is never replaced. One that is already there is
skipped, so a failed run can be run again. If the name is taken by another file,
such as one of an earlier build, nothing is attached at all.

A release made here is a draft until all four are there. One that a person has
published already is public meanwhile: people see some of the files until the
rest are uploaded, or until a run that broke off is run again.
"""
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

KINDS = ("macOS-arm64-signed.dmg", "Windows-x64-setup.exe", "Linux-amd64.deb", "Linux-x86_64.AppImage")
REPO = os.environ["GITHUB_REPOSITORY"]
REHEARSE = sys.argv[1] == "--rehearse"


def gh(*args):
    done = subprocess.run(["gh", *args], capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"::error::gh {' '.join(args[:3])} failed: {done.stderr.strip()}")
    return done.stdout


def read(path, *options):
    return json.loads(gh("api", *options, f"repos/{REPO}/{path}"))


def change(*args):
    """Everything that changes something goes through here."""
    if REHEARSE:
        print("Would run: gh", *(Path(arg).name if arg.startswith("/") else arg for arg in args))
    else:
        gh(*args)


def releases():
    """Newest first, with drafts if the token may write."""
    return [release for page in read("releases?per_page=100", "--paginate", "--slurp") for release in page]


def find(tag):
    return next((release for release in releases() if release["tag_name"] == tag), None)


def number(tag):
    return tuple(int(part) for part in tag[1:].split(".")) if re.fullmatch(r"v\d+\.\d+\.\d+", tag) else ()


def newest():
    """The newest published release, and its commit found another way than publishing does."""
    tag = next((r["tag_name"] for r in releases() if not r["draft"] and number(r["tag_name"])), None)
    if not tag:
        sys.exit("::error::There is no release to rehearse with")
    named = read(f"git/ref/tags/{tag}")["object"]
    while named["type"] == "tag":
        named = read(f"git/tags/{named['sha']}")["object"]
    return tag, named["sha"]


def main(folder):
    tag, commit = newest() if REHEARSE else (os.environ["RELEASE_TAG"], os.environ["GITHUB_SHA"])
    names = sorted(f"Rapport-{'dryrun' if REHEARSE else tag}-{kind}" for kind in KINDS)
    found = sorted(file.name for file in folder.iterdir())
    if found != names:
        sys.exit(f"::error::Expected {names}, found {found}")
    digests = {name: "sha256:" + hashlib.sha256((folder / name).read_bytes()).hexdigest() for name in names}
    if read(f"commits/refs/tags/{tag}")["sha"] != commit:
        sys.exit(f"::error::{tag} does not name the commit that was built, {commit}")

    release = find(tag)
    if not release:
        # A draft until every file is there, so that nobody sees half a release.
        change("release", "create", tag, "-R", REPO, "--draft", "--verify-tag", "--generate-notes", "--title", f"Rapport {tag}")
        release = find(tag) or sys.exit(f"::error::The release {tag} was created but cannot be found")
    # One this workflow made, now or in a run that broke off. A person publishes their own.
    ours = release["draft"] and release["author"]["login"] == "github-actions[bot]"

    there = {asset["name"]: asset for asset in release["assets"] if asset["name"] in names}
    same = [name for name, asset in there.items() if asset["state"] == "uploaded" and asset["digest"] == digests[name]]
    other = [name for name, asset in there.items() if asset["state"] == "uploaded" and name not in same]
    if other and not release["draft"]:
        sys.exit(f"::error::{tag} is published and already has other files named {', '.join(other)}. "
                 "Nothing was attached. Release a new version instead.")
    for name, asset in there.items():
        if name not in same:  # Broken off, or from an earlier build of a draft.
            change("api", "--method", "DELETE", f"repos/{REPO}/releases/assets/{asset['id']}")
    missing = [str(folder.resolve() / name) for name in names if name not in same]
    if missing:
        # Without --clobber: a name taken since is an error.
        change("release", "upload", tag, "-R", REPO, *missing)
    if ours:
        # GitHub calls the release published last "Latest", even an old draft finished late.
        newer = any(number(r["tag_name"]) > number(tag) for r in releases() if not r["draft"] and not r["prerelease"])
        change("release", "edit", tag, "-R", REPO, "--draft=false", f"--latest={'false' if newer else 'true'}")
    if REHEARSE:
        print(f"PASS rehearsed with {tag} at {commit}, and changed nothing")
    else:
        print(f"PASS attached {len(missing)} files to {tag}; {len(same)} were already there")
        if release["draft"] and not ours:
            print(f"::warning::{tag} is a draft that a person made, so it is not published yet")


if __name__ == "__main__":
    main(Path(sys.argv[-1]))
