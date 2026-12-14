import SwiftUI
import AppKit

/// A small AppKit drag surface for the borderless subtitle panel.
///
/// `isMovableByWindowBackground` is unreliable once SwiftUI's hosting view is
/// the full content view, especially for a non-activating borderless panel.
/// This view moves the window directly from screen-space mouse deltas.
struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragHandleView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class DragHandleView: NSView {
    private var startMouseLocation: NSPoint?
    private var startWindowOrigin: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        window.makeKey()
        startMouseLocation = NSEvent.mouseLocation
        startWindowOrigin = window.frame.origin
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let startMouseLocation, let startWindowOrigin else { return }
        let current = NSEvent.mouseLocation
        let origin = NSPoint(
            x: startWindowOrigin.x + current.x - startMouseLocation.x,
            y: startWindowOrigin.y + current.y - startMouseLocation.y
        )
        window.setFrameOrigin(origin)
    }

    override func mouseUp(with event: NSEvent) {
        startMouseLocation = nil
        startWindowOrigin = nil
        NSCursor.pop()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

/// Hosting view that also allows the window to be dragged from empty
/// background areas, not only from the explicit handle.
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Plain container used as the panel's contentView. Keeping SwiftUI one level
/// removed from contentView prevents AppKit from resizing the panel to the
/// hosting view's intrinsic content size.
final class DraggableContainerView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}
