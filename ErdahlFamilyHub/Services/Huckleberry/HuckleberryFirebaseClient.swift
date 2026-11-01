import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

/// Read-only Firebase client for Huckleberry.
///
/// This type signs in and reads. It never creates, changes, or removes a
/// Firestore document. Diaper and feed logging stays in the Huckleberry app.
///
/// Firestore security rules reject plain REST reads, so the official iOS SDK
/// is the transport. Collection names match the community clients:
/// `users`, `childs` (the spelling Huckleberry uses), `feed/{child}/intervals`,
/// `diaper/{child}/intervals`, `pump/{child}/intervals`, and `sleep/{child}/intervals`.
final class HuckleberryFirebaseClient: HuckleberryClient {
    static let appName = "huckleberry"

    var preferredChildName: String?

    var isSignedIn: Bool {
        guard let app = FirebaseApp.app(name: Self.appName) else { return false }
        return Auth.auth(app: app).currentUser != nil
    }

    func signIn(email: String, password: String) async throws -> HuckleberrySession {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            throw HuckleberryError.invalidLogin
        }
        do {
            let auth = try makeAuth()
            let result = try await auth.signIn(withEmail: trimmedEmail, password: password)
            return await session(from: result.user, fallbackEmail: trimmedEmail)
        } catch let error as HuckleberryError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func restorePersistedUser() async throws -> HuckleberrySession? {
        let auth = try makeAuth()
        guard let user = await firstResolvedUser(auth) else { return nil }
        return await session(from: user, fallbackEmail: user.email ?? "")
    }

    func signOut() async {
        guard let app = FirebaseApp.app(name: Self.appName) else { return }
        try? Auth.auth(app: app).signOut()
    }

