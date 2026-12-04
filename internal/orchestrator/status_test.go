package orchestrator

import (
	"horae/internal/recipe"
	"horae/internal/state"
	"strings"
	"testing"
	"time"
)

func TestRenderStatus(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	rec := recipe.Recipe{Steps: []recipe.Step{
		{ID: "brew", Label: "Homebrew", Cadence: dur6h()},
		{ID: "pipx", Cadence: dur6h(), Enabled: ptrFalse()},
	}}
	st := state.State{"brew": {LastSuccessAt: now.Add(-1 * time.Hour), LastStatus: state.StatusSuccess, LastDuration: "41s"}}
	out := RenderStatus(rec, st, now)
	if !strings.Contains(out, "Homebrew") || !strings.Contains(out, "未启用") {
		t.Errorf("status output:\n%s", out)
	}
}

func TestDisplayWidthAndPad(t *testing.T) {
	if displayWidth("abc") != 3 {
		t.Errorf("ascii width = %d, want 3", displayWidth("abc"))
	}
	if displayWidth("回显测试") != 8 {
		t.Errorf("CJK width = %d, want 8", displayWidth("回显测试"))
	}
	// "回显测试"(宽 8) 补到 16 → 末尾 8 个空格
	if got := pad("回显测试", 16); got != "回显测试"+strings.Repeat(" ", 8) {
		t.Errorf("pad CJK = %q", got)
	}
	// 超出宽度原样返回
	if got := pad("abcdef", 4); got != "abcdef" {
		t.Errorf("pad overflow = %q", got)
	}
}

func TestRenderStatusFailedNeverSucceededShowsDue(t *testing.T) {
	now := time.Date(2026, 5, 29, 12, 0, 0, 0, time.UTC)
	rec := recipe.Recipe{Steps: []recipe.Step{{ID: "brew", Label: "Homebrew", Cadence: dur6h()}}}
	// 只失败过、从未成功，且上次尝试已超 cadence → 应显示“到期”而非“—”
	st := state.State{"brew": {LastAttemptAt: now.Add(-7 * time.Hour), LastStatus: state.StatusFailure, LastDuration: "3s"}}
	out := RenderStatus(rec, st, now)
	if !strings.Contains(out, "到期") {
		t.Errorf("overdue failed step should show 到期, got:\n%s", out)
	}
	if !strings.Contains(out, "failure") {
		t.Errorf("should show failure status:\n%s", out)
	}
}

func dur6h() recipe.Duration { d, _ := recipe.ParseDuration("6h"); return recipe.Duration(d) }
func ptrFalse() *bool        { b := false; return &b }
