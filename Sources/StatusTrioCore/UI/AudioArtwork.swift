import AppKit
import CoreText

extension AudioCenterGlyph {
    @MainActor var artwork: NSImage? {
        switch self {
        case .flip6: AudioArtwork.flip6
        case .earClip: AudioArtwork.earClip
        case .dedaoOwl: AudioArtwork.dedaoOwl
        default: nil
        }
    }
}

enum DedaoOwlArtwork {
    static let url = Bundle.trioResources.url(forResource: "DedaoOwl", withExtension: "png")
    static let solidURL = Bundle.trioResources.url(forResource: "DedaoOwlSolid", withExtension: "png")

    static let mask: CGImage? = loadMask(from: url)
    static let solidMask: CGImage? = loadMask(from: solidURL) ?? mask

    private static func loadMask(from url: URL?) -> CGImage? {
        guard let url, let image = NSImage(contentsOf: url) else { return nil }
        var bounds = CGRect(x: 0, y: 0, width: 192, height: 192)
        return image.cgImage(forProposedRect: &bounds, context: nil, hints: nil)
    }
}

@MainActor
enum AudioArtwork {
    static let earClip = template(StatusIconRenderer.drawEarClip)
    static let dedaoOwl = template { context, center, height, tint in
        StatusIconRenderer.drawDedaoOwl(in: context, center: center, height: height, tint: tint, solid: false)
    }
    static let flip6 = template(StatusIconRenderer.drawFlip6)

    private static func template(_ draw: @escaping @Sendable (CGContext, CGPoint, CGFloat, CGColor) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(context, CGPoint(x: rect.midX, y: rect.midY), rect.height, .black)
            return true
        }
        image.isTemplate = true
        return image
    }
}

extension StatusIconRenderer {
    // Only the immutable copy escapes construction. CGMutablePath stays local.
    private struct Flip6Lettering: @unchecked Sendable {
        let path: CGPath
    }

    private static let flip6Lettering: Flip6Lettering? = {
        let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, 10, nil)
        var letters = Array("JBL".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: 3)
        guard CTFontGetGlyphsForCharacters(font, &letters, &glyphs, 3) else { return nil }
        let path = CGMutablePath()
        var x: CGFloat = 0
        for glyph in glyphs {
            guard let shape = CTFontCreatePathForGlyph(font, glyph, nil) else { return nil }
            let b = shape.boundingBoxOfPath
            path.addPath(shape, transform: .init(translationX: x - b.minX, y: 0))
            x += b.width + 0.8
        }
        let bounds = path.boundingBoxOfPath
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        // Core Text uses a bottom-left origin. Both render targets here use top-left.
        var transform = CGAffineTransform(translationX: -3.9, y: 0)
            .scaledBy(x: 11.6 / bounds.width, y: -6.5 / bounds.height)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        return path.copy(using: &transform).map { Flip6Lettering(path: $0) }
    }()

    // A horizontal grille with a slightly larger, recessed radiator on the right.
    static func drawFlip6(in context: CGContext, center: CGPoint, height: CGFloat, tint: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: height / 24, y: height / 24)
        context.setFillColor(tint)
        context.setStrokeColor(tint)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.move(to: CGPoint(x: -7, y: -5.8))
        context.addCurve(to: CGPoint(x: -7, y: 5.8), control1: CGPoint(x: -13.6, y: -5.4),
                         control2: CGPoint(x: -13.6, y: 5.4))
        context.addLine(to: CGPoint(x: 7, y: 6.6))
        context.addLine(to: CGPoint(x: 7, y: -6.6))
        context.fillPath()
        context.fillEllipse(in: CGRect(x: 2.2, y: -6.6, width: 9.6, height: 13.2))
        context.setBlendMode(.clear)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: CGRect(x: 4.1, y: -4.6, width: 5.8, height: 9.2))
        if let lettering = flip6Lettering {
            context.addPath(lettering.path)
            context.fillPath()
        }
        context.endTransparencyLayer()
    }
}
