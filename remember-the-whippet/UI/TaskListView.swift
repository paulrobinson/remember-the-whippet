import SwiftUI
import SwiftData

/// Shows one of the built-in views: Due today, Due tomorrow, Due this week or All tasks.
struct TaskListView: View {
    let view: BuiltInView

    @Query private var tasks: [TaskItem]
    @Environment(AppClock.self) private var clock
    @State private var showingAdd = false

    var body: some View {
        let calendar = RTWCalendar.make()
        let now = clock.now
        let formatter = DueFormatter(calendar: calendar, now: now)
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let query = (try? QueryParser(calendar: calendar, now: now).parse(view.query)) ?? .all
        let matching = QueryEvaluator(calendar: calendar, now: now).filter(tasks.map(\.snapshot), query)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if matching.isEmpty {
                    ContentUnavailableView(emptyTitle, systemImage: "checkmark.circle", description: Text(emptyDetail))
                        .padding(.top, 60)
                } else if view.groupsByDay {
                    ForEach(DayGrouper(calendar: calendar, now: now).groups(matching), id: \.kind) { group in
                        Text(heading(group.kind, formatter))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(group.kind == .overdue ? Theme.overdue : .secondary)
                            .padding(.top, 12)
                            .padding(.leading, 4)
                        cards(group.tasks, byID, formatter)
                    }
                } else {
                    cards(TaskSorter().sorted(matching), byID, formatter)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Theme.background)
        .navigationTitle(view.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add task", systemImage: "plus") { showingAdd = true }
            }
        }
        .sheet(isPresented: $showingAdd) { AddTaskSheet() }
    }

    @ViewBuilder
    private func cards(_ snapshots: [TaskSnapshot], _ byID: [UUID: TaskItem], _ formatter: DueFormatter) -> some View {
        ForEach(snapshots) { snapshot in
            if let task = byID[snapshot.id] {
                NavigationLink(value: Route.task(task.id)) {
                    TaskCard(task: task, formatter: formatter)
                }
                .buttonStyle(.plain)
            }
        }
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
