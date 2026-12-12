import AppKit

/// 止めた画面の上で範囲を選ばせる
@MainActor
final class RegionSelector {
    typealias Completion = (CapturedImage?) -> Void

    /// 前回の範囲。ディスプレイごとに、画面左上を原点としたポイントで持つ
    private static var lastRegion: (displayID: CGDirectDisplayID, rect: CGRect)?

    private var windows: [OverlayWindow] = []
    private var views: [RegionOverlayView] = []
    private var completion: Completion?
    private var finished = false

    func begin(snapshots: [DisplaySnapshot], prompt: String, completion: @escaping Completion) {
        self.completion = completion
        let mouse = NSEvent.mouseLocation
        var keyWindow: OverlayWindow?
        for snapshot in snapshots {
            let window = OverlayWindow(screen: snapshot.screen)
            let view = RegionOverlayView(snapshot: snapshot, selector: self)
            view.frame = NSRect(origin: .zero, size: snapshot.screen.frame.size)
            window.contentView = view
            window.orderFrontRegardless()
            windows.append(window)
            views.append(view)
            if snapshot.screen.frame.contains(mouse) { keyWindow = window }
        }
        NSApp.activate()
        let key = keyWindow ?? windows.first
        key?.makeKey()
        key?.makeFirstResponder(key?.contentView)
        NSCursor.crosshair.push()
        Announcer.post("\(prompt)。ドラッグで範囲を選びます。Enter で前回の範囲を選び、矢印キーで調整します。Escape で取り消します。")
    }

    fileprivate func selectionStarted(in view: RegionOverlayView) {
        for other in views where other !== view { other.clearSelection() }
    }

    fileprivate func initialRegion(for view: RegionOverlayView) -> CGRect {
        let bounds = view.bounds
        if let last = Self.lastRegion,
           last.displayID == CaptureService.displayID(of: view.snapshot.screen),
           bounds.contains(last.rect) {
            return last.rect
        }
        return bounds.insetBy(dx: bounds.width / 4, dy: bounds.height / 4).integral
    }

    fileprivate func confirm(view: RegionOverlayView, rect: CGRect) {
        guard !finished else { return }
        let snapshot = view.snapshot
        if let id = CaptureService.displayID(of: snapshot.screen) {
            Self.lastRegion = (id, rect)
        }
        let pixelRect = CGRect(
            x: rect.minX * snapshot.scale, y: rect.minY * snapshot.scale,
            width: rect.width * snapshot.scale, height: rect.height * snapshot.scale
        ).integral
        let cropped = snapshot.image.cropping(to: pixelRect)
        finish(cropped.map { CapturedImage(image: $0, scale: snapshot.scale) })
    }

    fileprivate func cancel() {
        guard !finished else { return }
        Announcer.post("取り消しました")
        finish(nil)
    }

    private func finish(_ result: CapturedImage?) {
        finished = true
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        views.removeAll()
        let completion = self.completion
        self.completion = nil
        completion?(result)
    }
}

/// 止めた画面を描き、選んだ範囲の外を暗くする。座標は左上が原点
final class RegionOverlayView: NSView {
    let snapshot: DisplaySnapshot
    private unowned let selector: RegionSelector
    private let backdrop: NSImage
    private var selection: CGRect?
    private var dragStart: CGPoint?
    private var keyboardMode = false

    private static let minimumSize: CGFloat = 4

    init(snapshot: DisplaySnapshot, selector: RegionSelector) {
        self.snapshot = snapshot
        self.selector = selector
        backdrop = ImageOutput.nsImage(snapshot.image, scale: snapshot.scale)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.layoutArea)
        setAccessibilityLabel("範囲の選択")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func clearSelection() {
        selection = nil
        keyboardMode = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        backdrop.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        let shade = NSBezierPath(rect: bounds)
        if let selection {
            shade.append(NSBezierPath(rect: selection))
            shade.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.4).setFill()
        shade.fill()

        guard let selection else { return }
        let outer = NSBezierPath(rect: selection.insetBy(dx: -1, dy: -1))
        outer.lineWidth = 1
        NSColor.black.setStroke()
        outer.stroke()
        let inner = NSBezierPath(rect: selection)
        inner.lineWidth = 1
        NSColor.white.setStroke()
        inner.stroke()

        let w = Int((selection.width * snapshot.scale).rounded())
        let h = Int((selection.height * snapshot.scale).rounded())
        OverlayLabel.draw("\(w) × \(h)", near: selection, in: bounds)
    }

    // MARK: マウス

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        selector.selectionStarted(in: self)
        keyboardMode = false
        dragStart = convert(event.locationInWindow, from: nil)
        selection = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        var p = convert(event.locationInWindow, from: nil)
        p.x = min(max(p.x, bounds.minX), bounds.maxX)
        p.y = min(max(p.y, bounds.minY), bounds.maxY)
        selection = CGRect(x: min(start.x, p.x), y: min(start.y, p.y),
                           width: abs(p.x - start.x), height: abs(p.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        guard let selection, selection.width >= Self.minimumSize, selection.height >= Self.minimumSize else {
            clearSelection()
            return
        }
        selector.confirm(view: self, rect: selection.integral)
    }

    // MARK: キーボード

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 53: // Escape
            selector.cancel()
        case 36, 76: // Return, Enter
            if let selection, keyboardMode {
                selector.confirm(view: self, rect: selection.integral)
            } else {
                selector.selectionStarted(in: self)
                selection = selector.initialRegion(for: self)
                keyboardMode = true
                needsDisplay = true
                announceSelection()
            }
        case 123, 124, 125, 126:
            adjust(keyCode: Int(event.keyCode), flags: event.modifierFlags)
        default:
            super.keyDown(with: event)
        }
    }

    private func adjust(keyCode: Int, flags: NSEvent.ModifierFlags) {
        guard var rect = selection else { return }
        keyboardMode = true
        let step: CGFloat = flags.contains(.option) ? 10 : 1
        var dx: CGFloat = 0, dy: CGFloat = 0
        switch keyCode {
        case 123: dx = -step
        case 124: dx = step
        case 125: dy = step
        default: dy = -step
        }
        if flags.contains(.shift) {
            rect.size.width = max(Self.minimumSize, rect.width + dx)
            rect.size.height = max(Self.minimumSize, rect.height + dy)
        } else {
            rect.origin.x += dx
            rect.origin.y += dy
        }
        rect.origin.x = min(max(rect.minX, bounds.minX), bounds.maxX - rect.width)
        rect.origin.y = min(max(rect.minY, bounds.minY), bounds.maxY - rect.height)
        rect.size.width = min(rect.width, bounds.width)
        rect.size.height = min(rect.height, bounds.height)
        selection = rect
        needsDisplay = true
        announceSelection()
    }

    private func announceSelection() {
        guard let s = selection else { return }
        let scale = snapshot.scale
        Announcer.post("左から \(Int(s.minX * scale))、上から \(Int(s.minY * scale))、幅 \(Int(s.width * scale))、高さ \(Int(s.height * scale))")
    }
}
