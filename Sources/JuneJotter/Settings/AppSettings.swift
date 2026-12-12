import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt
    var key: String

    static let allowedModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    var flags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.allowedModifiers)
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    var display: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + key
    }

    var spokenDescription: String {
        var parts: [String] = []
        if flags.contains(.control) { parts.append("Control") }
        if flags.contains(.option) { parts.append("Option") }
        if flags.contains(.shift) { parts.append("Shift") }
        if flags.contains(.command) { parts.append("Command") }
        parts.append(key)
        return parts.joined(separator: " ")
    }

    var isValid: Bool {
        !flags.isEmpty && !key.isEmpty && key.count <= 8
    }

    private static let optionShift = NSEvent.ModifierFlags([.option, .shift]).rawValue

    static let defaultRegion = Shortcut(keyCode: UInt32(kVK_ANSI_4), modifiers: optionShift, key: "4")
    static let defaultWindow = Shortcut(keyCode: UInt32(kVK_ANSI_5), modifiers: optionShift, key: "5")
    static let defaultFullScreen = Shortcut(keyCode: UInt32(kVK_ANSI_3), modifiers: optionShift, key: "3")
    static let defaultOCR = Shortcut(keyCode: UInt32(kVK_ANSI_2), modifiers: optionShift, key: "2")
}

enum CaptureAction: String, Codable, CaseIterable, Sendable {
    case region, window, fullScreen, ocr

    var title: String {
        switch self {
        case .region: "範囲を撮る"
        case .window: "ウィンドウを撮る"
        case .fullScreen: "全画面を撮る"
        case .ocr: "文字を読み取る"
        }
    }
}

struct Shortcuts: Codable, Hashable, Sendable {
    var region = Shortcut.defaultRegion
    var window = Shortcut.defaultWindow
    var fullScreen = Shortcut.defaultFullScreen
    var ocr = Shortcut.defaultOCR

    subscript(action: CaptureAction) -> Shortcut {
        get {
            switch action {
            case .region: region
            case .window: window
            case .fullScreen: fullScreen
            case .ocr: ocr
            }
        }
        set {
            switch action {
            case .region: region = newValue
            case .window: window = newValue
            case .fullScreen: fullScreen = newValue
            case .ocr: ocr = newValue
            }
        }
    }
}

enum AfterCapture: String, Codable, CaseIterable, Sendable {
    case preview, copy, save

    var title: String {
        switch self {
        case .preview: "小窓を出す"
        case .copy: "すぐにクリップボードへコピーする"
        case .save: "すぐにファイルへ保存する"
        }
    }
}

struct AppSettings: Codable, Hashable, Sendable {
    static let currentVersion = 1
    static let paletteLimit = 1...16

    var version = currentVersion
    var saveDirectory: String = AppSettings.defaultSaveDirectory
    var afterCapture: AfterCapture = .preview
    var shortcuts = Shortcuts()
    var palette: [String] = AppSettings.defaultPalette
    var launchAtLogin = false

    static var defaultSaveDirectory: String {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory()
    }

    // macOS のシステムカラー 8 色を sRGB で書いたもの。本人が選ぶまでの仮の値
    static let defaultPalette = [
        "#FF3B30", "#FF9500", "#FFCC00", "#28CD41",
        "#007AFF", "#AF52DE", "#000000", "#FFFFFF",
    ]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? defaults.version
        saveDirectory = try c.decodeIfPresent(String.self, forKey: .saveDirectory) ?? defaults.saveDirectory
        afterCapture = try c.decodeIfPresent(AfterCapture.self, forKey: .afterCapture) ?? defaults.afterCapture
        shortcuts = try c.decodeIfPresent(Shortcuts.self, forKey: .shortcuts) ?? defaults.shortcuts
        palette = try c.decodeIfPresent([String].self, forKey: .palette) ?? defaults.palette
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
    }

    /// 読み込んだ値のうち、使えないものを初期値に戻す
    func sanitized() -> AppSettings {
        var s = self
        s.version = Self.currentVersion
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: s.saveDirectory, isDirectory: &isDir) || !isDir.boolValue {
            s.saveDirectory = Self.defaultSaveDirectory
        }
        s.palette = s.palette.compactMap(HexColor.normalize)
        if s.palette.count > Self.paletteLimit.upperBound {
            s.palette = Array(s.palette.prefix(Self.paletteLimit.upperBound))
        }
        if s.palette.isEmpty { s.palette = Self.defaultPalette }
        for action in CaptureAction.allCases where !s.shortcuts[action].isValid {
            s.shortcuts[action] = Shortcuts()[action]
        }
        return s
    }
}

enum HexColor {
    static func normalize(_ value: String) -> String? {
        var hex = value.trimmingCharacters(in: .whitespaces).uppercased()
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + hex
    }

    static func color(_ value: String) -> NSColor {
        guard let hex = normalize(value), let n = UInt32(hex.dropFirst(), radix: 16) else {
            return .systemRed
        }
        return NSColor(
            srgbRed: CGFloat((n >> 16) & 0xFF) / 255,
            green: CGFloat((n >> 8) & 0xFF) / 255,
            blue: CGFloat(n & 0xFF) / 255,
            alpha: 1
        )
    }

    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .black
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// VoiceOver で読み上げる色の名前
    static func name(_ value: String) -> String {
        let known: [String: String] = [
            "#FF3B30": "赤", "#FF9500": "オレンジ", "#FFCC00": "黄",
            "#28CD41": "緑", "#007AFF": "青", "#AF52DE": "紫",
            "#000000": "黒", "#FFFFFF": "白",
        ]
        let hex = normalize(value) ?? value
        return known[hex] ?? "色 \(hex)"
    }
}
