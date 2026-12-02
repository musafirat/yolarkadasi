import SwiftUI

/// "Şu saatte çıkacağım" ya da "şu saatte orada olmalıyım": trafiğe göre çıkış saati, o saatte yönlendirme.
struct DeparturePlannerView: View {
    let place: Place
    let travelTime: TimeInterval
    let walking: Bool
    let onPlanned: () -> Void

    private enum Mode { case depart, arrive }

    @State private var mode = Mode.depart
    @State private var date = Date().addingTimeInterval(30 * 60)
    /// Seçilen saatteki trafik tahminiyle süre (hesaplanınca).
    @State private var trafficTime: TimeInterval?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    /// Varışa göre planlarken 5 dakika pay bırakılır.
    private let buffer: TimeInterval = 5 * 60

    private var duration: TimeInterval { trafficTime ?? travelTime }
    private var departure: Date { mode == .depart ? date : date.addingTimeInterval(-duration - buffer) }
    private var extraMinutes: Int { Int(((trafficTime ?? travelTime) - travelTime) / 60) }

    private var trafficNote: String? {
        guard extraMinutes >= 5 else { return nil }
        return "Bu saatte trafik yoğun, yol yaklaşık \(extraMinutes) dk daha uzun sürer."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Plan", selection: $mode) {
                        Text("Çıkış saati").tag(Mode.depart)
                        Text("Varış saati").tag(Mode.arrive)
                    }
                    .pickerStyle(.segmented)
                    DatePicker(mode == .depart ? "Çıkış" : "Varmak istediğim", selection: $date, in: Date()...,
                               displayedComponents: [.date, .hourAndMinute])
                    if mode == .depart {
                        LabeledContent("Tahmini varış", value: time(date.addingTimeInterval(duration)))
                    } else {
                        LabeledContent("Çıkman gereken", value: time(departure))
                            .bold()
                    }
                    if trafficTime == nil {
                        Text("Trafik tahmini hesaplanıyor…").font(.caption).foregroundStyle(.secondary)
                    } else if let trafficNote {
                        Label(trafficNote, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                    if mode == .arrive && departure < Date() {
                        Text("Bu saate yetişmek için hemen çıkmalısın.")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("15 dakika önce ve çıkış saatinde haber veririm. Uygulama açıksa yönlendirme kendiliğinden başlar, değilse bildirime dokununca doğrudan açılır.")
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
                            let start = max(departure, Date().addingTimeInterval(60))
                            if await DepartureScheduler.shared.schedule(place, walking: walking, at: start, note: trafficNote) {
                                onPlanned()
                            } else {
                                failed = true
                            }
                        }
                    }
                }
            }
            .task(id: "\(mode == .depart)-\(date.timeIntervalSince1970)") {
                // Seçim değiştikçe trafik tahminini yenile (kısa bekleme: kaydırırken her dakika istek atılmasın).
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                let guess = mode == .depart ? date : date.addingTimeInterval(-travelTime - buffer)
                trafficTime = await DepartureScheduler.travelTime(to: place, walking: walking, departure: guess)
            }
            .alert("Bildirim izni gerekli", isPresented: $failed) {
                Button("Tamam", role: .cancel) {}
            } message: {
                Text("Çıkış saatinde haber verebilmem için Ayarlar'dan Yol Arkadaşı bildirimlerini aç.")
            }
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
