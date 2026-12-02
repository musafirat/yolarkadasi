import SwiftUI
import MapKit

struct ContentView: View {
    private let nav = NavigationManager.shared
    @State private var parking = ParkingStore.shared

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var visibleRegion: MKCoordinateRegion?

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var transportType: MKDirectionsTransportType = .automobile
    @State private var errorMessage: String?
    @State private var showParkedCar = false

    var body: some View {
        Map(position: $position) {
            UserAnnotation()
            if let destination = nav.destination {
                Marker(destination.name ?? "Hedef", coordinate: destination.placemark.coordinate)
            }
            if let car = parking.parkedCar {
                Marker("Aracım", systemImage: "car.fill", coordinate: car.coordinate)
                    .tint(Color("BrandBronze"))
            }
            if let route = nav.route {
                MapPolyline(route.polyline)
                    .stroke(Color("BrandCyan"), lineWidth: 6)
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange { context in
            visibleRegion = context.region
        }
        .safeAreaInset(edge: .top) {
            if let step = nav.upcomingStep {
                maneuverBanner(step)
            } else {
                searchPanel
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let route = nav.route {
                routePanel(route)
            } else {
                parkingButton
            }
        }
        .sheet(isPresented: $showParkedCar) {
            ParkedCarView { coordinate in
                showParkedCar = false
                transportType = .walking
                Task { await calculateRoute(to: MKMapItem(placemark: MKPlacemark(coordinate: coordinate))) }
            }
        }
        .sheet(isPresented: $parking.showCamera) {
            CameraPicker { parking.savePhoto($0) }
                .ignoresSafeArea()
        }
        .onChange(of: nav.route) { _, route in
            // Rota değiştiğinde (yeni hedef ya da yeniden hesaplama) kamerayı ayarla.
            guard let route else {
                position = .userLocation(fallback: .automatic)
                return
            }
            withAnimation {
                position = nav.isNavigating
                    ? .userLocation(followsHeading: true, fallback: .automatic)
                    : .rect(route.polyline.boundingMapRect)
            }
        }
        .alert(errorMessage ?? "", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {}
        }
    }

    // MARK: - Arama

    private var searchPanel: some View {
        VStack(spacing: 8) {
            TextField("Nereye gitmek istiyorsun?", text: $query)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.search)
                .onSubmit { Task { await search() } }

            Picker("Ulaşım", selection: Binding(
                get: { transportType == .walking },
                set: { transportType = $0 ? .walking : .automobile }
            )) {
                Label("Araç", systemImage: "car.fill").tag(false)
                Label("Yürüyüş", systemImage: "figure.walk").tag(true)
            }
            .pickerStyle(.segmented)

            if !results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(results, id: \.self) { item in
                            Button {
                                Task { await calculateRoute(to: item) }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name ?? "Bilinmeyen yer")
                                        .foregroundStyle(.primary)
                                    Text(item.placemark.title ?? "")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                            }
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let visibleRegion { request.region = visibleRegion }

        do {
            let response = try await MKLocalSearch(request: request).start()
            results = response.mapItems
        } catch {
            results = []
            errorMessage = "Sonuç bulunamadı."
        }
    }

    // MARK: - Rota

    private func calculateRoute(to item: MKMapItem) async {
        results = []
        do {
            try await nav.route(to: item, by: transportType)
        } catch {
            errorMessage = "Rota hesaplanamadı. Konum izni açık mı?"
        }
    }

    private func routePanel(_ route: MKRoute) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(nav.destination?.name ?? "Hedef")
                    .font(.headline)
                Text("\(formattedDistance(route.distance)) · \(formattedTime(route.expectedTravelTime))")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if nav.isNavigating {
                Button("Bitir", role: .destructive) { nav.end() }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Kapat", role: .cancel) { nav.end() }
                    .buttonStyle(.bordered)
                Button("Başlat") {
                    nav.start()
                    withAnimation {
                        position = .userLocation(followsHeading: true, fallback: .automatic)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    // MARK: - Park

    private var parkingButton: some View {
        HStack {
            Spacer()
            if parking.parkedCar != nil {
                Button {
                    showParkedCar = true
                } label: {
                    Label("Aracım", systemImage: "car.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("BrandBronze"))
            } else {
                Button {
                    guard let location = nav.location else { return }
                    ParkingDetector.shared.park(at: location.coordinate)
                    parking.showCamera = true
                } label: {
                    Label("Park ettim", systemImage: "parkingsign")
                }
                .buttonStyle(.bordered)
                .background(.regularMaterial, in: Capsule())
            }
        }
        .padding()
    }

    // MARK: - Yönlendirme

    private func maneuverBanner(_ step: MKRoute.Step) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(formattedDistance(nav.distanceToManeuver))
                .font(.title.bold())
            Text(step.instructions)
                .font(.title3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .foregroundStyle(.white)
        .background(Color.accentColor)
    }

    private func formattedDistance(_ meters: CLLocationDistance) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }

    private func formattedTime(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

#Preview {
    ContentView()
}
