import Foundation

enum AppMetadata {
    static let defaultName = "Status Trio"
    private static let nameKeys = ["CFBundleDisplayName", "CFBundleName"]
    private static let developmentCodenameKey = "STDevelopmentCodename"

    static var name: String {
        for key in nameKeys {
            if let value = validName(Bundle.main.object(forInfoDictionaryKey: key)) {
                return value
            }
        }
        return defaultName
    }

    static func name(from infoDictionary: [String: Any]) -> String {
        for key in nameKeys {
            if let value = validName(infoDictionary[key]) {
                return value
            }
        }
        return defaultName
    }

    static var developmentCodename: String? {
        developmentCodename(from: Bundle.main.infoDictionary ?? [:])
    }

    /// A development bundle carries `STDevelopmentCodename`; a release bundle
    /// must not (see AGENTS.md). Developer-only Settings rows key off this flag
    /// so a packaged release never offers them.
    static var isDevelopmentBuild: Bool {
        #if DEBUG
        isDevelopmentBuild(from: Bundle.main.infoDictionary ?? [:])
        #else
        false
        #endif
    }

    static func isDevelopmentBuild(from infoDictionary: [String: Any]) -> Bool {
        developmentCodename(from: infoDictionary) != nil
    }

    static func developmentCodename(from infoDictionary: [String: Any]) -> String? {
        validName(infoDictionary[developmentCodenameKey])
    }

    /// Whether this build bundled the privileged power helper.
    ///
    /// `build-app.sh` writes this from the `PRIVILEGED_HELPER` switch, so an
    /// App-Store-style build sets it false and the app hides the feature rather
    /// than offering a toggle that cannot work. Missing key reads as false.
    private static let includesPrivilegedHelperKey = "STIncludesPrivilegedHelper"

    static var includesPrivilegedHelper: Bool {
        includesPrivilegedHelper(from: Bundle.main.infoDictionary ?? [:])
    }

    static func includesPrivilegedHelper(from infoDictionary: [String: Any]) -> Bool {
        infoDictionary[includesPrivilegedHelperKey] as? Bool ?? false
    }

    private static func validName(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
    }

    static let repositoryDisplayName = "github.com/AdamSuperTramp/status-trio-redmi"
    static let repositoryURL = URL(string: "https://github.com/AdamSuperTramp/status-trio-redmi")!
    static var versionDisplayString: String {
        versionDisplayString(from: Bundle.main.infoDictionary ?? [:])
    }

    static func versionDisplayString(from infoDictionary: [String: Any]) -> String {
        let version = infoDictionary["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = infoDictionary["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    /// Just the marketing version, without the build number. The Settings
    /// sidebar shows this one short line so a long development codename can
    /// never wrap or truncate there; the About pane keeps the full identity.
    static var versionShortString: String {
        versionShortString(from: Bundle.main.infoDictionary ?? [:])
    }

    static func versionShortString(from infoDictionary: [String: Any]) -> String {
        infoDictionary["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
}
