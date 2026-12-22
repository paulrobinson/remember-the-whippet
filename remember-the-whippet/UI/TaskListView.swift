import SwiftUI
import SwiftData

/// One list of tasks: a built-in view, a smart list or search results.
/// Swipe a row right to complete it, or left to postpone it to tomorrow; an Undo bar
/// shows for a few seconds after either. Today has the progress ring at the top.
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
    @State private var undoable: Undoable?
    @State private var filter = ""

    init(view: BuiltInView, title: String? = nil) {
        self.title = title ?? view.title
        self.query = view.query
        self.kind = .builtIn(view)
    }

    init(title: String, query: String, kind: Kind) {
        self.title = title
        self.query = query
        self.kind = kind
    }

    private var isToday: Bool { kind == .builtIn(.dueToday) }

    private var groupsByDay: Bool {
        if case .builtIn(let view) = kind { return view.groupsByDay }
        return false
    }

    private var showsSettings: Bool {
        kind == .builtIn(.dueToday) || kind == .builtIn(.dueThisWeek)
    }

    var body: some View {
        let calendar = RTWCalendar.make()
        let now = clock.now
        let formatter = DueFormatter(calendar: calendar, now: now)
        let snapshots = tasks.map(\.snapshot)
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parser = QueryParser(calendar: calendar, now: now)
        let evaluator = QueryEvaluator(calendar: calendar, now: now)
        let parsed = Result { try parser.parse(query) }
        let all = (try? parsed.get()).map { evaluator.filter(snapshots, $0) } ?? []
        let matching = TaskFilter.apply(filter, to: all)

        List {
            if isToday {
                let done = doneTodayCount(snapshots, calendar: calendar, now: now)
                TodayHeader(left: all.count, done: done, dateText: formatter.shortDate(now))
                    .listRowSeparator(.hidden)
                if !inbox.isEmpty {
                    InboxSection(tasks: inbox, formatter: formatter)
                }
                if all.isEmpty {
                    let tomorrow = (try? parser.parse(BuiltInView.dueTomorrow.query)).map { evaluator.filter(snapshots, $0).count } ?? 0
                    AllDoneView(done: done, tomorrow: tomorrow)
                        .listRowSeparator(.hidden)
                }
            }
            if kind == .search {
                searchStatus(parsed, count: matching.count)
                    .listRowSeparator(.hidden)
            }
            if matching.isEmpty {
                if !(isToday && all.isEmpty) {
                    ContentUnavailableView(filter.isEmpty ? emptyTitle : "No matches",
                                           systemImage: "checkmark.circle",
                                           description: Text(filter.isEmpty ? emptyDetail : "Nothing here matches \u{201C}\(filter)\u{201D}."))
                        .padding(.top, 40)
                        .listRowSeparator(.hidden)
                }
            } else if groupsByDay {
                ForEach(DayGrouper(calendar: calendar, now: now).groups(matching), id: \.kind) { group in
                    Section {
                        rows(group.tasks, byID, formatter)
                    } header: {
                        Text(heading(group.kind, formatter))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                rows(TaskSorter().sorted(matching), byID, formatter)
            }
        }
        .listStyle(.plain)
        .refreshable { await sheet.refresh() }
        .animation(.default, value: matching.map(\.id))
        .navigationTitle(isToday ? "" : title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(isToday ? .inline : .large)
        .modifier(FilterField(text: $filter, enabled: kind != .search))
        #endif
        .toolbar {
            if showsSettings {
                ToolbarItem(placement: .primaryAction) { SettingsButton() }
            }
        }
        .overlay(alignment: .bottom) {
            if let undoable {
                UndoBar(message: undoable.message) { undo(undoable) }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: undoable.id) {
                        try? await Task.sleep(for: .seconds(4))
                        withAnimation { self.undoable = nil }
                    }
            }
        }
    }

    @ViewBuilder
    private func rows(_ snapshots: [TaskSnapshot], _ byID: [UUID: TaskItem], _ formatter: DueFormatter) -> some View {
        ForEach(snapshots) { snapshot in
            if let task = byID[snapshot.id] {
                TaskCard(task: task, formatter: formatter) { complete(task) }
                    // A hidden link keeps the row clean of the list's disclosure arrow.
                    .background {
                        NavigationLink(value: Route.task(task.id)) { EmptyView() }
                            .opacity(0)
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 16))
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
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if !task.isCompleted {
                            Button {
                                postpone(task)
                            } label: {
                                Label("Tomorrow", systemImage: "calendar")
                            }
                            .tint(Theme.postpone)
                        }
                    }
            }
        }
    }

    private func complete(_ task: TaskItem) {
        guard !task.isCompleted else { return }
        TaskActions(context: context, log: sheet).complete(task, now: clock.now)
        withAnimation { undoable = Undoable(taskID: task.id, action: .completed, message: "Completed: \(task.name)") }
    }

    private func postpone(_ task: TaskItem) {
        let before = task.due
        TaskActions(context: context, log: sheet).postpone(task, now: clock.now)
        withAnimation { undoable = Undoable(taskID: task.id, action: .postponed(before), message: "Postponed to tomorrow") }
    }

    private func undo(_ item: Undoable) {
        let id = item.taskID
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        if let task = try? context.fetch(descriptor).first {
            let actions = TaskActions(context: context, log: sheet)
            switch item.action {
            case .completed: actions.uncomplete(task, now: clock.now)
            case .postponed(let before): actions.unpostpone(task, to: before, now: clock.now)
            }
        }
        withAnimation { undoable = nil }
    }

    private func heading(_ kind: DayGroup.Kind, _ formatter: DueFormatter) -> String {
        switch kind {
        case .overdue: "Earlier"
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
                .foregroundStyle(Theme.warning)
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
        case .builtIn(.allTasks): "Add a task with the + tab."
        case .builtIn: "Enjoy the walk."
        case .smartList: "Tasks show here when they match this smart list's query."
        case .search: "Try tag:home, priority:1, due:\"this week\" or words from a task."
        }
    }
}

/// What the Undo bar can take back.
private struct Undoable: Equatable {
    enum Action: Equatable {
        case completed
        case postponed(DueDate?)
    }

    let id = UUID()
    let taskID: UUID
    let action: Action
    let message: String
}

#if os(iOS)
/// The Filter box under the title: narrows the tasks on this page as you type.
private struct FilterField: ViewModifier {
    @Binding var text: String
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Filter")
        } else {
            content
        }
    }
}
#endif
