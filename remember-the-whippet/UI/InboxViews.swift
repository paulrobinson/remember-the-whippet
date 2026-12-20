import SwiftUI
import SwiftData

/// Tasks Claude added through the Google Sheet, waiting to be confirmed. Shown at the top of
/// Due today. Tap one to edit it; Confirm moves it into my tasks.
struct InboxSection: View {
    let tasks: [TaskItem]
    let formatter: DueFormatter
    @Environment(\.modelContext) private var context

    var body: some View {
        Section {
            ForEach(tasks) { task in
                InboxRow(task: task, formatter: formatter)
            }
        } header: {
            HStack {
                Text("Inbox \u{00B7} \(tasks.count) from Claude")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .textCase(nil)
                Spacer()
                Button("Confirm all") {
                    withAnimation { TaskActions(context: context).confirmAll(tasks) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.complete)
                .textCase(nil)
            }
        }
    }
}

/// One Inbox task: a dashed card with what Smart Add understood, and a Confirm button.
struct InboxRow: View {
    let task: TaskItem
    let formatter: DueFormatter
    @Environment(\.modelContext) private var context

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.name)
                    .foregroundStyle(.primary)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let tags = task.sortedTags
                if !tags.isEmpty {
                    HStack(spacing: 6) { ForEach(tags) { TagChip(tag: $0) } }
                }
            }
            Spacer(minLength: 8)
            Button("Confirm") {
                withAnimation { TaskActions(context: context).confirm(task) }
            }
            .buttonStyle(.bordered)
            .tint(Theme.complete)
            .controlSize(.small)
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .foregroundStyle(.secondary)
        }
        .background {
            NavigationLink(value: Route.task(task.id)) { EmptyView() }
                .opacity(0)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var details: String {
        var parts: [String] = [task.due.map(formatter.label) ?? "No date"]
        if task.priority > 0 { parts.append("Priority \(task.priority)") }
        if let rule = task.repeatRule { parts.append(rule.summary) }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// The Inbox on its own, from the sidebar.
struct InboxView: View {
    @Query(filter: #Predicate<TaskItem> { $0.inInbox }, sort: \TaskItem.createdAt) private var inbox: [TaskItem]
    @Environment(AppClock.self) private var clock
    @Environment(SheetSync.self) private var sheet

    var body: some View {
        let formatter = DueFormatter(calendar: RTWCalendar.make(), now: clock.now)
        List {
            if inbox.isEmpty {
                ContentUnavailableView("Inbox is empty", systemImage: "tray",
                                       description: Text("Tasks Claude adds to the Google Sheet show up here."))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                InboxSection(tasks: inbox, formatter: formatter)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .refreshable { await sheet.refresh() }
        .navigationTitle("Inbox")
    }
}
