import Testing
@testable import LoopbackMic

@Suite struct ChannelLevelTests {
    @Test func normalizeEndpoints() {
        #expect(ChannelLevel.normalize(0) == 0)
        #expect(ChannelLevel.normalize(-1) == 0)
        #expect(ChannelLevel.normalize(1) == 1)
        #expect(ChannelLevel.normalize(2) == 1)          // clipped above 0 dBFS
        #expect(ChannelLevel.normalize(0.0001) == 0)     // -80 dB, below the floor
    }

    @Test func normalizeIsLinearInDB() {
        // -30 dB is halfway across a -60...0 dB scale.
        let half = ChannelLevel.normalize(0.031622776)
        #expect(abs(half - 0.5) < 1e-4)
    }

    @Test func instantAttack() {
        var ch = ChannelLevel()
        ch.update(peak: 1, dt: 0.016)
        #expect(ch.level == 1)
        #expect(ch.hold == 1)
    }

    @Test func fallsAtFixedRate() {
        var ch = ChannelLevel()
        ch.update(peak: 1, dt: 0.016)
        ch.update(peak: 0, dt: 0.25)
        #expect(abs(ch.level - (1 - ChannelLevel.fallPerSecond * 0.25)) < 1e-5)
        ch.update(peak: 0, dt: 10)
        #expect(ch.level == 0)
    }

    @Test func holdStaysThenFalls() {
        var ch = ChannelLevel()
        ch.update(peak: 1, dt: 0.016)
        ch.update(peak: 0, dt: 0.5)
        #expect(ch.hold == 1)                            // within hold time
        ch.update(peak: 0, dt: 0.6)                      // past hold time
        #expect(ch.hold < 1)
        #expect(ch.hold >= ch.level)
    }

    @Test func reset() {
        var ch = ChannelLevel()
        ch.update(peak: 1, dt: 0.016)
        ch.reset()
        #expect(ch.level == 0)
        #expect(ch.hold == 0)
    }
}
