import SwiftData
import SwiftUI

@main
struct LumenApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [
            Profile.self,
            MediaSourceRecord.self,
            FavoriteItem.self,
            WatchEntry.self,
            SeriesFollow.self,
        ])
    }
}
