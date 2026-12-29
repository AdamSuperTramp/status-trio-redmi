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

    private static let syncStartedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketSyncStarted")
    private static let syncFinishedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketSyncFinished")
    private static let pocketChangedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketChanged")

    private func postDistributed(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: "com.lingsmbp.StatusTrio.dev.redmiair",
            userInfo: nil,
            deliverImmediately: true
        )
    }

    func sync() {
        guard !syncing, dcimMounted, scriptAvailable else { return }
        activeTask?.cancel()
        readingNow = false
        syncing = true
        errorMessage = nil
        postDistributed(Self.syncStartedNotification)
        let args = ["-B", scriptPath, "sync", "--volume", volumePath, "--dest", "auto", "--state", statePath]
        let py = pythonPath
        activeTask = Task {
            let output = await Self.runProcess(executable: py, arguments: args)
            syncing = false
            postDistributed(Self.syncFinishedNotification)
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

struct Pocket4Glyph: View {
    let active: Bool
    let syncing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        Canvas { ctx, size in
            let color: Color = active || syncing ? .accentColor : .secondary
            let midX = size.width / 2

            // Top gimbal camera head
            let headRect = CGRect(x: midX - 5.5, y: 1.0, width: 11.0, height: 7.4)
            let headPath = Path(roundedRect: headRect, cornerRadius: 2.2, style: .continuous)
            ctx.fill(headPath, with: .color(color))

            // Lens cutout
            let lensRect = CGRect(x: midX - 2.1, y: 2.6, width: 4.2, height: 4.2)
            ctx.blendMode = .destinationOut
            ctx.fill(Path(ellipseIn: lensRect), with: .color(.black))
            ctx.blendMode = .normal
            let pupilRect = CGRect(x: midX - 0.9, y: 3.8, width: 1.8, height: 1.8)
            ctx.fill(Path(ellipseIn: pupilRect), with: .color(color))

            // Gimbal neck
            let neckRect = CGRect(x: midX - 1.6, y: 8.2, width: 3.2, height: 1.9)
            ctx.fill(Path(neckRect), with: .color(color))

            // Handheld grip body
            let gripRect = CGRect(x: midX - 3.8, y: 9.8, width: 7.6, height: 9.2)
            let gripPath = Path(roundedRect: gripRect, cornerRadius: 2.0, style: .continuous)
            ctx.fill(gripPath, with: .color(color))

            // Small screen / joystick detail cutout
            ctx.blendMode = .destinationOut
            let screenRect = CGRect(x: midX - 2.2, y: 11.3, width: 4.4, height: 2.6)
            ctx.fill(Path(roundedRect: screenRect, cornerRadius: 0.7, style: .continuous), with: .color(.black))
            let btnRect = CGRect(x: midX - 0.85, y: 15.1, width: 1.7, height: 1.7)
            ctx.fill(Path(ellipseIn: btnRect), with: .color(.black))
        }
        .compositingGroup()
        .frame(width: 18, height: 20)
        .opacity(syncing && pulse ? 0.52 : 1.0)
        .onChange(of: syncing) { isSyncing in
            guard isSyncing, !reduceMotion else {
                pulse = false
                return
            }
            withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onAppear {
            guard syncing, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

private struct PocketActionButtonStyle: ButtonStyle {
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let phase = PanelSurfaceButtonStyle.Phase.resolve(
            enabled: enabled,
            hovered: hovered,
            pressed: configuration.isPressed
        )
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let baseFill: Color = prominent
            ? Color.accentColor.opacity(phase == .pressed ? 0.34 : (phase == .hovered ? 0.26 : 0.18))
            : Color.primary.opacity(
                colorScheme == .dark
                    ? (phase == .pressed ? 0.22 : (phase == .hovered ? 0.16 : 0.10))
                    : (phase == .pressed ? 0.16 : (phase == .hovered ? 0.11 : 0.06))
            )
        let borderColor: Color = prominent
            ? Color.accentColor.opacity(phase == .pressed ? 0.85 : (phase == .hovered ? 0.65 : 0.42))
            : Color.primary.opacity(
                colorScheme == .dark
                    ? (phase == .pressed ? 0.34 : (phase == .hovered ? 0.26 : 0.16))
                    : (phase == .pressed ? 0.26 : (phase == .hovered ? 0.20 : 0.12))
            )

        configuration.label
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(prominent ? Color.primary : Color.primary.opacity(0.92))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(shape.fill(baseFill))
            .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.55)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: phase)
            .onHover { hovered = $0 }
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
            Pocket4Glyph(active: hasPending, syncing: monitor.syncing)
                .frame(width: 24, height: 24)
                .help("\(l.string(.pocketTitle)) · \(monitor.reading.dest)")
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
                .buttonStyle(PocketActionButtonStyle(prominent: true))
                .disabled(monitor.busy)
            } else {
                Button(l.string(.pocketOpenFolder)) {
                    monitor.openDest()
                }
                .buttonStyle(PocketActionButtonStyle(prominent: false))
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
