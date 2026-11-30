import UIKit

/// Whether the system draws this screen's bars down a side edge rather than
/// across its top and bottom, which the Duo does on its outer display and on
/// its inner display held sideways.
///
/// Read from the traits every time, never from the device: one window gains and
/// loses the bar by folding, turning or sharing the screen. In that bar the
/// view controller's toolbar items dock at the foot, under the thumb, and the
/// same items would cost a row if the toolbar were shown while the bars are
/// horizontal.
enum VerticalBar {
    static func isPresent(in traits: UITraitCollection?) -> Bool {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *), let traits else { return false }
        return traits.verticalBarEdge == .leading || traits.verticalBarEdge == .trailing
        #else
        return false
        #endif
    }

    @MainActor
    static func observe<Controller: UIViewController>(
        _ controller: Controller, _ changed: @escaping @MainActor (Controller) -> Void
    ) {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *) else { return }
        controller.registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
            (observed: Controller, _: UITraitCollection) in
            MainActor.assumeIsolated { changed(observed) }
        }
        #endif
    }
}
