#!/bin/sh
# UltraPlan installer:  curl -fsSL https://github.com/michael-berardi/ultraplan/releases/latest/download/install.sh | sh
# Installs the native `ut-todo` program for macOS (Apple silicon) or Linux (arm64, x86_64). The release archive is
# checked against SHA256SUMS before anything is installed. Re-running upgrades in place. No sudo, no profile edits.
# Environment: ULTRAPLAN_HOME (default ~/.ultraplan), ULTRAPLAN_BIN_DIR (default ~/.local/bin),
# ULTRAPLAN_VERSION (default: latest, 1.1.0 or newer), ULTRAPLAN_RELEASE_BASE (download base override, used by tests).
# ULTRAPLAN_KEEP_PREVIOUS is set by `ut-todo update`: the release it replaces is kept once for rollback.
set -eu

REPO="michael-berardi/ultraplan"
HOME_DIR="${ULTRAPLAN_HOME:-$HOME/.ultraplan}"
case "$HOME_DIR" in /*) ;; *) HOME_DIR="$(pwd)/$HOME_DIR" ;; esac
APP="$HOME_DIR/app"
BIN_DIR="${ULTRAPLAN_BIN_DIR:-$HOME/.local/bin}"
case "$BIN_DIR" in /*) ;; *) BIN_DIR="$(pwd)/$BIN_DIR" ;; esac
if [ -n "${ULTRAPLAN_RELEASE_BASE:-}" ]; then BASE="$ULTRAPLAN_RELEASE_BASE"
elif [ -n "${ULTRAPLAN_VERSION:-}" ]; then BASE="https://github.com/$REPO/releases/download/v${ULTRAPLAN_VERSION#v}"
else BASE="https://github.com/$REPO/releases/latest/download"; fi

say() { printf '%s\n' "$*"; }
die() { printf 'ultraplan install: %s\n' "$*" >&2; exit 1; }

if command -v curl >/dev/null 2>&1; then fetch() { curl -fsSL --retry 3 -o "$2" "$1" || die "download failed: $1"; }
elif command -v wget >/dev/null 2>&1; then fetch() { wget -q -O "$2" "$1" || die "download failed: $1"; }
else die "needs curl or wget; install one with your package manager (macOS ships curl)"; fi
command -v tar >/dev/null 2>&1 || die "needs tar; install it with your package manager"

if command -v sha256sum >/dev/null 2>&1; then sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else die "needs sha256sum or shasum; install coreutils (or perl) with your package manager"; fi

main() {
TMP=$(mktemp -d "${TMPDIR:-/tmp}/ultraplan-install.XXXXXX") || die "cannot create a temporary folder"
STAGE="$TMP"; SHIM_NEW="$TMP"
trap 'rm -rf "$TMP" "$STAGE" "$SHIM_NEW"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# expect <file> <name> <sums-file>: the file's SHA-256 must equal the line for <name> in the sums file.
expect() {
  want=$(awk -v n="$2" '{ f=$2; sub(/^\*/, "", f); if (f == n) { print tolower($1); exit } }' "$3")
  case "$want" in *[!0-9a-f]*) want="" ;; esac
  [ "${#want}" = 64 ] || die "no valid checksum for $2 in $(basename "$3"); nothing was installed"
  got=$(sha256 "$1")
  [ "$got" = "$want" ] || die "checksum mismatch for $2; nothing was installed (expected $want, got $got)"
}

case "$(uname -s)" in Darwin) os=macos ;; Linux) os=linux ;; *) die "unsupported system $(uname -s); nothing was installed" ;; esac
arch=$(uname -m)
# A shell under Rosetta reports x86_64 on Apple silicon.
if [ "$os" = macos ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then arch=arm64; fi
case "$arch" in x86_64|amd64) arch=x86_64 ;; arm64|aarch64) arch=arm64 ;; *) die "unsupported CPU $arch; nothing was installed" ;; esac

say "Downloading UltraPlan for $os-$arch..."
fetch "$BASE/SHA256SUMS" "$TMP/SHA256SUMS"
ASSET=$(awk -v s="-$os-$arch.tar.gz" '{ f=$2; sub(/^\*/, "", f)
  if (f ~ /^ut-todo-[0-9]+\.[0-9]+\.[0-9]+-/ && substr(f, length(f)-length(s)+1) == s) { print f; exit } }' "$TMP/SHA256SUMS")
