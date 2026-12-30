import AppKit
import Foundation
import SwiftUI

struct PocketPrefsSnapshot: Equatable, Decodable, Sendable {
    var ok: Bool = true
    var pocketSync: Bool = true
    var pocketDest: String = "~/Movies/Pocket"
    var pocketAutoEject: Int = 60
    var pocketAutoCopy: Bool = false
    var pocketAutoDelete: Bool = false
    var importedCount: Int = 0
    var error: String? = nil

    enum CodingKeys: String, CodingKey {
        case ok, pocketSync, pocketDest, pocketAutoEject, pocketAutoCopy, pocketAutoDelete, importedCount, error
    }

    init(
        ok: Bool = true,
        pocketSync: Bool = true,
        pocketDest: String = "~/Movies/Pocket",
        pocketAutoEject: Int = 60,
        pocketAutoCopy: Bool = false,
        pocketAutoDelete: Bool = false,
        importedCount: Int = 0,
        error: String? = nil
    ) {
        self.ok = ok
        self.pocketSync = pocketSync
        self.pocketDest = pocketDest
        self.pocketAutoEject = pocketAutoEject
        self.pocketAutoCopy = pocketAutoCopy
        self.pocketAutoDelete = pocketAutoDelete
        self.importedCount = importedCount
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        pocketSync = try c.decodeIfPresent(Bool.self, forKey: .pocketSync) ?? true
        pocketDest = try c.decodeIfPresent(String.self, forKey: .pocketDest) ?? "~/Movies/Pocket"
        pocketAutoEject = try c.decodeIfPresent(Int.self, forKey: .pocketAutoEject) ?? 60
        pocketAutoCopy = try c.decodeIfPresent(Bool.self, forKey: .pocketAutoCopy) ?? false
        pocketAutoDelete = try c.decodeIfPresent(Bool.self, forKey: .pocketAutoDelete) ?? false
        importedCount = try c.decodeIfPresent(Int.self, forKey: .importedCount) ?? 0
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}

@MainActor
final class PocketSettingsStore: ObservableObject {
    @Published var snapshot = PocketPrefsSnapshot()
    @Published private(set) var resetting = false
    @Published private(set) var errorMessage: String? = nil

    private let scriptPath: String
    private let statePath: String
    private let plistPath: String
    private let pythonPath = "/opt/homebrew/bin/python3"
    private let hsPath = "/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"
    private var writeChain: Task<Void, Never>?
    private var latestRevision = 0

    init(scriptPath: String? = nil, statePath: String? = nil, plistPath: String? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.scriptPath = scriptPath ?? "\(home)/Projects/hammerspoon-config/tools/pocket/sync.py"
        self.statePath = statePath ?? "\(home)/Projects/hammerspoon-config/.state/pocket4-sync.json"
        self.plistPath = plistPath ?? "\(home)/Library/Preferences/org.hammerspoon.Hammerspoon.plist"
        if FileManager.default.fileExists(atPath: self.scriptPath) {
            self.snapshot = Self.readLocalSnapshot(plistPath: self.plistPath, statePath: self.statePath)
        }
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: scriptPath)
    }

    func load() {
        guard isAvailable else { return }
        let local = Self.readLocalSnapshot(plistPath: plistPath, statePath: statePath)
        snapshot = local
        errorMessage = nil
    }

    func setAutoNotify(_ enabled: Bool) {
        guard snapshot.pocketSync != enabled else { return }
        snapshot.pocketSync = enabled
        enqueueWrite(patch: "pocketSync=\(enabled ? "true" : "false")", refreshMonitor: false)
    }

    func setAutoEject(_ seconds: Int) {
        guard snapshot.pocketAutoEject != seconds else { return }
        snapshot.pocketAutoEject = seconds
        enqueueWrite(patch: "pocketAutoEject=\(seconds)", refreshMonitor: false)
    }

    func setAutoCopy(_ enabled: Bool) {
        guard snapshot.pocketAutoCopy != enabled else { return }
        snapshot.pocketAutoCopy = enabled
        enqueueWrite(patch: "pocketAutoCopy=\(enabled ? "true" : "false")", refreshMonitor: false)
    }

    func setAutoDelete(_ enabled: Bool) {
        guard snapshot.pocketAutoDelete != enabled else { return }
        snapshot.pocketAutoDelete = enabled
        enqueueWrite(patch: "pocketAutoDelete=\(enabled ? "true" : "false")", refreshMonitor: false)
    }

