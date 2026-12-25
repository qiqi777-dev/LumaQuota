import AppKit
import SwiftUI

final class FloatingQuotaPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    var onDragBegan: (() -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?
    var onEscapePressed: (() -> Void)?

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var isDraggingWindow = false
    private let dragThreshold: CGFloat = 3.5

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false // Shadow rendered cleanly on GPU layer inside generous transparent canvas
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
    }

    /// Critical fix (BUG-00): Fixed 600pt transparent canvas has invisible overhang above/below the visible orb.
    /// Bypass AppKit's default menu-bar frame clamping so the orb can glide freely across the entire screen
    /// (top half, bottom half, and secondary displays); FloatingQuotaController strictly clamps the true visible orb rect!
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func resignKey() {
        super.resignKey()
        cancelActiveDragIfNeeded()
    }

    func cancelActiveDragIfNeeded() {
        guard isDraggingWindow else {
            dragStartMouse = nil
            dragStartOrigin = nil
            return
        }
        NSCursor.pop()
        isDraggingWindow = false
        dragStartMouse = nil
        dragStartOrigin = nil
        onDragEnded?(frame.origin)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            if event.keyCode == 53 { // Escape
                onEscapePressed?()
                return
            }
            super.sendEvent(event)

        case .rightMouseDown:
            cancelActiveDragIfNeeded()
            super.sendEvent(event)

        case .leftMouseDown:
            if let hit = contentView?.hitTest(event.locationInWindow),
               (hit is NSTextView || hit is NSTextField || hit is NSScroller) {
                dragStartMouse = nil
                isDraggingWindow = false
                super.sendEvent(event)
                return
            }
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = frame.origin
            isDraggingWindow = false
            super.sendEvent(event)

        case .leftMouseDragged:
            guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin else {
                super.sendEvent(event)
                return
            }
            let current = NSEvent.mouseLocation
            let dx = current.x - startMouse.x
            let dy = current.y - startMouse.y

            if !isDraggingWindow {
                if hypot(dx, dy) >= dragThreshold {
                    isDraggingWindow = true
                    NSCursor.closedHand.push()
                    // Synchronous main-thread callback (zero 1-tick async lag!)
                    onDragBegan?()
                } else {
                    super.sendEvent(event)
                    return
                }
            }

            let newOrigin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
            setFrameOrigin(newOrigin)

        case .leftMouseUp:
            if isDraggingWindow {
                NSCursor.pop()
                isDraggingWindow = false
                dragStartMouse = nil
                dragStartOrigin = nil
                onDragEnded?(frame.origin)
                return // Swallow mouseUp so releasing a drag never triggers a button tap
            }
            dragStartMouse = nil
            dragStartOrigin = nil
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }
}
