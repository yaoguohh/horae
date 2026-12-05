import Foundation

// LogEntry 是一条运行日志记录(运行日志页与失败输出)。
struct LogEntry: Identifiable {
    // 来源加时刻：日志重读后同一条记录 id 不变，展开与跳转的状态不会丢。
    var id: String { "\(source)@\(time.timeIntervalSinceReferenceDate)" }
    var time: Date
    var source: String
    var status: String
    var exitCode: Int
    var duration: String
    var detail: String // 失败/超时的子进程输出尾部
    /// 退出码非 0（127、126 除外），但来源设了 allow_failure：status 仍是 success，日志页写“失败，已容忍”，输出照样能展开。
    var tolerated = false
}

// ConfigStep 对应 `horae config list/add` 的 step JSON。
struct ConfigStep: Codable, Identifiable {
    var id: String
    var label: String?
    var cadence: String
    var command: [String]?
    var shell: String?
    var timeout: String?
    var env: [String: String]?
    var enabled: Bool?
    /// 退出码非 0 也算这一轮做完了。改周期时整条定义写回，它要跟着读到、写回去。
    var allowFailure: Bool?

    /// 命令的文字：shell 原文，或 argv 用空格连起来。管理来源的命令预览和预设比对都用它。
    var commandText: String { shell ?? (command ?? []).joined(separator: " ") }
}

extension ConfigStep {
    /// 添加预设时写进配方的定义：预设里有的原样带上。
    init(adding preset: Preset) {
        self.init(id: preset.id, label: preset.label, cadence: preset.cadence, command: nil, shell: preset.shell,
                  timeout: nil, env: nil, enabled: nil, allowFailure: preset.allowFailure)
    }
}

// Preset 是随 app 打包的预设来源（app/presets.json，规则见 docs/presets.md），在管理来源里添加。
struct Preset: Codable, Identifiable {
    var id: String
    var label: String
    /// 一句话说更新什么。
    var detail: String
    /// 要的命令：第一项是命令名，其余是命令自己补进 PATH 的位置（$HOME/.../命令名）。
    var which: [String]
    var cadence: String
    var shell: String
    /// 整条命令失败也算做完了（presets.json 里的键是 allow_failure，和配方同名）。
    var allowFailure: Bool?

    /// 这台 Mac 上没找到时写在第二行的话。
    var missingNote: String { Format.adjoin("找不到", which.first ?? id) }
}

/// 一次 horae 子进程调用的原始结果。
struct ProcessOutcome {
    /// 子进程没起来时系统给的原因。
    var launchError: String?
    /// 是否经 /usr/bin/env 在 PATH 里找 horae：这时退出码 127 是 env 没找到它。
    var viaEnv: Bool
    var status: Int32
    var stdout: Data
    var stderr: Data
}

/// horae 调用失败的原因。
enum EngineError: Error, Equatable {
    /// ~/.local/bin/horae 不可执行，PATH 里也找不到。
    case missing
    /// 引擎报错退出，带它写在 stderr 的原话。
    case failed(String)
    /// 起不来、输出读不懂、写不进控制文件这类意外。
    case unexpected(String)

    /// 写在出错那一行第二行的原因。
    var reason: String {
        switch self {
        case .missing: "没有找到 horae 引擎"
        case let .failed(message), let .unexpected(message): message
        }
    }
}

// Engine 是与 Go 引擎(horae CLI + state 目录契约文件)的全部接口。
// 读契约文件 / 跑 status --json / shell out 手动触发 / 写 pause+overrides。
enum Engine {
    // MARK: 路径(与引擎 paths 包一致)

    static var stateDir: URL {
        let base = ProcessInfo.processInfo.environment["XDG_STATE_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/state")
        return base.appending(path: "horae")
    }

