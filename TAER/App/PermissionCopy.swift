import Foundation

/// One canonical wording for the iCloud Drive consent, shared by setup, settings and menu.
@MainActor
enum PermissionCopy {
    static let iCloudDriveAccess =
        "The first time TAER reads iCloud Drive, macOS asks whether TAER may access files managed by iCloud Drive. Click Allow. If you already declined, turn on iCloud Drive for TAER under System Settings → Privacy & Security → Files & Folders."
}
