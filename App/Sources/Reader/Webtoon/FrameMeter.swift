import UIKit
import MangaCore

/// The frame-rate meter over the vertical reader (docs/PERFORMANCE.md):
/// refresh rate, frames per second and hitch time while the strip moves.
/// Turned on in Settings > Diagnostics (iPhone/iPad), or with the
/// `-frameMeter 1` launch argument (UI tests, Apple TV).
///
/// The scroll driver's display link moves the strip, so its callbacks are
/// the frames: the driver reports each one (`record`). A late callback means
/// the main thread was busy, which is what makes scrolling stutter.
@MainActor
final class FrameMeter {
    nonisolated static let defaultsKey = "diagnostics.frameMeter"
    /// Off in App Store installs (their receipt is "receipt"); Xcode,
    /// device-script and TestFlight ("sandboxReceipt") builds keep it.
    /// Simulators always keep it: their receipt path also ends in "receipt",
    /// which hid the meter from UI tests. The Mac names a receipt that isn't
    /// there too; only a copy from the store has the file, TestFlight's as well.
    nonisolated static let isAvailable: Bool = {
        #if targetEnvironment(simulator)
        return true
        #elseif targetEnvironment(macCatalyst)
        return !FileManager.default.fileExists(atPath: Bundle.main.appStoreReceiptURL?.path ?? "")
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent != "receipt"
        #endif
    }()
    static var isEnabled: Bool {
        isAvailable && (UserDefaults.standard.bool(forKey: defaultsKey) || ProcessInfo.processInfo.arguments.contains("-frameMeter"))
    }

    private(set) var stats = FrameStats()
    let view = FrameMeterView()
    private var lastShown: CFTimeInterval = 0

    init() {
        view.show(stats)
    }

    func record(interval: CFTimeInterval, duration: CFTimeInterval) {
        stats.add(interval: interval, duration: duration)
        let now = CACurrentMediaTime()
        // A few updates a second: the label itself mustn't cost frames.
        if now - lastShown > 0.25 {
            lastShown = now
            view.show(stats)
        }
    }

    /// How far the strip moved since the previous frame (jumps in speed).
    func recordMotion(step: Double) { stats.addMotion(step: step) }

    /// The reading position moved to another page while the strip moves:
    /// the next frames show what that change costs.
    func notePageChange() { stats.notePageChange() }

    /// Shows the final numbers when the strip comes to rest.
    func flush() { view.show(stats) }
}

/// Small plate in the top corner: "120 Hz · 118 fps · 0.4 ms/s hitches · 2 dropped".
final class FrameMeterView: UILabel {
    private var reportText = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        textColor = .white
        backgroundColor = UIColor.black.withAlphaComponent(0.7)
        layer.cornerRadius = 6
        layer.masksToBounds = true
        textAlignment = .center
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "reader.frameMeter"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ stats: FrameStats) {
        text = stats.frames == 0 ? "Frame meter · scroll to measure" : stats.summary
        let color: UIColor
        switch stats.rating {
        case .smooth: color = .white
        case .noticeable: color = .systemYellow
        case .choppy: color = .systemRed
        }
        textColor = color
        reportText = stats.report
        accessibilityLabel = text
        superview?.setNeedsLayout()
    }

    override var accessibilityValue: String? {
        get { reportText }
        set {}
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 16, height: size.height + 8)
    }
}
