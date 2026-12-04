# horae — 统一更新编排器 · 设计文档

- 状态: 已实现；文档随代码更新，和代码对不上时以代码为准
- 语言: Go 1.26
- 平台: macOS（Apple Silicon 或 Intel），个人单机
- 更新日期: 2026-12-04

---

## 1. 背景与动机

当前机器上有两个各自独立的自动更新组件，都在正常运行：

- **homebrew-autoupdate**（社区 `homebrew/autoupdate` tap）：launchd `com.github.domt4.homebrew-autoupdate`，每 6h + 开机即跑，执行 `brew update && brew upgrade --formula && brew upgrade --cask && brew cleanup`。
- **npm-globals-autoupdate**（自建）：launchd `com.user.npm-globals-autoupdate`，每 8h 跑 `~/.local/bin/npm-globals-update.sh`（zsh + jq 解析 `npm outdated -g --json`，逐包 `npm i -g pkg@latest`，osascript 通知）。

**真实问题不是"没跑"，而是观测割裂 + 扩展成本高**：

1. **观测割裂**：两套互不相干的日志约定。npm 脚本把日志 `>>` 写进 `npm-globals-autoupdate.log`，但其 launchd 的 `StandardOutPath`/`StandardErrorPath` 指向另两个文件（`*.stdout.log`/`*.stderr.log`，长期 0 字节），查这两个文件会误以为"从没跑过"。没有任何"谁、何时、更新了啥、跑没跑"的统一视图。
2. **扩展成本高**：每加一个来源（pipx / cargo / rustup / gcloud …）就要另写一套 plist + 脚本 + 日志约定，碎片只增不减。
3. **通知易错过**：`display notification` 横幅一闪而过，勿扰模式直接吞掉。

`horae` 的价值主张是**收编碎片**：用一份配置统一描述所有“敲个命令做更新”的来源，单个 launchd 触发器驱动，统一日志 + 统一通知 + 一个 `status` 子命令一眼看清状态。

---

## 2. 目标 / 非目标

### 目标

- 一份 TOML recipe 描述任意数量的来源，每个来源带自己的频率（cadence）、超时、环境。
- **单个 launchd LaunchAgent** 作为唯一触发器；工具每次 run 一次即退出，不常驻。
- 每个来源按自己的 cadence 自决是否该跑（anacron 模型），机器睡眠/关机错过的，开机后自动补跑。
- 跨运行的持久状态：每个来源记录上次成功时间、退出码、耗时、结果。
- `horae status` 一眼看清每个来源的上次、结果与下次最早可能运行的时刻。
- 统一结构化运行日志，路径单一、可直接 grep。
- 单静态二进制（macOS 等同零运行时依赖），装一次长期不腐。
- 收编现有 brew + npm 两个组件，卸载其旧 launchd agent。

### 非目标（YAGNI，本期明确不做）

- 多机 / 远程机器更新
- Web dashboard
- 插件系统 / 动态加载
- 真原生 macOS 通知（需 CGo + 签名 .app，破坏单二进制与免维护，不值；后来由独立的菜单栏 app 发，见 §11）
- TUI 交互层（架构留门，本期不做）
- 跨平台（仅 macOS）

---

## 3. 语言决策：Go

经 5 路并行调研 + 1 路独立事实复核，候选语言对照本场景权重（分发与稳定性优先 → 子进程编排 → 配置驱动 → 通知 → 未来可加 TUI → 维护/学习）：

