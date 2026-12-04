import CarPlay
import MapKit
import SwiftUI

/// CarPlay ekranı: harita, hedef arama, rota önizleme ve adım adım yönlendirme.
/// Durum telefonla ortaktır (`NavigationManager.shared`); birinde başlayan rota diğerinde de görünür.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPMapTemplateDelegate, CPSearchTemplateDelegate {
    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private let mapTemplate = CPMapTemplate()

    private var session: CPNavigationSession?
    private var sessionRoute: NavRoute?
    private var sessionStepIndex = -1
    private var previewedRoute: NavRoute?
    /// Önizlemesi gösterilen rota seçenekleri (aynı sette seçim değişince yeniden çizilmesin diye).
    private var previewedOptions: [NavRoute] = []
    private var sessionTrip: CPTrip?
    private var breakAlertShown = false
    private var shownHazard: HazardMonitor.Alert?

    private var nav: NavigationManager { .shared }

    // MARK: - Bağlantı

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        self.interfaceController = interfaceController
        carWindow = window
        window.rootViewController = UIHostingController(rootView: CarMapView())

        mapTemplate.mapDelegate = self
        mapTemplate.leadingNavigationBarButtons = [
            CPBarButton(title: "Ara") { [weak self] _ in self?.showSearch() },
            CPBarButton(title: "Favoriler") { [weak self] _ in self?.showFavorites() }
        ]
        interfaceController.setRootTemplate(mapTemplate, animated: true, completion: nil)

        nav.onChange = { [weak self] in self?.sync() }
        sync()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        nav.onChange = nil
        // CarPlay bağlantısı kesildi: araç büyük ihtimalle park edildi.
        ParkingDetector.shared.carDidStop()
        session = nil
        sessionRoute = nil
        sessionTrip = nil
        previewedRoute = nil
        previewedOptions = []
        self.interfaceController = nil
        carWindow = nil
    }

    // MARK: - Durumu CarPlay'e yansıt

    private func sync() {
        guard interfaceController != nil else { return }

        if nav.isNavigating, let route = nav.route {
            if sessionRoute !== route {
                // Yeni rota ya da yeniden hesaplama: eski oturumu kapatıp yenisini aç.
                session?.finishTrip()
                mapTemplate.hideTripPreviews()
                let trip = makeTrip([route])
                session = mapTemplate.startNavigationSession(for: trip)
                sessionTrip = trip
                sessionRoute = route
                previewedOptions = []
                sessionStepIndex = -1
                previewedRoute = nil
                mapTemplate.trailingNavigationBarButtons = [
                    CPBarButton(title: "Bitir") { [weak self] _ in self?.nav.end() }
                ]
            }
            showBreakAlertIfNeeded()
            showHazardAlertIfNeeded()
            guard let session, let step = nav.upcomingStep else { return }
            let timeRemaining = max(0, (nav.eta ?? Date()).timeIntervalSinceNow)
            if sessionStepIndex != nav.upcomingIndex {
                let maneuver = CPManeuver()
                maneuver.instructionVariants = [step.instructions]
                session.upcomingManeuvers = [maneuver]
                sessionStepIndex = nav.upcomingIndex
            }
            if let maneuver = session.upcomingManeuvers.first {
                session.updateEstimates(
                    CPTravelEstimates(distanceRemaining: Measurement(value: nav.distanceToManeuver, unit: UnitLength.meters),
                                      timeRemaining: 0),
                    for: maneuver
                )
            }
            if let sessionTrip {
                // Varış saati ve kalan mesafe araç ekranında da görünsün.
                mapTemplate.update(
                    CPTravelEstimates(distanceRemaining: Measurement(value: nav.remainingDistance, unit: UnitLength.meters),
                                      timeRemaining: timeRemaining),
                    for: sessionTrip,
                    with: .default
                )
            }
            return
        }

        if let session {
            session.finishTrip()
            self.session = nil
            sessionRoute = nil
            sessionTrip = nil
            mapTemplate.trailingNavigationBarButtons = []
        }

        if let route = nav.route {
            let options = nav.alternatives.isEmpty ? [route] : nav.alternatives
            // Aynı seçenekler arasında seçim değiştiyse (telefonda ya da araçta) yeniden çizme.
            if previewedOptions.count == options.count, zip(previewedOptions, options).allSatisfy({ $0 === $1 }) { return }
            let trip = makeTrip(options)
            mapTemplate.showTripPreviews([trip], textConfiguration: CPTripPreviewTextConfiguration(
                startButtonTitle: "Başlat", additionalRoutesButtonTitle: "Diğer rotalar", overviewButtonTitle: "Genel bakış"))
            previewedRoute = route
            previewedOptions = options
        } else if previewedRoute != nil {
            mapTemplate.hideTripPreviews()
            previewedRoute = nil
            previewedOptions = []
        }
    }

    /// Her rota seçeneği bir `CPRouteChoice`; `userInfo` seçeneğin sırası.
    private func makeTrip(_ options: [NavRoute]) -> CPTrip {
        let choices = options.enumerated().map { index, option in
            let summary = "\(formattedTime(option.expectedTravelTime)) · \(formattedDistance(option.distance))"
            let choice = CPRouteChoice(summaryVariants: [summary],
                                       additionalInformationVariants: [option.name],
                                       selectionSummaryVariants: [summary])
            choice.userInfo = index
            return choice
        }
        return CPTrip(origin: .forCurrentLocation(),
                      destination: nav.destination?.mapItem ?? .forCurrentLocation(),
                      routeChoices: choices)
    }

    private func option(for routeChoice: CPRouteChoice) -> NavRoute? {
        guard let index = routeChoice.userInfo as? Int, index < previewedOptions.count else { return nil }
        return previewedOptions[index]
    }

    private func showBreakAlertIfNeeded() {
        guard nav.suggestBreak else {
            breakAlertShown = false
            return
        }
        guard !breakAlertShown else { return }
        breakAlertShown = true
        let alert = CPNavigationAlert(
            titleVariants: ["Mola vermek ister misin?"],
            subtitleVariants: ["İki saattir yoldasın."],
            image: nil,
            primaryAction: CPAlertAction(title: "Tamam", style: .default) { [weak self] _ in
                self?.nav.suggestBreak = false
            },
            secondaryAction: nil,
            duration: 20
        )
        mapTemplate.present(navigationAlert: alert, animated: true)
    }

    /// Okul bölgesi / yaya geçidi: telefondaki şeridin CarPlay karşılığı, birkaç saniye görünür.
    private func showHazardAlertIfNeeded() {
        guard let alert = HazardMonitor.shared.alert, alert != shownHazard,
              mapTemplate.currentNavigationAlert == nil else { return }
        shownHazard = alert
        let navigationAlert = CPNavigationAlert(
            titleVariants: [alert.kind.title],
            subtitleVariants: alert.distance >= 20 ? ["\(alert.distance) m ileride"] : [],
            image: UIImage(systemName: alert.kind.symbol),
            primaryAction: CPAlertAction(title: "Tamam", style: .default) { _ in },
            secondaryAction: nil,
            duration: 6
        )
        mapTemplate.present(navigationAlert: navigationAlert, animated: true)
    }

    // MARK: - CPMapTemplateDelegate

    func mapTemplate(_ mapTemplate: CPMapTemplate, selectedPreviewFor trip: CPTrip, using routeChoice: CPRouteChoice) {
        if let option = option(for: routeChoice) { nav.select(option) }
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, startedTrip trip: CPTrip, using routeChoice: CPRouteChoice) {
        if let option = option(for: routeChoice) { nav.select(option) }
        nav.start()
    }

    // MARK: - Favoriler

    private func showFavorites() {
        let store = FavoritesStore.shared
        var places: [(Place, String)] = []
        if let home = store.home { places.append((home, "Ev")) }
        if let work = store.work { places.append((work, "İş")) }
        places += store.favorites.map { ($0, "Sık kullanılan") }
        places += store.recents.prefix(6).map { ($0, "Son gidilen") }

        let items = places.map { place, kind in
            let item = CPListItem(text: place.name, detailText: kind)
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    try? await self?.nav.preview(to: place, by: .automobile)
                    self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                    completion()
                }
            }
            return item
        }
        let template = CPListTemplate(title: "Favoriler", sections: [CPListSection(items: items)])
        if items.isEmpty {
            template.emptyViewTitleVariants = ["Kayıtlı yer yok"]
            template.emptyViewSubtitleVariants = ["Telefonda ev, iş ya da sık kullanılan yer ekle."]
        }
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    // MARK: - Arama

    private func showSearch() {
        let searchTemplate = CPSearchTemplate()
        searchTemplate.delegate = self
        interfaceController?.pushTemplate(searchTemplate, animated: true, completion: nil)
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate,
                        updatedSearchText searchText: String,
                        completionHandler: @escaping ([CPListItem]) -> Void) {
        guard !searchText.isEmpty else {
            completionHandler([])
            return
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = searchText
        if let location = nav.location {
            request.region = MKCoordinateRegion(center: location.coordinate,
                                                latitudinalMeters: 50_000,
                                                longitudinalMeters: 50_000)
        }
        MKLocalSearch(request: request).start { response, _ in
            let items = (response?.mapItems ?? []).map { mapItem in
                let item = CPListItem(text: mapItem.name, detailText: mapItem.placemark.title)
                item.userInfo = mapItem
                return item
            }
            completionHandler(items)
        }
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate,
                        selectedResult item: CPListItem,
                        completionHandler: @escaping () -> Void) {
        guard let mapItem = item.userInfo as? MKMapItem else {
            completionHandler()
            return
        }
        Task {
            try? await nav.preview(to: Place(mapItem), by: .automobile)
            interfaceController?.popToRootTemplate(animated: true, completion: nil)
            completionHandler()
        }
    }
}

/// CarPlay ekranındaki harita: konumu takip eder, rotayı çizer.
private struct CarMapView: View {
    private let nav = NavigationManager.shared
    @State private var position: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        Map(position: $position) {
            UserAnnotation()
            if let route = nav.route {
                MapPolyline(route.polyline)
                    .stroke(Color("BrandCyan"), lineWidth: 8)
            }
        }
    }
}
