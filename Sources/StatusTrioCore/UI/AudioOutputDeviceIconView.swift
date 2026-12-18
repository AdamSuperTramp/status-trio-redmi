import SwiftUI

struct AudioOutputDeviceIconView: View {
    let source: IconSymbolSource
    var glyphSize: CGFloat = 13

    /// Product artwork used a larger 19 pt box in the device rows. Keep that
    /// optical size now that the shared resolver returns `.primitive` too.
    private var renderedSize: CGFloat {
        if case .primitive = source { return max(glyphSize, 19) }
        return glyphSize
    }

    var body: some View {
        PanelSymbolView(source: source, size: renderedSize, weight: .regular)
            .frame(width: renderedSize, height: renderedSize)
    }
}
