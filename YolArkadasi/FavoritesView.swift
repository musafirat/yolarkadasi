import SwiftUI

/// Sık kullanılan yerleri listeler; kaydırarak silinir.
struct FavoritesView: View {
    @State private var store = FavoritesStore.shared

    var body: some View {
        List {
            Section {
                ForEach(store.favorites) { place in
                    Label(place.name, systemImage: "star.fill")
                }
                .onDelete { store.removeFavorites(at: $0) }
            } footer: {
                Text("Eklemek için bir arama sonucuna uzun bas ve \"Sık kullanılanlara ekle\"yi seç. Bir yere ikinci kez gidince uygulama da sorar.")
            }
        }
        .overlay {
            if store.favorites.isEmpty {
                ContentUnavailableView("Sık kullanılan yer yok", systemImage: "star")
            }
        }
        .navigationTitle("Sık kullanılanlar")
    }
}
