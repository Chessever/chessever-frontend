import CoreGraphics
import Foundation
import ImageIO
import libwebp

/// A downloaded picture, made no larger than `pixels` on its longer side while it
/// is decoded; nil when it is no picture.
public func photo(_ data: Data, pixels: Int) -> CGImage? {
    guard data.count > 12, data.count < 8_000_000 else { return nil }
    return data.prefix(4) == Data("RIFF".utf8) && data.dropFirst(8).prefix(4) == Data("WEBP".utf8) ? webp(data, pixels) : system(data, pixels)
}

private func system(_ data: Data, _ pixels: Int) -> CGImage? {
    CGImageSourceCreateWithData(data as CFData, nil).flatMap {
        CGImageSourceCreateThumbnailAtIndex($0, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    }
}

private func webp(_ data: Data, _ pixels: Int) -> CGImage? {
    var config = WebPDecoderConfig()
    guard WebPInitDecoderConfig(&config) == 1 else { return nil }
    return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> CGImage? in
        let bytes = raw.bindMemory(to: UInt8.self)
        guard WebPGetFeatures(bytes.baseAddress, bytes.count, &config.input) == VP8_STATUS_OK, config.input.width > 0, config.input.height > 0 else { return nil }
        let share = min(1, Double(pixels) / Double(max(config.input.width, config.input.height)))
        let width = max(1, Int(Double(config.input.width) * share)), height = max(1, Int(Double(config.input.height) * share))
        (config.options.use_scaling, config.options.scaled_width, config.options.scaled_height) = (1, Int32(width), Int32(height))
        config.output.colorspace = MODE_rgbA
        defer { WebPFreeDecBuffer(&config.output) }
        guard WebPDecode(bytes.baseAddress, bytes.count, &config) == VP8_STATUS_OK, let pixels = config.output.u.RGBA.rgba else { return nil }
        let stride = Int(config.output.u.RGBA.stride)
        return CGDataProvider(data: Data(bytes: pixels, count: stride * height) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}
