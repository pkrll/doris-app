#!/usr/bin/env bash
# Writes Config/Signing.local.xcconfig with the real bundle ID and team. Run it once on a Mac:
# `BUNDLE_ID=… APPLE_TEAM_ID=… scripts/signing-config.sh`, then `xcodegen generate`.
# Without that file the committed placeholders stay, which is enough to build and test;
# scripts/release.sh needs it.
set -euo pipefail

cd "$(dirname "$0")/.."

missing=()
for v in APPLE_TEAM_ID BUNDLE_ID; do
  [[ -n "${!v:-}" ]] || missing+=("$v")
done
if (( ${#missing[@]} )); then
  echo "Missing ${missing[*]}." >&2
  exit 1
fi

cat > Config/Signing.local.xcconfig <<CONFIG
// Written by scripts/signing-config.sh. Not committed.
PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID
DEVELOPMENT_TEAM = $APPLE_TEAM_ID
CONFIG
echo "Wrote Config/Signing.local.xcconfig."
