import AppKit
import SwiftUI

/// 書き込みのウィンドウ。上に道具の列、下にキャンバスを置く
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private static var open: Set<EditorWindowController> = []

    private let doc: EditorDocument
    private let canvas: CanvasView

    static func open(_ captured: CapturedImage) {
        let controller = EditorWindowController(captured: captured)
        open.insert(controller)
        controller.showWindow(nil)
        NSApp.activate()
        controller.window?.makeKeyAndOrderFront(nil)
        controller.window?.makeFirstResponder(controller.canvas)
        Announcer.post("書き込みの画面を開きました。矢印の道具を選んでいます。")
    }

    private init(captured: CapturedImage) {
        doc = EditorDocument(captured: captured)
        canvas = CanvasView(document: doc)

        let window = EditorWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        window.title = "June Jotter"
        window.isReleasedWhenClosed = false
        window.animationBehavior = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : .default
        super.init(window: window)
        window.delegate = self
        window.editor = self
        window.canvas = canvas

        let toolbar = NSHostingView(rootView: EditorToolbar(
            document: doc,
            onCopy: { [weak self] in self?.copy() },
            onSave: { [weak self] in self?.save() }
        ))
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(toolbar)
        container.addSubview(canvas)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: container.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        window.contentView = container

        // 道具の列が欠けない幅を、ウィンドウの最小幅にする
        let minWidth = toolbar.fittingSize.width
        window.contentMinSize = NSSize(width: minWidth, height: 360)
        let fit = NSSize(width: CGFloat(captured.image.width) / captured.scale + 64,
                         height: CGFloat(captured.image.height) / captured.scale + 120)
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame.size
        window.setContentSize(NSSize(width: min(max(fit.width, minWidth), visible.width),
                                     height: min(max(fit.height, 360), visible.height * 0.9)))
        window.center()

        doc.onInvalidate = { [weak canvas] in canvas?.needsDisplay = true }
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        Self.open.remove(self)
    }

    fileprivate func copy() {
        guard let image = doc.rendered() else { return }
        ImageOutput.copyAndAnnounce(image)
    }

    fileprivate func save() {
        guard let image = doc.rendered() else { return }
        _ = ImageOutput.saveAndAnnounce(image)
    }

    fileprivate func undo() { doc.undo() }
    fileprivate func redo() { doc.redo() }
}

/// ⌘ のキーをここで受ける。メニューバーを持たないアプリのため
final class EditorWindow: NSWindow {
    weak var editor: EditorWindowController?
    weak var canvas: CanvasView?

    /// 道具の列を押してフォーカスが移っても、道具のキーが効くようにする
    override func keyDown(with event: NSEvent) {
        if let canvas, firstResponder !== canvas, !(firstResponder is NSTextView) {
            makeFirstResponder(canvas)
            canvas.keyDown(with: event)
        } else {
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        let editingText = firstResponder is NSTextView

        switch (flags, key) {
        case ([.command], "w"):
            performClose(nil); return true
        case ([.command], "c") where !editingText:
            editor?.copy(); return true
        case ([.command], "s"):
            editor?.save(); return true
        case ([.command], "z") where !editingText:
            editor?.undo(); return true
        case ([.command, .shift], "z") where !editingText:
            editor?.redo(); return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }
}

private struct EditorToolbar: View {
    @Bindable var document: EditorDocument
    let onCopy: () -> Void
    let onSave: () -> Void

    @State private var palette = SettingsStore.shared.settings.palette

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases) { tool in
                    ToolButton(tool: tool, selected: document.tool == tool) {
                        document.tool = tool
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("道具")

            Divider().frame(height: 24)

            HStack(spacing: 2) {
                ForEach(palette, id: \.self) { hex in
                    SwatchButton(hex: hex, selected: document.color == hex) {
                        document.color = hex
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("色")

            Picker("太さ", selection: $document.width) {
                ForEach(StrokeWidth.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()

            Spacer(minLength: 16)

            Button("取り消す", systemImage: "arrow.uturn.backward") { document.undo() }
                .labelStyle(.iconOnly)
                .disabled(!document.canUndo)
                .help("取り消す ⌘Z")
            Button("やり直す", systemImage: "arrow.uturn.forward") { document.redo() }
                .labelStyle(.iconOnly)
                .disabled(!document.canRedo)
                .help("やり直す ⌘⇧Z")
            Button("コピー", action: onCopy).help("画像をコピー ⌘C")
            Button("保存", action: onSave).help("PNG で保存 ⌘S")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
        .onReceive(NotificationCenter.default.publisher(for: .paletteChanged)) { _ in
            palette = SettingsStore.shared.settings.palette
        }
    }
}

private struct ToolButton: View {
    let tool: Tool
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbol)
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(selected ? Color.accentColor : Color.clear)
                        .frame(height: 2)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(tool.title) \(String(tool.key).uppercased())")
        .accessibilityLabel(tool.title)
        .accessibilityHint("キー \(String(tool.key).uppercased())")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SwatchButton: View {
    let hex: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Rectangle()
                .fill(Color(nsColor: HexColor.color(hex)))
                .frame(width: 18, height: 18)
                .overlay(Rectangle().stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                .padding(3)
                .overlay(Rectangle().stroke(selected ? Color.primary : Color.clear, lineWidth: 2))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(HexColor.name(hex))
        .accessibilityLabel(HexColor.name(hex))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension Notification.Name {
    static let paletteChanged = Notification.Name("JuneJotterPaletteChanged")
}
