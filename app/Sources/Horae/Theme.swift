import AppKit
import SwiftUI

/// Horae 外观的唯一来源：视图里的颜色、字号、圆角、间距、尺寸、阴影、透明度和动效都取自这里，视图里不写字面量，
/// 换皮只改这个文件。数值以本文件为准，原型 docs/ui/ledger.html 只当示意，两边不再同步。
/// 外观跟随系统，每个颜色令牌都有浅色和深色两个值。整体是灰白的，彩色只有三处：来源的品牌小图标、进行中的蓝、
/// 未成功的暗红。按钮、开关和菜单都不用实心蓝。
enum Theme {
    enum Palette {
        /// 弹窗底：压在系统材质上，只透出少量模糊后的桌面。
        static let panel = Color(light: .rgb(246, 246, 247, 0.9), dark: .rgb(38, 38, 41, 0.9))
        /// 正文与标题。
        static let ink = Color(light: .black(0.88), dark: .white(0.92))
        /// 次要文字、表头、时间、工具栏图标。
        static let dim = Color(light: .black(0.6), dark: .white(0.64))
        /// 最弱一级，只给图形不给文字：行尾箭头、排队的虚线环、关着的开关轨道。浅色取 0.45，关着的开关轨道
        /// 对面板 3.3:1，够界面图形的 3:1。
        static let faint = Color(light: .black(0.45), dark: .white(0.38))
        /// 分隔线，也是运行图形的底环。
        static let line = Color(light: .black(0.09), dark: .white(0.11))
        /// 悬停或按下时叠上的底：灰色按钮与下拉、行、工具栏按钮、返回按钮、菜单项共用。
        static let hover = Color(light: .black(0.055), dark: .white(0.08))
        /// 灰色按钮与下拉的底。
        static let control = Color(light: .black(0.07), dark: .white(0.11))
        /// 进行中的蓝：运行图形、“正在更新”、标志里的 H、暂停时的恢复图标。
        static let accent = Color(light: .hex(0x005FD1), dark: .hex(0x6CB2FF))
        /// 淡蓝底：标志方块、打开着的“只看未成功”。
        static let accentTint = Color(light: .rgb(0, 104, 224, 0.12), dark: .rgb(108, 178, 255, 0.18))
        /// 未成功的暗红：小红点与“失败”“超时”。浅深两种底上的对比度都是 5.4:1。
        static let bad = Color(light: .hex(0xB23A30), dark: .hex(0xE5837A))
        /// 日志里展开的失败输出的底。
        static let badTint = Color(light: .rgb(178, 58, 48, 0.05), dark: .rgb(229, 131, 122, 0.08))
        /// 日志里展开的“失败，已容忍”的输出的底：同一种块，不带红，它不算未成功。
        static let plainTint = Color(light: .black(0.04), dark: .white(0.05))
        /// 弹出菜单的底与外沿。
        static let menu = Color(light: .rgb(250, 250, 251, 0.98), dark: .rgb(48, 48, 52, 0.98))
        static let edge = Color(light: .black(0.16), dark: .white(0.18))
        /// 开关打开：浅色下是深灰轨道配白色圆钮，深色下是浅灰轨道配深色圆钮。
        static let switchOn = Color(light: .hex(0x3C3C40), dark: .hex(0xDCDCE0))
        static let switchOnKnob = Color(light: .hex(0xFFFFFF), dark: .hex(0x2A2A2D))
        /// 开关关着：faint 轨道配白色圆钮。
        static let switchOffKnob = Color(light: .hex(0xFFFFFF), dark: .hex(0xFFFFFF))
        /// 系统设置引导里照着画的系统开关：用这台 Mac 的强调色，和系统设置里开着的开关一样。
        static let systemAccent = Color(nsColor: .controlAccentColor)
        static let menuShadow = Color(light: .black(0.24), dark: .black(0.24))
        static let knobShadow = Color(light: .black(0.3), dark: .black(0.3))
    }

