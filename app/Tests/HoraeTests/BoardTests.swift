import Foundation
@testable import Horae
import Testing

func source(_ id: String, status: String = "success", enabled: Bool = true, due: Bool = false) -> Source {
    Source(
        id: id, label: id, enabled: enabled, status: status,
        lastSuccessAt: status == "never" ? nil : fixedNow.addingTimeInterval(-3600),
        lastDuration: "10s", lastExitCode: status == "failure" ? 1 : 0,
        nextDueAt: due ? fixedNow.addingTimeInterval(-60) : fixedNow.addingTimeInterval(3600), due: due
    )
}

func logEntry(_ id: String, status: String = "success", minutesAgo: Double = 30) -> LogEntry {
    LogEntry(time: fixedNow.addingTimeInterval(-minutesAgo * 60), source: id, status: status,
             exitCode: status == "success" ? 0 : 1, duration: "10s", detail: "")
}

func makeBoard(
    engine: EngineState = .ready, sources: [Source] = [], current: Current? = nil, queued: Set<String> = [],
    paused: Bool = false, pausedUntil: Date? = nil, lastRun: LastRun? = nil, log: [LogEntry] = [],
    runAllPending: Bool = false, problems: [ActionTarget: ActionFailure] = [:], stepsRead: Bool = true, logRead: Bool = true,
    background: Background = .loaded, awakeSince: Date? = nil, checkInterval: TimeInterval = 300
) -> Board {
    Board(
        now: fixedNow, engine: engine, sources: sources, current: current, queued: queued, paused: paused,
        pausedUntil: pausedUntil, lastRun: lastRun, steps: [:], stepsRead: stepsRead, log: log, logRead: logRead,
        runAllPending: runAllPending, problems: problems, background: background, awakeSince: awakeSince,
        checkInterval: checkInterval
    )
}

func running(_ id: String) -> Current {
    Current(running: true, step: id, label: id, index: 1, total: 2, startedAt: fixedNow.addingTimeInterval(-30), lastLines: [])
}

struct EngineStatesTests {
    @Test func loadingShowsOnlyTheTitle() {
        let b = makeBoard(engine: .loading)
        #expect(b.content == .loading)
        #expect(b.verdict(at: fixedNow).title == "正在读取来源")
        #expect(b.verdict(at: fixedNow).subtitle.isEmpty)
        #expect(b.headerAction == nil)
        #expect(b.overall == .idle)
    }

    @Test func missingEngineOffersTheInstallGuide() {
        let b = makeBoard(engine: .missing)
        #expect(b.content == .missing)
        #expect(b.verdict(at: fixedNow).title == "没有找到 horae 引擎")
        #expect(b.verdict(at: fixedNow).subtitle == "自动更新没有在运行")
        #expect(b.headerAction == .installGuide)
        #expect(b.overall == .attention)
    }

    @Test func unreadableConfigShowsTheEngineMessage() {
        let message = "加载 recipe 失败: parse recipe: 第 3 行第 9 列: toml: expected character ="
        let b = makeBoard(engine: .unreadable(message), sources: [source("brew")])
        #expect(b.content == .unreadable(message))
        #expect(b.verdict(at: fixedNow).title == "读取来源失败")
        #expect(b.verdict(at: fixedNow).subtitle == "改好之前不会自动更新")
        #expect(b.headerAction == .openRecipe)
        #expect(b.overall == .attention)
    }

    @Test func unusableEngineOffersTheInstallGuide() {
        let b = makeBoard(engine: .unusable("引擎返回的状态无法解析"))
        #expect(b.content == .unusable("引擎返回的状态无法解析"))
        #expect(b.verdict(at: fixedNow).title == "horae 引擎无法使用")
        #expect(b.verdict(at: fixedNow).subtitle == "看不到来源和运行状态")
        #expect(b.headerAction == .installGuide)
        #expect(b.overall == .attention)
    }

    @Test func noSourcesGoesStraightToAdding() {
        let b = makeBoard(engine: .ready)
        #expect(b.content == .empty)
        #expect(b.verdict(at: fixedNow).title == "还没有来源")
        #expect(b.verdict(at: fixedNow).subtitle == "添加后按各自的周期自动更新")
        #expect(b.headerAction == .addSource)
        #expect(b.overall == .idle)
    }

    @Test func sourcesShowTheTable() {
        #expect(makeBoard(sources: [source("brew")], log: [logEntry("brew")]).content == .table)
    }
}

struct VerdictTests {
    @Test func neverRanCountsDueEnabledSources() {
        let sources = [source("a", status: "never", due: true), source("b", status: "never", due: true),
                       source("c", status: "never", enabled: false, due: true)]
        let v = makeBoard(sources: sources).verdict(at: fixedNow)
        #expect(v.title == "还没有运行过")
        #expect(v.subtitle == "2 个来源已到期，下次检查时开始")
    }

