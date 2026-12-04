import AppKit
import SwiftUI

// 弹窗共用的控件：按钮、开关、下拉、品牌图标、行的悬停底、次级页的标题栏与页脚、随内容伸缩的滚动区、弹出菜单。
// 外观全部取自 Theme。

// MARK: - 按钮

/// 灰色按钮：占位高 22、control 底（框见 ControlShape），悬停或按下时叠一层 hover 底，和行、菜单项同一种反馈。
/// selected 是打开着的切换（淡蓝底、蓝字）。
struct ControlButtonStyle: ButtonStyle {
    enum Kind {
        /// 文字按钮：写的是动作，12 号中等字重。
        case text
        /// 22 见方的图标按钮。
        case square
        /// 下拉：写的是当前的值，12 号常规字重，内容见 PillLabel。
        case pill
    }

    var kind: Kind = .text
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        ControlButton(configuration: configuration, style: self)
    }
}

private struct ControlButton: View {
    let configuration: ButtonStyleConfiguration
    let style: ControlButtonStyle
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var scale

    var body: some View {
        let shape = ControlShape(radius: Theme.Radius.control, scale: scale)
        configuration.label
            .font(style.kind == .pill ? Theme.Typeface.callout : Theme.Typeface.control)
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(style.selected ? Theme.Palette.accent : Theme.Palette.ink)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .frame(width: style.kind == .square ? Theme.Metric.button : nil, height: Theme.Metric.button)
            .hoverBackground(isEnabled && (hovered || configuration.isPressed), in: shape)
            .background(shape.fill(style.selected ? Theme.Palette.accentTint : Theme.Palette.control))
            .contentShape(shape)
            .fixedSize()
            .opacity(isEnabled ? 1 : Theme.Opacity.disabled)
            .onHover { hovered = $0 }
    }

    private var leading: CGFloat {
        switch style.kind {
        case .text: Theme.Space.buttonPadH
        case .square: 0
        case .pill: Theme.Space.pillLeading
        }
    }

    private var trailing: CGFloat {
        switch style.kind {
        case .text: Theme.Space.buttonPadH
        case .square: 0
        case .pill: Theme.Space.pillTrailing
        }
    }
}

/// 框住一行字的框：灰色按钮、下拉与只读值，底栏文字按钮和菜单项的悬停底。占位不变，和同一行的东西照旧对齐；
/// trimmed 时画出来的框顶让出一个设备像素，框的中线下移半个像素（同行居中，设计文档第 11 节）。
/// 字先按内容挪整设备像素，挪完还比框的中线低出四分之一个像素以上就让（菜单项按 Ink.trimsBox 算）。
/// 灰色按钮和底栏文字按钮拿不到按钮里的字，字不挪，一律让：里面是 12 号汉字，笔画在 2x 屏上约 21 个设备像素，
/// 22、26 高的框是 44、52 个，奇偶不同，笔画中线低约半个像素；1x 上字框居中时还要往下取整半个点。
/// 只有图标的按钮不用它：图标本来就在框的中线上。
struct ControlShape: Shape {
    let radius: CGFloat
    let scale: CGFloat
    var trimmed = true

    func path(in rect: CGRect) -> Path {
        let pixel = trimmed ? 1 / scale : 0
        let box = CGRect(x: rect.minX, y: rect.minY + pixel, width: rect.width, height: rect.height - pixel)
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: box)
    }
}

/// 会在几种文字之间换的标签（“添加”和“添加中”、各档周期）：按 among 里最宽的那种占位，换字时宽度不跳。
struct SteadyText: View {
    let text: String
    let among: [String]
    var alignment: Alignment

    init(_ text: String, among: [String], alignment: Alignment = .center) {
        self.text = text
        self.among = among
        self.alignment = alignment
    }

    var body: some View {
        ZStack(alignment: alignment) {
            ForEach(among.indices, id: \.self) { i in
                Text(among[i]).hidden().accessibilityHidden(true)
            }
            Text(text)
        }
    }
}

/// 只有图标的按钮：平时透明，悬停时出现 hover 底。底栏的日志与设置、次级页的返回。
struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = Theme.Metric.toolbarButton
    var radius: CGFloat = Theme.Radius.row
    var idle: Color = Theme.Palette.dim

    /// 次级页的返回：和灰色按钮一样高、一样的圆角，平时就是正文色。
    static let back = IconButtonStyle(size: Theme.Metric.button, radius: Theme.Radius.control, idle: Theme.Palette.ink)

    func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration, style: self)
    }
}

