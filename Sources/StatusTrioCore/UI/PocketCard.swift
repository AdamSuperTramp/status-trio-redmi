import AppKit
import Foundation
import SwiftUI

struct PocketSyncReading: Equatable, Decodable, Sendable {
    var mounted: Bool = false
    var syncing: Bool = false
    var dest: String = "~/Movies/Pocket"
    var pendingCount: Int = 0
    var pendingBytes: Int64 = 0
    var cleanableCount: Int = 0
    var cleanableBytes: Int64 = 0
    var copied: Int? = nil
    var copiedBytes: Int64? = nil
    var deletedMedia: Int? = nil
    var canceled: Bool? = nil
    var error: String? = nil

    static let unmounted = PocketSyncReading()

    enum CodingKeys: String, CodingKey {
        case mounted, syncing, dest, pendingCount, pendingBytes, cleanableCount, cleanableBytes
        case copied, copiedBytes, deletedMedia, canceled, error
    }

    init(
        mounted: Bool = false,
        syncing: Bool = false,
        dest: String = "~/Movies/Pocket",
        pendingCount: Int = 0,
        pendingBytes: Int64 = 0,
        cleanableCount: Int = 0,
        cleanableBytes: Int64 = 0,
        copied: Int? = nil,
        copiedBytes: Int64? = nil,
        deletedMedia: Int? = nil,
        canceled: Bool? = nil,
        error: String? = nil
    ) {
        self.mounted = mounted
        self.syncing = syncing
        self.dest = dest
        self.pendingCount = pendingCount
        self.pendingBytes = pendingBytes
        self.cleanableCount = cleanableCount
        self.cleanableBytes = cleanableBytes
        self.copied = copied
        self.copiedBytes = copiedBytes
        self.deletedMedia = deletedMedia
        self.canceled = canceled
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mounted = try c.decodeIfPresent(Bool.self, forKey: .mounted) ?? false
        syncing = try c.decodeIfPresent(Bool.self, forKey: .syncing) ?? false
        dest = try c.decodeIfPresent(String.self, forKey: .dest) ?? "~/Movies/Pocket"
        pendingCount = try c.decodeIfPresent(Int.self, forKey: .pendingCount) ?? 0
        pendingBytes = try c.decodeIfPresent(Int64.self, forKey: .pendingBytes) ?? 0
        cleanableCount = try c.decodeIfPresent(Int.self, forKey: .cleanableCount) ?? 0
        cleanableBytes = try c.decodeIfPresent(Int64.self, forKey: .cleanableBytes) ?? 0
        copied = try c.decodeIfPresent(Int.self, forKey: .copied)
        copiedBytes = try c.decodeIfPresent(Int64.self, forKey: .copiedBytes)
        deletedMedia = try c.decodeIfPresent(Int.self, forKey: .deletedMedia)
        canceled = try c.decodeIfPresent(Bool.self, forKey: .canceled)
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}

@MainActor
final class PocketMonitor: ObservableObject {
    static let shared = PocketMonitor()

    @Published private(set) var reading: PocketSyncReading = .unmounted
    @Published private(set) var readingNow = false
    @Published private(set) var syncing = false
    @Published private(set) var externalSyncing = false
    @Published private(set) var cleaning = false
    @Published private(set) var ejecting = false
    @Published private(set) var errorMessage: String? = nil

    private let volumePath: String
    private let scriptPath: String
    private let statePath: String
    private let pythonPath = "/opt/homebrew/bin/python3"
    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?
    private var hsSyncStartObserver: NSObjectProtocol?
    private var hsSyncFinishObserver: NSObjectProtocol?
    private var hsChangedObserver: NSObjectProtocol?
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

    var busy: Bool { readingNow || syncing || externalSyncing || cleaning || ejecting }

    var isVisible: Bool {
        reading.mounted || syncing || externalSyncing || cleaning || ejecting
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
            if !syncing && !cleaning {
                activeTask?.cancel()
                activeTask = nil
                readingNow = false
            }
        }
    }

