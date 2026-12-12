import AppKit
import UniformTypeIdentifiers

/// 画像のコピーと保存
@MainActor
enum ImageOutput {
    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func nsImage(_ image: CGImage, scale: CGFloat) -> NSImage {
        let size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return NSImage(cgImage: image, size: size)
    }

    @discardableResult
    static func copy(_ image: CGImage) -> Bool {
        guard let png = pngData(image) else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        return true
    }

    static func fileName(date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "June Jotter \(f.string(from: date))"
    }

    /// 保存先に PNG を書く。同じ名前があれば番号を足す
    static func save(_ image: CGImage, directory: String) throws -> URL {
        guard let png = pngData(image) else { throw CocoaError(.fileWriteUnknown) }
        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        let base = fileName()
        var url = dir.appendingPathComponent(base).appendingPathExtension("png")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) \(n)").appendingPathExtension("png")
            n += 1
        }
        try png.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// ドラッグで渡すための一時ファイル
    static func temporaryFile(_ image: CGImage) -> URL? {
        guard let png = pngData(image) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("June Jotter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName()).appendingPathExtension("png")
        do {
            try png.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func saveAndAnnounce(_ image: CGImage) -> URL? {
        do {
            let url = try save(image, directory: SettingsStore.shared.settings.saveDirectory)
            Announcer.post("\(url.lastPathComponent) を保存しました")
            return url
        } catch {
            Announcer.notify("保存できませんでした", body: "保存先を設定で確かめてください。")
            return nil
        }
    }

    static func copyAndAnnounce(_ image: CGImage) {
        if copy(image) {
            Announcer.post("画像をコピーしました")
        } else {
            Announcer.notify("コピーできませんでした")
        }
    }
}
