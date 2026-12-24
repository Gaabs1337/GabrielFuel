import SwiftUI
import Charts

// MARK: - Shared formatting

enum FastingFormat {
    /// "14:05" for hours:minutes, used on rings and cards.
    static func clock(_ interval: TimeInterval) -> String {
        let minutes = Int(max(0, interval) / 60)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// "15 h 20 min" for summaries.
    static func long(_ interval: TimeInterval) -> String {
        let minutes = Int(max(0, interval) / 60)
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "heute 20:15", "gestern 20:15" or "Mo. 20:15".
    static func dayTime(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "heute \(time(date))" }
        if cal.isDateInYesterday(date) { return "gestern \(time(date))" }
        if cal.isDateInTomorrow(date) { return "morgen \(time(date))" }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

// MARK: - Ring

/// Progress ring for a fast: orange while fasting, seaGlass with glow once the
/// goal is reached, with tick marks where the typical body phases begin.
struct FastingRing: View {
    let progress: Double
    let goalHours: Double
    var lineWidth: CGFloat = 12
    var showsPhaseMarks = true

    private var reached: Bool { progress >= 1 }
    private var colors: [Color] {
        reached ? [Color.seaGlass.opacity(0.75), Color.seaGlass] : [Color.orange.opacity(0.7), Color.orange]
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.textTertiary.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.001), 1))
                .stroke(
                    AngularGradient(colors: colors, center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * min(progress, 1))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: (reached ? Color.seaGlass : Color.orange).opacity(0.55), radius: reached ? 10 : 5)
                .animation(.spring(response: 0.6, dampingFraction: 0.85), value: progress)

            if showsPhaseMarks && goalHours > 0 {
                GeometryReader { geo in
                    let radius = min(geo.size.width, geo.size.height) / 2
                    ForEach(FastingPhase.all.dropFirst().filter { $0.startHour < goalHours }) { phase in
                        let angle = Angle.degrees(360 * phase.startHour / goalHours - 90)
                        Circle()
                            .fill(progress * goalHours >= phase.startHour ? Color.white : Color.textTertiary.opacity(0.6))
                            .frame(width: lineWidth * 0.36, height: lineWidth * 0.36)
                            .position(
                                x: geo.size.width / 2 + cos(angle.radians) * radius,
                                y: geo.size.height / 2 + sin(angle.radians) * radius
                            )
                    }
                }
            }
        }
    }
}

// MARK: - Home card

/// Intervallfasten on Home: one compact row when idle, a live ring with phase
/// and goal time while fasting, and a short summary after a fast ended by eating.
struct FastingHomeCard: View {
    /// Time of the last real meal, offered as "start from last meal".
    let lastMealAt: Date?
    @State private var store = FastingStore.shared
    @State private var showSheet = false

    var body: some View {
        Group {
            if let session = store.active {
                activeCard(session)
            } else if let ended = store.justEnded {
                endedCard(ended)
            } else {
                idleCard
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(
                            store.active != nil ? Color.orange.opacity(0.35) : Color.hairline,
                            lineWidth: store.active != nil ? 1 : 0.5
                        )
                )
                .shadow(color: Color.liftShadow, radius: 10, x: 0, y: 3)
        )
        .contentShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        .onTapGesture { showSheet = true }
        .sheet(isPresented: $showSheet) {
            FastingSheet(lastMealAt: lastMealAt)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.active)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fasting.card")
    }

    private var idleCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "timer")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.bgTertiary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Intervallfasten")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                if let lastMealAt, Date().timeIntervalSince(lastMealAt) < 8 * 3600 {
                    Button {
                        store.start(at: lastMealAt)
                    } label: {
                        Text("Ab \(FastingFormat.time(lastMealAt)) starten")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.seaGlassOnTint)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fasten ab letzter Mahlzeit um \(FastingFormat.time(lastMealAt)) starten")
                    .accessibilityIdentifier("fasting.startFromMeal")
                } else {
                    Text("\(store.plan.label) · \(store.plan.subtitle)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button {
                store.start()
            } label: {
                Text("Starten")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.bgTertiary))
                    .overlay(Capsule().strokeBorder(Color.hairline, lineWidth: 0.5))
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.95))
            .accessibilityIdentifier("fasting.start")
        }
    }

    private func activeCard(_ session: FastingSession) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let progress = session.progress(at: now)
            let phase = FastingPhase.current(hours: session.hours(at: now))
            HStack(spacing: 14) {
                ZStack {
                    FastingRing(progress: progress, goalHours: session.goalHours, lineWidth: 7, showsPhaseMarks: false)
                    Text(phase.emoji).font(.system(size: 20))
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(FastingFormat.clock(session.elapsed(at: now)))
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.textPrimary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("h gefastet")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                    Text(progress >= 1
                         ? "Ziel erreicht 🎉 · \(phase.title)"
                         : "\(phase.title) · Ziel \(FastingFormat.time(session.goalEnd))")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(progress >= 1 ? Color.seaGlass : Color.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 6)
                Button {
                    store.end()
                } label: {
                    Text("Beenden")
                        .font(.appCaption.weight(.bold))
                        .foregroundStyle(progress >= 1 ? Color.bgPrimary : Color.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Capsule().fill(progress >= 1 ? Color.seaGlass : Color.bgTertiary))
                }
                .buttonStyle(PremiumPressStyle())
                .accessibilityIdentifier("fasting.end")
            }
        }
    }

    private func endedCard(_ session: FastingSession) -> some View {
        HStack(spacing: 12) {
            Text(session.reachedGoal ? "🏆" : "✅")
                .font(.system(size: 22))
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.seaGlass.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(FastingFormat.long(session.elapsed())) gefastet")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Text(session.reachedGoal ? "Ziel erreicht · mit deiner Mahlzeit beendet" : "Mit deiner Mahlzeit beendet")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 8)
            Button {
                store.dismissJustEnded()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.textTertiary)
                    .minimumTapArea(visualSize: 20)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ausblenden")
        }
        .accessibilityIdentifier("fasting.ended")
    }
}

