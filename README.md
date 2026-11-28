# commit-bgm

> 中文说明：[README.zh-CN.md](README.zh-CN.md)

Plays a victory fanfare when `git commit` succeeds and a sad trombone when it fails.

8-bit clips, 1.8 seconds at most, 30% volume by default (`COMMIT_BGM_VOLUME`), played asynchronously — commits are never slowed down and never fail because of sound.

## Install

```sh
git clone https://github.com/Xendr1a/commit-bgm && ./commit-bgm/install.sh && exec zsh
```

Try it:

```sh
git commit --allow-empty -m "listen"
```

## Usage

```sh
COMMIT_BGM_MUTE=1 git commit -m "in a meeting"   # silent this once
export COMMIT_BGM_MUTE=1                         # silent from now on
export COMMIT_BGM_VOLUME=0.6                     # 0.0 to 1.0, default 0.3
./install.sh --doctor                            # report player, volume, sound files
./install.sh --sound-pack /path/to/dir           # swap in fanfare.* / sad-trombone.*
```

To cover a single repository instead of the shell:

```sh
cd your-repo && /path/to/commit-bgm/install.sh --hook
```

## How it works

The default mode writes a managed block into `.zshrc` that wraps `command git` and reads the exit code of the `commit` subcommand to pick a clip. `--hook` mode installs a `post-commit` hook in the target repo, which only fires on success.

Players are probed in order: `paplay`, `pw-play`, `aplay`, `ffplay`. Other git subcommands pass through untouched and keep their exit codes; `--dry-run` and `--help` stay silent.

## Uninstall

```sh
./commit-bgm/install.sh --uninstall
cd your-repo && /path/to/commit-bgm/install.sh --hook --uninstall
```

## Known limits

- Hook mode can only play the success clip: git has no failure hook.
- With no player available the commit still succeeds, just without sound.
- When only `aplay` exists, volume is simulated by rescaling a temporary wav with `python3`; without `python3` it plays at system volume.
