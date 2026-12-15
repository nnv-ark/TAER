import ServiceManagement
import SwiftUI

struct SetupView: View {
    let model: AppModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Welcome to TAER")
                    .font(.title2.weight(.semibold))
                Text(
                    "TAER moves untouched iCloud Drive files into the cloud so your Mac becomes tær — clear of local copies. Two one-time steps and the automation can run."
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            setupStep(
                number: 1,
                title: "Allow iCloud Drive Access",
                done: model.hasICloudDriveAccess,
                description: PermissionCopy.iCloudDriveAccess
            ) {
                HStack {
                    Button("Request Access") {
                        model.checkAccess()
                    }
                    Button("Open Files & Folders Settings") {
                        model.openFilesAndFoldersSettings()
                    }
                    Button("Reveal TAER in Finder") {
                        model.revealAppInFinder()
                    }
                }
            }

            setupStep(
                number: 2,
                title: "Turn on Open at Login",
                done: model.loginItemStatus == .enabled,
                description: loginDescription
            ) {
                HStack {
                    if showsEnableButton {
                        Button("Enable Open at Login") {
                            model.setLoginItemEnabled(true)
                        }
                    }
                    Button("Open Login Items Settings") {
                        model.openLoginItemsSettings()
                    }
                }
            }

            if let error = model.loginItemError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Continue") {
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 600)
    }

    private var loginDescription: String {
        switch model.loginItemStatus {
        case .enabled:
            "TAER will start automatically when you log in."
        case .requiresApproval:
            "macOS is waiting for approval. In System Settings → General → Login Items, turn on TAER under “Open at Login”."
        case .notRegistered:
            "Register TAER as a login item, then turn it on in System Settings → General → Login Items → “Open at Login” if macOS asks."
        case .notFound:
            "TAER is not registered as a login item yet. Click Enable Open at Login to add it."
        @unknown default:
            "Open Login Items settings and turn on TAER under “Open at Login”."
        }
    }

    private var showsEnableButton: Bool {
        switch model.loginItemStatus {
        case .notRegistered, .notFound:
            true
        default:
            false
        }
    }

    private func setupStep<Actions: View>(
        number: Int,
        title: String,
        done: Bool,
        description: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2)
                .foregroundStyle(done ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                actions()
            }
            Spacer(minLength: 0)
        }
    }
}
