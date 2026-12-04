package report

import (
	"horae/internal/orchestrator"
	"horae/internal/recipe"
	"horae/internal/state"
	"path/filepath"
	"testing"
	"time"
)

func TestBuildLastRunCountsAndExcludesSkipped(t *testing.T) {
	now := time.Date(2026, 6, 12, 10, 0, 0, 0, time.UTC)
	results := []orchestrator.StepResult{
		{Step: recipe.Step{ID: "brew", Label: "Homebrew"}, Status: state.StatusSuccess, Duration: 41 * time.Second},
		{Step: recipe.Step{ID: "rustup"}, Status: state.StatusFailure, ExitCode: 1, StderrTail: "boom"},
		{Step: recipe.Step{ID: "pipx"}, Status: state.StatusSkipped, Reason: "未到期"},
	}
	lr := Build(results, now)
	if lr.Summary.Ran != 2 || lr.Summary.OK != 1 || lr.Summary.Failed != 1 || lr.Summary.Skipped != 1 {
		t.Errorf("summary = %+v", lr.Summary)
	}
	if len(lr.Steps) != 2 {
		t.Fatalf("skipped step must not appear in steps, got %d", len(lr.Steps))
	}
	if lr.Steps[0].Label != "Homebrew" || lr.Steps[0].Duration != "41s" {
		t.Errorf("step report = %+v", lr.Steps[0])
	}
	if lr.Steps[1].OutputTail != "boom" {
		t.Errorf("failure output tail = %q", lr.Steps[1].OutputTail)
	}
}

// 发不发通知由菜单栏 app 按自己的设置判断，last-run.json 只写本轮结果，不带通知决策。
func TestWriteLastRunRoundTrip(t *testing.T) {
	path := filepath.Join(t.TempDir(), "last-run.json")
	lr := Build([]orchestrator.StepResult{
		{Step: recipe.Step{ID: "brew"}, Status: state.StatusSuccess},
	}, time.Now())
	if err := WriteLastRun(path, lr); err != nil {
		t.Fatal(err)
	}
	var got LastRun
	readJSON(t, path, &got)
	if got.Summary.Ran != 1 || len(got.Steps) != 1 || got.Steps[0].ID != "brew" {
		t.Errorf("roundtrip mismatch: %+v", got)
	}
	var raw map[string]any
	readJSON(t, path, &raw)
	for _, key := range []string{"notify_policy", "should_notify"} {
		if _, ok := raw[key]; ok {
			t.Errorf("last-run.json still carries %q", key)
		}
	}
	// 引擎只知道命令的退出码和输出，拿不到包级变更；不写一个永远为空的字段。
	step := raw["steps"].([]any)[0].(map[string]any)
	if _, ok := step["changes"]; ok {
		t.Error("last-run.json steps still carry changes")
	}
}
