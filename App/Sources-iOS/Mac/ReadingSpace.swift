#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The sizes a reading window comes in (docs/MAC.md, "Reading spaces"). Each
/// is where a window starts: it can be dragged to any size from there, and
/// full screen is a state of any of them.
enum ReadingSpace: String, CaseIterable, Identifiable {
    case oneWord, oneSentence, mini, tall, onePage, twoPages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneWord: "One Word"
        case .oneSentence: "One Sentence"
        case .mini: "Mini"
        case .tall: "Tall"
        case .onePage: "One Page"
        case .twoPages: "Two Pages"
        }
    }

    var symbolName: String {
        switch self {
        case .oneWord: "text.word.spacing"
        case .oneSentence: "text.alignleft"
        case .mini: "rectangle.inset.bottomright.filled"
        case .tall: "rectangle.righthalf.inset.filled"
        case .onePage: "rectangle.portrait"
        case .twoPages: "rectangle.split.2x1"
        }
    }

    var key: MacKey {
        switch self {
        case .oneWord: .oneWord
        case .oneSentence: .oneSentence
        case .mini: .mini
        case .tall: .tall
        case .onePage: .onePage
        case .twoPages: .twoPages
        }
    }

    /// A height of 0 is the screen's. The bars' rows are part of it.
    var size: CGSize {
        switch self {
        case .oneWord: CGSize(width: 380, height: 116)
        case .oneSentence: CGSize(width: 540, height: 164)
        case .mini: CGSize(width: 300, height: 427 + ReaderBarMetrics.dockedHeight)
        case .tall: CGSize(width: 380, height: 0)
        case .onePage: CGSize(width: 596, height: 848 + 2 * ReaderBarMetrics.dockedHeight)
        case .twoPages: CGSize(width: 1192, height: 848 + 2 * ReaderBarMetrics.dockedHeight)
        }
    }

    /// One Page without the bars' rows.
    static let onePagePage = CGSize(width: 596, height: 848)

    var minimum: CGSize {
        switch self {
        case .oneWord: CGSize(width: 220, height: 84)
        case .oneSentence: CGSize(width: 300, height: 120)
        case .mini: CGSize(width: 220, height: 300)
        case .tall, .onePage, .twoPages: CGSize(width: 280, height: 300)
        }
    }

    /// Where it first opens: 0 the middle, 1 top right, 2 bottom right.
    var corner: Int {
        switch self {
        case .mini: 2
        case .oneWord, .oneSentence, .tall: 1
        case .onePage, .twoPages: 0
        }
    }

    /// Small enough to read beside other work, so it starts above other
    /// apps' windows.
    var staysOnTop: Bool { isWords || self == .mini }

    /// Books only: the text without its pages (`MacWordView`).
    var isWords: Bool { self == .oneWord || self == .oneSentence }
}
#endif