private struct IconButton: View {
    let configuration: ButtonStyleConfiguration
    let style: IconButtonStyle
    @State private var hovered = false

    var body: some View {
        IconButtonLook(style: style, hovered: hovered, pressed: configuration.isPressed) { configuration.label }
            .onHover { hovered = $0 }
    }
}

/// 图标按钮画出来的样子；悬停、按下由按钮样式给。悬停底是整的圆角框：只有图标，图标在框的中线上，
/// 不像框住字的框那样让出顶上一个像素（ControlShape）。
struct IconButtonLook<Label: View>: View {
    let style: IconButtonStyle
    let hovered: Bool
    var pressed = false
    @ViewBuilder let label: Label

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
        label
            .foregroundStyle(hovered ? Theme.Palette.ink : style.idle)
            .frame(width: style.size, height: style.size)
            .hoverBackground(hovered || pressed, in: shape)
            .contentShape(shape)
    }
}

/// 底栏左侧带图标的文字按钮：平时透明，悬停时出现 hover 底。
struct ToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ToolbarButton(configuration: configuration)
    }
}

private struct ToolbarButton: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovered = false

    var body: some View {
        ToolbarButtonLook(lit: hovered || configuration.isPressed) { configuration.label }
            .onHover { hovered = $0 }
    }
}

/// 底栏文字按钮画出来的样子；lit 是悬停或按下，由按钮样式给。悬停底和灰色按钮同一种框（ControlShape）。
struct ToolbarButtonLook<Label: View>: View {
    let lit: Bool
    @ViewBuilder let label: Label
    @Environment(\.displayScale) private var scale

    var body: some View {
        let shape = ControlShape(radius: Theme.Radius.row, scale: scale)
        label
            .font(Theme.Typeface.callout)
            .foregroundStyle(Theme.Palette.ink)
            .lineLimit(1)
            .padding(.leading, Theme.Space.toolbarLeading)
            .padding(.trailing, Theme.Space.toolbarTrailing)
            .frame(height: Theme.Metric.toolbarButton)
            .hoverBackground(lit, in: shape)
            .contentShape(shape)
    }
}

/// 底栏文字按钮的内容：图标占一个图标列，和右侧日志、设置的图标一样大，文字落在名称的左缘上，可带一个下拉箭头。
struct ToolbarLabel: View {
    let icon: Icon
    let text: String
    var iconColor: Color = Theme.Palette.dim
    var chevron = false

    var body: some View {
        HStack(spacing: Theme.Space.toolbarGap) {
            icon.view(size: Theme.Metric.toolIcon)
                .foregroundStyle(iconColor)
                .padding(.horizontal, Theme.Space.lineIconMargin)
            HStack(spacing: Theme.Space.toolbarChevronGap) {
                Text(text)
                if chevron {
                    Icon.chevronDown.view(size: Theme.Metric.smallChevron).foregroundStyle(Theme.Palette.dim)
                }
            }
        }
    }
}

/// 整行可点的按钮：设置页的“管理来源”、日志里未成功的条目。悬停时出现行的 hover 底。
/// 只有点了有反应的行才有悬停底：日志里成功的条目、预设行（只有“添加”能点）没有。
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowButton(configuration: configuration)
    }
}

private struct RowButton: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovered = false

    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .rowBackground(hovered || configuration.isPressed)
            .onHover { hovered = $0 }
    }
}

extension View {
    /// 悬停或按下时铺一层 hover 底。按钮、下拉、工具栏按钮、行和菜单项都用它，形状各自给。
    func hoverBackground(_ active: Bool, in shape: some Shape) -> some View {
        background(shape.fill(active ? Theme.Palette.hover : .clear))
    }

    /// 行的悬停底。
    func rowBackground(_ active: Bool) -> some View {
        hoverBackground(active, in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
    }
}

// MARK: - 开关与下拉

/// 开关：打开是 switchOn 轨道，关着是 faint 轨道配白色圆钮。没有实心蓝。
struct PaneSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        PaneSwitch(configuration: configuration)
    }
}

