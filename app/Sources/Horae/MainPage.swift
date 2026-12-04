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
        // 运行时每秒重算一次，已用时间跟着走；其余时候停着。运行与否都包在同一个 TimelineView 里，
        // 各行的身份不变，跑完那一下行尾才接得上过渡（RunShift）。
        TimelineView(.animation(minimumInterval: 1, paused: board.running == nil)) { ctx in
            page(board.running == nil ? board : store.board(now: ctx.date))
        }
    }

    private func page(_ board: Board) -> some View {
        VStack(spacing: 0) {
            MainHeader(board: board, perform: perform)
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
            case let .unreadable(message):
                EngineMessage(text: message, quoted: true)
            case let .unusable(message):
                EngineMessage(text: message, quoted: false)
            case .loading, .missing, .empty:
                EmptyView()
            }
            MainFooter(board: board, navigate: navigate)
        }
    }

    private func perform(_ action: Board.HeaderAction) {
        switch action {
        case .installGuide: NSWorkspace.shared.open(Engine.installGuideURL)
        case .openRecipe: NSWorkspace.shared.open(Engine.recipeURL)
        case .addSource: navigate(.sources(focus: nil))
        case .openLoginItems: BackgroundTask.openSettings()
        case .runAll: store.runAll()
        case let .retry(ids, _): store.retry(ids)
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

/// 主弹窗头部：标志、一句总述和一行补充，右边是当下能推进一步的按钮。按钮做什么由主弹窗给（perform）。
struct MainHeader: View {
    let board: Board
    let perform: (Board.HeaderAction) -> Void

    var body: some View {
        let verdict = board.verdict(at: board.now)
        HStack(spacing: Theme.Space.column) {
            BrandTile()
            // 一轮开始或结束时总述交叉淡化；动画只挂在文字上，只换字，不带动高度。
            let running = board.running != nil
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                // 读取中没有补充，标题与标志同一行，按笔画中线对着标志；有补充时标志对着两行整体，不挪。
                Text(verdict.title)
                    .font(Theme.Typeface.title)
                    .foregroundStyle(Theme.Palette.ink)
                    .lineLimit(1)
                    .inkCentered(verdict.title, face: Theme.Typeface.Face.title, active: verdict.subtitle.isEmpty)
                    .contentTransition(.opacity)
                    .animation(Theme.Motion.swapFade, value: running)
                // 动作没做成的原因常常一行放不下，补充最多折成两行。
                if !verdict.subtitle.isEmpty {
                    Text(verdict.subtitle)
                        .font(Theme.Typeface.caption)
                        .foregroundStyle(Theme.Palette.dim)
                        .monospacedDigit()
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .animation(Theme.Motion.swapFade, value: running)
                }
            }
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help([verdict.title, verdict.subtitle, verdict.hint].compactMap { $0 }.joined(separator: "\n"))
            if let action = board.headerAction {
                // 提示挂在外层：置灰的按钮自己不响应悬停。
                HStack(spacing: 0) {
                    Button(action.title) { perform(action) }
                        .buttonStyle(ControlButtonStyle())
                        .disabled(!action.enabled)
                        .keyboardShortcut(action.runsSources ? KeyboardShortcut("r", modifiers: .command) : nil)
                }
                .help(waitingHelp(action))
            }
        }
        .padding(.top, Theme.Space.headerTop)
        .padding(.bottom, Theme.Space.headerBottom)
        .padding(.horizontal, Theme.Space.edge)
    }

    /// 按钮置灰时说明在等什么。
    private func waitingHelp(_ action: Board.HeaderAction) -> String {
        switch action {
        case .runAll(enabled: false): "这一轮结束后再更新"
        case let .retry(ids, _) where ids.isEmpty: "已在排队"
        default: ""
        }
    }
}

/// 引擎读不出来源或无法使用时的原因，和运行日志里展开的失败输出同一种底，左缘对齐头部文字。
/// quoted 是引擎的原话（读取来源失败），用等宽字原样给出、可选中；否则是 app 自己的话，用常规字体。
private struct EngineMessage: View {
    let text: String
    let quoted: Bool

    var body: some View {
        Group {
            if quoted {
                OutputText(text: text)
            } else {
                Text(text)
                    .font(Theme.Typeface.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(Theme.Palette.ink)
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

/// 行尾在运行开始、结束时的过渡，按开始后过了多久算每一帧（纯函数）。
/// 跑完且成功：蓝弧先从四分之一顺时针补成整圈（settle），再让整圈和用时淡出、上次与下次最早淡入（swap）。
/// 跑完未成功（或停用、中断）：不补圈，转圈淡出、结果淡入（swap）。下一项开始：原来的淡出、转圈淡入（appear）。
/// 淡出、淡入各占一半，前后接上，两套字不叠在同一处。减弱动态效果时不补圈（运行图形本来就是静止的点），
/// 只淡出淡入。其余切换直接换，没有过渡。
struct RunShift: Equatable {
    struct Frame: Equatable {
        /// 换走的那一套用的蓝弧扫过几分之几圈。
        var sweep: Double
        /// 换走的那一套（跑完时是运行，开始时是原来的状态）的不透明度。
        var outgoing: Double
        /// 换过来的那一套的不透明度。
        var incoming: Double
    }

    let from: SourceKind
    let start: Date
    /// 跑完那一刻转圈停在的角度。
    let angle: Angle
    /// 成功且没减弱动态效果时先补圈。
    private let closesRing: Bool
    /// 交叉淡化用多久。
    private let fade: TimeInterval

    init?(from: SourceKind, to: SourceKind, reduceMotion: Bool, start: Date) {
        switch (from, to) {
        case (.running, .running):
            return nil
        case (.running, _):
            closesRing = to == .success && !reduceMotion
            fade = Theme.Motion.Duration.swap
        case (_, .running):
            closesRing = false
            fade = Theme.Motion.Duration.appear
        default:
            return nil
        }
        self.from = from
        self.start = start
        angle = StatusGlyph.spinAngle(at: start)
    }

    var duration: TimeInterval { (closesRing ? Theme.Motion.Duration.settle : 0) + fade }

    func frame(at date: Date) -> Frame {
        var t = date.timeIntervalSince(start)
        var sweep = StatusGlyph.runningSweep
        if closesRing {
            let settle = Theme.Motion.Duration.settle
            sweep += (1 - sweep) * Theme.Motion.easeOut(t / settle)
            t -= settle
        }
        let u = t / fade
        return Frame(sweep: sweep, outgoing: 1 - Theme.Motion.easeIn(2 * u), incoming: Theme.Motion.easeOut(2 * u - 1))
    }
}

/// 一个来源一行。成功、尚未运行、停用的行右侧是两列时间；进行中、排队、未成功的行右侧是带图形的状态，
/// 进行中和未成功多一行说明。悬停时两列时间的位置换成“更新”（未成功是“重试”，停用是“启用”）和“更多”。
struct SourceRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var flyouts: FlyoutModel
    let board: Board
    let source: Source
    @Binding var liveOpen: Bool
    let navigate: (Page) -> Void
    @State private var hovered = false
    /// 行尾正在过渡（运行开始或结束），过完清掉。
    @State private var shift: RunShift?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var kind: SourceKind { board.kind(of: source) }
    private var menuOwner: String { "row:\(source.id)" }
    /// 进行中与排队没有行内操作：引擎不能取消命令，重复点更新也只会再排一次。
    private var hasActions: Bool { kind != .running && kind != .queued }
    /// 上一次在这一行点更新、重试、启用、停用没做成的原因；再点一次时清掉。
    private var problem: String? { hasActions ? board.problem(.source(source.id)) : nil }
    private var twoLine: Bool { kind == .running || kind == .unsuccessful || problem != nil }
    /// 两行的行里图标贴着第一行的顶，比第一行（13 号字的框）高：往上挪半个差值，中线对到第一行的中线上。
    /// 差值是整点，挪的是整设备像素；用 offset 不改排版，行高仍是 44。单行的行本来就居中。
    private var iconShift: CGFloat {
        twoLine ? (Ink.boxHeight(of: Theme.Typeface.Face.body) - Theme.Metric.iconColumn) / 2 : 0
    }

    var body: some View {
        // “更多”菜单开着时，这一行保持悬停的样子。
        let active = hovered || flyouts.isOpen(menuOwner)
        HStack(alignment: twoLine ? .top : .center, spacing: Theme.Space.column) {
            SourceIconView(id: source.id, active: source.enabled)
                .offset(y: iconShift)
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                // 第一行里名称与右侧的时间或状态分在两端，各自按笔画中线对着图标的中线（同行居中），不共用基线：
                // 11 号字和 13 号字同一条基线时，笔画中线要低 0.7 点。
                HStack(alignment: .center, spacing: Theme.Space.column) {
                    Text(source.label)
                        .font(Theme.Typeface.body)
                        .foregroundStyle(source.enabled ? Theme.Palette.ink : Theme.Palette.dim)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .inkCentered(source.label, face: Theme.Typeface.Face.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(source.label)
                        // 悬停才出现的按钮，读屏和键盘用不了：同样的几个操作挂在名称上，读屏的操作菜单里选得到。
                        .accessibilityActions {
                            if hasActions {
                                Button(primaryTitle, action: primary)
                                ForEach(menuItems().indices, id: \.self) { i in
                                    let item = menuItems()[i]
                                    Button(item.title, action: item.action)
                                }
                            }
                        }
                    trailingArea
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
        .onChange(of: kind) { old, new in
            guard let next = RunShift(from: old, to: new, reduceMotion: reduceMotion, start: Date()) else {
                shift = nil
                return
            }
            shift = next
            Task {
                try? await Task.sleep(for: .seconds(next.duration))
                if shift == next { shift = nil }
            }
        }
        .scrollStop()
    }

    // MARK: 右侧

    /// 过渡中两套放在同一处，各按这一帧的不透明度画；第二行不做过渡，跟着状态直接换，行高一次到位。
    @ViewBuilder private var trailingArea: some View {
        if let shift {
            TimelineView(.animation) { ctx in
                let frame = shift.frame(at: ctx.date)
                ZStack(alignment: .trailing) {
                    trailing(shift.from, stopped: RunningGlyph.Stop(angle: shift.angle, sweep: frame.sweep))
                        .opacity(frame.outgoing)
                    trailing(kind).opacity(frame.incoming)
                }
            }
        } else {
            trailing(kind)
        }
    }

    /// stopped：跑完正在收尾的那一套，转圈停住、用时取引擎记下的这一次时长。
    @ViewBuilder private func trailing(_ kind: SourceKind, stopped: RunningGlyph.Stop? = nil) -> some View {
        switch kind {
        case .running:
            // 头部已经写了“正在更新 某某”，行尾只留转圈和已用时间。
            let elapsed = stopped == nil ? elapsed : Format.duration(source.lastDuration ?? "")
            HStack(spacing: Theme.Space.statusGap) {
                RunningGlyph(stopped: stopped)
                Text(elapsed).inkCentered(elapsed, face: Theme.Typeface.Face.captionMedium)
            }
            .font(Theme.Typeface.captionMedium)
            .foregroundStyle(Theme.Palette.accent)
            .monospacedDigit()
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Format.adjoin("正在更新，已用", elapsed))
        case .queued:
            HStack(spacing: Theme.Space.statusGap) {
                QueuedGlyph()
                Text("排队中").inkCentered("排队中", face: Theme.Typeface.Face.caption)
            }
            .font(Theme.Typeface.caption)
            .foregroundStyle(Theme.Palette.dim)
            .fixedSize()
        case .unsuccessful:
            HStack(spacing: Theme.Space.statusGap) {
                BadDot()
                Text(source.outcomeWord).inkCentered(source.outcomeWord, face: Theme.Typeface.Face.caption)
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
        let last = board.lastText(of: source), next = board.nextText(of: source)
        // 两列时间挨着，共用一条基线，按两段合起来的字判定上移：各自判定时“明天 10:00”会比“13:00”高一个像素。
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Space.column) {
            Text(last)
                .frame(width: Theme.Metric.lastColumn, alignment: .trailing)
            Text(next)
                // 到期了还没跑，用正文色提醒；暂停期间不算。
                .foregroundStyle(earliest == .due ? Theme.Palette.ink : Theme.Palette.dim)
                .frame(width: Theme.Metric.nextColumn, alignment: .trailing)
                .help(isShifted(earliest) ? "因暂停顺延" : "")
        }
        .font(Theme.Typeface.caption)
        .foregroundStyle(Theme.Palette.dim)
        .monospacedDigit()
        .lineLimit(1)
        .inkCentered("\(last) \(next)", face: Theme.Typeface.Face.caption)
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
                DetailLine(open: liveOpen) {
                    if liveOpen {
                        OutputText(text: lines.joined(separator: "\n"), selectable: false)
                    } else {
                        Text(lines.last ?? "")
                            .font(Theme.Typeface.mono)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(liveOpen ? "收起实时输出" : "展开实时输出")
        case .unsuccessful:
            Button {
                navigate(.log(focus: board.failedEntry(of: source.id)?.id))
            } label: {
                DetailLine(open: false) { FailureText(line: board.failureLine(of: source)) }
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
            Button(primaryTitle, action: primary)
            if kind != .disabled {
                FlyoutButton(owner: menuOwner, items: menuItems) {
                    Icon.more.view(size: Theme.Metric.buttonIcon)
                }
                .buttonStyle(ControlButtonStyle(kind: .square))
                .help("更多")
                .accessibilityLabel("更多")
            }
        }
        .buttonStyle(ControlButtonStyle())
    }

    /// 悬停时的第一个按钮：停用的行是“启用”，未成功是“重试”，其余是“更新”。
    private var primaryTitle: String {
        switch kind {
        case .disabled: "启用"
        case .unsuccessful: "重试"
        default: "更新"
        }
    }

    private func primary() {
        if kind == .disabled {
            store.setEnabled(source.id, true, from: .source(source.id))
        } else {
            store.run(source.id, action: primaryTitle)
        }
    }

    /// “更多”里的几项；停用的行没有“更多”。不放“查看日志”：未成功的行点第二行就进日志，成功的记录在日志里
    /// 也只有时刻和时长，“上次”一列已经写了。
    private func menuItems() -> [FlyoutItem] {
        guard kind != .disabled else { return [] }
        let id = source.id
        return [
            FlyoutItem(title: "修改周期") { navigate(.sources(focus: id)) },
            FlyoutItem(title: "停用") { store.setEnabled(id, false, from: .source(id)) },
        ]
    }
}

/// 名称下面那一行说明：灰色小字，右端一个箭头，展开时箭头朝下。
private struct DetailLine<Content: View>: View {
    let open: Bool
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: open ? .top : .center, spacing: Theme.Space.detailGap) {
            content
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
            (open ? Icon.chevronDown : Icon.chevronRight).view(size: Theme.Metric.smallChevron)
                .foregroundStyle(Theme.Palette.faint)
        }
        .foregroundStyle(Theme.Palette.dim)
        .contentShape(Rectangle())
    }
}

/// 未成功行的说明（规则见 FailureLine）：放得下就全写；放不下时整段省掉时刻，原因和重试时刻留下；
/// 仍放不下时只截原因，重试时刻那一段不截。
private struct FailureText: View {
    let line: FailureLine

    var body: some View {
        let narrower = line.narrower
        ViewThatFits(in: .horizontal) {
            Text(line.text).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(narrower.reason)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let retry = narrower.retry {
                    Text(FailureLine.separator + retry).fixedSize()
                }
            }
        }
        .font(Theme.Typeface.caption)
    }
}

// MARK: - 底栏

/// 底栏：左边暂停自动更新（暂停后变成恢复，头部没在说暂停时旁边写明暂停到何时），右边日志与设置。
struct MainFooter: View {
    @EnvironmentObject var store: Store
    let board: Board
    let navigate: (Page) -> Void

    var body: some View {
        ToolbarFooter {
            // 没有来源表时暂停无从谈起，底栏只留日志与设置。
            if board.content != .table {
                EmptyView()
            } else if board.paused {
                // “恢复自动更新”和暂停说明挨着，读起来是一句：共用一条基线（各自居中时说明高 0.5 点）。
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.footerGap) {
                    Button { store.resume() } label: {
                        ToolbarLabel(icon: .play, text: "恢复自动更新", iconColor: Theme.Palette.accent)
                    }
                    .buttonStyle(ToolbarButtonStyle())
                    if let note = board.footerPauseNote {
                        Text(note)
                            .font(Theme.Typeface.caption)
                            .foregroundStyle(Theme.Palette.dim)
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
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
            // ⌘, 挂在 PopoverView 一层，每一页都能用，这里不再配。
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
