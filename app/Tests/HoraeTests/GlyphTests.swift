import AppKit
@testable import Horae
import Testing

struct MenuBarMarkTests {
    // 立柱中心离中线 3.5 格、线宽 2：2x 下边缘本来就在像素边上；1x 下要往外吸到 4，整个标志仍居中。
    @Test func stemsSnapOutwardToWholePixels() {
        #expect(HMark.stemHalfSpan(weight: 2, pixels: 2) == 3.5)
        #expect(HMark.stemHalfSpan(weight: 2, pixels: 1) == 4)
        let half = HMark.stemHalfSpan(weight: 2, pixels: 1.5)
        let left = (8 - half) * 1.5 - 1.5, right = (8 + half) * 1.5 + 1.5
        #expect(abs(left - left.rounded()) < 1e-9 && abs(right - right.rounded()) < 1e-9)
    }

    // 画进 1x 的 16 × 16 位图：立柱那两列是实的，两边各一列是空的，没有半透明的虚边。
    @MainActor @Test func oneXStemsAreCrisp() throws {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = NSSize(width: 16, height: 16)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        HMark.menuBarImage(.idle).draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
        NSGraphicsContext.restoreGraphicsState()
        let alpha = { (x: Int) in rep.colorAt(x: x, y: 5)?.alphaComponent ?? -1 }
        #expect([alpha(3), alpha(4), alpha(11), alpha(12)] == [1, 1, 1, 1])
        #expect([alpha(2), alpha(5), alpha(10), alpha(13)] == [0, 0, 0, 0])
    }
}

struct TypefaceTests {
    // 首选语言不是简体中文时，汉字也先回退到简体字形，不跟着首选语言换成日文或繁体字形：
    // 级联表里简体中文的回退排在日文、繁体之前。
    @Test func hanFallsBackToSimplifiedChineseFirst() throws {
        for font in [Theme.Typeface.nsFont(13), Theme.Typeface.nsFont(11, .semibold), Theme.Typeface.nsFont(11, monospaced: true)] {
            let cascade = try #require(font.fontDescriptor.object(forKey: .cascadeList) as? [NSFontDescriptor])
            let names = cascade.compactMap { $0.object(forKey: .name) as? String }
            let sc = try #require(names.firstIndex { $0.hasPrefix(".AppleSimplifiedChineseFont") })
            let others = names.indices.filter { names[$0].hasPrefix(".AppleJapaneseFont") || names[$0].hasPrefix(".AppleTraditionalChineseFont") }
            #expect(!others.isEmpty && others.allSatisfy { sc < $0 })
        }
    }
}
