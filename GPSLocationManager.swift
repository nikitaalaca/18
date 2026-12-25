import Foundation
import CoreLocation
import Combine

final class GPSLocationManager: NSObject, ObservableObject {
    @Published var speedKmh: Double = 0
    @Published var altitudeM: Double = 0
    @Published var courseDeg: Double = 0

    @Published var coordinate: CLLocationCoordinate2D? {
        didSet { updateStatusText() }
    }

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined {
        didSet { updateStatusText() }
    }

    @Published var statusText: String = "Ожидание доступа"

    private func updateStatusText() {
        switch authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            statusText = coordinate != nil ? "GPS активен" : "Поиск спутников…"
        case .denied, .restricted:
            statusText = "Нет доступа к GPS"
        default:
            statusText = "Ожидание доступа"
        }
    }

    private let manager = CLLocationManager()
    private var isStarted = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 1
    }

    func requestAndStart() {
        authorizationStatus = manager.authorizationStatus
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            startUpdates()
        default:
            break
        }
    }

    func startUpdates() {
        guard !isStarted else { return }
        isStarted = true
        manager.startUpdatingLocation()
    }

    func stopUpdates() {
        isStarted = false
        manager.stopUpdatingLocation()
    }
}

extension GPSLocationManager: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            startUpdates()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        coordinate = loc.coordinate
        if loc.speed >= 0 {
            speedKmh = loc.speed * 3.6
        }
        altitudeM = loc.altitude
        if loc.course >= 0 {
            courseDeg = loc.course
        }
    }
}
