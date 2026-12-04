package main

import (
	"bytes"
	"horae/internal/orchestrator"
	"horae/internal/recipe"
	"horae/internal/state"
	"log/slog"
	"strings"
	"testing"
	"time"
)

// 运行日志里容忍下来的失败：status 是 success（不进“只看未成功”、不算连续失败），另记 tolerated 和输出，
// app 的日志页据此写“失败，已容忍”，展开看得到输出。
func TestReportResultsLogsToleratedFailureWithItsOutput(t *testing.T) {
	var buf bytes.Buffer
	logger := slog.New(slog.NewTextHandler(&buf, nil))
	results := []orchestrator.StepResult{
		{Step: recipe.Step{ID: "cask"}, Status: state.StatusSuccess, Tolerated: true, ExitCode: 1, Duration: time.Minute, StderrTail: "2 casks failed"},
		{Step: recipe.Step{ID: "brew"}, Status: state.StatusSuccess, StderrTail: "noise"},
	}
	capture(t, "", func() int { reportResults(logger, results, false); return 0 })
	lines := strings.Split(strings.TrimSpace(buf.String()), "\n")
	if len(lines) != 2 {
		t.Fatalf("log lines = %q", lines)
	}
	for _, want := range []string{"status=success", "exit=1", "tolerated=true", `stderr_tail="2 casks failed"`} {
		if !strings.Contains(lines[0], want) {
			t.Errorf("tolerated line %q lacks %s", lines[0], want)
		}
	}
	if strings.Contains(lines[1], "tolerated") || strings.Contains(lines[1], "stderr_tail") {
		t.Errorf("plain success line %q carries tolerated or output", lines[1])
	}
}

// 终端里这一轮的结果是一张表，说法和 status 一样，不再是“[success] brew（48s）”。
func TestReportResultsPrintsTheRunTable(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil))
	results := []orchestrator.StepResult{
		{Step: recipe.Step{ID: "homebrew-formula", Label: "Homebrew"}, Status: state.StatusSuccess, Duration: 48 * time.Second},
		{Step: recipe.Step{ID: "pipx-upgrade-all", Label: "pipx 应用"}, Status: state.StatusSkipped, Reason: "已停用"},
	}
	out, _ := capture(t, "", func() int { reportResults(logger, results, false); return 0 })
	want := "来源       结果  用时   原因\nHomebrew   成功  48 秒\npipx 应用  跳过  —      已停用\n"
	if out != want {
		t.Errorf("run output = %q, want %q", out, want)
	}
}
