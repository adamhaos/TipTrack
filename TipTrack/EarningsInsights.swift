import Foundation

nonisolated struct EarningsRecord: Sendable, Identifiable {
    let id: UUID
    let date: Date
    let earnings: Double
    let hours: Double?
    let jobID: UUID?
    let jobName: String
    var notes: String = ""
    /// Kept out of best-shift picks only; still counted in every total and average.
    var isHidden: Bool = false
    var creditTips: Double = 0
    var cashTips: Double = 0
    var tipOut: Double = 0
    var wages: Double = 0
    var tags: [String] = []

    var hourly: Double? {
        guard let hours, hours > 0 else { return nil }
        return earnings / hours
    }
}

/// The part of Insights a dashboard line or post-save note opens to.
nonisolated enum InsightsSection: String, Sendable, Hashable {
    case pace, bestShifts, bestJobs, bestWeekdays, bestTags, thisYear
}

/// One short, true sentence about the person's earnings, for the dashboard or after a save.
nonisolated struct DashboardInsight: Sendable, Equatable, Identifiable {
    enum Kind: String, Sendable {
        case pace, hoursVsLastWeek, hourlyVsAverage, bestWeekday, bestJob, bestShiftThisMonth
        case cashShare, averagePerShift, monthVsLastMonth, biggestRecentShift, tipOutShare, tagEdge
        case personalBest, weekdayRank, bestHourlyThisMonth, biggestThisMonth
    }
    let kind: Kind
    let text: String
    let section: InsightsSection
    var id: String { kind.rawValue + ":" + text }
}

/// A new all-time high. `key` names the period or shift, so each record is celebrated once.
nonisolated struct PersonalBest: Sendable, Equatable {
    enum Kind: String, Sendable { case week, month, hourlyShift }
    let kind: Kind
    let key: String
    let text: String
    let section: InsightsSection
    /// The week or month the record is for; nil for a single shift.
    var period: DateInterval? = nil

    var insight: DashboardInsight { DashboardInsight(kind: .personalBest, text: text, section: section) }
}

