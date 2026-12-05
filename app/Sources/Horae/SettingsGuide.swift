import AppKit
import SwiftUI

// 系统设置引导：Horae 要的两项授权（通知、后台任务）都是系统设置里的开关，很多人不知道在哪儿。
// 点“打开系统设置”时直接打开那一页，在系统设置窗口下沿贴一张浮窗，写明打开哪个开关，并照着系统设置画出那一行；
// 开关打开后浮窗说“已打开”再收起。做法同 PermissionFlow（trove 用的拖拽浮窗），它只管隐私与安全性里要拖进列表的权限，
// 这两项不在其中，所以自己写。

/// 要带用户打开的开关。
enum GuideTarget: Equatable, Sendable {
    /// 通知里 Horae 那一页的“允许通知”。
    case notifications
    /// 登录项那一页后台活动列表里的 horae（引擎的 LaunchAgent）。
    case background

    /// 系统设置里有这个开关的那一页。通知页按 bundle id 直接打开 Horae 自己的设置。
    func settingsURL(bundleID: String) -> URL {
        switch self {
        case .notifications: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)")!
        case .background: URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
        }
    }
}

/// 浮窗上的字，和照着系统设置画的那一行写什么。系统设置里的叫法随系统版本变，版本由调用方给。
struct GuideCopy: Equatable {
    var title: String
    var detail: String
    var doneTitle = "已打开"
    var doneDetail = "可以关掉系统设置了。"
    /// 系统设置里那一行的名称，和名称下面的小字（没有为 nil）。
    var rowTitle: String
    var rowDetail: String?

    /// policy：通知设置，说打开以后什么时候会收到；checkInterval：后台任务多久起一次检查（装好的 plist 里的）。
    init(_ target: GuideTarget, osMajor: Int, policy: NotifyPolicy, checkInterval: TimeInterval) {
        switch target {
        case .notifications:
            title = "在上面打开“允许通知”"
            detail = policy == .everyRound ? "打开后，每次更新后 Horae 会发通知。" : "打开后，更新没成功时 Horae 会发通知提醒你。"
            rowTitle = "允许通知"
            rowDetail = "Horae"
        case .background:
            // macOS 27 的登录项那一页把“允许在后台”改叫“后台 App 活动”（27.0.1 上看过）。
            let list = osMajor >= 27 ? "后台 App 活动" : "允许在后台"
            title = "在上面的“\(list)”里找到 horae，打开它的开关"
            detail = "列表长时往下滚。打开后，Horae 每 \(Format.gap(checkInterval))检查一次要不要更新。"
            rowTitle = "horae"
            rowDetail = nil
        }
    }
}

/// 浮窗放在哪儿：系统设置窗口下沿，左右和右侧内容区的卡片对齐；放不下时挪回屏幕里，压在窗口下沿上。
enum GuidePlacement {
    /// 卡片离窗口左右边的距离（macOS 27 量的：侧栏 232，卡片外边 20）。
    static let cardLeading: CGFloat = 252
    static let cardTrailing: CGFloat = 20
    /// 离窗口下沿、离屏幕边缘。
    static let gap: CGFloat = 8
    static let screenInset: CGFloat = 8
    static let minWidth: CGFloat = 320

    static func frame(window: CGRect, height: CGFloat, screen: CGRect) -> CGRect {
        let width = max(minWidth, window.width - cardLeading - cardTrailing)
        let x = min(max(window.minX + cardLeading, screen.minX + screenInset), screen.maxX - width - screenInset)
        let y = min(max(window.minY - gap - height, screen.minY + screenInset), screen.maxY - height - screenInset)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// 窗口服务器给的位置以主屏左上角为原点、向下为正；AppKit 以主屏左下角为原点、向上为正。
    static func appKitFrame(cgBounds: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: cgBounds.minX, y: primaryHeight - cgBounds.maxY, width: cgBounds.width, height: cgBounds.height)
    }
}

