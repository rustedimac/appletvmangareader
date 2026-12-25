import Foundation

/// The annotation gesture demo's steps (docs/ANNOTATIONS.md): shown the
/// first time a profile turns Annotate on, and again from the reader
/// options, the layers page and Settings > Controls. Each step is one
/// input and what it does, with the motion the app animates over a drawn
/// sample page.
public enum AnnotationDemo {
    /// How the step's glyph moves over the sample page.
    public enum Motion: String, Sendable {
        /// Traces a stroke across the page.
        case draw
        /// Taps with two fingers.
        case twoFingerTap
        /// Taps with three fingers.
        case threeFingerTap
        /// Taps the tool in use again; its settings open.
        case toolSettings
        /// Taps a button on the tools or the top bar.
        case tap
        /// Double-taps the Pencil.
        case pencilTap
        /// Taps the corner button; the ink fades out and back.
        case cornerButton
    }

    public struct Step: Identifiable, Hashable, Sendable {
        public let id: String
        /// SF Symbol for the input.
        public let symbol: String
        /// The input, as the step's heading.
        public let input: String
        /// What it does.
        public let caption: String
        public let motion: Motion
    }

    /// The steps for this device, in order. The Pencil's own double-tap
    /// is iPad only; drawing is the Pencil on iPad and a finger on iPhone. A
    /// Mac has no taps with two or three fingers.
    public static func steps(pad: Bool, mac: Bool = false) -> [Step] {
        var steps = mac ? [
            Step(id: "draw", symbol: "hand.draw", input: "Click and drag to draw",
                 caption: "While Annotate is on, a drag draws. Turn Annotate off to turn pages again.", motion: .draw),
            Step(id: "undo", symbol: "arrow.uturn.backward", input: "Undo and Redo on the top bar",
                 caption: "Take back the last stroke, or put it back.", motion: .tap),
        ] : [
            pad ? Step(id: "draw", symbol: "applepencil", input: "Draw with the Apple Pencil",
                       caption: "The Pencil draws on the page; your fingers still turn pages and zoom.", motion: .draw)
                : Step(id: "draw", symbol: "hand.draw", input: "Draw with a finger",
                       caption: "While Annotate is on, a finger draws. Turn Annotate off to turn pages again.",
                       motion: .draw),
            Step(id: "undo", symbol: "arrow.uturn.backward", input: "Two-finger tap",
                 caption: "Undoes the last stroke. It never draws a dot or turns the page.", motion: .twoFingerTap),
            Step(id: "redo", symbol: "arrow.uturn.forward", input: "Three-finger tap",
                 caption: "Redoes what you undid.", motion: .threeFingerTap),
        ]
        steps += [
            Step(id: "settings", symbol: "paintpalette", input: mac ? "Click a tool again" : "Tap a tool again",
                 caption: "These are Apple's own tools. \(mac ? "Click" : "Tap") the tool you're using for its width and opacity, the eraser for pixel or whole-stroke erasing, and the color circle for every color.",
                 motion: .toolSettings),
            Step(id: "layers", symbol: "square.3.layers.3d", input: "Layers button on the top bar",
                 caption: "Pick the layer you draw on, add one, hide or show each, or hide the page itself to trace your drawing.", motion: .tap),
        ]
        if pad {
            steps.append(Step(id: "pencil", symbol: "applepencil.and.scribble", input: "Double-tap or squeeze the Pencil",
                              caption: "Does what Settings > Apple Pencil says, such as switching to the eraser.",
                              motion: .pencilTap))
        }
        steps.append(Step(id: "toggle", symbol: "pencil.tip.crop.circle", input: "Round button, bottom right",
                          caption: "With the bars hidden and ink on the page, it hides your ink or shows it again.",
                          motion: .cornerButton))
        return steps
    }

    /// The saved "seen" flag's key for a profile: each profile sees the
    /// demo once.
    public static func seenKey(profile: UUID) -> String { "annotations.demo.seen.\(profile.uuidString)" }
}
