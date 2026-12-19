import SwiftUI
import SwiftData

@main
struct RememberTheWhippetApp: App {
    let container = Store.makeContainer()
    @State private var clock = AppClock()
    @State private var log = CompletionLogger()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(clock)
                .environment(log)
                .task { SampleData.seedIfNeeded(container.mainContext) }
        }
        .modelContainer(container)
    }
}
