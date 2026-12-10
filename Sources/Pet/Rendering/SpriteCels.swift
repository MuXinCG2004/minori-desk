import CoreGraphics
import Foundation

/// Holds a complete, upright RGBA cel. Texture and transparency outside a moving
/// region are copied from the source so the desktop scenery stays registered.
struct SpriteCel {
    struct Stabilization: Hashable {
        var reachesOverWindow = false
        var headLimit: Int? = 191
        var locksBook = false
        var locksCup = true
    }

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        .union(.byteOrder32Big)
    private let width: Int
    private let height: Int
    private var pixels: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: Self.colorSpace,
                                bitmapInfo: Self.bitmapInfo.rawValue)!
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let buffer = context.data!.assumingMemoryBound(to: UInt8.self)
        pixels = Array(UnsafeBufferPointer(start: buffer, count: 4 * width * height))
    }

    private var image: CGImage {
        CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: Self.colorSpace, bitmapInfo: Self.bitmapInfo,
                provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
                shouldInterpolate: true, intent: .defaultIntent)!
    }

    private static func eased(_ value: Double) -> Double {
        let n = min(1, max(0, value))
        return n * n * (3 - 2 * n)
    }

    func stabilizationWeights(_ options: Stabilization) -> [Double] {
        var weights = [Double](repeating: 0, count: width * height)
        for y in 0..<height {
            let desk = Self.eased(Double(y - 304) / 8)
            let head = options.headLimit.map { 1 - Self.eased(Double(y - $0) / 16) } ?? 0
            let bookDepth = options.locksBook ? Self.eased(Double(y - 269) / 9) : 0
            let cupDepth = options.locksCup ? Self.eased(Double(y - 222) / 14) : 0
            // Raised hands may cover the right pane. Leave room for the gesture there.
            let windowEdge = options.reachesOverWindow
                ? 113 + 22 * (1 - Self.eased(Double(y - 98) / 24))
                : 113 + 20 * (1 - Self.eased(Double(y - 170) / 20))
            let overPane = options.reachesOverWindow
                ? Self.eased(Double(y - 83) / 13) * (1 - Self.eased(Double(y - 174) / 22)) : 0
            let leftEdge = windowEdge - 21 * Self.eased(Double(y - 198) / 29)
            let cupEdge = 390 - 12 * Self.eased(Double(y - 290) / 12)
            for x in 0..<width {
                let left = (1 - Self.eased((Double(x) - leftEdge) / 14))
                    * (1 - Self.eased(Double(y - 280) / 11))
                    * (1 - overPane * Self.eased(Double(x - 61) / 14))
                let book = bookDepth * Self.eased(Double(x - 175) / 10)
                    * (1 - Self.eased(Double(x - 303) / 10))
                let cup = cupDepth * Self.eased((Double(x) - cupEdge) / 12)
                weights[y * width + x] = max(desk, left, head, book, cup)
            }
        }
        return weights
    }

    func stabilized(using scenery: SpriteCel, weights: [Double], registration: CGPoint = .zero) -> CGImage {
        precondition(width == scenery.width && height == scenery.height && weights.count == width * height)
        var result = registration == .zero ? self : warped(in: CGRect(x: 48, y: 0, width: 374, height: 298)) { x, y in
            // Register the complete cel through the upper body, tapering to the original desk level.
            let horizontal = Self.eased((x - 48) / 50) * (1 - Self.eased((x - 365) / 57))
            let amount = horizontal * (1 - Self.eased((y - 150) / 148))
            return (-registration.x * amount, -registration.y * amount)
        }
        for (index, weight) in weights.enumerated() where weight > 0 {
            let offset = index * 4
            for channel in offset..<(offset + 4) {
                result.pixels[channel] = Self.blend(result.pixels[channel], scenery.pixels[channel], weight)
            }
        }
        return result.image
    }

    func breathing(_ amount: Double, pen: Double = 0, penCenter: CGPoint = CGPoint(x: 166, y: 252)) -> CGImage {
        warped(in: CGRect(x: 128, y: 132, width: 268, height: 168)) { x, y in
            let body = Self.influence(x, 271, 125) * Self.influence(y, 218, 82)
            let hand = Self.influence(x, penCenter.x, 36) * Self.influence(y, penCenter.y, 32)
                * (1 - Self.eased((y - 288) / 11))
            return (pen * hand, amount * body + pen * hand * 0.32)
        }.image
    }

    func blinking(_ amount: Double) -> CGImage {
        warped(in: CGRect(x: 219, y: 86, width: 101, height: 50)) { x, y in
            let left = Self.influence(x, 242, 22) * Self.influence(y, 118, 16)
            let right = Self.influence(x, 293, 23) * Self.influence(y, 103, 16)
            return (0, amount * (left * (y - 118) + right * (y - 103)))
        }.image
    }

    private static func influence(_ value: Double, _ center: Double, _ radius: Double) -> Double {
        let distance = abs(value - center) / radius
        return 1 - eased(distance)
    }

    private func warped(
        in area: CGRect, displacement: (Double, Double) -> (Double, Double)
    ) -> SpriteCel {
        var result = self
        for y in Int(area.minY)..<Int(area.maxY) {
            for x in Int(area.minX)..<Int(area.maxX) {
                let (dx, dy) = displacement(Double(x), Double(y))
                if abs(dx) + abs(dy) < 0.03 { continue }
                let sourceX = Double(x) + dx
                let sourceY = Double(y) + dy
                let target = (y * width + x) * 4
                guard sourceX >= 0, sourceX < Double(width - 1),
                      sourceY >= 0, sourceY < Double(height - 1) else {
                    for channel in target..<(target + 4) { result.pixels[channel] = 0 }
                    continue
                }
                let left = Int(sourceX.rounded(.down))
                let top = Int(sourceY.rounded(.down))
                let wx = sourceX - Double(left)
                let wy = sourceY - Double(top)
                let upper = (top * width + left) * 4
                let lower = upper + width * 4
                for c in 0..<4 {
                    let a = Double(pixels[upper + c]) * (1 - wx) + Double(pixels[upper + c + 4]) * wx
                    let b = Double(pixels[lower + c]) * (1 - wx) + Double(pixels[lower + c + 4]) * wx
                    result.pixels[target + c] = UInt8((a * (1 - wy) + b * wy).rounded())
                }
            }
        }
        return result
    }

    private static func blend(_ first: UInt8, _ second: UInt8, _ amount: Double) -> UInt8 {
        UInt8((Double(first) * (1 - amount) + Double(second) * amount).rounded())
    }
}

