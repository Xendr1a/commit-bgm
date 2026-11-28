#!/bin/sh
# install.sh — wire commit-bgm into your shell (default) or a repo's post-commit hook.
#
#   ./install.sh                 add a managed block to ~/.zshrc
#   ./install.sh --uninstall     remove it, restoring the original bytes
#   ./install.sh --hook          install .git/hooks/post-commit in the current repo
#   ./install.sh --hook --uninstall
#   ./install.sh --sound-pack D  use fanfare.* / sad-trombone.* from directory D
#   ./install.sh --doctor        report the player, volume and sound files
#
# Environment:
#   COMMIT_BGM_ZSHRC=/path/.zshrc   target another rc file (default: ${ZDOTDIR:-$HOME}/.zshrc)
#
# Nothing else on disk is touched: a backup of the rc file lands next to it as
# .zshrc.commit-bgm.bak, and an existing post-commit hook is renamed (never
# overwritten) to post-commit.pre-commit-bgm and chained from ours.

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BGM=$ROOT/bin/commit-bgm
ZSHRC=${COMMIT_BGM_ZSHRC:-${ZDOTDIR:-$HOME}/.zshrc}
BACKUP=$ZSHRC.commit-bgm.bak
MARK_START='# >>> commit-bgm >>>'
MARK_END='# <<< commit-bgm <<<'
HOOK_MARK='# commit-bgm hook (managed)'
PREV_NAME='post-commit.pre-commit-bgm'
PACK=

die() {
	printf 'install.sh: %s\n' "$*" >&2
	exit 1
}

say() {
	printf '%s\n' "$*"
}

# Escapes text for a sed s|...|...| replacement.
sed_escape() {
	printf '%s' "$1" | sed 's/[\\&|]/\\&/g'
}

# Single-quoted shell literal, quotes escaped.
shq() {
	printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

block() {
	if [ -n "$PACK" ]; then
		_pack_line="export COMMIT_BGM_PACK=$(shq "$PACK")"
	else
		_pack_line='@@PACK_DROP@@'
	fi
	sed -e "s|@@HOME@@|$(sed_escape "$ROOT")|g" \
		-e "s|@@PACK_LINE@@|$(sed_escape "$_pack_line")|g" <<'BLOCK' | sed '/^@@PACK_DROP@@$/d'
# >>> commit-bgm >>>
# Managed by commit-bgm. Remove with: @@HOME@@/install.sh --uninstall
COMMIT_BGM_HOME=@@HOME@@
@@PACK_LINE@@
git() {
  emulate -L zsh
  local -i i=1 n=$#
  local arg sub= look
  while (( i <= n )); do
    arg=${@[i]}
    case $arg in
      -C|-c|--git-dir|--work-tree|--namespace|--super-prefix|--config-env|--exec-path)
        (( i += 2 )); continue ;;
      --) (( i += 1 )); break ;;
      -*) (( i += 1 )); continue ;;
      *) sub=$arg; break ;;
    esac
  done
  if [[ $sub != commit ]]; then
    command git "$@"
    return
  fi
  command git "$@"
  local -i rc=$?
  for look in ${@[i+1,-1]}; do
    case $look in
      --dry-run|-n|--help|-h) return rc ;;
    esac
  done
  if (( rc == 0 )); then
    [[ -x $COMMIT_BGM_HOME/bin/commit-bgm ]] && "$COMMIT_BGM_HOME/bin/commit-bgm" play success >/dev/null &!
  else
    [[ -x $COMMIT_BGM_HOME/bin/commit-bgm ]] && "$COMMIT_BGM_HOME/bin/commit-bgm" play failure >/dev/null &!
  fi
  return rc
}
# <<< commit-bgm <<<
BLOCK
}

has_block() {
	[ -f "$1" ] && grep -qF "$MARK_START" "$1"
}

# Drops the managed block, plus the single blank separator line install added.
strip_block() {
	awk -v s="$MARK_START" -v e="$MARK_END" '
		$0 == s { skip = 1 }
		skip { if ($0 == e) skip = 0; next }
		{ n++; lines[n] = $0 }
		END {
			if (n > 0 && lines[n] == "") n--
			for (i = 1; i <= n; i++) print lines[i]
		}
	' "$1"
}

# Appends a newline only when the file does not already end with one.
ensure_newline() {
	if [ -s "$1" ] && [ "$(tail -c 1 "$1" | wc -l)" -eq 0 ]; then
		printf '\n' >>"$1"
	fi
}

install_zshrc() {
	mkdir -p -- "$(dirname -- "$ZSHRC")"
	[ -e "$ZSHRC" ] || : >"$ZSHRC"

	# Keep the pristine pre-install bytes; never overwrite an existing backup.
	if ! has_block "$ZSHRC" && [ ! -e "$BACKUP" ]; then
		cp -p -- "$ZSHRC" "$BACKUP"
	fi

	if has_block "$ZSHRC"; then
		tmp=$(mktemp)
		strip_block "$ZSHRC" >"$tmp"
		cat "$tmp" >"$ZSHRC"
		rm -f "$tmp"
	fi

	ensure_newline "$ZSHRC"
	if [ -s "$ZSHRC" ]; then
		printf '\n' >>"$ZSHRC"
	fi
	block >>"$ZSHRC"

	say "installed zsh wrapper in $ZSHRC"
	say "  backup: $BACKUP"
	if [ -n "$PACK" ]; then
		say "  pack:   $PACK"
	fi
	say "  next:   exec zsh    (or open a new terminal)"
}

