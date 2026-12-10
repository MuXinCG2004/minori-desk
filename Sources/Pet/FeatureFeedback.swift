import AppKit

enum PetFeedback: CaseIterable {
    case todoOpened, todoAdded, todoCompleted, todoReopened
    case gpuOpened, gpuRefreshed
    case referenceCaptured, referenceOpened
    case stayAwakeEnabled, stayAwakeDisabled
    case focusHistory
    case noiseEnabled, noiseDisabled, noiseVolume

    var duration: TimeInterval {
        switch self {
        case .todoCompleted, .referenceCaptured: return 1.45
        case .gpuRefreshed, .focusHistory: return 1.35
        default: return 1.2
        }
    }

    /// Draws in the transparent space to the right of the pet, above the tea.
    func draw(on p: PixelPainter, elapsed: TimeInterval) {
        guard elapsed.isFinite, elapsed >= 0, elapsed < duration else { return }

        let rise = ease(elapsed / 0.20)
        let fade = 1 - ease((elapsed - duration + 0.31) / 0.31)
        let action = max(0, min(1, (elapsed - 0.08) / 0.67))
        let y = 58 - Int((4 * rise + 3 * (1 - fade)).rounded())

        guard rise * fade > 0 else { return }
        if self == .referenceCaptured {
            drawWindowGlints(on: p, elapsed: elapsed)
        }

        let ctx = p.ctx
        ctx.saveGState()
        ctx.setShouldAntialias(false)
        ctx.setAlpha(CGFloat(rise * fade))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.translateBy(x: 113, y: CGFloat(y))
        drawBadge(on: p)
        drawSymbol(on: p, action: action, elapsed: elapsed)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private var accent: UInt32 {
        switch self {
        case .todoCompleted, .todoAdded: return 0x57806d
        case .todoOpened, .todoReopened, .focusHistory: return 0x955a5e
        case .gpuOpened, .gpuRefreshed, .referenceOpened, .referenceCaptured: return 0x527d84
        case .stayAwakeEnabled, .noiseEnabled, .noiseVolume: return 0xa16441
        case .stayAwakeDisabled, .noiseDisabled: return 0x806973
        }
    }

    private func drawBadge(on p: PixelPainter) {
        p.poly(0x6c4440, [3,1, 22,1, 22,3, 24,3, 24,20, 22,20, 22,22,
                         3,22, 3,20, 1,20, 1,3, 3,3])
        p.poly(0xffead0, [4,2, 21,2, 21,4, 23,4, 23,19, 21,19, 21,21,
                         4,21, 4,19, 2,19, 2,4, 4,4])
        p.rect(0xfff8e7, 5, 3, 15, 1)
        p.rect(0xf0caa3, 5, 20, 15, 1)
    }

    private func drawSymbol(on p: PixelPainter, action: Double, elapsed: TimeInterval) {
        switch self {
        case .todoOpened, .todoAdded, .todoCompleted, .todoReopened:
            drawChecklist(on: p, action: action, elapsed: elapsed)
        case .gpuOpened, .gpuRefreshed:
            drawChart(on: p, action: action)
        case .referenceCaptured, .referenceOpened:
            drawReference(on: p, action: action, elapsed: elapsed)
        case .stayAwakeEnabled, .stayAwakeDisabled:
            drawLantern(on: p, action: action)
        case .focusHistory:
            drawHistory(on: p, action: action)
        case .noiseEnabled, .noiseDisabled, .noiseVolume:
            drawSpeaker(on: p, action: action)
        }
    }

    private func drawChecklist(on p: PixelPainter, action: Double, elapsed: TimeInterval) {
        switch self {
        case .todoCompleted:
            stroke([CGPoint(x: 6, y: 11), CGPoint(x: 10, y: 15), CGPoint(x: 19, y: 6)],
                   on: p, color: accent, progress: ease(action * 1.5), width: 2.4)
            let pop = sin(.pi * ease((elapsed - 0.35) / 0.65))
            if pop > 0 {
                p.sparkle(18, 16, radius: 2, alpha: CGFloat(pop))
                p.sparkle(6, 6, radius: 2, alpha: CGFloat(pop))
            }
        case .todoReopened:
            stroke([CGPoint(x: 18, y: 15), CGPoint(x: 15, y: 17), CGPoint(x: 10, y: 17),
                    CGPoint(x: 7, y: 14), CGPoint(x: 7, y: 10), CGPoint(x: 10, y: 7),
                    CGPoint(x: 16, y: 7)], on: p, color: accent, progress: ease(action * 1.55), width: 1.6)
            if action > 0.57 {
                p.poly(accent, [13,4, 18,7, 13,10])
            }
        default:
            p.rect(0xe4b590, 6, 5, 13, 14)
            p.rect(0xfff4df, 7, 6, 11, 12)
            for index in 0..<3 {
                let y = 8 + index * 3
                let reveal = ease(action * 2.0 - Double(index) * 0.40)
                if reveal > 0 {
                    p.rect(accent, 8, y, 1, 1, alpha: CGFloat(reveal))
                    p.rect(accent, 10, y, max(1, Int((6 * reveal).rounded())), 1, alpha: CGFloat(reveal))
                }
            }
            if self == .todoAdded {
                let plus = ease((action - 0.40) / 0.32)
                p.rect(0xfff4df, 16, 13, 6, 6, alpha: CGFloat(plus))
                p.rect(accent, 18, 13, 2, 6, alpha: CGFloat(plus))
                p.rect(accent, 16, 15, 6, 2, alpha: CGFloat(plus))
            }
        }
    }

    private func drawChart(on p: PixelPainter, action: Double) {
        p.rect(0xdab597, 5, 6, 1, 11)
        p.rect(0xdab597, 5, 17, 15, 1)
        let profile = self == .gpuRefreshed ? [13, 13, 9, 12, 5, 10, 8, 8] : [13, 13, 11, 13, 7, 11, 8, 8]
        let points = profile.enumerated().map { CGPoint(x: 6 + $0.offset * 2, y: $0.element) }
        stroke(points, on: p, color: accent, progress: ease(action * 1.28))
        if self == .gpuRefreshed {
            let sweep = 6 + Int((14 * action).rounded())
            p.rect(accent, sweep, 5, 1, 12, alpha: CGFloat(0.38 * (1 - action)))
        }
    }

    private func drawReference(on p: PixelPainter, action: Double, elapsed: TimeInterval) {
        if self == .referenceCaptured {
            let inset = Int((3 * (1 - ease(action * 2))).rounded())
            let left = 6 - inset
            let right = 18 + inset
            let top = 7 - inset
            let bottom = 16 + inset
            for (x, inward) in [(left, 1), (right, -1)] {
                for (y, vertical) in [(top, 1), (bottom, -1)] {
                    p.rect(accent, min(x, x + inward * 3), y, 4, 1)
                    p.rect(accent, x, min(y, y + vertical * 3), 1, 4)
                }
            }
            let snap = sin(.pi * ease((elapsed - 0.26) / 0.48))
            if snap > 0 { p.sparkle(12, 12, radius: 3, alpha: CGFloat(snap)) }
        } else {
            let height = max(2, Int((12 * ease(action * 1.7)).rounded()))
            let top = 11 - height / 2
            p.rect(accent, 5, top, 15, height)
            p.rect(0xc8dee0, 6, top + 1, 13, max(1, height - 2))
            if height > 7 {
                p.rect(accent, 12, top + 1, 1, height - 2)
                p.rect(accent, 6, top + height / 2, 13, 1)
                p.rect(0xfff2d3, 7, top + 2, 4, 1)
            }
        }
    }

    private func drawWindowGlints(on p: PixelPainter, elapsed: TimeInterval) {
        let flash = sin(.pi * ease((elapsed - 0.21) / 0.72))
        guard flash > 0.01 else { return }
        p.ctx.saveGState()
        p.ctx.setShouldAntialias(false)
        p.sparkle(16, 47, radius: 3, alpha: CGFloat(0.9 * flash))
        p.sparkle(43, 73, radius: 2, alpha: CGFloat(0.62 * flash))
        p.ctx.restoreGState()
    }

    private func drawLantern(on p: PixelPainter, action: Double) {
        let lit = self == .stayAwakeEnabled ? ease(action * 1.8) : 1 - ease(action * 1.8)
        p.rect(accent, 9, 5, 7, 2)
        p.rect(accent, 7, 7, 11, 10)
        p.rect(0xc6a997, 8, 8, 9, 8)
        p.rect(0xffd27d, 8, 8, 9, 8, alpha: CGFloat(lit))
        p.rect(0xffefbd, 11, 9, 3, 5, alpha: CGFloat(lit))
        p.rect(accent, 8, 17, 9, 1)
        if self == .stayAwakeEnabled {
            let glow = sin(.pi * min(1, action * 0.75))
            p.rect(0xd99248, 4, 10, 2, 1, alpha: CGFloat(glow))
            p.rect(0xd99248, 19, 10, 2, 1, alpha: CGFloat(glow))
            p.sparkle(19, 5, radius: 2, alpha: CGFloat(glow))
        } else {
            let ember = sin(.pi * action)
            p.rect(0xa48a8f, 19, 7 - Int((action * 3).rounded()), 2, 1, alpha: CGFloat(ember))
        }
    }

    private func drawHistory(on p: PixelPainter, action: Double) {
        p.poly(accent, [5,7, 11,7, 13,9, 15,7, 20,7, 20,17, 15,17, 13,19, 11,17, 5,17])
        p.poly(0xfff6de, [6,8, 11,8, 12,9, 12,17, 11,16, 6,16])
        p.poly(0xfff6de, [14,9, 15,8, 19,8, 19,16, 15,16, 14,17])
        let page = ease(action * 1.3)
        let edge = 18 - Int((10 * page).rounded())
        let bend = Int((3 * sin(.pi * page)).rounded())
        if page < 0.99 {
            p.poly(0xe5b692, [13,9, edge,8-bend, edge,16-bend, 13,17])
            p.poly(0xfff0d1, [13,9, edge,8-bend, edge,15-bend, 13,16])
        }
        if action > 0.64 {
            p.rect(accent, 7, 11, 4, 1)
            p.rect(accent, 7, 13, 3, 1)
            p.rect(accent, 15, 11, 3, 1)
            p.rect(accent, 15, 13, 4, 1)
        }
    }

    private func drawSpeaker(on p: PixelPainter, action: Double) {
        p.poly(accent, [5,10, 8,10, 11,7, 12,7, 12,17, 11,17, 8,14, 5,14])
        if self == .noiseDisabled {
            stroke([CGPoint(x: 15, y: 10), CGPoint(x: 19, y: 14)], on: p,
                   color: accent, progress: ease(action * 1.6))
            stroke([CGPoint(x: 19, y: 10), CGPoint(x: 15, y: 14)], on: p, color: accent,
                   progress: ease((action - 0.23) * 1.6))
        } else if self == .noiseVolume {
            for (index, height) in [4, 7, 11].enumerated() {
                let value = max(1, Int((Double(height) * ease(action * 1.8 - Double(index) * 0.22)).rounded()))
                p.rect(accent, 14 + index * 2, 17 - value, 1, value)
            }
        } else {
            for index in 0..<2 {
                let x = 14 + index * 3
                let radius = 2 + index * 2
                let wave = ease(action * 1.45 - Double(index) * 0.28)
                stroke([CGPoint(x: x, y: 12 - radius), CGPoint(x: x + 2, y: 11),
                        CGPoint(x: x + 2, y: 13), CGPoint(x: x, y: 12 + radius)],
                       on: p, color: accent, progress: wave)
            }
        }
    }

    private func stroke(
        _ points: [CGPoint], on p: PixelPainter, color: UInt32, progress: Double,
        width: CGFloat = 1.2
    ) {
        guard let start = points.first, points.count > 1, progress > 0 else { return }
        let end = min(Double(points.count - 1), progress * Double(points.count - 1))
        let index = Int(end)
        let ctx = p.ctx
        ctx.beginPath()
        ctx.move(to: start)
        for point in points.prefix(index + 1).dropFirst() { ctx.addLine(to: point) }
        if index + 1 < points.count {
            let a = points[index]
            let b = points[index + 1]
            let part = end - Double(index)
            ctx.addLine(to: CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part))
        }
        ctx.setStrokeColor(PixelPainter.color(color))
        ctx.setLineWidth(width)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }

    private func ease(_ value: Double) -> Double {
        let progress = max(0, min(1, value))
        return progress * progress * (3 - 2 * progress)
    }
}
