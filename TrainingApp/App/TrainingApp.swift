import SwiftUI
import UIKit

@main
struct TrainingApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    @State private var healthStore: HealthKitManager
    @State private var sync: SyncService
    @State private var planStore: PlanStore
    @State private var coachStore: CoachStore
    @State private var insightStore: InsightStore
    @State private var watchScheduler = WatchScheduler()
    @State private var router = AppRouter.shared

    init() {
        let health = HealthKitManager()
        let sync = SyncService()
        let coach = CoachStore(sync: sync)
        _healthStore = State(initialValue: health)
        _sync = State(initialValue: sync)
        _planStore = State(initialValue: PlanStore(sync: sync))
        _coachStore = State(initialValue: coach)
        _insightStore = State(initialValue: InsightStore(sync: sync))

        // Klockappen kan spegla sitt pass hit så fort röstcoachen startat den – ta emot det direkt.
        _ = LiveHeartRate.shared

        // Nytt pass i Hälsa (även när appen ligger i bakgrunden): synka och låt coachen fråga.
        health.observeNewWorkouts {
            guard sync.isSignedIn, health.state != .loading else { return }
            await health.refresh()
            // Låst telefon: Hälsa går inte att läsa. refreshOnActivate tar igen det när appen öppnas.
            guard health.state == .loaded else { return }
            let coachAsked = await sync.sync(
                workouts: health.workouts,
                samples: health.samples,
                daily: health.dailyMetrics
            )
            await coach.refresh()
            if coachAsked && UIApplication.shared.applicationState != .active {
                await Notifications.notifyCoachCheckin()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $router.selectedTab) {
                WorkoutListView()
                    .themedTabBar()
                    .tabItem { Label("Pass", systemImage: "list.bullet") }
                    .tag(AppTab.workouts)
                PlanView()
                    .themedTabBar()
                    .tabItem { Label("Plan", systemImage: "calendar") }
                    .tag(AppTab.plan)
                CoachView()
                    .themedTabBar()
                    .tabItem { Label("Coach", systemImage: "bubble.left.and.bubble.right") }
                    .badge(coachStore.unreadCount)
                    .tag(AppTab.coach)
                TrendsView()
                    .themedTabBar()
                    .tabItem { Label("Trender", systemImage: "chart.xyaxis.line") }
                    .tag(AppTab.trends)
            }
            .environment(healthStore)
            .environment(sync)
            .environment(planStore)
            .environment(coachStore)
            .environment(insightStore)
            .environment(watchScheduler)
            // Alltid mörk och sportig – färgerna kommer från ikonen (Theme).
            .preferredColorScheme(.dark)
            .tint(Theme.cyan)
            .task { await sync.observeAuthChanges() }
            // Ny plan eller godkänd ändring från coachen: lägg passen på klockan.
            .onChange(of: planStore.plan) { _, plan in
                Task { await watchScheduler.syncIfNeeded(plan) }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await refreshOnActivate() }
            }
        }
    }

    /// När appen öppnas igen: hämta nytt från Hälsa, synka och uppdatera plan och chatt.
    private func refreshOnActivate() async {
        // Även efter .failed: Hälsa går inte att läsa när telefonen är låst, så en bakgrundssynk
        // direkt efter ett pass kan ha misslyckats och ska då tas igen här.
        guard healthStore.state != .idle, healthStore.state != .loading else { return }
        await healthStore.refresh()
        guard healthStore.state == .loaded else { return }
        await sync.sync(workouts: healthStore.workouts, samples: healthStore.samples, daily: healthStore.dailyMetrics)
        await coachStore.refresh()
        await planStore.loadLatest()
        await watchScheduler.syncIfNeeded(planStore.plan)
    }
}
