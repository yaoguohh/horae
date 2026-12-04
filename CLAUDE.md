# horae

统一更新编排器。一份 TOML recipe 描述所有“敲个命令做更新”的来源，单个 launchd 触发器（每 5 分钟检查一次）驱动，按各来源的 cadence（anacron 式 + 睡眠补跑）执行，统一 state/日志 + `status` 子命令；通知由菜单栏 app 发。

设计与取舍见 `docs/design.md`。

## 结构

```
main.go                  CLI 前端（flag 子命令分发：run / status / config）
config.go                config 子命令：菜单栏 app 读写 recipe、查命令（list/add/remove/which）
internal/
  recipe/                recipes.toml → 强类型 Step + duration 解析
  state/                 state.toml 读写（原子）+ cadence 判定（IsDue/NextDue）
  runner/                os/exec 子进程执行（超时/进程组/PATH 解析/有界捕获）
  orchestrator/          编排（cadence/force/only/skip/dry-run）
  report/                引擎写、app 读的 JSON（current/last-run/status）+ status 文字版
  control/               app 写、引擎读的 JSON（pause/overrides）
  logs/ lock/ paths/     日志轮转 / flock 单实例 / XDG+Logs 路径
app/                     SwiftUI 菜单栏 app（读契约文件、发通知、管理来源；测试 app/Tests/HoraeTests）
deploy/com.user.horae.plist   单 LaunchAgent 模板
```

## 验证

- 开发门禁：`make check`（= `go vet` + `golangci-lint run` + `go test` + 菜单栏 app 的 `swift test`）。**提交 / 合并前必过。**
- 格式化：`make fmt`（gofumpt + goimports）。
- 单包快测：`go test ./internal/<pkg>/ -v`。

## 原则

- 不写占位代码 / MVP / TODO 注释 / 半成品 / 兼容性僵尸代码。
- 根因优先：先确认根因再修，不修中间症状。
- 工具优先：stdlib 与经过验证的库 > 自造轮子（引擎唯一外部依赖 go-toml/v2，其余全 stdlib；菜单栏 app 只依赖 Sparkle 和 MenuBarExtraAccess）。
- 依赖注入优先：依赖通过接口注入（如 `runner.Runner` / `Deps.Now`），核心逻辑可用 fake 确定性单测。

## 代码

- 函数 ≤ 80 行 / 圈复杂度 ≤ 15 / 嵌套 ≤ 3 层 —— 由 `.golangci.yml`（funlen/gocyclo/nestif）机器化拦截。
- 错误必检（errcheck）；包装用 `fmt.Errorf("...: %w", err)`；比较用 `errors.Is/As`。
- 注释只写 WHY（非显而易见处）；**禁用 emoji**（代码 / 字符串 / 注释全禁）。
- 接口定义在消费方；类型/方法签名保持跨文件一致。
- 用户私有文件（state/lock/log）权限 0600，目录 0700。

## 测试

- TDD：先写失败测试，再实现。
- 单测 60s 内跑完；子进程测试用 `true`/`false`/`sleep`/临时脚本等可控命令。
- 注入接口 + 固定 `now` 做确定性断言，不依赖 wall-clock / 真实更新器。

## 提交

格式 `<type>(<scope>): <标题>`，type ∈ feat/fix/refactor/test/docs/chore；scope = 包名（recipe/state/runner/orchestrator/report/control/logs/lock/paths）、`app`（菜单栏 app）或省略（跨包）。

- 标题聚焦 why 而非 what。
- **禁止 Co-Authored-By 签名。**
- 不主动 `git push`（push / squash 节奏由用户控制）。

## 质量门禁哲学

便宜的检查跑得勤、贵的检查跑得稀：编辑器 LSP 实时 → 写完一组改动跑 `make check` → 合 main 前再跑一次。架构 / 设计层面的批量审查走全局 `enforcing-code-standards` skill（本项目不需要项目特化 skill）。
