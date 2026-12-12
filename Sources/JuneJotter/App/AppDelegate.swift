import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let capture = CaptureCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        registerHotKeys()
        Announcer.requestNotificationPermission()
        SettingsStore.shared.onChange = { [weak self] old, new in
            if old.shortcuts != new.shortcuts { self?.registerHotKeys() }
        }
        NotificationCenter.default.addObserver(forName: .shortcutsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.registerHotKeys() }
        }
        #if DEBUG
        openDebugImageIfRequested()
        #endif
    }

    #if DEBUG
    /// 動作確認用。--debug-open <png> で、撮影せずに小窓とエディタを開く
    private func openDebugImageIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--debug-open"), i + 1 < args.count,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[i + 1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        let captured = CapturedImage(image: image, scale: 2)
        PreviewManager.shared.show(captured)
        EditorWindowController.open(captured)
    }
    #endif

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "June Jotter")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// メニューを開くたびに作り直し、ショートカットの表示を最新にする
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let shortcuts = SettingsStore.shared.settings.shortcuts
        for action in CaptureAction.allCases {
            let item = NSMenuItem(title: action.title, action: #selector(runAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            let s = shortcuts[action]
            if s.key.count == 1 {
                item.keyEquivalent = s.key.lowercased()
                item.keyEquivalentModifierMask = s.flags
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "June Jotter を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func runAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = CaptureAction(rawValue: raw) else { return }
        // メニューが閉じてから撮る。メニューが写り込まないように
        DispatchQueue.main.async { [capture] in capture.run(action) }
    }

    @objc private func openSettings() {
        SettingsWindowController.show()
    }

    private func registerHotKeys() {
        let shortcuts = SettingsStore.shared.settings.shortcuts
        HotKeyCenter.shared.register(CaptureAction.allCases.map { action in
            (shortcuts[action], { [capture] in capture.run(action) })
        })
        let failed = HotKeyCenter.shared.failed
        if !failed.isEmpty {
            Announcer.notify("ショートカットを登録できませんでした",
                             body: failed.map(\.display).joined(separator: "、") + " はほかのアプリが使っています。設定で変えてください。")
        }
    }
}
