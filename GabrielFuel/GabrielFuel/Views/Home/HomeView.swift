import SwiftUI
import SwiftData

// MARK: - Date Navigation Row

struct DateNavigationRow: View {
    let date: Date
    let isToday: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onToday: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPrevious) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.textPrimary.opacity(0.45))
                    .frame(width: 38, height: 38)
                    .background(Color.bgTertiary)
                    .clipShape(Circle())
            }

            Spacer()

            Button(action: onToday) {
                VStack(spacing: 2) {
                    Text(date, format: .dateTime.weekday(.wide))
                        .font(.appCaption)
                        .foregroundStyle(Color.textPrimary.opacity(0.55))
                    Text(date, format: .dateTime.day().month(.wide))
                        .font(.appHeadline)
                        .foregroundStyle(isToday ? Color.textPrimary : Color.seaGlass)
                }
            }

            Spacer()

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.textPrimary.opacity(isToday ? 0.15 : 0.45))
                    .frame(width: 38, height: 38)
                    .background(Color.bgTertiary.opacity(isToday ? 0.5 : 1.0))
                    .clipShape(Circle())
            }
            .disabled(isToday)
        }
    }
}

// MARK: - Empty Day Prompt

struct EmptyDayPrompt: View {
    let onAdd: () -> Void
    @State private var appear = false

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.seaGlass.opacity(0.06))
                    .frame(width: 110, height: 110)
                Circle()
                    .fill(Color.seaGlassDim)
                    .frame(width: 80, height: 80)
                Image(systemName: "fork.knife")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Color.seaGlass.opacity(0.55))
            }
            .scaleEffect(appear ? 1 : 0.7)
            .opacity(appear ? 1 : 0)

            VStack(spacing: 6) {
                Text("Noch nichts geloggt")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary.opacity(0.7))
                Text("Tippe auf den Button — oder direkt\nauf eine Mahlzeit weiter unten.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 8)

            Button(action: onAdd) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("Erste Mahlzeit eintragen")
                        .font(.appBody.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(Color.seaGlass)
                .clipShape(Capsule())
                .shadow(color: Color.seaGlass.opacity(0.35), radius: 8, y: 4)
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.05)) {
                appear = true
            }
        }
        .onDisappear { appear = false }
    }
}

// MARK: - Undo Toast

struct UndoDeleteToast: View {
    let name: String
    let onUndo: () -> Void
    @State private var progress: Double = 1.0

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.appBody.weight(.semibold))
                .foregroundStyle(Color.textSecondary)

            Text("\"\(name)\" gelöscht")
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)

            Spacer()

            Button(action: onUndo) {
                Text("Rückgängig")
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.themeBorder, lineWidth: 1)
            }
        )
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .onAppear {
            withAnimation(.linear(duration: 4.0)) {
                progress = 0
            }
        }
    }
}

// MARK: - Confidence Gate Card

/// Quiet "gathering data" state shown on Home when adaptive mode is active,
/// it's check-in day, but `AdaptiveAlgorithmService.confidenceGate` refused
/// the suggestion. Sage-olive tint (snack pair) — explicitly NOT a warning,
/// just an honest "we need more signal" message.
private struct ConfidenceGateCard: View {
    let missingWeighings: Int
    let missingLogDays: Int

    var body: some View {
        let tint = MealType.snack.pair.bg
        VStack(alignment: .leading, spacing: 8) {
            Text("WOCHEN-CHECK-IN")
                .font(.appPill).tracking(1.5)
                .foregroundStyle(Color.seaGlass)
            Text("Daten reichen diese Woche nicht")
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)
            Text(detailText)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.16), tint.opacity(0.08)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }

    private var detailText: String {
        var parts: [String] = []
        if missingWeighings > 0 {
            parts.append("\(missingWeighings) Wiegung\(missingWeighings == 1 ? "" : "en") fehlt noch")
        }
        if missingLogDays > 0 {
            parts.append("\(missingLogDays) Log-Tag\(missingLogDays == 1 ? "" : "e") fehlen")
        }
        return parts.isEmpty ? "Wir warten auf mehr Daten." : parts.joined(separator: " · ")
    }
}

// MARK: - No Goal Banner

struct NoGoalBanner: View {
    let onTapSettings: () -> Void