nonisolated enum EarningsInsights {
    struct Ranking: Identifiable {
        let id: String
        let name: String
        let earnings: Double
        let hours: Double
        let count: Int
        var hourly: Double { earnings / hours }
    }

    struct Comparison {
        let current: Double
        let usual: Double
        let weeks: Int
    }

    static func rankings(_ records: [EarningsRecord], byWeekday: Bool, calendar: Calendar) -> [Ranking] {
        let timed = records.filter { ($0.hours ?? 0) > 0 }
        let groups = Dictionary(grouping: timed) { record in
            byWeekday ? String(calendar.component(.weekday, from: record.date)) : record.jobID?.uuidString ?? "unassigned"
        }
        return groups.map { key, values in
            let name = byWeekday ? calendar.weekdaySymbols[Int(key)! - 1] : values[0].jobName
            return Ranking(id: key, name: name, earnings: values.reduce(0) { $0 + $1.earnings },
                hours: values.reduce(0) { $0 + ($1.hours ?? 0) }, count: values.count)
        }.sorted { $0.hourly == $1.hourly ? $0.id < $1.id : $0.hourly > $1.hourly }
    }

    static func comparison(_ records: [EarningsRecord], now: Date, calendar: Calendar) -> Comparison? {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
        let days = calendar.dateComponents([.day], from: week.start, to: tomorrow).day ?? 1
        var historical: [Double] = []
        for offset in 1...4 {
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: week.start),
                  let end = calendar.date(byAdding: .day, value: 7, to: start),
                  let cutoff = calendar.date(byAdding: .day, value: days, to: start) else { continue }
            let logged = records.filter { $0.date >= start && $0.date < end }
            // An entirely unlogged week cannot tell us what the person earned.
            if !logged.isEmpty {
                historical.append(logged.filter { $0.date < cutoff }.reduce(0) { $0 + $1.earnings })
            }
        }
        guard historical.count >= 2 else { return nil }
        return Comparison(current: records.filter { $0.date >= week.start && $0.date < tomorrow }.reduce(0) { $0 + $1.earnings },
            usual: historical.reduce(0, +) / Double(historical.count), weeks: historical.count)
    }

    // MARK: - Dashboard insights

    static func money(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    static func rate(_ value: Double) -> String { money(value) + "/hr" }

    static func percent(_ fraction: Double) -> String {
        (fraction * 100).formatted(.number.precision(.fractionLength(0))) + "%"
    }

    static func ordinal(_ n: Int) -> String {
        let suffix: String
        switch (n % 10, n % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(n)\(suffix)"
    }

    private static func total(_ records: [EarningsRecord]) -> Double { records.reduce(0) { $0 + $1.earnings } }
    private static func hours(_ records: [EarningsRecord]) -> Double { records.reduce(0) { $0 + ($1.hours ?? 0) } }

    /// Earnings per hour across shifts with hours; nil with no timed shifts.
    private static func hourlyRate(_ records: [EarningsRecord]) -> Double? {
        let timed = records.filter { ($0.hours ?? 0) > 0 }
        let hours = hours(timed)
        return hours > 0 ? total(timed) / hours : nil
    }

    private static func within(_ records: [EarningsRecord], _ start: Date, _ end: Date) -> [EarningsRecord] {
        records.filter { $0.date >= start && $0.date < end }
    }

    /// Every insight with enough data behind it right now; the dashboard rotates through these.
    /// Hourly rate by tag; a shift with two tags counts toward both.
    static func tagRankings(_ records: [EarningsRecord]) -> [Ranking] {
        var groups: [String: [EarningsRecord]] = [:]
        var names: [String: String] = [:]
        for record in records where (record.hours ?? 0) > 0 {
            for tag in record.tags {
                let key = tag.lowercased()
                groups[key, default: []].append(record)
                if names[key] == nil { names[key] = tag }
            }
        }
        return groups.map { key, values in
            Ranking(id: key, name: names[key] ?? key, earnings: values.reduce(0) { $0 + $1.earnings },
                hours: values.reduce(0) { $0 + ($1.hours ?? 0) }, count: values.count)
        }.sorted { $0.hourly == $1.hourly ? $0.id < $1.id : $0.hourly > $1.hourly }
    }

    /// The tag whose timed shifts beat the other timed shifts by the most per hour, with
    /// at least three shifts on each side and a gap of $2/hr or more.
    static func tagEdge(_ records: [EarningsRecord]) -> (name: String, difference: Double)? {
        let timed = records.filter { ($0.hours ?? 0) > 0 }
        var best: (name: String, difference: Double)?
        for rank in tagRankings(timed) where rank.count >= 3 {
            let others = timed.filter { !$0.tags.contains { $0.lowercased() == rank.id } }
            guard others.count >= 3, let otherRate = hourlyRate(others) else { continue }
            let difference = rank.hourly - otherRate
            if difference >= 2, difference > (best?.difference ?? 0) { best = (rank.name, difference) }
        }
        return best
    }

    struct YearSummary: Equatable {
        let year: Int
        let earnings: Double
        /// Credit tips plus wages.
        let credit: Double
        let cash: Double
        let tipOut: Double
        let shifts: Int
        let hours: Double
        let hourly: Double?
        let averagePerShift: Double
        let bestMonth: (start: Date, total: Double)?
        /// Last year's earnings up to the same day (the whole year, for a finished year).
        let lastYearSamePoint: Double?

        static func == (lhs: YearSummary, rhs: YearSummary) -> Bool {
            lhs.year == rhs.year && lhs.earnings == rhs.earnings && lhs.shifts == rhs.shifts
                && lhs.lastYearSamePoint == rhs.lastYearSamePoint && lhs.bestMonth?.start == rhs.bestMonth?.start
        }
    }

    /// Years with logged shifts, newest first.
    static func years(_ records: [EarningsRecord], calendar: Calendar) -> [Int] {
        Set(records.map { calendar.component(.year, from: $0.date) }).sorted(by: >)
    }

    static func yearRecords(_ records: [EarningsRecord], year: Int, calendar: Calendar) -> [EarningsRecord] {
        records.filter { calendar.component(.year, from: $0.date) == year }
    }

    static func yearSummary(_ allRecords: [EarningsRecord], year: Int, now: Date, calendar: Calendar) -> YearSummary? {
        let records = yearRecords(allRecords, year: year, calendar: calendar)
        guard !records.isEmpty else { return nil }
        let months = Dictionary(grouping: records) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            .map { (start: $0.key, total: total($0.value)) }
        let best = months.count >= 2 ? months.max { $0.total == $1.total ? $0.start > $1.start : $0.total < $1.total } : nil
        // The same point last year: up to today's date a year ago, or all of it for a past year.
        var lastYear = yearRecords(allRecords, year: year - 1, calendar: calendar)
        if year == calendar.component(.year, from: now), let yearAgo = calendar.date(byAdding: .year, value: -1, to: now) {
            lastYear = lastYear.filter { $0.date <= yearAgo }
        }
        let credit = records.reduce(0) { $0 + $1.creditTips + $1.wages }
        return YearSummary(year: year, earnings: total(records), credit: credit,
            cash: records.reduce(0) { $0 + $1.cashTips }, tipOut: records.reduce(0) { $0 + $1.tipOut },
            shifts: records.count, hours: hours(records), hourly: hourlyRate(records),
            averagePerShift: total(records) / Double(records.count), bestMonth: best,
            lastYearSamePoint: lastYear.isEmpty ? nil : total(lastYear))
    }

    static func dashboardInsights(_ allRecords: [EarningsRecord], now: Date, calendar: Calendar) -> [DashboardInsight] {
        let records = allRecords.filter { $0.date <= now }
        guard records.count >= 3,
              let week = calendar.dateInterval(of: .weekOfYear, for: now),
              let month = calendar.dateInterval(of: .month, for: now),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return [] }
        var insights: [DashboardInsight] = []
        func add(_ kind: DashboardInsight.Kind, _ text: String, _ section: InsightsSection) {
            insights.append(DashboardInsight(kind: kind, text: text, section: section))
        }

        // Pace against the usual week.
        if let pace = comparison(records, now: now, calendar: calendar), pace.usual > 0, pace.current > 0 {
            let difference = pace.current - pace.usual
            if abs(difference) / pace.usual < 0.05 {
                add(.pace, "Right on your usual pace this week", .pace)
            } else {
                add(.pace, "\(money(abs(difference))) \(difference > 0 ? "ahead of" : "behind") your usual pace", .pace)
            }
        }

        // Hours against the same point last week.
        let daysIn = calendar.dateComponents([.day], from: week.start, to: tomorrow).day ?? 1
        if let lastStart = calendar.date(byAdding: .weekOfYear, value: -1, to: week.start),
           let lastCutoff = calendar.date(byAdding: .day, value: daysIn, to: lastStart) {
            let thisHours = hours(within(records, week.start, tomorrow))
            let lastHours = hours(within(records, lastStart, lastCutoff))
            let change = thisHours - lastHours
            if thisHours > 0, lastHours > 0, abs(change) >= 1 {
                add(.hoursVsLastWeek, "\(abs(change).formatted(.number.precision(.fractionLength(0...1)))) \(change > 0 ? "more" : "fewer") hours than this point last week", .pace)
            }
        }

        // This week's hourly rate against everything before it.
        let thisWeek = within(records, week.start, tomorrow)
        let before = records.filter { $0.date < week.start }
        if before.filter({ ($0.hours ?? 0) > 0 }).count >= 5,
           let current = hourlyRate(thisWeek), let average = hourlyRate(before), abs(current - average) >= 1 {
            add(.hourlyVsAverage, "\(rate(current)) this week, \(money(abs(current - average))) \(current > average ? "above" : "below") your average", .bestShifts)
        }

        // Best weekday and best job, once each has a few timed shifts.
        let days = rankings(records, byWeekday: true, calendar: calendar).filter { $0.count >= 3 }
        if days.count >= 2, let best = days.first {
            add(.bestWeekday, "\(best.name)s are your best day: \(rate(best.hourly))", .bestWeekdays)
        }
        let jobs = rankings(records, byWeekday: false, calendar: calendar).filter { $0.count >= 3 }
        if jobs.count >= 2, let best = jobs.first {
            add(.bestJob, "\(best.name) pays best: \(rate(best.hourly))", .bestJobs)
        }

        // Best shift this month by hourly rate.
        let thisMonth = within(records, month.start, tomorrow)
        let timedThisMonth = thisMonth.filter { !$0.isHidden && $0.hourly != nil }
        if timedThisMonth.count >= 3, let best = timedThisMonth.max(by: { ($0.hourly ?? 0) < ($1.hourly ?? 0) }) {
            add(.bestShiftThisMonth, "Best this month: \(rate(best.hourly ?? 0)) on \(best.date.formatted(.dateTime.month(.abbreviated).day()))", .bestShifts)
        }

        // This month against last month: total so far, cash share and tip-out share.
        if let lastMonthStart = calendar.date(byAdding: .month, value: -1, to: month.start) {
            let lastMonth = within(records, lastMonthStart, month.start)
            let dayOfMonth = calendar.component(.day, from: now)
            let lastMonthDays = calendar.range(of: .day, in: .month, for: lastMonthStart)?.count ?? 30
            if let lastCutoff = calendar.date(byAdding: .day, value: min(dayOfMonth, lastMonthDays), to: lastMonthStart),
               lastMonth.count >= 3, !thisMonth.isEmpty {
                let soFar = total(thisMonth)
                let then = total(within(records, lastMonthStart, lastCutoff))
                if then > 0, abs(soFar - then) >= 1 {
                    add(.monthVsLastMonth, "\(money(abs(soFar - then))) \(soFar > then ? "ahead of" : "behind") last month at this point", .pace)
                }
            }
            func tips(_ list: [EarningsRecord]) -> Double { list.reduce(0) { $0 + $1.cashTips + $1.creditTips } }
            if thisMonth.count >= 3, lastMonth.count >= 3, tips(thisMonth) > 0, tips(lastMonth) > 0 {
                let nowShare = thisMonth.reduce(0) { $0 + $1.cashTips } / tips(thisMonth)
                let thenShare = lastMonth.reduce(0) { $0 + $1.cashTips } / tips(lastMonth)
                if abs(nowShare - thenShare) >= 0.05 {
                    add(.cashShare, "Cash is \(percent(nowShare)) of tips this month, \(nowShare > thenShare ? "up" : "down") from \(percent(thenShare))", .pace)
                }
                let nowOut = thisMonth.reduce(0) { $0 + $1.tipOut } / tips(thisMonth)
                let thenOut = lastMonth.reduce(0) { $0 + $1.tipOut } / tips(lastMonth)
                if (nowOut > 0 || thenOut > 0), abs(nowOut - thenOut) >= 0.02 {
                    add(.tipOutShare, "Tip-out is \(percent(nowOut)) of tips this month, \(nowOut > thenOut ? "up" : "down") from \(percent(thenOut))", .pace)
                }
            }
        }

        // Average shift and biggest recent shift.
        if let thirtyAgo = calendar.date(byAdding: .day, value: -30, to: tomorrow) {
            let recent = within(records, thirtyAgo, tomorrow)
            if recent.count >= 3 {
                add(.averagePerShift, "Averaging \(money(total(recent) / Double(recent.count))) a shift over the last 30 days", .pace)
            }
        }
        if let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: tomorrow) {
            let recent = within(records, twoWeeksAgo, tomorrow).filter { !$0.isHidden }
            if recent.count >= 3, let biggest = recent.max(by: { $0.earnings < $1.earnings }) {
                add(.biggestRecentShift, "Biggest recent shift: \(money(biggest.earnings)) on \(biggest.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))", .bestShifts)
            }
        }
        if let edge = tagEdge(records) {
            add(.tagEdge, "\(edge.name) shifts average \(money(edge.difference))/hr more", .bestTags)
        }
        return insights
    }

    /// Picks one insight, skipping the one shown last when there's another to show.
    static func pick(_ insights: [DashboardInsight], avoiding previousID: String?, seed: Int) -> DashboardInsight? {
        let pool = insights.count > 1 ? insights.filter { $0.id != previousID } : insights
        guard !pool.isEmpty else { return nil }
        return pool[abs(seed) % pool.count]
    }

    // MARK: - Personal bests

    /// Current all-time highs: this week, this month, and a recent top hourly shift. Each needs
    /// enough history behind it that "ever" means something.
    static func personalBests(_ allRecords: [EarningsRecord], now: Date, calendar: Calendar) -> [PersonalBest] {
        let records = allRecords.filter { $0.date <= now }
        var bests: [PersonalBest] = []
        func periodBest(_ component: Calendar.Component, minimumHistory: Int, kind: PersonalBest.Kind, label: String) {
            guard let current = calendar.dateInterval(of: component, for: now) else { return }
            let currentTotal = total(within(records, current.start, current.end))
            guard currentTotal > 0 else { return }
            let earlier = Dictionary(grouping: records.filter { $0.date < current.start }) {
                calendar.dateInterval(of: component, for: $0.date)?.start ?? $0.date
            }.mapValues(total)
            guard earlier.count >= minimumHistory, let previousBest = earlier.values.max(), currentTotal > previousBest else { return }
            // Calendar dates, not timestamps, so a time zone change can't make a new key.
            let parts = calendar.dateComponents([.year, .month, .day], from: current.start)
            let key = "\(kind.rawValue):\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
            bests.append(PersonalBest(kind: kind, key: key, text: "Best \(label) ever: \(money(currentTotal))",
                section: .pace, period: current))
        }
        periodBest(.weekOfYear, minimumHistory: 4, kind: .week, label: "week")
        periodBest(.month, minimumHistory: 3, kind: .month, label: "month")

        let timed = records.filter { !$0.isHidden && $0.hourly != nil }
        if let weekAgo = calendar.date(byAdding: .day, value: -7, to: now),
           let best = timed.max(by: { ($0.hourly ?? 0) < ($1.hourly ?? 0) }), best.date >= weekAgo {
            let others = timed.filter { $0.id != best.id }
            if others.count >= 10, (best.hourly ?? 0) > (others.compactMap(\.hourly).max() ?? 0) {
                bests.append(PersonalBest(kind: .hourlyShift, key: "hourlyShift:\(best.id.uuidString)",
                    text: "Best $/hr shift ever: \(rate(best.hourly ?? 0))", section: .bestShifts))
            }
        }
        return bests
    }

    // MARK: - After a save

    /// One line about a just-saved shift when it stands out among enough comparable shifts.
    static func postSaveInsight(for id: UUID, in allRecords: [EarningsRecord], calendar: Calendar) -> DashboardInsight? {
        guard let saved = allRecords.first(where: { $0.id == id }), !saved.isHidden else { return nil }
        let weekday = calendar.component(.weekday, from: saved.date)
        let sameDay = allRecords.filter { calendar.component(.weekday, from: $0.date) == weekday && !$0.isHidden }
        let dayRank = sameDay.filter { $0.earnings > saved.earnings }.count + 1
        let dayName = calendar.weekdaySymbols[weekday - 1]
        if sameDay.count >= 4, dayRank == 1 {
            return DashboardInsight(kind: .weekdayRank, text: "Your best \(dayName) yet", section: .bestWeekdays)
        }
        if let month = calendar.dateInterval(of: .month, for: saved.date) {
            let monthRecords = within(allRecords, month.start, month.end).filter { !$0.isHidden }
            let timed = monthRecords.filter { $0.hourly != nil }
            if let hourly = saved.hourly, timed.count >= 4, !timed.contains(where: { ($0.hourly ?? 0) > hourly }) {
                return DashboardInsight(kind: .bestHourlyThisMonth, text: "Best $/hr this month: \(rate(hourly))", section: .bestShifts)
            }
            if monthRecords.count >= 4, !monthRecords.contains(where: { $0.earnings > saved.earnings }) {
                return DashboardInsight(kind: .biggestThisMonth, text: "Biggest shift this month", section: .bestShifts)
            }
        }
        if sameDay.count >= 4, dayRank <= 3 {
            return DashboardInsight(kind: .weekdayRank, text: "Your \(ordinal(dayRank)) best \(dayName)", section: .bestWeekdays)
        }
        return nil
    }
}
