# commit-bgm 🎺

`git commit` 成功放一段 8-bit 小号庆祝音，失败放一段泄气长号。

## 装法

```sh
git clone https://github.com/Xendr1a/commit-bgm && ./commit-bgm/install.sh && exec zsh
```

装完随便提交一次试试：

```sh
git commit --allow-empty -m "listen"
```

## 用法

音效最长 1.8 秒，默认音量 30%，异步播放——不会拖慢 commit，更不会让它失败。播放器依次探测 `paplay → pw-play → aplay → ffplay`；一个都没有时 commit 照常成功，只是没声音。

```sh
export COMMIT_BGM_VOLUME=0.6            # 0.0–1.0，默认 0.3
export COMMIT_BGM_MUTE=1               # 一直静音（写进 .zshrc）
COMMIT_BGM_MUTE=1 git commit -m "开会中"  # 只这一次不出声
./install.sh --doctor                  # 出问题时：报告找到的播放器、当前音量、实际生效的音效文件、缺什么
```

两种接入：zsh 函数（默认，包装 `command git`，成功失败都响）和 `--hook`（当前仓库的 `post-commit`，仅成功侧——git 没有失败 hook）。`--hook` 会把已有 hook 改名链式调用，不覆盖、不丢内容；要失败也响就用 zsh 函数。

音效是 `tools/gen-sounds.py` 用 Python 标准库 `wave` 现场合成的（确定性输出，可随时 `python3 tools/gen-sounds.py` 重新生成），无第三方素材、无下载。想换成自己的：按 `fanfare` / `sad-trombone` 固定名字丢进一个目录（扩展名 `.wav` / `.mp3` / `.ogg`），`./install.sh --sound-pack ~/my-sounds` 挂上；缺的那一侧回落内置音并在 stderr 提示，不影响提交；放什么进来授权自负。

## 卸载

```sh
./install.sh --uninstall          # 逐字节还原 ~/.zshrc（无改动时）
./install.sh --hook --uninstall   # 还原被改名的旧 hook
```

## 行为边界

- 其它 git 子命令原样透传，不改退出码；`--dry-run`、`--help` 不放音效。
- `COMMIT_BGM_MUTE` 由播放器自身读取，zsh 包装和 hook 两种方式都认，只要变量在运行 `git` 的环境里即可。
- 只有 `aplay` 可用时用 `python3` 临时缩放一份 wav 模拟音量；连 `python3` 都没有就按系统音量播。
- 动的文件：zsh 模式只写 `.zshrc` 一个受管区块（首次安装前备份到 `~/.zshrc.commit-bgm.bak`，重复安装幂等）；hook 模式只写 `<repo>/.git/hooks/post-commit`。没有全局 git 配置，没有 PATH 修改，没有常驻进程。
- 音效以 CC0 1.0 贡献到公共领域，见 `sounds/CREDITS.md`。
- 验收：`./tests/run.sh`，在临时 `HOME` + 临时 git 仓库里跑完整验收，不碰你真实的 `~/.zshrc`。

## License

代码 MIT（[LICENSE](LICENSE)），音效 CC0 1.0（[sounds/CREDITS.md](sounds/CREDITS.md)）。

> English: [README.md](README.md)
