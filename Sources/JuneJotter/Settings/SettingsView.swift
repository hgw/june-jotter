import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    private static var shared: SettingsWindowController?

    static func show() {
        let controller = shared ?? SettingsWindowController()
        shared = controller
        controller.showWindow(nil)
        NSApp.activate()
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private init() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        window.title = "June Jotter の設定"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }
}

struct SettingsView: View {
    @Bindable private var store = SettingsStore.shared

    var body: some View {
        Form {
            Section("保存") {
                LabeledContent("保存先") {
                    HStack {
                        Text(store.settings.saveDirectory)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 260, alignment: .leading)
                        Button("変更…", action: chooseDirectory)
                            .accessibilityLabel("保存先を変更")
                    }
                }
                Picker("撮影のあと", selection: $store.settings.afterCapture) {
                    ForEach(AfterCapture.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }

            Section("ショートカット") {
                ForEach(CaptureAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) {
                        ShortcutRecorder(title: action.title, shortcut: $store.settings.shortcuts[action])
                    }
                }
            }

            Section("色のパレット") {
                PaletteEditor(palette: $store.settings.palette)
            }

            Section("そのほか") {
                Toggle("ログイン時に起動する", isOn: $store.settings.launchAtLogin)
                    .onChange(of: store.settings.launchAtLogin) { store.applyLaunchAtLogin() }
                HStack {
                    Button("設定を書き出す…") { store.exportSettings() }
                    Button("設定を読み込む…") { store.importSettings() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: store.settings.saveDirectory)
        if panel.runModal() == .OK, let url = panel.url {
            store.settings.saveDirectory = url.path
        }
    }
}

private struct PaletteEditor: View {
    @Binding var palette: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), alignment: .leading), count: 4), spacing: 8) {
                ForEach(palette.indices, id: \.self) { i in
                    HStack(spacing: 4) {
                        ColorPicker(HexColor.name(palette[i]), selection: binding(i), supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityLabel("色 \(i + 1)、\(HexColor.name(palette[i]))")
                        Button {
                            palette.remove(at: i)
                            notify()
                        } label: {
                            Image(systemName: "minus")
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(palette.count <= AppSettings.paletteLimit.lowerBound)
                        .accessibilityLabel("色 \(i + 1) を削除")
                    }
                }
            }
            HStack {
                Button("色を足す") {
                    palette.append("#808080")
                    notify()
                }
                .disabled(palette.count >= AppSettings.paletteLimit.upperBound)
                Button("初期の色に戻す") {
                    palette = AppSettings.defaultPalette
                    notify()
                }
            }
        }
    }

    private func binding(_ i: Int) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: HexColor.color(palette.indices.contains(i) ? palette[i] : "#000000")) },
            set: { newValue in
                guard palette.indices.contains(i) else { return }
                palette[i] = HexColor.hex(NSColor(newValue))
                notify()
            }
        )
    }

    private func notify() {
        NotificationCenter.default.post(name: .paletteChanged, object: nil)
    }
}

/// クリックしてから押したキーを、ショートカットとして記録する
private struct ShortcutRecorder: View {
    let title: String
    @Binding var shortcut: Shortcut
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "キーを押してください" : shortcut.display)
                .monospacedDigit()
                .frame(width: 150)
        }
        .accessibilityLabel("\(title)のショートカット")
        .accessibilityValue(recording ? "記録中。修飾キーと一緒にキーを押してください。Escape で取り消します" : shortcut.spokenDescription)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.unregisterAll()
        Announcer.post("記録中。修飾キーと一緒にキーを押してください")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
                return nil
            }
            let flags = event.modifierFlags.intersection(Shortcut.allowedModifiers)
            guard !flags.isEmpty, let name = KeyName.string(for: event.keyCode) else {
                NSSound.beep()
                return nil
            }
            shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: flags.rawValue, key: name)
            Announcer.post("\(shortcut.spokenDescription) にしました")
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
    }
}

extension Notification.Name {
    static let shortcutsChanged = Notification.Name("JuneJotterShortcutsChanged")
}
