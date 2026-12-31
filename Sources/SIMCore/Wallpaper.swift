import SwiftUI

/// A buddy-icon wallpaper: one icon as a one-color silhouette, tiled on a soft
/// color. `hue` in degrees. `light` forces the light colors.
/// While `moving`, the tiles drift slowly up and to the right, easing to a stop
/// when it turns off (used to show who's active).
public struct Wallpaper: View {
    let motif: String
    let hue: Double
    let light: Bool
    let moving: Bool
    /// Scales the drift speed; see `Pace`.
    let pace: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.wallpaperMotion) private var motion
    /// Whether the timeline ticks. Stays on through the slowdown, then pauses.
    @State private var running: Bool
    @State private var box = DriftBox()

    public init(motif: String, hue: Double, light: Bool = false, moving: Bool = false, pace: Double = Pace.normal) {
        self.motif = motif
        self.hue = hue
        self.light = light
        self.moving = moving
        self.pace = pace
        _running = State(initialValue: moving)
    }

    public var body: some View {
        let dark = scheme == .dark && !light
        let h = hue / 360
        let base = Color(hue: h, saturation: dark ? 0.45 : 0.2, brightness: dark ? 0.26 : 0.97)
        let ink = Color(hue: h, saturation: dark ? 0.5 : 0.45, brightness: dark ? 0.42 : 0.8)
        let image = motif.isEmpty ? nil : IconCatalog.image(motif)
        let animate = motion && !reduceMotion && image != nil
        // Only this closure and its Canvas run per frame.
        TimelineView(.animation(paused: !(animate && running))) { timeline in
            let offset = animate ? box.advance(to: timeline.date, moving: moving, pace: pace) : box.drift.offset
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
                guard let image else { return }
                Wallpaper.tiles(ctx.resolve(Image(platformImage: image)), in: &ctx, size: size,
                                offset: offset, ink: ink)
            }
        }
        .onChange(of: moving) { _, now in
            if now { box.last = nil; running = true }
        }
        .task(id: moving) {
            // Keep ticking until the slowdown has played out.
            guard !moving else { return }
            try? await Task.sleep(for: .seconds(WallpaperDrift.ramp + 0.15))
            if !Task.isCancelled { running = false }
        }
    }

    nonisolated static let step: CGFloat = 26
    nonisolated static let side: CGFloat = 15
    nonisolated static let rowStep: CGFloat = step * 0.85

    /// Tiles in offset rows, shifted `offset` points along the drift direction.
    /// Every other row is offset by half a step, so moving one row up and half a
    /// step right lands each tile on its neighbor's spot: the pattern repeats
    /// every `WallpaperDrift.period` points.
    private static func tiles(_ tile: GraphicsContext.ResolvedImage, in ctx: inout GraphicsContext,
                              size: CGSize, offset: Double, ink: Color) {
        let along = CGFloat(offset / WallpaperDrift.period)
        let dx = step / 2 * along, dy = -rowStep * along
        // One-color silhouettes: draw the tiles, then paint over them only.
        ctx.drawLayer { layer in
            // Centered, with rows starting off the left edge so tiles clip evenly.
            let center = (size.width - side) / 2
            let first = center - (center / step).rounded(.up) * step
            var row = 0
            var y: CGFloat = 5 + dy
            while y < size.height {
                var x = first + (row % 2 == 0 ? 0 : step / 2) + dx - 2 * step
                while x < size.width {
                    layer.draw(tile, in: CGRect(x: x, y: y, width: side, height: side))
                    x += step
                }
                y += rowStep
                row += 1
            }
            layer.blendMode = .sourceAtop
            layer.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ink))
        }
    }
}

/// The drift's state between frames. Not observed, so updating it never
/// invalidates anything; the timeline redraws on its own.
@MainActor private final class DriftBox {
    var drift = WallpaperDrift()
    var last: Date?

    func advance(to date: Date, moving: Bool, pace: Double) -> Double {
        let dt = last.map { date.timeIntervalSince($0) } ?? 0
        last = date
        drift.advance(by: dt, moving: moving, pace: pace)
        return drift.offset
    }
}

/// How far a wallpaper has drifted, and how fast it's going. The speed ramps
/// up and down along a smoothstep curve, so starts and stops ease in and out.
public struct WallpaperDrift: Equatable, Sendable {
    /// Full speed, in points per second.
    public static let speed = 8.0
    /// Seconds to get up to speed, or to come to a stop.
    public static let ramp = 1.25
    /// Distance after which the tiling repeats exactly.
    public static let period = Double(hypot(Wallpaper.step / 2, Wallpaper.rowStep))

    /// Where along the ramp it is: 0 stopped, 1 full speed.
    public private(set) var throttle = 0.0
    /// Distance traveled, wrapped to one period.
    public private(set) var offset = 0.0
    /// The speed multiplier, easing toward the requested pace.
    public private(set) var scale = Pace.normal

    public init(throttle: Double = 0, offset: Double = 0) {
        self.throttle = throttle
        self.offset = offset
    }

    /// Current speed in points per second.
    public var velocity: Double { Self.speed * Self.ease(throttle) * scale }

    public mutating func advance(by dt: Double, moving: Bool, pace: Double = Pace.normal) {
        // Long gaps (a paused timeline, a hidden window) count as one short frame.
        let dt = min(max(dt, 0), 0.1)
        let before = velocity
        scale += (pace - scale) * min(1, dt / Self.ramp)
        throttle = moving ? min(1, throttle + dt / Self.ramp) : max(0, throttle - dt / Self.ramp)
        offset = (offset + (before + velocity) / 2 * dt).truncatingRemainder(dividingBy: Self.period)
    }

    static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}

extension EnvironmentValues {
    /// Lets wallpapers drift. Turned off for deterministic renders, like snapshots.
    public var wallpaperMotion: Bool {
        get { self[WallpaperMotionKey.self] }
        set { self[WallpaperMotionKey.self] = newValue }
    }

    /// Pins the cycling dots after a status line to this many (1 to 3). Nil lets them cycle.
    /// Set for deterministic renders, like snapshots.
    public var activityDots: Int? {
        get { self[ActivityDotsKey.self] }
        set { self[ActivityDotsKey.self] = newValue }
    }
}

private struct ActivityDotsKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

private struct WallpaperMotionKey: EnvironmentKey {
    static let defaultValue = true
}

/// A color choice: a circle of `motif` tiled in the tint, ringed when selected.
public struct TintSwatch: View {
    let tint: Tint
    let motif: String
    let selected: Bool
    let size: CGFloat

    public init(_ tint: Tint, motif: String = "", selected: Bool, size: CGFloat) {
        self.tint = tint
        self.motif = motif
        self.selected = selected
        self.size = size
    }

    public var body: some View {
        Wallpaper(motif: motif, hue: tint.hue)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(selected ? Color.accentColor : .secondary.opacity(0.4),
                                           lineWidth: selected ? 3 : 1))
    }
}
