import SwiftUI
import MapKit

enum POIKind: String, Identifiable {
    case fuel, charging, parking
    var id: String { rawValue }

    var title: String {
        switch self {
        case .fuel: "Yol üstü benzinlikler"
        case .charging: "Yol üstü şarj istasyonları"
        case .parking: "Hedefe yakın otoparklar"
        }
    }

    var category: MKPointOfInterestCategory {
        switch self {
        case .fuel: .gasStation
        case .charging: .evCharger
        case .parking: .parking
        }
    }
}

/// Benzinlik, şarj istasyonu ya da otopark listesi. Seçilen yer `onPick` ile döner.
struct POIListView: View {
    let kind: POIKind
    let onPick: (Place) -> Void

    @State private var items: [MKMapItem]?
    @State private var settings = SettingsStore.shared
    @Environment(\.dismiss) private var dismiss

    private var nav: NavigationManager { .shared }

    private var filterNote: String? {
        switch kind {
        case .fuel:
            settings.selectedFuelBrands.isEmpty ? nil : "Sadece: " + settings.selectedFuelBrands.sorted().joined(separator: ", ")
        case .parking:
            settings.selectedParkingOperators.isEmpty ? nil : "Sadece: " + settings.selectedParkingOperators.sorted().joined(separator: ", ")
        case .charging:
            nil
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let items {
                    if items.isEmpty {
                        ContentUnavailableView("Bulunamadı", systemImage: "mappin.slash",
                                               description: Text(filterNote.map { "\($0). Ayarlardan marka seçimini değiştirebilirsin." } ?? "Yakında sonuç yok."))
                    } else {
                        List {
                            if let filterNote {
                                Text(filterNote).font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(items, id: \.self) { item in
                                Button {
                                    dismiss()
                                    onPick(Place(item))
                                } label: {
                                    HStack {
                                        Text(item.name ?? "İsimsiz")
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if let distance = distance(to: item) {
                                            Text(formattedDistance(distance))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else {
                    ProgressView("Aranıyor…")
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    private func distance(to item: MKMapItem) -> CLLocationDistance? {
        guard let here = nav.location, let there = item.placemark.location else { return nil }
        return here.distance(from: there)
    }

    private func load() async {
        var found: [MKMapItem]
        switch kind {
        case .fuel, .charging:
            guard let route = nav.route else { items = []; return }
            found = await POISearch.alongRoute(route, category: kind.category)
        case .parking:
            guard let destination = nav.destination else { items = []; return }
            found = await POISearch.near(destination.coordinate, radius: 1000, category: kind.category)
        }
        switch kind {
        case .fuel:
            found = found.filter { SettingsStore.matches($0.name ?? "", any: settings.selectedFuelBrands) }
        case .parking:
            found = found.filter { SettingsStore.matches($0.name ?? "", any: settings.selectedParkingOperators) }
        case .charging:
            break
        }
        // Otoparkta hedefe, diğerlerinde bulunduğun yere yakın olan önce.
        let reference = kind == .parking ? nav.destination?.location : nav.location
        if let reference {
            found.sort {
                ($0.placemark.location?.distance(from: reference) ?? .greatestFiniteMagnitude)
                    < ($1.placemark.location?.distance(from: reference) ?? .greatestFiniteMagnitude)
            }
        }
        items = found
    }
}
