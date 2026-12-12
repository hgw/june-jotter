import AppKit

enum Tool: String, CaseIterable, Identifiable {
    case select, arrow, line, rect, ellipse, pen, marker, text, number, mosaic, crop

    var id: String { rawValue }

    var key: Character {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .line: "l"
        case .rect: "r"
        case .ellipse: "o"
        case .pen: "p"
        case .marker: "h"
        case .text: "t"
        case .number: "n"
        case .mosaic: "b"
        case .crop: "c"
        }
    }

    var title: String {
        switch self {
        case .select: "選択"
        case .arrow: "矢印"
        case .line: "直線"
        case .rect: "四角"
        case .ellipse: "楕円"
        case .pen: "ペン"
        case .marker: "マーカー"
        case .text: "文字"
        case .number: "番号"
        case .mosaic: "モザイク"
        case .crop: "切り抜き"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rect: "rectangle"
        case .ellipse: "circle"
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .text: "textformat"
        case .number: "1.circle"
        case .mosaic: "checkerboard.rectangle"
        case .crop: "crop"
        }
    }

    static func forKey(_ c: Character) -> Tool? {
        allCases.first { $0.key == Character(c.lowercased()) }
    }
}

enum StrokeWidth: Int, CaseIterable, Identifiable {
    case thin, medium, thick

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .thin: "細い"
        case .medium: "中くらい"
        case .thick: "太い"
        }
    }

    /// 線の太さ。ポイントで持ち、画素に直して使う
    var points: CGFloat {
        switch self {
        case .thin: 2
        case .medium: 4
        case .thick: 8
        }
    }

    var fontPoints: CGFloat {
        switch self {
        case .thin: 16
        case .medium: 24
        case .thick: 36
        }
    }
}

/// 画像の上に置く図形。座標は元の画像の画素で、左上が原点
struct Annotation: Identifiable, Equatable {
    enum Kind: Equatable {
        case arrow(CGPoint, CGPoint)
        case line(CGPoint, CGPoint)
        case rect(CGRect)
        case ellipse(CGRect)
        case pen([CGPoint])
        case marker([CGPoint])
        case text(String, CGPoint, fontSize: CGFloat)
        case number(Int, CGPoint, radius: CGFloat)
        case mosaic(CGRect)
    }

    var id = UUID()
    var kind: Kind
    var color: String
    var width: CGFloat

    var name: String {
        switch kind {
        case .arrow: "矢印"
        case .line: "直線"
        case .rect: "四角"
        case .ellipse: "楕円"
        case .pen: "ペン"
        case .marker: "マーカー"
        case let .text(s, _, _): "文字「\(s)」"
        case let .number(n, _, _): "番号 \(n)"
        case .mosaic: "モザイク"
        }
    }

    var bounds: CGRect {
        switch kind {
        case let .arrow(a, b), let .line(a, b):
            return CGRect(points: [a, b]).insetBy(dx: -width * 2, dy: -width * 2)
        case let .rect(r), let .ellipse(r), let .mosaic(r):
            return r.insetBy(dx: -width / 2, dy: -width / 2)
        case let .pen(ps):
            return CGRect(points: ps).insetBy(dx: -width, dy: -width)
        case let .marker(ps):
            return CGRect(points: ps).insetBy(dx: -width * 2, dy: -width * 2)
        case let .text(s, p, size):
            let sz = NSAttributedString(string: s, attributes: Self.textAttributes(size: size, color: .black)).size()
            return CGRect(origin: p, size: sz)
        case let .number(_, c, r):
            return CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        }
    }

    func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch kind {
        case let .arrow(a, b), let .line(a, b):
            return p.distance(toSegment: a, b) <= width + tolerance
        case let .rect(r):
            let outer = r.insetBy(dx: -tolerance - width, dy: -tolerance - width)
            let inner = r.insetBy(dx: tolerance + width, dy: tolerance + width)
            return outer.contains(p) && !(inner.width > 0 && inner.height > 0 && inner.contains(p))
        case let .ellipse(r):
            return r.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        case let .pen(ps), let .marker(ps):
            let reach = (kind.isMarker ? width * 1.5 : width) + tolerance
            return zip(ps, ps.dropFirst()).contains { p.distance(toSegment: $0, $1) <= reach }
                || (ps.count == 1 && p.distance(to: ps[0]) <= reach)
        case .text, .number, .mosaic:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }

    func translated(dx: CGFloat, dy: CGFloat) -> Annotation {
        var copy = self
        let t = { (p: CGPoint) in CGPoint(x: p.x + dx, y: p.y + dy) }
        switch kind {
        case let .arrow(a, b): copy.kind = .arrow(t(a), t(b))
        case let .line(a, b): copy.kind = .line(t(a), t(b))
        case let .rect(r): copy.kind = .rect(r.offsetBy(dx: dx, dy: dy))
        case let .ellipse(r): copy.kind = .ellipse(r.offsetBy(dx: dx, dy: dy))
        case let .mosaic(r): copy.kind = .mosaic(r.offsetBy(dx: dx, dy: dy))
        case let .pen(ps): copy.kind = .pen(ps.map(t))
        case let .marker(ps): copy.kind = .marker(ps.map(t))
        case let .text(s, p, size): copy.kind = .text(s, t(p), fontSize: size)
        case let .number(n, c, r): copy.kind = .number(n, t(c), radius: r)
        }
        return copy
    }

    static func textAttributes(size: CGFloat, color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color]
    }
}

extension Annotation.Kind {
    var isMarker: Bool {
        if case .marker = self { return true }
        return false
    }
}

extension CGRect {
    init(points: [CGPoint]) {
        guard let first = points.first else { self = .null; return }
        var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); minY = min(minY, p.y)
            maxX = max(maxX, p.x); maxY = max(maxY, p.y)
        }
        self.init(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}

extension CGPoint {
    func distance(to p: CGPoint) -> CGFloat {
        hypot(x - p.x, y - p.y)
    }

    func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return distance(to: a) }
        let t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / len2))
        return distance(to: CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }
}
