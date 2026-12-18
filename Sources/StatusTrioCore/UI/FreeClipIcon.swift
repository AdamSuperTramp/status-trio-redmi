import SwiftUI

enum FreeClipArtwork {
    static let url = Bundle.trioResources.url(forResource: "FreeClip2", withExtension: "svg")

    // Cache only immutable pixels for the renderer, which also runs off the main thread.
    static let mask: CGImage? = {
        guard let url, let image = NSImage(contentsOf: url) else { return nil }
        var bounds = CGRect(x: 0, y: 0, width: 144, height: 144)
        return image.cgImage(forProposedRect: &bounds, context: nil, hints: nil)
    }()
}

struct FreeClipIcon: View {
    private static let artwork = FreeClipArtwork.url
        .flatMap { NSImage(contentsOf: $0) }

    private let image: NSImage

    init?(matches: Bool) {
        guard matches, let image = Self.artwork else { return nil }
        self.image = image
    }

    var body: some View {
        Image(nsImage: image)
            .renderingMode(.template)
            .resizable()
            .frame(width: 19, height: 19)
            .accessibilityHidden(true)
    }
}
