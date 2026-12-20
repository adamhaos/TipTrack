import Foundation
import SwiftData

// Compiled with Tests/Fixtures/Models-1.6.swift (the Shift and Job models exactly as 1.6
// shipped them). Writes a 1.6 store to the path given, for ShiftExtrasChecks to open with
// the current models and compare.
@main
struct MigrationSeed16 {
    static func main() throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let schema = Schema([Shift.self, Job.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let context = ModelContext(container)
        // "empty": a 1.6 store that was opened but never had a shift or job saved.
        if CommandLine.arguments.count > 2, CommandLine.arguments[2] == "empty" {
            try context.save()
            return
        }
        let job = Job(name: "Harbor & Vine", colorHex: "#007AFF", isDefault: true)
        context.insert(job)
        for index in 0..<40 {
            let shift = Shift(date: Date(timeIntervalSince1970: 1_790_000_000 + Double(index) * 86_400),
                creditTip: 100 + Double(index) + 0.25, cashTip: 20 + Double(index % 7), barTipOut: Double(index % 5),
                hoursWorked: index % 4 == 0 ? nil : 5.5, hourlyRate: index % 3 == 0 ? 2.13 : 0,
                notes: index % 6 == 0 ? "note \(index)" : "", job: index % 2 == 0 ? job : nil)
            shift.id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!
            shift.hiddenFromInsights = index % 9 == 0
            if index % 11 == 3 { shift.deletedAt = Date(timeIntervalSince1970: 1_800_000_000) }
            shift.scheduledEventID = index % 5 == 1 ? "event-\(index)" : nil
            context.insert(shift)
        }
        try context.save()
    }
}
