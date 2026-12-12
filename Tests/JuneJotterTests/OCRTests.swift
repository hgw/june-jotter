import AppKit
import Testing
@testable import JuneJotter

struct OCRTests {
    @Test func 日本語と英語を読み取れる() async throws {
        let size = NSSize(width: 800, height: 200)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black]
            NSAttributedString(string: "June Jotter 撮影テスト", attributes: attrs).draw(at: NSPoint(x: 20, y: 70))
            return true
        }
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let text = try await TextRecognizer.recognize(cg)
        #expect(text.contains("June Jotter"))
        #expect(text.contains("撮影"))
    }
}
