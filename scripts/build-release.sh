#!/bin/sh
# Builds every file of a release into dist/release:
#   ultraplan.tar.gz        the npm pack file set (zero runtime dependencies), for Linux, Windows and Intel Macs
#   ut-todo-darwin-arm64    signed native Clack binary
#   install.sh, install.ps1 the installers
#   SHA256SUMS              checksums of the release files above
# Then it installs from that folder into a throwaway HOME, so a release whose installers do not match its files never
# gets out. Release only what this script built, and upload the whole folder:
#   scripts/build-release.sh && gh release create v<version> dist/release/*
# Run it from a clean checkout on a Mac with Apple silicon; needs npm and clack. Environment: CODESIGN_IDENTITY (default:
# the Developer ID Application identity in the keychain), ALLOW_UNSIGNED=1 (a local trial build, never for a release).
set -eu
cd "$(dirname "$0")/.."
OUT=dist/release
die() { printf 'build-release: %s\n' "$*" >&2; exit 1; }
[ "$(uname -s) $(uname -m)" = "Darwin arm64" ] || die "releases are built on a Mac with Apple silicon"
command -v clack >/dev/null 2>&1 || die "needs clack for the native binary"
VERSION=$(node -p 'require("./package.json").version')
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "build-release: the working tree has changes; build from a clean checkout" >&2; exit 1; }
command -v npm >/dev/null 2>&1 || { echo "build-release: needs npm (ships with Node 22.19+); install Node first" >&2; exit 1; }
commit=$(git rev-parse HEAD)
rm -rf "$OUT"; mkdir -p "$OUT"
stage=$(mktemp -d "${TMPDIR:-/tmp}/ultraplan-build.XXXXXX"); WORK="$stage/test"; trap 'rm -rf "$stage"' EXIT
npm pack --pack-destination "$stage" --loglevel=error >/dev/null
set -- "$stage"/ultraplan-*.tgz
[ -f "$1" ] || { echo "build-release: npm pack produced no archive" >&2; exit 1; }
mkdir "$stage/unpack"
tar -xzf "$1" -C "$stage/unpack"
TZ=UTC find "$stage/unpack" -exec touch -t 197001010000.00 {} +
( cd "$stage/unpack" && find package | LC_ALL=C sort > "$stage/list" )
if tar --version 2>/dev/null | grep -qi gnu; then
  tar -C "$stage/unpack" --owner=0 --group=0 --numeric-owner --mtime=@0 --no-recursion -cf "$stage/plain.tar" -T "$stage/list"
else
  COPYFILE_DISABLE=1 tar -C "$stage/unpack" --uid 0 --gid 0 --uname root --gname root --no-xattrs --no-recursion -cf "$stage/plain.tar" -T "$stage/list"
fi
gzip -n -c "$stage/plain.tar" > "$OUT/ultraplan.tar.gz"
cp scripts/install.sh scripts/install.ps1 "$OUT/"

# Run on macOS 14, not only on the builder's version. The compiler writes its cache path into the binary, so a cache
# under the home folder would publish the builder's name.
export MACOSX_DEPLOYMENT_TARGET=14.0 CLACK_CACHE_DIR="${CLACK_CACHE_DIR:-/tmp/clack-cache-ultraplan}"
bin_name=ut-todo-darwin-arm64
( cd clack && clack verify --strict . && clack build --release --strict . )
cp clack/.clack-out/ut-todo "$OUT/$bin_name"
chmod 0755 "$OUT/$bin_name"
if [ "${ALLOW_UNSIGNED:-}" != 1 ]; then
  ID="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)}"
  [ -n "$ID" ] || die "no Developer ID Application identity in the keychain; set CODESIGN_IDENTITY"
  codesign --force --options runtime --timestamp --identifier ut-todo --sign "$ID" "$OUT/$bin_name"
  codesign --verify --strict "$OUT/$bin_name"
fi
got=$("$OUT/$bin_name" --version)
[ "$got" = "ut-todo $VERSION" ] || die "the binary reports '$got', package.json says $VERSION"
if strings -a "$OUT/$bin_name" | grep -qF "$HOME"; then die "the binary contains the path $HOME"; fi

( cd "$OUT" && shasum -a 256 ultraplan.tar.gz install.sh install.ps1 "$bin_name" > SHA256SUMS )

# Every file the README tells people to download must be in this release.
# shellcheck disable=SC2013
for f in $(sed -n 's#.*releases/latest/download/\([A-Za-z0-9._-]*\).*#\1#p' README.md | sort -u); do
  [ -f "$OUT/$f" ] || die "README.md links to $f, which this release does not have"
done

# The installer must install this archive, twice, and refuse a changed one.
trial() { env -i HOME="$WORK/home" TMPDIR="$WORK" PATH=/usr/bin:/bin:/usr/sbin ULTRAPLAN_RELEASE_BASE="file://$1" sh "$OUT/install.sh" >"$WORK/log" 2>&1; }
mkdir "$WORK" "$WORK/home" "$WORK/bad"
if ! trial "$PWD/$OUT" || ! trial "$PWD/$OUT"; then cat "$WORK/log" >&2; die "install.sh cannot install this release"; fi
[ "$("$WORK/home/.local/bin/ut-todo" --version)" = "ut-todo $VERSION" ] || die "install.sh installed another version"
cp "$OUT"/* "$WORK/bad/"; printf x >> "$WORK/bad/$bin_name"
if trial "$WORK/bad"; then die "install.sh accepted a changed archive"; fi
echo "built $OUT for $commit"; cat "$OUT/SHA256SUMS"
[ "${ALLOW_UNSIGNED:-}" != 1 ] || { echo "UNSIGNED trial build: do not publish it"; exit 0; }
echo "Publish with: gh release create v$VERSION $OUT/*"