/// 系统设置的主窗口：位置从窗口服务器读，不用辅助功能权限。
@MainActor
enum SettingsWindow {
    static let bundleID = "com.apple.systempreferences"

    static var app: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    static var isFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
    }

    /// 屏幕上第 0 层、面积最大的那个窗口（AppKit 坐标）；最小化了、在别的桌面上或还没出来时为 nil。
    static func frame(of app: NSRunningApplication) -> CGRect? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let bounds = windows.compactMap { info -> CGRect? in
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == app.processIdentifier,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary)
            else { return nil }
            return rect
        }
        guard let largest = bounds.max(by: { $0.width * $0.height < $1.width * $1.height }),
              let primary = NSScreen.screens.first
        else { return nil }
        return GuidePlacement.appKitFrame(cgBounds: largest, primaryHeight: primary.frame.height)
    }
}

/// 浮窗的内容：写什么、那一行的图标，开关打开了没有。
@MainActor
final class GuideModel: ObservableObject {
    let copy: GuideCopy
    let icon: NSImage
    @Published var done = false
    @Published var width = GuidePlacement.minWidth

    init(copy: GuideCopy, icon: NSImage) {
        self.copy = copy
        self.icon = icon
    }
}

/// 浮窗：左边往上指的箭头（打开后换成勾），说明，右边关掉；下面照着系统设置画出要打开的那一行，开关是开着的样子。
struct GuidePanel: View {
    @ObservedObject var model: GuideModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.guideGap) {
            HStack(spacing: Theme.Space.column) {
                (model.done ? Icon.check : Icon.arrowUp).view(size: Theme.Metric.buttonIcon)
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: Theme.Metric.iconColumn)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Space.subline) {
                    Text(model.done ? model.copy.doneTitle : model.copy.title)
                        .font(Theme.Typeface.title)
                        .foregroundStyle(Theme.Palette.ink)
                    Text(model.done ? model.copy.doneDetail : model.copy.detail)
                        .font(Theme.Typeface.caption)
                        .foregroundStyle(Theme.Palette.dim)
                        .monospacedDigit()
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: close) { Icon.close.view(size: Theme.Metric.buttonIcon) }
                    .buttonStyle(ControlButtonStyle(kind: .square))
                    .accessibilityLabel("关闭引导")
            }
            SettingsRowReplica(icon: model.icon, title: model.copy.rowTitle, detail: model.copy.rowDetail)
        }
        .padding(Theme.Space.guidePad)
        .frame(width: model.width)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.guide, style: .continuous).fill(Theme.Palette.menu))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.guide, style: .continuous)
            .strokeBorder(Theme.Palette.edge, lineWidth: Theme.Metric.hairline))
    }
}

/// 系统设置里要打开的那一行：应用图标、名称、开着的系统开关。只给人认，不能点。
private struct SettingsRowReplica: View {
    let icon: NSImage
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: Theme.Space.guideRowGap) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: Theme.Metric.guideAppIcon, height: Theme.Metric.guideAppIcon)
            VStack(alignment: .leading, spacing: Theme.Space.subline) {
                Text(title).font(Theme.Typeface.body).foregroundStyle(Theme.Palette.ink)
                if let detail {
                    Text(detail).font(Theme.Typeface.caption).foregroundStyle(Theme.Palette.dim)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Capsule()
                .fill(Theme.Palette.systemAccent)
                .frame(width: Theme.Metric.systemSwitchSize.width, height: Theme.Metric.systemSwitchSize.height)
                .overlay(alignment: .trailing) {
                    Circle()
                        .fill(Theme.Palette.switchOffKnob)
                        .frame(width: Theme.Metric.systemKnob, height: Theme.Metric.systemKnob)
                        .shadow(Theme.Shadow.knob)
                        .padding(.trailing, (Theme.Metric.systemSwitchSize.height - Theme.Metric.systemKnob) / 2)
                }
        }
        .padding(.horizontal, Theme.Space.guideRowPadH)
        .padding(.vertical, Theme.Space.guideRowPadV)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.guideRow, style: .continuous).fill(Theme.Palette.plainTint))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("系统设置里的“\(title)”，要打开")
    }
}

