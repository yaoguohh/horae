import Foundation

// 与 Go 引擎 internal/report + internal/control 的 JSON 契约一一对应。
// 键为 snake_case，解码用 .convertFromSnakeCase(见 Engine)。

struct StatusView: Codable {
    var generatedAt: Date
    var paused: Bool
    var pausedUntil: Date?
    var sources: [Source]
}

struct Source: Codable, Identifiable {
    var id: String
    var label: String
    var enabled: Bool
    var status: String
    var lastSuccessAt: Date?
    var lastDuration: String?
    var lastExitCode: Int
    /// 连续未成功的次数，引擎记的，不受日志保留期限制。较旧的引擎不给，为 nil。
    var failureStreak: Int?
    var nextDueAt: Date?
    var due: Bool
}

struct Current: Codable {
    var running: Bool
    var step: String?
    var label: String?
    var index: Int?
    var total: Int?
    var startedAt: Date?
    var lastLines: [String]?
    /// 写这份进度的引擎进程：进程号和进程启动时刻。引擎被强杀时来不及把 running 清掉，app 据此认出（见 abandoned）。
    /// 较旧的引擎不写，为 nil。
    var pid: Int32? = nil
    var processStartedAt: Date? = nil
}

struct LastRun: Codable {
    var finishedAt: Date
    var summary: RunSummary
    var steps: [StepReport]
}

struct RunSummary: Codable {
    var ran: Int
    var ok: Int
    var failed: Int
    var timeout: Int
    var skipped: Int
}

struct StepReport: Codable, Identifiable {
    var id: String
    var label: String
    var status: String
    var exitCode: Int
    var duration: String
    /// 退出码非 0（127、126 除外），但来源设了 allow_failure，算成功（status 为 success）；没有这个键时是 nil。
    var tolerated: Bool?
    var outputTail: String?
}

// app 写、引擎读。
struct Pause: Codable {
    var paused: Bool
    var until: Date?
}

struct Override: Codable {
    var enabled: Bool?
}
