import SwiftUI
import MapKit

struct ContentView: View {
    private let nav = NavigationManager.shared
    @State private var parking = ParkingStore.shared
    @State private var favorites = FavoritesStore.shared
    @State private var completer = SearchCompleter()
    @State private var suggestionName = ""
    @State private var predicted: Place?
    @State private var router = AppRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var visibleRegion: MKCoordinateRegion?

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var transportType: MKDirectionsTransportType = .automobile
    @State private var errorMessage: String?
    @State private var showParkedCar = false
    /// Yönlendirme sırasında arama panelini açar.
    @State private var searchWhileNavigating = false
    /// Yönlendirme sırasında seçilen yer: ara nokta mı yeni hedef mi diye sorulur.
    @State private var pendingPlace: Place?
    @State private var poiKind: POIKind?
    @State private var showMenu = false

    var body: some View {
        Map(position: $position) {
            UserAnnotation()
            ForEach(nav.stops) { stop in
                Marker(stop.name, coordinate: stop.coordinate)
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
            VStack(spacing: 0) {
                if let step = nav.upcomingStep {
                    maneuverBanner(step)
                }
                if !nav.isNavigating || searchWhileNavigating {
                    searchPanel
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let route = nav.route {
                VStack(spacing: 8) {
                    if nav.isNavigating && nav.transportType != .walking {
                        speedRow
                    }
                    routePanel(route)
                }
            } else {
                parkingButton
            }
        }
        .sheet(isPresented: $showParkedCar) {
            ParkedCarView { coordinate in
                showParkedCar = false
                transportType = .walking
                pick(Place(name: "Aracım", coordinate: coordinate))
            }
        }
        .sheet(item: $poiKind) { kind in
            POIListView(kind: kind) { pick($0) }
        }
        .sheet(isPresented: $showMenu) {
            MenuView()
        }
        .sheet(isPresented: $router.showOuting) {
            OutingView { pick($0) }
        }
        .sheet(isPresented: $parking.showCamera) {
            CameraPicker { parking.savePhoto($0) }
                .ignoresSafeArea()
        }
        .confirmationDialog(
            "Ara nokta olarak ekleyeyim mi?",
            isPresented: Binding(get: { pendingPlace != nil }, set: { if !$0 { pendingPlace = nil } }),
            titleVisibility: .visible,
            presenting: pendingPlace
        ) { place in
            Button("Ara nokta olarak ekle") {
                Task { await run { try await nav.addWaypoint(place) } }
            }
            Button("Yeni hedef yap") {
                Task {
                    await run { try await nav.preview(to: place, by: transportType) }
                    nav.start()
                }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: { place in
            Text("\(place.name), \(nav.destination?.name ?? "hedef") yolunda uğranacak durak olur.")
        }
        .onOpenURL { QuickNavigation.handle($0) }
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
        .task { await suggestFrequentDestination() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await suggestFrequentDestination() } }
        }
        .onChange(of: query) { _, text in
            results = []
            completer.update(text, region: visibleRegion)
        }
        .alert(
            "Burayı sık kullanılanlara ekleyeyim mi?",
            isPresented: Binding(get: { favorites.suggestion != nil }, set: { if !$0 { favorites.suggestion = nil } }),
            presenting: favorites.suggestion
        ) { place in
            TextField("Ad", text: $suggestionName)
            Button("Ekle") {
                favorites.addFavorite(place, name: suggestionName)
                favorites.suggestion = nil
            }
            Button("Hayır", role: .cancel) { favorites.declineSuggestion(place) }
        } message: { place in
            Text("\(place.name) adresine daha önce de gitmiştin.")
        }
        .onChange(of: favorites.suggestion) { _, place in
            suggestionName = place?.name ?? ""
        }
        .alert(errorMessage ?? "", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {}
        }
    }

    // MARK: - Yer seçimi

    /// Aramadan, favorilerden ya da başka bir listeden seçilen yer.
    /// Yönlendirme sürüyorsa ara nokta olarak eklensin mi diye sorar.
    private func pick(_ place: Place) {
        results = []
        completer.clear()
        searchWhileNavigating = false
        if nav.isNavigating {
            pendingPlace = place
        } else {
            Task { await run { try await nav.preview(to: place, by: transportType) } }
        }
    }

    /// Uygulama açılınca, bu saatlerde sık gidilen bir yer varsa rotasını hazır gösterir.
    private func suggestFrequentDestination() async {
        guard SettingsStore.shared.suggestFrequentRoute, nav.route == nil else { return }
        var location = nav.location
        for _ in 0..<10 where location == nil {
            try? await Task.sleep(for: .milliseconds(500))
            location = nav.location
        }
        guard let location, var place = DestinationPredictor.shared.predict(from: location) else { return }
        if place.name == DestinationPredictor.unnamed,
           let name = try? await CLGeocoder().reverseGeocodeLocation(place.location).first?.name {
            place.name = name
        }
        guard nav.route == nil else { return }
        try? await nav.preview(to: place, by: .automobile)
        predicted = place
    }

    private func run(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            errorMessage = "Rota hesaplanamadı. Konum izni ve internet bağlantısı açık mı?"
        }
    }

    // MARK: - Arama

    private var searchPanel: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Nereye gitmek istiyorsun?", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                Button {
                    showMenu = true
                } label: {
                    Image(systemName: "line.3.horizontal")
                }
                .buttonStyle(.bordered)
            }

