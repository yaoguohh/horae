package report

import (
	"horae/internal/control"
	"horae/internal/recipe"
	"horae/internal/state"
	"strings"
	"testing"
	"time"
)

// 东八区的 12-04 15:45：“今天”“明天”按 now 所在的时区算，测试不随机器时区变。
var (
	cst      = time.FixedZone("CST", 8*3600)
	statusAt = time.Date(2026, 12, 4, 15, 45, 0, 0, cst)
)

func at(month time.Month, day, hour, minute int) time.Time {
	return time.Date(2026, month, day, hour, minute, 0, 0, cst)
}

func cadence(s string) recipe.Duration {
	d, err := recipe.ParseDuration(s)
	if err != nil {
		panic(err)
	}
	return recipe.Duration(d)
}

// 五个来源各占一种情形：今天成功、超时后按周期退避到明天、昨天失败退避到下周、已停用、从没跑过。
func statusFixture() (recipe.Recipe, state.State) {
	rec := recipe.Recipe{Steps: []recipe.Step{
		{ID: "homebrew-formula", Label: "Homebrew", Cadence: cadence("8h")},
		{ID: "npm-globals-ncu", Label: "npm 全局包", Cadence: cadence("1d")},
		{ID: "rustup-update", Label: "Rust 工具链", Cadence: cadence("1w")},
		{ID: "pipx-upgrade-all", Label: "pipx 应用", Cadence: cadence("1d"), Enabled: ptrFalse()},
		{ID: "hermes", Label: "Hermes", Cadence: cadence("1d")},
	}}
	st := state.State{
		"homebrew-formula": {
			LastAttemptAt: at(12, 4, 14, 57), LastSuccessAt: at(12, 4, 14, 57),
			LastStatus: state.StatusSuccess, LastDuration: "48s",
		},
		"npm-globals-ncu": {
			LastAttemptAt: at(12, 4, 15, 13), LastSuccessAt: at(12, 1, 9, 0),
			LastStatus: state.StatusTimeout, LastDuration: "15m0s", LastExitCode: -1, FailureStreak: 2,
		},
		"rustup-update": {
			LastAttemptAt: at(12, 3, 11, 56), LastSuccessAt: at(11, 20, 8, 0),
			LastStatus: state.StatusFailure, LastDuration: "1m3s", LastExitCode: 1, FailureStreak: 3,
		},
		"pipx-upgrade-all": {
			LastAttemptAt: at(11, 17, 10, 0), LastSuccessAt: at(11, 17, 10, 0),
			LastStatus: state.StatusSuccess, LastDuration: "12s",
		},
	}
	return rec, st
}

// 用词和时间写法照菜单栏 app：来源 / 上次 / 结果 / 用时 / 下次最早；今天只写时刻，明天写“明天 15:13”，
// 其余写“12-03”；用时写“1 分 03 秒”“15 分钟”；下次最早后面括出还有多久。列宽按内容算，汉字算两列。
func TestRenderStatusWritesTheTableTheWayTheAppDoes(t *testing.T) {
	rec, st := statusFixture()
	got := RenderStatus(rec, st, control.Pause{}, Current{}, statusAt)
	want := strings.Join([]string{
		"来源         上次      结果    用时        下次最早",
		"Homebrew     14:57     成功    48 秒       22:57（7 小时后）",
		"npm 全局包   15:13     超时    15 分钟     明天 15:13（23 小时后）",
		"Rust 工具链  12-03     失败    1 分 03 秒  12-10（5 天后）",
		"pipx 应用    11-17     已停用  —           —",
		"Hermes       尚未运行  —       —           已到期",
		"",
	}, "\n")
	if got != want {
		t.Errorf("status table:\n%s\nwant:\n%s", got, want)
	}
}

