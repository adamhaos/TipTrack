import SwiftUI

struct ShiftDetailsSummary: View {
    let name: String
    let symbol: String
    let color: Color
    let total: Double
    let hours: Double
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    identity
                    earnings
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    identity
                    Spacer(minLength: 4)
                    earnings
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
            .strokeBorder(color.opacity(0.5), lineWidth: CardStyle.lineWidth))
        // A point of breathing room so the form row never clips the outline's edge.
        .padding(1)
    }

    private var identity: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            // The pay rate sits under the name so each side of the card reads as one group.
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if hours > 0 {
                        Text("\(hours.formatted(.number.precision(.fractionLength(0...2)))) hrs · \((total / hours).formatted(.currency(code: "USD")))/hr")
                            .monospacedDigit()
                    } else {
                        Text("Add hours to see your hourly rate")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var earnings: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("TOTAL EARNINGS")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(total, format: .currency(code: "USD"))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}