/// 开关本体：圆钮滑过去，轨道和圆钮同时换色；减弱动态效果时圆钮直接到位，换色照常淡化。
private struct PaneSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = configuration.isOn
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(on ? Theme.Palette.switchOn : Theme.Palette.faint)
                .animation(Theme.Motion.toggleTint, value: on)
                .frame(width: Theme.Metric.switchSize.width, height: Theme.Metric.switchSize.height)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle()
                        .fill(on ? Theme.Palette.switchOnKnob : Theme.Palette.switchOffKnob)
                        .animation(Theme.Motion.toggleTint, value: on)
                        .frame(width: Theme.Metric.knob, height: Theme.Metric.knob)
                        .shadow(Theme.Shadow.knob)
                        .padding(Theme.Metric.knobInset)
                }
                // 圆钮的位置由外层的对齐决定，这一层的动画只管位移。
                .animation(Theme.Motion.knobSlide(reduceMotion: reduceMotion), value: on)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

/// 下拉的内容：值靠左，上下箭头靠右；底、高度与悬停由 ControlButtonStyle(kind: .pill) 给，和按钮一样。
/// 同一列里每行一个下拉时（管理来源的周期），among 是各行可能出现的值，按最宽的那个定宽，整列对齐。
struct PillLabel: View {
    let text: String
    var among: [String] = []

    var body: some View {
        HStack(spacing: Theme.Space.pillGap) {
            SteadyText(text, among: among, alignment: .leading)
            Icon.updown.view(size: Theme.Metric.pillIcon).foregroundStyle(Theme.Palette.dim)
        }
    }
}

/// 只读的值（组合周期）：和下拉同一种底、高度与宽度，不画箭头，没有悬停。
struct FixedPill: View {
    let text: String
    var among: [String] = []
    @Environment(\.displayScale) private var scale

    var body: some View {
        SteadyText(text, among: among, alignment: .leading)
            .font(Theme.Typeface.callout)
            .foregroundStyle(Theme.Palette.ink)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.leading, Theme.Space.pillLeading)
            // 箭头的位置空着，和同一列的下拉一样宽。
            .padding(.trailing, Theme.Space.pillGap + Theme.Metric.pillIcon + Theme.Space.pillTrailing)
            .frame(height: Theme.Metric.button)
            .background(ControlShape(radius: Theme.Radius.control, scale: scale).fill(Theme.Palette.control))
            .fixedSize()
    }
}

/// 图标列里一个线条图标、名称与一行说明、右侧一个控件的行：设置页的各行，管理来源里的“从预设添加”。
struct IconRow<Trailing: View>: View {
    let icon: Icon
    let title: String
    let detail: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.Space.column) {
            icon.view(size: Theme.Metric.settingIcon)
                .foregroundStyle(Theme.Palette.dim)
                .padding(.horizontal, Theme.Space.lineIconMargin)
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                Text(title)
                    .font(Theme.Typeface.body)
                    .foregroundStyle(Theme.Palette.ink)
                Text(detail)
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.dim)
                    .monospacedDigit()
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, Theme.Space.rowInset)
        .padding(.vertical, Theme.Space.rowVertical)
    }
}

// MARK: - 来源品牌图标

/// 来源的品牌小图标（SourceIcon，按 id 关键字映射）。已停用的来源与这台 Mac 上没找到命令的预设去色并压淡。
/// 每个图标一圈 0.5 的内描边：白底（Hermes）在浅色面板、黑底（Codex）在深色面板上本来没有边；
/// 彩色底上几乎看不见。所有图标一样，不为个别开特例。
struct SourceIconView: View {
    let id: String
    var size: CGFloat = Theme.Metric.sourceIcon
    var active = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.sourceIcon(size), style: .continuous)
        Group {
            if let image = SourceIcon.image(for: id) {
                Image(nsImage: image).resizable().interpolation(.high)
                    .overlay { shape.strokeBorder(Theme.Palette.line, lineWidth: Theme.Metric.hairline) }
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .saturation(active ? 1 : 0)
        .opacity(active ? 1 : Theme.Opacity.inactiveIcon)
        .accessibilityHidden(true)
    }
}

// MARK: - 页面骨架

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.Palette.line).frame(height: Theme.Metric.hairline)
    }
}

