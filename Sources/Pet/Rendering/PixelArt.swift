import AppKit
import ImageIO

enum Motion: Int, CaseIterable {
    case idle, wave, practice, tea, nap, cheer, stretch

    var title: String {
        switch self {
        case .idle: return "安静陪伴"
        case .wave: return "挥挥手"
        case .practice: return "写练习日记"
        case .tea: return "喝花茶"
        case .nap: return "打个盹"
        case .cheer: return "给你加油"
        case .stretch: return "伸个懒腰"
        }
    }
}

enum PetPart {
    case scenery, character, notebook, tea
}

struct PixelPainter {
    let ctx: CGContext

    func rect(_ rgb: UInt32, _ x: Int, _ y: Int, _ w: Int, _ h: Int, alpha: CGFloat = 1) {
        ctx.setFillColor(Self.color(rgb, alpha: alpha))
        ctx.fill(CGRect(x: x, y: y, width: w, height: h))
    }

    func poly(_ rgb: UInt32, _ coordinates: [Int]) {
        let points = stride(from: 0, to: coordinates.count, by: 2).map {
            CGPoint(x: coordinates[$0], y: coordinates[$0 + 1])
        }
        ctx.setFillColor(Self.color(rgb))
        ctx.addLines(between: points)
        ctx.closePath()
        ctx.fillPath()
    }

    static func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(
            red: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255,
            alpha: alpha
        )
    }

    static func canvas(width: Int, height: Int, scale: Int = 1) -> PixelPainter {
        let context = CGContext(
            data: nil, width: width * scale, height: height * scale, bitsPerComponent: 8,
            bytesPerRow: width * scale * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.translateBy(x: 0, y: CGFloat(height * scale))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        context.setShouldAntialias(false)
        return PixelPainter(ctx: context)
    }

    func draw(_ image: CGImage, in frame: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: frame.minX, y: frame.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(origin: .zero, size: frame.size))
        ctx.restoreGState()
    }

    func sparkle(_ x: Int, _ y: Int, radius: Int, alpha: CGFloat) {
        guard radius > 0 else { return }
        rect(0xffbd72, x, y - radius, 1, 2 * radius + 1, alpha: alpha)
        rect(0xffdba0, x - radius + 1, y, 2 * radius - 1, 1, alpha: alpha)
        rect(0xfff5d2, x, y, 1, 1, alpha: alpha)
        if radius >= 3 { rect(0xffdba0, x, y - 1, 1, 3, alpha: alpha) }
    }

    func flower(_ x: Int, _ y: Int, petals: UInt32, center: UInt32) {
        rect(petals, x - 1, y - 4, 3, 9)
        rect(petals, x - 4, y - 1, 9, 3)
        rect(petals, x - 3, y - 3, 7, 7)
        rect(center, x - 1, y - 1, 3, 3)
    }
}

struct ArtFrame {
    let image: CGImage
    private let alpha: [UInt8]

    init(image: CGImage) {
        self.image = image
        let width = PetArt.width
        let height = PetArt.height
        let mask = PixelPainter.canvas(width: width, height: height)
        mask.draw(image, in: PetArt.drawingBounds)
        let pixels = mask.ctx.data!.assumingMemoryBound(to: UInt8.self)
        alpha = (0..<(width * height)).map { pixels[$0 * 4 + 3] }
    }

    func isSolid(at point: CGPoint) -> Bool {
        guard point.x >= 0, point.y >= 0,
              point.x < CGFloat(PetArt.width), point.y < CGFloat(PetArt.height) else { return false }
        return alpha[Int(point.y) * PetArt.width + Int(point.x)] > 96
    }
}

final class PetArt {
    static let width = 144
    static let height = 128
    static let designSize = CGSize(width: width, height: height)
    static let drawingBounds = CGRect(x: 3, y: 27, width: 138, height: 97)
    static let deskTransitionDuration = DeskActivity.duration
    static let restTeaDuration = DeskActivity.teaDuration

    let still: ArtFrame
    private let readingPose: ArtFrame
    private let blink: [ArtFrame]
    private let bookTurn: BookTurn
    private let deskActivity: DeskActivity
    private let keyframes: [Motion: [ArtFrame]]
    private lazy var idleBreathing = QuietCels(still, depth: 4.2)
    private lazy var napping = QuietCels(keyframes[.nap]![2], depth: 2.4)
    private let wave: [(frame: Int, ticks: Int)] = [
        (0, 4), (1, 4), (2, 4), (3, 5), (4, 4), (5, 5), (6, 4),
        (4, 4), (5, 5), (6, 4), (7, 4), (8, 4), (9, 4), (0, 8)
    ]
    private let nap: [(frame: Int, ticks: Int)] = [
        (0, 5), (1, 10), (2, 13), (3, 86), (4, 14), (1, 9), (0, 8)
    ]
    private let cheer: [(frame: Int, ticks: Int)] = [
        (0, 4), (1, 4), (2, 4), (3, 4), (4, 5), (5, 5), (6, 12), (7, 5), (8, 4), (9, 4), (0, 8)
    ]
    private let stretch: [(frame: Int, ticks: Int)] = [
        (0, 4), (1, 6), (2, 7), (3, 8), (4, 23), (3, 7), (2, 7), (5, 7), (0, 8)
    ]

    func duration(of motion: Motion) -> TimeInterval {
        switch motion {
        case .tea: return Self.restTeaDuration
        case .practice: return DeskActivity.diaryDuration
        default: return Double(timeline(for: motion).reduce(0) { $0 + $1.ticks }) / 30
        }
    }

