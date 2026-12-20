import SwiftUI
import UIKit

// MARK: - Shared Motion

/// A dollar amount whose digits roll to each new value.
struct RollingCurrencyText: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let amount: Double

    var body: some View {
        Text(amount, format: .currency(code: "USD"))
            .contentTransition(reduceMotion ? .identity : .numericText(value: amount))
            // Rolls when a shift is saved, but not when a swipe swaps in another period.
            .transaction(value: amount) { transaction in
                if !reduceMotion && !transaction.disablesAnimations {
                    transaction.animation = .snappy(duration: 0.4)
                }
            }
    }
}

/// Shrinks slightly while pressed, for keys and tappable cards.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Turns a card edge-on, swaps its content, then turns the new content in from
/// the other side, like flipping between cards in a wallet.
enum CardTurn {
    @MainActor
    static func perform(_ turn: Binding<Double>, forward: Bool, reduceMotion: Bool,
                        change: @escaping () -> Void) {
        guard !reduceMotion else {
            switchInPlace(change)
            return
        }
        let direction: Double = forward ? 1 : -1
        Haptics.tap()
        withAnimation(.easeIn(duration: 0.18)) {
            turn.wrappedValue = -90 * direction
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                change()
                turn.wrappedValue = 90 * direction
            }
            // Same spring as the wallet-card flip this is modeled on.
            withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
                turn.wrappedValue = 0
            }
        }
    }

    /// Swaps in another period with no motion: the text and numbers stay put and
    /// just change.
    @MainActor
    static func switchInPlace(_ change: () -> Void) {
        Haptics.tap()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

extension View {
    func cardTurn(_ degrees: Double) -> some View {
        rotation3DEffect(.degrees(degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
    }

    /// Swipe left for the next period and right for the previous one. Runs alongside
    /// taps and vertical scrolling, and ignores drags that are mostly up or down.
    func periodSwipe(canGoForward: Bool = true, onPrevious: @escaping () -> Void,
                     onNext: @escaping () -> Void) -> some View {
        overlay(alignment: .leading) {
            PeriodArrowTab(systemImage: "chevron.backward", isEnabled: true, action: onPrevious)
                .accessibilityLabel("Previous period")
                // Centre the tab on the card's edge so half of it sits outside.
                .offset(x: -PeriodArrowTab.hitSize / 2)
        }
        .overlay(alignment: .trailing) {
            PeriodArrowTab(systemImage: "chevron.forward", isEnabled: canGoForward, action: onNext)
                .accessibilityLabel("Next period")
                .offset(x: PeriodArrowTab.hitSize / 2)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    switch CalendarNavigation.swipe(width: value.translation.width,
                        height: value.translation.height,
                        predictedWidth: value.predictedEndTranslation.width) {
                    case .next?:
                        if canGoForward { onNext() }
                        else { Haptics.blocked() }
                    case .previous?: onPrevious()
                    case nil: break
                    }
                }
        )
    }

    /// The card look shared by the dashboard stats. The shadow sits on the background
    /// shape only, so the card's text isn't rendered offscreen to draw it.
    func dashboardCardBackground(colorful: Bool) -> some View {
        background {
            RoundedRectangle(cornerRadius: CardStyle.cornerRadius)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
                .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 3)
        }
        .overlay(RoundedRectangle(cornerRadius: CardStyle.cornerRadius).strokeBorder(
            colorful ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.13),
            lineWidth: CardStyle.lineWidth
        ))
    }
}

/// The app's haptic vocabulary, so the same kind of action feels the same everywhere.
@MainActor
enum Haptics {
    /// Small moves: changing a period or day, typing on the keypad, hiding or showing a shift.
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    /// Something was saved, logged, duplicated or restored.
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    /// Shifts were moved to Recently Deleted.
    static func delete() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    /// An action that can't go any further, like swiping past the current week.
    static func blocked() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.5) }
}

/// The one outline every card shares, so corners and borders match across screens.
/// strokeBorder keeps the line inside the shape, so a containing row can't shave it.
enum CardStyle {
    static let cornerRadius: CGFloat = 18
    static let lineWidth: CGFloat = 1.5
}

