import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingReset = false

    var body: some View {
        NavigationStack {
            Form {
                if Store.isPreviewApp {
                    Section {
                        Button("Reset sample tasks", systemImage: "arrow.counterclockwise", role: .destructive) {
                            confirmingReset = true
                        }
                    } footer: {
                        Text("RTW Preview keeps its own tasks, separate from Remember the Whippet.")
                    }
                }
                Section("About") {
                    LabeledContent("App", value: Store.isPreviewApp ? "RTW Preview" : "Remember the Whippet")
                    LabeledContent("Version", value: version)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Replace every task with the sample tasks?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { SampleData.reset(context) }
            }
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}
