import AppKit
import Combine
import Foundation

// DirectoryWatcher：监听 state 目录变更，引擎写 current/last-run 后即时回调。
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject
    private let fd: Int32

    init?(url: URL, onChange: @escaping @Sendable () -> Void) {
        fd = open(url.path, O_EVTONLY)
        if fd < 0 { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend], queue: .main
        )
        source.setEventHandler(handler: onChange)
        let captured = fd
        source.setCancelHandler { close(captured) }
        source.resume()
    }

    deinit { source.cancel() }
}

// Store：菜单栏 app 的全部可观察状态。
@MainActor
final class Store: ObservableObject {
    /// status 读到的引擎状态与来源。
    @Published private(set) var reading = EngineReading()
    @Published var current: Current?
    @Published var lastRun: LastRun?
    // queued：用户点了更新或重试、还没轮到的来源。轮到它（成为 current 的运行步）后移出，
    // 带它的那个进程结束时也一并移出（没轮到就结束的：停用、引擎报错）。只为 UI 展示"排队中" + 去重。
    @Published private(set) var queued: Set<String> = []
    /// 已经发出、还没有结果的改配置动作（添加预设、改周期、移除）。
    @Published private(set) var busy: Set<ActionTarget> = []
    /// 最近一次没做成的动作，写在那一行第二行；同一处再做一次时清掉。
    @Published private(set) var problems: [ActionTarget: ActionFailure] = [:]
    /// 刚添加的来源：管理来源滚到它那一行标一下，过一会儿清掉。
    @Published private(set) var justAdded: String?
    /// app 自己起的、还没结束的 horae run：活着时同一件事不再起第二个（引擎串行执行，重复起只会多排一轮）。
    @Published private var runs: [UUID: AppRun] = [:]
    // 配方里的来源定义(周期、命令)与运行日志：弹窗打开时、运行结束后、增删改来源后重读。
    // 第一次读到之前是 nil：空数组会被读成“没有来源定义”“没有运行记录”，界面据此下结论。
    @Published private(set) var steps: [ConfigStep]?
    @Published private(set) var log: [LogEntry]?
    // 预设随 app 打包，不会变。
    let presets = Engine.loadPresets()
    /// 预设要的命令在这台 Mac 上的位置（horae config which）；还没查到或引擎查不了时为 nil，界面不下结论。
    @Published private(set) var located: [String: String?]?
    // 菜单栏标志的动画帧，只由菜单栏标签观察。
    let markClock = MarkClock()
    private var markSync: AnyCancellable?
    /// 弹窗开着没有。和 MenuBarExtraAccess 双向绑定：用户开关弹窗时跟着变，置为 true 会打开弹窗。
    @Published var popoverShown = false
    /// 点通知要换到的页面：弹窗出现时（已开着就立刻）换过去，然后清掉。
    @Published private(set) var landing: Page?
    /// 后台任务（LaunchAgent）在不在：启动时、每 20 秒、弹窗打开时查一次。
    @Published private(set) var background: Background = .unknown
    /// 自动检查多久一次，同一次探测从装好的 plist 里读；还没读时按 deploy 模板。
    @Published private(set) var checkInterval = BackgroundTask.defaultCheckInterval
    /// 这台 Mac 从什么时候起一直醒着，判断自动检查有没有停要扣掉睡眠。
    @Published private(set) var wakefulness: Wakefulness
    /// 系统设置里关了 Horae 的通知：启动时、弹窗打开时、引导里打开开关后查。
    @Published private(set) var notificationsOff = false

    private var watcher: DirectoryWatcher?
    private var timer: Timer?
    private var lastNotifiedFinishedAt: Date?
    /// tick 的序号：后起的那次带着更新的 current 和状态发布，先起的结果作废。
    private var tickSerial = 0
    // 上一次观察到的"正在运行步"id：用于在该步不再是当前运行步时把它移出 queued。
    private var lastRunningStep: String?
    private let notifier = Notifier()
    /// 查后台任务的办法：真机上问 ServiceManagement 和 launchctl，渲染夹具里换成固定的结果。
    private let probeBackground: @Sendable () -> BackgroundProbe
    /// 查系统设置里通知关没关：真机上问 UserNotifications，渲染夹具里换成固定的结果。
    private let probeNotifications: @Sendable () async -> Bool
    private let guide = SettingsGuide()
    private var sleepObservers: [NSObjectProtocol] = []

    /// app 起的一次 horae run；ids 为 nil 是“全部更新”。留住进程，结束时由 terminationHandler 回报。
    private struct AppRun {
        let process: Process
        let ids: [String]?
    }

    /// app 起的“全部更新”还没结束。
    private var runAllPending: Bool { runs.values.contains { $0.ids == nil } }

