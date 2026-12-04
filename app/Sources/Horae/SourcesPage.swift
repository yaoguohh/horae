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

    var isEmpty: Bool { available.isEmpty && missing.isEmpty }

    /// 收成一行时的第二行：“7 项可添加，1 项在这台 Mac 上没找到”。
    var summary: String {
        var parts: [String] = []
        if !available.isEmpty { parts.append("\(available.count) 项可添加") }
        if !missing.isEmpty { parts.append("\(missing.count) 项在这台 Mac 上没找到") }
        return parts.joined(separator: "，")
    }

    /// 去掉首尾空白、连续空白压成一个：只是排版不同的同一条命令算相同。末尾的 || true 只管失败算不算数
    /// （预设用 allow_failure 表达），不改变更新的是什么，也去掉。
    static func normalized(_ command: String) -> String {
        var words = command.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.suffix(2) == ["||", "true"] { words.removeLast(2) }
        return words.joined(separator: " ")
    }
}

/// 管理来源：从设置或来源行的“修改周期”进，返回回到来的那一页。已添加的来源有命令预览、周期和开关；下面是可添加的预设，
/// 这台 Mac 上没找到命令的另列一组；底部可以打开 recipes.toml。移除来源在行悬停时出现的“更多”里，确认一次后才删。
/// 来源配好以后这一页主要用来改周期和开关，预设收成一行“从预设添加”，点开在原地展开；没有来源时直接列出。
/// 引擎没读出来源时和主弹窗一样：读取中不下结论，只说正在读取；引擎有问题时说是什么问题，不列预设
/// （添加也做不成），找不到引擎或引擎无法使用时底部换成安装说明。
struct SourcesPage: View {
    @EnvironmentObject var store: Store
    /// 从来源行的“修改周期”进来时，滚到并标出的来源。
    let focus: String?
    let back: () -> Void
    /// 正在确认移除的来源。
    @State private var confirming: String?
    /// 有来源时，预设是否展开着。
    @State private var presetsOpen = false

