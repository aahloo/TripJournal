import SwiftUI

@main
struct TripJournalApp: App {
    var body: some Scene {
        WindowGroup {
            // Replaced MockJournalService with LiveJournalService for real API communication            
            RootView(service: LiveJournalService())
        }
    }
}
