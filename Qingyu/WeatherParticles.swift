import SwiftUI

/// Attach to the surface of each card after applying its frame and padding:
/// `.anchorPreference(key: WeatherSurfaceBounds.self, value: .bounds) { [$0] }`
struct WeatherSurfaceBounds: PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value.append(contentsOf: nextValue())
    }
}

/// Full-window rain and snow with a separate, subtle top-rim pass.
/// Resolve card anchors in the fixed viewport's coordinate space, not the scrolling content.
struct WeatherParticles: View {
    enum Layer {
        case sky, cardRims
    }

    var kind: String
    var surfaces: [CGRect]
    var layer: Layer = .sky
    var running: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if running && !reduceMotion && scenePhase == .active {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { frame in
                    Canvas { context, size in
                        paint(context, size: size, time: frame.date.timeIntervalSinceReferenceDate)
                    }
                }
            } else if reduceMotion && layer == .sky {
                Canvas { context, size in paint(context, size: size, time: 97.5) }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func paint(_ ctx: GraphicsContext, size: CGSize, time: Double) {
        guard size.width > 1, size.height > 1 else { return }
        var context = ctx
        if layer == .sky {
            // Keep moving particles in the scene rather than on top of cards or their text.
            var visible = Path(CGRect(origin: .zero, size: size))
            for surface in surfaces where surface.width > 0 && surface.height > 0 && surface.intersects(CGRect(origin: .zero, size: size)) {
                let radius = min(CGFloat(19), min(surface.width, surface.height) / 2)
                visible.addRoundedRect(in: surface, cornerSize: CGSize(width: radius, height: radius))
            }
            context.clip(to: visible, style: FillStyle(eoFill: true))
        }
        if kind == "snow" {
            paintSnow(context, size: size, time: time)
        } else if layer == .sky && (kind == "rain" || kind == "storm") {
            paintRain(context, size: size, time: time, heavier: kind == "storm")
        }
    }

    private func paintSnow(_ context: GraphicsContext, size: CGSize, time: Double) {
        let width = size.width
        let height = size.height
        // Keep the work bounded on larger iPads and sorted for a predictable per-card distribution.
        let edges = surfaces.filter {
            !$0.isNull && !$0.isEmpty && $0.minY.isFinite && $0.minY > 12 &&
                $0.minY < height - 10 && $0.maxX > 0 && $0.minX < width && $0.width >= 32
        }.sorted { a, b in a.minY == b.minY ? a.minX < b.minX : a.minY < b.minY }
        var faint = Path()
        var bright = Path()
        var landings = [Path](repeating: Path(), count: 5)
        var softNear = Path()
        let openSlots = layer == .sky ? min(170, max(105, Int(width / 3))) : 0

        for slot in 0..<openSlots {
            let close = slot.isMultiple(of: 7)
            let speed = (close ? 46.0 : 25.0) + 43 * noise(slot, 1)
            let duration = Double(height + 30) / speed
            let pulse = time / duration + noise(slot, 2) * 2
            let cycle = Int(floor(pulse))
            let y = CGFloat((pulse - floor(pulse)) * Double(height + 30)) - 15
            let base = noise(slot, cycle &+ 11) * Double(width)
            let drift = sin(pulse * 12 + noise(slot, 4) * 6) * (8 + noise(slot, 5) * 13)
            let radius = CGFloat(close ? 1.4 + 1.7 * noise(slot, 6) : 0.55 + 1.25 * noise(slot, 6))
            let x = CGFloat(base + drift)
            let dot = CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
            if close { softNear.addEllipse(in: dot) }
            else if slot.isMultiple(of: 3) { bright.addEllipse(in: dot) }
            else { faint.addEllipse(in: dot) }
        }

        // Put just a few flakes over each top rim, with brief contact and no growing accumulation.
        for (edgeIndex, edge) in (layer == .cardRims ? Array(edges.prefix(8)) : []).enumerated() {
            let inset = min(CGFloat(22), edge.width * 0.13)
            let left = max(CGFloat(4), edge.minX + inset)
            let right = min(width - 4, edge.maxX - inset)
            guard right - left > 9 else { continue }
            for member in 0..<3 {
                let slot = 100 + edgeIndex * 17 + member
                let activeTime = 2.6 + 1.2 * noise(slot, 12)
                let linger = 0.38 + 0.48 * noise(slot, 13)
                let approachHeight = CGFloat(24 + 28 * noise(slot, 14))
                let startY = max(-8, edge.minY - approachHeight)
                // Alternate crisp rim contact with a few flakes just inside the upper card surface.
                let surfaceInset = member.isMultiple(of: 3) ? 0.45 : -0.6
                let targetY = edge.minY + CGFloat(surfaceInset)
                let duration = activeTime + linger + 0.3
                let tick = time / duration + noise(slot, 8)
                let cycle = Int(floor(tick))
                let elapsed = (tick - floor(tick)) * duration
                let radius = CGFloat(0.8 + noise(slot, 19) * 0.85)
                let x0 = left + CGFloat(noise(slot, cycle &+ 21)) * (right - left)
                if elapsed < activeTime {
                    let progress = elapsed / activeTime
                    // Appear off-card, then ease into exactly the landing point.
                    let sway = CGFloat(sin(progress * 7 + noise(slot, 15) * 8) * (1 - progress) * 17)
                    let y = startY + (targetY - startY) * CGFloat(progress)
                    let dot = CGRect(x: x0 + sway - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
                    if progress < 0.10 { faint.addEllipse(in: dot) } else { bright.addEllipse(in: dot) }
                } else if elapsed < activeTime + linger {
                    // Elongating the dot slightly makes the contact with the rounded rim visible.
                    let progress = (elapsed - activeTime) / linger
                    let scale = CGFloat(1 - 0.6 * progress)
                    let dot = CGRect(x: x0 - radius * 1.30 * scale, y: targetY - radius * 0.6 * scale,
                                     width: radius * 2.6 * scale, height: radius * 1.24 * scale)
                    landings[min(4, Int(progress * 5))].addEllipse(in: dot)
                }
            }
        }
        let ink = scheme == .dark ? Color.white : Color(red: 0.27, green: 0.46, blue: 0.66)
        context.fill(faint, with: .color(ink.opacity(scheme == .dark ? 0.25 : 0.19)))
        context.fill(bright, with: .color(ink.opacity(scheme == .dark ? 0.58 : 0.42)))
        if layer == .sky {
            context.drawLayer { soft in
                soft.addFilter(.blur(radius: 0.65))
                soft.fill(softNear, with: .color(ink.opacity(0.52)))
            }
        }
        for (index, path) in landings.enumerated() {
            let fade = [0.95, 0.72, 0.50, 0.28, 0.10][index]
            context.fill(path, with: .color(ink.opacity(fade * (scheme == .dark ? 0.80 : 0.63))))
        }
    }

    private func paintRain(_ context: GraphicsContext, size: CGSize, time: Double, heavier: Bool) {
        var faint = Path()
        var bright = Path()
        let slots = min(66, max(25, Int(size.width / (heavier ? 8 : 12))))
        for slot in 0..<slots {
            let flow = 370 + 145 * noise(slot, 24)
            let duration = Double(size.height + 70) / flow
            let pulse = time / duration + noise(slot, 25)
            let cycle = Int(floor(pulse))
            let progress = pulse - floor(pulse)
            let dropWidth = Double(size.width) + 100
            let x = CGFloat(noise(slot, cycle &+ 44) * dropWidth - 26 - progress * 46)
            let y = CGFloat(progress * Double(size.height + 70)) - 35
            let length = CGFloat(12 + 17 * noise(slot, 26))
            let start = CGPoint(x: x, y: y)
            let end = CGPoint(x: x - length * 0.25, y: y + length)
            if slot.isMultiple(of: 4) {
                bright.move(to: start)
                bright.addLine(to: end)
            } else {
                faint.move(to: start)
                faint.addLine(to: end)
            }
        }
        let ink = scheme == .dark ? Color(red: 0.79, green: 0.88, blue: 1.0) : Color(red: 0.25, green: 0.44, blue: 0.67)
        context.stroke(faint, with: .color(ink.opacity(0.20)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
        context.stroke(bright, with: .color(ink.opacity(0.36)), style: StrokeStyle(lineWidth: 1.05, lineCap: .round))
    }

    /// Stable 53-bit unit interval; no random allocation or nondeterministic reseeding per frame.
    private func noise(_ slot: Int, _ seed: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: slot) &* 0x9E3779B97F4A7C15
        x ^= UInt64(truncatingIfNeeded: seed) &* 0xD6E8FEB86659FD93
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        return Double((x ^ (x >> 31)) >> 11) / 9_007_199_254_740_992.0
    }
}
