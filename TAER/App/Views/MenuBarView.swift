import AppKit
import ServiceManagement
import SwiftUI
import TaerKit

struct MenuBarView: View {
    let model: AppModel
    let showSetup: () -> Void
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !model.hasICloudDriveAccess {
                permissionNotice
            }
            if model.loginItemStatus != .enabled {
                loginItemNotice
            }
            if let activity = model.activity {
                activityView(activity)
            } else {
                idleView
            }
            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            controls
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "icloud")
                .font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text("TAER")
                    .font(.headline)
                Text("Moves untouched iCloud Drive files to the cloud after \(model.retentionDays) days.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var permissionNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("iCloud Drive access needed", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.orange)
            Text(PermissionCopy.iCloudDriveAccess)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Files & Folders Settings") {
                model.openFilesAndFoldersSettings()
            }
        }
    }

    private var loginItemNotice: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(
                model.loginItemStatus == .requiresApproval
                    ? "Open at Login needs approval"
                    : "Open at Login is off",
                systemImage: "power"
            )
            .font(.callout.weight(.semibold))
            .foregroundStyle(.orange)
            Text("Use Set Up TAER… to turn it on.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var idleView: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let last = model.lastSummary {
                Text("Last run \(last.finishedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout)
                Text(summaryLine(last))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No run yet")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let preview = model.previewSummary {
                Text(
                    "Preview: would move \(preview.evicted.formatted()) files · \(preview.freedBytes.formatted(.byteCount(style: .file)))"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Text("Next automatic run: \(model.nextRunDescription)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func activityView(_ activity: AppModel.Activity) -> some View {
        switch activity {
        case .scanning(let kind, let filesChecked):
            VStack(alignment: .leading, spacing: 4) {
                Text(kind == .preview ? "Previewing iCloud Drive…" : "Scanning iCloud Drive…")
                    .font(.callout)
                ProgressView()
                    .controlSize(.small)
                Text("\(filesChecked.formatted()) files checked")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .evicting(let kind, let processed, let evicted, let failed, let total, let touched):
            VStack(alignment: .leading, spacing: 4) {
                Text(kind == .preview ? "Previewing iCloud Drive…" : "Moving oldest files to the cloud…")
                    .font(.callout)
                ProgressView(value: Double(processed), total: Double(max(total, 1)))
                Text(progressLine(processed: processed, evicted: evicted, failed: failed, total: total))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let touched {
                    Text(
                        "Oldest first · current file touched \(touched.formatted(date: .abbreviated, time: .omitted))"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Run Now") {
                    model.run(kind: .manual)
                }
                .disabled(model.activity != nil || !model.hasICloudDriveAccess)
                Button("Preview") {
                    model.run(kind: .preview)
                }
                .disabled(model.activity != nil || !model.hasICloudDriveAccess)
            }
            HStack {
                Button("Set Up TAER…") {
                    showSetup()
                }
                Spacer()
                Button("Settings…") {
                    openSettings()
                }
            }
            HStack {
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func summaryLine(_ summary: RunSummary) -> String {
        var text =
            "\(summary.evicted.formatted()) files moved · \(summary.freedBytes.formatted(.byteCount(style: .file)))"
        if summary.failed > 0 {
            text += " · \(summary.failed.formatted()) failed"
        }
        text += " · \(durationText(summary.duration))"
        return text
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total >= 3_600 {
            return "\(total / 3_600)h \((total % 3_600) / 60)m"
        }
        if total >= 60 {
            return "\(total / 60)m \(total % 60)s"
        }
        return "\(total)s"
    }

    private func progressLine(processed: Int, evicted: Int, failed: Int, total: Int) -> String {
        var text = "\(processed.formatted()) of \(total.formatted()) · \(evicted.formatted()) moved"
        if failed > 0 {
            text += " · \(failed.formatted()) failed"
        }
        return text
    }
}