/// A form section title with a small tinted icon, matching the job-icon style.
struct FormSectionHeader: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    @ScaledMetric(relativeTo: .footnote) private var badge: CGFloat = 20

    init(_ title: LocalizedStringKey, systemImage: String, color: Color) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: badge * 0.5, weight: .bold))
                .foregroundStyle(color)
                .frame(width: badge, height: badge)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: badge * 0.3, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

/// A small capsule tab that straddles a stats card's side edge. It shares the card's
/// fill and border so it reads as part of the card, yet stands out past its edge.
struct PeriodArrowTab: View {
    @Environment(\.tipTrackColorful) private var colorful
    static let hitSize: CGFloat = 44

    let systemImage: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 20, height: 34)
                .background {
                    Capsule()
                        .fill(Color(UIColor.secondarySystemGroupedBackground))
                        .shadow(color: .black.opacity(0.08), radius: 3, x: 0, y: 1)
                }
                .overlay(Capsule().strokeBorder(
                    colorful ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.13),
                    lineWidth: CardStyle.lineWidth
                ))
                .frame(width: Self.hitSize, height: Self.hitSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

/// A dollar amount at a fixed size that never scrolls or drags, so a swipe on the
/// card always reaches the card. Only an amount too wide for its box shrinks to fit.
struct OverflowCurrency: View {
    let amount: Double
    let size: CGFloat
    let alignment: Alignment

    var body: some View {
        RollingCurrencyText(amount: amount)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // Shrink only for width; a squeezed card height must not shrink the amount.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: alignment)
    }
}

// MARK: - Summary Components
struct IncomeRatioBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filled = false
    let credit: Double
    let netCash: Double
    
    private var creditRatio: Double {
        let total = credit + netCash
        return total > 0 ? min(1, max(0, credit / total)) : 0.5
    }

    private var hasEarnings: Bool { credit + netCash > 0 }
    private let creditGradient = LinearGradient(colors: [.blue, .cyan], startPoint: .leading, endPoint: .trailing)
    private let cashGradient = LinearGradient(colors: [.green, .mint], startPoint: .leading, endPoint: .trailing)

    private var creditPercentage: Int {
        guard credit + netCash > 0 else { return 0 }
        return min(100, max(0, Int((creditRatio * 100).rounded())))
    }

    private var cashPercentage: Int {
        guard credit + netCash > 0 else { return 0 }
        return 100 - creditPercentage
    }
    
    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                ratioLabel(
                    percentage: creditPercentage,
                    title: "Credit",
                    amount: credit,
                    color: .blue,
                    alignment: .leading
                )

                Spacer()

                ratioLabel(
                    percentage: cashPercentage,
                    title: "Cash",
                    amount: netCash,
                    color: .green,
                    alignment: .trailing
                )
            }

            GeometryReader { geo in
                Group {
                    if !hasEarnings {
                        // Gray placeholder, so empty periods keep the same card height.
                        Rectangle().fill(Color.secondary.opacity(0.25))
                    } else if creditRatio >= 1 || creditRatio <= 0 {
                        // One full-width segment: an empty second segment left a gap that
                        // cut off the rounded end.
                        Rectangle().fill(creditRatio >= 1 ? creditGradient : cashGradient)
                    } else {
                        HStack(spacing: 2) {
                            Rectangle()
                                .fill(creditGradient)
                                .frame(width: max(0, (geo.size.width - 2) * creditRatio))
                            Rectangle()
                                .fill(cashGradient)
                        }
                    }
                }
                .transaction(value: creditRatio) { transaction in
                    if !reduceMotion && !transaction.disablesAnimations {
                        transaction.animation = .smooth(duration: 0.5)
                    }
                }
                .mask(alignment: .leading) {
                    Capsule().frame(width: filled ? geo.size.width : 0)
                }
            }
            .frame(height: 8)
            .onAppear {
                guard !filled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.7).delay(0.1)) { filled = true }
            }
        }
    }

    private func ratioLabel(
        percentage: Int,
        title: String,
        amount: Double,
        color: Color,
        alignment: HorizontalAlignment
    ) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            Text("\(percentage)% \(title)")
                .font(.caption)
                .bold()
                .foregroundStyle(hasEarnings ? color : .secondary)

            Text(amount, format: .currency(code: "USD"))
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// The small caption over a stats card, naming the job when the dashboard shows only one.
func periodCaption(_ period: String, jobName: String?) -> String {
    guard let jobName, !jobName.isEmpty else { return period }
    return "\(period) · \(jobName)"
}

