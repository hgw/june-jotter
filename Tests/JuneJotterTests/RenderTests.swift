import AppKit
import Testing
@testable import JuneJotter

func makeImage(width: Int, height: Int, fill: NSColor) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(fill.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

/// 左上を原点とした画素の色を読む
func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
    let rep = NSBitmapImageRep(cgImage: image)
    let c = rep.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    return (UInt8(c.redComponent * 255), UInt8(c.greenComponent * 255), UInt8(c.blueComponent * 255))
}

@MainActor
struct RenderTests {
    @Test func 四角は上下を取り違えずに焼き込まれる() throws {
        let base = makeImage(width: 100, height: 100, fill: .white)
        let rect = Annotation(kind: .rect(CGRect(x: 10, y: 10, width: 30, height: 20)), color: "#FF0000", width: 4)
        let out = try #require(AnnotationRenderer.render(
            base: base, annotations: [rect], crop: CGRect(x: 0, y: 0, width: 100, height: 100), pixellated: nil))
        // 上辺は y = 10 にある。下から数えた位置に描かれていないこと
        let top = pixel(out, 25, 10)
        #expect(top.r > 200 && top.g < 80 && top.b < 80)
        let bottom = pixel(out, 25, 90)
        #expect(bottom.r > 245 && bottom.g > 245 && bottom.b > 245)
    }

    @Test func 切り抜くと大きさが変わる() throws {
        let base = makeImage(width: 100, height: 80, fill: .white)
        let out = try #require(AnnotationRenderer.render(
            base: base, annotations: [], crop: CGRect(x: 10, y: 20, width: 50, height: 30), pixellated: nil))
        #expect(out.width == 50)
        #expect(out.height == 30)
    }

    @Test func モザイクは範囲の中だけを変える() throws {
        let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0..<64 {
            ctx.setFillColor(i % 2 == 0 ? NSColor.black.cgColor : NSColor.white.cgColor)
            ctx.fill(CGRect(x: i, y: 0, width: 1, height: 64))
        }
        let base = ctx.makeImage()!
        let pix = try #require(AnnotationRenderer.pixellate(base, blockSize: 16))
        let mosaic = Annotation(kind: .mosaic(CGRect(x: 0, y: 0, width: 32, height: 64)), color: "#000000", width: 0)
        let out = try #require(AnnotationRenderer.render(
            base: base, annotations: [mosaic], crop: CGRect(x: 0, y: 0, width: 64, height: 64), pixellated: pix))
        #expect(pixel(out, 0, 5) == pixel(out, 1, 5))
        #expect(pixel(out, 40, 5) != pixel(out, 41, 5))
    }

    /// 白と黒のうち、コントラストが高いほうを番号の文字色にする
    @Test func 番号の文字色は地の色で決まる() {
        #expect(HexColor.color("#FFCC00").isLight)
        #expect(HexColor.color("#007AFF").isLight)
        #expect(!HexColor.color("#000000").isLight)
        #expect(!HexColor.color("#5856D6").isLight)
    }
}
