import AppKit
import SwiftUI

// SourceIcon：按 step id 关键字映射到打包的品牌图标(Contents/Resources/icons/<key>.png)。
// 来源表每行都画一次，按 key 缓存，避免每次重绘都读盘。
@MainActor
enum SourceIcon {
    /// 图标所在的包：app 里是它自己；测试离屏画真实的来源行时换成仓库里的图标目录。
    static var bundle = Bundle.main
    private static var cache: [String: NSImage] = [:]

    static func image(for id: String) -> NSImage? {
        let key = iconKey(for: id)
        if let hit = cache[key] { return hit }
        guard let url = bundle.url(forResource: key, withExtension: "png", subdirectory: "icons")
            ?? bundle.url(forResource: key, withExtension: "png"),
            let image = NSImage(contentsOf: url)
        else { return nil }
        cache[key] = image
        return image
    }

    nonisolated static func iconKey(for id: String) -> String {
        let s = id.lowercased()
        if s.contains("hermes") { return "hermes" }
        if s.contains("brew") { return "brew" }
        if s.contains("npm") { return "npm" }
        if s.contains("claude") { return "claude" }
        if s.contains("codex") || s.contains("openai") { return "codex" }
        if s.contains("rust") || s.contains("cargo") { return "rustup" }
        if s.contains("pipx") || s.contains("pip") || s.contains("python") { return "pipx" }
        if s.contains("node") { return "node" }
        return "generic"
    }
}

// Format：时间与时长的中文写法。列里用绝对时间，今天只写时刻；数字配等宽数字显示。
enum Format {
    private static let clockStyle = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        timeZone: .current, calendar: .current
    )
    private static let monthDayStyle = Date.VerbatimFormatStyle(
        format: "\(month: .twoDigits)-\(day: .twoDigits)", timeZone: .current, calendar: .current
    )

    /// 相对 now 的日子：今天、明天、昨天，其余为 nil。
    private static func relativeDay(_ date: Date, now: Date) -> String? {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "今天" }
        if let d = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: d) { return "明天" }
        if let d = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: d) { return "昨天" }
        return nil
    }

    /// 时刻：“09:12”。
    static func clock(_ date: Date) -> String { date.formatted(clockStyle) }

    /// 来源表的两列：今天只写“20:04”，明天写“明天 09:12”，其余只写“11-16”，放得进 52 和 76 宽的列。
    static func column(_ date: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return date.formatted(clockStyle) }
        if let d = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: d) {
            return "明天 \(date.formatted(clockStyle))"
        }
        return date.formatted(monthDayStyle)
    }

    /// 句子里的时刻：今天也写出“今天 20:04”，更远的只写“11-16”。
    static func prose(_ date: Date, now: Date) -> String {
        relativeDay(date, now: now).map { "\($0) \(date.formatted(clockStyle))" } ?? date.formatted(monthDayStyle)
    }

    /// 日志按天分组的标题：“今天”“昨天”“11-10”。
    static func day(_ date: Date, now: Date) -> String {
        relativeDay(date, now: now) ?? date.formatted(monthDayStyle)
    }

    /// 秒数的中文写法：“48 秒”“1 分 03 秒”“15 分钟”“1 小时”“1 小时 02 分”。整分钟单独写“15 分”读着不像时长，
    /// 写成“15 分钟”；带了秒或小时的，“分”已经说得清。
    static func seconds(_ total: Int) -> String {
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        if h > 0 { return m > 0 ? "\(h) 小时 \(String(format: "%02d", m)) 分" : "\(h) 小时" }
        if m > 0 { return s > 0 ? "\(m) 分 \(String(format: "%02d", s)) 秒" : "\(m) 分钟" }
        return "\(s) 秒"
    }

    /// 把两段文字接起来：拉丁字母或数字与汉字相邻时中间留一个空格（“Homebrew 更新失败”），
    /// 两边都是汉字时直接相连（“npm 全局包更新失败”“最早明天 09:12”）。名称、时刻、时长、文件名这类
    /// 首尾的字随值变的插值，和汉字相接时都经过这里；整数计数总以数字开头结尾，直接写空格。
    static func adjoin(_ head: String, _ tail: String) -> String {
        guard let a = head.unicodeScalars.last, let b = tail.unicodeScalars.first else { return head + tail }
        let isHan = { (c: Unicode.Scalar) in c.properties.isIdeographic }
        let isWord = { (c: Unicode.Scalar) in c.isASCII && (c.properties.isAlphabetic || ("0"..."9").contains(c)) }
        return (isHan(a) && isWord(b)) || (isWord(a) && isHan(b)) ? "\(head) \(tail)" : head + tail
    }

    /// 一段空档的长短，取最大的整单位、往下取整：一小时内写“16 分钟”，一天内写“3 小时”，再长写“2 天”。
    static func gap(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 60 { return "\(minutes) 分钟" }
        if minutes < 24 * 60 { return "\(minutes / 60) 小时" }
        return "\(minutes / (24 * 60)) 天"
    }

    /// 正在更新的已用时间。
    static func elapsed(from start: Date, to now: Date) -> String {
        seconds(max(0, Int(now.timeIntervalSince(start))))
    }

    /// 引擎的 Go 时长（“2m31s”“15m0s”“1h2m3s”）转成中文写法；认不出时原样返回。
    static func duration(_ go: String) -> String {
        goSeconds(go).map(seconds) ?? go
    }

    /// 引擎的 Go 时长换成整秒；认不出时为 nil。
    private static func goSeconds(_ go: String) -> Int? {
        let units: [(String, Double)] = [("h", 3600), ("ms", 0.001), ("m", 60), ("s", 1)]
        var total = 0.0
        var rest = Substring(go)
        while !rest.isEmpty {
            let number = rest.prefix { $0.isNumber || $0 == "." }
            guard let value = Double(number) else { return nil }
            rest = rest.dropFirst(number.count)
            guard let unit = units.first(where: { rest.hasPrefix($0.0) }) else { return nil }
            total += value * unit.1
            rest = rest.dropFirst(unit.0.count)
        }
        return go.isEmpty ? nil : Int(total.rounded())
    }
}

