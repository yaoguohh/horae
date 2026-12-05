import AppKit
import UserNotifications

/// 设置里的“通知”：什么时候发系统通知。只有 app 发通知，所以策略只存在 app 这里。
enum NotifyPolicy: String, CaseIterable, Identifiable {
    case everyRound, unsuccessful, never

    /// UserDefaults 的键。
    static let key = "notifyPolicy"
    /// 默认只在有来源没更新成功时提醒：后台工具更新成功不需要打扰用户。
    static let standard = NotifyPolicy.unsuccessful

    var id: String { rawValue }

    var label: String {
        switch self {
        case .everyRound: "每次更新后"
        case .unsuccessful: "仅未成功时"
        case .never: "从不"
        }
    }

    /// 设置页“登录时打开”的说明：通知只由 app 发，app 常驻才收得到，说明讲常驻换来什么。
    /// 用词和这三档一样，“未成功”包括超时。从不发通知时只剩常驻。
    var loginNote: String {
        switch self {
        case .everyRound: "常驻菜单栏，每次更新后发通知"
        case .unsuccessful: "常驻菜单栏，未成功时发通知"
        case .never: "常驻菜单栏"
        }
    }

    /// 存着的值；没存过或认不出（旧版本存的 on_change 之类）时用默认。
    static func stored(_ raw: String?) -> NotifyPolicy {
        raw.flatMap(NotifyPolicy.init(rawValue:)) ?? standard
    }

    static var current: NotifyPolicy { stored(UserDefaults.standard.string(forKey: key)) }

    /// 系统设置里关了 Horae 的通知（systemOff），而这一档要发：设置页的通知一行改成去系统设置打开。选了“从不”就不提。
    func blockedBySystem(systemOff: Bool) -> Bool { systemOff && self != .never }
}

/// 一轮结束后发的系统通知：标题与弹窗头部同一套说法，正文每项一行。
struct RunNotice: Equatable {
    var title: String
    var body: String
    /// 有未成功时出声；更新成功不打扰。
    var alerting: Bool
    /// 点“查看日志”时定位的来源：第一个未成功的，都成功时是这一轮的第一项。
    var source: String
    var finishedAt: Date

    /// 随通知带上的定位信息，点按时由 NoticeTap 读回。
    var userInfo: [String: Any] {
        [NoticeTap.sourceKey: source, NoticeTap.roundKey: finishedAt.timeIntervalSinceReferenceDate]
    }

    /// 按通知设置决定这一轮发什么，nil 是不发。检查时没有到期来源（ran == 0）的轮次一律不发。
    /// recovered 是这一轮里由未成功转为成功的来源（Board.recovered）。“仅未成功时”也发恢复：
    /// 失败的通知发出去了，修好了也该告诉同一个人。
    init?(_ lastRun: LastRun, policy: NotifyPolicy, recovered: [String] = []) {
        guard lastRun.summary.ran > 0, let first = lastRun.steps.first else { return nil }
        let failed = lastRun.steps.filter(\.isUnsuccessful)
        let back = lastRun.steps.filter { recovered.contains($0.id) }
        switch policy {
        case .never: return nil
        case .unsuccessful where failed.isEmpty && back.isEmpty: return nil
        case .everyRound, .unsuccessful: break
        }
        // 系统会在标题上方写出 app 名，这里不再重复“Horae”。
        title = switch failed.count {
        case 0: back.isEmpty ? "更新完成" : Board.recoveredPhrase(back.map(\.label))
        case 1: Format.adjoin(failed[0].label, "更新\(Self.word(failed[0].status))")
        default: "\(failed.count) 项需要处理"
        }
        body = lastRun.steps.map { Self.line($0, recovered: recovered.contains($0.id)) }.joined(separator: "\n")
        alerting = !failed.isEmpty
        source = (failed.first ?? first).id
        finishedAt = lastRun.finishedAt
    }

    // 每步一行“来源 状态 · 耗时”。
    private static func line(_ step: StepReport, recovered: Bool) -> String {
        let state = recovered ? "已恢复" : step.tolerated == true ? Board.toleratedWord : word(step.status)
        return "\(Format.adjoin(step.label, state)) · \(Format.duration(step.duration))"
    }

    private static func word(_ status: String) -> String {
        switch status {
        case "success": "成功"
        case "timeout": "超时"
        default: "失败"
        }
    }
}

/// 点了通知的哪里：通知本身打开弹窗；“查看日志”打开日志页，定位到那一轮里那个来源的记录。
enum NoticeTap: Equatable, Sendable {
    case popover
    /// 升级前发出的通知没有定位信息，两项都是 nil，只打开日志。
    case log(source: String?, finishedAt: Date?)

    static let category = "HORAE_RUN"
    static let openLogAction = "OPEN_LOG"
    static let sourceKey = "source"
    static let roundKey = "finishedAt"

    /// 关掉通知（dismiss）之类的动作不打开任何东西，为 nil。
    init?(action: String, userInfo: [AnyHashable: Any]) {
        switch action {
        case UNNotificationDefaultActionIdentifier:
            self = .popover
        case Self.openLogAction:
            let round = (userInfo[Self.roundKey] as? Double).map(Date.init(timeIntervalSinceReferenceDate:))
            self = .log(source: userInfo[Self.sourceKey] as? String, finishedAt: round)
        default:
            return nil
        }
    }
}

// Notifier：原生通知。发不发、发什么由 RunNotice 按设置决定，这里只负责发，并把点按交给 onTap。
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onTap: (NoticeTap) -> Void = { _ in }
    /// 弹窗开着没有：开着时通知只进通知中心。
    var popoverShown: () -> Bool = { false }

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let openLog = UNNotificationAction(identifier: NoticeTap.openLogAction, title: "查看日志", options: [.foreground])
        let cat = UNNotificationCategory(identifier: NoticeTap.category, actions: [openLog], intentIdentifiers: [])
        center.setNotificationCategories([cat])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// 系统设置里关了 Horae 的通知：拒绝过授权框，或之后关掉了“允许通知”。还没问过（notDetermined）不算，启动时会问。
    nonisolated static func systemOff() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func post(_ notice: RunNotice) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.categoryIdentifier = NoticeTap.category
        content.userInfo = notice.userInfo
        if notice.alerting {
            content.sound = .default
            content.interruptionLevel = .timeSensitive
        }
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    /// app 在前台时怎么呈现通知。弹窗开着时用户正看着结果（HIG《Notifications》：别为眼前的事再发通知），
    /// 只进通知中心、不出声；关着时照常弹横幅并留在通知中心，声音只在通知自己带了时才响。
    nonisolated static func presentation(popoverShown: Bool) -> UNNotificationPresentationOptions {
        popoverShown ? [.list] : [.banner, .list, .sound]
    }

    // 系统不保证在主线程调用这两个回调：不隔离，读完通知再回到主线程。
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        await Self.presentation(popoverShown: isPopoverShown())
    }

    private func isPopoverShown() -> Bool { popoverShown() }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        guard let tap = NoticeTap(action: response.actionIdentifier, userInfo: content.userInfo) else { return }
        await handle(tap)
    }

    private func handle(_ tap: NoticeTap) { onTap(tap) }
}
