import CoreGraphics
import Testing
@testable import JuneJotter

struct AnnotationTests {
    @Test func 直線の近くだけが当たる() {
        let a = Annotation(kind: .line(CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)), color: "#FF0000", width: 4)
        #expect(a.contains(CGPoint(x: 50, y: 3), tolerance: 2))
        #expect(!a.contains(CGPoint(x: 50, y: 20), tolerance: 2))
    }

    @Test func 四角は枠だけが当たる() {
        let a = Annotation(kind: .rect(CGRect(x: 0, y: 0, width: 100, height: 100)), color: "#FF0000", width: 4)
        #expect(a.contains(CGPoint(x: 0, y: 50), tolerance: 2))
        #expect(!a.contains(CGPoint(x: 50, y: 50), tolerance: 2))
    }

    @Test func 動かすと座標がずれる() {
        let a = Annotation(kind: .number(1, CGPoint(x: 10, y: 10), radius: 5), color: "#FF0000", width: 4)
        let b = a.translated(dx: 5, dy: -5)
        #expect(b.kind == .number(1, CGPoint(x: 15, y: 5), radius: 5))
        #expect(b.id == a.id)
    }

    @Test func 道具はキーで引ける() {
        #expect(Tool.forKey("A") == .arrow)
        #expect(Tool.forKey("b") == .mosaic)
        #expect(Tool.forKey("z") == nil)
        #expect(Set(Tool.allCases.map(\.key)).count == Tool.allCases.count)
    }
}
