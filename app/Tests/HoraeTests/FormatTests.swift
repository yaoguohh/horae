@testable import Horae
import Testing

struct FormatTests {
    @Test func adjoinSpacesLatinAgainstHan() {
        #expect(Format.adjoin("Homebrew", "更新失败") == "Homebrew 更新失败")
        #expect(Format.adjoin("npm 全局包", "更新失败") == "npm 全局包更新失败")
        #expect(Format.adjoin("正在更新", "Codex") == "正在更新 Codex")
    }

    @Test func goDurationsReadAsChinese() {
        #expect(Format.duration("48s") == "48 秒")
        #expect(Format.duration("2m31s") == "2 分 31 秒")
        #expect(Format.duration("1h2m3s") == "1 小时 02 分")
        #expect(Format.duration("soon") == "soon")
    }

    @Test func columnWritesTodayAsClockOnly() {
        #expect(Format.column(fixedNow.addingTimeInterval(-1800), now: fixedNow) == "13:30")
        #expect(Format.column(fixedNow.addingTimeInterval(86400), now: fixedNow) == "明天 14:00")
        #expect(Format.column(fixedNow.addingTimeInterval(-3 * 86400), now: fixedNow) == "11-30")
    }
}

struct CadenceTests {
    @Test func onlySingleUnitCadencesParse() {
        #expect(Cadence("8h") == Cadence(count: 8, unit: .hour))
        #expect(Cadence("1h30m") == nil)
        #expect(Cadence("1d")?.sentence == "每天")
        #expect(Cadence("8h")?.sentence == "每 8 小时")
    }
}
