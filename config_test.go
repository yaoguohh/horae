package main

import (
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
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