            if !nav.isNavigating {
                Picker("Ulaşım", selection: Binding(
                    get: { transportType == .walking },
                    set: { transportType = $0 ? .walking : .automobile }
                )) {
                    Label("Araç", systemImage: "car.fill").tag(false)
                    Label("Yürüyüş", systemImage: "figure.walk").tag(true)
                }
                .pickerStyle(.segmented)
            }

            if !results.isEmpty {
                resultsList
            } else if !query.isEmpty && !completer.suggestions.isEmpty {
                suggestionsList
            } else {
                favoritesRow
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    /// Yazarken çıkan adres ve yer önerileri.
    private var suggestionsList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(completer.suggestions, id: \.self) { suggestion in
                    Button {
                        Task {
                            if let place = await SearchCompleter.place(for: suggestion) {
                                pick(place)
                            } else {
                                errorMessage = "Bu yer bulunamadı."
                            }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.title).foregroundStyle(.primary)
                            if !suggestion.subtitle.isEmpty {
                                Text(suggestion.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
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

    private var favoritesRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                favoriteChip("Ev", systemImage: "house.fill", place: favorites.home)
                favoriteChip("İş", systemImage: "briefcase.fill", place: favorites.work)
                ForEach(favorites.favorites) { place in
                    Button {
                        pick(place)
                    } label: {
                        Label(place.name, systemImage: "star.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                ForEach(favorites.recents) { place in
                    Button {
                        pick(place)
                    } label: {
                        Label(place.name, systemImage: "clock")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func favoriteChip(_ title: String, systemImage: String, place: Place?) -> some View {
        Button {
            if let place {
                pick(place)
            } else {
                errorMessage = "\(title) adresini kaydetmek için bir arama sonucuna uzun bas ve \"\(title) olarak kaydet\"i seç."
            }
        } label: {
            Label(place == nil ? "\(title) ekle" : title, systemImage: systemImage)
        }
        .buttonStyle(.borderedProminent)
        .tint(place == nil ? Color.gray : Color.accentColor)
    }

    private var resultsList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(results, id: \.self) { item in
                    Button {
                        pick(Place(item))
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
                    .contextMenu {
                        Button("Ev olarak kaydet", systemImage: "house") { favorites.setHome(Place(item)) }
                        Button("İş olarak kaydet", systemImage: "briefcase") { favorites.setWork(Place(item)) }
                        Button("Sık kullanılanlara ekle", systemImage: "star") { favorites.addFavorite(Place(item)) }
                    }
                    Divider()
                }
            }
        }
        .frame(maxHeight: 300)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let visibleRegion { request.region = visibleRegion }

        do {
            let response = try await MKLocalSearch(request: request).start()
            completer.clear()
            results = response.mapItems
        } catch {
            results = []
            errorMessage = "Sonuç bulunamadı."
        }
    }

    // MARK: - Rota

    private func routePanel(_ route: NavRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            routeSummary(route)
            if nav.transportType != .walking {
                HStack {
                    Button("Benzinlik", systemImage: "fuelpump.fill") { poiKind = .fuel }
                    Button("Şarj", systemImage: "bolt.car.fill") { poiKind = .charging }
                    Button("Otopark", systemImage: "parkingsign") { poiKind = .parking }
                }
                .buttonStyle(.bordered)
                .font(.footnote)
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    private func routeSummary(_ route: NavRoute) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(nav.destination?.name ?? "Hedef")
                    .font(.headline)
                if !nav.isNavigating, let predicted, predicted.id == nav.destination?.id {
                    Text("Bu saatlerde genelde buraya gidiyorsun")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
                if nav.stops.count > 1 {
                    Text("Önce: \(nav.stops.dropLast().map(\.name).joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if nav.isNavigating, let eta = nav.eta {
                    Text("Varış \(eta.formatted(date: .omitted, time: .shortened)) · \(formattedDistance(nav.remainingDistance))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(formattedDistance(route.distance)) · \(formattedTime(route.expectedTravelTime))")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if nav.isNavigating {
                if let shareText {
                    ShareLink(item: shareText) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                }
                Button {
                    searchWhileNavigating.toggle()
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.bordered)
                Button("Bitir", role: .destructive) { nav.end() }
                    .buttonStyle(.borderedProminent)
            } else {
                Button {
                    if let destination = nav.destination {
                        SavedRoutesStore.shared.save(route, to: destination)
                        nav.say("Rota kaydedildi.")
                    }
                } label: {
                    Image(systemName: "bookmark")
                }
                .buttonStyle(.bordered)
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
    }

    /// "Şuraya yaklaşık 14:35'te varıyorum" mesajı ve hedefin Apple Haritalar bağlantısı.
    private var shareText: String? {
        guard let destination = nav.destination, let eta = nav.eta else { return nil }
        let time = eta.formatted(date: .omitted, time: .shortened)
        let name = destination.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let link = "https://maps.apple.com/?ll=\(destination.latitude),\(destination.longitude)&q=\(name)"
        return "\(destination.name) için yoldayım, tahmini varış \(time). \(link)"
    }

    // MARK: - Hız ve radar

    private var speedRow: some View {
        HStack(alignment: .bottom) {
            SpeedView()
            Spacer()
            Button {
                guard let location = nav.location else { return }
                SpeedMonitor.shared.addUserCamera(at: location.coordinate)
                nav.say("Radar noktası kaydedildi.")
            } label: {
                Label("Radar ekle", systemImage: "camera.metering.center.weighted")
            }
            .buttonStyle(.bordered)
            .background(.regularMaterial, in: Capsule())
        }
        .padding(.horizontal)
    }

    // MARK: - Park

    private var parkingButton: some View {
        HStack {
            if SettingsStore.shared.showWeekendTourButton, Calendar.current.isDateInWeekend(Date()) {
                Button {
                    router.showOuting = true
                } label: {
                    Label("Gezi modu", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
            }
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

    private func maneuverBanner(_ step: NavRoute.Step) -> some View {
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
}

func formattedDistance(_ meters: CLLocationDistance) -> String {
    Measurement(value: meters, unit: UnitLength.meters)
        .formatted(.measurement(width: .abbreviated, usage: .road))
}

func formattedTime(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds)
        .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

#Preview {
    ContentView()
}
