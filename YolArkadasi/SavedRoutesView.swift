import SwiftUI

struct SavedRoutesView: View {
    /// Rota başlatılınca menüyü kapatmak için.
    let onStart: () -> Void
    @State private var store = SavedRoutesStore.shared

    var body: some View {
        List {
            Section {
                ForEach(store.routes) { saved in
                    Button {
                        NavigationManager.shared.startSaved(saved.route, to: saved.place)
                        onStart()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(saved.place.name).font(.headline).foregroundStyle(.primary)
                            Text("\(formattedDistance(saved.route.distance)) · \(formattedTime(saved.route.expectedTravelTime)) · \(saved.date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { store.delete(at: $0) }
            } footer: {
                Text("Kayıtlı rotada sesli yönlendirme internetsiz çalışır. Harita görüntüsü iOS'un önbelleğinden gelir; daha önce görmediğin bölgede internet gerekebilir. Rotadan çıkarsan yeniden hesaplama da internet ister.")
            }
        }
        .overlay {
            if store.routes.isEmpty {
                ContentUnavailableView("Kayıtlı rota yok", systemImage: "bookmark",
                                       description: Text("Rota önizlemesinde yer işareti düğmesiyle kaydedebilirsin."))
            }
        }
        .navigationTitle("Kayıtlı rotalar")
    }
}