    /// 字号只有 13、12、11 三档。数字一律等宽（monospacedDigit），命令与输出用等宽字体。汉字一律用简体字形，见 nsFont。
    /// 每一种先定 NSFont（Face），Font 由它生成：同行居中要按同一个字的字形算上移（Ink）。
    enum Typeface {
        /// NSFont 建好后不再改，各线程读同一个没有问题；它没标 Sendable，静态常量要声明一下。
        enum Face {
            /// 来源名称、菜单项、设置项。
            nonisolated(unsafe) static let body = nsFont(13)
            /// 头部总述、次级页标题。
            nonisolated(unsafe) static let title = nsFont(13, .semibold)
            /// 灰色按钮。
            nonisolated(unsafe) static let control = nsFont(12, .medium)
            /// 底部工具栏的文字按钮、下拉里的值。
            nonisolated(unsafe) static let callout = nsFont(12)
            /// 表头、时间、说明。
            nonisolated(unsafe) static let caption = nsFont(11)
            /// 进行中那一行的已用时间。
            nonisolated(unsafe) static let captionMedium = nsFont(11, .medium)
            /// 次级页的分组标题。
            nonisolated(unsafe) static let section = nsFont(11, .semibold)
            /// 命令与输出。
            nonisolated(unsafe) static let mono = nsFont(11, monospaced: true)
        }

        static let body = Font(Face.body)
        static let title = Font(Face.title)
        static let control = Font(Face.control)
        static let callout = Font(Face.callout)
        static let caption = Font(Face.caption)
        static let captionMedium = Font(Face.captionMedium)
        static let section = Font(Face.section)
        static let mono = Font(Face.mono)
        /// 多行输出把 11 号字排成 15 的行高。
        static let monoLineSpacing: CGFloat = 2

