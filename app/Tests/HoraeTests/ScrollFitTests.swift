import CoreGraphics
@testable import Horae
import Testing

struct ScrollFitTests {
    @Test func contentThatFitsKeepsItsHeight() {
        #expect(ScrollFit.height(content: 300, stops: [34, 64, 296], limit: 330, range: 22) == 300)
    }

    // 13 个来源：上边距 4，每行 30。上限 330 落在第 11 行的中间，停在它的底边 334。
    @Test func stopsAtTheRowEdgeNearestTheLimit() {
        let stops = (1...13).map { 4 + CGFloat($0) * 30 }
        #expect(ScrollFit.height(content: 398, stops: stops, limit: 330, range: 22) == 334)
        #expect(ScrollFit.height(content: 398, stops: stops, limit: 316, range: 22) == 304)
    }

    // 两行行之间夹着分组标题时，行底相隔 44 + 24：范围取一行两行行的高度，最近的那个总在范围里。
    @Test func aSectionLabelBetweenRowsStillFindsAnEdge() {
        #expect(ScrollFit.height(content: 700, stops: [349, 393, 461, 505], limit: 430, range: 44) == 461)
    }

    // 上下一样近时停在上限以内。
    @Test func aTieStaysUnderTheLimit() {
        #expect(ScrollFit.height(content: 600, stops: [452, 408], limit: 430, range: 22) == 408)
    }

    // 展开的输出这类高块跨过上限、附近没有行底时，照上限截。
    @Test func aTallBlockAcrossTheLimitCutsAtTheLimit() {
        #expect(ScrollFit.height(content: 700, stops: [250, 600], limit: 430, range: 22) == 430)
    }
}