    func loadSnapshot(window: DateInterval, calendar: Calendar) async throws -> HuckleberryRawSnapshot {
        do {
            let auth = try makeAuth()
            guard let uid = auth.currentUser?.uid else { throw HuckleberryError.notSignedIn }
            let db = try database()
            var context = try await resolveChild(uid: uid, db: db, calendar: calendar)
            let feedDocument = try? await db.collection("feed").document(context.id).getDocument()
            context.preferredUnits = HuckleberryDecoder.preferredUnits(fromFeedDocument: feedDocument?.data())
            let feeds = try await fetchIntervals(collection: "feed", childID: context.id, window: window, db: db)
            let diapers = try await fetchIntervals(collection: "diaper", childID: context.id, window: window, db: db)
            let pumps = (try? await fetchIntervals(collection: "pump", childID: context.id, window: window, db: db)) ?? []
            let sleeps = (try? await fetchIntervals(collection: "sleep", childID: context.id, window: window, db: db)) ?? []
            return HuckleberryRawSnapshot(
                childID: context.id,
                childName: context.name,
                birthdate: context.birthdate,
                preferredUnits: context.preferredUnits,
                feedDocuments: feeds,
                diaperDocuments: diapers,
                pumpDocuments: pumps,
                sleepDocuments: sleeps
            )
        } catch let error as HuckleberryError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func observeSnapshots(
        context: HuckleberryChildContext,
        window: DateInterval,
        onUpdate: @escaping (Result<HuckleberryRawSnapshot, Error>) -> Void
    ) -> HuckleberryObservation {
        let watch = SnapshotWatch(context: context, window: window, onUpdate: onUpdate)
        do {
            watch.start(db: try database())
        } catch let error as HuckleberryError {
            onUpdate(.failure(error))
        } catch {
            onUpdate(.failure(Self.map(error)))
        }
        return watch
    }

    private func resolveChild(uid: String, db: Firestore, calendar: Calendar) async throws -> HuckleberryChildContext {
        let userSnapshot = try await db.collection("users").document(uid).getDocument()
        guard let userData = userSnapshot.data() else { throw HuckleberryError.noChild }
        let children = childChoices(from: userData)
        guard !children.isEmpty else { throw HuckleberryError.noChild }

        let preferred = preferredChildName?.nilIfBlank
        let nicknameMatchesPreferred = children.contains { choice in
            HuckleberryChildPicker.matches(choice.nickname, preferredName: preferred)
        }
        let idsToFetch = (children.count > 1 && !nicknameMatchesPreferred) ? children.map(\.id) : []
        var names: [String: String] = [:]
        var birthValues: [String: Any] = [:]
        for id in idsToFetch {
            let snapshot = try await db.collection("childs").document(id).getDocument()
            storeChild(snapshot.data(), id: id, names: &names, birthValues: &birthValues)
        }

        let lastChildID = userData["lastChild"] as? String
        guard let childID = HuckleberryChildPicker.pick(
            children: children,
            namesByID: names,
            lastChildID: lastChildID,
            preferredName: preferred
        ) else {
            throw HuckleberryError.noChild
        }

        if names[childID] == nil && birthValues[childID] == nil {
            let snapshot = try await db.collection("childs").document(childID).getDocument()
            storeChild(snapshot.data(), id: childID, names: &names, birthValues: &birthValues)
        }

        let nickname = children.first { $0.id == childID }?.nickname
        let name = names[childID]?.nilIfBlank ?? nickname?.nilIfBlank ?? preferred ?? "Child"
        return HuckleberryChildContext(
            id: childID,
            name: name,
            birthdate: HuckleberryDecoder.parseBirthdate(Self.birthdateInput(birthValues[childID]), calendar: calendar),
            preferredUnits: nil
        )
    }

    private func storeChild(
        _ fields: [String: Any]?,
        id: String,
        names: inout [String: String],
        birthValues: inout [String: Any]
    ) {
        if let name = fields?["childsName"] as? String {
            names[id] = name
        }
        if let birthdate = fields?["birthdate"] {
            birthValues[id] = birthdate
        }
    }

    private func childChoices(from userData: [String: Any]) -> [HuckleberryChildChoice] {
        guard let list = userData["childList"] as? [Any] else { return [] }
        return list.compactMap { item in
            guard let fields = item as? [String: Any] else { return nil }
            guard let cid = fields["cid"] as? String, !cid.isEmpty else { return nil }
            return HuckleberryChildChoice(id: cid, nickname: fields["nickname"] as? String)
        }
    }

    /// Regular interval docs are queried by `start`. Batch docs (`multi == true`)
    /// are read whole and filtered in memory, which is how the reference
    /// clients read history. If that query fails, the whole subcollection is
    /// read and filtered locally.
    private func fetchIntervals(
        collection name: String,
        childID: String,
        window: DateInterval,
        db: Firestore
    ) async throws -> [HuckleberryRawDocument] {
        let intervals = db.collection(name).document(childID).collection("intervals")
        do {
            let regular = try await Self.rangeQuery(intervals, window: window).getDocuments()
            let multi = try await intervals.whereField("multi", isEqualTo: true).getDocuments()
            return Self.merge(regular.documents.map(Self.raw), multi.documents.map(Self.raw))
        } catch {
            let all = try await intervals.getDocuments()
            return all.documents.map(Self.raw)
        }
    }

    private func makeAuth() throws -> Auth {
        Auth.auth(app: try firebaseApp())
    }

    private func database() throws -> Firestore {
        Firestore.firestore(app: try firebaseApp())
    }

    /// Firebase raises if `configure` runs off the main thread. Callers may be
    /// resuming after an `await`, so hop back when needed.
    private func firebaseApp() throws -> FirebaseApp {
        if Thread.isMainThread {
            return try configureFirebaseApp()
        }
        return try DispatchQueue.main.sync {
            try configureFirebaseApp()
        }
    }

    private func configureFirebaseApp() throws -> FirebaseApp {
        if let existing = FirebaseApp.app(name: Self.appName) {
            return existing
        }
        let options = FirebaseOptions(
            googleAppID: HuckleberryFirebaseConfig.iosClientAppID,
            gcmSenderID: HuckleberryFirebaseConfig.projectNumber
        )
        options.apiKey = HuckleberryFirebaseConfig.apiKey
        options.projectID = HuckleberryFirebaseConfig.projectID
        options.storageBucket = HuckleberryFirebaseConfig.storageBucket
        FirebaseApp.configure(name: Self.appName, options: options)
        guard let app = FirebaseApp.app(name: Self.appName) else {
            throw HuckleberryError.configuration
        }
        return app
    }

    private func firstResolvedUser(_ auth: Auth) async -> User? {
        let box = AuthListenerBox()
        return await withCheckedContinuation { continuation in
            box.continuation = continuation
            box.handle = auth.addStateDidChangeListener { _, user in
                box.finish(auth: auth, user: user)
            }
            // Firebase delivers the first user asynchronously, after `handle`
            // is assigned. If a callback ever runs inline, the handle is still
            // nil inside `finish`, so remove the listener here instead.
            if box.continuation == nil, let handle = box.handle {
                auth.removeStateDidChangeListener(handle)
                box.handle = nil
            }
        }
    }

    private func session(from user: User, fallbackEmail: String) async -> HuckleberrySession {
        let token = try? await user.getIDTokenResult()
        return HuckleberrySession(
            userID: user.uid,
            email: user.email?.nilIfBlank ?? fallbackEmail,
            refreshToken: user.refreshToken,
            idToken: token?.token,
            idTokenExpiration: token?.expirationDate
        )
    }

    fileprivate static func rangeQuery(_ collection: CollectionReference, window: DateInterval) -> Query {
        collection
            .whereField("start", isGreaterThanOrEqualTo: window.start.timeIntervalSince1970)
            .whereField("start", isLessThan: window.end.timeIntervalSince1970)
            .order(by: "start")
    }

    fileprivate static func raw(_ snapshot: QueryDocumentSnapshot) -> HuckleberryRawDocument {
        HuckleberryRawDocument(id: snapshot.documentID, fields: snapshot.data())
    }

    fileprivate static func merge(
        _ first: [HuckleberryRawDocument]?,
        _ second: [HuckleberryRawDocument]?
    ) -> [HuckleberryRawDocument] {
        var byID: [String: HuckleberryRawDocument] = [:]
        var order: [String] = []
        for document in (first ?? []) + (second ?? []) where byID[document.id] == nil {
            byID[document.id] = document
            order.append(document.id)
        }
        return order.compactMap { byID[$0] }
    }

    fileprivate static func birthdateInput(_ value: Any?) -> Any? {
        if let timestamp = value as? Timestamp {
            return timestamp.seconds
        }
        return value
    }

    fileprivate static func map(_ error: Error) -> HuckleberryError {
        if let error = error as? HuckleberryError { return error }
        let nsError = error as NSError
        if nsError.domain == AuthErrorDomain {
            switch nsError.code {
            case 17004, 17005, 17008, 17009, 17011:
                return .invalidLogin
            case 17020:
                return .network
            case 17023, 17028:
                return .unavailable
            default:
                return .unavailable
            }
        }
        if nsError.domain == FirestoreErrorDomain {
            switch nsError.code {
            case 4, 8, 14:
                return .network
            case 7, 16:
                return .unavailable
            default:
                return .unreadable
            }
        }
        if nsError.domain == NSURLErrorDomain {
            return .network
        }
        return .unreadable
    }
}

private final class AuthListenerBox {
    var continuation: CheckedContinuation<User?, Never>?
    var handle: AuthStateDidChangeListenerHandle?

