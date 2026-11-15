import Foundation

/// One "last X" fact in a handoff card: what happened and how long ago.
struct HandoffEvent: Equatable, Sendable {
    var title: String
    var time: Date
    var timeLabel: String
    var ago: String
}

/// One dose given inside the handoff window.
struct HandoffDose: Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var amount: String
    var time: Date
    var timeLabel: String
}

/// The next-dose-OK time for a medicine given inside the handoff window.
struct HandoffNextDose: Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var time: Date
    var timeLabel: String
    var isReady: Bool
}

/// Everything a parent needs to take over care, covering the last
/// `windowHours` hours. Built by `HandoffBuilder`, rendered as text by
/// `HandoffSummaryText`, and shown by `HandoffView`.
struct HandoffSnapshot: Equatable, Sendable {
    var childName: String
    var windowHours: Double
    var generatedAt: Date

    var lastFeed: HandoffEvent?
    var lastSleep: HandoffEvent?
    var lastDiaper: HandoffEvent?
    var nextFeed: JackNextFeedEstimate?
    var nextNap: JackNextNapEstimate?

    var dosesGiven: [HandoffDose]
    var nextDoses: [HandoffNextDose]

    var todosDueToday: [ReminderItem]
}
