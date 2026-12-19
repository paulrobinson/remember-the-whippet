import SwiftUI

/// A tag shown as its emoji then name, in the tag's colour on a 15% tint of it.
struct TagChip: View {
    let tag: Tag

    var body: some View {
        let colour = PaletteColour(named: tag.colourName).color
        Text([tag.emoji, tag.name].compactMap { $0 }.joined(separator: " "))
            .font(.caption)
            .foregroundStyle(colour)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(colour.opacity(0.15), in: Capsule())
    }
}

/// One task in a list: priority flash on the left, name and tags, due date on the right.
struct TaskCard: View {
    let task: TaskItem
    let formatter: DueFormatter

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Theme.priorityColour(task.priority) ?? .clear)
                .frame(width: 6)

            VStack(alignment: .leading, spacing: 6) {
                Text(task.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                let tags = task.sortedTags
                if !tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(tags) { TagChip(tag: $0) }
                    }
                }
            }
            .padding(.vertical, 12)
            .padding(.leading, 12)

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 4) {
                if let due = task.due {
                    HStack(spacing: 4) {
                        if task.repeatRule != nil {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(formatter.label(due))
                            .font(.subheadline)
                            .fontWeight(formatter.isToday(due) ? .semibold : .regular)
                            .foregroundStyle(formatter.isOverdue(due) && !task.isCompleted ? Theme.overdue : .primary)
                    }
                } else {
                    Text("No date")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let progress = task.snapshot.checklistProgress {
                    Label(progress, systemImage: "checklist")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.trailing, 14)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .opacity(task.isCompleted ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}
