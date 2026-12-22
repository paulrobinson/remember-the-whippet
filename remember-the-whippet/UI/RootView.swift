import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
#endif

enum Route: Hashable {
    case view(BuiltInView)
    case task(UUID)
    case tags
    case tag(UUID)
    case smartList(UUID)
    case search
    case inbox
    /// Open tasks with one tag, from a tag chip on the Lists tab.
    case tagTasks(String)
}

/// The tab bar: Today, Week, + (add a task), Lists and Search. The app opens on Today.
struct RootView: View {
    enum AppTab: Hashable {
        case today, week, add, lists, search
    }

    @State private var selection: AppTab = .today
    @State private var showingAdd = false
    @Query(filter: #Predicate<TaskItem> { !$0.inInbox && $0.completedAt == nil }) private var open: [TaskItem]
    @Environment(AppClock.self) private var clock
    @Environment(SheetSync.self) private var sheet
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) {
                NavigationStack { TaskListView(view: .dueToday).withRoutes() }
            }
            .badge(badgeCount(open.map(\.snapshot), calendar: RTWCalendar.make(), now: clock.now))
            Tab("Week", systemImage: "calendar", value: AppTab.week) {
                NavigationStack { TaskListView(view: .dueThisWeek, title: "This week").withRoutes() }
            }
            Tab("Add", systemImage: "plus.circle.fill", value: AppTab.add) {
                Color.clear
            }
            Tab("Lists", systemImage: "list.bullet", value: AppTab.lists) {
                ListsView()
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { SearchView().withRoutes() }
            }
        }
        .tint(Theme.accent)
        // The + tab opens the add sheet and leaves you where you were.
        .onChange(of: selection) { old, new in
            if new == .add {
                showingAdd = true
                selection = old
            }
        }
        .sheet(isPresented: $showingAdd) { AddTaskSheet() }
        .task { await followMidnight() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            sheet.scheduleSync()
            Task { await BadgeKeeper.shared.update(context) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                clock.refresh()
                mergeDuplicates()
                Task {
                    await BadgeKeeper.shared.update(context)
                    await sheet.refresh()
                }
            case .background:
                Task { await BadgeKeeper.shared.update(context) }
                syncBeforeSuspending()
            default:
                break
            }
        }
    }
}

extension View {
    /// Where each tab's links go.
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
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
            case .inbox:
                InboxView()
            case .tagTasks(let name):
                TaskListView(title: "#" + name, query: "tag:" + name, kind: .smartList)
            }
        }
    }
}

extension RootView {
    /// Copies made by iCloud sync (the same tag, task or smart list twice) become one.
    func mergeDuplicates() {
        do {
            try DuplicateMerger(context: context).run()
        } catch {
            print("Merging duplicates failed: \(error)")
        }
    }

    /// While the app stays open past midnight, moves the lists and the badge on to the new day.
    func followMidnight() async {
        let calendar = RTWCalendar.make()
        while !Task.isCancelled {
            let midnight = calendar.adding(days: 1, to: calendar.startOfDay(for: .now))
            try? await Task.sleep(for: .seconds(max(1, midnight.timeIntervalSinceNow + 1)))
            guard !Task.isCancelled else { return }
            clock.refresh()
            await BadgeKeeper.shared.update(context)
        }
    }

    /// Leaving the app: sync straight away, asking iOS for a little time to finish.
    func syncBeforeSuspending() {
        #if os(iOS)
        let id = UIApplication.shared.beginBackgroundTask(withName: "Sync to sheet")
        Task {
            await sheet.syncNow()
            UIApplication.shared.endBackgroundTask(id)
        }
        #else
        Task { await sheet.syncNow() }
        #endif
    }
}

/// The Lists tab: tiles for the Inbox and the built-in lists, then smart lists, then tags.
struct ListsView: View {
    @Query(filter: #Predicate<TaskItem> { !$0.inInbox }) private var tasks: [TaskItem]
    @Query(filter: #Predicate<TaskItem> { $0.inInbox }) private var inbox: [TaskItem]
    @Query(sort: \Tag.name) private var tags: [Tag]
    @Query(sort: \SmartList.sortOrder) private var smartLists: [SmartList]
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @State private var path: [Route] = []

    var body: some View {
        let calendar = RTWCalendar.make()
        let snapshots = tasks.map(\.snapshot)
        let parser = QueryParser(calendar: calendar, now: clock.now)
        let evaluator = QueryEvaluator(calendar: calendar, now: clock.now)
        let count = { (query: String) in (try? parser.parse(query)).map { evaluator.filter(snapshots, $0).count } ?? 0 }
        let open = { (route: Route) in path.append(route) }

        NavigationStack(path: $path) {
        List {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    ListTile(open: { open(.inbox) }, title: "Inbox", icon: "tray.and.arrow.down", colour: PaletteColour.amber.textColor, count: inbox.count)
                    ListTile(open: { open(.view(.dueToday)) }, title: "Due today", icon: "sun.max", colour: Theme.accent, count: count(BuiltInView.dueToday.query))
                }
                GridRow {
                    ListTile(open: { open(.view(.dueTomorrow)) }, title: "Tomorrow", icon: "sunrise", colour: PaletteColour.blue.textColor, count: count(BuiltInView.dueTomorrow.query))
                    ListTile(open: { open(.view(.allTasks)) }, title: "All tasks", icon: "tray.full", colour: .secondary, count: count(BuiltInView.allTasks.query))
                }
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            Section("Smart lists") {
                ForEach(smartLists) { list in
                    NavigationLink(value: Route.smartList(list.id)) {
                        Label(list.name, systemImage: "line.3.horizontal.decrease.circle")
                            .badge((try? parser.parse(list.query)).map { evaluator.filter(snapshots, $0).count } ?? 0)
                    }
                }
                .onDelete { offsets in
                    for index in offsets { TaskActions(context: context).delete(smartLists[index]) }
                }
                if smartLists.isEmpty {
                    Text("Save a search from the Search tab to make one.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Tags") {
                if !tags.isEmpty {
                    FlowRow(tags: tags) { open(.tagTasks($0.name)) }
                }
                NavigationLink(value: Route.tags) {
                    Label("Edit tags", systemImage: "tag")
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Lists")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { SettingsButton() }
        }
        .withRoutes()
        }
    }
}

/// One tile on the Lists tab: an icon, a big count and the list's name.
private struct ListTile: View {
    let open: () -> Void
    let title: String
    let icon: String
    let colour: Color
    let count: Int

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(colour, in: RoundedRectangle(cornerRadius: 8))
                    Spacer()
                    Text("\(count)").font(.title2.weight(.bold)).monospacedDigit()
                }
                Text(title).font(.subheadline).foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// Tag chips wrapped onto as many lines as they need.
private struct FlowRow: View {
    let tags: [Tag]
    let open: (Tag) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags) { tag in
                Button { open(tag) } label: { TagChip(tag: tag) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows this tag's open tasks")
            }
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
