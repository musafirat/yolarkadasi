import SwiftUI
import MapKit

/// Gezi modu: "Bugün beni gezdir" önerileri.
struct OutingView: View {
    let onPick: (Place) -> Void

    @State private var range: OutingSuggester.Range = .near
    @State private var kind: OutingSuggester.Kind = .forNow
    @State private var weather: OutingSuggester.Weather?
    @State private var items: [MKMapItem]?
    /// Yemek önerilerinde günün önerisi: her gün farklı yer.
    @State private var todaysPick: MKMapItem?
    @Environment(\.dismiss) private var dismiss

    private var nav: NavigationManager { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if OutingSuggester.Kind.available.count > 1 {
                        Picker("Ne için", selection: $kind) {
                            ForEach(OutingSuggester.Kind.available) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Uzaklık", selection: $range) {
                        ForEach(OutingSuggester.Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if kind == .tour, let weather {
                        Label("\(weather.description), \(Int(weather.temperature.rounded()))°C. "
                              + (weather.isGoodForOutdoors ? "Açık hava yerleri öneriyorum." : "Kapalı alanlar öneriyorum."),
                              systemImage: weather.isGoodForOutdoors ? "sun.max.fill" : "cloud.rain.fill")
                    }
                }
                if let todaysPick {
                    Section("Bugünün önerisi") {
                        itemRow(todaysPick)
                    }
                }
                Section {
                    if let items {
                        if items.isEmpty {
                            Text("Bu uzaklıkta öneri bulamadım.").foregroundStyle(.secondary)
                        }
                        ForEach(items.filter { $0.name != todaysPick?.name }, id: \.self) { item in
                            itemRow(item)
                        }
                    } else {
                        ProgressView("Öneriler hazırlanıyor…")
                    }
                } footer: {
                    Text("Sadece seçtiğin uzaklıktaki yerler önerilir: yakın 15 km'ye, uzak 15-100 km arasına kadar. Yemek önerilerinde her gün farklı bir yer seçilir; son 7 günde önerilen ya da gittiğin yer tekrar edilmez. Kahvaltı, öğle ve akşam yemeği önerileri Menü > Öneriler'den kapatılabilir.")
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
        .task(id: "\(range.rawValue)-\(kind.rawValue)") { await load() }
    }

    private func itemRow(_ item: MKMapItem) -> some View {
        Button {
            if let name = item.name { OutingSuggester.remember(name, kind: kind) }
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

    private func load() async {
        items = nil
        todaysPick = nil
        guard let location = nav.location else {
            items = []
            return
        }
        if weather == nil {
            weather = await OutingSuggester.weather(at: location.coordinate)
        }
        // Hava bilgisi alınamazsa açık hava varsayılır.
        let outdoors = weather?.isGoodForOutdoors ?? true
        let found = await OutingSuggester.suggestions(near: location, range: range, kind: kind, outdoors: outdoors)
        if kind.isMeal {
            todaysPick = OutingSuggester.todaysPick(from: found, kind: kind, range: range)
        }
        items = found
    }
}
