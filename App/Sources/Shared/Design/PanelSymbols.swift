import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The app's own icon set, "Panel" (docs/DESIGN_GUIDE.md §9): square-ended
/// 1.75 pt strokes on a 24 grid, drawn for this app. Each glyph is an SF
/// Symbols custom-symbol template in `App/Resources/PanelIcons.xcassets`, so it
/// scales with Dynamic Type, follows `.font`, `.fontWeight` and `.imageScale`,
/// and takes the tint like one of Apple's symbols.
///
/// Code keeps naming icons by their SF Symbol name and draws them through
/// `Image(panelName:)` / `Label(_, panelImage:)`. A name in `map` draws its
/// Panel glyph; any other name (checkmarks, chevrons, the warning triangle,
/// profile avatars, `person.*`) still draws Apple's symbol. One meaning, one
/// glyph: several SF names can share a glyph.
///
/// `tools/check_panel_icons.py` fails CI when code draws an SF Symbol
/// directly, and when the map names a glyph the catalogue lacks.
/// Source of the map: Panel icons v2.1 `sf_to_panel.json` (2026-12-06 size fix, 97 glyphs) (project files
/// design/icons/panel-v2.1/).
enum PanelSymbol {
    /// SF Symbol name → Panel glyph asset name. Hardware pictures (the Apple
    /// TV remote, Apple Pencil, game controllers, devices) are never mapped:
    /// they keep Apple's own symbols (John, 2026-12-06), and
    /// tools/check_panel_icons.py fails if one is added here.
    static let map: [String: String] = [
        "antenna.radiowaves.left.and.right": "panel.globe",
        "apple.intelligence": "panel.wand",
        "aqi.medium": "panel.noise",
        "arrow.clockwise": "panel.refresh",
        "arrow.counterclockwise": "panel.reset",
        "arrow.counterclockwise.icloud": "panel.sync",
        "arrow.down.circle": "panel.download",
        "arrow.down.to.line": "panel.download",
        "arrow.down.to.line.circle": "panel.download",
        "arrow.left.and.right": "panel.swap",
        "arrow.left.arrow.right": "panel.swap",
        "arrow.triangle.2.circlepath": "panel.refresh",
        "arrow.up.arrow.down": "panel.sort",
        "arrow.up.arrow.down.circle": "panel.sort",
        "arrow.up.left.and.arrow.down.right": "panel.fit",
        "arrow.up.left.and.arrow.down.right.magnifyingglass": "panel.zoom",
        "arrow.up.right.square": "panel.open-external",
        "arrow.uturn.backward": "panel.undo",
        "arrow.uturn.forward": "panel.redo",
        "backward.end.fill": "panel.previous",
        "backward.fill": "panel.rewind",
        "book": "panel.reader",
        "book.closed": "panel.reader",
        "book.pages": "panel.reader",
        "bookmark": "panel.bookmark",
        "bookmark.fill": "panel.bookmark-fill",
        "bookmark.slash": "panel.bookmark-slash",
        "books.vertical": "panel.library",
        "books.vertical.circle.fill": "panel.library",
        "books.vertical.fill": "panel.library",
        "building.columns": "panel.free-library",
        "building.columns.fill": "panel.free-library",
        "camera": "panel.camera",
        "character.book.closed": "panel.dictionary",
        "chart.line.uptrend.xyaxis": "panel.stats",
        "checklist": "panel.checklist",
        "circle.lefthalf.filled": "panel.contrast",
        "circle.righthalf.filled": "panel.contrast",
        "clock": "panel.history",
        "clock.arrow.circlepath": "panel.history",
        "delete.left": "panel.backspace",
        "doc": "panel.doc",
        "doc.on.doc": "panel.copy",
        "doc.plaintext": "panel.note-text",
        "doc.richtext": "panel.note-text",
        "dock.rectangle": "panel.rows",
        "drop.halffull": "panel.contrast",
        "ellipsis": "panel.more",
        "ellipsis.rectangle": "panel.more",
        "eraser": "panel.eraser",
        "eye": "panel.eye",
        "eye.slash": "panel.hidden",
        "folder": "panel.folder",
        "folder.fill": "panel.folder",
        "forward.end.fill": "panel.next",
        "forward.fill": "panel.fast-forward",
        "gauge.with.dots.needle.50percent": "panel.gauge",
        "gear": "panel.settings",
        "gearshape": "panel.settings",
        "gearshape.fill": "panel.settings",
        "globe": "panel.globe",
        "gobackward": "panel.skip-back",
        "goforward": "panel.skip-forward",
        "hand.draw": "panel.pencil",
        "hand.point.up.left": "panel.tap",
        "hand.tap": "panel.tap",
        "hare": "panel.gauge-fast",
        "heart": "panel.heart",
        "heart.fill": "panel.heart-fill",
        "heart.text.square": "panel.collection",
        "house": "panel.home",
        "icloud": "panel.sync",
        "info.circle": "panel.info",
        "internaldrive": "panel.drive",
        "lasso": "panel.lasso",
        "line.3.horizontal.decrease": "panel.filter",
        "line.3.horizontal.decrease.circle": "panel.smart-filter",
        "line.3.horizontal.decrease.circle.fill": "panel.filter-fill",
        "list.bullet": "panel.list",
        "list.bullet.rectangle": "panel.list",
        "list.number": "panel.list",
        "lock": "panel.lock",
        "lock.fill": "panel.lock-fill",
        "lock.open": "panel.lock-open",
        "lock.rotation": "panel.key",
        "lock.shield": "panel.lock",
        "lock.trianglebadge.exclamationmark": "panel.help",
        "magnifyingglass": "panel.search",
        "magnifyingglass.circle": "panel.search",
        "mic": "panel.mic",
        "note.text": "panel.note-text",
        "paintpalette": "panel.palette",
        "pause": "panel.pause",
        "pause.fill": "panel.pause",
        "pencil": "panel.pencil",
        "pencil.tip.crop.circle": "panel.pencil-circle",
        "person.2": "panel.profiles",
        "person.badge.key": "panel.key",
        "photo.on.rectangle": "panel.image",
        "play.circle": "panel.play",
        "play.fill": "panel.play",
        "playpause.fill": "panel.playpause",
        "plus": "panel.plus",
        "plus.magnifyingglass": "panel.zoom",
        "qrcode": "panel.qrcode",
        "questionmark.circle": "panel.help",
        "rectangle.grid.1x2": "panel.rows",
        "rectangle.portrait.rotate": "panel.rotate",
        "server.rack": "panel.server",
        "shuffle": "panel.shuffle",
        "slider.horizontal.3": "panel.sliders",
        "sparkles": "panel.wand",
        "speaker.wave.2": "panel.speaker",
        "speaker.wave.2.fill": "panel.speaker-fill",
        "square.3.layers.3d": "panel.stack",
        "square.and.pencil": "panel.edit",
        "square.grid.2x2": "panel.pages",
        "square.grid.3x1.below.line.grid.1x2": "panel.rows",
        "square.grid.3x2": "panel.grid",
        "square.grid.3x3": "panel.grid",
        "square.stack": "panel.folder",
        "square.stack.3d.up.fill": "panel.stack",
        "stop.fill": "panel.stop",
        "sun.max": "panel.brightness",
        "sun.max.fill": "panel.brightness",
        "sun.min": "panel.brightness-low",
        "tag": "panel.server",
        "text.badge.checkmark": "panel.checklist",
        "textformat.size.larger": "panel.text-larger",
        "textformat.size.smaller": "panel.text-smaller",
        "tortoise": "panel.gauge-slow",
        "translate": "panel.translate",
        "trash": "panel.trash",
        "tray": "panel.tray",
        "wand.and.stars": "panel.wand",
        "wifi.exclamationmark": "panel.offline",
        "wifi.slash": "panel.offline",
        "xmark": "panel.close",
        "xmark.circle": "panel.close",
    ]

