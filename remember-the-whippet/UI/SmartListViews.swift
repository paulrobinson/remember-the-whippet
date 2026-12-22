import SwiftUI
import SwiftData

/// Opens a smart list by id, with Edit and Delete in its menu.
struct SmartListLoader: View {
    @Query private var matches: [SmartList]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmingDelete = false

    init(id: UUID) {
        _matches = Query(filter: #Predicate<SmartList> { $0.id == id })
    }

    var body: some View {
        if let list = matches.first {
            TaskListView(title: list.name, query: list.query, kind: .smartList)
                .toolbar {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Edit smart list", systemImage: "pencil") { editing = true }
                    }
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Delete smart list", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    }
                }
                .sheet(isPresented: $editing) {
                    SmartListEditor(list: list, initialName: list.name, initialQuery: list.query)
                }
                .confirmationDialog("Delete \(list.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete smart list", role: .destructive) {
                        TaskActions(context: context).delete(list)
                        dismiss()
                    }
                } message: {
                    Text("Only the saved search goes. No tasks are deleted.")
                }
        } else {
            ContentUnavailableView("Smart list not found", systemImage: "questionmark.circle")
        }
    }
}

/// Name and query for a smart list, checked as you type. Saves a new list when `list` is nil.
struct SmartListEditor: View {
    var list: SmartList?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var tasks: [TaskItem]
    @State private var name: String
    @State private var query: String
    @FocusState private var nameFocused: Bool

    init(list: SmartList? = nil, initialName: String = "", initialQuery: String) {
        self.list = list
        _name = State(initialValue: initialName)
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        let calendar = RTWCalendar.make()
        let actions = TaskActions(context: context, calendar: calendar)
        let check = Result { () throws(TaskActions.SmartListError) -> String in
            try actions.checkSmartList(name: name, query: query, now: clock.now)
        }
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Top priority", text: $name)
                        .focused($nameFocused)
                }
                Section {
                    TextField("e.g. tag:home OR priority:1", text: $query, axis: .vertical)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .font(.body.monospaced())
                } header: {
                    Text("Query")
                } footer: {
                    Text(status(check, calendar: calendar))
                        .foregroundStyle(isQueryError(check) ? Theme.warning : .secondary)
                }
            }
            .navigationTitle(list == nil ? "New smart list" : "Edit smart list")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(actions) }
                        .disabled((try? check.get()) == nil)
                }
            }
            .onAppear { if list == nil { nameFocused = true } }
        }
    }

    private func status(_ check: Result<String, TaskActions.SmartListError>, calendar: Calendar) -> String {
        switch check {
        case .failure(.badQuery(let message)):
            return message
        case .failure(.noName), .success:
            guard let parsed = try? QueryParser(calendar: calendar, now: clock.now).parse(query) else { return "" }
            let count = QueryEvaluator(calendar: calendar, now: clock.now).filter(tasks.map(\.snapshot), parsed).count
            return count == 1 ? "1 task matches now." : "\(count) tasks match now."
        }
    }

    private func isQueryError(_ check: Result<String, TaskActions.SmartListError>) -> Bool {
        if case .failure(.badQuery) = check { return true }
        return false
    }

    private func save(_ actions: TaskActions) {
        do {
            if let list {
                try actions.update(list, name: name, query: query, now: clock.now)
            } else {
                try actions.addSmartList(name: name, query: query, now: clock.now)
            }
            dismiss()
        } catch {
            // The Save button is disabled while the name or query isn't valid.
        }
    }
}

/// Runs a query as you type. "Save as smart list" keeps it in the sidebar.
struct SearchView: View {
    @State private var text = ""
    @State private var saving = false

    var body: some View {
        TaskListView(title: "Search", query: text, kind: .search)
            #if os(iOS)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "tag:home OR priority:1")
            #else
            .searchable(text: $text, prompt: "tag:home OR priority:1")
            #endif
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .safeAreaInset(edge: .bottom) {
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button {
                        saving = true
                    } label: {
                        Text("Save as smart list")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
            }
            .sheet(isPresented: $saving) {
                SmartListEditor(initialQuery: text)
            }
    }
}
