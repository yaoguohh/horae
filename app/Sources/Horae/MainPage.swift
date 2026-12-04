import AppKit
import SwiftUI

/// 主弹窗：头部一句总述，来源表（图标、名称、上次、下次最早），底栏是暂停或恢复、日志、设置。
/// 引擎没读出来源或还没有来源时，不画表头和来源表，头部按钮换成能解决它的那一步。
struct MainPage: View {
    @EnvironmentObject var store: Store
    let navigate: (Page) -> Void
    /// 进行中那一行的输出是否展开成最近几行。
    @State private var liveOpen = false

    var body: some View {
        let board = store.board()
        // 运行时每秒重算一次，已用时间跟着走；其余时候不刷新。
        if board.running != nil {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in page(store.board(now: ctx.date)) }
        } else {
            page(board)
        }
    }

    private func page(_ board: Board) -> some View {
        VStack(spacing: 0) {
            header(board)
            switch board.content {
            case .table:
                columns
                FittedScroll(maxHeight: Theme.Metric.listMaxHeight) {
                    VStack(spacing: 0) {
                        ForEach(board.sources) { source in
                            SourceRow(board: board, source: source, liveOpen: $liveOpen, navigate: navigate)
                        }
                    }
                    .padding(.vertical, Theme.Space.listVertical)
                    .padding(.horizontal, Theme.Space.listInset)
                }
            case let .unreadable(message), let .unusable(message):
                EngineMessage(text: message)
            case .loading, .missing, .empty:
                EmptyView()
            }
            MainFooter(board: board, navigate: navigate)
        }
    }

    private func header(_ board: Board) -> some View {
        let verdict = board.verdict(at: board.now)
        return HStack(spacing: Theme.Space.column) {
            BrandTile()
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                Text(verdict.title)
                    .font(Theme.Typeface.title)
                    .foregroundStyle(Theme.Palette.ink)
                // 读取中没有补充，标题与标志居中对齐。
                if !verdict.subtitle.isEmpty {
                    Text(verdict.subtitle)
                        .font(Theme.Typeface.caption)
                        .foregroundStyle(Theme.Palette.dim)
                        .monospacedDigit()
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help([verdict.title, verdict.subtitle, verdict.hint].compactMap { $0 }.joined(separator: "\n"))
            if let action = board.headerAction {
                // 提示挂在外层：置灰的按钮自己不响应悬停。
                HStack(spacing: 0) {
                    Button(action.title) { perform(action) }
                        .buttonStyle(ControlButtonStyle())
                        .disabled(!action.enabled)
                }
                .help(waitingHelp(action))
            }
        }
        .padding(.top, Theme.Space.headerTop)
        .padding(.bottom, Theme.Space.headerBottom)
        .padding(.horizontal, Theme.Space.edge)
    }

    private func perform(_ action: Board.HeaderAction) {
        switch action {
        case .installGuide: NSWorkspace.shared.open(Engine.installGuideURL)
        case .openRecipe: NSWorkspace.shared.open(Engine.recipeURL)
        case .addSource: navigate(.sources(focus: nil))
        case .runAll: store.runAll()
        case let .retry(ids, _): store.retry(ids)
        }
    }

    /// 按钮置灰时说明在等什么。
    private func waitingHelp(_ action: Board.HeaderAction) -> String {
        switch action {
        case .runAll(enabled: false): "这一轮结束后再更新"
        case let .retry(ids, _) where ids.isEmpty: "已在排队"
        default: ""
        }
    }

    /// 表头与行共用同一组列宽。
    private var columns: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.column) {
                Text("来源")
                    .padding(.leading, Theme.Metric.iconColumn + Theme.Space.column)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("上次").frame(width: Theme.Metric.lastColumn, alignment: .trailing)
                Text("下次最早").frame(width: Theme.Metric.nextColumn, alignment: .trailing)
            }
            .font(Theme.Typeface.caption)
            .foregroundStyle(Theme.Palette.dim)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.edge)
            .padding(.bottom, Theme.Space.columnsBottom)
            Hairline()
        }
    }
}

/// 引擎读不出来源或无法使用时的原因：等宽、可选中，和运行日志里展开的失败输出同一种底，左缘对齐头部文字。
private struct EngineMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Typeface.mono)
            .lineSpacing(Theme.Typeface.monoLineSpacing)
            .foregroundStyle(Theme.Palette.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Space.detailPadV)
            .padding(.horizontal, Theme.Space.detailPadH)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.detail, style: .continuous).fill(Theme.Palette.badTint)
            )
            .padding(.leading, Theme.Space.edge + Theme.Metric.tile + Theme.Space.column)
            .padding(.trailing, Theme.Space.edge)
            .padding(.bottom, Theme.Space.detailBottom)
    }
}

