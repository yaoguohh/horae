package report

import (
	"horae/internal/orchestrator"
	"horae/internal/state"
	"strings"
	"time"
)

// RenderRun 渲染 horae run 跑完的那张表：来源、结果、用时、原因，说法和 status 的表一样。
// --dry-run 什么都没跑，没有用时这一列；没有一行要写原因时，原因这一列整列不画。
func RenderRun(results []orchestrator.StepResult, dryRun bool) string {
	if len(results) == 0 {
		return "还没有来源\n"
	}
	rows := [][]string{{"来源", "结果", "用时", "原因"}}
	hasReason := false
	for _, r := range results {
		result, reason := runResult(r, dryRun)
		used := "—"
		if r.Status != state.StatusSkipped && !dryRun {
			used = seconds(int(r.Duration.Round(time.Second) / time.Second))
		}
		rows = append(rows, []string{r.Step.DisplayName(), result, used, reason})
		hasReason = hasReason || reason != ""
	}
	for i, row := range rows {
		if dryRun {
			row = append(row[:2:2], row[3])
		}
		if !hasReason {
			row = row[:len(row)-1]
		}
		rows[i] = row
	}
	var b strings.Builder
	writeTable(&b, rows)
	return b.String()
}

// runResult 是一行的结果和原因。
func runResult(r orchestrator.StepResult, dryRun bool) (result, reason string) {
	switch {
	case dryRun && r.WouldRun:
		return "会跑", ""
	case dryRun || r.Status == state.StatusSkipped:
		return "跳过", r.Reason
	case r.Tolerated:
		return "失败，已容忍", exitText(r.ExitCode)
	}
	switch r.Status {
	case state.StatusSuccess:
		return "成功", ""
	case state.StatusTimeout:
		return "超时", ""
	}
	return "失败", exitText(r.ExitCode)
}
