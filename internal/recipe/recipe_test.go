package recipe

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const sample = `
[defaults]
timeout = "10m"

[[step]]
id      = "brew"
label   = "Homebrew"
cadence = "6h"
command = ["/opt/homebrew/bin/brew", "upgrade"]

[[step]]
id      = "npm"
cadence = "8h"
shell   = "npm update -g"
enabled = false
`

func TestLoad(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "recipes.toml")
	if err := os.WriteFile(path, []byte(sample), 0o644); err != nil {
		t.Fatal(err)
	}
	rec, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if rec.Defaults.Timeout.Std() != 10*time.Minute {
		t.Errorf("defaults.timeout = %v", rec.Defaults.Timeout.Std())
	}
	if len(rec.Steps) != 2 {
		t.Fatalf("steps = %d, want 2", len(rec.Steps))
	}
	brew := rec.Steps[0]
	if brew.ID != "brew" || brew.Label != "Homebrew" || brew.Cadence.Std() != 6*time.Hour {
		t.Errorf("brew step parsed wrong: %+v", brew)
	}
	if !brew.IsEnabled() {
		t.Error("brew should be enabled by default")
	}
	if rec.Steps[1].IsEnabled() {
		t.Error("npm should be disabled")
	}
	if rec.Steps[1].DisplayName() != "npm" {
		t.Errorf("npm DisplayName = %q, want npm", rec.Steps[1].DisplayName())
	}
}

// 通知策略已归菜单栏 app，引擎不再认 [defaults].notify；写过它的旧配置要照常读，不报错。
func TestLoadIgnoresRetiredNotify(t *testing.T) {
	path := filepath.Join(t.TempDir(), "recipes.toml")
	src := "[defaults]\ntimeout = \"10m\"\nnotify  = \"on_failure\"\n\n[[step]]\nid = \"brew\"\ncadence = \"6h\"\nshell = \"brew upgrade\"\n"
	if err := os.WriteFile(path, []byte(src), 0o600); err != nil {
		t.Fatal(err)
	}
	rec, err := Load(path)
	if err != nil {
		t.Fatalf("old recipe with notify should load, got %v", err)
	}
	if rec.Defaults.Timeout.Std() != 10*time.Minute || len(rec.Steps) != 1 || rec.Steps[0].ID != "brew" {
		t.Errorf("old recipe parsed wrong: %+v", rec)
	}
}

func TestLoadMissingFileIsEmptyRecipe(t *testing.T) {
	rec, err := Load(filepath.Join(t.TempDir(), "absent", "recipes.toml"))
	if err != nil {
		t.Fatalf("missing recipe should load as empty, got %v", err)
	}
	if len(rec.Steps) != 0 {
		t.Errorf("steps = %d, want 0", len(rec.Steps))
	}
}

func TestLoadParseErrorNamesLineAndColumn(t *testing.T) {
	cases := []struct {
		name, src, want string
	}{
		{"语法错误", "[[step]]\nid = \"a\"\ncadence \"3h\"\n", "第 3 行第 9 列"},
		{"非法时长", "[[step]]\nid = \"a\"\ncadence = \"3hr\"\nshell = \"x\"\n", "第 3 行第 11 列"},
	}
	for _, c := range cases {
		path := filepath.Join(t.TempDir(), "recipes.toml")
		if err := os.WriteFile(path, []byte(c.src), 0o600); err != nil {
			t.Fatal(err)
		}
		_, err := Load(path)
		if err == nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s: error = %v, want it to contain %q", c.name, err, c.want)
		}
	}
}

func TestValidate(t *testing.T) {
	bad := []string{
		`[[step]]
cadence = "6h"
command = ["true"]`, // 缺 id
		`[[step]]
id = "x"
command = ["true"]`, // 缺 cadence
		`[[step]]
id = "x"
cadence = "6h"`, // command 与 shell 都缺
		`[[step]]
id = "x"
cadence = "6h"
command = ["true"]
shell = "true"`, // command 与 shell 同时有
	}
	dir := t.TempDir()
	for i, src := range bad {
		path := filepath.Join(dir, "bad.toml")
		os.WriteFile(path, []byte(src), 0o644)
		if _, err := Load(path); err == nil {
			t.Errorf("case %d: expected validation error, got nil", i)
		}
	}
}

func TestCommandPreview(t *testing.T) {
	cases := []struct {
		name string
		step Step
		want string
	}{
		{"shell 原样返回", Step{Shell: "npm update -g && ncu -g"}, "npm update -g && ncu -g"},
		{"command 以空格拼接", Step{Command: []string{"/opt/homebrew/bin/brew", "upgrade", "--cask"}}, "/opt/homebrew/bin/brew upgrade --cask"},
		{"单命令", Step{Command: []string{"true"}}, "true"},
	}
	for _, c := range cases {
		if got := c.step.CommandPreview(); got != c.want {
			t.Errorf("%s: CommandPreview() = %q, want %q", c.name, got, c.want)
		}
	}
}

// allow_failure 缺省为 false；写了 true 的来源退出码非 0 时照常记录，但不算未成功。写回时保留它。
func TestLoadAndSaveKeepAllowFailure(t *testing.T) {
	path := filepath.Join(t.TempDir(), "recipes.toml")
	src := sample + `
[[step]]
id            = "cask"
cadence       = "1d"
shell         = "brew upgrade --cask"
allow_failure = true
`
	if err := os.WriteFile(path, []byte(src), 0o644); err != nil {
		t.Fatal(err)
	}
	rec, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if rec.Steps[0].AllowFailure || !rec.Steps[2].AllowFailure {
		t.Fatalf("allow_failure parsed wrong: brew=%v cask=%v", rec.Steps[0].AllowFailure, rec.Steps[2].AllowFailure)
	}
	if err := Save(path, rec); err != nil {
		t.Fatal(err)
	}
	again, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if !again.Steps[2].AllowFailure || again.Steps[0].AllowFailure {
		t.Error("allow_failure was not written back as it was")
	}
}