    func chooseDirectory(prompt: String) {
        let panel = NSOpenPanel()
        panel.prompt = prompt
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        let expanded = (snapshot.pocketDest as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded) {
            panel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let chosen = Self.collapseHome(url.path)
        snapshot.pocketDest = chosen
        let normalized = (chosen.isEmpty || chosen == "~/Movies/Pocket") ? "" : chosen
        enqueueWrite(patch: "pocketDest=\(Self.luaQuote(normalized))", refreshMonitor: true)
    }

    func openDirectory() {
        let raw = snapshot.pocketDest.isEmpty ? "~/Movies/Pocket" : snapshot.pocketDest
        let expanded = (raw as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    func resetLedger() {
        guard isAvailable, !resetting else { return }
        resetting = true
        errorMessage = nil
        let py = pythonPath
        let args = ["-B", scriptPath, "reset", "--state", statePath]
        Task {
            _ = await Self.execText(executable: py, arguments: args)
            resetting = false
            snapshot.importedCount = Self.readImportedCount(statePath: statePath)
            PocketMonitor.shared.refresh()
        }
    }

    private func enqueueWrite(patch: String, refreshMonitor: Bool) {
        guard isAvailable else { return }
        latestRevision += 1
        let revision = latestRevision
        let previous = writeChain
        let hs = hsPath
        let expr = "print(updatePocketPrefs and updatePocketPrefs({\(patch)}) and 'OK' or 'FAIL')"
        writeChain = Task {
            await previous?.value
            let (exitCode, out) = await Self.execText(executable: hs, arguments: ["-c", expr])
            let ok = exitCode == 0 && (out?.contains("OK") ?? false)
            if !ok {
                if revision == latestRevision {
                    errorMessage = "未能写入 Hammerspoon 配置，请确认 Hammerspoon 正在运行"
                    snapshot = Self.readLocalSnapshot(plistPath: plistPath, statePath: statePath)
                }
            } else if revision == latestRevision {
                errorMessage = nil
                if refreshMonitor {
                    PocketMonitor.shared.refresh()
                }
            }
        }
    }

    private static func readLocalSnapshot(plistPath: String, statePath: String) -> PocketPrefsSnapshot {
        var result = PocketPrefsSnapshot()
        let prefs: [String: Any]?
        if let cfPrefs = CFPreferencesCopyAppValue("airCenter.v1" as CFString, "org.hammerspoon.Hammerspoon" as CFString) as? [String: Any],
           plistPath.hasSuffix("/org.hammerspoon.Hammerspoon.plist") {
            prefs = cfPrefs
        } else if let data = FileManager.default.contents(atPath: plistPath),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            prefs = plist["airCenter.v1"] as? [String: Any]
        } else {
            prefs = nil
        }
        if let prefs {
            if let sync = prefs["pocketSync"] as? Bool { result.pocketSync = sync }
            if let dest = prefs["pocketDest"] as? String {
                let trimmed = dest.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { result.pocketDest = collapseHome((trimmed as NSString).expandingTildeInPath) }
            }
            if let eject = prefs["pocketAutoEject"] as? Int, [0, 1, 30, 60, 180, 300].contains(eject) {
                result.pocketAutoEject = eject
            }
            if let autoCopy = prefs["pocketAutoCopy"] as? Bool { result.pocketAutoCopy = autoCopy }
            if let autoDelete = prefs["pocketAutoDelete"] as? Bool { result.pocketAutoDelete = autoDelete }
        }
        result.importedCount = readImportedCount(statePath: statePath)
        return result
    }

    private static func readImportedCount(statePath: String) -> Int {
        guard let data = FileManager.default.contents(atPath: statePath),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let imported = json["imported"] as? [String: Any] else {
            return 0
        }
        return imported.count
    }

    private static func luaQuote(_ value: String) -> String {
        var escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
        escaped = escaped.replacingOccurrences(of: "\"", with: "\\\"")
        escaped = escaped.replacingOccurrences(of: "\n", with: "\\n")
        escaped = escaped.replacingOccurrences(of: "\r", with: "\\r")
        return "\"\(escaped)\""
    }

    private static func collapseHome(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let trimmed = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        if trimmed == home { return "~" }
        if trimmed.hasPrefix(home + "/") {
            return "~" + trimmed.dropFirst(home.count)
        }
        return trimmed
    }

    private nonisolated static func execText(executable: String, arguments: [String]) async -> (Int32, String?) {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let outPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = Pipe()
            do {
                try process.run()
            } catch {
                return (-1, nil)
            }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(data: data, encoding: .utf8))
        }.value
    }
}

private enum PocketAutoEjectOption: Int, Identifiable, CaseIterable {
    case off = 0
    case immediate = 1
    case s30 = 30
    case m1 = 60
    case m3 = 180
    case m5 = 300

    var id: Int { rawValue }
}

struct PocketSettings: View {
    @EnvironmentObject private var l: Localization
    @StateObject private var store = PocketSettingsStore()
    @State private var confirmAutoDelete = false