    /// The Panel glyph that replaces this SF Symbol, or nil when it stays Apple's.
    /// A Panel name itself ("panel.dictionary") passes straight through, for
    /// glyphs that replace no SF Symbol.
    static func glyph(for systemName: String) -> String? {
        guard isEnabled else { return nil }
        // Panel has no tag: "tag" draws its server, which stands beside real
        // servers on the Mac.
        if Platform.isMac, systemName == "tag" { return nil }
        return systemName.hasPrefix("panel.") ? systemName : map[systemName]
    }

    /// Icon trial (John, 2026-12-06: "we will try both and do design
    /// critique"): launch with `-panelIcons NO` (an Xcode scheme argument or
    /// `simctl launch … -panelIcons NO`) and every icon draws Apple's symbol
    /// again, so the same build shows both looks. On by default.
    /// (`bool(forKey:)` reads the launch argument's "NO"/"0"/"false" string.)
    static let isEnabled: Bool = UserDefaults.standard.object(forKey: "panelIcons") == nil
        || UserDefaults.standard.bool(forKey: "panelIcons")

    /// Apple's symbol for a name the code gives as a Panel glyph
    /// ("panel.dictionary"), used when the trial turns Panel off.
    static func systemFallback(for name: String) -> String {
        guard name.hasPrefix("panel.") else { return name }
        if let custom = glyphOnlyFallbacks[name] { return custom }
        return map.filter { $0.value == name }.keys.sorted().first ?? "questionmark"
    }

