import SwiftUI

/// Ev, iş ve sık kullanılan yerler; dokununca rota, kaydırınca silinir.
struct FavoritesView: View {
    let onPick: (Place) -> Void
    @State private var store = FavoritesStore.shared
    @State private var showAdd = false
    @State private var filter = ""

    /// Arama kutusuna yazılana göre; boşsa hepsi.
    private var shown: [Place] {
        filter.isEmpty ? store.favorites : store.favorites.filter { FavoritesStore.matches($0.name, query: filter) }
    }

    var body: some View {
        List {
            Section {
                row("Ev", systemImage: "house.fill", place: store.home) { store.setHome(nil) }
                row("İş", systemImage: "briefcase.fill", place: store.work) { store.setWork(nil) }
            } footer: {
                Text("Ev ve işi ana ekrandaki \"Ev ekle\" / \"İş ekle\" düğmesiyle ayarlarsın; değiştirmek için düğmeye uzun bas.")
            }
            Section {
                ForEach(shown) { place in
                    Button {
                        onPick(place)
                    } label: {
                        Label(place.name, systemImage: place.symbol).foregroundStyle(.primary)
                    }
                    .contextMenu { IconMenu(place: place) }
                }
                .onDelete { offsets in
                    let places = offsets.map { shown[$0] }
                    places.forEach(store.removeFavorite)
                }
            } header: {
                Text("Sık kullanılanlar")
            } footer: {
                Text("Sağ üstteki + ile adres yazarak ekleyebilirsin. Arama sonucuna ya da son gidilen bir yere uzun basarak da eklenir. Bir yere ikinci kez gidince uygulama da sorar.")
            }
        }
        .navigationTitle("Sık kullanılanlar")
        .searchable(text: $filter, prompt: "Ara: annem, spor…")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ekle", systemImage: "plus") { showAdd = true }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddPlaceView()
        }
    }

    @ViewBuilder
    private func row(_ title: String, systemImage: String, place: Place?, remove: @escaping () -> Void) -> some View {
        if let place {
            Button {
                onPick(place)
            } label: {
                Label(title, systemImage: systemImage).foregroundStyle(.primary)
            }
            .swipeActions {
                Button("Kaldır", role: .destructive, action: remove)
            }
        } else {
            Label("\(title) ayarlanmadı", systemImage: systemImage).foregroundStyle(.secondary)
        }
    }
}
