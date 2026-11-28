#!/usr/bin/env bash
# Acceptance tests for commit-bgm.
#
# Everything runs in a throwaway HOME and throwaway git repos; the real
# ~/.zshrc and global git config are never touched. Player binaries are fakes
# that append their argv to $HOME/player.log, so no audio device is needed.

set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BGM=$ROOT/bin/commit-bgm
INSTALL=$ROOT/install.sh
TMP=$(mktemp -d "${TMPDIR:-/tmp}/commit-bgm-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

export HOME=$TMP/home
mkdir -p "$HOME"
unset COMMIT_BGM_MUTE COMMIT_BGM_VOLUME COMMIT_BGM_PLAYER COMMIT_BGM_SOUNDS_DIR ZDOTDIR
LOG=$HOME/player.log
rcfile=$HOME/.zshrc

pass=0
fail=0
ok() {
	pass=$((pass + 1))
	printf '  \033[32mok\033[0m   %s\n' "$1"
}
bad() {
	fail=$((fail + 1))
	printf '  \033[31mFAIL\033[0m %s\n' "$1"
}
check() {
	local desc=$1
	shift
	if "$@"; then ok "$desc"; else bad "$desc"; fi
}
contains() { grep -qF -- "$2" "$1" 2>/dev/null; }
missing() { ! grep -qF -- "$2" "$1" 2>/dev/null; }
empty() { [ ! -s "$1" ]; }
same_bytes() { cmp -s "$1" "$2"; }

wait_for() { # file pattern, up to 3s
	local i
	for ((i = 0; i < 60; i++)); do
		contains "$1" "$2" && return 0
		sleep 0.05
	done
	return 1
}

# --- fake player -------------------------------------------------------------

mkdir -p "$TMP/fakebin"
cat >"$TMP/fakebin/paplay" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$HOME/player.log"
if [ -n "${FAKE_PLAYER_SLEEP:-}" ]; then sleep "$FAKE_PLAYER_SLEEP"; fi
FAKE
chmod +x "$TMP/fakebin/paplay"
export PATH=$TMP/fakebin:$PATH

# A PATH with every command except audio players, to test the silent-skip path.
clean_path() {
	local farm=$TMP/cleanbin dir f name
	if [ ! -d "$farm" ]; then
		mkdir -p "$farm"
		local IFS=:
		for dir in $PATH; do
			[ -d "$dir" ] || continue
			for f in "$dir"/*; do
				[ -f "$f" ] && [ -x "$f" ] || continue
				name=${f##*/}
				case $name in paplay | pw-play | aplay | ffplay) continue ;; esac
				[ -e "$farm/$name" ] || ln -s "$f" "$farm/$name"
			done
		done
		unset IFS
	fi
	printf '%s' "$farm"
}

new_repo() {
	mkdir -p "$1"
	git -C "$1" init -q
	git -C "$1" config user.name "commit-bgm test"
	git -C "$1" config user.email "test@example.com"
}

zsh_git() { # repo, git args...
	local repo=$1
	shift
	(cd "$repo" && zsh -f -c 'source "$HOME/.zshrc"; git "$@"' zsh "$@")
}

section() { printf '\n== %s ==\n' "$1"; }

printf 'commit-bgm acceptance tests\nsandbox: %s\n' "$TMP"

# --- 1. install: managed block, idempotent, zsh function ---------------------

section "install (zshrc)"
printf 'export EDITOR=vim\nalias gs="git status"' >"$rcfile" # deliberately no trailing newline
cp "$rcfile" "$TMP/rc.orig"

"$INSTALL" >"$TMP/install1.out" 2>&1
check "install exits 0" test $? -eq 0
check "managed block present" contains "$rcfile" '# >>> commit-bgm >>>'
check "backup keeps original bytes" same_bytes "$TMP/rc.orig" "$rcfile.commit-bgm.bak"
check "zsh function git defined" test "$(zsh -f -c 'source "$HOME/.zshrc"; print -r -- ${+functions[git]}')" = 1
cp "$rcfile" "$TMP/rc.after1"

"$INSTALL" >"$TMP/install2.out" 2>&1
check "second install exits 0" test $? -eq 0
check "block is not duplicated" test "$(grep -cF '# >>> commit-bgm >>>' "$rcfile")" -eq 1
check "second install is byte-identical" same_bytes "$TMP/rc.after1" "$rcfile"

# --- 2. non-commit git commands pass through untouched -----------------------

section "passthrough"
repo=$TMP/repo1
new_repo "$repo"
: >"$LOG"
zsh_git "$repo" status >/dev/null 2>&1
check "git status exit code preserved (0)" test $? -eq 0
sleep 0.3
check "git status plays nothing" empty "$LOG"

# --- 3. successful commit -> fanfare ----------------------------------------

section "success"
zsh_git "$repo" commit --allow-empty -m ok >"$TMP/out" 2>"$TMP/err"
rc=$?
check "commit exits 0" test "$rc" -eq 0
check "fanfare played" wait_for "$LOG" 'fanfare.wav'
check "no sad trombone on success" missing "$LOG" 'sad-trombone.wav'
check "default volume is 30% (19661/65536)" contains "$LOG" '--volume=19661'
check "commit stderr empty" empty "$TMP/err"

