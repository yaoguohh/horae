import Foundation
@testable import Horae
import Testing
import UserNotifications

func stepReport(_ id: String, _ status: String = "success", label: String? = nil, duration: String = "48s") -> StepReport {
    StepReport(id: id, label: label ?? id, status: status, exitCode: status == "success" ? 0 : 1,
               duration: duration, outputTail: nil)
}

func lastRun(_ steps: [StepReport], skipped: Int = 0, finishedAt: Date = fixedNow) -> LastRun {
    let failed = steps.filter { $0.status == "failure" }.count
    let timeout = steps.filter { $0.status == "timeout" }.count
    return LastRun(
        finishedAt: finishedAt,
        summary: RunSummary(ran: steps.count, ok: steps.count - failed - timeout, failed: failed, timeout: timeout, skipped: skipped),
        steps: steps
    )
}

struct NotifyPolicyTests {
    // 旧版本存过的 on_change、always、on_failure 都认不出，回到默认；“从不”原样保留。
    @Test func storedValueFallsBackToUnsuccessfulOnly() {
        #expect(NotifyPolicy.stored(nil) == .unsuccessful)
        #expect(NotifyPolicy.stored("on_change") == .unsuccessful)
        #expect(NotifyPolicy.stored("never") == .never)
        #expect(NotifyPolicy.stored("everyRound") == .everyRound)
    }

    @Test func labelsReadAsTheSettingsMenu() {
        #expect(NotifyPolicy.allCases.map(\.label) == ["每次更新后", "仅未成功时", "从不"])
    }
}

struct LoginNoteTests {
    // “登录时打开”的说明讲 app 常驻能换来什么，随通知设置变；用词和通知的三档一样，超时也算未成功。
    @Test func loginNoteFollowsTheNotificationSetting() {
        #expect(NotifyPolicy.unsuccessful.loginNote == "常驻菜单栏，未成功时发通知")
        #expect(NotifyPolicy.everyRound.loginNote == "常驻菜单栏，每次更新后发通知")
        #expect(NotifyPolicy.never.loginNote == "常驻菜单栏")
    }
}

struct RunNoticePolicyTests {
    private let clean = lastRun([stepReport("brew")])
    private let failing = lastRun([stepReport("brew"), stepReport("npm", "timeout")])

    // 每 5 分钟一次的检查没有到期来源时也会写 last-run.json，这种轮次什么都不发。
    @Test func emptyCheckNeverNotifies() {
        let empty = lastRun([], skipped: 7)
        for policy in NotifyPolicy.allCases {
            #expect(RunNotice(empty, policy: policy) == nil)
        }
    }

    @Test func neverStaysSilent() {
        #expect(RunNotice(failing, policy: .never) == nil)
    }

    @Test func unsuccessfulOnlySkipsCleanRounds() {
        #expect(RunNotice(clean, policy: .unsuccessful) == nil)
        #expect(RunNotice(failing, policy: .unsuccessful) != nil)
    }

    @Test func everyRoundReportsSuccessToo() {
        #expect(RunNotice(clean, policy: .everyRound) != nil)
    }
}

struct RunNoticeTextTests {
    @Test func oneFailureNamesTheSourceAndAlerts() {
        let n = RunNotice(lastRun([stepReport("brew", label: "Homebrew"), stepReport("npm", "timeout", label: "npm 全局包")]),
                          policy: .unsuccessful)
        #expect(n?.title == "npm 全局包更新超时")
        #expect(n?.alerting == true)
    }

    @Test func severalFailuresAreCounted() {
        let n = RunNotice(lastRun([stepReport("a", "failure"), stepReport("b", "timeout")]), policy: .unsuccessful)
        #expect(n?.title == "2 项需要处理")
    }

    @Test func successIsQuiet() {
        let n = RunNotice(lastRun([stepReport("brew", label: "Homebrew")]), policy: .everyRound)
        #expect(n?.title == "更新完成")
        #expect(n?.alerting == false)
    }

    @Test func bodyListsEveryStepWithItsDuration() {
        let n = RunNotice(lastRun([stepReport("brew", label: "Homebrew"),
                                   stepReport("npm", "timeout", label: "npm 全局包", duration: "15m0s")]),
                          policy: .everyRound)
        #expect(n?.body == "Homebrew 成功 · 48 秒\nnpm 全局包超时 · 15 分钟")
    }
}

