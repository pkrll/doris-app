#!/usr/bin/env bash
# Releases main: raises the version in a release commit, writes the notes, tags that commit and
# builds it. The owner runs it from the repository, or asks for /release in a session.
#
#   scripts/release.sh [major|minor|patch|<version>] [--notes <file>] [--dry-run]
#
# The level defaults to patch. An exact version such as 1.8.0, higher than the current one, replaces
# the level.
# Each version is archived, signed with Developer ID, notarized and published as a GitHub release, on this Mac.
#
# The notes are the commit subjects since the last tag, or the text in --notes. They are the body of
# the release commit, so a rebuild reads the same text. --dry-run says what would happen and
# changes nothing.
#
# A head that is already this version's release commit raises nothing and is built again, as after
# a failed build.
#
# Needs, on this Mac:
# - The gh CLI, logged in with permission to create releases on the repository.
# - Config/Signing.local.xcconfig with the real bundle ID and team (scripts/signing-config.sh).
# - The team's Developer ID Application certificate in the login keychain, or an Xcode account
#   allowed to create it.
# - The team's App Store Connect API key (Developer role) stored as a keychain profile, once per Mac and shared by
#   every app: `xcrun notarytool store-credentials asc-notary --key <key file> --key-id <id> --issuer <issuer id>`
#   The keychain keeps a copy, so the key file can then be deleted. NOTARY_PROFILE names another profile.
#
# The xcodebuild logs go to build/release/*.log and are not printed: they are long.
set -euo pipefail

cd "$(dirname "$0")/.."

profile="${NOTARY_PROFILE:-asc-notary}"
out=build/release
app=Doris.app

fail() { echo "release: $*" >&2; exit 1; }

level=patch
notes_file=
dry_run=0
while (( $# )); do
  case "$1" in
    major|minor|patch) level="$1" ;;
    [0-9]*)
      [[ "$1" =~ ^(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}$ ]] || fail "\"$1\" is not a version such as 1.8.0."
      level="$1"
      ;;
    --notes) [[ $# -ge 2 ]] || fail "--notes needs a file."; notes_file="$2"; shift ;;
    --dry-run) dry_run=1 ;;
    *) fail "unknown argument \"$1\"; the top of this script lists the ones it takes." ;;
  esac
  shift
done

# Release only what is on GitHub, so the tag marks a commit everyone has.
[[ "$(git branch --show-current)" == main ]] || fail "Check out main first."
[[ -z "$(git status --porcelain)" ]] || fail "There are uncommitted changes; commit and push them, or stash them."
git fetch --quiet --tags origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
  || fail "main is not the same as origin/main; pull or push first."

current=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"$/\1/p' project.yml)
[[ "$current" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || fail "No version like 1.2.3 in MARKETING_VERSION in project.yml."
tagged=$(git rev-parse --quiet --verify "refs/tags/v$current^{commit}" || true)

# The head is already this version's when the tag is on it, or when it is an untagged release commit.
if [[ "$tagged" == "$(git rev-parse HEAD)" ]] \
  || [[ -z "$tagged" && "$(git log -1 --format=%s)" == "chore(release): $current" ]]; then
  [[ "$level" != [0-9]* || "$level" == "$current" ]] \
    || fail "This commit is already the release commit of $current, so it can't be $level. Leave the version out to rebuild it."
  raise=0
  version="$current"
  note=$(git log -1 --format=%b)
else
  raise=1
  IFS=. read -r major minor patch <<< "$current"
  case "$level" in
    major) version="$((major + 1)).0.0" ;;
    minor) version="$major.$((minor + 1)).0" ;;
    patch) version="$major.$minor.$((${patch:-0} + 1))" ;;
    *)
      base="$major.$minor.${patch:-0}"
      [[ "$level" != "$base" && "$(printf '%s\n' "$level" "$base" | sort -V | tail -1)" == "$level" ]] \
        || fail "The version $level is not higher than $current."
      version="$level"
      level=exact
      ;;
  esac
  ! git rev-parse --quiet --verify "refs/tags/v$version" >/dev/null \
    || fail "Version $version already has a tag; raise MARKETING_VERSION in project.yml past it."
  if [[ -n "$notes_file" ]]; then
    note=$(cat "$notes_file") || fail "Could not read $notes_file."
  else
    last=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)
    note=$(git log --format='- %s' "${last:+$last..}HEAD" | grep -v '^- chore(release): ' || true)
  fi
