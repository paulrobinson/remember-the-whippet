import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingReset = false

    @State private var includeCompleted = false
    @State private var replaceExisting = false
    @State private var choosingFile = false
    @State private var importing = false
    @State private var importResult: ImportResult?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Include completed tasks", isOn: $includeCompleted)
                    Toggle("Clear existing tasks first", isOn: $replaceExisting)
                    Button {
                        choosingFile = true
                    } label: {
                        if importing {
                            HStack {
                                ProgressView()
                                Text("Importing…")
                            }
                        } else {
                            Label("Import RTM export", systemImage: "square.and.arrow.down")
                        }
                    }
                    .disabled(importing)
                } header: {
                    Text("Remember The Milk")
                } footer: {
                    Text("Pick the JSON file from RTM's Export. Tasks already imported are skipped. Clearing first deletes every task, tag, note and smart list in this app.")
                }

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
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): runImport(from: url)
                case .failure(let error): importResult = ImportResult(title: "Couldn't open the file", message: error.localizedDescription)
                }
            }
            .alert(item: $importResult) { result in
                Alert(title: Text(result.title), message: Text(result.message))
            }
        }
    }

    private func runImport(from url: URL) {
        importing = true
        let options = RTMImportOptions(includeCompleted: includeCompleted, replaceExisting: replaceExisting)
        Task {
            defer { importing = false }
            do {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let export = try RTMExport.decode(data)
                let report = try await RTMImporter(context: context).run(export, options: options)
                importResult = ImportResult(title: "Import finished", message: report.summary)
            } catch {
                importResult = ImportResult(title: "Import failed", message: error.localizedDescription)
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

private struct ImportResult: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}