    var body: some View {
        Button(action: onTapSettings) {
            HStack(spacing: 10) {
                Image(systemName: "target")
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
                Text("Kein Tagesziel gesetzt")
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("Einstellungen →")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.seaGlassDim)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.seaGlass.opacity(0.2), lineWidth: 1)
            )
        }
    }
}

// MARK: - Home View

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var entries: [LogEntry]
    @Query private var settings: [UserSettings]
    @Query private var allWeighings: [WeightEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var allCheckins: [WeeklyCheckin]
    @State private var viewModel = HomeViewModel()
    @State private var showAddFood: Bool = false
    @State private var selectedMealType: MealType = .breakfast
    @State private var pendingDeleteEntry: LogEntry? = nil
    @State private var editingEntry: LogEntry? = nil
    @State private var deleteTask: Task<Void, Never>? = nil
    @State private var showSettings = false

    private var currentSettings: UserSettings { settings.first ?? UserSettings() }
    private var hasGoal: Bool { currentSettings.dailyCalorieGoal > 0 }

    /// Show the check-in card on the most recent Sunday OR later if no checkin row
    /// exists yet for that Sunday. Hides once the user has acted on it.
    private var shouldShowCheckinCard: Bool {
        guard currentSettings.adaptiveModeEnabled else { return false }
        let calendar = Calendar.current
        let today = Date()
        let weekday = calendar.component(.weekday, from: today)
        // Calendar.weekday: 1=Sun, 2=Mon, ..., 7=Sat → days back to most recent Sunday
        let daysBack = weekday - 1
        guard let mostRecentSunday = calendar.date(byAdding: .day, value: -daysBack, to: today) else {
            return false
        }
        let sundayDay = calendar.startOfDay(for: mostRecentSunday)
        return !allCheckins.contains { $0.date == sundayDay }
    }

    private var targetReached: Bool {
        guard currentSettings.adaptiveModeEnabled,
              let target = currentSettings.targetWeightKg,
              let mode = currentSettings.goalMode,
              // Require an actual trend value — without ≥5 weighings TrendWeightCalculator
              // returns empty and we'd otherwise default to 0 and fire a false positive.
              let trend = TrendWeightCalculator.computeTrend(weighings: allWeighings).last?.trend
        else { return false }
        switch mode {
        case .cut: return trend <= target
        case .bulk: return trend >= target
        case .maintain: return false
        }
    }

    private var dayEntries: [LogEntry] {
        entries.filter {
            DateHelper.isSameDay($0.date, viewModel.selectedDate)
            && $0.id != pendingDeleteEntry?.id
        }
    }

    /// Localized German label for the selected date: "Heute" / "Gestern" /
    /// "Morgen" for nearby days; otherwise short weekday + day + month
    /// (e.g. "Mi, 13. Mai").
    private static let germanShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EE, d. MMM"
        return f
    }()

    private var headerDateString: String {
        let calendar = Calendar.current
        let date = viewModel.selectedDate
        if calendar.isDateInToday(date) { return "Heute" }
        if calendar.isDateInYesterday(date) { return "Gestern" }
        if calendar.isDateInTomorrow(date) { return "Morgen" }
        return Self.germanShortFormatter.string(from: date)
    }

    private func handleDelete(_ entry: LogEntry) {
        // Commit any previously pending delete immediately
        if let prev = pendingDeleteEntry, prev.id != entry.id {
            commitDelete(prev)
        }
        deleteTask?.cancel()
        pendingDeleteEntry = entry
        viewModel.triggerImpactHaptic()
        deleteTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if let e = pendingDeleteEntry {
                    commitDelete(e)
                    pendingDeleteEntry = nil
                }
            }
        }
    }

    /// Removes the entry from SwiftData and (if HK sync is on) the matching HealthKit samples.
    private func commitDelete(_ entry: LogEntry) {
        let entryId = entry.id
        let syncEnabled = currentSettings.healthKitSyncEnabled
        modelContext.delete(entry)
        if syncEnabled {
            Task {
                await healthKitService.deleteLogEntrySamples(externalId: entryId)
            }
        }
    }

    private func undoDelete() {
        deleteTask?.cancel()
        deleteTask = nil
        pendingDeleteEntry = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // ── Hero section ──
                    // No gradient backdrop: the CalorieRingHero already carries
                    // a seaGlass shadow that provides visual weight, so an
                    // additional teal-tint background would double the brand
                    // statement and feel cluttered.
                    VStack(spacing: 14) {
                        DateNavigationRow(
                            date: viewModel.selectedDate,
                            isToday: viewModel.isToday(),
                            onPrevious: viewModel.previousDay,
                            onNext: viewModel.nextDay,
                            onToday: viewModel.goToToday
                        )

                        VStack(spacing: 4) {
                            Text("TAGESÜBERSICHT")
                                .font(.appPill).tracking(1.5)
                                .foregroundStyle(Color.seaGlass)
                            Text(headerDateString)
                                .font(.appHero)
                                .foregroundStyle(Color.textPrimary)
                        }

                        CalorieRingHero(
                            calories: Int(viewModel.totalCalories(from: dayEntries)),
                            goal: Int(currentSettings.dailyCalorieGoal)
                        )

                        MacroStatStrip(
                            proteinG: Int(viewModel.totalProtein(from: dayEntries)),
                            carbsG:   Int(viewModel.totalCarbs(from: dayEntries)),
                            fatG:     Int(viewModel.totalFat(from: dayEntries))
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                    // ── Content cards ──
                    VStack(spacing: 12) {
                        if !hasGoal {
                            NoGoalBanner {
                                showSettings = true
                            }
                        }

                        if dayEntries.isEmpty {
                            EmptyDayPrompt {
                                selectedMealType = .breakfast
                                showAddFood = true
                            }
                        } else {
                            MacroBarView(
                                entries: dayEntries,
                                proteinGoal: currentSettings.proteinGoal,
                                carbsGoal: currentSettings.carbsGoal,
                                fatGoal: currentSettings.fatGoal
                            )
                        }

                        WorkoutSummaryCard(date: viewModel.selectedDate)

                        WaterCard(date: viewModel.selectedDate)

                        // Phase 2: Adaptive cards appear BEFORE meal slots so they stay visible
                        // without scrolling. Order: target-reached celebration > weekly check-in
                        // (call to action) > forecast (passive info) > meal slots (logging UI).
                        if targetReached {
                            TargetReachedCard(settings: currentSettings)
                        }

                        if currentSettings.adaptiveModeEnabled {
                            if shouldShowCheckinCard {
                                let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
                                    weighings: allWeighings,
                                    logs: entries,
                                    currentTarget: currentSettings.dailyCalorieGoal,
                                    goalRateKgPerWeek: currentSettings.weeklyRateKg ?? 0,
                                    mode: currentSettings.goalMode ?? .maintain
                                )
                                if suggestion.suggestedTarget != nil {
                                    WeeklyCheckinCardV2(settings: currentSettings, suggestion: suggestion)
                                } else {
                                    // Confidence gate failed — quiet "gathering data" state.
                                    // Thresholds 4 weighings / 5 log days come from
                                    // AdaptiveAlgorithmService.confidenceGate.
                                    ConfidenceGateCard(
                                        missingWeighings: max(0, 4 - suggestion.dataSnapshot.weighingsCount7d),
                                        missingLogDays: max(0, 5 - suggestion.dataSnapshot.logDaysCount7d)
                                    )
                                }
                            }

                            ForecastCardV2(settings: currentSettings)
                        }

                        ForEach(MealType.allCases, id: \.self) { mealType in
                            MealSlotView(
                                mealType: mealType,
                                entries: viewModel.entries(for: mealType, from: dayEntries),
                                useKJ: currentSettings.useKilojoules,
                                onAdd: {
                                    selectedMealType = mealType
                                    showAddFood = true
                                },
                                onDelete: { entry in
                                    handleDelete(entry)
                                },
                                onEdit: { entry in
                                    editingEntry = entry
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("")
            .toolbar(.hidden, for: .navigationBar)
            .gesture(
                DragGesture(minimumDistance: 50)
                    .onEnded { value in
                        if value.translation.width < 0 && !viewModel.isToday() {
                            viewModel.nextDay()
                        } else if value.translation.width > 0 {
                            viewModel.previousDay()
                        }
                    }
            )
            .overlay(alignment: .bottom) {
                if let entry = pendingDeleteEntry {
                    UndoDeleteToast(name: entry.foodName) {
                        undoDelete()
                    }
                    .padding(.bottom, 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: pendingDeleteEntry?.id)
            .sheet(isPresented: $showAddFood) {
                AddFoodSheet(mealType: selectedMealType, date: viewModel.selectedDate)
            }
            .sheet(item: $editingEntry) { entry in
                EditLogEntrySheet(entry: entry)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}