    @Test func neverRanWithEverySourceDisabled() {
        let v = makeBoard(sources: [source("a", status: "never", enabled: false, due: true)]).verdict(at: fixedNow)
        #expect(v.title == "还没有运行过")
        #expect(v.subtitle == "来源都已停用")
    }

    @Test func pausedOutranksNeverRan() {
        let v = makeBoard(sources: [source("a", status: "never", due: true)], paused: true).verdict(at: fixedNow)
        #expect(v.title == "自动更新已暂停")
    }

    @Test func prunedLogsDoNotClaimNeverRan() {
        let v = makeBoard(sources: [source("a")]).verdict(at: fixedNow)
        #expect(v.title == "全部正常")
        #expect(v.subtitle == "近 14 天没有运行记录")
    }

    // 最近一轮只能从日志里找、日志又还没读完时，不说“近 14 天没有运行记录”。
    @Test func allGoodWaitsForTheLogBeforeSayingThereAreNoRecords() {
        let v = makeBoard(sources: [source("a")], logRead: false).verdict(at: fixedNow)
        #expect(v.title == "全部正常")
        #expect(v.subtitle == "正在读取日志")
    }

    @Test func allGoodNamesTheLatestRound() {
        let v = makeBoard(sources: [source("a")], log: [logEntry("a")]).verdict(at: fixedNow)
        #expect(v.title == "全部正常")
        #expect(v.subtitle == "最近一次运行 13:30，1 项成功")
    }

    @Test func headerProblemNamesTheActionInTheSubtitle() {
        let failure = ActionFailure(action: "全部更新", reason: "获取锁失败: busy")
        let b = makeBoard(sources: [source("a")], log: [logEntry("a")], problems: [.header: failure])
        #expect(b.verdict(at: fixedNow).subtitle == "全部更新出错：获取锁失败: busy")
    }

    // 暂停这类头部动作在运行中也会失败，失败比进度更该被看见；进度在那一行上还看得到。
    @Test func headerProblemShowsWhileRunning() {
        let failure = ActionFailure(action: "暂停", reason: "无法写入 pause.json：Permission denied")
        let b = makeBoard(sources: [source("a")], current: running("a"), problems: [.header: failure])
        #expect(b.verdict(at: fixedNow).subtitle == "暂停出错：无法写入 pause.json：Permission denied")
    }

    @Test func rowProblemNamesTheAction() {
        let failure = ActionFailure(action: "更新", reason: "获取锁失败: busy")
        let b = makeBoard(sources: [source("a")], problems: [.source("a"): failure])
        #expect(b.problem(.source("a")) == "更新出错：获取锁失败: busy")
        #expect(b.problem(.managed("a")) == nil)
    }
}

struct HeaderActionTests {
    @Test func allGoodRunsEverything() {
        #expect(makeBoard(sources: [source("a")], log: [logEntry("a")]).headerAction == .runAll(enabled: true))
    }

    @Test func runningDisablesRunAllEvenWithFailures() {
        let b = makeBoard(sources: [source("a"), source("b", status: "failure")], current: running("a"))
        #expect(b.headerAction == .runAll(enabled: false))
    }

    @Test func ownPendingRunDisablesRunAll() {
        #expect(makeBoard(sources: [source("a")], runAllPending: true).headerAction == .runAll(enabled: false))
    }

    @Test func failuresRetryOnlyThoseNotQueued() {
        let sources = [source("a"), source("b", status: "failure"), source("c", status: "timeout"),
                       source("d", status: "failure", enabled: false)]
        #expect(makeBoard(sources: sources).headerAction == .retry(ids: ["b", "c"], count: 2))
        #expect(makeBoard(sources: sources, queued: ["b"]).headerAction == .retry(ids: ["c"], count: 2))
        #expect(makeBoard(sources: sources, queued: ["b", "c"]).headerAction == .retry(ids: [], count: 2))
    }

    @Test func retryTitleCountsFailures() {
        #expect(Board.HeaderAction.retry(ids: ["b"], count: 1).title == "重试")
        #expect(Board.HeaderAction.retry(ids: ["b", "c"], count: 2).title == "重试 2 项")
        #expect(Board.HeaderAction.runAll(enabled: false).title == "全部更新")
    }

    @Test func queuedRetryRowsShowAsQueued() {
        let b = makeBoard(sources: [source("b", status: "failure")], queued: ["b"])
        #expect(b.kind(of: b.sources[0]) == .queued)
    }
}

