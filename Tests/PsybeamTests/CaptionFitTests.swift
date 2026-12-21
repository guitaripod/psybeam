import Testing
import UIKit
@testable import Psybeam

@Suite("Caption fit")
struct CaptionFitTests {
    private let room = CGSize(width: 319, height: 260)

    @Test("A short line keeps the hero size")
    func shortLine() {
        #expect(CaptionFit.pointSize(for: "Where is the station?", base: 36, room: room) == 36)
    }

    @Test("A long line steps down until it fits its room", arguments: [36.0, 46.0, 56.0])
    func longLine(base: CGFloat) {
        let room = CGSize(width: room.width * base / 36, height: room.height * base / 36)
        let text = String(repeating: "The last train leaves in ten minutes. ", count: 6)
        let size = CaptionFit.pointSize(for: text, base: base, room: room)
        #expect(size < base)
        #expect(CaptionFit.height(of: text, in: .systemFont(ofSize: size, weight: .bold), width: room.width) <= room.height)
    }

    @Test("A long word shrinks instead of breaking")
    func longWord() {
        #expect(CaptionFit.pointSize(for: "Fußgängerunterführung", base: 36, room: room) < 36)
    }

    @Test("A script without spaces is not taken for one long word")
    func unspacedScript() {
        #expect(CaptionFit.pointSize(for: "すみません、駅はどこですか。教えてください。", base: 36, room: room) == 36)
    }

    @Test("Growing text never grows the type back")
    func neverGrows() {
        let words = String(repeating: "and then we walked along the river ", count: 9).split(separator: " ")
        var last = CGFloat.greatestFiniteMagnitude
        for count in 1...words.count {
            let size = CaptionFit.pointSize(for: words.prefix(count).joined(separator: " "), base: 36, room: room)
            #expect(size <= last)
            last = size
        }
    }
}
