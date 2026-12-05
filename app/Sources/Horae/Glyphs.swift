import AppKit
import SwiftUI

/// 16 × 16 格坐标里的一组笔画与实心点。标志、菜单栏图标、行内状态图形和控件图标都用这一种描述，
/// 出自同一套几何：默认 1.5 线宽、圆头圆角，随绘制尺寸等比缩放。
struct GlyphGeometry {
    struct Stroke {
        var path = Path()
        /// 线宽，16 格单位。
        var width: CGFloat = 1.5
        var dash: [CGFloat] = []
        var cap: CGLineCap = .round
    }

    var strokes: [Stroke] = []
    var fill = Path()

    static let grid: CGFloat = 16

    init(strokes: [Stroke] = [], fill: Path = Path()) {
        self.strokes = strokes
        self.fill = fill
    }

    /// 一条默认线宽的笔画。
    init(_ build: (inout Path) -> Void) {
        var path = Path()
        build(&path)
        strokes = [Stroke(path: path)]
    }

    /// 一组同样大小的实心圆点。
    static func dots(_ centers: [CGPoint], radius: CGFloat) -> Path {
        var p = Path()
        for c in centers {
            p.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        }
        return p
    }
}

/// 按尺寸绘制一个 GlyphGeometry，颜色取 foregroundStyle。
struct GlyphView: View {
    let geometry: GlyphGeometry
    let size: CGFloat

