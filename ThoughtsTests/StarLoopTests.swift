import Foundation
import Testing
@testable import Thoughts

struct StarLoopTests {
    /// За ролик звезда делает целое число качаний, иначе на стыке будет скачок.
    @Test func speedsCloseTheLoop() {
        for speed in stride(from: 0.3, through: 2.0, by: 0.07) {
            let turns = StarLoop.looped(speed) * StarLoop.duration / (2 * .pi)
            #expect(turns >= 1)
            #expect(abs(turns - turns.rounded()) < 1e-9)
        }
    }

    @Test func loopHasAllFrames() async {
        #expect(await StarLoop.dense.frames.value.count == 288)
    }
}