/// 次级页的标题栏：返回按钮占图标列，标题落在名称的左缘上，右侧可放按钮。下方一条分隔线。
struct SubpageHeader<Extra: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder let extra: Extra

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.column) {
                Button(action: back) { Icon.chevronLeft.view(size: Theme.Metric.buttonIcon) }
                    .buttonStyle(IconButtonStyle.back)
                    .padding(.horizontal, -Theme.Space.backOutset)
                    .help("返回")
                Text(title)
                    .font(Theme.Typeface.title)
                    .foregroundStyle(Theme.Palette.ink)
                    .lineLimit(1)
                    .inkCentered(title, face: Theme.Typeface.Face.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                extra
            }
            .padding(.top, Theme.Space.subheaderTop)
            .padding(.bottom, Theme.Space.subheaderBottom)
            .padding(.horizontal, Theme.Space.edge)
            Hairline()
        }
    }
}

extension SubpageHeader where Extra == EmptyView {
    init(title: String, back: @escaping () -> Void) {
        self.init(title: title, back: back) { EmptyView() }
    }
}

/// 次级页里的分组标题，落在名称的左缘上。note 是跟在标题后面的一句说明，常规字重，和标题分开两层。
struct SectionLabel: View {
    let title: String
    var note: String?

    init(_ title: String, note: String? = nil) {
        self.title = title
        self.note = note
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.column) {
            Text(title)
                .font(Theme.Typeface.section)
                .fixedSize()
            if let note {
                Text(note)
                    .font(Theme.Typeface.caption)
                    .truncationMode(.tail)
            }
        }
        .foregroundStyle(Theme.Palette.dim)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.sectionTop)
        .padding(.bottom, Theme.Space.sectionBottom)
        .padding(.leading, Theme.Space.textIndent)
        .padding(.trailing, Theme.Space.rowInset)
    }
}

/// 列表空着时的两行，落在名称的左缘上：13 号正文色写事实，11 号次要色写去路（没有去路时只有一行）。
/// 不借分组标题的样式，免得读成“标题下面的内容丢了”。每行一句，不靠折行。
struct EmptyNote: View {
    let text: EmptyText

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.subline) {
            Text(text.fact)
                .font(Theme.Typeface.body)
                .foregroundStyle(Theme.Palette.ink)
            if let route = text.route {
                Text(route)
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.Palette.dim)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.emptyTop)
        .padding(.bottom, Theme.Space.emptyBottom)
        .padding(.leading, Theme.Space.textIndent)
        .padding(.trailing, Theme.Space.rowInset)
    }
}

/// 命令输出与引擎原话：等宽字，按真换行分段，段距 4，段内折行仍是 15 的行高，看得出哪里是原来的换行。
/// 颜色由调用方给。selectable 时可选中文字（逐段）；放在按钮里时不开，免得点按变成选字。
struct OutputText: View {
    let text: String
    var selectable = true

    var body: some View {
        let paragraphs = Output.paragraphs(text)
        VStack(alignment: .leading, spacing: Theme.Space.outputParagraph) {
            ForEach(paragraphs.indices, id: \.self) { i in
                Text(paragraphs[i]).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(Theme.Typeface.mono)
        .lineSpacing(Theme.Typeface.monoLineSpacing)
        .modifier(Selectable(on: selectable))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Selectable: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.textSelection(.enabled) } else { content }
    }
}

/// 底栏：分隔线下一排按钮。主弹窗与管理来源页共用。
struct ToolbarFooter<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: Theme.Space.footerGap) { content }
                .padding(.top, Theme.Space.footerPadTop)
                .padding(.leading, Theme.Space.footerLeading)
                .padding(.trailing, Theme.Space.footerTrailing)
        }
        .padding(.top, Theme.Space.footerTop)
    }
}

/// 次级页的页脚：分隔线下一行小字，文字落在名称的左缘上，右侧可放按钮。
struct PageFooter<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: Theme.Space.column) { content }
                .font(Theme.Typeface.caption)
                .foregroundStyle(Theme.Palette.dim)
                .padding(.top, Theme.Space.pageFooterPadTop)
                .padding(.bottom, Theme.Space.pageFooterPadBottom)
                .padding(.leading, Theme.Space.listInset + Theme.Space.textIndent)
                .padding(.trailing, Theme.Space.edge)
        }
        .padding(.top, Theme.Space.pageFooterTop)
    }
}