// MARK: - Monthly Stats Card
struct MonthlyStatsCard: View {
    @Environment(\.tipTrackColorful) private var colorfulTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn: Double = 0
    let shifts: [Shift]
    let month: Date
    /// The job the dashboard is showing, or nil for all jobs.
    var jobName: String? = nil
    let canGoForward: Bool
    let onPreviousMonth: () -> Void
    let onNextMonth: () -> Void
    let onOpenHistory: () -> Void
    let onReturnToToday: () -> Void
    
    private struct MonthTotals {
        var credit = 0.0
        var netCash = 0.0
        var tipOut = 0.0
        var count = 0
        var timedHours = 0.0
        var timedEarnings = 0.0
        var total: Double { credit + netCash }
        var averageHourly: Double? { timedHours > 0 ? timedEarnings / timedHours : nil }
    }

    /// Adds up the month in one pass; the card reads several totals on every update.
    private var totals: MonthTotals {
        var totals = MonthTotals()
        guard let interval = Calendar.current.dateInterval(of: .month, for: month) else { return totals }
        for shift in shifts where interval.start <= shift.date && shift.date < interval.end {
            totals.credit += shift.creditEarnings
            totals.netCash += shift.netCash
            totals.tipOut += shift.barTipOut
            totals.count += 1
            if let hours = shift.hoursWorked, hours > 0 {
                totals.timedHours += hours
                totals.timedEarnings += shift.totalEarnings
            }
        }
        return totals
    }

    private var monthRecords: [EarningsRecord] {
        guard let interval = Calendar.current.dateInterval(of: .month, for: month) else { return [] }
        return shifts.filter { interval.start <= $0.date && $0.date < interval.end }.map(\.earningsRecord)
    }

    var body: some View {
        let totals = totals
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                Text(periodCaption(month.formatted(.dateTime.month(.abbreviated).year()), jobName: jobName))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text("Monthly Stats")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("TOTAL EARNINGS")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)

                    OverflowCurrency(amount: totals.total, size: 22, alignment: .trailing)
                        .frame(height: 30)

                    periodDetails(count: totals.count, averageHourly: totals.averageHourly)
                }
                .explainsTotal(month.formatted(.dateTime.month(.wide).year())) { monthRecords }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    periodMetric(title: "Monthly Credit", amount: totals.credit, color: .blue)
                    periodMetric(title: "Monthly Net Cash", amount: totals.netCash, color: .green)
                }

                if totals.tipOut > 0 {
                    Text("Tip Out: \(totals.tipOut, format: .currency(code: "USD"))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                IncomeRatioBar(credit: totals.credit, netCash: totals.netCash)
            }
        }

        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .dashboardCardBackground(colorful: colorfulTheme)
        // A long amount's scroller must not take a drag mid-turn (it crashed UIKit).
        .scrollDisabled(turn != 0)
        .cardTurn(turn)
        .contentShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius))
        .onTapGesture(perform: onOpenHistory)
        .periodSwipe(canGoForward: canGoForward,
            onPrevious: { slide(to: .leading, onPreviousMonth) },
            onNext: { slide(to: .trailing, onNextMonth) })
        .accessibilityAction(named: "View monthly history", onOpenHistory)
        .accessibilityAction(named: "Previous month") { slide(to: .leading, onPreviousMonth) }
        .accessibilityAction(named: "Next month") { if canGoForward { slide(to: .trailing, onNextMonth) } }
        .overlay(alignment: .top) {
            if canGoForward {
                ReturnToTodayBubble(period: "month") { slide(to: .trailing, onReturnToToday) }
                    .offset(y: -10)
            }
        }
    }

    private func slide(to edge: Edge, _ action: @escaping () -> Void) {
        // One turn at a time: a swipe that lands mid-flip is ignored.
        guard turn == 0 else { return }
        CardTurn.perform($turn, forward: edge == .trailing, reduceMotion: reduceMotion, change: action)
    }

    private func periodDetails(count: Int, averageHourly: Double?) -> some View {
        HStack(spacing: 5) {
            Text("\(count) \(count == 1 ? "shift" : "shifts")")
            if let averageHourly {
                Text("·")
                Text("\(averageHourly, format: .currency(code: "USD"))/hr")
            }
        }
        .font(.caption2.bold())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func periodMetric(title: String, amount: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            OverflowCurrency(amount: amount, size: 20, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.24), lineWidth: 1))
    }

}