struct RecoveredTests {
    private let rust = Source(
        id: "rustup", label: "Rust 工具链", enabled: true, status: "success", lastSuccessAt: fixedNow.addingTimeInterval(-1800),
        lastDuration: "1m3s", lastExitCode: 0, nextDueAt: fixedNow.addingTimeInterval(3600), due: false
    )

    @Test func successAfterAFailureIsRecovered() {
        let log = [logEntry("rustup", minutesAgo: 30), logEntry("rustup", status: "failure", minutesAgo: 600)]
        let b = makeBoard(sources: [rust], log: log)
        #expect(b.lastRound.map(b.recovered(in:)) == ["rustup"])
        #expect(b.verdict(at: fixedNow).title == "全部正常")
        #expect(b.verdict(at: fixedNow).subtitle == "Rust 工具链已恢复，最近一次运行 13:30")
    }

    @Test func successAfterASuccessIsRoutine() {
        let log = [logEntry("rustup", minutesAgo: 30), logEntry("rustup", minutesAgo: 600),
                   logEntry("rustup", status: "failure", minutesAgo: 1200)]
        let b = makeBoard(sources: [rust], log: log)
        #expect(b.lastRound.map(b.recovered(in:)) == [])
        #expect(b.verdict(at: fixedNow).subtitle == "最近一次运行 13:30，1 项成功")
    }

    // 更早的记录已过保留期时按普通成功写，不会误报。
    @Test func noEarlierRecordIsRoutine() {
        let b = makeBoard(sources: [rust], log: [logEntry("rustup", minutesAgo: 30)])
        #expect(b.lastRound.map(b.recovered(in:)) == [])
    }

    @Test func severalRecoveredAreCounted() {
        let log = [logEntry("a", minutesAgo: 30), logEntry("b", minutesAgo: 30),
                   logEntry("a", status: "failure", minutesAgo: 600), logEntry("b", status: "timeout", minutesAgo: 700)]
        let v = makeBoard(sources: [source("a"), source("b")], log: log).verdict(at: fixedNow)
        #expect(v.subtitle == "2 项已恢复，最近一次运行 13:30")
    }

    // last-run.json 先于日志重读到：这一轮的记录还不在日志里，看的仍是这一轮之前的最后一条。
    @Test func roundFromLastRunLooksBeforeTheRound() {
        let round = lastRun([stepReport("rustup", label: "Rust 工具链")], finishedAt: fixedNow.addingTimeInterval(-600))
        let failedBefore = [logEntry("rustup", status: "failure", minutesAgo: 600)]
        let stale = makeBoard(sources: [rust], lastRun: round, log: failedBefore)
        #expect(stale.recovered(in: RunRound(round)) == ["rustup"])
        // 日志已重读：这一轮自己的记录（时刻略早于 finished_at）不算“之前”。
        let fresh = makeBoard(sources: [rust], lastRun: round,
                              log: [logEntry("rustup", minutesAgo: 10.01)] + failedBefore)
        #expect(fresh.recovered(in: RunRound(round)) == ["rustup"])
        #expect(fresh.verdict(at: fixedNow).subtitle == "Rust 工具链已恢复，最近一次运行 13:50")
    }
}

struct FailureReasonTests {
    private func failing(_ id: String, exit: Int) -> Source {
        var s = source(id, status: "failure")
        s.lastExitCode = exit
        return s
    }

    // 127、126 是 shell 的约定：找不到命令、找到了但不能执行。退出码只进悬停提示。
    @Test func shellExitCodesReadAsWords() {
        #expect(Board.exitText(127) == "找不到命令")
        #expect(Board.exitText(126) == "命令无法执行")
        #expect(Board.exitText(1) == "退出码 1")
        #expect(Board.exitText(-1) == "退出码 -1")
        #expect(Board.exitHelp(127) == "退出码 127")
        #expect(Board.exitHelp(1) == nil)
    }

    @Test func rowAndLogUseTheSameWords() {
        let b = makeBoard(sources: [failing("a", exit: 127)])
        #expect(b.reason(for: b.sources[0]) == "找不到命令")
        #expect(b.reasonHelp(for: b.sources[0]) == "退出码 127")
        let entry = LogEntry(time: fixedNow, source: "a", status: "failure", exitCode: 126, duration: "1s", detail: "")
        #expect(entry.reasonText == "命令无法执行")
        #expect(entry.reasonHelp == "退出码 126")
    }

