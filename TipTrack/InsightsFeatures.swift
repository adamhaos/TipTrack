import SwiftUI
import TipKit

// MARK: - Personal bests

/// Remembers which personal bests were already celebrated, so each record shows once.
/// The first run, and any jump of more than three shifts at once (a CSV import or an iCloud
/// sync), quietly marks the current bests as seen instead of celebrating old data.
@MainActor
enum PersonalBestLedger {
    private static let defaults = UserDefaults.standard
    private static let shownKey = "personalBests.shown"
    private static let countKey = "personalBests.shiftCount"

    static func fresh(_ bests: [PersonalBest], shiftCount: Int) -> [PersonalBest] {
        let shown = shownKeys
        let lastCount = defaults.object(forKey: countKey) as? Int
        defaults.set(shiftCount, forKey: countKey)
        // First run, deletions (which can lower an old high) and jumps of more than three
        // shifts reset the baseline instead of celebrating.
        guard let lastCount, (0...3).contains(shiftCount - lastCount) else {
            remember(bests.map(\.key))
            return []
        }
        return bests.filter { !shown.contains($0.key) }
    }

    static func markShown(_ best: PersonalBest) { remember([best.key]) }

    /// Lets a best be celebrated again, for when the shift that set it is undone.
    static func forget(_ key: String) {
        defaults.set(shownKeys.filter { $0 != key }, forKey: shownKey)
    }

    private static var shownKeys: [String] { defaults.stringArray(forKey: shownKey) ?? [] }

    /// Keeps keys in the order they were seen and drops the oldest, never a current one.
    private static func remember(_ keys: [String]) {
        var list = shownKeys
        for key in keys where !list.contains(key) { list.append(key) }
        defaults.set(Array(list.suffix(400)), forKey: shownKey)
    }
}

// MARK: - Tip

/// Points new users at the tappable headline once they have enough shifts for Insights to say something.
struct InsightsTip: Tip {
    @Parameter static var loggedShifts: Int = 0
    @Parameter static var insightsOpened: Bool = false

    var title: Text { Text("Tap for your insights") }
    var message: Text? { Text("See your best shifts, jobs and days.") }
    var image: Image? { Image(systemName: "sparkles") }

    var rules: [Rule] {
        #Rule(Self.$loggedShifts) { $0 >= 5 }
        #Rule(Self.$insightsOpened) { $0 == false }
    }

    var options: [any TipOption] { [Tips.MaxDisplayCount(1)] }
}

// MARK: - Total breakdown

/// How a total is built: credit tips + wages + cash − tip-out.
nonisolated struct EarningsBreakdown: Equatable {
    var creditTips = 0.0
    var wages = 0.0
    var cashTips = 0.0
    var tipOut = 0.0
    var hours = 0.0
    var shifts = 0
    var untimedShifts = 0
    var timedEarnings = 0.0

    var total: Double { creditTips + wages + cashTips - tipOut }
    var hourly: Double? { hours > 0 ? timedEarnings / hours : nil }

    init(_ records: [EarningsRecord]) {
        for record in records {
            creditTips += record.creditTips
            wages += record.wages
            cashTips += record.cashTips
            tipOut += record.tipOut
            shifts += 1
            if let hours = record.hours, hours > 0 {
                self.hours += hours
                timedEarnings += record.earnings
            } else {
                untimedShifts += 1
            }
        }
    }
}

/// A small explanation of a total, shown in a popover from the amount.
struct EarningsBreakdownView: View {
    let title: String
    let breakdown: EarningsBreakdown

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            VStack(spacing: 5) {
                line("Credit tips", breakdown.creditTips, color: .blue)
                if breakdown.wages > 0 { line("+ Wages", breakdown.wages, color: .blue) }
                line("+ Cash tips", breakdown.cashTips, color: .green)
                if breakdown.tipOut > 0 { line("− Tip-out", breakdown.tipOut, color: .orange) }
                Divider()
                line("Total", breakdown.total, color: .primary, bold: true)
            }
            VStack(alignment: .leading, spacing: 2) {
                let hours = breakdown.hours.formatted(.number.precision(.fractionLength(0...2)))
                Text("\(breakdown.shifts) \(breakdown.shifts == 1 ? "shift" : "shifts")\(breakdown.hours > 0 ? " · \(hours) hrs" : "")\(breakdown.hourly.map { " · \($0.formatted(.currency(code: "USD")))/hr" } ?? "")")
                if breakdown.untimedShifts > 0, breakdown.hours > 0 {
                    Text("\(breakdown.untimedShifts) \(breakdown.untimedShifts == 1 ? "shift without hours isn't" : "shifts without hours aren't") in $/hr")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .padding(16)
        .frame(minWidth: 240, alignment: .leading)
        .presentationCompactAdaptation(.popover)
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: String, _ amount: Double, color: Color, bold: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(bold ? .primary : .secondary)
            Spacer(minLength: 16)
            Text(amount, format: .currency(code: "USD")).foregroundStyle(color)
        }
        .font(bold ? .subheadline.weight(.bold) : .subheadline)
    }
}

extension View {
    /// Makes a total tappable to show how it adds up. Uses a tap only, so the card's swipes still work.
    func explainsTotal(_ title: String, records: @escaping () -> [EarningsRecord]) -> some View {
        modifier(ExplainTotalModifier(title: title, records: records))
    }
}

private struct ExplainTotalModifier: ViewModifier {
    let title: String
    let records: () -> [EarningsRecord]
    @State private var isShowing = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { isShowing = true }
            .popover(isPresented: $isShowing) {
                EarningsBreakdownView(title: title, breakdown: EarningsBreakdown(records()))
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows how this total adds up")
            .accessibilityAction(named: "Explain total") { isShowing = true }
    }
}
