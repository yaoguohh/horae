package main

import (
	"encoding/json"
	"horae/internal/paths"
	"horae/internal/report"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// isolate 把配置与状态目录指到临时目录，返回 recipes.toml 的路径（文件尚不存在）。
func isolate(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, "config"))
	t.Setenv("XDG_STATE_HOME", filepath.Join(dir, "state"))
	return filepath.Join(dir, "config", "horae", "recipes.toml")
}

// capture 运行 fn，期间把 stdin 换成 input、stdout 收集起来返回。
func capture(t *testing.T, input string, fn func() int) (string, int) {
	t.Helper()
	inR, inW, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	outR, outW, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := inW.WriteString(input); err != nil {
		t.Fatal(err)
	}
	if err := inW.Close(); err != nil {
		t.Fatal(err)
	}
	oldIn, oldOut := os.Stdin, os.Stdout
	os.Stdin, os.Stdout = inR, outW
	code := fn()
	os.Stdin, os.Stdout = oldIn, oldOut
	if err := outW.Close(); err != nil {
		t.Fatal(err)
	}
	out, err := io.ReadAll(outR)
	if err != nil {
		t.Fatal(err)
	}
	return string(out), code
}

func TestStatusJSONWithoutRecipeListsNoSources(t *testing.T) {
	isolate(t)
	out, code := capture(t, "", func() int { return cmdStatus([]string{"--json"}) })
	if code != 0 {
		t.Fatalf("exit = %d, want 0", code)
	}
	var view struct {
		Sources []json.RawMessage `json:"sources"`
	}
	if err := json.Unmarshal([]byte(out), &view); err != nil {
		t.Fatalf("status --json is not JSON: %v\n%s", err, out)
	}
	if len(view.Sources) != 0 {
		t.Errorf("sources = %d, want 0", len(view.Sources))
	}
}

func TestConfigListWithoutRecipeIsEmpty(t *testing.T) {
	isolate(t)
	out, code := capture(t, "", func() int { return cmdConfig([]string{"list"}) })
	if code != 0 || strings.TrimSpace(out) != "[]" {
		t.Errorf("config list = %q (exit %d), want [] (exit 0)", out, code)
	}
}

func TestConfigAddCreatesMissingRecipe(t *testing.T) {
	path := isolate(t)
	step := `{"id":"brew","label":"Homebrew","cadence":"1d","shell":"brew upgrade"}`
	if _, code := capture(t, step, func() int { return cmdConfig([]string{"add"}) }); code != 0 {
		t.Fatalf("config add exit = %d, want 0", code)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("recipes.toml not created: %v", err)
	}
	if !strings.Contains(string(data), `id = 'brew'`) && !strings.Contains(string(data), `id = "brew"`) {
		t.Errorf("recipes.toml does not contain the added step:\n%s", data)
	}
}

// app 改周期时用 config list 读到的完整定义 upsert：allow_failure 要在 list 里读得到、add 时写得回去。
func TestConfigRoundTripsAllowFailure(t *testing.T) {
	isolate(t)
	step := `{"id":"homebrew-cask","cadence":"1d","shell":"brew upgrade --cask","allow_failure":true}`
	if _, code := capture(t, step, func() int { return cmdConfig([]string{"add"}) }); code != 0 {
		t.Fatalf("config add exit = %d, want 0", code)
	}
	out, code := capture(t, "", func() int { return cmdConfig([]string{"list"}) })
	if code != 0 || !strings.Contains(out, `"allow_failure": true`) {
		t.Errorf("config list = %q (exit %d), want allow_failure true", out, code)
	}
}

// writeExec 写一个可执行的空脚本，目录不存在时一并建好。
func writeExec(t *testing.T, path string, mode os.FileMode) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("#!/bin/sh\n"), mode); err != nil {
		t.Fatal(err)
	}
}

// which 跑 horae config which，返回解析后的 {参数: 路径或 nil}。
func which(t *testing.T, args ...string) map[string]*string {
	t.Helper()
	out, code := capture(t, "", func() int { return cmdConfig(append([]string{"which"}, args...)) })
	if code != 0 {
		t.Fatalf("config which exit = %d, want 0", code)
	}
	var found map[string]*string
	if err := json.Unmarshal([]byte(out), &found); err != nil {
		t.Fatalf("config which is not a JSON object: %v\n%s", err, out)
	}
	if len(found) != len(args) {
		t.Fatalf("config which answered %d names, want %d: %s", len(found), len(args), out)
	}
	return found
}

func TestConfigWhichLooksOnTheRunnerPATH(t *testing.T) {
	bin := t.TempDir()
	writeExec(t, filepath.Join(bin, "fakebrew"), 0o755)
	t.Setenv("PATH", bin)
	found := which(t, "fakebrew", "definitely-not-a-real-binary-xyz")
	if got := found["fakebrew"]; got == nil || *got != filepath.Join(bin, "fakebrew") {
		t.Errorf("fakebrew = %v, want %s", got, filepath.Join(bin, "fakebrew"))
	}
	if got := found["definitely-not-a-real-binary-xyz"]; got != nil {
		t.Errorf("missing command = %q, want null", *got)
	}
}

func TestConfigWhichExpandsHomeInPaths(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	writeExec(t, filepath.Join(home, ".cargo", "bin", "rustup"), 0o755)
	writeExec(t, filepath.Join(home, ".local", "bin", "plain"), 0o644)
	found := which(t, "$HOME/.cargo/bin/rustup", "$HOME/.local/bin/plain", "$HOME/.local/bin/absent")
	if got := found["$HOME/.cargo/bin/rustup"]; got == nil || *got != filepath.Join(home, ".cargo", "bin", "rustup") {
		t.Errorf("rustup = %v, want it under %s", got, home)
	}
	for _, name := range []string{"$HOME/.local/bin/plain", "$HOME/.local/bin/absent"} {
		if got := found[name]; got != nil {
			t.Errorf("%s = %q, want null", name, *got)
		}
	}
}

func TestConfigWhichWithoutNamesIsAUsageError(t *testing.T) {
	if _, code := capture(t, "", func() int { return cmdConfig([]string{"which"}) }); code != 2 {
		t.Errorf("config which without names exit = %d, want 2", code)
	}
}

// 引擎被强杀后 current.json 停在 running: true：status 认出写它的进程已不在，不再写“正在更新”。
func TestStatusIgnoresARunLeftBehindByAKilledEngine(t *testing.T) {
	isolate(t)
	cmd := exec.Command("true")
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
	write := func(pid int, started time.Time) {
		c := report.Current{Running: true, Step: "brew", Label: "Homebrew", Index: 1, Total: 1, StartedAt: time.Now(), PID: pid, ProcessStartedAt: started}
		if err := report.WriteCurrent(paths.Current(), c); err != nil {
			t.Fatal(err)
		}
	}
	write(cmd.Process.Pid, time.Now())
	if out, _ := capture(t, "", func() int { return cmdStatus(nil) }); out != "还没有来源\n" {
		t.Errorf("a killed engine's run should not show: %q", out)
	}
	write(os.Getpid(), engineStartedAt)
	if out, _ := capture(t, "", func() int { return cmdStatus(nil) }); !strings.HasPrefix(out, "正在更新 Homebrew") {
		t.Errorf("a live engine's run should show: %q", out)
	}
}
