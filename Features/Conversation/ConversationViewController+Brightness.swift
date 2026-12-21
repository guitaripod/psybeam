import UIKit

extension ConversationViewController {
    /// Raises the screen to full brightness for the person reading it across a table, over a moment rather than at once,
    /// which in a dark street is a flash in the face.
    func applyMaxBrightness() {
        guard AppSettings.keepScreenBright else {
            restoreBrightness()
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        guard let screen = view.window?.windowScene?.screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        rampBrightness(of: screen, to: 1)
    }

    /// Gives the screen its own brightness back at once: this runs as the app leaves, when no ramp would finish.
    func restoreBrightness() {
        brightnessRamp?.cancel()
        brightnessRamp = nil
        if let savedBrightness {
            view.window?.windowScene?.screen.brightness = savedBrightness
            self.savedBrightness = nil
        }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func rampBrightness(of screen: UIScreen, to target: CGFloat) {
        brightnessRamp?.cancel()
        let start = screen.brightness
        guard target - start > 0.01 else { return }
        let steps = 30
        brightnessRamp = Task {
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled else { return }
                let progress = CGFloat(step) / CGFloat(steps)
                screen.brightness = start + (target - start) * progress * progress * (3 - 2 * progress)
            }
        }
    }
}
