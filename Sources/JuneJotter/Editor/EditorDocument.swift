import AppKit
import Observation

/// エディタ1枚ぶんの状態。図形、切り抜き、道具、取り消しの履歴を持つ
@MainActor
@Observable
final class EditorDocument {
    struct State: Equatable {
        var annotations: [Annotation]
        var crop: CGRect
    }

    let base: CGImage
    let scale: CGFloat

    private(set) var annotations: [Annotation] = []
    private(set) var crop: CGRect
    var selectedID: UUID? { didSet { invalidate() } }

    var tool: Tool = .arrow {
        didSet {
            if tool != .select { selectedID = nil }
            invalidate()
        }
    }
    var color: String
    var width: StrokeWidth = .medium

    private var undoStack: [State] = []
    private var redoStack: [State] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    @ObservationIgnored var onInvalidate: (() -> Void)?
    @ObservationIgnored private(set) lazy var pixellated: CGImage? =
        AnnotationRenderer.pixellate(base, blockSize: 10 * scale)

    init(captured: CapturedImage) {
        base = captured.image
        scale = captured.scale
        crop = CGRect(x: 0, y: 0, width: captured.image.width, height: captured.image.height)
        color = SettingsStore.shared.settings.palette.first ?? AppSettings.defaultPalette[0]
    }

    var imageBounds: CGRect {
        CGRect(x: 0, y: 0, width: base.width, height: base.height)
    }

    var selected: Annotation? {
        annotations.first { $0.id == selectedID }
    }

    var nextNumber: Int {
        let used = annotations.compactMap { a -> Int? in
            if case let .number(n, _, _) = a.kind { return n }
            return nil
        }
        return (used.max() ?? 0) + 1
    }

    var strokePixels: CGFloat { width.points * scale }
    var fontPixels: CGFloat { width.fontPoints * scale }

    func invalidate() {
        onInvalidate?()
    }

    // MARK: 変更。すべて取り消せるようにする

    private func record() {
        undoStack.append(State(annotations: annotations, crop: crop))
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func add(_ a: Annotation) {
        record()
        annotations.append(a)
        invalidate()
        Announcer.post("\(a.name)を置きました")
    }

    func beginMove() {
        record()
    }

    func move(id: UUID, dx: CGFloat, dy: CGFloat) {
        guard let i = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[i] = annotations[i].translated(dx: dx, dy: dy)
        invalidate()
    }

    func deleteSelected() {
        guard let a = selected else { return }
        record()
        annotations.removeAll { $0.id == a.id }
        selectedID = nil
        Announcer.post("\(a.name)を消しました")
    }

    func setCrop(_ rect: CGRect) {
        let r = rect.intersection(imageBounds).integral
        guard r.width >= 8, r.height >= 8 else { return }
        record()
        crop = r
        invalidate()
        Announcer.post("幅 \(Int(r.width))、高さ \(Int(r.height)) に切り抜きました")
    }

    func undo() {
        guard let state = undoStack.popLast() else { return }
        redoStack.append(State(annotations: annotations, crop: crop))
        apply(state)
        Announcer.post("取り消しました")
    }

    func redo() {
        guard let state = redoStack.popLast() else { return }
        undoStack.append(State(annotations: annotations, crop: crop))
        apply(state)
        Announcer.post("やり直しました")
    }

    private func apply(_ state: State) {
        annotations = state.annotations
        crop = state.crop
        if let id = selectedID, !annotations.contains(where: { $0.id == id }) { selectedID = nil }
        invalidate()
    }

    /// Tab で図形を順に選ぶ
    func cycleSelection(backward: Bool) {
        guard !annotations.isEmpty else { return }
        let n = annotations.count
        let current = annotations.firstIndex { $0.id == selectedID }
        let next = current.map { (backward ? $0 - 1 + n : $0 + 1) % n } ?? (backward ? n - 1 : 0)
        selectedID = annotations[next].id
        Announcer.post("\(annotations[next].name)を選びました。\(next + 1) / \(n)")
    }

    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Annotation? {
        annotations.last { $0.contains(p, tolerance: tolerance) }
    }

    // MARK: 書き出し

    func rendered() -> CGImage? {
        AnnotationRenderer.render(base: base, annotations: annotations, crop: crop, pixellated: pixellated)
    }
}
