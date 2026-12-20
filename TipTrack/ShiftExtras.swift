import Foundation

/// Shift tags are stored as one comma-separated string: trimmed, single-spaced, unique
/// ignoring case (the first spelling wins), with no empty tags.
nonisolated enum ShiftTags {
    static let maxLength = 30

    static func normalize(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in tags {
            let cleaned = raw.replacingOccurrences(of: ",", with: " ")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let tag = String(cleaned.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { continue }
            result.append(tag)
        }
        return result
    }

    static func list(_ stored: String) -> [String] {
        normalize(stored.components(separatedBy: ","))
    }

    static func encode(_ tags: [String]) -> String {
        normalize(tags).joined(separator: ", ")
    }

    static func contains(_ tags: [String], _ tag: String) -> Bool {
        tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    /// Tags from the newest shifts first, each once, for quick picking.
    static func recent(_ taggedShifts: [(date: Date, tags: String)], limit: Int = 12) -> [String] {
        let ordered = taggedShifts.filter { !$0.tags.isEmpty }.sorted { $0.date > $1.date }
        return Array(normalize(ordered.flatMap { list($0.tags) }).prefix(limit))
    }
}

nonisolated enum ShiftTimes {
    /// Paid hours between start and end less the break. An end at or before the start is
    /// taken as the next day (a shift past midnight). Nil when nothing is left or it's over a day.
    /// Paid hours between a resolved start and end, less the break. Nil unless the end is
    /// after the start, within a day, and something is left after the break.
    static func hours(start: Date, end: Date, breakMinutes: Int) -> Double? {
        let span = end.timeIntervalSince(start) / 3600
        guard isValid(start: start, end: end) else { return nil }
        let paid = span - Double(max(0, breakMinutes)) / 60
        guard paid > 0 else { return nil }
        return (paid * 100).rounded() / 100
    }

    /// A real shift: the end after the start and no more than a day later (25 h covers the
    /// night the clocks go back).
    static func isValid(start: Date, end: Date) -> Bool {
        let span = end.timeIntervalSince(start)
        return span > 0 && span <= 25 * 3600
    }

    /// The clock time of `time` on the calendar day of `day`.
    static func on(_ day: Date, at time: Date, calendar: Calendar = .current) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    /// Start and end placed on the shift's day, the end after the start. With a "day ends at"
    /// hour, a start before that hour is the early morning after the shift's day.
    static func resolve(day: Date, start: Date, end: Date, cutoffHour: Int = 0,
                        calendar: Calendar = .current) -> (start: Date, end: Date) {
        var resolvedStart = on(day, at: start, calendar: calendar)
        if cutoffHour > 0, calendar.component(.hour, from: start) < cutoffHour,
           let next = calendar.date(byAdding: .day, value: 1, to: resolvedStart) {
            resolvedStart = next
        }
        // The end's clock time on the start's day, or the next calendar day when that's before
        // the start (calendar days, so a clock change doesn't shift the end by an hour).
        var resolvedEnd = on(resolvedStart, at: end, calendar: calendar)
        // The same start and end clock time stays zero hours, not a whole day.
        if resolvedEnd < resolvedStart,
           let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: resolvedStart)) {
            resolvedEnd = on(nextDay, at: end, calendar: calendar)
        }
        return (resolvedStart, resolvedEnd)
    }
}

extension ShiftTimes {
    /// A past-midnight shift logged in the small hours (9 PM–3 AM, logged at 3:15 AM) belongs to
    /// the night before, not tonight. Times that already fit, or don't cross midnight, are kept.
    static func endingByNow(_ times: (start: Date, end: Date), now: Date,
                            calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard times.start > now, !calendar.isDate(times.start, inSameDayAs: times.end),
              let start = calendar.date(byAdding: .day, value: -1, to: times.start),
              let end = calendar.date(byAdding: .day, value: -1, to: times.end),
              end <= now.addingTimeInterval(2 * 3600) else { return times }
        return (start, end)
    }
}

/// "Day ends at": shifts logged after midnight but before this hour belong to the day before.
nonisolated enum DayCutoff {
    static let choices = [0, 1, 2, 3, 4, 5, 6]

    /// The default date for a new shift at `now`. Before the cutoff it's the previous day,
    /// late in the evening so it sorts after that day's other shifts.
    static func shiftDate(for now: Date, cutoffHour: Int, calendar: Calendar = .current) -> Date {
        guard cutoffHour > 0, calendar.component(.hour, from: now) < cutoffHour,
              let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
              let late = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: yesterday) else { return now }
        return late
    }

    static func label(_ hour: Int) -> String {
        hour == 0 ? "Midnight" : "\(hour) AM"
    }
}

/// The Log Shift form as last typed, so an interrupted entry survives closing the app.
nonisolated struct LogShiftDraft: Codable, Equatable {
    static let maxAge: TimeInterval = 24 * 3600

    var savedAt: Date
    var date: Date
    var jobID: UUID?
    var credit = ""
    var cash = ""
    var tipOut = ""
    var hours = ""
    var rate = ""
    var notes = ""
    var tags: [String] = []
    var startTime: Date?
    var endTime: Date?
    var breakMinutes = 0
    var scheduledEventID: String?

    /// Worth keeping: something was typed, not just a job or date picked.
    var hasContent: Bool {
        ![credit, cash, tipOut, hours, rate, notes].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            || !tags.isEmpty || startTime != nil || endTime != nil || breakMinutes > 0
    }

    func isFresh(now: Date) -> Bool {
        now.timeIntervalSince(savedAt) < Self.maxAge && now >= savedAt.addingTimeInterval(-60)
    }

    /// Kept on this device only; never synced.
    static let defaultsKey = "logShift.draft"

    static func load(from defaults: UserDefaults = .standard, now: Date = Date()) -> LogShiftDraft? {
        guard let data = defaults.data(forKey: defaultsKey),
              let draft = try? JSONDecoder().decode(LogShiftDraft.self, from: data) else { return nil }
        guard draft.isFresh(now: now), draft.hasContent else {
            defaults.removeObject(forKey: defaultsKey)
            return nil
        }
        return draft
    }

    func save(to defaults: UserDefaults = .standard) {
        guard hasContent, let data = try? JSONEncoder().encode(self) else {
            Self.clear(from: defaults)
            return
        }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