// MARK: - 来源行

/// 一个来源一行。成功、尚未运行、停用的行右侧是两列时间；进行中、排队、未成功的行右侧是带图形的状态，
/// 进行中和未成功多一行说明。悬停时两列时间的位置换成“更新”（未成功是“重试”，停用是“启用”）和“更多”。
private struct SourceRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var flyouts: FlyoutModel
    let board: Board
    let source: Source
    @Binding var liveOpen: Bool
    let navigate: (Page) -> Void
    @State private var hovered = false

    private var kind: SourceKind { board.kind(of: source) }
    private var menuOwner: String { "row:\(source.id)" }
    /// 进行中与排队没有行内操作：引擎不能取消命令，重复点更新也只会再排一次。
    private var hasActions: Bool { kind != .running && kind != .queued }
    /// 上一次在这一行点更新、重试、启用、停用没做成的原因；再点一次时清掉。
    private var problem: String? { hasActions ? board.problem(.source(source.id)) : nil }
    private var twoLine: Bool { kind == .running || kind == .unsuccessful || problem != nil }

    var body: some View {
        // “更多”菜单开着时，这一行保持悬停的样子。
        let active = hovered || flyouts.isOpen(menuOwner)
        HStack(alignment: twoLine ? .top : .center, spacing: Theme.Space.column) {
            SourceIconView(id: source.id, active: source.enabled)
            VStack(alignment: .leading, spacing: Theme.Space.detailLine) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.column) {
                    Text(source.label)
                        .font(Theme.Typeface.body)
                        .foregroundStyle(source.enabled ? Theme.Palette.ink : Theme.Palette.dim)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(source.label)
                    trailing
                        .opacity(hasActions && active ? 0 : 1)
                }
                detail
            }
        }
        .padding(.horizontal, Theme.Space.rowInset)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowBackground(active)
        .overlay(alignment: .topTrailing) {
            if hasActions, active {
                actions
                    .padding(.top, Theme.Space.actionsTop)
                    .padding(.trailing, Theme.Space.rowInset)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }

    // MARK: 右侧

    @ViewBuilder private var trailing: some View {
        switch kind {
        case .running:
            HStack(spacing: Theme.Space.statusGap) {
                RunningGlyph()
                Text("正在更新\u{3000}\(elapsed)")
            }
            .font(Theme.Typeface.captionMedium)
            .foregroundStyle(Theme.Palette.accent)
            .monospacedDigit()
            .fixedSize()
        case .queued:
            HStack(spacing: Theme.Space.statusGap) {
                QueuedGlyph()
                Text("排队中")
            }
            .font(Theme.Typeface.caption)
            .foregroundStyle(Theme.Palette.dim)
            .fixedSize()
        case .unsuccessful:
            HStack(spacing: Theme.Space.statusGap) {
                BadDot()
                Text(source.outcomeWord)
            }
            .font(Theme.Typeface.caption)
            .foregroundStyle(Theme.Palette.bad)
            .fixedSize()
        case .success, .never, .disabled:
            times
        }
    }

    private var times: some View {
        let earliest = board.earliest(of: source)
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Space.column) {
            Text(board.lastText(of: source))
                .frame(width: Theme.Metric.lastColumn, alignment: .trailing)
            Text(board.nextText(of: source))
                // 到期了还没跑，用正文色提醒；暂停期间不算。
                .foregroundStyle(earliest == .due ? Theme.Palette.ink : Theme.Palette.dim)
                .frame(width: Theme.Metric.nextColumn, alignment: .trailing)
                .help(isShifted(earliest) ? "因暂停顺延" : "")
        }
        .font(Theme.Typeface.caption)
        .foregroundStyle(Theme.Palette.dim)
        .monospacedDigit()
        .lineLimit(1)
    }

    private func isShifted(_ earliest: Earliest) -> Bool {
        if case .at(_, true) = earliest { return true }
        return false
    }

    private var elapsed: String {
        guard let start = board.running?.startedAt else { return "" }
        return Format.elapsed(from: start, to: board.now)
    }

    // MARK: 第二行

    @ViewBuilder private var detail: some View {
        if let problem {
            Text(problem)
                .font(Theme.Typeface.caption)
                .foregroundStyle(Theme.Palette.dim)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(problem)
        } else {
            statusDetail
        }
    }

    @ViewBuilder private var statusDetail: some View {
        switch kind {
        case .running:
            let lines = board.running?.lastLines ?? []
            Button { liveOpen.toggle() } label: {
                DetailLine(
                    text: liveOpen ? lines.joined(separator: "\n") : lines.last ?? "",
                    open: liveOpen, mono: true
                )
            }
            .buttonStyle(.plain)
            .help(liveOpen ? "收起实时输出" : "展开实时输出")
        case .unsuccessful:
            Button {
                navigate(.log(focus: board.failedEntry(of: source.id)?.id))
            } label: {
                DetailLine(text: board.failureLine(of: source), open: false, mono: false)
            }
            .buttonStyle(.plain)
            .help([board.reasonHelp(for: source), "查看输出"].compactMap { $0 }.joined(separator: "\n"))
        default:
            EmptyView()
        }
    }

    // MARK: 悬停操作

    private var actions: some View {
        HStack(spacing: Theme.Space.actionsGap) {
            if kind == .disabled {
                Button("启用") { store.setEnabled(source.id, true, from: .source(source.id)) }
            } else {
                let action = kind == .unsuccessful ? "重试" : "更新"
                Button(action) { store.run(source.id, action: action) }
                FlyoutButton(owner: menuOwner, items: menuItems) {
                    Icon.more.view(size: Theme.Metric.buttonIcon)
                }
                .buttonStyle(ControlButtonStyle(square: true))
                .help("更多")
            }
        }
        .buttonStyle(ControlButtonStyle())
    }

    private func menuItems() -> [FlyoutItem] {
        let id = source.id
        let entry = board.latestEntry(of: id)?.id
        return [
            FlyoutItem(title: "查看日志") { navigate(.log(focus: entry)) },
            FlyoutItem(title: "修改周期") { navigate(.sources(focus: id)) },
            FlyoutItem(title: "停用") { store.setEnabled(id, false, from: .source(id)) },
        ]
    }
}

