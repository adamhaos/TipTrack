import SwiftData
import SwiftUI
import UIKit

// MARK: - History
struct WeeklyHistoryView: View {
    var onClose: (() -> Void)? = nil
    var isExpanded = true
    var onCompactHeightChange: ((CGFloat) -> Void)? = nil
    /// Asks the hosting panel to grow to full height before a week opens inside it.
    var onRequestExpand: (() -> Void)? = nil
    /// Shown as an always-open iPad pane: no Done button and no title bar on the first page.
    var embedded = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<Shift> { $0.deletedAt == nil }, sort: \Shift.date, order: .reverse) private var shifts: [Shift]
    
    @State private var deletionError: String?
    @State private var cardsAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedWeekForBreakdown: (key: String, date: Date, shifts: [Shift])? = nil
    @State private var searchText = ""
    @State private var shiftToEdit: Shift?
    @State private var yearToShow: YearGroup?
    @FocusState private var isSearchFocused: Bool
    
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize >= .xxLarge ? 1 : 2)
    }
    
    private var sixWeeksAgo: Date {
        let calendar = Calendar.preferredWeek
        let start = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return calendar.date(byAdding: .weekOfYear, value: -5, to: start) ?? start
    }
    
    private var recentWeeklyGroups: [(key: String, date: Date, shifts: [Shift])] {
        let cal = Calendar.preferredWeek
        let recentShifts = shifts.filter { $0.date >= sixWeeksAgo }
        
        let grouped = Dictionary(grouping: recentShifts) { shift in
            let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: shift.date)
            return "\(comps.yearForWeekOfYear ?? 0)-\(comps.weekOfYear ?? 0)"
        }
        
        return grouped.map { key, weekShifts in
            let firstDate = weekShifts.map(\.date).min() ?? Date()
            var comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: firstDate)
            comps.weekday = cal.firstWeekday
            let mondayDate = cal.date(from: comps) ?? firstDate
            return (key: key, date: mondayDate, shifts: weekShifts)
        }.sorted { $0.date > $1.date }
    }
    
    /// Every month, current one included, with all of its shifts (even ones also shown in Recent weeks).
    private var monthlyGroups: [(key: String, date: Date, shifts: [Shift])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: shifts) { shift in
            let comps = cal.dateComponents([.year, .month], from: shift.date)
            return "\(comps.year ?? 0)-\(comps.month ?? 0)"
        }
        
        return grouped.map { key, monthShifts in
            let firstDate = monthShifts.map(\.date).min() ?? Date()
            let comps = cal.dateComponents([.year, .month], from: firstDate)
            let monthDate = cal.date(from: comps) ?? firstDate
            return (key: key, date: monthDate, shifts: monthShifts)
        }.sorted { $0.date > $1.date }
    }
    
    /// Every year with shifts, newest first.
    private var yearlyGroups: [YearGroup] {
        let cal = Calendar.current
        return Dictionary(grouping: shifts) { cal.component(.year, from: $0.date) }
            .map { YearGroup(year: $0.key, shifts: $0.value) }
            .sorted { $0.year > $1.year }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if shifts.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "tray.fill")
                            .font(.system(size: 50))
                            .foregroundStyle(.tertiary)
                        Text("No History Yet")
                            .font(.title3)
                            .bold()
                        Text("Logged shifts will automatically group by week and month here.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 60)
                    .padding(.horizontal, 32)
                } else {
                    VStack(alignment: .leading, spacing: isExpanded ? 20 : 14) {
                        if isExpanded {
                            searchField
                        }
                        if isSearching {
                            searchResults
                        } else {
                        if !recentWeeklyGroups.isEmpty {
                            Text("Recent weeks")
                                .font(.headline)
                                .bold()
                                .padding(.horizontal)
                            
                            LazyVGrid(columns: columns, spacing: 10) {
                                let visibleWeeks = Array(recentWeeklyGroups.prefix(isExpanded ? recentWeeklyGroups.count : (textSize.isAccessibilitySize ? 1 : 2)))
                                ForEach(Array(visibleWeeks.enumerated()), id: \.element.key) { index, week in
                                    Button {
                                        onRequestExpand?()
                                        selectedWeekForBreakdown = week
                                    } label: {
                                        VStack(alignment: .leading, spacing: isExpanded ? 5 : 4) {
                                            HStack {
                                                Text(week.date.formatted(.dateTime.month(.abbreviated).day()))
                                                    .font(.footnote.weight(.semibold))
                                                Spacer(minLength: 0)
                                                Image(systemName: "chevron.right")
                                                    .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                                            }
                                            RollingCurrencyText(amount: week.shifts.reduce(0) { $0 + $1.totalEarnings })
                                                .font(.title3.weight(.bold)).monospacedDigit()
                                                .lineLimit(1).minimumScaleFactor(0.75)
                                            weekWorkSummary(week.shifts)
                                            Divider()
                                            HStack {
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text("Credit").foregroundStyle(.secondary)
                                                    Text(week.shifts.reduce(0) { $0 + $1.creditEarnings }, format: .currency(code: "USD"))
                                                        .foregroundStyle(.blue).fontWeight(.semibold)
                                                }
                                                Spacer(minLength: 4)
                                                VStack(alignment: .trailing, spacing: 1) {
                                                    Text("Cash").foregroundStyle(.secondary)
                                                    Text(week.shifts.reduce(0) { $0 + $1.netCash }, format: .currency(code: "USD"))
                                                        .foregroundStyle(.green).fontWeight(.semibold)
                                                }
                                            }.font(.caption2).monospacedDigit()
                                        }
                                        .padding(isExpanded ? 11 : 9)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        // Outline split by each job's share of the week's earnings, like calendar day fills.
                                        .overlay(JobShareOutline(fills: JobFill.fills(for: week.shifts), cornerRadius: 14))
                                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                                    .contextMenu {
                                        Button("Delete Week", systemImage: "trash", role: .destructive) { deleteShifts(week.shifts) }
                                    }
                                    // Cards fade in one after another when History opens.
                                    .opacity(cardsAppeared ? 1 : 0)
                                    .offset(y: cardsAppeared || reduceMotion ? 0 : 14)
                                    .animation(reduceMotion ? nil : .smooth(duration: 0.4).delay(Double(index) * 0.05),
                                               value: cardsAppeared)

                                }
                            }
                            .padding(.horizontal)
                            .onAppear { cardsAppeared = true }
                        }
                        
                        if isExpanded && !monthlyGroups.isEmpty {
                            Text("Months")
                                .font(.headline)
                                .bold()
                                .padding(.horizontal)
                                .padding(.top, 10)
                            
                            VStack(spacing: 12) {
                                ForEach(monthlyGroups, id: \.key) { month in
                                    DisclosureGroup {
                                        VStack(spacing: 8) {
                                            ForEach(month.shifts) { shift in
                                                HStack {
                                                    VStack(alignment: .leading) {
                                                        Text(shift.date.formatted(.dateTime.weekday().month().day()))
                                                            .font(.subheadline)
                                                            .bold()
                                                        if let job = shift.job {
                                                            Label(job.name, systemImage: job.iconSymbolName)
                                                                .font(.caption2)
                                                                .foregroundColor(Color(hex: job.colorHex))
                                                        }
                                                        if let hours = shift.hoursWorked, let hourly = shift.hourlyAverage {
                                                            Text("\(hours.formatted(.number.precision(.fractionLength(0...2)))) hrs · \(hourly.formatted(.currency(code: "USD")))/hr")
                                                                .font(.caption2)
                                                                .foregroundStyle(.secondary)
                                                        }
                                                    }
                                                    Spacer()
                                                    Text(shift.totalEarnings, format: .currency(code: "USD"))
                                                        .font(.subheadline)
                                                        .bold()
                                                        .monospacedDigit()
                                                }
                                                .padding(.vertical, 4)
                                                Divider()
                                            }
                                        }
                                        .padding(.top, 8)
                                    } label: {
                                        let creditTotal = month.shifts.reduce(0) { $0 + $1.creditEarnings }
                                        let netCashTotal = month.shifts.reduce(0) { $0 + $1.netCash }
                                        let barTipOutTotal = month.shifts.reduce(0) { $0 + $1.barTipOut }
                                        let monthTotal = month.shifts.reduce(0) { $0 + $1.totalEarnings }

                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(month.date.formatted(.dateTime.month(.wide).year()))
                                                    .font(.headline)
                                                Text("\(month.shifts.count) shifts")
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                                Text("Credit \(creditTotal, format: .currency(code: "USD")) · Cash \(netCashTotal, format: .currency(code: "USD"))")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                if barTipOutTotal > 0 {
                                                    Text("Bar out \(barTipOutTotal, format: .currency(code: "USD"))")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            Spacer()
                                            Text(monthTotal, format: .currency(code: "USD"))
                                                .font(.headline)
                                                .monospacedDigit()
                                                .foregroundColor(.primary)
                                        }
                                    }
                                    .padding()
                                    .background(Color(UIColor.secondarySystemGroupedBackground))
                                    .cornerRadius(14)
                                }
                            }
                            .padding(.horizontal)
                        }

                        if isExpanded && !yearlyGroups.isEmpty {
                            Text("Years")
                                .font(.headline)
                                .bold()
                                .padding(.horizontal)
                                .padding(.top, 10)

                            VStack(spacing: 12) {
                                ForEach(yearlyGroups) { year in
                                    Button { yearToShow = year } label: {
                                        YearCardLabel(year: year)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Shows this year by month")
                                }
                            }
                            .padding(.horizontal)
                        }
                        }
                    }
                    .padding(.vertical, isExpanded ? 12 : 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if !isExpanded { onCompactHeightChange?(height + 128) }
                    }
                }
            }
            .scrollDisabled(!isExpanded)
            .scrollDismissesKeyboard(.immediately)
            .sheet(item: $shiftToEdit) { EditShiftSheet(shift: $0) }
            .sheet(item: $yearToShow) { YearBreakdownView(year: $0) }
            .protectEarnings()
            .safeAreaInset(edge: .bottom) { DeletionUndoBar() }
            .background(Color(uiColor: .systemGroupedBackground))
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .saveErrorAlert($deletionError)
            .navigationTitle("Shift History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { if let onClose { onClose() } else { dismiss() } }
                    }
                }
            }
            .toolbar(embedded ? .hidden : .automatic, for: .navigationBar)
            // Opens inside this panel rather than as a second pane on top of it.
            .navigationDestination(isPresented: Binding(
                get: { selectedWeekForBreakdown != nil },
                set: { if !$0 { selectedWeekForBreakdown = nil } }
            )) {
                if let week = selectedWeekForBreakdown {
                    WeekBreakdownView(week: week, embedded: true)
                }
            }
        }
    }
    
    private var isSearching: Bool {
        isExpanded && !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search job, note, tag, date or amount", text: $searchText)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        .padding(.horizontal)
    }

    /// Every shift that matches all the words typed, newest first.
    private var searchResults: some View {
        let tokens = Self.searchTokens(searchText)
        let matches = shifts.filter { shift in
            let haystack = ShiftSearchIndex.text(for: shift)
            return tokens.allSatisfy { haystack.contains($0) }
        }
        return LazyVStack(alignment: .leading, spacing: 10) {
            Text("\(matches.count) \(matches.count == 1 ? "shift" : "shifts")")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            if matches.isEmpty {
                Text("No shifts match “\(searchText)”.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            }
            ForEach(matches) { shift in
                VStack(alignment: .leading, spacing: 4) {
                    Text(shift.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                    Button {
                        isSearchFocused = false
                        shiftToEdit = shift
                    } label: {
                        HistoryShiftRow(shift: shift)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.98))
                    .shiftQuickActions(shift) { shiftToEdit = shift }
                }
            }
        }
        .padding(.horizontal)
    }

    /// The typed words, lowercased, with "$" and thousands separators dropped. Where the
    /// separator is a point (as in Germany), it's dropped only before a full group of three
    /// digits ("1.250,00"), so a typed "12.50" keeps its decimal point and still matches.
    static func searchTokens(_ text: String, locale: Locale = .current) -> [String] {
        var cleaned = text.lowercased().replacingOccurrences(of: "$", with: "")
        if let grouping = locale.groupingSeparator, !grouping.isEmpty {
            if grouping == ".",
               let regex = try? NSRegularExpression(pattern: "(?<=\\d)\\.(?=\\d{3}(?!\\d))") {
                cleaned = regex.stringByReplacingMatches(in: cleaned,
                    range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
            } else {
                cleaned = cleaned.replacingOccurrences(of: grouping, with: "")
            }
        }
        return cleaned.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private func deleteShifts(_ shiftsToDelete: [Shift]) {
        deletionError = ShiftDeletion.remove(shiftsToDelete, context: modelContext)
    }

    /// Shift count and hours, plus the hourly average across shifts with hours logged.
    private func weekWorkSummary(_ weekShifts: [Shift]) -> some View {
        let count = weekShifts.count
        let hours = weekShifts.reduce(0) { $0 + ($1.hoursWorked ?? 0) }
        let hourly = TipTrackSiriRules.hourlyAverage(
            earningsAndHours: weekShifts.map { ($0.totalEarnings, $0.hoursWorked) })
        let counts = hours > 0
            ? "\(count) \(count == 1 ? "shift" : "shifts") · \(hours.formatted(.number.precision(.fractionLength(0...2)))) hrs"
            : "\(count) \(count == 1 ? "shift" : "shifts")"
        let rate = hourly.map { "\($0.formatted(.currency(code: "USD")))/hr" }
        // One line when it fits, so the tile stays compact; two lines otherwise.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                Text(counts)
                if let rate { Text(" · \(rate)").fontWeight(.semibold) }
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                Text(counts)
                if let rate { Text(rate).fontWeight(.semibold) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }
}

// MARK: - Month Breakdown
struct MonthBreakdownView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let month: (key: String, date: Date, shifts: [Shift])
    @State private var shiftToEdit: Shift?

    private struct DayGroup: Identifiable {
        let date: Date
        let shifts: [Shift]
        var id: Date { date }
    }

    private struct WeekGroup: Identifiable {
        let startDate: Date
        let days: [DayGroup]
        var id: Date { startDate }

        var shifts: [Shift] {
            days.flatMap(\.shifts)
        }
    }

    private var activeShifts: [Shift] {
        // Checks the month again, so a shift moved to another month in an edit leaves it.
        month.shifts.filter { $0.deletedAt == nil && Calendar.current.isDate($0.date, equalTo: month.date, toGranularity: .month) }
            .sorted { $0.date > $1.date }
    }

    private var groupedWeeks: [WeekGroup] {
        let calendar = Calendar.preferredWeek
        return Dictionary(grouping: activeShifts) { shift in
            let day = calendar.startOfDay(for: shift.date)
            let weekday = calendar.component(.weekday, from: day)
            let daysSinceWeekStart = (weekday - calendar.firstWeekday + 7) % 7
            return calendar.date(byAdding: .day, value: -daysSinceWeekStart, to: day) ?? day
        }
        .map { weekStart, weekShifts in
            let days = Dictionary(grouping: weekShifts) { calendar.startOfDay(for: $0.date) }
                .map { DayGroup(date: $0.key, shifts: $0.value.sorted { $0.date > $1.date }) }
                .sorted { $0.date < $1.date }
            return WeekGroup(startDate: weekStart, days: days)
        }
        .sorted { $0.startDate > $1.startDate }
    }

    var body: some View {
        NavigationStack {
            Group {
                if groupedWeeks.isEmpty {
                    ContentUnavailableView("No Shifts This Month", systemImage: "calendar",
                        description: Text("There are no logged shifts for this month."))
                } else {
                    List {
                        Section {
                            HStack {
                                Label("Monthly Total", systemImage: "banknote")
                                Spacer()
                                Text(activeShifts.reduce(0) { $0 + $1.totalEarnings },
                                     format: .currency(code: "USD"))
                                    .font(.headline)
                                    .monospacedDigit()
                                Image(systemName: "info.circle")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .explainsTotal(month.date.formatted(.dateTime.month(.wide).year())) {
                                activeShifts.map(\.earningsRecord)
                            }
                        }

                        ForEach(groupedWeeks) { week in
                            Section {
                                ForEach(week.days) { day in
                                    HStack {
                                        Text(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .textCase(.uppercase)
                                    }
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 10, leading: 4, bottom: 0, trailing: 0))

                                    ForEach(day.shifts) { shift in
                                        Button { shiftToEdit = shift } label: {
                                            monthlyShiftRow(shift)
                                        }
                                        .buttonStyle(.plain)
                                        .shiftQuickActions(shift) { shiftToEdit = shift }
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(Color.clear)
                                        .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                                    }
                                }
                            } header: {
                                weekHeader(week)
                                    .textCase(nil)
                            }
                        }
                    }
                }
            }
            .protectEarnings()
            .safeAreaInset(edge: .bottom) { DeletionUndoBar() }
            .navigationTitle(month.date.formatted(.dateTime.month(.wide).year()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $shiftToEdit) { EditShiftSheet(shift: $0) }
        }
    }

    private func weekHeader(_ week: WeekGroup) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Week of \(week.startDate.formatted(.dateTime.month(.abbreviated).day()))")

            Spacer()

            Text("\(week.shifts.count) \(week.shifts.count == 1 ? "shift" : "shifts") · \(week.shifts.reduce(0) { $0 + $1.totalEarnings }, format: .currency(code: "USD"))")
                .monospacedDigit()
                .explainsTotal("Week of \(week.startDate.formatted(.dateTime.month(.abbreviated).day()))") {
                    week.shifts.map(\.earningsRecord)
                }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func monthlyShiftRow(_ shift: Shift) -> some View {
        HistoryShiftRow(shift: shift)
    }

}

// MARK: - 11. Week Breakdown View & Edit Shift Sheet
struct WeekBreakdownView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let week: (key: String, date: Date, shifts: [Shift])
    /// Pushed inside another navigation stack, which supplies the back button.
    var embedded = false
    @State private var deletionError: String?
    @State private var shiftToEdit: Shift? = nil
    
    private var daysInWeek: [Date] {
        let cal = Calendar.preferredWeek
        var comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: week.date)
        comps.weekday = cal.firstWeekday
        guard let weekStart = cal.date(from: comps) else { return [] }
        return (0...6).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
    }
    
    var body: some View {
        if embedded {
            breakdownList
        } else {
            NavigationStack {
                breakdownList
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    private var breakdownList: some View {
            List {
                let weekShifts = week.shifts.filter { $0.deletedAt == nil }
                Section {
                    HStack {
                        Label("Week Total", systemImage: "banknote")
                        Spacer()
                        Text(weekShifts.reduce(0) { $0 + $1.totalEarnings }, format: .currency(code: "USD"))
                            .font(.headline)
                            .monospacedDigit()
                        Image(systemName: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .explainsTotal("Week of \(week.date.formatted(.dateTime.month(.abbreviated).day()))") {
                        weekShifts.map(\.earningsRecord)
                    }
                }
                ForEach(daysInWeek, id: \.self) { day in
                    let dailyShifts = week.shifts.filter { $0.deletedAt == nil && Calendar.preferredWeek.isDate($0.date, inSameDayAs: day) }
                    
                    Section(header: Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))) {
                        if dailyShifts.isEmpty {
                            Text("No shifts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 2, leading: 17, bottom: 2, trailing: 0))
                        } else {
                            ForEach(dailyShifts) { shift in
                                Button {
                                    shiftToEdit = shift
                                } label: {
                                    HistoryShiftRow(shift: shift)
                                }
                                .buttonStyle(.plain)
                                .shiftQuickActions(shift) { shiftToEdit = shift }
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        deletionError = ShiftDeletion.remove([shift], context: modelContext)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .protectEarnings()
            .safeAreaInset(edge: .bottom) { DeletionUndoBar() }
            .saveErrorAlert($deletionError)
            .navigationTitle("Week Breakdown")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $shiftToEdit) { shift in
                EditShiftSheet(shift: shift)
            }
    }
}

struct EditShiftSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Job.name) private var jobs: [Job]
    
    let shift: Shift
    
    @State private var shiftDate: Date = Date()
    @State private var selectedJob: Job? = nil
    @State private var creditInput: String = ""
    @State private var cashInput: String = ""
    @State private var barTipOutInput: String = ""
    @State private var hoursWorkedInput: String = ""
    @State private var hourlyRateInput: String = ""
    @State private var notesInput: String = ""
    @State private var includeInInsights = true
    @State private var tagsInput: [String] = []
    @State private var tagSuggestions: [String] = []
    @State private var startInput: Date?
    @State private var endInput: Date?
    @State private var breakInput = 0
    @FocusState private var isEditingTag: Bool
    @State private var pendingTag = ""
    /// The times and break hours were last worked out from, so only a real change refills them.
    @State private var timesBaseline: TimesKey?
    @AppStorage(FeatureKeys.shiftTags) private var shiftTagsEnabled = false
    @AppStorage(FeatureKeys.shiftTimes) private var shiftTimesEnabled = false
    @AppStorage(FeatureKeys.dayEndsAt) private var dayEndsAt = 0
    @AppStorage(FeatureKeys.shiftNotes) private var shiftNotesEnabled = false
    @AppStorage(FeatureKeys.hourlyPayEnabled) private var hourlyPayEnabled = true
    @AppStorage(FeatureKeys.receipts) private var receiptFeatures = false
    @State private var receiptImage: UIImage?
    @State private var receiptChanged = false
    @State private var isShowingReceiptScanner = false
    @State private var isShowingShareSummary = false
    @State private var saveError: String?
    /// The shift as it was loaded, so Cancel and swipe-down know whether anything changed.
    @State private var original: EditSnapshot?
    @State private var isConfirmingDiscard = false
    @State private var isConfirmingDelete = false
    @FocusState private var focusedField: EditField?

    /// The text fields in the order the keyboard's arrows move through them.
    private enum EditField: Hashable {
        case credit, cash, tipOut, hours, rate, notes
    }

    /// Compares what would be saved, not the typed text, so "100" and "100.00" match.
    private struct EditSnapshot: Equatable {
        var date: Date
        var jobID: UUID?
        var credit, cash, tipOut, hours, rate: AmountKey
        var notes: String
        var includeInInsights: Bool
        var tags: String
        var start: Date?
        var end: Date?
        var breakMinutes: Int

        init(date: Date, jobID: UUID?, credit: String, cash: String, tipOut: String,
             hours: String, rate: String, notes: String, includeInInsights: Bool,
             tags: [String], start: Date?, end: Date?, breakMinutes: Int) {
            self.tags = ShiftTags.encode(tags)
            // Times compare as clock times, as the pickers show them.
            let minute: (Date?) -> Date? = { $0.map { Date(timeIntervalSinceReferenceDate:
                ($0.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60) } }
            self.start = minute(start)
            self.end = minute(end)
            self.breakMinutes = start == nil ? 0 : breakMinutes
            // To the minute, as the picker shows it: a logged time's seconds aren't an edit.
            self.date = Date(timeIntervalSinceReferenceDate:
                (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
            self.jobID = jobID
            self.credit = AmountKey(credit)
            self.cash = AmountKey(cash)
            self.tipOut = AmountKey(tipOut)
            self.hours = AmountKey(hours)
            self.rate = AmountKey(rate)
            self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            self.includeInInsights = includeInInsights
        }
    }

    /// A parsed amount, or the raw text when it can't be parsed (which always counts as a change).
    private enum AmountKey: Equatable {
        case value(Double)
        case invalid(String)

        init(_ text: String) {
            if let value = TipTrackSiriRules.inputAmount(text) { self = .value(value) } else { self = .invalid(text) }
        }
    }

    private var currentSnapshot: EditSnapshot {
        EditSnapshot(date: shiftDate, jobID: selectedJob?.id, credit: creditInput, cash: cashInput,
            tipOut: barTipOutInput, hours: hoursWorkedInput, rate: hourlyRateInput, notes: notesInput,
            includeInInsights: includeInInsights, tags: tagsInput, start: startInput, end: endInput,
            breakMinutes: breakInput)
    }

    private var hasChanges: Bool {
        guard let original else { return false }
        return receiptChanged || original != currentSnapshot
            || !pendingTag.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var showsNotes: Bool { shiftNotesEnabled || !shift.notes.isEmpty }
    // Existing tags and times stay visible and editable even with the feature turned off.
    private var showsTags: Bool { shiftTagsEnabled || !shift.tags.isEmpty }
    private var showsTimes: Bool { shiftTimesEnabled || shift.startTime != nil }

    private struct TimesKey: Equatable {
        var start: Date?
        var end: Date?
        var breakMinutes: Int
    }

    private var timesKey: TimesKey { TimesKey(start: startInput, end: endInput, breakMinutes: breakInput) }

    private func applyTimesToHours() {
        // Loading the shift isn't an edit; every change after that, even back to how it was, is.
        guard original != nil, timesKey != timesBaseline else { return }
        timesBaseline = timesKey
        guard let startInput, let endInput else { return }
        let times = ShiftTimes.resolve(day: shiftDate, start: startInput, end: endInput, cutoffHour: dayEndsAt)
        // A break as long as the shift leaves no hours to keep.
        hoursWorkedInput = ShiftTimes.hours(start: times.start, end: times.end, breakMinutes: breakInput)
            .map(Self.decimal) ?? ""
    }

    private var fieldOrder: [EditField] {
        var fields: [EditField] = [.credit, .cash, .tipOut, .hours]
        if hourlyPayEnabled { fields.append(.rate) }
        if showsNotes { fields.append(.notes) }
        return fields
    }

    private func moveFocus(by offset: Int) {
        guard let current = focusedField, let index = fieldOrder.firstIndex(of: current) else { return }
        let next = index + offset
        guard fieldOrder.indices.contains(next) else { return }
        focusedField = fieldOrder[next]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ShiftDetailsSummary(
                        name: selectedJob?.name ?? "Unassigned",
                        symbol: selectedJob?.iconSymbolName ?? "briefcase.fill",
                        color: selectedJob.map { Color(hex: $0.colorHex) } ?? .accentColor,
                        total: summaryTotal,
                        hours: TipTrackSiriRules.inputAmount(hoursWorkedInput) ?? 0
                    )
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                Section {
                    DatePicker("Shift Date", selection: $shiftDate, displayedComponents: [.date, .hourAndMinute])
                    
                    Picker("Job", selection: $selectedJob) {
                        Text("None").tag(Job?.none)
                        ForEach(jobs) { job in
                            Label(job.name, systemImage: job.iconSymbolName)
                                .foregroundStyle(Color(hex: job.colorHex)).tag(Job?.some(job))
                        }
                    }
                } header: {
                    FormSectionHeader("Shift Details", systemImage: "calendar", color: .blue)
                }

                Section {
                    HStack {
                        Text("Credit Tips")
                        Spacer()
                        TextField("0.00", text: $creditInput)
                            .keyboardType(.decimalPad)
                            .focused($focusedField, equals: .credit)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    HStack {
                        Text("Cash Tips")
                        Spacer()
                        TextField("0.00", text: $cashInput)
                            .keyboardType(.decimalPad)
                            .focused($focusedField, equals: .cash)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    HStack {
                        Text("Tip Out")
                        Spacer()
                        TextField("0.00", text: $barTipOutInput)
                            .keyboardType(.decimalPad)
                            .focused($focusedField, equals: .tipOut)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    FormSectionHeader("Tips", systemImage: "dollarsign", color: .green)
                }

                Section {
                    HStack {
                        Text("Hours Worked")
                        Spacer()
                        TextField("Optional", text: $hoursWorkedInput)
                            .keyboardType(.decimalPad)
                            .focused($focusedField, equals: .hours)
                            .multilineTextAlignment(.trailing)
                    }

                    if hourlyPayEnabled {
                        HStack {
                            Text("Hourly Rate")
                            Spacer()
                            TextField("Optional", text: $hourlyRateInput)
                                .keyboardType(.decimalPad)
                                .focused($focusedField, equals: .rate)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    if showsTimes {
                        ShiftTimesRow(start: $startInput, end: $endInput, breakMinutes: $breakInput) {
                            ShiftTimesRow.defaultTimes(now: shiftDate)
                        }
                    }
                } header: {
                    FormSectionHeader("Hours & Pay", systemImage: "clock", color: .orange)
                } footer: {
                    if showsTimes, startInput != nil {
                        Text("Hours fill in from your start and end times, less the break. You can still change them.")
                    }
                }
                .onChange(of: startInput) { _, _ in applyTimesToHours() }
                .onChange(of: endInput) { _, _ in applyTimesToHours() }
                .onChange(of: breakInput) { _, _ in applyTimesToHours() }
                if showsTags {
                    Section {
                        ShiftTagRow(tags: $tagsInput, suggestions: tagSuggestions, isEditing: $isEditingTag, newTag: $pendingTag)
                    } header: {
                        FormSectionHeader("Tags", systemImage: "tag", color: .pink)
                    }
                }
                // Keep an existing note editable even after notes are turned off.
                if showsNotes {
                    Section {
                        TextField("Private party, slow night, covered a shift…", text: $notesInput, axis: .vertical)
                            .lineLimit(1...5)
                            .focused($focusedField, equals: .notes)
                    } header: {
                        FormSectionHeader("Notes", systemImage: "note.text", color: .yellow)
                    }
                }
                Section {
                    Toggle("Show in Best Shifts", isOn: $includeInInsights)
                } header: {
                    FormSectionHeader("Insights", systemImage: "chart.bar", color: .teal)
                } footer: {
                    Text("Turn off to keep an unusual shift off the Best shifts list in Insights. It still counts toward your totals, pace and rankings.")
                }
                if receiptFeatures {
                    Section {
                        if let receiptImage {
                            Image(uiImage: receiptImage).resizable().scaledToFit().frame(maxHeight: 220)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        Button {
                            isShowingReceiptScanner = true
                        } label: {
                            Label(receiptImage == nil ? "Attach or Scan Receipt" : "Replace Receipt", systemImage: "doc.viewfinder")
                        }
                    } header: {
                        FormSectionHeader("Checkout Slip", systemImage: "doc.text", color: .purple)
                    }
                }
                Section {
                    Button(role: .destructive) {
                        focusedField = nil
                        isConfirmingDelete = true
                    } label: {
                        Text("Delete Shift").frame(maxWidth: .infinity)
                    }
                    .disabled(PrivacyManager.shared.hidden)
                }
            }
            .listSectionSpacing(.custom(12))
            .contentMargins(.top, 8, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, 44)
            .protectEarnings()
            .navigationTitle("Edit Shift")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                // Load once: coming back from the scanner or share sheet must not wipe edits.
                guard original == nil else { return }
                shiftDate = shift.date
                selectedJob = shift.job
                creditInput = Self.money(shift.creditTip)
                cashInput = Self.money(shift.cashTip)
                barTipOutInput = Self.money(shift.barTipOut)
                hoursWorkedInput = shift.hoursWorked.map(Self.decimal) ?? ""
                hourlyRateInput = shift.hourlyRate > 0 ? Self.money(shift.hourlyRate) : ""
                notesInput = shift.notes
                includeInInsights = !shift.hiddenFromInsights
                tagsInput = shift.tagList
                startInput = shift.startTime
                endInput = shift.endTime
                breakInput = shift.breakMinutes
                timesBaseline = TimesKey(start: shift.startTime, end: shift.endTime, breakMinutes: shift.breakMinutes)
                if showsTags {
                    let tagged = (try? modelContext.fetch(FetchDescriptor<Shift>(
                        predicate: #Predicate { $0.tags != "" && $0.deletedAt == nil }))) ?? []
                    tagSuggestions = ShiftTags.recent(tagged.map { ($0.date, $0.tags) })
                }
                receiptImage = ReceiptStore.image(named: shift.receiptImageName)
                original = EditSnapshot(date: shift.date, jobID: shift.job?.id,
                    credit: Self.money(shift.creditTip), cash: Self.money(shift.cashTip),
                    tipOut: Self.money(shift.barTipOut), hours: shift.hoursWorked.map(Self.decimal) ?? "",
                    rate: shift.hourlyRate > 0 ? Self.money(shift.hourlyRate) : "",
                    notes: shift.notes, includeInInsights: !shift.hiddenFromInsights,
                    tags: shift.tagList, start: shift.startTime, end: shift.endTime, breakMinutes: shift.breakMinutes)
            }
            // Swipe-down can't quietly throw away edits; Cancel asks first instead.
            .interactiveDismissDisabled(hasChanges)
            .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) { }
            }
            .confirmationDialog("Delete this shift?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete Shift", role: .destructive, action: deleteShift)
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("You can restore it from Recently Deleted in Settings.")
            }
            .sheet(isPresented: $isShowingReceiptScanner) {
                ReceiptScannerView(preferredReportType: ShiftReportType(rawValue: selectedJob?.receiptPOS ?? "") ?? .automatic) { scanned in
                    receiptImage = scanned.image
                    receiptChanged = true
                    if let value = scanned.credit { creditInput = Self.money(value) }
                    if let value = scanned.cash { cashInput = Self.money(value) }
                    if let value = scanned.tipOut { barTipOutInput = Self.money(value) }
                    if let value = scanned.hours { hoursWorkedInput = Self.decimal(value) }
                }
            }
            .alert("Couldn't Save Shift", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { }
            } message: { Text(saveError ?? "") }
            .sheet(isPresented: $isShowingShareSummary) {
                ShareShiftSummaryView(shift: shift)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges {
                            focusedField = nil
                            isConfirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Button("Previous Field", systemImage: "chevron.up") { moveFocus(by: -1) }
                        .disabled(focusedField == fieldOrder.first)
                    Button("Next Field", systemImage: "chevron.down") { moveFocus(by: 1) }
                        .disabled(focusedField == fieldOrder.last)
                    Spacer()
                    Button("Done") { focusedField = nil }
                        .fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingShareSummary = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share Shift Summary")
                }
                SaveToolbarItem(isDisabled: PrivacyManager.shared.hidden, action: saveChanges)
            }
        }
    }

    /// Moves the shift to Recently Deleted, the same as deleting it from History.
    private func deleteShift() {
        if let error = ShiftDeletion.remove([shift], context: modelContext) {
            saveError = error
        } else {
            dismiss()
        }
    }

    /// "100.50" rather than "100.5", in the person's decimal style so it reads back the same.
    nonisolated private static func money(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2...4)).grouping(.never))
    }

    nonisolated private static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never))
    }

    private var summaryTotal: Double {
        let credit = TipTrackSiriRules.inputAmount(creditInput) ?? 0
        let cash = TipTrackSiriRules.inputAmount(cashInput) ?? 0
        let tipOut = TipTrackSiriRules.inputAmount(barTipOutInput) ?? 0
        let hours = TipTrackSiriRules.inputAmount(hoursWorkedInput) ?? 0
        let rate = hourlyPayEnabled ? (TipTrackSiriRules.inputAmount(hourlyRateInput) ?? 0) : shift.hourlyRate
        let total = credit + cash - tipOut + hours * rate
        return total.isFinite ? total : 0
    }

    private func saveChanges() {
        guard let credit = TipTrackSiriRules.inputAmount(creditInput),
              let cash = TipTrackSiriRules.inputAmount(cashInput),
              let tipOut = TipTrackSiriRules.inputAmount(barTipOutInput),
              let hours = TipTrackSiriRules.inputAmount(hoursWorkedInput),
              let rate = hourlyPayEnabled ? TipTrackSiriRules.inputAmount(hourlyRateInput) : shift.hourlyRate,
              (credit + hours * rate + (cash - tipOut)).isFinite else {
            saveError = "Enter valid, nonnegative amounts and hours before saving."
            return
        }
        let previousReceipt = shift.receiptImageName
        var replacementReceipt: String?
        if receiptChanged, let receiptImage {
            guard let name = ReceiptStore.save(receiptImage, shiftID: UUID()) else {
                saveError = "The checkout slip could not be saved. Your changes are still here. Please try again."
                return
            }
            replacementReceipt = name
        }
        if shift.date != shiftDate || shift.job?.id != selectedJob?.id {
            shift.scheduledEventID = nil
        }
        shift.date = shiftDate
        shift.job = selectedJob
        shift.creditTip = credit
        shift.cashTip = cash
        shift.barTipOut = tipOut
        shift.hoursWorked = hours > 0 ? hours : nil
        shift.hourlyRate = rate
        shift.notes = notesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        shift.hiddenFromInsights = !includeInInsights
        // Only touch the 1.7 fields when they changed, so an untouched shift stays as it was.
        let finalTags = ShiftTagRow.including(pendingTag, in: tagsInput)
        if let original, original.tags != ShiftTags.encode(finalTags) {
            shift.tags = ShiftTags.encode(finalTags)
        }
        if let original, original.start != currentSnapshot.start || original.end != currentSnapshot.end
            || original.breakMinutes != currentSnapshot.breakMinutes || original.date != currentSnapshot.date {
            if let startInput, let endInput {
                let times = ShiftTimes.resolve(day: shiftDate, start: startInput, end: endInput, cutoffHour: dayEndsAt)
                shift.startTime = times.start
                shift.endTime = times.end
                shift.breakMinutes = breakInput
            } else {
                shift.startTime = nil
                shift.endTime = nil
                shift.breakMinutes = 0
            }
        }
        shift.sourceFingerprint = nil
        if let replacementReceipt { shift.receiptImageName = replacementReceipt }
        do {
            try modelContext.save()
            if replacementReceipt != nil { ReceiptStore.remove(named: previousReceipt) }
            Haptics.success()
            dismiss()
        } catch {
            ReceiptStore.remove(named: replacementReceipt)
            modelContext.rollback()
            saveError = "Your changes could not be saved. Please try again. \(error.localizedDescription)"
        }
    }

}

/// Save in its own prominent glass capsule on iOS 26 and later, apart from Share, so the
/// main action stands out. Earlier systems keep the standard confirmation button.
private struct SaveToolbarItem: ToolbarContent {
    let isDisabled: Bool
    let action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            // A fixed spacer splits Save from Share; the system draws the prominent glass.
            // (Hiding the shared background here left Save as white text on nothing.)
            ToolbarSpacer(.fixed, placement: .confirmationAction)
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: action)
                    .buttonStyle(.glassProminent)
                    .tint(.accentColor)
                    .disabled(isDisabled)
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: action)
                    .disabled(isDisabled)
            }
        }
    }
}


/// Each shift's searchable text, built once and reused until the shift changes, so typing
/// in History search stays quick with thousands of shifts.
@MainActor
enum ShiftSearchIndex {
    private struct Signature: Equatable {
        let date: Date
        let job: String
        let notes: String
        let tags: String
        let credit, cash, tipOut, hours, rate: Double
    }

    private static var cache: [UUID: (signature: Signature, text: String)] = [:]

    static func text(for shift: Shift) -> String {
        let signature = Signature(date: shift.date, job: shift.job?.name ?? "Unassigned", notes: shift.notes, tags: shift.tags,
            credit: shift.creditTip, cash: shift.cashTip, tipOut: shift.barTipOut,
            hours: shift.hoursWorked ?? 0, rate: shift.hourlyRate)
        if let entry = cache[shift.id], entry.signature == signature { return entry.text }
        let text = build(shift, job: signature.job)
        cache[shift.id] = (signature, text)
        return text
    }

    /// Job, note, spelled-out date and plain amounts, lowercased, for matching search words.
    private static func build(_ shift: Shift, job: String) -> String {
        let words = [
            job,
            shift.notes,
            shift.tags.replacingOccurrences(of: ",", with: " "),
            shift.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()),
            shift.date.formatted(.dateTime.month(.abbreviated)),
        ]
        // Both "12.50" and the local style (e.g. "12,50"), without thousands separators.
        let amounts = [shift.totalEarnings, shift.creditTip, shift.cashTip].flatMap { amount in
            [String(format: "%.2f", amount),
             amount.formatted(.number.precision(.fractionLength(2)).grouping(.never))]
        }
        return (words + amounts).joined(separator: " ").lowercased()
    }
}

/// One year of shifts for the History Years list.
struct YearGroup: Identifiable {
    let year: Int
    let shifts: [Shift]
    var id: Int { year }
}

/// A year card styled like the month cards: shifts, credit · cash, tip out and the total.
private struct YearCardLabel: View {
    let year: YearGroup

    var body: some View {
        let credit = year.shifts.reduce(0) { $0 + $1.creditEarnings }
        let netCash = year.shifts.reduce(0) { $0 + $1.netCash }
        let tipOut = year.shifts.reduce(0) { $0 + $1.barTipOut }
        let total = year.shifts.reduce(0) { $0 + $1.totalEarnings }
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(year.year))
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("\(year.shifts.count) shifts")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("Credit \(credit, format: .currency(code: "USD")) · Cash \(netCash, format: .currency(code: "USD"))")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor.opacity(0.6))
                if tipOut > 0 {
                    Text("Bar out \(tipOut, format: .currency(code: "USD"))")
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor.opacity(0.6))
                }
            }
            Spacer()
            Text(total, format: .currency(code: "USD"))
                .font(.headline)
                .monospacedDigit()
                .foregroundColor(.primary)
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
        }
        .padding()
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .cornerRadius(14)
        .contentShape(Rectangle())
    }
}

