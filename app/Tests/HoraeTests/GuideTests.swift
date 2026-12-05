import CoreGraphics
import Foundation
@testable import Horae
import Testing

struct GuideCopyTests {
    // 通知页按 bundle id 直接打开 Horae 自己那一页；后台任务在登录项那一页。
    @Test func opensThePageWithTheSwitch() {
        #expect(GuideTarget.notifications.settingsURL(bundleID: "com.user.horae.app").absoluteString
            == "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=com.user.horae.app")
        #expect(GuideTarget.background.settingsURL(bundleID: "com.user.horae.app").absoluteString
            == "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
    }

    @Test func notificationsNameTheSwitchAndWhatItBrings() {
        let copy = GuideCopy(.notifications, osMajor: 27, policy: .unsuccessful, checkInterval: 300)
        #expect(copy.title == "在上面打开“允许通知”")
        #expect(copy.detail == "打开后，更新没成功时 Horae 会发通知提醒你。")
        #expect(copy.rowTitle == "允许通知")
        #expect(copy.rowDetail == "Horae")
        let every = GuideCopy(.notifications, osMajor: 27, policy: .everyRound, checkInterval: 300)
        #expect(every.detail == "打开后，每次更新后 Horae 会发通知。")
    }

    // macOS 27 起登录项那一页的列表叫“后台 App 活动”，之前叫“允许在后台”；检查间隔照装好的 plist 写。
    @Test func backgroundUsesTheListNameOfThisMacOS() {
        let now = GuideCopy(.background, osMajor: 27, policy: .unsuccessful, checkInterval: 300)
        #expect(now.title == "在上面的“后台 App 活动”里找到 horae，打开它的开关")
        #expect(now.detail == "列表长时往下滚。打开后，Horae 每 5 分钟检查一次要不要更新。")
        #expect(now.rowTitle == "horae")
        #expect(now.rowDetail == nil)
        let older = GuideCopy(.background, osMajor: 15, policy: .unsuccessful, checkInterval: 3600)
        #expect(older.title == "在上面的“允许在后台”里找到 horae，打开它的开关")
        #expect(older.detail == "列表长时往下滚。打开后，Horae 每 1 小时检查一次要不要更新。")
    }

    @Test func doneSaysTheSwitchIsOn() {
        let copy = GuideCopy(.background, osMajor: 27, policy: .unsuccessful, checkInterval: 300)
        #expect(copy.doneTitle == "已打开")
        #expect(copy.doneDetail == "可以关掉系统设置了。")
    }
}

struct GuidePlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1728, height: 1079)

    // 贴在系统设置窗口下沿，左右和右侧内容区的卡片对齐。
    @Test func sitsUnderTheWindowAlignedWithTheCards() {
        let window = CGRect(x: 454, y: 140, width: 740, height: 919)
        let frame = GuidePlacement.frame(window: window, height: 110, screen: screen)
        #expect(frame == CGRect(x: 454 + 252, y: 140 - 8 - 110, width: 740 - 252 - 20, height: 110))
    }

    // 窗口贴着屏幕底边时，浮窗留在屏幕里，压在窗口下沿上。
    @Test func staysOnScreen() {
        let window = CGRect(x: 1100, y: 30, width: 740, height: 919)
        let frame = GuidePlacement.frame(window: window, height: 110, screen: screen)
        #expect(frame.minY == screen.minY + 8)
        #expect(frame.maxX == screen.maxX - 8)
    }

    // 窗口服务器给的是左上角为原点的全局坐标，AppKit 以主屏左下角为原点。
    @Test func convertsWindowServerBounds() {
        let frame = GuidePlacement.appKitFrame(cgBounds: CGRect(x: 454, y: 51, width: 740, height: 919), primaryHeight: 1117)
        #expect(frame == CGRect(x: 454, y: 1117 - 51 - 919, width: 740, height: 919))
    }
}

struct NotificationsOffTests {
    // 系统里关了通知、设置又要发时，设置页的通知一行换成去系统设置的按钮；选了“从不”就不提。
    @Test func onlyMattersWhenHoraeWouldNotify() {
        #expect(NotifyPolicy.unsuccessful.blockedBySystem(systemOff: true))
        #expect(NotifyPolicy.everyRound.blockedBySystem(systemOff: true))
        #expect(!NotifyPolicy.never.blockedBySystem(systemOff: true))
        #expect(!NotifyPolicy.unsuccessful.blockedBySystem(systemOff: false))
    }
}
