import Foundation

extension Bundle {
    // Native SwiftPM probes the root of the .app. Prefer the signed Resources folder.
    static let trioResources: Bundle = {
        if let url = Bundle.main.url(forResource: "StatusTrio_StatusTrioCore", withExtension: "bundle"),
           let resources = Bundle(url: url) { return resources }
        return Bundle.module
    }()
}
