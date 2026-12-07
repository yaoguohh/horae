import AppKit
@testable import Horae
import Testing

struct MenuBarMarkTests {
    // 立柱中心离中线 3.5 格、线宽 2：2x 下边缘本来就在像素边上；1x 下要往外吸到 4，整个标志仍居中。
    @Test func stemsSnapOutwardToWholePixels() {
        #expect(HMark.stemHalfSpan(weight: 2, pixels: 2) == 3.5)
        #expect(HMark.stemHalfSpan(weight: 2, pixels: 1) == 4)
        let half = HMark.stemHalfSpan(weight: 2, pixels: 1.5)
        let left = (8 - half) * 1.5 - 1.5, right = (8 + half) * 1.5 + 1.5
        #expect(abs(left - left.rounded()) < 1e-9 && abs(right - right.rounded()) < 1e-9)
    }

    // 画进 1x 的 16 × 16 位图：立柱那两列是实的，两边各一列是空的，没有半透明的虚边（取下半段，右柱上端断开了）。
    @MainActor @Test func oneXStemsAreCrisp() throws {
        let alpha = try oneX(.still(.idle))
        #expect([alpha(3, 11), alpha(4, 11), alpha(11, 11), alpha(12, 11)] == [1, 1, 1, 1])
        #expect([alpha(2, 11), alpha(5, 11), alpha(10, 11), alpha(13, 11)] == [0, 0, 0, 0])
    }
}

/// 把菜单栏标志的一帧画进 1x 的 16 × 16 位图，返回按像素取不透明度的函数（y 从上往下数）。
@MainActor
private func oneX(_ frame: MarkFrame) throws -> (Int, Int) -> CGFloat {
    let rep = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    rep.size = NSSize(width: 16, height: 16)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    HMark.menuBarImage(frame).draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
    NSGraphicsContext.restoreGraphicsState()
    return { x, y in rep.colorAt(x: x, y: y)?.alphaComponent ?? -1 }
}

struct StemDotTests {
    // 右柱断开成的点和横梁上的点一样大，和右柱同一条中线、和立柱端头齐平；1x 下跟着立柱吸到整像素。
    @Test func stemDotMatchesTheBarDots() {
        #expect(HMark.geometry(.still(.idle)).fill.boundingRect == CGRect(x: 10.5, y: 2, width: 2, height: 2))
        #expect(HMark.geometry(.still(.attention)).fill.boundingRect == CGRect(x: 10.5, y: 12, width: 2, height: 2))
        #expect(HMark.geometry(.still(.idle), pixels: 1).fill.boundingRect == CGRect(x: 11, y: 2, width: 2, height: 2))
        #expect(HMark.geometry(.still(.attention), pixels: 2).fill.boundingRect == CGRect(x: 10.5, y: 12, width: 2, height: 2))
        // 运行态的点在走，每一帧都吸附：所有点的外框边落在整像素上。
        for step in 0..<10 {
            let dots = HMark.geometry(.running(phase: Double(step) / 10), pixels: 1).fill.boundingRect
            for edge in [dots.minX, dots.minY, dots.maxX, dots.maxY] {
                #expect(abs(edge - edge.rounded()) < 1e-9)
            }
        }
    }

    // 空闲：右柱上端断开成点，点和柱之间空一行；右柱下半段和左柱是完整的。
    @MainActor @Test func idleBreaksTheTopOfTheRightStem() throws {
        let alpha = try oneX(.still(.idle))
        #expect([alpha(11, 2), alpha(12, 3)].allSatisfy { $0 > 0.5 })
        #expect([alpha(11, 4), alpha(12, 4)] == [0, 0])
        #expect([alpha(12, 12), alpha(4, 3)] == [1, 1])
    }

    // 需要处理：右柱下端断开成点，和空闲上下对称；右柱上半段是完整的。
    @MainActor @Test func attentionBreaksTheBottomOfTheRightStem() throws {
        let alpha = try oneX(.still(.attention))
        #expect([alpha(11, 13), alpha(12, 12)].allSatisfy { $0 > 0.5 })
        #expect([alpha(11, 11), alpha(12, 11)] == [0, 0])
        #expect([alpha(12, 3), alpha(4, 12)] == [1, 1])
    }

