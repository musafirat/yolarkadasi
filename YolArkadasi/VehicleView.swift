import SwiftUI

/// Araç listesi, seçili araç ve yakıt fiyatları.
struct VehicleView: View {
    @Bindable private var store = VehicleStore.shared
    @State private var editing: Vehicle?
    @State private var showFuelLog = false
    @State private var refreshing = false
    @State private var refreshFailed = false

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
            if let vehicle = store.selected {
                Section {
                    Button("Yakıt aldım", systemImage: "fuelpump.fill") { showFuelLog = true }
                    if let measured = store.measuredConsumption(for: vehicle.id) {
                        LabeledContent("Ölçülen tüketim", value: "\(measured.formatted(.number.precision(.fractionLength(1)))) \(vehicle.fuel.unit)/100 km")
                    }
                    ForEach(store.entries(for: vehicle.id).prefix(10)) { entry in
                        LabeledContent(entry.date.formatted(date: .abbreviated, time: .omitted)) {
                            Text("\(entry.amount.formatted()) \(vehicle.fuel.unit) · \(entry.cost.formatted(.number.precision(.fractionLength(0)))) ₺\(entry.fullTank ? " · full" : "")")
                        }
                    }
                } header: {
                    Text("Dolumlar: \(vehicle.name)")
                } footer: {
                    Text("İki \"depo full\" dolum arasında gerçek tüketim hesaplanır ve tahminler buna göre düzelir. Ödediğin tutar da yakıt fiyatını günceller.")
                }
                MaintenanceSummary(vehicle: vehicle)
            }
            Section {
                ForEach(FuelType.allCases) { fuel in
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent("\(fuel.title) (₺/\(fuel.unit))") {
                            TextField("Gir", value: Binding(
                                get: { store.price(for: fuel) },
                                set: { store.setPrice($0, for: fuel) }
                            ), format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        }
                        if let note = sourceNote(fuel) {
                            Text(note).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button {
                    Task {
                        refreshing = true
                        refreshFailed = false
                        if let location = NavigationManager.shared.location {
                            refreshFailed = !(await store.refreshLivePrices(near: location, force: true))
                        } else {
                            refreshFailed = true
                        }
                        refreshing = false
                    }
                } label: {
                    HStack {
                        Label("Güncel fiyatları al", systemImage: "arrow.clockwise")
                        if refreshing { Spacer(); ProgressView() }
                    }
                }
                .disabled(refreshing)
                if refreshFailed {
                    Text("Güncel fiyat alınamadı. İnternet ve konum açık mı? Fiyatı elle de yazabilirsin.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Yakıt fiyatları")
            } footer: {
                Text("Benzin, dizel ve LPG fiyatları bulunduğun ilin Opet fiyat listesinden günde birkaç kez kendiliğinden alınır. Elle yazdığın ya da dolumda ödediğin fiyat daha yeniyse o kullanılır. Elektrik fiyatını kendin gir.")
            }
        }
        .navigationTitle("Aracım ve yakıt")
        .sheet(item: $editing) { vehicle in
            VehicleEditor(vehicle: vehicle) { store.save($0) }
        }
        .sheet(isPresented: $showFuelLog) {
            FuelLogView()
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
                Section {
                    numberRow("Kilometre sayacı", value: $vehicle.odometer)
                    OptionalDateRow(title: "Muayene bitişi", date: $vehicle.inspection)
                    OptionalDateRow(title: "Trafik sigortası bitişi", date: $vehicle.insurance)
                    OptionalDateRow(title: "Kasko bitişi", date: $vehicle.kasko)
                    numberRow("Sonraki yağ değişimi (km)", value: $vehicle.nextOilKm)
                    numberRow("Sonraki lastik değişimi (km)", value: $vehicle.nextTireKm)
                } header: {
                    Text("Bakım hatırlatıcıları")
                } footer: {
                    Text("Tarihlerden 7 gün önce ve o gün haber veririm. Yağ ve lastik için 500 km kala uyarırım; sayaç yolculuklarla kendiliğinden artar.")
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
    }

    private func numberRow(_ title: String, value: Binding<Double?>) -> some View {
        LabeledContent(title) {
            TextField("-", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }
}

extension VehicleView {
    fileprivate func sourceNote(_ fuel: FuelType) -> String? {
        switch store.priceSource(for: fuel) {
        case .live:
            let when = store.liveDate.map { $0.formatted(.relative(presentation: .named)) } ?? ""
            return "Opet \(store.liveProvince ?? "") · \(when)"
        case .manual:
            return "Senin girdiğin / ödediğin fiyat"
        case nil:
            return "Fiyat yok: tahminde sadece litre gösterilir"
        }
    }
}

/// Açılıp kapanabilen tarih satırı (tarih girilmemiş olabilir).
private struct OptionalDateRow: View {
    let title: String
    @Binding var date: Date?

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { date != nil },
            set: { date = $0 ? (date ?? Date()) : nil }
        ))
        if let value = date {
            DatePicker("Tarih", selection: Binding(get: { value }, set: { date = $0 }), displayedComponents: .date)
        }
    }
}

/// Seçili aracın yaklaşan bakım işleri.
private struct MaintenanceSummary: View {
    let vehicle: Vehicle

    var body: some View {
        let rows = items
        if !rows.isEmpty {
            Section("Bakım") {
                ForEach(rows, id: \.0) { title, value in
                    LabeledContent(title, value: value)
                }
            }
        }
    }

    private var items: [(String, String)] {
        var result: [(String, String)] = []
        if let odometer = vehicle.odometer {
            result.append(("Kilometre", "\(Int(odometer)) km"))
            if let next = vehicle.nextOilKm { result.append(("Yağ değişimine", "\(Int(max(0, next - odometer))) km")) }
            if let next = vehicle.nextTireKm { result.append(("Lastik değişimine", "\(Int(max(0, next - odometer))) km")) }
        }
        let dates: [(String, Date?)] = [("Muayene", vehicle.inspection), ("Trafik sigortası", vehicle.insurance), ("Kasko", vehicle.kasko)]
        for (title, date) in dates {
            if let date { result.append((title, date.formatted(date: .abbreviated, time: .omitted))) }
        }
        return result
    }
}
