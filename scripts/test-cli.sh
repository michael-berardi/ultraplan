#!/bin/sh
# Black-box tests of a built ut-todo: store, errors, locking, sessions, update and installer. No network.
# Usage: scripts/test-cli.sh [binary]   (default: clack/.clack-out/ut-todo)
set -eu
cd "$(dirname "$0")/.."
REPO_DIR=$PWD
BIN=${1:-clack/.clack-out/ut-todo}
[ -x "$BIN" ] || { echo "test-cli: build first (cd clack && clack build --release --strict .)" >&2; exit 1; }
BIN=$(cd "$(dirname "$BIN")" && pwd -P)/$(basename "$BIN")
VERSION=$(sed -n 's/^version = "\([0-9.]*\)".*/\1/p' clack/clack.toml)
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/ut-todo-test.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
trap 'rm -rf "$ROOT"' EXIT
export HOME="$ROOT/home" ULTRAPLAN_CACHE_DIR="$ROOT/cache" TMPDIR="$ROOT/tmp"
unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR UT_TODO_SESSION CLAUDECODE CI ULTRAPLAN_SHIM ULTRAPLAN_BIN_DIR ULTRAPLAN_HOME || true
mkdir -p "$HOME" "$TMPDIR" "$ROOT/p"
fail() { echo "FAIL: $*" >&2; exit 1; }
has() { case "$1" in *"$2"*) ;; *) fail "expected '$2' in: $1" ;; esac; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
cd "$ROOT/p"

[ "$("$BIN" --version)" = "ut-todo $VERSION" ] || fail "--version"
[ "$("$BIN" version)" = "ut-todo $VERSION" ] || fail "version"
has "$("$BIN" --help)" "ut-todo update"
[ ! -e .steak-pi ] || fail "--version or --help wrote a store"