    static var currentURL: URL { stateDir.appending(path: "current.json") }
    static var lastRunURL: URL { stateDir.appending(path: "last-run.json") }
    static var pauseURL: URL { stateDir.appending(path: "pause.json") }
    static var overridesURL: URL { stateDir.appending(path: "overrides.json") }

    static var logDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/horae")
    }

    // MARK: JSON 编解码(snake_case + 宽松 ISO 日期)

    // ISO8601DateFormatter 非 Sendable 且非线程安全，按调用就地创建，避免静态共享态。
    private static func parseISO(_ s: String) -> Date {
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = full.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: s) ?? .distantPast
    }

    private static func formatISO(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        // 宽松解析：解析不出(如清空后的零值时间)回落到 distantPast，避免整个对象解码失败。
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            return parseISO(s)
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(formatISO(date))
        }
        e.outputFormatting = [.prettyPrinted]
        return e
    }()

    static func read<T: Decodable>(_ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    /// 读实时进度；被强杀的引擎丢下的（写它的进程已不在）当作没有，和没有这个文件一样。
    static func readCurrent(_ url: URL = currentURL, probe: (Int32) -> ProcessCheck = processStart) -> Current? {
        guard let current: Current = read(url) else { return nil }
        return current.abandoned(probe: probe) ? nil : current
    }

    /// 进程号 pid 现在那个进程的启动时刻，取内核的 kinfo_proc（sysctl kern.proc.pid）。
    static func processStart(_ pid: Int32) -> ProcessCheck {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return .unknown }
        guard size > 0 else { return .gone }
        let start = info.kp_proc.p_un.__p_starttime
        return .started(Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000))
    }

    // MARK: CLI

    /// 找不到引擎时“安装说明”打开的地方：README 的安装一节。
    static let installGuideURL = URL(string: "https://github.com/yaoguohh/horae/blob/main/README.zh-CN.md#%E5%AE%89%E8%A3%85")!

    /// make install 装引擎的地方，也是 LaunchAgent 起的那个文件。
    static var localBinary: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/horae")
    }

    // makeProcess 优先用 ~/.local/bin/horae；否则经 /usr/bin/env 走 PATH。
    private static func makeProcess(_ args: [String]) -> (process: Process, viaEnv: Bool) {
        let p = Process()
        let local = localBinary
        if FileManager.default.isExecutableFile(atPath: local.path) {
            p.executableURL = local
            p.arguments = args
            return (p, false)
        }
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["horae"] + args
        return (p, true)
    }

    /// 另一条线程读到的输出；group.wait() 之后才取，不会和写入同时发生。
    private final class Collected: @unchecked Sendable {
        var data = Data()
    }

    /// execute 同步跑一次 horae 并收齐两路输出（请在后台线程调用）。
    private static func execute(_ args: [String], input: Data? = nil) -> ProcessOutcome {
        let (p, viaEnv) = makeProcess(args)
        let out = Pipe(), err = Pipe()
        let inPipe = input.map { _ in Pipe() }
        p.standardOutput = out
        p.standardError = err
        p.standardInput = inPipe ?? FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            return ProcessOutcome(launchError: error.localizedDescription, viaEnv: viaEnv, status: -1, stdout: Data(), stderr: Data())
        }
        if let input, let inPipe { feed(input, to: inPipe.fileHandleForWriting) }
        // stderr 在另一条线程读：两路都读到底，哪一路写满管道缓冲都不会把子进程卡住。
        let stderr = Collected()
        let errHandle = err.fileHandleForReading
        let group = DispatchGroup()
        DispatchQueue.global(qos: .utility).async(group: group) { stderr.data = errHandle.readDataToEndOfFile() }
        let stdout = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        return ProcessOutcome(launchError: nil, viaEnv: viaEnv, status: p.terminationStatus, stdout: stdout, stderr: stderr.data)
    }

    // 子进程可能没读 stdin 就退出了（如 env 找不到 horae）。写一个读端已关的管道默认收到 SIGPIPE，
    // 整个 app 被杀掉；关掉这个管道的 SIGPIPE，写入才会变成可捕获的 EPIPE。
    // 用可抛 Swift error 的 write(contentsOf:)，而非弃用 write(_:) 抛出的、try? 接不住的 ObjC NSException。
    private static func feed(_ data: Data, to handle: FileHandle) {
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            // 子进程没读完 stdin 就退出了，原因在它的退出码和 stderr 里。
            try? handle.close()
        }
    }

    /// classify 把一次调用分成成功与三类失败。退出码非 0 而 stderr 为空的只有 horae run：
    /// 有来源没更新成功，那是更新结果，由 status 表达，不算调用失败。
    static func classify(_ o: ProcessOutcome) -> Result<Data, EngineError> {
        if let launchError = o.launchError { return .failure(.unexpected("无法启动 horae：\(launchError)")) }
        if o.viaEnv, o.status == 127 { return .failure(.missing) }
        let message = String(decoding: o.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if o.status != 0, !message.isEmpty { return .failure(.failed(message)) }
        return .success(o.stdout)
    }

    // runStatus 同步跑 horae status --json(请在后台线程调用)。
    static func runStatus() -> Result<StatusView, EngineError> {
        classify(execute(["status", "--json"])).flatMap { data in
            guard let view = try? decoder.decode(StatusView.self, from: data) else {
                return .failure(.unexpected("引擎返回的状态无法解析，可能是引擎和 app 的版本不一致"))
            }
            return .success(view)
        }
    }

    /// startRun 起一次 horae run --force --wait，ids 为 nil 时跑全部启用的来源；结束时在后台线程回调。
    /// --wait：撞单实例锁则排队等上一轮结束再跑，而非静默丢弃。返回 nil 是没起来，回调已经给出原因。
    static func startRun(only ids: [String]?, onExit: @escaping @Sendable (Result<Void, EngineError>) -> Void) -> Process? {
        var args = ["run", "--force", "--wait"]
        if let ids { args += ["--only", ids.joined(separator: ",")] }
        let (p, viaEnv) = makeProcess(args)
        let err = Pipe()
        let errHandle = err.fileHandleForReading
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        // run 只在出错时写 stderr，几行字，等它退出后再读不会写满管道。
        p.terminationHandler = { proc in
            let outcome = ProcessOutcome(launchError: nil, viaEnv: viaEnv, status: proc.terminationStatus,
                                         stdout: Data(), stderr: errHandle.readDataToEndOfFile())
            onExit(classify(outcome).map { _ in })
        }
        do {
            try p.run()
        } catch {
            let outcome = ProcessOutcome(launchError: error.localizedDescription, viaEnv: viaEnv, status: -1, stdout: Data(), stderr: Data())
            onExit(classify(outcome).map { _ in })
            return nil
        }
        return p
    }

    // MARK: 写控制文件(原子)

    static func writePause(_ pause: Pause) -> Result<Void, EngineError> {
        writeJSON(pause, to: pauseURL)
    }

    static func writeOverrides(_ overrides: [String: Override]) -> Result<Void, EngineError> {
        writeJSON(overrides, to: overridesURL)
    }

    static func loadOverrides() -> [String: Override] {
        read(overridesURL) ?? [:]
    }

    static func loadPause() -> Pause {
        read(pauseURL) ?? Pause(paused: false, until: nil)
    }

    /// writeJSON 原子写一个控制文件（.atomic 先写临时文件再改名，引擎读不到半截内容）。
    /// 写不进时带上文件名和系统给的原因，由发起的那一行写出来。
    static func writeJSON<T: Encodable>(_ value: T, to url: URL) -> Result<Void, EngineError> {
        do {
            let data = try encoder.encode(value)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return .success(())
        } catch {
            return .failure(.unexpected("\(Format.adjoin("无法写入", url.lastPathComponent))：\(systemReason(error))"))
        }
    }

    /// 系统给的原因：取底层的 POSIX 错误（“Permission denied”），没有时用错误本身的说明。
    private static func systemReason(_ error: Error) -> String {
        let ns = error as NSError
        if let posix = ns.userInfo[NSUnderlyingErrorKey] as? NSError, posix.domain == NSPOSIXErrorDomain {
            return String(cString: strerror(Int32(posix.code)))
        }
        return ns.localizedDescription
    }

    // MARK: 运行日志

    /// 引擎保留运行日志的天数（main.go 调 logs.Prune 时传的 14）。
    static let logRetentionDays = 14

    /// retainedLogFiles 取保留期内的 run-YYYYMMDD.log，新的在前。边界与引擎 logs.stale 相同：
    /// 早于“今天 00:00 往前 14 天”的才过期。引擎只在运行时清理，这里按同一规则再筛，“近 14 天”才成立。
    static func retainedLogFiles(_ names: [String], now: Date) -> [String] {
        let calendar = Calendar.current
        guard let cutoff = calendar.date(byAdding: .day, value: -logRetentionDays, to: calendar.startOfDay(for: now)) else { return [] }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = Calendar(identifier: .gregorian)
        day.timeZone = calendar.timeZone
        day.dateFormat = "yyyyMMdd"
        return names.filter { name in
            guard name.hasPrefix("run-"), name.hasSuffix(".log") else { return false }
            let stamp = String(name.dropFirst(4).dropLast(4))
            guard stamp.count == 8, let date = day.date(from: stamp) else { return false }
            return date >= cutoff
        }
        .sorted(by: >)
    }

    /// 保留期内的全部执行记录，新的在前。
    static func recentLogEntries(now: Date = Date()) -> [LogEntry] {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: logDir.path) else { return [] }
        var entries: [LogEntry] = []
        for name in retainedLogFiles(files, now: now) {
            guard let text = try? String(contentsOf: logDir.appending(path: name), encoding: .utf8) else { continue }
            entries += logEntries(in: text)
        }
        return entries.sorted { $0.time > $1.time }
    }

    /// 一个日志文件里执行过的来源，按文件里的顺序。
    static func logEntries(in text: String) -> [LogEntry] {
        var entries: [LogEntry] = []
        for raw in text.split(separator: "\n") {
            // 每次检查都给没到期的来源写一条 skipped，占了日志的绝大多数，先按字面跳过、不逐字解析。
            // status 字段在 stderr_tail 之前，第一处“ status=”就是它。
            if let field = raw.range(of: " status="), raw[field.upperBound...].hasPrefix("skipped") { continue }
            let kv = parseSlogLine(String(raw))
            guard kv["msg"] == "step", kv["status"] != "skipped" else { continue }
            entries.append(LogEntry(
                time: parseISO(kv["time"] ?? ""),
                source: kv["id"] ?? "?",
                status: kv["status"] ?? "",
                exitCode: Int(kv["exit"] ?? "") ?? 0,
                duration: kv["duration"] ?? "",
                detail: kv["stderr_tail"] ?? "",
                tolerated: kv["tolerated"] == "true"
            ))
        }
        return entries
    }

    // slogEscapes：slog 引号值用 Go strconv.Quote 转义，失败输出里的换行与制表符要还原。
    private static let slogEscapes: [Character: Character] = ["n": "\n", "t": "\t", "r": "\r"]

    // parseSlogLine 解析 slog text handler 的 key=value 行(值可带引号转义)。
    private static func parseSlogLine(_ line: String) -> [String: String] {
        var dict: [String: String] = [:]
        let chars = Array(line)
        let n = chars.count
        var i = 0
        while i < n {
            while i < n, chars[i] == " " { i += 1 }
            var key = ""
            while i < n, chars[i] != "=", chars[i] != " " { key.append(chars[i]); i += 1 }
            guard i < n, chars[i] == "=" else { break }
            i += 1
            var val = ""
            if i < n, chars[i] == "\"" {
                i += 1
                while i < n, chars[i] != "\"" {
                    if chars[i] == "\\", i + 1 < n {
                        i += 1
                        val.append(slogEscapes[chars[i]] ?? chars[i]); i += 1
                        continue
                    }
                    val.append(chars[i]); i += 1
                }
                if i < n { i += 1 }
            } else {
                while i < n, chars[i] != " " { val.append(chars[i]); i += 1 }
            }
            if !key.isEmpty { dict[key] = val }
        }
        return dict
    }

    // MARK: 来源管理(config 命令读写 recipe.toml；方案甲)

    // 以下三个同步跑，请在后台线程调用。

    static func configList() -> Result<[ConfigStep], EngineError> {
        classify(execute(["config", "list"])).flatMap { data in
            guard let steps = try? decoder.decode([ConfigStep].self, from: data) else {
                return .failure(.unexpected("引擎返回的来源无法解析"))
            }
            return .success(steps)
        }
    }

    static func configAdd(_ step: ConfigStep) -> Result<Void, EngineError> {
        guard let data = try? encoder.encode(step) else { return .failure(.unexpected("来源无法编码")) }
        return classify(execute(["config", "add"], input: data)).map { _ in }
    }

    static func configRemove(_ id: String) -> Result<Void, EngineError> {
        classify(execute(["config", "remove", id])).map { _ in }
    }

    /// 预设要的命令在不在：交给 horae config which，按引擎运行来源时的 PATH 找（请在后台线程调用）。
    static func configWhich(_ names: [String]) -> Result<[String: String?], EngineError> {
        classify(execute(["config", "which"] + names)).flatMap { data in
            guard let found = locations(from: data) else {
                return .failure(.unexpected("引擎返回的命令位置无法解析"))
            }
            return .success(found)
        }
    }

    /// config which 的输出 {参数: 路径或 null}。键是命令名和路径，用不做 snake_case 转换的解码器。
    static func locations(from data: Data) -> [String: String?]? {
        try? JSONDecoder().decode([String: String?].self, from: data)
    }

    static func loadPresets() -> [Preset] {
        guard let url = Bundle.main.url(forResource: "presets", withExtension: "json")
            ?? Bundle.main.url(forResource: "presets", withExtension: "json", subdirectory: "Resources"),
            let data = try? Data(contentsOf: url) else { return [] }
        return presets(from: data) ?? []
    }

    /// presets.json 的键和配方同名（allow_failure），按 snake_case 解码。
    static func presets(from data: Data) -> [Preset]? {
        try? decoder.decode([Preset].self, from: data)
    }

    static var recipeURL: URL {
        let base = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config")
        return base.appending(path: "horae/recipes.toml")
    }
}

/// 一个进程号现在的情况：没有这个进程、有（带它的启动时刻）、查不了。
enum ProcessCheck: Equatable {
    case gone
    case started(Date)
    case unknown
}

extension Current {
    /// 引擎记的启动时刻是进程里自己取的，比内核记的晚几毫秒；差不到这么多算同一个进程。进程号被复用时，
    /// 新进程总在原来那个退出之后才起，差得远。和引擎 report.processStartSlack 同一个数。
    static let processStartSlack: TimeInterval = 2

    /// 这份进度是不是被强杀的引擎丢下的：写它的进程已经不在，或者这个进程号已归了别的进程（启动时刻对不上）。
    /// 查不了，或较旧的引擎没写进程号时，不下这个结论，照旧当它在运行。
    func abandoned(probe: (Int32) -> ProcessCheck) -> Bool {
        guard running, let pid, pid > 0 else { return false }
        switch probe(pid) {
        case .unknown: return false
        case .gone: return true
        case let .started(date):
            guard let processStartedAt else { return false }
            return abs(date.timeIntervalSince(processStartedAt)) > Self.processStartSlack
        }
    }
}
