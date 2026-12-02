import SwiftUI

/// Adres ya da yer adı yazarak sık kullanılanlara ekleme: ara, seç, adını ver, kaydet.
struct AddPlaceView: View {
    @State private var completer = SearchCompleter()
    @State private var query = ""
    @State private var selected: Place?
    @State private var name = ""
    @State private var notFound = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let selected {
                    Section("Adı") {
                        TextField("ör. Annemler, Spor salonu", text: $name)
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
            .navigationTitle("Sık kullanılan ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        if let selected {
                            FavoritesStore.shared.addFavorite(selected, name: name)
                        }
                        dismiss()
                    }
                    .disabled(selected == nil)
                }
            }
            .onChange(of: query) { _, text in
                completer.update(text, region: nil)
            }
            .alert("Bu yer bulunamadı.", isPresented: $notFound) {
                Button("Tamam", role: .cancel) {}
            }
        }
    }
}
