import Foundation
import Observation

/// Jack's read-only Huckleberry summary. Failures stay on this store so
/// groceries, to-dos, the schedule, family, and Wi-Fi keep working.
@MainActor
@Observable
final class JackStore {
    private let client: HuckleberryClient
    /// Selected kid's name from `FamilyProfile`, applied to Huckleberry reads and summaries.
    @ObservationIgnored var childNameProvider: (() -> String?)?
    /// Selected kid's birthday from `FamilyProfile`, preferred over the Huckleberry date.
    @ObservationIgnored var childBirthdayProvider: (() -> Date?)?
    /// Native feed log for the selected kid (see `JackNativeLogStore`), merged
    /// into Huckleberry's feeds so dashboards, insights, and the next-feed
    /// estimate see feeds logged in BrightDoor alongside any Huckleberry history.
    @ObservationIgnored var nativeFeedsProvider: (() -> [JackFeedEvent])?
    /// Native sleep log for the selected kid (see `JackNativeLogStore`), merged
    /// into Huckleberry's sleeps so the sleep chart and insights see sleeps
    /// logged in BrightDoor alongside any Huckleberry history.
    @ObservationIgnored var nativeSleepsProvider: (() -> [JackSleepEvent])?
    /// Native diaper log for the selected kid (see `JackNativeLogStore`),
    /// merged into Huckleberry's diapers so the diaper chart and insights see
    /// diapers logged in BrightDoor alongside any Huckleberry history.
    @ObservationIgnored var nativeDiapersProvider: (() -> [JackDiaperEvent])?
    /// Settings > Integrations toggle. When `false`, Huckleberry's feeds,
    /// sleeps, and diapers are left out of the merge entirely, so dashboards,
    /// insights, and the next-feed estimate only see what's logged natively.
    /// Missing provider defaults to importing, matching the toggle's own
    /// fallback before `HubSettings` has an opinion.
    @ObservationIgnored var huckleberryImportEnabledProvider: (() -> Bool)?
    /// Called every time `apply()` runs (a Huckleberry refresh, the live
    /// Firebase listener, or just `recomputeFromCache()`) and once more from
    /// `signOut()`, so `JackNativeLogStore` can re-pull this store's merged
    /// `feedEvents`/`diaperEvents` into the Huckleberry kid's widget
    /// snapshot — see `AppGraph`'s wiring of `huckleberryFeedDiaperProvider`.
    @ObservationIgnored var onDataChanged: (() -> Void)?
    private let credentials: HuckleberryCredentialStoring

    var calendar: Calendar
    var clock: () -> Date

    private(set) var accountEmail: String?
    private(set) var isSignedIn = false
    private(set) var isAuthenticating = false
    private(set) var isLoading = false
    private(set) var summary: JackSummary?
    private(set) var dashboard: JackDashboardData?
    private(set) var insights: JackInsightsData?
    private(set) var sleepPattern: JackSleepPatternData?
    private(set) var birthdate: Date?
    private(set) var statusMessage: String?
    private(set) var statusIsError = false
    /// Merged feeds/sleeps/diapers backing `summary` and `dashboard`, kept
    /// around (rather than discarded in `apply`) so `HandoffBuilder` can look
    /// back an arbitrary number of hours instead of just "today".
    private(set) var feedEvents: [JackFeedEvent] = []
    private(set) var sleepEvents: [JackSleepEvent] = []
    private(set) var diaperEvents: [JackDiaperEvent] = []

    private var didAttemptRestore = false
    private var loadGeneration = 0
    private var childID: String?
    private var lastSnapshot: HuckleberryRawSnapshot?
    private var observation: HuckleberryObservation?

    init(
        client: HuckleberryClient,
        credentials: HuckleberryCredentialStoring,
        calendar: Calendar = .current,
        clock: @escaping () -> Date = Date.init
    ) {
        self.client = client
        self.credentials = credentials
        self.calendar = calendar
        self.clock = clock
    }

