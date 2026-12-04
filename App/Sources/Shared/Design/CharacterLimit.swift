import SwiftUI
import MangaCore

extension View {
    /// Caps a text field at `limit` (`TextLimit`, John 2026-11-29). Names
    /// show a quiet "24/32" counter beside the field near the limit.
    ///
    /// Typing or pasting past the limit is cut back to it; nothing shorter
    /// is ever touched (so no per-keystroke rewrites, see ServerDraft), and
    /// a longer value saved before limits existed can still be shortened.
    /// `identifier` names the counter for UI tests: "<identifier>.count".
    @ViewBuilder
    func characterLimit(_ limit: TextLimit, text: Binding<String>, identifier: String? = nil) -> some View {
        let capped = onChange(of: text.wrappedValue) { old, new in
            if let fixed = limit.clamped(old: old, new: new) { text.wrappedValue = fixed }
        }
        if limit.showsCounter {
            HStack(spacing: platformValue(tv: 20, touch: Space.s)) {
                capped
                if let counter = limit.counter(for: text.wrappedValue) {
                    Text(counter)
                        .font(TextStyle.detail.monospacedDigit())
                        .foregroundStyle(text.wrappedValue.count >= limit.max ? StatusColor.warning : Color.secondary)
                        .accessibilityLabel("\(text.wrappedValue.count) of \(limit.max) characters")
                        .accessibilityIdentifier("\(identifier ?? "field").count")
                }
            }
        } else {
            capped
        }
    }
}
