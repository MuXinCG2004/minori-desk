import AppKit
import ImageIO
import UniformTypeIdentifiers

enum GIFPreview {
    private static let width = 270
    private static let step: TimeInterval = 0.05

    private struct Sample {
        let image: CGImage
        var delay: TimeInterval
    }

    static func render(_ art: PetArt, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write("实乃理-读书", duration: BookTurn.duration, to: directory, select: art.restFrame)
        let transition = PetArt.deskTransitionDuration
        try write("实乃理-专注", duration: transition + 9, to: directory) { time in
            if time < transition { return art.workStartFrame(at: time) }
            return art.studyFrame(at: time - transition)
        }
        try write("实乃理-休息", duration: transition + BookTurn.duration, to: directory) { time in
            if time < transition { return art.breakStartFrame(at: time) }
            return art.restFrame(at: time - transition)
        }
        let teaStart = 1.2
        let teaEnd = teaStart + PetArt.restTeaDuration
        try write("实乃理-读书间隙喝茶", duration: teaEnd + 1.4, to: directory) { time in
            if time < teaStart { return art.restFrame(at: time) }
            if time < teaEnd { return art.restTeaFrame(at: time - teaStart) }
            return art.restFrame(at: time - teaEnd)
        }

        let actions: [(String, Motion)] = [
            ("实乃理-挥手", .wave), ("实乃理-写日记", .practice), ("实乃理-喝花茶", .tea),
            ("实乃理-打盹", .nap), ("实乃理-加油", .cheer), ("实乃理-伸懒腰", .stretch)
        ]
        for (name, motion) in actions {
            try write(name, duration: art.duration(of: motion) + 0.52, to: directory) { time in
                art.frame(for: motion, at: time)
            }
        }
    }

    private static func write(
        _ name: String, duration: TimeInterval, to directory: URL, select: (TimeInterval) -> ArtFrame
    ) throws {
        var samples: [Sample] = []
        for index in 0..<Int((duration / step).rounded(.up)) {
            let time = Double(index) * step
            let delay = min(step, duration - time)
            guard delay >= 0.005 else { continue }
            let image = select(time).image
            if samples.last?.image === image {
                samples[samples.count - 1].delay += delay
            } else {
                samples.append(Sample(image: image, delay: delay))
            }
        }

        let encoded = NSMutableData()
        guard let gif = CGImageDestinationCreateWithData(
            encoded, UTType.gif.identifier as CFString, samples.count, nil
        ) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationSetProperties(gif, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)

        for sample in samples {
            let height = Int((Double(sample.image.height) * Double(width) / Double(sample.image.width)).rounded())
            let painter = PixelPainter.canvas(width: width, height: height)
            painter.draw(sample.image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = painter.ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(gif, scaled, [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: sample.delay,
                    kCGImagePropertyGIFUnclampedDelayTime: sample.delay
                ]
            ] as CFDictionary)
        }
        guard CGImageDestinationFinalize(gif) else { throw CocoaError(.fileWriteUnknown) }
        let file = directory.appendingPathComponent(name).appendingPathExtension("gif")
        try restoreBackgroundAfterFrames(encoded as Data).write(to: file, options: .atomic)
    }

    // ImageIO omits disposal. Clearing the previous cel lets moving alpha edges appear cleanly.
    private static func restoreBackgroundAfterFrames(_ encoded: Data) throws -> Data {
        var bytes = Array(encoded)
        let invalid = CocoaError(.fileWriteUnknown)
        guard bytes.count >= 13, bytes.starts(with: [71, 73, 70]) else { throw invalid }

        func colorTableBytes(_ packed: UInt8) -> Int {
            packed & 0x80 == 0 ? 0 : 3 * (2 << Int(packed & 7))
        }

        var index = 13 + colorTableBytes(bytes[10])

        func skipSubBlocks() throws {
            while index < bytes.count {
                let size = Int(bytes[index])
                index += 1
                if size == 0 { return }
                index += size
            }
            throw invalid
        }

        while index < bytes.count {
            let tag = bytes[index]
            index += 1
            switch tag {
            case 0x21:
                guard index < bytes.count else { throw invalid }
                let label = bytes[index]
                index += 1
                if label == 0xF9 {
                    guard index + 5 < bytes.count, bytes[index] == 4 else { throw invalid }
                    bytes[index + 1] = (bytes[index + 1] & ~0x1C) | 0x08
                }
                try skipSubBlocks()
            case 0x2C:
                guard index + 8 < bytes.count else { throw invalid }
                index += 9 + colorTableBytes(bytes[index + 8])
                guard index < bytes.count else { throw invalid }
                index += 1  // LZW minimum code size
                try skipSubBlocks()
            case 0x3B:
                return Data(bytes)
            default:
                throw invalid
            }
        }
        throw invalid
    }
}
