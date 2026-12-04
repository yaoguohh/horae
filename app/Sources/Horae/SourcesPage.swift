import AppKit
import SwiftUI

/// 管理来源里还能添加的预设，分两层：命令在这台 Mac 上找得到的（还没查到时不下结论，也算这层），
/// 和都没找到的。已添加的不再列出：配方或状态里有同一个 id，或者有来源的命令和预设相同
/// （照旧示例配好的来源 id 不同）。两层里都按 presets.json 的顺序。
struct PresetShelf {
    private(set) var available: [Preset] = []
    private(set) var missing: [Preset] = []

    init(presets: [Preset], sourceIDs: Set<String>, steps: [ConfigStep], located: [String: String?]?) {
        let ids = sourceIDs.union(steps.map(\.id))
        let commands = Set(steps.map { Self.normalized($0.commandText) })
        for preset in presets where !ids.contains(preset.id) && !commands.contains(Self.normalized(preset.shell)) {
            if let located, !preset.which.contains(where: { (located[$0] ?? nil) != nil }) {
                missing.append(preset)
            } else {
                available.append(preset)
            }
        }
    }

    /// 去掉首尾空白、连续空白压成一个：只是排版不同的同一条命令算相同。
    static func normalized(_ command: String) -> String {
        command.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// 管理来源：从设置进，返回回到设置。已添加的来源有命令预览、周期和开关；下面是可添加的预设，
/// 这台 Mac 上没找到命令的另列一组；底部可以打开 recipes.toml。移除来源在行的右键菜单里，确认一次后才删。
struct SourcesPage: View {
    @EnvironmentObject var store: Store
    /// 从来源表的“修改周期…”进来时，滚到并标出的来源。
    let focus: String?
    let navigate: (Page) -> Void
    /// 正在确认移除的来源。
    @State private var confirming: String?

    var body: some View {
        let board = store.board()
        let shelf = PresetShelf(presets: store.presets, sourceIDs: Set(board.sources.map(\.id)),
                                steps: Array(board.steps.values), located: store.located)
        VStack(spacing: 0) {
            SubpageHeader(title: "管理来源") { navigate(.settings) }
            ScrollViewReader { proxy in
                FittedScroll(maxHeight: Theme.Metric.pageMaxHeight) {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(text: board.sources.isEmpty ? "还没有来源，从下面的预设里添加" : "已添加\u{3000}关掉开关后，自动和手动都会跳过")
                        ForEach(board.sources) { source in
                            // 从“修改周期…”进来时，那一行在这一页上一直标着；刚添加的标一下再淡掉（出现时不动画）。
                            ManagedRow(board: board, source: source,
                                       highlighted: focus == source.id || store.justAdded == source.id, confirming: $confirming)
                            .animation(store.justAdded == nil ? .easeOut(duration: Theme.Motion.Duration.addedFade) : nil,
                                       value: store.justAdded)
                            .id(source.id)
                        }
                        if shelf.available.isEmpty, shelf.missing.isEmpty {
                            SectionLabel(text: "预设都已添加")
                        }
                        if !shelf.available.isEmpty {
                            SectionLabel(text: "可添加")
                            ForEach(shelf.available) { preset in
                                presetRow(preset, found: true, board: board)
                            }
                        }
                        if !shelf.missing.isEmpty {
                            SectionLabel(text: "这台 Mac 上没找到")
                            ForEach(shelf.missing) { preset in
                                presetRow(preset, found: false, board: board)
                            }
                        }
                    }
                    .padding(.top, Theme.Space.scrollTop)
                    .padding(.horizontal, Theme.Space.listInset)
                    .padding(.bottom, Theme.Space.scrollBottom)
                }
                .onAppear {
                    guard let focus else { return }
                    DispatchQueue.main.async { proxy.scrollTo(focus, anchor: .center) }
                }
                // 新行和标记在同一次更新里出现，等它排好版再滚过去。
                .onChange(of: store.justAdded) { _, added in
                    guard let added else { return }
                    DispatchQueue.main.async { proxy.scrollTo(added, anchor: .center) }
                }
            }
            ToolbarFooter {
                Button { NSWorkspace.shared.open(Engine.recipeURL) } label: {
                    ToolbarLabel(icon: .external, text: "在编辑器中打开 recipes.toml")
                }
                .buttonStyle(ToolbarButtonStyle())
                Spacer(minLength: 0)
            }
        }
    }

    private func presetRow(_ preset: Preset, found: Bool, board: Board) -> some View {
        PresetRow(
            preset: preset,
            found: found,
            adding: store.busy.contains(.preset(preset.id)),
            problem: board.problem(.preset(preset.id))
        ) { store.add(preset) }
    }
}

/// 已添加的来源：品牌图标、名称与命令预览、周期下拉、开关。停用时图标去色、名称变淡。
private struct ManagedRow: View {
    @EnvironmentObject var store: Store
    let board: Board
    let source: Source
    let highlighted: Bool
    @Binding var confirming: String?
    @State private var hovered = false

