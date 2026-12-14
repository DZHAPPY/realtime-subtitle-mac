import AppKit
import SwiftUI

@MainActor
final class OverlayWindowController {
    private weak var state: AppState?
    private var panel: NSPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var contentSizeWorkItem: DispatchWorkItem?
    private let frameName = "RealtimeSubtitleMac.Overlay"

    init(state: AppState) {
        self.state = state
    }

    func show(settings: AppSettings) {
        guard let state else { return }
        if panel == nil {
            let hosting = DraggableHostingView(
                rootView: AnyView(OverlayView().environmentObject(state))
            )
            // Do not let SwiftUI's intrinsic content size drive the window
            // frame. The controller owns the frame; otherwise every font /
            // width change makes AppKit resize the panel to the content's
            // fitting height, which fights our anchored resize and looks like
            // the subtitle box is twitching.
            hosting.sizingOptions = []
            hosting.translatesAutoresizingMaskIntoConstraints = true

            let container = DraggableContainerView(
                frame: NSRect(
                    x: 0,
                    y: 0,
                    width: settings.overlayWidth + 36,
                    height: panelHeight(settings)
                )
            )
            container.autoresizesSubviews = true
            hosting.frame = container.bounds
            hosting.autoresizingMask = [.width, .height]
            container.addSubview(hosting)
            hosting.sizingOptions = []

            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: settings.overlayWidth + 36, height: panelHeight(settings)),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.isMovable = true
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = true
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.animationBehavior = .none
            panel.contentView = container
            self.hostingView = hosting
            panel.ignoresMouseEvents = settings.clickThrough
            panel.setFrameAutosaveName(frameName)

            if !panel.setFrameUsingName(frameName) {
                positionAtBottom(panel)
            }
            clampToScreen(panel)

            self.panel = panel
        }

        panel?.ignoresMouseEvents = settings.clickThrough
        resize(settings)
        panel?.orderFrontRegardless()
        contentDidChange()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func apply(settings: AppSettings) {
        guard let panel else { return }
        panel.ignoresMouseEvents = settings.clickThrough

        // Opacity / click-through / show-original changes don't alter the
        // window size. Re-setting the frame for those is what made the panel
        // twitch while dragging a slider.
        let target = targetSize(settings)
        let current = panel.frame.size
        if abs(current.width - target.width) > 0.5
            || abs(current.height - target.height) > 0.5 {
            resize(settings)
        }
        contentDidChange()
    }

    /// Called after rows/translation text change. Measures the SwiftUI content
    /// and grows/shrinks the panel so the rounded background is never clipped
    /// by a too-small window (which makes the bottom corners look square).
    func contentDidChange() {
        guard panel != nil else { return }
        contentSizeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.fitPanelToContent()
        }
        contentSizeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    private func fitPanelToContent() {
        guard let panel, let hostingView else { return }
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.layoutSubtreeIfNeeded()
        let intrinsic = hostingView.intrinsicContentSize
        hostingView.sizingOptions = []
        if let container = panel.contentView {
            hostingView.frame = container.bounds
        }
        guard intrinsic.height > 1 else { return }

        let screenHeight = (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        let targetHeight = min(screenHeight - 20, max(80, ceil(intrinsic.height) + 2))
        guard abs(panel.frame.height - targetHeight) > 0.5 else { return }

        var frame = panel.frame
        frame.size.height = targetHeight
        frame.origin.y = panel.frame.minY
        frame = clampedToScreen(frame, for: panel)
        panel.setFrame(frame, display: true, animate: false)
    }

    func resetPosition() {
        guard let panel else { return }
        positionAtBottom(panel)
    }

    private func resize(_ settings: AppSettings) {
        guard let panel else { return }
        let size = targetSize(settings)
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5
            || abs(old.height - size.height) > 0.5 else {
            return
        }

        // Keep the bottom edge and the horizontal center fixed. Growing from
        // the bottom-left makes the panel look like it is sliding away while
        // the user drags the width/font slider.
        var frame = NSRect(
            x: old.midX - size.width / 2,
            y: old.minY,
            width: size.width,
            height: size.height
        )
        frame = clampedToScreen(frame, for: panel)

        // No implicit animation: a slider emits many values per second, and
        // each animated setFrame interrupts the previous one, producing the
        // visible "twitch" the user reported.
        panel.setFrame(frame, display: true, animate: false)
    }

    private func targetSize(_ settings: AppSettings) -> NSSize {
        NSSize(width: settings.overlayWidth + 36, height: panelHeight(settings))
    }

    private func panelHeight(_ settings: AppSettings) -> CGFloat {
        let rowHeight = settings.fontSize * 1.9 + 10
        let rows = CGFloat(max(1, settings.maxRows))
        return min(600, max(180, rows * rowHeight + 96))
    }

    private func clampedToScreen(_ frame: NSRect, for panel: NSPanel) -> NSRect {
        guard let screen = panel.screen ?? NSScreen.main else { return frame }
        let visible = screen.visibleFrame
        var result = frame
        if result.maxX > visible.maxX {
            result.origin.x = visible.maxX - result.width
        }
        if result.minX < visible.minX {
            result.origin.x = visible.minX
        }
        if result.maxY > visible.maxY {
            result.origin.y = visible.maxY - result.height
        }
        if result.minY < visible.minY {
            result.origin.y = visible.minY
        }
        return result
    }

    private func positionAtBottom(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(
            NSPoint(
                x: visible.midX - size.width / 2,
                y: visible.minY + 70
            )
        )
    }

    private func clampToScreen(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        var origin = panel.frame.origin
        origin.x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - panel.frame.width))
        origin.y = min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - panel.frame.height))
        panel.setFrameOrigin(origin)
    }
}
