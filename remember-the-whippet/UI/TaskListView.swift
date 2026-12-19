import SwiftUI
import SwiftData

/// Shows one of the built-in views: Due today, Due tomorrow, Due this week or All tasks.
/// Swipe a card right to complete it; an Undo toast shows for a few seconds.
struct TaskListView: View {
    let view: BuiltInView

    @Query private var tasks: [TaskItem]
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @State private var showingAdd = false
    @State private var justCompleted: Completed?

    var body: some View {
        let calendar = RTWCalendar.make()
        let now = clock.now
        let formatter = DueFormatter(calendar: calendar, now: now)
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let query = (try? QueryParser(calendar: calendar, now: now).parse(view.query)) ?? .all
        let matching = QueryEvaluator(calendar: calendar, now: now).filter(tasks.map(\.snapshot), query)

        List {
            if matching.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "checkmark.circle", description: Text(emptyDetail))
                    .padding(.top, 60)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if view.groupsByDay {
                ForEach(DayGrouper(calendar: calendar, now: now).groups(matching), id: \.kind) { group in
                    Section {
                        cards(group.tasks, byID, formatter)
                    } header: {
                        Text(heading(group.kind, formatter))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(group.kind == .overdue ? Theme.overdue : .secondary)
                            .textCase(nil)
                    }
                }
            } else {
                cards(TaskSorter().sorted(matching), byID, formatter)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .animation(.default, value: matching.map(\.id))
        .navigationTitle(view.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add task", systemImage: "plus") { showingAdd = true }
            }
        }
        .sheet(isPresented: $showingAdd) { AddTaskSheet() }
        .overlay(alignment: .bottom) {
            if let justCompleted {
                UndoToast(name: justCompleted.name) { undo(justCompleted) }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: justCompleted.id) {
                        try? await Task.sleep(for: .seconds(4))
                        withAnimation { self.justCompleted = nil }
                    }
            }
        }
    }

    @ViewBuilder
    private func cards(_ snapshots: [TaskSnapshot], _ byID: [UUID: TaskItem], _ formatter: DueFormatter) -> some View {
        ForEach(snapshots) { snapshot in
            if let task = byID[snapshot.id] {
                TaskCard(task: task, formatter: formatter)
                    // A hidden link keeps the card clean of the list's disclosure arrow.
                    .background {
                        NavigationLink(value: Route.task(task.id)) { EmptyView() }
                            .opacity(0)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        if !task.isCompleted {
                            Button {
                                complete(task)
                            } label: {
                                Label("Complete", systemImage: "checkmark")
                            }
                            .tint(Theme.complete)
                        }
                    }
            }
        }
    }

    private func complete(_ task: TaskItem) {
        TaskActions(context: context).complete(task, now: clock.now)
        withAnimation { justCompleted = Completed(taskID: task.id, name: task.name) }
    }

    private func undo(_ completed: Completed) {
        let id = completed.taskID
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        if let task = try? context.fetch(descriptor).first {
            TaskActions(context: context).uncomplete(task, now: clock.now)
        }
        withAnimation { justCompleted = nil }
    }

    private func heading(_ kind: DayGroup.Kind, _ formatter: DueFormatter) -> String {
        switch kind {
        case .overdue: "Overdue"
        case .day(let day): formatter.dayHeading(day)
        case .noDate: "No date"
        }
    }

    private var emptyTitle: String {
        switch view {
        case .dueToday: "Nothing due today"
        case .dueTomorrow: "Nothing due tomorrow"
        case .dueThisWeek: "Nothing due this week"
        case .allTasks: "No tasks"
        }
    }

    private var emptyDetail: String {
        view == .allTasks ? "Add a task with the + button." : "Enjoy the walk."
    }
}

private struct Completed: Equatable {
    let id = UUID()
    let taskID: UUID
    let name: String
}

/// "Completed: Book car service      Undo"
private struct UndoToast: View {
    let name: String
    let undo: () -> Void

    var body: some View {
        HStack {
            Text("Completed: \(name)")
                .lineLimit(1)
            Spacer(minLength: 12)
            Button("Undo", action: undo)
                .fontWeight(.semibold)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }
}
