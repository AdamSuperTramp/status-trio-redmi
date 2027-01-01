import Foundation
import Testing
@testable import StatusTrioCore

struct AudioDeviceIconConsistencyTests {
    @Test("The same FreeClip uses one product glyph in Bluetooth, output and input")
    func freeClipArtworkIsSharedAcrossRoles() {
        let name = "HUAWEI FreeClip 2"
        let output = AudioOutputDevice(
            id: 1, name: name, uid: "clip", isCurrent: true, transport: .bluetooth
        )
        let input = AudioInputDevice(
            id: 2, uid: "clip", name: name, transport: .bluetooth
        )
        let bluetooth = BluetoothDevice(
            id: "AA:BB:CC:DD:EE:FF", name: name, kind: .audio, isConnected: true
        )
        let outputSource = AudioDeviceIconSourceResolver.source(for: output)
        let inputSource = AudioDeviceIconSourceResolver.source(for: input)
        let bluetoothSource = AudioDeviceIconSourceResolver.source(for: bluetooth)

        #expect(outputSource == .primitive(.earClip))
        #expect(inputSource == outputSource)
        #expect(bluetoothSource == outputSource)
    }

    @Test("Built-in microphone and speaker share the machine icon")
    func builtInInputMatchesOutput() {
        let output = AudioOutputDevice(
            id: 1,
            name: "MacBook Pro Speakers",
            uid: "built-in",
            isCurrent: true,
            transport: .builtIn,
            dataSource: .internalSpeaker
        )
        let input = AudioInputDevice(
            id: 2,
            uid: "built-in",
            name: "MacBook Pro Microphone",
            transport: .builtIn
        )

        let outputSource = AudioDeviceIconSourceResolver.source(for: output)
        let inputSource = AudioDeviceIconSourceResolver.source(for: input)

        #expect(inputSource == outputSource)
        #expect(inputSource != .symbol(name: "mic.fill", variableValue: nil, fallback: nil))
    }

    @Test("A stable product identity keeps an AirPods glyph after a rename")
    func productIdentityIconIsDirectionIndependent() {
        let output = AudioOutputDevice(
            id: 1,
            name: "小王的耳机",
            uid: "pods",
            isCurrent: true,
            transport: .bluetooth,
            modelUID: "200f 4c"
        )
        let input = AudioInputDevice(
            id: 2,
            uid: "pods",
            name: "小王的耳机",
            transport: .bluetooth,
            modelUID: "200f 4c"
        )

        #expect(
            AudioDeviceIconSourceResolver.source(for: input)
                == AudioDeviceIconSourceResolver.source(for: output)
        )
    }

    @Test("A custom glyph saved in AudioCenterIcons syncs to output, input, and Bluetooth rows")
    func customAudioCenterGlyphSyncsAcrossRoles() {
        let name = "Anker × 得到 AI耳夹耳机 C364"
        let output = AudioOutputDevice(
            id: 1,
            name: name,
            uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true,
            transport: .bluetooth
        )
        let input = AudioInputDevice(
            id: 2,
            uid: "AA-BB-CC-DD-EE-FF:input",
            name: name,
            transport: .bluetooth
        )
        let bluetooth = BluetoothDevice(
            id: "AA:BB:CC:DD:EE:FF",
            name: name,
            kind: .audio,
            isConnected: true
        )
        let icons = AudioCenterIcons(
            devices: [
                AudioCenterIcons.key(output): .init(
                    name: name,
                    style: AudioCenterStyle(glyph: .earClip, rgb: 0xFF9747)
                )
            ]
        )

        #expect(AudioDeviceIconSourceResolver.source(for: output, audioCenterIcons: icons) == .primitive(.earClip))
        #expect(AudioDeviceIconSourceResolver.source(for: input, audioCenterIcons: icons) == .primitive(.earClip))
        #expect(AudioDeviceIconSourceResolver.source(for: bluetooth, audioCenterIcons: icons) == .primitive(.earClip))
    }

    @Test("An automatic saved style falls back to the default resolver")
    func automaticAudioCenterStyleFallsBack() {
        let name = "Anker × 得到 AI耳夹耳机 C364"
        let output = AudioOutputDevice(
            id: 1,
            name: name,
            uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true,
            transport: .bluetooth
        )
        let icons = AudioCenterIcons(
            devices: [
                AudioCenterIcons.key(output): .init(
                    name: name,
                    style: AudioCenterStyle(glyph: .automatic, rgb: 0xFF9747)
                )
            ]
        )

        #expect(
            AudioDeviceIconSourceResolver.source(for: output, audioCenterIcons: icons)
                == AudioDeviceIconSourceResolver.source(for: output)
        )
    }
}
