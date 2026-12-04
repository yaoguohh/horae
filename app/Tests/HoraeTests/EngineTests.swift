import Foundation
@testable import Horae
import Testing

struct EngineClassifyTests {
    private func outcome(status: Int32, stdout: String = "", stderr: String = "", viaEnv: Bool = false,
                         launchError: String? = nil) -> ProcessOutcome {
        ProcessOutcome(launchError: launchError, viaEnv: viaEnv, status: status,
                       stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
    }

    @Test func successReturnsStdout() {
        #expect(Engine.classify(outcome(status: 0, stdout: "[]")) == .success(Data("[]".utf8)))
    }

    @Test func envNotFindingHoraeMeansMissing() {
        let o = outcome(status: 127, stderr: "env: horae: No such file or directory\n", viaEnv: true)
        #expect(Engine.classify(o) == .failure(.missing))
    }

    @Test func engineErrorCarriesItsOwnWords() {
        let o = outcome(status: 1, stderr: "加载 recipe 失败: parse recipe: 第 3 行第 9 列: bad\n")
        #expect(Engine.classify(o) == .failure(.failed("加载 recipe 失败: parse recipe: 第 3 行第 9 列: bad")))
    }

    // horae run 有来源失败时退出 1 但 stderr 为空：那是更新结果，由 status 表达，不算调用失败。
    @Test func runWithFailedStepsIsNotACallFailure() {
        #expect(Engine.classify(outcome(status: 1)) == .success(Data()))
    }

    @Test func launchFailureIsUnexpected() {
        #expect(Engine.classify(outcome(status: -1, launchError: "denied")) == .failure(.unexpected("无法启动 horae：denied")))
    }

    @Test func reasonsReadAsSentences() {
        #expect(EngineError.missing.reason == "没有找到 horae 引擎")
        #expect(EngineError.failed("未找到 step: x").reason == "未找到 step: x")
    }
}

struct EngineReadingTests {
    private let view = StatusView(generatedAt: fixedNow, paused: false, pausedUntil: nil, sources: [source("brew")])

    @Test func successMakesItReady() {
        var r = EngineReading()
        r.apply(.success(view))
        #expect(r.state == .ready)
        #expect(r.status?.sources.count == 1)
    }

    @Test func definiteFailuresReplaceTheState() {
        var r = EngineReading()
        r.apply(.success(view))
        r.apply(.failure(.missing))
        #expect(r.state == .missing)
        r.apply(.failure(.failed("加载 recipe 失败: x")))
        #expect(r.state == .unreadable("加载 recipe 失败: x"))
    }

    @Test func occasionalFailureKeepsTheLastReading() {
        var r = EngineReading()
        r.apply(.success(view))
        r.apply(.failure(.unexpected("引擎返回的状态无法解析")))
        #expect(r.state == .ready)
        #expect(r.status?.sources.count == 1)
    }

    // 从没读成功过就起不来或读不懂，多半是引擎坏了或版本对不上，打开 recipes.toml 解决不了。
    @Test func unexpectedFailureBeforeAnyReadMeansUnusable() {
        var r = EngineReading()
        r.apply(.failure(.unexpected("无法启动 horae：denied")))
        #expect(r.state == .unusable("无法启动 horae：denied"))
    }

