# 预设

菜单栏 app“管理来源”里可以直接添加的来源。数据在 `app/presets.json`，随 app 打包；添加时原样写进 `recipes.toml`，之后和手写的来源没有区别。

## 字段

| 字段 | 说明 |
|---|---|
| `id` | 写进配方的 step id。示例配方 `recipes.toml.example` 和 README 快速开始用同一套。 |
| `label` | 中文短名，产品名保留原文，不加括号。 |
| `detail` | 一句话说更新什么，不写版本、路径和数量。 |
| `which` | 这条预设要的命令。第一项是命令名；其余是同名命令在命令自己补进 PATH 的位置，写成 `$HOME/.../命令名`。 |
| `cadence` | 按引擎写回的写法：能整除就用大单位，`1w` 而不是 `7d`。 |
| `shell` | 只用裸命令和 `$HOME`，不写某台机器上的路径。工具常装在引擎 PATH 之外（`~/.local/bin`、`~/.cargo/bin` 等）时，命令开头用 `export PATH="$HOME/...:$PATH"` 补上。 |
| `allow_failure` | 可选。`true` 时退出码非 0 也算这一轮做完了，照常记下输出，不算未成功；超时、命令找不到或不能执行（127、126）照常算未成功。添加时原样写进配方。整条命令的失败用它容忍，不在命令末尾写 `|| true`。 |

## 收录

一个包管理器一项，命令通用、可以无人值守地跑。互相重叠的（同一批包两条路更新）、只刷新元数据不升级的、要写死个人工具清单的不收。

## 这台 Mac 上有没有

app 把所有预设的 `which` 一次交给 `horae config which`，按引擎运行来源时的 PATH 查（规则见 `docs/design.md` 第 8 节）。任一项找得到就算有；都找不到的列在“这台 Mac 上没找到”下面，第二行写“找不到 <命令名>”，仍然可以添加。查不了时（例如引擎版本较旧）不下结论，全部列在“可添加”里。

已经添加的预设不再列出：配方里有同一个 id，或者有来源的命令和预设命令相同（去掉首尾空白、连续空白压成一个，再去掉末尾的 `|| true` 后比较：它只管失败算不算数，预设改用 `allow_failure`），照旧示例配好、id 不同的来源也算。

## 各条备注

- `homebrew-formula`：`HOMEBREW_FORCE_BREWED_CURL=1` 用 Homebrew 自带的 curl，避开系统 curl 偶发的 HTTP/2 `PROTOCOL_ERROR`；`HOMEBREW_NO_AUTO_UPDATE=1` 配合显式的 `brew update`，免得每条子命令各自更新一次。
- `homebrew-cask`：图形应用走各家 CDN，大而慢，单独一项、每天一次，`allow_failure` 容忍失败（个别应用下载失败时照常记下输出，但不算未成功），不拖累命令行工具；`HOMEBREW_CURL_RETRIES=1` 让卡住的下载尽快失败。不带 `--greedy`。
- `npm-globals-ncu`：`ncu -g -u` 在部分版本只打印不执行，后面的 `npm update -g` 负责真正升级。npm 装在自定义前缀（如 `~/.npm-global`）时，要在配方里给这一步补 PATH。
- `uv-tool-upgrade-all`：只升级 `uv tool` 装的工具。Homebrew 装的 uv 本身归 Homebrew 管，不要在这里 `uv self update`。
- `pipx-upgrade-all`：注入的依赖也要升级时加 `--include-injected`。
- `mas-upgrade`：只升级当前 Apple ID 从 App Store 装的应用，没有登录时什么也不做。
- `rustup-update`：和 Homebrew 的 rust 二选一，两套 rustc 会在 PATH 上互相遮蔽。
- `cargo-install-update`：要先 `cargo install cargo-update`；从源码重新编译，慢。
- `mise-upgrade`：同时刷新插件仓库。和 asdf 二选一。
- `conda-update-all`：默认 `~/miniconda3`，miniforge、anaconda 要改路径；只更新 base 环境，其他环境各自另加。
- `gcloud-components-update`：官方压缩包（`~/google-cloud-sdk`）和 Homebrew cask 装的都用 `gcloud components update` 更新（[Google Cloud 文档](https://docs.cloud.google.com/sdk/docs/downloads-homebrew)）。`--quiet` 用于无人值守。
- `tldr-update`：只刷新离线速查页。Node 版客户端的参数是 `-u`。
- `hermes`：升到 stable 渠道，`--yes` 用于无人值守；默认装在 `~/.local/bin`。
