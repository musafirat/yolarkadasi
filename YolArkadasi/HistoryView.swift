import SwiftUI

/// Yolculuk geçmişi ve toplam istatistikler.
struct HistoryView: View {
    @State private var recorder = TripRecorder.shared

    var body: some View {
        List {
            Section("Toplam") {
                LabeledContent("Yolculuk", value: "\(recorder.trips.count)")
                LabeledContent("Mesafe", value: formattedDistance(recorder.totalDistance))
                LabeledContent("Süre", value: formattedTime(recorder.totalDuration))
                if recorder.totalDuration > 0 {
                    LabeledContent("Ortalama hız", value: "\(Int((recorder.totalDistance / recorder.totalDuration * 3.6).rounded())) km/s")
                }
            }
            Section("Yolculuklar") {
                if recorder.trips.isEmpty {
                    Text("Henüz kayıtlı yolculuk yok. Yönlendirmeyle yaptığın yolculuklar burada görünür.")
                        .foregroundStyle(.secondary)
                }
                ForEach(recorder.trips) { trip in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(trip.destination).font(.headline)
                        Text(trip.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(formattedDistance(trip.distance)) · \(formattedTime(trip.duration)) · ort. \(trip.averageSpeedKmh) km/s · en yüksek \(trip.maxSpeedKmh) km/s")
                            .font(.caption)
                    }
                }
                .onDelete { recorder.delete(at: $0) }
            }
        }
        .navigationTitle("Yolculuk geçmişi")
    }
}
