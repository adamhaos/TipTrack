import SwiftUI
import SwiftData

extension Shift {
    var earningsRecord: EarningsRecord {
        EarningsRecord(id: id, date: date, earnings: totalEarnings, hours: hoursWorked,
            jobID: job?.id, jobName: job?.name ?? "Unassigned", notes: notes, isHidden: hiddenFromInsights,
            creditTips: creditTip, cashTips: cashTip, tipOut: barTipOut, wages: basePay, tags: tagList)
    }
}

struct EarningsInsightsView: View {
    /// Where to scroll on open, from a dashboard insight or a post-save note.
    var initialSection: InsightsSection? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var shiftToEdit: Shift?
    /// The year the "This year" card shows; nil means the newest year with shifts.
    @State private var chosenYear: Int?
    @Query private var jobs: [Job]
    @Query(filter: #Predicate<Shift> { $0.deletedAt == nil }, sort: \Shift.date, order: .reverse) private var shifts: [Shift]

    var body: some View {
        // Every shift counts toward pace and rankings; hiding only keeps one out of Best shifts.
        let records = shifts.map(\.earningsRecord).filter { $0.date <= Date() }
        let hidden = shifts.filter(\.hiddenFromInsights)
        let calendar = Calendar.preferredWeek
        let best = records.filter { !$0.isHidden && ($0.hours ?? 0) > 0 }.sorted {
            let left = $0.earnings / ($0.hours ?? 1)
            let right = $1.earnings / ($1.hours ?? 1)
            return left == right ? $0.date > $1.date : left > right
        }
        let timedCount = records.filter { !$0.isHidden && ($0.hours ?? 0) > 0 }.count
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section("How am I doing?") {
                    if let comparison = EarningsInsights.comparison(records, now: Date(), calendar: calendar) {
                        paceCard(comparison)
                            .id(InsightsSection.pace)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        Text("Through \(Date().formatted(.dateTime.weekday(.wide))), compared with the same days in \(comparison.weeks) logged weeks from the last four weeks. Based on logged earnings, including wages and tip-out.")
                            .font(.caption).foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                    } else {
                        Text("Log shifts in at least two of the previous four weeks to see your usual pace.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    if !best.isEmpty {
                        // The top three side by side to save room; large text stacks them.
                        let layout = textSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                        layout {
                            ForEach(Array(best.prefix(3))) { record in
                                bestShiftTile(record)
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .padding(1)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                        .id(InsightsSection.bestShifts)
                    }
                    if best.isEmpty {
                        // Timed shifts exist but every one is hidden: point to the Hidden section instead.
                        Text(records.contains { ($0.hours ?? 0) > 0 }
                            ? "All your timed shifts are hidden from Best shifts. Show one below to bring it back."
                            : "Add hours to your logged shifts to discover your best shifts.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Best shifts · per hour")
                } footer: {
                    if timedCount > 0 {
                        Text(confidence(timedCount, noun: "timed shift", prefix: "Ranked from"))
                    }
                }
                rankingSection("Best jobs · per hour", records: records, byWeekday: false, calendar: calendar)
                rankingSection("Best weekdays · per hour", records: records, byWeekday: true, calendar: calendar)
                tagRankingSection(records)
                yearSection(records, calendar: calendar)
                if !hidden.isEmpty {
                    Section {
                        ForEach(hidden) { shift in
                            HStack {
                                // Plain style keeps this tap separate from the Show button.
                                Button { shiftToEdit = shift } label: {
                                    HStack(spacing: 12) {
                                        jobBadge(shift.job?.id)
                                        VStack(alignment: .leading, spacing: 4) {
                                            jobAndNotes(shift.job?.name ?? "Unassigned", notes: shift.notes)
                                            Text(shift.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens the shift")
                                Button("Show") { setHidden(false, id: shift.id) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    } header: {
                        Text("Hidden from Best Shifts")
                    } footer: {
                        Text("These shifts still count toward your totals and history.")
                    }
                }
                Section {
                    Text("Rankings use all logged shifts with recorded hours. Job and weekday averages divide total earnings by total hours; shifts without hours are excluded. Hidden shifts still count here; they're only left out of Best shifts. A small number of shifts may not represent your usual results.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .task {
                guard let initialSection else { return }
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation { proxy.scrollTo(initialSection, anchor: .top) }
            }
            }
            .protectEarnings()
            .safeAreaInset(edge: .bottom) { DeletionUndoBar() }
            .sheet(item: $shiftToEdit) { EditShiftSheet(shift: $0) }
            .navigationDestination(for: RankSelection.self) { RankedShiftsView(selection: $0) }
            .navigationTitle("Insights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    /// The workplace with the shift's note beside it; the note gives way first when space runs short.
    private func jobAndNotes(_ jobName: String, notes: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(jobName).font(.headline).layoutPriority(1)
            if !notes.isEmpty {
                Text(notes)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    /// A compact Best shifts tile: job badge, date, hourly rate and total.
    private func bestShiftTile(_ record: EarningsRecord) -> some View {
        let job = record.jobID.flatMap { id in jobs.first { $0.id == id } }
        let color = job.map { Color(hex: $0.colorHex) } ?? Color.secondary
        let hourly = record.earnings / (record.hours ?? 1)
        return Button { openShift(record.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    jobBadge(record.jobID, size: 24)
                    Text(record.date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text("\(hourly.formatted(.currency(code: "USD")))/hr")
                    .font(.subheadline.weight(.bold))
                    .padding(.top, 3)
                Text(record.earnings, format: .currency(code: "USD"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
                .strokeBorder(color.opacity(0.45), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .foregroundStyle(.primary)
        .contextMenu {
            Button("Hide from Best Shifts", systemImage: "eye.slash") { setHidden(true, id: record.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.jobName)\(record.notes.isEmpty ? "" : ", \(record.notes)"), \(record.date.formatted(date: .abbreviated, time: .omitted)), \(hourly.formatted(.currency(code: "USD"))) per hour, \(record.earnings.formatted(.currency(code: "USD"))) total")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the shift")
        .accessibilityAction { openShift(record.id) }
        .accessibilityAction(named: "Hide from Best Shifts") { setHidden(true, id: record.id) }
    }

    private func openShift(_ id: UUID) {
        shiftToEdit = shifts.first { $0.id == id }
    }

    private func setHidden(_ hidden: Bool, id: UUID) {
        guard let shift = shifts.first(where: { $0.id == id }) else { return }
        withAnimation {
            shift.hiddenFromInsights = hidden
        }
        do {
            try modelContext.save()
            Haptics.tap()
        } catch {
            modelContext.rollback()
        }
    }

    /// "Based on 4 timed shifts", with a limited-data note under three.
    private func confidence(_ count: Int, noun: String, prefix: String = "Based on") -> String {
        let base = "\(prefix) \(count) \(noun)\(count == 1 ? "" : "s")"
        return count < 3 ? base + " · limited data" : base
    }

    private func rankingSection(_ title: String, records: [EarningsRecord], byWeekday: Bool, calendar: Calendar) -> some View {
        let ranks = Array(EarningsInsights.rankings(records, byWeekday: byWeekday, calendar: calendar).prefix(3))
        // Rankings are sorted by hourly rate, so the first one sets the full bar length.
        let top = ranks.first?.hourly ?? 0
        return Section(title) {
            ForEach(Array(ranks.enumerated()), id: \.element.id) { index, rank in
                let job = byWeekday ? nil : jobs.first { $0.id.uuidString == rank.id }
                let tint = job.map { Color(hex: $0.colorHex) } ?? Color.accentColor
                NavigationLink(value: RankSelection(id: rank.id, name: rank.name, byWeekday: byWeekday)) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        if byWeekday {
                            weekdayBadge(rank.id, calendar: calendar)
                        } else {
                            jobBadge(job?.id, size: 26)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rank.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(confidence(rank.count, noun: "timed shift"))
                                .font(.caption2).foregroundStyle(rank.count < 3 ? Color.orange : Color.secondary)
                        }
                        Spacer()
                        Text("\(rank.hourly.formatted(.currency(code: "USD")))/hr").font(.subheadline.bold()).monospacedDigit()
                    }
                    RankBar(fraction: top > 0 ? rank.hourly / top : 0, tint: tint)
                }
                }
                .accessibilityHint("Shows the shifts behind this ranking")
                .id(index == 0 ? AnyHashable(byWeekday ? InsightsSection.bestWeekdays : InsightsSection.bestJobs) : AnyHashable("\(byWeekday)-\(rank.id)"))
            }
            if records.allSatisfy({ ($0.hours ?? 0) <= 0 }) { Text("No shifts with recorded hours yet.").foregroundStyle(.secondary) }
        }
    }

    /// Tags ranked by hourly rate; hidden until some timed shift has a tag.
    @ViewBuilder
    private func tagRankingSection(_ records: [EarningsRecord]) -> some View {
        let ranks = Array(EarningsInsights.tagRankings(records).prefix(5))
        if !ranks.isEmpty {
            let top = ranks.first?.hourly ?? 0
            Section("Tags · per hour") {
                ForEach(Array(ranks.enumerated()), id: \.element.id) { index, rank in
                    NavigationLink(value: RankSelection(id: rank.id, name: rank.name, byWeekday: false, isTag: true)) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 10) {
                                Image(systemName: "tag.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 26, height: 26)
                                    .background(Color.accentColor.opacity(0.12), in: Circle())
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(rank.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(confidence(rank.count, noun: "timed shift"))
                                        .font(.caption2).foregroundStyle(rank.count < 3 ? Color.orange : Color.secondary)
                                }
                                Spacer()
                                Text("\(rank.hourly.formatted(.currency(code: "USD")))/hr").font(.subheadline.bold()).monospacedDigit()
                            }
                            RankBar(fraction: top > 0 ? rank.hourly / top : 0, tint: .accentColor)
                        }
                    }
                    .accessibilityHint("Shows the shifts behind this ranking")
                    .id(index == 0 ? AnyHashable(InsightsSection.bestTags) : AnyHashable("tag-\(rank.id)"))
                }
            }
        }
    }

    /// Year-to-date totals with a year switcher, compared with the same point last year.
    @ViewBuilder
    private func yearSection(_ records: [EarningsRecord], calendar: Calendar) -> some View {
        let years = EarningsInsights.years(records, calendar: calendar)
        let year = chosenYear.flatMap { years.contains($0) ? $0 : nil } ?? years.first
        if let year, let summary = EarningsInsights.yearSummary(records, year: year, now: Date(), calendar: calendar) {
            let index = years.firstIndex(of: year) ?? 0
            let isCurrent = year == calendar.component(.year, from: Date())
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isCurrent ? "YEAR TO DATE" : "FULL YEAR")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                Text(summary.earnings, format: .currency(code: "USD"))
                                    .font(.system(.title2, design: .rounded, weight: .bold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Image(systemName: "info.circle")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .explainsTotal(String(year)) {
                                EarningsInsights.yearRecords(records, year: year, calendar: calendar)
                            }
                        }
                        Spacer()
                        if let last = summary.lastYearSamePoint, last > 0 {
                            let change = (summary.earnings - last) / last
                            Label(EarningsInsights.percent(abs(change)), systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(change >= 0 ? Color.green : Color.orange)
                                .accessibilityLabel("\(change >= 0 ? "Up" : "Down") \(EarningsInsights.percent(abs(change))) from \(year - 1)")
                        }
                    }
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                        GridRow {
                            yearStat("Credit", summary.credit.formatted(.currency(code: "USD")))
                            yearStat("Net cash", (summary.cash - summary.tipOut).formatted(.currency(code: "USD")))
                            yearStat("Tip-out", summary.tipOut.formatted(.currency(code: "USD")))
                        }
                        GridRow {
                            yearStat("Shifts", "\(summary.shifts)")
                            yearStat("Hours", summary.hours.formatted(.number.precision(.fractionLength(0...1))))
                            yearStat("Per hour", summary.hourly.map { $0.formatted(.currency(code: "USD")) } ?? "—")
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Averaging \(summary.averagePerShift.formatted(.currency(code: "USD"))) a shift")
                        if let best = summary.bestMonth {
                            Text("Best month: \(best.start.formatted(.dateTime.month(.wide))), \(best.total.formatted(.currency(code: "USD")))")
                        }
                        if let last = summary.lastYearSamePoint {
                            Text(isCurrent
                                ? "\(String(year - 1)) at this point: \(last.formatted(.currency(code: "USD")))"
                                : "\(String(year - 1)): \(last.formatted(.currency(code: "USD")))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .id(InsightsSection.thisYear)
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    let next = value.translation.width < 0 ? index - 1 : index + 1
                    if years.indices.contains(next) { chosenYear = years[next] }
                })
            } header: {
                HStack {
                    Text(isCurrent ? "This year" : "Year")
                    Spacer()
                    Menu {
                        Picker("Year", selection: Binding(get: { year }, set: { chosenYear = $0 })) {
                            ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(String(year))
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    .disabled(years.count < 2)
                    .accessibilityLabel("Year, \(String(year))")
                }
            }
        }
    }

    private func yearStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    /// The week's pace as a tinted card: green when ahead of usual, orange when behind.
    private func paceCard(_ comparison: EarningsInsights.Comparison) -> some View {
        let difference = comparison.current - comparison.usual
        let ahead = difference >= 0
        let tint: Color = ahead ? .green : .orange
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("THIS WEEK'S PACE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: ahead ? "chart.line.uptrend.xyaxis" : "chart.line.downtrend.xyaxis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(ahead ? "+" : "−")\(abs(difference).formatted(.currency(code: "USD")))")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(tint)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(ahead ? "ahead of your usual pace" : "behind your usual pace")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                paceStat("This week", amount: comparison.current)
                paceStat("Usual", amount: comparison.usual)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
            RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
                .fill(tint.opacity(0.08))
        }
        .overlay(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
            .strokeBorder(tint.opacity(0.4), lineWidth: CardStyle.lineWidth))
        .padding(1)
        .accessibilityElement(children: .combine)
    }

    private func paceStat(_ title: LocalizedStringKey, amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(amount, format: .currency(code: "USD"))
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// The job's icon in its color, as on the Edit Shift summary.
    private func jobBadge(_ jobID: UUID?, size: CGFloat = 30) -> some View {
        let job = jobID.flatMap { id in jobs.first { $0.id == id } }
        let color = job.map { Color(hex: $0.colorHex) } ?? Color.secondary
        return Image(systemName: job?.iconSymbolName ?? "briefcase.fill")
            .font(.system(size: size * 0.47, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }

    private func weekdayBadge(_ id: String, calendar: Calendar) -> some View {
        let symbols = calendar.shortWeekdaySymbols
        let label = Int(id).flatMap { symbols.indices.contains($0 - 1) ? symbols[$0 - 1] : nil } ?? ""
        return Text(label)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: 26, height: 26)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A thin bar showing a ranking's hourly rate relative to the top one.
private struct RankBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        Capsule()
            .fill(tint.opacity(0.14))
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .animation(.snappy, value: fraction)
            .accessibilityHidden(true)
    }
}

/// A job or weekday picked from the Insights rankings.
private struct RankSelection: Hashable {
    /// The job's UUID string ("unassigned" for no job), or the weekday number.
    let id: String
    let name: String
    let byWeekday: Bool
    /// A tag ranking: the id is the tag, lowercased.
    var isTag = false
}

/// The timed shifts that make up one ranking, newest first. Queries for itself so edits and
/// deletions made from here show up right away.
private struct RankedShiftsView: View {
    let selection: RankSelection
    @Query(filter: #Predicate<Shift> { $0.deletedAt == nil }, sort: \Shift.date, order: .reverse) private var shifts: [Shift]
    @State private var shiftToEdit: Shift?

    private var matching: [Shift] {
        let calendar = Calendar.preferredWeek
        let now = Date()
        return shifts.filter { shift in
            guard shift.date <= now, (shift.hoursWorked ?? 0) > 0 else { return false }
            if selection.isTag { return shift.tagList.contains { $0.lowercased() == selection.id } }
            return selection.byWeekday
                ? String(calendar.component(.weekday, from: shift.date)) == selection.id
                : (shift.job?.id.uuidString ?? "unassigned") == selection.id
        }
    }

    var body: some View {
        let matching = matching
        let earnings = matching.reduce(0) { $0 + $1.totalEarnings }
        let hours = matching.reduce(0) { $0 + ($1.hoursWorked ?? 0) }
        List {
            Section {
                ForEach(matching) { shift in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(shift.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                        Button {
                            shiftToEdit = shift
                        } label: {
                            HistoryShiftRow(shift: shift)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.98))
                        .shiftQuickActions(shift) { shiftToEdit = shift }
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                }
                if matching.isEmpty {
                    Text("No timed shifts here anymore.").foregroundStyle(.secondary)
                }
            } header: {
                if hours > 0 {
                    Text("\(matching.count) \(matching.count == 1 ? "timed shift" : "timed shifts") · \((earnings / hours).formatted(.currency(code: "USD")))/hr")
                }
            }
        }
        .listSectionSpacing(.compact)
        .protectEarnings()
        .safeAreaInset(edge: .bottom) { DeletionUndoBar() }
        .navigationTitle(selection.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shiftToEdit) { EditShiftSheet(shift: $0) }
    }
}
