import SwiftUI

/// Sık kullanılan bir yer için simge seçimi: dokunulabilir simge ızgarası.
struct IconPicker: View {
    @Binding var selection: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(Place.iconChoices, id: \.self) { icon in
                Button {
                    selection = icon
                } label: {
                    Image(systemName: icon)
                        .frame(width: 44, height: 44)
                        .background(selection == icon ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(selection == icon ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .foregroundStyle(selection == icon ? Color.accentColor : .primary)
                .accessibilityAddTraits(selection == icon ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// Uzun basma menüsü için: "Simge" alt menüsü.
struct IconMenu: View {
    let place: Place

    var body: some View {
        Menu("Simge", systemImage: place.symbol) {
            ForEach(Place.iconChoices, id: \.self) { icon in
                Button {
                    FavoritesStore.shared.setIcon(icon, for: place)
                } label: {
                    Image(systemName: icon)
                }
            }
        }
    }
}
