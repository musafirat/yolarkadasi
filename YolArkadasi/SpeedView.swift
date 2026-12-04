import SwiftUI

/// Yönlendirme sırasında duran hız göstergesi: solda hız sınırı levhası (beyaz daire, kırmızı
/// halka), sağda anlık hız. Sınır aşılınca arka plan kırmızı olur. Tahmini sınırda halka kesik
/// çizgilidir. Sınır bilinmiyorsa yalnızca anlık hız görünür.
struct SpeedView: View {
    @State private var monitor = SpeedMonitor.shared

    var body: some View {
        let over = monitor.isOverLimit
        HStack(spacing: 8) {
            if let limit = monitor.limitKmh {
                Text("\(limit)")
                    .font(.title3.bold().monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(.black)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(.white))
                    .overlay(Circle().inset(by: 2.5).stroke(.red, style: StrokeStyle(
                        lineWidth: 5, dash: monitor.limitIsEstimate ? [5, 3] : [])))
            }
            VStack(spacing: -2) {
                Text("\(monitor.speedKmh)")
                    .font(.title2.bold().monospacedDigit())
                Text("km/s")
                    .font(.caption2)
            }
            .foregroundStyle(over ? .white : .primary)
            .padding(.trailing, 6)
        }
        .padding(4)
        .frame(minWidth: 64, minHeight: 54)
        .background(over ? Color.red : Color(.systemBackground), in: Capsule())
        .shadow(radius: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var text = "Hız \(monitor.speedKmh) kilometre"
        if let limit = monitor.limitKmh {
            text += monitor.limitIsEstimate ? ", tahmini sınır \(limit)" : ", sınır \(limit)"
        }
        return text
    }
}
