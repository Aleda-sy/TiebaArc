import SwiftUI
import UIKit
import XCTest
@testable import TiebaArc

final class P70EmojiAlignmentTests: XCTestCase {
    private struct VerticalBounds {
        let top: Int
        let bottom: Int

        var center: CGFloat { CGFloat(top + bottom) / 2 }
    }

    private struct RenderedLine {
        let reference: VerticalBounds
        let symbol: VerticalBounds
    }

    @MainActor
    func testBundledEmoticonMatchesNativeEmojiVerticalAlignment() throws {
        let scale: CGFloat = 3
        let manager = EmoticonManager.shared
        var measurements: [String: (native: CGFloat, bundled: CGFloat)] = [:]
        for pointSize in [13.0, 17.0, 20.0, 28.0] as [CGFloat] {
            let referenceAdvance = Int(ceil(NSString(string: "国").size(
                withAttributes: [.font: UIFont.systemFont(ofSize: pointSize)]
            ).width * scale))
            let system = try renderLine(scale: scale, referenceAdvance: referenceAdvance,
                                        pointSize: pointSize) {
                (Text("国") + Text("😔"))
                    .font(.system(size: pointSize))
                    .lineSpacing(4)
            }
            let native = try renderLine(scale: scale, referenceAdvance: referenceAdvance,
                                        pointSize: pointSize) {
                EmoticonText(text: "国😔", font: .system(size: pointSize),
                             pointSize: pointSize, parseHTML: false)
            }
            XCTAssertEqual(native.symbol.center - native.reference.center,
                           system.symbol.center - system.reference.center,
                           accuracy: 0.5,
                           "\(pointSize)pt 时原生 Emoji 必须保持系统标准排版")
            for id in ["image_emoticon1", "image_emoticon33", "image_emoticon48", "image_emoticon89"] {
                XCTAssertNotNil(manager.image(id: id, pointSize: pointSize),
                                "测试必须使用真实图片表情而不是文字占位符")
                let bundled = try renderLine(scale: scale, referenceAdvance: referenceAdvance,
                                             pointSize: pointSize) {
                    EmoticonText(text: "国\(id)", font: .system(size: pointSize),
                                 pointSize: pointSize, parseHTML: false)
                }
                measurements["\(id)@\(pointSize)pt"] = (
                    native.symbol.center - native.reference.center,
                    bundled.symbol.center - bundled.reference.center
                )
            }
        }

        for (sample, measurement) in measurements {
            XCTAssertEqual(measurement.bundled, measurement.native, accuracy: scale,
                           "\(sample) 时贴吧图片表情应与系统原生 Emoji 保持相同的垂直位置，"
                           + "原生=\(measurement.native)px，贴吧=\(measurement.bundled)px")
        }
    }

    @MainActor
    private func renderLine<Content: View>(scale: CGFloat, referenceAdvance: Int,
                                           pointSize: CGFloat,
                                           @ViewBuilder content: () -> Content) throws -> RenderedLine {
        let renderer = ImageRenderer(
            content: content()
                .frame(width: pointSize * 8, height: pointSize * 4, alignment: .topLeading)
        )
        renderer.scale = scale
        renderer.isOpaque = false
        let image = try XCTUnwrap(renderer.uiImage?.cgImage)
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { rawBuffer in
            guard let context = CGContext(
                data: rawBuffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw NSError(domain: "P70EmojiAlignmentTests", code: 1)
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        func bounds(in range: Range<Int>) throws -> VerticalBounds {
            var top = height
            var bottom = -1
            for y in 0..<height {
                for x in range where pixels[(y * width + x) * 4 + 3] > 16 {
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
            guard bottom >= top else {
                throw NSError(domain: "P70EmojiAlignmentTests", code: 2)
            }
            return VerticalBounds(top: top, bottom: bottom)
        }

        return RenderedLine(
            reference: try bounds(in: 0..<referenceAdvance),
            symbol: try bounds(in: referenceAdvance..<width)
        )
    }
}
