import SwiftUI

@main
struct OpenLIMSApp: App {
    var body: some Scene {
        WindowGroup {
            LabHomeView()
                .tint(Color("AccentColor"))
        }
    }
}
