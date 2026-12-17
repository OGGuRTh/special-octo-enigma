import AirliftFFI
import Darwin
import SwiftUI

extension UIImage {
    private static let smartCropCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        return cache
    }()

    static func smartCroppedImage(named name: String) -> UIImage? {
        let key = name as NSString
        if let cached = smartCropCache.object(forKey: key) {
            return cached
        }
        guard let image = UIImage(named: name),
              let cropped = smartCroppedImage(from: image) else { return nil }
        smartCropCache.setObject(cropped, forKey: key)
        return cropped
    }

    static func smartCroppedImage(from image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return image }
        let width = cg.width
        let height = cg.height

        let colorSpace = cg.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        guard let data = ctx.data else { return image }
        let ptr = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        func isRowVisible(_ y: Int) -> Bool {
            for x in 0..<width {
                let alpha = ptr[(y * width + x) * 4 + 3]
                if alpha > 10 { return true }
            }
            return false
        }

        func isColVisible(_ x: Int) -> Bool {
            for y in 0..<height {
                let alpha = ptr[(y * width + x) * 4 + 3]
                if alpha > 10 { return true }
            }
            return false
        }

        var minY = 0
        while minY < height && !isRowVisible(minY) { minY += 1 }
        var maxY = height - 1
        while maxY > minY && !isRowVisible(maxY) { maxY -= 1 }

        var minX = 0
        while minX < width && !isColVisible(minX) { minX += 1 }
        var maxX = width - 1
        while maxX > minX && !isColVisible(maxX) { maxX -= 1 }

        guard minY <= maxY && minX <= maxX else { return image }

        let cropRect = CGRect(x: CGFloat(minX), y: CGFloat(minY), width: CGFloat(maxX - minX + 1), height: CGFloat(maxY - minY + 1))

        if let croppedCG = cg.cropping(to: cropRect) {
            return UIImage(cgImage: croppedCG, scale: image.scale, orientation: image.imageOrientation)
        }
        return image
    }
}
