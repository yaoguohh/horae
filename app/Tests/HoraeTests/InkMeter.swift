import AppKit
@testable import Horae
import SwiftUI

/// 离屏画一个视图，量里面笔画的上下边。量法照 ulegal 的 ink-shot：上下边看最外面那一行里最深的像素，深到这块笔画
/// 最深处的 60% 算整行，更淡的按深浅折成一部分，细笔画照样算边，抗锯齿留下的淡边只按深浅计入。单位是设备像素，
/// 向下为正。浅色外观、白底上画，与底色的差就是笔画。
@MainActor
struct InkShot {
    let scale: CGFloat
    let width: Int
    let height: Int
    private let luma: [Double]

    init(_ view: some View, scale: CGFloat) {
        var image: CGImage?
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light).background(Color.white))
            renderer.scale = scale
            image = renderer.cgImage
        }
        let cg = image!
        self.scale = scale
        width = cg.width
        height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        luma = (0..<(width * height)).map { i in
            (Double(bytes[4 * i]) + Double(bytes[4 * i + 1]) + Double(bytes[4 * i + 2])) / (3 * 255)
        }
    }

    /// 以点为单位的横向范围换成设备像素的列。
    func columns(_ points: ClosedRange<CGFloat>) -> Range<Int> {
        max(0, Int((points.lowerBound * scale).rounded(.down)))..<min(width, Int((points.upperBound * scale).rounded(.up)))
    }

    func value(_ x: Int, _ y: Int) -> Double { luma[y * width + x] }

    /// 这块里与底色不同的笔画的上下边；没有笔画时为 nil。底色默认取这块左上角那一点。
    func ink(columns: Range<Int>, rows: Range<Int>? = nil, background: Double? = nil) -> Band? {
        let rows = rows ?? 0..<height
        let base = background ?? value(columns.lowerBound, rows.lowerBound)
        let depth = rows.map { y in columns.map { abs(value($0, y) - base) }.max() ?? 0 }
        guard let peak = depth.max(), peak > 0.02 else { return nil }
        let cover = depth.map { min(1, $0 / (0.6 * peak)) }
        guard let first = cover.firstIndex(where: { $0 > 0.05 }), let last = cover.lastIndex(where: { $0 > 0.05 }) else { return nil }
        return Band(top: Double(rows.lowerBound + first) + 1 - cover[first], bottom: Double(rows.lowerBound + last) + cover[last])
    }

    /// 这几列里有笔画的连续几段（列号），中间空不到 gap 点的并成一段，用来把并排的图标、字分开。
    func segments(columns: Range<Int>, rows: Range<Int>? = nil, gap: CGFloat, background: Double? = nil) -> [Range<Int>] {
        let rows = rows ?? 0..<height
        let base = background ?? value(columns.lowerBound, rows.lowerBound)
        let inked = columns.map { x in rows.contains { abs(value(x, $0) - base) > 0.06 } }
        var found: [Range<Int>] = []
        var start: Int?
        var lastInk = -1
        for (i, x) in columns.enumerated() where inked[i] {
            if let s = start, Double(x - lastInk - 1) >= gap * scale {
                found.append(s..<(lastInk + 1))
                start = x
            } else if start == nil {
                start = x
            }
            lastInk = x
        }
        if let s = start { found.append(s..<(lastInk + 1)) }
        return found
    }
}

/// 笔画的上下边，设备像素。
struct Band {
    let top: Double
    let bottom: Double
    var middle: Double { (top + bottom) / 2 }
}