| 语言 | 单二进制/分发 | 长期不腐 | 子进程编排 | 学习曲线 | 契合度 |
|---|---|---|---|---|---|
| **Go** | go build 直出单文件、交叉编译一等公民 | Go 1 兼容承诺、依赖几乎全在 stdlib | stdlib `os/exec`+`context` 原生超时 | 低-中，零配置工具链 | 8 |
| Rust | cargo 直出、零运行时 | edition + 基石 crate，编译期挡 bug | std::process 够用，超时要加 crate | 高，所有权心智 | 8 |
| Python | PyInstaller 28-180MB 自解压 / uv 需装 uv | venv/依赖漂移 | subprocess.run 极顺 | 最低 | 7 |
| Node/TS | Deno/Bun --compile ~28MB+ 内嵌运行时 | Bun 高速迭代、Deno 构建非确定 | Bun.spawn/execa 完善 | 低 | 6 |
| zsh(现状) | 无法编译成二进制 | 随 OS 升级最脆、无类型、无原生超时 | 要 shell-out 到 gtimeout/jq | 零 | 2 |

**Rust 与 Go 本质平手**（两者在 macOS 都动态链接系统 libSystem，苹果不支持 fully-static，等同零运行时依赖；通知两边务实解都回到 spawn osascript，不构成区分）。选 **Go** 的决胜理由：

1. **维护成本是隐藏最高权重**：工具小、solo 维护、偶尔回来加来源。Go 语法极小、`os/exec`+`context` 与熟悉的 Python `subprocess.run` 同构，几个月后仍一眼读懂；Rust borrow checker 是每次回来都付的税。
2. **平手项 Go 不输**：Go 1 兼容承诺 track record 更久；`go build`/`gofmt`/`go test` 零配置（无 venv/无 bundler/无 edition 顾虑）；`log/slog` 自带结构化日志。
3. **超时 Go 更省**：`exec.CommandContext` + `WaitDelay` 是 stdlib 一等公民，无需外部依赖。

> Rust 唯一实打实优势：serde 让 recipe 解析期即强类型校验、运行时惊喜更少，且可直抄同类先例 topgrade 源码。架构与本设计完全一致，仅换库——保留作随时可翻盘的备选。

同类先例 **topgrade**（Rust，4.1k stars，v17.5.1 @ 2026-05，活跃）提供"step + summary 表 + keep-going + 自定义命令 + --dry-run/--only/--skip"模型；其三个空白（无 per-step 频率、无 per-step 超时、无跨运行历史）正是本工具要补的。频率与补跑模型借鉴 **anacron**（period + 持久时间戳，按"距上次成功多久"判定，天然补跑）。

---

## 4. 核心概念

- **step（来源）**：一个可执行的更新动作，由 recipe 中一个 `[[step]]` 表描述。最小单元。
- **recipe**：`recipes.toml`，一组 step + 全局默认值。
- **cadence（频率）**：该 step 期望多久跑一次，humantime 字符串（`6h`/`8h`/`1d`/`7d`）。
- **state（状态）**：`state.toml`，每个 step 一条跨运行记录。既是 cadence 判定依据，又是可观测性数据源。
- **run（一次编排）**：launchd 触发一次 `horae run`，遍历所有 step，跑到期的，写 state + 日志，发 summary。

---

## 5. 架构与数据流

```
launchd LaunchAgent (StartInterval 300s + RunAtLoad)
        │  · LaunchAgent(用户会话)：以当前用户身份运行
        │  · 每 5 分钟检查一次，远短于任何 cadence：到期的来源很快就跑；没有到期的来源时读完 state 就退出，不真高频更新
        ▼
   horae run                      ← 跑一次即退出，不常驻
        │
        ├─ 取单实例文件锁(flock)   ← 防上一轮未完成时并发
        ├─ 读 recipes.toml → []Step (强类型)
        ├─ 读 state.toml   → map[id]State
        ├─ for each step(enabled):
        │     due? = now - state.last_success_at >= step.cadence
        │     ├─ 否 → 记 Skipped(未到期)，进 summary
        │     └─ 是 → 注入 PATH+env，spawn(超时, stdin=/dev/null, 进程组)
        │              捕获 stdout/stderr/exit/耗时
        │              成功 → 更新 last_success_at；失败/超时 → 只更新 last_attempt/last_status
        ├─ 写回 state.toml
        ├─ 追加结构化运行日志 (~/Library/Logs/horae/run-YYYYMMDD.log)
        └─ 写 last-run.json(本轮结果；菜单栏 app 据此按自己的设置发通知)
```

