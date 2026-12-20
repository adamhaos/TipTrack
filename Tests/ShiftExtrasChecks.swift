import Foundation
import SwiftData

// Compile alongside Models, ShiftExtras, TipTrackCSV, CalendarFeed and TipTrackSiriRules.
// With a store path argument, also opens a store written by the 1.6 models
// (Tests/MigrationSeed16.swift) and checks every value came through unchanged.
@main
struct ShiftExtrasChecks {
    static func main() throws {
        // Tags: trimmed, single-spaced, unique ignoring case, first spelling kept.
        precondition(ShiftTags.normalize(["  Patio ", "patio", "Double  shift", "", " , ", "PATIO"]) == ["Patio", "Double shift"])
        precondition(ShiftTags.encode(["Patio", "bar,top"]) == "Patio, bar top")
        precondition(ShiftTags.list("Patio, double ,, patio") == ["Patio", "double"])
        precondition(ShiftTags.list("") == [])
        precondition(ShiftTags.normalize([String(repeating: "x", count: 50)])[0].count == ShiftTags.maxLength)
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        precondition(ShiftTags.recent([(now, "Old"), (now + 60, "New, old")]) == ["New", "old"])

        // Hours from times: plain, across midnight, with a break, and nonsense.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        precondition(ShiftTimes.hours(start: at(18, 17), end: at(18, 23, 30), breakMinutes: 0) == 6.5)
        let overnight = ShiftTimes.resolve(day: at(18, 12), start: at(1, 17), end: at(1, 1, 15), calendar: calendar)
        precondition(overnight.end == at(19, 1, 15))
        precondition(ShiftTimes.hours(start: overnight.start, end: overnight.end, breakMinutes: 30) == 7.75)
        precondition(ShiftTimes.hours(start: at(18, 17), end: at(18, 17, 30), breakMinutes: 30) == nil)
        precondition(ShiftTimes.hours(start: at(18, 17), end: at(18, 17), breakMinutes: 0) == nil)
        precondition(ShiftTimes.hours(start: at(18, 17), end: at(20, 17), breakMinutes: 0) == nil)
        // Logged at 3:16 AM, a 9 PM–3 AM shift was last night; a 5–11 PM one is still tonight.
        let early = at(20, 3, 16)
        let lastNight = ShiftTimes.endingByNow(ShiftTimes.resolve(day: early, start: at(1, 21), end: at(1, 3), calendar: calendar),
                                               now: early, calendar: calendar)
        precondition(lastNight.start == at(19, 21) && lastNight.end == at(20, 3))
        let tonight = ShiftTimes.endingByNow(ShiftTimes.resolve(day: early, start: at(1, 17), end: at(1, 23), calendar: calendar),
                                             now: early, calendar: calendar)
        precondition(tonight.start == at(20, 17))
        let lateNight = at(20, 22)
        let inProgress = ShiftTimes.endingByNow(ShiftTimes.resolve(day: lateNight, start: at(1, 21), end: at(1, 3), calendar: calendar),
                                                now: lateNight, calendar: calendar)
        precondition(inProgress.start == at(20, 21))
        // The night the clocks go back (Nov 1, 2026 in New York): 10 PM to 6 AM is nine real hours.
        let fallBack = ShiftTimes.resolve(day: calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 12))!,
            start: at(1, 22), end: at(1, 6), calendar: calendar)
        precondition(calendar.component(.hour, from: fallBack.end) == 6)
        precondition(ShiftTimes.hours(start: fallBack.start, end: fallBack.end, breakMinutes: 0) == 9)
        precondition(ShiftTimes.hours(start: at(18, 9), end: at(18, 17), breakMinutes: -10) == 8)
        let resolved = ShiftTimes.resolve(day: at(20, 12), start: at(1, 18), end: at(1, 2), calendar: calendar)
        precondition(resolved.start == at(20, 18) && resolved.end == at(21, 2))

        // With a 4 AM day end, a 1 AM start on the 19th's shift is early on the 20th.
        let late = ShiftTimes.resolve(day: at(19, 23, 59), start: at(1, 1), end: at(1, 3, 30), cutoffHour: 4, calendar: calendar)
        precondition(late.start == at(20, 1) && late.end == at(20, 3, 30))
        let evening = ShiftTimes.resolve(day: at(19, 12), start: at(1, 21), end: at(1, 2), cutoffHour: 4, calendar: calendar)
        precondition(evening.start == at(19, 21) && evening.end == at(20, 2))

        // Drafts: kept for a day, only with something typed.
        var draft = LogShiftDraft(savedAt: now, date: now)
        precondition(!draft.hasContent)
        draft.credit = "12"
        precondition(draft.hasContent && draft.isFresh(now: now + 3600) && !draft.isFresh(now: now + 25 * 3600))
        let suite = UserDefaults(suiteName: "ShiftExtrasChecks-\(UUID().uuidString)")!
        draft.save(to: suite)
        precondition(LogShiftDraft.load(from: suite, now: now + 60) == draft)
        precondition(LogShiftDraft.load(from: suite, now: now + 2 * 86_400) == nil)
        precondition(suite.data(forKey: LogShiftDraft.defaultsKey) == nil)

        // Day cutoff: before the cutoff hour, a new shift belongs to the day before.
        precondition(DayCutoff.shiftDate(for: at(20, 1, 30), cutoffHour: 0, calendar: calendar) == at(20, 1, 30))
        precondition(DayCutoff.shiftDate(for: at(20, 1, 30), cutoffHour: 4, calendar: calendar) == at(19, 23, 59))
        precondition(DayCutoff.shiftDate(for: at(20, 4), cutoffHour: 4, calendar: calendar) == at(20, 4))
        precondition(DayCutoff.shiftDate(for: at(20, 22), cutoffHour: 6, calendar: calendar) == at(20, 22))

        // CSV: the new columns round-trip; files without them import exactly as before.
        let shift = Shift(date: at(18, 17), creditTip: 120, cashTip: 30, barTipOut: 5, hoursWorked: 7.75,
            hourlyRate: 0, notes: "Busy", job: nil)
        shift.tags = ShiftTags.encode(["Patio", "=Double"])
        shift.startTime = at(18, 17)
        shift.endTime = at(19, 1, 15)
        shift.breakMinutes = 30
        let csv = TipTrackCSV.exportText(for: [shift])
        precondition(csv.hasPrefix(TipTrackCSV.header))
        let row = TipTrackCSV.parse(csv).rows[0]
        precondition(row.tags == "Patio, =Double" && row.startTime == shift.startTime && row.endTime == shift.endTime)
        precondition(row.breakMinutes == 30 && row.notes == "Busy" && row.hoursWorked == 7.75)

        let plain = Shift(date: at(18, 17), creditTip: 10, cashTip: 0, job: nil)
        let plainRow = TipTrackCSV.parse(TipTrackCSV.exportText(for: [plain])).rows[0]
        precondition(plainRow.tags.isEmpty && plainRow.startTime == nil && plainRow.endTime == nil && plainRow.breakMinutes == 0)

        let old16 = "Date,Job,Credit Tips,Cash Tips,Bar Tip Out,Net Cash,Total Earnings,Hours Worked,Hourly Rate,Notes\n" +
            "2026-12-18 17:00 -05:00,\"Cafe\",100.00,20.00,5.00,15.00,115.00,6,0,\"Quiet\"\n"
        let oldRow = TipTrackCSV.parse(old16)
        precondition(oldRow.rows.count == 1 && oldRow.rejectedRowCount == 0)
        precondition(oldRow.rows[0].notes == "Quiet" && oldRow.rows[0].tags.isEmpty && oldRow.rows[0].startTime == nil)
        let short = TipTrackCSV.parse("2026-10-02,Cafe,10,20,5").rows
        precondition(short.count == 1 && short[0].tags.isEmpty && short[0].breakMinutes == 0)
        // A half-filled or unreadable time pair is dropped, never the shift.
        let halfTimes = TipTrackCSV.parse(TipTrackCSV.header + "\n" +
            "2026-10-02,Cafe,10,20,5,15,25,6,0,\"\",\"a, b\",2026-10-02 17:00,nonsense,abc").rows
        precondition(halfTimes.count == 1 && halfTimes[0].startTime == nil && halfTimes[0].tags == "a, b" && halfTimes[0].breakMinutes == 0)
        // A break without times isn't kept.
        let breakOnly = TipTrackCSV.parse(TipTrackCSV.header + "\n" + "2026-10-02,Cafe,10,20,5,15,25,6,0,\"\",,,,45").rows
        precondition(breakOnly.count == 1 && breakOnly[0].breakMinutes == 0)
        // Without the 1.7 header, columns after Notes mean nothing, as before.
        let handEdited = TipTrackCSV.parse("Date,Job,Credit,Cash,Out,Net,Total,Hours,Rate,Notes,My Column,A,B,C\n" +
            "2026-10-02,Cafe,10,20,5,15,25,6,0,\"\",VIP,2026-10-02 17:00,2026-10-02 23:00,30").rows
        precondition(handEdited.count == 1 && handEdited[0].tags.isEmpty && handEdited[0].startTime == nil && handEdited[0].breakMinutes == 0)
        let noHeader = TipTrackCSV.parse("2026-10-02,Cafe,10,20,5,15,25,6,0,\"\",VIP").rows
        precondition(noHeader.count == 1 && noHeader[0].tags.isEmpty)
        // Duplicate protection ignores the new columns, so a 1.6 export still matches its 1.7 copy.
        precondition(TipTrackCSV.fingerprint(row) == TipTrackCSV.fingerprint(TipTrackCSV.Row(date: row.date,
            jobName: row.jobName, creditTip: row.creditTip, cashTip: row.cashTip, barTipOut: row.barTipOut,
            hoursWorked: row.hoursWorked, hourlyRate: row.hourlyRate)))

        if CommandLine.arguments.count > 1 { try checkMigratedStore(CommandLine.arguments[1]) }
        if CommandLine.arguments.count > 2 { try checkEmptyMigratedStore(CommandLine.arguments[2]) }
        print("Shift extras checks passed: tags, hours from times, day cutoff, CSV with and without the new columns\(CommandLine.arguments.count > 1 ? ", and opening a 1.6 store\(CommandLine.arguments.count > 2 ? " (full and empty)" : "")" : "").")
    }

    /// A 1.6 store with nothing in it opens, stays empty, and takes a new shift with the new fields.
    static func checkEmptyMigratedStore(_ path: String) throws {
        let schema = Schema([Shift.self, Job.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, url: URL(fileURLWithPath: path), cloudKitDatabase: .none))
        let context = ModelContext(container)
        let shiftCount = try context.fetchCount(FetchDescriptor<Shift>())
        let jobCount = try context.fetchCount(FetchDescriptor<Job>())
        precondition(shiftCount == 0 && jobCount == 0)
        let shift = Shift(date: Date(), creditTip: 10, cashTip: 0, barTipOut: 0, hoursWorked: 1, hourlyRate: 0, notes: "", job: nil)
        shift.tags = "Patio"
        context.insert(shift)
        try context.save()
        let saved = try ModelContext(container).fetch(FetchDescriptor<Shift>())
        precondition(saved.count == 1 && saved[0].tags == "Patio")
    }

    /// Opens the store the 1.6 models wrote and checks every field against what was written.
    static func checkMigratedStore(_ path: String) throws {
        let url = URL(fileURLWithPath: path)
        let schema = Schema([Shift.self, Job.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let shifts = try context.fetch(FetchDescriptor<Shift>(sortBy: [SortDescriptor(\.date)]))
        let jobs = try context.fetch(FetchDescriptor<Job>())
        precondition(shifts.count == 40 && jobs.count == 1 && jobs[0].name == "Harbor & Vine")
        for (index, shift) in shifts.enumerated() {
            precondition(shift.id == UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!)
            precondition(shift.date == Date(timeIntervalSince1970: 1_790_000_000 + Double(index) * 86_400))
            precondition(shift.creditTip == 100 + Double(index) + 0.25 && shift.cashTip == 20 + Double(index % 7))
            precondition(shift.barTipOut == Double(index % 5))
            precondition(shift.hoursWorked == (index % 4 == 0 ? nil : 5.5))
            precondition(shift.hourlyRate == (index % 3 == 0 ? 2.13 : 0))
            precondition(shift.notes == (index % 6 == 0 ? "note \(index)" : ""))
            precondition((shift.job?.name) == (index % 2 == 0 ? "Harbor & Vine" : nil))
            precondition(shift.hiddenFromInsights == (index % 9 == 0))
            precondition((shift.deletedAt != nil) == (index % 11 == 3))
            precondition(shift.scheduledEventID == (index % 5 == 1 ? "event-\(index)" : nil))
            // New fields arrive empty.
            precondition(shift.tags.isEmpty && shift.startTime == nil && shift.endTime == nil && shift.breakMinutes == 0)
        }
        // Writing a new field and reading it back works on the migrated store.
        shifts[0].tags = "Patio"
        shifts[0].breakMinutes = 15
        try context.save()
        let again = try ModelContext(container).fetch(FetchDescriptor<Shift>(sortBy: [SortDescriptor(\.date)]))
        precondition(again[0].tags == "Patio" && again[0].breakMinutes == 15 && again[1].tags.isEmpty)
    }
}
