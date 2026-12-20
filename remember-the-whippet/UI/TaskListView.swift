import SwiftUI
import SwiftData

/// One list of tasks: a built-in view, a smart list or search results.
/// Swipe a card right to complete it; an Undo toast shows for a few seconds.
struct TaskListView: View {
    enum Kind: Equatable {
        case builtIn(BuiltInView)
        case smartList
        case search
    }

    let title: String
    let query: String
    let kind: Kind

    @Query(filter: #Predicate<TaskItem> { !$0.inInbox }) private var tasks: [TaskItem]
    @Query(filter: #Predicate<TaskItem> { $0.inInbox }, sort: \TaskItem.createdAt) private var inbox: [TaskItem]
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Environment(SheetSync.self) private var sheet
    @State private var showingAdd = false
    @State private var justCompleted: Completed?

    init(view: BuiltInView) {
        self.title = view.title
        self.query = view.query
        self.kind = .builtIn(view)
    }

    init(title: String, query: String, kind: Kind) {
        self.title = title
        self.query = query
        self.kind = kind
    }

    private var groupsByDay: Bool {
        if case .builtIn(let view) = kind { return view.groupsByDay }
        return false
    }

    var body: some View {
        let calendar = RTWCalendar.make()
        let now = clock.now
        let formatter = DueFormatter(calendar: calendar, now: now)
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parsed = Result { try QueryParser(calendar: calendar, now: now).parse(query) }
        let matching = (try? parsed.get()).map {
            QueryEvaluator(calendar: calendar, now: now).filter(tasks.map(\.snapshot), $0)
        } ?? []

        List {
            if kind == .builtIn(.dueToday), !inbox.isEmpty {
                InboxSection(tasks: inbox, formatter: formatter)
            }
            if kind == .search {
                searchStatus(parsed, count: matching.count)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if matching.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "checkmark.circle", description: Text(emptyDetail))
                    .padding(.top, 60)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if groupsByDay {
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
        .refreshable { await sheet.refresh() }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .animation(.default, value: matching.map(\.id))
        .navigationTitle(title)
        #if os(iOS)
        .navigationSubtitle(matching.count == 1 ? "1 task" : "\(matching.count) tasks")
        #endif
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
        TaskActions(context: context, log: sheet).complete(task, now: clock.now)
        withAnimation { justCompleted = Completed(taskID: task.id, name: task.name) }
    }

    private func undo(_ completed: Completed) {
        let id = completed.taskID
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        if let task = try? context.fetch(descriptor).first {
            TaskActions(context: context, log: sheet).uncomplete(task, now: clock.now)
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

    @ViewBuilder
    private func searchStatus(_ parsed: Result<TaskQuery, Error>, count: Int) -> some View {
        switch parsed {
        case .failure(let error):
            Label((error as? QueryError)?.message ?? "That query can't be read.", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(Theme.overdue)
        case .success:
            let hidden = query.localizedCaseInsensitiveContains("completed") ? "" : " Completed tasks are hidden."
            Text((count == 1 ? "1 match." : "\(count) matches.") + hidden)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var emptyTitle: String {
        switch kind {
        case .builtIn(.dueToday): "Nothing due today"
        case .builtIn(.dueTomorrow): "Nothing due tomorrow"
        case .builtIn(.dueThisWeek): "Nothing due this week"
        case .builtIn(.allTasks): "No tasks"
        case .smartList: "Nothing matches"
        case .search: "No matches"
        }
    }

    private var emptyDetail: String {
        switch kind {
        case .builtIn(.allTasks): "Add a task with the + button."
        case .builtIn: "Enjoy the walk."
        case .smartList: "Tasks show here when they match this smart list's query."
        case .search: "Try tag:home, priority:1, due:\"this week\" or words from a task."
        }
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
