import SwiftUI

/// One scrolling line of tag chips: the shift's tags (tap to remove), recent tags (tap to add)
/// and a small field for a new one.
struct ShiftTagRow: View {
    @Binding var tags: [String]
    let suggestions: [String]
    var isEditing: FocusState<Bool>.Binding
    /// The tag being typed, kept by the form so Save can include it before Return is pressed.
    @Binding var newTag: String
    @State private var isAdding = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Image(systemName: "tag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                ForEach(tags, id: \.self) { tag in
                    chip(tag, selected: true) { tags.removeAll { $0 == tag } }
                        .accessibilityHint("Removes this tag")
                }
                ForEach(suggestions.filter { !ShiftTags.contains(tags, $0) }, id: \.self) { tag in
                    chip(tag, selected: false) { tags = ShiftTags.normalize(tags + [tag]) }
                        .accessibilityHint("Adds this tag")
                }
                if isAdding {
                    TextField("New tag", text: $newTag)
                        .focused(isEditing)
                        .submitLabel(.done)
                        .textInputAutocapitalization(.words)
                        .onSubmit(commit)
                        // Focus once the field exists; set in the same tap it can be dropped.
                        .onAppear { isEditing.wrappedValue = true }
                        .font(.caption.weight(.semibold))
                        .frame(width: 110)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(UIColor.secondarySystemBackground), in: Capsule())
                } else {
                    Button {
                        isAdding = true
                    } label: {
                        Label("Tag", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3])))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add a tag")
                }
            }
            .padding(.vertical, 1)
        }
        .onChange(of: isEditing.wrappedValue) { _, editing in
            if !editing { commit() }
        }
    }

    private func commit() {
        let typed = newTag
        newTag = ""
        isAdding = false
        isEditing.wrappedValue = false
        tags = Self.including(typed, in: tags)
    }

    /// The tags with a typed one added, if anything was typed.
    static func including(_ typed: String, in tags: [String]) -> [String] {
        typed.trimmingCharacters(in: .whitespaces).isEmpty ? tags : ShiftTags.normalize(tags + [typed])
    }

    private func chip(_ tag: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(tag)
                if selected {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(UIColor.secondarySystemBackground)), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Start, end and break on one line, or a button to add them.
struct ShiftTimesRow: View {
    @Binding var start: Date?
    @Binding var end: Date?
    @Binding var breakMinutes: Int
    /// Times to start from when the person taps Add.
    let suggested: () -> (start: Date, end: Date)

    static let breakChoices = [0, 10, 15, 20, 30, 45, 60, 90]

    var body: some View {
        if let start, let end {
            HStack(spacing: 6) {
                DatePicker("Start", selection: Binding(get: { start }, set: { self.start = $0 }),
                    displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("–").foregroundStyle(.secondary).accessibilityHidden(true)
                DatePicker("End", selection: Binding(get: { end }, set: { self.end = $0 }),
                    displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Spacer(minLength: 0)
                Menu {
                    Picker("Break", selection: $breakMinutes) {
                        ForEach(Self.breakChoices, id: \.self) { minutes in
                            Text(minutes == 0 ? "No break" : "\(minutes) min break").tag(minutes)
                        }
                    }
                } label: {
                    Label(breakMinutes == 0 ? "Break" : "\(breakMinutes)m", systemImage: "cup.and.saucer")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .accessibilityLabel(breakMinutes == 0 ? "No break" : "\(breakMinutes) minute break")
                Button {
                    self.start = nil
                    self.end = nil
                    breakMinutes = 0
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove start and end times")
            }
            .font(.subheadline)
        } else {
            Button {
                let times = suggested()
                self.start = times.start
                self.end = times.end
            } label: {
                Label("Add Start & End Times", systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
    }

    /// Up to now, rounded to the quarter hour: the last six hours.
    static func defaultTimes(now: Date = Date()) -> (start: Date, end: Date) {
        let quarter: TimeInterval = 15 * 60
        let end = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / quarter).rounded() * quarter)
        return (end.addingTimeInterval(-6 * 3600), end)
    }

    static func label(start: Date, end: Date, breakMinutes: Int) -> String {
        let range = "\(start.formatted(date: .omitted, time: .shortened))–\(end.formatted(date: .omitted, time: .shortened))"
        return breakMinutes > 0 ? "\(range) · \(breakMinutes)m break" : range
    }
}
