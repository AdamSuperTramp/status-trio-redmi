import AppKit
import ServiceManagement
import SwiftUI

import PanelPowerRPC

enum PanelPowerService {
    static let name = "com.lingsmbp.StatusTrio.dev.redmiair.lowpower"
    static var service: SMAppService { .daemon(plistName: name + ".plist") }
    static var available: Bool { requirement != nil }

    static var requirement: String? {
        guard let pin = Bundle.main.object(forInfoDictionaryKey: "STLowPowerSigner") as? String,
              pin.count == 40, pin.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "identifier \"\(name)\" and certificate leaf = H\"\(pin)\""
    }

    @MainActor
    static func register() throws {
        guard available else { throw LowPowerModeClientError.helperUnavailable }
        if service.status == .notRegistered || service.status == .notFound {
            do { try service.register() }
            catch { if service.status != .requiresApproval { throw error } }
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    // A nil request is a read-only handshake. Only the switch supplies a value.
    static func request(_ value: Bool?) async -> Bool {
        guard let requirement, service.status == .enabled else { return false }
        return await withCheckedContinuation { continuation in
            let connection = NSXPCConnection(machServiceName: name, options: .privileged)
            let pending = Pending(connection, continuation)
            TrioConfigurePower(connection)
            connection.setCodeSigningRequirement(requirement)
            connection.interruptionHandler = { pending.finish(false) }
            connection.invalidationHandler = { pending.finish(false) }
            connection.resume()
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) { [weak pending] in pending?.finish(false) }
            TrioRequestPower(connection, value != nil, value ?? false) { pending.finish($0) }
        }
    }

    private final class Pending: @unchecked Sendable {
        private let lock = NSLock()
        private let connection: NSXPCConnection
        private var reply: CheckedContinuation<Bool, Never>?
        init(_ connection: NSXPCConnection, _ reply: CheckedContinuation<Bool, Never>) {
            self.connection = connection
            self.reply = reply
        }
        func finish(_ result: Bool) {
            let callback = lock.withLock {
                defer { reply = nil }
                return reply
            }
            guard let callback else { return }
            connection.invalidate()
            callback.resume(returning: result)
        }
    }
}

struct PanelPowerAccessRow: View {
    @EnvironmentObject private var localization: Localization
    @State private var status = PanelPowerService.service.status
    @State private var failure = false
    @State private var busy = false
    private var cn: Bool { localization.resolvedLanguage == .simplifiedChinese }
    private var registered: Bool { status == .requiresApproval || status == .enabled }

    var body: some View {
        SettingsRow("lock.shield", tint: .panelConnection,
                    title: cn ? "低电量模式授权" : "Low Power Mode access",
                    subtitle: failure ? localization.string(.batteryDetailError) :
                        (cn ? "仅切换当前供电方式的低电量模式。" : "Only changes the active power source.")) {
            HStack {
                if status != .enabled {
                    Button(cn ? "授权…" : "Approve…") {
                        do { try PanelPowerService.register(); refresh() }
                        catch { failure = true }
                    }
                }
                if registered {
                    Button(cn ? "注销授权" : "Revoke") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await PanelPowerService.service.unregister(); refresh() }
                            catch { failure = true }
                        }
                    }
                }
            }.disabled(busy)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        failure = false
        status = PanelPowerService.service.status
    }
}
