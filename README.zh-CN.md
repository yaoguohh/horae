<p align="center">
  <img src="assets/logo.png" width="104" alt="horae 标志">
</p>

<p align="center">
  <a href="https://github.com/yaoguohh/horae/releases/latest"><img src="https://img.shields.io/github/v/release/yaoguohh/horae?sort=semver" alt="release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-blue" alt="platform">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="license"></a>
</p>

# horae

> 一份 TOML recipe + 一个 launchd 触发器，统一 macOS 上所有“敲个命令做更新”的任务。

[English](README.md) · **简体中文**

`horae` 是 macOS 上的轻量更新编排器。各包管理器各有各的自动更新方式——Homebrew 有 tap、npm 要写脚本、pipx / cargo / gcloud 各自为政——结果每个更新器都是一套独立的 launchd agent + 脚本 + 日志约定。`horae` 用**一份 `recipes.toml`** 取而代之：每个来源声明一次，单个 launchd agent 按各自节奏运行，统一管理 state、日志、通知，外加一个 `status` 视图。

## 为什么

- **现状碎片化**：每个更新器 = 自己的 agent + 脚本 + 日志路径，没有统一的“跑没跑 / 动了啥 / 下次何时”视图。
- **horae**：一份配置、一个触发器、一份日志、一个 `status`。加来源 = 加一段 `[[step]]`。

## 特性

