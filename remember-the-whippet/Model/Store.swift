import Foundation
import SwiftData

enum Store {
    static let schema = Schema([TaskItem.self, Tag.self, Note.self, SmartList.self])

    /// The app's store. On iPhone it syncs through the iCloud container named in the build's
    /// entitlements: Remember the Whippet and RTW Preview use different containers, so a preview
    /// can never touch real tasks. Under tests, and anywhere without iCloud entitlements, it stays local.
    static func makeContainer() -> ModelContainer {
        if isRunningTests {
            return inMemory()
        }
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Could not open the task store: \(error)")
        }
    }

    static func inMemory() -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try! ModelContainer(for: schema, configurations: configuration)
    }

    /// A local store in a given file, without sync. Used by tests that reopen a store from disk.
    static func onDisk(at url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static var isPreviewApp: Bool {
        #if PREVIEW
        true
        #else
        false
        #endif
    }
}

/// "Now" for the screens. Refreshed whenever the app comes to the front, so Due today
/// moves on to the new day after midnight.
@Observable
final class AppClock {
    var now = Date()

    func refresh() {
        now = Date()
    }
}
