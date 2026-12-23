import CoreGraphics
import Foundation
import Testing
@testable import Thoughts

struct StarLoopTests {
    /// За ролик звезда делает целое число качаний, иначе на стыке будет скачок.
    @Test func speedsCloseTheLoop() {
        for speed in stride(from: 0.3, through: 2.0, by: 0.07) {
            let turns = StarLoop.looped(speed, duration: 12) * 12 / (2 * .pi)
            #expect(turns >= 1)
            #expect(abs(turns - turns.rounded()) < 1e-9)
        }
    }

    @Test func loopHasAllFrames() async {
        #expect(await StarLoop.dense.frames.value.count == 288)
        #expect(await StarLoop.snow.frames.value.count == 768)
    }

    @Test func snowEndsWithJanuary() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func snows(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) throws -> Bool {
            let date = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
            return StarLoop.isSnowSeason(date, timeZone: zone)
        }
        #expect(try snows(2026, 12, 24))
        #expect(try snows(2027, 1, 31, 23))
        #expect(try !snows(2027, 2, 1, 0))
        #expect(try !snows(2027, 12, 25)) // следующей зимой не возвращается
    }

    @Test func snowCanBeTurnedOff() {
        let winter = Date(timeIntervalSince1970: 1_798_000_000) // 23 декабря 2026
        let spring = winter.addingTimeInterval(100 * 24 * 3600)
        #expect(StarLoop.current(isSparse: false, showsSnow: true, date: winter).tiling == .snowfall)
        #expect(StarLoop.current(isSparse: false, showsSnow: false, date: winter).tiling == .plain)
        #expect(StarLoop.current(isSparse: true, showsSnow: false, date: winter).tiling == .turned)
        #expect(StarLoop.current(isSparse: false, showsSnow: true, date: spring).tiling == .plain)
    }

    @Test func onlyStarsSlowDownInBackground() {
        #expect(StarLoop.dense.backgroundStep == 2)
        #expect(StarLoop.sparse.backgroundStep == 2)
        #expect(StarLoop.snow.backgroundStep == 1)
        #expect(StarLoop.sparseSnow.backgroundStep == 1)
    }

    /// Последний кадр почти совпадает с первым: соседние кадры отличаются так же мало.
    @Test func snowLoopHasNoJump() async throws {
        let frames = await StarLoop.snow.frames.value
        func difference(_ a: CGImage, _ b: CGImage) throws -> Int {
            let first = try #require(a.dataProvider?.data as Data?), second = try #require(b.dataProvider?.data as Data?)
            return zip(first, second).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        }
        let usual = try difference(frames[0], frames[1])
        let seam = try difference(frames[767], frames[0])
        #expect(usual > 0)
        #expect(seam < usual * 3 / 2)
    }
}
