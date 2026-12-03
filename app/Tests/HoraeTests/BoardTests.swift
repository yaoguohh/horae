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
    paused: Bool = false, log: [LogEntry] = [], runAllPending: Bool = false, problems: [ActionTarget: ActionFailure] = [:]
) -> Board {
    Board(
        now: fixedNow, engine: engine, sources: sources, current: current, queued: queued, paused: paused,
        pausedUntil: nil, lastRun: nil, steps: [:], log: log, runAllPending: runAllPending, problems: problems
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
