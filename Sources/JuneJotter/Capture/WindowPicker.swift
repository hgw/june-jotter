import AppKit

/// ポインタの下のウィンドウを枠で示し、クリックか Enter で選ばせる
@MainActor
final class WindowPicker {
    typealias Completion = (PickableWindow?) -> Void

    private var windows: [OverlayWindow] = []
    private var views: [WindowPickerView] = []
    private var candidates: [PickableWindow] = []
    private var current: Int?
    private var completion: Completion?
    private var finished = false

    func begin(candidates: [PickableWindow], completion: @escaping Completion) {
        self.candidates = candidates
        self.completion = completion
        let mouse = NSEvent.mouseLocation
        var keyWindow: OverlayWindow?
        for screen in NSScreen.screens {
            let window = OverlayWindow(screen: screen)
            let view = WindowPickerView(picker: self)
            view.frame = NSRect(origin: .zero, size: screen.frame.size)
            window.contentView = view
            window.orderFrontRegardless()
            windows.append(window)
            views.append(view)
            if screen.frame.contains(mouse) { keyWindow = window }
        }
        NSApp.activate()
        let key = keyWindow ?? windows.first
        key?.makeKey()
        key?.makeFirstResponder(key?.contentView)
        NSCursor.pointingHand.push()
        hover(at: mouse, announce: false)
        Announcer.post("ウィンドウを撮ります。クリックで選びます。Tab で次のウィンドウに移り、Enter で撮ります。Escape で取り消します。")
    }

    /// 画面上の点にある、いちばん手前のウィンドウを選ぶ
    fileprivate func hover(at cocoaPoint: CGPoint, announce: Bool) {
        let p = GlobalGeometry.topLeftPoint(fromCocoa: cocoaPoint)
        let index = candidates.firstIndex { $0.frame.contains(p) }
        guard index != current else { return }
        setCurrent(index, announce: announce)
    }

    fileprivate func cycle(backward: Bool) {
        guard !candidates.isEmpty else { return }
        let n = candidates.count
        let next = current.map { (backward ? $0 - 1 + n : $0 + 1) % n } ?? 0
        setCurrent(next, announce: true)
    }

    private func setCurrent(_ index: Int?, announce: Bool) {
        current = index
        let rect = index.map { GlobalGeometry.cocoaRect(fromTopLeft: candidates[$0].frame) }
        for (window, view) in zip(windows, views) {
            view.highlight = rect.map { window.convertFromScreen($0) }
            view.label = index.map { candidates[$0].label }
        }
        if announce, let index { Announcer.post(candidates[index].label) }
    }

    fileprivate func confirm() {
        guard let current, !finished else { return }
        finish(candidates[current])
    }

    fileprivate func cancel() {
        guard !finished else { return }
        Announcer.post("取り消しました")
        finish(nil)
    }

    private func finish(_ result: PickableWindow?) {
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

final class WindowPickerView: NSView {
    private unowned let picker: WindowPicker
    private var trackingArea: NSTrackingArea?

    var highlight: CGRect? { didSet { needsDisplay = true } }
    var label: String?

    init(picker: WindowPicker) {
        self.picker = picker
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.layoutArea)
        setAccessibilityLabel("ウィンドウの選択")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func draw(_ dirtyRect: NSRect) {
        // 透明だとクリックが下のウィンドウに抜けるため、ごく薄く塗る
        NSColor.black.withAlphaComponent(0.01).setFill()
        bounds.fill()
        guard let highlight else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.2).setFill()
        highlight.fill()
        let border = NSBezierPath(rect: highlight.insetBy(dx: 1.5, dy: 1.5))
        border.lineWidth = 3
        NSColor.controlAccentColor.setStroke()
        border.stroke()
    }

    override func mouseMoved(with event: NSEvent) {
        picker.hover(at: NSEvent.mouseLocation, announce: false)
    }

    override func mouseDown(with event: NSEvent) {
        picker.hover(at: NSEvent.mouseLocation, announce: false)
        picker.confirm()
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 53: picker.cancel()
        case 36, 76: picker.confirm()
        case 48: picker.cycle(backward: event.modifierFlags.contains(.shift))
        default: super.keyDown(with: event)
        }
    }
}
