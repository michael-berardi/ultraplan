#!/bin/sh
# Builds every file of a release into dist/release: the signed macOS (Apple Silicon) archive
# (ut-todo-<version>-macos-arm64.tar.gz), the Linux archives (arm64, x86_64), a legacy compatibility binary
# (ut-todo-darwin-arm64, kept strictly for pre-1.1.0 installers), install.sh and SHA256SUMS; then installs from that
# folder into a throwaway HOME. Upload the whole folder: scripts/build-release.sh && gh release create v<version> dist/release/*
# Needs Linack or a running Docker for Linux. Environment: CLACK_BIN, CODESIGN_IDENTITY (default: the Developer ID Application
# identity in the keychain), ALLOW_UNSIGNED=1 and SKIP_LINUX=1 (a local trial build, never for a release).
set -eu
cd "$(dirname "$0")/.."
NAME=ut-todo
PACKAGE=clack
OUT=dist/release
die() { printf 'build-release: %s\n' "$*" >&2; exit 1; }

[ -z "$(git status --porcelain --untracked-files=no)" ] || die "the working tree has changes; build from a clean checkout"
[ "$(uname -s) $(uname -m)" = "Darwin arm64" ] || die "releases are built on macOS (Apple Silicon)"
CLACK="${CLACK_BIN:-$(command -v clack)}" || die "needs clack (or set CLACK_BIN)"
VERSION=$(sed -n 's/^version = "\([0-9.]*\)".*/\1/p' "$PACKAGE/clack.toml" | head -n 1)
[ -n "$VERSION" ] || die "cannot read the version from $PACKAGE/clack.toml"

# Run on macOS 14, not only on the builder's version. The compiler writes its cache path into the binary, so a cache
# under the home folder would publish the builder's name.
export MACOSX_DEPLOYMENT_TARGET=14.0 CLACK_CACHE_DIR="${CLACK_CACHE_DIR:-/tmp/clack-cache-ultraplan}"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/ultraplan-release.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
rm -rf "$OUT"; mkdir -p "$OUT" "$WORK/stage"
"$CLACK" verify --strict "$PACKAGE"
"$CLACK" test "$PACKAGE"
BIN="$WORK/stage/$NAME"
"$CLACK" build --release --strict --strip -o "$BIN" "$PACKAGE"
if [ "${ALLOW_UNSIGNED:-}" != 1 ]; then
  ID="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)}"
  [ -n "$ID" ] || die "no Developer ID Application identity in the keychain; set CODESIGN_IDENTITY"
  codesign --force --options runtime --timestamp --identifier "$NAME" --sign "$ID" "$BIN"
  codesign --verify --strict "$BIN"
fi
got=$("$BIN" --version)
[ "$got" = "$NAME $VERSION" ] || die "the binary reports '$got', clack.toml says $VERSION"
if strings -a "$BIN" | grep -qF "$HOME"; then die "the binary contains the path $HOME"; fi
sh scripts/test-cli.sh "$BIN"

# Legacy compatibility binary kept for pre-1.1.0 installers; 1.1.0+ uses the macos-arm64 archive.
cp "$BIN" "$OUT/$NAME-darwin-arm64"
ARCHIVE="$NAME-$VERSION-macos-arm64.tar.gz"
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$OUT/$ARCHIVE" -C "$WORK/stage" "$NAME"
if [ "${SKIP_LINUX:-}" != 1 ]; then
  scripts/build-linux.sh "$WORK/linux"
  for arch in arm64 x86_64; do
    COPYFILE_DISABLE=1 tar --no-xattrs -czf "$OUT/$NAME-$VERSION-linux-$arch.tar.gz" -C "$WORK/linux/$arch" "$NAME"
  done
fi
cp scripts/install.sh "$OUT/install.sh"
( cd "$OUT" && shasum -a 256 "$NAME-darwin-arm64" *.tar.gz install.sh > SHA256SUMS )

# Every file the README tells people to download must be in this release.
# shellcheck disable=SC2013
for f in $(sed -n 's#.*releases/latest/download/\([A-Za-z0-9._-]*\).*#\1#p' README.md | sort -u); do
  [ -f "$OUT/$f" ] || die "README.md links to $f, which this release does not have"
done

# The installer must install this archive, twice, and refuse a changed one.
trial() { env -i HOME="$WORK/home" TMPDIR="$WORK" PATH=/usr/bin:/bin:/usr/sbin ULTRAPLAN_RELEASE_BASE="file://$1" sh "$OUT/install.sh" >"$WORK/log" 2>&1; }
mkdir "$WORK/home" "$WORK/bad"
if ! trial "$PWD/$OUT" || ! trial "$PWD/$OUT"; then cat "$WORK/log" >&2; die "install.sh cannot install this release"; fi
[ "$("$WORK/home/.local/bin/$NAME" --version)" = "$NAME $VERSION" ] || die "install.sh installed another version"
cp "$OUT"/* "$WORK/bad/"; printf x >> "$WORK/bad/$ARCHIVE"
if trial "$WORK/bad"; then die "install.sh accepted a changed archive"; fi
if [ "${SKIP_LINUX:-}" != 1 ]; then
  # Linack on a Mac when it is installed, else Docker. LINUX_RUNNER=docker or linack chooses.
  RUNNER="${LINUX_RUNNER:-}"
  if [ -z "$RUNNER" ]; then
    RUNNER=docker
    if [ "$(uname -s)" = Darwin ] && command -v linack >/dev/null 2>&1; then RUNNER=linack; fi
  fi
  "$RUNNER" run --rm -v "$PWD/$OUT:/release:ro" -e ULTRAPLAN_RELEASE_BASE=file:///release alpine:3.20 sh -euc \
    'apk add -q --no-cache curl; sh /release/install.sh >/dev/null; [ "$("$HOME/.local/bin/'"$NAME"'" --version)" = "'"$NAME $VERSION"'" ]' ||
    die "install.sh cannot install this release on Linux"
fi
echo "Release files in $OUT:"; cat "$OUT/SHA256SUMS"
if [ "${ALLOW_UNSIGNED:-}" = 1 ] || [ "${SKIP_LINUX:-}" = 1 ]; then echo "Trial build: do not publish it"; exit 0; fi
echo "Publish with: gh release create v$VERSION $OUT/*"
