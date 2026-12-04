import Foundation

/// 来源的主状态。优先级：已停用 > 正在更新 > 排队中 > 未成功（失败或超时）> 尚未运行 > 成功。
enum SourceKind {
    case disabled, running, queued, unsuccessful, never, success
}

/// 弹窗整体状态，决定菜单栏图标的形状。优先级：正在更新 > 需要处理 > 已暂停 > 空闲。
enum OverallState {
    case idle, running, attention, paused
}

/// 引擎能不能把来源读出来。没读出来时界面不画来源表，头部给出能解决它的那一步。
enum EngineState: Equatable {
    /// 启动后还没读完第一次。
    case loading
    /// ~/.local/bin/horae 不可执行，PATH 里也找不到。
    case missing
    /// status 报错退出（多半是 recipes.toml 写错了），带引擎的原话。
    case unreadable(String)
    /// 从没读成功过就起不来或输出读不懂（多半是引擎坏了或和 app 版本对不上），带原因。
    case unusable(String)
    case ready
}

/// status 读取的累积结果。找不到引擎、引擎报错是确定的事实，立即换状态；
/// 起不来、输出读不懂这类偶然失败保留上一次读到的来源，从没读成功过时才算引擎无法使用。
struct EngineReading {
    private(set) var state: EngineState = .loading
    private(set) var status: StatusView?

    mutating func apply(_ result: Result<StatusView, EngineError>) {
        switch result {
        case let .success(view):
            status = view
            state = .ready
        case .failure(.missing):
            state = .missing
        case let .failure(.failed(message)):
            state = .unreadable(message)
        case let .failure(.unexpected(message)):
            if status == nil { state = .unusable(message) }
        }
    }
}

/// 用户动作落在哪一行：进行中的按钮和失败原因都跟着这一行。
enum ActionTarget: Hashable {
    /// 头部的“全部更新”或“重试”。
    case header
    /// 来源表里这个来源的“更新”或“重试”。
    case source(String)
    /// 管理来源里这个来源的周期或移除。
    case managed(String)
    /// 可添加的预设。
    case preset(String)
}

/// 一次没做成的动作。action 用按钮上的字（全部更新、重试、更新、添加、修改周期、移除、暂停、恢复、停用、启用），
/// 写出来是“更新出错：原因”，看得出是刚才点的哪一下没成。
struct ActionFailure: Equatable {
    let action: String
    let reason: String

    var text: String { "\(action)出错：\(reason)" }
}

/// 来源“下次最早”可能自动运行的时刻。
enum Earliest: Equatable {
    case disabled
    /// 已到期，等下一次检查（每 5 分钟一次）。
    case due
    /// 暂停到手动恢复。
    case pausedIndefinitely
    /// shifted：到期时刻落在暂停期内，顺延到暂停结束。
    case at(Date, shifted: Bool)
    case unknown
}

/// 一轮真正执行过来源的运行。
struct RunRound {
    var finishedAt: Date
    /// 这一轮成功的来源。
    var succeeded: [String]
    var unsuccessful: Int

    var ok: Int { succeeded.count }
}

extension RunRound {
    init(_ lastRun: LastRun) {
        finishedAt = lastRun.finishedAt
        succeeded = lastRun.steps.filter { $0.status == "success" }.map(\.id)
        unsuccessful = lastRun.summary.failed + lastRun.summary.timeout
    }
}

/// 一个来源最近那次未成功运行的时刻与输出。
struct FailedRun {
    var at: Date?
    var output: String
}

/// 未成功的行下面那一行，三段：原因、时刻（或连续次数）、自动重试的最早时刻。放不下时按段整段省略，
/// 不在段中间截：截成“1…”的半个时刻没有信息量。先省时刻，头部补充和日志里都有它；原因和重试时刻留下，
/// 判断要不要自己处理全靠重试时刻。省掉时刻仍放不下时，才截原因。
struct FailureLine: Equatable {
    var reason: String
    var when: String?
    var retry: String?

