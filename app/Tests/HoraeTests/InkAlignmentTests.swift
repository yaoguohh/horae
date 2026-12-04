import AppKit
@testable import Horae
import SwiftUI
import Testing

/// 同行居中的检查（规则见设计文档第 11 节）：离屏画出真实的来源行、日志行、菜单项、次级页标题栏、头部与它的按钮、
/// 底栏和按钮的悬停底，在 1x、2x 下量笔画中线与旁边图标、框的中线，超出上限就失败。量法见 InkShot。字先换成参考字再量（InkBand.reference）：汉字只留汉字，
/// 以小写为主的西文换成 x，其余换成 H；来源名是数据，换的就是名称本身，按钮文案换的是按钮里的字。
@MainActor
struct InkAlignmentTests {
    nonisolated static let scales: [CGFloat] = [1, 2]
    /// 来源表里一行的宽：弹窗宽减去列表两侧的内边距。
    static let rowWidth = Theme.Metric.popoverWidth - 2 * Theme.Space.listInset

    init() {
        // 品牌图标从仓库里的图标目录取，行里才画得出图标来量。
        SourceIcon.bundle = Bundle(path: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("../../Icons").standardized.path)!
    }

    /// 上限，单位设备像素（同 ulegal）。字在框里：汉字和纯符号离框的中线不到 0.375，西文不到 0.75（框高按汉字定奇偶，
    /// 西文那一带的行数奇偶常常不同，最多差半个像素）。
    static func boxLimit(_ band: InkBand) -> Double { band == .ink ? 0.375 : 0.75 }
    /// 字与旁边的图标、图标与图标，中线相差不到 0.75。
    static let iconLimit = 0.75

    // MARK: 来源行

    @Test(arguments: ["Homebrew", "Claude Code", "pipx", "VS Code", "npm 全局包", "Rust 工具链"], scales)
    func nameMeetsTheIconInAOneLineRow(name: String, scale: CGFloat) throws {
        let shot = try rowShot(sample(named: name), scale: scale)
        let icon = try #require(iconInk(shot))
        let ink = try #require(shot.ink(columns: shot.columns(nameColumns), rows: firstLine(shot)))
        #expect(abs(ink.middle - icon.middle) <= Self.iconLimit, "\(name) @\(scale)x")
    }

