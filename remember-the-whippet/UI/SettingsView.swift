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
                SheetSection()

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

                Section {
                    NavigationLink {
                        RepeatDuplicatesView()
                    } label: {
                        Label("Repeating duplicates", systemImage: "square.on.square")
                    }
                } header: {
                    Text("Tidy up")
                } footer: {
                    Text("Repeating tasks with more than one open copy. Pick the copy to keep.")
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

/// The Google Sheet in Tilly's Drive: backup, Claude's view of my tasks, the Inbox and the completed-task log.
private struct SheetSection: View {
    @Environment(SheetSync.self) private var sheet
    @State private var address = ""
    @State private var key = ""
    @State private var confirmingRestore = false
    @State private var restoreResult: String?

    var body: some View {
        Section {
            TextField("Web address", text: $address, prompt: Text("https://script.google.com/macros/s/\u{2026}/exec"))
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
                .onSubmit { sheet.setWebAddress(address) }
            SecureField(sheet.hasKey ? "Secret key (saved)" : "Secret key", text: $key)
                .onSubmit {
                    sheet.setKey(key)
                    key = ""
                }
            if sheet.isSetUp {
                LabeledContent("Last sync") {
                    if sheet.isBusy {
                        ProgressView()
                    } else {
                        Text(sheet.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet")
                    }
                }
                LabeledContent("Completions waiting", value: "\(sheet.waiting)")
                Button("Sync now", systemImage: "arrow.triangle.2.circlepath") {
                    Task { await sheet.refresh() }
                }
                .disabled(sheet.isBusy)
                Button("Restore from sheet", systemImage: "arrow.counterclockwise", role: .destructive) {
                    confirmingRestore = true
                }
                .disabled(sheet.isBusy)
            }
            if let error = sheet.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
            }
        } header: {
            Text("Google Sheet")
        } footer: {
            Text(footer)
        }
        .onAppear { address = sheet.webAddress }
        .onDisappear {
            if address != sheet.webAddress { sheet.setWebAddress(address) }
            if !key.isEmpty { sheet.setKey(key) }
        }
        .confirmationDialog("Replace everything in the app with the sheet\u{2019}s copy?",
                            isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Restore", role: .destructive) {
                Task {
                    do {
                        let summary = try await sheet.restore()
                        restoreResult = "Restored \(summary.tasks) tasks, \(summary.tags) tags and \(summary.smartLists) smart lists."
                            + (summary.skipped > 0 ? " \(summary.skipped) rows couldn\u{2019}t be read and were left out." : "")
                    } catch {
                        restoreResult = "Restore failed: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription) Nothing was changed."
                    }
                }
            }
        } message: {
            Text("Tasks, tags, notes and smart lists in the app are deleted first. Anything since the last sync is lost.")
        }
        .alert("Restore", isPresented: Binding(get: { restoreResult != nil }, set: { if !$0 { restoreResult = nil } })) {
            Button("OK") { restoreResult = nil }
        } message: {
            Text(restoreResult ?? "")
        }
    }

    private var footer: String {
        var text = "Holds a full copy of your tasks, the Completed log and Claude\u{2019}s Inbox. Paste the script\u{2019}s web address and key, then press Return."
        if Store.isPreviewApp {
            text += " This is RTW Preview: use a different sheet from the real app, or its sample tasks will replace your real copy."
        }
        return text
    }
}
