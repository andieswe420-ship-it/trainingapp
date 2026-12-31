import Charts
import HealthKit
import SwiftUI

/// Ett genomfört pass: nyckeltal, pulskurva, tid per pulsnivå, löpdynamik och coachens anteckning.
struct WorkoutDetailView: View {
    let workout: WorkoutSummary

    @Environment(HealthKitManager.self) private var health
    @Environment(SyncService.self) private var sync
    @Environment(CoachStore.self) private var coach

    /// nil medan kurvan hämtas från Hälsa.
    @State private var curve: [HeartRatePoint]?
    @State private var note: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                metricsCard
                if let note { noteCard(note) }
                if workout.averageHeartRate != nil {
                    curveCard
                    levelsCard
                }
                detailsCard
                Button {
                    coach.prefill = question
                    AppRouter.shared.selectedTab = .coach
                } label: {
                    Label("Fråga coachen om passet", systemImage: "bubble.left.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .themedScreen()
        .navigationTitle(workout.activityName)
        .navigationBarTitleDisplayMode(.inline)
        .task { curve = await health.heartRateCurve(for: workout) }
        .task {
            guard sync.isSignedIn else { return }
            note = try? await sync.fetchWorkoutNote(id: workout.id)
        }
    }

    // MARK: - Nyckeltal

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: workout.symbolName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.cyan)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Theme.cyan.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.start.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalizedFirst)
                    .font(.title3.weight(.bold))
                Text("\(clock(workout.start))–\(clock(workout.end))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private var metricsCard: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 18) {
            MetricView(value: WorkoutRow.durationText(workout.duration), label: "Tid")
            if let distance {
                MetricView(value: decimalText(distance / 1000, decimals: 2), label: "km")
                if let speed { MetricView(value: speed.value, label: speed.label) }
            }
            if let average = workout.averageHeartRate {
                MetricView(value: whole(average), label: "Snittpuls")
            }
            if let highest = workout.maxHeartRate {
                MetricView(value: whole(highest), label: "Maxpuls")
            }
            if let energy = workout.activeEnergyKcal {
                MetricView(value: whole(energy), label: "kcal")
            }
        }
        .padding(.vertical, 4)
        .card(raised: true)
    }

    private func noteCard(_ note: String) -> some View {
        VStack(spacing: 8) {
            SectionTitle("Så här var passet")
            Label(note, systemImage: "quote.bubble.fill")
                .font(.callout)
                .card()
        }
    }

    // MARK: - Puls

    private var curveCard: some View {
        VStack(spacing: 8) {
            SectionTitle("Puls under passet")
            Group {
                if let curve, curve.count > 1 {
                    chart(curve)
                } else if curve == nil {
                    ProgressView()
                } else {
                    Text("Hälsa har ingen pulskurva för det här passet.")
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .card()
        }
    }

    private func chart(_ points: [HeartRatePoint]) -> some View {
        let low = (points.map(\.bpm).min() ?? 60) - 10
        let high = (points.map(\.bpm).max() ?? 180) + 5
        return Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Minut", point.seconds / 60),
                    yStart: .value("Botten", low),
                    yEnd: .value("Puls", point.bpm)
                )
                .foregroundStyle(
                    LinearGradient(colors: [Theme.cyan.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                )
                LineMark(x: .value("Minut", point.seconds / 60), y: .value("Puls", point.bpm))
                    .foregroundStyle(Theme.cyan)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let average = workout.averageHeartRate {
                RuleMark(y: .value("Snitt", average))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartYScale(domain: low...high)
        .chartXScale(domain: 0...(workout.end.timeIntervalSince(workout.start) / 60))
        .chartXAxisLabel("min")
        .accessibilityLabel("Pulskurva")
    }

    /// Tid i varje 10-bpm-intervall, högst puls överst.
    @ViewBuilder
    private var levelsCard: some View {
        let levels = workout.heartRateBuckets.filter { $0.value >= 30 }.sorted { $0.key > $1.key }
        if let longest = levels.map(\.value).max() {
            VStack(spacing: 8) {
                SectionTitle("Tid per pulsnivå")
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(levels, id: \.key) { bpm, seconds in
                        HStack(spacing: 10) {
                            Text("\(bpm)–\(bpm + 9)")
                                .frame(width: 66, alignment: .leading)
                                .foregroundStyle(Theme.secondaryText)
                            GeometryReader { geometry in
                                let share = CGFloat(seconds / longest)
                                Capsule()
                                    .fill(zoneColor(Double(bpm) + 5))
                                    .frame(width: max(6, geometry.size.width * share))
                            }
                            .frame(height: 10)
                            Text(WorkoutRow.durationText(seconds))
                                .frame(width: 58, alignment: .trailing)
                        }
                        .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                        .accessibilityElement(children: .combine)
                    }
                    if let maxHeartRate {
                        Text("Färgen visar pulszonen, från lätt (cyan) till maximalt (rött). Zonerna är uppskattade från din högsta uppmätta puls, \(whole(maxHeartRate)).")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .card()
            }
        }
    }

    // MARK: - Detaljer

    @ViewBuilder
    private var detailsCard: some View {
        let rows = detailRows
        if !rows.isEmpty {
            VStack(spacing: 8) {
                SectionTitle(workout.runningPowerWatts == nil ? "Detaljer" : "Löpdynamik")
                VStack(spacing: 12) {
                    ForEach(rows, id: \.label) { row in
                        HStack {
                            Text(row.label)
                                .foregroundStyle(Theme.secondaryText)
                            Spacer()
                            Text(row.value)
                                .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
            }
        }
    }

    private var detailRows: [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = []
        if let power = workout.runningPowerWatts { rows.append(("Kraft", "\(whole(power)) W")) }
        if let stride = workout.strideLengthMeters { rows.append(("Steglängd", "\(decimalText(stride, decimals: 2)) m")) }
        if let contact = workout.groundContactMs { rows.append(("Markkontakt", "\(whole(contact)) ms")) }
        if let bounce = workout.verticalOscillationCm { rows.append(("Vertikal rörelse", "\(decimalText(bounce)) cm")) }
        if let recovery = workout.heartRateRecovery { rows.append(("Pulsåterhämtning, 1 min", "\(whole(recovery)) slag")) }
        return rows
    }

    // MARK: - Hjälpfunktioner

    private var distance: Double? {
        workout.distanceMeters.flatMap { $0 > 100 ? $0 : nil }
    }

    /// Tempo för löpning och gång, fart för övriga aktiviteter med distans.
    private var speed: (value: String, label: String)? {
        guard let distance, workout.duration > 0 else { return nil }
        switch workout.activityType {
        case .running, .walking, .hiking:
            let total = Int((workout.duration / (distance / 1000)).rounded())
            return (String(format: "%d:%02d", total / 60, total % 60), "min/km")
        default:
            return (decimalText(distance / 1000 / (workout.duration / 3600)), "km/h")
        }
    }

    private var maxHeartRate: Double? {
        health.workouts.compactMap(\.maxHeartRate).max()
    }

    private func zoneColor(_ bpm: Double) -> Color {
        guard let maxHeartRate else { return Theme.cyan }
        switch HeartRateCurve.zone(bpm: bpm, maxHeartRate: maxHeartRate) {
        case 1: return Theme.cyan.opacity(0.5)
        case 2: return Theme.cyan
        case 3: return Theme.blue
        case 4: return .orange
        default: return Theme.hot
        }
    }

    private var question: String {
        let day = workout.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return "Vad säger du om passet \(day) kl. \(clock(workout.start)) (\(workout.activityName.lowercased()))?"
    }

    private func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func whole(_ value: Double) -> String { "\(Int(value.rounded()))" }
}

private extension String {
    /// "onsdag 30 december" → "Onsdag 30 december".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
