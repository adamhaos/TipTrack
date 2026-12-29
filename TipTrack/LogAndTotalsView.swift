import SwiftData
import SwiftUI
import UIKit

// MARK: - Log and Totals
struct LogAndTotalsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.tipTrackColorful) private var colorfulTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(FeatureKeys.appLock) private var appLock = false
    @AppStorage(FeatureKeys.weekStart) private var weekStart = 2
    @Query(filter: #Predicate<Shift> { $0.deletedAt == nil }, sort: \Shift.date, order: .forward) private var shifts: [Shift]
    @Query(sort: \Job.name) private var jobs: [Job]

    @State private var selectedDate = Date()
    /// The date the app last filled in by itself. While the person hasn't picked another,
    /// the form follows the clock so an app left open overnight doesn't log to yesterday.
    @State private var automaticDate: Date?
    /// The week and month that were current when the dashboard last checked the clock.
    @State private var currentPeriodAnchor: (week: Date, month: Date)?
    @AppStorage("automaticJobSelection") private var automaticJobSelection = false
    @AppStorage(FeatureKeys.greeting) private var showGreeting = false
    @AppStorage(FeatureKeys.showMonthly) private var showMonthly = true
    @AppStorage(FeatureKeys.showWeekly) private var showWeekly = true
    @AppStorage(FeatureKeys.showCalendarStrip) private var showCalendarStrip = true
    @AppStorage(FeatureKeys.showLiveActivity) private var showLiveActivity = false
    @AppStorage(FeatureKeys.showLogShift) private var showLogShift = true
    @AppStorage(FeatureKeys.showSpacer1) private var showSpacer1 = true
    @AppStorage(FeatureKeys.showSpacer2) private var showSpacer2 = false
    @AppStorage(FeatureKeys.showSpacer3) private var showSpacer3 = true
    @AppStorage(FeatureKeys.showSpacer4) private var showSpacer4 = false
    @AppStorage(FeatureKeys.cardOrder) private var storedCardOrder = ""
    @AppStorage(FeatureKeys.validation) private var entryValidation = true
    @AppStorage(FeatureKeys.receipts) private var receiptFeatures = false
    @AppStorage(FeatureKeys.liveTimer) private var liveTimerEnabled = false
    @AppStorage(FeatureKeys.hourlyPayEnabled) private var hourlyPayEnabled = true
    @Bindable private var liveShift = LiveShiftManager.shared
    @State private var manuallySelectedJob = false
    @State private var scheduledEventID: String?
    @State private var scheduledEventDate: Date?
    @State private var isShowingCalendar = false
    @State private var calendarInitialDate = Date()
    @State private var topPanelDragOffset: CGFloat = 0
    @State private var topPanelDismissOffset: CGFloat = 0
    @State private var isClosingTopPanel = false
    /// A panel requested while another is still sliding away; opened once it's gone.
    @State private var pendingTopPanelOpen: (() -> Void)?
    @State private var isTopPanelExpanded = false
    @State private var compactCalendarHeight: CGFloat = 450
    @State private var compactHistoryHeight: CGFloat = 340
    @State private var selectedJob: Job? = nil
    /// The job the dashboard stats show; nil shows all jobs. Starts on All each launch.
    @State private var statsJobID: UUID?
    @State private var creditInput: String = ""
    @State private var cashInput: String = ""
    @State private var barTipOutInput: String = ""
    @State private var hoursWorkedInput: String = ""
    @State private var hourlyRateInput: String = ""
    @State private var notesInput: String = ""
    @AppStorage(FeatureKeys.shiftNotes) private var shiftNotesEnabled = false
    @AppStorage(FeatureKeys.shiftTags) private var shiftTagsEnabled = false
    @AppStorage(FeatureKeys.shiftTimes) private var shiftTimesEnabled = false
    @AppStorage(FeatureKeys.dayEndsAt) private var dayEndsAt = 0
    @State private var tagsInput: [String] = []
    @State private var pendingTag = ""
    /// Tags from earlier shifts to pick from, gathered when the form opens.
    @State private var recentTags: [String] = []
    /// Times filled from a scheduled shift, so they can follow a job or date change.
    @State private var scheduledFill: ScheduledFill?
    /// The personal best the last save celebrated, so Undo can take it back.
    @State private var savedBestKey: String?
    @State private var startInput: Date?
    @State private var endInput: Date?
    @State private var breakInput = 0
    /// Hours worked out from the start and end times; replaced once the person types hours.
    @State private var hoursFromTimes: String?
    @FocusState private var isEditingTag: Bool
    /// True while the form holds a draft brought back from an earlier session.
    @State private var isShowingRestoredDraft = false
    @State private var restoredDraftContent: LogShiftDraft?
    @State private var hasCheckedDraft = false
    /// Hours copied from the schedule; cleared once the person edits them.
    @State private var prefilledHours: String?
    @FocusState private var isEditingNotes: Bool

    @State private var activeField: Field = .credit
    @State private var isFormExpanded: Bool = false
    @State private var formSheetContentHeight: CGFloat = 0
    @State private var formSheetDragOffset: CGFloat = 0
    @State private var cashRain: ShiftCashRain?
    @State private var saveError: String?
    @State private var isAddingFirstJob = false
    @State private var isShowingSettings = false
    @State private var isShowingHistory = false
    /// The side the next page of the iPad side pane slides in from.
    @State private var panelPageEdge: Edge = .trailing
    /// iPad with room for two columns: dashboard on the left, Calendar/History always open
    /// on the right, Settings as a sheet and Log Shift as a centered card.
    @State private var isWideLayout = false
    /// True where the system can lay bars out down the side (iPhone Duo). Read from the
    /// toolbarVerticalEdge environment value, which is nil on every other iPhone and iPad.
    @State private var hasVerticalBars = false
    @State private var sidePaneShowsHistory = false
    /// The side page asked for but not shown yet; the newest request wins.
    @State private var pendingSidePage: Bool?
    /// Changes when something asks the side calendar to jump to a day, so it starts fresh there.
    @State private var sideCalendarID = UUID()
    @State private var isShowingSettingsSheet = false
    @State private var isShowingCurrentWeek = false
    @State private var isShowingSelectedMonth = false
    @State private var selectedMonth = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var selectedWeekStart = Calendar.preferredWeek.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()

    /// The shift just saved while its Undo toast is showing; nil hides the toast.
    @State private var undoableShift: Shift?
    @State private var undoTask: Task<Void, Never>? = nil
    /// A note about the shift just saved, shown above Undo when it stands out.
    @State private var savedInsight: DashboardInsight?
    @State private var savedInsightSection: InsightsSection?
    @State private var isShowingSavedInsight = false
    @State private var validationMessage: String?
    @State private var pendingReceiptImage: UIImage?
    @State private var isShowingReceiptScanner = false
    @State private var isShowingLiveJobPicker = false

    enum Field: Hashable {
        case credit, cash, barTipOut, hoursWorked, hourlyRate
    }

    private var weekDays: [Date] {
        (0...6).compactMap { dayOffset in
            Calendar.preferredWeek.date(byAdding: .day, value: dayOffset, to: selectedWeekStart)
        }
    }

    private var dashboardCards: [DashboardCardID] {
        DashboardCardID.ordered(from: storedCardOrder)
    }

    private var statsJob: Job? {
        statsJobID.flatMap { id in jobs.first { $0.id == id } }
    }

    /// Shifts behind the dashboard stats: every job, or just the one picked.
    private var statsShifts: [Shift] {
        guard let statsJobID else { return shifts }
        return shifts.filter { $0.job?.id == statsJobID }
    }

    /// One pass over the shifts: the week runs from its first midnight to the next week's.
    private var currentWeekShifts: [Shift] {
        guard let end = Calendar.preferredWeek.date(byAdding: .day, value: 7, to: selectedWeekStart) else { return [] }
        let start = selectedWeekStart
        return statsShifts.filter { $0.date >= start && $0.date < end }
    }

    private var currentMonthStart: Date {
        Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    }

    private var currentWeekStart: Date {
        Calendar.preferredWeek.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
    }

    private var canMoveToNextMonth: Bool {
        selectedMonth < currentMonthStart
    }

    private var canMoveToNextWeek: Bool {
        selectedWeekStart < currentWeekStart
    }

    private var currentWeekDateRange: String {
        guard let firstDay = weekDays.first, let lastDay = weekDays.last else {
            return "Current week"
        }

        let start = firstDay.formatted(.dateTime.month(.abbreviated).day())
        let end = lastDay.formatted(.dateTime.month(.abbreviated).day())
        return "\(start)–\(end)"
    }

    private var currentWeekForBreakdown: (key: String, date: Date, shifts: [Shift]) {
        (
            key: String(selectedWeekStart.timeIntervalSinceReferenceDate),
            date: selectedWeekStart,
            shifts: currentWeekShifts
        )
    }

    private var selectedMonthForBreakdown: (key: String, date: Date, shifts: [Shift]) {
        let monthShifts = statsShifts.filter {
            Calendar.current.isDate($0.date, equalTo: selectedMonth, toGranularity: .month)
        }
        return (
            key: selectedMonth.formatted(.iso8601.year().month()),
            date: selectedMonth,
            shifts: monthShifts
        )
    }

    private var isFormHasData: Bool {
        (Double(creditInput) ?? 0.0 > 0) ||
        (Double(cashInput) ?? 0.0 > 0) ||
        (Double(barTipOutInput) ?? 0.0 > 0) ||
        (Double(hoursWorkedInput) ?? 0.0 > 0)
    }

    /// Everything typed in the form, saved as it changes so it survives closing the app.
    private var draftContent: LogShiftDraft {
        LogShiftDraft(savedAt: .distantPast, date: selectedDate, jobID: selectedJob?.id,
            credit: creditInput, cash: cashInput, tipOut: barTipOutInput, hours: hoursWorkedInput,
            rate: hourlyRateInput, notes: notesInput, tags: tagsInput, startTime: startInput,
            endTime: endInput, breakMinutes: breakInput, scheduledEventID: scheduledEventID)
    }

    private struct ScheduledFill: Equatable {
        var start: Date
        var end: Date
    }

    private func loadRecentTags() {
        recentTags = ShiftTags.recent(shifts.lazy.filter { !$0.tags.isEmpty }.map { ($0.date, $0.tags) })
    }

    /// What the shift in the form would add to your earnings.
    private var draftTotal: Double {
        let credit = Double(creditInput) ?? 0
        let cash = Double(cashInput) ?? 0
        let tipOut = Double(barTipOutInput) ?? 0
        let hours = Double(hoursWorkedInput) ?? 0
        let rate = hourlyPayEnabled ? (Double(hourlyRateInput) ?? 0) : 0
        let total = credit + cash - tipOut + hours * rate
        return total.isFinite ? total : 0
    }

    private var sheetAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.4)
    }

    private var isShowingTopPanel: Bool {
        isShowingSettings || isShowingHistory || isShowingCalendar
    }

    private func closeTopPanel() {
        guard isShowingTopPanel, !isClosingTopPanel else { return }
        // Preserve the content and its size until the panel is offscreen.
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            isClosingTopPanel = true
        } completion: {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isShowingSettings = false
                isShowingHistory = false
                isShowingCalendar = false
                topPanelDragOffset = 0
                topPanelDismissOffset = 0
                isTopPanelExpanded = false
                isClosingTopPanel = false
            }
            if let open = pendingTopPanelOpen {
                pendingTopPanelOpen = nil
                open()
            }
        }
    }

    private func openTopPanel(_ open: @escaping () -> Void) {
        if isClosingTopPanel {
            pendingTopPanelOpen = open
        } else {
            open()
        }
    }

    private func isUpwardPanelSwipe(_ value: DragGesture.Value) -> Bool {
        let translation = value.translation
        guard translation.height < -20,
              abs(translation.height) > abs(translation.width) * 1.2 else { return false }
        return translation.height < -55 || value.predictedEndTranslation.height < -100
    }

    @ViewBuilder
    private var topPanelContent: some View {
        if isShowingSettings {
            SettingsView(onClose: closeTopPanel)
        } else if isShowingHistory {
            WeeklyHistoryView(onClose: closeTopPanel, isExpanded: isTopPanelExpanded,
                onCompactHeightChange: { compactHistoryHeight = $0 },
                onRequestExpand: { withAnimation(sheetAnimation) { isTopPanelExpanded = true } })
        } else if isShowingCalendar {
            ShiftCalendarView(initialDate: calendarInitialDate, onClose: closeTopPanel, showsDetails: isTopPanelExpanded, onCompactHeightChange: { compactCalendarHeight = $0 }, onShowDetails: {
                withAnimation(sheetAnimation) { isTopPanelExpanded = true }
            })
        }
    }

    /// True in a window wide enough for two columns: a full-size iPad, or iPhone Duo open
    /// and held sideways. Decided by size, not device, so folding or unfolding a Duo switches
    /// layouts on the fly. Regular iPhones (always compact width here), iPad in narrow Split
    /// View or Slide Over, and an open Duo held upright (669pt) keep the phone layout.
    /// Regular height too, so a big iPhone on its side (short and wide) never splits.
    private func usesWideLayout(width: CGFloat) -> Bool {
        horizontalSizeClass == .regular && verticalSizeClass == .regular && width >= 700
    }

    /// iPhone Duo folded: the bar runs down the side next to the status bar. The buttons sit
    /// at the bottom of it with Log Shift last, in thumb reach, and the title moves into the
    /// dashboard so it centers over the cards. The phone layout elsewhere is unchanged.
    private var usesSideBar: Bool {
        hasVerticalBars && horizontalSizeClass == .compact && !isWideLayout
    }

    private func dashboardColumnWidth(totalWidth: CGFloat) -> CGFloat {
        min(max(totalWidth * 0.4, 380), 460)
    }

    /// Opens the calendar on a day: the side pane on a wide iPad, the top panel otherwise.
    private func presentCalendar(on day: Date = Date()) {
        if isWideLayout {
            calendarInitialDate = day
            sideCalendarID = UUID()
            showSidePage(history: false)
        } else {
            openTopPanel {
                calendarInitialDate = day
                isShowingCalendar = true
            }
        }
    }

    private func presentHistory() {
        if isWideLayout {
            showSidePage(history: true)
        } else {
            openTopPanel { isShowingHistory = true }
        }
    }

    private func presentSettings() {
        if isWideLayout {
            isShowingSettingsSheet = true
        } else {
            openTopPanel { isShowingSettings = true }
        }
    }

    private func showSidePage(history: Bool) {
        guard (pendingSidePage ?? sidePaneShowsHistory) != history else { return }
        pendingSidePage = history
        // The leaving page reads the edge too, so set it one update before the swap.
        panelPageEdge = history ? .trailing : .leading
        Task { @MainActor in
            await Task.yield()
            guard pendingSidePage == history else { return }
            pendingSidePage = nil
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                sidePaneShowsHistory = history
            }
        }
    }

    /// Switching between the two layouts (rotating, resizing a window) moves an open
    /// panel to its place in the new layout instead of leaving it stranded.
    private func layoutChanged(toWide wide: Bool) {
        guard wide != isWideLayout else { return }
        isWideLayout = wide
        guard wide else { return }
        // A panel still waiting for one to finish closing would open where it can't be seen.
        pendingTopPanelOpen = nil
        guard isShowingTopPanel else { return }
        let settings = isShowingSettings
        let history = isShowingHistory
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isShowingSettings = false
            isShowingHistory = false
            isShowingCalendar = false
            isTopPanelExpanded = false
            isClosingTopPanel = false
            topPanelDragOffset = 0
            topPanelDismissOffset = 0
            pendingTopPanelOpen = nil
            if !settings {
                pendingSidePage = nil
                sidePaneShowsHistory = history
            }
        }
        if settings { isShowingSettingsSheet = true }
    }

    /// The always-open right side on a wide iPad.
    private var sidePane: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: Binding(
                get: { sidePaneShowsHistory },
                set: { showSidePage(history: $0) }
            )) {
                Text("Calendar").tag(false)
                Text("History").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
            .padding(.horizontal)
            .padding(.top, 6)
            .padding(.bottom, 8)

            ZStack {
                if sidePaneShowsHistory {
                    WeeklyHistoryView(isExpanded: true, embedded: true)
                        .transition(reduceMotion ? .opacity : .push(from: panelPageEdge))
                } else {
                    ShiftCalendarView(initialDate: calendarInitialDate, embedded: true)
                        .id(sideCalendarID)
                        .transition(reduceMotion ? .opacity : .push(from: panelPageEdge))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    @ViewBuilder
    private func mainContent(wide: Bool, width: CGFloat) -> some View {
        if wide {
            HStack(spacing: 0) {
                NavigationStack {
                    dashboardLifecycle
                }
                .frame(width: dashboardColumnWidth(totalWidth: width))
                Divider()
                    .ignoresSafeArea()
                sidePane
            }
        } else {
            NavigationStack {
                dashboardLifecycle
            }
        }
    }

    private func openLogForm() {
        refreshAutomaticDate()
        withAnimation(sheetAnimation) {
            isFormExpanded = true
        }
    }

    private var entryFieldOrder: [Field] {
        hourlyPayEnabled ? [.credit, .cash, .barTipOut, .hoursWorked, .hourlyRate]
            : [.credit, .cash, .barTipOut, .hoursWorked]
    }

    private func moveActiveField(by step: Int) {
        let order = entryFieldOrder
        let index = order.firstIndex(of: activeField) ?? 0
        isEditingNotes = false
        isEditingTag = false
        activeField = order[(index + step + order.count) % order.count]
    }

    /// Hardware keyboard support (iPad Magic Keyboard and the like): ⌘N logs a shift; in the
    /// form, digits and . type into the selected field, Delete erases, Tab and the arrows move
    /// between fields, Return saves and Esc closes. Off while a note is being typed.
    private var hardwareKeyboardCommands: some View {
        ZStack {
            if isFormExpanded {
                // Off while typing a note or reading a checkout slip (which has its own fields),
                // and while an alert about this entry is up.
                if !isEditingNotes && !isShowingReceiptScanner && validationMessage == nil && saveError == nil {
                    ForEach(["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "."], id: \.self) { key in
                        Button(key) { handleNumpadInput(key) }
                            .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
                    }
                    Button("Delete") { handleNumpadInput("⌫") }
                        .keyboardShortcut(.delete, modifiers: [])
                    Button("Next Field") { moveActiveField(by: 1) }
                        .keyboardShortcut(.tab, modifiers: [])
                    Button("Previous Field") { moveActiveField(by: -1) }
                        .keyboardShortcut(.tab, modifiers: .shift)
                    Button("Next Field") { moveActiveField(by: 1) }
                        .keyboardShortcut(.downArrow, modifiers: [])
                    Button("Previous Field") { moveActiveField(by: -1) }
                        .keyboardShortcut(.upArrow, modifiers: [])
                    Button("Save Shift") { if isFormHasData { saveShift() } }
                        .keyboardShortcut(.return, modifiers: [])
                }
                Button("Close") { dismissLogForm() }
                    .keyboardShortcut(.escape, modifiers: [])
            } else if !isShowingTopPanel && !isShowingSettingsSheet && !isShowingCurrentWeek
                        && !isShowingSelectedMonth && !isAddingFirstJob {
                Button("Log Shift") { openLogForm() }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = usesWideLayout(width: geometry.size.width)
            ZStack(alignment: .bottom) {
                hardwareKeyboardCommands

                mainContent(wide: wide, width: geometry.size.width)
                .allowsHitTesting(!isFormExpanded && (!isShowingTopPanel || isClosingTopPanel))
                .accessibilityHidden(isFormExpanded || isShowingTopPanel)

                Color.black.opacity(isFormExpanded || (isShowingTopPanel && !isClosingTopPanel) ? 0.32 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isShowingTopPanel { closeTopPanel() }
                        else { dismissLogForm() }
                    }
                    .allowsHitTesting(isFormExpanded || (isShowingTopPanel && !isClosingTopPanel))
                    .accessibilityHidden(!isFormExpanded && !isShowingTopPanel)
                    .accessibilityLabel("Dismiss panel")
                    .accessibilityAddTraits(.isButton)
                    .zIndex(0.5)

                // Keep the form mounted so its height is measured before it slides in.
                logEntrySheet(
                    // The centered card may use nearly the whole safe height, so a short iPad
                    // (mini in landscape) still shows the Save button without scrolling.
                    maxHeight: wide ? geometry.size.height - 16 : geometry.size.height * 0.94,
                    bottomInset: wide ? 0 : geometry.safeAreaInsets.bottom,
                    centered: wide
                )
                // On a wide iPad the form floats as a centered card instead of a bottom sheet.
                .frame(maxHeight: wide ? .infinity : nil)
                .offset(y: isFormExpanded ? max(0, formSheetDragOffset) : geometry.size.height + 100)
                .allowsHitTesting(isFormExpanded)
                .accessibilityHidden(!isFormExpanded)
                .zIndex(1)

                if let cashRain {
                    ShiftCashRainView(burst: cashRain)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(2)
                }
            }
            .overlay(alignment: .top) {
                if isShowingTopPanel && !wide {
                    let compactHeight = min(isShowingCalendar ? compactCalendarHeight : compactHistoryHeight, geometry.size.height)
                    let expanded = isShowingSettings || isTopPanelExpanded
                    let panelHeight = expanded ? geometry.size.height : compactHeight
                    VStack(spacing: 0) {
                        topPanelContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 20, coordinateSpace: .named("topPanelDragSpace"))
                                    .onChanged { value in
                                        // Keep scrolling available in Settings and expanded history/calendar panels.
                                        guard !expanded || value.startLocation.y < 60,
                                              value.translation.height < 0,
                                              abs(value.translation.height) > abs(value.translation.width) * 1.2 else { return }
                                        var transaction = Transaction(animation: nil)
                                        transaction.disablesAnimations = true
                                        withTransaction(transaction) {
                                            topPanelDismissOffset = value.translation.height
                                        }
                                    }
                                    .onEnded { value in
                                        if (!expanded || value.startLocation.y < 60),
                                           isUpwardPanelSwipe(value) {
                                            closeTopPanel()
                                        } else {
                                            withAnimation(sheetAnimation) { topPanelDismissOffset = 0 }
                                        }
                                    },
                                // Off in full-height panels: watching the whole panel swallowed
                                // taps on switches. Those panels close with Done or the handle.
                                including: expanded ? .subviews : .all
                            )
                        if !isShowingSettings {
                            VStack(spacing: 5) {
                                Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 40, height: 4)
                                Text(expanded ? "Swipe up to close" : (isShowingHistory
                                    ? "Pull down to see your full shift history.\nSwipe up to close."
                                    : "Pull to expand · Swipe up to close"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                                .frame(maxWidth: .infinity)
                                .frame(height: isShowingHistory && !expanded ? 48 : 40)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 5, coordinateSpace: .named("topPanelDragSpace"))
                                        .onChanged { value in
                                            let maximum = expanded ? 0 : geometry.size.height - compactHeight
                                            var transaction = Transaction(animation: nil)
                                            transaction.disablesAnimations = true
                                            withTransaction(transaction) {
                                                topPanelDismissOffset = min(0, value.translation.height)
                                                topPanelDragOffset = min(maximum, max(0, value.translation.height))
                                            }
                                        }
                                        .onEnded { value in
                                            withAnimation(sheetAnimation) {
                                                if isUpwardPanelSwipe(value) {
                                                    closeTopPanel()
                                                } else if value.translation.height > 35 || value.predictedEndTranslation.height > 80 {
                                                    isTopPanelExpanded = true
                                                }
                                                topPanelDragOffset = 0
                                                if !isClosingTopPanel { topPanelDismissOffset = 0 }
                                            }
                                        }
                                )
                                .accessibilityLabel(expanded ? "Close panel" : (isShowingHistory ? "Show full shift history" : "Expand panel"))
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction {
                                    withAnimation(sheetAnimation) {
                                        if expanded { closeTopPanel() }
                                        else { isTopPanelExpanded = true }
                                    }
                                }
                                .accessibilityAction(named: "Close panel") {
                                    withAnimation(sheetAnimation) { closeTopPanel() }
                                }
                        }
                    }
                    .frame(height: panelHeight + topPanelDragOffset)
                    .frame(maxWidth: .infinity)
                    .background {
                        UnevenRoundedRectangle(bottomLeadingRadius: expanded ? 0 : 28,
                                               bottomTrailingRadius: expanded ? 0 : 28)
                            .fill(Color(uiColor: .systemGroupedBackground))
                            .ignoresSafeArea(edges: expanded ? .all : .top)
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .top))
                    .offset(y: isClosingTopPanel ? -(geometry.size.height + geometry.safeAreaInsets.top + 100) : topPanelDismissOffset)
                    .allowsHitTesting(!isClosingTopPanel)
                    .accessibilityAddTraits(.isModal)
                }
            }
            // Measure against the stationary dashboard, not the panel moving under the finger.
            .coordinateSpace(name: "topPanelDragSpace")
            .animation(sheetAnimation, value: isFormExpanded)
            .animation(sheetAnimation, value: isShowingTopPanel)
            .animation(sheetAnimation, value: isTopPanelExpanded)
            .animation(sheetAnimation, value: compactCalendarHeight)
            .animation(sheetAnimation, value: compactHistoryHeight)
            .onChange(of: wide, initial: true) { _, newValue in layoutChanged(toWide: newValue) }
        }
        .sheet(isPresented: $isShowingSettingsSheet) {
            SettingsView(onClose: { isShowingSettingsSheet = false })
                .formSheetSizing()
        }
    }

    private static let appStoreURL = URL(string: "https://apps.apple.com/app/id6809030435")!

    // Tapping the name offers to share the app.
    private var appTitleMenu: some View {
        Menu {
            ShareLink(item: Self.appStoreURL,
                message: Text("I track my tips with TipTrack3r. Check it out:")) {
                Label("Share This App", systemImage: "square.and.arrow.up")
            }
        } label: {
            AppTitleLabel(savedCount: shifts.count,
                liveColor: liveShift.current.map { active in
                    jobs.first { $0.id == active.jobID }.map { Color(hex: $0.colorHex) } ?? .green
                })
        }
        .tint(.primary)
        .accessibilityLabel("TipTrack3r")
        .accessibilityHint("Share TipTrack3r")
    }

    /// Picks which job the dashboard stats show. Sits after the Calendar button, at the far
    /// right (only with two or more jobs). The icon fills in
    /// the job's color while a single job is showing, and the cards name it.
    private var statsJobMenu: some View {
        Menu {
            Picker("Show Stats For", selection: $statsJobID) {
                Label("All Jobs", systemImage: "square.stack.3d.up").tag(nil as UUID?)
                ForEach(jobs) { job in
                    Label {
                        Text(job.name)
                    } icon: {
                        jobMenuIcon(job)
                    }
                    .tag(Optional(job.id))
                }
            }
        } label: {
            Image(systemName: statsJob == nil
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(isFormExpanded ? Color.gray
                    : statsJob.map { Color(hex: $0.colorHex) }
                    ?? (colorfulTheme ? Color.purple : Color.accentColor))
        }
        .disabled(isFormExpanded)
        .accessibilityLabel("Show stats for")
        .accessibilityValue(statsJob?.name ?? "All Jobs")
    }

    /// A job's icon in its own color. Menus redraw plain symbols in one color, so the color
    /// is baked into the image.
    private func jobMenuIcon(_ job: Job) -> Image {
        let color = UIColor(Color(hex: job.colorHex))
        guard let symbol = UIImage(systemName: job.iconSymbolName) else {
            return Image(systemName: job.iconSymbolName)
        }
        return Image(uiImage: symbol.withTintColor(color, renderingMode: .alwaysOriginal))
    }

    private var dashboardPresentation: some View {
            dashboardLayout
            .appTitleToolbar(appTitleMenu, inToolbar: !usesSideBar)
            .toolbar {
                // Folded iPhone Duo: Log Shift moves to the foot of the side bar. Declared first:
                // the side bar stacks bottom-bar groups in reverse, so this one ends up last.
                if usesSideBar && showLogShift {
                    ToolbarItem(placement: .bottomBar) {
                        Button {
                            openLogForm()
                        } label: {
                            Label("Log Shift", systemImage: "plus")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(logShiftColor)
                        .disabled(isFormExpanded)
                    }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Settings and History on the left; Calendar, then the job filter, on the right.
                // History and Calendar are drawn heavier so the two main destinations stand out.
                ToolbarItemGroup(placement: usesSideBar ? .bottomBar : .topBarLeading) {
                    Button {
                        presentSettings()
                    } label: {
                        Image(systemName: "gearshape")
                            .imageScale(.large)
                            .foregroundStyle(isFormExpanded ? Color.gray : (colorfulTheme ? Color.pink : Color.accentColor))
                    }
                    .disabled(isFormExpanded)
                    .accessibilityLabel("Settings")
                    // On a wide iPad History is always open in the side pane.
                    if !isWideLayout {
                        Button {
                            presentHistory()
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                                .fontWeight(.semibold)
                                .foregroundStyle(isFormExpanded ? Color.gray : (colorfulTheme ? Color.orange : Color.accentColor))
                        }
                            .disabled(isFormExpanded)
                            .accessibilityLabel("Shift History")
                    }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: usesSideBar ? .bottomBar : .topBarTrailing) {
                    // On a wide iPad the calendar is always open in the side pane.
                    if !isWideLayout {
                        Button {
                            presentCalendar()
                        } label: {
                            Image(systemName: "calendar")
                                .fontWeight(.semibold)
                                .foregroundStyle(isFormExpanded ? Color.gray : (colorfulTheme ? Color.cyan : Color.accentColor))
                        }
                            .disabled(isFormExpanded)
                            .accessibilityLabel("Shift Calendar")
                    }
                    if jobs.count > 1 { statsJobMenu }
                }
            }
            .background {
                if #available(iOS 27.1, *) {
                    VerticalToolbarEdgeProbe(isVertical: $hasVerticalBars)
                }
            }
            .sheet(isPresented: $isAddingFirstJob) {
                EditJobView(job: Job(name: "", isDefault: true))
            }
            // Solid backgrounds: the default glass sheet showed the dashboard
            // blurred through the list at the half-height position.
            .sheet(isPresented: $isShowingCurrentWeek) {
                WeekBreakdownView(week: currentWeekForBreakdown)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Color(uiColor: .systemGroupedBackground))
            }
            .sheet(isPresented: $isShowingSelectedMonth) {
                MonthBreakdownView(month: selectedMonthForBreakdown)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Color(uiColor: .systemGroupedBackground))
            }
            .alert("Check This Entry", isPresented: Binding(
                get: { validationMessage != nil },
                set: { if !$0 { validationMessage = nil } }
            )) {
                Button("Save Anyway") { saveShift(skipValidation: true) }
                Button("Review", role: .cancel) { validationMessage = nil }
            } message: { Text(validationMessage ?? "") }
            .alert("Couldn't Save Shift", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "") }
    }

    private var dashboardLifecycle: some View {
        dashboardLifecycleBase
            .onChange(of: weekStart) { alignSelectedWeek() }
            .onChange(of: jobs.map { $0.id }) { updateSelectedJob() }
            .onChange(of: scenePhase) {
                closeLockedPresentation()
                if scenePhase == .active { followClock() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                followClock()
            }
    }

    /// Moves the draft date and the dashboard cards along with the clock, unless the
    /// person chose a different date or period themselves.
    private func followClock() {
        if !isFormExpanded { refreshAutomaticDate() }
        let now = (week: currentWeekStart, month: currentMonthStart)
        if let anchor = currentPeriodAnchor {
            if selectedWeekStart == anchor.week { selectedWeekStart = now.week }
            if selectedMonth == anchor.month { selectedMonth = now.month }
        }
        currentPeriodAnchor = now
    }

    private func refreshAutomaticDate(force: Bool = false) {
        guard force || automaticDate == nil || selectedDate == automaticDate else { return }
        // Before the "day ends at" hour, a new shift belongs to the night before.
        let now = DayCutoff.shiftDate(for: Date(), cutoffHour: dayEndsAt)
        automaticDate = now
        selectedDate = now
    }

    private func alignSelectedWeek() {
        selectedWeekStart = Calendar.preferredWeek.dateInterval(of: .weekOfYear, for: selectedWeekStart)?.start ?? currentWeekStart
    }

    private func updateSelectedJob() {
        if let statsJobID, !jobs.contains(where: { $0.id == statsJobID }) { self.statsJobID = nil }
        let selectedID = selectedJob?.id
        if selectedID == nil || !jobs.contains(where: { $0.id == selectedID }) {
            selectedJob = jobs.first(where: { $0.isDefault }) ?? jobs.first
            scheduledEventID = nil
            scheduledEventDate = nil
        }
    }

    private func closeLockedPresentation() {
        guard scenePhase == .background && appLock else { return }
        isShowingSettings = false
        isShowingSettingsSheet = false
        isShowingCalendar = false
        isShowingHistory = false
        isShowingCurrentWeek = false
        isShowingSelectedMonth = false
        isShowingLiveJobPicker = false
        isTopPanelExpanded = false
        topPanelDragOffset = 0
        dismissLogForm()
    }

    private var dashboardLifecycleBase: some View {
            dashboardPresentation
            .task(id: cashRain?.id) {
                guard let id = cashRain?.id else { return }
                try? await Task.sleep(for: .milliseconds(2900))
                guard !Task.isCancelled, cashRain?.id == id else { return }
                cashRain = nil
            }
            .onAppear {
                restoreDraftIfNeeded()
                if automaticDate == nil { automaticDate = selectedDate }
                if currentPeriodAnchor == nil {
                    currentPeriodAnchor = (week: currentWeekStart, month: currentMonthStart)
                }
                if selectedJob == nil {
                    selectedJob = jobs.first(where: { $0.isDefault }) ?? jobs.first
                }
                if AppRoute.shared.logRequest != nil { handleLogRoute() }
                if AppRoute.shared.historyRequest != nil { handleHistoryRoute() }
                if AppRoute.shared.calendarRequest != nil { handleCalendarRoute() }
                if AppRoute.shared.timerStartRequest != nil { handleTimerStartRoute() }
                if AppRoute.shared.timerStopRequest != nil { handleTimerStopRoute() }
            }
            .onChange(of: AppRoute.shared.logRequest) { _, _ in handleLogRoute() }
            .onChange(of: draftContent) { _, content in
                guard hasCheckedDraft else { return }
                if let restoredDraftContent {
                    // Restoring isn't a change; after the first real one, every change is saved.
                    guard content != restoredDraftContent else { return }
                    self.restoredDraftContent = nil
                }
                var draft = content
                draft.savedAt = Date()
                draft.save()
            }
            .onChange(of: AppRoute.shared.historyRequest) { _, _ in handleHistoryRoute() }
            .onChange(of: AppRoute.shared.calendarRequest) { _, _ in handleCalendarRoute() }
            .onChange(of: AppRoute.shared.timerStartRequest) { _, _ in handleTimerStartRoute() }
            .onChange(of: AppRoute.shared.timerStopRequest) { _, _ in handleTimerStopRoute() }
            .onChange(of: isFormExpanded) { _, expanded in
                if expanded && automaticJobSelection && scheduledEventID == nil && !manuallySelectedJob {
                    manuallySelectedJob = false
                    chooseAutomaticJob()
                    if jobs.contains(where: { $0.latitude != nil }) { JobLocationManager.shared.request() }
                }
                if expanded {
                    if shiftTagsEnabled { loadRecentTags() }
                    prefillScheduledHours()
                }
            }
            .onChange(of: selectedDate) { _, _ in
                if selectedDate != scheduledEventDate {
                    scheduledEventID = nil
                    scheduledEventDate = nil
                }
                if automaticJobSelection && !manuallySelectedJob { chooseAutomaticJob() }
                prefillScheduledHours()
                // A clock change or the day cutoff can change the hours between the same times.
                applyTimesToHours(onlyIfFilled: true)
            }
            .onChange(of: selectedJob?.id) { _, _ in prefillScheduledHours() }
            .onChange(of: JobLocationManager.shared.location) { _, _ in
                if automaticJobSelection && !manuallySelectedJob && scheduledEventID == nil { chooseAutomaticJob() }
            }
            .onChange(of: ScheduleStore.shared.events) { _, _ in
                if isFormExpanded && automaticJobSelection && !manuallySelectedJob && scheduledEventID == nil { chooseAutomaticJob() }
                prefillScheduledHours()
            }
    }

    /// Nothing set up yet: guide toward a first job instead of showing empty totals.
    private var isFirstRun: Bool { jobs.isEmpty && shifts.isEmpty }

    private var dashboardLayout: some View {
        GeometryReader { geometry in
            Group {
                if usesSideBar || isWideLayout {
                    // Short screens (folded Duo, open Duo on its side) scroll rather than cut off
                    // Log Shift. The minimum height keeps a tall iPad column as it was, with Log
                    // Shift at the bottom and no bounce.
                    ScrollView {
                        dashboardStack
                            .frame(width: geometry.size.width)
                            .frame(minHeight: geometry.size.height, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    dashboardStack
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: liveShift.current?.id)
            .allowsHitTesting(!isFormExpanded)
            .accessibilityHidden(isFormExpanded)
            .overlay(alignment: .bottom) {
                if undoableShift != nil && !isFormExpanded {
                    undoToastView
                        // On a wide iPad Log Shift sits at the bottom; keep the toast above it.
                        .padding(.bottom, isWideLayout && showLogShift ? 76 : 0)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            // On the dashboard rather than the toast, so it stays open after the toast leaves.
            .sheet(isPresented: $isShowingSavedInsight) { EarningsInsightsView(initialSection: savedInsightSection) }
        }
    }

    private var dashboardStack: some View {
        VStack(spacing: 4) {
            if usesSideBar {
                appTitleMenu
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
            if isFirstRun {
                FirstJobCard { isAddingFirstJob = true }
                    .padding(.vertical, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            ForEach(dashboardCards.filter { !isFirstRun || ![.greeting, .monthly, .weekly].contains($0) }) { card in
                dashboardCard(card)
                    .tint(colorfulTheme ? card.colorfulColor : Color.accentColor)
            }
        }
        .animation(sheetAnimation, value: isFirstRun)
        .padding(.horizontal)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func dashboardCard(_ card: DashboardCardID) -> some View {
        switch card {
        case .greeting:
            DashboardGreeting(jobs: jobs, shifts: statsShifts, allShifts: shifts, showsGreeting: showGreeting)
                .protectEarnings()
                .padding(.vertical, 2)
        case .calendar:
            if showCalendarStrip {
                SevenDayDashboardStrip(shifts: statsShifts) { day in
                    presentCalendar(on: day)
                }
            }
        case .monthly:
            if showMonthly { monthlySummaryView }
        case .weekly:
            if showWeekly { totalsSummaryView }
        case .liveActivity:
            // A running shift always shows so it can be ended, even one started from the watch.
            if (showLiveActivity && liveTimerEnabled) || liveShift.current != nil {
                liveTimerCard
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        case .logShift:
            if showLogShift && !usesSideBar {
                // A tall iPad column would leave a gap under the button; keep it at the bottom.
                if isWideLayout { Spacer(minLength: 0) }
                expandFormButton
                    .padding(.vertical, 6)
                    .transition(.scale(scale: 0.98).combined(with: .opacity))
            }
        case .spacer1:
            if showSpacer1 { Color.clear.frame(height: 10) }
        case .spacer2:
            if showSpacer2 { Color.clear.frame(height: 10) }
        case .spacer3:
            if showSpacer3 { Color.clear.frame(height: 5) }
        case .spacer4:
            if showSpacer4 { Color.clear.frame(height: 10) }
        }
    }

    private var monthlySummaryView: some View {
        MonthlyStatsCard(
            shifts: statsShifts,
            month: selectedMonth,
            jobName: statsJob?.name,
            canGoForward: canMoveToNextMonth,
            onPreviousMonth: { moveSelectedMonth(by: -1) },
            onNextMonth: { moveSelectedMonth(by: 1) },
            onOpenHistory: { isShowingSelectedMonth = true },
            onReturnToToday: { selectedMonth = currentMonthStart }
        )
        .protectEarnings()
        .transition(.opacity.combined(with: .scale(scale: 0.95)))
    }

    private var liveTimerCard: some View {
        HStack(spacing: 8) {
            Image(systemName: liveShift.current == nil ? "timer" : "timer.circle.fill")
                .font(.subheadline)
                .foregroundStyle(liveShift.current == nil ? Color.blue : Color.green)
            
            if let active = liveShift.current {
                HStack(spacing: 6) {
                    Text(active.jobName)
                        .font(.caption.bold())
                    Text(timerInterval: active.startedAt...Date.distantFuture, countsDown: false)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Live Timer")
                    .font(.caption.bold())
            }
            
            Button(liveShift.current == nil ? "Start" : "End") {
                if liveShift.current == nil {
                    startLiveShift()
                } else {
                    Task { await finishLiveShift() }
                }
            }
            .font(.caption2.bold())
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            .tint(liveShift.current == nil ? .blue : .red)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.06), radius: 4, x: 0, y: 2)
        .opacity(liveShift.current == nil ? 0.7 : 1)
        .confirmationDialog("Choose a Job", isPresented: $isShowingLiveJobPicker, titleVisibility: .visible) {
            ForEach(jobs) { job in
                Button(job.name) {
                    Task { await liveShift.start(job: job) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func startLiveShift() {
        if jobs.count > 1 {
            isShowingLiveJobPicker = true
        } else {
            Task { await liveShift.start(job: jobs.first) }
        }
    }
    
    private var totalsSummaryView: some View {
        let week = currentWeekShifts
        let timed = week.filter { ($0.hoursWorked ?? 0) > 0 }
        let hours = timed.reduce(0) { $0 + ($1.hoursWorked ?? 0) }
        return CurrentWeekSummaryCard(
            dateRange: currentWeekDateRange,
            jobName: statsJob?.name,
            credit: week.reduce(0) { $0 + $1.creditEarnings },
            netCash: week.reduce(0) { $0 + $1.netCash },
            shiftCount: week.count,
            averageHourly: hours > 0 ? timed.reduce(0) { $0 + $1.totalEarnings } / hours : nil,
            canGoForward: canMoveToNextWeek,
            onPreviousWeek: { moveSelectedWeek(by: -1) },
            onNextWeek: { moveSelectedWeek(by: 1) },
            onOpenWeek: { isShowingCurrentWeek = true },
            onReturnToToday: { selectedWeekStart = currentWeekStart },
            weekShifts: week
        )
        .protectEarnings()
    }

    private var logShiftColor: Color {
        selectedJob.map { Color(hex: $0.colorHex) }
            ?? (colorfulTheme ? DashboardCardID.logShift.colorfulColor : Color.accentColor)
    }

    private var expandFormButton: some View {
        let jobColor = logShiftColor
        return Button {
            openLogForm()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                Text("Log Shift")
                    .font(.title3)
                    .bold()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(jobColor)
            .foregroundColor(.white)
            .cornerRadius(18)
            .shadow(color: jobColor.opacity(0.22), radius: 7, x: 0, y: 3)
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.2), lineWidth: 1)
            }
            .overlay {
                AnimatedLogButtonBorder(color: jobColor, cornerRadius: 18)
            }
        }
    }

    private func logEntrySheet(maxHeight: CGFloat, bottomInset: CGFloat, centered: Bool = false) -> some View {
        let measuredHeight = formSheetContentHeight > 0 ? formSheetContentHeight + 24 : maxHeight
        let sheetHeight = min(max(measuredHeight, 280), maxHeight)
        let corner: CGFloat = 28
        let sheetShape = UnevenRoundedRectangle(
            cornerRadii: .init(topLeading: corner, bottomLeading: centered ? corner : 0,
                bottomTrailing: centered ? corner : 0, topTrailing: corner),
            style: .continuous
        )

        return VStack(spacing: 0) {
            ZStack {
                Color.clear
                Capsule()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 42, height: 5)
            }
            .frame(width: 120, height: 24)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        formSheetDragOffset = max(0, value.translation.height)
                    }
                    .onEnded { value in
                        let shouldDismiss = value.translation.height > 110
                            || value.predictedEndTranslation.height > 180
                        if shouldDismiss {
                            dismissLogForm()
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                formSheetDragOffset = 0
                            }
                        }
                    }
            )

            ScrollViewReader { reader in
                ScrollView {
                    expandedFormView
                        .protectEarnings()
                        .background {
                            GeometryReader { contentGeometry in
                                Color.clear.preference(
                                    key: LogEntrySheetHeightKey.self,
                                    value: contentGeometry.size.height
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, max(14, bottomInset))
                }
                .scrollBounceBehavior(.basedOnSize)
                .task(id: formSheetContentHeight) {
                    guard isShowingReceiptScanner else { return }
                    // Wait one layout pass so the newly inserted scanner has a scroll target.
                    do { try await Task.sleep(for: .milliseconds(50)) }
                    catch { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                        reader.scrollTo("checkoutSlipEditor", anchor: .bottom)
                    }
                }
                .onChange(of: isShowingReceiptScanner) { _, isShowing in
                    guard !isShowing else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        reader.scrollTo("shiftEntryTop", anchor: .top)
                    }
                }
            }
            // The folded Duo screen is too short for the whole form: keep Save in view
            // while the fields and keypad scroll above it.
            if usesSideBar {
                saveShiftButton
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, max(12, bottomInset))
            }
        }
        .frame(height: sheetHeight + bottomInset)
        .frame(maxWidth: centered ? 480 : .infinity)
        .background(Color(uiColor: .systemGroupedBackground), in: sheetShape)
        .overlay {
            sheetShape
                .stroke(Color.primary.opacity(0.04), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.2), radius: 22, y: -4)
        .padding(.bottom, -bottomInset)
        .onPreferenceChange(LogEntrySheetHeightKey.self) { height in
            guard abs(formSheetContentHeight - height) > 0.5 else { return }
            formSheetContentHeight = height
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: sheetHeight)
    }

    private func dismissLogForm() {
        isEditingNotes = false
        isEditingTag = false
        withAnimation(sheetAnimation) {
            formSheetDragOffset = 0
            isFormExpanded = false
            isShowingReceiptScanner = false
        }
    }

    private func closeReceiptScanner() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            isShowingReceiptScanner = false
        }
    }

    private var receiptScannerContent: some View {
        ReceiptScannerView(embedded: true, onCancel: closeReceiptScanner,
            preferredReportType: ShiftReportType(rawValue: selectedJob?.receiptPOS ?? "") ?? .automatic) { result in
            pendingReceiptImage = result.image
            if let credit = result.credit { creditInput = moneyString(credit) }
            if let cash = result.cash { cashInput = moneyString(cash) }
            if let tipOut = result.tipOut { barTipOutInput = moneyString(tipOut) }
            if let hours = result.hours { hoursWorkedInput = moneyString(hours) }
            closeReceiptScanner()
        }
    }

    private var expandedFormView: some View {
        let jobColor = selectedJob.map { Color(hex: $0.colorHex) }
            ?? (colorfulTheme ? DashboardCardID.logShift.colorfulColor : Color.accentColor)
        return VStack(spacing: 12) {
            HStack {
                Text("Log Shift Income")
                    .font(.headline)
                    .bold()
                if isShowingRestoredDraft {
                    HStack(spacing: 6) {
                        Text("Draft restored")
                            .foregroundStyle(.secondary)
                        Button("Discard", role: .destructive, action: discardDraft)
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(UIColor.secondarySystemBackground), in: Capsule())
                    .transition(.opacity)
                }
                Spacer()
                Button {
                    dismissLogForm()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
            }

            .id("shiftEntryTop")

            if !jobs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(jobs) { job in
                            let isSelected = selectedJob?.id == job.id
                            Button {
                                selectedJob = job
                                manuallySelectedJob = true
                                scheduledEventID = nil
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: job.iconSymbolName)
                                        .foregroundStyle(Color(hex: job.colorHex))
                                        .font(.caption)
                                    Text(job.name)
                                        .font(.caption)
                                        .bold()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color(hex: job.colorHex).opacity(isSelected ? 0.18 : 0.06))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: job.colorHex).opacity(isSelected ? 0.55 : 0.2), lineWidth: 1))
                                .foregroundColor(isSelected ? Color(hex: job.colorHex) : .primary)
                                .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack {
                Button {
                    adjustDate(by: -1)
                } label: {
                    Image(systemName: "chevron.left.circle.fill")
                        .font(.title2)
                        .foregroundColor(.blue)
                }

                Spacer()

                DatePicker("Shift Date", selection: $selectedDate, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()

                Spacer()

                Button {
                    adjustDate(by: 1)
                } label: {
                    Image(systemName: "chevron.right.circle.fill")
                        .font(.title2)
                        .foregroundColor(.blue)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)

            VStack(spacing: 6) {
                inputDisplayRow(title: "Credit Tips", value: creditInput, field: .credit)
                inputDisplayRow(title: "Cash Tips", value: cashInput, field: .cash)
                inputDisplayRow(title: "Tip Out", value: barTipOutInput, field: .barTipOut)
                hoursDisplayRow
                if shiftTimesEnabled {
                    ShiftTimesRow(start: $startInput, end: $endInput, breakMinutes: $breakInput) {
                        scheduledTimes() ?? ShiftTimesRow.defaultTimes()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(minHeight: 40)
                    .background(Color(UIColor.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }
                if hourlyPayEnabled {
                    inputDisplayRow(title: "Hourly Rate (Optional)", value: hourlyRateInput, field: .hourlyRate)
                }
                if shiftNotesEnabled {
                    TextField("Add a note (optional)", text: $notesInput, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($isEditingNotes)
                        .submitLabel(.done)
                        .onChange(of: notesInput) { _, text in
                            // Return ends the note, since the number pad takes over below.
                            if text.contains("\n") {
                                notesInput = text.replacingOccurrences(of: "\n", with: "")
                                isEditingNotes = false
                            }
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(UIColor.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }
                if shiftTagsEnabled {
                    ShiftTagRow(tags: $tagsInput, suggestions: recentTags, isEditing: $isEditingTag, newTag: $pendingTag)
                }
            }
            .onChange(of: startInput) { _, _ in applyTimesToHours() }
            .onChange(of: endInput) { _, _ in applyTimesToHours() }
            .onChange(of: breakInput) { _, _ in applyTimesToHours() }

            if receiptFeatures {
                Button {
                    withAnimation(sheetAnimation) {
                        isShowingReceiptScanner = true
                    }
                } label: {
                    Label(pendingReceiptImage == nil ? "Scan or Attach Checkout Slip" : "Receipt Attached · Scan Again",
                        systemImage: pendingReceiptImage == nil ? "doc.viewfinder" : "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .id("receiptScannerTrigger")
            }

            if isShowingReceiptScanner {
                receiptScannerContent
                    .id("checkoutSlipEditor")
                    .transition(.opacity)
            }

            CustomNumpadView { key in
                handleNumpadInput(key)
            }
            .padding(.top, 2)

            // Folded iPhone Duo pins Save below the scrolling form instead.
            if !usesSideBar { saveShiftButton }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var saveShiftButton: some View {
        let jobColor = logShiftColor
        return Button { saveShift() } label: {
            HStack(spacing: 8) {
                Spacer()
                ZStack {
                    Image(systemName: "circle.dashed")
                        .opacity(isFormHasData ? 0 : 1)
                    Image(systemName: "checkmark.circle.fill")
                        .opacity(isFormHasData ? 1 : 0)
                }
                ZStack {
                    Text("Enter Shift Information")
                        .opacity(isFormHasData ? 0 : 1)
                    HStack(spacing: 4) {
                        Text("Save")
                        RollingCurrencyText(amount: draftTotal)
                            .monospacedDigit()
                        Text("· \(selectedDate.formatted(.dateTime.month().day()))")
                    }
                    .opacity(isFormHasData ? 1 : 0)
                }
                    .font(.headline)
                    .bold()
                Spacer()
            }
            .padding(.vertical, 14)
            .background(
                isFormHasData ? AnyShapeStyle(jobColor) : AnyShapeStyle(Color(UIColor.tertiarySystemFill))
            )
            .foregroundColor(isFormHasData ? .white : .secondary)
            .cornerRadius(14)
        }
        .disabled(!isFormHasData)
        .animation(.easeInOut(duration: 0.24), value: isFormHasData)
    }

    private func inputDisplayRow(title: String, value: String, field: Field) -> some View {
        let isSelected = activeField == field
        let numericVal = Double(value) ?? 0.0

        return Button {
            isEditingNotes = false
            isEditingTag = false
            activeField = field
        } label: {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .bold()
                    .foregroundColor(isSelected ? .blue : .primary)
                Spacer()
                Text(numericVal, format: .currency(code: "USD"))
                    .font(.subheadline)
                    .bold()
                    .monospacedDigit()
                    .foregroundColor(value.isEmpty ? .secondary : .primary)
                if isSelected { BlinkingCursor() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? Color.blue.opacity(0.12) : Color(UIColor.secondarySystemBackground))
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private var hoursDisplayRow: some View {
        let isSelected = activeField == .hoursWorked
        let hours = Double(hoursWorkedInput)

        return Button {
            isEditingNotes = false
            isEditingTag = false
            activeField = .hoursWorked
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Hours Worked (Optional)")
                        .font(.subheadline)
                        .bold()
                        .foregroundColor(isSelected ? .blue : .primary)
                    if prefilledHours != nil && hoursWorkedInput == prefilledHours {
                        Text("From your schedule · tap to change")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if hoursFromTimes != nil && hoursWorkedInput == hoursFromTimes {
                        Text("From your start and end times · tap to change")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text(hours.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) hrs" } ?? "—")
                    .font(.subheadline)
                    .bold()
                    .monospacedDigit()
                    .foregroundStyle(hours == nil ? .secondary : .primary)
                if isSelected { BlinkingCursor() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? Color.blue.opacity(0.12) : Color(UIColor.secondarySystemBackground))
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    /// A personal best first (once each), otherwise how this shift ranks, or nothing.
    private func noteForSave(of shift: Shift) -> DashboardInsight? {
        savedBestKey = nil
        // The saved shift's current values, whether or not the query has caught up yet.
        var records = shifts.filter { $0.id != shift.id }.map(\.earningsRecord)
        records.append(shift.earningsRecord)
        let calendar = Calendar.preferredWeek
        let bests = EarningsInsights.personalBests(records, now: Date(), calendar: calendar)
        // Every best goes through the ledger; only ones this shift made can be announced here.
        let mine = PersonalBestLedger.fresh(bests, shiftCount: records.count).filter { best in
            if let period = best.period { return period.contains(shift.date) }
            return best.key.hasSuffix(shift.id.uuidString)
        }
        if let best = mine.first {
            PersonalBestLedger.markShown(best)
            savedBestKey = best.key
            return best.insight
        }
        return EarningsInsights.postSaveInsight(for: shift.id, in: records, calendar: calendar)
    }

    /// One capsule: the save note (when there is one) on the left, Undo on the right.
    private var undoToastView: some View {
        HStack(spacing: 10) {
            if let savedInsight {
                Button {
                    savedInsightSection = savedInsight.section
                    isShowingSavedInsight = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: savedInsight.kind == .personalBest ? "trophy.fill" : "sparkles")
                            .foregroundStyle(savedInsight.kind == .personalBest ? Color.yellow : Color.mint)
                        Text(savedInsight.text)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens earnings insights")
                Rectangle()
                    .fill(.white.opacity(0.3))
                    .frame(width: 1, height: 18)
                    .accessibilityHidden(true)
            } else {
                Text("Shift Saved")
                    .foregroundStyle(.white)
            }
            Button(action: undoLastSave) {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .foregroundStyle(.yellow)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shift saved. Undo last shift")
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 14)
        .background(Color.black.opacity(0.5), in: Capsule())
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func adjustDate(by days: Int) {
        if let newDate = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) {
            selectedDate = newDate
            Haptics.tap()
        }
    }

    private func moveSelectedWeek(by value: Int) {
        guard let newWeek = Calendar.preferredWeek.date(
            byAdding: .weekOfYear,
            value: value,
            to: selectedWeekStart
        ) else {
            return
        }

        guard newWeek <= currentWeekStart else { return }

        // The card's turn animates this; animating it again here makes the new
        // amounts fade in while the card is edge-on, leaving them stuck grayed out.
        // No haptic here: CardTurn already gave one for this move.
        selectedWeekStart = newWeek
    }

    private func moveSelectedMonth(by value: Int) {
        guard let newMonth = Calendar.current.date(
            byAdding: .month,
            value: value,
            to: selectedMonth
        ) else {
            return
        }

        guard newMonth <= currentMonthStart else { return }

        // See moveSelectedWeek: the card's turn animates this.
        selectedMonth = newMonth
    }

    private func handleNumpadInput(_ key: String) {
        isEditingNotes = false
        isEditingTag = false
        var targetString: String
        switch activeField {
        case .credit: targetString = creditInput
        case .cash: targetString = cashInput
        case .barTipOut: targetString = barTipOutInput
        case .hoursWorked:
            // Typing over scheduled hours replaces them; backspace edits them.
            let filled = hoursWorkedInput == prefilledHours || hoursWorkedInput == hoursFromTimes
            targetString = filled && key != "⌫" ? "" : hoursWorkedInput
            prefilledHours = nil
            hoursFromTimes = nil
        case .hourlyRate: targetString = hourlyRateInput
        }

        if key == "⌫" {
            if !targetString.isEmpty { targetString.removeLast() }
        } else if key == "." {
            if !targetString.contains(".") {
                targetString += targetString.isEmpty ? "0." : "."
            }
        } else {
            if let dotIndex = targetString.firstIndex(of: ".") {
                let decimals = targetString[targetString.index(after: dotIndex)...]
                if decimals.count >= 2 { return }
            }
            targetString += key
        }

        switch activeField {
        case .credit: creditInput = targetString
        case .cash: cashInput = targetString
        case .barTipOut: barTipOutInput = targetString
        case .hoursWorked: hoursWorkedInput = targetString
        case .hourlyRate: hourlyRateInput = targetString
        }
    }

    private func saveShift(skipValidation: Bool = false) {
        let credit = Double(creditInput) ?? 0.0
        let cash = Double(cashInput) ?? 0.0
        let tipOut = Double(barTipOutInput) ?? 0.0
        let hoursWorked = Double(hoursWorkedInput).flatMap { $0 > 0 ? $0 : nil }
        let hourlyRate = Double(hourlyRateInput).flatMap { $0 > 0 ? $0 : nil }

        guard [credit, cash, tipOut, hoursWorked ?? 0, hourlyRate ?? 0].allSatisfy({ $0.isFinite && $0 >= 0 }),
              (credit + (hoursWorked ?? 0) * (hourlyPayEnabled ? (hourlyRate ?? 0) : 0) + (cash - tipOut)).isFinite else {
            saveError = "Enter finite, nonnegative amounts and hours."
            return
        }

        if entryValidation && !skipValidation, let warning = entryWarning(credit: credit, cash: cash, tipOut: tipOut) {
            validationMessage = warning
            return
        }

        // A rate alone earns nothing, so it doesn't make an entry worth saving.
        if credit > 0 || cash > 0 || tipOut > 0 || (hoursWorked ?? 0) > 0 {
            let newShift = Shift(
                date: selectedDate,
                creditTip: credit,
                cashTip: cash,
                barTipOut: tipOut,
                hoursWorked: hoursWorked,
                hourlyRate: hourlyPayEnabled ? (hourlyRate ?? 0) : 0,
                notes: shiftNotesEnabled ? notesInput.trimmingCharacters(in: .whitespacesAndNewlines) : "",
                job: selectedJob
            )
            modelContext.insert(newShift)
            newShift.scheduledEventID = scheduledEventID
            if shiftTagsEnabled { newShift.tags = ShiftTags.encode(ShiftTagRow.including(pendingTag, in: tagsInput)) }
            if shiftTimesEnabled, let startInput, let endInput {
                let times = resolvedTimes(start: startInput, end: endInput)
                newShift.startTime = times.start
                newShift.endTime = times.end
                newShift.breakMinutes = breakInput
            }
            if let pendingReceiptImage {
                guard let name = ReceiptStore.save(pendingReceiptImage, shiftID: newShift.id) else {
                    modelContext.rollback()
                    saveError = "The checkout slip could not be saved. Your entry is still here. Please try again."
                    return
                }
                newShift.receiptImageName = name
            }
            do {
                try modelContext.save()
            } catch {
                ReceiptStore.remove(named: newShift.receiptImageName)
                modelContext.rollback()
                saveError = "Your entry is still here. Please try again. \(error.localizedDescription)"
                return
            }

            if !reduceMotion {
                cashRain = ShiftCashRain()
            }

            Haptics.success()

            creditInput = ""
            cashInput = ""
            barTipOutInput = ""
            hoursWorkedInput = ""
            hourlyRateInput = ""
            clearExtraInputs()
            notesInput = ""
            prefilledHours = nil
            scheduledEventID = nil
            scheduledEventDate = nil
            manuallySelectedJob = false
            pendingReceiptImage = nil
            refreshAutomaticDate(force: true)

            withAnimation(sheetAnimation) {
                isFormExpanded = false
                isShowingReceiptScanner = false
                formSheetDragOffset = 0
                undoableShift = newShift
                savedInsight = noteForSave(of: newShift)
            }

            undoTask?.cancel()
            undoTask = Task {
                // A little longer when there's a note to read.
                try? await Task.sleep(for: .seconds(savedInsight == nil ? 5 : 7))
                if !Task.isCancelled {
                    withAnimation { undoableShift = nil; savedInsight = nil }
                }
            }
        }
    }

    private func entryWarning(credit: Double, cash: Double, tipOut: Double) -> String? {
        if credit >= 2_000 || cash >= 1_000 { return "One of these amounts is unusually high. Check for an accidental extra zero." }
        if tipOut > cash && cash > 0 { return "The tip-out is higher than the cash tips entered." }
        if tipOut >= 500 { return "This tip-out is unusually high. Please confirm it before saving." }
        return nil
    }

    private func moneyString(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// Fills Hours Worked from a scheduled shift on the selected day and job.
    /// Hours the person typed are never replaced; hours we filled follow job/date changes.
    private func prefillScheduledHours() {
        // Times we filled from the schedule (and the hours from them) follow along until changed.
        let timesFromSchedule = scheduledFill.map { startInput == $0.start && endInput == $0.end } ?? false
        let hoursAreOurs = hoursWorkedInput.isEmpty || hoursWorkedInput == prefilledHours
            || (timesFromSchedule && hoursWorkedInput == hoursFromTimes)
        guard isFormExpanded, hoursAreOurs else { return }
        let matches = ScheduleStore.shared.events.filter { event in
            !event.allDay && event.end > event.start &&
                Calendar.current.isDate(event.start, inSameDayAs: selectedDate) &&
                (selectedJob == nil || event.jobID == selectedJob?.id)
        }
        guard let event = matches.first(where: { $0.id == scheduledEventID }) ?? matches.first else {
            if prefilledHours != nil || timesFromSchedule {
                hoursWorkedInput = ""
                prefilledHours = nil
            }
            if timesFromSchedule {
                startInput = nil
                endInput = nil
                scheduledFill = nil
            }
            return
        }
        let hours = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"),
            event.end.timeIntervalSince(event.start) / 3600)
        let trimmed = hours.contains(".")
            ? String(hours.reversed().drop { $0 == "0" }.drop { $0 == "." }.reversed())
            : hours
        hoursWorkedInput = trimmed
        prefilledHours = trimmed
        if shiftTimesEnabled, startInput == nil || timesFromSchedule {
            startInput = event.start
            endInput = event.end
            scheduledFill = ScheduledFill(start: event.start, end: event.end)
        }
    }

    /// The scheduled shift's times on the selected day and job, if there is one.
    private func scheduledTimes() -> (start: Date, end: Date)? {
        let event = ScheduleStore.shared.events.first { event in
            !event.allDay && event.end > event.start &&
                Calendar.current.isDate(event.start, inSameDayAs: selectedDate) &&
                (selectedJob == nil || event.jobID == selectedJob?.id)
        }
        return event.map { ($0.start, $0.end) }
    }

    /// Fills Hours Worked from the start and end times, less the break.
    /// With `onlyIfFilled`, hours the person typed are left alone.
    private func applyTimesToHours(onlyIfFilled: Bool = false) {
        let filledFromTimes = hoursFromTimes != nil && hoursWorkedInput == hoursFromTimes
        if onlyIfFilled && !filledFromTimes { return }
        guard let startInput, let endInput else {
            if filledFromTimes { hoursWorkedInput = "" }
            hoursFromTimes = nil
            return
        }
        let times = resolvedTimes(start: startInput, end: endInput)
        guard let hours = ShiftTimes.hours(start: times.start, end: times.end, breakMinutes: breakInput) else {
            // A break as long as the shift leaves nothing: don't keep hours from earlier times.
            if filledFromTimes || hoursWorkedInput == prefilledHours { hoursWorkedInput = "" }
            hoursFromTimes = nil
            prefilledHours = nil
            return
        }
        let text = hours.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)
            .locale(Locale(identifier: "en_US_POSIX")))
        hoursWorkedInput = text
        hoursFromTimes = text
        prefilledHours = nil
    }

    /// The times as they'll be saved: on the shift's day, after the day cutoff, and not tonight
    /// when a past-midnight shift is logged after it ends.
    private func resolvedTimes(start: Date, end: Date) -> (start: Date, end: Date) {
        ShiftTimes.endingByNow(ShiftTimes.resolve(day: selectedDate, start: start, end: end, cutoffHour: dayEndsAt),
                               now: Date())
    }

    private func clearExtraInputs() {
        tagsInput = []
        pendingTag = ""
        scheduledFill = nil
        startInput = nil
        endInput = nil
        breakInput = 0
        hoursFromTimes = nil
        isEditingTag = false
        LogShiftDraft.clear()
        restoredDraftContent = nil
        isShowingRestoredDraft = false
    }

    /// Brings back a half-typed entry from the last day, once per launch.
    private func restoreDraftIfNeeded() {
        guard !hasCheckedDraft else { return }
        defer { hasCheckedDraft = true }
        guard !isFormHasData, let draft = LogShiftDraft.load() else { return }
        creditInput = draft.credit
        cashInput = draft.cash
        barTipOutInput = draft.tipOut
        hoursWorkedInput = draft.hours
        hourlyRateInput = draft.rate
        notesInput = draft.notes
        tagsInput = draft.tags
        startInput = draft.startTime
        endInput = draft.endTime
        breakInput = draft.breakMinutes
        hoursFromTimes = nil
        selectedDate = draft.date
        // Keep the restored date when the form opens instead of jumping to now.
        automaticDate = .distantPast
        if let job = jobs.first(where: { $0.id == draft.jobID }) {
            selectedJob = job
            manuallySelectedJob = true
        }
        scheduledEventID = draft.scheduledEventID
        // Without this, the date change below would unlink the scheduled shift.
        scheduledEventDate = draft.scheduledEventID == nil ? nil : draft.date
        restoredDraftContent = draftContent
        isShowingRestoredDraft = true
    }

    private func discardDraft() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            creditInput = ""
            cashInput = ""
            barTipOutInput = ""
            hoursWorkedInput = ""
            hourlyRateInput = ""
            notesInput = ""
            prefilledHours = nil
            scheduledEventID = nil
            scheduledEventDate = nil
            manuallySelectedJob = false
            clearExtraInputs()
        }
        refreshAutomaticDate(force: true)
        Haptics.tap()
    }

    private func chooseAutomaticJob() {
        selectedJob = JobLocationManager.shared.suggestedJob(jobs: jobs, date: selectedDate)
    }

    /// Clears a draft brought back from an earlier launch, so a new entry doesn't mix into it.
    private func setAsideRestoredDraft() {
        guard isShowingRestoredDraft else { return }
        creditInput = ""
        cashInput = ""
        barTipOutInput = ""
        hoursWorkedInput = ""
        hourlyRateInput = ""
        notesInput = ""
        prefilledHours = nil
        clearExtraInputs()
    }

    private func handleLogRoute() {
        guard AppRoute.shared.logRequest != nil else { return }
        closeTopPanel()
        if AppRoute.shared.event != nil || AppRoute.shared.logDate != nil { setAsideRestoredDraft() }
        if let event = AppRoute.shared.event {
            selectedDate = event.start
            selectedJob = jobs.first { $0.id == event.jobID }
            scheduledEventID = event.id
            scheduledEventDate = event.start
            manuallySelectedJob = true
        } else if let date = AppRoute.shared.logDate {
            selectedDate = date
            selectedJob = jobs.first { $0.id == AppRoute.shared.logJobID }
                ?? JobLocationManager.shared.suggestedJob(jobs: jobs, date: date)
            manuallySelectedJob = AppRoute.shared.logJobID != nil
            scheduledEventID = nil
            scheduledEventDate = nil
        }
        withAnimation(sheetAnimation) { isFormExpanded = true }
        AppRoute.shared.logRequest = nil
        AppRoute.shared.event = nil
        AppRoute.shared.logDate = nil
        AppRoute.shared.logJobID = nil
    }

    private func handleHistoryRoute() {
        guard AppRoute.shared.historyRequest != nil else { return }
        closeTopPanel()
        dismissLogForm()
        presentHistory()
        AppRoute.shared.historyRequest = nil
    }

    private func handleCalendarRoute() {
        guard AppRoute.shared.calendarRequest != nil else { return }
        closeTopPanel()
        dismissLogForm()
        presentCalendar()
        AppRoute.shared.calendarRequest = nil
    }

    private func handleTimerStartRoute() {
        guard AppRoute.shared.timerStartRequest != nil else { return }
        Task { await liveShift.start(job: selectedJob ?? jobs.first(where: \.isDefault) ?? jobs.first) }
        AppRoute.shared.timerStartRequest = nil
    }

    private func handleTimerStopRoute() {
        guard AppRoute.shared.timerStopRequest != nil else { return }
        Task { await finishLiveShift() }
        AppRoute.shared.timerStopRequest = nil
    }

    private func finishLiveShift() async {
        guard let active = liveShift.current else { return }
        closeTopPanel()
        setAsideRestoredDraft()
        let durationHours = max(0.25, Date().timeIntervalSince(active.startedAt) / 3600.0)
        selectedDate = DayCutoff.shiftDate(for: active.startedAt, cutoffHour: dayEndsAt)
        if shiftTimesEnabled {
            startInput = active.startedAt
            endInput = Date()
        }
        selectedJob = jobs.first { $0.id == active.jobID } ?? selectedJob
        manuallySelectedJob = true
        scheduledEventID = nil
        scheduledEventDate = nil
        hoursWorkedInput = moneyString(durationHours)
        activeField = .credit
        await liveShift.stop()
        withAnimation(sheetAnimation) { isFormExpanded = true }
    }

    private func undoLastSave() {
        guard let shiftToUndo = undoableShift else { return }
        let receiptName = shiftToUndo.receiptImageName
        modelContext.delete(shiftToUndo)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveError = "The shift could not be undone. Please try again. \(error.localizedDescription)"
            return
        }

        ReceiptStore.remove(named: receiptName)
        undoTask?.cancel()
        if let savedBestKey { PersonalBestLedger.forget(savedBestKey) }
        savedBestKey = nil

        withAnimation {
            undoableShift = nil
            savedInsight = nil
        }
        Haptics.delete()
    }
}

private struct FirstJobCard: View {
    let onAddJob: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "briefcase.fill")
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Add Your First Job")
                    .font(.title3.bold())
                Text("Tell TipTrack where you work so your tips are sorted by job. You can add more anytime.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onAddJob) {
                Text("Add a Job")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 12))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CardStyle.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: CardStyle.cornerRadius)
            .strokeBorder(Color.primary.opacity(0.13), lineWidth: CardStyle.lineWidth))
    }
}

/// Shows which amount the number pad is typing into.
private struct BlinkingCursor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color.blue)
            .frame(width: 2, height: 17)
            .phaseAnimator(reduceMotion ? [true] : [true, false]) { cursor, visible in
                cursor.opacity(visible ? 1 : 0)
            } animation: { _ in
                .easeInOut(duration: 0.5)
            }
            .accessibilityHidden(true)
    }
}

private struct ShiftCashRain: Identifiable {
    let id = UUID()
    let startedAt = Date()
}

private struct ShiftCashRainView: View {
    let burst: ShiftCashRain

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation) { context in
                let elapsed = context.date.timeIntervalSince(burst.startedAt)
                ZStack {
                    ForEach(0..<30) { index in
                        let delay = Double((index * 7) % 30) * 0.035
                        let duration = 1.4 + Double(index % 4) * 0.1
                        let progress = min(1, max(0, (elapsed - delay) / duration))
                        let startX = geometry.size.width * (Double((index * 13) % 30) + 0.5) / 30
                        let sway = sin(progress * .pi * 2 + Double(index)) * 18
                        Image(systemName: "banknote.fill")
                            .font(.system(size: CGFloat(23 + index % 4 * 3)))
                            .foregroundStyle(index.isMultiple(of: 2) ? Color.green : Color.mint)
                            .rotationEffect(.degrees(Double(index * 37) + progress * (index.isMultiple(of: 2) ? 100 : -100)))
                            .opacity(elapsed >= delay && progress < 1 ? min(1, progress / 0.06) * 0.9 : 0)
                            .position(
                                x: startX + sway,
                                y: -50 + (geometry.size.height + 100) * pow(progress, 1.25)
                            )
                    }
                }
                .transaction { $0.animation = nil }
            }
        }
    }
}

private struct LogEntrySheetHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private extension View {
    /// Puts the app name on the left beside the settings cog as plain text: on iOS 26
    /// and later the toolbar would otherwise wrap it in the cog's glass bubble.
    @ViewBuilder
    func appTitleToolbar(_ title: some View, inToolbar: Bool = true) -> some View {
        if !inToolbar {
            self
        } else if #available(iOS 26.0, *) {
            toolbar {
                ToolbarItem(placement: .principal) { title }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            toolbar {
                ToolbarItem(placement: .principal) { title }
            }
        }
    }
}

private extension View {
    // Form-sized sheet on iPad where available; older systems keep the default sheet.
    @ViewBuilder
    func formSheetSizing() -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.page)
        } else {
            self
        }
    }
}

/// The "TipTrack3r" title in rounded money green. On a save its 3 spins like a slot reel to a
/// "$", holds with a few glints, then spins on round to the 3. A soft dot pulses in the job's
/// color while a live shift runs, and a gloss sweeps across once at launch. Reduce Motion turns
/// the spin, glints, gloss and pulse off.
private struct AppTitleLabel: View {
    /// The number of logged shifts; the reel spins when it goes up.
    let savedCount: Int
    let liveColor: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 shows the 3, 1 the $, 2 the 3 again (reset to 0 without animation).
    @State private var reelPosition: CGFloat = 0
    @State private var pop = false
    @State private var glints = false
    /// -1.6 and 1.6 sit fully outside the text, so the band only shows while it sweeps.
    @State private var glossPhase: CGFloat = -1.6
    @State private var rollTask: Task<Void, Never>?
    private static var hasShownGloss = false

    /// Darker green in light mode for contrast on white; system green in dark mode.
    static let moneyGreen = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.30, green: 0.85, blue: 0.45, alpha: 1)
            : UIColor(red: 0.05, green: 0.55, blue: 0.24, alpha: 1)
    })

    var body: some View {
        HStack(spacing: 6) {
            title
                .scaleEffect(pop ? 1.08 : 1)
                .overlay { if !reduceMotion { gloss.mask(title) } }
                .overlay(alignment: .topTrailing) { if glints { glintMarks } }
            if let liveColor {
                LiveTitleDot(color: liveColor)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .fixedSize()
        .animation(reduceMotion ? nil : .snappy, value: liveColor != nil)
        .onChange(of: savedCount) { old, new in
            // A handful of new shifts is a save; a big jump is a sync or import.
            guard new > old, new - old <= 3, !reduceMotion else { return }
            spin()
        }
        .onChange(of: reduceMotion) { _, reduce in if reduce { resetReel() } }
        .onDisappear(perform: resetReel)
        .onAppear(perform: sweepGloss)
    }

    private var title: some View {
        HStack(spacing: 0) {
            Text("TipTrack")
            reel
            Text("r")
        }
        .font(.system(.title2, design: .rounded, weight: .heavy))
        .foregroundStyle(Self.moneyGreen.gradient)
    }

    /// One glyph-tall window over a strip of 3, $, 3.
    private var reel: some View {
        ZStack { Text("$"); Text("3") }
            .hidden()
            .overlay {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        ForEach(Array(["3", "$", "3"].enumerated()), id: \.offset) { _, glyph in
                            Text(glyph).frame(width: geometry.size.width, height: geometry.size.height)
                        }
                    }
                    .offset(y: -reelPosition * geometry.size.height)
                }
                .clipped()
            }
    }

    private var glintMarks: some View {
        ZStack {
            Image(systemName: "sparkle").font(.system(size: 9, weight: .bold)).foregroundStyle(.yellow)
                .offset(x: -18, y: -6)
            Image(systemName: "sparkle").font(.system(size: 6, weight: .bold)).foregroundStyle(.mint)
                .offset(x: -6, y: 14)
            Image(systemName: "sparkle").font(.system(size: 7, weight: .bold)).foregroundStyle(Self.moneyGreen)
                .offset(x: -30, y: 12)
        }
        .transition(.scale(scale: 0.2).combined(with: .opacity))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var gloss: some View {
        GeometryReader { geometry in
            LinearGradient(colors: [.clear, .white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                // Taller than the text so the slanted band still covers it top to bottom.
                .frame(width: geometry.size.width * 0.45, height: geometry.size.height * 2)
                .rotationEffect(.degrees(12))
                .offset(x: glossPhase * geometry.size.width * 0.75 + geometry.size.width * 0.28,
                        y: -geometry.size.height * 0.5)
        }
        .allowsHitTesting(false)
    }

    /// Spins to $, holds with glints, then spins on to the 3 and quietly resets the strip.
    private func spin() {
        resetReel()
        rollTask = Task {
            Haptics.tap()
            withAnimation(.spring(duration: 0.55, bounce: 0.4)) { reelPosition = 1 }
            withAnimation(.spring(duration: 0.3, bounce: 0.5)) { pop = true }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { pop = false; glints = true }
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { glints = false }
            withAnimation(.spring(duration: 0.55, bounce: 0.35)) { reelPosition = 2 }
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            resetReel()
        }
    }

    private func resetReel() {
        rollTask?.cancel()
        rollTask = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reelPosition = 0
            pop = false
            glints = false
        }
    }

    private func sweepGloss() {
        guard !reduceMotion, !Self.hasShownGloss else { return }
        Self.hasShownGloss = true
        withAnimation(.easeInOut(duration: 1.1).delay(0.5)) { glossPhase = 1.6 }
    }
}

/// A small dot that breathes softly in a live shift's job color; steady with Reduce Motion.
private struct LiveTitleDot: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                dot
            } else {
                dot.phaseAnimator([false, true]) { content, dim in
                    content.opacity(dim ? 0.35 : 1).scaleEffect(dim ? 0.8 : 1)
                } animation: { _ in .easeInOut(duration: 1.1) }
            }
        }
        .accessibilityHidden(true)
    }

    private var dot: some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }
}

/// Reports whether the system can show vertical bars here (iPhone Duo).
@available(iOS 27.1, *)
private struct VerticalToolbarEdgeProbe: View {
    @Binding var isVertical: Bool
    @Environment(\.toolbarVerticalEdge) private var edge

    var body: some View {
        Color.clear
            .onAppear { isVertical = edge != nil }
            .onChange(of: edge) { _, newEdge in isVertical = newEdge != nil }
    }
}