# --- 4. failed commit -> sad trombone ---------------------------------------

section "failure"
cat >"$repo/.git/hooks/pre-commit" <<'HOOK'
#!/bin/sh
exit 1
HOOK
chmod +x "$repo/.git/hooks/pre-commit"
: >"$LOG"
zsh_git "$repo" commit --allow-empty -m boom >"$TMP/out" 2>"$TMP/err"
rc=$?
check "failed commit returns non-zero" test "$rc" -ne 0
check "sad trombone played" wait_for "$LOG" 'sad-trombone.wav'
check "no fanfare on failure" missing "$LOG" 'fanfare.wav'
rm -f "$repo/.git/hooks/pre-commit"

# --- 5. volume override ------------------------------------------------------

section "volume"
: >"$LOG"
export COMMIT_BGM_VOLUME=0.6
zsh_git "$repo" commit --allow-empty -m loud >/dev/null 2>&1
unset COMMIT_BGM_VOLUME
check "COMMIT_BGM_VOLUME=0.6 maps to 39322" wait_for "$LOG" '--volume=39322'
: >"$LOG"
export COMMIT_BGM_VOLUME=7
zsh_git "$repo" commit --allow-empty -m clamp >/dev/null 2>&1
unset COMMIT_BGM_VOLUME
check "out-of-range volume clamps to 100%" wait_for "$LOG" '--volume=65536'

# --- 6. mute ----------------------------------------------------------------

section "mute"
: >"$LOG"
export COMMIT_BGM_MUTE=1
zsh_git "$repo" commit --allow-empty -m quiet >/dev/null 2>&1
rc=$?
unset COMMIT_BGM_MUTE
sleep 0.4
check "muted commit still exits 0" test "$rc" -eq 0
check "COMMIT_BGM_MUTE=1 plays nothing" empty "$LOG"

# --- 7. playback is async ---------------------------------------------------

section "async"
: >"$LOG"
start=$(date +%s%N)
export FAKE_PLAYER_SLEEP=2
zsh_git "$repo" commit --allow-empty -m slowplayer >/dev/null 2>&1
unset FAKE_PLAYER_SLEEP
elapsed_ms=$((( $(date +%s%N) - start ) / 1000000))
check "2s player does not delay commit (${elapsed_ms}ms)" test "$elapsed_ms" -lt 1200
check "slow player still invoked" wait_for "$LOG" 'fanfare.wav'

# --- 8. no player: silent, commit still succeeds ----------------------------

section "no player"
noplayer=$(clean_path)
: >"$LOG"
real_path=$PATH
export PATH=$noplayer
zsh_git "$repo" commit --allow-empty -m silent >"$TMP/out" 2>"$TMP/err"
rc=$?
sleep 0.3
check "commit succeeds without any player" test "$rc" -eq 0
check "no sound attempted" empty "$LOG"
check "no stderr noise without a player" empty "$TMP/err"
"$BGM" --doctor >"$TMP/doctor" 2>&1
check "doctor reports the missing player" contains "$TMP/doctor" 'no player found'
check "doctor lists an install hint" contains "$TMP/doctor" 'pulseaudio-utils'
export PATH=$real_path

# --- 9. sound pack ----------------------------------------------------------

section "sound pack"
packA="$TMP/pack a" # both cues, path with a space
mkdir -p "$packA"
cp "$ROOT/sounds/fanfare.wav" "$packA/fanfare.wav"
cp "$ROOT/sounds/sad-trombone.wav" "$packA/sad-trombone.wav"
packB=$TMP/pack-b # success cue only
mkdir -p "$packB"
cp "$ROOT/sounds/fanfare.wav" "$packB/fanfare.wav"
packC=$TMP/pack-c # ogg filenames only
mkdir -p "$packC"
cp "$ROOT/sounds/fanfare.wav" "$packC/fanfare.ogg"
cp "$ROOT/sounds/sad-trombone.wav" "$packC/sad-trombone.ogg"

"$INSTALL" --sound-pack "$packB" >/dev/null 2>&1
check "pack persisted in the managed block" contains "$rcfile" "COMMIT_BGM_PACK='$packB'"
: >"$LOG"
zsh_git "$repo" commit --allow-empty -m pack-ok >/dev/null 2>&1
check "custom fanfare selected" wait_for "$LOG" "$packB/fanfare.wav"
check "built-in fanfare not used" missing "$LOG" "$ROOT/sounds/fanfare.wav"

cat >"$repo/.git/hooks/pre-commit" <<'HOOK'
#!/bin/sh
exit 1
HOOK
chmod +x "$repo/.git/hooks/pre-commit"
: >"$LOG"
: >"$TMP/err"
zsh_git "$repo" commit --allow-empty -m pack-fail >/dev/null 2>"$TMP/err"
rc=$?
check "failed commit with a pack still returns non-zero" test "$rc" -ne 0
check "missing cue falls back to built-in" wait_for "$LOG" "$ROOT/sounds/sad-trombone.wav"
check "fallback warning on stderr" wait_for "$TMP/err" 'using built-in sad-trombone.wav'
rm -f "$repo/.git/hooks/pre-commit"