    // 说明行按列的写法：今天的失败时刻只写时刻；头部补充是句子，照旧写“今天”。
    @Test func singleFailureNamesItsTime() {
        let b = makeBoard(sources: [source("a", status: "failure")],
                          log: [logEntry("a", status: "failure", minutesAgo: 30), logEntry("a", minutesAgo: 600)])
        #expect(b.failureLine(of: b.sources[0]) == FailureLine(reason: "退出码 1", when: "13:30", retry: "最早 15:00 自动重试"))
        #expect(b.failureLine(of: b.sources[0]).text == "退出码 1 · 13:30 · 最早 15:00 自动重试")
        #expect(b.verdict(at: fixedNow).subtitle == "退出码 1，今天 13:30")
    }

    // 重试时刻是判断要不要自己处理的依据，单独成段；“最早”和“明天”之间不留空格。
    @Test func retryTomorrowIsItsOwnSegment() {
        var s = source("a", status: "timeout")
        s.lastDuration = "15m0s"
        s.nextDueAt = fixedNow.addingTimeInterval(86400)
        let b = makeBoard(sources: [s], log: [logEntry("a", status: "timeout", minutesAgo: 47)])
        #expect(b.failureLine(of: s) == FailureLine(reason: "15 分钟后被终止", when: "13:13", retry: "最早明天 14:00 自动重试"))
    }

    // 放不下时按段整段省略，不在段中间截：先省掉时刻（头部补充和日志里都有），原因和重试时刻留下。
    @Test func aNarrowLineDropsTheTimeWhole() {
        let line = FailureLine(reason: "1 小时 02 分后被终止", when: "10:43", retry: "最早明天 11:45 自动重试")
        #expect(line.text == "1 小时 02 分后被终止 · 10:43 · 最早明天 11:45 自动重试")
        #expect(line.narrower == FailureLine(reason: "1 小时 02 分后被终止", when: nil, retry: "最早明天 11:45 自动重试"))
        #expect(line.narrower.text == "1 小时 02 分后被终止 · 最早明天 11:45 自动重试")
        // 连续次数和时刻占同一段，一样先省。
        let streak = FailureLine(reason: "找不到命令", when: "连续 3 次", retry: nil)
        #expect(streak.narrower.text == "找不到命令")
    }

    @Test func retryWhileDueOrPausedIsStillItsOwnSegment() {
        let due = source("a", status: "failure", due: true)
        #expect(makeBoard(sources: [due]).failureLine(of: due) == FailureLine(reason: "退出码 1", when: nil, retry: "下次检查时自动重试"))
        let paused = makeBoard(sources: [due], paused: true)
        #expect(paused.failureLine(of: due) == FailureLine(reason: "退出码 1", when: nil, retry: "恢复自动更新后重试"))
        let off = source("b", status: "failure", enabled: false)
        #expect(makeBoard(sources: [off]).failureLine(of: off) == FailureLine(reason: "退出码 1", when: nil, retry: nil))
    }

    @Test func timeoutsSayHowLongTheyRan() {
        var s = source("a", status: "timeout")
        s.lastDuration = "15m0s"
        #expect(makeBoard(sources: [s]).reason(for: s) == "15 分钟后被终止")
        let hour = LogEntry(time: fixedNow, source: "a", status: "timeout", exitCode: -1, duration: "1h0m0s", detail: "")
        #expect(hour.reasonText == "1 小时后被终止")
        let longer = LogEntry(time: fixedNow, source: "a", status: "timeout", exitCode: -1, duration: "1h2m3s", detail: "")
        #expect(longer.reasonText == "1 小时 02 分后被终止")
    }

    // 连续两次以上未成功时写次数，具体时刻留在日志里。次数是引擎 state 记的（status 的 failure_streak），
    // 不翻日志：日志只留 14 天，每周的来源连续失败三周时日志里只剩两次。
    @Test func repeatedFailuresAreCounted() {
        var weekly = failing("a", exit: 127)
        weekly.failureStreak = 3
        let log = [logEntry("a", status: "failure", minutesAgo: 30), logEntry("a", status: "failure", minutesAgo: 7 * 1440)]
        let b = makeBoard(sources: [weekly], log: log)
        #expect(b.failureLine(of: b.sources[0]).text == "找不到命令 · 连续 3 次 · 最早 15:00 自动重试")
        #expect(b.verdict(at: fixedNow).subtitle == "找不到命令，连续 3 次")
        #expect(b.verdict(at: fixedNow).hint == "退出码 127")
    }

    // 只失败过一次（重试前），或引擎较旧、status 里没有这个数时，写那次运行的时刻。
    @Test func aSingleOrUncountedFailureNamesItsTime() {
        var once = failing("a", exit: 1)
        once.failureStreak = 1
        let log = [logEntry("a", status: "failure", minutesAgo: 30), logEntry("a", status: "failure", minutesAgo: 60)]
        #expect(makeBoard(sources: [once], log: log).failureLine(of: once).when == "13:30")
        let older = failing("a", exit: 1)
        #expect(older.failureStreak == nil)
        #expect(makeBoard(sources: [older], log: log).failureLine(of: older).when == "13:30")
    }

