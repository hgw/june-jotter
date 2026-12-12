import AppKit

/// 画像と図形を表示し、マウスとキーボードで図形を置く
final class CanvasView: NSView, NSTextFieldDelegate {
    private let doc: EditorDocument

    private var draft: Annotation?
    private var draftCrop: CGRect?
    private var dragStart: CGPoint?
    private var lastPoint: CGPoint?
    private var movingID: UUID?
    private var moved = false

    private var textField: NSTextField?
    private var textOrigin: CGPoint?

    init(document: EditorDocument) {
        doc = document
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("書き込みの画面")
        setAccessibilityHelp("道具はキーで選びます。V 選択、A 矢印、L 直線、R 四角、O 楕円、P ペン、H マーカー、T 文字、N 番号、B モザイク、C 切り抜き。Tab で図形を順に選び、矢印キーで動かし、Delete で消します。")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: 座標の変換

    /// いま画面に出している、画像の中の範囲
    private var displayRect: CGRect {
        doc.tool == .crop ? doc.imageBounds : doc.crop
    }

    private var zoom: CGFloat {
        let r = displayRect
        guard r.width > 0, r.height > 0 else { return 1 }
        let fit = min((bounds.width - 32) / r.width, (bounds.height - 32) / r.height)
        return max(min(fit, 1 / doc.scale), 0.01)
    }

    private var origin: CGPoint {
        let r = displayRect, z = zoom
        return CGPoint(x: (bounds.width - r.width * z) / 2, y: (bounds.height - r.height * z) / 2)
    }

    private func toImage(_ p: CGPoint) -> CGPoint {
        let o = origin, z = zoom, r = displayRect
        return CGPoint(x: (p.x - o.x) / z + r.minX, y: (p.y - o.y) / z + r.minY)
    }

    private func toView(_ r: CGRect) -> CGRect {
        let o = origin, z = zoom, d = displayRect
        return CGRect(x: (r.minX - d.minX) * z + o.x, y: (r.minY - d.minY) * z + o.y,
                      width: r.width * z, height: r.height * z)
    }

    // MARK: 描画

    override func draw(_ dirtyRect: NSRect) {
        NSColor.underPageBackgroundColor.setFill()
        bounds.fill()
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let d = displayRect, z = zoom, o = origin

        ctx.saveGState()
        ctx.translateBy(x: o.x, y: o.y)
        ctx.scaleBy(x: z, y: z)
        ctx.translateBy(x: -d.minX, y: -d.minY)
        ctx.clip(to: d)
        AnnotationRenderer.drawImage(doc.base, in: ctx)
        for a in doc.annotations { AnnotationRenderer.draw(a, in: ctx, pixellated: doc.pixellated) }
        if let draft { AnnotationRenderer.draw(draft, in: ctx, pixellated: doc.pixellated) }
        ctx.restoreGState()

        if doc.tool == .crop { drawCropShade(draftCrop ?? doc.crop) }

        if let selected = doc.selected {
            let r = toView(selected.bounds).insetBy(dx: -4, dy: -4)
            let path = NSBezierPath(rect: r)
            path.lineWidth = 2
            path.setLineDash([5, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        }
    }

    private func drawCropShade(_ crop: CGRect) {
        let full = toView(doc.imageBounds), inner = toView(crop)
        let shade = NSBezierPath(rect: full)
        shade.append(NSBezierPath(rect: inner))
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.5).setFill()
        shade.fill()
        let border = NSBezierPath(rect: inner)
        border.lineWidth = 1
        NSColor.white.setStroke()
        border.stroke()
        OverlayLabel.draw("\(Int(crop.width)) × \(Int(crop.height))", near: inner, in: bounds)
    }

    // MARK: マウス

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = toImage(convert(event.locationInWindow, from: nil))
        dragStart = p
        lastPoint = p
        let w = doc.strokePixels

        switch doc.tool {
        case .select:
            if let hit = doc.hitTest(p, tolerance: 6 / zoom) {
                doc.selectedID = hit.id
                movingID = hit.id
                moved = false
            } else {
                doc.selectedID = nil
            }
        case .text:
            beginText(at: p)
        case .number:
            let r = max(w * 3, 10 * doc.scale)
            doc.add(Annotation(kind: .number(doc.nextNumber, p, radius: r), color: doc.color, width: w))
        case .pen:
            draft = Annotation(kind: .pen([p]), color: doc.color, width: w)
        case .marker:
            draft = Annotation(kind: .marker([p]), color: doc.color, width: w)
        default:
            break
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        var p = toImage(convert(event.locationInWindow, from: nil))
        let w = doc.strokePixels

        switch doc.tool {
        case .select:
            guard let id = movingID, let last = lastPoint else { return }
            if !moved { doc.beginMove(); moved = true }
            doc.move(id: id, dx: p.x - last.x, dy: p.y - last.y)
        case .arrow:
            draft = Annotation(kind: .arrow(start, p), color: doc.color, width: w)
        case .line:
            if event.modifierFlags.contains(.shift) { p = snapped(from: start, to: p) }
            draft = Annotation(kind: .line(start, p), color: doc.color, width: w)
        case .rect:
            draft = Annotation(kind: .rect(CGRect(from: start, to: p)), color: doc.color, width: w)
        case .ellipse:
            draft = Annotation(kind: .ellipse(CGRect(from: start, to: p)), color: doc.color, width: w)
        case .mosaic:
            draft = Annotation(kind: .mosaic(CGRect(from: start, to: p)), color: doc.color, width: 0)
        case .pen, .marker:
            if case let .pen(ps) = draft?.kind { draft?.kind = .pen(ps + [p]) }
            if case let .marker(ps) = draft?.kind { draft?.kind = .marker(ps + [p]) }
        case .crop:
            draftCrop = CGRect(from: start, to: p).intersection(doc.imageBounds)
        case .text, .number:
            break
        }
        lastPoint = p
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            draft = nil
            draftCrop = nil
            dragStart = nil
            movingID = nil
            needsDisplay = true
        }
        if let crop = draftCrop {
            doc.setCrop(crop)
            return
        }
        guard let draft else { return }
        let b = draft.bounds
        let tiny = 3 / zoom
        switch draft.kind {
        case .pen, .marker:
            doc.add(draft)
        default:
            if b.width > tiny || b.height > tiny { doc.add(draft) }
        }
    }

    /// ⇧ を押しながら引く直線を、45 度ずつにそろえる
    private func snapped(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let angle = atan2(b.y - a.y, b.x - a.x)
        let step = CGFloat.pi / 4
        let snappedAngle = (angle / step).rounded() * step
        let len = a.distance(to: b)
        return CGPoint(x: a.x + cos(snappedAngle) * len, y: a.y + sin(snappedAngle) * len)
    }

    // MARK: 文字

    private func beginText(at p: CGPoint) {
        if textField != nil { commitText(); return }
        let size = doc.fontPixels * zoom
        let field = NSTextField(string: "")
        field.font = NSFont.systemFont(ofSize: size, weight: .semibold)
        field.textColor = HexColor.color(doc.color)
        field.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.6)
        field.drawsBackground = true
        field.isBordered = true
        field.focusRingType = .exterior
        field.delegate = self
        field.placeholderString = "文字を入力"
        field.setAccessibilityLabel("書き込む文字")
        let viewPoint = toView(CGRect(origin: p, size: .zero)).origin
        field.frame = CGRect(x: viewPoint.x, y: viewPoint.y, width: max(160, size * 8), height: size * 1.4)
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
        textOrigin = p
    }

