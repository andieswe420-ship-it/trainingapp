import Foundation

/// En punkt på pulskurvan i passdetaljen.
struct HeartRatePoint: Identifiable, Hashable, Sendable {
    /// Sekunder från passets start.
    let seconds: TimeInterval
    let bpm: Double
    var id: TimeInterval { seconds }
}

enum HeartRateCurve {
    /// Klockan mäter ungefär var femte sekund. Kurvan jämnas ut till högst `bins` snittvärden, annars
    /// blir långa pass tunga att rita. Perioder utan mätning hoppas över.
    static func smoothed(_ points: [HeartRatePoint], duration: TimeInterval, bins: Int = 150) -> [HeartRatePoint] {
        guard duration > 0, bins > 0 else { return [] }
        let inside = points.filter { $0.seconds >= 0 && $0.seconds <= duration }
        guard inside.count > bins else { return inside.sorted { $0.seconds < $1.seconds } }
        let width = duration / Double(bins)
        var sums = [Double](repeating: 0, count: bins)
        var counts = [Int](repeating: 0, count: bins)
        for point in inside {
            let bin = min(Int(point.seconds / width), bins - 1)
            sums[bin] += point.bpm
            counts[bin] += 1
        }
        return (0..<bins).filter { counts[$0] > 0 }.map { bin in
            HeartRatePoint(seconds: (Double(bin) + 0.5) * width, bpm: sums[bin] / Double(counts[bin]))
        }
    }

    /// Uppskattad pulszon 1–5, samma gränser som röstcoachen: zon n = 40+10n till 50+10n % av maxpulsen.
    static func zone(bpm: Double, maxHeartRate: Double) -> Int {
        guard maxHeartRate > 0 else { return 1 }
        return min(5, max(1, Int(bpm / maxHeartRate * 10) - 4))
    }
}
