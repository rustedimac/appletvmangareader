#if targetEnvironment(macCatalyst)
import SwiftUI

/// Every full-screen cover and sheet on the Mac gets the app's model by hand.
///
/// Mac Catalyst runs their content once before it has the presenter's
/// environment (seen on macOS 26.6), and a screen that
/// reads `AppModel` there stops the app: "No Observable object of type
/// AppModel found". Swift prefers these to SwiftUI's own, whose `onDismiss`
/// has a default, so callers write `fullScreenCover` as on iPhone and iPad.
/// None takes `isPresented` with `onDismiss`: add it with its first caller.
extension View {
    func fullScreenCover<Cover: View>(isPresented: Binding<Bool>,
                                      @ViewBuilder content: @escaping () -> Cover) -> some View {
        modifier(MacFlagCover(isPresented: isPresented, cover: content))
    }

    /// The page behind shows through.
    func clearCover<Cover: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Cover) -> some View {
        modifier(MacFlagCover(isPresented: isPresented, isClear: true, cover: content))
    }

    func fullScreenCover<Item: Identifiable, Cover: View>(item: Binding<Item?>,
                                                          @ViewBuilder content: @escaping (Item) -> Cover) -> some View {
        modifier(MacItemCover(item: item, onDismiss: nil, cover: content))
    }

    func fullScreenCover<Item: Identifiable, Cover: View>(item: Binding<Item?>, onDismiss: @escaping () -> Void,
                                                          @ViewBuilder content: @escaping (Item) -> Cover) -> some View {
        modifier(MacItemCover(item: item, onDismiss: onDismiss, cover: content))
    }

    func sheet<Sheet: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Sheet) -> some View {
        modifier(MacFlagSheet(isPresented: isPresented, sheet: content))
    }

    func sheet<Item: Identifiable, Sheet: View>(item: Binding<Item?>,
                                                @ViewBuilder content: @escaping (Item) -> Sheet) -> some View {
        modifier(MacItemSheet(item: item, onDismiss: nil, sheet: content))
    }

    func sheet<Item: Identifiable, Sheet: View>(item: Binding<Item?>, onDismiss: @escaping () -> Void,
                                                @ViewBuilder content: @escaping (Item) -> Sheet) -> some View {
        modifier(MacItemSheet(item: item, onDismiss: onDismiss, sheet: content))
    }
}

private extension View {
    /// The button looks aren't handed on either (`LaunchRoot`).
    /// `isSheet`: its pages keep their own margins, not the reading column.
    func macPresented(_ model: AppModel, isSheet: Bool = false) -> some View {
        environment(model).buttonStyle(.borderless).menuIndicator(.hidden)
            .transformEnvironment(\.pageWidth) { if isSheet { $0 = .infinity } }
    }
}

private extension View {
    /// The background keeps the page behind there to fade over: a cover without
    /// one takes the page away as it opens.
    func fadesInPlace(isClear: Bool = false) -> some View {
        presentationBackground(isClear ? .clear : Color(uiColor: .systemBackground))
            .background { FadingCover(fadesIn: true) }
    }

    /// No slide up: `FadingCover` shows the cover.
    func opensAtOnce(_ isOpen: Bool) -> some View {
        transaction(value: isOpen) { if isOpen { $0.disablesAnimations = true } }
    }
}

private struct MacFlagSheet<Sheet: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let sheet: () -> Sheet
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(isPresented: isPresented, onDismiss: nil) { sheet().macPresented(model, isSheet: true) }
    }
}

private struct MacItemSheet<Item: Identifiable, Sheet: View>: ViewModifier {
    let item: Binding<Item?>
    let onDismiss: (() -> Void)?
    let sheet: (Item) -> Sheet
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(item: item, onDismiss: onDismiss) { sheet($0).macPresented(model, isSheet: true) }
    }
}

private struct MacFlagCover<Cover: View>: ViewModifier {
    let isPresented: Binding<Bool>
    var isClear = false
    let cover: () -> Cover
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: isPresented, onDismiss: nil) {
            cover().macPresented(model).fadesInPlace(isClear: isClear)
        }
        .opensAtOnce(isPresented.wrappedValue)
    }
}

private struct MacItemCover<Item: Identifiable, Cover: View>: ViewModifier {
    let item: Binding<Item?>
    let onDismiss: (() -> Void)?
    let cover: (Item) -> Cover
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.fullScreenCover(item: item, onDismiss: onDismiss) {
            cover($0).macPresented(model).fadesInPlace()
        }
        .opensAtOnce(item.wrappedValue != nil)
    }
}
#endif