核心解耦：**"多久戳一次"是 launchd 的事，"该不该跑"是工具按各 step cadence 自决的事**。两者正交。

---

## 6. 配置 schema：`recipes.toml`

默认位置 `~/.config/horae/recipes.toml`（可 `--config` 覆盖）。

```toml
[defaults]
timeout = "10m"          # 每个 step 默认超时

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
# npm/node 不在 launchd PATH 时用 env 注入（如自定义 prefix ~/.npm-global）：
# env   = { PATH = "$HOME/.npm-global/bin:/opt/homebrew/bin:/usr/bin:/bin" }

[[step]]
id      = "pipx-upgrade-all"
label   = "pipx 应用"
cadence = "1d"
command = ["pipx", "upgrade-all"]
enabled = false                   # 以后想加只改这一行
```

字段表：

| 字段 | 位置 | 类型 | 必填 | 含义 |
|---|---|---|---|---|
| `timeout` | `[defaults]` | duration 字符串 | 否(默认 `10m`) | step 未显式设 timeout 时的默认值 |
| `id` | `[[step]]` | string | 是 | 唯一标识，state 与日志按它索引 |
| `label` | `[[step]]` | string | 否(默认=id) | 人类可读名，用于 summary/status/通知 |
| `cadence` | `[[step]]` | duration 字符串 | 是 | 期望频率，`6h`/`1d`/`7d` |
| `command` | `[[step]]` | string[] | 与 shell 二选一 | argv 数组，不起 shell（防注入/引号问题） |
| `shell` | `[[step]]` | string | 与 command 二选一 | shell 片段，用 `$SHELL -c` 执行（需要管道/展开时用） |
| `timeout` | `[[step]]` | duration 字符串 | 否 | 覆盖 defaults.timeout |
| `env` | `[[step]]` | table(string→string) | 否 | 追加/覆盖该 step 的环境变量 |
| `enabled` | `[[step]]` | bool | 否(默认 true) | false = 永不跑（保留配置占位） |
| `allow_failure` | `[[step]]` | bool | 否(默认 false) | true = 退出码非 0 也算这一轮做完了：照常记下退出码和输出，按成功记 state、不算未成功、不按失败通知，日志里标 `tolerated`。超时、命令找不到或不能执行（退出码 127、126）不在此列：那是来源配坏了，照常算失败、进“需要处理”、发通知。用来代替命令末尾的 `\|\| true`（那样失败时的输出不进日志） |

duration 字符串支持 `s/m/h/d/w`（`time.ParseDuration` 原生支持到 `h`，`d`/`w` 由约 15 行自定义解析器在其上扩展，保持 stdlib-only）。

---

## 7. 状态 schema：`state.toml`

默认位置 `~/.local/state/horae/state.toml`（XDG 风格；目录自动创建）。

```toml
[homebrew-formula]
last_attempt_at = 2026-05-29T07:22:24+08:00
last_success_at = 2026-05-29T07:22:24+08:00
last_exit_code  = 0
last_duration   = "41s"
last_status     = "success"      # success | failure | timeout；从没跑过的来源没有这一节

[npm-globals-ncu]
last_attempt_at = 2026-05-29T05:58:01+08:00
last_success_at = 2026-05-29T05:58:01+08:00
last_exit_code  = 0
last_duration   = "4m15s"
last_status     = "success"
```

**关键设计**：`last_success_at` 同时是 cadence 判定依据（§9）和 status 展示数据。网络失败/超时**只更新** `last_attempt_at` 与 `last_status`，**不更新** `last_success_at`——所以下次到期仍会自然重试。设了 `allow_failure` 的 step 退出码非 0（127、126 除外）时按成功记（`last_status = "success"`、更新 `last_success_at`），`last_exit_code` 照记实际的退出码。`failure_streak` 记连续未成功（失败或超时）的次数，成功清零，为 0 时不写；第一次未成功后的重试靠它判断（见 §9），`status --json` 原样带出，连续失败的次数只有这一份。单实例锁保证无并发写，整文件 read-modify-write 即可。

