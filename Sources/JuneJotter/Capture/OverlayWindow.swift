import AppKit

/// 画面全体を覆う枠のないウィンドウ。範囲選びとウィンドウ選びで使う
final class OverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 幕の上に出す、幅と高さなどの短い文字
@MainActor
enum OverlayLabel {
    @MainActor static let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
        .foregroundColor: NSColor.white,
    ]

    /// 黒の地に白の文字で描く。コントラストは 4.5:1 を超える
    static func draw(_ text: String, near rect: NSRect, in bounds: NSRect) {
        let str = NSAttributedString(string: text, attributes: attributes)
        let size = str.size()
        let pad: CGFloat = 6
        var box = NSRect(x: rect.maxX - size.width - pad * 2, y: rect.maxY + 6,
                         width: size.width + pad * 2, height: size.height + pad)
        if box.maxY > bounds.maxY { box.origin.y = rect.minY - box.height - 6 }
        if box.minY < bounds.minY { box.origin.y = rect.maxY - box.height - 6 }
        box.origin.x = min(max(box.minX, bounds.minX + 4), bounds.maxX - box.width - 4)
        NSColor.black.withAlphaComponent(0.85).setFill()
        box.fill()
        str.draw(at: NSPoint(x: box.minX + pad, y: box.minY + pad / 2))
    }
}
