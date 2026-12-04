import AppKit
import SwiftUI

/// 字看起来占的上下范围。同一行里的字与图标、框按这一带的中线对齐，不按字框（规则见设计文档第 11 节“同行居中”，
/// 照 ulegal 的 inkBand 移植）。中西文同在一条基线上，汉字铺满字身；小写字母只有 x 高，在基线上方约半个字号以内，
/// 这一带的中线比汉字低。
/// - ink：含中日韩文字的（汉字铺满字身，有这些字就按它们看），或没有字母数字的符号（箭头），看整个字形；
/// - ex：x 高以上笔画少的西文，看 x 高到基线（Homebrew、pipx、Claude Code）；
/// - cap：其余西文和数字，以及只有标点的，看大写高度到基线（API、2026、13:20）。升部的出头、圆字母的外突和
///   下伸部只是细笔画，不算。
/// x 高以上的笔画：大写和数字算一整个字，带升部的小写字母算半个；合计不到全部字母、数字的 0.375 算 ex。
enum InkBand: Equatable {
    case ink, ex, cap

    init(_ text: String) {
        if text.contains(where: Self.fullBody) {
            self = .ink
            return
        }
        // 标点（星号、短横、间隔号）的位置是字体按大写高度和基线摆的，和数字一样看。
        if !text.isEmpty, text.unicodeScalars.allSatisfy({ Self.punctuation($0) || $0.properties.isWhitespace }) {
            self = .cap
            return
        }
        var upper = 0.0
        var count = 0
        for scalar in text.unicodeScalars where Self.letterOrDigit(scalar) {
            count += 1
            if scalar.properties.generalCategory != .lowercaseLetter {
                upper += 1
            } else if "bdfhklt".unicodeScalars.contains(scalar) {
                upper += 0.5
            }
        }
        if count == 0 {
            self = .ink
        } else {
            self = upper < 0.375 * Double(count) ? .ex : .cap
        }
    }

    /// 量这一带时换上的参考字（同 ulegal 的 inkReference）：含中日韩文字的只留这些字（句子里西文的下伸部、括号不算），
    /// ex 换“x”，cap 换“H”，这两带只由字体和字号决定；纯符号不换，取它自己的整个字形。
    static func reference(for text: String) -> String {
        switch InkBand(text) {
        case .ex: "x"
        case .cap: "H"
        case .ink: text.contains(where: fullBody) ? String(text.filter(fullBody)) : text
        }
    }

    /// 汉字、日文假名、韩文：字形铺满字身。
    private static func fullBody(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            String(scalar).contains(#/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/#)
        }
    }

    private static func punctuation(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: true
        default: false
        }
    }

    private static func letterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }
}

/// 字框里笔画中线的位置，以及按它居中要往上挪多少。
enum Ink {
    /// SwiftUI 给一行字的框：上伸、下伸各自向上取整到整点再相加，基线在取整后的上伸处（13 号高 16、基线 13）。
    static func boxHeight(of face: NSFont) -> CGFloat {
        face.ascender.rounded(.up) + (-face.descender).rounded(.up)
    }

    /// 字框按框居中后，笔画中线比框的中线低多少点（向下为正）。笔画取参考字（InkBand.reference）的字形外框，
    /// 汉字由级联表落到苹方，和画出来的一样。没有笔画（空着、只有空白）时为 0。
    static func sag(of text: String, face: NSFont) -> CGFloat {
        guard text.contains(where: { !$0.isWhitespace }) else { return 0 }
        let reference = InkBand.reference(for: text)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: reference, attributes: [.font: face]))
        let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard !glyphs.isNull, glyphs.height > 0 else { return 0 }
        let boxMiddle = (face.ascender.rounded(.up) - (-face.descender).rounded(.up)) / 2
        return boxMiddle - glyphs.midY
    }

    /// 按笔画中线居中要往上挪的距离，取整到设备像素：挪小数会把字画在半个像素上，1x 屏上糊成两行淡边。
    static func lift(of text: String, face: NSFont, scale: CGFloat) -> CGFloat {
        (sag(of: text, face: face) * scale).rounded() / scale
    }

    /// 挪到整设备像素以后，笔画中线还比框的中线低多少个设备像素（−0.5 到 0.5）。
    static func residue(of text: String, face: NSFont, scale: CGFloat) -> CGFloat {
        let sag = sag(of: text, face: face) * scale
        return sag - sag.rounded()
    }

    /// 框住这段字的框要不要让出顶上一个设备像素（ControlShape）：让出以后框的中线下移半个像素，
    /// 字挪完还低出四分之一个像素以上时，让出更近。
    static func trimsBox(for text: String, face: NSFont, scale: CGFloat) -> Bool {
        residue(of: text, face: face, scale: scale) > 0.25
    }
}

/// 同一行里按笔画中线居中：字框照常按框居中，再把字往上挪整数个设备像素，笔画中线落到框的中线上。
/// 挪多少按这段字的内容算（来源名随用户数据变，不按中文写死）。只挪画出来的字，不改排版，行高不变。
private struct InkCentered: ViewModifier {
    let text: String
    let face: NSFont
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        content.offset(y: -Ink.lift(of: text, face: face, scale: scale))
    }
}

extension View {
    /// 这段字（text，用 face 排）在所在的行里按笔画中线居中。active 为 false 时不挪：这段字旁边没有同一行的东西。
    func inkCentered(_ text: String, face: NSFont, active: Bool = true) -> some View {
        modifier(InkCentered(text: active ? text : "", face: face))
    }
}
