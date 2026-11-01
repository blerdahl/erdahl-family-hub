import Combine
import Foundation
import Observation

/// Jack's medicine-dose and temperature log, synced through `FamilySyncStore`
/// so both phones see the same history and the same minimum-interval
/// settings. Each dose, each temperature reading, and each medicine's
/// minimum interval override is its own `FamilySyncStore` record, the same
/// pattern `JackVaccineStore` and `JackSolidsStore` use. Deleting a dose or
/// reading writes a tombstone payload rather than removing it, since
/// `FamilySyncStore` has no delete.
///
/// General guidance only, not medical advice. This store never computes or
/// suggests a dosing amount — `MedicineDoseRecord.amount` is whatever the
/// parent typed in, and the only timing math here is "has the minimum
/// interval since the last dose passed yet."
@MainActor
@Observable
final class JackHealthStore {
    private static let dosePrefix = "medicinedose:"
    private static let temperaturePrefix = "temperature:"
    private static let intervalPrefix = "medicineinterval:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var doses: [MedicineDoseRecord] = []
    private(set) var temperatures: [TemperatureReading] = []
    private(set) var intervalOverrides: [String: Double] = [:]

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        apply(familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.apply(records)
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func saveDose(_ dose: MedicineDoseRecord) async {
        guard let payload = Self.encode(dose) else { return }
        await familySync.save(key: FamilySyncKey.medicineDose(dose.id), payload: payload)
    }

    func deleteDose(id: String) async {
        await familySync.save(key: FamilySyncKey.medicineDose(id), payload: Self.deletedPayload)
        JackMedicineNotifier.cancel(doseID: id)
    }

    func saveTemperature(_ reading: TemperatureReading) async {
        guard let payload = Self.encode(reading) else { return }
        await familySync.save(key: FamilySyncKey.temperature(reading.id), payload: payload)
    }

    func deleteTemperature(id: String) async {
        await familySync.save(key: FamilySyncKey.temperature(id), payload: Self.deletedPayload)
    }

    func minimumIntervalHours(forKey key: String) -> Double {
        intervalOverrides[key] ?? JackMedicineCatalog.defaultIntervalHours(forKey: key)
    }

    func setMinimumIntervalHours(_ hours: Double, forKey key: String) async {
        await familySync.save(key: FamilySyncKey.medicineInterval(key), payload: String(hours))
    }

    func lastDose(forKey key: String) -> MedicineDoseRecord? {
        doses.filter { $0.medicineKey == key }.max { $0.time < $1.time }
    }

    func nextDoseOK(forKey key: String) -> Date? {
        guard let last = lastDose(forKey: key) else { return nil }
        return JackMedicineSchedule.nextDoseOK(lastDoseTime: last.time, intervalHours: minimumIntervalHours(forKey: key))
    }

    private func apply(_ records: [String: FamilyExtraRecord]) {
        doses = Self.parseDoses(from: records)
        temperatures = Self.parseTemperatures(from: records)
        intervalOverrides = Self.parseIntervals(from: records)
    }

    private static func parseDoses(from records: [String: FamilyExtraRecord]) -> [MedicineDoseRecord] {
        records.values
            .compactMap { record -> MedicineDoseRecord? in
                guard record.key.hasPrefix(dosePrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { $0.time > $1.time }
    }

    private static func parseTemperatures(from records: [String: FamilyExtraRecord]) -> [TemperatureReading] {
        records.values
            .compactMap { record -> TemperatureReading? in
                guard record.key.hasPrefix(temperaturePrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { $0.date > $1.date }
    }

    private static func parseIntervals(from records: [String: FamilyExtraRecord]) -> [String: Double] {
        var result: [String: Double] = [:]
        for record in records.values where record.key.hasPrefix(intervalPrefix) {
            guard record.payload != deletedPayload, let hours = Double(record.payload) else { continue }
            let key = String(record.key.dropFirst(intervalPrefix.count))
            result[key] = hours
        }
        return result
    }

    private static func encode<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode<T: Decodable>(_ payload: String) -> T? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(T.self, from: data)
    }
}
