import Foundation
@testable import Horae
import Testing

func preset(_ id: String, which: [String]? = nil, shell: String? = nil) -> Preset {
    Preset(id: id, label: id, detail: "", which: which ?? [id], cadence: "1d", shell: shell ?? "\(id) upgrade")
}

func step(_ id: String, shell: String? = nil, command: [String]? = nil) -> ConfigStep {
    ConfigStep(id: id, label: nil, cadence: "1d", command: command, shell: shell, timeout: nil, env: nil, enabled: nil)
}

struct PresetShelfTests {
    @Test func hidesPresetsAlreadyInTheRecipeOrStatus() {
        let shelf = PresetShelf(presets: [preset("a"), preset("b"), preset("c")],
                                sourceIDs: ["a"], steps: [step("b", shell: "something else")], located: nil)
        #expect(shelf.available.map(\.id) == ["c"])
    }

    // 照旧示例配好的来源 id 不同，命令相同（空白不计）也算已添加。
    @Test func hidesPresetsWhoseCommandIsAlreadyAdded() {
        let presets = [
            preset("homebrew-cask", shell: "brew upgrade --cask || true"),
            preset("pipx-upgrade-all", shell: "pipx upgrade-all"),
            preset("npm-globals-ncu", shell: "npm update -g"),
        ]
        let steps = [step("brew-cask", shell: "  brew upgrade  --cask\n|| true "), step("pipx", command: ["pipx", "upgrade-all"])]
        let shelf = PresetShelf(presets: presets, sourceIDs: ["brew-cask", "pipx"], steps: steps, located: nil)
        #expect(shelf.available.map(\.id) == ["npm-globals-ncu"])
        #expect(shelf.missing.isEmpty)
    }

    // 已添加看更新的是什么：末尾的 || true 只管失败算不算数（预设改用 allow_failure），比较时不看它。
    // 照旧示例配好、命令末尾还写着 || true 的来源，不再当成新预设推荐。
    @Test func trailingOrTrueDoesNotMakeAnotherCommand() {
        let presets = [preset("homebrew-cask", shell: "brew upgrade --cask"), preset("tldr", shell: "tldr --update || true")]
        let steps = [step("brew-cask", shell: "brew upgrade --cask ||  true"), step("t", shell: "tldr --update")]
        let shelf = PresetShelf(presets: presets, sourceIDs: [], steps: steps, located: nil)
        #expect(shelf.available.isEmpty)
        // 只有中间的 || true 是命令本身的一部分。
        let middle = PresetShelf(presets: [preset("a", shell: "a || true; b")], sourceIDs: [], steps: [step("x", shell: "a; b")], located: nil)
        #expect(middle.available.map(\.id) == ["a"])
    }

    @Test func presetsWithNoCommandFoundAreMissing() {
        let presets = [preset("brew"), preset("rustup", which: ["rustup", "$HOME/.cargo/bin/rustup"]), preset("pipx")]
        let located: [String: String?] = [
            "brew": "/opt/homebrew/bin/brew", "rustup": nil, "$HOME/.cargo/bin/rustup": "/tmp/h/.cargo/bin/rustup", "pipx": nil,
        ]
        let shelf = PresetShelf(presets: presets, sourceIDs: [], steps: [], located: located)
        #expect(shelf.available.map(\.id) == ["brew", "rustup"])
        #expect(shelf.missing.map(\.id) == ["pipx"])
    }

    // 还没查到或引擎查不了：不下结论，按数据里的顺序全部列为可添加。
    @Test func unknownLocationsClaimNothing() {
        let shelf = PresetShelf(presets: [preset("b"), preset("a")], sourceIDs: [], steps: [], located: nil)
        #expect(shelf.available.map(\.id) == ["b", "a"])
        #expect(shelf.missing.isEmpty)
    }

    // 已有来源时预设收成一行，第二行说还剩多少：可添加的、这台 Mac 上没找到的分开数。
    @Test func summaryCountsWhatIsLeft() {
        let located: [String: String?] = ["a": "/bin/a", "b": "/bin/b", "c": nil]
        let both = PresetShelf(presets: [preset("a"), preset("b"), preset("c")], sourceIDs: [], steps: [], located: located)
        #expect(both.summary == "2 项可添加，1 项在这台 Mac 上没找到")
        let onlyMissing = PresetShelf(presets: [preset("a"), preset("c")], sourceIDs: ["a"], steps: [], located: located)
        #expect(onlyMissing.summary == "1 项在这台 Mac 上没找到")
        let none = PresetShelf(presets: [preset("a")], sourceIDs: ["a"], steps: [], located: located)
        #expect(none.isEmpty)
        #expect(!both.isEmpty)
    }

    @Test func missingPresetNamesItsCommand() {
        let p = preset("cargo-install-update", which: ["cargo-install-update", "$HOME/.cargo/bin/cargo-install-update"])
        #expect(p.missingNote == "找不到 cargo-install-update")
    }

    @Test func commandTextJoinsArgv() {
        #expect(step("pipx", command: ["pipx", "upgrade-all"]).commandText == "pipx upgrade-all")
        #expect(step("brew", shell: "brew upgrade").commandText == "brew upgrade")
    }

    @Test func bundledPresetsDecode() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../presets.json")
        let presets = try #require(Engine.presets(from: Data(contentsOf: url)))
        #expect(presets.count == 13)
        // 键和 recipes.toml、config JSON 同名（allow_failure）。
        #expect(presets.first { $0.id == "homebrew-cask" }?.allowFailure == true)
        #expect(presets.first { $0.id == "homebrew-formula" }?.allowFailure == nil)
    }

    // 添加预设时原样交给 config add：容忍失败跟着写进配方。
    @Test func addingAPresetKeepsAllowFailure() {
        var cask = preset("homebrew-cask", shell: "brew upgrade --cask")
        cask.allowFailure = true
        let added = ConfigStep(adding: cask)
        #expect(added.id == "homebrew-cask" && added.shell == "brew upgrade --cask" && added.cadence == "1d")
        #expect(added.allowFailure == true)
        #expect(ConfigStep(adding: preset("pipx")).allowFailure == nil)
    }
}

struct CommandLocationTests {
    // 命令名原样做键（不按 snake_case 改写），找不到的是 null。
    @Test func locationsKeepNamesAndNulls() {
        let data = Data(#"{"brew": "/opt/homebrew/bin/brew", "$HOME/.cargo/bin/cargo_x": null}"#.utf8)
        #expect(Engine.locations(from: data) == ["brew": "/opt/homebrew/bin/brew", "$HOME/.cargo/bin/cargo_x": nil])
    }
}