    static let separator = " · "

    var text: String { [reason, when, retry].compactMap { $0 }.joined(separator: Self.separator) }

    /// 全写放不下时退到的写法：整段省掉时刻。
    var narrower: FailureLine { FailureLine(reason: reason, when: nil, retry: retry) }
}

/// 列表空着时的两行：一句事实，一句去路。还在读取时只有事实，没有去路。
struct EmptyText: Equatable {
    var fact: String
    var route: String?
}

struct Verdict {
    var title: String
    var subtitle: String
    /// 悬停提示里补的事实：原因换成了说法时，原始的退出码。
    var hint: String?
}

/// 弹窗在某一时刻需要的全部事实。状态判定、优先级和措辞规则都在这里（规格第 5 节），视图只读它。
struct Board {
    let now: Date
    let engine: EngineState
    /// 最近一次读到的来源；引擎没就绪时视图不画它们。
    let sources: [Source]
    let current: Current?
    let queued: Set<String>
    let paused: Bool
    let pausedUntil: Date?
    let lastRun: LastRun?
    let steps: [String: ConfigStep]
    /// 配方里的来源定义读到过没有。读到之前 steps 是空的，不能拿它判断哪些预设已经添加。
    let stepsRead: Bool
    /// 运行日志，新的在前。
    let log: [LogEntry]
    /// 日志读到过没有。读到之前 log 是空的，不能说“没有运行记录”。
    let logRead: Bool
    /// app 起的“全部更新”还没结束。
    let runAllPending: Bool
    /// 最近一次没做成的动作，写在那一行第二行。
    let problems: [ActionTarget: ActionFailure]

    /// 同一轮的日志在这一轮结束时一次写出，时间戳相差不到这个间隔。
    static let roundWindow: TimeInterval = 2

    var running: Current? { current?.running == true ? current : nil }

    func source(_ id: String) -> Source? { sources.first { $0.id == id } }

    func label(for id: String) -> String {
        source(id)?.label ?? steps[id]?.label ?? id
    }

    func kind(of s: Source) -> SourceKind {
        if !s.enabled { return .disabled }
        if running?.step == s.id { return .running }
        if queued.contains(s.id) { return .queued }
        if s.isUnsuccessful { return .unsuccessful }
        if s.status == "never" { return .never }
        return .success
    }

    /// 启用中且最近结果未成功的来源，按配方顺序。
    var unsuccessful: [Source] { sources.filter { $0.enabled && $0.isUnsuccessful } }

    var overall: OverallState {
        switch engine {
        case .missing, .unreadable, .unusable: return .attention
        case .loading: return .idle
        case .ready: break
        }
        if running != nil { return .running }
        if !unsuccessful.isEmpty { return .attention }
        if paused { return .paused }
        return .idle
    }

    // MARK: 弹窗主体

    /// 主弹窗画什么：只有引擎就绪且有来源时才有表头、来源表和暂停。
    enum Content: Equatable {
        case loading, missing, unreadable(String), unusable(String), empty, table
    }

    var content: Content {
        switch engine {
        case .loading: .loading
        case .missing: .missing
        case let .unreadable(message): .unreadable(message)
        case let .unusable(message): .unusable(message)
        case .ready: sources.isEmpty ? .empty : .table
        }
    }

    /// 头部右边的按钮：总给当下能推进一步的那个动作。
    enum HeaderAction: Equatable {
        case installGuide, openRecipe, addSource
        /// 运行中或 app 起的上一轮还没结束时置灰。
        case runAll(enabled: Bool)
        /// 重跑没成功的来源；ids 是其中还没排队的，count 是没成功的总数。
        case retry(ids: [String], count: Int)

        var title: String {
            switch self {
            case .installGuide: "安装说明"
            case .openRecipe: "打开 recipes.toml"
            case .addSource: "添加来源"
            case .runAll: "全部更新"
            case let .retry(_, count): count == 1 ? "重试" : "重试 \(count) 项"
            }
        }

