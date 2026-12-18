import Foundation
@testable import StatusTrioCore

@MainActor final class TestAudio: AudioStatusReadingProviding {
    var mi = true
    func read(includeOutputDevices: Bool, completion: @escaping @MainActor @Sendable (AudioStatusReading) -> Void) {
        let display = AudioOutputDevice(id: 99, name: "Mi Monitor",uid:RedmiVolumeReader.uid,isCurrent:mi)
        let other = AudioOutputDevice(id:100,name:"Headset",uid:"test-earphones",isCurrent:!mi,volume:0.51)
        let device = mi ? display : other
        completion(AudioStatusReading(volume:VolumeReading(scalar:device.volume,isMuted:false,deviceName:device.name,currentDevice:device),outputDevices:includeOutputDevices ? [display,other] : nil))
    }
}
@main struct Validate {
 @MainActor static func main() async {
    await checkKeySync()
    for v in 0...100 {
        precondition(RedmiVolumeReader.parse("\(v) false\n")?.scalar == Double(v)/100)
    }
    for bad in ["","-1","101","21 in range [0..15]","[V] volume is 300 in range [0..100]","[V] volume is 5 in range [0..15]"] {
        precondition(RedmiVolumeReader.parse(bad) == nil)
    }
    let reader = TestAudio()
    let m = VolumeMonitor(statusReader: reader)
    let suite = "RedmiValidation."+UUID().uuidString
    defer { UserDefaults.standard.removePersistentDomain(forName:suite) }
    let loc = Localization(defaults:UserDefaults(suiteName:suite)!,preferredLanguages:["en"])
    var snapshots = [VolumeStatus]()
    let consumer = Task { @MainActor in
        for await state in m.updates { snapshots.append(state) }
    }
    m.start()
    try? await Task.sleep(for:.milliseconds(600))
    precondition(snapshots.last?.scalar != nil)
    let start = ContinuousClock.now
    for _ in 0..<50 {
        m.setDetailsVisible(false)
        m.setDetailsVisible(true)
        m.refresh()
    }
    print("50 visibility pairs",start.duration(to:.now))
    try? await Task.sleep(for:.milliseconds(500))
    let current = snapshots.last!
    let panel = AudioPanelMapper.volume(current,controllerAvailable:true,localization:loc)
    precondition(panel.rows.first?.volumeText == panel.percentageText && panel.canAdjust && panel.canMute && current.scalar != nil)
    m.setDisplayAsleep(true)
    try? await Task.sleep(for:.milliseconds(50))
    precondition(snapshots.last?.scalar == nil)
    m.setDisplayAsleep(false)
    m.refresh()
    reader.mi = false
    m.refresh()
    try? await Task.sleep(for:.milliseconds(450))
    precondition(snapshots.last?.currentDevice?.uid == "test-earphones" && snapshots.last?.scalar == 0.51)
    reader.mi = true
    m.refresh()
    try? await Task.sleep(for:.milliseconds(400))
    precondition(snapshots.last?.currentDevice?.uid == RedmiVolumeReader.uid && snapshots.last?.scalar != nil)
    m.stop()
    await consumer.value
    print("PASS visibility, simulated sleep, late read, return to USB, stream closed")
 }
}

private actor KeyTestReader {
    private var calls = 0
    private(set) var targets: [Int] = []
    private var running = 0
    private var peak = 0

    func read() async -> RedmiVolumeReader.Reading? {
        running += 1
        peak = max(peak, running)
        calls += 1
        let value = Double(calls) / 100
        try? await Task.sleep(for: .milliseconds(75))
        running -= 1
        return .init(scalar: value, muted: false)
    }

    func write(_ value: Int) async -> RedmiVolumeReader.Reading? {
        targets.append(value)
        running += 1
        peak = max(peak, running)
        try? await Task.sleep(for: .milliseconds(70))
        running -= 1
        return .init(scalar: Double(value) / 100, muted: false)
    }

    func check(_ expected: Int) {
        precondition(calls == expected && running == 0 && peak == 1,
                     "reads=\(calls), expected=\(expected), peak=\(peak)")
    }
}

@MainActor
private func checkKeySync() async {
    let source = TestAudio()
    let reads = KeyTestReader()
    let monitor = VolumeMonitor(statusReader: source)
    let suite = "RedmiKeySync." + UUID().uuidString
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    monitor.redmiVolumeMemory = RedmiVolumeMemory(defaults: UserDefaults(suiteName: suite)!)
    monitor.redmiRead = { await reads.read() }
    monitor.redmiWrite = { await reads.write($0) }
    monitor.setDetailsVisible(false)
    var last: VolumeStatus?
    let consumer = Task { @MainActor in
        for await status in monitor.updates { last = status }
    }
    func signal(_ sender: String = "org.hammerspoon.Hammerspoon") {
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.volumeChanged"),
            object: sender, userInfo: nil)
    }
    monitor.start()
    try? await Task.sleep(for: .milliseconds(170))
    await reads.check(1)
    signal("other")
    try? await Task.sleep(for: .milliseconds(40))
    await reads.check(1)
    // First signal bypasses panel cooldown. A burst during this read
    // must leave one trailing read, even with the panel closed.
    signal()
    try? await Task.sleep(for: .milliseconds(35))
    for _ in 0..<12 { signal() }
    try? await Task.sleep(for: .milliseconds(400))
    await reads.check(3)
    precondition(last?.scalar == 0.03 && last?.canSetVolume == true)
    for _ in 0..<50 { monitor.refresh() }
    try? await Task.sleep(for: .milliseconds(460))
    await reads.check(3)
    signal()
    try? await Task.sleep(for: .milliseconds(35))
    signal()
    source.mi = false
    monitor.refresh()
    try? await Task.sleep(for: .milliseconds(320))
    signal()
    try? await Task.sleep(for: .milliseconds(140))
    await reads.check(4)
    precondition(last?.scalar == 0.51)
    precondition(monitor.redmiVolumeMemory.scalar == 0.03)
    source.mi = true
    monitor.refresh()
    try? await Task.sleep(for: .milliseconds(180))
    await reads.check(5)
    monitor.setDisplayAsleep(true)
    signal()
    try? await Task.sleep(for: .milliseconds(140))
    await reads.check(5)
    monitor.setDisplayAsleep(false)
    monitor.refresh()
    try? await Task.sleep(for: .milliseconds(160))
    await reads.check(6)
    signal()
    try? await Task.sleep(for: .milliseconds(150))
    await reads.check(7)
    for value in 10...70 { monitor.setVolume(Double(value)/100) }
    try? await Task.sleep(for: .milliseconds(450))
    precondition(last?.scalar == 0.70 && last?.canSetVolume == true)
    precondition(monitor.redmiVolumeMemory.scalar == 0.70)
    let targets = await reads.targets
    precondition(targets == [70], "drag burst must collapse to the final value")
    source.mi = false
    monitor.refresh()
    try? await Task.sleep(for: .milliseconds(50))
    monitor.setVolume(0.9)
    try? await Task.sleep(for: .milliseconds(100))
    precondition(last?.currentDevice?.uid == "test-earphones")
    monitor.stop()
    await consumer.value
    signal()
    try? await Task.sleep(for: .milliseconds(150))
    await reads.check(7)
    print("PASS key notifications, closed panel, cooldown bypass, one trailing read, disconnect, sleep, stop")
}
