import SwiftUI

/// Ev, iş ve sık kullanılan yerler; dokununca rota, kaydırınca silinir.
struct FavoritesView: View {
    let onPick: (Place) -> Void
    @State private var store = FavoritesStore.shared

    var body: some View {
        List {
            Section {
                row("Ev", systemImage: "house.fill", place: store.home) { store.setHome(nil) }
                row("İş", systemImage: "briefcase.fill", place: store.work) { store.setWork(nil) }
            } footer: {
                Text("Ev ve işi ana ekrandaki \"Ev ekle\" / \"İş ekle\" düğmesiyle ayarlarsın; değiştirmek için düğmeye uzun bas.")
            }
            Section {
                ForEach(store.favorites) { place in
                    Button {
                        onPick(place)
                    } label: {
                        Label(place.name, systemImage: "star.fill").foregroundStyle(.primary)
                    }
                }
                .onDelete { store.removeFavorites(at: $0) }
            } header: {
                Text("Sık kullanılanlar")
            } footer: {
                Text("Eklemek için bir arama sonucuna ya da son gidilen bir yere uzun bas. Bir yere ikinci kez gidince uygulama da sorar.")
            }
        }
        .navigationTitle("Sık kullanılanlar")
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
