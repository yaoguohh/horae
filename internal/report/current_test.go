package report

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func readJSON(t *testing.T, path string, v any) {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(data, v); err != nil {
		t.Fatal(err)
	}
}

func TestWriteAndClearCurrent(t *testing.T) {
	path := filepath.Join(t.TempDir(), "current.json")
	now := time.Date(2026, 6, 12, 10, 0, 0, 0, time.UTC)
	c := Current{Running: true, Step: "claude", Label: "Claude Code", Index: 2, Total: 5, StartedAt: now}
	if err := WriteCurrent(path, c); err != nil {
		t.Fatal(err)
	}
	var got Current
	readJSON(t, path, &got)
	if !got.Running || got.Step != "claude" || got.Total != 5 {
		t.Errorf("current mismatch: %+v", got)
	}

	if err := ClearCurrent(path); err != nil {
		t.Fatal(err)
	}
	readJSON(t, path, &got)
	if got.Running {
		t.Error("ClearCurrent should set running=false")
	}

	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Errorf("current.json perm = %v, want 0600", info.Mode().Perm())
	}
}

// status 的文字版要知道正在跑哪个来源：读回写下的进度；文件还不存在时就是没有在跑。
func TestReadCurrent(t *testing.T) {
	path := filepath.Join(t.TempDir(), "current.json")
	got, err := ReadCurrent(path)
	if err != nil || got.Running {
		t.Fatalf("missing current.json = %+v, %v; want not running, no error", got, err)
	}
	started := time.Date(2026, 6, 12, 10, 0, 0, 0, time.UTC)
	if err := WriteCurrent(path, Current{Running: true, Step: "brew", Label: "Homebrew", Index: 1, Total: 2, StartedAt: started}); err != nil {
		t.Fatal(err)
	}
	got, err = ReadCurrent(path)
	if err != nil || !got.Running || got.Step != "brew" || got.Index != 1 || !got.StartedAt.Equal(started) {
		t.Errorf("ReadCurrent = %+v, %v", got, err)
	}
	if err := os.WriteFile(path, []byte("{"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := ReadCurrent(path); err == nil {
		t.Error("a broken current.json should be an error")
	}
}

// 引擎被强杀时来不及把 running 清掉。读的一方按进度里记的进程号和进程启动时刻认出：进程已不在，
// 或进程号已归了别的进程（启动时刻对不上），这份进度就是被丢下的。查不了、较旧的引擎没写进程号时不下结论。
func TestCurrentAbandoned(t *testing.T) {
	started := time.Date(2026, 12, 4, 16, 39, 50, 120_000_000, time.UTC)
	running := Current{Running: true, Step: "brew", PID: 4242, ProcessStartedAt: started}
	gone := func(int) (time.Time, bool, error) { return time.Time{}, false, nil }
	same := func(int) (time.Time, bool, error) { return started.Truncate(time.Second), true, nil }
	reused := func(int) (time.Time, bool, error) { return started.Add(2 * time.Hour), true, nil }
	broken := func(int) (time.Time, bool, error) { return time.Time{}, false, errors.New("ps: not found") }
	for _, tc := range []struct {
		name  string
		cur   Current
		probe ProcessProbe
		want  bool
	}{
		{"the engine is still there", running, same, false},
		{"the engine is gone", running, gone, true},
		{"the pid now belongs to another process", running, reused, true},
		{"the process cannot be looked up", running, broken, false},
		{"an older engine wrote no pid", Current{Running: true, Step: "brew"}, gone, false},
		{"nothing is running", Current{}, gone, false},
	} {
		if got := tc.cur.Abandoned(tc.probe); got != tc.want {
			t.Errorf("%s: Abandoned = %v, want %v", tc.name, got, tc.want)
		}
	}
}