    var body: some View {
        let scale = size / GlyphGeometry.grid
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        ZStack {
            ForEach(geometry.strokes.indices, id: \.self) { i in
                let s = geometry.strokes[i]
                s.path.applying(transform).stroke(style: StrokeStyle(
                    lineWidth: s.width * scale, lineCap: s.cap, lineJoin: .round, dash: s.dash.map { $0 * scale }
                ))
            }
            geometry.fill.applying(transform).fill()
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 标志：字母 H

/// 菜单栏标志的一帧：四种终态之一，或终态之间的转场帧。转场帧只在终态之间过渡，不带新含义。
enum MarkFrame: Equatable {
    /// 空闲、需要处理、已暂停（运行态用 running）。
    case still(OverallState)
    /// 运行：横梁上的点，phase 是点走到了哪儿；减弱动态效果时停在 0。
    case running(phase: Double)
    /// 运行 → 空闲：点停在原位拉成线段，step 1、2 越来越长，接上就是空闲的横梁。
    case bridging(phase: Double, step: Int)
    /// 空闲 → 已暂停：横梁从中间断开，两段缩回立柱，step 1、2 缺口越来越大。
    case parting(step: Int)
    /// 已暂停 → 空闲：从立柱伸出、在中间接上，step 1、2 缺口越来越小。
    case joining(step: Int)

    /// 一次转场连同终态共几帧；每帧停 Theme.Motion.Duration.markFrame，合计不超过 0.45 秒。
    static let transitionFrames = 3

    /// 这一帧表达的状态：转场帧说的是要去的那个状态。
    var state: OverallState {
        switch self {
        case let .still(state): state
        case .running: .running
        case .bridging, .joining: .idle
        case .parting: .paused
        }
    }

    /// 运行态的点此刻的位置；跑完转场时点停在这里。
    var phase: Double {
        switch self {
        case let .running(phase), let .bridging(phase, _): phase
        case .still, .parting, .joining: 0
        }
    }

    /// 从 from 换到 to 时，终态之前依次要画的转场帧。只有三种转场：跑完（点拉成线、接上横梁）、
    /// 暂停（横梁从中间断开、缩回立柱）、恢复（反过来）；其余直接切换，包括任何态换到需要处理。
    /// 减弱动态效果时一律直接切换。
    static func transition(from: OverallState, to: OverallState, phase: Double, reduceMotion: Bool) -> [MarkFrame] {
        guard !reduceMotion else { return [] }
        let steps = 1..<transitionFrames
        switch (from, to) {
        case (.running, .idle): return steps.map { .bridging(phase: phase, step: $0) }
        case (.idle, .paused): return steps.map { .parting(step: $0) }
        case (.paused, .idle): return steps.map { .joining(step: $0) }
        default: return []
        }
    }
}

/// 两根立柱加一道横梁。菜单栏里有四种状态，只靠形状区分，看点在哪儿：空闲时右柱的上端断开成一个点；
/// 运行时横梁变成一串移动的点；需要处理时右柱的下端断开成一个点；已暂停只剩两根立柱。所有点的直径都等于线宽。
/// 弹窗头部的标志和 app 图标是不带点的 H（letter），不随状态变。
enum HMark {
    /// 立柱中心离中线的距离，16 格单位。
    static let half: CGFloat = 3.5
    /// 横梁上相邻两点的间隔。
    static let barStep: CGFloat = 3.5
    /// 右柱断开成的点，中心的纵坐标：空闲在上端，需要处理在下端，和立柱的两端齐平；运行与已暂停没有。
    static func stemDotY(_ state: OverallState) -> CGFloat? {
        switch state {
        case .idle: 3
        case .attention: 13
        case .running, .paused: nil
        }
    }

    /// 横梁上的点：从左柱起每隔 barStep 一个，到右柱为止；phase 从 0 到 1 时整串点向右走一格。返回各点中心的横坐标。
    static func barDots(phase: Double, left: CGFloat, right: CGFloat) -> [CGFloat] {
        var xs: [CGFloat] = []
        var x = left + barStep * CGFloat(phase - phase.rounded(.down))
        while x <= right {
            xs.append(x)
            x += barStep
        }
        return xs
    }

    /// 菜单栏标志的一帧。pixels 是每格多少个设备像素（菜单栏图按这一次绘制的倍率给）：立柱往外吸到整像素
    /// （stemHalfSpan），实心点挪到外框落在像素边上（snap）。nil 时按原几何画。
    static func geometry(_ frame: MarkFrame, weight: CGFloat = 2, pixels: CGFloat? = nil) -> GlyphGeometry {
        // 右柱断开的点只在终态里有；转场帧右柱是完整的，跑完、恢复时在最后一帧断开，暂停时第一帧就接上。
        var dotY: CGFloat?
        if case let .still(state) = frame { dotY = stemDotY(state) }
        return shape(frame, stemDotY: dotY, weight: weight, pixels: pixels)
    }

    /// 不带点的完整 H：弹窗头部的标志用它，app 图标照它画。
    static func letter(weight: CGFloat) -> GlyphGeometry {
        shape(.still(.idle), stemDotY: nil, weight: weight, pixels: nil)
    }

    /// 立柱、这一帧的横梁；运行时加上横梁上的点，stemDotY 给了时右柱让出那一端、断开成一个点。
    private static func shape(_ frame: MarkFrame, stemDotY: CGFloat?, weight: CGFloat, pixels: CGFloat?) -> GlyphGeometry {
        let (left, right) = stems(weight: weight, pixels: pixels)
        // 点的中心和右柱剩下那段的端头隔 barStep，和横梁上相邻两点一样。
        var top: CGFloat = 3, bottom: CGFloat = 13
        if let y = stemDotY {
            if y < 8 { top = y + barStep } else { bottom = y - barStep }
        }
        var p = Path()
        p.addLines([CGPoint(x: left, y: 3), CGPoint(x: left, y: 13)])
        p.addLines([CGPoint(x: right, y: top), CGPoint(x: right, y: bottom)])
        for segment in bar(frame, weight: weight, pixels: pixels) {
            p.addLines([CGPoint(x: segment.lowerBound, y: 8), CGPoint(x: segment.upperBound, y: 8)])
        }
        // 点的直径等于线宽；右柱的点和立柱同一条中线，立柱吸到整像素后它也落在像素边上。
        var dots = frame.state == .running ? dotCenters(frame.phase, weight: weight, pixels: pixels) : []
        if let y = stemDotY { dots.append(snap(CGPoint(x: right, y: y), radius: weight / 2, pixels: pixels)) }
        return GlyphGeometry(strokes: [.init(path: p, width: weight)], fill: GlyphGeometry.dots(dots, radius: weight / 2))
    }

    /// 横梁在这一帧的几段：中心线的横向范围，圆头再向两端各伸出半个线宽。
    static func bar(_ frame: MarkFrame, weight: CGFloat = 2, pixels: CGFloat? = nil) -> [ClosedRange<CGFloat>] {
        let (left, right) = stems(weight: weight, pixels: pixels)
        let r = weight / 2, steps = CGFloat(MarkFrame.transitionFrames)
        switch frame {
        case let .still(state):
            return state == .idle || state == .attention ? [left...right] : []
        case .running:
            return []
        case let .bridging(phase, step):
            // 每个点向两边伸出 reach；最后一步伸到 barStep，各段连成整根横梁。
            let reach = (barStep - r) * CGFloat(step) / steps
            return dotCenters(phase, weight: weight, pixels: pixels).map { max(left, $0.x - reach)...min(right, $0.x + reach) }
        case let .parting(step):
            return parted(left: left, right: right, radius: r, open: CGFloat(step) / steps)
        case let .joining(step):
            return parted(left: left, right: right, radius: r, open: (steps - CGFloat(step)) / steps)
        }
    }

    /// 从中间断开的横梁：open 从 0 到 1 时，两段之间看得见的缺口从无到两柱内侧之间的全宽。
    private static func parted(left: CGFloat, right: CGFloat, radius r: CGFloat, open: CGFloat) -> [ClosedRange<CGFloat>] {
        let mid = (left + right) / 2
        let gap = ((right - left) / 2 - r) * open + r
        return [left...(mid - gap), (mid + gap)...right]
    }

    private static func stems(weight: CGFloat, pixels: CGFloat?) -> (left: CGFloat, right: CGFloat) {
        let half = pixels.map { stemHalfSpan(weight: weight, pixels: $0) } ?? Self.half
        return (8 - half, 8 + half)
    }

    private static func dotCenters(_ phase: Double, weight: CGFloat, pixels: CGFloat?) -> [CGPoint] {
        let (left, right) = stems(weight: weight, pixels: pixels)
        return barDots(phase: phase, left: left, right: right).map { snap(CGPoint(x: $0, y: 8), radius: weight / 2, pixels: pixels) }
    }

    /// 把实心点挪到外框落在设备像素边上，1x 下不糊成一圈半透明的像素；pixels 为 nil 时不动。
    static func snap(_ center: CGPoint, radius: CGFloat, pixels: CGFloat?) -> CGPoint {
        guard let pixels else { return center }
        let snapped = { (v: CGFloat) in ((v - radius) * pixels).rounded() / pixels + radius }
        return CGPoint(x: snapped(center.x), y: snapped(center.y))
    }

    /// 立柱中心离中线的距离，16 格单位。几何上是 3.5；pixels 是每格多少个设备像素，往外吸到立柱两边都落在
    /// 像素边上，标志仍居中。2x 下本来就落在像素边上，不变；1x 下吸到 4，立柱不再糊成三列半透明的像素。
    static func stemHalfSpan(weight: CGFloat, pixels: CGFloat) -> CGFloat {
        let leftEdge = (8 - half) * pixels - weight * pixels / 2
        return 8 - (leftEdge.rounded(.down) + weight * pixels / 2) / pixels
    }

    /// 菜单栏用的模板图：黑色加透明定义形状，由系统着色。
    @MainActor
    static func menuBarImage(_ frame: MarkFrame) -> NSImage {
        let size = Theme.Metric.menuBarMark
        // 系统按屏幕的倍率各画一次；每次按这一次的设备像素吸附立柱。
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let scale = size / GlyphGeometry.grid
            let device = ctx.userSpaceToDeviceSpaceTransform
            let pixels = hypot(device.a, device.b) * scale
            let geometry = geometry(frame, pixels: pixels)
            ctx.scaleBy(x: scale, y: scale)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineJoin(.round)
            for s in geometry.strokes {
                ctx.setLineWidth(s.width)
                ctx.setLineCap(s.cap)
                ctx.setLineDash(phase: 0, lengths: s.dash)
                ctx.addPath(s.path.cgPath)
                ctx.strokePath()
            }
            ctx.addPath(geometry.fill.cgPath)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = frame.state.accessibilityLabel
        return image
    }
}

extension OverallState {
    var accessibilityLabel: String {
        switch self {
        case .idle: "Horae：空闲"
        case .running: "Horae：正在更新"
        case .attention: "Horae：需要处理"
        case .paused: "Horae：自动更新已暂停"
        }
    }
}

/// 弹窗头部的标志：淡蓝底上的蓝色 H，不带点，任何状态下都不变。
struct BrandTile: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
            .fill(Theme.Palette.accentTint)
            .frame(width: Theme.Metric.tile, height: Theme.Metric.tile)
            .overlay {
                GlyphView(geometry: HMark.letter(weight: Theme.Metric.tileMarkWeight), size: Theme.Metric.tileMark)
                    .foregroundStyle(Theme.Palette.accent)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - 状态图形

/// 行尾的状态图形。成功不放图形；运行是底环上一段转动的蓝弧（减弱动态效果时是三个静止的点），
/// 排队是虚线环，未成功是一个小红点。
enum StatusGlyph {
    static var runningTrack: GlyphGeometry {
        GlyphGeometry { $0.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 11, height: 11)) }
    }

    /// 运行时蓝弧扫过的一圈的几分之几：从正上方顺时针到正右方。
    static let runningSweep = 0.25

    /// 转圈在 date 这一刻转到的角度（转一圈 period 秒）；跑完时转圈停在这里。
    static func spinAngle(at date: Date, period: Double = Theme.Motion.Duration.spin) -> Angle {
        let turns = date.timeIntervalSinceReferenceDate / period
        return .degrees((turns - turns.rounded(.down)) * 360)
    }

    /// 从正上方顺时针扫过 sweep 圈的弧：运行时是四分之一圈，跑完补圈时一路到整圈。
    static func runningArc(sweep: Double = runningSweep) -> GlyphGeometry {
        GlyphGeometry {
            $0.addArc(center: CGPoint(x: 8, y: 8), radius: 5.5, startAngle: .degrees(-90),
                      endAngle: .degrees(-90 + 360 * sweep), clockwise: false)
        }
    }

    /// 减弱动态效果时的运行图形：横梁位置上三个点，和菜单栏“运行”态同一套几何；不画底环，免得和排队的虚线环同形。
    static var runningDotCenters: [CGPoint] {
        HMark.barDots(phase: 0, left: 8 - HMark.half, right: 8 + HMark.half).map { CGPoint(x: $0, y: 8) }
    }

    /// 点比菜单栏的略大（直径 2.4 格），14pt 下仍看得清。
    static var runningDots: GlyphGeometry { GlyphGeometry(fill: GlyphGeometry.dots(runningDotCenters, radius: 1.2)) }

    static var queued: GlyphGeometry {
        var ring = Path()
        ring.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 11, height: 11))
        return GlyphGeometry(strokes: [.init(path: ring, dash: [2.1, 2.3])])
    }
}

