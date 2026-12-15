import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        Form {
            Section("Retention") {
                LabeledContent("Untouched days") {
                    Stepper(
                        value: Binding(
                            get: { model.retentionDays },
                            set: { model.setRetentionDays($0) }
                        ),
                        in: 1...365
                    ) {
                        Text("\(model.retentionDays) days")
                    }
                }
                Picker(
                    "Daily run",
                    selection: Binding(
                        get: { model.dailyHour },
                        set: { model.setDailyHour($0) }
                    )
                ) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(String(format: "%02d:00", hour)).tag(hour)
                    }
                }
                Text(
                    "Files are always processed oldest first. A file is skipped if it was modified or opened inside this window."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Open at Login") {
                LabeledContent("Status") {
                    loginStatusLabel
                }
                loginGuidance
                if let error = model.loginItemError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("iCloud Drive Access") {
                LabeledContent("Status") {
                    accessStatusLabel
                }
                Text(PermissionCopy.iCloudDriveAccess)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Open Files & Folders Settings") {
                        model.openFilesAndFoldersSettings()
                    }
                    Button("Check Again") {
                        model.checkAccess()
                    }
                }
            }

            Section("About") {
                LabeledContent("Version", value: model.versionString)
                HStack {
                    Button("Show Log in Finder") {
                        model.openLog()
                    }
                    Spacer()
                    Button("Quit TAER") {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 520)
    }

    @ViewBuilder
    private var loginStatusLabel: some View {
        switch model.loginItemStatus {
        case .enabled:
            Label("On", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .requiresApproval:
            Label("Waiting for approval", systemImage: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
        case .notRegistered:
            Label("Off", systemImage: "minus.circle")
                .foregroundStyle(.secondary)
        case .notFound:
            Label("TAER not found", systemImage: "xmark.circle.fill")
                .foregroundStyle(.red)
        @unknown default:
            Text("Unknown")
        }
    }

    @ViewBuilder
    private var loginGuidance: some View {
        switch model.loginItemStatus {
        case .enabled:
            Text("TAER starts automatically when you log in.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .requiresApproval:
            Text("Approve TAER in System Settings → General → Login Items, under “Open at Login”.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Open Login Items Settings") {
                model.openLoginItemsSettings()
            }
        case .notRegistered, .notFound:
            Text("Turn on TAER under System Settings → General → Login Items → “Open at Login”.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Enable Open at Login") {
                model.setLoginItemEnabled(true)
            }
            Button("Open Login Items Settings") {
                model.openLoginItemsSettings()
            }
        @unknown default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var accessStatusLabel: some View {
        if model.hasICloudDriveAccess {
            Label("Granted", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Label("Not granted", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
        }
    }
}