    var body: some View {
        let board = store.board()
        let shelf = PresetShelf(presets: store.presets, sourceIDs: Set(board.sources.map(\.id)),
                                steps: Array(board.steps.values), located: store.located)
        VStack(spacing: 0) {
            SubpageHeader(title: "管理来源", back: back)
            ScrollViewReader { proxy in
                FittedScroll(maxHeight: Theme.Metric.pageMaxHeight) {
                    VStack(alignment: .leading, spacing: 0) {
                        if let empty = board.sourcesEmpty {
                            EmptyNote(text: empty)
                        }
                        if board.content == .table {
                            SectionLabel("已添加", note: "关掉开关后，自动和手动都会跳过")
                            ForEach(board.sources) { source in
                                // 从“修改周期”进来时，那一行在这一页上一直标着；刚添加的标一下再淡掉（出现时不动画）。
                                ManagedRow(board: board, source: source,
                                           highlighted: focus == source.id || store.justAdded == source.id, confirming: $confirming)
                                .animation(store.justAdded == nil ? Theme.Motion.addedFadeOut : nil, value: store.justAdded)
                                .id(source.id)
                            }
                        }
                        if board.offersPresets {
                            if shelf.isEmpty {
                                SectionLabel("可添加", note: "预设都已添加")
                            } else if board.content == .table {
                                PresetDisclosure(summary: shelf.summary, open: $presetsOpen)
                            }
                            if board.content == .empty || presetsOpen {
                                presetSections(shelf, board: board)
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
                // 从空着加上第一个来源时预设留在展开的样子，接着加不用再点开。
                .onChange(of: board.content) { before, now in
                    if before == .empty, now == .table { presetsOpen = true }
                }
            }
            ToolbarFooter {
                // 找不到引擎或引擎无法使用时，这一页能推进的一步和主弹窗头部一样是安装说明。
                if board.headerAction == .installGuide {
                    Button { NSWorkspace.shared.open(Engine.installGuideURL) } label: {
                        ToolbarLabel(icon: .external, text: "安装说明")
                    }
                    .buttonStyle(ToolbarButtonStyle())
                } else {
                    Button { NSWorkspace.shared.open(Engine.recipeURL) } label: {
                        ToolbarLabel(icon: .external, text: "在编辑器中打开 recipes.toml")
                    }
                    .buttonStyle(ToolbarButtonStyle())
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private func presetSections(_ shelf: PresetShelf, board: Board) -> some View {
        if !shelf.available.isEmpty {
            SectionLabel("可添加")
            ForEach(shelf.available) { preset in
                presetRow(preset, found: true, board: board)
            }
        }
        if !shelf.missing.isEmpty {
            SectionLabel("这台 Mac 上没找到")
            ForEach(shelf.missing) { preset in
                presetRow(preset, found: false, board: board)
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
/// 悬停时周期左边出现“更多”，里面是“移除…”，和来源表的行一样是自绘的弹出菜单（不用右键菜单：系统菜单的高亮是
/// 实心蓝，界面上也看不见入口）。“更多”出现时命令预览让出位置、多截一点，周期和开关不动；全文在悬停提示里。
private struct ManagedRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var flyouts: FlyoutModel
    let board: Board
    let source: Source
    let highlighted: Bool
    @Binding var confirming: String?
    @State private var hovered = false

    private var step: ConfigStep? { board.steps[source.id] }
    private var command: String { step?.commandText ?? "" }
    private var menuOwner: String { "managed:\(source.id)" }

    var body: some View {
        let removing = confirming == source.id
        // “更多”菜单开着时，这一行保持悬停的样子。
        let active = hovered || flyouts.isOpen(menuOwner)
        HStack(spacing: Theme.Space.column) {
            SourceIconView(id: source.id, active: source.enabled)
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                Text(source.label)
                    .font(Theme.Typeface.body)
                    .foregroundStyle(source.enabled ? Theme.Palette.ink : Theme.Palette.dim)
                    .help(source.label)
                    // 悬停才出现的“更多”读屏用不了：“移除…”挂在名称上，读屏的操作菜单里选得到。
                    .accessibilityActions {
                        if !removing {
                            ForEach(menuItems().indices, id: \.self) { i in
                                let item = menuItems()[i]
                                Button(item.title, action: item.action)
                            }
                        }
                    }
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
                if active {
                    FlyoutButton(owner: menuOwner, items: menuItems) {
                        Icon.more.view(size: Theme.Metric.buttonIcon)
                    }
                    .buttonStyle(ControlButtonStyle(kind: .square))
                    .help("更多")
                    .accessibilityLabel("更多")
                }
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
        .rowBackground(active || highlighted)
        .onHover { hovered = $0 }
        .scrollStop()
    }

    private func menuItems() -> [FlyoutItem] {
        let id = source.id
        return [FlyoutItem(title: "移除…") { confirming = id }]
    }

    /// 名称下面一行：确认移除时说会删掉什么；上次修改周期、移除、启停没做成时写原因；平时是命令预览。
    /// 确认的那句要在“取消”“移除”旁边整句放得下，“删掉”不能被截掉，也不靠悬停提示补全。
    @ViewBuilder private func secondLine(removing: Bool) -> some View {
        if removing {
            Text("从 recipes.toml 里删掉这个来源")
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

    /// 周期：常用档位里选；组合周期（如 1h30m）只读，改要去 recipes.toml。各行的下拉按档位里最宽的那个定宽，成一列。
    @ViewBuilder private var cadence: some View {
        let column = Cadence.choices.map(\.sentence)
        if let text = step?.cadence {
            if let current = Cadence(text) {
                FlyoutButton(owner: "cadence:\(source.id)", items: { cadenceItems(current) }) {
                    PillLabel(text: current.sentence, among: column)
                }
                .buttonStyle(ControlButtonStyle(kind: .pill))
                .help("周期")
            } else {
                FixedPill(text: text, among: column)
                    .help("组合周期请在 recipes.toml 里修改")
            }
        }
    }

    private func cadenceItems(_ current: Cadence) -> [FlyoutItem] {
        let id = source.id
        return Cadence.choices(including: current).map { choice in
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
            Button(action: add) { SteadyText(adding ? "添加中" : "添加", among: ["添加", "添加中"]) }
                .buttonStyle(ControlButtonStyle())
                .disabled(adding)
        }
        .padding(.horizontal, Theme.Space.rowInset)
        .padding(.vertical, Theme.Space.rowVertical)
        .scrollStop()
    }
}

/// 已有来源时，可添加的预设收在这一行里：第二行说还剩多少，点开在原地展开，再点收起。
private struct PresetDisclosure: View {
    let summary: String
    @Binding var open: Bool

    var body: some View {
        Button { open.toggle() } label: {
            IconRow(icon: .plus, title: "从预设添加", detail: summary) {
                (open ? Icon.chevronDown : Icon.chevronRight).view(size: Theme.Metric.rowChevron)
                    .foregroundStyle(Theme.Palette.faint)
            }
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityValue(open ? "已展开" : "已收起")
        .scrollStop()
    }
}
