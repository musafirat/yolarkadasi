import SwiftUI
import MapKit

struct ContentView: View {
    @State private var locationManager = CLLocationManager()
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var visibleRegion: MKCoordinateRegion?

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var destination: MKMapItem?
    @State private var route: MKRoute?
    @State private var errorMessage: String?

    var body: some View {
        Map(position: $position) {
            UserAnnotation()
            if let destination {
                Marker(destination.name ?? "Hedef", coordinate: destination.placemark.coordinate)
            }
            if let route {
                MapPolyline(route.polyline)
                    .stroke(.blue, lineWidth: 6)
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
        .safeAreaInset(edge: .top) { searchPanel }
        .safeAreaInset(edge: .bottom) {
            if let route { routePanel(route) }
        }
        .onAppear {
            locationManager.requestWhenInUseAuthorization()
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
        destination = item
        route = nil

        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = item
        request.transportType = .automobile

        do {
            let response = try await MKDirections(request: request).calculate()
            guard let first = response.routes.first else { return }
            route = first
            withAnimation {
                position = .rect(first.polyline.boundingMapRect)
            }
        } catch {
            errorMessage = "Rota hesaplanamadı. Konum izni açık mı?"
        }
    }

    private func routePanel(_ route: MKRoute) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(destination?.name ?? "Hedef")
                    .font(.headline)
                Text("\(formattedDistance(route.distance)) · \(formattedTime(route.expectedTravelTime))")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Kapat", role: .cancel) {
                self.route = nil
                destination = nil
                position = .userLocation(fallback: .automatic)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .background(.regularMaterial)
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
