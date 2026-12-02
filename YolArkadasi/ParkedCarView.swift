import SwiftUI
import CoreLocation

/// Park edilen aracın fotoğrafı, saati ve yürüyerek gitme seçeneği.
struct ParkedCarView: View {
    let onWalk: (CLLocationCoordinate2D) -> Void

    @State private var parking = ParkingStore.shared
    @State private var showCamera = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let photo = parking.photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if let car = parking.parkedCar {
                    Text("Park saati: \(car.date.formatted(date: .abbreviated, time: .shortened))")

                    Button {
                        onWalk(car.coordinate)
                    } label: {
                        Label("Yürüyerek git", systemImage: "figure.walk")
                    }
                }
                Button {
                    showCamera = true
                } label: {
                    Label(parking.photo == nil ? "Fotoğraf çek" : "Fotoğrafı yenile", systemImage: "camera")
                }
                Button(role: .destructive) {
                    ParkingDetector.shared.forgetCar()
                    dismiss()
                } label: {
                    Label("Aracımı aldım", systemImage: "checkmark.circle")
                }
            }
            .navigationTitle("Aracım")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { parking.savePhoto($0) }
                .ignoresSafeArea()
        }
        .presentationDetents([.medium, .large])
    }
}
