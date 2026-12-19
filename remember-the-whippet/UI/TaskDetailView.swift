import SwiftUI
import SwiftData

/// Finds the task for a route by its id.
struct TaskDetailLoader: View {
    @Query private var matches: [TaskItem]

    init(id: UUID) {
        _matches = Query(filter: #Predicate<TaskItem> { $0.id == id })
    }

    var body: some View {
        if let task = matches.first {
            TaskDetailView(task: task)
        } else {
            ContentUnavailableView("Task not found", systemImage: "questionmark.circle")
        }
    }
}

struct TaskDetailView: View {
    @Bindable var task: TaskItem
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @State private var repeatText = ""
    @State private var confirmingDelete = false

    private var actions: TaskActions { TaskActions(context: context) }

    var body: some View {
        let formatter = DueFormatter(calendar: RTWCalendar.make(), now: clock.now)
        Form {
            Section {
                TextField("Task name", text: $task.name, axis: .vertical)
                    .font(.title3)
                    .onChange(of: task.name) { task.touch() }
            }

            Section("Due") {
                Toggle("Due date", isOn: hasDueBinding)
                if task.dueDate != nil {
                    DatePicker("Date", selection: dueDateBinding,
                               displayedComponents: task.hasDueTime ? [.date, .hourAndMinute] : [.date])
                    Toggle("Set a time", isOn: hasTimeBinding)
                    if let due = task.due, formatter.isOverdue(due), !task.isCompleted {
                        Text("Overdue").foregroundStyle(Theme.overdue)
                    }
                }
            }

            Section("Priority") {
                Picker("Priority", selection: priorityBinding) {
                    Text("None").tag(0)
                    Text("1").tag(1)
                    Text("2").tag(2)
                    Text("3").tag(3)
                }
                .pickerStyle(.segmented)
            }

            Section("Repeat") {
                TextField("e.g. every month, after 3 days", text: $repeatText)
                    .onSubmit(applyRepeat)
                    .autocorrectionDisabled()
                if let rule = task.repeatRule {
                    LabeledContent("Repeats", value: rule.summary)
                } else if !repeatText.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Not understood yet. Try \"every 2 weeks\" or \"after 3 days\".")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            let tags = task.sortedTags
            if !tags.isEmpty {
                Section("Tags") {
                    FlowLayout(spacing: 6) {
                        ForEach(tags) { TagChip(tag: $0) }
                    }
                    .padding(.vertical, 4)
                }
            }

            let checklist = task.checklist
            if !checklist.isEmpty {
                Section("Checklist \(checklist.filter(\.done).count)/\(checklist.count)") {
                    ForEach(checklist) { item in
                        Button {
                            toggle(item)
                        } label: {
                            Label(item.text, systemImage: item.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.done ? .secondary : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            let notes = task.sortedNotes
            if !notes.isEmpty {
                Section("Notes") {
                    ForEach(notes) { note in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.body)
                            Text(note.createdAt, format: .dateTime.day().month().year())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                if task.isCompleted {
                    Button("Mark as not done", systemImage: "arrow.uturn.backward") {
                        actions.uncomplete(task)
                    }
                } else {
                    Button("Complete", systemImage: "checkmark.circle") {
                        actions.complete(task)
                    }
                    .tint(Theme.complete)
                    Button("Postpone a day", systemImage: "arrow.right.circle") {
                        actions.postpone(task)
                    }
                }
                if task.postponeCount > 0 {
                    Text("Postponed \(task.postponeCount) time\(task.postponeCount == 1 ? "" : "s")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Delete task", systemImage: "trash", role: .destructive) {
                    confirmingDelete = true
                }
            }
        }
        .navigationTitle(task.isCompleted ? "Completed" : "Task")
        .onAppear { repeatText = task.repeatRule.map(\.summary).map { $0.lowercased() } ?? "" }
        .confirmationDialog("Delete this task?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                actions.delete(task)
                dismiss()
            }
        }
    }

    // MARK: - Bindings that keep modifiedAt up to date

    private var hasDueBinding: Binding<Bool> {
        Binding(
            get: { task.dueDate != nil },
            set: { on in
                task.due = on ? DueDate(date: Calendar.current.startOfDay(for: clock.now), hasTime: false) : nil
                task.touch()
            })
    }

    private var dueDateBinding: Binding<Date> {
        Binding(
            get: { task.dueDate ?? clock.now },
            set: { date in
                task.dueDate = task.hasDueTime ? date : RTWCalendar.make().startOfDay(for: date)
                task.touch()
            })
    }

    private var hasTimeBinding: Binding<Bool> {
        Binding(
            get: { task.hasDueTime },
            set: { on in
                let calendar = RTWCalendar.make()
                if let date = task.dueDate {
                    task.dueDate = on
                        ? calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date)
                        : calendar.startOfDay(for: date)
                }
                task.hasDueTime = on
                task.touch()
            })
    }

    private var priorityBinding: Binding<Int> {
        Binding(get: { task.priority }, set: { task.priority = $0; task.touch() })
    }

    private func applyRepeat() {
        let text = repeatText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            task.repeatRule = nil
        } else if let rule = RepeatRuleParser.parse(text) {
            task.repeatRule = rule
        }
        task.touch()
    }

    private func toggle(_ item: ChecklistItem) {
        var items = task.checklist
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].done.toggle()
        task.checklist = items
        task.touch()
    }
}
