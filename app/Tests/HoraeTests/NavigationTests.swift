@testable import Horae
import Testing

struct PageStackTests {
    @Test func startsOnTheMainPageWithNothingToGoBackTo() {
        var stack = PageStack()
        #expect(stack.current == .main)
        #expect(!stack.canGoBack)
        stack.pop()
        #expect(stack.pages == [.main])
    }

    @Test func backRetracesTheWayIn() {
        var stack = PageStack()
        stack.push(.settings)
        stack.push(.sources(focus: nil))
        stack.pop()
        #expect(stack.current == .settings)
        stack.pop()
        #expect(stack.current == .main)
        #expect(!stack.canGoBack)
    }

    // 从来源行的“修改周期”直接进管理来源：返回回主弹窗，不经过没来过的设置。
    @Test func sourcesOpenedFromARowGoBackToTheMainPage() {
        var stack = PageStack()
        stack.push(.sources(focus: "brew"))
        stack.pop()
        #expect(stack.current == .main)
    }

    // 点通知打开弹窗直接落在日志页，返回回主弹窗。
    @Test func aLandingSitsOnTheMainPage() {
        #expect(PageStack(landing: .log(focus: "x")).pages == [.main, .log(focus: "x")])
        #expect(PageStack(landing: nil).pages == [.main])
        #expect(PageStack(landing: .main).pages == [.main])
    }

    // 同一页不叠第二层：已在日志页时点通知换成新的定位，返回仍回主弹窗；回到走过的页面就退回到它。
    @Test func revisitingAPageGoesBackToIt() {
        var log = PageStack()
        log.push(.log(focus: "a"))
        log.push(.log(focus: "b"))
        #expect(log.pages == [.main, .log(focus: "b")])

        var home = PageStack()
        home.push(.settings)
        home.push(.sources(focus: nil))
        home.push(.main)
        #expect(home.pages == [.main])
    }

    // ⌘, 在哪一页都进设置：已在设置页时栈不变；从设置进的管理来源按 ⌘, 退回设置，不叠第二层。
    @Test func settingsShortcutNeverStacksSettingsTwice() {
        var onSettings = PageStack()
        onSettings.push(.settings)
        onSettings.push(.settings)
        #expect(onSettings.pages == [.main, .settings])

        var fromSources = PageStack()
        fromSources.push(.settings)
        fromSources.push(.sources(focus: nil))
        fromSources.push(.settings)
        #expect(fromSources.pages == [.main, .settings])

        var fromLog = PageStack()
        fromLog.push(.log(focus: nil))
        fromLog.push(.settings)
        fromLog.pop()
        #expect(fromLog.current == .log(focus: nil))
    }

    // 已经在别的页面上时点通知：日志页叠在当前页上面，返回回到点通知前的那一页。
    @Test func aLandingWhileOpenStacksOnTheCurrentPage() {
        var stack = PageStack()
        stack.push(.settings)
        stack.push(.log(focus: "x"))
        stack.pop()
        #expect(stack.current == .settings)
    }
}
