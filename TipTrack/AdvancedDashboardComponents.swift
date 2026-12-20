import SwiftData
import SwiftUI
import TipKit

struct DashboardGreeting: View {
    let jobs: [Job]
    let shifts: [Shift]
    /// Every shift, for personal bests, which don't follow the job filter.
    var allShifts: [Shift] = []
    let showsGreeting: Bool
    @State private var showsInsights = false
    @State private var insightsSection: InsightsSection?
    /// The rotating line under the headline; nil falls back to hours and the weekly comparison.
    @State private var insight: DashboardInsight?
    @AppStorage("dashboardInsight.lastID") private var lastInsightID = ""
    @Environment(\.scenePhase) private var scenePhase
    private let insightsTip = InsightsTip()
    @State private var iconSpin = 0.0
    @State private var isOpeningInsights = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let iconSize: CGFloat = 48
    @AppStorage("insightsDiscoveryCount") private var insightsDiscoveryCount = 0
    @AppStorage(FeatureKeys.alwaysShowInsightsLabel) private var alwaysShowInsightsLabel = false
    @Bindable private var schedule = ScheduleStore.shared
    @AppStorage(FeatureKeys.headlineMetric) private var storedMetric = DashboardHeadlineMetric.today.rawValue

    private struct RefreshKey: Equatable {
        var phase: ScenePhase
        var shownCount: Int
        var allCount: Int
        var shownTotal: Double
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    private var tonight: ScheduledShift? {
        schedule.events.first {
            $0.end > Date() && Calendar.current.isDateInToday($0.start)
        }
    }

    private var weekInterval: DateInterval? {
        Calendar.preferredWeek.dateInterval(of: .weekOfYear, for: Date())
    }

    private var currentWeekShifts: [Shift] {
        guard let weekInterval else { return [] }
        return shifts.filter { $0.date >= weekInterval.start && $0.date < weekInterval.end }
    }

    private var previousWeekShifts: [Shift] {
        guard let weekInterval,
              let previousStart = Calendar.preferredWeek.date(byAdding: .weekOfYear, value: -1, to: weekInterval.start),
              let previousEnd = Calendar.preferredWeek.date(byAdding: .weekOfYear, value: -1, to: weekInterval.end) else {
            return []
        }
        return shifts.filter { $0.date >= previousStart && $0.date < previousEnd }
    }

    private var weeklyEarnings: Double {
        currentWeekShifts.reduce(0) { $0 + $1.totalEarnings }
    }

    private var weeklyHours: Double {
        currentWeekShifts.reduce(0) { $0 + ($1.hoursWorked ?? 0) }
    }

    private var previousWeekEarnings: Double {
        previousWeekShifts.reduce(0) { $0 + $1.totalEarnings }
    }

    private var metric: DashboardHeadlineMetric {
        DashboardHeadlineMetric(rawValue: storedMetric) ?? .today
    }

    private var todayShifts: [Shift] {
        shifts.filter { Calendar.current.isDateInToday($0.date) }
    }

    private var todayEarnings: Double {
        todayShifts.reduce(0) { $0 + $1.totalEarnings }
    }

    /// Today's hours, or the last logged shift when nothing is logged yet today.
    private var todayDetail: String {
        if !todayShifts.isEmpty {
            let hours = todayShifts.reduce(0) { $0 + ($1.hoursWorked ?? 0) }
            let count = todayShifts.count
            return hours > 0
                ? "\(hours.formatted(.number.precision(.fractionLength(0...2)))) hours today"
                : "\(count) shift\(count == 1 ? "" : "s") today"
        }
        guard let last = shifts.filter({ $0.date < Date() }).max(by: { $0.date < $1.date }) else {
            return "No shifts logged yet"
        }
        return "Last shift \(last.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) · \(last.totalEarnings.formatted(.currency(code: "USD")))"
    }

    private var comparisonText: String {
        guard previousWeekEarnings > 0 else { return "No prior-week comparison yet" }
        let change = ((weeklyEarnings - previousWeekEarnings) / previousWeekEarnings) * 100
        return "\(abs(change).formatted(.number.precision(.fractionLength(0))))% \(change >= 0 ? "up" : "down") from last week"
    }

