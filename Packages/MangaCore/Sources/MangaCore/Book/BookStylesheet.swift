import Foundation

/// A small CSS reader for the parts of a book's stylesheets that matter to
/// reading: bold, italic, small caps, underline, alignment, indents,
/// margins, sizes, colour, hidden parts, page breaks, list markers and the
/// writing direction. Apple TV has no browser engine, so this covers what
/// publishers actually use for prose, not layout CSS (floats, grids,
/// positioning), which is ignored.
///
/// Supported selectors: element, `.class`, `#id`, compounds of those
/// (`p.note`), descendants (`a b`), children (`a > b`), lists (`a, b`),
/// `*`, and `:root`. Rules with other pseudo-classes, pseudo-elements,
/// attribute selectors or sibling combinators are skipped. `@font-face` is
/// kept; `@media` blocks are read unless they are for print or a dark
/// scheme; other at-rules are skipped.
public struct BookStylesheet: Sendable {
    /// One element on the way from the root to the element being styled.
    public struct Element: Hashable, Sendable {
        public var name: String
        public var id: String?
        public var classes: [String]

        public init(name: String, id: String? = nil, classes: [String] = []) {
            self.name = name
            self.id = id
            self.classes = classes
        }

        public init(name: String, attributes: [String: String]) {
            self.name = name
            id = attributes["id"].flatMap { $0.isEmpty ? nil : $0 }
            classes = (attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        }
    }

    /// A font the book ships (`@font-face`).
    public struct FontFace: Hashable, Sendable {
        public var family: String
        /// The `url(…)` values of `src`, as written (relative to the
        /// stylesheet).
        public var sources: [String]
        public var isBold: Bool
        public var isItalic: Bool
    }

    struct Compound: Sendable {
        var name: String?
        var id: String?
        var classes: [String] = []
        /// `:root`.
        var isRoot = false

        func matches(_ element: Element, isRoot root: Bool) -> Bool {
            if let name, name != element.name { return false }
            if let id, id != element.id { return false }
            if isRoot, !root { return false }
            for c in classes where !element.classes.contains(c) { return false }
            return true
        }
    }

    struct Selector: Sendable {
        /// Compounds left to right; `child[i]` says compound `i` must be
        /// the direct child of compound `i - 1`.
        var compounds: [Compound]
        var child: [Bool]
        var specificity: Int
    }

    struct Rule: Sendable {
        var selector: Selector
        var declarations: [(name: String, value: String, important: Bool)]
        var order: Int
    }

    private(set) var rules: [Rule] = []
    public private(set) var fontFaces: [FontFace] = []
    /// `@import` targets, as written.
    public private(set) var imports: [String] = []

    public init() {}

    public init(_ css: String) {
        add(css)
    }

    public var isEmpty: Bool { rules.isEmpty && fontFaces.isEmpty }

    /// Adds a stylesheet's rules after the ones already read.
    public mutating func add(_ css: String) {
        var scanner = CSSScanner(Self.withoutComments(css))
        read(&scanner, nested: false)
    }

    /// The declarations that apply to the last element of `path` (root
    /// first), later and more specific rules winning.
    public func declarations(for path: [Element]) -> [String: String] {
        guard let element = path.last, !rules.isEmpty else { return [:] }
        var matched: [(rule: Rule, key: Int)] = []
        for rule in rules where Self.matches(rule.selector, path: path, element: element) {
            matched.append((rule, rule.selector.specificity))
        }
        guard !matched.isEmpty else { return [:] }
        matched.sort { ($0.key, $0.rule.order) < ($1.key, $1.rule.order) }
        var out: [String: String] = [:]
        var important = Set<String>()
        for (rule, _) in matched {
            for d in rule.declarations {
                if important.contains(d.name), !d.important { continue }
                // A later shorthand resets the longhands set before it.
                for longhand in Self.longhands[d.name] ?? [] where !important.contains(longhand) {
                    out[longhand] = nil
                }
                out[d.name] = d.value
                if d.important { important.insert(d.name) }
            }
        }
        return out
    }