/// 名称下面那一行说明：灰色小字，右端一个箭头。展开时显示全部行。
private struct DetailLine: View {
    let text: String
    let open: Bool
    let mono: Bool

    var body: some View {
        HStack(alignment: open ? .top : .center, spacing: Theme.Space.detailGap) {
            Text(text)
                .font(mono ? Theme.Typeface.mono : Theme.Typeface.caption)
                .monospacedDigit()
                .lineLimit(open ? nil : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: open)
                .frame(maxWidth: .infinity, alignment: .leading)
            (open ? Icon.chevronDown : Icon.chevronRight).view(size: Theme.Metric.smallChevron)
                .foregroundStyle(Theme.Palette.faint)
        }
        .foregroundStyle(Theme.Palette.dim)
        .contentShape(Rectangle())
    }
}

// MARK: - 底栏

/// 底栏：左边暂停自动更新（暂停后变成恢复，并写明暂停到何时），右边日志与设置。
private struct MainFooter: View {
    @EnvironmentObject var store: Store
    let board: Board
    let navigate: (Page) -> Void

    var body: some View {
        ToolbarFooter {
            // 没有来源表时暂停无从谈起，底栏只留日志与设置。
            if board.content != .table {
                EmptyView()
            } else if board.paused {
                Button { store.resume() } label: {
                    ToolbarLabel(icon: .play, text: "恢复自动更新", iconColor: Theme.Palette.accent)
                }
                .buttonStyle(ToolbarButtonStyle())
                Text(board.pauseNote)
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.dim)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                FlyoutButton(owner: "pause", placement: .above, items: pauseItems) {
                    ToolbarLabel(icon: .pause, text: "暂停自动更新", chevron: true)
                }
                .buttonStyle(ToolbarButtonStyle())
            }
            Spacer(minLength: Theme.Space.footerGap)
            Button { navigate(.log(focus: nil)) } label: { Icon.log.view(size: Theme.Metric.toolIcon) }
                .buttonStyle(IconButtonStyle())
                .help("运行日志")
            Button { navigate(.settings) } label: { Icon.gear.view(size: Theme.Metric.toolIcon) }
                .buttonStyle(IconButtonStyle())
                .help("设置")
        }
    }

    /// 暂停只拦自动调度，手动更新照常。时刻在点下菜单项时取。
    private func pauseItems() -> [FlyoutItem] {
        [
            FlyoutItem(title: "暂停 1 小时") { store.pause(until: Date().addingTimeInterval(3600)) },
            FlyoutItem(title: "暂停到今天结束") {
                if let end = Calendar.current.dateInterval(of: .day, for: Date())?.end { store.pause(until: end) }
            },
            FlyoutItem(title: "暂停直到手动恢复") { store.pause(until: nil) },
        ]
    }
}
