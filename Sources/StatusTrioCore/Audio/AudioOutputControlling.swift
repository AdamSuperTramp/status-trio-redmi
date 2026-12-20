import CoreAudio

@MainActor
protocol AudioOutputControlling: AnyObject {
    @discardableResult func setVolume(_ scalar: Double) -> Bool
    func followPrimary(_ adjustment: MultiOutputAdjustment) -> Bool
    @discardableResult func toggleMute() -> Bool
    @discardableResult func selectOutputDevice(_ deviceID: AudioDeviceID) -> Bool
    /// Whether this app currently owns an automatic mute on the given device.
    func isAutoMuted(for deviceID: AudioDeviceID) -> Bool
    /// Drops any automatic-mute ownership after a topology/device transition.
    func invalidateAutoMuteState()
}

extension AudioOutputControlling {
    func followPrimary(_ adjustment: MultiOutputAdjustment) -> Bool { false }
    func isAutoMuted(for deviceID: AudioDeviceID) -> Bool { false }
    func invalidateAutoMuteState() {}
}
