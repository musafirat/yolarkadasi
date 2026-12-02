import ActivityKit
import SwiftUI
import WidgetKit

/// Kilit ekranında ve Dynamic Island'da varış saati ve sıradaki manevra.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(context.attributes.destination).font(.headline)
                    Spacer()
                    Text("Varış ") + Text(context.state.eta, style: .time)
                }
                Text("\(shortDistance(context.state.distanceToManeuver)) · \(context.state.instruction)")
                    .font(.subheadline)
                    .lineLimit(2)
            }
            .padding()
            .foregroundStyle(.white)
            .activityBackgroundTint(brandBlue)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(shortDistance(context.state.distanceToManeuver)).font(.title3.bold())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.eta, style: .time)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.instruction).lineLimit(2)
                }
            } compactLeading: {
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
            } compactTrailing: {
                Text(shortDistance(context.state.distanceToManeuver))
            } minimal: {
                Image(systemName: "location.north.fill")
            }
        }
    }
}