    private var step: ConfigStep? { board.steps[source.id] }
    private var command: String { step?.commandText ?? "" }

    var body: some View {
        let removing = confirming == source.id
        HStack(spacing: Theme.Space.column) {
            SourceIconView(id: source.id, active: source.enabled)
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                Text(source.label)
                    .font(Theme.Typeface.body)
                    .foregroundStyle(source.enabled ? Theme.Palette.ink : Theme.Palette.dim)
                    .help(source.label)
                secondLine(removing: removing)
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            if removing {
                HStack(spacing: Theme.Space.actionsGap) {
                    Button("取消") { confirming = nil }
                    Button("移除") {
                        confirming = nil
                        store.remove(source.id)
                    }
                }
                .buttonStyle(ControlButtonStyle())
            } else {
                cadence
                Toggle("启用", isOn: Binding(get: { source.enabled }, set: { store.setEnabled(source.id, $0, from: .managed(source.id)) }))
                    .toggleStyle(PaneSwitchStyle())
                    .labelsHidden()
                    .help(source.enabled ? "已启用" : "已停用：自动和手动都会跳过")
            }
        }
        .padding(.horizontal, Theme.Space.rowInset)
        .padding(.vertical, Theme.Space.rowVertical)
        .contentShape(Rectangle())
        .rowBackground(hovered || highlighted)
        .onHover { hovered = $0 }
        .contextMenu {
            Button("移除此来源…") { confirming = source.id }
        }
    }

    /// 名称下面一行：确认移除时说会删掉什么；上次修改周期、移除、启停没做成时写原因；平时是命令预览。
    @ViewBuilder private func secondLine(removing: Bool) -> some View {
        if removing {
            Text("命令和周期会从 recipes.toml 里一起删掉")
                .font(Theme.Typeface.caption)
                .foregroundStyle(Theme.Palette.dim)
        } else if let problem = board.problem(.managed(source.id)) {
            Text(problem)
                .font(Theme.Typeface.caption)
                .foregroundStyle(Theme.Palette.dim)
                .help(problem)
        } else {
            Text(command)
                .font(Theme.Typeface.mono)
                .foregroundStyle(Theme.Palette.dim)
                .help(command)
        }
    }

    /// 周期：常用档位里选；组合周期（如 1h30m）只读，改要去 recipes.toml。
    @ViewBuilder private var cadence: some View {
        if let text = step?.cadence {
            if let current = Cadence(text) {
                FlyoutButton(owner: "cadence:\(source.id)", items: { cadenceItems(current) }) {
                    PillLabel(text: current.sentence)
                }
                .buttonStyle(.plain)
                .help("周期")
            } else {
                PillLabel(text: text, choosable: false)
                    .help("组合周期请在 recipes.toml 里修改")
            }
        }
    }

    private func cadenceItems(_ current: Cadence) -> [FlyoutItem] {
        var choices = Cadence.choices
        if !choices.contains(current) {
            choices.append(current)
            choices.sort { $0.interval < $1.interval }
        }
        let id = source.id
        return choices.map { choice in
            FlyoutItem(title: choice.sentence, checked: choice == current) { store.setCadence(id, choice) }
        }
    }
}

/// 可添加的预设：品牌图标、名称与“周期 · 说明”、添加按钮。这台 Mac 上没找到命令时图标去色，
/// 第二行写“找不到 pipx”，仍然可以添加。添加没成功时按钮恢复，第二行换成原因。
private struct PresetRow: View {
    let preset: Preset
    let found: Bool
    let adding: Bool
    let problem: String?
    let add: () -> Void

    /// “每天 · 更新 brew 装的命令行工具”。
    private var summary: String { "\(Cadence(preset.cadence)?.sentence ?? preset.cadence) · \(preset.detail)" }

    private var secondLine: String { problem ?? (found ? summary : preset.missingNote) }

    var body: some View {
        HStack(spacing: Theme.Space.column) {
            SourceIconView(id: preset.id, active: found)
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                Text(preset.label)
                    .font(Theme.Typeface.body)
                    .foregroundStyle(Theme.Palette.ink)
                Text(secondLine)
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.dim)
                    .monospacedDigit()
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(([preset.label, secondLine] + (secondLine == summary ? [] : [summary])).joined(separator: "\n"))
            Button(adding ? "添加中" : "添加", action: add)
                .buttonStyle(ControlButtonStyle())
                .disabled(adding)
        }
        .padding(.horizontal, Theme.Space.rowInset)
        .padding(.vertical, Theme.Space.rowVertical)
        .hoverHighlight()
    }
}
