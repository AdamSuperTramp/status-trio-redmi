import AppKit
import Foundation
import SwiftUI

struct PocketPrefsSnapshot: Equatable, Decodable, Sendable {
    var ok: Bool = true
    var pocketSync: Bool = true
    var pocketDest: String = "~/Movies/Pocket"
    var pocketAutoEject: Int = 60
    var importedCount: Int = 0
    var error: String? = nil

    enum CodingKeys: String, CodingKey {
        case ok, pocketSync, pocketDest, pocketAutoEject, importedCount, error
    }

    init(
        ok: Bool = true,
        pocketSync: Bool = true,
        pocketDest: String = "~/Movies/Pocket",
        pocketAutoEject: Int = 60,
        importedCount: Int = 0,
        error: String? = nil
    ) {
        self.ok = ok
        self.pocketSync = pocketSync
        self.pocketDest = pocketDest
        self.pocketAutoEject = pocketAutoEject
        self.importedCount = importedCount
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        pocketSync = try c.decodeIfPresent(Bool.self, forKey: .pocketSync) ?? true
        pocketDest = try c.decodeIfPresent(String.self, forKey: .pocketDest) ?? "~/Movies/Pocket"
        pocketAutoEject = try c.decodeIfPresent(Int.self, forKey: .pocketAutoEject) ?? 60
        importedCount = try c.decodeIfPresent(Int.self, forKey: .importedCount) ?? 0
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}

@MainActor
final class PocketSettingsStore: ObservableObject {
    @Published var snapshot = PocketPrefsSnapshot()
    @Published private(set) var busy = false
    @Published private(set) var errorMessage: String? = nil

    private let scriptPath: String
    private let statePath: String
    private let pythonPath = "/opt/homebrew/bin/python3"

    init(scriptPath: String? = nil, statePath: String? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.scriptPath = scriptPath ?? "\(home)/Projects/hammerspoon-config/tools/pocket/sync.py"
        self.statePath = statePath ?? "\(home)/Projects/hammerspoon-config/.state/pocket4-sync.json"
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: scriptPath)
    }

    func load() {
        guard isAvailable else { return }
        run(["-B", scriptPath, "prefs", "--state", statePath])
    }

    func setAutoNotify(_ enabled: Bool) {
        snapshot.pocketSync = enabled
        run(["-B", scriptPath, "prefs", "--state", statePath, "--set-sync", enabled ? "1" : "0"])
    }

    func setAutoEject(_ seconds: Int) {
        snapshot.pocketAutoEject = seconds
        run(["-B", scriptPath, "prefs", "--state", statePath, "--set-auto-eject", "\(seconds)"])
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
        run(["-B", scriptPath, "prefs", "--state", statePath, "--set-dest", chosen])
    }

    func openDirectory() {
        let raw = snapshot.pocketDest.isEmpty ? "~/Movies/Pocket" : snapshot.pocketDest
        let expanded = (raw as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    func resetLedger() {
        guard isAvailable else { return }
        busy = true
        errorMessage = nil
        let py = pythonPath
        let args = ["-B", scriptPath, "reset", "--state", statePath]
        Task {
            _ = await Self.exec(executable: py, arguments: args)
            load()
            PocketMonitor.shared.refresh()
        }
    }

    private func run(_ args: [String]) {
        guard isAvailable else { return }
        busy = true
        errorMessage = nil
        let py = pythonPath
        Task {
            let data = await Self.exec(executable: py, arguments: args)
            busy = false
            if let data, let parsed = try? JSONDecoder().decode(PocketPrefsSnapshot.self, from: data) {
                snapshot = parsed
                errorMessage = parsed.error
                PocketMonitor.shared.refresh()
            }
        }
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

    private nonisolated static func exec(executable: String, arguments: [String]) async -> Data? {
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
                return nil
            }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return data
        }.value
    }
}

struct PocketSettings: View {
    @EnvironmentObject private var l: Localization
    @StateObject private var store = PocketSettingsStore()

    private static let ejectChoices = [0, 1, 30, 60, 180, 300]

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
            SettingsGroup(l.string(.pocketTitle)) {
                SettingsToggleRow(
                    symbol: "bell.badge.fill",
                    tint: .blue,
                    title: l.string(.pocketSettingsAutoNotify),
                    subtitle: l.string(.pocketSettingsAutoNotifyDesc),
                    isOn: Binding(
                        get: { store.snapshot.pocketSync },
                        set: { store.setAutoNotify($0) }
                    )
                )
                .disabled(!store.isAvailable || store.busy)

                SettingsDivider()

                SettingsRow(
                    "folder.fill",
                    tint: .orange,
                    title: l.string(.pocketSettingsDest),
                    subtitle: store.snapshot.pocketDest
                ) {
                    Button(l.string(.pocketSettingsChooseDir)) {
                        store.chooseDirectory(prompt: l.string(.pocketSettingsChooseDir))
                    }
                    .disabled(!store.isAvailable || store.busy)

                    Button(l.string(.pocketOpenFolder)) {
                        store.openDirectory()
                    }
                }

                SettingsDivider()

                SettingsRow(
                    "eject.fill",
                    tint: .teal,
                    title: l.string(.pocketSettingsAutoEject),
                    subtitle: l.string(.pocketSettingsAutoEjectDesc)
                ) {
                    Picker("", selection: Binding(
                        get: { store.snapshot.pocketAutoEject },
                        set: { store.setAutoEject($0) }
                    )) {
                        ForEach(Self.ejectChoices, id: \.self) { seconds in
                            Text(ejectLabel(seconds)).tag(seconds)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: SettingsMetrics.menuPickerWidth)
                    .disabled(!store.isAvailable || store.busy)
                }

                if let err = store.errorMessage, !err.isEmpty {
                    SettingsDivider()
                    SettingsHintRow(text: err)
                        .foregroundStyle(.orange)
                }
            }

            SettingsGroup(l.string(.pocketSettingsLedgerGroup)) {
                SettingsRow(
                    "clock.arrow.circlepath",
                    tint: .secondary,
                    title: l.string(.pocketSettingsLedgerTitle),
                    subtitle: String(format: l.string(.pocketSettingsLedgerCount), store.snapshot.importedCount)
                ) {
                    Button(l.string(.pocketSettingsResetLedger)) {
                        store.resetLedger()
                    }
                    .disabled(!store.isAvailable || store.busy || store.snapshot.importedCount == 0)
                }
                SettingsDivider()
                SettingsHintRow(text: l.string(.pocketSettingsHint))
            }
        }
        .onAppear { store.load() }
    }
}
