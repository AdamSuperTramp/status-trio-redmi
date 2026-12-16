import Foundation
@testable import StatusTrioCore

@main struct Validate {
 @MainActor static func main() async {
    for v in 0...100 {
        precondition(RedmiVolumeReader.parse("\(v) false\n")?.scalar == Double(v)/100)
    }
    for bad in ["","-1","101","21 in range [0..15]","[V] volume is 300 in range [0..100]","[V] volume is 5 in range [0..15]"] {
        precondition(RedmiVolumeReader.parse(bad) == nil)
    }
    let m = VolumeMonitor()
    let suite = "RedmiValidation."+UUID().uuidString
    defer { UserDefaults.standard.removePersistentDomain(forName:suite) }
    let loc = Localization(defaults:UserDefaults(suiteName:suite)!,preferredLanguages:["en"])
    let start = ContinuousClock.now
    m.setDetailsVisible(true)
    m.start()
    let deadline = Task { try? await Task.sleep(for:.seconds(3)); m.stop() }
    var success = false
    for await state in m.updates {
        print("output",state.deviceName ?? "-",state.scalar ?? -1,state.outputDevices.count)
        guard state.currentDevice?.uid == RedmiVolumeReader.uid, let scalar = state.scalar else {continue}
        let panel = AudioPanelMapper.volume(state,controllerAvailable:true,localization:loc)
        let row = panel.rows.first { $0.key.uid == RedmiVolumeReader.uid }
        print("panel",panel.percentageText,row?.volumeText ?? "-",panel.canAdjust,panel.canMute,start.duration(to:.now))
        precondition(row?.volumeText == panel.percentageText && panel.canAdjust && panel.canMute && row?.selected == true)
        var draft = VolumeControlInteraction(setVolume: { m.setVolume($0) }, finishVolume: { m.flushPendingVolume() })
        draft.receiveSystemState(identity:panel.interactionIdentity,scalar:panel.scalar,canAdjust:panel.canAdjust)
        precondition(draft.value == scalar)
        let snapshot = StatusSnapshot(battery:BatteryStatus(rawPercentage:80,isPresent:true,isCharging:false,isLowPowerMode:false,isConnectedToPower:true),wifi:WiFiStatus(state:.connected,rssi:-60),connection:.wifi,volume:state)
        let scene = IconPresentationMapper.scene(inputs:IconPresentationInputs(snapshot:snapshot,audioIcon:nil),configuration:IconPresentationConfiguration(battery:.standard,connection:.standard,volume:VolumeIconOptions(displayStyle:.arc),bluetooth:.standard))
        guard case .arc(let arc)? = scene.footer, arc.progress == scalar else { fatalError("arc mismatch") }
        print("arc",arc.progress)
        if ProcessInfo.processInfo.environment["REDMI_VERIFY_WRITE"] == "1" {
            let original = Int((scalar * 100).rounded())
            precondition(original > 1)
            let target = Double(original - 1) / 100
            let writeStart = ContinuousClock.now
            draft.beginEditing()
            draft.setSliderValue(target, identity: panel.interactionIdentity, canAdjust: panel.canAdjust)
            draft.endEditing(identity: panel.interactionIdentity)
            try? await Task.sleep(for: .milliseconds(425))
            let confirmed = await RedmiVolumeReader.read()
            let restored = await RedmiVolumeReader.read(target: original)
            print("hardware slider", original, confirmed as Any, restored as Any, writeStart.duration(to: .now))
            precondition(confirmed?.scalar == target && restored?.scalar == scalar)
        }
        if ProcessInfo.processInfo.environment["REDMI_VERIFY_MUTE"] == "1" {
            let initial = state.isMuted
            let began = ContinuousClock.now
            m.toggleMute()
            try? await Task.sleep(for: .milliseconds(800))
            let changed = await RedmiVolumeReader.read()
            // Restore only when the first toggle is confirmed.
            if changed?.muted == !initial {
                m.toggleMute()
                try? await Task.sleep(for: .milliseconds(800))
            }
            let restored = await RedmiVolumeReader.read()
            print("hardware mute", initial, changed?.muted as Any, restored?.muted as Any, began.duration(to: .now))
            precondition(changed?.muted == !initial && restored?.muted == initial)
        }
        success = true
        break
    }
    deadline.cancel()
    m.stop()
    if !success { exit(1) }
    print("PASS")
 }
}
