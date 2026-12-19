import SwiftUI
import SwiftData

/// The Smart Add bar: one line, read as you type. Chips under the field show what was
/// understood; tapping one takes that part out of the line. Return adds the task.
struct AddTaskSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query(sort: \Tag.name) private var tags: [Tag]
    @State private var line = ""
    @State private var askingAboutTags: [String] = []
    @FocusState private var focused: Bool

    var body: some View {
        let calendar = RTWCalendar.make()
        let parsed = SmartAddParser(calendar: calendar, now: clock.now).parse(line)
        let chips = SmartAddEditing.chips(for: parsed, calendar: calendar, now: clock.now)
        let tagsByName = Dictionary(tags.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Pay window cleaner ^fri !2 #home", text: $line)
                    .focused($focused)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.sentences)
                    #endif
                    .submitLabel(.done)
                    .onSubmit { add(parsed, existing: Set(tagsByName.keys)) }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.accent, lineWidth: 2))

                if !chips.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(chips) { chip in
                            Button {
                                line = SmartAddEditing.removing(chip, from: line)
                            } label: {
                                ParsedChip(chip: chip, tag: tagName(chip).flatMap { tagsByName[$0] })
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Removes this from the task")
                        }
                    }
                }

                Text(chips.isEmpty
                     ? "^ due date, ! priority 1 to 3, # tag, * repeat. Anything else is the task name."
                     : "Tap a chip to remove it. Return adds the task.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(16)
            .background(Theme.background)
            .navigationTitle("New task")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add(parsed, existing: Set(tagsByName.keys)) }
                        .disabled(parsed.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
            .alert(newTagTitle, isPresented: askingBinding) {
                Button("Create and add") { save() }
                Button("Edit the line", role: .cancel) { focused = true }
            } message: {
                Text("No tag with this name exists yet. Check it isn't a typo.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func tagName(_ chip: SmartAddChip) -> String? {
        if case .tag(let name) = chip.kind { return name }
        return nil
    }

    private var newTagTitle: String {
        let names = askingAboutTags.map { "#\($0)" }.joined(separator: ", ")
        return askingAboutTags.count == 1 ? "Create the tag \(names)?" : "Create the tags \(names)?"
    }

    private var askingBinding: Binding<Bool> {
        Binding(get: { !askingAboutTags.isEmpty }, set: { if !$0 { askingAboutTags = [] } })
    }

    private func add(_ parsed: SmartAddResult, existing: Set<String>) {
        guard !parsed.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let new = parsed.newTags(existing: existing)
        if new.isEmpty {
            save()
        } else {
            askingAboutTags = new
        }
    }

    private func save() {
        askingAboutTags = []
        if TaskActions(context: context).add(line: line, now: clock.now) != nil {
            dismiss()
        }
    }
}

/// A chip for one parsed part of the line. Tags use their own colour and emoji;
/// a tag that doesn't exist yet shows grey with a plus.
private struct ParsedChip: View {
    let chip: SmartAddChip
    let tag: Tag?

    var body: some View {
        let colour = self.colour
        HStack(spacing: 4) {
            Text(label)
            Image(systemName: "xmark")
                .font(.caption2.weight(.semibold))
                .opacity(0.6)
        }
        .font(.subheadline)
        .foregroundStyle(colour)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(colour.opacity(0.15), in: Capsule())
    }

    private var label: String {
        switch chip.kind {
        case .tag(let name):
            if let tag { return [tag.emoji, tag.name].compactMap { $0 }.joined(separator: " ") }
            return "+ \(name)"
        default:
            return chip.text
        }
    }

    private var colour: Color {
        switch chip.kind {
        case .due: .primary
        case .priority: Theme.priorityColour(priority) ?? .primary
        case .repeatRule: .primary
        case .tag: PaletteColour(named: tag?.colourName ?? "grey").color
        }
    }

    private var priority: Int {
        Int(chip.text.split(separator: " ").last ?? "") ?? 0
    }
}
