package recipe

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"strings"

	"github.com/pelletier/go-toml/v2"
)

type Recipe struct {
	Defaults Defaults `toml:"defaults"`
	Steps    []Step   `toml:"step"`
}

// 旧配置的 [defaults] 里可能还写着 notify（通知策略已归菜单栏 app 的设置）：
// toml.Unmarshal 忽略未知字段，这类配置照常读。
type Defaults struct {
	Timeout Duration `toml:"timeout"`
}

type Step struct {
	ID      string            `toml:"id"`
	Label   string            `toml:"label,omitempty"`
	Cadence Duration          `toml:"cadence"`
	Command []string          `toml:"command,omitempty"`
	Shell   string            `toml:"shell,omitempty"`
	Timeout Duration          `toml:"timeout,omitempty"`
	Env     map[string]string `toml:"env,omitempty"`
	Enabled *bool             `toml:"enabled,omitempty"`
	// AllowFailure：退出码非 0 也算这一轮做完了（如个别图形应用下载失败的 brew upgrade --cask）。
	// 失败照常记下退出码和输出，但不算未成功。超时和命令找不到、不能执行（127、126）不在此列。
	AllowFailure bool `toml:"allow_failure,omitempty"`
}

// IsEnabled：省略 enabled 时默认 true。
func (s Step) IsEnabled() bool { return s.Enabled == nil || *s.Enabled }

// DisplayName：label 缺省回落到 id。
func (s Step) DisplayName() string {
	if s.Label != "" {
		return s.Label
	}
	return s.ID
}

// CommandPreview 返回该 step 将执行命令的可读单行表示，供菜单栏实时进度显示"将执行内容"。
// shell 模式原样返回脚本串；命令模式以空格拼接 argv（仅用于展示，不参与执行）。
func (s Step) CommandPreview() string {
	if s.Shell != "" {
		return s.Shell
	}
	return strings.Join(s.Command, " ")
}

// Load 读取 recipe。文件不存在等同于没有来源的空 recipe（与 state.Load 一致）：
// 刚装好、还没添加来源时，status 与 config 照常工作，config add 会新建文件。
// 解析错误带行列号，菜单栏 app 原样显示给用户去改。
func Load(path string) (Recipe, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return Recipe{}, nil
	}
	if err != nil {
		return Recipe{}, fmt.Errorf("read recipe: %w", err)
	}
	var rec Recipe
	if err := toml.Unmarshal(data, &rec); err != nil {
		var de *toml.DecodeError
		if errors.As(err, &de) {
			row, col := de.Position()
			return Recipe{}, fmt.Errorf("parse recipe: 第 %d 行第 %d 列: %w", row, col, err)
		}
		return Recipe{}, fmt.Errorf("parse recipe: %w", err)
	}
	if err := rec.validate(); err != nil {
		return Recipe{}, err
	}
	return rec, nil
}

func (r Recipe) validate() error {
	seen := map[string]bool{}
	for i, s := range r.Steps {
		if s.ID == "" {
			return fmt.Errorf("step[%d]: 缺少 id", i)
		}
		if seen[s.ID] {
			return fmt.Errorf("step %q: id 重复", s.ID)
		}
		seen[s.ID] = true
		if s.Cadence.Std() <= 0 {
			return fmt.Errorf("step %q: cadence 必须为正", s.ID)
		}
		hasCmd := len(s.Command) > 0
		hasShell := s.Shell != ""
		if hasCmd == hasShell {
			return fmt.Errorf("step %q: command 与 shell 必须二选一", s.ID)
		}
	}
	return nil
}
