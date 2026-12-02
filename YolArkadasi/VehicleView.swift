import SwiftUI

/// Araç listesi, seçili araç ve yakıt fiyatları.
struct VehicleView: View {
    @Bindable private var store = VehicleStore.shared
    @State private var editing: Vehicle?

    var body: some View {
        List {
            Section {
                if store.vehicles.isEmpty {
                    Text("Araç ekle, rotalarda tahmini yakıt ve maliyeti göstereyim.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.vehicles) { vehicle in
                    Button {
                        store.selectedID = vehicle.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vehicle.name).foregroundStyle(.primary)
                                Text("\(vehicle.fuel.title) · \(vehicle.consumption.formatted()) \(vehicle.fuel.unit)/100 km")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.selected?.id == vehicle.id {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button("Düzenle") { editing = vehicle }
                    }
                }
                .onDelete { store.delete(at: $0) }
                Button("Araç ekle", systemImage: "plus") {
                    editing = Vehicle(name: "", fuel: .gasoline, consumption: 7)
                }
            } header: {
                Text("Araçlarım")
            } footer: {
                Text("Dokunarak seç, sağa kaydırarak düzenle.")
            }
            Section {
                ForEach(FuelType.allCases) { fuel in
                    LabeledContent("\(fuel.title) (₺/\(fuel.unit))") {
                        TextField("Fiyat", value: Binding(
                            get: { store.price(for: fuel) },
                            set: { store.setPrice($0, for: fuel) }
                        ), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    }
                }
            } header: {
                Text("Yakıt fiyatları")
            } footer: {
                Text("Pompadaki güncel fiyatı yazarsan tahmin daha doğru olur.")
            }
        }
        .navigationTitle("Aracım ve yakıt")
        .sheet(item: $editing) { vehicle in
            VehicleEditor(vehicle: vehicle) { store.save($0) }
        }
    }
}

private struct VehicleEditor: View {
    @State var vehicle: Vehicle
    let onSave: (Vehicle) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ad (ör. Clio)", text: $vehicle.name)
                Picker("Yakıt", selection: $vehicle.fuel) {
                    ForEach(FuelType.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Tüketim (\(vehicle.fuel.unit)/100 km)") {
                    TextField("7", value: $vehicle.consumption, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }
            .navigationTitle("Araç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        onSave(vehicle)
                        dismiss()
                    }
                    .disabled(vehicle.name.trimmingCharacters(in: .whitespaces).isEmpty || vehicle.consumption <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
