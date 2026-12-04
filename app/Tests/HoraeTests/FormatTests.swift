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
        #expect(Format.duration("15m0s") == "15 分钟")
        #expect(Format.duration("1h0m0s") == "1 小时")
        #expect(Format.duration("1h2m3s") == "1 小时 02 分")
        #expect(Format.duration("soon") == "soon")
    }

    // 整分钟单独写“15 分”读着不像时长；行尾的时长和“15 分钟后被终止”用同一种写法。
    @Test func wholeMinutesReadAsMinutes() {
        #expect(Format.seconds(900) == "15 分钟")
        #expect(Format.seconds(63) == "1 分 03 秒")
        #expect(Format.seconds(3600) == "1 小时")
        #expect(Format.seconds(0) == "0 秒")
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

    // 引擎写回时化成能整除的最大单位（humanDuration），手写的 7d 和写回的 1w 是同一个周期。
    @Test func normalizesToTheLargestWholeUnitLikeTheEngine() {
        #expect(Cadence("7d") == Cadence(count: 1, unit: .week))
        #expect(Cadence("7d")?.text == "1w")
        #expect(Cadence("14d")?.sentence == "每 2 周")
        #expect(Cadence("24h")?.sentence == "每天")
        #expect(Cadence("120m") == Cadence(count: 2, unit: .hour))
        #expect(Cadence("90m") == Cadence(count: 90, unit: .minute))
        #expect(Cadence("3d")?.text == "3d")
    }

    @Test func absurdlyLongCadencesAreNotChoosable() {
        #expect(Cadence("99999999999999999w") == nil)
    }

    // 下拉只留常用的六档，示例和预设用到的每 3 小时、每天、每周都在里面。
    @Test func choicesAreTheSixCommonCadences() {
        #expect(Cadence.choices.map(\.text) == ["3h", "6h", "12h", "1d", "3d", "1w"])
    }

    // 当前值不在档位里时按长短插进去，下拉里仍勾得出它；在档位里时不重复。
    @Test func theCurrentCadenceIsAlwaysAChoice() {
        #expect(Cadence.choices(including: Cadence(count: 6, unit: .hour)) == Cadence.choices)
        #expect(Cadence.choices(including: Cadence(count: 8, unit: .hour)).map(\.text) == ["3h", "6h", "8h", "12h", "1d", "3d", "1w"])
        #expect(Cadence.choices(including: Cadence(count: 90, unit: .minute)).first?.text == "90m")
        #expect(Cadence.choices(including: Cadence(count: 2, unit: .week)).last?.text == "2w")
    }
}

struct OutputTests {
    // 按真换行分段（\n、\r\n，以及进度条常用的 \r），空行不单列；行首的缩进照留。
    @Test func splitsOnRealLineBreaksAndSkipsBlankLines() {
        #expect(Output.paragraphs("a\n\nb\r\nc\n  \n") == ["a", "b", "c"])
        #expect(Output.paragraphs("50%\r100%\n  indented") == ["50%", "100%", "  indented"])
        #expect(Output.paragraphs("") == [])
    }
}

struct GapTests {
    // 一段空档的长短：一小时内写分钟，一天内写小时，再长写天，都往下取整。
    @Test func gapsUseTheLargestWholeUnit() {
        #expect(Format.gap(16 * 60 + 40) == "16 分钟")
        #expect(Format.gap(3 * 3600 + 5 * 60) == "3 小时")
        #expect(Format.gap(26 * 3600) == "1 天")
        #expect(Format.gap(50 * 3600) == "2 天")
    }
}