        var enabled: Bool {
            switch self {
            case let .runAll(enabled): enabled
            case let .retry(ids, _): !ids.isEmpty
            case .installGuide, .openRecipe, .addSource: true
            }
        }

        /// 跑来源的那一下（全部更新，有未成功时是重试），配 ⌘R。
        var runsSources: Bool {
            switch self {
            case .runAll, .retry: true
            case .installGuide, .openRecipe, .addSource: false
            }
        }
    }

    var headerAction: HeaderAction? {
        switch content {
        case .loading: return nil
        case .missing, .unusable: return .installGuide
        case .unreadable: return .openRecipe
        case .empty: return .addSource
        case .table: break
        }
        if running != nil { return .runAll(enabled: false) }
        let bad = unsuccessful
        if !bad.isEmpty { return .retry(ids: bad.map(\.id).filter { !queued.contains($0) }, count: bad.count) }
        return .runAll(enabled: !runAllPending)
    }

    func problem(_ target: ActionTarget) -> String? { problems[target]?.text }

    // MARK: 来源表的两列

    /// 未到期是到期时刻；已到期是“已到期”；未成功时到期时刻就是自动重试的最早时刻；
    /// 暂停期间取到期时刻与暂停结束中较晚的一个，无限期暂停是“已暂停”；已停用是“已停用”。
    func earliest(of s: Source) -> Earliest {
        if !s.enabled { return .disabled }
        let next = s.nextDueAt
        let isDue = s.due || next.map { $0 <= now } ?? false
        if paused {
            guard let until = pausedUntil else { return .pausedIndefinitely }
            if isDue { return .at(until, shifted: true) }
            if let next { return until > next ? .at(until, shifted: true) : .at(next, shifted: false) }
            return .unknown
        }
        if isDue { return .due }
        if let next { return .at(next, shifted: false) }
        return .unknown
    }

    /// “下次最早”一列。
    func nextText(of s: Source) -> String {
        switch earliest(of: s) {
        case .disabled: "已停用"
        case .due: "已到期"
        case .pausedIndefinitely: "已暂停"
        case let .at(date, _): Format.column(date, now: now)
        case .unknown: "—"
        }
    }

    /// 最近一次尝试的时刻：成功是上次成功；未成功是那次运行的时刻，日志里找不到时用下次到期减去周期反推
    /// （失败按周期退避，下次到期 = 上次尝试 + 周期）。
    func lastAttempt(of s: Source) -> Date? {
        guard s.isUnsuccessful else { return s.lastSuccessAt }
        if let at = failedRun(of: s).at { return at }
        guard let next = s.nextDueAt, let cadence = steps[s.id].flatMap({ Cadence($0.cadence) }) else { return nil }
        return next.addingTimeInterval(-cadence.interval)
    }

    /// “上次”一列。
    func lastText(of s: Source) -> String {
        if let at = lastAttempt(of: s) { return Format.column(at, now: now) }
        return s.status == "never" ? "尚未运行" : "—"
    }

    // MARK: 未成功

    /// 失败写退出码的说法，超时写运行了多久后被终止。
    func reason(for s: Source) -> String {
        s.status == "timeout" ? Self.terminated(after: s.lastDuration ?? "") : Self.exitText(s.lastExitCode)
    }

    /// 超时的说法：“15 分钟后被终止”。
    static func terminated(after duration: String) -> String {
        Format.adjoin(Format.duration(duration), "后被终止")
    }

    /// 原因里没写出退出码时，悬停提示补上它。
    func reasonHelp(for s: Source) -> String? {
        s.status == "timeout" ? nil : Self.exitHelp(s.lastExitCode)
    }

    /// shell 约定的两个退出码（POSIX 2.8.2）：127 是找不到命令，126 是找到了但不能执行。
    private static let shellExits = [127: "找不到命令", 126: "命令无法执行"]

    /// 退出码的说法：127、126 说出原因，其余写“退出码 1”。
    static func exitText(_ code: Int) -> String { shellExits[code] ?? "退出码 \(code)" }