    /// 两列时间与名称分在两端，对着图标；两列挨着，合起来判定，量两列合起来的笔画：今天的只有数字，明天的含汉字
    /// （汉字的笔画上下都比数字长，合起来量的就是汉字）。
    @Test(arguments: scales)
    func timesMeetTheIcon(scale: CGFloat) throws {
        var brew = source("brew")
        brew.nextDueAt = fixedNow.addingTimeInterval(20 * 3600)
        let board = makeBoard(sources: [brew])
        #expect(board.lastText(of: brew) == "13:00")
        #expect(board.nextText(of: brew) == "明天 10:00")
        let shot = try rowShot(brew, board: board, scale: scale)
        let icon = try #require(iconInk(shot))
        let next = Self.rowWidth - Theme.Space.rowInset - Theme.Metric.nextColumn
        let lastColumns = (next - Theme.Space.column - Theme.Metric.lastColumn)...(next - Theme.Space.column)
        let times = try #require(shot.ink(columns: shot.columns(lastColumns.lowerBound...(next + Theme.Metric.nextColumn)),
                                          rows: firstLine(shot)))
        #expect(abs(times.middle - icon.middle) <= Self.iconLimit)
    }

    /// 两行的行：第一行的名称、右侧的红点和“失败”都对着图标。
    @Test(arguments: ["Claude Code", "npm 全局包"], scales)
    func firstLineOfATwoLineRowMeetsTheIcon(name: String, scale: CGFloat) throws {
        let shot = try rowShot(sample(named: name, status: "failure"), scale: scale)
        let rows = firstLine(shot)
        let icon = try #require(iconInk(shot))
        let ink = try #require(shot.ink(columns: shot.columns(nameColumns), rows: rows))
        #expect(abs(ink.middle - icon.middle) <= Self.iconLimit, "\(name) @\(scale)x")
        // 行尾从右往左是“失败”和红点，中间隔着 statusGap 加红点的边距，字与字之间没有这么宽。
        let trailing = (Self.rowWidth / 2)...(Self.rowWidth - Theme.Space.rowInset)
        let parts = shot.segments(columns: shot.columns(trailing), rows: rows, gap: Theme.Space.statusGap / 2)
        try #require(parts.count >= 2)
        let dot = try #require(shot.ink(columns: parts[0], rows: rows))
        let word = try #require(shot.ink(columns: parts[1].lowerBound..<parts[parts.count - 1].upperBound, rows: rows))
        #expect(abs(dot.middle - icon.middle) <= Self.iconLimit)
        #expect(abs(word.middle - icon.middle) <= Self.iconLimit)
    }

    // MARK: 头部按钮

    @Test(arguments: [Board.HeaderAction.runAll(enabled: true), .retry(ids: ["a"], count: 1), .retry(ids: ["a", "b"], count: 2),
                      .installGuide, .openRecipe, .addSource, .openLoginItems], scales)
    func headerButtonTextSitsInTheMiddleOfItsBox(action: Board.HeaderAction, scale: CGFloat) throws {
        let reference = InkBand.reference(for: action.title)
        let margin: CGFloat = 4
        let shot = InkShot(Button(reference) {}.buttonStyle(ControlButtonStyle()).padding(margin), scale: scale)
        // 框在左边留白里量，避开圆角。
        let side = shot.columns((margin + Theme.Radius.control)...(margin + Theme.Space.buttonPadH))
        let box = try #require(shot.ink(columns: side))
        let inside = Int(box.top.rounded(.up)) + 1..<Int(box.bottom.rounded(.down)) - 1
        let fill = shot.value(side.lowerBound, Int(box.middle))
        let text = shot.columns((margin + Theme.Space.buttonPadH)...(CGFloat(shot.width) / scale - margin - Theme.Space.buttonPadH))
        let ink = try #require(shot.ink(columns: text, rows: inside, background: fill))
        #expect(abs(ink.middle - box.middle) <= Self.boxLimit(InkBand(action.title)), "\(action.title) @\(scale)x")
    }

    // MARK: 底栏

    /// 底栏左边是图标、字和下拉箭头（暂停后没有箭头），右边是日志和设置两个图标，字与每个图标的中线都对得上。
    @Test(arguments: [false, true], scales)
    func footerTextMeetsItsIcons(paused: Bool, scale: CGFloat) throws {
        let board = makeBoard(sources: [source("brew")], paused: paused)
        let footer = MainFooter(board: board, navigate: { _ in })
            .environmentObject(FlyoutModel())
            .frame(width: Theme.Metric.popoverWidth)
        let shot = InkShot(footer, scale: scale)
        // 分隔线以下。
        let rows = Int(((Theme.Space.footerTop + Theme.Metric.hairline) * scale).rounded(.up))..<shot.height
        let parts = shot.segments(columns: 0..<shot.width, rows: rows, gap: Theme.Space.toolbarChevronGap - 1)
        try #require(parts.count == (paused ? 4 : 5))
        let marks = try parts.map { try #require(shot.ink(columns: $0, rows: rows)) }
        let text = marks[1]
        for (i, mark) in marks.enumerated() where i != 1 {
            #expect(abs(mark.middle - text.middle) <= Self.iconLimit, "第 \(i) 个 @\(scale)x")
        }
    }

    // MARK: 运行日志

    /// 日志的一行：时刻和名称挨着，合起来对着图标（名称换成两段合起来的参考字）；右侧的红点、“失败”和时长
    /// （成功的只有时长）分在另一端，各自对着图标。
    @Test(arguments: ["Homebrew", "npm 全局包"], ["success", "failure"])
    func logRowMeetsItsIcon(name: String, status: String) throws {
        for scale in Self.scales {
            let entry = logEntry("brew", status: status)
            let combined = "\(Format.clock(entry.time)) \(name)"
            let row = LogRow(entry: entry, label: InkBand.reference(for: combined), open: false, toggle: {})
            let shot = InkShot(row.frame(width: Self.rowWidth), scale: scale)
            let middle = Theme.Space.rowInset + Theme.Space.smallIconMargin + Theme.Metric.logIcon / 2
            let icon = try #require(shot.ink(columns: shot.columns((middle - 1)...(middle + 1))))
            let lead = try #require(shot.ink(columns: shot.columns(Theme.Space.textIndent...(Self.rowWidth / 2))))
            let trailing = shot.segments(columns: shot.columns((Self.rowWidth / 2)...(Self.rowWidth - Theme.Space.rowInset)),
                                         gap: Theme.Space.statusGap - 1)
            try #require(trailing.count >= (status == "failure" ? 3 : 1))
            let marks = try [lead] + trailing.map { try #require(shot.ink(columns: $0)) }
            for (i, mark) in marks.enumerated() {
                #expect(abs(mark.middle - icon.middle) <= Self.iconLimit, "\(name) \(status) 第 \(i) 段 @\(scale)x")
            }
        }
    }

    // MARK: 挨着的几段

    /// 挨着的几段字共用一条基线（相差不到半个设备像素）：日志行的时刻和名称、来源行的两列时间、
    /// 底栏的“恢复自动更新”和暂停说明、分组标题和说明。
    @Test(arguments: ["日志行", "两列时间", "底栏", "分组标题"], scales)
    func adjacentTextsShareABaseline(place: String, scale: CGFloat) throws {
        let (shot, first, second) = try adjacentTexts(place, scale: scale)
        let a = try baseline(of: first, in: shot), b = try baseline(of: second, in: shot)
        #expect(abs(a - b) <= 0.5, "\(place) @\(scale)x：\(a) 与 \(b)")
    }

    /// 一段字：画出来的字、用的字、所在的列。
    private struct Segment {
        let text: String
        let face: NSFont
        let columns: Range<Int>
    }

    private func adjacentTexts(_ place: String, scale: CGFloat) throws -> (InkShot, Segment, Segment) {
        switch place {
        case "日志行":
            let entry = logEntry("brew")
            let shot = InkShot(LogRow(entry: entry, label: "Homebrew", open: false, toggle: {}).frame(width: Self.rowWidth), scale: scale)
            let nameX = Theme.Space.textIndent + Theme.Metric.logTimeColumn + Theme.Space.column
            return (shot,
                    Segment(text: Format.clock(entry.time), face: Theme.Typeface.Face.caption,
                            columns: shot.columns(Theme.Space.textIndent...(nameX - Theme.Space.column))),
                    Segment(text: "Homebrew", face: Theme.Typeface.Face.body, columns: shot.columns(nameX...(Self.rowWidth / 2))))
        case "两列时间":
            var brew = source("brew")
            brew.nextDueAt = fixedNow.addingTimeInterval(20 * 3600)
            let board = makeBoard(sources: [brew])
            let shot = try rowShot(brew, board: board, scale: scale)
            let next = Self.rowWidth - Theme.Space.rowInset - Theme.Metric.nextColumn
            let last = (next - Theme.Space.column - Theme.Metric.lastColumn)...(next - Theme.Space.column)
            return (shot,
                    Segment(text: board.lastText(of: brew), face: Theme.Typeface.Face.caption, columns: shot.columns(last)),
                    Segment(text: board.nextText(of: brew), face: Theme.Typeface.Face.caption,
                            columns: shot.columns(next...(next + Theme.Metric.nextColumn))))
        case "底栏":
            // 头部在说未成功时，暂停的说明写在底栏“恢复自动更新”旁边。
            let board = makeBoard(sources: [source("brew", status: "failure")], paused: true, pausedUntil: fixedNow.addingTimeInterval(3 * 3600))
            let note = try #require(board.footerPauseNote)
            let footer = MainFooter(board: board, navigate: { _ in }).environmentObject(FlyoutModel()).frame(width: Theme.Metric.popoverWidth)
            let shot = InkShot(footer, scale: scale)
            let rows = Int(((Theme.Space.footerTop + Theme.Metric.hairline) * scale).rounded(.up))..<shot.height
            // 从左到右：播放图标、“恢复自动更新”、暂停说明（可能断成几段），最右是日志、设置两个图标。
            let parts = shot.segments(columns: 0..<shot.width, rows: rows, gap: Theme.Space.toolbarChevronGap - 1)
            try #require(parts.count >= 5)
            return (shot,
                    Segment(text: "恢复自动更新", face: Theme.Typeface.Face.callout, columns: parts[1]),
                    Segment(text: note, face: Theme.Typeface.Face.caption, columns: parts[2].lowerBound..<parts[parts.count - 3].upperBound))
        default:
            let label = SectionLabel("已添加", note: "关掉开关后，自动和手动都会跳过").frame(width: Self.rowWidth)
            let shot = InkShot(label, scale: scale)
            let parts = shot.segments(columns: 0..<shot.width, gap: Theme.Space.column / 2)
            try #require(parts.count >= 2)
            return (shot,
                    Segment(text: "已添加", face: Theme.Typeface.Face.section, columns: parts[0]),
                    Segment(text: "关掉开关后，自动和手动都会跳过", face: Theme.Typeface.Face.caption,
                            columns: parts[1].lowerBound..<parts[parts.count - 1].upperBound))
        }
    }

    /// 一段字的基线，设备像素：笔画的下边加上这段字字形的下沿（汉字和下伸部在基线以下），字形由 CoreText 按同一个字算。
    private func baseline(of segment: Segment, in shot: InkShot) throws -> Double {
        let ink = try #require(shot.ink(columns: segment.columns, background: 1))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: segment.text, attributes: [.font: segment.face]))
        return ink.bottom + Double(CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minY * shot.scale)
    }

    // MARK: 弹出菜单

    /// 菜单项：字与勾选标记对齐，悬停时字在悬停底里居中（悬停底和闪一下用同一个框，flash 为 true 时亮着）。
    @Test(arguments: ["修改周期", "停用", "暂停 1 小时", "暂停直到手动恢复", "仅未成功时", "每 3 小时", "移除…"], scales)
    func menuItemTextMeetsItsCheckAndBox(title: String, scale: CGFloat) throws {
        let margin: CGFloat = 4
        let item = FlyoutItem(title: InkBand.reference(for: title), checked: true, action: {})
        let row = FlyoutRow(item: item, checkable: true, flash: true, choose: {})
        let shot = InkShot(row.frame(width: 200).padding(margin), scale: scale)
        let checkX = margin + Theme.Space.menuItemPadH
        let textX = checkX + Theme.Metric.menuCheck + Theme.Space.menuCheckGap
        // 框在勾选标记和字之间的空当里量，避开圆角。
        let gap = shot.columns((textX - Theme.Space.menuCheckGap + 1)...(textX - 2))
        let box = try #require(shot.ink(columns: gap, background: 1))
        let inside = Int(box.top.rounded(.up)) + 1..<Int(box.bottom.rounded(.down)) - 1
        let fill = shot.value(gap.lowerBound, Int(box.middle))
        let check = try #require(shot.ink(columns: shot.columns(checkX...(textX - Theme.Space.menuCheckGap)), rows: inside, background: fill))
        // 字只在框的中段量：两端的圆角外是白底，会被当成笔画。
        let text = try #require(shot.ink(columns: shot.columns(textX...(margin + 200 - 2 * Theme.Radius.row)), rows: inside, background: fill))
        #expect(abs(text.middle - check.middle) <= Self.iconLimit, "\(title) @\(scale)x")
        #expect(abs(text.middle - box.middle) <= Self.boxLimit(InkBand(title)), "\(title) @\(scale)x")
        #expect(abs(check.middle - box.middle) <= Self.iconLimit, "\(title) @\(scale)x")
    }

    // MARK: 标题栏与头部

    /// 次级页标题栏：标题对着返回箭头；运行日志右侧的两个按钮，框也对着返回箭头，“只看未成功”在框里居中。
    @Test(arguments: ["运行日志", "管理来源", "设置"], scales)
    func subpageTitleMeetsTheBackArrow(title: String, scale: CGFloat) throws {
        let header = SubpageHeader(title: InkBand.reference(for: title), back: {}) {
            if title == "运行日志" { LogFilterButtons(onlyUnsuccessful: .constant(false)) }
        }
        let shot = InkShot(header.frame(width: Theme.Metric.popoverWidth), scale: scale)
        let bar = 0..<Int((Theme.Space.subheaderTop + Theme.Metric.button + Theme.Space.subheaderBottom) * scale)
        let edge = Theme.Space.edge
        let back = try #require(shot.ink(columns: shot.columns(edge...(edge + Theme.Metric.iconColumn)), rows: bar))
        let titleX = edge + Theme.Metric.iconColumn + Theme.Space.column
        let text = try #require(shot.ink(columns: shot.columns(titleX...(Theme.Metric.popoverWidth / 2)), rows: bar))
        #expect(abs(text.middle - back.middle) <= Self.iconLimit, "\(title) @\(scale)x")
        guard title == "运行日志" else { return }
        let right = shot.segments(columns: shot.columns((Theme.Metric.popoverWidth / 2)...(Theme.Metric.popoverWidth - edge)),
                                  rows: bar, gap: Theme.Space.actionsGap / 2, background: 1)
        try #require(right.count == 2)
        for part in right {
            let box = try #require(shot.ink(columns: part.lowerBound..<part.lowerBound + Int(scale), rows: bar, background: 1))
            #expect(abs(box.middle - back.middle) <= Self.iconLimit, "右侧按钮 @\(scale)x")
        }
        // “只看未成功”在框里：框在左边留白里量，字在留白以内。
        let first = right[0]
        let pad = Int(Theme.Space.buttonPadH * scale)
        let side = first.lowerBound + Int(Theme.Radius.control * scale)..<first.lowerBound + pad
        let box = try #require(shot.ink(columns: side, rows: bar, background: 1))
        let inside = Int(box.top.rounded(.up)) + 1..<Int(box.bottom.rounded(.down)) - 1
        let fill = shot.value(side.lowerBound, Int(box.middle))
        let label = try #require(shot.ink(columns: first.lowerBound + pad..<first.upperBound - pad, rows: inside, background: fill))
        #expect(abs(label.middle - box.middle) <= Self.boxLimit(.ink), "只看未成功 @\(scale)x")
    }

    /// 读取中头部只有标题，标题与 H 标志同一行；标志里的 H 在淡蓝底的中线上。
    @Test(arguments: scales)
    func loadingTitleMeetsTheMark(scale: CGFloat) throws {
        let board = makeBoard(engine: .loading)
        #expect(board.verdict(at: board.now).subtitle.isEmpty)
        let shot = InkShot(MainHeader(board: board, perform: { _ in }).frame(width: Theme.Metric.popoverWidth), scale: scale)
        let edge = Theme.Space.edge
        let tileSide = shot.columns((edge + 1)...(edge + 2))
        let tile = try #require(shot.ink(columns: tileSide, background: 1))
        let inside = Int(tile.top.rounded(.up)) + 1..<Int(tile.bottom.rounded(.down)) - 1
        let fill = shot.value(tileSide.lowerBound, Int(tile.middle))
        let mark = try #require(shot.ink(columns: shot.columns((edge + 3)...(edge + Theme.Metric.tile - 3)), rows: inside, background: fill))
        let titleX = edge + Theme.Metric.tile + Theme.Space.column
        let title = try #require(shot.ink(columns: shot.columns(titleX...(Theme.Metric.popoverWidth / 2)), background: 1))
        #expect(abs(mark.middle - tile.middle) <= Self.iconLimit)
        #expect(abs(title.middle - tile.middle) <= Self.iconLimit)
    }

    // MARK: 悬停底

    /// 底栏文字按钮悬停时：字在悬停底里居中，图标、下拉箭头也对着它。
    @Test(arguments: [false, true], scales)
    func toolbarButtonTextSitsInItsHoverBox(paused: Bool, scale: CGFloat) throws {
        let margin: CGFloat = 4
        let label = paused
            ? ToolbarLabel(icon: .play, text: "恢复自动更新", iconColor: Theme.Palette.accent)
            : ToolbarLabel(icon: .pause, text: "暂停自动更新", chevron: true)
        let shot = InkShot(ToolbarButtonLook(lit: true) { label }.padding(margin), scale: scale)
        // 框在图标和字之间的空当里量。
        let gapX = margin + Theme.Space.toolbarLeading + 2 * Theme.Space.lineIconMargin + Theme.Metric.toolIcon + 2
        let gap = shot.columns(gapX...(gapX + Theme.Space.toolbarGap - 4))
        let box = try #require(shot.ink(columns: gap, background: 1))
        let inside = Int(box.top.rounded(.up)) + 1..<Int(box.bottom.rounded(.down)) - 1
        let fill = shot.value(gap.lowerBound, Int(box.middle))
        let parts = shot.segments(columns: 0..<shot.width, rows: inside, gap: Theme.Space.toolbarChevronGap - 1, background: fill)
        try #require(parts.count == (paused ? 2 : 3))
        let marks = try parts.map { try #require(shot.ink(columns: $0, rows: inside, background: fill)) }
        #expect(abs(marks[1].middle - box.middle) <= Self.boxLimit(.ink), "字 @\(scale)x")
        for (i, mark) in marks.enumerated() where i != 1 {
            #expect(abs(mark.middle - box.middle) <= Self.iconLimit, "第 \(i) 个 @\(scale)x")
        }
    }

    /// 只有图标的按钮（底栏的日志、设置，次级页的返回）悬停时：图标在悬停底的中线上。
    @Test(arguments: [Icon.log, .gear, .chevronLeft], scales)
    func iconSitsInItsHoverBox(icon: Icon, scale: CGFloat) throws {
        let back = icon == .chevronLeft
        let style = back ? IconButtonStyle.back : IconButtonStyle()
        let size = back ? Theme.Metric.buttonIcon : Theme.Metric.toolIcon
        let margin: CGFloat = 4
        let shot = InkShot(IconButtonLook(style: style, hovered: true) { icon.view(size: size) }.padding(margin), scale: scale)
        // 框的上下边在图标上下的空白里量，图标在框里另量。
        let middle = margin + style.size / 2
        let columns = shot.columns((middle - 1)...(middle + 1))
        let clear = (style.size - size) / 2 - 1
        let top = try #require(shot.ink(columns: columns, rows: 0..<Int((margin + clear) * scale), background: 1))
        let bottom = try #require(shot.ink(columns: columns, rows: Int((margin + style.size - clear) * scale)..<shot.height, background: 1))
        let box = Band(top: top.top, bottom: bottom.bottom)
        let inside = Int(box.top.rounded(.up)) + 1..<Int(box.bottom.rounded(.down)) - 1
        let fill = shot.value(columns.lowerBound, Int(box.top) + 2)
        let glyph = try #require(shot.ink(columns: shot.columns((margin + clear + 2)...(margin + style.size - clear - 2)),
                                          rows: inside, background: fill))
        #expect(abs(glyph.middle - box.middle) <= Self.iconLimit, "\(icon) @\(scale)x")
    }

    // MARK: 画与量

    private func sample(named name: String, status: String = "success") -> Source {
        // 名称换成参考字：只量这一带。图标用 brew 的，满幅不透明，上下边就是图标的框。
        var s = source("brew", status: status)
        s.label = InkBand.reference(for: name)
        return s
    }

    private func rowShot(_ source: Source, board: Board? = nil, scale: CGFloat) throws -> InkShot {
        let board = board ?? makeBoard(sources: [source])
        let row = SourceRow(board: board, source: source, liveOpen: .constant(false), navigate: { _ in })
            .environmentObject(FlyoutModel())
            .frame(width: Self.rowWidth)
        return InkShot(row, scale: scale)
    }

    /// 名称所在的列：图标列之后到行的中间。
    private var nameColumns: ClosedRange<CGFloat> {
        let start = Theme.Space.rowInset + Theme.Metric.iconColumn + Theme.Space.column
        return start...(Self.rowWidth / 2)
    }

    /// 第一行：行顶到第二行开始之前。
    private func firstLine(_ shot: InkShot) -> Range<Int> {
        let end = Theme.Space.rowVertical + Ink.boxHeight(of: Theme.Typeface.Face.body) + Theme.Space.subline
        return 0..<Int(end * shot.scale)
    }

    /// 图标在它中间两列量，避开圆角。
    private func iconInk(_ shot: InkShot) -> Band? {
        let middle = Theme.Space.rowInset + Theme.Metric.iconColumn / 2
        return shot.ink(columns: shot.columns((middle - 1)...(middle + 1)), rows: firstLine(shot))
    }
}