    /// Glyphs that replace no SF Symbol, and what draws while Panel is off.
    private static let glyphOnlyFallbacks = [
        "panel.dictionary": "books.vertical",
        "panel.save-word": "text.badge.plus",
        "panel.save-word-fill": "text.badge.checkmark",
    ]

    /// What VoiceOver says for a Panel glyph drawn without a text label:
    /// "panel.bookmark-fill" reads "Bookmark", as Apple's symbol did.
    static func spokenName(_ glyph: String) -> String {
        var name = glyph.hasPrefix("panel.") ? String(glyph.dropFirst(6)) : glyph
        if name.hasSuffix("-fill") { name = String(name.dropLast(5)) }
        return name.replacingOccurrences(of: "-", with: " ").capitalized
    }
}

extension Image {
    /// Draws the Panel glyph for an SF Symbol name, or Apple's symbol when the
    /// name isn't replaced. Use instead of `Image(systemName:)`.
    init(panelName systemName: String) {
        if let glyph = PanelSymbol.glyph(for: systemName) {
            self.init(glyph, label: Text(PanelSymbol.spokenName(glyph)))
        } else {
            self.init(systemName: PanelSymbol.systemFallback(for: systemName)) // system-symbol: not replaced by Panel
        }
    }
}

extension Label where Title == Text, Icon == Image {
    /// `Label(_, systemImage:)` with the Panel glyph for that name.
    init(_ titleKey: LocalizedStringKey, panelImage systemName: String) {
        self.init { Text(titleKey) } icon: { Image(panelName: systemName) }
    }

    /// `Label(_, systemImage:)` with the Panel glyph for that name.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, panelImage systemName: String) {
        self.init { Text(title) } icon: { Image(panelName: systemName) }
    }
}

#if canImport(UIKit)
extension UIImage {
    /// The Panel glyph for an SF Symbol name, or Apple's symbol when the name
    /// isn't replaced. Use instead of `UIImage(systemName:)`.
    convenience init?(panelName systemName: String) {
        if let glyph = PanelSymbol.glyph(for: systemName) {
            self.init(named: glyph)
        } else {
            self.init(systemName: PanelSymbol.systemFallback(for: systemName)) // system-symbol: not replaced by Panel
        }
    }
}
#endif