    /// Shorthand properties and the longhands they set.
    static let longhands: [String: [String]] = [
        "margin": ["margin-top", "margin-bottom", "margin-left", "margin-right", "margin-block-start",
                   "margin-block-end", "margin-inline-start", "margin-inline-end"],
        "font": ["font-weight", "font-style", "font-variant", "font-size", "font-family", "line-height"],
        "text-decoration": ["text-decoration-line"],
        "list-style": ["list-style-type"],
        "text-emphasis": ["text-emphasis-style"],
    ]

    // MARK: Reading

    static func withoutComments(_ css: String) -> String {
        guard css.contains("/*") else { return css }
        var out = ""
        var rest = css[...]
        while let start = rest.range(of: "/*") {
            out += rest[..<start.lowerBound]
            guard let end = rest[start.upperBound...].range(of: "*/") else { return out }
            out += " "
            rest = rest[end.upperBound...]
        }
        out += rest
        return out
    }

    private mutating func read(_ scanner: inout CSSScanner, nested: Bool) {
        while !scanner.isAtEnd {
            scanner.skipWhitespace()
            if scanner.isAtEnd { return }
            if nested, scanner.peek == "}" { scanner.advance(); return }
            let prelude = scanner.readPrelude()
            guard let terminator = scanner.peek else { return }
            if terminator == ";" {
                scanner.advance()
                let lower = prelude.lowercased()
                if lower.hasPrefix("@import") {
                    if let target = Self.urls(in: prelude).first ?? Self.quoted(in: prelude) { imports.append(target) }
                }
                continue
            }
            if terminator == "}" {
                // A stray brace.
                scanner.advance()
                if nested { return }
                continue
            }
            scanner.advance() // "{"
            let lower = prelude.lowercased()
            if lower.hasPrefix("@font-face") {
                addFontFace(Self.declarations(scanner.readBlock()))
            } else if lower.hasPrefix("@media") || lower.hasPrefix("@supports") {
                if lower.hasPrefix("@media"), lower.contains("print") || lower.contains("prefers-color-scheme") || lower.contains("amzn-kf8") && lower.contains("not") {
                    _ = scanner.readBlock()
                } else {
                    read(&scanner, nested: true)
                }
            } else if lower.hasPrefix("@") {
                _ = scanner.readBlock()
            } else {
                let declarations = Self.declarations(scanner.readBlock())
                guard !declarations.isEmpty else { continue }
                for part in prelude.split(separator: ",") {
                    guard let selector = Self.selector(String(part)) else { continue }
                    rules.append(Rule(selector: selector, declarations: declarations, order: rules.count))
                }
            }
        }
    }

    private mutating func addFontFace(_ declarations: [(name: String, value: String, important: Bool)]) {
        var family = ""
        var sources: [String] = []
        var bold = false
        var italic = false
        for d in declarations {
            switch d.name {
            case "font-family": family = Self.unquote(d.value)
            case "src": sources = Self.urls(in: d.value)
            case "font-weight": bold = BookTextStyle.isBold(d.value) ?? false
            case "font-style": italic = d.value.lowercased().contains("italic") || d.value.lowercased().contains("oblique")
            default: break
            }
        }
        guard !family.isEmpty, !sources.isEmpty else { return }
        fontFaces.append(FontFace(family: family, sources: sources, isBold: bold, isItalic: italic))
    }