    // 头部动作没做成时补充换成那句话，退出码不再跟着。
    @Test func headerProblemDropsTheExitCodeHint() {
        let failure = ActionFailure(action: "重试", reason: "获取锁失败: busy")
        let b = makeBoard(sources: [failing("a", exit: 127)], problems: [.header: failure])
        #expect(b.verdict(at: fixedNow).hint == nil)
    }
}

struct LogEmptyTests {
    // 第一次读完之前不下结论：不说“近 14 天没有运行记录”，只说正在读取。
    @Test func anUnreadLogSaysItIsReading() {
        let b = makeBoard(logRead: false)
        #expect(b.logEmpty(onlyUnsuccessful: false) == EmptyText(fact: "正在读取日志", route: nil))
        #expect(b.logEmpty(onlyUnsuccessful: true) == EmptyText(fact: "正在读取日志", route: nil))
    }

    @Test func noRecordsSaysWhereTheyWillAppear() {
        #expect(makeBoard().logEmpty(onlyUnsuccessful: false) == EmptyText(fact: "近 14 天没有运行记录", route: "每次更新后按天列在这里"))
        #expect(makeBoard().logEmpty(onlyUnsuccessful: true) == EmptyText(fact: "近 14 天没有运行记录", route: "每次更新后按天列在这里"))
    }

    @Test func onlyUnsuccessfulCountsTheRunsThatWorked() {
        let b = makeBoard(log: [logEntry("a"), logEntry("b")])
        #expect(b.logEmpty(onlyUnsuccessful: true) == EmptyText(fact: "近 14 天没有未成功的记录", route: "2 次运行都成功了"))
        #expect(b.logEmpty(onlyUnsuccessful: false) == nil)
    }

    @Test func anyUnsuccessfulRecordIsListed() {
        let b = makeBoard(log: [logEntry("a"), logEntry("b", status: "timeout")])
        #expect(b.logEmpty(onlyUnsuccessful: true) == nil)
    }
}

struct PauseNoteTests {
    private let tomorrow = Calendar.current.startOfDay(for: fixedNow.addingTimeInterval(86400))
    private let later = fixedNow.addingTimeInterval(3 * 86400)

    // 头部在说暂停时，暂停到何时只在头部说一次，底栏只留“恢复自动更新”。
    @Test func aHeaderSayingThePauseLeavesTheFooterQuiet() {
        #expect(makeBoard(sources: [source("a")], paused: true, pausedUntil: tomorrow).footerPauseNote == nil)
        #expect(makeBoard(sources: [source("a")], paused: true).footerPauseNote == nil)
        #expect(makeBoard(sources: [source("a")]).footerPauseNote == nil)
    }

    // 头部被正在更新或未成功占着时，由底栏说暂停到何时。
    @Test func aBusyHeaderPutsThePauseInTheFooter() {
        let run = makeBoard(sources: [source("a"), source("b")], current: running("a"), paused: true, pausedUntil: tomorrow)
        #expect(run.footerPauseNote == "已暂停至明天 00:00")
        let failed = makeBoard(sources: [source("a", status: "failure")], paused: true)
        #expect(failed.footerPauseNote == "已暂停")
    }

    // 头部补充换成了动作出错时，头部不再说暂停到何时，底栏补上。
    @Test func aHeaderProblemPutsThePauseInTheFooter() {
        let problem = ActionFailure(action: "恢复", reason: "无法写入 pause.json")
        let b = makeBoard(sources: [source("a")], paused: true, pausedUntil: later, problems: [.header: problem])
        #expect(b.footerPauseNote == "已暂停至 12-06")
    }

    // 暂停到的时刻可能以汉字开头（“明天”），也可能以数字开头（“12-06”），空格按相邻的字决定。
    @Test func pauseUntilAdjoinsTheDate() {
        let bad = [source("a", status: "failure")]
        #expect(makeBoard(sources: bad, paused: true, pausedUntil: tomorrow).footerPauseNote == "已暂停至明天 00:00")
        #expect(makeBoard(sources: bad, paused: true, pausedUntil: later).footerPauseNote == "已暂停至 12-06")
    }
}

