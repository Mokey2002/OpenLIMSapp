import SwiftUI

@main
struct OpenLIMSApp: App {
    @State private var store = SampleStore()

    var body: some Scene {
        WindowGroup {
            SamplesView(store: store)
                .tint(Color("AccentColor"))
        }
    }
}
