import AppKit
import Combine
import MenuBarExtraAccess
import SwiftUI

@main
struct HoraeApp: App {
    @StateObject private var store = Store()
    @StateObject private var updater = Updater()

    var body: some Scene {
        MenuBarExtra {
            // 外观跟随系统的浅色与深色。
            PopoverView()
                .environmentObject(store)
                .environmentObject(updater)
        } label: {
            MenuBarMark(clock: store.markClock)
        }
        // 点通知时由代码打开弹窗：MenuBarExtra 没有一方接口。仍是 MenuBarExtra(.window)，
        // 不换 NSPopover（尖角与定位错位）。MenuBarExtraAccess 要求它是紧跟 MenuBarExtra 的第一个修饰符。
        .menuBarExtraAccess(isPresented: $store.popoverShown)
        .menuBarExtraStyle(.window)
    }
}

/// 菜单栏图标：字母 H 的四态模板图（空闲、运行、需要处理、已暂停）和它们之间的转场帧，只靠形状区分，颜色由系统决定。
private struct MenuBarMark: View {
    @ObservedObject var clock: MarkClock

    var body: some View {
        Image(nsImage: HMark.menuBarImage(clock.frame))
            .accessibilityLabel(clock.frame.state.accessibilityLabel)
    }
}

/// MarkClock 决定菜单栏标志画哪一帧：运行时横梁上的点逐帧右移；状态切换时按 MarkFrame.transition 播几帧转场。
/// MenuBarExtra 的标签里放 TimelineView 会让状态栏项消失，只能用一个被标签单独观察的对象推帧。
/// 减弱动态效果时点不走、转场直接切换；系统设置一改立即生效，不等下一次状态变化。
@MainActor
final class MarkClock: ObservableObject {
    @Published private(set) var frame: MarkFrame = .still(.idle)
    /// 要显示的状态；nil 是还没显示过，第一次直接画，不播转场。
    private var target: OverallState?
    /// 还没画的帧：转场帧加最后的终态，计时器每 markFrame 取一帧，取完才停。
    private var pending: [MarkFrame] = []
    private var reduceMotion: Bool
    private var timer: Timer?
    private var reduceMotionChanges: AnyCancellable?

    init(reduceMotion: Bool = Theme.Motion.reduce) {
        self.reduceMotion = reduceMotion
        reduceMotionChanges = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.setReduceMotion(Theme.Motion.reduce) } }
    }

    func show(_ state: OverallState) {
        guard state != target else { return }
        let from = target
        target = state
        let transition = from.map { MarkFrame.transition(from: $0, to: state, phase: frame.phase, reduceMotion: reduceMotion) } ?? []
        // 有转场时先停在原样（跑完时点停在原位），下一帧再开始变，最后一帧画终态。
        pending = transition.isEmpty ? [] : transition + [resting(state)]
        if pending.isEmpty { frame = resting(state) }
        schedule()
    }

    private func setReduceMotion(_ on: Bool) {
        reduceMotion = on
        if on, let target {
            pending = []
            frame = resting(target)
        }
        schedule()
    }

    /// 一个状态停下来时的样子：运行时点按时钟走，减弱动态效果时停在 0。
    private func resting(_ state: OverallState) -> MarkFrame {
        guard state == .running else { return .still(state) }
        return .running(phase: reduceMotion ? 0 : Date().timeIntervalSinceReferenceDate / Theme.Motion.Duration.bridge)
    }

    /// 转场没播完，或运行中且点要走时开着计时器；否则停掉。
    private func schedule() {
        guard !pending.isEmpty || (target == .running && !reduceMotion) else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Theme.Motion.Duration.markFrame, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
    }

    private func advance() {
        if !pending.isEmpty {
            frame = pending.removeFirst()
        } else if let target {
            frame = resting(target)
        }
        schedule()
    }
}