    /// `name: value; name: value` (a rule's body or a `style` attribute).
    public static func declarations(_ block: String) -> [(name: String, value: String, important: Bool)] {
        var out: [(String, String, Bool)] = []
        var depth = 0
        var quote: Character?
        var current = ""
        func commit() {
            guard let colon = current.firstIndex(of: ":") else { return }
            let name = current[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var value = current[current.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            var important = false
            if let bang = value.range(of: "!important", options: .caseInsensitive) {
                value = value[..<bang.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                important = true
            }
            guard !name.isEmpty, !value.isEmpty else { return }
            out.append((name, value, important))
        }
        for ch in block {
            if let q = quote {
                current.append(ch)
                if ch == q { quote = nil }
                continue
            }
            switch ch {
            case "\"", "'": quote = ch; current.append(ch)
            case "(": depth += 1; current.append(ch)
            case ")": depth = max(0, depth - 1); current.append(ch)
            case ";" where depth == 0:
                commit()
                current = ""
            default: current.append(ch)
            }
        }
        commit()
        return out.map { (name: $0.0, value: $0.1, important: $0.2) }
    }

    static func selector(_ text: String) -> Selector? {
        var compounds: [Compound] = []
        var child: [Bool] = []
        var pendingChild = false
        var ids = 0, classes = 0, names = 0
        let spaced = text.replacingOccurrences(of: ">", with: " > ")
        for token in spaced.split(whereSeparator: \.isWhitespace) {
            if token == ">" {
                guard !compounds.isEmpty, !pendingChild else { return nil }
                pendingChild = true
                continue
            }
            if token == "+" || token == "~" || token.contains("[") || token.contains("+") || token.contains("~") { return nil }
            var compound = Compound()
            var part = ""
            var kind: Character = " "
            func commit() -> Bool {
                defer { part = "" }
                switch kind {
                case " ":
                    if part.isEmpty || part == "*" { return true }
                    // Namespace prefixes (`epub|type`) aren't supported.
                    if part.contains("|") { return false }
                    compound.name = part.lowercased()
                    names += 1
                case ".":
                    if part.isEmpty { return false }
                    compound.classes.append(part)
                    classes += 1
                case "#":
                    if part.isEmpty { return false }
                    compound.id = part
                    ids += 1
                case ":":
                    if part.lowercased() == "root" { compound.isRoot = true; classes += 1 } else { return false }
                default: return false
                }
                return true
            }
            for ch in token {
                if ch == "." || ch == "#" || ch == ":" {
                    guard commit() else { return nil }
                    kind = ch
                } else {
                    part.append(ch)
                }
            }
            guard commit() else { return nil }
            compounds.append(compound)
            child.append(pendingChild)
            pendingChild = false
        }
        guard !compounds.isEmpty, !pendingChild else { return nil }
        return Selector(compounds: compounds, child: child, specificity: ids * 10_000 + classes * 100 + names)
    }

    static func matches(_ selector: Selector, path: [Element], element: Element) -> Bool {
        var s = selector.compounds.count - 1
        var p = path.count - 1
        guard selector.compounds[s].matches(element, isRoot: p == 0) else { return false }
        var mustBeParent = selector.child[s]
        s -= 1
        p -= 1
        while s >= 0 {
            var found = false
            while p >= 0 {
                if selector.compounds[s].matches(path[p], isRoot: p == 0) {
                    found = true
                    break
                }
                if mustBeParent { return false }
                p -= 1
            }
            guard found else { return false }
            mustBeParent = selector.child[s]
            s -= 1
            p -= 1
        }
        return true
    }

    static func urls(in value: String) -> [String] {
        var out: [String] = []
        var rest = value[...]
        while let start = rest.range(of: "url(", options: .caseInsensitive) {
            guard let end = rest[start.upperBound...].firstIndex(of: ")") else { break }
            let inner = unquote(String(rest[start.upperBound..<end]))
            if !inner.isEmpty, !inner.lowercased().hasPrefix("data:") { out.append(inner) }
            rest = rest[rest.index(after: end)...]
        }
        return out
    }

    static func quoted(in value: String) -> String? {
        for q in ["\"", "'"] {
            let parts = value.components(separatedBy: q)
            if parts.count >= 3, !parts[1].isEmpty { return parts[1] }
        }
        return nil
    }

    static func unquote(_ value: String) -> String {
        var v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.count >= 2, let f = v.first, f == "\"" || f == "'", v.last == f {
            v.removeFirst()
            v.removeLast()
        }
        return v
    }
}

/// Walks CSS text: preludes (selectors or at-rule heads) and `{…}` blocks.
struct CSSScanner {
    private let s: [Character]
    private var i = 0

    init(_ text: String) {
        s = Array(text)
    }

    var isAtEnd: Bool { i >= s.count }
    var peek: Character? { i < s.count ? s[i] : nil }
    mutating func advance() { i += 1 }

    mutating func skipWhitespace() {
        while i < s.count, s[i].isWhitespace { i += 1 }
    }

    /// Up to the next `{`, `;` or `}` outside quotes, not consuming it.
    mutating func readPrelude() -> String {
        var out = ""
        var quote: Character?
        while i < s.count {
            let ch = s[i]
            if let q = quote {
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == "{" || ch == ";" || ch == "}" {
                break
            }
            out.append(ch)
            i += 1
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The body after a `{`, through its matching `}`.
    mutating func readBlock() -> String {
        var out = ""
        var depth = 1
        var quote: Character?
        while i < s.count {
            let ch = s[i]
            i += 1
            if let q = quote {
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == "{" {
                depth += 1
            } else if ch == "}" {
                depth -= 1
                if depth == 0 { return out }
            }
            out.append(ch)
        }
        return out
    }
}

/// What a set of CSS declarations means to the book reader. Every field is
/// nil when the declarations don't say.
public struct BookTextStyle: Hashable, Sendable {
    public var bold: Bool?
    public var italic: Bool?
    public var smallCaps: Bool?
    public var underline: Bool?
    public var strikethrough: Bool?
    /// `vertical-align: super` (+1), `sub` (-1), `baseline` (0).
    public var baseline: Int?
    public var monospace: Bool?
    public var uppercase: Bool?
    /// Dots or sesame marks beside the text (`text-emphasis`), Japanese
    /// emphasis.
    public var emphasisMarks: Bool?
    /// Upright digits or letters in one square of a vertical line
    /// (`text-combine-upright`).
    public var combineUpright: Bool?
    /// `display: none` or `visibility: hidden`.
    public var hidden: Bool?
    /// `display`: true for block-like values, false for inline ones.
    public var isBlock: Bool?
    public var alignment: BlockAlignment?
    /// `text-align` was given at all (so `left` or `justify` can undo a
    /// centred parent).
    public var setsAlignment = false
    /// Font size relative to the surrounding text (1 = same).
    public var fontScale: Double?
    /// Text colour as `#RRGGBB`.
    public var color: String?
    /// The first font family named.
    public var fontFamily: String?
    /// First-line indent in ems.
    public var textIndent: Double?
    public var marginTop: Double?
    public var marginBottom: Double?
    public var marginLeft: Double?
    public var marginRight: Double?
    /// Line height as a multiple of the font size.
    public var lineHeight: Double?
    public var pageBreakBefore: Bool?
    public var pageBreakAfter: Bool?
    public var writingMode: EPUBDetails.WritingMode?
    public var rightToLeft: Bool?
    /// `list-style-type: none`.
    public var hidesListMarker: Bool?

    public init() {}

    public init(_ declarations: [String: String]) {
        // Shorthands first, so the longhands that survived the cascade win.
        let shorthands = declarations.filter { BookStylesheet.longhands[$0.key] != nil }
        for (name, raw) in shorthands { apply(name, raw) }
        for (name, raw) in declarations where BookStylesheet.longhands[name] == nil { apply(name, raw) }
    }

    /// A `style` attribute.
    public init(inline style: String) {
        for d in BookStylesheet.declarations(style) { apply(d.name, d.value) }
    }

    static func isBold(_ value: String) -> Bool? {
        let v = value.lowercased()
        if v == "bold" || v == "bolder" { return true }
        if v == "normal" || v == "lighter" { return false }
        if let n = Int(v) { return n >= 600 }
        return nil
    }

    mutating func apply(_ name: String, _ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let v = value.lowercased()
        switch name {
        case "font-weight":
            bold = Self.isBold(v) ?? bold
        case "font-style":
            if v == "italic" || v.hasPrefix("oblique") { italic = true } else if v == "normal" { italic = false }
        case "font-variant", "font-variant-caps":
            if v.contains("small-caps") { smallCaps = true } else if v == "normal" { smallCaps = false }
        case "text-decoration", "text-decoration-line":
            if v.contains("underline") { underline = true }
            if v.contains("line-through") { strikethrough = true }
            if v.hasPrefix("none") { underline = false; strikethrough = false }
        case "vertical-align":
            if v == "super" { baseline = 1 } else if v == "sub" { baseline = -1 } else if v == "baseline" { baseline = 0 }
        case "text-transform":
            if v == "uppercase" { uppercase = true } else if v == "none" { uppercase = false }
        case "text-emphasis", "text-emphasis-style", "-webkit-text-emphasis", "-webkit-text-emphasis-style",
             "-epub-text-emphasis", "-epub-text-emphasis-style":
            emphasisMarks = !v.hasPrefix("none")
        case "text-combine-upright", "-webkit-text-combine", "-epub-text-combine", "text-combine-horizontal",
             "-epub-text-combine-horizontal":
            combineUpright = !(v == "none")
        case "display":
            if v == "none" {
                hidden = true
            } else {
                isBlock = !(v.hasPrefix("inline") || v == "contents" || v == "ruby" || v.hasPrefix("ruby-"))
            }
        case "visibility":
            if v == "hidden" || v == "collapse" { hidden = true }
        case "text-align":
            setsAlignment = true
            switch v {
            case "center": alignment = .center
            case "right", "end": alignment = .right
            default: alignment = .natural
            }
        case "font-size":
            fontScale = Self.fontScale(v) ?? fontScale
        case "color":
            color = Self.color(v) ?? color
        case "font-family":
            let first = value.split(separator: ",").first.map { BookStylesheet.unquote(String($0)) } ?? ""
            if !first.isEmpty { fontFamily = first }
            if v.contains("monospace") || v.contains("courier") { monospace = true }
        case "font":
            // The shorthand: pick out the weight and style words.
            for word in v.split(whereSeparator: \.isWhitespace) {
                if word == "italic" || word == "oblique" { italic = true }
                if word == "bold" || (Int(word).map { $0 >= 600 && $0 <= 900 } ?? false) { bold = true }
                if word == "small-caps" { smallCaps = true }
            }
        case "text-indent":
            textIndent = Self.ems(v, percent: false) ?? textIndent
        case "margin":
            let parts = v.split(whereSeparator: \.isWhitespace).map { Self.ems(String($0), percent: false) }
            guard !parts.isEmpty else { return }
            let top = parts[0]
            let right = parts.count > 1 ? parts[1] : top
            let bottom = parts.count > 2 ? parts[2] : top
            let left = parts.count > 3 ? parts[3] : right
            marginTop = top ?? marginTop
            marginRight = right ?? marginRight
            marginBottom = bottom ?? marginBottom
            marginLeft = left ?? marginLeft
        case "margin-top", "margin-block-start": marginTop = Self.ems(v, percent: false) ?? marginTop
        case "margin-bottom", "margin-block-end": marginBottom = Self.ems(v, percent: false) ?? marginBottom
        case "margin-left", "margin-inline-start": marginLeft = Self.ems(v, percent: false) ?? marginLeft
        case "margin-right", "margin-inline-end": marginRight = Self.ems(v, percent: false) ?? marginRight
        case "line-height":
            if let n = Double(v) { lineHeight = n } else if v != "normal", let e = Self.ems(v) { lineHeight = e }
        case "page-break-before", "break-before":
            pageBreakBefore = ["always", "page", "left", "right", "recto", "verso"].contains(v)
        case "page-break-after", "break-after":
            pageBreakAfter = ["always", "page", "left", "right", "recto", "verso"].contains(v)
        case "writing-mode", "-epub-writing-mode", "-webkit-writing-mode":
            switch v {
            case "vertical-rl", "tb-rl", "tb": writingMode = .verticalRightToLeft
            case "vertical-lr", "tb-lr": writingMode = .verticalLeftToRight
            case "horizontal-tb", "lr-tb", "lr", "rl-tb", "rl": writingMode = .horizontal
            default: break
            }
        case "direction":
            if v == "rtl" { rightToLeft = true } else if v == "ltr" { rightToLeft = false }
        case "list-style", "list-style-type":
            if v.split(whereSeparator: \.isWhitespace).contains("none") { hidesListMarker = true } else if name == "list-style-type" { hidesListMarker = false }
        default:
            break
        }
    }

    /// A length in ems: `1.5em`, `150%`, `12pt`, `16px`, `1rem`, `0`.
    /// Without `percent`, `%` is refused: on margins and indents it means a
    /// share of the page width, which ems can't express.
    static func ems(_ v: String, percent: Bool = true) -> Double? {
        if v == "0" || v == "auto" { return v == "0" ? 0 : nil }
        if !percent, v.hasSuffix("%") { return nil }
        for (suffix, scale) in [("rem", 1.0), ("em", 1.0), ("%", 0.01), ("px", 1.0 / 16), ("pt", 1.0 / 12), ("ex", 0.5),
                                ("ch", 0.5), ("mm", 0.236), ("cm", 2.36), ("in", 6.0), ("pc", 1.0)] where v.hasSuffix(suffix) {
            guard let n = Double(v.dropLast(suffix.count)) else { return nil }
            return n * scale
        }
        return nil
    }

    static func fontScale(_ v: String) -> Double? {
        switch v {
        case "xx-small": return 0.6
        case "x-small": return 0.75
        case "small": return 0.89
        case "medium": return 1
        case "large": return 1.2
        case "x-large": return 1.5
        case "xx-large": return 2
        case "smaller": return 0.83
        case "larger": return 1.2
        default:
            guard let e = ems(v), e > 0 else { return nil }
            return e
        }
    }

    static let namedColors: [String: String] = [
        "black": "#000000", "white": "#FFFFFF", "red": "#FF0000", "green": "#008000", "blue": "#0000FF",
        "gray": "#808080", "grey": "#808080", "silver": "#C0C0C0", "maroon": "#800000", "navy": "#000080",
        "purple": "#800080", "teal": "#008080", "olive": "#808000", "orange": "#FFA500", "yellow": "#FFFF00",
        "brown": "#A52A2A", "darkred": "#8B0000", "darkgray": "#A9A9A9", "darkgrey": "#A9A9A9",
        "dimgray": "#696969", "dimgrey": "#696969", "lightgray": "#D3D3D3", "lightgrey": "#D3D3D3",
        "crimson": "#DC143C", "darkblue": "#00008B", "darkgreen": "#006400",
    ]

    /// `#RGB`, `#RRGGBB`, `rgb(r, g, b)` or a common name, as `#RRGGBB`.
    static func color(_ v: String) -> String? {
        if let named = namedColors[v] { return named }
        if v.hasPrefix("#") {
            let hex = v.dropFirst().uppercased()
            guard hex.allSatisfy(\.isHexDigit) else { return nil }
            if hex.count == 3 { return "#" + hex.map { "\($0)\($0)" }.joined() }
            if hex.count == 6 { return "#" + hex }
            if hex.count == 8 { return "#" + hex.prefix(6) }
            return nil
        }
        if v.hasPrefix("rgb"), let open = v.firstIndex(of: "("), let close = v.lastIndex(of: ")") {
            let parts = v[v.index(after: open)..<close].split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            guard parts.count >= 3 else { return nil }
            var out = "#"
            for part in parts.prefix(3) {
                let n: Double?
                if part.hasSuffix("%") { n = Double(part.dropLast()).map { $0 * 2.55 } } else { n = Double(part) }
                guard let n else { return nil }
                let byte = Int(min(255, max(0, n.rounded())))
                out += (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
            }
            return out
        }
        return nil
    }
}
