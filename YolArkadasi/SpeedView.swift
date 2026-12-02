import SwiftUI

/// Yönlendirme sırasında sol altta duran hız göstergesi ve hız sınırı levhası.
struct SpeedView: View {
    @State private var monitor = SpeedMonitor.shared

    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 0) {
                Text("\(monitor.speedKmh)")
                    .font(.title2.bold().monospacedDigit())
                Text("km/s")
                    .font(.caption2)
            }
            .frame(width: 64, height: 64)
            .foregroundStyle(monitor.isOverLimit ? .white : .primary)
            .background(monitor.isOverLimit ? Color.red : Color(.systemBackground), in: Circle())
            .shadow(radius: 2)

            if let limit = monitor.limitKmh {
                Text("\(limit)")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(.black)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(.white))
                    .overlay(Circle().stroke(.red, lineWidth: 6))
            }
        }
    }
}