    private func timeline(for motion: Motion) -> [(frame: Int, ticks: Int)] {
        switch motion {
        case .wave: return wave
        case .nap: return nap
        case .cheer: return cheer
        case .stretch: return stretch
        case .idle, .practice, .tea: return []
        }
    }

    init(resources: URL) throws {
        func image(_ name: String) throws -> CGImage {
            try Self.load(resources.appendingPathComponent("\(name).png"))
        }
        let base = try image("idle")
        let scenery = SpriteCel(base)
        still = ArtFrame(image: base)
        blink = [0.8, 2.6].map { ArtFrame(image: scenery.blinking($0)) }
        let reader = try image("rest-read")
        let readingScenery = SpriteCel(reader)
        let seated = ArtFrame(image: reader)
        readingPose = seated
        var masks: [SpriteCel.Stabilization: [Double]] = [:]
        func readingFrame(_ name: String, holdsHeadAbove headLimit: Int? = 191,
                          locksBook: Bool = false, locksCup: Bool = true,
                          reachesOverWindow: Bool = false, registration: CGPoint = .zero) throws -> ArtFrame {
            let pose = try SpriteCel(image(name))
            let options = SpriteCel.Stabilization(reachesOverWindow: reachesOverWindow, headLimit: headLimit,
                                                 locksBook: locksBook, locksCup: locksCup)
            let weights = masks[options] ?? readingScenery.stabilizationWeights(options)
            masks[options] = weights
            return ArtFrame(image: pose.stabilized(using: readingScenery, weights: weights,
                                                  registration: registration))
        }
        let reading = try [seated, readingFrame("rest-gaze", holdsHeadAbove: nil, locksBook: true),
                           readingFrame("rest-blink", holdsHeadAbove: nil, locksBook: true)]
        let turns = try (1...9).map { try readingFrame("book-turn-\($0)") }
        bookTurn = BookTurn(frames: reading + turns)
        let work = try (1...9).map { try readingFrame("desk-work-\($0)") }
        let breakTea = try (1...5).map {
            try readingFrame("book-tea-\($0)", holdsHeadAbove: 137, locksBook: true, locksCup: false)
        }
        deskActivity = DeskActivity(book: seated, work: work, tea: breakTea)
        let files: [Motion: [String]] = [
            .wave: (1...9).map { "book-wave-\($0)" },
            .nap: (1...4).map { "book-nap-\($0)" },
            .cheer: (1...9).map { "book-cheer-\($0)" },
            .stretch: (1...5).map { "book-stretch-\($0)" }
        ]
        keyframes = try Dictionary(uniqueKeysWithValues: files.map { motion, names in
            let occludes = motion == .wave || motion == .stretch
            return (motion, try names.enumerated().map { index, name in
                let registration = motion == .stretch && index == 1 ? CGPoint(x: 0, y: 14) : .zero
                return try readingFrame(name, holdsHeadAbove: nil, locksBook: true,
                                        reachesOverWindow: occludes, registration: registration)
            })
        })
    }

    private static func load(_ file: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: file])
        }
        return image
    }

    func frame(for motion: Motion, at time: TimeInterval) -> ArtFrame {
        if motion == .tea { return deskActivity.teaFrame(at: time) }
        if motion == .practice { return deskActivity.diaryFrame(at: time) }
        guard let frames = keyframes[motion] else { return readingPose }
        var ticks = Int(time * 30)
        for step in timeline(for: motion) {
            if ticks < step.ticks {
                if motion == .nap && step.frame == 3 {
                    return napping.frame(at: Double(ticks) / 30, period: 2.85)
                }
                return step.frame == 0 ? readingPose : frames[step.frame - 1]
            }
            ticks -= step.ticks
        }
        return readingPose
    }

    func idleFrame(at time: TimeInterval) -> ArtFrame {
        let beat = max(0, time).truncatingRemainder(dividingBy: 6)
        switch beat {
        case 4.04..<4.10, 4.20..<4.26: return blink[0]
        case 4.10..<4.20: return blink[1]
        default: return idleBreathing.frame(at: beat, period: 4.16)
        }
    }

    func restFrame(at time: TimeInterval) -> ArtFrame {
        bookTurn.frame(at: time)
    }

    func studyFrame(at time: TimeInterval) -> ArtFrame {
        deskActivity.studyFrame(at: time)
    }

    func canLeaveStudy(at time: TimeInterval) -> Bool {
        deskActivity.canLeaveStudy(at: time)
    }

    func focusProgressDuringDiary(at time: TimeInterval) -> TimeInterval {
        deskActivity.focusProgressDuringDiary(at: time)
    }

    func workStartFrame(at time: TimeInterval) -> ArtFrame {
        deskActivity.workStartFrame(at: time)
    }

    func breakStartFrame(at time: TimeInterval) -> ArtFrame {
        deskActivity.breakStartFrame(at: time)
    }

    func restTeaFrame(at time: TimeInterval) -> ArtFrame {
        deskActivity.teaFrame(at: time)
    }

    func part(at point: CGPoint, frame: ArtFrame) -> PetPart? {
        guard frame.isSolid(at: point) else { return nil }
        switch (point.x, point.y) {
        case (111..<139, 102..<120): return .tea
        case (21..<50, 109..<121): return .notebook
        case (44..<111, 28..<117): return .character
        default: return .scenery
        }
    }

    func icon() -> CGImage {
        let p = PixelPainter.canvas(width: 512, height: 512)
        let image = still.image
        let region = CGRect(x: image.width * 33 / 100, y: 0,
                            width: image.width * 38 / 100, height: image.height * 59 / 100)
        if let portrait = image.cropping(to: region) {
            p.draw(portrait, in: CGRect(x: 15, y: 11, width: 482, height: 490))
        }
        return p.ctx.makeImage()!
    }
}