    /// 说法里没有数字时，悬停提示写“退出码 127”。
    static func exitHelp(_ code: Int) -> String? { shellExits[code] == nil ? nil : "退出码 \(code)" }

    /// 从最新一条往回数，这个来源连着几次没成功（只数得到保留期内的日志）。
    func failureStreak(of id: String) -> Int {
        var count = 0
        for entry in log where entry.source == id {
            guard entry.isUnsuccessful else { break }
            count += 1
        }
        return count
    }

    /// 未成功的那一次：连续两次以上写“连续 N 次”，具体时刻留在日志里；否则写那次运行的时刻，
    /// 按 written 的写法（句子里写“今天 13:30”，说明行和列一样只写“13:30”）。
    func failureWhen(of s: Source, written: (Date) -> String) -> String? {
        let streak = failureStreak(of: s.id)
        if streak >= 2 { return "连续 \(streak) 次" }
        return failedRun(of: s).at.map(written)
    }

    /// 最近那次未成功运行：last-run.json 里有这一步就取它，否则取运行日志里最新的一条未成功记录。
    func failedRun(of s: Source) -> FailedRun {
        if let lr = lastRun, let step = lr.steps.first(where: { $0.id == s.id && $0.isUnsuccessful }) {
            return FailedRun(at: lr.finishedAt, output: step.outputTail ?? "")
        }
        if let entry = failedEntry(of: s.id) {
            return FailedRun(at: entry.time, output: entry.detail)
        }
        return FailedRun(at: nil, output: "")
    }

    /// 未成功的行下面那一行：原因、时刻或连续次数、自动重试的最早时刻。失败按周期退避，所以重试时刻必须写出来。
    /// 时刻按列的写法（第 5 节第 8 条），和同一行的两列一致。
    func failureLine(of s: Source) -> FailureLine {
        let retry: String? = switch earliest(of: s) {
        case .due: "下次检查时自动重试"
        case .pausedIndefinitely: "恢复自动更新后重试"
        case let .at(date, _): Format.adjoin(Format.adjoin("最早", Format.column(date, now: now)), "自动重试")
        case .disabled, .unknown: nil
        }
        return FailureLine(reason: reason(for: s), when: failureWhen(of: s) { Format.column($0, now: now) }, retry: retry)
    }

    // MARK: 最近一轮

    /// 最近一轮真正执行过来源的运行。last-run.json 在每 5 分钟一次的检查时也会写，检查时没有到期来源就是 0 项，
    /// 这时从运行日志取最近一轮。
    var lastRound: RunRound? {
        if let lr = lastRun, lr.summary.ran > 0 { return RunRound(lr) }
        guard let newest = log.first else { return nil }
        let round = log.prefix { newest.time.timeIntervalSince($0.time) < Self.roundWindow }
        return RunRound(
            finishedAt: newest.time,
            succeeded: round.filter { !$0.isUnsuccessful }.map(\.source),
            unsuccessful: round.filter(\.isUnsuccessful).count
        )
    }

    /// 这一轮里由未成功转为成功的来源：这一轮成功了，而它在这一轮之前的最后一条记录是失败或超时。
    /// 同一轮的记录在这一轮结束时一次写出，离结束不到 roundWindow；更早的才算“之前”。
    /// 之前的记录已过保留期时按普通成功算，不会误报。
    func recovered(in round: RunRound) -> [String] {
        round.succeeded.filter { id in
            log.first { $0.source == id && round.finishedAt.timeIntervalSince($0.time) >= Self.roundWindow }?.isUnsuccessful == true
        }
    }

    /// “Rust 工具链已恢复”“2 项已恢复”：头部补充与通知标题共用。
    static func recoveredPhrase(_ labels: [String]) -> String {
        labels.count == 1 ? Format.adjoin(labels[0], "已恢复") : "\(labels.count) 项已恢复"
    }

    // MARK: 总述

