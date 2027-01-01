import AppKit
import QuartzCore
import VoiceTypeCore

// The pill at the bottom of the screen, ported from appkit_overlay.py: a borderless panel
// that never takes focus or clicks, on every Space and over full-screen apps. What it says
// and when is PillController's job in VoiceTypeCore; this only draws.

private enum PillLayout {
    static let width: CGFloat = 324
    static let topRow: CGFloat = 44
    static let paddingX: CGFloat = 16
    static let barsWidth: CGFloat = 46
    static let barWidth: CGFloat = 4
    static let barGap: CGFloat = 3
    static let bottomMargin: CGFloat = 20
    static let height = topRow
}

extension PillColor {
    var nsColor: NSColor {
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .green: return .systemGreen
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// The REC bars, or the tick in their place once a paste lands.
private final class BarsView: NSView {
    var heights = [Double](repeating: PillController.barMinHeight, count: PillController.barCount) { didSet { needsDisplay = true } }
    var color = PillColor.red.nsColor { didSet { needsDisplay = true } }
    var checkProgress: Double? { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        color.set()
        if let checkProgress {
            let p = PillController.checkmarkPoints(checkProgress)
            let path = NSBezierPath()
            path.lineWidth = 3
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.move(to: NSPoint(x: p[0], y: p[1]))
            path.line(to: NSPoint(x: p[2], y: p[3]))
            path.line(to: NSPoint(x: p[4], y: p[5]))
            path.stroke()
            return
        }
        for (i, height) in heights.enumerated() {
            let x = CGFloat(i) * (PillLayout.barWidth + PillLayout.barGap)
            let rect = NSRect(x: x, y: (bounds.height - CGFloat(height)) / 2, width: PillLayout.barWidth, height: CGFloat(height))
            NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

final class PillPanel: PillSurface {
    private let panel: NSPanel
    private var lastState: PillState?
    private let dot = NSTextField(labelWithString: "\u{25CF}")
    private let label = NSTextField(labelWithString: " REC")
    private let bars = BarsView()
    private let preview = NSTextField(wrappingLabelWithString: "")

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: PillLayout.width, height: PillLayout.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let glass = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: PillLayout.width, height: PillLayout.height))
        glass.style = .regular
        glass.cornerRadius = PillLayout.topRow / 2
        let content = FlippedView(frame: glass.bounds)
        content.autoresizingMask = [.width, .height]
        glass.contentView = content
        panel.contentView = glass
        dot.font = .systemFont(ofSize: 11)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        preview.font = .systemFont(ofSize: 13)
        preview.textColor = .labelColor
        preview.maximumNumberOfLines = 4
        preview.lineBreakMode = .byWordWrapping
        for view in [dot, label, bars, preview] as [NSView] { content.addSubview(view) }
    }

    func present(_ appearance: PillAppearance, repositionOnly: Bool) {
        let color = appearance.color.nsColor
        dot.textColor = color
        bars.color = color
        bars.isHidden = appearance.wideLabel && appearance.state != .done
        if appearance.wideLabel { bars.heights = Array(repeating: PillController.barMinHeight, count: PillController.barCount) }
        let title = appearance.label == " REC" ? "Recording" : PythonText.strip(appearance.label)
        let countdown = appearance.state == .rec && appearance.label != " REC"
        let startsCountdown = countdown && !label.stringValue.hasPrefix("Recording · ")
        label.stringValue = countdown ? "Recording · " + title : title
        preview.stringValue = appearance.preview
        let width = PillLayout.width, inset = PillLayout.paddingX
        let available = width - 2 * inset
        let extra = preview.stringValue.isEmpty ? 0 : ceil(preview.cell?.cellSize(forBounds:
            NSRect(x: 0, y: 0, width: available, height: 72)).height ?? 36) + 10
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrame(NSRect(x: frame.midX - width / 2, y: frame.minY + PillLayout.bottomMargin,
                                  width: width, height: PillLayout.topRow + extra), display: true)
        }
        dot.frame = NSRect(x: inset, y: 14, width: 14, height: 16)
        label.frame = NSRect(x: inset + 18, y: 12, width: available - 72, height: 21)
        bars.frame = NSRect(x: width - inset - PillLayout.barsWidth, y: 10, width: PillLayout.barsWidth, height: 24)
        preview.frame = NSRect(x: inset, y: 39, width: available, height: max(0, extra - 8))
        preview.isHidden = extra == 0
        if !repositionOnly { panel.orderFrontRegardless() }
        // Announce transitions once, never the changing transcript or the user's words.
        if lastState != appearance.state || startsCountdown {
            let notice = startsCountdown ? "Recording stops in " + title : (bars.isHidden ? title + ". " + appearance.preview : title)
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: notice, .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ])
        }
        lastState = appearance.state
    }

    func hide() { lastState = nil; panel.orderOut(nil) }
    func setAlpha(_ alpha: Double) { panel.alphaValue = alpha }

    func setBarHeights(_ heights: [Double], color: PillColor) {
        bars.color = color.nsColor
        bars.heights = heights
    }

    func setCheckProgress(_ progress: Double?) { bars.checkProgress = progress }
}

/// The pill for the controller, which calls from its own queue: everything hops to the
/// main thread. Also runs the 30 fps animation while the pill shows.
final class MainThreadPill: PillPresenting, @unchecked Sendable {
    private var controller: PillController!
    private var timer: Timer?
    private let level: () -> Double

    init(level: @escaping () -> Double) {
        self.level = level
        DispatchQueue.main.async { [self] in
            controller = PillController(surface: PillPanel(), scheduler: QueueExecutor(.main), now: { CACurrentMediaTime() },
                                        reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
        }
    }

    private func onMain(_ work: @escaping (PillController) -> Void) {
        DispatchQueue.main.async { [self] in
            work(controller)
            animate()
        }
    }

    private func animate() {
        if controller.isVisible, timer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.controller.animationFrame(level: self.level(), time: CACurrentMediaTime())
                if !self.controller.isVisible {
                    self.timer?.invalidate()
                    self.timer = nil
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func showRecording(_ preview: String) { onMain { $0.showRecording(preview) } }
    func showSecondsLeft(_ seconds: Int) { onMain { $0.showSecondsLeft(seconds) } }
    func showError(_ text: String) { onMain { $0.showError(text) } }
    func showProcessing(_ preview: String) { onMain { $0.showProcessing(preview) } }
    func showDone(words: Int) { onMain { $0.showDone(words: words) } }
    func showDone(words: Int, shots: Int) { onMain { $0.showDone(words: words, shots: shots) } }
    func showScreenRecordingHint() { onMain { $0.showScreenRecordingHint() } }
    func showPasteFailed(_ miss: FocusMiss?) { onMain { $0.showPasteFailed(miss) } }
    func showClipboardNotKept() { onMain { $0.showClipboardNotKept() } }
    func showRecovered(count: Int, seconds: Double) { onMain { $0.showRecovered(count: count, seconds: seconds) } }
    func hide() { onMain { $0.hide() } }
}