    func refresh() {
        guard !syncing && !cleaning else { return }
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
                externalSyncing = parsed.syncing
                errorMessage = parsed.error
            } else if !dcimMounted {
                reading = .unmounted
                externalSyncing = false
                errorMessage = nil
            } else {
                reading.mounted = true
            }
        }
    }

    private static let hsSenderObject = "org.hammerspoon.Hammerspoon"
    private static let hsSyncStartedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.hsSyncStarted")
    private static let hsSyncFinishedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.hsSyncFinished")
    private static let syncStartedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketSyncStarted")
    private static let syncFinishedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketSyncFinished")
    private static let cleanStartedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketCleanStarted")
    private static let cleanFinishedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketCleanFinished")
    private static let ejectedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketEjected")
    private static let pocketChangedNotification = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketChanged")

    private func postDistributed(_ name: Notification.Name, userInfo: [AnyHashable: Any]? = nil) {
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: "com.lingsmbp.StatusTrio.dev.redmiair",
            userInfo: userInfo,
            deliverImmediately: true
        )
    }

    func sync() {
        guard !syncing && !externalSyncing && !cleaning, dcimMounted, scriptAvailable else { return }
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
            if let parsed = Self.parseJSON(output) {
                reading = parsed
                externalSyncing = parsed.syncing
                errorMessage = parsed.error
                var info: [String: Any] = [
                    "copied": parsed.copied ?? 0,
                    "copiedBytes": parsed.copiedBytes ?? 0,
                    "canceled": parsed.canceled ?? false,
                ]
                if let err = parsed.error, !err.isEmpty { info["error"] = err }
                postDistributed(Self.syncFinishedNotification, userInfo: info)
            } else {
                postDistributed(Self.syncFinishedNotification)
                refresh()
            }
        }
    }

    func clean() {
        guard !syncing && !externalSyncing && !cleaning && !ejecting, dcimMounted, scriptAvailable else { return }
        activeTask?.cancel()
        readingNow = false
        cleaning = true
        errorMessage = nil
        postDistributed(Self.cleanStartedNotification)
        let args = ["-B", scriptPath, "clean", "--volume", volumePath, "--dest", "auto", "--state", statePath]
        let py = pythonPath
        activeTask = Task {
            let output = await Self.runProcess(executable: py, arguments: args)
            cleaning = false
            if let parsed = Self.parseJSON(output) {
                reading = parsed
                externalSyncing = parsed.syncing
                errorMessage = parsed.error
                var info: [String: Any] = ["deletedMedia": parsed.deletedMedia ?? 0]
                if let err = parsed.error, !err.isEmpty { info["error"] = err }
                postDistributed(Self.cleanFinishedNotification, userInfo: info)
            } else {
                postDistributed(Self.cleanFinishedNotification)
                refresh()
            }
        }
    }

    func eject(localization l: Localization) {
        guard !busy, dcimMounted else { return }
        activeTask?.cancel()
        readingNow = false
        ejecting = true
        errorMessage = nil
        let vol = volumePath
        let failMessage = l.string(.pocketEjectFailed)
        activeTask = Task {
            let ok = await Self.runExitStatus(executable: "/usr/sbin/diskutil", arguments: ["eject", vol])
            ejecting = false
            if ok {
                reading = .unmounted
                errorMessage = nil
                postDistributed(Self.ejectedNotification)
            } else {
                errorMessage = failMessage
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
        let dnc = DistributedNotificationCenter.default()
        hsSyncStartObserver = dnc.addObserver(
            forName: Self.hsSyncStartedNotification,
            object: Self.hsSenderObject,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.externalSyncing = true
                self?.errorMessage = nil
            }
        }
        hsSyncFinishObserver = dnc.addObserver(
            forName: Self.hsSyncFinishedNotification,
            object: Self.hsSenderObject,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.externalSyncing = false
                self?.refresh()
            }
        }
        hsChangedObserver = dnc.addObserver(
            forName: Self.pocketChangedNotification,
            object: Self.hsSenderObject,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.checkMountAndRefresh()
            }
        }
    }

    private func stopWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        if let mountObserver { center.removeObserver(mountObserver) }
        if let unmountObserver { center.removeObserver(unmountObserver) }
        mountObserver = nil
        unmountObserver = nil
        let dnc = DistributedNotificationCenter.default()
        if let hsSyncStartObserver { dnc.removeObserver(hsSyncStartObserver) }
        if let hsSyncFinishObserver { dnc.removeObserver(hsSyncFinishObserver) }
        if let hsChangedObserver { dnc.removeObserver(hsChangedObserver) }
        hsSyncStartObserver = nil
        hsSyncFinishObserver = nil
        hsChangedObserver = nil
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

    private nonisolated static func runExitStatus(executable: String, arguments: [String]) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            do {
                try process.run()
            } catch {
                return false
            }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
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
    enum Tone { case accent, neutral, destructive }
    let tone: Tone
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private func palette(for phase: PanelSurfaceButtonStyle.Phase) -> (fill: Color, border: Color, text: Color) {
        switch tone {
        case .accent:
            return (
                Color.accentColor.opacity(phase == .pressed ? 0.34 : (phase == .hovered ? 0.26 : 0.18)),
                Color.accentColor.opacity(phase == .pressed ? 0.85 : (phase == .hovered ? 0.65 : 0.42)),
                Color.primary
            )
        case .destructive:
            return (
                Color.red.opacity(phase == .pressed ? 0.38 : (phase == .hovered ? 0.28 : 0.20)),
                Color.red.opacity(phase == .pressed ? 0.85 : (phase == .hovered ? 0.65 : 0.45)),
                Color.red
            )
        case .neutral:
            return (
                Color.primary.opacity(
                    colorScheme == .dark
                        ? (phase == .pressed ? 0.22 : (phase == .hovered ? 0.16 : 0.10))
                        : (phase == .pressed ? 0.16 : (phase == .hovered ? 0.11 : 0.06))
                ),
                Color.primary.opacity(
                    colorScheme == .dark
                        ? (phase == .pressed ? 0.34 : (phase == .hovered ? 0.26 : 0.16))
                        : (phase == .pressed ? 0.26 : (phase == .hovered ? 0.20 : 0.12))
                ),
                Color.primary.opacity(0.92)
            )
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let phase = PanelSurfaceButtonStyle.Phase.resolve(
            enabled: enabled,
            hovered: hovered,
            pressed: configuration.isPressed
        )
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let colors = palette(for: phase)

        configuration.label
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(colors.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(shape.fill(colors.fill))
            .overlay(shape.strokeBorder(colors.border, lineWidth: 1))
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingClean = false

    private var hasPending: Bool { monitor.reading.pendingCount > 0 }
    private var hasCleanable: Bool { monitor.reading.cleanableCount > 0 }
    private var isWorking: Bool { monitor.syncing || monitor.externalSyncing || monitor.cleaning || monitor.ejecting }

    private var subtitleText: String {
        if monitor.syncing || monitor.externalSyncing { return l.string(.pocketSyncing) }
        if monitor.cleaning { return l.string(.pocketCleaning) }
        if monitor.ejecting { return l.string(.pocketEjecting) }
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Pocket4Glyph(active: hasPending, syncing: isWorking)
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

                Spacer(minLength: 4)

                if isWorking {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel(l.string(monitor.cleaning ? .pocketCleaning : (monitor.ejecting ? .pocketEjecting : .pocketSyncing)))
                } else {
                    HStack(spacing: 4) {
                        if hasCleanable {
                            Button {
                                confirmingClean.toggle()
                            } label: {
                                PanelActionGlyph(
                                    systemName: "trash",
                                    font: .caption,
                                    size: PanelSummaryActionMetrics.hitTarget
                                )
                            }
                            .panelGlyphFeedback()
                            .foregroundStyle(confirmingClean ? Color.red : Color.primary)
                            .help(String(
                                format: l.string(.pocketCleanTooltip),
                                monitor.reading.cleanableCount,
                                PocketMonitor.formatBytes(monitor.reading.cleanableBytes)
                            ))
                            .disabled(isWorking)
                        }

                        Button {
                            confirmingClean = false
                            monitor.eject(localization: l)
                        } label: {
                            PanelActionGlyph(
                                systemName: "eject.fill",
                                font: .caption,
                                size: PanelSummaryActionMetrics.hitTarget
                            )
                        }
                        .panelGlyphFeedback()
                        .help(l.string(.pocketEjectTooltip))
                        .disabled(isWorking)
                    }

                    // Primary action pinned to the trailing edge so its position never shifts.
                    if hasPending {
                        Button(l.string(.pocketSyncNow)) {
                            confirmingClean = false
                            monitor.sync()
                        }
                        .buttonStyle(PocketActionButtonStyle(tone: .accent))
                        .disabled(isWorking)
                    } else {
                        Button(l.string(.pocketOpenFolder)) {
                            confirmingClean = false
                            monitor.openDest()
                        }
                        .buttonStyle(PocketActionButtonStyle(tone: .neutral))
                    }
                }
            }

            if confirmingClean && hasCleanable && !isWorking {
                HStack(spacing: 8) {
                    Text(String(
                        format: l.string(.pocketCleanConfirmBody),
                        monitor.reading.cleanableCount,
                        PocketMonitor.formatBytes(monitor.reading.cleanableBytes)
                    ))
                    .panelText(.note)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    Button(l.string(.pocketCleanCancel)) {
                        confirmingClean = false
                    }
                    .buttonStyle(PocketActionButtonStyle(tone: .neutral))

                    Button(l.string(.pocketCleanConfirmAction)) {
                        confirmingClean = false
                        monitor.clean()
                    }
                    .buttonStyle(PocketActionButtonStyle(tone: .destructive))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: monitor.reading.cleanableCount) { count in
            if count == 0 { confirmingClean = false }
        }
        .onDisappear { confirmingClean = false }
        .contextMenu {
            if hasCleanable {
                Button(l.string(.pocketCleanMenu)) { confirmingClean = true }
            }
            Button(l.string(.pocketEjectTooltip)) { monitor.eject(localization: l) }
            Button(l.string(.pocketOpenFolder)) { monitor.openDest() }
            Button(l.string(.pocketRefresh)) { monitor.refresh() }
        }
    }
}
