import Foundation
import Testing
@testable import StatusTrioCore

@MainActor
struct RedmiLampTests {
    @Test func boundsAndRestore() throws {
        #expect(LampState([0,15,0,0,1]) == nil)
        #expect(LampState([2,0,1,5,0]) == nil)
        #expect(LampState([4,1,2,3,4]) == nil)
        var state = try #require(LampState([2,14,1,3,0]))
        #expect(state.scalar == 1 && state.manual)
        state.select(4)
        #expect(!state.enabled && state.last == 2)
        state.select(state.last)
        #expect(state.values == [2,14,1,3,2])
    }

    @Test func onlyRecentSuccessfulReadsAreReused() async throws {
        var instant = ContinuousClock.now
        let log = LampWriteLog()
        let initial = try #require(LampState([0,5,1,0,1]))
        let model = RedmiLampModel(now: { instant }) { _ in
            await log.append(1)
            return initial
        }
        model.openPanel()
        for _ in 0..<100 where model.state == nil { await Task.yield() }
        #expect(model.state == initial)
        model.closePanel()
        instant = instant.advanced(by: .seconds(4))
        model.openPanel()
        for _ in 0..<20 { await Task.yield() }
        #expect(await log.levels.count == 1)
        model.closePanel()
        instant = instant.advanced(by: .seconds(1))
        model.openPanel()
        for _ in 0..<100 {
            if await log.levels.count == 2 { break }
            await Task.yield()
        }
        #expect(await log.levels.count == 2)
    }

    @Test func coalescesAndRefreshes() async throws {
        let initial = try #require(LampState([0,5,1,0,1]))
        let model = RedmiLampModel(request: { target in target ?? initial })
        model.openPanel()
        for _ in 0..<100 where model.state == nil { await Task.yield() }
        #expect(model.state == initial)
        model.scroll(1.0 / 14, at: 1)
        #expect(model.state?.level == 6)
        model.edit { $0.level = 8 }
        model.edit { $0.level = 13 }
        for _ in 0..<30 { await Task.yield() }
        #expect(model.state?.level == 13)
        model.closePanel()
        model.edit { $0.level = 1 }
        #expect(model.state?.level == 13)
        model.openPanel()
        #expect(model.state?.level == 13)
        model.refresh()
        for _ in 0..<100 where model.state != initial { await Task.yield() }
        #expect(model.state == initial)
    }
}

extension RedmiLampTests {
    @Test func snapshotValidatesBothChannelsIndependently() {
        let lamp = """
        atmosphere_light_switcher_pm2=3
        atmosphere_light_illumination=6
        atmosphere_light_color_temp=1
        atmosphere_light_color_value=2
        atmosphere_light_last_before_off=0
        """
        let both = RedmiPanelSnapshot(lamp + "\npicture_backlight=34\nxiaomi_picture_backlight=34")
        #expect(both.lamp?.values == [3,6,1,2,0])
        #expect(both.backlight == 0.34)
        #expect(RedmiPanelSnapshot(lamp + "\npicture_backlight=34\nxiaomi_picture_backlight=35").backlight == nil)
        #expect(RedmiPanelSnapshot("picture_backlight=35").lamp == nil)
        #expect(RedmiPanelSnapshot("picture_backlight=0\nxiaomi_picture_backlight=0").backlight == nil)
    }

    @Test func burstCommitsOnlyLastLevelOnRelease() async throws {
        let initial = try #require(LampState([0,5,1,0,1]))
        let log = LampWriteLog()
        let model = RedmiLampModel(request: { target in
            if let target { await log.append(target.level) }
            return target ?? initial
        })
        model.openPanel()
        for _ in 0..<100 where model.state == nil { await Task.yield() }
        for value in 6...13 { model.edit(coalesce: true) { $0.level = value } }
        #expect(model.state?.level == 13)
        model.flush()
        // Wait for the asynchronous request to reach the log, then watch
        // beyond the debounce interval for an accidental second write.
        let deadline = ContinuousClock.now + .seconds(2)
        while await log.levels.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(150))
        let levels = await log.levels
        #expect(levels == [13])
    }
}

private actor LampWriteLog {
    var levels: [Int] = []
    func append(_ value: Int) { levels.append(value) }
}

extension RedmiLampTests {
    @Test func paletteValidatesOrderVisibilityAndNames() throws {
        var palette = LampPalette()
        #expect(palette.colors == [0, 1, 2, 3, 4, 12, 13, 16])
        #expect(palette.columns == 8)
        palette.modeOrder = [3, 2, 1, 0]
        palette.enabledModes = [0, 3]
        palette.enabled = [0, 16]
        palette.order.swapAt(0, 7)
        palette.columns = 4
        palette.aliases[16] = "Night"
        let saved = LampPalette.decode(try JSONEncoder().encode(palette))
        #expect(saved.visibleModes == [3, 0])
        #expect(saved.colors == [16, 0])
        #expect(saved.name(16, chinese: true) == "Night")
        palette.resetColors()
        #expect(palette.visibleModes == [3, 0])
        #expect(palette.colors == LampPalette.defaults)
        #expect(palette.aliases.isEmpty)
        palette.enabled = []
        let invalid = try JSONEncoder().encode(palette)
        #expect(LampPalette.decode(invalid) == LampPalette())
    }

    @Test func rememberedPresetRequiresUnchangedNativeSnapshot() throws {
        var memory = LampMemory()
        let raw = try #require(LampState([2, 7, 1, 0, 2]))
        for id in 5...16 {
            let color = try #require(LampState([2, 7, 1, id, 2], extended: true))
            #expect(color.manual)
            memory.remember(color)
            #expect(memory.reconcile(raw) == color)
            var changed = raw
            changed.level += 1
            #expect(memory.reconcile(changed) == changed)
            #expect(memory.reconcile(raw) == raw)
        }
        #expect(LampState([2, 7, 1, 17, 2], extended: true) == nil)
    }

    @Test func independentLevelsSurviveExtendedColorsAndPowerOff() throws {
        var memory = LampMemory()
        let light = try #require(LampState([0, 11, 1, 1, 0]))
        let solid = try #require(LampState([2, 3, 1, 1, 0]))
        var fixed = try #require(LampState([2, 6, 1, 12, 0], extended: true))
        memory.remember(light)
        memory.remember(solid)
        memory.remember(fixed)
        fixed.select(4)
        memory.remember(fixed)
        fixed.select(fixed.last)
        #expect(fixed.mode == 2 && fixed.color == 12 && fixed.manual)
        var next = fixed
        next.color = 0
        #expect(memory.level(for: next) == 6)
        next.select(0)
        #expect(memory.level(for: next) == 11)
    }
}