状态存储用 **TOML 单文件**（非 sqlite）：记录数极少、人类可直接读、可 grep、零额外依赖（sqlite 的 CGo 驱动会破坏单静态二进制，纯 Go 驱动对此场景过重）。

---

## 8. CLI 接口

| 命令 | 作用 |
|---|---|
| `horae run` | launchd 入口：遍历所有到期 step 并执行 |
| `horae run --only homebrew-formula,npm-globals-ncu` | 只跑指定 step（忽略 cadence，立即跑） |
| `horae run --skip pipx-upgrade-all` | 跑除指定外的到期 step |
| `horae run --force` | 跑所有 enabled step（忽略 cadence） |
| `horae run --wait` | 撞单实例锁时排队，等上一轮结束再跑（菜单栏 app 的手动更新用它）；不加时撞锁直接跳过 |
| `horae run --dry-run` | 只列出这一轮会跑哪些、跳过哪些及原因，不执行 |
| `horae status` | 列出每个来源的上次、结果、用时和下次最早；正在更新、已暂停时在表格上方各写一行 |
| `horae status --json` | 菜单栏 app 的主数据源：`paused`、`paused_until`，每个来源的 `id`、`label`、`enabled`、`status`、`last_success_at`、`last_duration`、`last_exit_code`、`failure_streak`、`next_due_at`、`due`。`failure_streak` 是 state 里的连续未成功次数（§7），没失败过是 0；app 的“连续 N 次”读它，不翻日志去数（日志只留 14 天） |
| `horae run --config <path>` / `horae status --config <path>` | 换一份 recipe；`config` 子命令只读写默认位置 |
| `horae config list` / `add` / `remove <id>` | 菜单栏 app 读写 recipe 的接口：列出 step（JSON）、从 stdin 读一个 step JSON 写入、删除 |
| `horae config which <命令名或 $HOME/路径...>` | 按运行 step 时的 PATH 找命令，输出 `{参数: 路径或 null}`；app 用它判断预设要的命令在不在这台 Mac 上 |

`status` 输出示意：

```
$ horae status
正在更新 Homebrew Cask（第 1/2 项，已用 1 分 16 秒）

来源           上次   结果      用时        下次最早
Homebrew       15:57  成功      48 秒       23:57（7 小时后）
Homebrew Cask  12-03  正在更新  1 分 16 秒  —
npm 全局包     16:08  超时      15 分钟     明天 16:08（23 小时后）
Rust 工具链    12-03  失败      1 分 03 秒  12-10（5 天后）
pipx 应用      11-17  已停用    —           —
```

- 表格只写 state 里实有的事实：上次（成功的是上次成功，未成功的是那次尝试）、结果、用时都取自 `last_*` 字段，下次最早和 `status --json` 同一份算法。通用编排器不解析各更新器输出，不臆造"更新了几个包"这类它无从得知的信息。
- 用词与时间写法照菜单栏 app 的来源表：今天只写时刻，明天写“明天 16:08”，其余写“12-03”，下次最早后面括出还有多久；用时写“1 分 03 秒”“15 分钟”。同一套说法在 Go（`internal/report/statustext.go`）和 Swift（`Board.swift`、`Util.swift`）各写一份，改一边要改另一边。
- 表格上方只写两件事实：正在更新（取自 `current.json`，写它的引擎进程已不在时不算，见 §10 第 6 条）、自动更新暂停到何时（取自 `pause.json`，暂停期间下次最早顺延到暂停结束，无限期暂停写“已暂停”）。不写“全部正常”“2 项需要处理”这类总述，那是 app 头部按优先级挑的。没有来源时只写“还没有来源”。
- 列宽按内容算，汉字和全角符号算两列。`--json` 的字段不随文字版变。