    func restoreIfNeeded() async {
        guard !didAttemptRestore else { return }
        didAttemptRestore = true
        #if DEBUG
        // `DemoSeedBuilder` never writes a Huckleberry secret, so this
        // keychain read always comes back empty in a demo scenario anyway
        // — but the Codemagic UI-test simulator lacks the Keychain Sharing
        // entitlement a real signed build has, so the read itself throws
        // ("The Keychain couldn't store this Huckleberry sign-in. A
        // required entitlement isn't present.") and that error ends up on
        // screen in `JackView.statusSection`. Demo mode never needs a real
        // Huckleberry session, so skip the keychain entirely rather than
        // let an environment-specific failure leak into a screenshot.
        guard !DemoSeed.isActive else { return }
        #endif
        let secret: HuckleberrySecret?
        do {
            secret = try credentials.load()
        } catch {
            statusMessage = error.localizedDescription
            statusIsError = true
            return
        }
        guard let secret else { return }
        accountEmail = secret.email
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            let session: HuckleberrySession
            if let restored = try await client.restorePersistedUser() {
                session = restored
            } else {
                session = try await client.signIn(email: secret.email, password: secret.password)
            }
            var updated = secret
            updated.userID = session.userID
            if let email = session.email.nilIfBlank {
                updated.email = email
            }
            if let refreshToken = session.refreshToken {
                updated.refreshToken = refreshToken
            }
            if let idToken = session.idToken {
                updated.idToken = idToken
            }
            if let expiration = session.idTokenExpiration {
                updated.idTokenExpiresAt = expiration
            }
            try? credentials.save(updated)
            accountEmail = updated.email
            isSignedIn = true
            await refresh()
        } catch {
            statusMessage = describe(error)
            statusIsError = true
        }
    }

    func signIn(email: String, password: String) async {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            statusMessage = HuckleberryError.invalidLogin.localizedDescription
            statusIsError = true
            return
        }
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            let session = try await client.signIn(email: trimmedEmail, password: password)
            let secret = HuckleberrySecret(
                email: session.email.nilIfBlank ?? trimmedEmail,
                password: password,
                userID: session.userID,
                refreshToken: session.refreshToken,
                idToken: session.idToken,
                idTokenExpiresAt: session.idTokenExpiration
            )
            var saved = true
            var saveMessage: String?
            do {
                try credentials.save(secret)
            } catch {
                saved = false
                saveMessage = error.localizedDescription
            }
            accountEmail = secret.email
            isSignedIn = true
            await refresh()
            if !saved, statusMessage == nil {
                statusMessage = saveMessage
                statusIsError = true
            }
        } catch {
            isSignedIn = client.isSignedIn
            statusMessage = describe(error)
            statusIsError = true
        }
    }

    func signOut() async {
        loadGeneration += 1
        observation?.cancel()
        observation = nil
        await client.signOut()
        do {
            try credentials.clear()
            statusMessage = nil
            statusIsError = false
        } catch {
            statusMessage = error.localizedDescription
            statusIsError = true
        }
        accountEmail = nil
        isSignedIn = false
        summary = nil
        dashboard = nil
        insights = nil
        sleepPattern = nil
        lastSnapshot = nil
        childID = nil
        feedEvents = []
        sleepEvents = []
        diaperEvents = []
        JackLastFeedStore.clear()
        // The Huckleberry kid's widget snapshot can no longer pull merged
        // data from this store — let it fall back to native-only.
        onDataChanged?()
    }

    func refresh() async {
        guard isSignedIn else { return }
        loadGeneration += 1
        let generation = loadGeneration
        if summary == nil {
            isLoading = true
        }
        defer {
            if generation == loadGeneration {
                isLoading = false
            }
        }
        do {
            let now = clock()
            let window = JackCalendar.reportingWindow(containing: now, calendar: calendar)
            applyPreferredChildName()
            let snapshot = try await client.loadSnapshot(window: window, calendar: calendar)
            guard generation == loadGeneration else { return }
            lastSnapshot = snapshot
            apply(snapshot, now: now)
            statusMessage = nil
            statusIsError = false
            restartObservation(for: snapshot, window: window)
        } catch {
            guard generation == loadGeneration else { return }
            statusMessage = describe(error)
            statusIsError = true
        }
    }

    func refreshIfSignedIn() async {
        recomputeFromCache()
        guard isSignedIn else { return }
        await refresh()
    }

    /// Loads a decoded Huckleberry log for an arbitrary window, independent
    /// of the 7-day dashboard window. Used for monthly recap averages,
    /// which need a full month rather than the last week.
    func loadMonthlyLog(window: DateInterval) async throws -> HuckleberryDecodedLog {
        guard isSignedIn else { throw HuckleberryError.notSignedIn }
        applyPreferredChildName()
        let snapshot = try await client.loadSnapshot(window: window, calendar: calendar)
        return HuckleberryDecoder.decode(
            feedDocuments: snapshot.feedDocuments,
            diaperDocuments: snapshot.diaperDocuments,
            pumpDocuments: snapshot.pumpDocuments,
            sleepDocuments: snapshot.sleepDocuments,
            window: window
        )
    }

    /// Rebuilds "today" and the time-since labels from the last read, without
    /// talking to Huckleberry. Used once a minute and when the app wakes.
    func recomputeFromCache() {
        guard isSignedIn, let lastSnapshot else { return }
        apply(lastSnapshot, now: clock())
    }

    private func restartObservation(for snapshot: HuckleberryRawSnapshot, window: DateInterval) {
        observation?.cancel()
        let context = HuckleberryChildContext(
            id: snapshot.childID,
            name: snapshot.childName,
            birthdate: snapshot.birthdate,
            preferredUnits: snapshot.preferredUnits
        )
        observation = client.observeSnapshots(context: context, window: window) { [weak self] result in
            Task { @MainActor in
                self?.applyListener(result)
            }
        }
    }

    private func applyListener(_ result: Result<HuckleberryRawSnapshot, Error>) {
        guard isSignedIn else { return }
        switch result {
        case let .success(snapshot):
            guard snapshot.childID == childID else { return }
            lastSnapshot = snapshot
            apply(snapshot, now: clock())
            statusMessage = nil
            statusIsError = false
        case let .failure(error):
            statusMessage = describe(error)
            statusIsError = true
        }
    }

    private func profileChildName() -> String? {
        guard let name = childNameProvider?() else { return nil }
        return name.nilIfBlank
    }

    private func applyPreferredChildName() {
        client.preferredChildName = profileChildName()
    }

    private func apply(_ snapshot: HuckleberryRawSnapshot, now: Date) {
        let profileName = profileChildName()
        let name = profileName ?? snapshot.childName.nilIfBlank ?? "Child"
        let birthday = childBirthdayProvider?() ?? snapshot.birthdate
        let window = JackCalendar.reportingWindow(containing: now, calendar: calendar)
        let decoded = HuckleberryDecoder.decode(
            feedDocuments: snapshot.feedDocuments,
            diaperDocuments: snapshot.diaperDocuments,
            pumpDocuments: snapshot.pumpDocuments,
            sleepDocuments: snapshot.sleepDocuments,
            window: window
        )
        childID = snapshot.childID
        birthdate = birthday
        let importEnabled = huckleberryImportEnabledProvider?() ?? true
        let nativeFeeds = nativeFeedsProvider?() ?? []
        let nativeSleeps = nativeSleepsProvider?() ?? []
        let nativeDiapers = nativeDiapersProvider?() ?? []
        let feeds = importEnabled
            ? JackEventMerge.merge(huckleberry: decoded.feeds, native: nativeFeeds, start: \.start, sameKind: { $0.kind == $1.kind })
            : nativeFeeds
        let sleeps = importEnabled
            ? JackEventMerge.merge(huckleberry: decoded.sleeps, native: nativeSleeps, start: \.start, sameKind: { _, _ in true })
            : nativeSleeps
        let diapers = importEnabled
            ? JackEventMerge.merge(huckleberry: decoded.diapers, native: nativeDiapers, start: \.start, sameKind: { $0.kind == $1.kind })
            : nativeDiapers
        feedEvents = feeds
        sleepEvents = sleeps
        diaperEvents = diapers
        dashboard = JackDashboardData.make(
            feeds: feeds,
            diapers: diapers,
            sleeps: sleeps,
            preferredUnits: snapshot.preferredUnits,
            now: now,
            calendar: calendar,
            locale: calendar.locale ?? .current
        )
        insights = dashboard.map {
            JackInsightsData.make(birthdate: birthday, dashboard: $0, now: now, calendar: calendar)
        }
        sleepPattern = JackSleepPatternData.make(sleeps: sleeps, now: now, calendar: calendar)
        summary = JackSummary.make(
            childName: name,
            birthdate: birthday,
            preferredUnits: snapshot.preferredUnits,
            feeds: feeds,
            diapers: diapers,
            pumps: decoded.pumps,
            sleeps: sleeps,
            skippedRecords: decoded.skippedRecords,
            now: now,
            calendar: calendar,
            locale: calendar.locale ?? .current
        )
        if let last = feeds.max(by: { $0.start < $1.start }) {
            JackLastFeedStore.save(
                JackLastFeedRecord(
                    childName: name,
                    kind: JackSummary.feedTitle(last),
                    at: last.start
                )
            )
        } else {
            JackLastFeedStore.save(
                JackLastFeedRecord(childName: name, kind: nil, at: nil)
            )
        }
        onDataChanged?()
    }

    private func describe(_ error: Error) -> String {
        if let error = error as? HuckleberryError {
            return error.localizedDescription
        }
        return HuckleberryError.unreadable.localizedDescription
    }
}