        /// 系统字体，汉字先回退到简体中文。app 没有本地化，汉字由系统按首选语言回退：首选日文时
        /// “全局包更新失”用日文字形、“败”又换一种字体。级联表里先放 zh-Hans 的回退序列，字形就固定成简体。
        static func nsFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular, monospaced: Bool = false) -> NSFont {
            let base = monospaced ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
            let cascade = CTFontCopyDefaultCascadeListForLanguages(base, ["zh-Hans"] as CFArray) as? [NSFontDescriptor] ?? []
            return NSFont(descriptor: base.fontDescriptor.addingAttributes([.cascadeList: cascade]), size: size) ?? base
        }
    }

    enum Radius {
        /// 标志方块。
        static let tile: CGFloat = 5
        /// 灰色按钮、下拉与返回按钮。
        static let control: CGFloat = 5.5
        /// 行的悬停底、工具栏按钮、菜单项。
        static let row: CGFloat = 6
        /// 日志里展开的失败输出。
        static let detail: CGFloat = 7
        /// 弹出菜单：菜单项的圆角加上菜单的内边距，内外两层圆角同心。
        static let menu: CGFloat = row + Space.menuPad
        /// 系统设置引导的浮窗，和里面照着系统设置画的那一行：两层圆角同心。
        static let guide: CGFloat = guideRow + Space.guidePad
        static let guideRow: CGFloat = 8

        /// 来源品牌图标模仿 macOS 应用图标，圆角随尺寸等比：18 → 5。
        static func sourceIcon(_ size: CGFloat) -> CGFloat { size * 5 / 18 }
    }

    /// 间距。所有文字的左缘都落在 x = 40：listInset + rowInset + 图标列 + column。
    enum Space {
        /// 弹窗内容的左右缘：头部、表头、次级页标题从这里起。
        static let edge: CGFloat = 14
        /// 列表、滚动区和底栏的左右内边距；行的悬停底从这里起。
        static let listInset: CGFloat = 6
        /// 行内的左右边距。
        static let rowInset: CGFloat = 8
        /// 列与列之间、图标与文字之间。
        static let column: CGFloat = 8
        /// 图标列之后的文字缩进：分组标题、空着时的两行、分隔线和日志里的输出都从名称的左缘起。
        static var textIndent: CGFloat { rowInset + Metric.iconColumn + column }
        /// 名称与下面第二行之间：来源行、管理来源、设置行，以及头部的总述与补充。两行的行因此都高 44。
        static let subline: CGFloat = 2
        /// 弹窗底边留白。
        static let panelBottom: CGFloat = 6

        /// 主弹窗头部。
        static let headerTop: CGFloat = 12
        static let headerBottom: CGFloat = 10
        /// 表头与分隔线之间。
        static let columnsBottom: CGFloat = 4
        /// 来源表上下。
        static let listVertical: CGFloat = 4
        /// 来源行、管理来源与设置的行上下。
        static let rowVertical: CGFloat = 6
        /// 日志行上下。
        static let logRowVertical: CGFloat = 5
        /// 行尾状态里图形与文字之间。
        static let statusGap: CGFloat = 5
        /// 第二行说明与行尾箭头之间。
        static let detailGap: CGFloat = 6
        /// 悬停时出现的操作按钮：距行顶，以及按钮之间。
        static let actionsTop: CGFloat = 4
        static let actionsGap: CGFloat = 4
        /// 小红点左右各留一点，和 14 宽的图形占位接近。
        static let dotMargin: CGFloat = 1

        /// 底栏：上方留白，分隔线以下的上、左、右内边距，按钮之间。
        static let footerTop: CGFloat = 2
        static let footerPadTop: CGFloat = 5
        static let footerLeading: CGFloat = 8
        static let footerTrailing: CGFloat = 9
        static let footerGap: CGFloat = 2
        /// 底栏文字按钮：左右内边距、图标与文字之间、文字与下拉箭头之间。
        static let toolbarLeading: CGFloat = 6
        static let toolbarTrailing: CGFloat = 8
        static let toolbarGap: CGFloat = 8
        static let toolbarChevronGap: CGFloat = 4

        /// 次级页标题栏。
        static let subheaderTop: CGFloat = 11
        static let subheaderBottom: CGFloat = 9
        /// 返回按钮比图标列宽 4，左右各伸出 2。
        static let backOutset: CGFloat = 2
        /// 次级页滚动区上下（设置页顶部多留一点）。
        static let scrollTop: CGFloat = 4
        static let settingsTop: CGFloat = 6
        static let scrollBottom: CGFloat = 2
        /// 分组标题上下。设置页里管理来源和下面的设置之间也空 sectionTop，不画线。
        static let sectionTop: CGFloat = 8
        static let sectionBottom: CGFloat = 3
        /// 列表空着时那两行的上下。
        static let emptyTop: CGFloat = 12
        static let emptyBottom: CGFloat = 14
        /// 次级页的页脚：上方留白与内边距。
        static let pageFooterTop: CGFloat = 2
        static let pageFooterPadTop: CGFloat = 7
        static let pageFooterPadBottom: CGFloat = 2
        /// 图标在 18 宽的图标列里居中时左右各留的空：日志的 16 品牌图标，设置行与底栏的 15 线条图标。
        static let smallIconMargin: CGFloat = 1
        static let lineIconMargin: CGFloat = 1.5

        /// 日志里展开的失败输出：下方留白、内边距、说明与输出之间、输出与按钮之间、按钮之间。
        static let detailBottom: CGFloat = 6
        static let detailPadV: CGFloat = 8
        static let detailPadH: CGFloat = 10
        static let detailOutputTop: CGFloat = 6
        static let detailOutputBottom: CGFloat = 8
        static let detailActionsGap: CGFloat = 6
        /// 输出里原来的换行之间（段内折行的行距是 Typeface.monoLineSpacing）。
        static let outputParagraph: CGFloat = 4

        /// 灰色按钮的左右内边距。
        static let buttonPadH: CGFloat = 9
        /// 下拉：左、右内边距，值与上下箭头之间。
        static let pillLeading: CGFloat = 7
        static let pillTrailing: CGFloat = 4
        static let pillGap: CGFloat = 2

        /// 弹出菜单：内边距、菜单项左右内边距、勾选标记与文字之间、离开锚点的距离、离开弹窗边缘的最小距离。
        static let menuPad: CGFloat = 4
        static let menuItemPadH: CGFloat = 10
        static let menuCheckGap: CGFloat = 6
        static let menuGapBelow: CGFloat = 2
        static let menuGapAbove: CGFloat = 6
        static let menuMargin: CGFloat = 4

        /// 系统设置引导的浮窗：内边距、说明与下面那一行之间；照着系统设置画的那一行的内边距与图标、文字之间。
        static let guidePad: CGFloat = 12
        static let guideGap: CGFloat = 10
        static let guideRowPadH: CGFloat = 10
        static let guideRowPadV: CGFloat = 8
        static let guideRowGap: CGFloat = 10
    }

    /// 尺寸。
    enum Metric {
        static let popoverWidth: CGFloat = 344
        /// 来源表的四列：图标、名称（其余宽度）、上次、下次最早。
        static let iconColumn: CGFloat = 18
        static let lastColumn: CGFloat = 52
        static let nextColumn: CGFloat = 76
        /// 日志行的时间列。
        static let logTimeColumn: CGFloat = 38
        /// 来源表最多显示的高度，超出时表内滚动，停在离它最近的行底；次级页的滚动区同理。
        static let listMaxHeight: CGFloat = 330
        static let pageMaxHeight: CGFloat = 430
        /// 滚动区只在上限上下这么远找行底来停：相邻两个行底最多隔着一个两行的行（44）和一个分组标题（24），
        /// 离上限最近的行底总在 44 以内。
        static let scrollSnap: CGFloat = 44

        /// 来源品牌图标：来源表与管理来源 18，日志 16。
        static let sourceIcon: CGFloat = 18
        static let logIcon: CGFloat = 16
        /// 标志方块与里面的 H，H 的线宽按 16 格单位给出。
        static let tile: CGFloat = 18
        static let tileMark: CGFloat = 12
        static let tileMarkWeight: CGFloat = 2.2
        /// 菜单栏标志。
        static let menuBarMark: CGFloat = 16

        /// 行尾的状态图形与未成功的小红点。
        static let glyph: CGFloat = 14
        static let badDot: CGFloat = 6

        /// 灰色按钮、方形图标按钮与下拉占位高 22（画出来的框顶让出一个设备像素，见 ControlShape），底栏按钮高 26。
        static let button: CGFloat = 22
        static let toolbarButton: CGFloat = 26
        /// 图标：按钮里 14，底栏 15（左侧文字按钮与右侧日志、设置一样大），设置行 15，下拉 12，
        /// 设置行尾箭头 12，说明行尾与下拉箭头 10。
        static let buttonIcon: CGFloat = 14
        static let toolIcon: CGFloat = 15
        static let settingIcon: CGFloat = 15
        static let pillIcon: CGFloat = 12
        static let rowChevron: CGFloat = 12
        static let smallChevron: CGFloat = 10

        /// 开关。
        static let switchSize = CGSize(width: 26, height: 15)
        static let knob: CGFloat = 12
        static let knobInset: CGFloat = 1.5

        /// 弹出菜单：菜单项高度、单选项的勾选标记。菜单宽度随内容，不设最小宽度。
        static let menuItemHeight: CGFloat = 24
        static let menuCheck: CGFloat = 12

        /// 系统设置引导里照着系统设置画的那一行：应用图标、开关与圆钮（macOS 27 系统设置里量的）。
        static let guideAppIcon: CGFloat = 28
        static let systemSwitchSize = CGSize(width: 34, height: 19)
        static let systemKnob: CGFloat = 17

        /// 发丝线。
        static let hairline: CGFloat = 0.5
    }

    enum Opacity {
        /// 已停用来源与未安装预设的品牌图标：去色后再压淡。
        static let inactiveIcon = 0.5
        /// 暂不可用的按钮。
        static let disabled = 0.4
    }

    enum Shadow {
        static let menu = ShadowStyle(color: Palette.menuShadow, radius: 14, y: 10)
        static let knob = ShadowStyle(color: Palette.knobShadow, radius: 0.75, y: 0.5)
    }

    /// 动效的时长与曲线。规矩见设计文档第 9 节“动效”：一次性转场不超过 0.45 秒，出现用 ease-out、消失用 ease-in，
    /// 不用带回弹的弹簧曲线。
    enum Motion {
        /// 系统开没开“减弱动态效果”。视图里读 accessibilityReduceMotion；不在视图里的（菜单栏标志）读它。
        @MainActor static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        /// 全部时长，单位秒。
        enum Duration {
            /// 运行图形转一圈。
            static let spin = 0.9
            /// 菜单栏标志横梁上的点走过一格。
            static let bridge = 0.9
            /// 菜单栏标志动画的帧间隔：状态栏图标不需要逐帧刷新。
            static let markFrame = 0.15
            /// “拷贝输出”变成“已拷贝”后停留多久。
            static let copied = 1.5
            /// 系统设置引导：开关打开后“已打开”停留多久再收起。
            static let guideDone = 1.5
            /// 刚添加的来源在管理来源里标着多久。
            static let addedHold = 1.2
            /// 那一行的标记淡掉用多久。
            static let addedFade = 0.3
            /// 开关圆钮滑过去、轨道与圆钮换色。
            static let toggle = 0.15
            /// 弹出菜单选中项熄一下、再亮一下，各这么久。系统菜单没有公开的时长，这是对着系统菜单目测的值。
            static let menuBlink = 0.07
            /// 弹出菜单选中后淡出。
            static let menuFade = 0.15
            /// 跑完且成功时，蓝弧从四分之一补成整圈。
            static let settle = 0.25
            /// 行尾、头部总述从运行换到结果的交叉淡化。
            static let swap = 0.2
            /// 批量运行里下一项开始时转圈淡入。
            static let appear = 0.15
        }

        /// 按帧算的过渡用的曲线，x 与结果都在 0...1：出现用 easeOut（先快后慢），消失用 easeIn（先慢后快）。
        static func easeOut(_ x: Double) -> Double {
            let t = min(max(x, 0), 1)
            return 1 - (1 - t) * (1 - t)
        }

        static func easeIn(_ x: Double) -> Double {
            let t = min(max(x, 0), 1)
            return t * t
        }

        /// 头部总述在一轮开始或结束时交叉淡化；是淡化，减弱动态效果时照常。
        static var swapFade: Animation { .easeInOut(duration: Duration.swap) }

        /// 开关圆钮的位移；减弱动态效果时直接到位。
        static func knobSlide(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .easeOut(duration: Duration.toggle)
        }

        /// 开关轨道与圆钮换色：淡化，减弱动态效果时照常。
        static var toggleTint: Animation { .easeOut(duration: Duration.toggle) }
        /// 弹出菜单选中后淡出。
        static var menuFadeOut: Animation { .easeIn(duration: Duration.menuFade) }
        /// 弹出菜单从选中到消失：熄、亮，再淡出。
        static let menuExit = 2 * Duration.menuBlink + Duration.menuFade
        /// 刚添加的来源那一行的标记淡掉。
        static var addedFadeOut: Animation { .easeIn(duration: Duration.addedFade) }
    }
}

struct ShadowStyle {
    let color: Color
    let radius: CGFloat
    let y: CGFloat
}

extension View {
    func shadow(_ style: ShadowStyle) -> some View {
        shadow(color: style.color, radius: style.radius, x: 0, y: style.y)
    }
}

/// 一种外观下的颜色值：sRGB 分量与不透明度。
struct Tone: Sendable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat

    static func hex(_ value: UInt32) -> Tone {
        rgb(Int((value >> 16) & 0xFF), Int((value >> 8) & 0xFF), Int(value & 0xFF))
    }

    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ alpha: CGFloat = 1) -> Tone {
        Tone(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: alpha)
    }

    static func black(_ alpha: CGFloat) -> Tone { Tone(red: 0, green: 0, blue: 0, alpha: alpha) }
    static func white(_ alpha: CGFloat) -> Tone { Tone(red: 1, green: 1, blue: 1, alpha: alpha) }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

extension Color {
    /// 随系统外观切换的颜色：浅色外观取 light，深色外观取 dark。
    init(light: Tone, dark: Tone) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark.nsColor : light.nsColor
        })
    }
}
