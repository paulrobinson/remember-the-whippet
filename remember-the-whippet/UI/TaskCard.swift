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

/// One task in a list: a priority circle (tap to complete), the name, and the due date on
/// the right in plain text. Tags (full names) and the repeat rule go on a second line, only
/// when the task has them. Past dates look the same as today: overdue isn't treated as late.
struct TaskCard: View {
    let task: TaskItem
    let formatter: DueFormatter
    var onComplete: (() -> Void)? = nil

    var body: some View {
        let tags = task.sortedTags
        let rule = task.repeatRule
        let progress = task.snapshot.checklistProgress
        HStack(alignment: .center, spacing: 12) {
            PriorityCircle(priority: task.priority, done: task.isCompleted) { onComplete?() }
                .accessibilityLabel(task.isCompleted ? "Completed" : "Complete \(task.name)")

            VStack(alignment: .leading, spacing: 3) {
                Text(task.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                if !tags.isEmpty || rule != nil || progress != nil {
                    TagLine(tags: tags, rule: rule, progress: progress)
                }
            }

            Spacer(minLength: 8)

            Text(task.due.map(formatter.label) ?? "No date")
                .font(.subheadline)
                .foregroundStyle(task.due == nil ? .secondary : .primary)
        }
        .padding(.vertical, 6)
        .opacity(task.isCompleted ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// The circle in front of a task, in its priority colour: red 1, orange 2, blue 3, grey none.
struct PriorityCircle: View {
    let priority: Int
    var done = false
    let action: () -> Void

    var body: some View {
        let colour = Theme.priorityColour(priority) ?? Theme.noPriority
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(colour, lineWidth: 2)
                if done {
                    Circle().fill(Theme.accent)
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 24, height: 24)
            .frame(width: 32, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "#computer #quick  ↻ every week  ☑ 1/3" under a task's name.
private struct TagLine: View {
    let tags: [Tag]
    let rule: RepeatRule?
    let progress: String?

    var body: some View {
        FlowLayout(spacing: 10) {
            ForEach(tags) { tag in
                Text("#" + [tag.emoji, tag.name].compactMap { $0 }.joined(separator: " "))
                    .foregroundStyle(PaletteColour(named: tag.colourName).textColor)
            }
            if let rule {
                Label(rule.summary.lowercased(), systemImage: "arrow.clockwise")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
            }
            if let progress {
                Label(progress, systemImage: "checklist")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
    }
}