out=$("$BIN" init 'Inspect:read code,map callers' 'Build:ship'); has "$out" "[>] read code"
out=$("$BIN" block ship --reason waiting); has "$out" "[!] ship — waiting"
set -- .steak-pi/todo/*; STORE=$1
[ "$(mode "$STORE")" = 700 ] && [ "$(mode "$STORE/todo.json")" = 600 ] && [ "$(mode "$STORE/TODO.md")" = 600 ] || fail "permissions"
has "$(cat "$STORE/TODO.md")" "# TODO"
has "$(cat "$STORE/todo.json")" '"status":"blocked"'
has "$("$BIN" unblock ship)" "[ ] ship"
has "$("$BIN" done read 'map callers')" "[>] ship"
has "$("$BIN" append Build review)" "[ ] review"
has "$("$BIN" json '{"op":"drop","items":["review"]}')" "Overall: 2/3 done."
has "$("$BIN" init 'Inspect:read code,map callers' 'Build:ship')" "Overall: 2/3 done."

rc=0; out=$("$BIN" done nope 2>&1) || rc=$?; [ $rc = 2 ] || fail "unknown task exit $rc"
has "$out" "ut-todo: unknown task: nope — known tasks: read code, map callers, ship"
for bad in "json {bad}" "frobnicate x" "append Build" "start" "--session"; do
  rc=0; $BIN $bad >/dev/null 2>&1 || rc=$?; [ $rc = 2 ] || fail "'$bad' exit $rc"
done

: > "$STORE/.lock"; touch -t 202001010000 "$STORE/.lock"
has "$("$BIN" done ship)" "Overall: 3/3 done."
[ ! -e "$STORE/.lock" ] || fail "lock left behind"
: > "$STORE/.clack-1-old.tmp"; touch -t 202001010000 "$STORE/.clack-1-old.tmp"
"$BIN" view >/dev/null; [ ! -e "$STORE/.clack-1-old.tmp" ] || fail "crash leftover not swept"

has "$("$BIN" --session other view)" "Todo list is empty"
has "$(UT_TODO_SESSION=third "$BIN" view)" "Todo list is empty"
mkdir "$ROOT/q"; "$BIN" --cwd "$ROOT/q" init 'A:b' >/dev/null; [ -d "$ROOT/q/.steak-pi" ] || fail "--cwd"
rc=0; CLAUDE_CODE_SESSION_ID=bad "$BIN" view >/dev/null 2>&1 || rc=$?; [ $rc = 3 ] || fail "bad session id exit $rc"
rc=0; CLAUDE_CODE_SESSION_ID=123e4567-e89b-12d3-a456-426614174000 "$BIN" view >/dev/null 2>&1 || rc=$?
[ $rc = 3 ] || fail "missing transcript exit $rc"
[ ! -e "$ULTRAPLAN_CACHE_DIR" ] || fail "a plan command without a terminal wrote update state"

# Update: a fixture release served from files.
command -v curl >/dev/null 2>&1 || { echo "test-cli: curl not found; update and installer tests skipped"; exit 0; }
NEXT=99.0.0
case "$(uname -s)" in Darwin) os=macos ;; *) os=linux ;; esac
case "$(uname -m)" in arm64|aarch64) arch=arm64 ;; *) arch=x86_64 ;; esac
sum() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
release() { # release <dir> <version> <program>
  mkdir -p "$1/stage"; cp "$3" "$1/stage/ut-todo"
  tar -czf "$1/ut-todo-$2-$os-$arch.tar.gz" -C "$1/stage" ut-todo
  cp "$REPO_DIR/scripts/install.sh" "$1/install.sh"
  (cd "$1" && sum ./*.tar.gz install.sh | sed 's# \./# #' > SHA256SUMS)
}
release "$ROOT/cur" "$VERSION" "$BIN"
printf '#!/bin/sh\necho "ut-todo %s"\n' "$NEXT" > "$ROOT/next-bin"; chmod 755 "$ROOT/next-bin"
release "$ROOT/next" "$NEXT" "$ROOT/next-bin"
printf '{"tag_name":"v%s","body":"notes line"}' "$NEXT" > "$ROOT/latest.json"
export UT_TODO_UPDATE_API="file://$ROOT/latest.json"

rc=0; out=$("$BIN" update --check) || rc=$?; [ $rc = 10 ] || fail "--check exit $rc"; has "$out" "$NEXT"; has "$out" "notes line"
[ "$(mode "$ULTRAPLAN_CACHE_DIR/update.json")" = 600 ] || fail "state permissions"
rc=0; out=$(UT_TODO_UPDATE_API="file://$ROOT/none" "$BIN" update --check 2>&1) || rc=$?; [ $rc = 1 ] || fail "failed check exit $rc"
has "$(cat "$ULTRAPLAN_CACHE_DIR/update.json")" '"error":"curl'
printf '{"tag_name":"v%s","prerelease":true}' "$NEXT" > "$ROOT/pre.json"
has "$(UT_TODO_UPDATE_API="file://$ROOT/pre.json" "$BIN" update --check)" "up to date"
has "$("$BIN" update --auto status)" "off"
has "$("$BIN" update --auto-check off)" "off"; has "$("$BIN" update --auto-check on)" "on"
rc=0; "$BIN" update --auto maybe >/dev/null 2>&1 || rc=$?; [ $rc = 2 ] || fail "bad --auto exit $rc"
has "$("$BIN" update --skip)" "$NEXT skipped"
rc=0; out=$("$BIN" update 2>&1) || rc=$?; [ $rc = 1 ] || fail "manual copy installed"; has "$out" "not installed by install.sh"

# Installer: install, refuse a changed archive and a foreign file, then update and roll back.
install_from() { ULTRAPLAN_RELEASE_BASE="file://$1" sh "$REPO_DIR/scripts/install.sh" >"$ROOT/log" 2>&1; }
SHIM="$HOME/.local/bin/ut-todo"
install_from "$ROOT/cur" || { cat "$ROOT/log" >&2; fail "install"; }
[ "$("$SHIM" --version)" = "ut-todo $VERSION" ] || fail "installed version"
cp -R "$ROOT/next" "$ROOT/bad"; printf x >> "$ROOT/bad/ut-todo-$NEXT-$os-$arch.tar.gz"
if install_from "$ROOT/bad"; then fail "changed archive accepted"; fi
[ "$("$SHIM" --version)" = "ut-todo $VERSION" ] || fail "changed archive replaced the program"
mkdir "$ROOT/foreign"; echo mine > "$ROOT/foreign/ut-todo"
if (export ULTRAPLAN_BIN_DIR="$ROOT/foreign"; install_from "$ROOT/cur"); then fail "foreign file overwritten"; fi

cp -R "$ROOT/next" "$ROOT/tampered"; echo '# changed' >> "$ROOT/tampered/install.sh"
rc=0; out=$(ULTRAPLAN_RELEASE_BASE="file://$ROOT/tampered" "$SHIM" update 2>&1) || rc=$?
[ $rc = 1 ] || fail "tampered installer exit $rc"; has "$out" "checksum mismatch for install.sh"
out=$(ULTRAPLAN_RELEASE_BASE="file://$ROOT/next" "$SHIM" update 2>&1) || fail "update: $out"
[ "$("$SHIM" --version)" = "ut-todo $NEXT" ] || fail "update did not switch"
[ -x "$HOME/.ultraplan/app/release-$NEXT.previous/bin/ut-todo" ] || fail "no rollback copy"
# Roll back from the kept copy (the fixture's new release is a script and knows no update command).
"$HOME/.ultraplan/app/release-$NEXT.previous/bin/ut-todo" --version >/dev/null
# A real program rolls back: install it as "new" over an older fixture.
rm -rf "$HOME/.ultraplan" "$SHIM"
printf '#!/bin/sh\necho "ut-todo 0.9.0"\n' > "$ROOT/old-bin"; chmod 755 "$ROOT/old-bin"
release "$ROOT/old" 0.9.0 "$ROOT/old-bin"
install_from "$ROOT/old" || { cat "$ROOT/log" >&2; fail "old fixture install"; }
(export ULTRAPLAN_KEEP_PREVIOUS=0.9.0; install_from "$ROOT/cur") || fail "upgrade install"
has "$("$SHIM" update --rollback)" "restored ut-todo 0.9.0"
[ "$("$SHIM" --version)" = "ut-todo 0.9.0" ] || fail "rollback"
# The rollback copy retires once the new release has run a plan command.
(export ULTRAPLAN_KEEP_PREVIOUS=0.9.0; install_from "$ROOT/cur") || fail "upgrade install"
"$SHIM" view >/dev/null
[ ! -e "$HOME/.ultraplan/app/release-$VERSION.previous" ] || fail "rollback copy kept after a successful run"

# Neutrality: shipped files name no model or provider choice.
if grep -rniE 'claude-(opus|sonnet|haiku|fable)-[0-9]|gpt-[0-9]|openrouter|deepseek|qwen|/Users/[a-z]' \
  "$REPO_DIR/clack/src" "$REPO_DIR/scripts/install.sh" "$REPO_DIR/integrations" "$REPO_DIR/README.md" "$REPO_DIR/docs"; then
  fail "shipped files name a model, provider or home path"
fi
echo "test-cli: all passed ($VERSION)"