    var body: some View {
        HStack(alignment: .headlineCenter, spacing: 10) {
            // The whole headline block opens Insights too; the chevron says it's tappable.
            Button { openInsights(section: insight?.section) } label: {
            VStack(alignment: .leading, spacing: 5) {
                headline
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: headlineValue))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.4), value: headlineValue)
                    .alignmentGuide(.headlineCenter) { $0[VerticalAlignment.center] }
                // One real insight that rotates; the chevron says the block opens Insights.
                HStack(spacing: 3) {
                    Text(insight?.text ?? fallbackDetail)
                        .contentTransition(.opacity)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                if showsGreeting {
                    if let tonight {
                        let name = jobs.first(where: { $0.id == tonight.jobID })?.name ?? "your job"
                        Text("\(greeting) · \(name) at \(tonight.start.formatted(date: .omitted, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(greeting)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popoverTip(insightsTip, arrowEdge: .top)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens earnings insights")

            Button {
                openInsights(section: nil)
            } label: {
                VStack(spacing: 0) {
                    ZStack {
                        Image(systemName: "banknote.fill")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(Color.green.gradient)
                            .shadow(color: .green.opacity(0.18), radius: 3, y: 2)
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.mint)
                            .offset(x: 17, y: -14)
                        Image(systemName: "sparkle")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.green.opacity(0.8))
                            .offset(x: -18, y: 12)
                    }
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .rotation3DEffect(.degrees(iconSpin), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                    .contentShape(Rectangle())
                    // Hidden after a few visits, leaving just the cash icon.
                    if alwaysShowInsightsLabel || insightsDiscoveryCount < 3 {
                        HStack(spacing: 2) {
                            Text("Insights")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                    }
                }
            }
            .buttonStyle(.plain)
            // Center the icon (not icon + label) on the headline.
            .alignmentGuide(.headlineCenter) { _ in Self.iconSize / 2 }
            .accessibilityLabel("Earnings insights")
            .accessibilityHint("View your earnings trends and best shifts, jobs, and weekdays")
        }
        .padding(.horizontal, 4)
        .sheet(isPresented: $showsInsights) { EarningsInsightsView(initialSection: insightsSection) }
        // Pick a fresh line on every open, return to the app or change to the shifts shown (a new
        // shift, an edit, a job filter), then rotate while it's visible.
        .task(id: RefreshKey(phase: scenePhase, shownCount: shifts.count, allCount: allShifts.count,
                             shownTotal: shifts.reduce(0) { $0 + $1.totalEarnings })) {
            guard scenePhase == .active else { return }
            refreshInsight()
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.5)) { refreshInsight() }
            }
        }
        .onChange(of: allShifts.count, initial: true) { _, count in
            InsightsTip.loggedShifts = count
        }
        .onAppear {
            if insightsDiscoveryCount > 0 { InsightsTip.insightsOpened = true }
        }
    }

    private var fallbackDetail: String {
        metric == .today
            ? todayDetail
            : "\(weeklyHours.formatted(.number.precision(.fractionLength(0...2)))) hours · \(comparisonText)"
    }

    /// Shows a new personal best first (once), otherwise a different insight from last time.
    private func refreshInsight() {
        let now = Date()
        let calendar = Calendar.preferredWeek
        let everything = (allShifts.isEmpty ? shifts : allShifts).map(\.earningsRecord)
        let bests = EarningsInsights.personalBests(everything, now: now, calendar: calendar)
        let fresh = PersonalBestLedger.fresh(bests, shiftCount: everything.count)
        // All-jobs records would contradict a job-filtered dashboard; they wait for the unfiltered view.
        let isFiltered = !allShifts.isEmpty && shifts.count != allShifts.count
        if !isFiltered, let best = fresh.first {
            PersonalBestLedger.markShown(best)
            insight = best.insight
            lastInsightID = best.insight.id
            return
        }
        let pool = EarningsInsights.dashboardInsights(shifts.map(\.earningsRecord), now: now, calendar: calendar)
        insight = EarningsInsights.pick(pool, avoiding: lastInsightID, seed: Int.random(in: 0..<10_000))
        if let insight { lastInsightID = insight.id }
    }

    /// Flips the cash icon like a coin, holding the sheet back a beat so the spin shows
    /// (iOS sets the sheet's own speed).
    private func openInsights(section: InsightsSection?) {
        guard !isOpeningInsights else { return }
        insightsSection = section
        insightsTip.invalidate(reason: .actionPerformed)
        InsightsTip.insightsOpened = true
        insightsDiscoveryCount = min(insightsDiscoveryCount + 1, 3)
        guard !reduceMotion else {
            showsInsights = true
            return
        }
        isOpeningInsights = true
        withAnimation(.easeInOut(duration: 0.5)) { iconSpin += 360 }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            showsInsights = true
            isOpeningInsights = false
        }
    }

    /// The number in the headline, so its digits can roll when it changes.
    private var headlineValue: Double {
        switch metric {
        case .today: todayEarnings
        case .earnings: weeklyEarnings
        case .hours: weeklyHours
        case .shifts: Double(currentWeekShifts.count)
        case .hourlyAverage:
            TipTrackSiriRules.hourlyAverage(
                earningsAndHours: currentWeekShifts.map { ($0.totalEarnings, $0.hoursWorked) }) ?? 0
        }
    }

    @ViewBuilder
    private var headline: some View {
        switch metric {
        case .today:
            Text("\(todayEarnings, format: .currency(code: "USD")) earned today")
                .font(.title2.bold())
        case .earnings:
            Text("\(weeklyEarnings, format: .currency(code: "USD")) earned this week")
                .font(.title2.bold())
        case .hours:
            Text("\(weeklyHours.formatted(.number.precision(.fractionLength(0...2)))) hours this week")
                .font(.title2.bold())
        case .shifts:
            Text("\(currentWeekShifts.count) shifts this week")
                .font(.title2.bold())
        case .hourlyAverage:
            let average = TipTrackSiriRules.hourlyAverage(
                earningsAndHours: currentWeekShifts.map { ($0.totalEarnings, $0.hoursWorked) }
            ) ?? 0
            Text("\(average, format: .currency(code: "USD")) per hour")
                .font(.title2.bold())
        }
    }
}