    /// 头部一句总述。引擎没读出来源时说是哪一种；否则正在更新 > 有未成功 > 已暂停 > 还没有运行过 > 全部正常。
    /// 全部正常时，最近一轮有来源由失败或超时转为成功，补充先说它已恢复。
    /// 头部的动作（全部更新、重试、暂停、恢复）没做成时，补充换成“<动作>出错：<原因>”，运行中也一样。
    func verdict(at time: Date) -> Verdict {
        switch content {
        case .loading: return Verdict(title: "正在读取来源", subtitle: "")
        case .missing: return Verdict(title: "没有找到 horae 引擎", subtitle: "自动更新没有在运行")
        case .unreadable: return Verdict(title: "读取来源失败", subtitle: "改好之前不会自动更新")
        case .unusable: return Verdict(title: "horae 引擎无法使用", subtitle: "看不到来源和运行状态")
        case .empty: return Verdict(title: "还没有来源", subtitle: "添加后按各自的周期自动更新")
        case .table: break
        }
        var verdict = tableVerdict(at: time)
        if let problem = problem(.header) {
            verdict.subtitle = problem
            verdict.hint = nil
        }
        return verdict
    }

    private func tableVerdict(at time: Date) -> Verdict {
        let bad = unsuccessful
        if let cur = running {
            var parts: [String] = []
            if let i = cur.index, let n = cur.total { parts.append("第 \(i)/\(n) 项") }
            if let start = cur.startedAt { parts.append(Format.adjoin("已用", Format.elapsed(from: start, to: time))) }
            if !bad.isEmpty { parts.append("\(bad.count) 项未成功") }
            let name = cur.label ?? label(for: cur.step ?? "")
            return Verdict(title: Format.adjoin("正在更新", name), subtitle: parts.joined(separator: "，"))
        }
        if bad.count == 1, let s = bad.first {
            let when = failureWhen(of: s) { Format.prose($0, now: now) }.map { "，" + $0 } ?? ""
            return Verdict(title: Format.adjoin(s.label, "更新\(s.outcomeWord)"), subtitle: reason(for: s) + when,
                           hint: reasonHelp(for: s))
        }
        if bad.count > 1 {
            return Verdict(title: "\(bad.count) 项需要处理", subtitle: bad.map { Format.adjoin($0.label, $0.outcomeWord) }.joined(separator: "、"))
        }
        if paused {
            let resume = pausedUntil.map { Format.adjoin(Format.prose($0, now: now), "恢复") } ?? "不会自动恢复"
            return Verdict(title: "自动更新已暂停", subtitle: "\(resume)，手动更新不受影响")
        }
        if sources.allSatisfy({ $0.status == "never" }) {
            return Verdict(title: "还没有运行过", subtitle: neverRanNote)
        }
        guard let round = lastRound else {
            // 跑过，但最近一轮已经随日志过了保留期；日志还没读完时不下这个结论。
            return Verdict(title: "全部正常", subtitle: logRead ? "近 \(Engine.logRetentionDays) 天没有运行记录" : "正在读取日志")
        }
        let when = Format.adjoin("最近一次运行", Format.column(round.finishedAt, now: now))
        let back = recovered(in: round)
        if !back.isEmpty {
            return Verdict(title: "全部正常", subtitle: "\(Self.recoveredPhrase(back.map(label(for:))))，\(when)")
        }
        let summary = "\(round.ok) 项成功" + (round.unsuccessful > 0 ? "、\(round.unsuccessful) 项未成功" : "")
        return Verdict(title: "全部正常", subtitle: "\(when)，\(summary)")
    }

    /// 一次都没跑过时的补充：启用的来源都已到期，等下一次检查。
    private var neverRanNote: String {
        let due = sources.filter { earliest(of: $0) == .due }.count
        return due > 0 ? "\(due) 个来源已到期，下次检查时开始" : "来源都已停用"
    }