uninstall_zshrc() {
	if ! has_block "$ZSHRC"; then
		say "no commit-bgm block in $ZSHRC; nothing to do"
		return 0
	fi
	tmp=$(mktemp)
	strip_block "$ZSHRC" >"$tmp"

	if [ -e "$BACKUP" ]; then
		# Compare without trailing newlines: the only byte strip_block may lose
		# is a trailing newline that install added, so this stays byte-exact.
		if [ "$(cat "$tmp")" = "$(cat "$BACKUP")" ]; then
			cat "$BACKUP" >"$ZSHRC"
			rm -f "$BACKUP"
			rm -f "$tmp"
			say "removed commit-bgm block; $ZSHRC restored from backup"
			return 0
		fi
		cat "$tmp" >"$ZSHRC"
		rm -f "$tmp"
		say "removed commit-bgm block from $ZSHRC"
		say "  note: file changed since install; keeping backup at $BACKUP"
		return 0
	fi

	cat "$tmp" >"$ZSHRC"
	rm -f "$tmp"
	say "removed commit-bgm block from $ZSHRC"
}

hook_dir() {
	if dir=$(git rev-parse --path-format=absolute --git-path hooks 2>/dev/null); then
		printf '%s' "$dir"
		return 0
	fi
	dir=$(git rev-parse --git-dir 2>/dev/null) || return 1
	case $dir in
	/*) printf '%s/hooks' "$dir" ;;
	*) printf '%s/hooks' "$(CDPATH= cd -- "$dir" && pwd)" ;;
	esac
}

install_hook() {
	dir=$(hook_dir) || die "--hook must run inside a git repository"
	hook=$dir/post-commit
	prev=$dir/$PREV_NAME
	mkdir -p -- "$dir"

	if [ -e "$hook" ] && ! grep -qF "$HOOK_MARK" "$hook" 2>/dev/null; then
		[ -e "$prev" ] && die "both $hook and $prev exist; refusing to overwrite either"
		mv -- "$hook" "$prev"
		say "kept your existing hook as $prev (chained from the new one)"
	fi

	if [ -n "$PACK" ]; then
		_play="COMMIT_BGM_PACK=$(shq "$PACK") \"$BGM\" play success"
	else
		_play="\"$BGM\" play success"
	fi
	cat >"$hook" <<EOF
#!/bin/sh
$HOOK_MARK. Uninstall: $ROOT/install.sh --hook --uninstall
rc=0
if [ -x "\$(dirname -- "\$0")/$PREV_NAME" ]; then
	"\$(dirname -- "\$0")/$PREV_NAME" "\$@" || rc=\$?
fi
if [ -x "$BGM" ]; then
	$_play >/dev/null
fi
exit \$rc
EOF
	chmod +x -- "$hook"
	say "installed hook $hook"
	if [ -n "$PACK" ]; then
		say "  pack:   $PACK"
	fi
	say "  success sound only (post-commit cannot see failures); use the zsh wrapper for both"
}

uninstall_hook() {
	dir=$(hook_dir) || die "--hook must run inside a git repository"
	hook=$dir/post-commit
	prev=$dir/$PREV_NAME

	if [ -e "$hook" ] && grep -qF "$HOOK_MARK" "$hook" 2>/dev/null; then
		rm -f -- "$hook"
		if [ -e "$prev" ]; then
			mv -- "$prev" "$hook"
			say "removed commit-bgm hook; restored your previous $hook"
		else
			say "removed commit-bgm hook from $hook"
		fi
		return 0
	fi
	if [ ! -e "$hook" ] && [ -e "$prev" ]; then
		mv -- "$prev" "$hook"
		say "restored your previous $hook"
		return 0
	fi
	say "no commit-bgm hook in $dir; nothing to do"
}

usage() {
	cat <<'EOF'
install.sh — wire commit-bgm into your shell (default) or a repo's post-commit hook.

  ./install.sh                 add a managed block to ~/.zshrc
  ./install.sh --uninstall     remove it, restoring the original bytes
  ./install.sh --hook          install .git/hooks/post-commit in the current repo
  ./install.sh --hook --uninstall
  ./install.sh --sound-pack D  use fanfare.* / sad-trombone.* from directory D
  ./install.sh --doctor        report the player, volume and sound files

Environment:
  COMMIT_BGM_ZSHRC=/path/.zshrc   target another rc file (default: ${ZDOTDIR:-$HOME}/.zshrc)
EOF
}

mode=zshrc
action=install
while [ $# -gt 0 ]; do
	case $1 in
	--hook) mode=hook ;;
	--uninstall) action=uninstall ;;
	--doctor)
		exec sh "$BGM" --doctor
		;;
	--help | -h)
		usage
		exit 0
		;;
	--zshrc)
		[ $# -ge 2 ] || die "--zshrc needs a path"
		ZSHRC=$2
		BACKUP=$ZSHRC.commit-bgm.bak
		shift
		;;
	--sound-pack)
		[ $# -ge 2 ] || die "--sound-pack needs a directory"
		[ -d "$2" ] || die "sound pack directory not found: $2"
		PACK=$(CDPATH= cd -- "$2" && pwd)
		shift
		;;
	*) die "unknown argument: $1 (see --help)" ;;
	esac
	shift
done

[ -x "$BGM" ] || die "missing $BGM; is this a full clone of commit-bgm?"

if [ "$mode" = hook ]; then
	if [ "$action" = uninstall ]; then uninstall_hook; else install_hook; fi
else
	if [ "$action" = uninstall ]; then uninstall_zshrc; else install_zshrc; fi
fi