struct LogLookupTests {
    // 同一轮的记录在这一轮结束时写出，时刻略早于 last-run 的 finished_at。
    @Test func findsTheEntryOfThatRound() {
        let thisRound = LogEntry(time: fixedNow.addingTimeInterval(-0.5), source: "npm", status: "timeout",
                                 exitCode: -1, duration: "15m0s", detail: "")
        let b = makeBoard(log: [thisRound, logEntry("npm", status: "failure", minutesAgo: 600)])
        #expect(b.entry(of: "npm", near: fixedNow)?.id == thisRound.id)
        #expect(b.entry(of: "npm", near: fixedNow.addingTimeInterval(-3600)) == nil)
        #expect(b.entry(of: "brew", near: fixedNow) == nil)
    }
}

struct SourcesPageTests {
    // 读取中不下结论：只说正在读取，不说“还没有来源”，也不列预设。
    @Test func loadingSaysNothingYet() {
        let b = makeBoard(engine: .loading)
        #expect(b.sourcesEmpty == EmptyText(fact: "正在读取来源", route: nil))
        #expect(!b.offersPresets)
        #expect(b.sourcesSummary == "正在读取来源")
    }

    // 引擎有问题时说引擎的问题，和主弹窗头部同一句；添加也做不成，不列预设。之前读到的来源不画。
    @Test func engineTroubleSaysWhatIsWrong() {
        let missing = makeBoard(engine: .missing)
        #expect(missing.sourcesEmpty == EmptyText(fact: "没有找到 horae 引擎", route: "装好之前不能添加来源"))
        #expect(missing.sourcesSummary == "没有找到 horae 引擎")
        #expect(!missing.offersPresets)
        let unusable = makeBoard(engine: .unusable("引擎返回的状态无法解析"))
        #expect(unusable.sourcesEmpty == EmptyText(fact: "horae 引擎无法使用", route: "装好之前不能添加来源"))
        let unreadable = makeBoard(engine: .unreadable("第 3 行第 9 列"), sources: [source("brew")])
        #expect(unreadable.sourcesEmpty == EmptyText(fact: "读取来源失败", route: "改好之前不能添加来源"))
        #expect(unreadable.sourcesSummary == "读取来源失败")
        #expect(!unreadable.offersPresets)
    }

    // 配方的来源定义还没读完时不列预设：哪些预设已经添加要靠它判断（id 不同、命令相同的也算已添加）。
    @Test func presetsWaitForTheRecipe() {
        let empty = makeBoard(stepsRead: false)
        #expect(!empty.offersPresets)
        #expect(empty.sourcesEmpty == EmptyText(fact: "还没有来源", route: nil))
        #expect(!makeBoard(sources: [source("a")], stepsRead: false).offersPresets)
    }

    @Test func readSourcesAreCountedAndPresetsOffered() {
        let empty = makeBoard()
        #expect(empty.sourcesEmpty == EmptyText(fact: "还没有来源", route: "从下面的预设里添加"))
        #expect(empty.sourcesSummary == "还没有来源")
        #expect(empty.offersPresets)
        let two = makeBoard(sources: [source("a"), source("b")])
        #expect(two.sourcesEmpty == nil)
        #expect(two.sourcesSummary == "2 个来源")
        #expect(two.offersPresets)
    }
}

struct ShortcutTests {
    // ⌘R 是头部那一下“现在跑”：全部正常时全部更新，有未成功时重试；安装说明、打开文件、添加来源不配。
    @Test func onlyRunningActionsTakeCommandR() {
        #expect(Board.HeaderAction.runAll(enabled: true).runsSources)
        #expect(Board.HeaderAction.runAll(enabled: false).runsSources)
        #expect(Board.HeaderAction.retry(ids: ["a"], count: 1).runsSources)
        #expect(!Board.HeaderAction.installGuide.runsSources)
        #expect(!Board.HeaderAction.openRecipe.runsSources)
        #expect(!Board.HeaderAction.addSource.runsSources)
    }
}

struct BackgroundTests {
    private let failed = source("rustup", status: "failure", due: false)

    // 系统设置里关掉是 requiresApproval；launchctl print 退出 0 是加载着、113 是没有；起不来时不下结论。
    @Test func probeResultsReadAsBackgroundStates() {
        #expect(Background(switchedOff: true, loaded: true) == .disabled)
        #expect(Background(switchedOff: true, loaded: nil) == .disabled)
        #expect(Background(switchedOff: false, loaded: true) == .loaded)
        #expect(Background(switchedOff: false, loaded: false) == .unloaded)
        #expect(Background(switchedOff: false, loaded: nil) == .unknown)
    }

    @Test func switchedOffSendsToSystemSettings() {
        let b = makeBoard(sources: [source("brew"), failed], background: .disabled)
        #expect(b.verdict(at: fixedNow).title == "自动更新已停止")
        #expect(b.verdict(at: fixedNow).subtitle == "后台任务已关闭，手动更新不受影响")
        #expect(b.headerAction == .openLoginItems)
        #expect(Board.HeaderAction.openLoginItems.title == "打开系统设置")
        #expect(!Board.HeaderAction.openLoginItems.runsSources)
        #expect(b.overall == .attention)
    }

