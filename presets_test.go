package main

import (
	"bytes"
	"context"
	"encoding/json"
	"horae/internal/recipe"
	"horae/internal/runner"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// preset 是 app/presets.json 里的一条（字段与 app 的 Preset 一致）。
type preset struct {
	ID      string   `json:"id"`
	Label   string   `json:"label"`
	Detail  string   `json:"detail"`
	Which   []string `json:"which"`
	Cadence string   `json:"cadence"`
	Shell   string   `json:"shell"`
	// AllowFailure 和 recipes.toml、config JSON 同名：添加时原样交给 config add。
	AllowFailure bool `json:"allow_failure,omitempty"`
}

// loadPresets 严格解析：多出来的字段（如旧的 installed、note）直接报错，不让本机记录混回 app 包。
func loadPresets(t *testing.T) []preset {
	t.Helper()
	data, err := os.ReadFile("app/presets.json")
	if err != nil {
		t.Fatal(err)
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	var presets []preset
	if err := dec.Decode(&presets); err != nil {
		t.Fatalf("app/presets.json: %v", err)
	}
	if len(presets) == 0 {
		t.Fatal("app/presets.json has no presets")
	}
	return presets
}

// 预设要在别人的 Mac 上也能跑：不写某台机器的家目录，也不写只有 Apple Silicon 才有的 Homebrew 前缀。
func TestPresetCommandsArePortable(t *testing.T) {
	for _, p := range loadPresets(t) {
		for _, bad := range []string{"/Users/", "/opt/homebrew"} {
			if strings.Contains(p.Shell, bad) {
				t.Errorf("%s: command mentions %s; use bare commands and $HOME", p.ID, bad)
			}
		}
	}
}

func TestPresetsAreAcceptedByConfigAdd(t *testing.T) {
	isolate(t)
	presets := loadPresets(t)
	for _, p := range presets {
		step, err := json.Marshal(configStep{ID: p.ID, Label: p.Label, Cadence: p.Cadence, Shell: p.Shell, AllowFailure: p.AllowFailure})
		if err != nil {
			t.Fatal(err)
		}
		if _, code := capture(t, string(step), func() int { return cmdConfig([]string{"add"}) }); code != 0 {
			t.Errorf("%s: config add exit = %d, want 0", p.ID, code)
		}
	}
	out, code := capture(t, "", func() int { return cmdConfig([]string{"list"}) })
	var listed []configStep
	if err := json.Unmarshal([]byte(out), &listed); code != 0 || err != nil {
		t.Fatalf("config list = %q (exit %d): %v", out, code, err)
	}
	if len(listed) != len(presets) {
		t.Errorf("config list has %d steps, want %d", len(listed), len(presets))
	}
}

func TestPresetsAreDistinctAndDescribed(t *testing.T) {
	seen := map[string]bool{}
	for _, p := range loadPresets(t) {
		if seen[p.ID] {
			t.Errorf("duplicate preset id %s", p.ID)
		}
		seen[p.ID] = true
		if p.Label == "" || p.Detail == "" || p.Shell == "" {
			t.Errorf("%s: label, detail and shell are required", p.ID)
		}
		if strings.ContainsAny(p.Label, "()（）") {
			t.Errorf("%s: label %q has brackets", p.ID, p.Label)
		}
	}
}

// 引擎写回时把周期化成能整除的最大单位；预设照这个写，添加前后显示的才是同一句（7d 写成 1w）。
func TestPresetCadencesAreWrittenAsTheEngineWritesThem(t *testing.T) {
	for _, p := range loadPresets(t) {
		d, err := recipe.ParseDuration(p.Cadence)
		if err != nil {
			t.Errorf("%s: cadence %q: %v", p.ID, p.Cadence, err)
			continue
		}
		if got := durStr(recipe.Duration(d)); got != p.Cadence {
			t.Errorf("%s: cadence %q is written back as %q", p.ID, p.Cadence, got)
		}
	}
}

// which 的第一项是命令名（找不到时写“找不到 <命令名>”）；其余是同名命令在命令自己补进 PATH 的位置，
// 这样检测结果和真正运行时找不找得到一致。
func TestPresetsNameTheCommandsTheyNeed(t *testing.T) {
	for _, p := range loadPresets(t) {
		if len(p.Which) == 0 || strings.Contains(p.Which[0], "/") {
			t.Errorf("%s: which must start with a bare command name, got %q", p.ID, p.Which)
			continue
		}
		for _, w := range p.Which[1:] {
			dir, name := filepath.Split(w)
			if !strings.HasPrefix(w, "$HOME/") || name != p.Which[0] {
				t.Errorf("%s: %q should be $HOME/.../%s", p.ID, w, p.Which[0])
			}
			if !strings.Contains(p.Shell, `export PATH="`+strings.TrimSuffix(dir, "/")) {
				t.Errorf("%s: command does not put %s on PATH", p.ID, dir)
			}
		}
	}
}

// 示例配方和预设用同一套 id：照示例配好的来源，管理来源里不会再当成新预设推荐。
func TestExampleRecipeUsesPresetIDs(t *testing.T) {
	ids := map[string]bool{}
	for _, p := range loadPresets(t) {
		ids[p.ID] = true
	}
	rec, err := recipe.Load("recipes.toml.example")
	if err != nil {
		t.Fatal(err)
	}
	for _, s := range rec.Steps {
		if !ids[s.ID] {
			t.Errorf("recipes.toml.example step %q is not a preset id", s.ID)
		}
	}
}

// 整条命令的失败交给 allow_failure 容忍，不用 `|| true` 吞掉：吞掉以后失败时的输出不进日志，界面也看不出失败过。
// 命令中间为了接着往下跑写的 `|| true`（示例配方 npm 那一步的自愈循环）不算。
func TestPresetsAndExampleTolerateFailureWithAllowFailure(t *testing.T) {
	swallows := func(shell string) bool { return strings.HasSuffix(strings.TrimSpace(shell), "|| true") }
	for _, p := range loadPresets(t) {
		if swallows(p.Shell) {
			t.Errorf("preset %s ends with || true; set allow_failure instead", p.ID)
		}
	}
	rec, err := recipe.Load("recipes.toml.example")
	if err != nil {
		t.Fatal(err)
	}
	for _, s := range rec.Steps {
		if swallows(s.Shell) {
			t.Errorf("recipes.toml.example step %s ends with || true; set allow_failure instead", s.ID)
		}
	}
}

func TestHermesPresetRunsStableDailyWithMinimalPATH(t *testing.T) {
	var hermes []recipe.Step
	for _, p := range loadPresets(t) {
		if p.ID == "hermes" {
			cadence, err := recipe.ParseDuration(p.Cadence)
			if err != nil {
				t.Fatal(err)
			}
			hermes = append(hermes, recipe.Step{ID: p.ID, Cadence: recipe.Duration(cadence), Shell: p.Shell})
		}
	}
	if len(hermes) != 1 {
		t.Fatalf("expected exactly one Hermes preset, got %d", len(hermes))
	}
	if got := hermes[0].Cadence.Std(); got != 24*time.Hour {
		t.Fatalf("expected daily cadence, got %s", got)
	}

	home := t.TempDir()
	bin := filepath.Join(home, ".local", "bin")
	if err := os.MkdirAll(bin, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(bin, "hermes"), []byte("#!/bin/sh\nprintf '%s\\n' \"$@\"\n"), 0o700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("HOME", home)
	t.Setenv("SHELL", "/bin/sh")
	result := (runner.ExecRunner{}).Run(context.Background(), hermes[0], 5*time.Second, "/usr/bin:/bin")
	if result.Outcome != runner.OutcomeSuccess || result.Stdout != "update\n--yes\n--channel\nstable\n" {
		t.Fatalf("unexpected Hermes invocation: %+v", result)
	}
}