/// 运行图形。减弱动态效果时不转（循环换成静止、形状仍能区分的图形），系统设置一改立即换。
/// stopped 是跑完那一刻：转圈停在那个角度，蓝弧扫过 sweep 圈（跑完补圈时用）；nil 是还在转。
struct RunningGlyph: View {
    enum Style: Equatable {
        case spinner, dots

        init(reduceMotion: Bool) { self = reduceMotion ? .dots : .spinner }
    }

    struct Stop: Equatable {
        var angle: Angle
        var sweep: Double
    }

    var stopped: Stop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch Style(reduceMotion: reduceMotion) {
        case .dots:
            GlyphView(geometry: StatusGlyph.runningDots, size: Theme.Metric.glyph)
                .foregroundStyle(Theme.Palette.accent)
        case .spinner:
            ZStack {
                GlyphView(geometry: StatusGlyph.runningTrack, size: Theme.Metric.glyph)
                    .foregroundStyle(Theme.Palette.line)
                if let stopped {
                    arc(sweep: stopped.sweep).rotationEffect(stopped.angle)
                } else {
                    Spinning(period: Theme.Motion.Duration.spin) { arc(sweep: StatusGlyph.runningSweep) }
                }
            }
        }
    }

    private func arc(sweep: Double) -> some View {
        GlyphView(geometry: StatusGlyph.runningArc(sweep: sweep), size: Theme.Metric.glyph)
            .foregroundStyle(Theme.Palette.accent)
    }
}

