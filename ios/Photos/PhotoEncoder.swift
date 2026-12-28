import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PhotoError: LocalizedError {
    case tooLarge, unreadable

    var errorDescription: String? {
        switch self {
        case .tooLarge: return "Each photo must be 30 MB or smaller."
        case .unreadable: return "Couldn’t read this image. Try another photo."
        }
    }
}

// Process one item at a time outside the UI actor. Keep the capture time used
// for sorting on Phoenix, without copying GPS or other EXIF into the upload.
enum PhotoEncoder {
    static let byteLimit = 30_000_000

    static func jpeg(_ data: Data) async throws -> Data {
        guard data.count <= byteLimit else { throw PhotoError.tooLarge }
        return try autoreleasepool {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096,
            ]
            let out = NSMutableData()
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw PhotoError.unreadable }
            var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.94]
            if let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let exif = meta[kCGImagePropertyExifDictionary] as? [CFString: Any],
                let date = exif[kCGImagePropertyExifDateTimeOriginal] as? String
            {
                props[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: date]
            }
            CGImageDestinationAddImage(dest, image, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw PhotoError.unreadable }
            guard out.length <= byteLimit else { throw PhotoError.tooLarge }
            return out as Data
        }
    }
}