- **声明式 recipe** —— 每个来源是 `recipes.toml` 里的一个 `[[step]]`（command 或 shell、cadence、timeout、env）。
- **单 launchd 触发器** —— 一个 LaunchAgent 每 5 分钟检查一次；每个来源按自己的 `cadence` 运行（anacron 式）。
- **睡眠 / 关机补跑** —— 是否到期看“距上次成功多久”，错过的来源开机后自动补跑，不依赖 launchd 自身的补跑。
- **失败重试与退避** —— 失败后下一次检查重试一次；还不成功就按 cadence 重试，而非每次都跑（不刷屏通知）。
- **安全的子进程执行** —— 每步超时、整进程组 kill（交互式更新器不会卡死）、有界输出捕获。
- **统一可观测性** —— `status` 看每个来源的状态，按天的结构化日志，失败带 stderr 尾部。
- **原生通知** —— 由菜单栏 app 发 macOS 通知，在设置里选“每次更新后”“仅未成功时”（默认）或“从不”；未成功的出声，成功的不出声。
- **菜单栏 app（可选）** —— SwiftUI 前端：实时进度、每个来源的状态、内置日志查看、来源管理，经 [Sparkle](https://sparkle-project.org) 自更新。
- **单静态二进制** —— Go，标准库 + 一个 TOML 库，近乎零运行时依赖。装一次跑数年。

## 环境要求

- **macOS**（依赖 launchd；Apple Silicon 或 Intel）。
- 从源码构建：**Go 1.26+**。开发：`golangci-lint`（可选）。

## 安装

```bash
git clone https://github.com/yaoguohh/horae.git
cd horae
mkdir -p ~/.config/horae
cp recipes.toml.example ~/.config/horae/recipes.toml   # 然后按需编辑
make install   # 编译二进制 → ~/.local/bin，生成并加载 LaunchAgent
```

`make install` 会把你的 `$HOME` 代入 LaunchAgent plist，因此对任何用户都适用。

- 停止调度：`launchctl bootout gui/$(id -u)/com.user.horae`（菜单栏 app 会写“自动更新已停止”；重新 `make install` 恢复）
- 彻底卸载：`make uninstall`

## 菜单栏 app

`horae` 附带一个可选的 SwiftUI 菜单栏 app —— 基于同一套引擎与文件契约的轻量前端（以读为主）。它在更新时显示实时进度、每个来源的状态、内置日志查看器、来源管理（从预设增删，或直接编辑 recipe），并接管原生通知。按 `Esc`（或点击弹窗外）即可关闭弹窗。引擎与 LaunchAgent 始终是主导，app 不会变成硬依赖。

点通知会打开弹窗；点通知上的“查看日志”会打开日志页，定位到这条通知说的那一轮。SwiftUI 的 `MenuBarExtra` 没有由代码打开弹窗的接口，这一步借助 [MenuBarExtraAccess](https://github.com/orchetect/MenuBarExtraAccess)（MIT）。app 的第三方依赖就是它和 Sparkle。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.png">
    <img src="assets/screenshot-light.png" width="344" alt="Horae 菜单栏 app：正在更新的来源和每个来源的状态">
  </picture>
</p>

从 [最新 release](https://github.com/yaoguohh/horae/releases/latest) 下载 `Horae.dmg`，打开后把 **Horae** 拖进“应用程序”。app 为 ad-hoc 签名、未经公证，第一次打开要手动放行 Gatekeeper：

- macOS 14：在“应用程序”里按住 Control 点 Horae（或右键），选“打开”，在对话框里再点“打开”。
- macOS 15 及以后：右键“打开”不再能放行。先双击打开一次，被拦下后到“系统设置 → 隐私与安全性”，在“安全性”一栏点“仍要打开”（尝试打开后约一小时内出现），输入登录密码确认。

放行一次以后照常打开。或从源码构建：

```bash
make app           # 构建 Horae.app（release + 内嵌 Sparkle，ad-hoc 签名）
make install-app   # 构建 + 拷贝到 ~/Applications
```

app 读写同一份 `~/.config/horae/recipes.toml`，所以也要装好引擎（`make install`）—— app 是前端，不是替代品。

**自动更新。** app 经 [Sparkle](https://sparkle-project.org) 自更新：后台检查 appcast，也可在设置页底部点“检查新版本”手动检查。更新用 Sparkle 的 EdDSA 签名校验，无需 Apple 公证。

**升级顺序。** 先让 app 升级（Sparkle），再在仓库里拉取新代码、重跑 `make install` 更新引擎和 LaunchAgent。新 app 能读旧引擎写的文件，旧 app 读不了新引擎写的 `last-run.json`。

## 快速开始

一份最小 `recipes.toml`：

```toml
[defaults]
timeout = "15m"

[[step]]
id      = "homebrew-formula"
label   = "Homebrew"
cadence = "3h"
shell   = "brew update && brew upgrade --formula && brew cleanup -s"

[[step]]
id      = "npm-globals-ncu"
label   = "npm 全局包"
cadence = "1d"
shell   = "npx npm-check-updates -g -u && npm update -g"
```

```bash
horae run --dry-run   # 只打印会跑什么，不执行
horae run --force     # 立刻全部更新
horae status          # 每个来源的上次、结果和下次最早
```

## 命令

| 命令 | 说明 |
|---|---|
| `horae run` | 跑所有到期的来源（launchd 调用的就是这个），跑完列出每个来源的结果、用时和原因，说法和 `status` 一样 |
| `horae run --force` | 立刻跑所有启用的来源，忽略 cadence |
| `horae run --only a,b` | 只跑这些来源，忽略 cadence |
| `horae run --skip a,b` | 跑除这些以外的到期来源 |
| `horae run --wait` | 上一轮还在跑时排队，等它结束再跑（不加时直接跳过；菜单栏 app 的手动更新用它） |
| `horae run --dry-run` | 只列出会跑哪些、跳过哪些，不执行 |
| `horae status` | 列出每个来源的上次、结果、用时和下次最早；正在更新、已暂停时在表格上方各写一行 |
| `horae status --json` | 同一份状态的 JSON（菜单栏 app 读它） |
| `horae run --config PATH` | 用其他 recipe 路径 |
| `horae config which <命令名...>` | 按引擎运行来源时的 PATH 找命令，输出 `{命令名: 路径或 null}`（菜单栏 app 用它判断预设能不能在这台 Mac 上运行） |
| `horae config list` / `add` / `remove <id>` | 读写 `recipes.toml` 里的来源（菜单栏 app 用） |

`--only` / `--skip` 传不存在的 id 会非零退出（防拼写错被静默吞掉）。

## 配置

recipe 位于 `~/.config/horae/recipes.toml`（支持 `$XDG_CONFIG_HOME`）。

| 字段 | 说明 |
|---|---|
| `[defaults].timeout` | step 默认超时（默认 `10m`） |
| `[[step]].id` | 唯一标识，state 与日志按它索引 |
| `[[step]].label` | 显示名（缺省回落到 id） |
| `[[step]].cadence` | 期望频率：`s` / `m` / `h` / `d` / `w`（如 `3h`、`1d`、`7d`） |
| `[[step]].command` | argv 数组，不起 shell（与 shell 二选一） |
| `[[step]].shell` | shell 片段，需 `&&` / 管道时用 |
| `[[step]].timeout` | 覆盖默认超时 |
| `[[step]].env` | 追加 / 覆盖环境变量（如注入 PATH） |
| `[[step]].enabled` | `false` = 永不跑（占位）；缺省 `true` |
| `[[step]].allow_failure` | `true` = 退出码非 0 也算这一轮做完了：照常记下输出，不算未成功、不发失败通知，日志里写“失败，已容忍”。超时、命令找不到或不能执行（退出码 127、126）照常算未成功；缺省 `false` |

**PATH 说明：** launchd 下 PATH 近乎空，菜单栏 app 起的那一轮只有系统目录。horae 运行来源时把 PATH 补齐标准目录（`/opt/homebrew/bin`、`/opt/homebrew/sbin`、`/usr/local/bin`、`/usr/bin`、`/bin`、`/usr/sbin`、`/sbin`，缺哪个补哪个），并按这个 PATH 解析裸命令。二进制在标准目录外（如 `~/.local/bin`、`~/.cargo/bin`）时，用绝对路径或给 step 设 `env.PATH`。

| 用途 | 路径 |
|---|---|
| 配置 | `~/.config/horae/recipes.toml` |
| 状态（status 数据源） | `~/.local/state/horae/state.toml` |
| 运行日志（按天） | `~/Library/Logs/horae/run-YYYYMMDD.log` |
| 二进制 / 调度 | `~/.local/bin/horae` / `~/Library/LaunchAgents/com.user.horae.plist` |

## 工作原理

触发频率与“某个来源该不该跑”是解耦的：

- 单个 LaunchAgent 每 5 分钟唤起一次 `horae run`（`StartInterval 300`）。实际间隔以装好的 `~/Library/LaunchAgents/com.user.horae.plist` 为准：v0.1.2 及更早装的是每小时一次，重跑 `make install` 换成新模板。
- 对每个 step，horae 比较 `now - 上次成功 >= cadence`。没有到期的来源时这次检查读一遍 state 就退出；`cadence = "3h"` 的来源即便每 5 分钟检查一次，也大致每 3 小时跑一次。
- 因为到期判定基于“距上次成功多久”（anacron 式，而非固定时刻），睡眠或关机的机器开机后自动补跑过期的来源，补跑无需特殊调度支持。
- 单实例文件锁防止重叠运行；撞锁的那次干净退出，不计为失败。

借鉴 [topgrade](https://github.com/topgrade-rs/topgrade)（step + summary 模型）与 `anacron`（cadence + 时间戳补跑）。

## 从 homebrew-autoupdate 迁移

```bash
# horae 装好并确认接管后：
brew autoupdate delete
brew untap homebrew/autoupdate   # delete 只删 agent 不卸 tap；残留 tap 会让 brew update 失败
```

## 开发

```bash
make check   # go vet + golangci-lint + go test + 菜单栏 app 的 swift test
make fmt     # gofumpt + goimports
```

架构说明见 [docs/design.md](docs/design.md)。

## 许可证

[MIT](LICENSE)。
