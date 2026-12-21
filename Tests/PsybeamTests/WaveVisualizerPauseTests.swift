import Testing
import UIKit
@testable import Psybeam

@MainActor
@Suite("Wave visualizer")
struct WaveVisualizerPauseTests {
    private func shownVisualizer() -> (UIWindow, WaveVisualizerView) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1194, height: 834))
        let view = WaveVisualizerView()
        view.frame = window.bounds
        window.addSubview(view)
        return (window, view)
    }

    @Test("Coming back to the foreground under a covering sheet leaves the aurora paused")
    func foregroundUnderSheet() {
        let (window, view) = shownVisualizer()
        view.setPaused(true, for: .covered)
        view.setPaused(true, for: .background)
        view.setPaused(false, for: .background)
        #expect(view.isPaused)
        view.setPaused(false, for: .covered)
        #expect(!view.isPaused)
        _ = window
    }

    @Test("Closing a sheet while the app is in the background does not start drawing")
    func sheetClosedInBackground() {
        let (window, view) = shownVisualizer()
        view.setPaused(true, for: .background)
        view.setPaused(true, for: .covered)
        view.setPaused(false, for: .covered)
        #expect(view.isPaused)
        view.setPaused(false, for: .background)
        #expect(!view.isPaused)
        _ = window
    }

    @Test("The aurora draws only while it is in a window")
    func offscreen() {
        let view = WaveVisualizerView()
        #expect(view.pauseReasons == [.offscreen])
        let (window, shown) = shownVisualizer()
        #expect(!shown.isPaused)
        shown.removeFromSuperview()
        #expect(shown.pauseReasons == [.offscreen])
        _ = window
    }

    @Test("The aurora renders one pixel for every two points whatever the display's scale")
    func renderScale() {
        let (window, view) = shownVisualizer()
        view.contentScaleFactor = 3
        view.layoutIfNeeded()
        #expect(view.drawableSize == CGSize(width: 597, height: 417))
        _ = window
    }

    @Test("Only a turn asks for the full frame rate")
    func frameRates() {
        #expect(WaveVisualizerView.frameRate(for: .idle) == 30)
        #expect(WaveVisualizerView.frameRate(for: .error) == 30)
        #expect(WaveVisualizerView.frameRate(for: .listening) == 60)
        #expect(WaveVisualizerView.frameRate(for: .speaking) == 60)
        #expect(WaveVisualizerView.frameRate(for: .processing) == 60)
    }
}
