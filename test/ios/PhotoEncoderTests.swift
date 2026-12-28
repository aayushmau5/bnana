import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
enum PhotoEncoderTests {
    static func checkUploadMetadata() async throws {
        let bytes = NSMutableData()
        let target = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)!
        let context = CGContext(
            data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let date = "2026:06:21 15:02:00"
        let meta: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: date],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 1.0, kCGImagePropertyGPSLatitudeRef: "N",
            ],
        ]
        CGImageDestinationAddImage(target, context.makeImage()!, meta as CFDictionary)
        precondition(CGImageDestinationFinalize(target))
        func metadata(_ data: Data) -> [CFString: Any] {
            let src = CGImageSourceCreateWithData(data as CFData, nil)!
            return CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
        }
        precondition(metadata(bytes as Data)[kCGImagePropertyGPSDictionary] != nil)
        let encoded = try await PhotoEncoder.jpeg(bytes as Data)
        let output = metadata(encoded)
        precondition(output[kCGImagePropertyGPSDictionary] == nil)
        precondition(output[kCGImagePropertyPixelWidth] as? Int == 60)
        let exif = output[kCGImagePropertyExifDictionary] as? [CFString: Any]
        precondition(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == date)
    }

    static func main() async throws {
        try await checkUploadMetadata()
        print("Photo encoder checks passed.")
    }
}