[ -n "$ASSET" ] || die "this release has no build for $os-$arch; nothing was installed"
VERSION=${ASSET#ut-todo-}; VERSION=${VERSION%"-$os-$arch.tar.gz"}
# Stay on this version even if a newer release appears between the two downloads.
case "$BASE" in */releases/latest/download) BASE="https://github.com/$REPO/releases/download/v$VERSION" ;; esac
fetch "$BASE/$ASSET" "$TMP/$ASSET"
expect "$TMP/$ASSET" "$ASSET" "$TMP/SHA256SUMS"
mkdir "$TMP/src" "$TMP/src/bin"
tar -xzf "$TMP/$ASSET" -C "$TMP/src/bin" ut-todo || die "cannot unpack $ASSET; nothing was installed"
chmod 755 "$TMP/src/bin/ut-todo"
got=$("$TMP/src/bin/ut-todo" --version 2>&1 </dev/null) || die "the downloaded binary does not run on this machine: $got; nothing was installed"
[ "$got" = "ut-todo $VERSION" ] || die "the downloaded binary reports '$got', not ut-todo $VERSION; nothing was installed"
REL="$APP/release-$VERSION"

# Refuse before changing anything: every wrapper carries a marker line (0.4.0 only the wrapper shape); a plain `ut-todo`
# binary is an older copy the README had you put there. Anything else is yours.
MARKER="# ultraplan-installer-shim"
SHIM="$BIN_DIR/ut-todo"
ours() {
  if [ ! -e "$SHIM" ] && [ ! -L "$SHIM" ]; then return 0; fi
  if [ -L "$SHIM" ] || [ ! -f "$SHIM" ]; then return 1; fi
  if grep -q "$MARKER" "$SHIM" 2>/dev/null || grep -Eq '/app/release-[^/"]+/bin/ut-todo' "$SHIM" 2>/dev/null; then return 0; fi
  [ -x "$SHIM" ] || return 1
  case "$("$SHIM" --version 2>/dev/null </dev/null || true)" in "ut-todo "[0-9]*.[0-9]*.[0-9]*) return 0 ;; esac
  return 1
}
ours || die "$SHIM is not a copy of ut-todo, so it was left alone and nothing was installed; move it away or set ULTRAPLAN_BIN_DIR"

mkdir -p "$APP" "$BIN_DIR" || die "cannot create $APP or $BIN_DIR"
chmod 700 "$HOME_DIR" 2>/dev/null || true
STAGE="$REL.tmp"
SHIM_NEW="$BIN_DIR/ut-todo.tmp.$$"
if [ -d "$REL" ]; then
  say "UltraPlan $VERSION is already installed; replacing its program."
  mkdir -p "$REL/bin"
  rm -rf "$REL.tmp"
  if ! mv "$TMP/src/bin/ut-todo" "$REL.tmp" || ! mv -f "$REL.tmp" "$REL/bin/ut-todo"; then die "cannot write $REL/bin/ut-todo"; fi
else
  say "Installing UltraPlan $VERSION..."
  rm -rf "$REL.tmp"; mv "$TMP/src" "$REL.tmp"
  mv "$STAGE" "$REL" || die "cannot write $REL"
fi

# `ut-todo` on PATH: a wrapper that runs this release and tells `ut-todo update` where the wrapper is.
cat > "$SHIM_NEW" <<WRAP
#!/bin/sh
$MARKER
export ULTRAPLAN_SHIM="$SHIM"
exec "$REL/bin/ut-todo" "\$@"
WRAP
chmod 755 "$SHIM_NEW"
mv -f "$SHIM_NEW" "$SHIM" || die "cannot write $SHIM"

# Only the release the wrapper points at is kept; older release folders are removed. `ut-todo update` sets
# ULTRAPLAN_KEEP_PREVIOUS to the version it replaces: that one release is kept as $REL.previous for rollback.
rm -rf "$REL.previous"
keep="$APP/release-${ULTRAPLAN_KEEP_PREVIOUS:-none}"
if [ -n "${ULTRAPLAN_KEEP_PREVIOUS:-}" ] && [ -d "$keep" ] && [ "$keep" != "$REL" ]; then mv "$keep" "$REL.previous"; fi
for d in "$APP"/release-*; do
  if [ -d "$d" ] && [ "$d" != "$REL" ] && [ "$d" != "$REL.previous" ]; then rm -rf "$d"; fi
done

# Versions before 1.1.0 could keep their own Node.js runtime here; nothing uses it now.
rm -rf "$APP/runtime"

# Finish with the tool's own health command; a failed check fails the install.
got=$("$SHIM" --help 2>&1 </dev/null) || die "the installed ut-todo does not run: $got"
say "UltraPlan $VERSION installed ($SHIM)."
say "$got"
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) say "Add $BIN_DIR to your PATH:  export PATH=\"$BIN_DIR:\$PATH\"" ;; esac
say "Next: ut-todo init 'Inspect:read code' 'Build:ship'"
}

main "$@"
