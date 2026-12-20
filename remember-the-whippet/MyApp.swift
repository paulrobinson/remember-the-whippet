import SwiftUI
import SwiftData

@main
struct RememberTheWhippetApp: App {
    let container = Store.makeContainer()
    @State private var clock = AppClock()
    @State private var sheet = SheetSync()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(clock)
                .environment(sheet)
                .task {
                    SampleData.seedIfNeeded(container.mainContext)
                    sheet.attach(container.mainContext)
                }
        }
        .modelContainer(container)
    }
}
