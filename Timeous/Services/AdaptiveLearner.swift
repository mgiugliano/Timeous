import Foundation

public struct FeedbackSignal: Sendable, Hashable {
    public let timestamp: Date
    public let action: FeedbackAction
    public let hourOfDay: Int
    public let isWeekend: Bool
    public let energy: EnergyLevel
    public let listTitle: String

    public init(
        timestamp: Date,
        action: FeedbackAction,
        hourOfDay: Int,
        isWeekend: Bool,
        energy: EnergyLevel,
        listTitle: String
    ) {
        self.timestamp = timestamp
        self.action = action
        self.hourOfDay = hourOfDay
        self.isWeekend = isWeekend
        self.energy = energy
        self.listTitle = listTitle
    }

    public init(from event: FeedbackEvent) {
        self.timestamp = event.timestamp
        self.action = event.action
        self.hourOfDay = event.hourOfDay
        self.isWeekend = event.isWeekend
        self.energy = event.energy
        self.listTitle = event.listTitle
    }
}

/// Time-decayed behavioral preference model inspired by Timeful's adaptive learning loop.
public struct AdaptivePreferenceModel: Sendable {
    private let energyHourScores: [EnergyHourKey: Double]
    private let listHourScores: [ListHourKey: Double]
    private let listWeekendScores: [ListWeekendKey: Double]
    public let totalSignals: Int

    private struct EnergyHourKey: Hashable, Sendable {
        let energy: EnergyLevel
        let hourBucket: Int // 2-hour buckets: 0, 2, 4, ..., 22
    }

    private struct ListHourKey: Hashable, Sendable {
        let listTitle: String
        let hourBucket: Int
    }

    private struct ListWeekendKey: Hashable, Sendable {
        let listTitle: String
        let isWeekend: Bool
    }

    public static let empty = AdaptivePreferenceModel(signals: [], now: Date())

    public init(signals: [FeedbackSignal], now: Date = Date(), halfLifeDays: Double = 21.0) {
        self.totalSignals = signals.count
        var eScores: [EnergyHourKey: Double] = [:]
        var lScores: [ListHourKey: Double] = [:]
        var wScores: [ListWeekendKey: Double] = [:]

        let decayRate = log(2.0) / max(1.0, halfLifeDays)

        for signal in signals {
            let ageDays = max(0.0, now.timeIntervalSince(signal.timestamp) / 86_400.0)
            let recencyWeight = exp(-decayRate * ageDays)
            let baseWeight = Self.weight(for: signal.action) * recencyWeight
            let bucket = (max(0, min(23, signal.hourOfDay)) / 2) * 2

            let eKey = EnergyHourKey(energy: signal.energy, hourBucket: bucket)
            eScores[eKey, default: 0.0] += baseWeight

            let normalizedList = signal.listTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !normalizedList.isEmpty {
                let lKey = ListHourKey(listTitle: normalizedList, hourBucket: bucket)
                lScores[lKey, default: 0.0] += baseWeight

                let wKey = ListWeekendKey(listTitle: normalizedList, isWeekend: signal.isWeekend)
                wScores[wKey, default: 0.0] += baseWeight * 0.5
            }
        }

        self.energyHourScores = eScores
        self.listHourScores = lScores
        self.listWeekendScores = wScores
    }

    /// Returns a bounded scheduling score adjustment in [-18.0, +18.0].
    public func bonus(
        hourOfDay: Int,
        isWeekend: Bool,
        energy: EnergyLevel,
        listTitle: String
    ) -> Double {
        let bucket = (max(0, min(23, hourOfDay)) / 2) * 2
        let normalizedList = listTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let eRaw = energyHourScores[EnergyHourKey(energy: energy, hourBucket: bucket)] ?? 0.0
        let lRaw = listHourScores[ListHourKey(listTitle: normalizedList, hourBucket: bucket)] ?? 0.0
        let wRaw = listWeekendScores[ListWeekendKey(listTitle: normalizedList, isWeekend: isWeekend)] ?? 0.0

        // Smooth tanh saturation so repeated events reinforce preferences without exploding scores.
        let eComponent = 9.0 * tanh(eRaw / 4.0)
        let lComponent = 6.0 * tanh(lRaw / 4.0)
        let wComponent = 3.0 * tanh(wRaw / 3.0)
        return max(-18.0, min(18.0, eComponent + lComponent + wComponent))
    }

    /// Human-readable summary of learned behavioral patterns for the Insights view.
    public func learnedInsights() -> [String] {
        guard totalSignals > 0 else {
            return ["Accept, complete, snooze, or drag scheduled blocks so Timeous can learn your best times."]
        }

        var lines: [String] = []
        for energy in EnergyLevel.allCases {
            let matching = energyHourScores.filter { $0.key.energy == energy }
            if let best = matching.max(by: { $0.value < $1.value }), best.value >= 1.2 {
                let startH = best.key.hourBucket
                let endH = min(24, startH + 2)
                lines.append(String(format: "You thrive on %@ tasks around %02d:00–%02d:00.", energy.displayName, startH, endH))
            }
            if let worst = matching.min(by: { $0.value < $1.value }), worst.value <= -1.2 {
                let startH = worst.key.hourBucket
                let endH = min(24, startH + 2)
                lines.append(String(format: "You usually defer %@ tasks around %02d:00–%02d:00.", energy.displayName, startH, endH))
            }
        }

        if lines.isEmpty {
            lines.append("Gathering patterns from \(totalSignals) recorded interaction\(totalSignals == 1 ? "" : "s").")
        }
        return lines
    }

    private static func weight(for action: FeedbackAction) -> Double {
        switch action {
        case .completed: 2.0
        case .moved: 1.4
        case .accepted: 1.2
        case .extended: 1.0
        case .splitAdjusted: 0.4
        case .snoozed: -0.9
        case .declined: -1.5
        }
    }
}
