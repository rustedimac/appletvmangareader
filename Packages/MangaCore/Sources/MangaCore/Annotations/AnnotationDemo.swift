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
        /// Holds the palette, drags it, then folds it.
        case dragPalette
        /// Taps the tool in use again; its settings open.
        case toolSettings
        /// Taps a palette button.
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
    /// is iPad only; drawing is the Pencil on iPad and a finger on iPhone.
    public static func steps(pad: Bool) -> [Step] {
        var steps = [
            pad ? Step(id: "draw", symbol: "applepencil", input: "Draw with the Apple Pencil",
                       caption: "The Pencil draws on the page; your fingers still turn pages and zoom.", motion: .draw)
                : Step(id: "draw", symbol: "hand.draw", input: "Draw with a finger",
                       caption: "While Annotate is on, a finger draws. Turn Annotate off to turn pages again.",
                       motion: .draw),
            Step(id: "undo", symbol: "arrow.uturn.backward", input: "Two-finger tap",
                 caption: "Undoes the last stroke. It never draws a dot or turns the page.", motion: .twoFingerTap),
            Step(id: "redo", symbol: "arrow.uturn.forward", input: "Three-finger tap",
                 caption: "Redoes what you undid.", motion: .threeFingerTap),
            Step(id: "palette", symbol: "hand.draw", input: "Move or fold the tools",
                 caption: "Hold the palette for a moment, then drag it anywhere; the arrows button folds it into one round button.",
                 motion: .dragPalette),
            Step(id: "settings", symbol: "paintpalette", input: "Tap a tool again",
                 caption: "Each pen keeps its own color and width, and the eraser can take off whole strokes or only what you rub over. Tap the tool you're using to change them.",
                 motion: .toolSettings),
            Step(id: "layers", symbol: "square.3.layers.3d", input: "Layers button, first on the palette",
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
