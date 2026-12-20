import Foundation

@main
struct EarningsInsightsChecks {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.firstWeekday = 2
        let jobA = UUID(), jobB = UUID()
        func date(_ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        }
        func record(_ date: Date, _ earnings: Double, _ hours: Double?, _ job: UUID = jobA) -> EarningsRecord {
            EarningsRecord(id: UUID(), date: date, earnings: earnings, hours: hours, jobID: job, jobName: job == jobA ? "A" : "B")
        }
        let ranks = EarningsInsights.rankings([
            record(date(10, 5), 100, 2), record(date(10, 6), 100, 8),
            record(date(10, 7), 999, nil), record(date(10, 8), 150, 5, jobB)
        ], byWeekday: false, calendar: calendar)
        precondition(ranks.count == 2 && ranks[0].name == "B" && ranks[0].hourly == 30)
        precondition(ranks[1].hourly == 20 && ranks[1].count == 2)
        precondition(EarningsInsights.rankings([record(date(10, 7), 999, nil)], byWeekday: true, calendar: calendar).isEmpty)
        let now = date(10, 7) // Wednesday; Thursday earnings must not enter the comparison.
        let records = [record(date(10, 5), 300, nil), record(date(10, 8), 999, nil),
            record(date(9, 28), 100, nil), record(date(10, 1), 900, nil),
            record(date(9, 21), 200, nil), record(date(9, 24), 900, nil),
            record(date(9, 1), 800, nil)]
        let comparison = EarningsInsights.comparison(records, now: now, calendar: calendar)!
        precondition(comparison.current == 300 && comparison.usual == 150 && comparison.weeks == 2)
        precondition(EarningsInsights.comparison([record(date(9, 28), 100, nil)], now: now, calendar: calendar) == nil)
        // The week crossing DST must still compare calendar days, not 24-hour offsets.
        let dst = EarningsInsights.comparison([
            record(date(11, 2), 50, nil), record(date(10, 26), 100, nil), record(date(10, 19), 200, nil)
        ], now: date(11, 2), calendar: calendar)!
        precondition(dst.current == 50 && dst.usual == 150)
        // Dashboard insights: none on thin data, many with history, and no repeat when there's a choice.
        precondition(EarningsInsights.dashboardInsights([record(date(12, 1), 100, 5)], now: date(12, 2), calendar: calendar).isEmpty)
        var history: [EarningsRecord] = []
        for weekOffset in 0..<10 {
            for (dayOffset, earnings, hours, job) in [(0, 200.0, 5.0, jobA), (2, 150.0, 5.0, jobB), (4, 300.0, 6.0, jobA)] {
                let day = calendar.date(byAdding: .day, value: -7 * weekOffset + dayOffset, to: date(12, 7))!
                var entry = record(day, earnings, hours, job)
                entry.cashTips = earnings * (weekOffset < 3 ? 0.4 : 0.2)
                entry.creditTips = earnings - entry.cashTips
                entry.tipOut = weekOffset < 3 ? 0 : earnings * 0.05
                history.append(entry)
            }
        }
        let today = date(12, 11) // Friday of the newest week.
        let insights = EarningsInsights.dashboardInsights(history, now: today, calendar: calendar)
        let kinds = Set(insights.map(\.kind))
        for expected: DashboardInsight.Kind in [.pace, .bestWeekday, .bestJob, .bestShiftThisMonth, .averagePerShift, .biggestRecentShift, .cashShare, .tipOutShare] {
            precondition(kinds.contains(expected), "missing \(expected)")
        }
        precondition(insights.allSatisfy { !$0.text.isEmpty })
        let first = EarningsInsights.pick(insights, avoiding: nil, seed: 0)!
        for seed in 0..<20 {
            precondition(EarningsInsights.pick(insights, avoiding: first.id, seed: seed)!.id != first.id)
        }
        precondition(EarningsInsights.pick([first], avoiding: first.id, seed: 3) == first)
        precondition(EarningsInsights.pick([], avoiding: nil, seed: 0) == nil)
        precondition(EarningsInsights.ordinal(2) == "2nd" && EarningsInsights.ordinal(3) == "3rd" && EarningsInsights.ordinal(11) == "11th" && EarningsInsights.ordinal(21) == "21st")