/// 开着引导的那一次：打开系统设置那一页，浮窗跟着系统设置窗口走，每秒看一次开关打开了没有。
/// 系统设置在前台时浮窗才露出来；系统设置退出就收起；15 分钟还没打开就不再等。同一时间只有一个引导。
@MainActor
final class SettingsGuide {
    /// 跟随窗口的间隔：窗口拖动时浮窗要跟得上。
    private static let followInterval: TimeInterval = 1.0 / 30
    /// 系统设置从打开到窗口出来最多等多久。
    private static let launchGrace: TimeInterval = 10
    private static let giveUpAfter: TimeInterval = 15 * 60

    private var panel: NSPanel?
    private var model: GuideModel?
    private var follow: Timer?
    private var check: Task<Void, Never>?
    private var openedAt = Date()
    private var sawSettings = false

    /// isDone：开关打开了没有（在后台线程上问系统）；onDone：打开以后，在浮窗说“已打开”的同时调用。
    func open(_ target: GuideTarget, copy: GuideCopy, isDone: @escaping @Sendable () async -> Bool, onDone: @escaping @MainActor () -> Void) {
        close()
        let model = GuideModel(copy: copy, icon: Self.icon(for: target))
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        // Horae 是菜单栏 app，自己几乎不在前台：不能随 app 失去前台一起藏起来。
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: GuidePanel(model: model) { [weak self] in self?.close() })
        self.model = model
        self.panel = panel
        openedAt = Date()
        sawSettings = false
        NSWorkspace.shared.open(target.settingsURL(bundleID: Bundle.main.bundleIdentifier ?? ""))
        follow = Timer.scheduledTimer(withTimeInterval: Self.followInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followSettings() }
        }
        check = Task { [weak self] in
            let deadline = Date().addingTimeInterval(Self.giveUpAfter)
            while !Task.isCancelled, Date() < deadline {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if await isDone() {
                    await self?.finish(onDone)
                    return
                }
            }
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        follow?.invalidate()
        follow = nil
        check?.cancel()
        check = nil
        panel?.orderOut(nil)
        panel = nil
        model = nil
    }

    private func finish(_ onDone: @MainActor () -> Void) async {
        model?.done = true
        onDone()
        try? await Task.sleep(for: .seconds(Theme.Motion.Duration.guideDone))
        guard !Task.isCancelled else { return }
        close()
    }

    private func followSettings() {
        guard let panel, let model else { return }
        guard let app = SettingsWindow.app else {
            // 还没起来时等一会儿；起来过又不在了，是用户关掉了系统设置。
            if sawSettings || Date().timeIntervalSince(openedAt) > Self.launchGrace { close() }
            return
        }
        guard SettingsWindow.isFrontmost, let window = SettingsWindow.frame(of: app) else {
            panel.orderOut(nil)
            return
        }
        sawSettings = true
        let screen = NSScreen.screens.first { $0.frame.intersects(window) } ?? NSScreen.main
        let width = max(GuidePlacement.minWidth, window.width - GuidePlacement.cardLeading - GuidePlacement.cardTrailing)
        if model.width != width { model.width = width }
        let height = panel.contentView?.fittingSize.height ?? 0
        let frame = GuidePlacement.frame(window: window, height: height, screen: screen?.visibleFrame ?? window)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// 那一行在系统设置里的图标：通知是 Horae 自己的；后台任务是引擎那个可执行文件的。
    private static func icon(for target: GuideTarget) -> NSImage {
        switch target {
        case .notifications: NSApp.applicationIconImage
        case .background: NSWorkspace.shared.icon(forFile: Engine.localBinary.path)
        }
    }
}