    func finish(auth: Auth, user: User?) {
        guard let continuation else { return }
        self.continuation = nil
        if let handle {
            auth.removeStateDidChangeListener(handle)
            self.handle = nil
        }
        continuation.resume(returning: user)
    }
}

/// Live reads of the interval subcollections. Callbacks arrive on a private
/// queue; the store hops back to the main actor. Removing the registration
/// stops the listener. Nothing here writes.
private final class SnapshotWatch: HuckleberryObservation {
    private enum Slot: Hashable {
        case feedRange
        case feedMulti
        case diaperRange
        case diaperMulti
        case pumpRange
        case pumpMulti
        case sleepRange
        case sleepMulti
    }

    private let context: HuckleberryChildContext
    private let window: DateInterval
    private let onUpdate: (Result<HuckleberryRawSnapshot, Error>) -> Void
    private let queue = DispatchQueue(label: "com.erdahl.familyhub.huckleberry.watch")
    private var db: Firestore?
    private var registrations: [ListenerRegistration] = []
    private var slots: [Slot: [HuckleberryRawDocument]] = [:]
    private var preferredUnits: String?
    private var generation = 0
    private var fellBack = false
    private var cancelled = false
    private var reportedTerminalError = false

    init(
        context: HuckleberryChildContext,
        window: DateInterval,
        onUpdate: @escaping (Result<HuckleberryRawSnapshot, Error>) -> Void
    ) {
        self.context = context
        self.window = window
        self.onUpdate = onUpdate
    }

    deinit {
        registrations.forEach { $0.remove() }
    }

    func cancel() {
        queue.sync {
            cancelled = true
            removeRegistrations()
        }
    }

    func start(db: Firestore) {
        queue.async {
            guard !self.cancelled else { return }
            self.db = db
            self.attachFiltered()
        }
    }