final class QuietCels {
    private static let steps = 12
    private let base: ArtFrame
    private lazy var cel = SpriteCel(base.image)
    private let depth: Double
    private let penCenter: CGPoint?
    private var frames: [Int: ArtFrame] = [:]

    init(_ base: ArtFrame, depth: Double, penCenter: CGPoint? = nil) {
        self.base = base
        self.depth = depth
        self.penCenter = penCenter
    }

    func frame(at time: TimeInterval, period: TimeInterval) -> ArtFrame {
        let step = Self.step(at: time, period: period)
        if step == 0 { return base }
        if let frame = frames[step] { return frame }
        let amount = Double(step) / Double(Self.steps)
        let image: CGImage
        if let penCenter {
            image = cel.breathing(depth * amount, pen: 3.2 * amount, penCenter: penCenter)
        } else {
            image = cel.breathing(depth * amount)
        }
        let frame = ArtFrame(image: image)
        frames[step] = frame
        return frame
    }

    func isAtRest(at time: TimeInterval, period: TimeInterval) -> Bool {
        Self.step(at: time, period: period) == 0
    }

    private static func step(at time: TimeInterval, period: TimeInterval) -> Int {
        let phase = time.truncatingRemainder(dividingBy: period) / period
        let wave = (1 - cos(phase * 2 * .pi)) / 2
        return Int((wave * Double(steps)).rounded())
    }
}
