import SwiftUI

/// Adres ya da yer adı yazarak ekleme: ara, seç, adını ver, kaydet.
/// Sık kullanılanlara yer ya da kayıtlı rotalara bulunduğun yerden rota ekler.
struct AddPlaceView: View {
    enum Purpose { case favorite, savedRoute }
    var purpose: Purpose = .favorite

    @State private var walking = false
    @State private var saving = false
    @State private var routeFailed = false
    @State private var completer = SearchCompleter()
    @State private var query = ""
    @State private var selected: Place?
    @State private var name = ""
    @State private var icon = "star.fill"
    @State private var notFound = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let selected {
                    Section("Adı") {
                        TextField("ör. Annemler, Spor salonu", text: $name)
                    }
                    if purpose == .favorite {
                        Section("Simge") {
                            IconPicker(selection: $icon)
                        }
                    }
                    if purpose == .savedRoute {
                        Section {
                            Picker("Ulaşım", selection: $walking) {
                                Label("Araç", systemImage: "car.fill").tag(false)
                                Label("Yürüyüş", systemImage: "figure.walk").tag(true)
                            }
                            .pickerStyle(.segmented)
                        } footer: {
                            Text("Rota bulunduğun yerden hesaplanır.")
                        }
                    }
                    Section {
                        Text(selected.name)
                        Button("Başka bir yer seç") {
                            self.selected = nil
                        }
                    }
                } else {
                    Section {
                        TextField("Adres ya da yer adı", text: $query)
                            .autocorrectionDisabled()
                    }
                    Section {
                        ForEach(completer.suggestions, id: \.self) { suggestion in
                            Button {
                                Task {
                                    if let place = await SearchCompleter.place(for: suggestion) {
                                        selected = place
                                        name = suggestion.title
                                    } else {
                                        notFound = true
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.title).foregroundStyle(.primary)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(purpose == .favorite ? "Sık kullanılan ekle" : "Rota ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Kaydet") { Task { await save() } }
                            .disabled(selected == nil)
                    }
                }
            }
            .onChange(of: query) { _, text in
                completer.update(text, region: nil)
            }
            .alert("Bu yer bulunamadı.", isPresented: $notFound) {
                Button("Tamam", role: .cancel) {}
            }
            .alert("Rota hesaplanamadı. Konum iznini ve interneti kontrol et.", isPresented: $routeFailed) {
                Button("Tamam", role: .cancel) {}
            }
        }
    }

    private func save() async {
        guard var place = selected else { return }
        switch purpose {
        case .favorite:
            place.icon = icon
            FavoritesStore.shared.addFavorite(place, name: name)
        case .savedRoute:
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { place.name = trimmed }
            saving = true
            defer { saving = false }
            guard let route = try? await NavigationManager.shared.routeForSaving(to: place, walking: walking) else {
                routeFailed = true
                return
            }
            SavedRoutesStore.shared.save(route, to: place)
        }
        dismiss()
    }
}
