import AppKit
import Observation
import ServiceManagement
import UniformTypeIdentifiers

/// 設定を ~/Library/Application Support/June Jotter/settings.json に置く
@MainActor
@Observable
final class SettingsStore {
    static let shared = SettingsStore()

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            onChange?(oldValue, settings)
        }
    }

    @ObservationIgnored var onChange: ((AppSettings, AppSettings) -> Void)?

    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("June Jotter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("settings.json")
        settings = Self.load(from: fileURL) ?? AppSettings()
    }

    private static func load(from url: URL) -> AppSettings? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AppSettings.self, from: data).sanitized()
    }

    private static func encode(_ settings: AppSettings) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(settings)
    }

    private func save() {
        do {
            try Self.encode(settings).write(to: fileURL, options: .atomic)
        } catch {
            Announcer.post("設定を保存できませんでした")
        }
    }

    // MARK: 書き出しと読み込み

    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "June Jotter 設定.json"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Self.encode(settings).write(to: url, options: .atomic)
            Announcer.post("設定を書き出しました")
        } catch {
            showError("設定を書き出せませんでした。", detail: error.localizedDescription)
        }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            if let size = attrs[.size] as? Int, size > 1_000_000 {
                showError("設定を読み込めませんでした。", detail: "ファイルが大きすぎます。")
                return
            }
            let data = try Data(contentsOf: url)
            settings = try JSONDecoder().decode(AppSettings.self, from: data).sanitized()
            applyLaunchAtLogin()
            Announcer.post("設定を読み込みました")
        } catch {
            showError("設定を読み込めませんでした。", detail: "June Jotter の設定ファイルではないようです。")
        }
    }

    // MARK: ログイン時の起動

    func applyLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if settings.launchAtLogin, service.status != .enabled {
                try service.register()
            } else if !settings.launchAtLogin, service.status == .enabled {
                try service.unregister()
            }
        } catch {
            showError("ログイン時の起動を設定できませんでした。", detail: error.localizedDescription)
        }
    }

    private func showError(_ message: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.runModal()
    }
}
