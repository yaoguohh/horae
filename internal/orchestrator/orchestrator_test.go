package orchestrator

import (
	"context"
	"horae/internal/recipe"
	"horae/internal/runner"
	"horae/internal/state"
	"strings"
	"testing"
	"time"
)

type fakeRunner struct {
	ran    []string
	result runner.Result
}

func (f *fakeRunner) Run(_ context.Context, step recipe.Step, _ time.Duration, _ string) runner.Result {
	f.ran = append(f.ran, step.ID)
	return f.result
}

func step(id, cadence string, enabled bool) recipe.Step {
	d, _ := recipe.ParseDuration(cadence)
	e := enabled
	return recipe.Step{ID: id, Cadence: recipe.Duration(d), Command: []string{"true"}, Enabled: &e}
}

func TestRunSkipsNotDue(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	st := state.State{"brew": {LastSuccessAt: now.Add(-1 * time.Hour), LastStatus: state.StatusSuccess}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	results, _ := Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if len(fr.ran) != 0 {
		t.Errorf("should skip not-due step, ran=%v", fr.ran)
	}
	if results[0].Status != state.StatusSkipped {
		t.Errorf("status = %v, want skipped", results[0].Status)
	}
}

func TestRunRunsDueAndUpdatesState(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	st := state.State{"brew": {LastSuccessAt: now.Add(-7 * time.Hour)}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess, ExitCode: 0, Duration: 41 * time.Second}}
	results, newSt := Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if len(fr.ran) != 1 || fr.ran[0] != "brew" {
		t.Errorf("should run due step, ran=%v", fr.ran)
	}
	if results[0].Status != state.StatusSuccess {
		t.Errorf("status = %v", results[0].Status)
	}
	if !newSt["brew"].LastSuccessAt.Equal(now) {
		t.Errorf("last_success_at not updated: %v", newSt["brew"].LastSuccessAt)
	}
}

func TestRunFailureDoesNotUpdateSuccess(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	prevSuccess := now.Add(-7 * time.Hour)
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	st := state.State{"brew": {LastSuccessAt: prevSuccess}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeFailure, ExitCode: 1}}
	_, newSt := Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if !newSt["brew"].LastSuccessAt.Equal(prevSuccess) {
		t.Error("failure must NOT update last_success_at")
	}
	if newSt["brew"].LastStatus != state.StatusFailure || !newSt["brew"].LastAttemptAt.Equal(now) {
		t.Errorf("failure should update attempt+status: %+v", newSt["brew"])
	}
}

func TestRunDisabledSkipped(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", false)}}
	fr := &fakeRunner{}
	Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if len(fr.ran) != 0 {
		t.Errorf("disabled step must not run, ran=%v", fr.ran)
	}
}

func TestRunForceIgnoresCadence(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	st := state.State{"brew": {LastSuccessAt: now}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{Force: true})
	if len(fr.ran) != 1 {
		t.Errorf("force should run regardless of cadence, ran=%v", fr.ran)
	}
}

func TestRunOnlyFilter(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true), step("npm", "6h", true)}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{Only: []string{"npm"}})
	if len(fr.ran) != 1 || fr.ran[0] != "npm" {
		t.Errorf("only filter failed, ran=%v", fr.ran)
	}
}

func TestRunDryRunDoesNotExecute(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	fr := &fakeRunner{}
	results, _ := Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{DryRun: true})
	if len(fr.ran) != 0 {
		t.Error("dry-run must not execute")
	}
	if !results[0].WouldRun {
		t.Error("dry-run should mark due step as WouldRun")
	}
}

func TestRunPrunesOrphanState(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	st := state.State{
		"brew":     {LastSuccessAt: now},
		"old-gone": {LastSuccessAt: now}, // recipe 里已删除
	}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	_, newSt := Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if _, ok := newSt["old-gone"]; ok {
		t.Error("orphan entry should be pruned")
	}
	if _, ok := newSt["brew"]; !ok {
		t.Error("existing step entry must remain")
	}
}

func TestRunOnlyHitDisabledStepReason(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("pipx", "6h", false)}}
	fr := &fakeRunner{}
	results, _ := Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{Only: []string{"pipx"}})
	if len(fr.ran) != 0 {
		t.Error("disabled step must not run even if in --only")
	}
	// 跳过的原因和 status 同一个词：已停用。
	if results[0].Reason != "已停用，--only 点名也不跑" {
		t.Errorf("reason should explain disabled, got %q", results[0].Reason)
	}
	results, _ = Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if results[0].Reason != "已停用" {
		t.Errorf("a disabled step is skipped as 已停用, got %q", results[0].Reason)
	}
}

func TestRunOnStepDoneFiresPerRunStep(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("a", "6h", true), step("b", "6h", true)}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	calls := 0
	Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }, OnStepDone: func(state.State) { calls++ }}, Options{})
	if calls != 2 {
		t.Errorf("OnStepDone should fire once per run step, got %d", calls)
	}
}

func TestRunOnStepStartFiresWithIndexTotal(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("a", "6h", true), step("b", "6h", true)}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	type call struct {
		id, command  string
		index, total int
	}
	var calls []call
	deps := Deps{Runner: fr, Now: func() time.Time { return now }, OnStepStart: func(id, _, command string, index, total int) {
		calls = append(calls, call{id, command, index, total})
	}}
	Run(rec, state.State{}, deps, Options{})
	if len(calls) != 2 {
		t.Fatalf("OnStepStart should fire once per run step, got %d", len(calls))
	}
	// command 取 step.CommandPreview()（step 助手用 Command: ["true"]）。
	if calls[0] != (call{"a", "true", 1, 2}) || calls[1] != (call{"b", "true", 2, 2}) {
		t.Errorf("OnStepStart id/command/index/total wrong: %+v", calls)
	}
}

