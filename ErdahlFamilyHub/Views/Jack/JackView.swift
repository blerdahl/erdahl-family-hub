import SwiftUI

struct JackView: View {
    @Environment(JackStore.self) private var jack

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Jack")
                .navigationBarTitleDisplayMode(.large)
                .hubSettings()
        }
        .task {
            await jack.restoreIfNeeded()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                jack.recomputeFromCache()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if jack.isSignedIn {
            signedIn
        } else {
            signedOut
        }
    }

    private var signedOut: some View {
        Form {
            HuckleberryAccountSection()
        }
    }

    @ViewBuilder
    private var signedIn: some View {
        if let summary = jack.summary {
            summaryList(summary)
        } else if jack.isLoading || jack.isAuthenticating {
            LoadingState(title: "Loading Jack’s day")
        } else {
            ContentUnavailableView {
                Label("Couldn’t Load Huckleberry", systemImage: "figure.and.child.holdinghands")
            } description: {
                Text(jack.statusMessage ?? HuckleberryError.network.localizedDescription)
            } actions: {
                Button("Try Again") {
                    Task { await jack.refresh() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func summaryList(_ summary: JackSummary) -> some View {
        List {
            if let message = jack.statusMessage, jack.statusIsError {
                Section {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Showing the last update.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                summaryBlock(
                    eyebrow: "Last diaper",
                    title: diaperTitle(summary),
                    detail: countLine(summary.diaperCountToday, noun: "diaper", extra: nil)
                )
            } header: {
                if let age = summary.ageText {
                    Text("\(summary.childName) · \(age)")
                } else {
                    Text(summary.childName)
                }
            }

            Section {
                summaryBlock(
                    eyebrow: "Last feed",
                    title: feedTitle(summary),
                    detail: countLine(summary.feedCountToday, noun: "feed", extra: summary.bottleTotalText.map { "\($0) by bottle" })
                )
            }

            if !summary.recent.isEmpty {
                Section("Today") {
                    ForEach(summary.recent) { entry in
                        HStack(spacing: 12) {
                            Image(systemName: entry.symbolName)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                Text(entry.timeLabel)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section {
                Text("Read-only from Huckleberry. Log the next change in the Huckleberry app.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if summary.skippedRecords > 0 {
                    Text("Some entries were skipped because they didn’t match the expected Huckleberry format.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .refreshable {
            await jack.refresh()
        }
    }

    private func summaryBlock(eyebrow: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func diaperTitle(_ summary: JackSummary) -> String {
        guard let kind = summary.lastDiaperText, let ago = summary.lastDiaperAgo else {
            return "Nothing in the last week"
        }
        return "\(kind) · \(ago)"
    }

    private func feedTitle(_ summary: JackSummary) -> String {
        guard let kind = summary.lastFeedText, let ago = summary.lastFeedAgo else {
            return "Nothing in the last week"
        }
        return "\(kind) · \(ago)"
    }

    private func countLine(_ count: Int, noun: String, extra: String?) -> String {
        let word = count == 1 ? noun : "\(noun)s"
        var line = "\(count) \(word) today"
        if let extra {
            line += " · \(extra)"
        }
        return line
    }
}