// 表格上方两行事实，有才写：正在更新哪个来源（第几项、已用多久），自动更新暂停到何时。
// 正在跑的那一行结果写“正在更新”，用时是已用时间，下次最早要等这一轮跑完才知道；
// 暂停期间下次最早取到期时刻与暂停结束中较晚的一个。
func TestRenderStatusPutsRunningAndPausedAboveTheTable(t *testing.T) {
	rec, st := statusFixture()
	rec.Steps = rec.Steps[:2]
	until := at(12, 5, 0, 0)
	cur := Current{Running: true, Step: "homebrew-formula", Label: "Homebrew", Index: 1, Total: 2, StartedAt: statusAt.Add(-76 * time.Second)}
	got := RenderStatus(rec, st, control.Pause{Paused: true, Until: &until}, cur, statusAt)
	want := strings.Join([]string{
		"正在更新 Homebrew（第 1/2 项，已用 1 分 16 秒）",
		"自动更新已暂停至明天 00:00",
		"",
		"来源        上次   结果      用时        下次最早",
		"Homebrew    14:57  正在更新  1 分 16 秒  —",
		"npm 全局包  15:13  超时      15 分钟     明天 15:13（23 小时后）",
		"",
	}, "\n")
	if got != want {
		t.Errorf("status with facts:\n%s\nwant:\n%s", got, want)
	}
}

func TestRenderStatusShiftsDueSourcesToTheEndOfThePause(t *testing.T) {
	rec, st := statusFixture()
	rec.Steps = rec.Steps[4:]
	until := at(12, 5, 0, 0)
	got := RenderStatus(rec, st, control.Pause{Paused: true, Until: &until}, Current{}, statusAt)
	if !strings.HasSuffix(got, "Hermes  尚未运行  —     —     明天 00:00（8 小时后）\n") {
		t.Errorf("a due source should wait for the pause to end:\n%s", got)
	}
	got = RenderStatus(rec, st, control.Pause{Paused: true}, Current{}, statusAt)
	if !strings.HasPrefix(got, "自动更新已暂停，不会自动恢复\n\n") || !strings.HasSuffix(got, "  已暂停\n") {
		t.Errorf("an indefinite pause should say so above the table and in the next column:\n%s", got)
	}
}

// 第一次未成功在下一次检查时重试，引擎不给到期时刻：下次最早写“已到期”；上次是那次运行的时刻。
func TestRenderStatusShowsAFirstFailureAsDue(t *testing.T) {
	rec := recipe.Recipe{Steps: []recipe.Step{{ID: "hermes", Label: "Hermes", Cadence: cadence("1d")}}}
	st := state.State{"hermes": {
		LastAttemptAt: at(12, 4, 15, 40), LastSuccessAt: at(12, 2, 9, 0),
		LastStatus: state.StatusFailure, LastDuration: "2s", LastExitCode: 127, FailureStreak: 1,
	}}
	got := RenderStatus(rec, st, control.Pause{}, Current{}, statusAt)
	if !strings.HasSuffix(got, "Hermes  15:40  失败  2 秒  已到期\n") {
		t.Errorf("first failure:\n%s", got)
	}
}

func TestRenderStatusWithoutSourcesSaysSo(t *testing.T) {
	if got := RenderStatus(recipe.Recipe{}, state.State{}, control.Pause{}, Current{}, statusAt); got != "还没有来源\n" {
		t.Errorf("no sources = %q", got)
	}
}

// 时长与空档的写法和 app 的 Format.seconds、Format.gap 一致（app/Tests/HoraeTests/FormatTests.swift）。
func TestStatusDurationWording(t *testing.T) {
	for total, want := range map[int]string{
		0: "0 秒", 48: "48 秒", 63: "1 分 03 秒", 900: "15 分钟", 3600: "1 小时", 3720: "1 小时 02 分",
	} {
		if got := seconds(total); got != want {
			t.Errorf("seconds(%d) = %q, want %q", total, got, want)
		}
	}
	for d, want := range map[time.Duration]string{
		30 * time.Second: "1 分钟内", 16 * time.Minute: "16 分钟后", 3*time.Hour + 5*time.Minute: "3 小时后", 50 * time.Hour: "2 天后",
	} {
		if got := ahead(d); got != want {
			t.Errorf("ahead(%v) = %q, want %q", d, got, want)
		}
	}
}

func TestDisplayWidthCountsWideRunesTwice(t *testing.T) {
	for s, want := range map[string]int{"abc": 3, "回显测试": 8, "npm 全局包": 10, "（7 小时后）": 12, "—": 1} {
		if got := displayWidth(s); got != want {
			t.Errorf("displayWidth(%q) = %d, want %d", s, got, want)
		}
	}
}
