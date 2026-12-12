import AppKit
@preconcurrency import ScreenCaptureKit

/// 撮った画像と、その画素の倍率
struct CapturedImage {
    let image: CGImage
    let scale: CGFloat
}

/// ディスプレイ1枚ぶんの止めた画面
struct DisplaySnapshot {
    let screen: NSScreen
    let image: CGImage
    let scale: CGFloat
}

/// 撮れる状態のウィンドウ。frame は左上を原点とする全体座標
struct PickableWindow {
    let window: SCWindow
    let frame: CGRect
    let label: String
}

enum CaptureError: LocalizedError {
    case permissionDenied
    case displayNotFound

    var errorDescription: String? {
        switch self {
        case .permissionDenied: "画面収録の許可がありません。"
        case .displayNotFound: "ディスプレイが見つかりません。"
        }
    }
}

@MainActor
enum CaptureService {
    /// 画面収録の許可を確かめる。なければ求める
    static func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        let alert = NSAlert()
        alert.messageText = "画面収録の許可が必要です"
        alert.informativeText = "システム設定の「プライバシーとセキュリティ」→「画面とシステムオーディオの録音」で June Jotter を許可してください。許可したあと、June Jotter を再起動してください。"
        alert.addButton(withTitle: "システム設定を開く")
        alert.addButton(withTitle: "閉じる")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func ownApplication(in content: SCShareableContent) -> [SCRunningApplication] {
        let pid = ProcessInfo.processInfo.processIdentifier
        return content.applications.filter { $0.processID == pid }
    }

    /// すべてのディスプレイを撮る。June Jotter 自身のウィンドウは除く
    static func snapshotAllDisplays() async throws -> [DisplaySnapshot] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let own = ownApplication(in: content)
        var result: [DisplaySnapshot] = []
        for screen in NSScreen.screens {
            guard let id = displayID(of: screen),
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let scale = screen.backingScaleFactor
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            config.captureResolution = .best
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            result.append(DisplaySnapshot(screen: screen, image: image, scale: scale))
        }
        if result.isEmpty { throw CaptureError.displayNotFound }
        return result
    }

    /// 撮れるウィンドウを、手前にあるものから順に返す
    static func pickableWindows() async throws -> [PickableWindow] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let pid = ProcessInfo.processInfo.processIdentifier
        let candidates = content.windows.filter {
            $0.windowLayer == 0
                && $0.isOnScreen
                && $0.owningApplication?.processID != pid
                && $0.frame.width >= 40 && $0.frame.height >= 40
        }
        let order = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? [])
            .compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return candidates
            .sorted { (rank[$0.windowID] ?? .max) < (rank[$1.windowID] ?? .max) }
            .map { w in
                let app = w.owningApplication?.applicationName ?? "不明なアプリ"
                let title = (w.title ?? "").isEmpty ? app : "\(app)、\(w.title!)"
                return PickableWindow(window: w, frame: w.frame, label: title)
            }
    }

    /// ウィンドウを1枚だけ撮る。影は付けず、背景は透明にする
    static func capture(window: PickableWindow) async throws -> CapturedImage {
        let screen = NSScreen.screens.first {
            $0.frame.intersects(GlobalGeometry.cocoaRect(fromTopLeft: window.frame))
        } ?? NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2
        let filter = SCContentFilter(desktopIndependentWindow: window.window)
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * scale)
        config.height = Int(window.frame.height * scale)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = false
        config.captureResolution = .best
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return CapturedImage(image: image, scale: scale)
    }
}

/// Cocoa の座標（左下が原点）と、Core Graphics の座標（左上が原点）を変換する
enum GlobalGeometry {
    @MainActor
    static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.maxY ?? 0
    }

    @MainActor
    static func cocoaRect(fromTopLeft r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    @MainActor
    static func topLeftPoint(fromCocoa p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }
}
