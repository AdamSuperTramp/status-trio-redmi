import Foundation

/// Read without privileges. Writes use the approved, signed service only.
struct PanelLowPowerClient: LowPowerModeClienting {
    // Both panel windows must observe the same in-flight write.
    @MainActor static let controller = LowPowerModeController(client: PanelLowPowerClient())

    static func mode(in output: String) -> (key: String, enabled: Bool)? {
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 2, fields[0] == "lowpowermode" || fields[0] == "powermode",
                  fields[1] == "0" || fields[1] == "1" else { continue }
            return (fields[0] == "lowpowermode" ? "lowpowermode" : "powermode", fields[1] == "1")
        }
        return nil
    }

    private func read(_ option: String) async throws -> String {
        guard case .exited(let data) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["-g"] + (option.isEmpty ? [] : [option]),
            timeout: .seconds(3), outputLimit: 65536
        ) else { throw LowPowerModeClientError.helperUnavailable }
        return String(decoding: data, as: UTF8.self)
    }

    private func current() async throws -> (key: String, enabled: Bool) {
        guard let mode = Self.mode(in: try await read("")) else { throw LowPowerModeClientError.helperUnavailable }
        return mode
    }

    func readLowPowerMode() async throws -> Bool { try await current().enabled }

    func setLowPowerMode(_ enabled: Bool) async throws -> Bool {
        let mode = try await current()
        if mode.enabled == enabled { return enabled }
        guard mode.key == "lowpowermode", await PanelPowerService.request(enabled),
              try await readLowPowerMode() == enabled else {
            throw LowPowerModeClientError.helperUnavailable
        }
        return enabled
    }
}