    @Test func notLoadedSendsToTheInstallGuide() {
        let b = makeBoard(sources: [source("brew")], background: .unloaded)
        #expect(b.verdict(at: fixedNow).title == "自动更新已停止")
        #expect(b.verdict(at: fixedNow).subtitle == "后台任务没有加载，手动更新不受影响")
        #expect(b.headerAction == .installGuide)
        #expect(b.overall == .attention)
    }

    // 停了就不会自动运行：“下次最早”和无限期暂停一样不写不会兑现的时刻，失败行也不说会自动重试。
    @Test func stoppedSourcesWillNotRunOnTheirOwn() {
        let b = makeBoard(sources: [source("brew"), source("npm", due: true), failed], paused: true,
                          pausedUntil: fixedNow.addingTimeInterval(3600), background: .disabled)
        #expect(b.sources.map(b.nextText(of:)) == ["已停止", "已停止", "已停止"])
        #expect(b.failureLine(of: failed).retry == "不会自动重试")
        #expect(makeBoard(sources: [source("brew", enabled: false)], background: .disabled).nextText(of: source("brew", enabled: false)) == "已停用")
    }

    // 优先级：正在更新 > 自动更新已停止 > 自动检查很久没有运行 > 有未成功 > 已暂停。
    @Test func stoppedRanksAfterRunningAndBeforeFailures() {
        let runningBoard = makeBoard(sources: [source("brew"), failed], current: running("brew"), background: .disabled)
        #expect(runningBoard.verdict(at: fixedNow).title == "正在更新 brew")
        #expect(runningBoard.overall == .running)
        let paused = makeBoard(sources: [source("brew")], paused: true, background: .unloaded)
        #expect(paused.verdict(at: fixedNow).title == "自动更新已停止")
        #expect(paused.footerPauseNote == "已暂停")
    }

    @Test func unknownBackgroundClaimsNothing() {
        let b = makeBoard(sources: [source("brew")], lastRun: lastRun([stepReport("brew")], finishedAt: fixedNow.addingTimeInterval(-120)),
                          background: .unknown)
        #expect(b.verdict(at: fixedNow).title == "全部正常")
        #expect(b.headerAction == .runAll(enabled: true))
    }

    // 只有表里有来源时才说：没有来源时头部的去路是添加来源。
    @Test func noSourcesStillGoesToAdding() {
        let b = makeBoard(background: .disabled)
        #expect(b.verdict(at: fixedNow).title == "还没有来源")
        #expect(b.headerAction == .addSource)
    }
}

struct CheckSilenceTests {
    private func checked(minutesAgo: Double) -> LastRun {
        lastRun([], skipped: 3, finishedAt: fixedNow.addingTimeInterval(-minutesAgo * 60))
    }

    // 醒着超过 3 个检查间隔（plist 是每 5 分钟时为 15 分钟）没有一次检查写下 last-run，才说自动检查停了。
    @Test func silenceAfterThreeMissedChecks() {
        let b = makeBoard(sources: [source("brew")], lastRun: checked(minutesAgo: 20), awakeSince: fixedNow.addingTimeInterval(-7200))
        #expect(b.checkSilence.map { Int($0.rounded()) } == 20 * 60)
        #expect(b.verdict(at: fixedNow).title == "自动检查已 20 分钟没有运行")
        #expect(b.verdict(at: fixedNow).subtitle == "最近一次检查 13:40，手动更新不受影响")
        #expect(b.overall == .attention)
        #expect(b.headerAction == .runAll(enabled: true))
        let quiet = makeBoard(sources: [source("brew")], lastRun: checked(minutesAgo: 15), awakeSince: fixedNow.addingTimeInterval(-7200))
        #expect(quiet.checkSilence == nil)
    }

    // 睡眠期间 launchd 不起检查：从最近一次醒来算起；正睡下去、还不知道醒来时刻时不下结论。
    @Test func sleepDoesNotCount() {
        let woke = makeBoard(sources: [source("brew")], lastRun: checked(minutesAgo: 600), awakeSince: fixedNow.addingTimeInterval(-600))
        #expect(woke.checkSilence == nil)
        let asleep = makeBoard(sources: [source("brew")], lastRun: checked(minutesAgo: 600), awakeSince: nil)
        #expect(asleep.checkSilence == nil)
        // 醒来 20 分钟仍没有检查：说的是距最近一次检查多久。
        let late = makeBoard(sources: [source("brew")], lastRun: checked(minutesAgo: 600), awakeSince: fixedNow.addingTimeInterval(-1200))
        #expect(late.verdict(at: fixedNow).title == "自动检查已 10 小时没有运行")
    }

