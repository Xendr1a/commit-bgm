# commit-bgm 🎺

`git commit` 成功放 victory fanfare，失败放 sad trombone。

> 给 seriousness 一点不 seriousness。

8-bit 短音效，最长 1.8 秒，默认音量 30%，异步播放——不会拖慢 commit，更不会让 commit 失败。

## 安装（一行）

```sh
git clone https://github.com/Xendr1a/commit-bgm && ./commit-bgm/install.sh && exec zsh
```

装完随便提交一次试试：

```sh
git commit --allow-empty -m "listen"
```

## 静音 / 调音量

```sh
COMMIT_BGM_MUTE=1 git commit -m "开会中"     # 这一次不出声
export COMMIT_BGM_MUTE=1                     # 一直静音（写进 .zshrc）
export COMMIT_BGM_VOLUME=0.6                 # 0.0 ~ 1.0，默认 0.3
git commit -m "默认音量仍然是 30%"
```

`COMMIT_BGM_MUTE=1` 由播放器自身读取，所以 zsh 包装和 hook 两种方式都认——只要变量在运行 `git` 的那个环境里即可。

## 出问题时

```sh
./install.sh --doctor
```

它会告诉你：找到了哪个播放器（`paplay` → `pw-play` → `aplay` → `ffplay` 依次探测）、当前音量、实际生效的音效文件（含 `--sound-pack` 目录里缺哪个）、缺什么。一个播放器都没有时 commit 照常成功，只是没声音。

只有 `aplay` 可用时，会用 `python3` 临时缩放一份 wav 来模拟音量；连 `python3` 都没有就按系统音量播放。

## 两种接入方式

| 方式 | 触发点 | 覆盖 |
| --- | --- | --- |
| zsh 函数（默认） | 包装 `command git`，看 `commit` 子命令退出码 | 成功 + 失败 |
| git hook（`--hook`） | 仓库内 `post-commit` | 仅成功（git 没有失败 hook） |

`--hook` 在**当前仓库**安装，成功侧才有效；要失败也响，请用 zsh 函数：

```sh
cd your-repo && /path/to/commit-bgm/install.sh --hook
cd your-repo && /path/to/commit-bgm/install.sh --hook --uninstall
```

其它 git 子命令原样透传，不改退出码；`--dry-run`、`--help` 不会放音效。

## 动了哪些文件

- zsh 模式：在 `~/.zshrc` 末尾写一段受管区块（`# >>> commit-bgm >>>` 到 `# <<< commit-bgm <<<`），首次安装前把原文件备份为 `~/.zshrc.commit-bgm.bak`。重复安装是幂等的，不会叠加区块；用了 `--sound-pack` 时区块里多一行 `export COMMIT_BGM_PACK=...`，卸载时一并消失。
- hook 模式：写 `<repo>/.git/hooks/post-commit`。已有 hook 会**改名为** `post-commit.pre-commit-bgm` 并由新 hook 链式调用，不覆盖、不丢内容。
- 卸载：

  ```sh
  ./install.sh --uninstall                 # 逐字节还原 ~/.zshrc（无改动时）
  ./install.sh --hook --uninstall          # 还原被改名的旧 hook
  ```

- 其它什么都不碰：没有全局 git 配置、没有 PATH 修改、没有后台常驻进程。

## 音效从哪来

`tools/gen-sounds.py` 用 Python 标准库 `wave` 现场合成，仓库内的 `sounds/*.wav` 就是它的产物，可直接播放：

```sh
python3 tools/gen-sounds.py     # 重新生成（确定性输出）
```

- `sounds/fanfare.wav`：C5–E5–G5–C6 脉冲波上行琶音，1.16 s
- `sounds/sad-trombone.wav`：Bb3–Ab3–F3–D3 锯齿波下行 wah-wah，1.80 s

44.1 kHz / 16-bit / 单声道，峰值 −1 dBFS。无第三方素材，无下载，无版权问题：音效以 CC0 1.0 贡献到公共领域，详见 [`sounds/CREDITS.md`](sounds/CREDITS.md)。

## 自带音效（可选）

想换成自己的音效，按固定名字丢进一个目录即可：

```
my-sounds/
├── fanfare.wav          # 成功
└── sad-trombone.ogg     # 失败
```

- 文件名固定为 `fanfare` / `sad-trombone`，扩展名支持 `.wav`、`.mp3`、`.ogg`（按这个顺序取第一个）。
- 只放一个也可以：缺的那一侧回落到内置合成音，并在 commit 时向 stderr 打一行提示，不影响提交。
- 播放器探测不变（`paplay → pw-play → aplay → ffplay`）：`ffplay` 什么格式都能放；`paplay`/`pw-play` 能不能放 mp3/ogg 取决于系统的 libsndfile；`aplay` 只吃 wav。
- **授权自负**：仓库不打包任何第三方音频；你放进来的音效由你负责授权。`./install.sh --doctor` 会显示实际生效的文件。

一次性使用：

```sh
/path/to/commit-bgm/bin/commit-bgm --sound-pack ~/my-sounds play success
```

持久安装（写进 `.zshrc` 受管区块的 `COMMIT_BGM_PACK`，卸载时一起消失）：

```sh
/path/to/commit-bgm/install.sh --sound-pack ~/my-sounds
```

`COMMIT_BGM_SOUNDS_DIR` 是另一回事：整体替换内置音效目录（连内置 wav 也换掉）。

## 测试

```sh
./tests/run.sh
```

在临时 `HOME` + 临时 git 仓库里跑完整验收：成功/失败/静音/无播放器/卸载逐字节还原/hook 链式调用。不会碰你真实的 `~/.zshrc`。

## License

代码 MIT（[LICENSE](LICENSE)），音效 CC0 1.0（[sounds/CREDITS.md](sounds/CREDITS.md)）。
