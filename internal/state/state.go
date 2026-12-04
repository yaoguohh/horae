package state

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"time"

	"github.com/pelletier/go-toml/v2"
)

type Status string

const (
	StatusSuccess Status = "success"
	StatusFailure Status = "failure"
	StatusTimeout Status = "timeout"
	StatusSkipped Status = "skipped"
	StatusNever   Status = "never"
)

type Entry struct {
	LastAttemptAt time.Time `toml:"last_attempt_at"`
	LastSuccessAt time.Time `toml:"last_success_at"`
	LastExitCode  int       `toml:"last_exit_code"`
	LastDuration  string    `toml:"last_duration"`
	LastStatus    Status    `toml:"last_status"`
	// FailureStreak：连续未成功（失败或超时）的次数，成功清零。第一次未成功时下一次检查重试一次，之后才按周期退避。
	FailureStreak int `toml:"failure_streak,omitempty"`
}

// State 按 step id 索引。
type State map[string]Entry

func Load(path string) (State, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return State{}, nil
	}
	if err != nil {
		return nil, err
	}
	s := State{}
	if err := toml.Unmarshal(data, &s); err != nil {
		return nil, err
	}
	return s, nil
}

// Save 原子写：先写临时文件再 rename，避免半截文件。
func Save(path string, s State) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	data, err := toml.Marshal(s)
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// IsDue：决定一个 step 本次是否该跑。
//   - 从未尝试过（attempt 与 success 均为零）→ 到期
//   - 第一次失败/超时 → 立即到期：下一次检查重试一次，网络抖动这类一次性故障不用等一个周期
//   - 重试过仍失败/超时 → 距上次尝试 >= cadence 才重试（按声明频率退避，
//     避免持续失败的来源在每次检查都重跑 + 发通知刷屏）。没记连续次数的旧 state 也按这条
//   - 否则（上次成功）→ 距上次成功 >= cadence 才到期
func IsDue(e Entry, cadence time.Duration, now time.Time) bool {
	if e.LastAttemptAt.IsZero() && e.LastSuccessAt.IsZero() {
		return true
	}
	if e.retryPending() {
		return true
	}
	if e.LastStatus == StatusFailure || e.LastStatus == StatusTimeout {
		return now.Sub(e.LastAttemptAt) >= cadence
	}
	if e.LastSuccessAt.IsZero() {
		return true
	}
	return now.Sub(e.LastSuccessAt) >= cadence
}

// NextDue：返回下次到期/重试时刻。失败/超时态按上次尝试 + cadence，
// 成功态按上次成功 + cadence；无可计算基准则 ok=false。第一次失败后等着的那次重试取决于下一次检查
// 什么时候来（launchd 的间隔引擎不知道），也是 ok=false，这时 IsDue 为真。
func NextDue(e Entry, cadence time.Duration) (time.Time, bool) {
	if e.retryPending() {
		return time.Time{}, false
	}
	if e.LastStatus == StatusFailure || e.LastStatus == StatusTimeout {
		if e.LastAttemptAt.IsZero() {
			return time.Time{}, false
		}
		return e.LastAttemptAt.Add(cadence), true
	}
	if e.LastSuccessAt.IsZero() {
		return time.Time{}, false
	}
	return e.LastSuccessAt.Add(cadence), true
}

// retryPending：刚第一次未成功，下一次检查重试一次。
func (e Entry) retryPending() bool {
	return (e.LastStatus == StatusFailure || e.LastStatus == StatusTimeout) && e.FailureStreak == 1
}