    // 正在运行时检查本来就会撞锁跳过，不算停；没有任何检查记录时说不出多久，也不说。
    @Test func runningOrNoRecordClaimsNothing() {
        let awake = fixedNow.addingTimeInterval(-7200)
        #expect(makeBoard(sources: [source("brew")], current: running("brew"), lastRun: checked(minutesAgo: 40), awakeSince: awake).checkSilence == nil)
        #expect(makeBoard(sources: [source("brew")], awakeSince: awake).checkSilence == nil)
    }

    // 排在后台任务停了之后、有未成功之前；暂停期间检查照常写 last-run，没来就是停了。
    @Test func silenceRanksBetweenStoppedAndFailures() {
        let awake = fixedNow.addingTimeInterval(-7200)
        let failed = source("rustup", status: "failure")
        let both = makeBoard(sources: [failed], lastRun: checked(minutesAgo: 30), background: .disabled, awakeSince: awake)
        #expect(both.verdict(at: fixedNow).title == "自动更新已停止")
        let withFailure = makeBoard(sources: [failed], paused: true, lastRun: checked(minutesAgo: 30), awakeSince: awake)
        #expect(withFailure.verdict(at: fixedNow).title == "自动检查已 30 分钟没有运行")
        #expect(withFailure.headerAction == .retry(ids: ["rustup"], count: 1))
        #expect(withFailure.footerPauseNote == "已暂停")
    }
}

struct CheckIntervalTests {
    private func plist(_ entries: [String: Any]) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: entries, format: .xml, options: 0)
    }

    // 检查间隔只有一份事实：装好的 plist 里的 StartInterval。v0.1.0–v0.1.2 装的是 3600，之后的模板是 300；
    // 读不到（plist 不在、读不懂、没有这个键）时按 deploy 模板的 300。
    @Test func intervalComesFromTheInstalledPlist() {
        #expect(BackgroundTask.checkInterval(fromPlist: plist(["Label": "com.user.horae", "StartInterval": 300])) == 300)
        #expect(BackgroundTask.checkInterval(fromPlist: plist(["Label": "com.user.horae", "StartInterval": 3600])) == 3600)
        #expect(BackgroundTask.checkInterval(fromPlist: nil) == 300)
        #expect(BackgroundTask.checkInterval(fromPlist: Data("not a plist".utf8)) == 300)
        #expect(BackgroundTask.checkInterval(fromPlist: plist(["Label": "com.user.horae"])) == 300)
        #expect(BackgroundTask.checkInterval(fromPlist: plist(["StartInterval": 0])) == 300)
    }

    // 上限是 3 个检查间隔：每小时检查一次的旧 plist，静默 40 分钟不报，超过 3 小时才报。
    @Test func silenceLimitIsThreeIntervals() {
        let awake = fixedNow.addingTimeInterval(-6 * 3600)
        let checked = { (minutes: Double) in lastRun([], finishedAt: fixedNow.addingTimeInterval(-minutes * 60)) }
        #expect(makeBoard(sources: [source("brew")], awakeSince: awake, checkInterval: 300).checkSilenceLimit == 900)
        #expect(makeBoard(sources: [source("brew")], awakeSince: awake, checkInterval: 3600).checkSilenceLimit == 3 * 3600)
        let hourly = makeBoard(sources: [source("brew")], lastRun: checked(40), awakeSince: awake, checkInterval: 3600)
        #expect(hourly.checkSilence == nil)
        #expect(hourly.verdict(at: fixedNow).title == "全部正常")
        let late = makeBoard(sources: [source("brew")], lastRun: checked(190), awakeSince: awake, checkInterval: 3600)
        #expect(late.verdict(at: fixedNow).title == "自动检查已 3 小时没有运行")
        let fiveMinutes = makeBoard(sources: [source("brew")], lastRun: checked(40), awakeSince: awake, checkInterval: 300)
        #expect(fiveMinutes.verdict(at: fixedNow).title == "自动检查已 40 分钟没有运行")
    }
}

struct WakefulnessTests {
    // 醒着的起点：app 启动时刻，每次唤醒重记；睡下去到醒来之前为 nil。
    @Test func tracksTheLatestWake() {
        var w = Wakefulness(launchedAt: fixedNow.addingTimeInterval(-3600))
        #expect(w.since == fixedNow.addingTimeInterval(-3600))
        w.willSleep()
        #expect(w.since == nil)
        w.didWake(at: fixedNow.addingTimeInterval(-60))
        #expect(w.since == fixedNow.addingTimeInterval(-60))
    }
}
