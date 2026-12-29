import AppKit
import Foundation
import SwiftUI

struct PocketSyncReading: Equatable, Decodable, Sendable {
    var mounted: Bool = false
    var dest: String = "~/Movies/Pocket"
    var pendingCount: Int = 0
    var pendingBytes: Int64 = 0
    var copied: Int? = nil
    var copiedBytes: Int64? = nil
    var canceled: Bool? = nil
    var error: String? = nil

    static let unmounted = PocketSyncReading()
}

@MainActor
final class PocketMonitor: ObservableObject {
    static let shared = PocketMonitor()

    @Published private(set) var reading: PocketSyncReading = .unmounted
    @Published private(set) var readingNow = false
    @Published private(set) var syncing = false
    @Published private(set) var errorMessage: String? = nil

    private let volumePath: String
    private let scriptPath: String
    private let statePath: String
    private let pythonPath = "/opt/homebrew/bin/python3"
    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?
    private var activeTask: Task<Void, Never>?

    init(
        volumePath: String = "/Volumes/Pocket4",
        scriptPath: String? = nil,
        statePath: String? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.volumePath = volumePath
        self.scriptPath = scriptPath ?? "\(home)/Projects/hammerspoon-config/tools/pocket/sync.py"
        self.statePath = statePath ?? "\(home)/Projects/hammerspoon-config/.state/pocket4-sync.json"
    }

    var busy: Bool { readingNow || syncing }

    var isVisible: Bool {
        reading.mounted || syncing
    }

    private var dcimMounted: Bool {
        FileManager.default.fileExists(atPath: "\(volumePath)/DCIM")
    }

    private var scriptAvailable: Bool {
        FileManager.default.fileExists(atPath: scriptPath)
    }

    func present(_ visible: Bool) {
        if visible {
            startWorkspaceObservers()
            checkMountAndRefresh()
        } else {
            stopWorkspaceObservers()
            if !syncing {
                activeTask?.cancel()
                activeTask = nil
                readingNow = false
            }
        }
    }

    func refresh() {
        guard !syncing else { return }
        guard dcimMounted, scriptAvailable else {
            reading = .unmounted
            errorMessage = nil
            return
        }
        activeTask?.cancel()
        readingNow = true
        errorMessage = nil
        let args = ["-B", scriptPath, "status", "--volume", volumePath, "--dest", "auto", "--state", statePath]
        let py = pythonPath
        activeTask = Task {
            let output = await Self.runProcess(executable: py, arguments: args)
            guard !Task.isCancelled else { return }
            readingNow = false
            if let parsed = Self.parseJSON(output) {
                reading = parsed
                errorMessage = parsed.error
            } else if !dcimMounted {
                reading = .unmounted
                errorMessage = nil
            } else {
                reading.mounted = true
            }
        }
    }

    func sync() {
        guard !syncing, dcimMounted, scriptAvailable else { return }
        activeTask?.cancel()
        readingNow = false
        syncing = true
        errorMessage = nil
        let args = ["-B", scriptPath, "sync", "--volume", volumePath, "--dest", "auto", "--state", statePath]
        let py = pythonPath
        activeTask = Task {
            let output = await Self.runProcess(executable: py, arguments: args)
            syncing = false
            if let parsed = Self.parseJSON(output) {
                reading = parsed
                errorMessage = parsed.error
            } else {
                refresh()
            }
        }
    }

    func openDest() {
        let raw = reading.dest.isEmpty ? "~/Movies/Pocket" : reading.dest
        let expanded = (raw as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    private func checkMountAndRefresh() {
        guard dcimMounted, scriptAvailable else {
            if !syncing {
                reading = .unmounted
                errorMessage = nil
            }
            return
        }
        if !reading.mounted {
            reading.mounted = true
        }
        refresh()
    }

    private func startWorkspaceObservers() {
        guard mountObserver == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        mountObserver = center.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.checkMountAndRefresh() }
        }
        unmountObserver = center.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.checkMountAndRefresh() }
        }
    }

    private func stopWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        if let mountObserver { center.removeObserver(mountObserver) }
        if let unmountObserver { center.removeObserver(unmountObserver) }
        mountObserver = nil
        unmountObserver = nil
    }

    nonisolated static func parseJSON(_ data: Data?) -> PocketSyncReading? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(PocketSyncReading.self, from: data)
    }

    nonisolated static func formatBytes(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        if value >= 1_073_741_824 {
            return String(format: "%.2f GB", value / 1_073_741_824)
        }
        if value >= 1_048_576 {
            return String(format: "%.1f MB", value / 1_048_576)
        }
        if value >= 1024 {
            return String(format: "%.0f KB", value / 1024)
        }
        return "\(max(0, bytes)) B"
    }

    private nonisolated static func runProcess(executable: String, arguments: [String]) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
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

struct PocketCard: View {
    @ObservedObject var monitor: PocketMonitor
    @EnvironmentObject private var l: Localization

    private var hasPending: Bool { monitor.reading.pendingCount > 0 }

    private var subtitleText: String {
        if monitor.syncing { return l.string(.pocketSyncing) }
        if let err = monitor.errorMessage, !err.isEmpty { return err }
        if hasPending {
            return String(
                format: l.string(.pocketPendingFormat),
                monitor.reading.pendingCount,
                PocketMonitor.formatBytes(monitor.reading.pendingBytes)
            )
        }
        return l.string(.pocketUpToDate)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "video.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hasPending ? Color.accentColor : Color.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(l.string(.pocketTitle))
                    .panelText(.name)
                    .lineLimit(1)
                Text(subtitleText)
                    .panelText(.note)
                    .foregroundStyle(monitor.errorMessage != nil ? Color.orange : Color.secondary)
                    .lineLimit(1)
                    .help(subtitleText)
            }

            Spacer(minLength: 6)

            if monitor.syncing {
                ProgressView()
                    .controlSize(.mini)
                    .accessibilityLabel(l.string(.pocketSyncing))
            } else if hasPending {
                Button(l.string(.pocketSyncNow)) {
                    monitor.sync()
                }
                .buttonStyle(PanelRowStyle(compact: true))
                .disabled(monitor.busy)
            } else {
                Button(l.string(.pocketOpenFolder)) {
                    monitor.openDest()
                }
                .buttonStyle(PanelRowStyle(compact: true))
            }

            Button { monitor.refresh() } label: {
                PanelActionGlyph(
                    systemName: "arrow.clockwise",
                    font: .caption,
                    size: PanelSummaryActionMetrics.hitTarget
                )
            }
            .panelGlyphFeedback()
            .help(l.string(.pocketRefresh))
            .disabled(monitor.busy)
        }
        .contextMenu {
            Button(l.string(.pocketOpenFolder)) { monitor.openDest() }
            Button(l.string(.pocketRefresh)) { monitor.refresh() }
        }
    }
}
