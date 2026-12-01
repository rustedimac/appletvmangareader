import SwiftUI
import MangaCore

extension ServerIssue {
    /// Orange for something to fix; a filter hiding a server on purpose
    /// isn't an error, so it stays secondary.
    var tint: Color { kind == .hiddenByFilters ? .secondary : .orange }
}

/// The short note on a server's row in Library and Settings:
/// "⚠︎ Can't connect", "Sign-in needed", "Hidden by Content Filters".
/// Plain text, not a button: the row itself opens the server.
struct ServerIssueLabel: View {
    let issue: ServerIssue
    /// `TextStyle.value` where it sits on a row's trailing line (Settings).
    var font: Font = TextStyle.detail

    var body: some View {
        Label(issue.title, systemImage: issue.systemImage)
            .font(font)
            .foregroundStyle(issue.tint)
            .labelStyle(.titleAndIcon)
    }
}

/// At the top of a server's Library page: what's wrong, what to do, and
/// Try Again when trying again can help.
struct ServerIssueNotice: View {
    let issue: ServerIssue
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: platformValue(tv: 24, touch: Space.m)) {
            Image(systemName: issue.systemImage)
                .foregroundStyle(issue.tint)
                .frame(width: platformValue(tv: 50, touch: Size.icon))
            VStack(alignment: .leading, spacing: platformValue(tv: 8, touch: Space.xs)) {
                Text(issue.title)
                    .font(.body.bold())
                Text(issue.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if issue.canRetry {
                    Button("Try Again", action: retry)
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