    @Test func engineErrorStillMeansUnreadable() {
        var r = EngineReading()
        r.apply(.failure(.failed("加载 recipe 失败: x")))
        #expect(r.state == .unreadable("加载 recipe 失败: x"))
    }
}

struct LogRetentionTests {
    @Test func keepsTheEnginesRetentionWindowNewestFirst() {
        let names = ["run-20261203.log", "run-20261119.log", "run-20261118.log", "run-20261125.log",
                     "notes.txt", "run-2026.log"]
        #expect(Engine.retainedLogFiles(names, now: fixedNow) == ["run-20261203.log", "run-20261125.log", "run-20261119.log"])
    }
}

struct ControlFileTests {
    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "horae-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func writeCreatesTheFile() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "state/pause.json")
        guard case .success = Engine.writeJSON(Pause(paused: true, until: nil), to: url) else {
            Issue.record("write failed")
            return
        }
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func writeFailureSaysWhichFileAndWhy() throws {
        let dir = try scratch()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        guard case let .failure(error) = Engine.writeJSON(Pause(paused: true, until: nil), to: dir.appending(path: "pause.json")) else {
            Issue.record("write into a read-only directory succeeded")
            return
        }
        #expect(error.reason == "无法写入 pause.json：Permission denied")
    }
}

struct LogParseTests {
    // 容忍下来的失败：status 是 success，另记 tolerated 和输出。
    @Test func toleratedFailureKeepsItsOutput() {
        let text = """
        time=2026-12-04T10:00:00.000+08:00 level=INFO msg=step id=homebrew-cask status=success exit=1 duration=2m31s reason="" tolerated=true stderr_tail="Error: 2 casks failed\\nfoo"
        time=2026-12-04T10:00:00.000+08:00 level=INFO msg=step id=brew status=success exit=0 duration=48s reason=""
        time=2026-12-04T10:00:00.000+08:00 level=INFO msg=step id=npm status=skipped exit=0 duration=0s reason=未到期
        """
        let entries = Engine.logEntries(in: text)
        #expect(entries.map(\.source) == ["homebrew-cask", "brew"])
        #expect(entries[0].tolerated && entries[0].exitCode == 1 && entries[0].detail == "Error: 2 casks failed\nfoo")
        #expect(!entries[0].isUnsuccessful)
        #expect(!entries[1].tolerated)
    }
}

struct ContractTests {
    // last-run.json 照引擎现在写的样子：每一步没有 changes（引擎拿不到包级变更，不写）。
    @Test func lastRunDecodesWithoutChanges() throws {
        let json = #"""
        {"finished_at": "2026-12-04T10:00:00+08:00",
         "summary": {"ran": 1, "ok": 0, "failed": 1, "timeout": 0, "skipped": 2},
         "steps": [{"id": "rustup", "label": "Rust 工具链", "status": "failure", "exit_code": 1,
                    "duration": "1m3s", "output_tail": "boom"}]}
        """#
        let lr = try Engine.decoder.decode(LastRun.self, from: Data(json.utf8))
        #expect(lr.steps.map(\.id) == ["rustup"])
        #expect(lr.steps.first?.outputTail == "boom")
    }
}

// 引擎被强杀时 current.json 停在 running: true。引擎在进度里记下自己的进程号和进程启动时刻，
// app 读的时候发现进程已不在，或进程号已归了别的进程（启动时刻对不上），就当没有在运行。
struct AbandonedRunTests {
    private let started = Date(timeIntervalSince1970: 1_796_373_590.12)

    private func running(pid: Int32? = 4242, startedAt: Date? = nil) -> Current {
        Current(running: true, step: "brew", label: "Homebrew", index: 1, total: 1, startedAt: started, lastLines: [],
                pid: pid, processStartedAt: startedAt ?? started)
    }

    @Test func decodesTheEngineProcessAsGoWritesIt() throws {
        let json = #"{"running": true, "step": "brew", "started_at": "2026-12-04T16:40:02.5+08:00", "pid": 4242, "process_started_at": "2026-12-04T16:39:50.123456789+08:00"}"#
        let c = try Engine.decoder.decode(Current.self, from: Data(json.utf8))
        #expect(c.pid == 4242)
        #expect(abs((c.processStartedAt ?? .distantPast).timeIntervalSince1970 - 1_796_373_590.123) < 0.001)
    }

    @Test func judgesByTheProcessThatWroteIt() {
        #expect(!running().abandoned { _ in .started(self.started.addingTimeInterval(-0.05)) })
        #expect(running().abandoned { _ in .gone })
        #expect(running().abandoned { _ in .started(self.started.addingTimeInterval(7200)) })
        #expect(!running().abandoned { _ in .unknown })
        // 较旧的引擎不写进程号：照旧当它在运行。
        #expect(!running(pid: nil).abandoned { _ in .gone })
        var idle = running()
        idle.running = false
        #expect(!idle.abandoned { _ in .gone })
    }

    @Test func probeFindsLiveProcessesOnly() throws {
        guard case let .started(date) = Engine.processStart(getpid()) else {
            Issue.record("this test process should be found")
            return
        }
        #expect(date <= Date() && Date().timeIntervalSince(date) < 3600)
        let done = Process()
        done.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try done.run()
        done.waitUntilExit()
        #expect(Engine.processStart(done.processIdentifier) == .gone)
    }

    @Test func readingDropsARunLeftBehind() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "current-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Engine.encoder.encode(running()).write(to: url)
        #expect(Engine.readCurrent(url, probe: { _ in .gone }) == nil)
        #expect(Engine.readCurrent(url, probe: { _ in .started(self.started) })?.running == true)
    }
}