    private func commitText() {
        guard let field = textField, let origin = textOrigin else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        textField = nil
        textOrigin = nil
        field.removeFromSuperview()
        if !text.isEmpty {
            doc.add(Annotation(kind: .text(text, origin, fontSize: doc.fontPixels), color: doc.color, width: 0))
        }
        window?.makeFirstResponder(self)
    }

    private func cancelText() {
        let field = textField
        textField = nil
        textOrigin = nil
        field?.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(cancelOperation(_:)) { cancelText(); return true }
        if selector == #selector(insertNewline(_:)) { commitText(); return true }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitText()
    }

    // MARK: キーボード

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        guard flags.isEmpty || flags == .option else { super.keyDown(with: event); return }
        let step = (event.modifierFlags.contains(.shift) ? 10 : 1) * doc.scale

        switch Int(event.keyCode) {
        case 51, 117: // Delete
            doc.deleteSelected()
        case 48: // Tab
            doc.tool = .select
            doc.cycleSelection(backward: event.modifierFlags.contains(.shift))
        case 53: // Escape
            doc.selectedID = nil
        case 123: nudge(dx: -step, dy: 0)
        case 124: nudge(dx: step, dy: 0)
        case 125: nudge(dx: 0, dy: step)
        case 126: nudge(dx: 0, dy: -step)
        default:
            if flags.isEmpty, let c = event.charactersIgnoringModifiers?.first, let tool = Tool.forKey(c) {
                doc.tool = tool
                Announcer.post("\(tool.title)の道具")
            } else {
                super.keyDown(with: event)
            }
        }
        needsDisplay = true
    }

    private var nudgeTimer: Timer?

    /// 続けて押した矢印キーは、まとめて1回の取り消しにする
    private func nudge(dx: CGFloat, dy: CGFloat) {
        guard let id = doc.selectedID else { return }
        if nudgeTimer == nil { doc.beginMove() }
        nudgeTimer?.invalidate()
        nudgeTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.nudgeTimer = nil }
        }
        doc.move(id: id, dx: dx, dy: dy)
    }
}