`horae run` 跑完打一张表，说法和 `status` 的表一样：

```
$ horae run --force
来源           结果          用时        原因
Homebrew       成功          48 秒
Homebrew Cask  失败，已容忍  3 分 12 秒  退出码 1
npm 全局包     超时          15 分钟
Rust 工具链    失败          1 分 03 秒  退出码 1
pipx 应用      跳过          —           已停用
```

- 结果是成功、失败、超时、“失败，已容忍”（设了 `allow_failure`）、跳过；`--dry-run` 时是会跑、跳过，没有用时这一列。
- 原因写退出码的说法（127 是“找不到命令”，126 是“命令无法执行”，其余“退出码 1”，和 app 一样）或跳过的原因（已停用、未到期、已暂停、不在 --only 内、--skip）。没有一行要写原因时，这一列整列不画。
- launchd 起的那一轮，这张表写进 `~/Library/Logs/horae/launchd.out.log`；结构化的运行日志另写在 `run-YYYYMMDD.log`。

CLI 用 stdlib `flag` + 手写子命令分发（只有 run、status、config 三个子命令，引入 cobra 是过度工程；若日后要 shell completion 再换，成本极低）。

行为约定：

- `--only`/`--skip` 传入 recipe 中不存在的 step id → 报错并 `exit 2`（防拼写错被静默吞成空跑 + `exit 0`）。
- `enabled=false` 的 step 即便被 `--only` 点名也**不执行**（禁用优先于点名，`enabled=false` 表示永不跑）；原因写“已停用，--only 点名也不跑”，避免“--only 了却没反应”的困惑。
- 撞单实例锁（上一轮还在跑）→ `exit 0` + 提示，不计为失败 run。
- `config which` 找命令的规则和 runner 执行 step 时相同：裸命令在 `DefaultPATH()`（补齐标准目录，见第 10 节第 1 条）的各目录里找；含 `/` 的参数直接看能不能执行，开头的 `$HOME/` 先换成家目录（预设命令用 `export PATH="$HOME/...:$PATH"` 补进的位置这样写）。找不到或不可执行的是 `null`，整体仍 `exit 0`；不给参数 `exit 2`。
- `recipes.toml` 不存在等同没有来源的空 recipe：`status`、`config list` 正常返回 0 个来源，`config add` 新建文件。解析错误带行列号（“第 N 行第 M 列”），菜单栏 app 原样显示。

---

## 9. 调度：单 launchd 触发器 + anacron cadence + 补跑

### launchd（唯一触发器）

`~/Library/LaunchAgents/com.user.horae.plist`：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>            <string>com.user.horae</string>
  <key>ProgramArguments</key>
  <array>
    <string>__HOME__/.local/bin/horae</string>
    <string>run</string>
  </array>
  <key>StartInterval</key>    <integer>300</integer>
  <key>RunAtLoad</key>        <true/>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>           <string>/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>StandardOutPath</key>  <string>__HOME__/Library/Logs/horae/launchd.out.log</string>
  <key>StandardErrorPath</key><string>__HOME__/Library/Logs/horae/launchd.err.log</string>
  <key>ProcessType</key>      <string>Background</string>
  <key>LowPriorityIO</key>    <true/>
