import ActivityKit
import Foundation

/// Yönlendirme sürerken kilit ekranında varış saatini ve sıradaki manevrayı gösterir.
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()

    private var activity: Activity<TripActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var lastInstruction = ""

    func start(destination: String, state: TripActivityAttributes.ContentState) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(
            attributes: TripActivityAttributes(destination: destination),
            content: ActivityContent(state: state, staleDate: nil)
        )
        lastInstruction = state.instruction
        lastUpdate = Date()
    }

    /// Manevra değişince hemen, yoksa en fazla 15 saniyede bir günceller.
    func update(_ state: TripActivityAttributes.ContentState) {
        guard let activity else { return }
        guard state.instruction != lastInstruction || Date().timeIntervalSince(lastUpdate) > 15 else { return }
        lastInstruction = state.instruction
        lastUpdate = Date()
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
