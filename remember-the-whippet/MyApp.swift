import SwiftUI
import SwiftData

@main
struct RememberTheWhippetApp: App {
    let container = Store.makeContainer()
    @State private var clock = AppClock()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(clock)
                .task { SampleData.seedIfNeeded(container.mainContext) }
        }
        .modelContainer(container)
    }
}
