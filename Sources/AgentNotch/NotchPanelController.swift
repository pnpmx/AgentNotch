import AppKit
import Combine
import SwiftUI

/// Borderless panels never take keyboard input by default. This one does only
/// while a question is open; as a non-activating panel it still leaves the
/// frontmost app active.
final class NotchPanel: NSPanel {
    var acceptsKeyboard = false
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { acceptsKeyboard }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// The black shape itself. The interface inside keeps its final size while
/// this grows around it, so opening reveals the panel instead of reflowing it.
private final class NotchBackground: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        clipsToBounds = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override func draw(_ dirtyRect: NSRect) {
        let radius = min(18, bounds.height / 2.4)
        let path = NSBezierPath()
        path.move(to: .zero)
        path.line(to: NSPoint(x: bounds.maxX, y: 0))
        path.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY - radius))
        path.appendArc(withCenter: NSPoint(x: bounds.maxX - radius, y: bounds.maxY - radius), radius: radius, startAngle: 0, endAngle: 90)
        path.line(to: NSPoint(x: radius, y: bounds.maxY))
        path.appendArc(withCenter: NSPoint(x: radius, y: bounds.maxY - radius), radius: radius, startAngle: 90, endAngle: 180)
        path.close()
        NSColor.black.setFill()
        path.fill()
    }
}

@MainActor
final class NotchPanelController {
    static let wingWidth: CGFloat = 116
    static let expandedWidth: CGFloat = 460

    private let panel: NotchPanel
    private let model: AppModel
    private let geometry = NotchGeometry()
    private let background = NotchBackground()
    private let hosting: NSHostingView<NotchView>
    private var cancellables: Set<AnyCancellable> = []
    private var outsideClickMonitor: Any?
    private var wasExpanded = false
    /// Where the panel is going; its window may still be on the way.
    private(set) var frame = NSRect.zero
    var windowNumber: Int { panel.windowNumber }

    init(model: AppModel, show: Bool = true) {
        self.model = model
        hosting = NSHostingView(rootView: NotchView(model: model, geometry: geometry))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovable = false
        panel.contentView = background
        panel.onEscape = { [weak model] in model?.isExpanded = false }
        background.addSubview(hosting)
        // @Published sends before the change. Several changes in one turn of
        // the main loop need one layout, after all of them.
        model.objectWillChange
            .debounce(for: .zero, scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &cancellables)
        // Close the expanded notch when the user clicks anywhere else. A
        // global monitor only sees clicks in other apps, never our own panel.
        model.$isExpanded
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] expanded in self?.setOutsideClickMonitor(expanded) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &cancellables)
        layout()
        geometry.contentResized = { [weak self] in DispatchQueue.main.async { self?.layout() } }
        if show { panel.orderFrontRegardless() }
    }

    private func setOutsideClickMonitor(_ enabled: Bool) {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        // A hidden notch has nothing to close, and tests must not react to the
        // real mouse.
        guard enabled, panel.isVisible else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.isExpanded = false }
        }
    }

    func toggleVisibility() {
        if panel.isVisible { panel.orderOut(nil) }
        else { layout(); panel.orderFrontRegardless() }
    }

    private func layout() {
        guard let screen = Self.preferredScreen else { return }
        if panel.acceptsKeyboard != model.acceptsNotchKeyboard {
            panel.acceptsKeyboard = model.acceptsNotchKeyboard
            if !panel.acceptsKeyboard { panel.resignKey() }
        }
        let left = screen.auxiliaryTopLeftArea, right = screen.auxiliaryTopRightArea
        let gap = left.flatMap { l in right.map { max(0, $0.minX - l.maxX) } } ?? 0
        let center = left.flatMap { l in right.map { (l.maxX + $0.minX) / 2 } } ?? screen.frame.midX
        let compactWidth = gap + 2 * Self.wingWidth
        let width = min(screen.frame.width, model.isExpanded ? max(Self.expandedWidth, compactWidth) : compactWidth)
        let barHeight = max(32, screen.safeAreaInsets.top)
        if geometry.cameraGap != gap { geometry.cameraGap = gap }
        if geometry.barHeight != barHeight { geometry.barHeight = barHeight }
        if geometry.width != width { geometry.width = width }

        hosting.invalidateIntrinsicContentSize()
        hosting.layoutSubtreeIfNeeded()
        let height = ceil(hosting.fittingSize.height)
        let x = min(max(screen.frame.minX, center - width / 2), screen.frame.maxX - width)
        let target = NSRect(x: x, y: screen.frame.maxY - height, width: width, height: height)
        let toggled = wasExpanded != model.isExpanded
        wasExpanded = model.isExpanded
        guard target != frame else { return }
        frame = target

        let animates = panel.isVisible && model.effectsEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animates else {
            panel.setFrame(target, display: true)
            place(in: target.size)
            return
        }
        // Centred at its final size from the first frame.
        place(in: panel.frame.size)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = toggled ? 0.26 : 0.16
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(target, display: true)
        }
    }

    private func place(in container: NSSize) {
        hosting.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
        hosting.frame = NSRect(x: (container.width - frame.width) / 2, y: 0, width: frame.width, height: frame.height)
    }

    private static var preferredScreen: NSScreen? {
        NSScreen.screens.first(where: {
            guard let number = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0 && $0.safeAreaInsets.top > 0
        }) ?? NSScreen.main ?? NSScreen.screens.first
    }
}
