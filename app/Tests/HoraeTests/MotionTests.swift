import SwiftUI
@testable import Horae
import Testing

struct ControlMotionTests {
    // 开关圆钮 0.15 秒滑过去，不回弹；减弱动态效果时直接到位（位移不做），轨道换色的淡化照常。
    @Test func knobSlidesUnlessMotionIsReduced() {
        #expect(Theme.Motion.knobSlide(reduceMotion: false) == .easeOut(duration: Theme.Motion.Duration.toggle))
        #expect(Theme.Motion.knobSlide(reduceMotion: true) == nil)
        #expect(Theme.Motion.toggleTint == .easeOut(duration: Theme.Motion.Duration.toggle))
    }

    // 弹出菜单选中后熄一下、亮一下，再淡出；没有位移，减弱动态效果时照旧。整段不超过 0.45 秒。
    @Test func menuExitStaysWithinTheBudget() {
        #expect(Theme.Motion.menuExit == 2 * Theme.Motion.Duration.menuBlink + Theme.Motion.Duration.menuFade)
        #expect(Theme.Motion.menuExit <= 0.45)
        #expect(Theme.Motion.menuFadeOut == .easeIn(duration: Theme.Motion.Duration.menuFade))
    }
}

/// 帧按时刻算，时刻是 Date 相减得来的，比较时留一点浮点误差。
func approx(_ a: RunShift.Frame, _ b: RunShift.Frame) -> Bool {
    abs(a.sweep - b.sweep) < 1e-6 && abs(a.outgoing - b.outgoing) < 1e-6 && abs(a.incoming - b.incoming) < 1e-6
}

struct RunShiftTests {
    private let start = fixedNow

    private func frames(_ shift: RunShift, _ times: [TimeInterval]) -> [RunShift.Frame] {
        times.map { shift.frame(at: start.addingTimeInterval($0)) }
    }

    // 跑完且成功：0.25 秒内蓝弧从四分之一顺时针补成整圈，再用 0.2 秒让整圈淡出、结果淡入，共 0.45 秒。
    @Test func successClosesTheRingThenCrossfades() throws {
        let shift = try #require(RunShift(from: .running, to: .success, reduceMotion: false, start: start))
        let settle = Theme.Motion.Duration.settle, swap = Theme.Motion.Duration.swap
        #expect(shift.duration == settle + swap)
        let f = frames(shift, [0, settle / 2, settle, settle + swap])
        #expect(approx(f[0], RunShift.Frame(sweep: 0.25, outgoing: 1, incoming: 0)))
        #expect(f[1].sweep > 0.25 && f[1].sweep < 1 && f[1].outgoing == 1 && f[1].incoming == 0)
        #expect(approx(f[2], RunShift.Frame(sweep: 1, outgoing: 1, incoming: 0)))
        #expect(approx(f[3], RunShift.Frame(sweep: 1, outgoing: 0, incoming: 1)))
    }

    // 未成功不补圈：转圈先淡出，红点和“失败”“超时”再淡入，共 0.2 秒。
    @Test func failureOnlyFades() throws {
        let shift = try #require(RunShift(from: .running, to: .unsuccessful, reduceMotion: false, start: start))
        let swap = Theme.Motion.Duration.swap
        #expect(shift.duration == swap)
        let f = frames(shift, [0, swap / 4, swap * 3 / 4, swap])
        #expect(f.allSatisfy { $0.sweep == 0.25 })
        #expect(approx(f[0], RunShift.Frame(sweep: 0.25, outgoing: 1, incoming: 0)))
        #expect(f[1].outgoing > 0 && f[1].outgoing < 1 && f[1].incoming == 0)
        #expect(f[2].outgoing == 0 && f[2].incoming > 0 && f[2].incoming < 1)
        #expect(approx(f[3], RunShift.Frame(sweep: 0.25, outgoing: 0, incoming: 1)))
    }

    // 先淡出、再淡入：任何一帧里两套字不会同时看得见，不叠在一起。
    @Test func neverShowsBothAtOnce() throws {
        for (from, to) in [(SourceKind.running, SourceKind.success), (.running, .unsuccessful), (.queued, .running)] {
            let shift = try #require(RunShift(from: from, to: to, reduceMotion: false, start: start))
            let times = stride(from: 0.0, through: shift.duration, by: 0.01)
            #expect(frames(shift, Array(times)).allSatisfy { $0.outgoing < 1e-9 || $0.incoming < 1e-9 })
        }
    }

    // 减弱动态效果：成功也不补圈（运行图形本来就是静止的点），只交叉淡化。
    @Test func reduceMotionSkipsTheRing() throws {
        let shift = try #require(RunShift(from: .running, to: .success, reduceMotion: true, start: start))
        #expect(shift.duration == Theme.Motion.Duration.swap)
        #expect(frames(shift, [0, 0.1, 0.2]).allSatisfy { $0.sweep == 0.25 })
    }

    // 批量运行里下一项开始：转圈淡入 0.15 秒。
    @Test func nextSourceFadesIn() throws {
        let shift = try #require(RunShift(from: .queued, to: .running, reduceMotion: false, start: start))
        #expect(shift.duration == Theme.Motion.Duration.appear)
        let f = frames(shift, [0, Theme.Motion.Duration.appear])
        #expect(approx(f[0], RunShift.Frame(sweep: 0.25, outgoing: 1, incoming: 0)))
        #expect(approx(f[1], RunShift.Frame(sweep: 0.25, outgoing: 0, incoming: 1)))
    }

    // 和运行无关的切换（点了更新进入排队、启用停用）直接换，不加过渡。
    @Test func otherChangesAreInstant() {
        #expect(RunShift(from: .success, to: .queued, reduceMotion: false, start: start) == nil)
        #expect(RunShift(from: .success, to: .disabled, reduceMotion: false, start: start) == nil)
        #expect(RunShift(from: .unsuccessful, to: .success, reduceMotion: false, start: start) == nil)
    }

    @Test func everyShiftStaysWithinTheBudget() throws {
        for (from, to) in [(SourceKind.running, SourceKind.success), (.running, .unsuccessful), (.never, .running)] {
            for reduce in [false, true] {
                #expect(try #require(RunShift(from: from, to: to, reduceMotion: reduce, start: start)).duration <= 0.45 + 1e-9)
            }
        }
    }
}

struct StepEndTests {
    private func current(_ step: String?, running: Bool = true) -> Current {
        Current(running: running, step: step, label: step, index: 1, total: 2, startedAt: fixedNow, lastLines: [])
    }

    // 一步跑完的那一刻（换到下一步，或整轮结束）current 要等 status 读完一起发布；同一步的输出照常即时发布。
    @Test func stepEndsWhenTheRunningStepChangesOrStops() {
        #expect(Store.stepEnded(from: current("brew"), to: current("npm")))
        #expect(Store.stepEnded(from: current("brew"), to: current(nil, running: false)))
        #expect(Store.stepEnded(from: current("brew"), to: nil))
        #expect(!Store.stepEnded(from: current("brew"), to: current("brew")))
        #expect(!Store.stepEnded(from: current(nil, running: false), to: current("brew")))
        #expect(!Store.stepEnded(from: nil, to: nil))
    }
}
