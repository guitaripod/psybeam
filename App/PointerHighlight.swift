import UIKit

/// The Liquid Glass platter the pointer draws over a custom tappable view.
///
/// UIKit already gives its own controls a pointer effect, so this is only for
/// the plates that are not controls: the hold-to-talk buttons and the gear.
/// The view retains it and adds the interaction once. The platter takes the
/// view's own silhouette, padded the way the pointer's hit region is, so the
/// glass reads as landing on the control rather than as a rectangle around it.
final class PointerHighlight: NSObject, UIPointerInteractionDelegate {
    private weak var view: UIView?
    private let cornerRadius: CGFloat
    private let padding: CGFloat

    init(cornerRadius: CGFloat, padding: CGFloat = 6) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        super.init()
    }

    /// Retains the delegate for the view and adds the interaction; call once, from the view's initialiser.
    func attach(to view: UIView) {
        self.view = view
        view.addInteraction(UIPointerInteraction(delegate: self))
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        guard let view, let container = view.superview else { return nil }
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: view.bounds, cornerRadius: cornerRadius)
        let plate = view.convert(view.bounds, to: container).insetBy(dx: -padding, dy: -padding)
        return UIPointerStyle(
            effect: .highlight(UITargetedPreview(view: view, parameters: parameters)),
            shape: .roundedRect(plate, radius: cornerRadius + padding))
    }
}
