import SwiftUI

/// Yönlendirme sırasında sol altta duran hız göstergesi: hız sınırı levhası gibi beyaz daire,
/// kırmızı halka; içinde anlık hız (sınırı aşınca kırmızı) ve altında küçük yazıyla sınır.
/// Tahmini sınırda halka kesik çizgili ve sınırın önünde "~" olur. Sınır bilinmiyorsa halka gridir.
struct SpeedView: View {
    @State private var monitor = SpeedMonitor.shared

    var body: some View {
        let limit = monitor.limitKmh
        VStack(spacing: -2) {
            Text("\(monitor.speedKmh)")
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(monitor.isOverLimit ? .red : .black)
            Text(limit.map { monitor.limitIsEstimate ? "~\($0)" : "sınır \($0)" } ?? "km/s")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.black.opacity(0.6))
        }
        .frame(width: 76, height: 76)
        .background(Circle().fill(.white))
        .overlay {
            if limit == nil {
                Circle().stroke(.gray.opacity(0.5), lineWidth: 2)
            } else {
                Circle().inset(by: 3.5).stroke(.red, style: StrokeStyle(
                    lineWidth: 7, dash: monitor.limitIsEstimate ? [6, 4] : []))
            }
        }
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