    private func attachFiltered() {
        guard let db, !cancelled else { return }
        generation += 1
        let generation = generation
        let feed = db.collection("feed").document(context.id).collection("intervals")
        let diaper = db.collection("diaper").document(context.id).collection("intervals")
        let pump = db.collection("pump").document(context.id).collection("intervals")
        let sleep = db.collection("sleep").document(context.id).collection("intervals")
        listen(HuckleberryFirebaseClient.rangeQuery(feed, window: window), slot: .feedRange, required: true, generation: generation)
        listen(feed.whereField("multi", isEqualTo: true), slot: .feedMulti, required: true, generation: generation)
        listen(HuckleberryFirebaseClient.rangeQuery(diaper, window: window), slot: .diaperRange, required: true, generation: generation)
        listen(diaper.whereField("multi", isEqualTo: true), slot: .diaperMulti, required: true, generation: generation)
        listen(HuckleberryFirebaseClient.rangeQuery(pump, window: window), slot: .pumpRange, required: false, generation: generation)
        listen(pump.whereField("multi", isEqualTo: true), slot: .pumpMulti, required: false, generation: generation)
        listen(HuckleberryFirebaseClient.rangeQuery(sleep, window: window), slot: .sleepRange, required: false, generation: generation)
        listen(sleep.whereField("multi", isEqualTo: true), slot: .sleepMulti, required: false, generation: generation)
        listenToUnits(db: db, generation: generation)
    }

    private func attachUnfiltered() {
        guard let db, !cancelled else { return }
        generation += 1
        let generation = generation
        fellBack = true
        slots = [:]
        let feed = db.collection("feed").document(context.id).collection("intervals")
        let diaper = db.collection("diaper").document(context.id).collection("intervals")
        let pump = db.collection("pump").document(context.id).collection("intervals")
        let sleep = db.collection("sleep").document(context.id).collection("intervals")
        listen(feed, slot: .feedRange, required: true, generation: generation)
        slots[.feedMulti] = []
        listen(diaper, slot: .diaperRange, required: true, generation: generation)
        slots[.diaperMulti] = []
        listen(pump, slot: .pumpRange, required: false, generation: generation)
        slots[.pumpMulti] = []
        listen(sleep, slot: .sleepRange, required: false, generation: generation)
        slots[.sleepMulti] = []
        listenToUnits(db: db, generation: generation)
    }

    private func listen(_ query: Query, slot: Slot, required: Bool, generation: Int) {
        let registration = query.addSnapshotListener { [weak self] snapshot, error in
            self?.queue.async {
                guard let self, self.generation == generation, !self.cancelled else { return }
                if let error {
                    self.fail(error, slot: slot, required: required)
                    return
                }
                self.slots[slot] = snapshot?.documents.map(HuckleberryFirebaseClient.raw) ?? []
                self.emit()
            }
        }
        registrations.append(registration)
    }

    private func listenToUnits(db: Firestore, generation: Int) {
        let registration = db.collection("feed").document(context.id).addSnapshotListener { [weak self] snapshot, _ in
            self?.queue.async {
                guard let self, self.generation == generation, !self.cancelled else { return }
                if let units = HuckleberryDecoder.preferredUnits(fromFeedDocument: snapshot?.data()) {
                    self.preferredUnits = units
                }
                self.emit()
            }
        }
        registrations.append(registration)
    }

    private func fail(_ error: Error, slot: Slot, required: Bool) {
        guard !cancelled else { return }
        if !required {
            guard slots[slot] == nil else { return }
            slots[slot] = []
            emit()
            return
        }
        if !fellBack {
            removeRegistrations()
            attachUnfiltered()
            return
        }
        guard !reportedTerminalError else { return }
        reportedTerminalError = true
        onUpdate(.failure(HuckleberryFirebaseClient.map(error)))
    }

    private func emit() {
        guard !cancelled else { return }
        let required: [Slot] = [
            .feedRange, .feedMulti, .diaperRange, .diaperMulti,
            .pumpRange, .pumpMulti, .sleepRange, .sleepMulti
        ]
        guard required.allSatisfy({ slots[$0] != nil }) else { return }
        let snapshot = HuckleberryRawSnapshot(
            childID: context.id,
            childName: context.name,
            birthdate: context.birthdate,
            preferredUnits: preferredUnits ?? context.preferredUnits,
            feedDocuments: HuckleberryFirebaseClient.merge(slots[.feedRange], slots[.feedMulti]),
            diaperDocuments: HuckleberryFirebaseClient.merge(slots[.diaperRange], slots[.diaperMulti]),
            pumpDocuments: HuckleberryFirebaseClient.merge(slots[.pumpRange], slots[.pumpMulti]),
            sleepDocuments: HuckleberryFirebaseClient.merge(slots[.sleepRange], slots[.sleepMulti])
        )
        onUpdate(.success(snapshot))
    }

    private func removeRegistrations() {
        registrations.forEach { $0.remove() }
        registrations = []
    }
}
