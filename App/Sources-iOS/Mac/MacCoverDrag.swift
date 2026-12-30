#if targetEnvironment(macCatalyst)
import SwiftUI
import UniformTypeIdentifiers
import MangaCore

/// Covers dragged onto the sidebar (docs/MAC.md, "Sidebar"). They stay in the
/// app: the drag carries no more than its type.
@MainActor
enum MacCoverDrag {
    static let type = UTType(exportedAs: "com.rustedimac.ato.covers")
    /// What's being dragged.
    private(set) static var series: [SeriesSummary] = []

    static func begin(_ series: [SeriesSummary]) -> NSItemProvider {
        self.series = series
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { done in
            done(Data(), nil)
            return nil
        }
        return provider
    }
}

/// A cover of those dragged, and how many they are.
struct MacDragPicture: View {
    let series: [SeriesSummary]
    let model: AppModel

    var body: some View {
        if let first = series.first {
            PosterImage(url: first.coverURL, server: model.client(for: first.ref), title: first.title,
                        blurred: model.isBlurred(first))
                .coverSize(64)
                .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                .overlay(alignment: .topTrailing) {
                    if series.count > 1 {
                        Text(series.count, format: .number)
                            .font(TextStyle.badge)
                            .foregroundStyle(AppColor.onTintFill)
                            .padding(.horizontal, Space.s)
                            .frame(minHeight: 20)
                            .background(AppColor.tintFill, in: Capsule())
                            .offset(x: Space.s, y: -Space.s)
                    }
                }
                .padding(Space.s)
        }
    }
}

extension View {
    /// A sidebar row covers can be dropped on. `lit`: they're over it.
    @ViewBuilder
    func takesCovers(_ target: CoverDrop, lit: Binding<Bool>, drop: @escaping ([SeriesSummary]) -> Void) -> some View {
        if target.takesCovers {
            onDrop(of: [MacCoverDrag.type], delegate: MacCoverDrop(lit: lit, drop: drop))
        } else {
            self
        }
    }
}

private struct MacCoverDrop: DropDelegate {
    @Binding var lit: Bool
    let drop: ([SeriesSummary]) -> Void

    func dropEntered(info: DropInfo) { lit = true }
    func dropExited(info: DropInfo) { lit = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        lit = false
        drop(MacCoverDrag.series)
        return true
    }
}

extension AppModel {
    /// Covers dropped on Favorites or on a list, with one Undo for all.
    func dropCovers(_ series: [SeriesSummary], on target: MacPlace) {
        let profile = activeProfile.id
        switch target {
        case .collection(.favorites):
            // All of them, also those this profile isn't shown right now: Undo must leave them.
            let new = picked(series, notIn: Set(state.favorites(profile: profile).map(\.series.ref)))
            guard !new.isEmpty else { return }
            setFavorites(new, true)
            offerUndo("Added \(new.count == 1 ? "" : "\(new.count) ")to Favorites", as: "Add to Favorites",
                      while: { [weak self] in new.map { self?.state.isFavorite($0.ref, profile: profile) } },
                      redo: { [weak self] _ in self?.dropCovers(new, on: target) }) { [weak self] in
                self?.update { state in for item in new { state.setFavorite(item, false, profile: profile) } }
                for item in new { self?.forgetAutoDownload(item.ref) }
            }
        case .list(let id):
            guard let list = readingList(id), !list.isSmart else { return }
            let new = picked(series, notIn: Set(list.items.map(\.ref)))
            guard !new.isEmpty else { return }
            addSeries(new, toList: id)
            offerUndo("Added \(new.count == 1 ? "" : "\(new.count) ")to \u{201C}\(list.name)\u{201D}", as: "Add to \u{201C}\(list.name)\u{201D}",
                      while: { [weak self] in self?.listed(new, in: id, profile: profile) },
                      redo: { [weak self] _ in self?.dropCovers(new, on: target) }) { [weak self] in
                self?.update { state in for item in new { state.setSeries(item, inReadingList: id, false, profile: profile) } }
            }
        default: break
        }
    }

    private func picked(_ series: [SeriesSummary], notIn held: Set<SeriesRef>) -> [SeriesSummary] {
        CoverDrop.added(series.map(\.ref), to: held).compactMap { ref in series.first { $0.ref == ref } }
    }
}
#endif
