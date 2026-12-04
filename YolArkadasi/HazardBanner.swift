import SwiftUI

/// Yönlendirme ekranının üstünde birkaç saniye görünen "Okul bölgesi" / "Yaya geçidi" uyarısı.
struct HazardBanner: View {
    @State private var monitor = HazardMonitor.shared

    var body: some View {
        Group {
            if let alert = monitor.alert {
                HStack(spacing: 12) {
                    Image(systemName: alert.kind.symbol)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(Color.yellow, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.red, lineWidth: 3))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(alert.kind.title).font(.title3.weight(.bold))
                        if alert.distance >= 20 {
                            Text("\(alert.distance) m ileride").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.spring(duration: 0.35), value: monitor.alert)
    }
}