"$INSTALL" --sound-pack "$packA" >/dev/null 2>&1
: >"$LOG"
zsh_git "$repo" commit --allow-empty -m pack-space >/dev/null 2>&1
check "pack path with a space survives .zshrc" wait_for "$LOG" "$packA/fanfare.wav"

"$INSTALL" --sound-pack "$packC" >/dev/null 2>&1
: >"$LOG"
zsh_git "$repo" commit --allow-empty -m pack-ogg >/dev/null 2>&1
check ".ogg cue wins over built-in" wait_for "$LOG" "$packC/fanfare.ogg"

: >"$LOG"
"$BGM" --sound-pack "$packA" play failure >/dev/null 2>&1
check "one-shot --sound-pack on the CLI" wait_for "$LOG" "$packA/sad-trombone.wav"

COMMIT_BGM_PACK=$packB "$BGM" --doctor >"$TMP/doctor-pack" 2>&1
check "doctor shows the pack file" contains "$TMP/doctor-pack" "$packB/fanfare.wav"
check "doctor flags the missing cue" contains "$TMP/doctor-pack" 'sad-trombone.{wav,mp3,ogg} missing'

# --- 10. uninstall restores .zshrc byte for byte ----------------------------

section "uninstall"
"$INSTALL" --uninstall >"$TMP/uninstall.out" 2>&1
check "uninstall exits 0" test $? -eq 0
check "zshrc restored byte for byte" same_bytes "$TMP/rc.orig" "$rcfile"
check "pack variable removed with the block" missing "$rcfile" 'COMMIT_BGM_PACK'
check "backup cleaned up" test ! -e "$rcfile.commit-bgm.bak"
"$INSTALL" --uninstall >/dev/null 2>&1
check "second uninstall is a no-op" same_bytes "$TMP/rc.orig" "$rcfile"

# trailing-newline and empty rc variants
for variant in trailing empty; do
	case $variant in
	trailing) printf '\n\n# tail\n\n' >"$TMP/rc.$variant" ;;
	empty) : >"$TMP/rc.$variant" ;;
	esac
	cp "$TMP/rc.$variant" "$TMP/rc.$variant.orig"
	COMMIT_BGM_ZSHRC=$TMP/rc.$variant "$INSTALL" >/dev/null 2>&1
	COMMIT_BGM_ZSHRC=$TMP/rc.$variant "$INSTALL" >/dev/null 2>&1
	COMMIT_BGM_ZSHRC=$TMP/rc.$variant "$INSTALL" --uninstall >/dev/null 2>&1
	check "$variant rc restored byte for byte" same_bytes "$TMP/rc.$variant.orig" "$TMP/rc.$variant"
done

# --- 11. hook mode chains an existing hook ----------------------------------

section "hook chain"
repo3=$TMP/repo3
new_repo "$repo3"
hook=$repo3/.git/hooks/post-commit
cat >"$hook" <<'HOOK'
#!/bin/sh
printf 'existing hook ran\n' >>"$HOME/hook.log"
HOOK
chmod +x "$hook"
cp "$hook" "$TMP/hook.orig"

(cd "$repo3" && "$INSTALL" --hook >"$TMP/hook-install.out" 2>&1)
check "hook install exits 0" test $? -eq 0
check "our hook is in place" contains "$hook" '# commit-bgm hook (managed)'
check "existing hook preserved as post-commit.pre-commit-bgm" same_bytes "$TMP/hook.orig" "$repo3/.git/hooks/post-commit.pre-commit-bgm"
check "existing hook still executable" test -x "$repo3/.git/hooks/post-commit.pre-commit-bgm"
(cd "$repo3" && "$INSTALL" --hook >/dev/null 2>&1)
check "re-running --hook is idempotent" same_bytes "$TMP/hook.orig" "$repo3/.git/hooks/post-commit.pre-commit-bgm"

: >"$LOG"
: >"$HOME/hook.log"
git -C "$repo3" commit --allow-empty -m chained >/dev/null 2>"$TMP/err"
check "commit with hook exits 0" test $? -eq 0
check "existing hook ran (chained)" wait_for "$HOME/hook.log" 'existing hook ran'
check "hook plays fanfare on success" wait_for "$LOG" 'fanfare.wav'

(cd "$repo3" && "$INSTALL" --hook --uninstall >"$TMP/hook-uninstall.out" 2>&1)
check "hook uninstall exits 0" test $? -eq 0
check "original hook restored byte for byte" same_bytes "$TMP/hook.orig" "$hook"
check "original hook executable again" test -x "$hook"
check "chained copy removed" test ! -e "$repo3/.git/hooks/post-commit.pre-commit-bgm"

: >"$LOG"
: >"$HOME/hook.log"
git -C "$repo3" commit --allow-empty -m after >/dev/null 2>&1
check "restored hook runs" wait_for "$HOME/hook.log" 'existing hook ran'
sleep 0.4
check "no fanfare after hook uninstall" empty "$LOG"

# --- summary ----------------------------------------------------------------

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
