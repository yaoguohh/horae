package report

import (
	"fmt"
	"strings"
	"unicode"
	"unicode/utf8"
)

// 终端里两张表（status、run）共用的写法。说法照菜单栏 app（app/Sources/Horae/Util.swift 的 Format、
// Board.swift），同一套说法在 Go 和 Swift 各写一份，改一边要改另一边。

// seconds 照 app 的 Format.seconds：“48 秒”“1 分 03 秒”“15 分钟”“1 小时”“1 小时 02 分”。
func seconds(total int) string {
	h, m, s := total/3600, total%3600/60, total%60
	switch {
	case h > 0 && m > 0:
		return fmt.Sprintf("%d 小时 %02d 分", h, m)
	case h > 0:
		return fmt.Sprintf("%d 小时", h)
	case m > 0 && s > 0:
		return fmt.Sprintf("%d 分 %02d 秒", m, s)
	case m > 0:
		return fmt.Sprintf("%d 分钟", m)
	}
	return fmt.Sprintf("%d 秒", s)
}

// adjoin 照 app 的 Format.adjoin：拉丁字母或数字与汉字相邻时中间留一个空格，两边都是汉字时直接相连。
func adjoin(head, tail string) string {
	a, _ := utf8.DecodeLastRuneInString(head)
	b, _ := utf8.DecodeRuneInString(tail)
	isHan := func(r rune) bool { return unicode.Is(unicode.Han, r) }
	isWord := func(r rune) bool { return r < utf8.RuneSelf && (unicode.IsLetter(r) || unicode.IsDigit(r)) }
	if (isHan(a) && isWord(b)) || (isWord(a) && isHan(b)) {
		return head + " " + tail
	}
	return head + tail
}

// writeTable 按每列最宽的内容对齐，列间两个空格；末列不补空格，末列为空的行也不留行尾空格。
func writeTable(b *strings.Builder, rows [][]string) {
	widths := make([]int, len(rows[0]))
	for _, row := range rows {
		for i, cell := range row {
			widths[i] = max(widths[i], displayWidth(cell))
		}
	}
	last := len(widths) - 1
	for _, row := range rows {
		var line strings.Builder
		for i, cell := range row[:last] {
			line.WriteString(cell)
			line.WriteString(strings.Repeat(" ", widths[i]-displayWidth(cell)+2))
		}
		line.WriteString(row[last])
		b.WriteString(strings.TrimRight(line.String(), " "))
		b.WriteByte('\n')
	}
}

// displayWidth 计算字符串终端显示宽度，East Asian Wide/Fullwidth 记 2 列。
func displayWidth(s string) int {
	w := 0
	for _, r := range s {
		if isWide(r) {
			w += 2
		} else {
			w++
		}
	}
	return w
}

func isWide(r rune) bool {
	switch {
	case r >= 0x1100 && r <= 0x115F, // Hangul Jamo
		r >= 0x2E80 && r <= 0xA4CF,   // CJK 部首/康熙/CJK 符号/假名/CJK 统一表意 等
		r >= 0xAC00 && r <= 0xD7A3,   // Hangul 音节
		r >= 0xF900 && r <= 0xFAFF,   // CJK 兼容表意
		r >= 0xFE30 && r <= 0xFE4F,   // CJK 兼容形式
		r >= 0xFF00 && r <= 0xFF60,   // 全角形式
		r >= 0xFFE0 && r <= 0xFFE6,   // 全角符号
		r >= 0x20000 && r <= 0x3FFFD: // CJK 扩展 B+
		return true
	}
	return false
}

// exitText 照 app 的 Board.exitText：127、126 按 shell 的约定说出原因，其余写“退出码 1”。
func exitText(code int) string {
	switch code {
	case 127:
		return "找不到命令"
	case 126:
		return "命令无法执行"
	}
	return fmt.Sprintf("退出码 %d", code)
}