</dict>
</plist>
```

### cadence 判定与补跑

- launchd 每 5 分钟唤起一次 `horae run`；工具对每个 step 比较 `now - last_success_at >= cadence` 才跑。`cadence=6h` 的来源即使每 5 分钟被戳一次也只 6h 跑一次。实际间隔以装好的 `~/Library/LaunchAgents/com.user.horae.plist` 为准：v0.1.2 及更早装的是 3600 秒，重跑 `make install` 换成新模板（菜单栏 app 判断“自动检查很久没有运行”时也读这个值）。
- **失败后先重试一次，再按 cadence 退避**：第一次未成功（`failure_streak` 为 1）时立即到期，下一次检查重试一次，网络抖动这类一次性故障不用等一个周期；还不成功就按 cadence 退避，距上次尝试满 cadence 才再试，持续失败的来源不会每次检查都重跑、刷屏通知。等着重试的那一次没有确定的到期时刻（取决于下一次检查），`status --json` 不给 `next_due_at`、`due` 为 true。没记连续次数的旧 state 直接按 cadence 退避。
- **补跑不依赖 launchd**：判定基于"距上次成功多久"而非"某绝对时刻是否到过"，所以机器睡眠/关机错过后，开机下次唤起时所有 overdue step 自动补跑。（已知 launchd 局限：`StartInterval` 睡眠错过直接丢、关机两种 key 都不补——正因如此把补跑放进工具的 cadence 判定。）
- launchd 间隔（5 分钟）远短于任何 cadence：到期的来源、睡醒后要补跑的来源、失败后等着重试的那一次，最多等 5 分钟。每小时一次时，到期的来源最多要等一小时，比 30 分钟这样的 cadence 还长。没有到期的来源时 `horae run` 读完 state 立即退出，检查很便宜；实际更新频率仍由各来源的 cadence 决定。

---

## 10. 健壮性硬规则

先例反复踩的坑，全部预先堵上：

1. **PATH 注入与裸命令解析**：launchd 下环境近乎空（`brew: command not found` 经典坑）。plist `EnvironmentVariables` 设 PATH；工具用 `DefaultPATH()` 作为 basePATH 注入子进程 env：当前 PATH 缺哪个标准目录补哪个（`/opt/homebrew/bin`、`/opt/homebrew/sbin`、`/usr/local/bin`、`/usr/bin`、`/bin`、`/usr/sbin`、`/sbin`，补的目录按这个顺序插在后面第一个已有的标准目录之前），launchd 起的那一轮和菜单栏 app 起的那一轮（图形界面的 PATH 只有系统目录）找到的是同一批命令。**关键**：`exec.LookPath` 只读进程 ambient PATH、不读 `cmd.Env`，所以 runner 对裸命令（不含 `/`）**显式在 basePATH 各目录里查找二进制**再用绝对路径执行，使注入的 PATH 真正生效。二进制在 `~/.local/bin`/`~/.cargo/bin` 等**非标准目录**的来源，recipe 用**绝对路径**（如 npm 步骤），不要依赖裸命令解析。argv 形式的命令找不到时记退出码 127、找到了不能执行时记 126（和 shell 的约定一致，shell 形式的来源本来就是这样），原因写进 stderr 尾部。
2. **单实例锁**：state 目录下 `horae.lock`，`syscall.Flock(LOCK_EX|LOCK_NB)`；拿不到锁说明上一轮还在跑，本次以 `exit 0` 退出（不计为失败 run），不阻塞、不并发写 state。
3. **超时 + 防交互挂起**：每 step `exec.CommandContext(ctx,…)` + `cmd.WaitDelay`；`cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}` 建进程组，超时 `syscall.Kill(-pgid, SIGKILL)` 整组杀（brew/npm 常 fork 孙进程）；`cmd.Stdin = nil`（exec 默认接 /dev/null）防更新器等 y/n 无限挂起；summary 标 `timeout`。
4. **网络失败不算成功**：拉取失败计入 `last_status` 但不更新 `last_success_at`；下一次检查重试一次，再不成功按 cadence 退避（§9）。
5. **keep-going**：单个 step 失败不中断整体，全部跑完后聚合 summary。
6. **被强杀的那一轮不算还在跑**：实时进度 `current.json`（`running`、`step`、`label`、`index`、`total`、`started_at`、`last_lines`）在每一步开始时写，一轮结束时清掉 `running`。引擎被强杀（launchd 的 SIGKILL、断电）时来不及清，所以进度里还记着写它的引擎进程：`pid` 和 `process_started_at`（进程启动时刻，引擎启动时自己取）。读的一方（菜单栏 app、`horae status`）发现这个进程号已经没有进程，或那个进程的启动时刻和记的差出 2 秒以上（进程号被复用了），就当没有在运行；查不了，或较旧的引擎没写这两项时，照旧当它在运行。app 查内核的 `kinfo_proc`（sysctl `kern.proc.pid`），`status` 用 `ps -o lstart=`（只到秒，所以留 2 秒的余量）。下一次检查本来也会清掉它，但后台任务停了时没有下一次检查。

---

## 11. 通知

通知只由菜单栏 app 发（`UNUserNotificationCenter`）。引擎每轮只把结果写进 `last-run.json`（各项计数与每步结果），不发通知，也不带通知决策；策略只放在 app 的设置里，同一件事只有一处说了算。

设置里的“通知”三档：

| 档位 | 行为 |
|---|---|
| 每次更新后 | 这一轮有来源运行过就发 |
| 仅未成功时（**默认**） | 这一轮有来源失败或超时，或有来源由失败转为成功（已恢复）时才发：失败的通知发出去了，修好了也告诉同一个人 |
| 从不 | 不发 |

- 每 5 分钟一次的检查没有到期来源时也会写 `last-run.json`（`ran == 0`），这种轮次哪一档都不发。
- 标题与弹窗头部同一套说法（“更新完成”“npm 全局包更新超时”“2 项需要处理”“Rust 工具链已恢复”），正文每项一行“来源 状态 · 耗时”。设了 `allow_failure` 的来源退出码非 0（127、126 除外）算成功：不触发“仅未成功时”，正文那一项写“失败，已容忍”。来源在这一轮之前的最后一条日志未成功、这一轮成功，就算已恢复。
- 有未成功时出声；更新成功和恢复不出声。弹窗开着时通知只进通知中心，不弹横幅、不出声。
- 旧配置 `[defaults]` 里的 `notify` 不再生效：引擎读配置时忽略它，不报错。
- 点通知打开弹窗；点“查看日志”打开日志页，展开这一轮里第一个未成功来源的记录（都成功时是第一项）。
- app 不在运行时收不到通知。设置里“登录时打开”的说明随通知设置写常驻换来什么（“常驻菜单栏，未成功时发通知”“常驻菜单栏，每次更新后发通知”，从不发通知时只写“常驻菜单栏”），由用户自己打开，app 不替用户打开。

---

## 12. 项目布局

```
horae/
  go.mod                       module horae
  main.go                      flag 解析 + 子命令分发（run / status）
  config.go                    config 子命令（list / add / remove / which，菜单栏 app 用）
  currentwriter.go             run 期间节流写实时进度 current.json
  internal/
    recipe/                    recipes.toml → []Step（go-toml/v2，强类型）、humantime s/m/h/d/w 解析、写回
    state/                     state.toml 读写 + cadence 判定（IsDue / NextDue）
    runner/                    os/exec + context + WaitDelay + 进程组 + 超时 + PATH 补齐
    orchestrator/              编排：cadence / force / only / skip / dry-run / 暂停
    report/                    引擎写、app 读的 JSON（current / last-run / status）+ status 文字版
    control/                   app 写、引擎读的 JSON（pause / overrides）
    logs/                      运行日志轮转（留 14 天）
    lock/                      flock 单实例
    paths/                     XDG + ~/Library/Logs 路径
  app/                         SwiftUI 菜单栏 app（Swift Package，测试在 app/Tests）
  recipes.toml.example
  deploy/com.user.horae.plist  单 LaunchAgent 模板
  scripts/                     打包 app、生成 app 图标、发版
  Makefile                     build / check / install(拷二进制到 ~/.local/bin + 装 plist) / app / release
  docs/design.md               本文件
  docs/presets.md              预设的字段与收录规则
  docs/ui/                     菜单栏弹窗的设计文档与原型
  README.md / README.zh-CN.md
