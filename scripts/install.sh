#!/bin/sh
# UltraPlan installer:  curl -fsSL https://github.com/michael-berardi/ultraplan/releases/latest/download/install.sh | sh
# Installs the native `ut-todo` binary the release has for this machine (ut-todo-<os>-<arch>, no Node.js needed). A
# release without one but with the npm pack bundle runs on Node: the Node 22.19+ already on this machine, or the
# official Node fetched into UltraPlan's own folder (nothing global). Everything is checked against SHA256SUMS before
# it is installed. Re-running upgrades in place. No sudo, no shell profile edits.
# Environment: ULTRAPLAN_HOME (default ~/.ultraplan), ULTRAPLAN_BIN_DIR (default ~/.local/bin),
# ULTRAPLAN_VERSION (default: latest, e.g. 0.3.0), ULTRAPLAN_RELEASE_BASE (override the download base URL, used by tests).
# ULTRAPLAN_KEEP_PREVIOUS is set by `ut-todo update`: the release it replaces is kept once for rollback.
set -eu
# The installer itself sends no usage data; keep any tool it invokes offline-first too.
export DO_NOT_TRACK=1

REPO="michael-berardi/ultraplan"
NODE_MIN_MAJOR=22; NODE_MIN_MINOR=19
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
listed() { awk -v n="$1" '{ f=$2; sub(/^\*/, "", f); if (f == n) found=1 } END { exit !found }' "$TMP/SHA256SUMS"; }

node_ok() { # node_ok <node-binary>
  v=$("$1" -p 'process.versions.node' 2>/dev/null) || return 1
  major=${v%%.*}; rest=${v#*.}; minor=${rest%%.*}
  [ "$major" -gt "$NODE_MIN_MAJOR" ] || { [ "$major" -eq "$NODE_MIN_MAJOR" ] && [ "$minor" -ge "$NODE_MIN_MINOR" ]; }
}

case "$(uname -s)" in Darwin) os=darwin ;; Linux) os=linux ;; *) die "unsupported system $(uname -s); nothing was installed" ;; esac
arch=$(uname -m)
# A shell under Rosetta reports x86_64 on Apple silicon.
if [ "$os" = darwin ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then arch=arm64; fi
case "$arch" in x86_64|amd64) arch=amd64 ;; arm64|aarch64) arch=arm64 ;; *) die "unsupported CPU $arch" ;; esac