    init(probeBackground: @escaping @Sendable () -> BackgroundProbe = BackgroundTask.probe,
         probeNotifications: @escaping @Sendable () async -> Bool = Notifier.systemOff,
         launchedAt: Date = Date()) {
        self.probeBackground = probeBackground
        self.probeNotifications = probeNotifications
        wakefulness = Wakefulness(launchedAt: launchedAt)
        notifier.onTap = { [weak self] tap in self?.open(tap) }
        notifier.popoverShown = { [weak self] in self?.popoverShown ?? false }
        notifier.setup()
        // 确保目录存在，watcher 才能 attach；同时为契约文件就位。
        try? FileManager.default.createDirectory(at: Engine.stateDir, withIntermediateDirectories: true)
        // 基线：启动时记下当前 last-run，避免对历史结果重发通知。
        if let lr: LastRun = Engine.read(Engine.lastRunURL) {
            lastNotifiedFinishedAt = lr.finishedAt
            lastRun = lr
        }
        current = Engine.readCurrent()
        // 任何一处发布后都对一次菜单栏标志；它只在整体状态变了时换帧或播转场。
        markSync = objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncMark() }
        refreshStatus()
        reloadSteps()
        reloadLog()
        locatePresets()
        refreshBackground()
        refreshNotifications()
        startWatching()
        observeSleep()
        // tick 也随 state 目录的变化触发（运行时每半秒），后台任务只跟着这个计时器查，不随它一起频繁起 launchctl。
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
                self?.refreshBackground()
            }
        }
    }

    /// 记下睡下去和醒来：睡眠期间 launchd 不起检查，自动检查有没有停从醒来时算起。
    private func observeSleep() {
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wakefulness.willSleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wakefulness.didWake(at: Date()) }
            },
        ]
    }

    // launchctl 没能回答时保留上一次的在不在，不在“已停止”和正常之间来回跳；检查间隔每次照读到的换。
    private func refreshBackground() {
        let probe = probeBackground
        Task.detached(priority: .utility) {
            let found = probe()
            await MainActor.run {
                if found.background != .unknown || self.background == .unknown { self.background = found.background }
                self.checkInterval = found.checkInterval
            }
        }
    }

    private func refreshNotifications() {
        let probe = probeNotifications
        Task {
            let off = await probe()
            if off != notificationsOff { notificationsOff = off }
        }
    }

    /// 打开系统设置引导：收起弹窗，打开系统设置里那一页并贴上浮窗；开关打开后重查这一项。
    func openGuide(_ target: GuideTarget) {
        let copy = GuideCopy(target, osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                             policy: NotifyPolicy.current, checkInterval: checkInterval)
        let isDone: @Sendable () async -> Bool
        switch target {
        case .notifications:
            let probe = probeNotifications
            isDone = { await !probe() }
        case .background:
            let probe = probeBackground
            isDone = { probe().background != .disabled }
        }
        popoverShown = false
        guide.open(target, copy: copy, isDone: isDone) { [weak self] in
            switch target {
            case .notifications: self?.refreshNotifications()
            case .background: self?.refreshBackground()
            }
        }
    }

    private func startWatching() {
        // [weak self] 打破 Store→watcher→DispatchSource→闭包→Store 保留环，
        // 与下方 timer 的弱引用约定一致，确保 Store 释放时 watcher 能正常 cancel/close(fd)。
        watcher = DirectoryWatcher(url: Engine.stateDir) { [weak self] in
            Task { @MainActor in self?.tick() }
        }
    }

    func tick() {
        // 被强杀的引擎丢下的进度读成没有：那一轮已经结束，不再一直写“正在更新”。
        let next = Engine.readCurrent()
        // 一步刚跑完（current 换到下一步或整轮结束）时 state 已经写回，可要另起 status 才读得到。
        // 这时 current 等 status 读完一起发布，那一行直接从“正在更新”换到结果，不会先闪一下旧的状态；
        // 同一步的实时输出照常即时发布。
        let ended = Self.stepEnded(from: current, to: next)
        if !ended { publish(next) }
        if let lr: LastRun = Engine.read(Engine.lastRunURL) {
            handleLastRun(lr)
            // 一轮结束会同时写日志：last-run 换了就重读日志，运行日志与失败输出跟着更新。
            if lr.finishedAt != lastRun?.finishedAt { reloadLog() }
            lastRun = lr
        }
        tickSerial += 1
        let serial = tickSerial
        Task.detached(priority: .utility) {
            let result = Engine.runStatus()
            await MainActor.run {
                guard serial == self.tickSerial else { return }
                self.reading.apply(result)
                if ended { self.publish(next) }
            }
        }
    }

    /// 正在跑的那一步不再是当前运行步：换到了下一步，或整轮结束。
    nonisolated static func stepEnded(from old: Current?, to new: Current?) -> Bool {
        guard old?.running == true, let step = old?.step else { return false }
        return new?.running != true || new?.step != step
    }

    private func publish(_ next: Current?) {
        current = next
        reconcileQueue()
    }

    /// 菜单栏标志跟着整体状态走。读取中不下结论（overall 暂按空闲），第一次读完再直接画出来，开 app 时不播转场。
    private func syncMark() {
        let board = board()
        guard board.engine != .loading else { return }
        markClock.show(board.overall)
    }

    // popoverOpened：弹窗每次打开时重读状态、配方与日志(用户可能手改了 recipes.toml)，
    // 再查一遍预设要的命令(期间可能装了新工具)、后台任务和通知授权(可能刚在系统设置里改过)。
    func popoverOpened() {
        refreshStatus()
        reloadSteps()
        reloadLog()
        locatePresets()
        refreshBackground()
        refreshNotifications()
    }

    /// 点了通知：打开弹窗；点的是“查看日志”时先换到日志页，展开那一轮里那个来源的记录。
    private func open(_ tap: NoticeTap) {
        if case let .log(source, finishedAt) = tap {
            let board = board()
            let entry = source.flatMap { id in finishedAt.flatMap { board.entry(of: id, near: $0) } }
            landing = .log(focus: entry?.id)
        }
        popoverShown = true
    }

    /// 取走要换到的页面。
    func takeLanding() -> Page? {
        defer { landing = nil }
        return landing
    }

    // board 是弹窗此刻需要的全部事实(状态规则见 Board)。
    func board(now: Date = Date()) -> Board {
        Board(
            now: now,
            engine: reading.state,
            sources: reading.status?.sources ?? [],
            current: current,
            queued: queued,
            paused: reading.status?.paused == true,
            pausedUntil: reading.status?.pausedUntil,
            lastRun: lastRun,
            steps: Dictionary((steps ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            stepsRead: steps != nil,
            log: log ?? [],
            logRead: log != nil,
            runAllPending: runAllPending,
            problems: problems,
            background: background,
            awakeSince: wakefulness.since,
            checkInterval: checkInterval
        )
    }

    // 读不出来时保留上一次的来源定义；从没读到过就一直是 nil，管理来源不列预设（添加也会出同样的错）。
    // 引擎出了什么问题由 status 那一路显示。
    private func reloadSteps() {
        Task.detached(priority: .utility) {
            let result = Engine.configList()
            await MainActor.run { if case let .success(steps) = result { self.steps = steps } }
        }
    }

    // 查不了时保留上一次的结果；从没查到过就不下结论。
    private func locatePresets() {
        let names = Array(Set(presets.flatMap(\.which))).sorted()
        guard !names.isEmpty else { return }
        Task.detached(priority: .utility) {
            let result = Engine.configWhich(names)
            await MainActor.run { if case let .success(found) = result { self.located = found } }
        }
    }

    private func reloadLog() {
        Task.detached(priority: .utility) {
            let l = Engine.recentLogEntries()
            await MainActor.run { self.log = l }
        }
    }

    // reconcileQueue：当某步不再是"当前运行步"(切到下一步或整轮结束)即视为已跑完, 移出 queued。
    // 只认 current 的运行步迁移, 不依赖时间戳, 故旧 last-run 不会误清, 仍在等待的来源也保留。
    private func reconcileQueue() {
        let nowStep = current?.running == true ? current?.step : nil
        if let prev = lastRunningStep, prev != nowStep {
            queued.remove(prev)
        }
        lastRunningStep = nowStep
    }

    func refreshStatus() {
        Task.detached(priority: .utility) {
            let result = Engine.runStatus()
            await MainActor.run { self.reading.apply(result) }
        }
    }

    // 每一轮只判断一次：发不发、发什么由 RunNotice 按设置里的通知策略决定。
    private func handleLastRun(_ lr: LastRun) {
        guard lr.finishedAt != lastNotifiedFinishedAt else { return }
        lastNotifiedFinishedAt = lr.finishedAt
        let recovered = board().recovered(in: RunRound(lr))
        if let notice = RunNotice(lr, policy: .current, recovered: recovered) { notifier.post(notice) }
    }

    // MARK: 用户动作

    func runAll() {
        guard !runAllPending else { return }
        launch(ids: nil, from: .header, action: "全部更新")
    }

    /// retry 只重跑这几个没成功的来源（头部“重试”），它们进入排队。
    func retry(_ ids: [String]) {
        let fresh = ids.filter { !isPending($0) }
        guard !fresh.isEmpty else { return }
        launch(ids: fresh, from: .header, action: "重试")
    }

    /// run 更新一个来源；action 是点的那个按钮上的字（“更新”或“重试”），失败时写进原因。
    func run(_ id: String, action: String) {
        guard !isPending(id) else { return }
        launch(ids: [id], from: .source(id), action: action)
    }

    /// 已排队或正在跑：再点不重复起进程。
    private func isPending(_ id: String) -> Bool {
        queued.contains(id) || (current?.running == true && current?.step == id)
    }

    private func launch(ids: [String]?, from target: ActionTarget, action: String) {
        problems[target] = nil
        if let ids { queued.formUnion(ids) }
        let key = UUID()
        // 回调回到主线程时 launch 已经返回，runs 里已经有这一项（没起来时不记）。
        let process = Engine.startRun(only: ids) { [weak self] result in
            Task { @MainActor in self?.finishRun(key, ids: ids, result: result, failure: (target, action)) }
        }
        if let process { runs[key] = AppRun(process: process, ids: ids) }
        bumpSoon()
    }

    private func finishRun(_ key: UUID, ids: [String]?, result: Result<Void, EngineError>, failure: (ActionTarget, String)) {
        runs[key] = nil
        if let ids { queued.subtract(ids) }
        record(result, failure.1, at: failure.0)
        tick()
    }

    /// 记下动作的结果：没做成时写在发起的那一行（开始前已清掉旧的）。
    private func record(_ result: Result<Void, EngineError>, _ action: String, at target: ActionTarget) {
        if case let .failure(error) = result { problems[target] = ActionFailure(action: action, reason: error.reason) }
    }

    /// setEnabled 启用或停用一个来源；target 是点它的那一行（来源表或管理来源），没做成时写在那里。
    func setEnabled(_ id: String, _ enabled: Bool, from target: ActionTarget) {
        problems[target] = nil
        var ov = Engine.loadOverrides()
        if enabled {
            ov.removeValue(forKey: id) // 恢复 = 移除覆盖，回到 recipe 默认
        } else {
            ov[id] = Override(enabled: false)
        }
        let result = Engine.writeOverrides(ov)
        // 停用会让其待执行的 --wait run 被跳过(永不成为 current), 主动清掉排队态以免残留。
        if case .success = result, !enabled { queued.remove(id) }
        record(result, enabled ? "启用" : "停用", at: target)
        refreshStatus()
    }

    // 暂停与恢复没做成时写在头部补充。
    func pause(until: Date?) {
        problems[.header] = nil
        record(Engine.writePause(Pause(paused: true, until: until)), "暂停", at: .header)
        tick()
    }

    func resume() {
        problems[.header] = nil
        record(Engine.writePause(Pause(paused: false, until: nil)), "恢复", at: .header)
        tick()
    }

    // MARK: 来源管理(config 子命令读写 recipes.toml)

    func add(_ preset: Preset) {
        let step = ConfigStep(adding: preset)
        editRecipe(.preset(preset.id), "添加", reveal: preset.id) { Engine.configAdd(step) }
    }

    func remove(_ id: String) {
        queued.remove(id)
        problems[.source(id)] = nil
        editRecipe(.managed(id), "移除") { Engine.configRemove(id) }
    }

    // setCadence 只改周期：以 config list 读到的完整定义 upsert，env/timeout/shell 原样保留。
    func setCadence(_ id: String, _ cadence: Cadence) {
        guard var step = steps?.first(where: { $0.id == id }), step.cadence != cadence.text else { return }
        step.cadence = cadence.text
        let updated = step
        editRecipe(.managed(id), "修改周期") { Engine.configAdd(updated) }
    }

    // editRecipe 在后台跑一次 config 子命令，然后重读配方与状态；失败时把原因记在发起的那一行。
    // 配方和状态都读完再一起发布：预设从“可添加”消失的同时出现在“已添加”，进行中的按钮也和新配方同时恢复，
    // 中间不会空一下或先恢复成可点。做成时 reveal 的来源标一下。
    private func editRecipe(
        _ target: ActionTarget, _ action: String, reveal: String? = nil,
        _ edit: @escaping @Sendable () -> Result<Void, EngineError>
    ) {
        guard !busy.contains(target) else { return }
        busy.insert(target)
        problems[target] = nil
        Task.detached(priority: .userInitiated) {
            let result = edit()
            let listed = Engine.configList()
            let status = Engine.runStatus()
            await MainActor.run {
                self.busy.remove(target)
                self.record(result, action, at: target)
                if case let .success(steps) = listed { self.steps = steps }
                self.reading.apply(status)
                if case .success = result, let reveal { self.mark(reveal) }
            }
        }
    }

    private func mark(_ id: String) {
        justAdded = id
        Task {
            try? await Task.sleep(for: .seconds(Theme.Motion.Duration.addedHold))
            if justAdded == id { justAdded = nil }
        }
    }

    // 触发后稍候再刷新，吃到 current/last-run 的首个变更。
    private func bumpSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.tick()
        }
    }
}
