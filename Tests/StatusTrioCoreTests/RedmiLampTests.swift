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

    @Test func coalescesAndRefreshes() async throws {
        let initial = try #require(LampState([0,5,1,0,1]))
        let model = RedmiLampModel { target in target ?? initial }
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
        for _ in 0..<100 where model.state != initial { await Task.yield() }
        #expect(model.state == initial)
    }
}
