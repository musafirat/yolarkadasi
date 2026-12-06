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
    @State private var camera: MapCamera?

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var transportType: MKDirectionsTransportType = .automobile
    @State private var errorMessage: String?
    /// "Uzaya", "Fizan'a" gibi şaka aramalara espri.
    @State private var joke: String?
    /// Yönlendirme sırasında arama panelini açar.
    @State private var searchWhileNavigating = false
    /// Yönlendirme sırasında seçilen yer: ara nokta mı yeni hedef mi diye sorulur.
    @State private var pendingPlace: Place?
    @State private var poiKind: POIKind?
    @State private var showMenu = false
    @State private var showDeparturePlanner = false
    @State private var showAddPlace = false
    /// "Yol üstü > Haritadan seç": sıradaki uzun basış ara durak olur.
    @State private var pickingStopOnMap = false
    @State private var showStopFavorites = false
    @State private var departures = DepartureScheduler.shared
    @State private var settings = SettingsStore.shared
    @State private var liveShare = LiveShare.shared
    @State private var roadReports = RoadReports.shared
    /// Yönlendirmede "Alternatif rota" ve "İhbar" seçimleri.
    @State private var showDetours = false
    @State private var findingDetours = false
    @State private var showReportPicker = false
    /// "Ev ekle" / "İş ekle"ye dokunulunca: sıradaki seçilen yer bu adrese kaydedilir.
    @State private var settingSlot: String?
    @FocusState private var searchFocused: Bool
    /// İstanbul'da rotanın olağan trafikte yavaş kesimleri (İBB).
    @State private var trafficSections: [IbbTraffic.Section] = []

    /// Harita. Uzun basılan noktaya "buraya git".
    private var mapLayer: some View {
        MapReader { proxy in
            Map(position: $position) {
                UserAnnotation()
                ForEach(nav.stops) { stop in
                    Marker(stop.name, coordinate: stop.coordinate)
                }
                ForEach(liveShare.peers) { peer in
                    Marker(peer.mapLabel, systemImage: "person.fill", coordinate: peer.coordinate)
                        .tint(.green)
                }
                if let mola = liveShare.mola {
                    Marker("Mola: \(mola.name)", systemImage: "cup.and.saucer.fill", coordinate: mola.coordinate)
                        .tint(.purple)
                }
                ForEach(roadReports.reports) { report in
                    Marker("\(report.kind.title) (\(report.count))", systemImage: report.kind.symbol, coordinate: report.coordinate)
                        .tint(report.kind == .polis ? .blue : .orange)
                }
                if let car = parking.parkedCar {
                    Marker("Aracım", systemImage: "car.fill", coordinate: car.coordinate)
                        .tint(Color("BrandBronze"))
                }
                ForEach(nav.alternatives.filter { $0 !== nav.route }, id: \.distance) { option in
                    MapPolyline(option.polyline)
                        .stroke(Color.gray.opacity(0.6), lineWidth: 5)
                }
                if let route = nav.route {
                    MapPolyline(route.polyline)
                        .stroke(Color("BrandCyan"), lineWidth: 6)
                }
                ForEach(trafficSections) { section in
                    MapPolyline(coordinates: section.coordinates)
                        .stroke(section.level == 2 ? Color.red : Color.orange, lineWidth: 6)
                }
            }
            .mapStyle(.standard(showsTraffic: settings.showTraffic))
            .task(id: nav.route.map(ObjectIdentifier.init)) {
                trafficSections = []
                if let route = nav.route { trafficSections = await IbbTraffic.slowSections(of: route) }
            }
            .safeAreaPadding(.top, nav.upcomingStep != nil && showsManeuverCard
                             && settings.maneuverArrowPosition == .right ? 124 : 0)
            .mapControls {
                MapUserLocationButton()
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange { context in
                visibleRegion = context.region
                camera = context.camera
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                    .onEnded { value in
                        guard case .second(true, let drag?) = value,
                              let coordinate = proxy.convert(drag.location, from: .local) else { return }
                        dropPin(at: coordinate)
                    }
            )
        }
        .overlay(alignment: .trailing) { mapButtons }
    }

    /// Büyük yön oku haritanın üstünde mi (yoksa yalnızca başlıkta küçük mü).
    private var showsManeuverCard: Bool {
        settings.maneuverArrowPosition != .banner && !searchWhileNavigating
    }

    /// Sağ kenarda yuvarlak düğme sütunu: yönlendirmede alternatif rota, yakınlaştır / uzaklaştır,
    /// yönlendirmede sarı ihbar düğmesi.
    private var mapButtons: some View {
        let driving = nav.isNavigating && nav.transportType != .walking
        return VStack(spacing: 10) {
            if driving && settings.navShowDetourButton {
                Button { Task { await findDetours() } } label: {
                    if findingDetours {
                        ProgressView().frame(width: 48, height: 48)
                    } else {
                        Image(systemName: "arrow.triangle.branch").frame(width: 48, height: 48)
                    }
                }
                .disabled(findingDetours)
                .background(.regularMaterial, in: Circle())
                .accessibilityLabel("Alternatif rota")
            }
            Button { zoom(by: 0.5) } label: {
                Image(systemName: "plus").frame(width: 48, height: 48)
            }
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel("Yakınlaştır")
            Button { zoom(by: 2) } label: {
                Image(systemName: "minus").frame(width: 48, height: 48)
            }
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel("Uzaklaştır")
            if driving && settings.navShowReportButton {
                Button { showReportPicker = true } label: {
                    Image(systemName: "exclamationmark.bubble.fill")
                        .foregroundStyle(.black)
                        .frame(width: 48, height: 48)
                }
                .background(Color.yellow, in: Circle())
                .accessibilityLabel("İhbar et")
            }
        }
        .font(.title3.weight(.semibold))
        .foregroundStyle(.primary)
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
        .padding(.trailing, 10)
        .confirmationDialog("Ne bildirmek istiyorsun?", isPresented: $showReportPicker, titleVisibility: .visible) {
            ForEach(RoadReports.Kind.allCases) { kind in
                Button(kind.title) { Task { await report(kind) } }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("En az 3 kişi aynı yeri bildirince diğer sürücülere gösterilir.")
        }
        .confirmationDialog("Alternatif rota", isPresented: $showDetours, titleVisibility: .visible) {
            ForEach(Array(nav.detours.enumerated()), id: \.offset) { _, detour in
                Button("\(nav.timeDifference(of: detour)) · \(formattedDistance(detour.distance))") { nav.switchTo(detour) }
            }
            Button("Bu rotada kal", role: .cancel) {}
        } message: {
            Text("Süre farkı şimdiki rotaya göre.")
        }
    }

    private func findDetours() async {
        findingDetours = true
        defer { findingDetours = false }
        do {
            if try await nav.findDetours().isEmpty {
                nav.say("Daha iyi bir rota bulunamadı.")
                errorMessage = "Şu an başka bir rota yok."
            } else {
                showDetours = true
            }
        } catch {
            errorMessage = "Alternatif rota bulunamadı."
        }
    }

    private func report(_ kind: RoadReports.Kind) async {
        guard let location = nav.location else { return }
        if let error = await roadReports.send(kind, at: location.coordinate) {
            errorMessage = error
        } else {
            nav.say("\(kind.title) bildirildi. Teşekkürler.")
        }
    }

    private func zoom(by factor: Double) {
        guard let camera else { return }
        withAnimation {
            position = .camera(MapCamera(centerCoordinate: camera.centerCoordinate,
                                         distance: min(max(camera.distance * factor, 150), 20_000_000),
                                         heading: camera.heading,
                                         pitch: camera.pitch))
        }
    }

    /// Harita, paneller ve sayfalar. (Derleyici tek uzun zincirde zorlandığı için gövde parçalara bölündü.)
    private var mainView: some View {
        mapLayer
        .overlay(alignment: settings.maneuverArrowPosition.alignment) {
            if let step = nav.upcomingStep, showsManeuverCard {
                ManeuverCard(step: step, distance: nav.distanceToManeuver)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            }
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
                    if pickingStopOnMap {
                        pickStopBanner
                    }
                    if nav.suggestBreak {
                        breakBanner
                    }
                    if nav.isNavigating && nav.transportType != .walking
                        && (SettingsStore.shared.navShowSpeed || SettingsStore.shared.navShowRadarButton) {
                        speedRow
                    }
                    routePanel(route)
                }
            } else {
                VStack(spacing: 0) {
                    if let plan = departures.plan {
                        plannedDepartureBanner(plan)
                    }
                    parkingButton
                }
            }
        }
        .sheet(isPresented: $router.showParkedCar) {
            ParkedCarView { coordinate in
                router.showParkedCar = false
                transportType = .walking
                pick(Place(name: "Aracım", coordinate: coordinate))
            }
        }
        .sheet(item: $poiKind) { kind in
            POIListView(kind: kind) { place in
                if kind == .fuel || kind == .charging { nav.fuelStops.insert(place.id) }
                // Önizlemede yol üstü yer, hedefi değiştirmesin; ara durak olsun.
                if nav.route != nil && !nav.isNavigating {
                    addStop(place)
                } else {
                    pick(place)
                }
            }
        }
        .sheet(isPresented: $showDeparturePlanner) {
            if let destination = nav.destination, let route = nav.route {
                DeparturePlannerView(place: destination, travelTime: route.expectedTravelTime, walking: nav.transportType == .walking) {
                    showDeparturePlanner = false
                    nav.end()
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { nav.askFuelLog && VehicleStore.shared.selected != nil },
            set: { nav.askFuelLog = $0 }
        )) {
            FuelLogView()
        }
    }

    /// Diğer sayfalar ve onay penceresi.
    private var sheetedView: some View {
        mainView
        .sheet(isPresented: $showAddPlace) {
            AddPlaceView()
        }
        .sheet(isPresented: $showStopFavorites) {
            NavigationStack {
                FavoritesView { place in
                    showStopFavorites = false
                    addStop(place)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Vazgeç") { showStopFavorites = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showMenu) {
            MenuView()
        }
        .sheet(isPresented: $router.showOuting) {
            OutingView { pick($0) }
        }
        .fullScreenCover(isPresented: $parking.showCamera) {
            CameraCaptureView { parking.savePhoto($0) }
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
    }

    /// Uyarılar ayrı parçada (derleyici tek uzun zincirde zorlanıyor).
    private var alertedView: some View {
        sheetedView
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
        .alert(router.notice ?? "", isPresented: Binding(
            get: { router.notice != nil },
            set: { if !$0 { router.notice = nil } }
        )) {
            Button("Tamam", role: .cancel) {}
        }
        .alert("😄", isPresented: Binding(get: { joke != nil }, set: { if !$0 { joke = nil } })) {
            Button("Tamam, ciddi bir yer yazayım") { query = "" }
        } message: {
            Text(joke ?? "")
        }
        .alert(errorMessage ?? "", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) {}
        }
    }

    /// Konvoy: başkası mola noktası önerince "rotaya ekleyeyim mi?".
    private var convoyView: some View {
        alertedView
        .alert(
            "Konvoy molası",
            isPresented: Binding(get: { liveShare.molaToAsk != nil }, set: { if !$0 { liveShare.molaToAsk = nil } }),
            presenting: liveShare.molaToAsk
        ) { mola in
            Button("Rotaya ekle") {
                Task {
                    await run {
                        if nav.route != nil {
                            try await nav.addWaypoint(mola.place)
                        } else {
                            try await nav.preview(to: mola.place, by: .automobile)
                        }
                    }
                }
            }
            Button("Kapat", role: .cancel) {}
        } message: { mola in
            Text("\(mola.name) · \(mola.byText)")
        }
    }

    var body: some View {
        convoyView
        .onOpenURL { QuickNavigation.handle($0) }
        .fullScreenCover(isPresented: Binding(get: { !settings.onboardingDone }, set: { _ in })) {
            OnboardingView {
                settings.onboardingDone = true
                NavigationManager.shared.requestLocationPermission()
            }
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
        .onChange(of: nav.isNavigating) { _, navigating in
            // Siri, widget, planlı çıkış ya da CarPlay'den başlayınca da kamera sürüş görünümüne geçsin.
            guard navigating else { return }
            withAnimation { position = .userLocation(followsHeading: true, fallback: .automatic) }
        }
        .task {
            await suggestFrequentDestination()
            await refreshFuelPrices()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await suggestFrequentDestination()
                    await refreshFuelPrices()
                }
            }
        }
        .onChange(of: query) { _, text in
            results = []
            completer.update(text, region: visibleRegion)
        }
    }

    // MARK: - Yer seçimi

    /// Aramadan, favorilerden ya da başka bir listeden seçilen yer.
    /// Yönlendirme sürüyorsa ara nokta olarak eklensin mi diye sorar.
    private func pick(_ place: Place) {
        results = []
        completer.clear()
        if let slot = settingSlot {
            slot == "Ev" ? favorites.setHome(place) : favorites.setWork(place)
            settingSlot = nil
            query = ""
            searchFocused = false
            return
        }
        searchWhileNavigating = false
        if nav.isNavigating {
            pendingPlace = place
        } else {
            Task { await run { try await nav.preview(to: place, by: transportType) } }
        }
    }

    /// Haritada uzun basılan nokta: adını bul, sonra seçilmiş yer gibi davran (rota önizleme / ara nokta / ev-iş kaydı).
    private func dropPin(at coordinate: CLLocationCoordinate2D) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            let name = placemark?.name ?? placemark?.thoroughfare ?? "İşaretlenen yer"
            let place = Place(name: name, coordinate: coordinate)
            if pickingStopOnMap {
                pickingStopOnMap = false
                addStop(place)
            } else {
                pick(place)
            }
        }
    }

    /// Araç varsa, bulunduğun ilin güncel akaryakıt fiyatlarını arka planda tazeler (6 saatte bir).
    private func refreshFuelPrices() async {
        guard !VehicleStore.shared.vehicles.isEmpty else { return }
        var location = nav.location
        for _ in 0..<10 where location == nil {
            try? await Task.sleep(for: .milliseconds(500))
            location = nav.location
        }
        guard let location else { return }
        await VehicleStore.shared.refreshLivePrices(near: location)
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

    /// Rotaya, hedeften önce uğranacak durak ekler (önizlemede de yönlendirmede de).
    private func addStop(_ place: Place) {
        Task { await run { try await nav.addWaypoint(place) } }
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
            HStack(spacing: 8) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(settingSlot.map { "\($0) adresini ara" } ?? "Nereye gitmek istiyorsun?", text: $query)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { Task { await search() } }
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Aramayı temizle")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 48)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
                Button {
                    showMenu = true
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .frame(width: 48, height: 48)
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Menü")
            }

            if let slot = settingSlot {
                HStack {
                    Label("\(slot) adresini ara ve listeden seç", systemImage: slot == "Ev" ? "house.fill" : "briefcase.fill")
                        .font(.subheadline)
                    Spacer()
                    Button("Vazgeç") {
                        settingSlot = nil
                        searchFocused = false
                    }
                }
            }
            if !results.isEmpty {
                resultsList
            } else if !query.isEmpty && (!completer.suggestions.isEmpty || !favorites.matches(query).isEmpty) {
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
                // Kayıtlı yerler üstte: "ev", "annem" yazınca listeyi kaydırmadan seçilir.
                ForEach(favorites.matches(query)) { match in
                    Button {
                        pick(match.place)
                    } label: {
                        Label(match.title, systemImage: match.icon)
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    }
                    Divider()
                }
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
                // Park edilmiş araç: rota önizlemesi açık olsa da üstte hep görünsün.
                if parking.parkedCar != nil {
                    Button {
                        router.showParkedCar = true
                    } label: {
                        Label("Aracım", systemImage: "car.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("BrandBronze"))
                }
                // Eşleşen cihazlar: dokununca harita onlara gider.
                ForEach(liveShare.peers) { peer in
                    Button {
                        withAnimation {
                            position = .region(MKCoordinateRegion(center: peer.coordinate,
                                                                  latitudinalMeters: 1500, longitudinalMeters: 1500))
                        }
                    } label: {
                        Label(peer.displayName, systemImage: "person.fill").lineLimit(1)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                favoriteChip("Ev", systemImage: "house.fill", place: favorites.home)
                favoriteChip("İş", systemImage: "briefcase.fill", place: favorites.work)
                Button {
                    showAddPlace = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Sık kullanılan ekle")
                ForEach(favorites.favorites) { place in
                    Button {
                        pick(place)
                    } label: {
                        Label(place.name, systemImage: place.symbol).lineLimit(1)
                    }
                    .buttonStyle(.borderedProminent)
                    .contextMenu {
                        IconMenu(place: place)
                        Button("Sık kullanılanlardan çıkar", systemImage: "star.slash", role: .destructive) {
                            favorites.removeFavorite(place)
                        }
                    }
                }
                ForEach(favorites.recents) { place in
                    Button {
                        pick(place)
                    } label: {
                        Label(place.name, systemImage: "clock").lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .contextMenu { saveMenu(place) }
                }
            }
        }
    }

    private func favoriteChip(_ title: String, systemImage: String, place: Place?) -> some View {
        Button {
            if let place {
                pick(place)
            } else {
                settingSlot = title
                searchFocused = true
            }
        } label: {
            Label(place == nil ? "\(title) ekle" : title, systemImage: systemImage)
        }
        .buttonStyle(.borderedProminent)
        .tint(place == nil ? Color.gray : Color.accentColor)
        .contextMenu {
            if place != nil {
                Button("Adresi değiştir", systemImage: "pencil") {
                    settingSlot = title
                    searchFocused = true
                }
                Button("Kaldır", systemImage: "trash", role: .destructive) {
                    title == "Ev" ? favorites.setHome(nil) : favorites.setWork(nil)
                }
            }
        }
    }

    /// Uzun basınca: ev, iş ya da sık kullanılan olarak kaydet.
    @ViewBuilder
    private func saveMenu(_ place: Place) -> some View {
        Button("Ev olarak kaydet", systemImage: "house") { favorites.setHome(place) }
        Button("İş olarak kaydet", systemImage: "briefcase") { favorites.setWork(place) }
        Button("Sık kullanılanlara ekle", systemImage: "star") { favorites.addFavorite(place) }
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
                    .contextMenu { saveMenu(Place(item)) }
                    Divider()
                }
            }
        }
        .frame(maxHeight: 300)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if let quip = JokeDestinations.quip(for: text) {
            completer.clear()
            joke = quip
            return
        }
        // Tek kayıtlı yer eşleşiyorsa (ör. "ev", "annem") aramadan doğrudan ona git.
        let saved = favorites.matches(text)
        if saved.count == 1, settingSlot == nil {
            query = ""
            pick(saved[0].place)
            return
        }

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
        VStack(alignment: .leading, spacing: 12) {
            routeSummary(route)
            if !nav.isNavigating && nav.stops.count == 1 {
                transportPicker
                if nav.alternatives.count > 1 || nav.preferredRoute != nil {
                    routeOptions
                }
            }
            routeActions(route)
        }
        .padding()
        .background(.regularMaterial)
    }

    /// Araç / yürüyüş seçimi: rota önizlemesinde, değişince rota yeniden hesaplanır.
    private var transportPicker: some View {
        Picker("Ulaşım", selection: Binding(
            get: { nav.transportType == .walking },
            set: { walking in
                transportType = walking ? .walking : .automobile
                guard let destination = nav.destination else { return }
                Task { await run { try await nav.preview(to: destination, by: transportType) } }
            }
        )) {
            Label("Araç", systemImage: "car.fill").tag(false)
            Label("Yürüyüş", systemImage: "figure.walk").tag(true)
        }
        .pickerStyle(.segmented)
    }

    /// Alternatif rotalar: dokununca seçilir.
    private var routeOptions: some View {
        let fastest = nav.alternatives.min { $0.expectedTravelTime < $1.expectedTravelTime }
        let shortest = nav.alternatives.min { $0.distance < $1.distance }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(nav.alternatives.enumerated()), id: \.offset) { _, option in
                    let selected = option === nav.route
                    Button {
                        nav.select(option)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(formattedTime(option.expectedTravelTime)).bold()
                            Text(routeLabel(option, fastest: fastest, shortest: shortest))
                                .font(.caption)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minWidth: 96, alignment: .leading)
                        .background(selected ? Color.accentColor.opacity(0.15) : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
    }

    private func routeLabel(_ option: NavRoute, fastest: NavRoute?, shortest: NavRoute?) -> String {
        if option === nav.preferredRoute {
            guard let fastest, option !== fastest else { return "Tercih ettiğiniz · en hızlı" }
            let extra = Int(((option.expectedTravelTime - fastest.expectedTravelTime) / 60).rounded())
            return extra > 0 ? "Tercih ettiğiniz · +\(extra) dk" : "Tercih ettiğiniz"
        }
        if option === fastest { return "En hızlı" }
        if option === shortest { return "En kısa · \(formattedDistance(option.distance))" }
        return formattedDistance(option.distance)
    }

    /// Altta tek satır: solda küçük simge düğmeler, sağda geniş ana düğme (Başlat / Bitir).
    private func routeActions(_ route: NavRoute) -> some View {
        HStack(spacing: 10) {
            if nav.isNavigating {
                if let shareText {
                    ShareLink(item: shareText) {
                        Image(systemName: "square.and.arrow.up").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Varış saatini paylaş")
                }
                Menu {
                    alongRouteItems
                } label: {
                    Image(systemName: "mappin.and.ellipse").frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Yol üstü durak ekle")
                Button(role: .destructive) {
                    nav.end()
                } label: {
                    Text("Bitir").bold().lineLimit(1).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                previewMenu(route)
                Button {
                    nav.start()
                    withAnimation {
                        position = .userLocation(followsHeading: true, fallback: .automatic)
                    }
                } label: {
                    Label("Başlat", systemImage: "location.fill").bold().lineLimit(1).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
    }

    /// Önizlemede tek "•••" menüsü: kaydet, sonra çık ve yol üstü durak ekleme.
    private func previewMenu(_ route: NavRoute) -> some View {
        Menu {
            Button("Rotayı kaydet", systemImage: "bookmark") {
                if let destination = nav.destination {
                    SavedRoutesStore.shared.save(route, to: destination)
                    nav.say("Rota kaydedildi.")
                }
            }
            Button("Daha sonra çık", systemImage: "clock") { showDeparturePlanner = true }
            if let link = RouteShare.link(stops: nav.stops, walking: nav.transportType == .walking) {
                ShareLink(item: link, message: Text("Yol Arkadaşı ile bu rotayı aç")) {
                    Label("Rotayı paylaş", systemImage: "square.and.arrow.up")
                }
            }
            Section("Yol üstü durak ekle") {
                alongRouteItems
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 24, height: 24)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Diğer seçenekler")
    }

    /// Yol üstü durak seçenekleri: harita, sık kullanılanlar, benzinlik, şarj, otopark ve yolda adres arama.
    @ViewBuilder
    private var alongRouteItems: some View {
        Button("Haritadan seç", systemImage: "hand.tap") { pickingStopOnMap = true }
        Button("Sık kullanılanlardan", systemImage: "star") { showStopFavorites = true }
        if nav.isNavigating {
            Button("Adres ara", systemImage: "magnifyingglass") { searchWhileNavigating.toggle() }
        }
        if nav.transportType != .walking {
            Button("Benzinlik", systemImage: "fuelpump.fill") { poiKind = .fuel }
            Button("Şarj istasyonu", systemImage: "bolt.car.fill") { poiKind = .charging }
            Button("Otopark", systemImage: "parkingsign") { poiKind = .parking }
        }
    }

    /// "Haritadan seç" açıkken: ne yapılacağını söyler, vazgeçilebilir.
    private var pickStopBanner: some View {
        HStack {
            Label("Durak için haritada bir yere uzun bas", systemImage: "hand.tap")
                .font(.subheadline)
            Spacer()
            Button("Vazgeç") { pickingStopOnMap = false }
                .font(.subheadline.bold())
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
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
                if nav.isNavigating, let eta = nav.eta, let remaining = nav.remainingTime {
                    Text("\(Text(formattedTime(remaining)).bold().foregroundStyle(.primary)) · Varış \(eta.formatted(date: .omitted, time: .shortened)) · \(formattedDistance(nav.remainingDistance))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(formattedDistance(route.distance)) · \(formattedTime(route.expectedTravelTime)) · Varış \(Date().addingTimeInterval(route.expectedTravelTime).formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                }
                if nav.transportType != .walking,
                   !nav.isNavigating || SettingsStore.shared.navShowFuel,
                   let estimate = VehicleStore.shared.estimate(distance: nav.isNavigating ? nav.remainingDistance : route.distance) {
                    Label(estimate.text, systemImage: "fuelpump.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("BrandBronze"))
                }
            }
            Spacer()
            if !nav.isNavigating {
                Button {
                    nav.end()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.bold())
                        .frame(width: 36, height: 36)
                        .background(Color(.secondarySystemBackground), in: Circle())
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Rotayı kapat")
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
            if SettingsStore.shared.navShowSpeed {
                SpeedView()
            }
            Spacer()
            if SettingsStore.shared.navShowRadarButton {
                Button {
                    guard let location = nav.location else { return }
                    SpeedMonitor.shared.addUserCamera(at: location.coordinate)
                    nav.say("Radar noktası kaydedildi.")
                } label: {
                    Label("Radar ekle", systemImage: "camera.metering.center.weighted")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .background(.regularMaterial, in: Capsule())
            }
        }
        .padding(.horizontal)
    }

    // MARK: - Mola

    private var breakBanner: some View {
        HStack {
            Image(systemName: "cup.and.saucer.fill").foregroundStyle(Color("BrandBronze"))
            Text("Mola vermek ister misin?")
            Spacer()
            Button("Yer bul") {
                nav.suggestBreak = false
                poiKind = .rest
            }
            .buttonStyle(.borderedProminent)
            Button {
                nav.suggestBreak = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Kapat")
        }
        .font(.subheadline)
        .controlSize(.large)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
    }

    // MARK: - Planlı çıkış

    private func plannedDepartureBanner(_ plan: DepartureScheduler.Plan) -> some View {
        HStack {
            Image(systemName: "clock.fill").foregroundStyle(Color.accentColor)
            Text("\(plan.date.formatted(date: .omitted, time: .shortened)) çıkış: \(plan.place.name)")
                .lineLimit(1)
            Spacer()
            Button("Şimdi") { Task { await departures.fire() } }
                .buttonStyle(.borderedProminent)
            Button("İptal", role: .cancel) { departures.cancel() }
                .buttonStyle(.bordered)
        }
        .font(.subheadline)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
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
                .controlSize(.large)
            }
            Spacer()
            if parking.parkedCar != nil {
                Button {
                    router.showParkedCar = true
                } label: {
                    Label("Aracım", systemImage: "car.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("BrandBronze"))
                .controlSize(.large)
            } else {
                Button {
                    guard let location = nav.location else { return }
                    ParkingDetector.shared.park(at: location.coordinate)
                    parking.showCamera = true
                } label: {
                    Label("Park ettim", systemImage: "parkingsign")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .background(.regularMaterial, in: Capsule())
            }
        }
        .padding()
    }

    // MARK: - Yönlendirme

    private func maneuverBanner(_ step: NavRoute.Step) -> some View {
        HStack(alignment: .top) {
            if !showsManeuverCard {
                ManeuverGlyph(maneuver: step.maneuver)
                    .frame(width: 52, height: 52)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(formattedDistance(nav.distanceToManeuver))
                    .font(.title.bold())
                Text(step.instructions)
                    .font(.title3)
            }
            Spacer()
            Menu {
                Picker("Sesli bildirim", selection: Binding(get: { settings.voiceMode },
                                                            set: { nav.setVoiceMode($0) })) {
                    ForEach(VoiceMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
            } label: {
                Image(systemName: settings.voiceMode.symbol)
                    .font(.title2)
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(0.2), in: Circle())
            }
            .accessibilityLabel("Sesli bildirim: \(settings.voiceMode.title)")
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