struct SevenDayDashboardStrip: View {
    @Environment(\.tipTrackColorful) private var colorfulTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shifts: [Shift]
    let onOpenDay: (Date) -> Void
    @Query(sort: \Job.name) private var jobs: [Job]
    @Bindable private var schedule = ScheduleStore.shared
    @AppStorage(FeatureKeys.weekStart) private var weekStart = 2
    @State private var weekOffset = 0
    @State private var dragOffset: CGFloat = 0
    @State private var isPaging = false

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = weekStart
        return calendar
    }

    private var weekStartDate: Date {
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        let daysFromWeekStart = (weekday - weekStart + 7) % 7
        let currentWeekStart = calendar.date(byAdding: .day, value: -daysFromWeekStart, to: today) ?? today
        return calendar.date(byAdding: .weekOfYear, value: weekOffset, to: currentWeekStart) ?? currentWeekStart
    }

    private func days(relativeWeek: Int) -> [Date] {
        (0..<7).compactMap { dayOffset in
            calendar.date(byAdding: .day, value: dayOffset + relativeWeek * 7, to: weekStartDate)
        }
    }

    private struct DayMarks {
        var logged: Set<Date> = []
        /// Jobs with a logged or scheduled shift on each day, like the month calendar's dots.
        var jobIDs: [Date: Set<UUID>] = [:]

        func dotJobIDs(on day: Date) -> [UUID] {
            (jobIDs[day] ?? []).sorted { $0.uuidString < $1.uuidString }
        }
    }

    /// Which visible days have a logged or scheduled shift, found in one pass each
    /// instead of searching every shift for every day.
    private func dayMarks() -> DayMarks {
        let start = calendar.date(byAdding: .weekOfYear, value: -1, to: weekStartDate) ?? weekStartDate
        let end = calendar.date(byAdding: .weekOfYear, value: 2, to: weekStartDate) ?? weekStartDate
        var marks = DayMarks()
        for shift in shifts where shift.date >= start && shift.date < end {
            let day = calendar.startOfDay(for: shift.date)
            marks.logged.insert(day)
            if let jobID = shift.job?.id { marks.jobIDs[day, default: []].insert(jobID) }
        }
        for event in schedule.events where event.start >= start && event.start < end {
            marks.jobIDs[calendar.startOfDay(for: event.start), default: []].insert(event.jobID)
        }
        return marks
    }

    var body: some View {
        let marks = dayMarks()
        return weekPage(relativeWeek: 0, marks: marks)
            .hidden()
            .overlay {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        ForEach(-1...1, id: \.self) { relativeWeek in
                            weekPage(relativeWeek: relativeWeek, marks: marks)
                                .frame(width: geometry.size.width)
                                .accessibilityHidden(relativeWeek != 0)
                        }
                    }
                    .offset(x: -geometry.size.width + dragOffset)
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { value in
                                guard !isPaging,
                                      abs(value.translation.width) > abs(value.translation.height) else { return }
                                dragOffset = value.translation.width
                            }
                            .onEnded { value in
                                guard !isPaging else { return }
                                let horizontal = abs(value.translation.width) > abs(value.translation.height)
                                let shouldPage = horizontal && (abs(value.translation.width) > 50
                                    || abs(value.predictedEndTranslation.width) > geometry.size.width * 0.4)
                                guard shouldPage else {
                                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { dragOffset = 0 }
                                    return
                                }
                                let direction = value.translation.width < 0 ? 1 : -1
                                if reduceMotion {
                                    weekOffset += direction
                                    dragOffset = 0
                                } else {
                                    isPaging = true
                                    withAnimation(.snappy(duration: 0.28), completionCriteria: .removed) {
                                        dragOffset = -CGFloat(direction) * geometry.size.width
                                    } completion: {
                                        var transaction = Transaction()
                                        transaction.disablesAnimations = true
                                        withTransaction(transaction) {
                                            weekOffset += direction
                                            dragOffset = 0
                                            isPaging = false
                                        }
                                    }
                                }
                            }
                    )
                    .allowsHitTesting(!isPaging)
                }
            }
            .clipped()
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func weekPage(relativeWeek: Int, marks: DayMarks) -> some View {
        let days = days(relativeWeek: relativeWeek)
        return HStack(spacing: 5) {
            ForEach(days.indices, id: \.self) { index in
                let day = days[index]
                let dayColor = TipTrackColorPalette.rainbow[index % TipTrackColorPalette.rainbow.count]
                let logged = marks.logged.contains(calendar.startOfDay(for: day))
                let dotJobs = marks.dotJobIDs(on: calendar.startOfDay(for: day))

                Button {
                    guard !isPaging, dragOffset == 0 else { return }
                    onOpenDay(day)
                } label: {
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.bold())
                            .foregroundStyle(colorfulTheme ? dayColor : Color.primary)
                        Text(day.formatted(.dateTime.day()))
                            .font(.caption)
                        // One dot per job in its color, matching the month calendar.
                        HStack(spacing: 2) {
                            if dotJobs.isEmpty {
                                // A shift with no job still shows as logged, in gray.
                                Circle()
                                    .fill(logged ? Color.secondary : (colorfulTheme ? dayColor.opacity(0.3) : Color.secondary.opacity(0.2)))
                                    .frame(width: 5, height: 5)
                            } else {
                                ForEach(dotJobs.prefix(4), id: \.self) { jobID in
                                    Circle()
                                        .fill(jobColor(jobID))
                                        .frame(width: 5, height: 5)
                                }
                            }
                        }
                        .frame(height: 6)
                            // Pops when a shift is logged on this day.
                            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? false : logged) { dot, scale in
                                dot.scaleEffect(scale)
                            } keyframes: { _ in
                                SpringKeyframe(2.2, duration: 0.18, spring: .snappy)
                                SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                            }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(colorfulTheme
                        ? dayColor.opacity(calendar.isDateInToday(day) ? 0.2 : 0.08)
                        : (calendar.isDateInToday(day) ? Color.accentColor.opacity(0.12) : .clear),
                        in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dayLabel(day, jobIDs: dotJobs, logged: logged))
                .accessibilityHint("Shows statistics for this day")
            }
        }
    }

    private func jobColor(_ id: UUID) -> Color {
        jobs.first(where: { $0.id == id }).map { Color(hex: $0.colorHex) } ?? .secondary
    }

    private func dayLabel(_ day: Date, jobIDs: [UUID], logged: Bool = false) -> String {
        let names = jobIDs.compactMap { id in jobs.first(where: { $0.id == id })?.name }
        let date = day.formatted(date: .complete, time: .omitted)
        if names.isEmpty { return logged ? "\(date), shift logged" : date }
        return "\(date), \(names.joined(separator: ", "))"
    }
}

private extension VerticalAlignment {
    /// Lines up the insights button with the middle of the headline text.
    enum HeadlineCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    static let headlineCenter = VerticalAlignment(HeadlineCenter.self)
}