fi

if (( raise )); then
  echo "Version: $version, raised from $current ($level)."
else
  echo "Version: $version. This commit is already its release commit, so this is a rebuild."
fi
echo "Notes:"
printf '%s\n' "$note" | sed 's/^/  /'
if (( dry_run )); then
  (( ! raise )) || echo "Would commit \"chore(release): $version\" and push it."
  [[ "$tagged" == "$(git rev-parse HEAD)" ]] || echo "Would tag v$version and push the tag."
  echo "Would build it."
  exit 0
fi

# Before anything changes, so that a missing tool doesn't leave a version with no build.
grep -Eq '^DEVELOPMENT_TEAM *= *[^ ]' Config/Signing.local.xcconfig 2>/dev/null \
  || fail "Config/Signing.local.xcconfig has no team. Run scripts/signing-config.sh."
command -v xcodegen >/dev/null || fail "XcodeGen is not installed."
gh auth status >/dev/null 2>&1 || fail "gh is not logged in. Run \`gh auth login\`."
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
  || fail "No notarization credentials in the keychain profile \"$profile\". See the top of this script."

if (( raise )); then
  sed -i '' "s/^\( *MARKETING_VERSION: *\)\"$current\"/\1\"$version\"/" project.yml
  git add project.yml
  printf 'chore(release): %s\n\n%s\n' "$version" "$note" | git commit --quiet -F -
fi
if ! git rev-parse --quiet --verify "refs/tags/v$version" >/dev/null; then
  git tag -a "v$version" -m "Doris $version"
fi
git push --quiet --atomic origin main "v$version" || fail "Pushing the release commit and v$version failed."

echo "Releasing Doris ${version}…"

rm -rf "$out"
mkdir -p "$out"

echo "Generating the project…"
xcodegen generate --quiet

echo "Archiving Release…"
xcodebuild archive -scheme Doris -configuration Release -destination 'generic/platform=macOS' \
  -archivePath "$out/Doris.xcarchive" -allowProvisioningUpdates MARKETING_VERSION="$version" \
  >"$out/archive.log" 2>&1 || fail "Archive failed; see $out/archive.log."

echo "Exporting with Developer ID…"
cat >"$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>method</key>
<string>developer-id</string>
<key>signingStyle</key>
<string>automatic</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$out/Doris.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist" -allowProvisioningUpdates >"$out/export.log" 2>&1 \
  || fail "Export failed; see $out/export.log."

echo "Notarizing (this takes a few minutes)…"
ditto -c -k --keepParent "$out/export/$app" "$out/Doris.zip"
xcrun notarytool submit "$out/Doris.zip" --keychain-profile "$profile" --wait --output-format json \
  >"$out/notarize.json" || fail "Notarization request failed; see $out/notarize.json."
grep -q '"status" *: *"Accepted"' "$out/notarize.json" \
  || fail "Notarization was not accepted; see $out/notarize.json and \`xcrun notarytool log <id> --keychain-profile $profile\`."
xcrun stapler staple -q "$out/export/$app"
spctl --assess --type execute "$out/export/$app" || fail "Gatekeeper rejects the notarized app."

asset="$out/Doris-$version.zip"
ditto -c -k --keepParent "$out/export/$app" "$asset"

echo "Publishing the release…"
if gh release view "v$version" >/dev/null 2>&1; then
  # A rebuild of a released version replaces its app and keeps its notes.
  gh release upload "v$version" "$asset" --clobber >/dev/null \
    || fail "Uploading to the release v$version failed; the notarized app is $asset."
else
  printf '%s\n' "$note" > "$out/notes.md"
  gh release create "v$version" "$asset" --verify-tag --title "Doris $version" --notes-file "$out/notes.md" >/dev/null \
    || fail "Creating the release v$version failed; the notarized app is $asset."
fi

echo "Released Doris $version ($(git rev-parse --short HEAD)): $(gh release view "v$version" --json url --jq .url)"