    /// 底栏“恢复自动更新”旁写的暂停时限。暂停到何时只说一次：头部在说暂停时（没有正在更新、没有未成功，
    /// 和 tableVerdict 的优先级一致）由头部说，这里为 nil；头部被正在更新、未成功占着，或补充换成了动作出错时，
    /// 由底栏说。没暂停时为 nil。
    var footerPauseNote: String? {
        guard paused else { return nil }
        let headerSaysIt = running == nil && unsuccessful.isEmpty && problem(.header) == nil
        if headerSaysIt { return nil }
        return pausedUntil.map { Format.adjoin("已暂停至", Format.prose($0, now: now)) } ?? "已暂停"
    }

    // MARK: 管理来源

    /// 读出了来源（有或没有）、也读完了配方里的来源定义才列预设：读取中不下结论，引擎有问题时添加也做不成；
    /// 已有来源的 id 不同、命令和预设相同时也算已添加，要等来源定义读到才判断得了。
    var offersPresets: Bool { stepsRead && (content == .empty || content == .table) }

    /// 管理来源没有来源表时的两行，事实和主弹窗头部同一句：读取中只说正在读取，引擎有问题时说引擎的问题，
    /// 还没有来源时说从预设添加（来源定义没读完、预设还没列出时不写这句）。已有来源时为 nil。
    var sourcesEmpty: EmptyText? {
        let route: String?
        switch content {
        case .table: return nil
        case .loading: route = nil
        case .missing, .unusable: route = "装好之前不能添加来源"
        case .unreadable: route = "改好之前不能添加来源"
        case .empty: route = offersPresets ? "从下面的预设里添加" : nil
        }
        return EmptyText(fact: verdict(at: now).title, route: route)
    }

    /// 设置页“管理来源”一行的说明：读出来源时写个数，否则和主弹窗头部同一句。
    var sourcesSummary: String {
        content == .table ? "\(sources.count) 个来源" : verdict(at: now).title
    }

    // MARK: 日志

    /// 运行日志没有可列的记录时的两行；有记录可列时为 nil。onlyUnsuccessful 是打开着“只看未成功”。
    func logEmpty(onlyUnsuccessful: Bool) -> EmptyText? {
        guard logRead else { return EmptyText(fact: "正在读取日志", route: nil) }
        let days = Engine.logRetentionDays
        if log.isEmpty { return EmptyText(fact: "近 \(days) 天没有运行记录", route: "每次更新后按天列在这里") }
        guard onlyUnsuccessful, !log.contains(where: \.isUnsuccessful) else { return nil }
        return EmptyText(fact: "近 \(days) 天没有未成功的记录", route: "\(log.count) 次运行都成功了")
    }

    /// 这个来源最近一条未成功的记录。
    func failedEntry(of id: String) -> LogEntry? { log.first { $0.source == id && $0.isUnsuccessful } }

    /// 这个来源在结束于 time 的那一轮里的记录：同一轮的日志在结束时一次写出，离结束不到 roundWindow。
    func entry(of id: String, near time: Date) -> LogEntry? {
        log.first { $0.source == id && abs($0.time.timeIntervalSince(time)) < Self.roundWindow }
    }
}

extension Source {
    var isUnsuccessful: Bool { status == "failure" || status == "timeout" }
    /// “失败”或“超时”。
    var outcomeWord: String { status == "timeout" ? "超时" : "失败" }
}

extension StepReport {
    var isUnsuccessful: Bool { status == "failure" || status == "timeout" }
}

extension LogEntry {
    var isUnsuccessful: Bool { status == "failure" || status == "timeout" }
    var outcomeWord: String { status == "timeout" ? "超时" : "失败" }

    /// 展开的输出上方那一句：失败写退出码的说法，超时写运行了多久后被终止。
    var reasonText: String {
        status == "timeout" ? Board.terminated(after: duration) : Board.exitText(exitCode)
    }

    /// 说法里没写出退出码时，悬停提示补上它。
    var reasonHelp: String? { status == "timeout" ? nil : Board.exitHelp(exitCode) }
}
