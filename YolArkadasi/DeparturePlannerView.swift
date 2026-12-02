import SwiftUI

/// "Şu saatte çıkacağım": saat seçilir, o saatte uygulama yönlendirmeye geçer.
struct DeparturePlannerView: View {
    let place: Place
    let travelTime: TimeInterval
    let walking: Bool
    let onPlanned: () -> Void

    @State private var date = Date().addingTimeInterval(30 * 60)
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Çıkış", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    LabeledContent("Tahmini varış", value: date.addingTimeInterval(travelTime).formatted(date: .omitted, time: .shortened))
                } footer: {
                    Text("Bu saatte bildirim gelir. Uygulama açıksa yönlendirme kendiliğinden başlar, değilse bildirime dokununca doğrudan yönlendirme açılır.")
                }
            }
            .navigationTitle(place.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Planla") {
                        Task {
                            if await DepartureScheduler.shared.schedule(place, walking: walking, at: date) {
                                onPlanned()
                            } else {
                                failed = true
                            }
                        }
                    }
                }
            }
            .alert("Bildirim izni gerekli", isPresented: $failed) {
                Button("Tamam", role: .cancel) {}
            } message: {
                Text("Çıkış saatinde haber verebilmem için Ayarlar'dan Yol Arkadaşı bildirimlerini aç.")
            }
        }
        .presentationDetents([.medium])
    }
}
