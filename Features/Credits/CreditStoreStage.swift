import MidgarCommerceUI
import MidgarStage
import UIKit

/// How Psybeam's credit store looks on the stage every Midgar app shares (`MidgarHero`): the two languages the
/// person interprets between, each under its own name with the app's arrows between them, over sound waves in the
/// brand's blues. The store pulses it when a pack is reached for and lets it celebrate when the minutes arrive.
enum CreditStoreStage {
    static let stage = MidgarPaywallStage(look: look, cards: { pair() })

    static let look = MidgarHeroLook(
        atmosphere: .waves,
        palette: [0x4D9EFF, 0x7C6CFF, 0x5AD1FF, 0x2E5BFF].map { MidgarHeroColor(hex: $0) },
        paletteOnLight: [0x2B7DE9, 0x5B4BE0, 0x1C9FD8, 0x2248C9].map { MidgarHeroColor(hex: $0) },
        motes: .dust,
        moteCount: 24,
        arrangement: .spotlight,
        cardHeight: 0.4
    )

    private static let pointSize: CGFloat = 96
    private static let margin: CGFloat = 12

    /// The pair as one cut-out card, in the colour text has on the store's ground in the appearance the app wears.
    private static func pair() -> [MidgarHeroCard] {
        let traveler = LanguageNames.endonym(AppSettings.travelerLanguage)
        let local = LanguageNames.endonym(AppSettings.localLanguage)
        let traits = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.traitCollection ?? .current
        let line = line(traveler: traveler, local: local, traits: traits)
        let text = line.size()
        let size = CGSize(width: ceil(text.width) + 2 * margin, height: ceil(text.height) + 2 * margin)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            line.draw(at: CGPoint(x: margin, y: margin))
        }
        let id = "pair.\(traveler).\(local).\(traits.userInterfaceStyle.rawValue)"
        return drawn.cgImage.map { [MidgarHeroCard(id: id, image: $0, corner: 0, isCutout: true)] } ?? []
    }

    private static func line(traveler: String, local: String, traits: UITraitCollection) -> NSAttributedString {
        let base = UIFont.systemFont(ofSize: pointSize, weight: .bold)
        let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: pointSize) } ?? base
        let words: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label.resolvedColor(with: traits)]
        let line = NSMutableAttributedString(string: traveler + "  ", attributes: words)
        let arrows = UIImage(
            systemName: "arrow.left.arrow.right",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize * 0.6, weight: .bold)
        )?.withTintColor(UIColor.label.resolvedColor(with: traits), renderingMode: .alwaysOriginal)
        if let arrows {
            line.append(NSAttributedString(attachment: NSTextAttachment(image: arrows)))
        }
        line.append(NSAttributedString(string: "  " + local, attributes: words))
        return line
    }
}