struct QueuedGlyph: View {
    var body: some View {
        GlyphView(geometry: StatusGlyph.queued, size: Theme.Metric.glyph)
            .foregroundStyle(Theme.Palette.faint)
    }
}

struct BadDot: View {
    var body: some View {
        Circle()
            .fill(Theme.Palette.bad)
            .frame(width: Theme.Metric.badDot, height: Theme.Metric.badDot)
            .padding(.horizontal, Theme.Space.dotMargin)
            .accessibilityHidden(true)
    }
}

/// 匀速旋转。减弱动态效果时调用方换成静止的图形，不用它。
struct Spinning<Content: View>: View {
    let period: Double
    @ViewBuilder let content: Content

    var body: some View {
        TimelineView(.animation) { ctx in
            content.rotationEffect(StatusGlyph.spinAngle(at: ctx.date, period: period))
        }
    }
}

// MARK: - 控件图标

/// 控件图标：16 格、1.5 线宽、圆头，几何照抄原型 shared.js 的 ICONS。
enum Icon {
    case chevronRight, chevronLeft, chevronDown, updown, more, folder, external
    case pause, play, log, gear, stack, bell, power, check, plus
    /// 系统设置引导：往上指向系统设置窗口，和关掉浮窗。
    case arrowUp, close

    var geometry: GlyphGeometry {
        switch self {
        case .chevronRight:
            GlyphGeometry { $0.addLines([CGPoint(x: 6, y: 3.5), CGPoint(x: 10.5, y: 8), CGPoint(x: 6, y: 12.5)]) }
        case .chevronLeft:
            GlyphGeometry { $0.addLines([CGPoint(x: 10, y: 3.5), CGPoint(x: 5.5, y: 8), CGPoint(x: 10, y: 12.5)]) }
        case .chevronDown:
            GlyphGeometry { $0.addLines([CGPoint(x: 3.5, y: 6), CGPoint(x: 8, y: 10.5), CGPoint(x: 12.5, y: 6)]) }
        case .updown:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 5.2, y: 6.3), CGPoint(x: 8, y: 3.5), CGPoint(x: 10.8, y: 6.3)])
                $0.addLines([CGPoint(x: 5.2, y: 9.7), CGPoint(x: 8, y: 12.5), CGPoint(x: 10.8, y: 9.7)])
            }
        case .more:
            GlyphGeometry(fill: GlyphGeometry.dots([CGPoint(x: 3.5, y: 8), CGPoint(x: 8, y: 8), CGPoint(x: 12.5, y: 8)], radius: 1.1))
        case .folder:
            GlyphGeometry {
                $0.move(to: CGPoint(x: 2, y: 8))
                $0.addArc(tangent1End: CGPoint(x: 2, y: 3.5), tangent2End: CGPoint(x: 5.9, y: 3.5), radius: 1.1)
                $0.addLine(to: CGPoint(x: 5.9, y: 3.5))
                $0.addLine(to: CGPoint(x: 7.4, y: 5))
                $0.addArc(tangent1End: CGPoint(x: 14, y: 5), tangent2End: CGPoint(x: 14, y: 13), radius: 1.1)
                $0.addArc(tangent1End: CGPoint(x: 14, y: 13), tangent2End: CGPoint(x: 2, y: 13), radius: 1.1)
                $0.addArc(tangent1End: CGPoint(x: 2, y: 13), tangent2End: CGPoint(x: 2, y: 3.5), radius: 1.1)
                $0.closeSubpath()
            }
        case .external:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 6.5, y: 4), CGPoint(x: 12, y: 4), CGPoint(x: 12, y: 9.5)])
                $0.addLines([CGPoint(x: 12, y: 4), CGPoint(x: 4.5, y: 11.5)])
            }
        case .pause:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 6, y: 4), CGPoint(x: 6, y: 12)])
                $0.addLines([CGPoint(x: 10, y: 4), CGPoint(x: 10, y: 12)])
            }
        case .play:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 5.5, y: 3.8), CGPoint(x: 5.5, y: 12.2), CGPoint(x: 12.5, y: 8)])
                $0.closeSubpath()
            }
        case .log:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 4, y: 2.5), CGPoint(x: 9.5, y: 2.5), CGPoint(x: 12, y: 5), CGPoint(x: 12, y: 13.5), CGPoint(x: 4, y: 13.5)])
                $0.closeSubpath()
                $0.addLines([CGPoint(x: 9.5, y: 2.5), CGPoint(x: 9.5, y: 5), CGPoint(x: 12, y: 5)])
                $0.addLines([CGPoint(x: 6, y: 8), CGPoint(x: 10, y: 8)])
                $0.addLines([CGPoint(x: 6, y: 10.5), CGPoint(x: 10, y: 10.5)])
            }
        case .gear:
            // 齿轮：一圈粗虚线做齿，里面一个环。
            GlyphGeometry(strokes: [
                .init(path: Self.circle(radius: 5.3), width: 2.2, dash: [2.08, 2.08], cap: .butt),
                .init(path: Self.circle(radius: 3.4)),
            ])
        case .stack:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 8, y: 2.5), CGPoint(x: 13.5, y: 5.2), CGPoint(x: 8, y: 8), CGPoint(x: 2.5, y: 5.2)])
                $0.closeSubpath()
                $0.addLines([CGPoint(x: 2.5, y: 8), CGPoint(x: 8, y: 10.8), CGPoint(x: 13.5, y: 8)])
                $0.addLines([CGPoint(x: 2.5, y: 10.8), CGPoint(x: 8, y: 13.5), CGPoint(x: 13.5, y: 10.8)])
            }
        case .bell:
            GlyphGeometry {
                $0.move(to: CGPoint(x: 8, y: 2.5))
                $0.addArc(tangent1End: CGPoint(x: 4.5, y: 2.5), tangent2End: CGPoint(x: 4.5, y: 6), radius: 3.5)
                for point in [CGPoint(x: 4.5, y: 8.3), CGPoint(x: 3.3, y: 10.5), CGPoint(x: 12.7, y: 10.5), CGPoint(x: 11.5, y: 8.3), CGPoint(x: 11.5, y: 6)] {
                    $0.addLine(to: point)
                }
                $0.addArc(tangent1End: CGPoint(x: 11.5, y: 2.5), tangent2End: CGPoint(x: 8, y: 2.5), radius: 3.5)
                $0.closeSubpath()
                $0.move(to: CGPoint(x: 6.6, y: 12.6))
                $0.addQuadCurve(to: CGPoint(x: 9.4, y: 12.6), control: CGPoint(x: 8, y: 14.5))
            }
        case .power:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 8, y: 2.5), CGPoint(x: 8, y: 7.5)])
                $0.move(to: CGPoint(x: 11.1, y: 4.4))
                $0.addArc(center: CGPoint(x: 8, y: 7.8), radius: 4.6, startAngle: .degrees(-47.6), endAngle: .degrees(227.6), clockwise: false)
            }
        case .check:
            GlyphGeometry { $0.addLines([CGPoint(x: 3.5, y: 8.5), CGPoint(x: 6.5, y: 11.5), CGPoint(x: 12.5, y: 4.5)]) }
        case .plus:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 8, y: 3), CGPoint(x: 8, y: 13)])
                $0.addLines([CGPoint(x: 3, y: 8), CGPoint(x: 13, y: 8)])
            }
        case .arrowUp:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 8, y: 13), CGPoint(x: 8, y: 3.5)])
                $0.addLines([CGPoint(x: 3.5, y: 8), CGPoint(x: 8, y: 3.5), CGPoint(x: 12.5, y: 8)])
            }
        case .close:
            GlyphGeometry {
                $0.addLines([CGPoint(x: 4.5, y: 4.5), CGPoint(x: 11.5, y: 11.5)])
                $0.addLines([CGPoint(x: 11.5, y: 4.5), CGPoint(x: 4.5, y: 11.5)])
            }
        }
    }

    func view(size: CGFloat) -> GlyphView {
        GlyphView(geometry: geometry, size: size)
    }

    private static func circle(radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: 8 - radius, y: 8 - radius, width: radius * 2, height: radius * 2))
    }
}
