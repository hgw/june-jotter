import AppKit
import SwiftUI

/// 撮影後に画面の左下へ出す小窓をまとめて扱う。新しいものを上に積む
@MainActor
final class PreviewManager {
    static let shared = PreviewManager()

    private var panels: [PreviewPanel] = []
    private let margin: CGFloat = 16
    private let spacing: CGFloat = 12

    func show(_ captured: CapturedImage) {
        let panel = PreviewPanel(captured: captured) { [weak self] panel in
            self?.remove(panel)
        }
        panels.append(panel)
        layout()
        panel.orderFrontRegardless()
        NSApp.activate()
        panel.makeKey()
        Announcer.post("撮影しました。Command C でコピー、Command S で保存、Command E で書き込み、Escape で閉じます。")
    }

    private func remove(_ panel: PreviewPanel) {
        panels.removeAll { $0 === panel }
        panel.orderOut(nil)
        layout()
        panels.last?.makeKey()
    }

    private func layout() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        var y = visible.minY + margin
        for panel in panels.reversed() {
            let size = panel.frame.size
            if y + size.height > visible.maxY { panel.orderOut(nil); continue }
            panel.setFrameOrigin(NSPoint(x: visible.minX + margin, y: y))
            y += size.height + spacing
        }
    }
}

final class PreviewPanel: NSPanel {
    private let captured: CapturedImage
    private let onClose: (PreviewPanel) -> Void

    init(captured: CapturedImage, onClose: @escaping (PreviewPanel) -> Void) {
        self.captured = captured
        self.onClose = onClose
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isReleasedWhenClosed = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : .utilityWindow
        setAccessibilityLabel("撮影した画像")

        let view = PreviewView(
            image: ImageOutput.nsImage(captured.image, scale: captured.scale),
            onCopy: { [weak self] in self?.copy() },
            onSave: { [weak self] in self?.save() },
            onEdit: { [weak self] in self?.edit() },
            onClose: { [weak self] in self?.dismiss() },
            dragFile: { [weak self] in self.flatMap { ImageOutput.temporaryFile($0.captured.image) } }
        )
        let host = NSHostingView(rootView: view)
        contentView = host
        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }

    private func copy() {
        ImageOutput.copyAndAnnounce(captured.image)
        dismiss()
    }

    private func save() {
        if ImageOutput.saveAndAnnounce(captured.image) != nil { dismiss() }
    }

    private func edit() {
        EditorWindowController.open(captured)
        dismiss()
    }

    private func dismiss() {
        onClose(self)
    }
}

private struct PreviewView: View {
    let image: NSImage
    let onCopy: () -> Void
    let onSave: () -> Void
    let onEdit: () -> Void
    let onClose: () -> Void
    let dragFile: () -> URL?

    private let width: CGFloat = 240

    private var thumbHeight: CGFloat {
        let ratio = image.size.height / max(image.size.width, 1)
        return min(max(width * ratio, 60), 200)
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: width, height: thumbHeight)
                .onDrag {
                    guard let url = dragFile() else { return NSItemProvider() }
                    return NSItemProvider(contentsOf: url) ?? NSItemProvider()
                }
                .accessibilityLabel("撮影した画像。ドラッグでほかのアプリに渡せます")

            HStack(spacing: 4) {
                Button("コピー", action: onCopy)
                    .keyboardShortcut("c", modifiers: .command)
                Button("保存", action: onSave)
                    .keyboardShortcut("s", modifiers: .command)
                Button("書き込み", action: onEdit)
                    .keyboardShortcut("e", modifiers: .command)
                Button("閉じる", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            .controlSize(.regular)
        }
        .padding(8)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(Rectangle().stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}
