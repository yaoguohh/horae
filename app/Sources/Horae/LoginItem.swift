import Foundation
import ServiceManagement

// LoginItem：登录时打开(SMAppService 登录项)。需 .app 有签名身份；dev(swift run)会抛错，忽略。
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("horae login item: %@", String(describing: error))
        }
    }
}

// BackgroundTask：引擎的 LaunchAgent（make install 装到 ~/Library/LaunchAgents，每 5 分钟起一次 horae run）。
// 它是 app 之外单独装的旧式 plist，只能查不能注册：被关掉时由用户在系统设置里打开，没加载时按安装说明重装。
enum BackgroundTask {
    /// 与 deploy/com.user.horae.plist、Makefile 一致。
    static let label = "com.user.horae"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents/\(label).plist")
    }

    /// deploy/com.user.horae.plist 模板的 StartInterval：装好的 plist 读不到时按它算。
    static let defaultCheckInterval: TimeInterval = 300

    /// 查一次后台任务（会起一次 launchctl，请在后台线程调用）。
    static func probe() -> BackgroundProbe {
        BackgroundProbe(
            background: Background(switchedOff: SMAppService.statusForLegacyPlist(at: plistURL) == .requiresApproval, loaded: isLoaded()),
            checkInterval: checkInterval(fromPlist: try? Data(contentsOf: plistURL))
        )
    }

    /// 装好的 plist 里的 StartInterval（秒）。间隔只有这一份事实：v0.1.0–v0.1.2 装的是 3600，之后的模板是 300，
    /// 只经 Sparkle 升级 app、没重跑 make install 的机器上仍是 3600。不在、读不懂、没有或不是正数时按模板的 300。
    static func checkInterval(fromPlist data: Data?) -> TimeInterval {
        guard let data,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let seconds = plist["StartInterval"] as? Int, seconds > 0
        else { return defaultCheckInterval }
        return TimeInterval(seconds)
    }

    /// launchctl print gui/<uid>/<label>：退出 0 是加载着，113 是没有这个服务；起不来或别的退出码时为 nil。
    private static func isLoaded() -> Bool? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["print", "gui/\(getuid())/\(label)"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            return nil
        }
        p.waitUntilExit()
        switch p.terminationStatus {
        case 0: return true
        case 113: return false
        default: return nil
        }
    }

    /// 打开系统设置的登录项那一页（“允许在后台”在里面）。
    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
