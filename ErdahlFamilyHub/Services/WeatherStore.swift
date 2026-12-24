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
    struct Snapshot: Codable, Equatable {
        var symbolName: String
        var temperature: String
        var high: String
        var low: String
        /// WeatherKit's own condition text ("Mostly Clear"). Optional so
        /// caches written before r18 still decode.
        var conditionText: String? = nil
    }

    /// One upcoming hour for Home's frosted hourly strip (r18).
    struct HourlyItem: Codable, Equatable, Identifiable {
        var date: Date
        var symbolName: String
        var temperature: String
        var id: Date { date }
    }

    enum Failure: Equatable {
        case locationDenied
        case locationUnavailable
        case weatherService(String)
    }

    private(set) var snapshot: Snapshot?
    private(set) var hourly: [HourlyItem] = []
    private(set) var isLoading = true
    private(set) var failure: Failure?

    private let locationManager = CLLocationManager()
    private var isFetching = false
    private var lastFetchAt: Date?
    private var authorizationContinuation: CheckedContinuation<Void, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    private enum LocationAccessError: Error {
        case denied
    }

    /// Below this age, a cached WeatherKit result is shown as-is and no
    /// network fetch is made — keeps a tab switch or re-appearance from
    /// re-hitting WeatherKit every time.
    private static let cacheLifetime: TimeInterval = 20 * 60
    /// Below this age, CLLocationManager's own last fix is reused instead of
    /// requesting a brand-new one (which is what made weather take ~10s).
    private static let locationCacheLifetime: TimeInterval = 30 * 60

    private struct CachedPayload: Codable {
        var snapshot: Snapshot
        var fetchedAt: Date
        var hourly: [HourlyItem]? = nil
    }
    private static let cacheKey = "weatherCacheV1"

    override init() {
        super.init()
        locationManager.delegate = self
        loadCache()
    }

    /// Starts the location + WeatherKit pipeline. Safe to call repeatedly
    /// (app launch, then again when Home appears): once a fetch has
    /// succeeded within `cacheLifetime`, later calls are a no-op so the
    /// cached snapshot already on screen is left alone.
    func start() {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        guard shouldFetch, !isFetching else { return }
        isFetching = true
        if snapshot == nil { isLoading = true }
        Task {
            await load()
            isFetching = false
        }
    }

    /// User-initiated retry from the error state. Bypasses the cache-age
    /// throttle `start()` applies.
    func retry() {
        guard !isFetching else { return }
        isFetching = true
        isLoading = true
        Task {
            await load()
            isFetching = false
        }
    }

    private var shouldFetch: Bool {
        guard let lastFetchAt else { return true }
        return Date().timeIntervalSince(lastFetchAt) >= Self.cacheLifetime
    }

    private func load() async {
        defer { isLoading = false }
        do {
            let location = try await currentLocation()
            let (current, daily, hourlyForecast) = try await WeatherService.shared.weather(
                for: location,
                including: .current,
                .daily,
                .hourly
            )
            guard let today = daily.forecast.first else {
                if snapshot == nil { failure = .weatherService("No forecast available") }
                return
            }
            let temperatureFormat = Measurement<UnitTemperature>.FormatStyle(
                width: .narrow,
                usage: .weather,
                numberFormatStyle: .number.precision(.fractionLength(0))
            )
            let fresh = Snapshot(
                symbolName: current.symbolName,
                temperature: current.temperature.formatted(temperatureFormat),
                high: today.highTemperature.formatted(temperatureFormat),
                low: today.lowTemperature.formatted(temperatureFormat),
                conditionText: current.condition.description
            )
            let hourStart = Date().addingTimeInterval(-30 * 60)
            let freshHourly = hourlyForecast.forecast
                .filter { $0.date >= hourStart }
                // iPhone shows 6; iPad shows up to 12 in its wider strip.
                .prefix(12)
                .map {
                    HourlyItem(
                        date: $0.date,
                        symbolName: $0.symbolName,
                        temperature: $0.temperature.formatted(temperatureFormat)
                    )
                }
            hourly = Array(freshHourly)
            snapshot = fresh
            failure = nil
            let fetchedAt = Date()
            lastFetchAt = fetchedAt
            saveCache(fresh, fetchedAt: fetchedAt)
        } catch let error as LocationAccessError {
            // Keep whatever snapshot is already on screen (cached or live)
            // rather than blanking it out over a permission hiccup.
            if snapshot == nil { failure = .locationDenied }
            log(error)
        } catch let error as CLError where error.code == .denied {
            if snapshot == nil { failure = .locationDenied }
            log(error)
        } catch let error as CLError {
            if snapshot == nil { failure = .locationUnavailable }
            log(error)
        } catch {
            if snapshot == nil { failure = .weatherService(String(describing: error)) }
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
        // Reuse CoreLocation's own last fix when it's recent enough, rather
        // than requesting a brand-new one every time weather loads.
        if let cached = locationManager.location,
           Date().timeIntervalSince(cached.timestamp) < Self.locationCacheLifetime {
            return cached
        }
        // A reduced-accuracy fix resolves far faster than the default best
        // accuracy, and three-kilometer precision is plenty for a forecast.
        locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        return try await withCheckedThrowingContinuation { continuation in
            locationContinuation = continuation
            locationManager.requestLocation()
        }
    }

    #if DEBUG
    /// Seeds a fixed forecast for App Store / UI-test screenshots so Home
    /// never shows a location prompt or "Weather unavailable" card.
    func applyDemoSnapshot(_ snapshot: Snapshot, hourly: [HourlyItem] = []) {
        self.snapshot = snapshot
        self.hourly = hourly
        isLoading = false
        failure = nil
        isFetching = false
        lastFetchAt = Date()
    }
    #endif

    // MARK: - Disk cache

    private func loadCache() {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return }
        guard let data = defaults.data(forKey: Self.cacheKey) else { return }
        guard let cached = try? JSONDecoder().decode(CachedPayload.self, from: data) else { return }
        snapshot = cached.snapshot
        hourly = cached.hourly ?? []
        lastFetchAt = cached.fetchedAt
        isLoading = false
    }

    private func saveCache(_ snapshot: Snapshot, fetchedAt: Date) {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return }
        guard let data = try? JSONEncoder().encode(CachedPayload(snapshot: snapshot, fetchedAt: fetchedAt, hourly: hourly)) else { return }
        defaults.set(data, forKey: Self.cacheKey)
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
