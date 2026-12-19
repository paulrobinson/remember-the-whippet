import SwiftUI
import SwiftData

enum Route: Hashable {
    case view(BuiltInView)
    case task(UUID)
    case tags
    case tag(UUID)
    case smartList(UUID)
    case search
}

/// The sidebar sits underneath; the app opens straight onto Due today.
struct RootView: View {
    @State private var path: [Route] = [.view(.dueToday)]
    @Environment(AppClock.self) private var clock
    @Environment(CompletionLogger.self) private var log
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            SidebarView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .view(let view):
                        TaskListView(view: view)
                    case .task(let id):
                        TaskDetailLoader(id: id)
                    case .tags:
                        TagsView()
                    case .tag(let id):
                        EditTagLoader(id: id)
                    case .smartList(let id):
                        SmartListLoader(id: id)
                    case .search:
                        SearchView()
                    }
                }
        }
        .tint(Theme.accent)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                clock.refresh()
                log.flush()
            }
        }
    }
}

struct SidebarView: View {
    @Query private var tasks: [TaskItem]
    @Query(sort: \Tag.name) private var tags: [Tag]
    @Query(sort: \SmartList.sortOrder) private var smartLists: [SmartList]
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @State private var showingSettings = false
    @State private var showingAdd = false

    var body: some View {
        let calendar = RTWCalendar.make()
        let snapshots = tasks.map(\.snapshot)
        let parser = QueryParser(calendar: calendar, now: clock.now)
        let evaluator = QueryEvaluator(calendar: calendar, now: clock.now)

        List {
            Section("Views") {
                ForEach(BuiltInView.allCases, id: \.self) { view in
                    let query = (try? parser.parse(view.query)) ?? .all
                    NavigationLink(value: Route.view(view)) {
                        Label(view.title, systemImage: icon(view))
                            .badge(evaluator.filter(snapshots, query).count)
                    }
                }
            }
            Section("Smart lists") {
                ForEach(smartLists) { list in
                    let query = (try? parser.parse(list.query)).map { evaluator.filter(snapshots, $0).count }
                    NavigationLink(value: Route.smartList(list.id)) {
                        Label(list.name, systemImage: "line.3.horizontal.decrease.circle")
                            .badge(query ?? 0)
                    }
                }
                .onDelete { offsets in
                    for index in offsets { TaskActions(context: context).delete(smartLists[index]) }
                }
                NavigationLink(value: Route.search) {
                    Label(smartLists.isEmpty ? "Search to make a smart list" : "Search", systemImage: "magnifyingglass")
                }
            }
            Section("Tags") {
                if !tags.isEmpty {
                    FlowRow(tags: tags)
                }
                NavigationLink(value: Route.tags) {
                    Label("Edit tags", systemImage: "tag")
                }
            }
        }
        .navigationTitle(Store.isPreviewApp ? "RTW Preview" : "Remember the Whippet")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add task", systemImage: "plus") { showingAdd = true }
            }
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: Route.search) {
                    Label("Search", systemImage: "magnifyingglass")
                }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Settings", systemImage: "gearshape") { showingSettings = true }
            }
        }
        .sheet(isPresented: $showingAdd) { AddTaskSheet() }
        .sheet(isPresented: $showingSettings) { SettingsView() }
    }

    private func icon(_ view: BuiltInView) -> String {
        switch view {
        case .dueToday: "sun.max"
        case .dueTomorrow: "sunrise"
        case .dueThisWeek: "calendar"
        case .allTasks: "tray.full"
        }
    }
}

/// Tag chips wrapped onto as many lines as they need.
private struct FlowRow: View {
    let tags: [Tag]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags) { TagChip(tag: $0) }
        }
        .padding(.vertical, 4)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
