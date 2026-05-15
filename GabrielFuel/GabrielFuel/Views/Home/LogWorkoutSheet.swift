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
    @State private var isSaving: Bool = false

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
                    Picker("Typ", selection: $selectedTypeIndex) {
                        ForEach(0..<types.count, id: \.self) { i in
                            Text(types[i].1).tag(i)
                        }
                    }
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
                        Text("\(Int(estimatedKcal)) kcal")
                            .foregroundStyle(Color.textSecondary)
                            .monospacedDigit()
                    }
                    Toggle("Manuell anpassen", isOn: $useManualKcal)
                    if useManualKcal {
                        HStack {
                            TextField("kcal", value: $manualKcal, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                            Text("kcal").foregroundStyle(Color.textSecondary)
                        }
                    }
                    Text("Schätzung basiert auf MET-Tabelle und deinem Gewicht (\(String(format: "%.0f", bodyweightKg)) kg). Ungenau ±20%, sieh's als Orientierung.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .navigationTitle("Workout erfassen")
            .navigationBarTitleDisplayMode(.inline)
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
            .alert("Bereits ein Workout zu dieser Zeit", isPresented: $showConflictAlert) {
                Button("Trotzdem speichern") {
                    Task { await save() }
                }
                Button("Abbrechen", role: .cancel) { }
            } message: {
                Text("Apple Health hat bereits ein überlappendes Workout. Doppelt erfassen kann zu doppelten Kalorien führen — nur fortfahren, wenn du sicher bist.")
            }
            .onAppear {
                // Default start time to "now minus duration" so it represents a workout
                // the user just finished
                startTime = Date().addingTimeInterval(-Double(durationMinutes * 60))
                manualKcal = estimatedKcal
            }
            .onChange(of: selectedTypeIndex) { _, _ in
                if !useManualKcal { manualKcal = estimatedKcal }
            }
            .onChange(of: durationMinutes) { _, _ in
                if !useManualKcal { manualKcal = estimatedKcal }
            }
        }
    }

    private func attemptSave() async {
        isSaving = true
        let conflict = await workoutService.hasOverlappingWorkout(
            start: startTime, durationMinutes: durationMinutes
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
                start: startTime,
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
                // For v1 we just log; toast notification is Phase 3 polish
                print("Workout save failed: \(error)")
            }
        }
    }
}