// MARK: - Detail sheet

struct FastingSheet: View {
    let lastMealAt: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var store = FastingStore.shared
    @State private var confirmCancel = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    hero
                    if let session = store.active { phaseCard(session) }
                    planPicker
                    if let session = store.active { timesCard(session) }
                    statsCard
                    if !store.history.isEmpty { historyChart; historyList }
                    Text("Phasen sind Richtwerte und verlaufen individuell verschieden. Bei Diabetes, Schwangerschaft, Untergewicht oder Essstörungen Fasten bitte vorher ärztlich abklären.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomButton }
            .background(Color.bgPrimary)
            .navigationTitle("Intervallfasten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
                if store.active != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Fasten verwerfen", role: .destructive) { confirmCancel = true }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .confirmationDialog("Fasten verwerfen?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { store.cancel() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Das laufende Fasten wird nicht gespeichert.")
            }
        }
        .presentationDragIndicator(.visible)
    }

    // Hero ring with the live clock.
    private var hero: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let session = store.active
            let progress = session?.progress(at: now) ?? 0
            ZStack {
                FastingRing(progress: progress, goalHours: session?.goalHours ?? Double(store.plan.hours), lineWidth: 18)
                VStack(spacing: 4) {
                    if let session {
                        Text(progress >= 1 ? "ZIEL ERREICHT" : "GEFASTET")
                            .font(.appPill).tracking(1.2)
                            .foregroundStyle(progress >= 1 ? Color.seaGlass : Color.orange)
                        Text(Self.longClock(session.elapsed(at: now)))
                            .font(.system(size: 42, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.textPrimary)
                            .monospacedDigit()
                        Text(progress >= 1
                             ? "+\(FastingFormat.clock(now.timeIntervalSince(session.goalEnd))) h über Ziel"
                             : "noch \(FastingFormat.clock(session.goalEnd.timeIntervalSince(now))) h")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    } else {
                        Text("⏱️").font(.system(size: 40))
                        Text(store.plan.label)
                            .font(.system(size: 38, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.textPrimary)
                        Text("\(store.plan.hours) h fasten · \(24 - store.plan.hours) h essen")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
            .frame(width: 250, height: 250)
            .padding(.top, 6)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("fasting.hero")
        }
    }

    private static func longClock(_ interval: TimeInterval) -> String {
        let seconds = Int(max(0, interval))
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    private func phaseCard(_ session: FastingSession) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let hours = session.hours(at: context.date)
            let phase = FastingPhase.current(hours: hours)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Text(phase.emoji)
                        .font(.system(size: 26))
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Color.orange.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(phase.title).font(.appHeadline).foregroundStyle(Color.textPrimary)
                        Text(phase.detail).font(.appCaption).foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Phase timeline.
                HStack(spacing: 4) {
                    ForEach(FastingPhase.all) { item in
                        let reached = hours >= item.startHour
                        VStack(spacing: 4) {
                            Text(item.emoji)
                                .font(.system(size: 16))
                                .opacity(reached ? 1 : 0.35)
                            Capsule()
                                .fill(reached ? Color.orange : Color.textTertiary.opacity(0.25))
                                .frame(height: 4)
                            Text("\(Int(item.startHour)) h")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(reached ? Color.textSecondary : Color.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if let next = FastingPhase.next(after: hours) {
                    Text("Als Nächstes: \(next.emoji) \(next.title) in \(FastingFormat.long((next.startHour - hours) * 3600))")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.orange)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .premiumCard()
        }
    }

    private var planPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PLAN").font(.appPill).tracking(1.1).foregroundStyle(Color.textTertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FastingPlan.presets) { plan in
                        let selected = plan == store.plan
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                store.updateActiveGoal(hours: plan.hours)
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Text(plan.label)
                                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                                Text(plan.subtitle)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? Color.textPrimary : Color.textSecondary)
                            .frame(width: 96, height: 58)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(selected ? Color.orange.opacity(0.16) : Color.bgTertiary)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(selected ? Color.orange : .clear, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(PremiumPressStyle())
                        .accessibilityIdentifier("fasting.plan.\(plan.hours)")
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: store.plan)
    }

    private func timesCard(_ session: FastingSession) -> some View {
        VStack(spacing: 0) {
            HStack {
                Label("Gestartet", systemImage: "play.circle.fill")
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                DatePicker(
                    "",
                    selection: Binding(get: { session.start }, set: { store.updateActiveStart($0) }),
                    in: Date().addingTimeInterval(-48 * 3600)...Date(),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .accessibilityIdentifier("fasting.startPicker")
            }
            .padding(.vertical, 6)
            Divider().overlay(Color.themeBorder.opacity(0.3))
            HStack {
                Label("Ziel", systemImage: "flag.checkered")
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text(FastingFormat.dayTime(session.goalEnd))
                    .font(.appNumericSm)
                    .foregroundStyle(Color.textSecondary)
            }
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .premiumCard()
    }

    private var statsCard: some View {
        HStack(spacing: 0) {
            stat(value: "\(store.streak())", label: "Serie 🔥")
            stat(value: store.averageHours.map { String(german: "%.1f h", $0) } ?? "–", label: "Ø Dauer")
            stat(value: store.goalRate.map { "\(Int(($0 * 100).rounded())) %" } ?? "–", label: "Ziel erreicht")
            stat(value: store.longestHours.map { String(german: "%.1f h", $0) } ?? "–", label: "Längstes")
        }
        .padding(.vertical, 14)
        .premiumCard()
    }

    private func stat(value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var historyChart: some View {
        let recent = Array(store.recent(14).reversed())
        return VStack(alignment: .leading, spacing: 10) {
            Text("LETZTE FASTEN").font(.appPill).tracking(1.1).foregroundStyle(Color.textTertiary)
            Chart {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, session in
                    BarMark(
                        x: .value("Fasten", index),
                        y: .value("Stunden", session.hours())
                    )
                    .foregroundStyle(session.reachedGoal ? Color.seaGlass : Color.orange.opacity(0.7))
                    .cornerRadius(4)
                }
                RuleMark(y: .value("Ziel", Double(store.plan.hours)))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.textTertiary)
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                    AxisGridLine().foregroundStyle(Color.themeBorder.opacity(0.3))
                    AxisValueLabel()
                }
            }
            .frame(height: 120)
        }
        .padding(16)
        .premiumCard()
    }

    private var historyList: some View {
        VStack(spacing: 0) {
            ForEach(store.recent(10)) { session in
                HStack(spacing: 10) {
                    Image(systemName: session.reachedGoal ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(session.reachedGoal ? Color.seaGlass : Color.textTertiary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(FastingFormat.long(session.elapsed()))
                            .font(.appBody.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text("\(FastingFormat.dayTime(session.start)) – \(session.end.map(FastingFormat.time) ?? "")")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                    Spacer()
                    Text("Ziel \(Int(session.goalHours)) h")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.vertical, 10)
                .contextMenu {
                    Button("Löschen", role: .destructive) { store.delete(session) }
                }
                if session.id != store.recent(10).last?.id {
                    Divider().overlay(Color.themeBorder.opacity(0.25))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .premiumCard()
    }

    @ViewBuilder
    private var bottomButton: some View {
        VStack(spacing: 8) {
            if store.active != nil {
                bigButton(title: "Fasten beenden", icon: "stop.fill", tint: Color.seaGlass) { store.end() }
                    .accessibilityIdentifier("fasting.sheetEnd")
            } else {
                bigButton(title: "Fasten starten", icon: "play.fill", tint: Color.orange) { store.start() }
                    .accessibilityIdentifier("fasting.sheetStart")
                if let lastMealAt, Date().timeIntervalSince(lastMealAt) < 12 * 3600 {
                    Button("Ab letzter Mahlzeit (\(FastingFormat.dayTime(lastMealAt))) starten") {
                        store.start(at: lastMealAt)
                    }
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.orange)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.bgPrimary, ignoresSafeAreaEdges: .bottom)
    }

    private func bigButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.appHeadline)
                .foregroundStyle(Color.bgPrimary)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(tint))
                .shadow(color: tint.opacity(0.45), radius: 14, y: 6)
        }
        .buttonStyle(PremiumPressStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: store.active)
    }
}