func TestRunPausedSkipsCadence(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	st := state.State{"brew": {LastSuccessAt: now.Add(-7 * time.Hour)}} // 到期
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	results, _ := Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{Paused: true})
	if len(fr.ran) != 0 {
		t.Errorf("global pause should suppress cadence run, ran=%v", fr.ran)
	}
	if results[0].Status != state.StatusSkipped || !strings.Contains(results[0].Reason, "暂停") {
		t.Errorf("paused step reason = %q", results[0].Reason)
	}
}

func TestRunPausedForceStillRuns(t *testing.T) {
	now := time.Now()
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true)}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeSuccess}}
	Run(rec, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{Paused: true, Force: true})
	if len(fr.ran) != 1 {
		t.Errorf("force must override global pause, ran=%v", fr.ran)
	}
}

// allow_failure 的来源退出码非 0：照常记下退出码和输出，但这一步算成功（不进“需要处理”、按成功算周期），
// 并标明是容忍下来的失败。
func TestRunToleratesFailureWhenAllowed(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	cask := step("cask", "1d", true)
	cask.AllowFailure = true
	rec := recipe.Recipe{Steps: []recipe.Step{cask}}
	st := state.State{"cask": {LastSuccessAt: now.Add(-25 * time.Hour), LastStatus: state.StatusSuccess}}
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeFailure, ExitCode: 1, Stderr: "Error: 2 casks failed"}}
	results, newSt := Run(rec, st, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	r := results[0]
	if r.Status != state.StatusSuccess || !r.Tolerated || r.ExitCode != 1 || r.StderrTail != "Error: 2 casks failed" {
		t.Errorf("result = %+v, want a tolerated failure counted as success", r)
	}
	e := newSt["cask"]
	if e.LastStatus != state.StatusSuccess || !e.LastSuccessAt.Equal(now) || e.LastExitCode != 1 {
		t.Errorf("state = %+v, want success at now with exit 1", e)
	}
}

// 超时不是退出码，allow_failure 不容忍它：和 `|| true` 一样，被杀掉的命令照常算超时。
func TestRunDoesNotTolerateTimeout(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	cask := step("cask", "1d", true)
	cask.AllowFailure = true
	fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeTimeout, ExitCode: -1}}
	results, newSt := Run(recipe.Recipe{Steps: []recipe.Step{cask}}, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
	if results[0].Status != state.StatusTimeout || results[0].Tolerated || newSt["cask"].LastStatus != state.StatusTimeout {
		t.Errorf("timeout must stay a timeout: %+v / %+v", results[0], newSt["cask"])
	}
}

// 连续未成功的次数：失败、超时各加一，成功（含容忍下来的失败）清零。state 据此决定是马上重试一次还是按周期退避。
func TestRunCountsTheFailureStreak(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	cask := step("cask", "1d", true)
	cask.AllowFailure = true
	rec := recipe.Recipe{Steps: []recipe.Step{step("brew", "6h", true), cask}}
	st := state.State{}
	deps := func(r runner.Result) Deps {
		return Deps{Runner: &fakeRunner{result: r}, Now: func() time.Time { return now }}
	}
	for range 2 {
		_, st = Run(rec, st, deps(runner.Result{Outcome: runner.OutcomeFailure, ExitCode: 1}), Options{Force: true})
	}
	if st["brew"].FailureStreak != 2 || st["cask"].FailureStreak != 0 {
		t.Errorf("after two failures: brew %d, tolerated cask %d", st["brew"].FailureStreak, st["cask"].FailureStreak)
	}
	_, st = Run(rec, st, deps(runner.Result{Outcome: runner.OutcomeTimeout, ExitCode: -1}), Options{Force: true})
	if st["brew"].FailureStreak != 3 || st["cask"].FailureStreak != 1 {
		t.Errorf("after a timeout: brew %d, cask %d", st["brew"].FailureStreak, st["cask"].FailureStreak)
	}
	_, st = Run(rec, st, deps(runner.Result{Outcome: runner.OutcomeSuccess}), Options{Force: true})
	if st["brew"].FailureStreak != 0 || st["cask"].FailureStreak != 0 {
		t.Errorf("success should clear the streak: %+v", st)
	}
}

// 命令找不到（127）或不能执行（126）是来源配坏了，不是更新本身的失败：allow_failure 不容忍，照常算失败。
func TestRunDoesNotTolerateAMissingOrUnrunnableCommand(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	for _, code := range []int{runner.ExitNotFound, runner.ExitCannotExecute} {
		cask := step("cask", "1d", true)
		cask.AllowFailure = true
		fr := &fakeRunner{result: runner.Result{Outcome: runner.OutcomeFailure, ExitCode: code, Stderr: "sh: brew: command not found"}}
		results, newSt := Run(recipe.Recipe{Steps: []recipe.Step{cask}}, state.State{}, Deps{Runner: fr, Now: func() time.Time { return now }}, Options{})
		r, e := results[0], newSt["cask"]
		if r.Status != state.StatusFailure || r.Tolerated || e.LastStatus != state.StatusFailure || e.FailureStreak != 1 {
			t.Errorf("exit %d must stay a failure: %+v / %+v", code, r, e)
		}
	}
}
