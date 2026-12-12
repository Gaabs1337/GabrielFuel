import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Settings "Daten" section: full JSON backup via the share sheet and a
/// preview-then-replace restore. Restoring never writes to Apple Health.
struct BackupSettingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @State private var shareFile: ShareFile?
    @State private var showImporter = false
    @State private var pendingRestore: PendingRestore?
    @State private var resultMessage: ResultMessage?

    private struct ShareFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private struct PendingRestore {
        let backup: AppBackup
    }

    private struct ResultMessage: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private var lastAutomaticBackup: Date? {
        UserDefaults.standard.object(forKey: BackupService.lastAutoBackupKey) as? Date
    }

    var body: some View {
        Section {
            Button(action: createBackup) {
                HStack(spacing: 12) {
                    LetterTile(systemImage: "externaldrive.fill", tint: .seaGlass)
                    Text("Backup erstellen")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                }
            }
            .accessibilityIdentifier("settings.backup.export")

            Button(action: { showImporter = true }) {
                HStack(spacing: 12) {
                    LetterTile(systemImage: "arrow.counterclockwise", tint: .seaGlass)
                    Text("Backup wiederherstellen")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                }
            }
            .accessibilityIdentifier("settings.backup.import")
        } header: {
            Text("Daten")
        } footer: {
            Text(footerText)
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
        .sheet(item: $shareFile) { file in
            BackupShareSheet(items: [file.url])
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
        .confirmationDialog(
            "Backup wiederherstellen?",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { pending in
            Button("Aktuelle Daten ersetzen", role: .destructive) { restore(pending.backup) }
            Button("Abbrechen", role: .cancel) {}
        } message: { pending in
            Text(previewText(for: pending.backup.summary))
        }
        .alert(item: $resultMessage) { result in
            Alert(title: Text(result.title), message: Text(result.message), dismissButton: .default(Text("OK")))
        }
    }

    private var footerText: String {
        var text = "Ein Backup enthält alle Einträge, Gewichte, Lebensmittel, Mahlzeiten und Einstellungen. Sichere es in iCloud Drive, damit es auch das Löschen der App übersteht."
        text += " Zusätzlich legt die App wöchentlich eine Kopie in Dateien → Auf meinem iPhone → GabrielFuel ab"
        if let last = lastAutomaticBackup {
            text += " (zuletzt am \(Self.dayFormatter.string(from: last)))."
        } else {
            text += "."
        }
        return text
    }

    private func previewText(for summary: AppBackup.Summary) -> String {
        let counts = [
            "\(summary.logEntries.formatted()) Einträge",
            "\(summary.weights.formatted()) Gewichte",
            "\(summary.foods.formatted()) Lebensmittel",
            "\(summary.recipes.formatted()) Mahlzeiten",
        ].joined(separator: ", ")
        return "Backup vom \(Self.dayFormatter.string(from: summary.createdAt)): \(counts). "
            + "Deine aktuellen Daten werden ersetzt. Vorher legt die App automatisch eine Sicherung davon an."
    }

    private func createBackup() {
        do {
            shareFile = ShareFile(url: try BackupService.exportFile(context: modelContext))
        } catch {
            resultMessage = ResultMessage(
                title: "Backup fehlgeschlagen",
                message: error.localizedDescription
            )
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            pendingRestore = PendingRestore(backup: try BackupService.decode(data))
        } catch {
            resultMessage = ResultMessage(
                title: "Backup nicht lesbar",
                message: error.localizedDescription
            )
        }
    }

    private func restore(_ backup: AppBackup) {
        do {
            try BackupService.replaceCurrentData(with: backup, context: modelContext)
        } catch {
            resultMessage = ResultMessage(
                title: "Wiederherstellung fehlgeschlagen",
                message: "Deine bisherigen Daten sind unverändert. (\(error.localizedDescription))"
            )
            return
        }

        let settings = (try? modelContext.fetch(FetchDescriptor<UserSettings>()))?.first
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings)
        if let settings {
            if settings.healthKitSyncEnabled {
                StepWidgetSync.shared.start()
            } else {
                StepWidgetSync.shared.stop()
            }
            NotificationCenter.default.post(name: .gfRefreshWeeklyRecap, object: nil)
            let wantsLogging = settings.wantsLoggingReminder
            let hour = settings.loggingReminderHour
            let wantsCheckin = settings.wantsCheckinReminder
            let adaptive = settings.adaptiveModeEnabled
            Task {
                await NotificationScheduler.applyCurrentSettings(
                    wantsLoggingReminder: wantsLogging,
                    loggingHour: hour,
                    wantsCheckinReminder: wantsCheckin,
                    adaptiveModeEnabled: adaptive
                )
            }
        }
        resultMessage = ResultMessage(
            title: "Backup wiederhergestellt",
            message: "\(backup.logEntries.count.formatted()) Einträge und \(backup.weights.count.formatted()) Gewichte sind wieder da."
        )
    }
}

private struct BackupShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