    // 运行、已暂停、转场帧都不断开右柱；弹窗头部的标志是不带点的完整 H。
    @Test func onlyIdleAndAttentionBreakTheStem() {
        let whole = CGRect(x: 4.5, y: 3, width: 7, height: 10)
        for frame: MarkFrame in [.still(.paused), .bridging(phase: 0, step: 2), .parting(step: 1), .joining(step: 2)] {
            #expect(HMark.geometry(frame).fill.isEmpty)
            #expect(HMark.geometry(frame).strokes.map(\.path.boundingRect) == [whole])
        }
        let letter = HMark.letter(weight: 2)
        #expect(letter.fill.isEmpty)
        #expect(letter.strokes.map(\.path.boundingRect) == [whole])
        #expect(HMark.bar(.still(.idle)) == [4.5...11.5])
    }
}

struct TypefaceTests {
    // 首选语言不是简体中文时，汉字也先回退到简体字形，不跟着首选语言换成日文或繁体字形：
    // 级联表里简体中文的回退排在日文、繁体之前。
    @Test func hanFallsBackToSimplifiedChineseFirst() throws {
        for font in [Theme.Typeface.nsFont(13), Theme.Typeface.nsFont(11, .semibold), Theme.Typeface.nsFont(11, monospaced: true)] {
            let cascade = try #require(font.fontDescriptor.object(forKey: .cascadeList) as? [NSFontDescriptor])
            let names = cascade.compactMap { $0.object(forKey: .name) as? String }
            let sc = try #require(names.firstIndex { $0.hasPrefix(".AppleSimplifiedChineseFont") })
            let others = names.indices.filter { names[$0].hasPrefix(".AppleJapaneseFont") || names[$0].hasPrefix(".AppleTraditionalChineseFont") }
            #expect(!others.isEmpty && others.allSatisfy { sc < $0 })
        }
    }
}

struct RunningGlyphTests {
    // 减弱动态效果时不转圈，也不画底环加一段弧（那是确定进度环的样子，读起来像“完成 25%”），换成三个静止的点。
    @Test func reduceMotionShowsStillDots() {
        #expect(RunningGlyph.Style(reduceMotion: true) == .dots)
        #expect(RunningGlyph.Style(reduceMotion: false) == .spinner)
    }

    // 三个点和菜单栏“运行”态横梁上的点同一套几何：立柱之间每隔 3.5 格一个，落在横梁上。
    @Test func dotsShareTheMenuBarGeometry() {
        #expect(HMark.barDots(phase: 0, left: 4.5, right: 11.5) == [4.5, 8, 11.5])
        #expect(StatusGlyph.runningDotCenters == [4.5, 8, 11.5].map { CGPoint(x: $0, y: 8) })
        #expect(StatusGlyph.runningDots.strokes.isEmpty)
    }
}

