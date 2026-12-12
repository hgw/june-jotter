import AppKit
import CoreImage

/// 画像と図形を描く。画面の表示と書き出しの両方で使う
/// 渡す CGContext は、画像の画素を単位とし、左上を原点にしておく
enum AnnotationRenderer {
    static func drawImage(_ image: CGImage, in ctx: CGContext, clip: CGRect? = nil) {
        ctx.saveGState()
        if let clip { ctx.clip(to: clip) }
        let h = CGFloat(image.height)
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: h))
        ctx.restoreGState()
    }

    static func draw(_ a: Annotation, in ctx: CGContext, pixellated: CGImage?) {
        let color = HexColor.color(a.color)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(a.width)
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)

        switch a.kind {
        case let .line(p, q):
            ctx.strokeLineSegments(between: [p, q])

        case let .arrow(p, q):
            drawArrow(from: p, to: q, width: a.width, in: ctx)

        case let .rect(r):
            ctx.setLineJoin(.miter)
            ctx.stroke(r)

        case let .ellipse(r):
            ctx.strokeEllipse(in: r)

        case let .pen(ps):
            stroke(points: ps, in: ctx)

        case let .marker(ps):
            ctx.setAlpha(0.4)
            ctx.setBlendMode(.multiply)
            ctx.setLineWidth(a.width * 3)
            ctx.setLineCap(.square)
            stroke(points: ps, in: ctx)

        case let .text(s, p, size):
            withNSContext(ctx) {
                NSAttributedString(string: s, attributes: Annotation.textAttributes(size: size, color: color))
                    .draw(at: p)
            }

        case let .number(n, c, r):
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let label = NSAttributedString(string: "\(n)", attributes: [
                .font: NSFont.systemFont(ofSize: r * 1.1, weight: .bold),
                .foregroundColor: color.isLight ? NSColor.black : NSColor.white,
            ])
            let size = label.size()
            withNSContext(ctx) {
                label.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2))
            }

        case let .mosaic(r):
            if let pixellated { drawImage(pixellated, in: ctx, clip: r) }
        }
    }

    private static func stroke(points ps: [CGPoint], in ctx: CGContext) {
        guard let first = ps.first else { return }
        ctx.beginPath()
        ctx.move(to: first)
        if ps.count == 1 {
            ctx.addLine(to: first)
        } else {
            ps.dropFirst().forEach { ctx.addLine(to: $0) }
        }
        ctx.strokePath()
    }

    private static func drawArrow(from p: CGPoint, to q: CGPoint, width: CGFloat, in ctx: CGContext) {
        let angle = atan2(q.y - p.y, q.x - p.x)
        let headLength = max(width * 4, 12)
        let headAngle: CGFloat = .pi / 7
        let length = p.distance(to: q)
        // 線の先が頭からはみ出ないよう、頭の手前で止める
        let shaftEnd = length > headLength
            ? CGPoint(x: q.x - cos(angle) * headLength * 0.8, y: q.y - sin(angle) * headLength * 0.8)
            : p
        ctx.strokeLineSegments(between: [p, shaftEnd])
        ctx.beginPath()
        ctx.move(to: q)
        ctx.addLine(to: CGPoint(x: q.x - cos(angle - headAngle) * headLength,
                                y: q.y - sin(angle - headAngle) * headLength))
        ctx.addLine(to: CGPoint(x: q.x - cos(angle + headAngle) * headLength,
                                y: q.y - sin(angle + headAngle) * headLength))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func withNSContext(_ ctx: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// モザイク用に、画像全体を粗くしたものを作る
    static func pixellate(_ image: CGImage, blockSize: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(blockSize, forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext().createCGImage(output, from: input.extent)
    }

    /// 図形を焼き込み、切り抜いた画像を作る
    static func render(base: CGImage, annotations: [Annotation], crop: CGRect, pixellated: CGImage?) -> CGImage? {
        let w = base.width, h = base.height
        let space = base.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        drawImage(base, in: ctx)
        annotations.forEach { draw($0, in: ctx, pixellated: pixellated) }
        guard let full = ctx.makeImage() else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        let c = crop.intersection(bounds).integral
        if c == bounds || c.isEmpty { return full }
        return full.cropping(to: c)
    }
}

extension NSColor {
    /// 明るい色かどうか。番号の文字を黒にするか白にするかを決める
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
        // 白と黒のどちらとのコントラストが高いかで決める
        return (l + 0.05) / 0.05 > 1.05 / (l + 0.05)
    }
}
