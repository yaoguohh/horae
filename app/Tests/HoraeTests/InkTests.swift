import CoreGraphics
@testable import Horae
import Testing

// 样例照 ulegal 的 ink.test（11–16 号字在 1x、2x 下的实测）：只有 x 高一带的西文要按 x 高看，伸到大写高度的按大写看。
struct InkBandTests {
    @Test(arguments: [
        "special", "sales-and-use-tax", "trade-compliance", "local-employment", "Exclusive", "xoxo",
        "md", "lg", "primary", "Use", "Admin", "+2 sources", "Timed out",
        "Homebrew", "Claude Code", "Codex", "Hermes", "pipx",
    ])
    func lowercaseWordsSitOnTheXHeight(text: String) {
        #expect(InkBand(text) == .ex)
    }

    @Test(arguments: ["API", "ESG", "2026", "Draft", "Word", "left", "Chats", "Skip", "1 / 2", "*", "–", "·", "13:20", "11-16"])
    func capitalsDigitsAndPunctuationSitOnTheCapHeight(text: String) {
        #expect(InkBand(text) == .cap)
    }

    @Test(arguments: ["法律与合规", "GDPR 合规", "special 合规", "ひらがな", "한국어", "↑", "↑ ↓", "", "npm 全局包", "明天 09:12"])
    func cjkAndBareSymbolsUseTheWholeGlyph(text: String) {
        #expect(InkBand(text) == .ink)
    }

    // 量的时候换上的参考字：含中日韩文字的只留这些字，ex 换 x，cap 换 H，纯符号不换。
    @Test func referenceKeepsOnlyWhatTheBandIsMeasuredBy() {
        #expect(InkBand.reference(for: "npm 全局包") == "全局包")
        #expect(InkBand.reference(for: "Homebrew") == "x")
        #expect(InkBand.reference(for: "API") == "H")
        #expect(InkBand.reference(for: "↑ ↓") == "↑ ↓")
    }
}

// 上移量：字框照常居中，笔画中线比框的中线低多少就往上挪多少，取整到设备像素。数值随系统字体（SF 加苹方），
// 这里钉住的是 13 号与 11 号在 1x、2x 下的结果。
struct InkLiftTests {
    @Test func lowercaseLatinNamesRiseTheMost() {
        #expect(Ink.lift(of: "Homebrew", face: Theme.Typeface.Face.body, scale: 2) == 1.5)
        #expect(Ink.lift(of: "Homebrew", face: Theme.Typeface.Face.body, scale: 1) == 2)
    }

    @Test func hanRisesHalfAPointOnRetinaOnly() {
        #expect(Ink.lift(of: "npm 全局包", face: Theme.Typeface.Face.body, scale: 2) == 0.5)
        #expect(Ink.lift(of: "npm 全局包", face: Theme.Typeface.Face.body, scale: 1) == 0)
    }

    @Test func smallDigitsAndHanStayPut() {
        for scale: CGFloat in [1, 2] {
            #expect(Ink.lift(of: "13:20", face: Theme.Typeface.Face.caption, scale: scale) == 0)
            #expect(Ink.lift(of: "失败", face: Theme.Typeface.Face.caption, scale: scale) == 0)
        }
    }

    @Test func nothingToMeasureMeansNoLift() {
        #expect(Ink.lift(of: "", face: Theme.Typeface.Face.body, scale: 2) == 0)
        #expect(Ink.lift(of: " ", face: Theme.Typeface.Face.body, scale: 2) == 0)
    }

    // 框顶让不让一个设备像素，看字挪到整像素以后还低多少：13 号的菜单项在 2x 上挪 0.5 点就对上，1x 上不挪、框让。
    @Test func boxGivesUpItsTopPixelOnlyWhenTheTextStillSitsLow() {
        #expect(Ink.trimsBox(for: "仅未成功时", face: Theme.Typeface.Face.body, scale: 1))
        #expect(!Ink.trimsBox(for: "仅未成功时", face: Theme.Typeface.Face.body, scale: 2))
        #expect(!Ink.trimsBox(for: "", face: Theme.Typeface.Face.body, scale: 1))
    }

    // SwiftUI 的字框：上伸、下伸各自向上取整到整点再相加。
    @Test func textBoxIsWholePoints() {
        #expect(Ink.boxHeight(of: Theme.Typeface.Face.body) == 16)
        #expect(Ink.boxHeight(of: Theme.Typeface.Face.caption) == 14)
    }
}