struct MarkTransitionTests {
    // 只有三种转场：跑完时点拉成线、接上横梁；暂停时横梁从中间断开、缩回立柱；恢复时反过来。其余直接切换。
    @Test func onlyThreeChangesAnimate() {
        #expect(MarkFrame.transition(from: .running, to: .idle, phase: 0.3, reduceMotion: false)
            == [.bridging(phase: 0.3, step: 1), .bridging(phase: 0.3, step: 2)])
        #expect(MarkFrame.transition(from: .idle, to: .paused, phase: 0, reduceMotion: false) == [.parting(step: 1), .parting(step: 2)])
        #expect(MarkFrame.transition(from: .paused, to: .idle, phase: 0, reduceMotion: false) == [.joining(step: 1), .joining(step: 2)])
        let direct: [(OverallState, OverallState)] = [(.idle, .running), (.idle, .attention), (.running, .attention),
                                                      (.attention, .idle), (.running, .paused), (.paused, .running)]
        for (from, to) in direct {
            #expect(MarkFrame.transition(from: from, to: to, phase: 0.3, reduceMotion: false).isEmpty)
        }
    }

    // 减弱动态效果时全部直接切换。
    @Test func reduceMotionSwitchesDirectly() {
        for (from, to) in [(OverallState.running, OverallState.idle), (.idle, .paused), (.paused, .idle)] {
            #expect(MarkFrame.transition(from: from, to: to, phase: 0.3, reduceMotion: true).isEmpty)
        }
    }

    // 转场连同终态每帧停 markFrame，一次不超过 0.45 秒。
    @Test func transitionsStayWithinTheBudget() {
        for (from, to) in [(OverallState.running, OverallState.idle), (.idle, .paused), (.paused, .idle)] {
            let frames = MarkFrame.transition(from: from, to: to, phase: 0, reduceMotion: false).count + 1
            #expect(Double(frames) * Theme.Motion.Duration.markFrame <= 0.45 + 1e-9)
        }
    }

    // 转场帧不带新含义：读屏说的是要去的那个状态。
    @Test func transitionFramesSpeakForTheirTarget() {
        #expect(MarkFrame.bridging(phase: 0, step: 1).state == .idle)
        #expect(MarkFrame.parting(step: 1).state == .paused)
        #expect(MarkFrame.joining(step: 1).state == .idle)
        #expect(MarkFrame.running(phase: 0.4).state == .running)
    }

    @Test func partingOpensFromTheMiddleAndJoiningCloses() {
        let full = HMark.bar(.still(.idle))
        #expect(full == [4.5...11.5])
        #expect(HMark.bar(.still(.paused)).isEmpty)
        let gap = { (frame: MarkFrame) -> CGFloat in
            let bar = HMark.bar(frame)
            return bar.count == 2 ? bar[1].lowerBound - bar[0].upperBound : 0
        }
        #expect(0 < gap(.parting(step: 1)) && gap(.parting(step: 1)) < gap(.parting(step: 2)))
        #expect(HMark.bar(.joining(step: 1)) == HMark.bar(.parting(step: 2)))
        #expect(HMark.bar(.joining(step: 2)) == HMark.bar(.parting(step: 1)))
        // 两段关于中线对称，各自贴着立柱。
        let parted = HMark.bar(.parting(step: 1))
        #expect(parted[0].lowerBound == 4.5 && parted[1].upperBound == 11.5)
        #expect(abs((8 - parted[0].upperBound) - (parted[1].lowerBound - 8)) < 1e-9)
    }

    // 点停在原位，拉成越来越长的线段，都在两根立柱之间。
    @Test func bridgingStretchesTheDotsInPlace() {
        let dots = HMark.barDots(phase: 0.3, left: 4.5, right: 11.5)
        let first = HMark.bar(.bridging(phase: 0.3, step: 1)), second = HMark.bar(.bridging(phase: 0.3, step: 2))
        #expect(first.count == dots.count && second.count == dots.count)
        for i in dots.indices {
            #expect(first[i].contains(dots[i]) && second[i].lowerBound <= first[i].lowerBound && first[i].upperBound <= second[i].upperBound)
            #expect(second[i].lowerBound >= 4.5 && second[i].upperBound <= 11.5)
        }
        #expect(second.map { $0.upperBound - $0.lowerBound }.reduce(0, +) > first.map { $0.upperBound - $0.lowerBound }.reduce(0, +))
    }

    // 减弱动态效果：运行时点停在原位不走，跑完直接画成完整的 H。
    @MainActor @Test func clockHoldsStillWhenMotionIsReduced() {
        let clock = MarkClock(reduceMotion: true)
        clock.show(.running)
        #expect(clock.frame == .running(phase: 0))
        clock.show(.idle)
        #expect(clock.frame == .still(.idle))
        clock.show(.paused)
        #expect(clock.frame == .still(.paused))
    }

    // 第一次直接画出来，不播转场；之后的转场先停在原样，由计时器一帧帧推。
    @MainActor @Test func clockStartsWithoutATransition() {
        let clock = MarkClock(reduceMotion: false)
        clock.show(.paused)
        #expect(clock.frame == .still(.paused))
        clock.show(.idle)
        #expect(clock.frame == .still(.paused))
    }

    // 转场播完要停在终态上：跑完、恢复后右柱上端断开成点，暂停后只剩两根立柱，不能停在最后一帧转场。
    @MainActor @Test(arguments: [(OverallState.running, OverallState.idle), (.idle, .paused), (.paused, .idle)])
    func clockSettlesOnTheEndState(from: OverallState, to: OverallState) async throws {
        let clock = MarkClock(reduceMotion: false)
        clock.show(from)
        clock.show(to)
        let deadline = Date().addingTimeInterval(2)
        while clock.frame != .still(to), Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(clock.frame == .still(to))
    }
}