// MARK: - Current Week Summary
struct CurrentWeekSummaryCard: View {
    @Environment(\.tipTrackColorful) private var colorfulTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn: Double = 0
    let dateRange: String
    /// The job the dashboard is showing, or nil for all jobs.
    var jobName: String? = nil
    let credit: Double
    let netCash: Double
    let shiftCount: Int
    let averageHourly: Double?
    let canGoForward: Bool
    let onPreviousWeek: () -> Void
    let onNextWeek: () -> Void
    let onOpenWeek: () -> Void
    let onReturnToToday: () -> Void
    /// The week's shifts, for the total's breakdown.
    var weekShifts: [Shift] = []

    private var total: Double {
        credit + netCash
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                Text(periodCaption(dateRange, jobName: jobName))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text("Weekly Stats")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("TOTAL EARNINGS")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)

                    OverflowCurrency(amount: total, size: 22, alignment: .trailing)
                        .frame(height: 30)

                    periodDetails
                }
                .explainsTotal("Week of \(dateRange)") { weekShifts.map(\.earningsRecord) }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    weeklyMetric(title: "Weekly Credit", amount: credit, color: .blue)
                    weeklyMetric(title: "Weekly Net Cash", amount: netCash, color: .green)
                }

                IncomeRatioBar(credit: credit, netCash: netCash)
            }
        }

        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .dashboardCardBackground(colorful: colorfulTheme)
        // A long amount's scroller must not take a drag mid-turn (it crashed UIKit).
        .scrollDisabled(turn != 0)
        .cardTurn(turn)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenWeek)
        .periodSwipe(canGoForward: canGoForward,
            onPrevious: { slide(to: .leading, onPreviousWeek) },
            onNext: { slide(to: .trailing, onNextWeek) })
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the displayed week breakdown")
        .accessibilityAction(named: "Previous week") { slide(to: .leading, onPreviousWeek) }
        .accessibilityAction(named: "Next week") { if canGoForward { slide(to: .trailing, onNextWeek) } }
        .overlay(alignment: .top) {
            if canGoForward {
                ReturnToTodayBubble(period: "week") { slide(to: .trailing, onReturnToToday) }
                    .offset(y: -10)
            }
        }
    }

    private func slide(to edge: Edge, _ action: @escaping () -> Void) {
        // One turn at a time: a swipe that lands mid-flip is ignored.
        guard turn == 0 else { return }
        CardTurn.perform($turn, forward: edge == .trailing, reduceMotion: reduceMotion, change: action)
    }

    private func weeklyMetric(title: String, amount: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            OverflowCurrency(amount: amount, size: 20, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.24), lineWidth: 1))
    }

    private var periodDetails: some View {
        HStack(spacing: 5) {
            Text("\(shiftCount) \(shiftCount == 1 ? "shift" : "shifts")")
            if let averageHourly {
                Text("·")
                Text("\(averageHourly, format: .currency(code: "USD"))/hr")
            }
        }
        .font(.caption2.bold())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

}

// MARK: - 6. Custom 4x3 Currency Numpad
struct CustomNumpadView: View {
    let onKeyPress: (String) -> Void
    
    private let keys: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        [".", "0", "⌫"]
    ]
    
    var body: some View {
        VStack(spacing: 8) {
            ForEach(keys, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            Haptics.tap()
                            onKeyPress(key)
                        } label: {
                            Text(key)
                                .font(.title2)
                                .bold()
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color(UIColor.secondarySystemFill))
                                .foregroundColor(.primary)
                                .cornerRadius(12)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.92))
                    }
                }
            }
        }
    }
}

private struct ReturnToTodayBubble: View {
    let period: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Today", systemImage: "arrow.uturn.forward")
                .font(.caption2.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.accentColor.opacity(0.35)))
                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .accessibilityLabel("Return to current \(period)")
    }
}
