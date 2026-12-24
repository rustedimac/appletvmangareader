#if targetEnvironment(macCatalyst)
import SwiftUI

/// Every full-screen cover on the Mac gets the app's model by hand.
///
/// Mac Catalyst runs a cover's content once before it has the presenter's
/// environment (seen on macOS 26.6; sheets are fine), and a screen that
/// reads `AppModel` there stops the app: "No Observable object of type
/// AppModel found". Swift prefers these to SwiftUI's own, whose `onDismiss`
/// has a default, so callers write `fullScreenCover` as on iPhone and iPad.
/// None takes `isPresented` with `onDismiss`: add it with its first caller.
extension View {
    func fullScreenCover<Cover: View>(isPresented: Binding<Bool>,
                                      @ViewBuilder content: @escaping () -> Cover) -> some View {
        modifier(MacFlagCover(isPresented: isPresented, cover: content))
    }

    func fullScreenCover<Item: Identifiable, Cover: View>(item: Binding<Item?>,
                                                          @ViewBuilder content: @escaping (Item) -> Cover) -> some View {
        modifier(MacItemCover(item: item, onDismiss: nil, cover: content))
    }

    func fullScreenCover<Item: Identifiable, Cover: View>(item: Binding<Item?>, onDismiss: @escaping () -> Void,
                                                          @ViewBuilder content: @escaping (Item) -> Cover) -> some View {
        modifier(MacItemCover(item: item, onDismiss: onDismiss, cover: content))
    }
}

private struct MacFlagCover<Cover: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let cover: () -> Cover
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: isPresented, onDismiss: nil) { cover().environment(model) }
    }
}

private struct MacItemCover<Item: Identifiable, Cover: View>: ViewModifier {
    let item: Binding<Item?>
    let onDismiss: (() -> Void)?
    let cover: (Item) -> Cover
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.fullScreenCover(item: item, onDismiss: onDismiss) { cover($0).environment(model) }
    }
}
#endif