/// A year by month: the year's total (tap to see how it adds up) and each month, which opens
/// that month's breakdown.
struct YearBreakdownView: View {
    @Environment(\.dismiss) private var dismiss
    let year: YearGroup
    @State private var monthToShow: MonthPick?

    private struct MonthPick: Identifiable {
        let key: String
        let date: Date
        let shifts: [Shift]
        var id: String { key }
    }

    // Checks the year again, so a shift moved to another year in an edit leaves this total.
    private var activeShifts: [Shift] {
        year.shifts.filter { $0.deletedAt == nil && Calendar.current.component(.year, from: $0.date) == year.year }
    }

    private var months: [MonthPick] {
        let cal = Calendar.current
        return Dictionary(grouping: activeShifts) { cal.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            .map { MonthPick(key: "\(year.year)-\(cal.component(.month, from: $0.key))", date: $0.key, shifts: $0.value) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label("Year Total", systemImage: "banknote")
                        Spacer()
                        Text(activeShifts.reduce(0) { $0 + $1.totalEarnings }, format: .currency(code: "USD"))
                            .font(.headline)
                            .monospacedDigit()
                        Image(systemName: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .explainsTotal(String(year.year)) { activeShifts.map(\.earningsRecord) }
                }
                Section("Months") {
                    ForEach(months) { month in
                        Button { monthToShow = month } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(month.date.formatted(.dateTime.month(.wide)))
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(month.shifts.count) shifts · Credit \(month.shifts.reduce(0) { $0 + $1.creditEarnings }, format: .currency(code: "USD")) · Cash \(month.shifts.reduce(0) { $0 + $1.netCash }, format: .currency(code: "USD"))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Text(month.shifts.reduce(0) { $0 + $1.totalEarnings }, format: .currency(code: "USD"))
                                    .font(.subheadline.bold())
                                    .monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .protectEarnings()
            .navigationTitle(String(year.year))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $monthToShow) { month in
                MonthBreakdownView(month: (key: month.key, date: month.date, shifts: month.shifts))
            }
        }
    }
}