/// 高度随内容的滚动区：内容不满时弹窗跟着变矮；超出 maxHeight 时停在离它最近的行底，区内滚动，
/// 打开时闪一下滚动条，说明下面还有。行用 scrollStop() 报出自己的底边；分组标题不报，不会停在标题下面。
struct FittedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0
    @State private var stops: [CGFloat] = []

    var body: some View {
        ScrollView(.vertical) {
            content
                .coordinateSpace(.named(ScrollStops.space))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                .onPreferenceChange(ScrollStops.self) { stops = $0 }
        }
        .scrollIndicators(.automatic)
        .scrollIndicatorsFlash(onAppear: true)
        .frame(maxHeight: contentHeight > 0
            ? ScrollFit.height(content: contentHeight, stops: stops, limit: maxHeight, range: Theme.Metric.scrollSnap)
            : maxHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 滚动区可见的高度。上限只是个大概：切在哪全凭余数时，最后一行常被切成半截，所以停到离上限最近的行底，
/// 只在上限上下 range 以内找；附近没有行底（一块很高的内容跨过上限）时照上限截。
enum ScrollFit {
    static func height(content: CGFloat, stops: [CGFloat], limit: CGFloat, range: CGFloat) -> CGFloat {
        guard content > limit else { return content }
        let near = stops.filter { abs($0 - limit) <= range }
        // 一样近时取上限以内的那个。
        return near.min { (abs($0 - limit), $0) < (abs($1 - limit), $1) } ?? limit
    }
}

/// 滚动内容里各行的底边，在内容自己的坐标里。
private struct ScrollStops: PreferenceKey {
    static let space = "fittedScroll"
    static let defaultValue: [CGFloat] = []

    static func reduce(value: inout [CGFloat], nextValue: () -> [CGFloat]) {
        value += nextValue()
    }
}

extension View {
    /// 这一行的底边是 FittedScroll 可以停的地方。
    func scrollStop() -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: ScrollStops.self, value: [geo.frame(in: .named(ScrollStops.space)).maxY])
            }
        }
    }
}

// MARK: - 弹出菜单

/// 弹出菜单的一项。checked 不为 nil 时是单选项，前面留出勾选标记的位置。
struct FlyoutItem {
    let title: String
    var checked: Bool?
    let action: () -> Void
}

enum FlyoutPlacement {
    /// 在锚点下方，右缘对齐锚点（行的“更多”、下拉）。
    case below
    /// 在锚点上方，左缘对齐锚点（底栏的暂停）。
    case above
}

/// 弹窗里的弹出菜单画在弹窗内部，悬停底是灰色。系统菜单的高亮色跟随系统强调色（默认是实心蓝），所以不用系统菜单。
/// 同一时刻最多开一个；点菜单外、按 Esc、换页都会关掉。
@MainActor
final class FlyoutModel: ObservableObject {
    struct Open {
        let owner: String
        let items: [FlyoutItem]
        /// 锚点在弹窗坐标里的位置。
        let anchor: CGRect
        let placement: FlyoutPlacement
    }

    @Published private(set) var open: Open?

    func isOpen(_ owner: String) -> Bool { open?.owner == owner }

    func toggle(_ owner: String, items: [FlyoutItem], anchor: CGRect, placement: FlyoutPlacement) {
        open = open?.owner == owner ? nil : Open(owner: owner, items: items, anchor: anchor, placement: placement)
    }

    func close() { open = nil }

    /// 只关这一个菜单：选中后淡出完再关时，别把其间打开的另一个菜单关掉。
    func close(_ owner: String) {
        if open?.owner == owner { open = nil }
    }
}

/// 点开一个弹出菜单的按钮。按钮外观由调用方的 buttonStyle 决定。
struct FlyoutButton<Label: View>: View {
    @EnvironmentObject private var flyouts: FlyoutModel
    let owner: String
    var placement: FlyoutPlacement = .below
    let items: () -> [FlyoutItem]
    @ViewBuilder let label: Label
    @State private var frame: CGRect = .zero

    var body: some View {
        Button {
            flyouts.toggle(owner, items: items(), anchor: frame, placement: placement)
        } label: {
            label
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(FlyoutLayer.space)) } action: { frame = $0 }
    }
}

/// 画在弹窗最上层的弹出菜单，连同接住“点菜单外”的透明层。放不下时翻到锚点的另一侧。
struct FlyoutLayer: View {
    nonisolated static let space = "popover"
    @EnvironmentObject private var flyouts: FlyoutModel

