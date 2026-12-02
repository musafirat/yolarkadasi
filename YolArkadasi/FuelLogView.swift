import SwiftUI

/// "Ne kadar aldın?": dolum kaydı.
struct FuelLogView: View {
    private let store = VehicleStore.shared
    @State private var amount: Double?
    @State private var cost: Double?
    @State private var odometer: Double?
    @State private var fullTank = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let vehicle = store.selected {
                    Section {
                        row("Miktar (\(vehicle.fuel.unit))", value: $amount)
                        row("Ödenen (₺)", value: $cost)
                        row("Kilometre sayacı", value: $odometer)
                        Toggle("Depo full", isOn: $fullTank)
                    } footer: {
                        Text("Kilometreyi ve depo full'ü girersen gerçek tüketimin hesaplanır.")
                    }
                } else {
                    Text("Önce Menü > Aracım ve yakıt bölümünden bir araç ekle.")
                }
            }
            .navigationTitle("Ne kadar aldın?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Geç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        store.logFuel(amount: amount ?? 0, cost: cost ?? 0, odometer: odometer, fullTank: fullTank)
                        dismiss()
                    }
                    .disabled(store.selected == nil || (amount ?? 0) <= 0)
                }
            }
            .onAppear { odometer = store.selected?.odometer.map { $0.rounded() } }
        }
        .presentationDetents([.medium])
    }

    private func row(_ title: String, value: Binding<Double?>) -> some View {
        LabeledContent(title) {
            TextField("-", value: value, format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }
}
