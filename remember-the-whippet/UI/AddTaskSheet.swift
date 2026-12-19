import SwiftUI
import SwiftData

/// A simple way to add tasks until the full Smart Add bar arrives in milestone 3.
/// The line is read with Smart Add when you press Return.
struct AddTaskSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var line = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Pay window cleaner ^fri !2 #home", text: $line)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                } footer: {
                    Text("^ due date, ! priority 1 to 3, # tag, * repeat. Anything else is the task name.")
                }
            }
            .navigationTitle("New task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(line.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
    }

    private func add() {
        if TaskActions(context: context).add(line: line) != nil {
            dismiss()
        }
    }
}