// Output：命令输出的排法。
enum Output {
    /// 按真换行分段：\n、\r\n，以及进度条用来覆盖同一行的 \r。空行不单列（段距已经隔开），行首缩进照留。
    static func paragraphs(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }
    }
}

// Cadence：配方里的周期（“8h”“1d”“1w”）。引擎写回时总是化成能整除的最大单位，这里解析时也一样。
struct Cadence: Equatable {
    var count: Int
    var unit: Unit

    enum Unit: String, CaseIterable {
        case minute = "m", hour = "h", day = "d", week = "w"

        var label: String {
            switch self {
            case .minute: "分钟"
            case .hour: "小时"
            case .day: "天"
            case .week: "周"
            }
        }

        var seconds: TimeInterval {
            switch self {
            case .minute: 60
            case .hour: 3600
            case .day: 86400
            case .week: 604_800
            }
        }
    }

    /// 管理来源里周期下拉的常用档位。只留六档，下拉不至于遮住大半个页面；示例和预设用到的都在里面。
    static let choices: [Cadence] = [
        Cadence(count: 3, unit: .hour), Cadence(count: 6, unit: .hour), Cadence(count: 12, unit: .hour),
        Cadence(count: 1, unit: .day), Cadence(count: 3, unit: .day), Cadence(count: 1, unit: .week),
    ]

    /// 某一行的下拉：当前值不在档位里时按长短插进去，下拉里仍勾得出它。
    static func choices(including current: Cadence) -> [Cadence] {
        guard !choices.contains(current) else { return choices }
        return (choices + [current]).sorted { $0.interval < $1.interval }
    }

    init(count: Int, unit: Unit) {
        self.count = count
        self.unit = unit
    }

    /// 只认“正整数 + 单一单位”；“1h30m”这类组合周期返回 nil，界面只读显示原文。
    /// 和引擎的 humanDuration 一样化成能整除的最大单位（7d → 1w），手写的和写回的显示成同一句。
    init?(_ text: String) {
        let digits = text.prefix { $0.isNumber }
        guard let n = Int(digits), n > 0, let u = Unit(rawValue: String(text.dropFirst(digits.count))) else { return nil }
        let (total, overflow) = n.multipliedReportingOverflow(by: Int(u.seconds))
        guard !overflow, let unit = Unit.allCases.reversed().first(where: { total % Int($0.seconds) == 0 }) else { return nil }
        self.init(count: total / Int(unit.seconds), unit: unit)
    }

    var text: String { "\(count)\(unit.rawValue)" }

    var interval: TimeInterval { Double(count) * unit.seconds }

    /// “每天”“每周”“每 3 天”“每 6 小时”。下拉、预设和句子里都用这一种写法。
    var sentence: String { count == 1 ? "每\(unit.label)" : "每 \(count) \(unit.label)" }
}
