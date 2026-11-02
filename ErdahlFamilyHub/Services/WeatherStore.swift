import CoreLocation
import Observation
import WeatherKit

/// Current-conditions snapshot for the Home weather card. `snapshot` is `nil`
/// whenever location or WeatherKit access hasn't produced data yet — callers
/// should consult `isLoading`/`failure` to show a loading or error state
/// rather than hiding the card outright.
@MainActor
@Observable
final class WeatherStore: NSObject {
    struct Snapshot {
        var symbolName: String
        var temperature: String
        var high: String
        var low: String
    }

    enum Failure: Equatable {
        case locationDenied
        case locationUnavailable
        case weatherService(String)
    }

    private(set) var snapshot: Snapshot?
    private(set) var isLoading = true
    private(set) var failure: Failure?

    private let locationManager = CLLocationManager()
    private var hasStarted = false
    private var authorizationContinuation: CheckedContinuation<Void, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    private enum LocationAccessError: Error {
        case denied
    }

    override init() {
        super.init()
        locationManager.delegate = self
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        Task { await load() }
    }

    func retry() {
        guard !isLoading else { return }
        isLoading = true
        Task { await load() }
    }

    private func load() async {
        defer { isLoading = false }
        do {
            let location = try await currentLocation()
            let (current, daily) = try await WeatherService.shared.weather(
                for: location,
                including: .current,
                .daily
            )
            guard let today = daily.forecast.first else {
                snapshot = nil
                failure = .weatherService("No forecast available")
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
            failure = nil
        } catch let error as LocationAccessError {
            snapshot = nil
            failure = .locationDenied
            log(error)
        } catch let error as CLError where error.code == .denied {
            snapshot = nil
            failure = .locationDenied
            log(error)
        } catch let error as CLError {
            snapshot = nil
            failure = .locationUnavailable
            log(error)
        } catch {
            snapshot = nil
            failure = .weatherService(String(describing: error))
            log(error)
        }
    }

    private func log(_ error: Error) {
        print("WeatherStore: load failed – \(error)")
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
            throw LocationAccessError.denied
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