        // Personal bests need history: a big first week isn't "ever", a big week after ten is.
        precondition(EarningsInsights.personalBests([record(date(12, 7), 5000, 5)], now: today, calendar: calendar).isEmpty)
        let flat = history.filter { $0.date < date(12, 7) }
        let record1 = record(date(12, 9), 2000, 5)
        let bests = EarningsInsights.personalBests(flat + [record1], now: today, calendar: calendar)
        precondition(bests.contains { $0.kind == .week } && bests.contains { $0.kind == .hourlyShift })
        precondition(Set(bests.map(\.key)).count == bests.count)
        precondition(EarningsInsights.personalBests(flat + [record(date(12, 9), 100, 5)], now: today, calendar: calendar).isEmpty)

        // After a save: a top Friday is called out; an ordinary one is not; thin history says nothing.
        let fridays = history.filter { calendar.component(.weekday, from: $0.date) == 6 }
        precondition(fridays.count >= 4)
        let bigFriday = record(date(12, 11), 900, 6)
        let bigNote = EarningsInsights.postSaveInsight(for: bigFriday.id, in: history + [bigFriday], calendar: calendar)
        precondition(bigNote?.kind == .weekdayRank && bigNote?.text.hasPrefix("Your best") == true, "\(String(describing: bigNote))")
        let plainFriday = record(date(12, 11), 50, 6)
        precondition(EarningsInsights.postSaveInsight(for: plainFriday.id, in: history + [plainFriday], calendar: calendar) == nil)
        let lonely = record(date(12, 11), 900, 6)
        precondition(EarningsInsights.postSaveInsight(for: lonely.id, in: [lonely], calendar: calendar) == nil)
        // Tags: per-hour rankings and the "patio pays more" line, only with enough on both sides.
        func tagged(_ day: Int, _ earnings: Double, _ hours: Double, _ tags: [String]) -> EarningsRecord {
            var r = record(date(11, day), earnings, hours)
            r.tags = tags
            return r
        }
        let tagRecords = [tagged(2, 300, 6, ["Patio"]), tagged(3, 330, 6, ["patio", "Double"]), tagged(4, 270, 6, ["Patio"]),
            tagged(5, 180, 6, []), tagged(6, 210, 6, ["Double"]), tagged(9, 150, 6, []), tagged(10, 100, 6, [])]
        let tagRanks = EarningsInsights.tagRankings(tagRecords)
        precondition(tagRanks.first?.name == "Patio" && tagRanks.first?.count == 3 && tagRanks.first?.hourly == 50)
        precondition(tagRanks.count == 2)
        let edge = EarningsInsights.tagEdge(tagRecords)!
        precondition(edge.name == "Patio" && abs(edge.difference - (50 - 640.0 / 24)) < 0.001)
        precondition(EarningsInsights.tagEdge(Array(tagRecords.prefix(4))) == nil)

        // Year summary: totals, best month, and last year up to the same day.
        func on(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        }
        var y1 = EarningsRecord(id: UUID(), date: on(2026, 1, 5), earnings: 200, hours: 5, jobID: jobA, jobName: "A")
        y1.creditTips = 150; y1.cashTips = 60; y1.tipOut = 10
        let y2 = EarningsRecord(id: UUID(), date: on(2026, 3, 5), earnings: 500, hours: nil, jobID: jobA, jobName: "A")
        let old1 = EarningsRecord(id: UUID(), date: on(2025, 2, 1), earnings: 100, hours: 4, jobID: jobA, jobName: "A")
        let old2 = EarningsRecord(id: UUID(), date: on(2025, 8, 1), earnings: 900, hours: 4, jobID: jobA, jobName: "A")
        let yearRecords = [y1, y2, old1, old2]
        precondition(EarningsInsights.years(yearRecords, calendar: calendar) == [2026, 2025])
        let ytd = EarningsInsights.yearSummary(yearRecords, year: 2026, now: on(2026, 6, 1), calendar: calendar)!
        precondition(ytd.earnings == 700 && ytd.shifts == 2 && ytd.hourly == 40 && ytd.averagePerShift == 350)
        precondition(ytd.credit == 150 && ytd.cash == 60 && ytd.tipOut == 10)
        precondition(ytd.bestMonth?.total == 500 && ytd.lastYearSamePoint == 100)
        let past = EarningsInsights.yearSummary(yearRecords, year: 2025, now: on(2026, 6, 1), calendar: calendar)!
        precondition(past.earnings == 1000 && past.lastYearSamePoint == nil)
        precondition(EarningsInsights.yearSummary(yearRecords, year: 2020, now: on(2026, 6, 1), calendar: calendar) == nil)
        print("Insights checks passed: weighted hourly rankings, untimed shifts, comparable days, missing history, DST, dashboard insights, personal bests, post-save notes, tags, and yearly totals.")
    }
}