```

依赖：引擎用标准库 `os/exec`+`context`+`flag`+`log/slog`+`syscall`，唯一外部依赖 `github.com/pelletier/go-toml/v2`（recipe + state 解析）。菜单栏 app 的第三方依赖是 Sparkle（自更新）和 MenuBarExtraAccess（点通知时打开弹窗），声明在 `app/Package.swift`，用到的版本锁在 `app/Package.resolved`。核心逻辑放 `internal/`、CLI 做薄前端，为未来 TUI（charmbracelet/bubbletea）留门。

---

## 13. 迁移路径（收编现有两组件）

1. 把 brew + npm 写成两条 recipe（npm step 直接复用现有 `~/.local/bin/npm-globals-update.sh`，cadence/SKIP 语义保持）。
2. `make install`：编译二进制到 `~/.local/bin/horae`，装 `com.user.horae` LaunchAgent。
3. `horae run --dry-run` 验证两个来源被正确识别，再 `horae status` 确认接管。
4. 卸载旧两个 agent：
   - `brew autoupdate delete`（停 homebrew-autoupdate）
   - `launchctl bootout gui/$(id -u)/com.user.npm-globals-autoupdate` + 删旧 plist
5. 旧 npm 日志路径错位问题随旧 agent 卸载一并消失；新工具日志路径单一。

---

## 14. 已定默认值（本设计已拍板，无需再问）

| 决策 | 选择 | 理由 |
|---|---|---|
| CLI 库 | stdlib `flag` | 只有 run、status、config 三个子命令，cobra 过度工程 |
| 状态存储 | `state.toml` 单文件 | 记录极少、人类可读、零依赖（sqlite CGo 破坏单二进制） |
| 日志库 | stdlib `log/slog` | 自带结构化，零依赖 |
| 通知 | 菜单栏 app 发，策略在 app 设置里 | 只有 app 发通知，策略只放一处（见 §11） |
| launchd 间隔 | 300s（5 分钟） | 到期的来源很快就跑，没有到期的来源时检查立即退出（§9） |
| 默认 cadence | 不设，每个 step 必填 | 各来源节奏不同；预设里 Homebrew 3h、多数工具每天、慢的每周（`docs/presets.md`） |
| 默认 timeout | 10m | 覆盖 brew upgrade 大包场景 |
| 默认通知 | 仅未成功时 | 更新成功不打扰 |

---

## 15. 实现阶段划分（高层，非工期）

1. **骨架**：go.mod、main + flag 分发、recipe/state 类型与解析（含 duration 解析）、单测。
2. **runner**：os/exec 超时 + 进程组 + PATH 注入 + 捕获，单测（用 `sleep`/`true`/`false` 等可控命令）。
3. **编排 + 状态**：run 串起 cadence 判定 → 执行 → 写 state → summary；`--dry-run`/`--only`/`--skip`/`--force`。
4. **status + 锁 + 日志**：status 渲染、flock、slog 运行日志（通知后来改由菜单栏 app 发，见 §11）。
5. **部署 + 迁移**：plist 模板、Makefile install、收编 brew+npm、卸载旧 agent、验收。

每阶段跑 `go vet` + `go test` + `gofmt`；阶段 5 做端到端验收（`horae run --dry-run` → 真跑 → `status` 核对）。

---

## 16. 参考来源

- topgrade（同类先例，step/summary/keep-going/--dry-run 模型）: https://github.com/topgrade-rs/topgrade
- anacron（cadence + 补跑时间戳模型）: https://linux.die.net/man/8/anacron
- Go os/exec 模式与超时（WaitDelay）: https://pkg.go.dev/os/exec · https://github.com/golang/go/issues/22485
- go-toml/v2: https://pkg.go.dev/github.com/pelletier/go-toml/v2
- launchd PATH 坑: https://lucaspin.medium.com/where-is-my-path-launchd-fc3fc5449864
- Go 1.26 与 Go 1 兼容承诺: https://go.dev/doc/go1.26 · https://go.dev/doc/go1compat