say "Downloading UltraPlan for $os-$arch..."
fetch "$BASE/SHA256SUMS" "$TMP/SHA256SUMS"
mkdir "$TMP/src"
NATIVE="ut-todo-$os-$arch"
NODE_BIN=""
if listed "$NATIVE"; then
  fetch "$BASE/$NATIVE" "$TMP/$NATIVE"
  expect "$TMP/$NATIVE" "$NATIVE" "$TMP/SHA256SUMS"
  mkdir "$TMP/src/bin"
  mv "$TMP/$NATIVE" "$TMP/src/bin/ut-todo"
  chmod 755 "$TMP/src/bin/ut-todo"
  got=$("$TMP/src/bin/ut-todo" --version 2>&1 </dev/null) || die "the downloaded binary does not run on this machine: $got; nothing was installed"
  VERSION=${got#ut-todo }
  printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || die "the downloaded binary reports '$got', not a version; nothing was installed"
else
  listed ultraplan.tar.gz || die "this release has no build for $os-$arch; nothing was installed"
  fetch "$BASE/ultraplan.tar.gz" "$TMP/ultraplan.tar.gz"
  expect "$TMP/ultraplan.tar.gz" ultraplan.tar.gz "$TMP/SHA256SUMS"
  # 1.0.2 and 1.0.3 have a macOS binary in this archive instead of the npm pack bundle.
  tar -tzf "$TMP/ultraplan.tar.gz" 2>/dev/null | grep -qx 'package/package.json' ||
    die "this release has no build for $os-$arch; nothing was installed. For the last release with Node.js support set ULTRAPLAN_VERSION=1.0.1"
  tar -xzf "$TMP/ultraplan.tar.gz" -C "$TMP/src" --strip-components=1 || die "cannot unpack the download"
  [ -f "$TMP/src/bin/ut-todo" ] || die "the download is not an UltraPlan release"
  VERSION=$(sed -n 's/^[[:space:]]*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/src/package.json" | head -n 1)
  [ -n "$VERSION" ] || die "cannot read the release version"
fi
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

if ! listed "$NATIVE"; then
# Node: the one on PATH when it is new enough, else the official build, kept inside UltraPlan's own folder.
if command -v node >/dev/null 2>&1 && node_ok "$(command -v node)"; then
  NODE_BIN=$(command -v node)
else
  ls /lib/ld-musl-* >/dev/null 2>&1 && die "this system uses musl (Alpine): install Node 22.19+ with its package manager (apk add nodejs npm), then run this again"
  [ "$arch" = arm64 ] || arch=x64
  say "Node 22.19 or newer not found; fetching the official Node 22 LTS for $os-$arch..."
  nbase="https://nodejs.org/dist/latest-v22.x"
  fetch "$nbase/SHASUMS256.txt" "$TMP/NODESUMS"
  nname=$(awk -v s="-$os-$arch.tar.gz" 'index($2, s) { print $2 }' "$TMP/NODESUMS" | head -n 1)
  [ -n "$nname" ] || die "no official Node build for $os-$arch"
  fetch "$nbase/$nname" "$TMP/$nname"
  expect "$TMP/$nname" "$nname" "$TMP/NODESUMS"
  nver=${nname#node-}; nver=${nver%%-*}
  mkdir -p "$APP/runtime"
  NODE_DIR="$APP/runtime/node-$nver-$os-$arch"
  if [ ! -x "$NODE_DIR/bin/node" ]; then
    rm -rf "$NODE_DIR.tmp"; mkdir "$NODE_DIR.tmp"
    tar -xzf "$TMP/$nname" -C "$NODE_DIR.tmp" --strip-components=1 || die "cannot unpack Node"
    rm -rf "$NODE_DIR"; mv "$NODE_DIR.tmp" "$NODE_DIR"
  fi
  NODE_BIN="$NODE_DIR/bin/node"
  node_ok "$NODE_BIN" || die "the downloaded Node does not run on this machine"
fi

fi
# The wrapper line: the binary itself, or the Node verified above running the bundle.
run_copy() { if [ -n "$NODE_BIN" ]; then "$NODE_BIN" "$@"; else "$@"; fi; }

mkdir -p "$APP" "$BIN_DIR" || die "cannot create $APP or $BIN_DIR"
chmod 700 "$HOME_DIR" 2>/dev/null || true
STAGE="$REL.tmp"
SHIM_NEW="$BIN_DIR/ut-todo.tmp.$$"
if [ -d "$REL" ] && [ -z "$NODE_BIN" ]; then
  say "UltraPlan $VERSION is already installed; replacing its binary."
  mkdir -p "$REL/bin"
  rm -rf "$REL.tmp"
  if ! mv "$TMP/src/bin/ut-todo" "$REL.tmp" || ! mv -f "$REL.tmp" "$REL/bin/ut-todo"; then die "cannot write $REL/bin/ut-todo"; fi
elif [ ! -d "$REL" ]; then
  say "Installing UltraPlan $VERSION..."
  # Zero runtime dependencies: the binary and the npm pack bundle both run as unpacked.
  rm -rf "$REL.tmp"; mv "$TMP/src" "$REL.tmp"
  got=$(run_copy "$STAGE/bin/ut-todo" --help 2>&1 </dev/null) || die "the new copy does not start: $got"
  case "$got" in *ut-todo*) ;; *) die "the new copy does not run its help command; nothing was changed" ;; esac
  mv "$STAGE" "$REL"
else
  say "UltraPlan $VERSION is already unpacked; relinking."
fi

# `ut-todo` on PATH: a wrapper that runs this release.
if [ -n "$NODE_BIN" ]; then RUN="\"$NODE_BIN\" \"$REL/bin/ut-todo\""; else RUN="\"$REL/bin/ut-todo\""; fi
cat > "$SHIM_NEW" <<WRAP
#!/bin/sh
$MARKER
exec $RUN "\$@"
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

# Finish with the tool's own health command; a failed check fails the install.
got=$("$SHIM" --help 2>&1 </dev/null) || die "the installed ut-todo does not run: $got"
say "UltraPlan $VERSION installed ($SHIM)."
say "$got"
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) say "Add $BIN_DIR to your PATH:  export PATH=\"$BIN_DIR:\$PATH\"" ;; esac
say "Next: ut-todo init 'Inspect:read code' 'Build:ship'"
}

main "$@"
