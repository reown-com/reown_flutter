#!/usr/bin/env bash
#
# Moves the Swift Package Manager side of walletconnect_pay and
# reown_yttrium_utils to a Yttrium release.
#
#   ./scripts/update-yttrium.sh <version> [--skip-zip-check]
#
# - walletconnect_pay: sets the `exact:` yttrium version in its Package.swift.
# - reown_yttrium_utils: Yttrium no longer ships a YttriumUtils product, so the
#   plugin declares it itself. This rewrites the binary target's URL and
#   checksum and replaces the vendored YttriumUtils.swift. The Swift file and
#   the binary must come from the same release, or uniffi fails at runtime
#   with `apiChecksumMismatch`, so the script takes both from that release's
#   assets (never from the git tag).
#
# It doesn't touch the podspecs: the YttriumWrapper and YttriumUtilsWrapper
# pods stay at 0.10.59, the last version published to CocoaPods trunk.
#
# By default it downloads the Utils zip (~450 MB) and checks it against the
# release's .sha256. Pass --skip-zip-check to trust the .sha256 as is.

set -euo pipefail

usage() {
  echo "Usage: $0 <version> [--skip-zip-check]" >&2
  exit 1
}

[[ $# -ge 1 ]] || usage
VERSION="$1"
shift
CHECK_ZIP=1
for arg in "$@"; do
  case "$arg" in
    --skip-zip-check) CHECK_ZIP=0 ;;
    *) usage ;;
  esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "Version must look like X.Y.Z, got '$VERSION'" >&2
  exit 1
}

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PAY_MANIFEST="$ROOT/packages/walletconnect_pay/ios/walletconnect_pay/Package.swift"
UTILS_DIR="$ROOT/packages/reown_yttrium_utils/ios/reown_yttrium_utils"
UTILS_MANIFEST="$UTILS_DIR/Package.swift"
UTILS_SWIFT="$UTILS_DIR/Sources/YttriumUtils/YttriumUtils.swift"

BASE_URL="https://github.com/reown-com/yttrium/releases/download/$VERSION"
ZIP_URL="$BASE_URL/libyttrium-utils.xcframework.zip"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fetch() {
  curl --fail --silent --show-error --location --retry 3 -o "$2" "$1"
}

echo "Fetching Utils release assets for $VERSION"
fetch "$ZIP_URL.sha256" "$TMP/utils.sha256"
fetch "$BASE_URL/YttriumUtils.swift" "$TMP/YttriumUtils.swift"

CHECKSUM="$(awk '{print $1; exit}' "$TMP/utils.sha256")"
[[ "$CHECKSUM" =~ ^[0-9a-f]{64}$ ]] || {
  echo "Unexpected checksum in $ZIP_URL.sha256: '$CHECKSUM'" >&2
  exit 1
}
grep -q 'import yttriumUtilsFFI' "$TMP/YttriumUtils.swift" || {
  echo "YttriumUtils.swift from $VERSION doesn't look like the Utils bindings" >&2
  exit 1
}

if [[ "$CHECK_ZIP" == 1 ]]; then
  echo "Downloading the Utils zip to check its checksum"
  fetch "$ZIP_URL" "$TMP/libyttrium-utils.xcframework.zip"
  ACTUAL="$(shasum -a 256 "$TMP/libyttrium-utils.xcframework.zip" | awk '{print $1}')"
  if [[ "$ACTUAL" != "$CHECKSUM" ]]; then
    echo "Checksum mismatch: .sha256 says $CHECKSUM, zip is $ACTUAL" >&2
    exit 1
  fi
fi

# walletconnect_pay: the yttrium package version.
perl -0pi -e \
  's{(\.package\(url: "https://github.com/reown-com/yttrium", exact: ")[0-9.]+("\))}{${1}'"$VERSION"'${2}}' \
  "$PAY_MANIFEST"

# reown_yttrium_utils: binary target URL and checksum.
perl -0pi -e \
  's{releases/download/[0-9.]+/libyttrium-utils\.xcframework\.zip}{releases/download/'"$VERSION"'/libyttrium-utils.xcframework.zip}; s{(checksum: ")[0-9a-f]{64}(")}{${1}'"$CHECKSUM"'${2}}' \
  "$UTILS_MANIFEST"

cp "$TMP/YttriumUtils.swift" "$UTILS_SWIFT"

grep -q "exact: \"$VERSION\"" "$PAY_MANIFEST" || {
  echo "Failed to update $PAY_MANIFEST" >&2
  exit 1
}
grep -q "download/$VERSION/libyttrium-utils.xcframework.zip" "$UTILS_MANIFEST" \
  && grep -q "$CHECKSUM" "$UTILS_MANIFEST" || {
  echo "Failed to update $UTILS_MANIFEST" >&2
  exit 1
}

echo "Updated to Yttrium $VERSION:"
echo "  ${PAY_MANIFEST#"$ROOT"/}"
echo "  ${UTILS_MANIFEST#"$ROOT"/} (checksum $CHECKSUM)"
echo "  ${UTILS_SWIFT#"$ROOT"/}"
echo "The podspecs are unchanged (pods stay at 0.10.59)."
