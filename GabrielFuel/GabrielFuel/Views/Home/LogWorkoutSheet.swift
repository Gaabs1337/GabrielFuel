import SwiftUI
import SwiftData
import HealthKit

/// Manual workout entry. User picks activity type, duration, and gets an estimated
/// calorie burn. Writes an HKWorkout to HealthKit (the source of truth — no SwiftData
/// copy). Warns if a similar workout already exists at the chosen time.
struct LogWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var workoutService: WorkoutService
    @Query private var weighings: [WeightEntry]
    let date: Date

    @State private var selectedTypeIndex: Int = 0
    @State private var startTime: Date = Date()
    @State private var durationMinutes: Int = 30
    @State private var manualKcal: Double = 0
    @State private var useManualKcal: Bool = false
    @State private var conflictDetected: Bool = false
    @State private var showConflictAlert: Bool = false
    @State private var showTypePicker: Bool = false
    @State private var isSaving: Bool = false
    @State private var saveErrorMessage: String?

    private var types: [(HKWorkoutActivityType, String, Double)] {
        WorkoutService.manualEntryTypes
    }

    private var bodyweightKg: Double {
        weighings.sorted { $0.date > $1.date }.first?.weight ?? 75
    }

    /// kcal estimate for current selection. Adjusts MET-based default for actual bodyweight.
    private var estimatedKcal: Double {
        let (_, _, defaultKcalPerMin) = types[selectedTypeIndex]
        // The defaults are for 75kg; rescale for actual bodyweight
        let scaledKcalPerMin = defaultKcalPerMin * (bodyweightKg / 75.0)
        return scaledKcalPerMin * Double(durationMinutes)
    }

    private var finalKcal: Double {
        useManualKcal ? manualKcal : estimatedKcal
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Aktivität") {
                    Button {
                        showTypePicker = true
                    } label: {
                        HStack {
                            Text("Typ")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text(types[selectedTypeIndex].1)
                                .font(.appBody)
                                .foregroundStyle(Color.textSecondary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Section("Zeit") {
                    DatePicker("Start", selection: $startTime, displayedComponents: [.hourAndMinute])
                    Stepper(value: $durationMinutes, in: 5...600, step: 5) {
                        Text("\(durationMinutes) Minuten").monospacedDigit()
                    }
                }
                Section("Kalorien") {
                    HStack {
                        Text("Geschätzt")
                        Spacer()
                        Text(Energy.text(estimatedKcal))
                            .foregroundStyle(Color.textSecondary)
                            .monospacedDigit()
                    }
                    Toggle("Manuell anpassen", isOn: $useManualKcal)
                    if useManualKcal {
                        HStack {
                            TextField(Energy.unit, value: Energy.field($manualKcal), format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                            Text(Energy.unit).foregroundStyle(Color.textSecondary)
                        }
                    }
                    Text("Schätzung basiert auf MET-Tabelle und deinem Gewicht (\(String(german: "%.0f", bodyweightKg)) kg). Ungenau ±20%, sieh's als Orientierung.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .themedForm()
            .navigationTitle("Workout")
            .navigationBarTitleDisplayMode(.inline)
            .decimalKeyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        Task { await attemptSave() }
                    }
                    .disabled(isSaving || finalKcal <= 0)
                }
            }
            .sheet(isPresented: $showConflictAlert) {
                ConfirmSheet(
                    title: "Bereits ein Workout zu dieser Zeit",
                    message: "Apple Health hat bereits ein überlappendes Workout. Doppelt erfassen kann zu doppelten Kalorien führen — nur fortfahren, wenn du sicher bist.",
                    actions: [
                        .init(label: "Trotzdem speichern", role: .primary) {
                            Task { await save() }
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
            .sheet(isPresented: $showTypePicker) {
                SelectionSheet(
                    overline: "AKTIVITÄT",
                    title: "Typ wählen",
                    options: Array(0..<types.count).map { ($0, types[$0].1) },
                    selected: $selectedTypeIndex
                )
                .presentationDetents([.height(560)])
                .presentationDragIndicator(.hidden)
            }
            .alert("Speichern fehlgeschlagen", isPresented: Binding(
                get: { saveErrorMessage != nil },
                set: { if !$0 { saveErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { saveErrorMessage = nil }
            } message: {
                Text(saveErrorMessage ?? "")
            }
            .onAppear {
                // Ensure we hold write permission for BOTH the workout and its
                // active-energy sample. Users who onboarded before the energy type
                // was added still get prompted here — without it the save throws.
                Task { await workoutService.requestAuthorizationIfNeeded() }
                // Anchor the workout to the day the user is viewing. For today that's
                // "now minus duration" (a session just finished). For a past day we
                // keep the current time-of-day on that day so the HKWorkout lands on
                // the correct date — previously it always used Date() and recorded
                // the workout today regardless of which day was open.
                let cal = Calendar.current
                let now = Date()
                let base: Date
                if cal.isDateInToday(date) {
                    base = now
                } else {
                    let day = cal.dateComponents([.year, .month, .day], from: date)
                    let time = cal.dateComponents([.hour, .minute], from: now)
                    var merged = DateComponents()
                    merged.year = day.year; merged.month = day.month; merged.day = day.day
                    merged.hour = time.hour; merged.minute = time.minute
                    base = cal.date(from: merged) ?? date
                }
                let dayStart = cal.startOfDay(for: date)
                startTime = max(dayStart, base.addingTimeInterval(-Double(durationMinutes * 60)))
                manualKcal = estimatedKcal.rounded()
            }
            .onChange(of: selectedTypeIndex) { _, _ in
                if !useManualKcal { manualKcal = estimatedKcal.rounded() }
            }
            .onChange(of: durationMinutes) { _, _ in
                if !useManualKcal { manualKcal = estimatedKcal.rounded() }
            }
        }
    }

    /// Combines the viewed calendar `date` with the user-chosen hour/minute so a
    /// workout started shortly after midnight can never slip onto the previous day.
    private var anchoredStartTime: Date {
        let cal = Calendar.current
        let day = cal.dateComponents([.year, .month, .day], from: date)
        let time = cal.dateComponents([.hour, .minute], from: startTime)
        var merged = DateComponents()
        merged.year = day.year
        merged.month = day.month
        merged.day = day.day
        merged.hour = time.hour
        merged.minute = time.minute
        return cal.date(from: merged) ?? startTime
    }

    private func attemptSave() async {
        isSaving = true
        let conflict = await workoutService.hasOverlappingWorkout(
            start: anchoredStartTime, durationMinutes: durationMinutes
        )
        if conflict {
            isSaving = false
            showConflictAlert = true
        } else {
            await save()
        }
    }

    private func save() async {
        isSaving = true
        let (activityType, _, _) = types[selectedTypeIndex]
        do {
            try await workoutService.saveManualWorkout(
                activityType: activityType,
                start: anchoredStartTime,
                durationMinutes: durationMinutes,
                kcal: finalKcal
            )
            await MainActor.run {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                dismiss()
            }
        } catch {
            await MainActor.run {
                isSaving = false
                saveErrorMessage = "Workout konnte nicht in Apple Health gespeichert werden. Prüfe unter Einstellungen > Datenschutz > Health, ob GabrielFuel Schreibrechte für 'Workouts' und 'Aktive Energie' hat.\n\n(\(error.localizedDescription))"
            }
        }
    }
}
