---
name: release
description: Raise the version in a release commit with the what's new list as its notes, tag it and build main, through scripts/release.sh. Only the owner starts this.
disable-model-invocation: true
---

The owner has asked for a build of `main`: $ARGUMENTS

Running this command is the approval; never run `scripts/release.sh` without it, except with `--dry-run`. Local only: in a cloud session, say so and stop. The owner can also run the script themselves. It then writes the notes from the commit subjects.

1. `git pull --rebase` on `main`. Make sure everything the build should contain is pushed: no uncommitted changes, and `main` matches `origin/main`. If not, say so and stop. The script checks this too.
2. Run `scripts/release.sh --dry-run`. It changes nothing. If it says this is a rebuild, the version and the notes are settled, and the dry run printed them. Check first that this version has no build: `gh release view v<version>` shows that. If it has one, say so and stop, unless the owner asked for the same commit again.
3. Unless this is a rebuild, write the what's new list to a file in the scratchpad: one line for each change that the owner would notice, from the commits since the last tag (`git describe --tags --abbrev=0 --match 'v[0-9]*'`; if it finds none, this is the first version, so read them all). With nothing to list, write one line saying this build has only fixes and small improvements. Keep it under 3,900 characters.
4. Unless this is a rebuild, pick the level from what changed in the app, using the commit types as a guide and your judgement over them:
   - **patch**: only fixes, performance, refactors, docs, build or tests; nothing the owner would see as new.
   - **minor**: anything new the owner can see or use, usually a `feat`.
   - **major**: never on your own. If the changes look like they warrant one (a breaking change, a `!` or `BREAKING CHANGE` commit, or a change of what the app is), ask the owner with what you found and the minor bump as the alternative, and do what they choose.
   - **an exact version**, in place of a level, only when the owner passed one.
5. Run `scripts/release.sh <level or version> --notes <file>` in the background. It raises the version, commits `chore(release): <version>` with the notes as its body, tags and pushes that commit, then builds it. On a rebuild, leave out the level or version and the notes. Quote only the lines the script printed.
   Notarization takes a few minutes, and nothing is installed on this Mac. Its logs are in `build/release/`, for when a step fails.
6. When it succeeds, send the owner a push notification with the version and the line that says it was released, and tell them in a few lines the level or version you picked and why, if you picked one. Give them the what's new list.
7. If it fails, say which step failed, from the line it printed and any log it names, and notify the owner.
   The version and its tag stay. Running the script again on the same commit rebuilds that version; a fix is a new commit, so the next run raises a new version. Running it again needs the owner to ask again. What the script needs is the owner's, and the top of `scripts/release.sh` says how to set each up: name the one that is missing.

## Releasing

`scripts/release.sh` notarizes and staples with the `asc-notary` keychain profile, which holds the team's App Store Connect key once per Mac and serves every app. It needs the real bundle ID and team in the uncommitted `Config/Signing.local.xcconfig`, which `scripts/signing-config.sh` writes, and the Developer ID Application certificate. If only the GitHub release failed, the notarized app is in `build/release/`, and a rerun rebuilds it.