    var body: some View {
        if let open = flyouts.open {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { flyouts.close() }
                    // 对齐参考线的闭包不在主线程隔离里，只捕获值类型。
                    let anchor = open.anchor, placement = open.placement, size = geo.size
                    let owner = open.owner
                    FlyoutMenu(items: open.items) { flyouts.close(owner) }
                        .id(owner)
                        .alignmentGuide(.leading) { d in -Self.x(anchor, placement, width: d.width, in: size) }
                        .alignmentGuide(.top) { d in -Self.y(anchor, placement, height: d.height, in: size) }
                }
            }
        }
    }

    private nonisolated static func x(_ anchor: CGRect, _ placement: FlyoutPlacement, width: CGFloat, in size: CGSize) -> CGFloat {
        let wanted = placement == .below ? anchor.maxX - width : anchor.minX
        return min(max(wanted, Theme.Space.menuMargin), size.width - Theme.Space.menuMargin - width)
    }

    private nonisolated static func y(_ anchor: CGRect, _ placement: FlyoutPlacement, height: CGFloat, in size: CGSize) -> CGFloat {
        let below = anchor.maxY + Theme.Space.menuGapBelow
        let above = anchor.minY - Theme.Space.menuGapAbove - height
        let fitsBelow = below + height <= size.height - Theme.Space.menuMargin
        let fitsAbove = above >= Theme.Space.menuMargin
        let wanted = switch placement {
        case .below: fitsBelow || !fitsAbove ? below : above
        case .above: fitsAbove || !fitsBelow ? above : below
        }
        return min(max(wanted, Theme.Space.menuMargin), size.height - Theme.Space.menuMargin - height)
    }
}

/// 弹出菜单。打开时立即出现（和系统菜单一样）；选中一项后，那一项的悬停底熄一下、再亮一下，
/// 然后执行动作、整个菜单淡出。闪和淡出都不是位移，减弱动态效果时照旧。
private struct FlyoutMenu: View {
    let items: [FlyoutItem]
    let close: () -> Void
    /// 选中的那一项；选中后菜单不再响应。
    @State private var chosen: Int?
    /// 选中项此刻亮不亮。
    @State private var lit = true
    @State private var fading = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
        let checkable = items.contains { $0.checked != nil }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                FlyoutRow(item: items[i], checkable: checkable, flash: chosen == i ? lit : nil) { choose(i) }
            }
        }
        .padding(Theme.Space.menuPad)
        .fixedSize()
        .background(shape.fill(Theme.Palette.menu))
        .overlay(shape.stroke(Theme.Palette.edge, lineWidth: Theme.Metric.hairline))
        .shadow(Theme.Shadow.menu)
        .opacity(fading ? 0 : 1)
        .allowsHitTesting(chosen == nil)
    }

    private func choose(_ i: Int) {
        guard chosen == nil else { return }
        chosen = i
        lit = false
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Theme.Motion.Duration.menuBlink))
            lit = true
            try? await Task.sleep(for: .seconds(Theme.Motion.Duration.menuBlink))
            items[i].action()
            withAnimation(Theme.Motion.menuFadeOut) { fading = true }
            try? await Task.sleep(for: .seconds(Theme.Motion.Duration.menuFade))
            close()
        }
    }
}

struct FlyoutRow: View {
    let item: FlyoutItem
    let checkable: Bool
    /// 选中后闪的那一下：nil 是没选中，按悬停；否则按它亮或不亮。
    let flash: Bool?
    let choose: () -> Void
    @State private var hovered = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        let face = Theme.Typeface.Face.body
        // 悬停底框住这一项的字：字按内容挪完还偏低半个像素左右时，框顶让出一个设备像素。
        let shape = ControlShape(radius: Theme.Radius.row, scale: scale,
                                 trimmed: Ink.trimsBox(for: item.title, face: face, scale: scale))
        Button(action: choose) {
            HStack(spacing: Theme.Space.menuCheckGap) {
                if checkable {
                    Icon.check.view(size: Theme.Metric.menuCheck).opacity(item.checked == true ? 1 : 0)
                }
                Text(item.title).lineLimit(1).inkCentered(item.title, face: face)
            }
            .font(Theme.Typeface.body)
            .foregroundStyle(Theme.Palette.ink)
            .padding(.horizontal, Theme.Space.menuItemPadH)
            // 菜单宽度随最长的一项，各项铺满这个宽度，悬停底一样宽。
            .frame(maxWidth: .infinity, minHeight: Theme.Metric.menuItemHeight, alignment: .leading)
            .hoverBackground(flash ?? hovered, in: shape)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(item.checked == true ? .isSelected : [])
    }
}
