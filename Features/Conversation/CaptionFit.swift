import UIKit

/// The largest type a caption can be set in without leaving the room it has. A short line keeps the plan's hero size;
/// a long one steps down, instead of running under the language bar and the talk buttons.
nonisolated enum CaptionFit {
    static let scales: [CGFloat] = [1, 0.86, 0.74, 0.64, 0.55, 0.47]

    /// Below this step a word too long for one line is broken rather than shrunk further.
    private static let smallestScaleForOneWord: CGFloat = 0.64

    static func pointSize(for text: String, base: CGFloat, room: CGSize) -> CGFloat {
        let longest = longestWord(in: text)
        for scale in scales {
            let size = (base * scale).rounded()
            let font = UIFont.systemFont(ofSize: size, weight: .bold)
            let wordFits = scale <= smallestScaleForOneWord || width(of: longest, in: font) <= room.width
            if wordFits, height(of: text, in: font, width: room.width) <= room.height { return size }
        }
        return (base * (scales.last ?? 1)).rounded()
    }

    static func height(of text: String, in font: UIFont, width: CGFloat) -> CGFloat {
        ceil((text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil).height)
    }

    private static func width(of word: String, in font: UIFont) -> CGFloat {
        (word as NSString).size(withAttributes: [.font: font]).width
    }

    /// Chinese, Japanese and Thai break between characters, so none of their runs counts as a word.
    private static func longestWord(in text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).filter { word in
            !word.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) || $0.value >= 0x2E80 }
        }
        return words.max { $0.count < $1.count }.map(String.init) ?? ""
    }
}
