import SwiftUI
import TaerKit
import UniformTypeIdentifiers

struct MobileRootView: View {
    let model: MobileModel
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            Form {
                #if DEBUG
                    if ProcessInfo.processInfo.environment["TAER_SNAPSHOT_FOCUS"] == "lastRun" {
                        lastRunSection
                        foldersSection
                        rulesSection
                        runSection
                        limitsSection
                    } else {
                        foldersSection
                        rulesSection
                        runSection
                        lastRunSection
                        limitsSection
                    }
                #else
                    foldersSection
                    rulesSection
                    runSection
                    lastRunSection
                    limitsSection
                #endif
            }
            .navigationTitle("TAER")
            .frame(maxWidth: 720)
            .fileImporter(
                isPresented: $showPicker,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    model.addFolders(urls)
                case .failure(let error):
                    model.folderErrors = [error.localizedDescription]
                }
            }
        }
    }

    private var foldersSection: some View {
        Section("Folders") {
            if model.store.grants.isEmpty {
                Text("No folders granted yet. Choose one or more iCloud Drive folders.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.store.grants) { grant in
                    HStack {
                        Text(grant.displayName)
                        Spacer()
                        Button("Remove", role: .destructive) {
                            model.removeFolder(grant.id)
                        }
                        .disabled(model.isRunning)
                    }
                }
            }
            Button("Choose iCloud Drive Folders…") {
                showPicker = true
            }
            .disabled(model.isRunning)
            ForEach(model.folderErrors, id: \.self) { error in
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Text("TAER only reads and evicts inside the folders you grant. Remove a folder to revoke it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var rulesSection: some View {
        Section("Rules") {
            Stepper(
                value: Binding(
                    get: { model.retentionDays },
                    set: { model.setRetentionDays($0) }
                ),
                in: 1...365
            ) {
                Text("Untouched for \(model.retentionDays) days")
            }
            Picker(
                "Daily hour",
                selection: Binding(
                    get: { model.dailyHour },
                    set: { model.setDailyHour($0) }
                )
            ) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(String(format: "%02d:00", hour)).tag(hour)
                }
            }
            if let next = model.nextBackgroundDate {
                Text(
                    "Next background attempt: \(next.formatted(date: .abbreviated, time: .shortened)). iOS decides the exact time; this is best effort."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Text(
                "On iPhone and iPad, untouched means not modified for this window; Files does not expose a last-opened date. Files are always processed oldest first."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var runSection: some View {
        Section("Run") {
            if let activity = model.activity {
                activityView(activity)
            }
            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Preview") {
                    model.run(kind: .preview)
                }
                .disabled(model.isRunning || model.store.grants.isEmpty)
                Button("Run Now") {
                    model.run(kind: .manual)
                }
                .disabled(model.isRunning || model.store.grants.isEmpty)
            }
            if let preview = model.previewSummary {
                Text(
                    "Preview: would move \(preview.evicted.formatted()) files · \(preview.freedBytes.formatted(.byteCount(style: .file)))"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func activityView(_ activity: MobileModel.Activity) -> some View {
        switch activity {
        case .scanning(let filesChecked):
            VStack(alignment: .leading, spacing: 4) {
                Text("Scanning granted folders…")
                    .font(.callout)
                ProgressView()
                    .controlSize(.small)
                Text("\(filesChecked.formatted()) files checked")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .evicting(let processed, let evicted, let failed, let total, let touched):
            VStack(alignment: .leading, spacing: 4) {
                Text("Moving oldest files to the cloud…")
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

    private var lastRunSection: some View {
        Section("Last run") {
            if let last = model.lastSummary {
                Text(
                    "\(last.finishedAt.formatted(date: .abbreviated, time: .shortened)) · \(durationText(last.duration))"
                )
                .font(.callout)
                Text(lastLine(last))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if last.skipped.changedSinceScan > 0 {
                    Text("Skipped \(last.skipped.changedSinceScan.formatted()) files that changed during the run.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No run yet.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var limitsSection: some View {
        Section("Limits") {
            Text(
                "Only the folders you granted are visible to TAER. iPhone and iPad do not allow a guaranteed daily run; background work and Shortcuts are best effort and may require the device to be unlocked."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Text("TAER never deletes anything from iCloud. Evicted files download again when opened.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func progressLine(processed: Int, evicted: Int, failed: Int, total: Int) -> String {
        var text = "\(processed.formatted()) of \(total.formatted()) · \(evicted.formatted()) moved"
        if failed > 0 {
            text += " · \(failed.formatted()) failed"
        }
        return text
    }

    private func lastLine(_ summary: RunSummary) -> String {
        var text =
            "\(summary.evicted.formatted()) files moved · \(summary.freedBytes.formatted(.byteCount(style: .file)))"
        if summary.failed > 0 {
            text += " · \(summary.failed.formatted()) failed"
        }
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
}
