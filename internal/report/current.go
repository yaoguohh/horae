package report

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"time"
)

// Current 是 run 期间的实时进度(current.json)。step 开始时写 Running=true，run 结束清空。
// LastLines 是当前 step 子进程的最近若干输出行(有界环 + 节流写出)：折叠态取末行，展开态显示全部，
// 供菜单栏 app 显示实时进度。
type Current struct {
	Running   bool      `json:"running"`
	Step      string    `json:"step,omitempty"`
	Label     string    `json:"label,omitempty"`
	Index     int       `json:"index,omitempty"`
	Total     int       `json:"total,omitempty"`
	StartedAt time.Time `json:"started_at,omitempty"`
	LastLines []string  `json:"last_lines,omitempty"`
	// PID、ProcessStartedAt：写这份进度的引擎进程。引擎被强杀时来不及把 Running 清掉，读的一方（app、status）
	// 据此认出进度是被丢下的（Abandoned）。进程号会被复用，所以还要对上进程启动时刻。
	PID              int       `json:"pid,omitempty"`
	ProcessStartedAt time.Time `json:"process_started_at,omitzero"`
}

// ProcessProbe 查进程号 pid 现在那个进程的启动时刻；没有这个进程时 alive 为 false，查不了时返回 err。
type ProcessProbe func(pid int) (startedAt time.Time, alive bool, err error)

// processStartSlack：引擎记的启动时刻是进程里自己取的，比内核记的晚几毫秒，ps 又只给到秒；
// 差不到这么多算同一个进程。进程号被复用时，新进程总在原来那个退出之后才起，差得远。
const processStartSlack = 2 * time.Second

// Abandoned 判定这份进度是不是被强杀的引擎丢下的：写它的进程已经不在，或者这个进程号已归了别的进程。
// 查不了，或较旧的引擎没写进程号时，不下这个结论，照旧当它在运行。
func (c Current) Abandoned(probe ProcessProbe) bool {
	if !c.Running || c.PID <= 0 {
		return false
	}
	started, alive, err := probe(c.PID)
	switch {
	case err != nil:
		return false
	case !alive:
		return true
	case c.ProcessStartedAt.IsZero():
		return false
	}
	gap := started.Sub(c.ProcessStartedAt)
	return gap > processStartSlack || gap < -processStartSlack
}

// WriteCurrent 写实时进度。
func WriteCurrent(path string, c Current) error { return writeJSON(path, c) }

// ClearCurrent 标记当前无运行(Running=false)。
func ClearCurrent(path string) error { return writeJSON(path, Current{Running: false}) }

// ReadCurrent 读实时进度；文件还不存在时是没有在跑。
func ReadCurrent(path string) (Current, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return Current{}, nil
	}
	if err != nil {
		return Current{}, err
	}
	var c Current
	if err := json.Unmarshal(data, &c); err != nil {
		return Current{}, err
	}
	return c, nil
}
