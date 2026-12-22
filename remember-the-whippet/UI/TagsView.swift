import SwiftUI
import SwiftData

/// Every tag with how many open tasks use it. Tap one to edit it; swipe to delete.
struct TagsView: View {
    @Query(sort: \Tag.name) private var tags: [Tag]
    @Environment(\.modelContext) private var context
    @State private var deleting: Tag?
    @State private var creating = false
    @State private var newName = ""
    @State private var createProblem: String?

    var body: some View {
        List {
            if tags.isEmpty {
                ContentUnavailableView("No tags yet", systemImage: "tag",
                                       description: Text("Tap + or type #name in Smart Add to make one."))
            }
            ForEach(tags) { tag in
                NavigationLink(value: Route.tag(tag.id)) {
                    HStack {
                        TagChip(tag: tag)
                        Spacer()
                        Text("\(openCount(tag))")
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = tag }
                }
            }
        }
        .navigationTitle("Tags")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New tag", systemImage: "plus") {
                    newName = ""
                    creating = true
                }
            }
        }
        .alert("New tag", isPresented: $creating) {
            TextField("Name", text: $newName)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            Button("Create") { create() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("One word, no spaces. Pick its colour and emoji after.")
        }
        .alert("Couldn\u{2019}t make that tag", isPresented: Binding(get: { createProblem != nil }, set: { if !$0 { createProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(createProblem ?? "")
        }
        .confirmationDialog(deleteTitle, isPresented: deletingBinding, titleVisibility: .visible) {
            Button("Delete tag", role: .destructive) {
                if let deleting { TaskActions(context: context).delete(deleting) }
                deleting = nil
            }
        } message: {
            Text("The tag comes off every task. The tasks stay.")
        }
    }

    private func create() {
        do {
            try TaskActions(context: context).createTag(named: newName)
        } catch {
            switch error {
            case .invalid: createProblem = "A tag name is one word with no spaces, and not just numbers."
            case .taken: createProblem = "There\u{2019}s already a tag with that name."
            }
        }
    }

    private func openCount(_ tag: Tag) -> Int {
        (tag.tasks ?? []).filter { !$0.isCompleted }.count
    }

    private var deleteTitle: String {
        "Delete #\(deleting?.name ?? "")?"
    }

    private var deletingBinding: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }
}

/// Finds the tag for a route by its id.
struct EditTagLoader: View {
    @Query private var matches: [Tag]

    init(id: UUID) {
        _matches = Query(filter: #Predicate<Tag> { $0.id == id })
    }

    var body: some View {
        if let tag = matches.first {
            EditTagView(tag: tag)
        } else {
            ContentUnavailableView("Tag not found", systemImage: "questionmark.circle")
        }
    }
}

/// Name, optional emoji and colour for one tag, with a preview chip.
struct EditTagView: View {
    @Bindable var tag: Tag
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var emoji = ""
    @State private var nameProblem: String?
    @FocusState private var nameFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 6)

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .focused($nameFocused)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(saveName)
                    .onChange(of: nameFocused) { _, focused in if !focused { saveName() } }
            } header: {
                Text("Name")
            } footer: {
                if let nameProblem {
                    Text(nameProblem).foregroundStyle(Theme.warning)
                } else {
                    Text("Typed as #\(tag.name) in Smart Add and search.")
                }
            }

            Section {
                HStack {
                    TextField("None", text: $emoji)
                        .frame(width: 60)
                        .multilineTextAlignment(.center)
                        .font(.title2)
                        .onChange(of: emoji) { _, typed in setEmoji(typed) }
                    Text("Shown before the name")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if tag.emoji != nil {
                        Button("Clear") {
                            emoji = ""
                            tag.emoji = nil
                        }
                    }
                }
            } header: {
                Text("Emoji (optional)")
            } footer: {
                Text("Use the emoji keyboard (🌐 or 😀 key).")
            }

            Section("Colour") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(PaletteColour.allCases) { colour in
                        Button {
                            tag.colourName = colour.rawValue
                        } label: {
                            Circle()
                                .fill(colour.color)
                                .frame(width: 32, height: 32)
                                .padding(4)
                                .overlay {
                                    if tag.colourName == colour.rawValue {
                                        Circle().stroke(.primary, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(colour.displayName)
                        .accessibilityAddTraits(tag.colourName == colour.rawValue ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Preview") {
                TagChip(tag: tag)
            }
        }
        .navigationTitle("Edit tag")
        .onAppear {
            name = tag.name
            emoji = tag.emoji ?? ""
        }
        .onDisappear(perform: saveName)
    }

    private func saveName() {
        do {
            try TaskActions(context: context).rename(tag, to: name)
            name = tag.name
            nameProblem = nil
        } catch {
            switch error {
            case .invalid:
                nameProblem = "A tag name is one word, not just numbers. Kept #\(tag.name)."
            case .taken:
                nameProblem = "There's already a tag called #\(TagName.normalised(name) ?? name). Kept #\(tag.name)."
            }
        }
    }

    private func setEmoji(_ typed: String) {
        let single = EmojiInput.single(from: typed)
        tag.emoji = single
        if (single ?? "") != typed { emoji = single ?? "" }
    }
}
