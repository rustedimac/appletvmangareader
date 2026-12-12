import Foundation
import MangaCore

/// Opening and closing "Who's reading?" from inside the app.
///
/// At launch the picker is the first screen, and Back does nothing there:
/// the app is left with the remote's Home Screen button, or with Back on
/// Home once a profile is open (John 2026-12-09: Back on the launch picker
/// stays in the app; `ExitOnlyFromHome`). Opened from Settings → Switch
/// Profile, Home's avatar or Siri, Back closes it and goes back to where
/// the person was (John 2026-12-08: it used to leave the app).
extension AppModel {
    func openProfilePicker() {
        isPickingProfile = true
        canCancelProfilePicker = true
    }

    /// What Back on the picker does now: stay put (launch, nothing to go
    /// back to), back to the profile in use, or that profile's PIN first when it asks for
    /// one to open (the app went to the background while the picker was up).
    enum PickerBack: Equatable {
        case stay
        case close
        case askPIN(Profile)
    }

    var profilePickerBack: PickerBack {
        guard isPickingProfile, canCancelProfilePicker else { return .stay }
        if needsPINToOpen(activeProfile.id) { return .askPIN(activeProfile) }
        return .close
    }

    /// Closes the picker and keeps the profile in use.
    func cancelProfilePicker() {
        guard profilePickerBack == .close else { return }
        isPickingProfile = false
        canCancelProfilePicker = false
    }
}
