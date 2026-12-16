import SwiftUI
import MangaCore

extension ServerIssue {
    /// Orange for something to fix; a filter hiding a server on purpose
    /// isn't an error, so it stays secondary.
    var tint: Color { kind == .hiddenByFilters ? .secondary : AppColor.errorText } // red: John 2026-12-06
}

/// The short note on a server's row in Library and Settings:
/// "⚠︎ Can't connect", "Sign-in needed", "Hidden by Content Filters".
/// Plain text, not a button: the row itself opens the server.
struct ServerIssueLabel: View {
    let issue: ServerIssue
    /// `TextStyle.value` where it sits on a row's trailing line (Settings).
    var font: Font = TextStyle.detail

    var body: some View {
        Label(issue.title, panelImage: issue.systemImage)
            .font(font)
            .foregroundStyle(issue.tint)
            .labelStyle(.titleAndIcon)
    }
}

/// At the top of a server's Library page: what's wrong, what to do, and
/// Try Again when trying again can help.
struct ServerIssueNotice: View {
    let issue: ServerIssue
    let retry: () async -> Void
    /// While Try Again runs: the button turns into a spinner, so a press
    /// visibly does something.
    @State private var retrying = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: platformValue(tv: 24, touch: Space.m)) {
            Image(panelName: issue.systemImage)
                .foregroundStyle(issue.tint)
                .frame(width: platformValue(tv: 50, touch: Size.icon))
            VStack(alignment: .leading, spacing: platformValue(tv: 8, touch: Space.xs)) {
                Text(issue.title)
                    .font(AppFont.ui(.body, weight: .bold))
                Text(issue.message)
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if issue.canRetry {
                    Button {
                        guard !retrying else { return }
                        retrying = true
                        Task {
                            await retry()
                            retrying = false
                        }
                    } label: {
                        if retrying {
                            HStack(spacing: platformValue(tv: 12, touch: Space.xs)) {
                                ProgressView()
                                Text("Trying Again…")
                            }
                        } else {
                            Text("Try Again")
                        }
                    }
                    .disabled(retrying)
                    .accessibilityIdentifier("server.issue.retry")
                    .padding(.top, platformValue(tv: 8, touch: Space.xs))
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("server.issue")
    }
}
