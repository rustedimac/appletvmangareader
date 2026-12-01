import Foundation
import MangaCore

/// In-app profiles on iPhone, iPad and Mac are for a device several people
/// share (docs/IOS.md, "Profiles"). Each person normally has their own
/// device, so they're hidden until Settings → Advanced → Shared Device is
/// turned on. Hidden, the app runs as the active profile: the profile
/// data, profile-scoped storage and `DeviceUserIdentity` stay as they are,
/// so turning it back on brings every profile back.
///
/// tvOS always shows them where they apply: the Apple TV user is the
/// profile, and in-app profiles are the fallback (AppleTVUsers.swift).
extension AppModel {
    /// "Who's reading?", Switch and Manage Profiles, Guest and "Only
    /// <name>" servers show.
    var showsProfiles: Bool { sharedDevice }

    func setSharedDevice(_ on: Bool) {
        guard on != sharedDevice, !isGuest else { return }
        sharedDevice = on
        SharedDevice.save(on, to: deviceSettings)
        // Hidden: stay on whoever is reading now, with no picker.
        if !on { isPickingProfile = false }
    }
}
