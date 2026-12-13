import Testing
@testable import SIM

extension Sandboxed {
    /// A wallpaper eases up to speed and back down to a full stop, never jumping.
    @Suite struct WallpaperDriftTests {
        private func run(_ d: inout WallpaperDrift, seconds: Double, moving: Bool, record: (Double) -> Void = { _ in }) {
            for _ in 0..<Int(seconds * 60) {
                d.advance(by: 1.0 / 60, moving: moving)
                record(d.velocity)
            }
        }

        @Test func easesUpToSpeed() {
            var d = WallpaperDrift()
            var speeds: [Double] = []
            run(&d, seconds: WallpaperDrift.ramp + 0.1, moving: true) { speeds.append($0) }
            #expect(speeds.first! < WallpaperDrift.speed * 0.01)
            #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 <= $1 })
            #expect(d.velocity == WallpaperDrift.speed)
        }

        @Test func easesToAFullStop() {
            var d = WallpaperDrift(throttle: 1)
            var speeds: [Double] = []
            run(&d, seconds: 0.5, moving: false) { speeds.append($0) }
            // Still gliding halfway through the slowdown.
            #expect(d.velocity > WallpaperDrift.speed * 0.3)
            run(&d, seconds: WallpaperDrift.ramp, moving: false) { speeds.append($0) }
            #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 >= $1 })
            #expect(d.velocity == 0)
            let parked = d.offset
            run(&d, seconds: 1, moving: false)
            #expect(d.offset == parked)
        }

        @Test func offsetWrapsWithinOnePeriod() {
            var d = WallpaperDrift(throttle: 1)
            run(&d, seconds: 30, moving: true)
            #expect(d.offset >= 0 && d.offset < WallpaperDrift.period)
        }

        /// A long gap between frames moves it no more than a short frame would.
        @Test func longGapsAreClamped() {
            var d = WallpaperDrift(throttle: 1)
            d.advance(by: 60, moving: true)
            #expect(d.offset <= WallpaperDrift.speed * 0.1 + 1e-9)
        }
    }
}