struct RecoveredNoticeTests {
    private let round = lastRun([stepReport("brew", label: "Homebrew"), stepReport("rustup", label: "Rust 工具链", duration: "1m3s")])

    // 容忍下来的失败算成功：“仅未成功时”不发；“每次更新后”照常发，正文那一项写“失败，已容忍”，和日志同一句。
    @Test func toleratedFailureIsNotAFailure() {
        var cask = stepReport("homebrew-cask", label: "Homebrew Cask", duration: "2m31s")
        cask.tolerated = true
        cask.exitCode = 1
        let lr = lastRun([stepReport("brew", label: "Homebrew"), cask])
        #expect(RunNotice(lr, policy: .unsuccessful) == nil)
        let notice = RunNotice(lr, policy: .everyRound)
        #expect(notice?.title == "更新完成")
        #expect(notice?.alerting == false)
        #expect(notice?.body == "Homebrew 成功 · 48 秒\nHomebrew Cask \(Board.toleratedWord) · 2 分 31 秒")
        #expect(Board.toleratedWord == "失败，已容忍")
    }

    @Test func recoveryTitleMatchesTheHeader() {
        let n = RunNotice(round, policy: .everyRound, recovered: ["rustup"])
        #expect(n?.title == "Rust 工具链已恢复")
        #expect(n?.body == "Homebrew 成功 · 48 秒\nRust 工具链已恢复 · 1 分 03 秒")
        #expect(n?.alerting == false)
    }

    @Test func severalRecoveriesAreCounted() {
        #expect(RunNotice(round, policy: .everyRound, recovered: ["brew", "rustup"])?.title == "2 项已恢复")
    }

    // 失败通知发出去了，恢复也要告诉同一个人：“仅未成功时”也发恢复。
    @Test func unsuccessfulOnlyStillReportsRecovery() {
        #expect(RunNotice(round, policy: .unsuccessful, recovered: ["rustup"])?.title == "Rust 工具链已恢复")
    }

    @Test func failuresOutrankRecovery() {
        let mixed = lastRun([stepReport("npm", "timeout", label: "npm 全局包"), stepReport("rustup", label: "Rust 工具链")])
        #expect(RunNotice(mixed, policy: .unsuccessful, recovered: ["rustup"])?.title == "npm 全局包更新超时")
    }
}

struct NoticeTapTests {
    private let failing = lastRun([stepReport("brew"), stepReport("npm", "timeout"), stepReport("rustup", "failure")])

    // “查看日志”定位到第一个未成功的来源；都成功时是这一轮的第一项。
    @Test func logFocusIsTheFirstUnsuccessfulSource() {
        #expect(RunNotice(failing, policy: .unsuccessful)?.source == "npm")
        #expect(RunNotice(lastRun([stepReport("brew"), stepReport("npm")]), policy: .everyRound)?.source == "brew")
    }

    @Test func openLogCarriesTheRoundAndSource() {
        let notice = RunNotice(failing, policy: .unsuccessful)!
        #expect(NoticeTap(action: NoticeTap.openLogAction, userInfo: notice.userInfo) == .log(source: "npm", finishedAt: fixedNow))
    }

    @Test func clickingTheNoticeOpensThePopover() {
        #expect(NoticeTap(action: UNNotificationDefaultActionIdentifier, userInfo: [:]) == .popover)
        #expect(NoticeTap(action: UNNotificationDismissActionIdentifier, userInfo: [:]) == nil)
    }

    // 升级前发出、还留在通知中心里的通知没有这些字段：只打开日志，不定位。
    @Test func olderNoticesOpenTheLogUnfocused() {
        #expect(NoticeTap(action: NoticeTap.openLogAction, userInfo: [:]) == .log(source: nil, finishedAt: nil))
    }
}

struct NotifierDelegateTests {
    // 两个回调用 async 写法实现：签名差一点就只是普通方法，系统不会调用，编译也不报错。
    @MainActor @Test func implementsBothDelegateCallbacks() {
        let notifier = Notifier()
        #expect(notifier.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:))))
        #expect(notifier.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))))
    }
}

struct NoticePresentationTests {
    // 弹窗开着时用户正看着结果，再弹横幅就是同一件事说两遍：只进通知中心，不出声。
    @Test func popoverOpenOnlyListsTheNotice() {
        #expect(Notifier.presentation(popoverShown: true) == [.list])
        #expect(Notifier.presentation(popoverShown: false) == [.banner, .list, .sound])
    }
}