    private func ejectLabel(_ seconds: Int) -> String {
        switch seconds {
        case 0: return l.string(.pocketAutoEjectOff)
        case 1: return l.string(.pocketAutoEjectImmediate)
        case 30: return l.string(.pocketAutoEject30s)
        case 60: return l.string(.pocketAutoEject1m)
        case 180: return l.string(.pocketAutoEject3m)
        case 300: return l.string(.pocketAutoEject5m)
        default: return "\(seconds)s"
        }
    }

    var body: some View {
        SettingsPage {
            SettingsGroup(l.string(.pocketSettingsAutomationGroup)) {
                SettingsToggleRow(
                    symbol: "arrow.down.circle.fill",
                    tint: .green,
                    title: l.string(.pocketSettingsAutoCopy),
                    subtitle: l.string(.pocketSettingsAutoCopyDesc),
                    isOn: Binding(
                        get: { store.snapshot.pocketAutoCopy },
                        set: { store.setAutoCopy($0) }
                    )
                )
                .disabled(!store.isAvailable)

                SettingsDivider()

                SettingsToggleRow(
                    symbol: "trash.circle.fill",
                    tint: store.snapshot.pocketAutoDelete && store.snapshot.pocketAutoCopy ? .orange : .secondary,
                    title: l.string(.pocketSettingsAutoDelete),
                    subtitle: l.string(.pocketSettingsAutoDeleteDesc),
                    isOn: Binding(
                        get: { store.snapshot.pocketAutoDelete },
                        set: { newValue in
                            if newValue {
                                confirmAutoDelete = true
                            } else {
                                store.setAutoDelete(false)
                            }
                        }
                    )
                )
                .disabled(!store.isAvailable || !store.snapshot.pocketAutoCopy)

                SettingsDivider()

                SettingsMenuRow(
                    symbol: "eject.fill",
                    tint: .teal,
                    title: l.string(.pocketSettingsAutoEject),
                    subtitle: l.string(.pocketSettingsAutoEjectDesc),
                    selection: Binding(
                        get: { PocketAutoEjectOption(rawValue: store.snapshot.pocketAutoEject) ?? .m1 },
                        set: { store.setAutoEject($0.rawValue) }
                    ),
                    options: PocketAutoEjectOption.allCases,
                    label: { ejectLabel($0.rawValue) }
                )
                .disabled(!store.isAvailable)

                if let err = store.errorMessage, !err.isEmpty {
                    SettingsDivider()
                    SettingsHintRow(text: err)
                        .foregroundStyle(.orange)
                }
            }

            SettingsGroup(l.string(.pocketSettingsConnectionGroup)) {
                SettingsToggleRow(
                    symbol: "bell.badge.fill",
                    tint: .blue,
                    title: l.string(.pocketSettingsAutoNotify),
                    subtitle: store.snapshot.pocketAutoCopy
                        ? l.string(.pocketSettingsAutoNotifyMuted)
                        : l.string(.pocketSettingsAutoNotifyDesc),
                    isOn: Binding(
                        get: { store.snapshot.pocketSync },
                        set: { store.setAutoNotify($0) }
                    )
                )
                .disabled(!store.isAvailable)
            }

            SettingsGroup(l.string(.pocketSettingsLedgerGroup)) {
                SettingsRow(
                    "folder.fill",
                    tint: .orange,
                    title: l.string(.pocketSettingsDest),
                    subtitle: store.snapshot.pocketDest
                ) {
                    Button(l.string(.pocketSettingsChooseDir)) {
                        store.chooseDirectory(prompt: l.string(.pocketSettingsChooseDir))
                    }
                    .disabled(!store.isAvailable)

                    Button(l.string(.pocketOpenFolder)) {
                        store.openDirectory()
                    }
                }

                SettingsDivider()

                SettingsRow(
                    "clock.arrow.circlepath",
                    tint: .secondary,
                    title: l.string(.pocketSettingsLedgerTitle),
                    subtitle: String(format: l.string(.pocketSettingsLedgerCount), store.snapshot.importedCount)
                ) {
                    Button(l.string(.pocketSettingsResetLedger)) {
                        store.resetLedger()
                    }
                    .disabled(!store.isAvailable || store.resetting || store.snapshot.importedCount == 0)
                }

                SettingsDivider()
                SettingsHintRow(text: l.string(.pocketSettingsHint))
            }
        }
        .onAppear { store.load() }
        .alert(l.string(.pocketSettingsAutoDeleteConfirmTitle), isPresented: $confirmAutoDelete) {
            Button(l.string(.pocketCleanCancel), role: .cancel) {}
            Button(l.string(.pocketSettingsAutoDeleteConfirmAction), role: .destructive) {
                store.setAutoDelete(true)
            }
        } message: {
            Text(l.string(.pocketSettingsAutoDeleteConfirmBody))
        }
    }
}
