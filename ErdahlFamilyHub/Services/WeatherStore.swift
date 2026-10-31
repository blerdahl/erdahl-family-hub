import CoreLocation
import Observation
import WeatherKit

/// Current-conditions snapshot for the Home weather card. `nil` whenever
/// location or WeatherKit access is unavailable — the card hides itself rather
/// than show an error, since the WeatherKit entitlement may be absent.
@MainActor
@Observable
final class WeatherStore: NSObject {
    struct Snapshot {
        var symbolName: String
        var temperature: String
        var high: String
        var low: String
    }

    private(set) var snapshot: Snapshot?

    private let locationManager = CLLocationManager()
    private var hasStarted = false
    private var authorizationContinuation: CheckedContinuation<Void, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        locationManager.delegate = self
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        Task { await load() }
    }

    private func load() async {
        do {
            let location = try await currentLocation()
            let (current, daily) = try await WeatherService.shared.weather(
                for: location,
                including: .current,
                .daily
            )
            guard let today = daily.forecast.first else {
                snapshot = nil
                return
            }
            let temperatureFormat = Measurement<UnitTemperature>.FormatStyle(
                width: .narrow,
                usage: .weather,
                numberFormatStyle: .number.precision(.fractionLength(0))
            )
            snapshot = Snapshot(
                symbolName: current.symbolName,
                temperature: current.temperature.formatted(temperatureFormat),
                high: today.highTemperature.formatted(temperatureFormat),
                low: today.lowTemperature.formatted(temperatureFormat)
            )
        } catch {
            snapshot = nil
        }
    }

    private func currentLocation() async throws -> CLLocation {
        if locationManager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorizationContinuation = continuation
                locationManager.requestWhenInUseAuthorization()
            }
        }
        guard
            locationManager.authorizationStatus == .authorizedWhenInUse
                || locationManager.authorizationStatus == .authorizedAlways
        else {
            throw CLError(.denied)
        }
        return try await withCheckedThrowingContinuation { continuation in
            locationContinuation = continuation
            locationManager.requestLocation()
        }
    }
}

extension WeatherStore: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            authorizationContinuation?.resume()
            authorizationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            locationContinuation?.resume(returning: location)
            locationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            locationContinuation?.resume(throwing: error)
            locationContinuation = nil
        }
    }
}
