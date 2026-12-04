package report

import (
	"encoding/json"
	"horae/internal/control"
	"horae/internal/recipe"
	"horae/internal/state"
	"strings"
	"testing"
	"time"
)

func dur6h() recipe.Duration { d, _ := recipe.ParseDuration("6h"); return recipe.Duration(d) }
func ptrFalse() *bool        { b := false; return &b }

func TestBuildStatusReflectsStateAndPause(t *testing.T) {
	now := time.Date(2026, 6, 12, 12, 0, 0, 0, time.UTC)
	rec := recipe.Recipe{Steps: []recipe.Step{
		{ID: "brew", Label: "Homebrew", Cadence: dur6h()},
		{ID: "pipx", Cadence: dur6h(), Enabled: ptrFalse()},
	}}
	st := state.State{"brew": {LastSuccessAt: now.Add(-time.Hour), LastStatus: state.StatusSuccess, LastDuration: "41s"}}
	until := now.Add(time.Hour)
	view := BuildStatus(rec, st, control.Pause{Paused: true, Until: &until}, now)

	if !view.Paused || view.PausedUntil == nil {
		t.Errorf("view should reflect pause: %+v", view)
	}
	if len(view.Sources) != 2 {
		t.Fatalf("want 2 sources, got %d", len(view.Sources))
	}
	brew := view.Sources[0]
	if brew.Label != "Homebrew" || brew.Status != "success" || brew.LastSuccessAt == nil {
		t.Errorf("brew source = %+v", brew)
	}
	if brew.NextDueAt == nil || !brew.Enabled {
		t.Errorf("brew should have next due + enabled: %+v", brew)
	}
	pipx := view.Sources[1]
	if pipx.Enabled {
		t.Error("pipx disabled in recipe should be Enabled=false")
	}
	if pipx.Status != "never" {
		t.Errorf("pipx never ran should be status never, got %q", pipx.Status)
	}
	if pipx.Due {
		t.Error("disabled source should not be marked due")
	}
}

// 连续未成功次数只有引擎 state 这一份：status --json 原样带出，app 的“连续 N 次”读它，不翻日志去数
// （日志只留 14 天，每周的来源连续失败三周就数不全）。没有失败过的来源是 0，键照样写出。
func TestBuildStatusCarriesTheFailureStreak(t *testing.T) {
	now := time.Date(2026, 6, 12, 12, 0, 0, 0, time.UTC)
	rec := recipe.Recipe{Steps: []recipe.Step{{ID: "rustup", Cadence: dur6h()}, {ID: "brew", Cadence: dur6h()}}}
	st := state.State{"rustup": {LastAttemptAt: now.Add(-time.Hour), LastStatus: state.StatusFailure, LastExitCode: 1, FailureStreak: 3}}
	view := BuildStatus(rec, st, control.Pause{}, now)
	if view.Sources[0].FailureStreak != 3 || view.Sources[1].FailureStreak != 0 {
		t.Errorf("failure streaks = %d, %d; want 3, 0", view.Sources[0].FailureStreak, view.Sources[1].FailureStreak)
	}
	data, err := json.Marshal(view.Sources[1])
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(data), `"failure_streak":0`) {
		t.Errorf("status JSON lacks failure_streak: %s", data)
	}
}
