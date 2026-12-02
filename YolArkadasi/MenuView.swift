import SwiftUI

/// Ayarlar ve diğer ekranlara açılan menü.
struct MenuView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink("Bugün nereye gitsem?") {
                        OutingView { place in
                            dismiss()
                            Task {
                                try? await NavigationManager.shared.preview(to: place, by: .automobile)
                            }
                        }
                    }
                    NavigationLink("Sık kullanılanlar") {
                        FavoritesView()
                    }
                    NavigationLink("Kayıtlı rotalar") {
                        SavedRoutesView { dismiss() }
                    }
                    NavigationLink("Yolculuk geçmişi") {
                        HistoryView()
                    }
                }
                Section("Ayarlar") {
                    NavigationLink("Akaryakıt markalarım") {
                        BrandPickerView(kind: .fuel)
                    }
                    NavigationLink("Otopark işletmecileri") {
                        BrandPickerView(kind: .parking)
                    }
                }
            }
            .navigationTitle("Menü")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
        }
    }
}

/// Çoklu seçim: sadece seçilen markaların istasyonları / otoparkları gösterilir.
struct BrandPickerView: View {
    let kind: POIKind
    @State private var settings = SettingsStore.shared
    @State private var newName = ""

    private var names: [String] { kind == .fuel ? settings.fuelBrands : settings.parkingOperators }
    private var selected: Set<String> { kind == .fuel ? settings.selectedFuelBrands : settings.selectedParkingOperators }

    var body: some View {
        List {
            Section {
                ForEach(names, id: \.self) { name in
                    Button {
                        kind == .fuel ? settings.toggleFuelBrand(name) : settings.toggleParkingOperator(name)
                    } label: {
                        HStack {
                            Text(name).foregroundStyle(.primary)
                            Spacer()
                            if selected.contains(name) {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            } footer: {
                Text(selected.isEmpty ? "Hiçbiri seçili değilse hepsi gösterilir." : "Sadece seçtiklerin gösterilir.")
            }
            Section("Listede yoksa ekle") {
                HStack {
                    TextField("Ad", text: $newName)
                    Button("Ekle") {
                        kind == .fuel ? settings.addFuelBrand(newName) : settings.addParkingOperator(newName)
                        newName = ""
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationTitle(kind == .fuel ? "Akaryakıt markalarım" : "Otopark işletmecileri")
    }
}
