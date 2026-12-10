import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Preview {
    static func render(_ art: PetArt, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeIcon(art.icon(), to: directory.appendingPathComponent("Pet.icns"))

        try drawScene(art.restFrame(at: 0), line: Dialogue.restReading.text, scale: 3,
                      to: directory.appendingPathComponent("实乃理-休息.png"))
        try drawScene(art.studyFrame(at: 0), line: Dialogue.focusStart.text, scale: 3,
                      to: directory.appendingPathComponent("实乃理-专注.png"))
    }

    private static func drawScene(
        _ sprite: ArtFrame, line: String, scale: Int, to file: URL
    ) throws {
        let p = PixelPainter.canvas(width: PetArt.width * scale, height: PetArt.height * scale)
        p.ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let graphics = NSGraphicsContext(cgContext: p.ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        PetView.draw(sprite, line: line, in: p.ctx)
        NSGraphicsContext.restoreGraphicsState()

        let png = try encodePNG(p.ctx.makeImage()!)
        try png.write(to: file)
    }

    private static func resize(_ image: CGImage, side: Int) -> CGImage {
        let p = PixelPainter.canvas(width: side, height: side)
        p.ctx.interpolationQuality = side < image.width ? .high : .none
        p.ctx.translateBy(x: 0, y: CGFloat(side))
        p.ctx.scaleBy(x: 1, y: -1)
        p.ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return p.ctx.makeImage()!
    }

    private static func encodePNG(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    // ICNS stores each icon representation as a PNG in a size-specific chunk.
    private static func writeIcon(_ image: CGImage, to file: URL) throws {
        func chunk(_ kind: String, _ bytes: Data) -> Data {
            var size = UInt32(bytes.count + 8).bigEndian
            var result = Data(kind.utf8)
            withUnsafeBytes(of: &size) { result.append(contentsOf: $0) }
            result.append(bytes)
            return result
        }

        var images = Data()
        for (kind, side) in [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
                             ("ic08", 256), ("ic09", 512), ("ic10", 1024)] {
            images.append(chunk(kind, try encodePNG(resize(image, side: side))))
        }
        try chunk("icns", images).write(to: file)
    }
}
