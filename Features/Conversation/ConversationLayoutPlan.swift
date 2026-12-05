import UIKit

/// Where the conversation screen puts its two zones, decided from the window
/// size, the safe area and the fold, never from the device. The caption zone
/// holds the status, translation and source lines; the control zone holds the
/// two talk buttons. Both are horizontal extents in the screen's coordinates,
/// so nothing sits under a vertical bar or on the fold.
nonisolated struct ConversationLayoutPlan: Equatable, Sendable {
    enum Arrangement: Equatable, Sendable {
        case stacked
        case sideBySide
    }

    static let phoneCaptionPointSize: CGFloat = 36
    static let wideCaptionPointSize: CGFloat = 46
    static let tabletCaptionPointSize: CGFloat = 56
    static let defaultButtonHeight: CGFloat = 116

    private static let captionInset: CGFloat = 28
    private static let controlInset: CGFloat = 20
    private static let foldGap: CGFloat = 12
    private static let defaultCaptionOffset: CGFloat = -40
    private static let wideCaptionOffset: CGFloat = -8
    private static let buttonSpacing: CGFloat = 14
    private static let bottomClearance: CGFloat = 24
    private static let badgeClearance: CGFloat = 34
    private static let coachClearance: CGFloat = 60
    private static let stackedButtonHeights: ClosedRange<CGFloat> = 116...260
    private static let sideButtonHeights: ClosedRange<CGFloat> = 88...160
    private static let widePointSizeThreshold: CGFloat = 520
    private static let tabletPointSizeThreshold: CGFloat = 740
    private static let sideBySideCaptionShare: CGFloat = 0.55
    private static let transcriptMinWidth: CGFloat = 800
    private static let transcriptShare: CGFloat = 0.19
    private static let transcriptWidths: ClosedRange<CGFloat> = 170...220
    private static let transcriptGap: CGFloat = 30
    private static let tabletWidth: CGFloat = 700
    private static let largeTabletWidth: CGFloat = 1000
    private static let tabletCaptionShare: CGFloat = 0.76
    private static let tabletCaptionWidths: ClosedRange<CGFloat> = 660...800
    private static let largeTabletButtonHeight: CGFloat = 200
    private static let tabletControlWidth: CGFloat = 720
    private static let tabletButtonHeight: CGFloat = 168

    let arrangement: Arrangement
    let captionColumn: ClosedRange<CGFloat>
    let controlColumn: ClosedRange<CGFloat>
    let languageBarCenterX: CGFloat
    let captionCenterOffset: CGFloat
    let buttonRowHeight: CGFloat
    let captionPointSize: CGFloat
    /// How much larger than on a phone the talk buttons set their icon and type: above one only on a tablet.
    let controlScale: CGFloat
    /// The width of the transcript rail on the leading edge, zero where the
    /// canvas is too narrow to give the conversation both a history and a stage.
    let transcriptWidth: CGFloat

    /// `fold` is the division region in the screen's coordinates, inactive or
    /// not, `foldIsActive` whether the device is bent far enough for it to be a
    /// real gap, and `topBarBottom` the lowest edge of the gear and language bar.
    init(size: CGSize, safeInsets: UIEdgeInsets, fold: CGRect?, foldIsActive: Bool = true, topBarBottom: CGFloat) {
        let leading = safeInsets.left
        let trailing = size.width - safeInsets.right
        let bottom = size.height - safeInsets.bottom
        let verticalFold = fold.flatMap { $0.height >= $0.width ? $0 : nil }

        if size.width > size.height {
            arrangement = .sideBySide
            transcriptWidth = size.width >= Self.transcriptMinWidth
                ? (size.width * Self.transcriptShare).clamped(to: Self.transcriptWidths)
                : 0
            let caption: ClosedRange<CGFloat>
            let control: ClosedRange<CGFloat>
            let captionStart = leading + transcriptWidth
                + (transcriptWidth > 0 ? Self.transcriptGap : Self.captionInset)
            if let verticalFold, verticalFold.midX > leading, verticalFold.midX < trailing {
                caption = Self.span(captionStart, verticalFold.minX - Self.foldGap)
                control = Self.span(verticalFold.maxX + Self.foldGap, trailing - Self.controlInset)
                languageBarCenterX = (control.lowerBound + control.upperBound) / 2
            } else {
                let split = captionStart + (trailing - captionStart) * Self.sideBySideCaptionShare
                caption = Self.span(captionStart, split - Self.foldGap)
                control = Self.span(split + Self.foldGap, trailing - Self.controlInset)
                languageBarCenterX = (leading + trailing) / 2
            }
            captionColumn = caption
            controlColumn = control
            captionCenterOffset = Self.wideCaptionOffset
            let room = bottom - Self.badgeClearance - Self.bottomClearance - topBarBottom
            let each = ((room - Self.buttonSpacing) / 2).clamped(to: Self.sideButtonHeights)
            buttonRowHeight = each * 2 + Self.buttonSpacing
            controlScale = size.width >= Self.largeTabletWidth && size.height >= Self.tabletWidth ? 1.25 : 1
        } else {
            arrangement = .stacked
            transcriptWidth = 0
            let captionLimit = (size.width * Self.tabletCaptionShare).clamped(to: Self.tabletCaptionWidths)
            captionColumn = Self.centered(Self.span(leading + Self.captionInset, trailing - Self.captionInset), within: captionLimit)
            controlColumn = Self.centered(Self.span(leading + Self.controlInset, trailing - Self.controlInset), within: Self.tabletControlWidth)
            let tablet = size.width >= Self.tabletWidth
            languageBarCenterX = (leading + trailing) / 2
            let tallFold = fold.flatMap { $0.width > $0.height ? $0 : nil }
            if let tallFold, foldIsActive {
                captionCenterOffset = (topBarBottom + tallFold.minY) / 2 - size.height / 2
            } else {
                captionCenterOffset = Self.defaultCaptionOffset
            }
            if let tallFold {
                let room = bottom - tallFold.maxY - Self.bottomClearance - Self.badgeClearance - Self.coachClearance
                buttonRowHeight = room.clamped(to: Self.stackedButtonHeights)
            } else {
                buttonRowHeight = tablet
                    ? (size.width >= Self.largeTabletWidth ? Self.largeTabletButtonHeight : Self.tabletButtonHeight)
                    : Self.defaultButtonHeight
            }
            controlScale = tablet ? (size.width >= Self.largeTabletWidth ? 1.45 : 1.25) : 1
        }
        let width = captionColumn.upperBound - captionColumn.lowerBound
        captionPointSize = Self.captionPointSize(for: width)
    }

    /// The caption grows with the column it is given, so a wide canvas keeps its
    /// hero and a column narrowed by the rail or the fold still sets whole words
    /// on a line.
    private static func captionPointSize(for width: CGFloat) -> CGFloat {
        switch width {
        case Self.tabletPointSizeThreshold...: tabletCaptionPointSize
        case Self.widePointSizeThreshold...: wideCaptionPointSize
        case 300...: phoneCaptionPointSize
        case 215...: 34
        default: 30
        }
    }

    /// A column no wider than `width`, kept on the middle of the one it was, so an upright tablet keeps its caption a
    /// readable measure and its buttons within both thumbs' reach instead of spreading edge to edge.
    private static func centered(_ column: ClosedRange<CGFloat>, within width: CGFloat) -> ClosedRange<CGFloat> {
        let excess = (column.upperBound - column.lowerBound) - width
        guard excess > 0 else { return column }
        return (column.lowerBound + excess / 2)...(column.upperBound - excess / 2)
    }

    /// A column, never negative in width, however narrow the window.
    private static func span(_ lower: CGFloat, _ upper: CGFloat) -> ClosedRange<CGFloat> {
        lower...max(lower, upper)
    }
}

extension Comparable {
    nonisolated fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
