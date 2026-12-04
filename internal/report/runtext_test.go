package report

import (
	"horae/internal/orchestrator"
	"horae/internal/recipe"
	"horae/internal/state"
	"strings"
	"testing"
	"time"
)

func ran(id, label string, status state.Status, exit int, d time.Duration) orchestrator.StepResult {
	return orchestrator.StepResult{Step: recipe.Step{ID: id, Label: label}, Status: status, ExitCode: exit, Duration: d}
}

func skipped(id, label, reason string) orchestrator.StepResult {
	return orchestrator.StepResult{Step: recipe.Step{ID: id, Label: label}, Status: state.StatusSkipped, Reason: reason}
}

// horae run 跑完的那张表和 status 同一套说法：结果写成功、失败、超时、“失败，已容忍”、跳过，用时写“1 分 03 秒”，
// 原因写退出码的说法（127、126 说成“找不到命令”“命令无法执行”）或跳过的原因。列宽按内容算，行尾不留空格。
func TestRenderRunWritesResultsTheWayStatusDoes(t *testing.T) {
	cask := ran("homebrew-cask", "Homebrew Cask", state.StatusSuccess, 1, 3*time.Minute+12*time.Second)
	cask.Tolerated = true
	results := []orchestrator.StepResult{
		ran("homebrew-formula", "Homebrew", state.StatusSuccess, 0, 48*time.Second),
		cask,
		ran("npm-globals-ncu", "npm 全局包", state.StatusTimeout, -1, 15*time.Minute),
		ran("rustup-update", "Rust 工具链", state.StatusFailure, 1, 63*time.Second),
		ran("hermes", "Hermes", state.StatusFailure, 127, 2*time.Second),
		skipped("pipx-upgrade-all", "pipx 应用", "已停用"),
		skipped("uv-tool-upgrade-all", "uv 工具", "未到期"),
	}
	want := strings.Join([]string{
		"来源           结果          用时        原因",
		"Homebrew       成功          48 秒",
		"Homebrew Cask  失败，已容忍  3 分 12 秒  退出码 1",
		"npm 全局包     超时          15 分钟",
		"Rust 工具链    失败          1 分 03 秒  退出码 1",
		"Hermes         失败          2 秒        找不到命令",
		"pipx 应用      跳过          —           已停用",
		"uv 工具        跳过          —           未到期",
		"",
	}, "\n")
	if got := RenderRun(results, false); got != want {
		t.Errorf("run table:\n%s\nwant:\n%s", got, want)
	}
}

// 都成功时没有原因可写，原因这一列整列不画。
func TestRenderRunDropsTheReasonColumnWhenNothingNeedsOne(t *testing.T) {
	got := RenderRun([]orchestrator.StepResult{ran("homebrew-formula", "Homebrew", state.StatusSuccess, 0, 48*time.Second)}, false)
	if want := "来源      结果  用时\nHomebrew  成功  48 秒\n"; got != want {
		t.Errorf("all succeeded = %q, want %q", got, want)
	}
}

// --dry-run 什么都没跑，没有用时这一列：会跑的写“会跑”，不跑的写“跳过”和原因。
func TestRenderRunDryRun(t *testing.T) {
	results := []orchestrator.StepResult{
		{Step: recipe.Step{ID: "homebrew-formula", Label: "Homebrew"}, WouldRun: true},
		{Step: recipe.Step{ID: "pipx-upgrade-all", Label: "pipx 应用"}, Status: state.StatusSkipped, Reason: "已停用"},
	}
	want := "来源       结果  原因\nHomebrew   会跑\npipx 应用  跳过  已停用\n"
	if got := RenderRun(results, true); got != want {
		t.Errorf("dry run = %q, want %q", got, want)
	}
}

func TestRenderRunWithoutSourcesSaysSo(t *testing.T) {
	if got := RenderRun(nil, false); got != "还没有来源\n" {
		t.Errorf("no sources = %q", got)
	}
}

// 退出码的说法照 app 的 Board.exitText。
func TestExitText(t *testing.T) {
	for code, want := range map[int]string{127: "找不到命令", 126: "命令无法执行", 1: "退出码 1", -1: "退出码 -1"} {
		if got := exitText(code); got != want {
			t.Errorf("exitText(%d) = %q, want %q", code, got, want)
		}
	}
}
