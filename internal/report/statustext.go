package report

import (
	"fmt"
	"horae/internal/control"
	"horae/internal/recipe"
	"horae/internal/state"
	"strings"
	"time"
)

// RenderStatus 渲染 horae status 的文字版：表格上方是正在更新、已暂停两件事实（有才写），表格每个来源一行：
// 来源、上次、结果、用时、下次最早。事实取自和 status --json 同一份视图（BuildStatus），用词与时间写法照菜单栏 app
// （app/Sources/Horae/Board.swift 的来源表、Util.swift 的 Format）：同一套说法在 Go 和 Swift 各写了一份，改一边要改另一边。
// 不写“全部正常”“2 项需要处理”这类总述：那是 app 头部按优先级挑的，在这里再写一份规则就会分叉。
func RenderStatus(rec recipe.Recipe, st state.State, pause control.Pause, cur Current, now time.Time) string {
	view := BuildStatus(rec, st, pause, now)
	var b strings.Builder
	facts := statusFacts(view, cur, now)
	for _, fact := range facts {
		b.WriteString(fact)
		b.WriteByte('\n')
	}
	if len(view.Sources) == 0 {
		b.WriteString("还没有来源\n")
		return b.String()
	}
	if len(facts) > 0 {
		b.WriteByte('\n')
	}
	rows := [][]string{{"来源", "上次", "结果", "用时", "下次最早"}}
	for _, s := range view.Sources {
		running := cur.Running && cur.Step == s.ID
		rows = append(rows, []string{
			s.Label, lastText(s, st[s.ID], now), resultText(s, running),
			durationText(s, cur, running, now), nextText(s, view, running, now),
		})
	}
	writeTable(&b, rows)
	return b.String()
}

// statusFacts 是表格上方的两行：“正在更新 Homebrew（第 1/2 项，已用 1 分 16 秒）”和“自动更新已暂停至明天 00:00”。
func statusFacts(view StatusView, cur Current, now time.Time) []string {
	var facts []string
	if cur.Running {
		facts = append(facts, runningFact(view, cur, now))
	}
	switch {
	case !view.Paused:
	case view.PausedUntil == nil:
		facts = append(facts, "自动更新已暂停，不会自动恢复")
	default:
		facts = append(facts, adjoin("自动更新已暂停至", prose(*view.PausedUntil, now)))
	}
	return facts
}

func runningFact(view StatusView, cur Current, now time.Time) string {
	name := cur.Label
	if name == "" {
		name = labelOf(view, cur.Step)
	}
	var parts []string
	if cur.Index > 0 && cur.Total > 0 {
		parts = append(parts, fmt.Sprintf("第 %d/%d 项", cur.Index, cur.Total))
	}
	if !cur.StartedAt.IsZero() {
		parts = append(parts, adjoin("已用", elapsed(cur.StartedAt, now)))
	}
	line := adjoin("正在更新", name)
	if len(parts) > 0 {
		line += "（" + strings.Join(parts, "，") + "）"
	}
	return line
}

// labelOf 是来源的显示名；配方里已经没有这个来源时用 id。
func labelOf(view StatusView, id string) string {
	for _, s := range view.Sources {
		if s.ID == id {
			return s.Label
		}
	}
	return id
}

// lastText 是“上次”：最近一次尝试的时刻。成功是上次成功；未成功是那次运行，引擎记着 last_attempt_at
// （app 拿不到它，从日志里找）。
func lastText(s SourceView, e state.Entry, now time.Time) string {
	last := e.LastSuccessAt
	if s.Status == string(state.StatusFailure) || s.Status == string(state.StatusTimeout) {
		last = e.LastAttemptAt
	}
	switch {
	case s.Status == string(state.StatusNever):
		return "尚未运行"
	case last.IsZero():
		return "—"
	}
	return column(last, now)
}

// resultText 是“结果”，按 app 的主状态取：已停用 > 正在更新 > 最近一次的结果。
func resultText(s SourceView, running bool) string {
	switch {
	case !s.Enabled:
		return "已停用"
	case running:
		return "正在更新"
	}
	switch state.Status(s.Status) {
	case state.StatusSuccess:
		return "成功"
	case state.StatusFailure:
		return "失败"
	case state.StatusTimeout:
		return "超时"
	}
	return "—"
}

// durationText 是“用时”：正在跑的是已用时间；已停用的不写（结果已经说了）。
func durationText(s SourceView, cur Current, running bool, now time.Time) string {
	switch {
	case !s.Enabled:
		return "—"
	case running && !cur.StartedAt.IsZero():
		return elapsed(cur.StartedAt, now)
	case running, s.LastDuration == "":
		return "—"
	}
	d, err := time.ParseDuration(s.LastDuration)
	if err != nil {
		return s.LastDuration
	}
	return seconds(int(d.Round(time.Second) / time.Second))
}

// nextText 是“下次最早”，照 app 的 Board.earliest：已到期写“已到期”；未成功时到期时刻就是自动重试的最早时刻；
// 暂停期间取到期时刻与暂停结束中较晚的一个，无限期暂停写“已暂停”。已停用的不写（结果已经说了）；
// 正在跑的要等这一轮跑完才知道。
func nextText(s SourceView, view StatusView, running bool, now time.Time) string {
	if !s.Enabled || running {
		return "—"
	}
	next := s.NextDueAt
	due := s.Due || (next != nil && !next.After(now))
	if view.Paused {
		until := view.PausedUntil
		switch {
		case until == nil:
			return "已暂停"
		case due || (next != nil && until.After(*next)):
			return when(*until, now)
		}
	} else if due {
		return "已到期"
	}
	if next == nil {
		return "—"
	}
	return when(*next, now)
}

// when 是将来的时刻加上还有多久：“22:57（7 小时后）”。
func when(t, now time.Time) string {
	return column(t, now) + "（" + ahead(t.Sub(now)) + "）"
}

// ahead 照 app 的 Format.gap 取最大的整单位、往下取整，不到一分钟写“1 分钟内”。
func ahead(d time.Duration) string {
	if d < time.Minute {
		return "1 分钟内"
	}
	minutes := int(d / time.Minute)
	switch {
	case minutes < 60:
		return fmt.Sprintf("%d 分钟后", minutes)
	case minutes < 24*60:
		return fmt.Sprintf("%d 小时后", minutes/60)
	}
	return fmt.Sprintf("%d 天后", minutes/(24*60))
}

// column 照 app 的 Format.column：今天只写“20:04”，明天写“明天 09:12”，其余写“11-16”。
func column(t, now time.Time) string {
	t = t.In(now.Location())
	switch relativeDay(t, now) {
	case "今天":
		return t.Format("15:04")
	case "明天":
		return "明天 " + t.Format("15:04")
	}
	return t.Format("01-02")
}

// prose 照 app 的 Format.prose，句子里的时刻：今天也写出“今天 20:04”，更远的只写“11-16”。
func prose(t, now time.Time) string {
	t = t.In(now.Location())
	if day := relativeDay(t, now); day != "" {
		return day + " " + t.Format("15:04")
	}
	return t.Format("01-02")
}

// relativeDay 是 t 相对 now 的“今天”“明天”“昨天”，其余为空；t 已在 now 的时区里。
func relativeDay(t, now time.Time) string {
	for offset, word := range map[int]string{0: "今天", 1: "明天", -1: "昨天"} {
		y, m, d := now.AddDate(0, 0, offset).Date()
		if ty, tm, td := t.Date(); ty == y && tm == m && td == d {
			return word
		}
	}
	return ""
}

func elapsed(start, now time.Time) string {
	return seconds(max(0, int(now.Sub(start)/time.Second)))
}
