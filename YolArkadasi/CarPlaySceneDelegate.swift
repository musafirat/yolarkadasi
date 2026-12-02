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
            CPBarButton(title: "Ara") { [weak self] _ in self?.showSearch() }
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
        previewedRoute = nil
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
                session = mapTemplate.startNavigationSession(for: makeTrip(route))
                sessionRoute = route
                sessionStepIndex = -1
                previewedRoute = nil
                mapTemplate.trailingNavigationBarButtons = [
                    CPBarButton(title: "Bitir") { [weak self] _ in self?.nav.end() }
                ]
            }
            guard let session, let step = nav.upcomingStep else { return }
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
            return
        }

        if let session {
            session.finishTrip()
            self.session = nil
            sessionRoute = nil
            mapTemplate.trailingNavigationBarButtons = []
        }

        if let route = nav.route {
            guard previewedRoute !== route else { return }
            let trip = makeTrip(route)
            mapTemplate.showTripPreviews([trip], textConfiguration: nil)
            mapTemplate.updateEstimates(
                CPTravelEstimates(distanceRemaining: Measurement(value: route.distance, unit: UnitLength.meters),
                                  timeRemaining: route.expectedTravelTime),
                for: trip
            )
            previewedRoute = route
        } else if previewedRoute != nil {
            mapTemplate.hideTripPreviews()
            previewedRoute = nil
        }
    }

    private func makeTrip(_ route: NavRoute) -> CPTrip {
        let choice = CPRouteChoice(summaryVariants: [route.name],
                                   additionalInformationVariants: [],
                                   selectionSummaryVariants: [])
        return CPTrip(origin: .forCurrentLocation(),
                      destination: nav.destination?.mapItem ?? .forCurrentLocation(),
                      routeChoices: [choice])
    }

    // MARK: - CPMapTemplateDelegate

    func mapTemplate(_ mapTemplate: CPMapTemplate, startedTrip trip: CPTrip, using routeChoice: CPRouteChoice) {
        nav.start()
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
