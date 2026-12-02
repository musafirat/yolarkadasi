import SwiftUI
import MapKit

/// Gezi modu: "Bugün beni gezdir" önerileri.
struct OutingView: View {
    let onPick: (Place) -> Void

    @State private var range: OutingSuggester.Range = .near
    @State private var weather: OutingSuggester.Weather?
    @State private var items: [MKMapItem]?
    @Environment(\.dismiss) private var dismiss

    private var nav: NavigationManager { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Uzaklık", selection: $range) {
                        ForEach(OutingSuggester.Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if let weather {
                        Label("\(weather.description), \(Int(weather.temperature.rounded()))°C. "
                              + (weather.isGoodForOutdoors ? "Açık hava yerleri öneriyorum." : "Kapalı alanlar öneriyorum."),
                              systemImage: weather.isGoodForOutdoors ? "sun.max.fill" : "cloud.rain.fill")
                    }
                }
                Section {
                    if let items {
                        if items.isEmpty {
                            Text("Bu uzaklıkta öneri bulamadım.").foregroundStyle(.secondary)
                        }
                        ForEach(items, id: \.self) { item in
                            Button {
                                dismiss()
                                onPick(Place(item))
                            } label: {
                                HStack {
                                    Text(item.name ?? "İsimsiz").foregroundStyle(.primary)
                                    Spacer()
                                    if let here = nav.location, let there = item.placemark.location {
                                        Text(formattedDistance(here.distance(from: there))).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else {
                        ProgressView("Öneriler hazırlanıyor…")
                    }
                } footer: {
                    Text("Sadece seçtiğin uzaklıktaki yerler önerilir: yakın 15 km'ye, uzak 15-100 km arasına kadar.")
                }
            }
            .navigationTitle("Gezi modu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Yenile", systemImage: "arrow.clockwise") { Task { await load() } }
                }
            }
        }
        .task(id: range) { await load() }
    }

    private func load() async {
        items = nil
        guard let location = nav.location else {
            items = []
            return
        }
        if weather == nil {
            weather = await OutingSuggester.weather(at: location.coordinate)
        }
        // Hava bilgisi alınamazsa açık hava varsayılır.
        let outdoors = weather?.isGoodForOutdoors ?? true
        items = await OutingSuggester.suggestions(near: location, range: range, outdoors: outdoors)
    }
}
