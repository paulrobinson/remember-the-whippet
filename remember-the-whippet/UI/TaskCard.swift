import SwiftUI

/// A tag shown as its name, in the tag's colour on a 15% tint of it.
struct TagChip: View {
    let tag: Tag

    var body: some View {
        let colour = PaletteColour(named: tag.colourName).color
        Text(tag.name)
            .font(.caption)
            .foregroundStyle(colour)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(colour.opacity(0.15), in: Capsule())
    }
}

/// One task in a list, RTM style: a thin priority stripe on the left edge (red 1, amber 2,
/// blue 3, none for no priority), the full name (it wraps rather than being cut off), then the
/// repeat icon and tags as filled pills next to the due date on the right. Dates are grey and
/// never red: a past due date isn't treated as late.
struct TaskCard: View {
    let task: TaskItem
    let formatter: DueFormatter
    var onComplete: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(task.name)
                .font(.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let progress = task.snapshot.checklistProgress {
                Text(progress)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            if task.repeatRule != nil {
                Image(systemName: "arrow.clockwise")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Repeats")
            }
            ForEach(task.sortedTags) { TagPill(tag: $0) }
            Text(task.due.map(formatter.label) ?? "No date")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.leading, 16)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        .background(alignment: .leading) {
            Rectangle()
                .fill(Theme.priorityColour(task.priority) ?? .clear)
                .frame(width: 5)
        }
        .opacity(task.isCompleted ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(task.priority > 0 ? "Priority \(task.priority)" : "")
    }
}

/// A tag as a filled pill: white text on a darker shade of the tag's colour, so it stays
/// readable and easy to spot at a glance.
struct TagPill: View {
    let tag: Tag

    var body: some View {
        let colour = PaletteColour(named: tag.colourName)
        Text(tag.name)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(colour == .grey ? Color.gray : colour.textColor, in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
    }
}
